from hashlib import sha256


def _login_email(client, email: str) -> str:
    req = client.post("/api/v1/auth/otp/request", json={"email": email})
    assert req.status_code == 200, req.text
    otp = req.json()["dev_otp"]
    assert otp and len(otp) == 6
    ver = client.post("/api/v1/auth/otp/verify", json={"email": email, "otp": otp})
    assert ver.status_code == 200, ver.text
    return ver.json()["access_token"]


def test_email_targeted_transfer_requires_authenticated_inbox(client, fake_storage):
    payload = b"hello blip style cloud gmail share"
    digest = sha256(payload).hexdigest()

    # Unauthenticated inbox access must be denied (P0 fix)
    unauth = client.get("/api/v1/transfers/inbox")
    assert unauth.status_code == 401

    sender_token_jwt = _login_email(client, "Sender@Gmail.com")
    friend_token_jwt = _login_email(client, "Friend@Gmail.com")

    create_resp = client.post(
        "/api/v1/transfers",
        headers={"Authorization": f"Bearer {sender_token_jwt}"},
        json={
            "sender_label": "MacBook Air",
            "recipient_email": "Friend@Gmail.com",
            "mode": "cloud",
        },
    )
    assert create_resp.status_code == 201, create_resp.text
    created = create_resp.json()
    assert created["sender_email"] == "sender@gmail.com"
    assert created["recipient_email"] == "friend@gmail.com"
    tid = created["transfer_id"]
    stoken = created["sender_token"]

    # Should NOT show in recipient inbox while upload is incomplete ('created')
    pre_inbox = client.get(
        "/api/v1/transfers/inbox",
        headers={"Authorization": f"Bearer {friend_token_jwt}"},
    )
    assert pre_inbox.status_code == 200
    assert pre_inbox.json()["transfers"] == []

    # Register & complete upload
    reg = client.post(
        f"/api/v1/transfers/{tid}/files",
        headers={"Authorization": f"Bearer {stoken}"},
        json={
            "files": [
                {
                    "filename": "doc.pdf",
                    "size_bytes": len(payload),
                    "mime_type": "application/pdf",
                    "sha256": digest,
                }
            ]
        },
    )
    assert reg.status_code == 201
    finfo = reg.json()["files"][0]
    key = finfo["upload_url"].split("/put/", 1)[1].split("?", 1)[0]
    fake_storage.objects[key] = payload

    comp = client.post(
        f"/api/v1/transfers/{tid}/complete",
        headers={"Authorization": f"Bearer {stoken}"},
        json={"files": [{"file_id": finfo["file_id"], "sha256": digest}]},
    )
    assert comp.status_code == 200

    # Other user cannot query friend@gmail.com inbox
    forbidden = client.get(
        "/api/v1/transfers/inbox",
        params={"email": "friend@gmail.com"},
        headers={"Authorization": f"Bearer {sender_token_jwt}"},
    )
    assert forbidden.status_code == 403

    # Authenticated friend sees it in Gmail Cloud Inbox with a scoped recipient_token
    inbox = client.get(
        "/api/v1/transfers/inbox",
        params={"email": "FRIEND@gmail.com"},
        headers={"Authorization": f"Bearer {friend_token_jwt}"},
    )
    assert inbox.status_code == 200
    body = inbox.json()
    assert body["email"] == "friend@gmail.com"
    assert len(body["transfers"]) == 1
    item = body["transfers"][0]
    assert item["transfer_id"] == tid
    assert item["sender_email"] == "sender@gmail.com"
    assert item["file_count"] == 1
    assert item["total_bytes"] == len(payload)
    assert item["files"][0]["original_name"] == "doc.pdf"

    # Recipient can inspect & reject using the returned scoped claim token
    inspect_resp = client.get(
        f"/api/v1/transfers/{tid}",
        headers={"Authorization": f"Bearer {item['recipient_token']}"},
    )
    assert inspect_resp.status_code == 200
    assert inspect_resp.json()["role"] == "recipient"

    reject_resp = client.post(
        f"/api/v1/transfers/{tid}/reject",
        headers={"Authorization": f"Bearer {item['recipient_token']}"},
    )
    assert reject_resp.status_code == 200

    after_reject = client.get(
        "/api/v1/transfers/inbox",
        headers={"Authorization": f"Bearer {friend_token_jwt}"},
    )
    assert after_reject.status_code == 200
    assert after_reject.json()["transfers"] == []


def test_email_inbox_hides_password_protected_filenames_and_rejects_bad_email(client, fake_storage):
    bad = client.post("/api/v1/auth/otp/request", json={"email": "not-an-email"})
    assert bad.status_code == 422

    locked_jwt = _login_email(client, "locked@gmail.com")
    payload = b"secret bytes"
    digest = sha256(payload).hexdigest()
    created = client.post(
        "/api/v1/transfers",
        json={
            "sender_label": "Phone",
            "recipient_email": "locked@gmail.com",
            "password": "secret-pass",
        },
    ).json()
    tid = created["transfer_id"]
    stoken = created["sender_token"]

    finfo = client.post(
        f"/api/v1/transfers/{tid}/files",
        headers={"Authorization": f"Bearer {stoken}"},
        json={"files": [{"filename": "secret.zip", "size_bytes": len(payload), "sha256": digest}]},
    ).json()["files"][0]
    key = finfo["upload_url"].split("/put/", 1)[1].split("?", 1)[0]
    fake_storage.objects[key] = payload
    client.post(
        f"/api/v1/transfers/{tid}/complete",
        headers={"Authorization": f"Bearer {stoken}"},
        json={"files": [{"file_id": finfo["file_id"], "sha256": digest}]},
    )

    inbox = client.get(
        "/api/v1/transfers/inbox",
        headers={"Authorization": f"Bearer {locked_jwt}"},
    )
    assert inbox.status_code == 200
    item = inbox.json()["transfers"][0]
    assert item["requires_password"] is True
    assert item["files"] == []
