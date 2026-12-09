import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, Header, Request
from sqlalchemy.orm import Session

from app.api.dependencies import get_authenticated_user
from app.core.config import Settings, get_settings
from app.core.rate_limit import rate_limiter
from app.db.session import get_db
from app.models.entities import Device, User
from app.schemas.auth import (
    OtpRequestPayload,
    OtpRequestResponse,
    OtpVerifyPayload,
    OtpVerifyResponse,
    UserProfileResponse,
)
from app.services.auth_service import request_email_otp, verify_email_otp
from app.services.device_service import authenticate_device

router = APIRouter(prefix="/auth", tags=["auth"])


@router.post(
    "/otp/request",
    response_model=OtpRequestResponse,
    summary="Request an email OTP verification code",
)
def post_otp_request(
    request: Request,
    payload: OtpRequestPayload,
    settings: Annotated[Settings, Depends(get_settings)],
) -> OtpRequestResponse:
    client_ip = request.client.host if request.client else "unknown"
    rate_limiter.check(
        f"otp_request:{client_ip}:{payload.email}",
        max_requests=settings.otp_request_rate_limit,
        window_seconds=60,
    )
    delivery, expires_in, dev_otp = request_email_otp(settings, payload.email)
    return OtpRequestResponse(
        email=payload.email,
        expires_in_seconds=expires_in,
        delivery=delivery,
        dev_otp=dev_otp,
    )


@router.post(
    "/otp/verify",
    response_model=OtpVerifyResponse,
    summary="Verify an email OTP code and obtain a session token",
)
def post_otp_verify(
    payload: OtpVerifyPayload,
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
    x_device_id: Annotated[uuid.UUID | None, Header()] = None,
    x_device_token: Annotated[str | None, Header()] = None,
) -> OtpVerifyResponse:
    linked_device: Device | None = None
    if x_device_id is not None and x_device_token:
        linked_device = authenticate_device(
            db,
            settings,
            x_device_id,
            x_device_token.strip(),
        )

    user, token, expires_at = verify_email_otp(
        db,
        settings,
        email=payload.email,
        otp_code=payload.otp,
        display_name=payload.display_name,
        device=linked_device,
    )
    return OtpVerifyResponse(
        access_token=token,
        expires_at=expires_at,
        user=UserProfileResponse(
            user_id=user.id,
            email=user.email or payload.email,
            display_name=user.display_name,
            email_verified_at=user.email_verified_at,
            created_at=user.created_at,
        ),
    )


@router.get(
    "/me",
    response_model=UserProfileResponse,
    summary="Return the authenticated verified user profile",
)
def get_auth_me(
    user: Annotated[User, Depends(get_authenticated_user)],
) -> UserProfileResponse:
    return UserProfileResponse(
        user_id=user.id,
        email=user.email or "",
        display_name=user.display_name,
        email_verified_at=user.email_verified_at,
        created_at=user.created_at,
    )
