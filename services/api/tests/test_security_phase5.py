import uuid

from fastapi.testclient import TestClient
from sqlalchemy.orm import Session, sessionmaker

from app.models.entities import TransferFile
from tests.conftest import FakeObjectStorage


def _authenticate_email(client: TestClient, email: str) -> str:
    otp_req = client.post("/api/v1/auth/otp/request", json={"email": email})
    assert otp_req.status_code == 200
    otp = otp_req.json()["dev_otp"]
    verify = client.post(
        "/api/v1/auth/otp/verify",
        json={"email": email, "otp": otp, "display_name": email.split("@")[0]},
    )
    assert verify.status_code == 200
    return verify.json()["access_token"]


def _create_ready_transfer(
    client: TestClient,
    db_session_factory: sessionmaker[Session],
    fake_storage: FakeObjectStorage,
    *,
    password: str | None = None,
    max_downloads: int = 5,
    recipient_email: str | None = None,
) -> dict:
    payload = b"phase5 security test payload"
    resp = client.post(
        "/api/v1/transfers",
        json={
            "sender_label": "Phase5 Mac",
            "max_downloads": max_downloads,
            "password": password,
            "recipient_email": recipient_email,
            "enable_short_code": True,
        },
    )
    assert resp.status_code == 201, resp.text
    created = resp.json()
    tid = created["transfer_id"]
    snd = created["sender_token"]

    reg = client.post(
        f"/api/v1/transfers/{tid}/files",
        headers={"Authorization": f"Bearer {snd}"},
        json={"files": [{"filename": "doc.txt", "size_bytes": len(payload)}]},
    )
    assert reg.status_code == 201, reg.text
    fid = uuid.UUID(reg.json()["files"][0]["file_id"])
    with db_session_factory() as db:
        row = db.get(TransferFile, fid)
        assert row is not None
        fake_storage.objects[row.object_key] = payload

    comp = client.post(
        f"/api/v1/transfers/{tid}/complete",
        headers={"Authorization": f"Bearer {snd}"},
        json={"files": []},
    )
    assert comp.status_code == 200, comp.text
    return created


def test_security_headers_and_request_id(client: TestClient) -> None:
    res = client.get("/health")
    assert res.status_code == 200
    assert res.headers.get("X-Content-Type-Options") == "nosniff"
    assert res.headers.get("X-Frame-Options") == "DENY"
    assert res.headers.get("X-Request-ID")


def test_path_traversal_relative_path_matrix_rejected(client: TestClient) -> None:
    created = client.post("/api/v1/transfers", json={"sender_label": "Sec Test"}).json()
    tid = created["transfer_id"]
    snd = created["sender_token"]

    bad_paths = [
        "../../etc/passwd",
        "/etc/shadow",
        "subdir/../../../secret.txt",
        r"C:\Windows\System32\cmd.exe",
        r"\\server\share\file.txt",
        "folder/\x00hidden.txt",
    ]
    for bad in bad_paths:
        resp = client.post(
            f"/api/v1/transfers/{tid}/files",
            headers={"Authorization": f"Bearer {snd}"},
            json={
                "files": [
                    {
                        "filename": "safe.txt",
                        "relative_path": bad,
                        "size_bytes": 128,
                    }
                ]
            },
        )
        assert resp.status_code == 422, f"Expected 422 for {bad!r}, got {resp.status_code}"


def test_password_bruteforce_lockout_blocks_subsequent_valid_password(
    client: TestClient,
    db_session_factory: sessionmaker[Session],
    fake_storage: FakeObjectStorage,
) -> None:
    created = _create_ready_transfer(
        client,
        db_session_factory,
        fake_storage,
        password="CorrectHorseBattery",
    )
    tid = created["transfer_id"]
    rec = created["recipient_token"]

    for attempt in range(5):
        bad = client.post(
            f"/api/v1/transfers/{tid}/accept",
            headers={
                "Authorization": f"Bearer {rec}",
                "X-Transfer-Password": f"WrongPass{attempt}",
            },
        )
        assert bad.status_code in (401, 403, 429)

    locked = client.post(
        f"/api/v1/transfers/{tid}/accept",
        headers={
            "Authorization": f"Bearer {rec}",
            "X-Transfer-Password": "CorrectHorseBattery",
        },
    )
    assert locked.status_code in (403, 423, 429)
    assert locked.json()["error"]["code"] == "transfer_password_locked"


def test_download_limit_enforced_strictly(
    client: TestClient,
    db_session_factory: sessionmaker[Session],
    fake_storage: FakeObjectStorage,
) -> None:
    created = _create_ready_transfer(
        client,
        db_session_factory,
        fake_storage,
        max_downloads=1,
    )
    tid = created["transfer_id"]
    rec = created["recipient_token"]

    accept = client.post(
        f"/api/v1/transfers/{tid}/accept",
        headers={"Authorization": f"Bearer {rec}"},
    )
    assert accept.status_code == 200

    first_auth = client.post(
        f"/api/v1/transfers/{tid}/download-authorizations",
        headers={"Authorization": f"Bearer {rec}"},
    )
    assert first_auth.status_code == 200

    second_auth = client.post(
        f"/api/v1/transfers/{tid}/download-authorizations",
        headers={"Authorization": f"Bearer {rec}"},
    )
    assert second_auth.status_code in (403, 410, 429)
    assert second_auth.json()["error"]["code"] == "download_limit_reached"


def test_inbox_cross_user_isolation(client: TestClient) -> None:
    unauth = client.get("/api/v1/transfers/inbox?email=alice@gmail.com")
    assert unauth.status_code == 401

    alice_token = _authenticate_email(client, "alice@gmail.com")
    cross = client.get(
        "/api/v1/transfers/inbox?email=bob@gmail.com",
        headers={"Authorization": f"Bearer {alice_token}"},
    )
    assert cross.status_code == 403


def test_device_token_validation_blocks_forged_credentials(client: TestClient) -> None:
    dev = client.post(
        "/api/v1/devices",
        json={"device_name": "Trusted Device", "platform": "android"},
    ).json()

    foraged_headers = {
        "X-Device-ID": dev["device_id"],
        "Authorization": "Bearer wrong-forged-token",
    }
    assert client.post("/api/v1/devices/heartbeat", headers=foraged_headers).status_code == 401
    assert (
        client.patch(
            "/api/v1/devices/me",
            headers=foraged_headers,
            json={"device_name": "Hijacked"},
        ).status_code
        == 401
    )
    assert client.get("/api/v1/pairings", headers=foraged_headers).status_code == 401
