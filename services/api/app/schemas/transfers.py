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
    enable_short_code: bool = True
    password: str | None = Field(default=None, min_length=4, max_length=128)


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
    share_url: str
    short_code: str | None = None
    short_code_expires_at: datetime | None = None
    requires_password: bool = False


class ResolveShortCodeRequest(BaseModel):
    short_code: str = Field(min_length=4, max_length=16)


class ResolveShortCodeResponse(BaseModel):
    transfer_id: uuid.UUID
    recipient_token: str
    requires_password: bool
    expires_at: datetime


class RegisterFileItemRequest(BaseModel):
    filename: str = Field(min_length=1, max_length=255)
    size_bytes: int = Field(ge=1)
    mime_type: str = Field(default="application/octet-stream", min_length=1, max_length=255)
    sha256: str | None = Field(default=None, min_length=64, max_length=64)
    prefer_multipart: bool = False


class RegisterFilesRequest(BaseModel):
    files: list[RegisterFileItemRequest] = Field(min_length=1, max_length=25)


class MultipartPartResponse(BaseModel):
    part_number: int
    upload_url: str


class RegisteredFileInstruction(BaseModel):
    file_id: uuid.UUID
    original_name: str
    size_bytes: int
    mime_type: str
    strategy: Literal["single_put", "multipart"]
    upload_url: str | None = None
    upload_id: str | None = None
    part_size_bytes: int | None = None
    parts: list[MultipartPartResponse] | None = None


class RegisterFilesResponse(BaseModel):
    transfer_id: uuid.UUID
    status: str
    expires_in_seconds: int
    files: list[RegisteredFileInstruction]


class CompletedPartInput(BaseModel):
    part_number: int = Field(ge=1)
    etag: str = Field(min_length=1, max_length=255)


class CompleteFileInput(BaseModel):
    file_id: uuid.UUID
    sha256: str | None = Field(default=None, min_length=64, max_length=64)
    parts: list[CompletedPartInput] | None = None


class CompleteTransferRequest(BaseModel):
    files: list[CompleteFileInput] = Field(default_factory=list)


class TransferFileSummary(BaseModel):
    file_id: uuid.UUID
    original_name: str
    size_bytes: int
    mime_type: str
    sha256: str | None
    upload_status: str
    is_risky: bool = False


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
    file_count: int
    requires_password: bool
    password_verified: bool
    short_code: str | None = None
    short_code_expires_at: datetime | None = None
    expires_at: datetime
    created_at: datetime
    files: list[TransferFileSummary]
    events: list[TransferEventSummary]


class TransferDecisionResponse(BaseModel):
    transfer_id: uuid.UUID
    status: str


class DownloadFileAuthorization(BaseModel):
    file_id: uuid.UUID
    original_name: str
    size_bytes: int
    mime_type: str
    sha256: str | None
    is_risky: bool
    download_url: str


class DownloadAuthorizationResponse(BaseModel):
    transfer_id: uuid.UUID
    expires_in_seconds: int
    downloads_remaining: int
    files: list[DownloadFileAuthorization]


class TransferRevokeResponse(BaseModel):
    transfer_id: uuid.UUID
    status: str


class TransferProgressReportRequest(BaseModel):
    phase: Literal["uploading", "downloading", "verifying"]
    bytes_transferred: int = Field(ge=0)
    total_bytes: int = Field(ge=1)
    file_id: uuid.UUID | None = None


class TransferProgressReportResponse(BaseModel):
    transfer_id: uuid.UUID
    phase: str
    bytes_transferred: int
    total_bytes: int
    progress: float
