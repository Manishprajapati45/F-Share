import uuid
from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field

PlatformType = Literal["macos", "android", "ios", "windows", "linux", "web", "other"]


class DeviceCreateRequest(BaseModel):
    device_name: str = Field(min_length=1, max_length=120)
    platform: PlatformType


class DeviceCreateResponse(BaseModel):
    device_id: uuid.UUID
    device_name: str
    platform: str
    device_token: str
    last_seen_at: datetime
    created_at: datetime


class DeviceResponse(BaseModel):
    device_id: uuid.UUID
    device_name: str
    platform: str
    last_seen_at: datetime
    created_at: datetime
