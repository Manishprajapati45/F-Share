from fastapi import status
from fastapi.testclient import TestClient
from pydantic import BaseModel

from app.core.config import Settings
from app.core.errors import AppError
from app.main import create_app


class _SamplePayload(BaseModel):
    count: int


def test_not_found_returns_structured_error_envelope() -> None:
    client = TestClient(create_app(Settings(app_env="test")))
    resp = client.get("/api/v1/does-not-exist")
    assert resp.status_code == 404
    assert resp.json() == {
        "error": {
            "code": "not_found",
            "message": "Not Found",
            "details": {},
        }
    }


def test_app_error_and_validation_error_envelopes() -> None:
    app = create_app(Settings(app_env="test"))

    @app.get("/_test/domain-error")
    async def domain_error_route() -> None:
        raise AppError(
            status_code=status.HTTP_403_FORBIDDEN,
            code="token_expired",
            message="Transfer token has expired.",
            details={"transfer_id": "demo"},
        )

    @app.post("/_test/validate")
    async def validate_route(payload: _SamplePayload) -> dict[str, int]:
        return {"count": payload.count}

    @app.get("/_test/crash")
    async def crash_route() -> None:
        raise RuntimeError("sensitive internal connection string")

    client = TestClient(app, raise_server_exceptions=False)

    err_resp = client.get("/_test/domain-error")
    assert err_resp.status_code == 403
    assert err_resp.json() == {
        "error": {
            "code": "token_expired",
            "message": "Transfer token has expired.",
            "details": {"transfer_id": "demo"},
        }
    }

    val_resp = client.post("/_test/validate", json={"count": "not-an-int"})
    assert val_resp.status_code == 422
    val_body = val_resp.json()
    assert val_body["error"]["code"] == "validation_error"
    assert len(val_body["error"]["details"]["fields"]) == 1

    crash_resp = client.get("/_test/crash")
    assert crash_resp.status_code == 500
    assert crash_resp.json() == {
        "error": {
            "code": "internal_error",
            "message": "An unexpected internal error occurred.",
            "details": {},
        }
    }
    assert "sensitive internal connection string" not in crash_resp.text
