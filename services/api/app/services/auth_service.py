import logging
import smtplib
import uuid
from datetime import UTC, datetime, timedelta
from email.message import EmailMessage

from fastapi import status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import Settings
from app.core.errors import AppError
from app.core.redis_store import ephemeral_store
from app.core.security import (
    create_user_session_token,
    generate_numeric_otp,
    hash_token,
    verify_token,
    verify_user_session_token,
)
from app.models.entities import Device, User

logger = logging.getLogger("fileshare.auth")


def _otp_key(email: str) -> str:
    return f"otp:{email.strip().lower()}"


def _send_otp_via_smtp(settings: Settings, recipient_email: str, otp_code: str) -> None:
    msg = EmailMessage()
    msg["Subject"] = "Your F-Share verification code"
    msg["From"] = settings.smtp_from_email
    msg["To"] = recipient_email
    msg.set_content(
        f"Your F-Share verification code is: {otp_code}\n\n"
        f"It expires in {settings.otp_ttl_seconds // 60} minutes.\n"
        "If you did not request this code, you can safely ignore this email."
    )
    try:
        with smtplib.SMTP(settings.smtp_host, settings.smtp_port, timeout=6) as server:
            server.ehlo()
            if server.has_extn("starttls"):
                server.starttls()
                server.ehlo()
            if settings.smtp_username and settings.smtp_password:
                server.login(settings.smtp_username, settings.smtp_password)
            server.send_message(msg)
    except Exception as exc:
        logger.exception("SMTP delivery failed for %s", recipient_email)
        raise AppError(
            status_code=status.HTTP_502_BAD_GATEWAY,
            code="otp_delivery_failed",
            message="Could not send verification email right now.",
        ) from exc


def request_email_otp(
    settings: Settings,
    email: str,
) -> tuple[str, int, str | None]:
    """Generate and store a 6-digit OTP for email verification."""
    normalized = email.strip().lower()
    otp_code = generate_numeric_otp(6)
    otp_hash = hash_token(f"{normalized}:{otp_code}", settings.token_pepper)
    ephemeral_store.set_json(
        _otp_key(normalized),
        {
            "hash": otp_hash,
            "attempts": 0,
        },
        ttl_seconds=settings.otp_ttl_seconds,
    )

    if settings.smtp_host:
        _send_otp_via_smtp(settings, normalized, otp_code)
        return "smtp", settings.otp_ttl_seconds, None

    if settings.app_env in {"development", "test"}:
        logger.info("DEV OTP for %s: %s", normalized, otp_code)
        return "dev_local", settings.otp_ttl_seconds, otp_code

    raise AppError(
        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        code="smtp_not_configured",
        message="Email verification provider is not configured on this server.",
    )


def verify_email_otp(
    db: Session,
    settings: Settings,
    *,
    email: str,
    otp_code: str,
    display_name: str | None = None,
    device: Device | None = None,
) -> tuple[User, str, datetime]:
    """Verify an email OTP, upsert verified User, and mint a signed session token."""
    normalized = email.strip().lower()
    key = _otp_key(normalized)
    record = ephemeral_store.get_json(key)
    if record is None:
        raise AppError(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="otp_expired_or_missing",
            message="Verification code expired or was never requested.",
        )

    attempts = int(record.get("attempts", 0))
    if attempts >= settings.otp_max_attempts:
        ephemeral_store.delete(key)
        raise AppError(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            code="otp_locked",
            message="Too many invalid verification codes. Request a new code.",
        )

    cleaned_otp = otp_code.strip()
    expected_hash = str(record.get("hash", ""))
    if not verify_token(f"{normalized}:{cleaned_otp}", expected_hash, settings.token_pepper):
        remaining_ttl = max(30, ephemeral_store.get_ttl_remaining(key))
        ephemeral_store.set_json(
            key,
            {"hash": expected_hash, "attempts": attempts + 1},
            ttl_seconds=remaining_ttl,
        )
        raise AppError(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="invalid_otp",
            message="Invalid email verification code.",
        )

    ephemeral_store.delete(key)

    now = datetime.now(UTC)
    user = db.execute(select(User).where(User.email == normalized)).scalar_one_or_none()
    if user is None:
        fallback_name = normalized.split("@", 1)[0][:120] or "F-Share User"
        user = User(
            email=normalized,
            display_name=(display_name.strip() if display_name else fallback_name),
            email_verified_at=now,
        )
        db.add(user)
        db.flush()
    else:
        user.email_verified_at = now
        if display_name and display_name.strip():
            user.display_name = display_name.strip()

    if device is not None:
        device.user_id = user.id
        device.last_seen_at = now

    db.commit()
    db.refresh(user)

    expires_at = now + timedelta(hours=settings.session_token_ttl_hours)
    access_token = create_user_session_token(
        user_id=user.id,
        email=normalized,
        expires_at_epoch=int(expires_at.timestamp()),
        secret_key=settings.secret_key,
        device_id=device.id if device is not None else None,
    )
    return user, access_token, expires_at


def authenticate_user_token(
    db: Session,
    settings: Settings,
    raw_token: str,
) -> User:
    """Validate a signed user session bearer token and return the verified User."""
    claims = verify_user_session_token(raw_token=raw_token, secret_key=settings.secret_key)
    if claims is None:
        raise AppError(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="invalid_user_session",
            message="Valid user authentication token is required.",
        )
    try:
        user_id = uuid.UUID(str(claims["uid"]))
    except ValueError as exc:
        raise AppError(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="invalid_user_session",
            message="Invalid user session claims.",
        ) from exc

    user = db.get(User, user_id)
    if user is None or user.email != claims.get("email"):
        raise AppError(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="invalid_user_session",
            message="User session is no longer valid.",
        )
    return user
