from functools import lru_cache
from pathlib import Path
from typing import Annotated, Literal

from pydantic import Field, field_validator, model_validator
from pydantic_settings import BaseSettings, NoDecode, SettingsConfigDict


def _resolve_env_file() -> str:
    for parent in Path(__file__).resolve().parents:
        candidate = parent / ".env"
        if candidate.is_file():
            return str(candidate)
    return ".env"


class Settings(BaseSettings):
    """Application settings loaded from environment variables or root .env."""

    model_config = SettingsConfigDict(
        env_file=_resolve_env_file(),
        env_file_encoding="utf-8",
        extra="ignore",
    )

    app_name: str = "FileShare API"
    app_version: str = "0.1.0"
    app_env: Literal["development", "test", "staging", "production"] = "development"
    api_host: str = "0.0.0.0"
    api_port: int = 8000
    api_v1_prefix: str = "/api/v1"

    cors_origins: Annotated[list[str], NoDecode] = Field(
        default_factory=lambda: ["http://localhost:3000", "http://localhost:8080"]
    )

    # Secrets (never hardcoded for production; fail fast in staging/production)
    secret_key: str = "dev-only-insecure-secret-override-in-env"
    token_pepper: str = "dev-only-insecure-pepper-override-in-env"

    # Transfer limits
    public_share_base_url: str = "http://localhost:8000"
    max_file_size_bytes: int = 2 * 1024 * 1024 * 1024  # 2 GiB
    max_files_per_transfer: int = 25
    default_transfer_ttl_hours: int = 24
    short_code_ttl_minutes: int = 30
    max_password_attempts: int = 5
    create_transfer_rate_limit: int = 30
    resolve_code_rate_limit: int = 10
    inbox_lookup_rate_limit: int = 60
    otp_request_rate_limit: int = 5
    otp_ttl_seconds: int = 600
    otp_max_attempts: int = 5
    session_token_ttl_hours: int = 168
    pairing_ttl_minutes: int = 10
    presence_ttl_seconds: int = 60
    cleanup_interval_seconds: int = 300
    presigned_url_ttl_seconds: int = 900
    multipart_threshold_bytes: int = 16 * 1024 * 1024  # 16 MiB
    multipart_chunk_size_bytes: int = 8 * 1024 * 1024  # 8 MiB

    # Database, Redis & Storage URLs
    database_url: str = "postgresql+psycopg://localhost:5432/fileshare"
    redis_url: str | None = None
    smtp_host: str | None = None
    smtp_port: int = 587
    smtp_username: str | None = None
    smtp_password: str | None = None
    smtp_from_email: str = "noreply@fshare.local"
    s3_endpoint_url: str = "http://localhost:9000"
    s3_public_endpoint_url: str | None = None
    s3_region: str = "us-east-1"
    s3_bucket_name: str = "fileshare-private"
    s3_access_key: str = ""
    s3_secret_key: str = ""
    s3_use_ssl: bool = False

    @field_validator("cors_origins", mode="before")
    @classmethod
    def parse_cors_origins(cls, value: str | list[str]) -> list[str]:
        if isinstance(value, str):
            return [origin.strip() for origin in value.split(",") if origin.strip()]
        return value

    @model_validator(mode="after")
    def validate_production_safety(self) -> "Settings":
        if self.app_env in {"staging", "production"}:
            insecure_markers = ("CHANGE_ME", "dev-only-insecure")
            for field_name in ("secret_key", "token_pepper"):
                val = getattr(self, field_name)
                if not val or any(marker in val for marker in insecure_markers) or len(val) < 24:
                    raise ValueError(
                        f"{field_name} must be configured with a strong secret in {self.app_env}"
                    )
        return self


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    """Return cached settings instance."""
    return Settings()
