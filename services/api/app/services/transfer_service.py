import uuid
from datetime import UTC, datetime, timedelta
from typing import Literal

from fastapi import status
from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.core.config import Settings
from app.core.errors import AppError
from app.core.security import generate_secret_token, hash_token, verify_token
from app.models.entities import Transfer, TransferEvent
from app.schemas.transfers import TransferCreateRequest


def _ensure_utc(dt: datetime) -> datetime:
    """Normalize naive datetimes (e.g., from SQLite test DB) to UTC."""
    if dt.tzinfo is None:
        return dt.replace(tzinfo=UTC)
    return dt.astimezone(UTC)


def create_transfer_session(
    db: Session,
    settings: Settings,
    payload: TransferCreateRequest,
    device_id: uuid.UUID | None = None,
) -> tuple[Transfer, str, str]:
    """Create a transfer session returning (transfer, sender_token, recipient_token)."""
    sender_token = generate_secret_token(32)
    recipient_token = generate_secret_token(32)

    now = datetime.now(UTC)
    expires_at = now + timedelta(hours=payload.ttl_hours)

    transfer = Transfer(
        device_id=device_id,
        sender_label=payload.sender_label.strip(),
        sender_token_hash=hash_token(sender_token, settings.token_pepper),
        recipient_token_hash=hash_token(recipient_token, settings.token_pepper),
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
) -> tuple[Transfer, Literal["sender", "recipient"]]:
    """Load transfer, verify token role, and enforce expiry/revocation state."""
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
    is_recipient = verify_token(raw_token, transfer.recipient_token_hash, settings.token_pepper)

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


def revoke_transfer_session(
    db: Session,
    settings: Settings,
    transfer_id: uuid.UUID,
    raw_token: str,
) -> Transfer:
    """Revoke a transfer session if authorized as sender and not already expired."""
    transfer, _ = authorize_transfer_access(
        db,
        settings,
        transfer_id,
        raw_token,
        require_sender=True,
    )
    transfer.status = "revoked"
    db.add(
        TransferEvent(
            transfer_id=transfer.id,
            event_type="revoked",
            safe_metadata={"revoked_by": "sender"},
        )
    )
    db.commit()
    db.refresh(transfer)
    return transfer
