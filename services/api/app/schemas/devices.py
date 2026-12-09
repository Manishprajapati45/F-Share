import re
import uuid
from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field, field_validator

PlatformType = Literal["macos", "android", "ios", "windows", "linux", "web", "other"]
_FP_RE = re.compile(r"^[0-9a-fA-F]{64}$")


def _normalize_fingerprint(value: str | None) -> str | None:
    if value is None:
        return None
    cleaned = value.strip().lower()
    if not cleaned:
        return None
    if not _FP_RE.match(cleaned):
        raise ValueError("tls_fingerprint must be a 64-character SHA-256 hex digest.")
    return cleaned


class DeviceCreateRequest(BaseModel):
    device_name: str = Field(min_length=1, max_length=120)
    platform: PlatformType
    tls_fingerprint: str | None = Field(default=None, max_length=64)
    app_version: str | None = Field(default=None, max_length=32)

    @field_validator("tls_fingerprint")
    @classmethod
    def validate_fp(cls, value: str | None) -> str | None:
        return _normalize_fingerprint(value)


class DeviceUpdateRequest(BaseModel):
    device_name: str | None = Field(default=None, min_length=1, max_length=120)
    tls_fingerprint: str | None = Field(default=None, max_length=64)
    app_version: str | None = Field(default=None, max_length=32)

    @field_validator("tls_fingerprint")
    @classmethod
    def validate_fp(cls, value: str | None) -> str | None:
        return _normalize_fingerprint(value)


class DeviceCreateResponse(BaseModel):
    device_id: uuid.UUID
    device_name: str
    platform: str
    device_token: str
    tls_fingerprint: str | None = None
    app_version: str | None = None
    user_id: uuid.UUID | None = None
    last_seen_at: datetime
    created_at: datetime


class DeviceResponse(BaseModel):
    device_id: uuid.UUID
    device_name: str
    platform: str
    tls_fingerprint: str | None = None
    app_version: str | None = None
    user_id: uuid.UUID | None = None
    is_online: bool = False
    last_seen_at: datetime
    created_at: datetime


class DeviceHeartbeatResponse(BaseModel):
    device_id: uuid.UUID
    is_online: bool
    ttl_seconds: int
    last_seen_at: datetime


class PairingRequestResponse(BaseModel):
    pairing_id: uuid.UUID
    pairing_code: str
    expires_at: datetime
    status: str


class PairingConfirmRequest(BaseModel):
    pairing_code: str = Field(min_length=4, max_length=16)


class PairedDeviceSummary(BaseModel):
    pairing_id: uuid.UUID
    peer_device_id: uuid.UUID
    device_name: str
    platform: str
    tls_fingerprint: str | None = None
    is_online: bool = False
    paired_at: datetime | None = None
    last_seen_at: datetime


class PairingListResponse(BaseModel):
    pairings: list[PairedDeviceSummary]
