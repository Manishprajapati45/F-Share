import uuid

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.orm import Session, sessionmaker
from starlette.websockets import WebSocketDisconnect

from app.models.entities import TransferFile
from tests.conftest import FakeObjectStorage


def test_websocket_requires_valid_token(client: TestClient) -> None:
    created = client.post("/api/v1/transfers", json={"sender_label": "WS Auth Test"}).json()
    tid = created["transfer_id"]

    with pytest.raises(WebSocketDisconnect) as exc_missing:
        with client.websocket_connect(f"/api/v1/transfers/{tid}/events"):
            pass
    assert exc_missing.value.code == 4401

    with pytest.raises(WebSocketDisconnect) as exc_bad:
        with client.websocket_connect(
            f"/api/v1/transfers/{tid}/events",
            headers={"Authorization": "Bearer invalid-token"},
        ):
            pass
    assert exc_bad.value.code == 4401


def test_websocket_streams_real_progress_and_status_events(
    client: TestClient,
    db_session_factory: sessionmaker[Session],
    fake_storage: FakeObjectStorage,
) -> None:
    payload = b"realtime websocket byte stream check"
    created = client.post("/api/v1/transfers", json={"sender_label": "Sender WS"}).json()
    tid = created["transfer_id"]
    snd = created["sender_token"]
    rec = created["recipient_token"]

    reg = client.post(
        f"/api/v1/transfers/{tid}/files",
        headers={"Authorization": f"Bearer {snd}"},
        json={"files": [{"filename": "video.mp4", "size_bytes": len(payload)}]},
    ).json()
    file_id = reg["files"][0]["file_id"]

    with client.websocket_connect(
        f"/api/v1/transfers/{tid}/events",
        headers={"Authorization": f"Bearer {snd}"},
    ) as ws:
        snapshot = ws.receive_json()
        assert snapshot["type"] == "transfer.snapshot"
        assert snapshot["data"]["role"] == "sender"
        assert snapshot["data"]["status"] == "uploading"

        # Ping/pong works
        ws.send_text("ping")
        pong = ws.receive_json()
        assert pong["type"] == "transfer.pong"

        # Recipient cannot report uploading progress
        bad_role = client.post(
            f"/api/v1/transfers/{tid}/progress",
            headers={"Authorization": f"Bearer {rec}"},
            json={
                "phase": "uploading",
                "bytes_transferred": 10,
                "total_bytes": len(payload),
            },
        )
        assert bad_role.status_code == 403

        # Sender reports real byte progress -> WebSocket receives event
        prog_resp = client.post(
            f"/api/v1/transfers/{tid}/progress",
            headers={"Authorization": f"Bearer {snd}"},
            json={
                "phase": "uploading",
                "bytes_transferred": 18,
                "total_bytes": len(payload),
                "file_id": file_id,
            },
        )
        assert prog_resp.status_code == 200
        prog_event = ws.receive_json()
        assert prog_event["type"] == "transfer.progress"
        assert prog_event["data"]["bytes_transferred"] == 18
        assert prog_event["data"]["total_bytes"] == len(payload)
        assert prog_event["data"]["phase"] == "uploading"

        # Complete upload and verify recipient acceptance broadcasts live
        with db_session_factory() as db:
            row = db.get(TransferFile, uuid.UUID(file_id))
            assert row is not None
            fake_storage.objects[row.object_key] = payload

        comp = client.post(
            f"/api/v1/transfers/{tid}/complete",
            headers={"Authorization": f"Bearer {snd}"},
            json={"files": []},
        )
        assert comp.status_code == 200
        ready_ev = ws.receive_json()
        assert ready_ev["type"] == "transfer.status"
        assert ready_ev["data"]["status"] == "ready"
        assert ready_ev["data"]["event"] == "upload_completed"

        acc = client.post(
            f"/api/v1/transfers/{tid}/accept",
            headers={"Authorization": f"Bearer {rec}"},
        )
        assert acc.status_code == 200
        acc_ev = ws.receive_json()
        assert acc_ev["type"] == "transfer.status"
        assert acc_ev["data"]["status"] == "accepted"
        assert acc_ev["data"]["event"] == "accepted"
