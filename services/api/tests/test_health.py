from fastapi.testclient import TestClient

from app.core.config import Settings


def test_root_and_v1_health_endpoints(
    client: TestClient,
    test_settings: Settings,
) -> None:
    for path in ("/health", "/api/v1/health"):
        response = client.get(path)
        assert response.status_code == 200
        body = response.json()
        assert body["status"] == "ok"
        assert body["service"] == test_settings.app_name
        assert body["environment"] == "test"
        assert body["database"] == "ok"
        assert "timestamp" in body

        assert response.headers["X-Content-Type-Options"] == "nosniff"
        assert response.headers["X-Frame-Options"] == "DENY"
        assert response.headers["Referrer-Policy"] == "no-referrer"
        assert response.headers["X-Request-ID"]


def test_request_id_propagation_and_sanitization(client: TestClient) -> None:
    valid_resp = client.get("/health", headers={"X-Request-ID": "req-abc_123"})
    assert valid_resp.headers["X-Request-ID"] == "req-abc_123"

    invalid_resp = client.get("/health", headers={"X-Request-ID": "bad\nheader value!!"})
    assert invalid_resp.headers["X-Request-ID"] != "bad\nheader value!!"
    assert len(invalid_resp.headers["X-Request-ID"]) >= 16
