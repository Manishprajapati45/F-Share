import uuid
from datetime import UTC, datetime, timedelta

from fastapi.testclient import TestClient
from sqlalchemy.orm import Session, sessionmaker

from app.models.entities import Transfer, TransferFile
from app.services.cleanup_service import cleanup_expired_transfers
from tests.conftest import FakeObjectStorage


def test_invalid_mime_type_rejected(client: TestClient) -> None:
    created = client.post("/api/v1/transfers", json={"sender_label": "MIME Test"}).json()
    tid = created["transfer_id"]
    snd = created["sender_token"]

    bad_mime = client.post(
        f"/api/v1/transfers/{tid}/files",
        headers={"Authorization": f"Bearer {snd}"},
        json={
            "files": [
                {
                    "filename": "notes.txt",
                    "size_bytes": 100,
                    "mime_type": "not a valid mime\nheader",
                }
            ]
        },
    )
    assert bad_mime.status_code == 422
    assert bad_mime.json()["error"]["code"] == "invalid_mime_type"


def test_cross_transfer_token_isolation(client: TestClient) -> None:
    t1 = client.post("/api/v1/transfers", json={"sender_label": "Sender A"}).json()
    t2 = client.post("/api/v1/transfers", json={"sender_label": "Sender B"}).json()

    resp = client.get(
        f"/api/v1/transfers/{t2['transfer_id']}",
        headers={"Authorization": f"Bearer {t1['sender_token']}"},
    )
    assert resp.status_code == 401
    assert resp.json()["error"]["code"] == "invalid_transfer_token"


def test_create_transfer_rate_limit(client: TestClient) -> None:
    for _ in range(30):
        ok = client.post("/api/v1/transfers", json={"sender_label": "Burst"})
        assert ok.status_code == 201

    limited = client.post("/api/v1/transfers", json={"sender_label": "Burst"})
    assert limited.status_code == 429
    assert limited.json()["error"]["code"] == "rate_limit_exceeded"


def test_cleanup_expired_transfers_deletes_objects_and_clears_codes(
    client: TestClient,
    db_session_factory: sessionmaker[Session],
    fake_storage: FakeObjectStorage,
) -> None:
    # Create one expired transfer and one active transfer
    expired_t = client.post(
        "/api/v1/transfers",
        json={"sender_label": "Expired", "enable_short_code": True},
    ).json()
    active_t = client.post(
        "/api/v1/transfers",
        json={"sender_label": "Active", "enable_short_code": True},
    ).json()

    for t, content in ((expired_t, b"old bytes"), (active_t, b"fresh bytes")):
        reg = client.post(
            f"/api/v1/transfers/{t['transfer_id']}/files",
            headers={"Authorization": f"Bearer {t['sender_token']}"},
            json={"files": [{"filename": "file.bin", "size_bytes": len(content)}]},
        ).json()
        fid = uuid.UUID(reg["files"][0]["file_id"])
        with db_session_factory() as db:
            row = db.get(TransferFile, fid)
            assert row is not None
            fake_storage.objects[row.object_key] = content
        comp = client.post(
            f"/api/v1/transfers/{t['transfer_id']}/complete",
            headers={"Authorization": f"Bearer {t['sender_token']}"},
            json={"files": []},
        )
        assert comp.status_code == 200

    # Expire the first transfer in DB
    exp_uuid = uuid.UUID(expired_t["transfer_id"])
    with db_session_factory() as db:
        row = db.get(Transfer, exp_uuid)
        assert row is not None
        row.expires_at = datetime.now(UTC) - timedelta(minutes=2)
        db.commit()

    # Run scheduled cleanup worker directly
    with db_session_factory() as db:
        cleaned = cleanup_expired_transfers(db, fake_storage)
        assert cleaned == 1

    # Expired transfer's object must be deleted, short code cleared, and active untouched
    assert len(fake_storage.deleted_keys) == 1
    assert len(fake_storage.objects) == 1

    with db_session_factory() as db:
        exp_row = db.get(Transfer, exp_uuid)
        act_row = db.get(Transfer, uuid.UUID(active_t["transfer_id"]))
        assert exp_row is not None and exp_row.status == "expired"
        assert exp_row.short_code is None
        assert act_row is not None and act_row.status == "ready"
        assert act_row.short_code is not None
