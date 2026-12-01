import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, Header, status
from sqlalchemy.orm import Session

from app.api.dependencies import extract_bearer_token
from app.core.config import Settings, get_settings
from app.db.session import get_db
from app.schemas.devices import DeviceCreateRequest, DeviceCreateResponse, DeviceResponse
from app.services.device_service import authenticate_device, register_device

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
) -> DeviceCreateResponse:
    device, raw_token = register_device(db, settings, payload)
    return DeviceCreateResponse(
        device_id=device.id,
        device_name=device.device_name,
        platform=device.platform,
        device_token=raw_token,
        last_seen_at=device.last_seen_at,
        created_at=device.created_at,
    )


@router.get("/me", response_model=DeviceResponse, summary="Inspect authenticated device")
def get_current_device(
    x_device_id: Annotated[uuid.UUID, Header()],
    token: Annotated[str, Depends(extract_bearer_token)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> DeviceResponse:
    device = authenticate_device(db, settings, x_device_id, token)
    return DeviceResponse(
        device_id=device.id,
        device_name=device.device_name,
        platform=device.platform,
        last_seen_at=device.last_seen_at,
        created_at=device.created_at,
    )
