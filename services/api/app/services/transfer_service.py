import math
import uuid
from datetime import UTC, datetime, timedelta
from typing import Literal

from fastapi import status
from sqlalchemy import or_, select
from sqlalchemy.orm import Session, selectinload

from app.core.config import Settings
from app.core.errors import AppError
from app.core.filename_utils import (
    is_valid_mime_type,
    is_valid_sha256_hex,
    sanitize_filename,
    sanitize_relative_path,
)
from app.core.security import (
    create_scoped_recipient_claim,
    generate_secret_token,
    generate_short_code,
    hash_password,
    hash_token,
    normalize_short_code,
    verify_password,
    verify_scoped_recipient_claim,
    verify_token,
)
from app.models.entities import (
    Device,
    Transfer,
    TransferEvent,
    TransferFile,
    TransferFilePart,
    User,
)
from app.schemas.transfers import (
    CompleteTransferRequest,
    DownloadFileAuthorization,
    MultipartPartResponse,
    RecordedPartSummary,
    RecordUploadPartRequest,
    RegisteredFileInstruction,
    RegisterFilesRequest,
    ResumeFileStateResponse,
    TransferCreateRequest,
    TransferProgressReportRequest,
)
from app.services.realtime_hub import realtime_hub
from app.services.storage_service import StoragePort


def _ensure_utc(dt: datetime) -> datetime:
    """Normalize naive datetimes (e.g., from SQLite test DB) to UTC."""
    if dt.tzinfo is None:
        return dt.replace(tzinfo=UTC)
    return dt.astimezone(UTC)


def _allocate_unique_short_code(db: Session) -> str:
    for _ in range(10):
        candidate = generate_short_code(6)
        exists = db.execute(
            select(Transfer.id).where(Transfer.short_code == candidate)
        ).scalar_one_or_none()
        if exists is None:
            return candidate
    return generate_short_code(8)


def create_transfer_session(
    db: Session,
    settings: Settings,
    payload: TransferCreateRequest,
    device_id: uuid.UUID | None = None,
    owner_id: uuid.UUID | None = None,
    verified_sender_email: str | None = None,
) -> tuple[Transfer, str, str]:
    """Create a transfer session returning (transfer, sender_token, recipient_token)."""
    sender_token = generate_secret_token(32)
    recipient_token = generate_secret_token(32)

    now = datetime.now(UTC)
    expires_at = now + timedelta(hours=payload.ttl_hours)

    short_code: str | None = None
    short_code_expires_at: datetime | None = None
    if payload.enable_short_code:
        short_code = _allocate_unique_short_code(db)
        short_code_expires_at = min(
            expires_at,
            now + timedelta(minutes=settings.short_code_ttl_minutes),
        )

    password_digest = hash_password(payload.password) if payload.password else None

    transfer = Transfer(
        owner_id=owner_id,
        device_id=device_id,
        sender_label=payload.sender_label.strip(),
        sender_email=payload.sender_email or verified_sender_email,
        recipient_email=payload.recipient_email,
        sender_token_hash=hash_token(sender_token, settings.token_pepper),
        recipient_token_hash=hash_token(recipient_token, settings.token_pepper),
        short_code=short_code,
        short_code_expires_at=short_code_expires_at,
        password_hash=password_digest,
        mode=payload.mode,
        status="created",
        max_downloads=payload.max_downloads,
        expires_at=expires_at,
    )
    db.add(transfer)
    db.flush()

    db.add(
        TransferEvent(
            transfer_id=transfer.id,
            event_type="created",
            safe_metadata={
                "mode": transfer.mode,
                "max_downloads": transfer.max_downloads,
                "ttl_hours": payload.ttl_hours,
                "has_short_code": short_code is not None,
                "requires_password": password_digest is not None,
                "has_recipient_email": payload.recipient_email is not None,
            },
        )
    )
    db.commit()
    db.refresh(transfer)
    return transfer, sender_token, recipient_token


def authorize_transfer_access(
    db: Session,
    settings: Settings,
    transfer_id: uuid.UUID,
    raw_token: str,
    *,
    require_sender: bool = False,
    require_recipient: bool = False,
) -> tuple[Transfer, Literal["sender", "recipient"]]:
    """Load transfer, verify token role (direct or short-code claim), and enforce expiry."""
    stmt = (
        select(Transfer)
        .options(selectinload(Transfer.files), selectinload(Transfer.events))
        .where(Transfer.id == transfer_id)
    )
    transfer = db.execute(stmt).scalar_one_or_none()
    if transfer is None:
        raise AppError(
            status_code=status.HTTP_404_NOT_FOUND,
            code="transfer_not_found",
            message="Transfer session not found or inaccessible.",
        )

    is_sender = verify_token(raw_token, transfer.sender_token_hash, settings.token_pepper)
    is_recipient = verify_token(
        raw_token, transfer.recipient_token_hash, settings.token_pepper
    ) or verify_scoped_recipient_claim(
        raw_token=raw_token,
        transfer_id=transfer.id,
        token_version=transfer.token_version,
        secret_key=settings.secret_key,
    )

    if not is_sender and not is_recipient:
        raise AppError(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="invalid_transfer_token",
            message="Valid transfer authorization token is required.",
        )

    if require_sender and not is_sender:
        raise AppError(
            status_code=status.HTTP_403_FORBIDDEN,
            code="sender_authorization_required",
            message="Only the transfer owner/sender may perform this action.",
        )

    if require_recipient and not is_recipient:
        raise AppError(
            status_code=status.HTTP_403_FORBIDDEN,
            code="recipient_authorization_required",
            message="Only an authorized recipient may perform this action.",
        )

    if transfer.status == "revoked":
        raise AppError(
            status_code=status.HTTP_410_GONE,
            code="transfer_revoked",
            message="This transfer has been revoked by the sender.",
        )

    now = datetime.now(UTC)
    if transfer.status == "expired" or _ensure_utc(transfer.expires_at) <= now:
        if transfer.status != "expired":
            transfer.status = "expired"
            db.add(
                TransferEvent(
                    transfer_id=transfer.id,
                    event_type="expired",
                    safe_metadata={"reason": "ttl_elapsed"},
                )
            )
            db.commit()
        raise AppError(
            status_code=status.HTTP_410_GONE,
            code="transfer_expired",
            message="This transfer has expired.",
        )

    role: Literal["sender", "recipient"] = "sender" if is_sender else "recipient"
    return transfer, role


def register_transfer_files(
    db: Session,
    settings: Settings,
    storage: StoragePort,
    transfer_id: uuid.UUID,
    raw_token: str,
    payload: RegisterFilesRequest,
) -> tuple[Transfer, list[RegisteredFileInstruction]]:
    """Validate file metadata, create object keys, and issue scoped upload URLs."""
    transfer, _ = authorize_transfer_access(
        db,
        settings,
        transfer_id,
        raw_token,
        require_sender=True,
    )
    if transfer.status not in {"created", "uploading"}:
        raise AppError(
            status_code=status.HTTP_409_CONFLICT,
            code="transfer_not_accepting_uploads",
            message=f"Cannot register files when transfer status is '{transfer.status}'.",
        )

    if len(transfer.files) + len(payload.files) > settings.max_files_per_transfer:
        raise AppError(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="too_many_files",
            message=f"Maximum {settings.max_files_per_transfer} files allowed per transfer.",
        )

    instructions: list[RegisteredFileInstruction] = []
    for item in payload.files:
        if item.size_bytes > settings.max_file_size_bytes:
            raise AppError(
                status_code=status.HTTP_413_CONTENT_TOO_LARGE,
                code="file_too_large",
                message="File exceeds maximum allowed size limit.",
                details={"max_file_size_bytes": settings.max_file_size_bytes},
            )
        if not is_valid_mime_type(item.mime_type):
            raise AppError(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                code="invalid_mime_type",
                message="File MIME type must follow standard type/subtype format.",
            )
        if item.sha256 is not None and not is_valid_sha256_hex(item.sha256):
            raise AppError(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                code="invalid_sha256",
                message="SHA-256 digest must be 64 hexadecimal characters.",
            )

        safe_name = sanitize_filename(item.filename)
        safe_rel_path = sanitize_relative_path(item.relative_path)
        object_key = f"transfers/{transfer.id}/{uuid.uuid4().hex}"
        use_multipart = (
            item.prefer_multipart or item.size_bytes > settings.multipart_threshold_bytes
        )

        if use_multipart:
            upload = storage.create_multipart_upload(
                object_key=object_key,
                content_type=item.mime_type,
                size_bytes=item.size_bytes,
                part_size_bytes=settings.multipart_chunk_size_bytes,
                expires_in_seconds=settings.presigned_url_ttl_seconds,
            )
        else:
            upload = storage.create_single_upload_url(
                object_key=object_key,
                content_type=item.mime_type,
                expires_in_seconds=settings.presigned_url_ttl_seconds,
            )

        file_row = TransferFile(
            transfer_id=transfer.id,
            object_key=object_key,
            original_name=safe_name,
            relative_path=safe_rel_path,
            size_bytes=item.size_bytes,
            mime_type=item.mime_type,
            sha256=item.sha256.lower() if item.sha256 else None,
            upload_status="pending",
            multipart_upload_id=upload.upload_id,
        )
        db.add(file_row)
        db.flush()

        instructions.append(
            RegisteredFileInstruction(
                file_id=file_row.id,
                original_name=file_row.original_name,
                relative_path=file_row.relative_path,
                size_bytes=file_row.size_bytes,
                mime_type=file_row.mime_type,
                strategy="multipart" if use_multipart else "single_put",
                upload_url=upload.upload_url,
                upload_id=upload.upload_id,
                part_size_bytes=upload.part_size_bytes,
                parts=(
                    [
                        MultipartPartResponse(part_number=p.part_number, upload_url=p.url)
                        for p in upload.parts
                    ]
                    if upload.parts
                    else None
                ),
            )
        )

    transfer.status = "uploading"
    db.add(
        TransferEvent(
            transfer_id=transfer.id,
            event_type="file_registered",
            safe_metadata={"file_count": len(instructions)},
        )
    )
    db.commit()
    db.refresh(transfer)
    realtime_hub.publish(
        transfer.id,
        event_type="transfer.status",
        payload={
            "status": transfer.status,
            "event": "file_registered",
            "file_count": len(instructions),
        },
    )
    return transfer, instructions


def complete_transfer_upload(
    db: Session,
    settings: Settings,
    storage: StoragePort,
    transfer_id: uuid.UUID,
    raw_token: str,
    payload: CompleteTransferRequest,
) -> Transfer:
    """Finalize multipart uploads if any, verify object sizes in storage, and mark ready."""
    transfer, _ = authorize_transfer_access(
        db,
        settings,
        transfer_id,
        raw_token,
        require_sender=True,
    )
    if transfer.status not in {"uploading", "ready"}:
        raise AppError(
            status_code=status.HTTP_409_CONFLICT,
            code="transfer_cannot_complete",
            message=f"Cannot finalize upload when transfer status is '{transfer.status}'.",
        )
    if not transfer.files:
        raise AppError(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="no_files_registered",
            message="At least one file must be registered before completing upload.",
        )

    submitted_map = {item.file_id: item for item in payload.files}
    for f in transfer.files:
        submitted = submitted_map.get(f.id)
        if submitted and submitted.sha256 is not None:
            if not is_valid_sha256_hex(submitted.sha256):
                raise AppError(
                    status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                    code="invalid_sha256",
                    message="SHA-256 digest must be 64 hexadecimal characters.",
                )
            f.sha256 = submitted.sha256.lower()

        if f.multipart_upload_id:
            parts_for_complete: list[tuple[int, str]] = []
            if submitted and submitted.parts:
                parts_for_complete = [(p.part_number, p.etag) for p in submitted.parts]
            else:
                persisted_parts = db.execute(
                    select(TransferFilePart)
                    .where(TransferFilePart.file_id == f.id)
                    .order_by(TransferFilePart.part_number.asc())
                ).scalars().all()
                parts_for_complete = [(p.part_number, p.etag) for p in persisted_parts]
            if parts_for_complete:
                storage.complete_multipart_upload(
                    object_key=f.object_key,
                    upload_id=f.multipart_upload_id,
                    parts=parts_for_complete,
                )
                f.multipart_upload_id = None

        if not storage.verify_object_size(
            object_key=f.object_key, expected_size_bytes=f.size_bytes
        ):
            raise AppError(
                status_code=status.HTTP_409_CONFLICT,
                code="upload_verification_failed",
                message="Uploaded object missing or size does not match registered metadata.",
                details={"file_id": str(f.id)},
            )
        f.upload_status = "uploaded"

    transfer.status = "ready"
    db.add(
        TransferEvent(
            transfer_id=transfer.id,
            event_type="upload_completed",
            safe_metadata={"file_count": len(transfer.files)},
        )
    )
    db.commit()
    db.refresh(transfer)
    realtime_hub.publish(
        transfer.id,
        event_type="transfer.status",
        payload={
            "status": transfer.status,
            "event": "upload_completed",
            "file_count": len(transfer.files),
        },
    )
    return transfer


def verify_transfer_password_if_needed(
    db: Session,
    settings: Settings,
    transfer: Transfer,
    password: str | None,
    *,
    required: bool,
) -> bool:
    """Verify optional transfer password with brute-force lockout protection."""
    if transfer.password_hash is None:
        return True

    if transfer.failed_password_attempts >= settings.max_password_attempts:
        raise AppError(
            status_code=status.HTTP_423_LOCKED,
            code="transfer_password_locked",
            message=(
                "Too many incorrect password attempts. Ask the sender to create a new transfer."
            ),
        )

    if not password:
        if required:
            raise AppError(
                status_code=status.HTTP_403_FORBIDDEN,
                code="password_required",
                message="This transfer is protected by a password.",
            )
        return False

    if not verify_password(password, transfer.password_hash):
        transfer.failed_password_attempts += 1
        db.add(
            TransferEvent(
                transfer_id=transfer.id,
                event_type="password_failed",
                safe_metadata={"attempts": transfer.failed_password_attempts},
            )
        )
        db.commit()
        raise AppError(
            status_code=status.HTTP_403_FORBIDDEN,
            code="invalid_transfer_password",
            message="Incorrect transfer password.",
        )

    if transfer.failed_password_attempts > 0:
        transfer.failed_password_attempts = 0
        db.commit()
    return True


def resolve_short_code_session(
    db: Session,
    settings: Settings,
    raw_short_code: str,
) -> tuple[Transfer, str]:
    """Resolve an active short transfer code into a revocable, short-lived recipient claim."""
    normalized = normalize_short_code(raw_short_code)
    stmt = select(Transfer).where(Transfer.short_code == normalized)
    transfer = db.execute(stmt).scalar_one_or_none()

    if transfer is None or transfer.status in {"revoked", "rejected"}:
        raise AppError(
            status_code=status.HTTP_404_NOT_FOUND,
            code="short_code_not_found",
            message="Short transfer code is invalid or no longer active.",
        )

    now = datetime.now(UTC)
    if transfer.status == "expired" or _ensure_utc(transfer.expires_at) <= now:
        raise AppError(
            status_code=status.HTTP_410_GONE,
            code="transfer_expired",
            message="This transfer has expired.",
        )
    if transfer.short_code_expires_at is None or _ensure_utc(transfer.short_code_expires_at) <= now:
        raise AppError(
            status_code=status.HTTP_410_GONE,
            code="short_code_expired",
            message="Short transfer code has expired; ask the sender for the full link.",
        )
    if transfer.status not in {"ready", "accepted"}:
        raise AppError(
            status_code=status.HTTP_409_CONFLICT,
            code="transfer_not_ready",
            message="Sender has not finished uploading files for this code yet.",
        )

    claim_exp = min(
        _ensure_utc(transfer.expires_at),
        now + timedelta(minutes=settings.short_code_ttl_minutes),
    )
    claim_token = create_scoped_recipient_claim(
        transfer_id=transfer.id,
        token_version=transfer.token_version,
        expires_at_epoch=int(claim_exp.timestamp()),
        secret_key=settings.secret_key,
    )
    return transfer, claim_token


def respond_to_transfer(
    db: Session,
    settings: Settings,
    transfer_id: uuid.UUID,
    raw_token: str,
    *,
    decision: Literal["accepted", "rejected"],
    password: str | None = None,
) -> Transfer:
    """Record explicit recipient acceptance or rejection before downloads."""
    transfer, _ = authorize_transfer_access(
        db,
        settings,
        transfer_id,
        raw_token,
        require_recipient=True,
    )
    if decision == "accepted":
        verify_transfer_password_if_needed(db, settings, transfer, password, required=True)

    allowed_states = {"ready", "accepted"}
    if transfer.status not in allowed_states:
        raise AppError(
            status_code=status.HTTP_409_CONFLICT,
            code="invalid_transfer_state",
            message=f"Transfer in state '{transfer.status}' cannot transition to '{decision}'.",
        )

    transfer.status = decision
    db.add(
        TransferEvent(
            transfer_id=transfer.id,
            event_type=decision,
            safe_metadata={"decision": decision},
        )
    )
    db.commit()
    db.refresh(transfer)
    realtime_hub.publish(
        transfer.id,
        event_type="transfer.status",
        payload={"status": transfer.status, "event": decision},
    )
    return transfer


def authorize_downloads(
    db: Session,
    settings: Settings,
    storage: StoragePort,
    transfer_id: uuid.UUID,
    raw_token: str,
    *,
    password: str | None = None,
) -> tuple[Transfer, list[DownloadFileAuthorization]]:
    """Issue short-lived presigned GET URLs only after explicit recipient acceptance."""
    transfer, _ = authorize_transfer_access(
        db,
        settings,
        transfer_id,
        raw_token,
        require_recipient=True,
    )
    verify_transfer_password_if_needed(db, settings, transfer, password, required=True)
    if transfer.status != "accepted":
        raise AppError(
            status_code=status.HTTP_403_FORBIDDEN,
            code="recipient_acceptance_required",
            message="Recipient must explicitly accept the transfer before downloading.",
        )

    if transfer.download_count >= transfer.max_downloads:
        raise AppError(
            status_code=status.HTTP_403_FORBIDDEN,
            code="download_limit_reached",
            message="Maximum allowed downloads for this transfer has been reached.",
        )

    from app.core.filename_utils import is_risky_filename

    transfer.download_count += 1
    files_auth: list[DownloadFileAuthorization] = []
    for f in transfer.files:
        url = storage.create_download_url(
            object_key=f.object_key,
            filename=f.original_name,
            expires_in_seconds=settings.presigned_url_ttl_seconds,
        )
        files_auth.append(
            DownloadFileAuthorization(
                file_id=f.id,
                original_name=f.original_name,
                relative_path=f.relative_path,
                size_bytes=f.size_bytes,
                mime_type=f.mime_type,
                sha256=f.sha256,
                is_risky=is_risky_filename(f.original_name),
                download_url=url,
            )
        )

    db.add(
        TransferEvent(
            transfer_id=transfer.id,
            event_type="download_authorized",
            safe_metadata={
                "download_count": transfer.download_count,
                "max_downloads": transfer.max_downloads,
            },
        )
    )
    db.commit()
    db.refresh(transfer)
    realtime_hub.publish(
        transfer.id,
        event_type="transfer.status",
        payload={
            "status": transfer.status,
            "event": "download_authorized",
            "download_count": transfer.download_count,
            "max_downloads": transfer.max_downloads,
        },
    )
    return transfer, files_auth


def revoke_transfer_session(
    db: Session,
    settings: Settings,
    storage: StoragePort,
    transfer_id: uuid.UUID,
    raw_token: str,
) -> Transfer:
    """Revoke a transfer session and delete stored objects from private storage."""
    transfer, _ = authorize_transfer_access(
        db,
        settings,
        transfer_id,
        raw_token,
        require_sender=True,
    )
    object_keys = [f.object_key for f in transfer.files]
    storage.delete_objects(object_keys)

    transfer.status = "revoked"
    transfer.short_code = None
    transfer.token_version += 1
    db.add(
        TransferEvent(
            transfer_id=transfer.id,
            event_type="revoked",
            safe_metadata={"revoked_by": "sender", "objects_deleted": len(object_keys)},
        )
    )
    db.commit()
    db.refresh(transfer)
    realtime_hub.publish(
        transfer.id,
        event_type="transfer.status",
        payload={"status": transfer.status, "event": "revoked"},
    )
    return transfer


def report_transfer_progress(
    db: Session,
    settings: Settings,
    transfer_id: uuid.UUID,
    raw_token: str,
    payload: TransferProgressReportRequest,
) -> tuple[Transfer, float]:
    """Validate and broadcast actual client-measured byte progress (never fabricated)."""
    transfer, role = authorize_transfer_access(db, settings, transfer_id, raw_token)
    if payload.phase == "uploading" and role != "sender":
        raise AppError(
            status_code=status.HTTP_403_FORBIDDEN,
            code="sender_authorization_required",
            message="Only the sender may report upload byte progress.",
        )
    if payload.phase in {"downloading", "verifying"} and role != "recipient":
        raise AppError(
            status_code=status.HTTP_403_FORBIDDEN,
            code="recipient_authorization_required",
            message="Only the recipient may report download byte progress.",
        )

    clamped_bytes = min(payload.bytes_transferred, payload.total_bytes)
    progress = round(clamped_bytes / payload.total_bytes, 4)

    realtime_hub.publish(
        transfer.id,
        event_type="transfer.progress",
        payload={
            "phase": payload.phase,
            "bytes_transferred": clamped_bytes,
            "total_bytes": payload.total_bytes,
            "progress": progress,
            "file_id": str(payload.file_id) if payload.file_id else None,
        },
    )
    return transfer, progress


def list_email_inbox_transfers(
    db: Session,
    settings: Settings,
    normalized_email: str,
) -> list[tuple[Transfer, str]]:
    """Return completed active transfers for [normalized_email] with scoped claim tokens."""
    now = datetime.now(UTC)
    stmt = (
        select(Transfer)
        .options(selectinload(Transfer.files))
        .where(
            Transfer.recipient_email == normalized_email,
            Transfer.status.in_(("ready", "accepted")),
        )
        .order_by(Transfer.created_at.desc())
        .limit(50)
    )
    transfers = db.execute(stmt).scalars().all()
    items: list[tuple[Transfer, str]] = []
    for transfer in transfers:
        if _ensure_utc(transfer.expires_at) <= now:
            continue
        if transfer.download_count >= transfer.max_downloads:
            continue
        claim_exp = min(
            _ensure_utc(transfer.expires_at),
            now + timedelta(minutes=settings.short_code_ttl_minutes),
        )
        claim_token = create_scoped_recipient_claim(
            transfer_id=transfer.id,
            token_version=transfer.token_version,
            expires_at_epoch=int(claim_exp.timestamp()),
            secret_key=settings.secret_key,
        )
        items.append((transfer, claim_token))
    return items


def record_uploaded_file_part(
    db: Session,
    settings: Settings,
    *,
    transfer_id: uuid.UUID,
    file_id: uuid.UUID,
    raw_token: str,
    payload: RecordUploadPartRequest,
) -> TransferFilePart:
    """Persist an uploaded multipart ETag so interrupted uploads can resume seamlessly."""
    transfer, _ = authorize_transfer_access(
        db,
        settings,
        transfer_id,
        raw_token,
        require_sender=True,
    )
    if transfer.status not in {"created", "uploading"}:
        raise AppError(
            status_code=status.HTTP_409_CONFLICT,
            code="transfer_not_accepting_uploads",
            message=f"Cannot record parts when transfer status is '{transfer.status}'.",
        )

    file_row = next((f for f in transfer.files if f.id == file_id), None)
    if file_row is None:
        raise AppError(
            status_code=status.HTTP_404_NOT_FOUND,
            code="file_not_found",
            message="File not found in this transfer.",
        )

    existing = db.execute(
        select(TransferFilePart).where(
            TransferFilePart.file_id == file_id,
            TransferFilePart.part_number == payload.part_number,
        )
    ).scalar_one_or_none()
    if existing is None:
        existing = TransferFilePart(
            file_id=file_id,
            part_number=payload.part_number,
            etag=payload.etag.strip(),
            size_bytes=payload.size_bytes,
        )
        db.add(existing)
    else:
        existing.etag = payload.etag.strip()
        existing.size_bytes = payload.size_bytes

    db.commit()
    db.refresh(existing)
    return existing


def get_transfer_resume_state(
    db: Session,
    settings: Settings,
    storage: StoragePort,
    *,
    transfer_id: uuid.UUID,
    raw_token: str,
) -> tuple[Transfer, list[ResumeFileStateResponse]]:
    """Return recorded parts plus fresh presigned URLs only for remaining parts."""
    transfer, _ = authorize_transfer_access(
        db,
        settings,
        transfer_id,
        raw_token,
        require_sender=True,
    )
    file_states: list[ResumeFileStateResponse] = []
    chunk_size = settings.multipart_chunk_size_bytes

    for f in transfer.files:
        parts_rows = db.execute(
            select(TransferFilePart)
            .where(TransferFilePart.file_id == f.id)
            .order_by(TransferFilePart.part_number.asc())
        ).scalars().all()
        completed = [
            RecordedPartSummary(
                part_number=p.part_number,
                etag=p.etag,
                size_bytes=p.size_bytes,
            )
            for p in parts_rows
        ]
        completed_numbers = {p.part_number for p in parts_rows}

        if f.multipart_upload_id:
            total_parts = max(1, math.ceil(f.size_bytes / chunk_size))
            missing = [n for n in range(1, total_parts + 1) if n not in completed_numbers]
            remaining_signed = (
                storage.sign_multipart_parts(
                    object_key=f.object_key,
                    upload_id=f.multipart_upload_id,
                    part_numbers=missing,
                    expires_in_seconds=settings.presigned_url_ttl_seconds,
                )
                if missing and f.upload_status == "pending"
                else []
            )
            file_states.append(
                ResumeFileStateResponse(
                    file_id=f.id,
                    original_name=f.original_name,
                    relative_path=f.relative_path,
                    size_bytes=f.size_bytes,
                    strategy="multipart",
                    upload_status=f.upload_status,
                    upload_id=f.multipart_upload_id,
                    part_size_bytes=chunk_size,
                    completed_parts=completed,
                    remaining_parts=[
                        MultipartPartResponse(part_number=p.part_number, upload_url=p.url)
                        for p in remaining_signed
                    ],
                    single_upload_url=None,
                )
            )
        else:
            single_url = (
                storage.create_single_upload_url(
                    object_key=f.object_key,
                    content_type=f.mime_type,
                    expires_in_seconds=settings.presigned_url_ttl_seconds,
                ).upload_url
                if f.upload_status == "pending"
                else None
            )
            file_states.append(
                ResumeFileStateResponse(
                    file_id=f.id,
                    original_name=f.original_name,
                    relative_path=f.relative_path,
                    size_bytes=f.size_bytes,
                    strategy="single_put",
                    upload_status=f.upload_status,
                    completed_parts=completed,
                    remaining_parts=[],
                    single_upload_url=single_url,
                )
            )

    return transfer, file_states


def list_transfer_history(
    db: Session,
    *,
    user: User | None = None,
    device: Device | None = None,
) -> list[tuple[Transfer, Literal["sent", "received"]]]:
    """Return durable transfer history for an authenticated user and/or device."""
    conditions = []
    if user is not None:
        conditions.append(Transfer.owner_id == user.id)
        if user.email:
            conditions.append(Transfer.sender_email == user.email)
            conditions.append(Transfer.recipient_email == user.email)
    if device is not None:
        conditions.append(Transfer.device_id == device.id)

    if not conditions:
        return []

    stmt = (
        select(Transfer)
        .options(selectinload(Transfer.files))
        .where(or_(*conditions))
        .order_by(Transfer.created_at.desc())
        .limit(100)
    )
    rows = db.execute(stmt).scalars().all()
    results: list[tuple[Transfer, Literal["sent", "received"]]] = []
    for t in rows:
        is_received = (
            user is not None
            and user.email is not None
            and t.recipient_email == user.email
            and t.owner_id != user.id
            and (device is None or t.device_id != device.id)
        )
        direction: Literal["sent", "received"] = "received" if is_received else "sent"
        results.append((t, direction))
    return results
