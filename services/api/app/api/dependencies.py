from typing import Annotated

from fastapi import Depends, Header, status

from app.core.config import Settings, get_settings
from app.core.errors import AppError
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


def get_storage(settings: Annotated[Settings, Depends(get_settings)]) -> StoragePort:
    """FastAPI dependency returning the configured private object storage adapter."""
    return get_storage_service(settings)
