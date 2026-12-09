from hashlib import sha256


def test_otp_lockout_and_profile_endpoint(client):
    req = client.post("/api/v1/auth/otp/request", json={"email": "manish@gmail.com"})
    assert req.status_code == 200

    for _ in range(5):
        wrong = client.post(
            "/api/v1/auth/otp/verify",
            json={"email": "manish@gmail.com", "otp": "000000"},
        )
        assert wrong.status_code == 401

    locked = client.post(
        "/api/v1/auth/otp/verify",
        json={"email": "manish@gmail.com", "otp": "000000"},
    )
    assert locked.status_code == 429
    assert locked.json()["error"]["code"] == "otp_locked"

    # Re-request OTP and log in cleanly
    req2 = client.post("/api/v1/auth/otp/request", json={"email": "manish@gmail.com"})
    otp = req2.json()["dev_otp"]
    ok = client.post(
        "/api/v1/auth/otp/verify",
        json={"email": "manish@gmail.com", "otp": otp, "display_name": "Manish"},
    )
    assert ok.status_code == 200
    token = ok.json()["access_token"]

    me = client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {token}"})
    assert me.status_code == 200
    assert me.json()["email"] == "manish@gmail.com"
    assert me.json()["display_name"] == "Manish"


def test_device_presence_and_pairing_lifecycle(client):
    fp1 = "a" * 64
    fp2 = "b" * 64
    d1 = client.post(
        "/api/v1/devices",
        json={
            "device_name": "MacBook Air",
            "platform": "macos",
            "tls_fingerprint": fp1,
            "app_version": "1.0.5",
        },
    ).json()
    d2 = client.post(
        "/api/v1/devices",
        json={
            "device_name": "iQOO Z6 Lite 5G",
            "platform": "android",
            "tls_fingerprint": fp2,
        },
    ).json()

    h1 = {"X-Device-ID": d1["device_id"], "Authorization": f"Bearer {d1['device_token']}"}
    h2 = {"X-Device-ID": d2["device_id"], "Authorization": f"Bearer {d2['device_token']}"}

    hb = client.post("/api/v1/devices/heartbeat", headers=h1)
    assert hb.status_code == 200
    assert hb.json()["is_online"] is True

    patch_resp = client.patch(
        "/api/v1/devices/me",
        headers=h2,
        json={"device_name": "Manish iQOO"},
    )
    assert patch_resp.status_code == 200
    assert patch_resp.json()["device_name"] == "Manish iQOO"

    req_pair = client.post("/api/v1/pairings/request", headers=h1)
    assert req_pair.status_code == 201
    code = req_pair.json()["pairing_code"]

    # Self-pairing forbidden
    self_confirm = client.post(
        "/api/v1/pairings/confirm",
        headers=h1,
        json={"pairing_code": code},
    )
    assert self_confirm.status_code == 400

    # Target confirms pairing
    confirm = client.post(
        "/api/v1/pairings/confirm",
        headers=h2,
        json={"pairing_code": code},
    )
    assert confirm.status_code == 200
    assert confirm.json()["device_name"] == "MacBook Air"
    assert confirm.json()["tls_fingerprint"] == fp1
    pairing_id = confirm.json()["pairing_id"]

    listed = client.get("/api/v1/pairings", headers=h1)
    assert listed.status_code == 200
    assert len(listed.json()["pairings"]) == 1
    assert listed.json()["pairings"][0]["device_name"] == "Manish iQOO"

    revoked = client.delete(f"/api/v1/pairings/{pairing_id}", headers=h1)
    assert revoked.status_code == 200
    assert client.get("/api/v1/pairings", headers=h2).json()["pairings"] == []


def test_resumable_multipart_upload_folder_paths_and_history(client, fake_storage):
    # Register user + device
    otp_req = client.post("/api/v1/auth/otp/request", json={"email": "owner@gmail.com"})
    jwt = client.post(
        "/api/v1/auth/otp/verify",
        json={"email": "owner@gmail.com", "otp": otp_req.json()["dev_otp"]},
    ).json()["access_token"]

    # Reject path traversal relative_path
    t = client.post(
        "/api/v1/transfers",
        headers={"Authorization": f"Bearer {jwt}"},
        json={"sender_label": "Laptop", "recipient_email": "peer@gmail.com"},
    ).json()
    tid = t["transfer_id"]
    stoken = t["sender_token"]

    bad_path = client.post(
        f"/api/v1/transfers/{tid}/files",
        headers={"Authorization": f"Bearer {stoken}"},
        json={
            "files": [
                {
                    "filename": "evil.txt",
                    "relative_path": "../etc/passwd",
                    "size_bytes": 100,
                }
            ]
        },
    )
    assert bad_path.status_code == 422

    # Register a 1200-byte file (test_settings chunk size = 512 => 3 multipart parts)
    chunk1 = b"a" * 512
    chunk2 = b"b" * 512
    chunk3 = b"c" * 176
    full = chunk1 + chunk2 + chunk3
    digest = sha256(full).hexdigest()

    reg = client.post(
        f"/api/v1/transfers/{tid}/files",
        headers={"Authorization": f"Bearer {stoken}"},
        json={
            "files": [
                {
                    "filename": "notes.txt",
                    "relative_path": "Docs/2026/notes.txt",
                    "size_bytes": len(full),
                    "mime_type": "text/plain",
                    "sha256": digest,
                }
            ]
        },
    )
    assert reg.status_code == 201
    finfo = reg.json()["files"][0]
    assert finfo["strategy"] == "multipart"
    assert finfo["relative_path"] == "Docs/2026/notes.txt"
    fid = finfo["file_id"]
    uid = finfo["upload_id"]

    # Upload & record part 1 only (simulate interruption!)
    fake_storage.multipart_buffers[uid][1] = ('"etag1"', chunk1)
    rec1 = client.post(
        f"/api/v1/transfers/{tid}/files/{fid}/parts",
        headers={"Authorization": f"Bearer {stoken}"},
        json={"part_number": 1, "etag": '"etag1"', "size_bytes": len(chunk1)},
    )
    assert rec1.status_code == 200

    resume = client.get(
        f"/api/v1/transfers/{tid}/resume-state",
        headers={"Authorization": f"Bearer {stoken}"},
    )
    assert resume.status_code == 200
    fstate = resume.json()["files"][0]
    assert [p["part_number"] for p in fstate["completed_parts"]] == [1]
    assert [p["part_number"] for p in fstate["remaining_parts"]] == [2, 3]

    # Upload remaining parts 2 & 3, record them, and complete without re-sending parts list
    fake_storage.multipart_buffers[uid][2] = ('"etag2"', chunk2)
    fake_storage.multipart_buffers[uid][3] = ('"etag3"', chunk3)
    client.post(
        f"/api/v1/transfers/{tid}/files/{fid}/parts",
        headers={"Authorization": f"Bearer {stoken}"},
        json={"part_number": 2, "etag": '"etag2"', "size_bytes": len(chunk2)},
    )
    client.post(
        f"/api/v1/transfers/{tid}/files/{fid}/parts",
        headers={"Authorization": f"Bearer {stoken}"},
        json={"part_number": 3, "etag": '"etag3"', "size_bytes": len(chunk3)},
    )

    comp = client.post(
        f"/api/v1/transfers/{tid}/complete",
        headers={"Authorization": f"Bearer {stoken}"},
        json={"files": [{"file_id": fid, "sha256": digest}]},
    )
    assert comp.status_code == 200, comp.text
    assert comp.json()["status"] == "ready"
    assert comp.json()["files"][0]["relative_path"] == "Docs/2026/notes.txt"

    # Durable history shows sent transfer for owner, and received for peer
    owner_hist = client.get(
        "/api/v1/transfers/history",
        headers={"Authorization": f"Bearer {jwt}"},
    )
    assert owner_hist.status_code == 200
    assert len(owner_hist.json()["transfers"]) == 1
    assert owner_hist.json()["transfers"][0]["direction"] == "sent"
    assert owner_hist.json()["transfers"][0]["total_bytes"] == len(full)
