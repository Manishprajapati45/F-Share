import uuid
from datetime import datetime
from typing import Any, Literal

from pydantic import BaseModel, Field

TransferModeType = Literal["cloud", "hybrid"]


class TransferCreateRequest(BaseModel):
    sender_label: str = Field(default="Guest Device", min_length=1, max_length=120)
    mode: TransferModeType = "cloud"
    ttl_hours: int = Field(default=24, ge=1, le=168)
    max_downloads: int = Field(default=5, ge=1, le=100)


class TransferCreateResponse(BaseModel):
    transfer_id: uuid.UUID
    sender_label: str
    mode: str
    status: str
    max_downloads: int
    expires_at: datetime
    created_at: datetime
    sender_token: str
    recipient_token: str


class TransferFileSummary(BaseModel):
    file_id: uuid.UUID
    original_name: str
    size_bytes: int
    mime_type: str
    sha256: str | None
    upload_status: str


class TransferEventSummary(BaseModel):
    event_type: str
    safe_metadata: dict[str, Any]
    created_at: datetime


class TransferDetailsResponse(BaseModel):
    transfer_id: uuid.UUID
    role: Literal["sender", "recipient"]
    sender_label: str
    mode: str
    status: str
    max_downloads: int
    download_count: int
    expires_at: datetime
    created_at: datetime
    files: list[TransferFileSummary]
    events: list[TransferEventSummary]


class TransferRevokeResponse(BaseModel):
    transfer_id: uuid.UUID
    status: str
