import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, Header, status
from sqlalchemy.orm import Session

from app.api.dependencies import extract_bearer_token
from app.core.config import Settings, get_settings
from app.db.session import get_db
from app.schemas.transfers import (
    TransferCreateRequest,
    TransferCreateResponse,
    TransferDetailsResponse,
    TransferEventSummary,
    TransferFileSummary,
    TransferRevokeResponse,
)
from app.services.device_service import authenticate_device
from app.services.transfer_service import (
    authorize_transfer_access,
    create_transfer_session,
    revoke_transfer_session,
)

router = APIRouter(prefix="/transfers", tags=["transfers"])


@router.post(
    "",
    response_model=TransferCreateResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Create a transfer session",
)
def create_transfer(
    payload: TransferCreateRequest,
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
    x_device_id: Annotated[uuid.UUID | None, Header()] = None,
    authorization: Annotated[str | None, Header()] = None,
) -> TransferCreateResponse:
    """Create a new guest or device-associated transfer session."""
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
        mode=transfer.mode,
        status=transfer.status,
        max_downloads=transfer.max_downloads,
        expires_at=transfer.expires_at,
        created_at=transfer.created_at,
        sender_token=sender_token,
        recipient_token=recipient_token,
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
) -> TransferDetailsResponse:
    transfer, role = authorize_transfer_access(db, settings, transfer_id, token)
    return TransferDetailsResponse(
        transfer_id=transfer.id,
        role=role,
        sender_label=transfer.sender_label,
        mode=transfer.mode,
        status=transfer.status,
        max_downloads=transfer.max_downloads,
        download_count=transfer.download_count,
        expires_at=transfer.expires_at,
        created_at=transfer.created_at,
        files=[
            TransferFileSummary(
                file_id=f.id,
                original_name=f.original_name,
                size_bytes=f.size_bytes,
                mime_type=f.mime_type,
                sha256=f.sha256,
                upload_status=f.upload_status,
            )
            for f in transfer.files
        ],
        events=[
            TransferEventSummary(
                event_type=ev.event_type,
                safe_metadata=ev.safe_metadata,
                created_at=ev.created_at,
            )
            for ev in transfer.events
        ],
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
) -> TransferRevokeResponse:
    transfer = revoke_transfer_session(db, settings, transfer_id, token)
    return TransferRevokeResponse(
        transfer_id=transfer.id,
        status=transfer.status,
    )
