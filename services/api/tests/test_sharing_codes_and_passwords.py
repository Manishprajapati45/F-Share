import uuid
from datetime import UTC, datetime, timedelta

from fastapi.testclient import TestClient
from sqlalchemy.orm import Session, sessionmaker

from app.models.entities import Transfer, TransferFile
from tests.conftest import FakeObjectStorage


def _upload_sample_file(
    client: TestClient,
    db_session_factory: sessionmaker[Session],
    fake_storage: FakeObjectStorage,
    *,
    password: str | None = None,
) -> dict:
    payload = b"phase 6 secret file bytes"
    create_resp = client.post(
        "/api/v1/transfers",
        json={
            "sender_label": "Phase 6 Sender",
            "enable_short_code": True,
            "password": password,
        },
    )
    assert create_resp.status_code == 201, create_resp.text
    created = create_resp.json()
    tid = created["transfer_id"]
    snd = created["sender_token"]

    reg = client.post(
        f"/api/v1/transfers/{tid}/files",
        headers={"Authorization": f"Bearer {snd}"},
        json={"files": [{"filename": "secret_notes.pdf", "size_bytes": len(payload)}]},
    ).json()
    file_id = uuid.UUID(reg["files"][0]["file_id"])
    with db_session_factory() as db:
        row = db.get(TransferFile, file_id)
        assert row is not None
        fake_storage.objects[row.object_key] = payload

    comp = client.post(
        f"/api/v1/transfers/{tid}/complete",
        headers={"Authorization": f"Bearer {snd}"},
        json={"files": []},
    )
    assert comp.status_code == 200
    return created


def test_short_code_resolve_and_revocation_invalidation(
    client: TestClient,
    db_session_factory: sessionmaker[Session],
    fake_storage: FakeObjectStorage,
) -> None:
    created = _upload_sample_file(client, db_session_factory, fake_storage)
    code = created["short_code"]
    assert code is not None and len(code) == 6

    # Formatted lowercase with dash should normalize and resolve
    formatted_code = f"{code[:3].lower()}-{code[3:].lower()}"
    res = client.post("/api/v1/transfers/resolve-code", json={"short_code": formatted_code})
    assert res.status_code == 200
    claim_token = res.json()["recipient_token"]
    assert claim_token.startswith("claim1.")

    # Claim token inspects and accepts
    tid = created["transfer_id"]
    details = client.get(
        f"/api/v1/transfers/{tid}",
        headers={"Authorization": f"Bearer {claim_token}"},
    )
    assert details.status_code == 200
    assert details.json()["files"][0]["original_name"] == "secret_notes.pdf"

    # Revoking transfer immediately invalidates the minted claim token
    rev = client.delete(
        f"/api/v1/transfers/{tid}",
        headers={"Authorization": f"Bearer {created['sender_token']}"},
    )
    assert rev.status_code == 200

    after_rev = client.get(
        f"/api/v1/transfers/{tid}",
        headers={"Authorization": f"Bearer {claim_token}"},
    )
    assert after_rev.status_code == 401


def test_short_code_rate_limit_and_expiry(
    client: TestClient,
    db_session_factory: sessionmaker[Session],
    fake_storage: FakeObjectStorage,
) -> None:
    created = _upload_sample_file(client, db_session_factory, fake_storage)
    tid = uuid.UUID(created["transfer_id"])
    code = created["short_code"]

    with db_session_factory() as db:
        row = db.get(Transfer, tid)
        assert row is not None
        row.short_code_expires_at = datetime.now(UTC) - timedelta(minutes=1)
        db.commit()

    exp_resp = client.post("/api/v1/transfers/resolve-code", json={"short_code": code})
    assert exp_resp.status_code == 410
    assert exp_resp.json()["error"]["code"] == "short_code_expired"

    # Trigger rate limit (default 10/min in test settings -> 11th hits 429)
    for _ in range(9):
        client.post("/api/v1/transfers/resolve-code", json={"short_code": "AAAAAA"})
    limited = client.post("/api/v1/transfers/resolve-code", json={"short_code": "AAAAAA"})
    assert limited.status_code == 429
    assert limited.json()["error"]["code"] == "rate_limit_exceeded"


def test_password_protected_transfer_hides_files_and_locks_out(
    client: TestClient,
    db_session_factory: sessionmaker[Session],
    fake_storage: FakeObjectStorage,
) -> None:
    created = _upload_sample_file(
        client, db_session_factory, fake_storage, password="correct-horse-battery"
    )
    tid = created["transfer_id"]
    rec = created["recipient_token"]

    # Without password: files hidden
    locked_view = client.get(
        f"/api/v1/transfers/{tid}",
        headers={"Authorization": f"Bearer {rec}"},
    )
    assert locked_view.status_code == 200
    body = locked_view.json()
    assert body["requires_password"] is True
    assert body["password_verified"] is False
    assert body["file_count"] == 1
    assert body["files"] == []

    # Accept without password fails
    no_pw_accept = client.post(
        f"/api/v1/transfers/{tid}/accept",
        headers={"Authorization": f"Bearer {rec}"},
    )
    assert no_pw_accept.status_code == 403
    assert no_pw_accept.json()["error"]["code"] == "password_required"

    # Correct password unlocks view, accept, and download authorization
    unlocked_view = client.get(
        f"/api/v1/transfers/{tid}",
        headers={
            "Authorization": f"Bearer {rec}",
            "X-Transfer-Password": "correct-horse-battery",
        },
    )
    assert unlocked_view.status_code == 200
    assert unlocked_view.json()["password_verified"] is True
    assert unlocked_view.json()["files"][0]["original_name"] == "secret_notes.pdf"

    acc = client.post(
        f"/api/v1/transfers/{tid}/accept",
        headers={
            "Authorization": f"Bearer {rec}",
            "X-Transfer-Password": "correct-horse-battery",
        },
    )
    assert acc.status_code == 200

    dl = client.post(
        f"/api/v1/transfers/{tid}/download-authorizations",
        headers={
            "Authorization": f"Bearer {rec}",
            "X-Transfer-Password": "correct-horse-battery",
        },
    )
    assert dl.status_code == 200

    # Brute force wrong password triggers lockout after 5 failed attempts
    for _ in range(5):
        wrong = client.post(
            f"/api/v1/transfers/{tid}/accept",
            headers={
                "Authorization": f"Bearer {rec}",
                "X-Transfer-Password": "wrong-password",
            },
        )
        assert wrong.status_code == 403

    locked_out = client.post(
        f"/api/v1/transfers/{tid}/accept",
        headers={
            "Authorization": f"Bearer {rec}",
            "X-Transfer-Password": "correct-horse-battery",
        },
    )
    assert locked_out.status_code == 423
    assert locked_out.json()["error"]["code"] == "transfer_password_locked"
