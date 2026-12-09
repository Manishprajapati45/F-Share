import re
import uuid
from datetime import datetime
from typing import Any, Literal

from pydantic import BaseModel, Field, field_validator

from app.core.filename_utils import sanitize_relative_path

TransferModeType = Literal["cloud", "hybrid"]
_EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


def normalize_optional_email(value: str | None) -> str | None:
    """Normalize and validate an optional email address."""
    if value is None:
        return None
    normalized = value.strip().lower()
    if not normalized:
        return None
    if len(normalized) > 255 or not _EMAIL_RE.match(normalized):
        raise ValueError("Enter a valid email address (for example name@gmail.com).")
    return normalized


class TransferCreateRequest(BaseModel):
    sender_label: str = Field(default="Guest Device", min_length=1, max_length=120)
    mode: TransferModeType = "cloud"
    ttl_hours: int = Field(default=24, ge=1, le=168)
    max_downloads: int = Field(default=5, ge=1, le=100)
    enable_short_code: bool = True
    password: str | None = Field(default=None, min_length=4, max_length=128)
    sender_email: str | None = Field(default=None, max_length=255)
    recipient_email: str | None = Field(default=None, max_length=255)

    @field_validator("sender_email", "recipient_email")
    @classmethod
    def validate_optional_emails(cls, value: str | None) -> str | None:
        return normalize_optional_email(value)


class TransferCreateResponse(BaseModel):
    transfer_id: uuid.UUID
    sender_label: str
    sender_email: str | None = None
    recipient_email: str | None = None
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
    relative_path: str | None = Field(default=None, max_length=512)
    size_bytes: int = Field(ge=1)
    mime_type: str = Field(default="application/octet-stream", min_length=1, max_length=255)
    sha256: str | None = Field(default=None, min_length=64, max_length=64)
    prefer_multipart: bool = False

    @field_validator("relative_path")
    @classmethod
    def validate_relative_path(cls, value: str | None) -> str | None:
        return sanitize_relative_path(value)


class RegisterFilesRequest(BaseModel):
    files: list[RegisterFileItemRequest] = Field(min_length=1, max_length=25)


class MultipartPartResponse(BaseModel):
    part_number: int
    upload_url: str


class RegisteredFileInstruction(BaseModel):
    file_id: uuid.UUID
    original_name: str
    relative_path: str | None = None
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
    relative_path: str | None = None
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
    sender_email: str | None = None
    recipient_email: str | None = None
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
    relative_path: str | None = None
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


class EmailInboxItemFile(BaseModel):
    file_id: uuid.UUID
    original_name: str
    relative_path: str | None = None
    size_bytes: int
    mime_type: str
    is_risky: bool = False


class EmailInboxTransferItem(BaseModel):
    transfer_id: uuid.UUID
    sender_label: str
    sender_email: str | None = None
    recipient_email: str
    status: str
    file_count: int
    total_bytes: int
    requires_password: bool
    recipient_token: str
    expires_at: datetime
    created_at: datetime
    files: list[EmailInboxItemFile]


class EmailInboxResponse(BaseModel):
    email: str
    transfers: list[EmailInboxTransferItem]


class RecordUploadPartRequest(BaseModel):
    part_number: int = Field(ge=1)
    etag: str = Field(min_length=1, max_length=255)
    size_bytes: int = Field(default=0, ge=0)


class RecordedPartSummary(BaseModel):
    part_number: int
    etag: str
    size_bytes: int


class ResumeFileStateResponse(BaseModel):
    file_id: uuid.UUID
    original_name: str
    relative_path: str | None = None
    size_bytes: int
    strategy: Literal["single_put", "multipart"]
    upload_status: str
    upload_id: str | None = None
    part_size_bytes: int | None = None
    completed_parts: list[RecordedPartSummary]
    remaining_parts: list[MultipartPartResponse]
    single_upload_url: str | None = None


class TransferResumeStateResponse(BaseModel):
    transfer_id: uuid.UUID
    status: str
    expires_in_seconds: int
    files: list[ResumeFileStateResponse]


class TransferHistoryItem(BaseModel):
    transfer_id: uuid.UUID
    direction: Literal["sent", "received"]
    sender_label: str
    sender_email: str | None = None
    recipient_email: str | None = None
    mode: str
    status: str
    file_count: int
    total_bytes: int
    download_count: int
    max_downloads: int
    expires_at: datetime
    created_at: datetime


class TransferHistoryResponse(BaseModel):
    transfers: list[TransferHistoryItem]
