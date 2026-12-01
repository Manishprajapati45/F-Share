from datetime import datetime

from pydantic import BaseModel


class HealthResponse(BaseModel):
    """Non-sensitive service health status response."""

    status: str
    service: str
    version: str
    environment: str
    database: str
    timestamp: datetime
