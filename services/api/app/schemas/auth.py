import uuid
from datetime import datetime

from pydantic import BaseModel, Field, field_validator

from app.schemas.transfers import normalize_optional_email


class OtpRequestPayload(BaseModel):
    email: str = Field(min_length=3, max_length=255)
    display_name: str | None = Field(default=None, min_length=1, max_length=120)

    @field_validator("email")
    @classmethod
    def validate_email(cls, value: str) -> str:
        normalized = normalize_optional_email(value)
        if normalized is None:
            raise ValueError("Enter a valid email address.")
        return normalized


class OtpRequestResponse(BaseModel):
    email: str
    expires_in_seconds: int
    delivery: str
    dev_otp: str | None = None


class OtpVerifyPayload(BaseModel):
    email: str = Field(min_length=3, max_length=255)
    otp: str = Field(min_length=4, max_length=12)
    display_name: str | None = Field(default=None, min_length=1, max_length=120)

    @field_validator("email")
    @classmethod
    def validate_email(cls, value: str) -> str:
        normalized = normalize_optional_email(value)
        if normalized is None:
            raise ValueError("Enter a valid email address.")
        return normalized


class UserProfileResponse(BaseModel):
    user_id: uuid.UUID
    email: str
    display_name: str
    email_verified_at: datetime | None
    created_at: datetime


class OtpVerifyResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    expires_at: datetime
    user: UserProfileResponse
