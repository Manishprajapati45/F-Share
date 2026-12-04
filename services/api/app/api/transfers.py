import asyncio
import uuid
from datetime import UTC, datetime
from typing import Annotated

from fastapi import (
    APIRouter,
    Depends,
    Header,
    Query,
    Request,
    WebSocket,
    WebSocketDisconnect,
    status,
)
from sqlalchemy.orm import Session

from app.api.dependencies import extract_bearer_token, get_storage
from app.core.config import Settings, get_settings
from app.core.errors import AppError
from app.core.filename_utils import is_risky_filename
from app.core.rate_limit import rate_limiter
from app.db.session import get_db
from app.schemas.transfers import (
    CompleteTransferRequest,
    DownloadAuthorizationResponse,
    EmailInboxItemFile,
    EmailInboxResponse,
    EmailInboxTransferItem,
    RegisterFilesRequest,
    RegisterFilesResponse,
    ResolveShortCodeRequest,
    ResolveShortCodeResponse,
    TransferCreateRequest,
    TransferCreateResponse,
    TransferDecisionResponse,
    TransferDetailsResponse,
    TransferEventSummary,
    TransferFileSummary,
    TransferProgressReportRequest,
    TransferProgressReportResponse,
    TransferRevokeResponse,
    normalize_optional_email,
)
from app.services.device_service import authenticate_device
from app.services.realtime_hub import realtime_hub
from app.services.storage_service import StoragePort
from app.services.transfer_service import (
    authorize_downloads,
    authorize_transfer_access,
    complete_transfer_upload,
    create_transfer_session,
    list_email_inbox_transfers,
    register_transfer_files,
    report_transfer_progress,
    resolve_short_code_session,
    respond_to_transfer,
    revoke_transfer_session,
    verify_transfer_password_if_needed,
)

router = APIRouter(prefix="/transfers", tags=["transfers"])


def _build_share_url(settings: Settings, transfer_id: uuid.UUID, recipient_token: str) -> str:
    base = settings.public_share_base_url.rstrip("/")
    return f"{base}/t/{transfer_id}?token={recipient_token}"


def _serialize_transfer_details(
    transfer,
    role: str,
    *,
    password_verified: bool,
) -> TransferDetailsResponse:
    requires_password = transfer.password_hash is not None
    show_files = (role == "sender") or (not requires_password) or password_verified

    return TransferDetailsResponse(
        transfer_id=transfer.id,
        role=role,
        sender_label=transfer.sender_label,
        sender_email=transfer.sender_email,
        recipient_email=transfer.recipient_email,
        mode=transfer.mode,
        status=transfer.status,
        max_downloads=transfer.max_downloads,
        download_count=transfer.download_count,
        file_count=len(transfer.files),
        requires_password=requires_password,
        password_verified=password_verified,
        short_code=transfer.short_code if role == "sender" else None,
        short_code_expires_at=transfer.short_code_expires_at if role == "sender" else None,
        expires_at=transfer.expires_at,
        created_at=transfer.created_at,
        files=(
            [
                TransferFileSummary(
                    file_id=f.id,
                    original_name=f.original_name,
                    size_bytes=f.size_bytes,
                    mime_type=f.mime_type,
                    sha256=f.sha256,
                    upload_status=f.upload_status,
                    is_risky=is_risky_filename(f.original_name),
                )
                for f in transfer.files
            ]
            if show_files
            else []
        ),
        events=(
            [
                TransferEventSummary(
                    event_type=ev.event_type,
                    safe_metadata=ev.safe_metadata,
                    created_at=ev.created_at,
                )
                for ev in transfer.events
            ]
            if show_files
            else []
        ),
    )


@router.post(
    "",
    response_model=TransferCreateResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Create a transfer session",
)
def create_transfer(
    request: Request,
    payload: TransferCreateRequest,
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
    x_device_id: Annotated[uuid.UUID | None, Header()] = None,
    authorization: Annotated[str | None, Header()] = None,
) -> TransferCreateResponse:
    """Create a new guest or device-associated transfer session."""
    client_ip = request.client.host if request.client else "unknown"
    rate_limiter.check(
        f"create_transfer:{client_ip}",
        max_requests=settings.create_transfer_rate_limit,
        window_seconds=60,
    )
    verified_device_id: uuid.UUID | None = None
    if x_device_id is not None:
        raw_device_token = extract_bearer_token(authorization=authorization)
        device = authenticate_device(db, settings, x_device_id, raw_device_token)
        verified_device_id = device.id

    transfer, sender_token, recipient_token = create_transfer_session(
        db, settings, payload, device_id=verified_device_id
    )
    return TransferCreateResponse(
        transfer_id=transfer.id,
        sender_label=transfer.sender_label,
        sender_email=transfer.sender_email,
        recipient_email=transfer.recipient_email,
        mode=transfer.mode,
        status=transfer.status,
        max_downloads=transfer.max_downloads,
        expires_at=transfer.expires_at,
        created_at=transfer.created_at,
        sender_token=sender_token,
        recipient_token=recipient_token,
        share_url=_build_share_url(settings, transfer.id, recipient_token),
        short_code=transfer.short_code,
        short_code_expires_at=transfer.short_code_expires_at,
        requires_password=transfer.password_hash is not None,
    )


@router.post(
    "/resolve-code",
    response_model=ResolveShortCodeResponse,
    summary="Resolve a short human-readable transfer code (rate-limited)",
)
def resolve_code(
    request: Request,
    payload: ResolveShortCodeRequest,
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> ResolveShortCodeResponse:
    client_ip = request.client.host if request.client else "unknown"
    rate_limiter.check(
        f"resolve_code:{client_ip}",
        max_requests=settings.resolve_code_rate_limit,
        window_seconds=60,
    )
    transfer, claim_token = resolve_short_code_session(db, settings, payload.short_code)
    return ResolveShortCodeResponse(
        transfer_id=transfer.id,
        recipient_token=claim_token,
        requires_password=transfer.password_hash is not None,
        expires_at=transfer.expires_at,
    )


@router.post(
    "/{transfer_id}/files",
    response_model=RegisterFilesResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Register file metadata and issue scoped upload instructions",
)
def register_files(
    transfer_id: uuid.UUID,
    payload: RegisterFilesRequest,
    token: Annotated[str, Depends(extract_bearer_token)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
    storage: Annotated[StoragePort, Depends(get_storage)],
) -> RegisterFilesResponse:
    transfer, instructions = register_transfer_files(
        db, settings, storage, transfer_id, token, payload
    )
    return RegisterFilesResponse(
        transfer_id=transfer.id,
        status=transfer.status,
        expires_in_seconds=settings.presigned_url_ttl_seconds,
        files=instructions,
    )


@router.post(
    "/{transfer_id}/complete",
    response_model=TransferDetailsResponse,
    summary="Verify uploaded objects and finalize transfer",
)
def complete_transfer(
    transfer_id: uuid.UUID,
    payload: CompleteTransferRequest,
    token: Annotated[str, Depends(extract_bearer_token)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
    storage: Annotated[StoragePort, Depends(get_storage)],
) -> TransferDetailsResponse:
    transfer = complete_transfer_upload(db, settings, storage, transfer_id, token, payload)
    return _serialize_transfer_details(transfer, "sender", password_verified=True)


@router.get(
    "/inbox",
    response_model=EmailInboxResponse,
    summary="List ready incoming Cloud transfers addressed to an email",
)
def get_email_inbox(
    request: Request,
    email: Annotated[str, Query(min_length=3, max_length=255)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> EmailInboxResponse:
    client_ip = request.client.host if request.client else "unknown"
    rate_limiter.check(
        f"email_inbox:{client_ip}",
        max_requests=settings.inbox_lookup_rate_limit,
        window_seconds=60,
    )
    try:
        normalized = normalize_optional_email(email)
    except ValueError as exc:
        raise AppError(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            code="invalid_email",
            message=str(exc),
        ) from exc
    if normalized is None:
        raise AppError(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            code="invalid_email",
            message="Enter a valid email address.",
        )

    entries = list_email_inbox_transfers(db, settings, normalized)
    return EmailInboxResponse(
        email=normalized,
        transfers=[
            EmailInboxTransferItem(
                transfer_id=t.id,
                sender_label=t.sender_label,
                sender_email=t.sender_email,
                recipient_email=normalized,
                status=t.status,
                file_count=len(t.files),
                total_bytes=sum(f.size_bytes for f in t.files),
                requires_password=t.password_hash is not None,
                recipient_token=claim_token,
                expires_at=t.expires_at,
                created_at=t.created_at,
                files=(
                    [
                        EmailInboxItemFile(
                            file_id=f.id,
                            original_name=f.original_name,
                            size_bytes=f.size_bytes,
                            mime_type=f.mime_type,
                            is_risky=is_risky_filename(f.original_name),
                        )
                        for f in t.files
                    ]
                    if t.password_hash is None
                    else []
                ),
            )
            for t, claim_token in entries
        ],
    )


@router.get(
    "/{transfer_id}",
    response_model=TransferDetailsResponse,
    summary="Inspect transfer details",
)
def get_transfer(
    transfer_id: uuid.UUID,
    token: Annotated[str, Depends(extract_bearer_token)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
    x_transfer_password: Annotated[str | None, Header()] = None,
) -> TransferDetailsResponse:
    transfer, role = authorize_transfer_access(db, settings, transfer_id, token)
    password_verified = True
    if role == "recipient" and transfer.password_hash is not None:
        password_verified = verify_transfer_password_if_needed(
            db, settings, transfer, x_transfer_password, required=False
        )
    return _serialize_transfer_details(transfer, role, password_verified=password_verified)


@router.post(
    "/{transfer_id}/accept",
    response_model=TransferDecisionResponse,
    summary="Recipient explicitly accepts transfer",
)
def accept_transfer(
    transfer_id: uuid.UUID,
    token: Annotated[str, Depends(extract_bearer_token)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
    x_transfer_password: Annotated[str | None, Header()] = None,
) -> TransferDecisionResponse:
    transfer = respond_to_transfer(
        db,
        settings,
        transfer_id,
        token,
        decision="accepted",
        password=x_transfer_password,
    )
    return TransferDecisionResponse(transfer_id=transfer.id, status=transfer.status)


@router.post(
    "/{transfer_id}/reject",
    response_model=TransferDecisionResponse,
    summary="Recipient rejects transfer",
)
def reject_transfer(
    transfer_id: uuid.UUID,
    token: Annotated[str, Depends(extract_bearer_token)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> TransferDecisionResponse:
    transfer = respond_to_transfer(db, settings, transfer_id, token, decision="rejected")
    return TransferDecisionResponse(transfer_id=transfer.id, status=transfer.status)


@router.post(
    "/{transfer_id}/download-authorizations",
    response_model=DownloadAuthorizationResponse,
    summary="Issue short-lived scoped download URLs",
)
def create_download_authorizations(
    transfer_id: uuid.UUID,
    token: Annotated[str, Depends(extract_bearer_token)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
    storage: Annotated[StoragePort, Depends(get_storage)],
    x_transfer_password: Annotated[str | None, Header()] = None,
) -> DownloadAuthorizationResponse:
    transfer, files_auth = authorize_downloads(
        db, settings, storage, transfer_id, token, password=x_transfer_password
    )
    return DownloadAuthorizationResponse(
        transfer_id=transfer.id,
        expires_in_seconds=settings.presigned_url_ttl_seconds,
        downloads_remaining=max(0, transfer.max_downloads - transfer.download_count),
        files=files_auth,
    )


@router.delete(
    "/{transfer_id}",
    response_model=TransferRevokeResponse,
    summary="Revoke a transfer session",
)
def delete_transfer(
    transfer_id: uuid.UUID,
    token: Annotated[str, Depends(extract_bearer_token)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
    storage: Annotated[StoragePort, Depends(get_storage)],
) -> TransferRevokeResponse:
    transfer = revoke_transfer_session(db, settings, storage, transfer_id, token)
    return TransferRevokeResponse(
        transfer_id=transfer.id,
        status=transfer.status,
    )


@router.post(
    "/{transfer_id}/progress",
    response_model=TransferProgressReportResponse,
    summary="Report real client-measured transfer byte progress",
)
def post_transfer_progress(
    transfer_id: uuid.UUID,
    payload: TransferProgressReportRequest,
    token: Annotated[str, Depends(extract_bearer_token)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> TransferProgressReportResponse:
    transfer, progress = report_transfer_progress(db, settings, transfer_id, token, payload)
    clamped = min(payload.bytes_transferred, payload.total_bytes)
    return TransferProgressReportResponse(
        transfer_id=transfer.id,
        phase=payload.phase,
        bytes_transferred=clamped,
        total_bytes=payload.total_bytes,
        progress=progress,
    )


def _extract_ws_token(websocket: WebSocket, query_token: str | None) -> str | None:
    auth_header = websocket.headers.get("authorization")
    if auth_header:
        parts = auth_header.split(" ", 1)
        if len(parts) == 2 and parts[0].lower() == "bearer" and parts[1].strip():
            return parts[1].strip()
    header_token = websocket.headers.get("x-transfer-token")
    if header_token and header_token.strip():
        return header_token.strip()
    if query_token and query_token.strip():
        return query_token.strip()
    return None


@router.websocket("/{transfer_id}/events")
async def transfer_events_ws(
    websocket: WebSocket,
    transfer_id: uuid.UUID,
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
    token: Annotated[str | None, Query()] = None,
) -> None:
    """Authenticated WebSocket streaming live transfer status & byte-progress events."""
    raw_token = _extract_ws_token(websocket, token)
    if not raw_token:
        await websocket.close(code=4401, reason="Authorization required")
        return

    try:
        transfer, role = authorize_transfer_access(db, settings, transfer_id, raw_token)
    except AppError as exc:
        close_code = 4410 if exc.status_code == status.HTTP_410_GONE else 4401
        await websocket.close(code=close_code, reason=exc.code)
        return

    await websocket.accept()
    subscription = realtime_hub.subscribe(transfer.id)

    try:
        await websocket.send_json(
            {
                "type": "transfer.snapshot",
                "transfer_id": str(transfer.id),
                "timestamp": datetime.now(UTC).isoformat(),
                "data": {
                    "role": role,
                    "status": transfer.status,
                    "download_count": transfer.download_count,
                    "max_downloads": transfer.max_downloads,
                    "file_count": len(transfer.files),
                },
            }
        )

        _, queue = subscription

        async def _forward_events() -> None:
            while True:
                event = await queue.get()
                await websocket.send_json(event)

        async def _read_client_frames() -> None:
            while True:
                msg = await websocket.receive_text()
                if msg.strip().lower() == "ping":
                    await websocket.send_json(
                        {
                            "type": "transfer.pong",
                            "transfer_id": str(transfer.id),
                            "timestamp": datetime.now(UTC).isoformat(),
                            "data": {},
                        }
                    )

        forward_task = asyncio.create_task(_forward_events())
        reader_task = asyncio.create_task(_read_client_frames())
        done, pending = await asyncio.wait(
            {forward_task, reader_task},
            return_when=asyncio.FIRST_COMPLETED,
        )
        for task in pending:
            task.cancel()
        for task in done:
            exc = task.exception()
            if exc is not None and not isinstance(exc, WebSocketDisconnect):
                raise exc
    except WebSocketDisconnect:
        pass
    finally:
        realtime_hub.unsubscribe(transfer.id, subscription)
