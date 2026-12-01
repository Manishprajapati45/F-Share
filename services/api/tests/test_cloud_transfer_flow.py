import hashlib
import uuid

from fastapi.testclient import TestClient
from sqlalchemy.orm import Session, sessionmaker

from app.models.entities import TransferFile
from tests.conftest import FakeObjectStorage


def test_cloud_single_upload_accept_and_download_flow(
    client: TestClient,
    db_session_factory: sessionmaker[Session],
    fake_storage: FakeObjectStorage,
) -> None:
    payload_bytes = b"hello secure cloud file transfer!"
    digest = hashlib.sha256(payload_bytes).hexdigest()

    create_resp = client.post(
        "/api/v1/transfers",
        json={"sender_label": "Sender Mac", "max_downloads": 2},
    ).json()
    tid = create_resp["transfer_id"]
    snd = create_resp["sender_token"]
    rec = create_resp["recipient_token"]

    # Recipient cannot register files
    forbidden_reg = client.post(
        f"/api/v1/transfers/{tid}/files",
        headers={"Authorization": f"Bearer {rec}"},
        json={"files": [{"filename": "doc.txt", "size_bytes": len(payload_bytes)}]},
    )
    assert forbidden_reg.status_code == 403

    # Sender registers a file with traversal attempt in filename (must be sanitized)
    reg_resp = client.post(
        f"/api/v1/transfers/{tid}/files",
        headers={"Authorization": f"Bearer {snd}"},
        json={
            "files": [
                {
                    "filename": "../../evil/installer.dmg",
                    "size_bytes": len(payload_bytes),
                    "mime_type": "application/x-apple-diskimage",
                    "sha256": digest,
                }
            ]
        },
    )
    assert reg_resp.status_code == 201
    reg_data = reg_resp.json()
    assert reg_data["status"] == "uploading"
    file_info = reg_data["files"][0]
    assert file_info["original_name"] == "installer.dmg"
    assert file_info["strategy"] == "single_put"
    assert file_info["upload_url"].startswith("https://fake-s3.local/put/")

    # Completing before uploading bytes to storage must fail verification
    early_complete = client.post(
        f"/api/v1/transfers/{tid}/complete",
        headers={"Authorization": f"Bearer {snd}"},
        json={"files": []},
    )
    assert early_complete.status_code == 409
    assert early_complete.json()["error"]["code"] == "upload_verification_failed"

    # Simulate direct client PUT to S3 object_key
    with db_session_factory() as db:
        file_row = db.get(TransferFile, uuid.UUID(file_info["file_id"]))
        assert file_row is not None
        fake_storage.objects[file_row.object_key] = payload_bytes

    # Finalize upload
    complete_resp = client.post(
        f"/api/v1/transfers/{tid}/complete",
        headers={"Authorization": f"Bearer {snd}"},
        json={"files": []},
    )
    assert complete_resp.status_code == 200
    assert complete_resp.json()["status"] == "ready"
    assert complete_resp.json()["files"][0]["is_risky"] is True

    # Download authorization MUST fail before explicit recipient accept
    pre_accept_dl = client.post(
        f"/api/v1/transfers/{tid}/download-authorizations",
        headers={"Authorization": f"Bearer {rec}"},
    )
    assert pre_accept_dl.status_code == 403
    assert pre_accept_dl.json()["error"]["code"] == "recipient_acceptance_required"

    # Recipient accepts
    accept_resp = client.post(
        f"/api/v1/transfers/{tid}/accept",
        headers={"Authorization": f"Bearer {rec}"},
    )
    assert accept_resp.status_code == 200
    assert accept_resp.json()["status"] == "accepted"

    # Download authorization succeeds up to max_downloads=2
    dl1 = client.post(
        f"/api/v1/transfers/{tid}/download-authorizations",
        headers={"Authorization": f"Bearer {rec}"},
    )
    assert dl1.status_code == 200
    assert dl1.json()["downloads_remaining"] == 1
    assert dl1.json()["files"][0]["sha256"] == digest
    assert dl1.json()["files"][0]["is_risky"] is True

    dl2 = client.post(
        f"/api/v1/transfers/{tid}/download-authorizations",
        headers={"Authorization": f"Bearer {rec}"},
    )
    assert dl2.status_code == 200
    assert dl2.json()["downloads_remaining"] == 0

    # Third download hits max_downloads limit
    dl3 = client.post(
        f"/api/v1/transfers/{tid}/download-authorizations",
        headers={"Authorization": f"Bearer {rec}"},
    )
    assert dl3.status_code == 403
    assert dl3.json()["error"]["code"] == "download_limit_reached"

    # Sender revokes -> object deleted from storage
    del_resp = client.delete(
        f"/api/v1/transfers/{tid}",
        headers={"Authorization": f"Bearer {snd}"},
    )
    assert del_resp.status_code == 200
    assert len(fake_storage.deleted_keys) == 1
    assert fake_storage.objects == {}


def test_multipart_upload_and_recipient_reject_flow(
    client: TestClient,
    fake_storage: FakeObjectStorage,
) -> None:
    chunk1 = b"A" * 512
    chunk2 = b"B" * 600
    full_data = chunk1 + chunk2  # 1112 bytes > 1024 threshold in test_settings

    create_resp = client.post("/api/v1/transfers", json={"sender_label": "Big File"}).json()
    tid = create_resp["transfer_id"]
    snd = create_resp["sender_token"]
    rec = create_resp["recipient_token"]

    reg_resp = client.post(
        f"/api/v1/transfers/{tid}/files",
        headers={"Authorization": f"Bearer {snd}"},
        json={
            "files": [
                {
                    "filename": "archive.zip",
                    "size_bytes": len(full_data),
                    "mime_type": "application/zip",
                }
            ]
        },
    )
    assert reg_resp.status_code == 201
    file_inst = reg_resp.json()["files"][0]
    assert file_inst["strategy"] == "multipart"
    assert file_inst["upload_id"] is not None
    assert len(file_inst["parts"]) == 3  # ceil(1112 / 512) = 3

    # Upload chunks (simulating 3 parts: 512, 512, 88)
    upload_id = file_inst["upload_id"]
    fake_storage.multipart_buffers[upload_id] = {
        1: ('"etag1"', full_data[:512]),
        2: ('"etag2"', full_data[512:1024]),
        3: ('"etag3"', full_data[1024:]),
    }

    digest = hashlib.sha256(full_data).hexdigest()
    comp_resp = client.post(
        f"/api/v1/transfers/{tid}/complete",
        headers={"Authorization": f"Bearer {snd}"},
        json={
            "files": [
                {
                    "file_id": file_inst["file_id"],
                    "sha256": digest,
                    "parts": [
                        {"part_number": 1, "etag": '"etag1"'},
                        {"part_number": 2, "etag": '"etag2"'},
                        {"part_number": 3, "etag": '"etag3"'},
                    ],
                }
            ]
        },
    )
    assert comp_resp.status_code == 200
    assert comp_resp.json()["status"] == "ready"

    # Recipient rejects -> download must be blocked
    rej_resp = client.post(
        f"/api/v1/transfers/{tid}/reject",
        headers={"Authorization": f"Bearer {rec}"},
    )
    assert rej_resp.status_code == 200
    assert rej_resp.json()["status"] == "rejected"

    dl_resp = client.post(
        f"/api/v1/transfers/{tid}/download-authorizations",
        headers={"Authorization": f"Bearer {rec}"},
    )
    assert dl_resp.status_code == 403
