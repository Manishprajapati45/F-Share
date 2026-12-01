import uuid
from datetime import UTC, datetime, timedelta

from fastapi.testclient import TestClient
from sqlalchemy.orm import Session, sessionmaker

from app.models.entities import Transfer


def test_create_inspect_and_revoke_transfer_flow(
    client: TestClient,
    db_session_factory: sessionmaker[Session],
) -> None:
    create_resp = client.post(
        "/api/v1/transfers",
        json={
            "sender_label": "Manish MacBook Air",
            "mode": "cloud",
            "ttl_hours": 12,
            "max_downloads": 3,
        },
    )
    assert create_resp.status_code == 201
    created = create_resp.json()
    transfer_id = created["transfer_id"]
    sender_token = created["sender_token"]
    recipient_token = created["recipient_token"]

    assert created["status"] == "created"
    assert sender_token != recipient_token
    assert len(sender_token) >= 32
    assert len(recipient_token) >= 32

    # Verify DB stores only hashes, never raw tokens
    with db_session_factory() as db:
        row = db.get(Transfer, uuid.UUID(transfer_id))
        assert row is not None
        assert row.sender_token_hash != sender_token
        assert row.recipient_token_hash != recipient_token

    # Unauthenticated UUID lookup must fail
    no_auth = client.get(f"/api/v1/transfers/{transfer_id}")
    assert no_auth.status_code == 401
    assert no_auth.json()["error"]["code"] == "missing_authorization"

    # Wrong token must fail
    bad_auth = client.get(
        f"/api/v1/transfers/{transfer_id}",
        headers={"Authorization": "Bearer wrong-token"},
    )
    assert bad_auth.status_code == 401
    assert bad_auth.json()["error"]["code"] == "invalid_transfer_token"

    # Recipient lookup succeeds with recipient role
    rec_resp = client.get(
        f"/api/v1/transfers/{transfer_id}",
        headers={"Authorization": f"Bearer {recipient_token}"},
    )
    assert rec_resp.status_code == 200
    assert rec_resp.json()["role"] == "recipient"
    assert rec_resp.json()["sender_label"] == "Manish MacBook Air"
    assert rec_resp.json()["events"][0]["event_type"] == "created"

    # Recipient cannot revoke
    rec_delete = client.delete(
        f"/api/v1/transfers/{transfer_id}",
        headers={"Authorization": f"Bearer {recipient_token}"},
    )
    assert rec_delete.status_code == 403
    assert rec_delete.json()["error"]["code"] == "sender_authorization_required"

    # Sender revokes successfully, blocking future lookups
    sender_delete = client.delete(
        f"/api/v1/transfers/{transfer_id}",
        headers={"Authorization": f"Bearer {sender_token}"},
    )
    assert sender_delete.status_code == 200
    assert sender_delete.json()["status"] == "revoked"

    after_revoke = client.get(
        f"/api/v1/transfers/{transfer_id}",
        headers={"Authorization": f"Bearer {recipient_token}"},
    )
    assert after_revoke.status_code == 410
    assert after_revoke.json()["error"]["code"] == "transfer_revoked"


def test_expired_transfer_is_blocked(
    client: TestClient,
    db_session_factory: sessionmaker[Session],
) -> None:
    create_resp = client.post("/api/v1/transfers", json={"sender_label": "Sender"})
    data = create_resp.json()
    transfer_id = uuid.UUID(data["transfer_id"])

    with db_session_factory() as db:
        row = db.get(Transfer, transfer_id)
        assert row is not None
        row.expires_at = datetime.now(UTC) - timedelta(minutes=5)
        db.commit()

    resp = client.get(
        f"/api/v1/transfers/{transfer_id}",
        headers={"Authorization": f"Bearer {data['recipient_token']}"},
    )
    assert resp.status_code == 410
    assert resp.json()["error"]["code"] == "transfer_expired"


def test_device_registration_and_authenticated_transfer(client: TestClient) -> None:
    reg_resp = client.post(
        "/api/v1/devices",
        json={"device_name": "Manish M5 Air", "platform": "macos"},
    )
    assert reg_resp.status_code == 201
    device = reg_resp.json()

    me_resp = client.get(
        "/api/v1/devices/me",
        headers={
            "X-Device-ID": device["device_id"],
            "Authorization": f"Bearer {device['device_token']}",
        },
    )
    assert me_resp.status_code == 200
    assert me_resp.json()["device_name"] == "Manish M5 Air"

    bad_me = client.get(
        "/api/v1/devices/me",
        headers={
            "X-Device-ID": device["device_id"],
            "Authorization": "Bearer tampered",
        },
    )
    assert bad_me.status_code == 401

    transfer_resp = client.post(
        "/api/v1/transfers",
        json={"sender_label": "Manish M5 Air"},
        headers={
            "X-Device-ID": device["device_id"],
            "Authorization": f"Bearer {device['device_token']}",
        },
    )
    assert transfer_resp.status_code == 201
