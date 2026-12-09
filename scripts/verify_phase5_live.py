#!/usr/bin/env python3
"""Live Phase 5 E2E integration & stress verification against running Docker stack."""

from __future__ import annotations

import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.request
from typing import Any

API_BASE = os.environ.get("API_BASE_URL", "http://localhost:8000").rstrip("/")


def _request(
    method: str,
    path_or_url: str,
    *,
    body: Any = None,
    raw_bytes: bytes | None = None,
    headers: dict[str, str] | None = None,
) -> tuple[int, dict[str, str], bytes]:
    url = path_or_url if path_or_url.startswith("http") else f"{API_BASE}{path_or_url}"
    hdrs = dict(headers or {})
    data: bytes | None = raw_bytes
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        hdrs.setdefault("Content-Type", "application/json")
    req = urllib.request.Request(url, data=data, headers=hdrs, method=method)
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return resp.status, {k.lower(): v for k, v in resp.headers.items()}, resp.read()
    except urllib.error.HTTPError as exc:
        return exc.code, {k.lower(): v for k, v in exc.headers.items()}, exc.read()


def main() -> None:
    t0 = time.monotonic()

    # 1. Health + Security Headers
    code, hdrs, _ = _request("GET", "/health")
    assert code == 200, f"/health failed: {code}"
    assert hdrs.get("x-content-type-options") == "nosniff"
    assert hdrs.get("x-frame-options") == "DENY"
    print("[PASS] 1. Health & Security response headers verified")

    # 2. Live Redis OTP Auth, Brute-Force Lockout & Cross-User Isolation
    email_sender = f"phase5.sender.{int(time.time())}@gmail.com"
    email_recv = f"phase5.recv.{int(time.time())}@gmail.com"

    c_unauth, _, _ = _request("GET", f"/api/v1/transfers/inbox?email={email_recv}")
    assert c_unauth == 401, f"Expected 401 unauthenticated inbox, got {c_unauth}"

    code, _, raw = _request("POST", "/api/v1/auth/otp/request", body={"email": email_sender})
    assert code == 200, f"OTP request failed: {raw!r}"
    for _ in range(5):
        c_bad, _, _ = _request(
            "POST",
            "/api/v1/auth/otp/verify",
            body={"email": email_sender, "otp": "000000"},
        )
        assert c_bad == 401
    c_lock, _, raw_lock = _request(
        "POST",
        "/api/v1/auth/otp/verify",
        body={"email": email_sender, "otp": "000000"},
    )
    assert c_lock == 429, f"Expected 429 otp_locked, got {c_lock}: {raw_lock!r}"

    # Verify fresh OTP for both sender and recipient
    _, _, r_s = _request("POST", "/api/v1/auth/otp/request", body={"email": email_sender})
    otp_sender = json.loads(r_s)["dev_otp"]
    c_vs, _, r_vs = _request(
        "POST",
        "/api/v1/auth/otp/verify",
        body={"email": email_sender, "otp": otp_sender, "display_name": "Phase5 Mac"},
    )
    assert c_vs == 200
    jwt_sender = json.loads(r_vs)["access_token"]

    _, _, r_r = _request("POST", "/api/v1/auth/otp/request", body={"email": email_recv})
    otp_recv = json.loads(r_r)["dev_otp"]
    c_vr, _, r_vr = _request(
        "POST",
        "/api/v1/auth/otp/verify",
        body={"email": email_recv, "otp": otp_recv, "display_name": "Phase5 Phone"},
    )
    assert c_vr == 200
    jwt_recv = json.loads(r_vr)["access_token"]

    c_cross, _, _ = _request(
        "GET",
        f"/api/v1/transfers/inbox?email={email_recv}",
        headers={"Authorization": f"Bearer {jwt_sender}"},
    )
    assert c_cross == 403, f"Expected 403 cross-user inbox, got {c_cross}"
    print("[PASS] 2. Live Redis OTP lockout & inbox cross-user isolation verified")

    # 3. Live Device Registration, Heartbeat, 6-Digit Pairing & Revocation
    _, _, d1_raw = _request(
        "POST",
        "/api/v1/devices",
        body={"device_name": "MacBook Host", "platform": "macos", "tls_fingerprint": "a" * 64},
    )
    d1 = json.loads(d1_raw)
    _, _, d2_raw = _request(
        "POST",
        "/api/v1/devices",
        body={"device_name": "iQOO Z6 Lite 5G", "platform": "android", "tls_fingerprint": "b" * 64},
    )
    d2 = json.loads(d2_raw)
    h1 = {"X-Device-ID": d1["device_id"], "Authorization": f"Bearer {d1['device_token']}"}
    h2 = {"X-Device-ID": d2["device_id"], "Authorization": f"Bearer {d2['device_token']}"}
    assert _request("POST", "/api/v1/devices/heartbeat", headers=h1)[0] == 200
    c_pr, _, pr_raw = _request("POST", "/api/v1/pairings/request", headers=h1)
    assert c_pr == 201
    p_code = json.loads(pr_raw)["pairing_code"]
    c_cf, _, cf_raw = _request("POST", "/api/v1/pairings/confirm", headers=h2, body={"pairing_code": p_code})
    assert c_cf == 200
    pairing_id = json.loads(cf_raw)["pairing_id"]
    c_ls, _, ls_raw = _request("GET", "/api/v1/pairings", headers=h1)
    assert c_ls == 200 and len(json.loads(ls_raw)["pairings"]) == 1
    assert _request("DELETE", f"/api/v1/pairings/{pairing_id}", headers=h1)[0] == 200
    print("[PASS] 3. Live Postgres+Redis device heartbeat & 6-digit pairing verified")

    # 4. 20 MiB Real Multipart Upload -> Interrupted after Part 2 -> Resumed -> Range Download
    total_size = 20 * 1024 * 1024
    block = (b"FSHARE_PHASE5_MULTIPART_STRESS_BLOCK_" * 1800)[:65536]
    payload_20mb = (block * ((total_size // len(block)) + 1))[:total_size]
    expected_sha = hashlib.sha256(payload_20mb).hexdigest()

    c_tr, _, tr_raw = _request(
        "POST",
        "/api/v1/transfers",
        headers={"Authorization": f"Bearer {jwt_sender}"},
        body={
            "sender_label": "MacBook Stress",
            "mode": "cloud",
            "ttl_hours": 1,
            "max_downloads": 3,
            "enable_short_code": True,
            "sender_email": email_sender,
            "recipient_email": email_recv,
        },
    )
    assert c_tr == 201, tr_raw
    tr = json.loads(tr_raw)
    tid = tr["transfer_id"]
    stok = tr["sender_token"]
    rtok = tr["recipient_token"]

    # Null byte in relative_path must fail with 422 on live API
    c_bad, _, _ = _request(
        "POST",
        f"/api/v1/transfers/{tid}/files",
        headers={"Authorization": f"Bearer {stok}"},
        body={"files": [{"filename": "x.bin", "relative_path": "a\x00b/x.bin", "size_bytes": 10}]},
    )
    assert c_bad == 422, f"Expected 422 on null-byte relative_path, got {c_bad}"

    c_reg, _, reg_raw = _request(
        "POST",
        f"/api/v1/transfers/{tid}/files",
        headers={"Authorization": f"Bearer {stok}"},
        body={
            "files": [
                {
                    "filename": "stress_20mb.bin",
                    "relative_path": "Stress/2026/stress_20mb.bin",
                    "size_bytes": total_size,
                    "mime_type": "application/octet-stream",
                    "sha256": expected_sha,
                }
            ]
        },
    )
    assert c_reg == 201, reg_raw
    finfo = json.loads(reg_raw)["files"][0]
    assert finfo["strategy"] == "multipart", f"Expected multipart for 20MiB, got {finfo}"
    file_id = finfo["file_id"]
    part_size = finfo["part_size_bytes"]
    parts = finfo["parts"]
    assert len(parts) == 3, f"Expected 3 parts (8+8+4 MiB), got {len(parts)}"

    # Upload Parts 1 and 2, record in Postgres, then simulate disconnect BEFORE Part 3
    for p in parts[:2]:
        pnum = p["part_number"]
        start = (pnum - 1) * part_size
        end = min(start + part_size, total_size)
        slice_bytes = payload_20mb[start:end]
        put_code, put_hdrs, _ = _request("PUT", p["upload_url"], raw_bytes=slice_bytes)
        assert 200 <= put_code < 300, f"Part {pnum} PUT failed: {put_code}"
        etag = put_hdrs["etag"]
        rec_code, _, rec_raw = _request(
            "POST",
            f"/api/v1/transfers/{tid}/files/{file_id}/parts",
            headers={"Authorization": f"Bearer {stok}"},
            body={"part_number": pnum, "etag": etag, "size_bytes": len(slice_bytes)},
        )
        assert rec_code == 200, rec_raw

    # Query resume-state after simulated drop
    res_code, _, res_raw = _request(
        "GET",
        f"/api/v1/transfers/{tid}/resume-state",
        headers={"Authorization": f"Bearer {stok}"},
    )
    assert res_code == 200, res_raw
    rfile = json.loads(res_raw)["files"][0]
    assert [p["part_number"] for p in rfile["completed_parts"]] == [1, 2]
    assert [p["part_number"] for p in rfile["remaining_parts"]] == [3]

    # Resume Part 3 ONLY and complete
    p3 = rfile["remaining_parts"][0]
    p3_slice = payload_20mb[2 * part_size : total_size]
    p3_code, p3_hdrs, _ = _request("PUT", p3["upload_url"], raw_bytes=p3_slice)
    assert 200 <= p3_code < 300
    assert (
        _request(
            "POST",
            f"/api/v1/transfers/{tid}/files/{file_id}/parts",
            headers={"Authorization": f"Bearer {stok}"},
            body={"part_number": 3, "etag": p3_hdrs["etag"], "size_bytes": len(p3_slice)},
        )[0]
        == 200
    )

    comp_code, _, comp_raw = _request(
        "POST",
        f"/api/v1/transfers/{tid}/complete",
        headers={"Authorization": f"Bearer {stok}"},
        body={"files": [{"file_id": file_id, "sha256": expected_sha, "parts": []}]},
    )
    assert comp_code == 200, comp_raw

    # Recipient inspects authenticated inbox, accepts, and downloads in 2 Range slices
    c_in, _, in_raw = _request(
        "GET",
        f"/api/v1/transfers/inbox?email={email_recv}",
        headers={"Authorization": f"Bearer {jwt_recv}"},
    )
    assert c_in == 200
    inbox_items = json.loads(in_raw)["transfers"]
    assert any(item["transfer_id"] == tid for item in inbox_items)

    assert _request("POST", f"/api/v1/transfers/{tid}/accept", headers={"Authorization": f"Bearer {rtok}"})[0] == 200
    c_da, _, da_raw = _request(
        "POST",
        f"/api/v1/transfers/{tid}/download-authorizations",
        headers={"Authorization": f"Bearer {rtok}"},
    )
    assert c_da == 200, da_raw
    dl_info = json.loads(da_raw)["files"][0]
    assert dl_info["relative_path"] == "Stress/2026/stress_20mb.bin"
    dl_url = dl_info["download_url"]

    split = 10 * 1024 * 1024
    c1, _, part_a = _request("GET", dl_url, headers={"Range": f"bytes=0-{split - 1}"})
    assert c1 == 206 and len(part_a) == split, f"Range 1 status={c1} len={len(part_a)}"
    c2, _, part_b = _request("GET", dl_url, headers={"Range": f"bytes={split}-"})
    assert c2 == 206 and len(part_b) == total_size - split, f"Range 2 status={c2} len={len(part_b)}"

    actual_sha = hashlib.sha256(part_a + part_b).hexdigest()
    assert actual_sha == expected_sha, "20 MiB SHA-256 mismatch after Range resume!"

    # History endpoint check
    c_h, _, h_raw = _request(
        "GET",
        "/api/v1/transfers/history",
        headers={"Authorization": f"Bearer {jwt_sender}"},
    )
    assert c_h == 200
    assert any(h["transfer_id"] == tid for h in json.loads(h_raw)["transfers"])

    elapsed = time.monotonic() - t0
    print(f"[PASS] 4. 20 MiB multipart resume + 2x Range download + SHA-256 verified in {elapsed:.2f}s")


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"[FAIL] {exc}", file=sys.stderr)
        raise
