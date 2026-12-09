from typing import Annotated

from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session

from app.api.dependencies import get_authenticated_device, get_optional_authenticated_user
from app.core.config import Settings, get_settings
from app.db.session import get_db
from app.models.entities import Device, User
from app.schemas.devices import (
    DeviceCreateRequest,
    DeviceCreateResponse,
    DeviceHeartbeatResponse,
    DeviceResponse,
    DeviceUpdateRequest,
)
from app.services.device_service import (
    is_device_online,
    mark_device_online,
    register_device,
    update_device_metadata,
)

router = APIRouter(prefix="/devices", tags=["devices"])


@router.post(
    "",
    response_model=DeviceCreateResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Register a device session",
)
def create_device(
    payload: DeviceCreateRequest,
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
    current_user: Annotated[User | None, Depends(get_optional_authenticated_user)] = None,
) -> DeviceCreateResponse:
    device, raw_token = register_device(
        db,
        settings,
        payload,
        user_id=current_user.id if current_user is not None else None,
    )
    return DeviceCreateResponse(
        device_id=device.id,
        device_name=device.device_name,
        platform=device.platform,
        device_token=raw_token,
        tls_fingerprint=device.tls_fingerprint,
        app_version=device.app_version,
        user_id=device.user_id,
        last_seen_at=device.last_seen_at,
        created_at=device.created_at,
    )


@router.get("/me", response_model=DeviceResponse, summary="Inspect authenticated device")
def get_current_device(
    device: Annotated[Device, Depends(get_authenticated_device)],
) -> DeviceResponse:
    return DeviceResponse(
        device_id=device.id,
        device_name=device.device_name,
        platform=device.platform,
        tls_fingerprint=device.tls_fingerprint,
        app_version=device.app_version,
        user_id=device.user_id,
        is_online=is_device_online(device.id),
        last_seen_at=device.last_seen_at,
        created_at=device.created_at,
    )


@router.patch("/me", response_model=DeviceResponse, summary="Update authenticated device metadata")
def patch_current_device(
    payload: DeviceUpdateRequest,
    device: Annotated[Device, Depends(get_authenticated_device)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> DeviceResponse:
    updated = update_device_metadata(db, settings, device, payload)
    return DeviceResponse(
        device_id=updated.id,
        device_name=updated.device_name,
        platform=updated.platform,
        tls_fingerprint=updated.tls_fingerprint,
        app_version=updated.app_version,
        user_id=updated.user_id,
        is_online=is_device_online(updated.id),
        last_seen_at=updated.last_seen_at,
        created_at=updated.created_at,
    )


@router.post(
    "/heartbeat",
    response_model=DeviceHeartbeatResponse,
    summary="Refresh online device presence in Redis",
)
def post_device_heartbeat(
    device: Annotated[Device, Depends(get_authenticated_device)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> DeviceHeartbeatResponse:
    mark_device_online(settings, device.id)
    return DeviceHeartbeatResponse(
        device_id=device.id,
        is_online=True,
        ttl_seconds=settings.presence_ttl_seconds,
        last_seen_at=device.last_seen_at,
    )
