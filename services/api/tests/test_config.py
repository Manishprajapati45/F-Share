import pytest
from pydantic import ValidationError

from app.core.config import Settings
from app.main import create_app


def test_cors_origins_csv_parsing() -> None:
    settings = Settings(
        app_env="test",
        cors_origins="https://app.example.com, https://share.example.com",
    )
    assert settings.cors_origins == [
        "https://app.example.com",
        "https://share.example.com",
    ]


def test_production_rejects_placeholder_secrets() -> None:
    with pytest.raises(ValidationError):
        Settings(
            app_env="production",
            secret_key="CHANGE_ME_TO_A_LONG_RANDOM_SECRET",
            token_pepper="a" * 32,
        )


def test_production_disables_openapi_ui_routes() -> None:
    settings = Settings(
        app_env="production",
        secret_key="prod-secret-key-with-plenty-of-entropy-12345",
        token_pepper="prod-pepper-value-with-plenty-of-entropy-12345",
    )
    app = create_app(settings)
    assert app.docs_url is None
    assert app.redoc_url is None
