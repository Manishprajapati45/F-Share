import uuid
from datetime import UTC, datetime, timedelta

from fastapi import status
from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from app.core.config import Settings
from app.core.errors import AppError
from app.core.redis_store import ephemeral_store
from app.core.security import (
    generate_numeric_otp,
    generate_secret_token,
    hash_token,
    verify_token,
)
from app.models.entities import Device, DevicePairing
from app.schemas.devices import DeviceCreateRequest, DeviceUpdateRequest


def _presence_key(device_id: uuid.UUID) -> str:
    return f"presence:device:{device_id}"


def mark_device_online(settings: Settings, device_id: uuid.UUID) -> None:
    ephemeral_store.set_json(
        _presence_key(device_id),
        {"online": True, "ts": datetime.now(UTC).isoformat()},
        ttl_seconds=settings.presence_ttl_seconds,
    )


def is_device_online(device_id: uuid.UUID) -> bool:
    return ephemeral_store.get_json(_presence_key(device_id)) is not None


def register_device(
    db: Session,
    settings: Settings,
    payload: DeviceCreateRequest,
    *,
    user_id: uuid.UUID | None = None,
) -> tuple[Device, str]:
    """Create a device record and return (device, raw_device_token_once)."""
    raw_token = generate_secret_token(32)
    token_hash = hash_token(raw_token, settings.token_pepper)

    device = Device(
        user_id=user_id,
        device_name=payload.device_name.strip(),
        platform=payload.platform,
        device_token_hash=token_hash,
        tls_fingerprint=payload.tls_fingerprint,
        app_version=payload.app_version,
    )
    db.add(device)
    db.commit()
    db.refresh(device)
    mark_device_online(settings, device.id)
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
    mark_device_online(settings, device.id)
    return device


def update_device_metadata(
    db: Session,
    settings: Settings,
    device: Device,
    payload: DeviceUpdateRequest,
) -> Device:
    if payload.device_name is not None:
        device.device_name = payload.device_name.strip()
    if payload.tls_fingerprint is not None:
        device.tls_fingerprint = payload.tls_fingerprint
    if payload.app_version is not None:
        device.app_version = payload.app_version
    device.last_seen_at = datetime.now(UTC)
    db.commit()
    db.refresh(device)
    mark_device_online(settings, device.id)
    return device


def create_pairing_request(
    db: Session,
    settings: Settings,
    initiator: Device,
) -> tuple[DevicePairing, str]:
    pairing_code = generate_numeric_otp(6)
    now = datetime.now(UTC)
    pairing = DevicePairing(
        initiator_device_id=initiator.id,
        pairing_code_hash=hash_token(pairing_code, settings.token_pepper),
        status="pending",
        expires_at=now + timedelta(minutes=settings.pairing_ttl_minutes),
    )
    db.add(pairing)
    db.commit()
    db.refresh(pairing)
    return pairing, pairing_code


def confirm_pairing_code(
    db: Session,
    settings: Settings,
    target: Device,
    raw_code: str,
) -> tuple[DevicePairing, Device]:
    cleaned = raw_code.replace("-", "").replace(" ", "").strip()
    code_hash = hash_token(cleaned, settings.token_pepper)
    stmt = (
        select(DevicePairing)
        .where(
            DevicePairing.pairing_code_hash == code_hash,
            DevicePairing.status == "pending",
        )
        .order_by(DevicePairing.created_at.desc())
    )
    pairing = db.execute(stmt).scalar_one_or_none()
    if pairing is None:
        raise AppError(
            status_code=status.HTTP_404_NOT_FOUND,
            code="pairing_code_not_found",
            message="Pairing code is invalid or already used.",
        )

    now = datetime.now(UTC)
    exp = pairing.expires_at
    if exp.tzinfo is None:
        exp = exp.replace(tzinfo=UTC)
    if exp <= now:
        pairing.status = "expired"
        db.commit()
        raise AppError(
            status_code=status.HTTP_410_GONE,
            code="pairing_code_expired",
            message="Pairing code has expired.",
        )

    if pairing.initiator_device_id == target.id:
        raise AppError(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="self_pairing_not_allowed",
            message="A device cannot pair with itself.",
        )

    initiator = db.get(Device, pairing.initiator_device_id)
    if initiator is None:
        raise AppError(
            status_code=status.HTTP_404_NOT_FOUND,
            code="initiator_device_not_found",
            message="Initiating device no longer exists.",
        )

    pairing.target_device_id = target.id
    pairing.status = "paired"
    pairing.paired_at = now
    db.commit()
    db.refresh(pairing)
    return pairing, initiator


def list_paired_devices(
    db: Session,
    device: Device,
) -> list[tuple[DevicePairing, Device]]:
    stmt = (
        select(DevicePairing)
        .where(
            DevicePairing.status == "paired",
            or_(
                DevicePairing.initiator_device_id == device.id,
                DevicePairing.target_device_id == device.id,
            ),
        )
        .order_by(DevicePairing.paired_at.desc())
    )
    pairings = db.execute(stmt).scalars().all()
    results: list[tuple[DevicePairing, Device]] = []
    for p in pairings:
        peer_id = (
            p.target_device_id
            if p.initiator_device_id == device.id
            else p.initiator_device_id
        )
        if peer_id is None:
            continue
        peer = db.get(Device, peer_id)
        if peer is not None:
            results.append((p, peer))
    return results


def revoke_pairing(
    db: Session,
    device: Device,
    pairing_id: uuid.UUID,
) -> DevicePairing:
    pairing = db.get(DevicePairing, pairing_id)
    if pairing is None or device.id not in {
        pairing.initiator_device_id,
        pairing.target_device_id,
    }:
        raise AppError(
            status_code=status.HTTP_404_NOT_FOUND,
            code="pairing_not_found",
            message="Device pairing not found.",
        )
    pairing.status = "revoked"
    db.commit()
    db.refresh(pairing)
    return pairing
