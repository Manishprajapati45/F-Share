import uuid
from datetime import UTC, datetime

from fastapi import status
from sqlalchemy.orm import Session

from app.core.config import Settings
from app.core.errors import AppError
from app.core.security import generate_secret_token, hash_token, verify_token
from app.models.entities import Device
from app.schemas.devices import DeviceCreateRequest


def register_device(
    db: Session,
    settings: Settings,
    payload: DeviceCreateRequest,
) -> tuple[Device, str]:
    """Create a device record and return (device, raw_device_token_once)."""
    raw_token = generate_secret_token(32)
    token_hash = hash_token(raw_token, settings.token_pepper)

    device = Device(
        device_name=payload.device_name.strip(),
        platform=payload.platform,
        device_token_hash=token_hash,
    )
    db.add(device)
    db.commit()
    db.refresh(device)
    return device, raw_token


def authenticate_device(
    db: Session,
    settings: Settings,
    device_id: uuid.UUID,
    raw_token: str,
) -> Device:
    """Verify a device token in constant time and update last_seen_at."""
    device = db.get(Device, device_id)
    if device is None or not verify_token(
        raw_token, device.device_token_hash, settings.token_pepper
    ):
        raise AppError(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="invalid_device_credentials",
            message="Invalid device identifier or token.",
        )

    device.last_seen_at = datetime.now(UTC)
    db.commit()
    db.refresh(device)
    return device
