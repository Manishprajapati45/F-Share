import uuid
from typing import Annotated

from fastapi import Depends, Header, status
from sqlalchemy.orm import Session

from app.core.config import Settings, get_settings
from app.core.errors import AppError
from app.db.session import get_db
from app.models.entities import Device, User
from app.services.auth_service import authenticate_user_token
from app.services.device_service import authenticate_device
from app.services.storage_service import StoragePort, get_storage_service


def extract_bearer_token(
    authorization: str | None = Header(default=None),
    x_transfer_token: str | None = Header(default=None),
) -> str:
    """Extract a bearer token from Authorization header or X-Transfer-Token."""
    if authorization:
        parts = authorization.split(" ", 1)
        if len(parts) == 2 and parts[0].lower() == "bearer" and parts[1].strip():
            return parts[1].strip()
    if x_transfer_token and x_transfer_token.strip():
        return x_transfer_token.strip()

    raise AppError(
        status_code=status.HTTP_401_UNAUTHORIZED,
        code="missing_authorization",
        message="Authorization bearer token is required.",
    )


def extract_optional_bearer_token(
    authorization: str | None = Header(default=None),
) -> str | None:
    if not authorization:
        return None
    parts = authorization.split(" ", 1)
    if len(parts) == 2 and parts[0].lower() == "bearer" and parts[1].strip():
        return parts[1].strip()
    return None


def get_storage(settings: Annotated[Settings, Depends(get_settings)]) -> StoragePort:
    """FastAPI dependency returning the configured private object storage adapter."""
    return get_storage_service(settings)


def get_authenticated_user(
    token: Annotated[str, Depends(extract_bearer_token)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> User:
    """Require a valid signed user session bearer token (sess1.*)."""
    return authenticate_user_token(db, settings, token)


def get_optional_authenticated_user(
    token: Annotated[str | None, Depends(extract_optional_bearer_token)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> User | None:
    if token is None or not token.startswith("sess1."):
        return None
    return authenticate_user_token(db, settings, token)


def get_authenticated_device(
    x_device_id: Annotated[uuid.UUID, Header()],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
    authorization: Annotated[str | None, Header()] = None,
    x_device_token: Annotated[str | None, Header()] = None,
) -> Device:
    """Require valid device credentials via X-Device-ID + Bearer (or X-Device-Token)."""
    raw_token = x_device_token.strip() if x_device_token else None
    if not raw_token and authorization:
        parts = authorization.split(" ", 1)
        if len(parts) == 2 and parts[0].lower() == "bearer" and parts[1].strip():
            raw_token = parts[1].strip()
    if not raw_token:
        raise AppError(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="missing_authorization",
            message="Device bearer token is required.",
        )
    return authenticate_device(db, settings, x_device_id, raw_token)
