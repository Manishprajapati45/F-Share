# F-Share — API Documentation

**Base URL (Local):** `http://localhost:8000` (or LAN IP e.g. `http://13.2.0.50:8000`)  
**API Prefix:** `/api/v1`  
**Interactive OpenAPI Docs (non-production):** `/docs` and `/redoc`

All errors follow one structured schema:
```json
{
  "error": {
    "code": "error_code",
    "message": "Human-readable explanation",
    "details": {}
  }
}
```

---

## 1. Currently Implemented Endpoints (Verified)

### Health, Auth & Devices
| Method & Path | Auth | Purpose |
| :--- | :--- | :--- |
| `GET /health` & `GET /api/v1/health` | Public | API + PostgreSQL liveness check |
| `POST /api/v1/auth/otp/request` | Public (rate-limited `5/min`) | Request 6-digit email OTP (`dev_otp` returned only in `development`/`test` without SMTP) |
| `POST /api/v1/auth/otp/verify` | Optional `X-Device-ID` + `X-Device-Token` | Verify OTP and mint signed `sess1.*` bearer session token |
| `GET /api/v1/auth/me` | User Bearer (`sess1.*`) | Return verified user profile |
| `POST /api/v1/devices` | Optional User Bearer | Register device (`device_name`, `platform`, `tls_fingerprint`, `app_version`), returns `device_id` + `device_token` once |
| `GET /api/v1/devices/me` | `X-Device-ID` + Device Bearer | Verify device token, refresh `last_seen_at` & online status |
| `PATCH /api/v1/devices/me` | `X-Device-ID` + Device Bearer | Update `device_name`, `tls_fingerprint`, or `app_version` |
| `POST /api/v1/devices/heartbeat` | `X-Device-ID` + Device Bearer | Refresh Redis presence TTL (`60s`) |
| `POST /api/v1/pairings/request` | `X-Device-ID` + Device Bearer | Generate 6-digit pairing code (`10m` TTL) |
| `POST /api/v1/pairings/confirm` | `X-Device-ID` + Device Bearer | Confirm pairing code to link trusted peer devices |
| `GET /api/v1/pairings` | `X-Device-ID` + Device Bearer | List paired devices with TLS fingerprint & online status |
| `DELETE /api/v1/pairings/{pairing_id}` | `X-Device-ID` + Device Bearer | Revoke a device pairing |

### Transfers & Cloud Relay
| Method & Path | Auth | Purpose |
| :--- | :--- | :--- |
| `POST /api/v1/transfers` | Optional User/Device auth | Create Cloud/Hybrid session (`sender_label`, optional `sender_email`, `recipient_email`, `password`, `ttl_hours` 1–168, `max_downloads` 1–100) |
| `POST /api/v1/transfers/resolve-code` | Public (rate-limited `10/min` per IP) | Exchange 6-char `short_code` for `transfer_id` + short-lived `claim1.` recipient token |
| `GET /api/v1/transfers/inbox` | **User Bearer (`sess1.*` Required)** | List `ready`/`accepted` non-expired transfers addressed to verified user's email (`403` if `?email=` doesn't match) |
| `GET /api/v1/transfers/history` | User Bearer or Device auth | List durable server-side sent/received transfer history |
| `POST /api/v1/transfers/{id}/files` | Sender Bearer token | Register 1–25 files (`filename`, optional safe `relative_path` for folders, `size_bytes`, `mime_type`, `sha256`); returns presigned upload URLs |
| `POST /api/v1/transfers/{id}/files/{file_id}/parts` | Sender Bearer token | Persist uploaded multipart `{ part_number, etag, size_bytes }` for pause/resume |
| `GET /api/v1/transfers/{id}/resume-state` | Sender Bearer token | Fetch completed parts + fresh presigned URLs only for missing parts |
| `POST /api/v1/transfers/{id}/complete` | Sender Bearer token | Complete multipart uploads (using submitted or persisted parts), verify S3 sizes, mark `ready` |
| `GET /api/v1/transfers/{id}` | Sender or Recipient token (`+ X-Transfer-Password`) | Inspect transfer metadata, file names (hidden until password verified), and audit events |
| `POST /api/v1/transfers/{id}/accept` | Recipient token (`+ X-Transfer-Password`) | Explicitly accept transfer |
| `POST /api/v1/transfers/{id}/reject` | Recipient token | Decline transfer (`status = rejected`, removes from inbox) |
| `POST /api/v1/transfers/{id}/download-authorizations` | Recipient token (`+ X-Transfer-Password`) | Issue scoped presigned `GET` URLs (`900s` TTL) & increment `download_count` |
| `DELETE /api/v1/transfers/{id}` | Sender token | Revoke transfer, delete S3 objects, invalidate tokens (`token_version += 1`) |
| `POST /api/v1/transfers/{id}/progress` | Sender (`uploading`) or Recipient (`downloading`/`verifying`) | Broadcast real client-measured byte progress over WebSocket |
| `WS /api/v1/transfers/{id}/events` | `?token=...` or `Authorization` / `X-Transfer-Token` | Real-time status & progress WebSocket stream |

---

## 2. Embedded LAN HTTPS Endpoints (Client-to-Client)

Served directly on the receiving device by `LocalLanServer` (`apps/client_flutter/lib/core/services/local_lan_server.dart`) over self-signed ECDSA TLS pinned by SHA-256 fingerprint:

| Method & Path | Auth | Purpose |
| :--- | :--- | :--- |
| `GET /lan/v1/info` | TLS Pinning | Returns `device_id`, `alias`, `platform`, and SHA-256 TLS `fingerprint` |
| `POST /lan/v1/prepare` | TLS Pinning | Submits sender info + file list + SHA-256 digests (`202 Accepted`, `pending`) |
| `GET /lan/v1/sessions/{sessionId}/decision` | TLS Pinning | Polled by sender; returns `pending`, `rejected`, or `accepted` + scoped one-time `token` |
| `POST /lan/v1/sessions/{sessionId}/upload?file_id=...` | `Bearer <lan_session_token>` | Streams raw file bytes, verifies SHA-256 against manifest, writes atomically |

---

## 3. Phase 2–3 Target API Additions (Contracts for Implementation)

### A. Email OTP Authentication (Securing `/inbox`)
- `POST /api/v1/auth/otp/request`: `{ "email": "user@gmail.com" }` -> Sends/stores 6-digit OTP in Redis (`10m` TTL, max 5 attempts).
- `POST /api/v1/auth/otp/verify`: `{ "email": "user@gmail.com", "otp": "123456", "device_id": "..." }` -> Returns short-lived `access_token` (JWT) binding user email & verified device.
- `GET /api/v1/transfers/inbox`: Requires `Authorization: Bearer <access_token>`, returning **only** transfers where `recipient_email == token.email`.

### B. Device Pairing & Presence
- `POST /api/v1/pairings/request`: Create pairing challenge/PIN between two registered devices.
- `POST /api/v1/pairings/confirm`: Confirm PIN/QR signature and record trusted `device_pairings`.
- `POST /api/v1/devices/heartbeat` + `WS /api/v1/presence`: Real-time Redis TTL presence for trusted devices.

### C. Resumable Cloud & LAN Transfers
- **Cloud Resume:**
  - `POST /api/v1/transfers/{id}/files/{fileId}/parts`: Record uploaded `{ part_number, etag }` in PostgreSQL as chunks finish.
  - `GET /api/v1/transfers/{id}/resume-state`: Return already-uploaded `parts` + fresh presigned URLs for remaining part numbers only.
  - Cloud Downloads: Client sends HTTP `Range: bytes=<localPartSize>-` directly to S3 presigned URL.
- **LAN Resume:**
  - `GET /lan/v1/sessions/{sessionId}/status?file_id=...`: Returns existing `.part` byte offset on receiver disk.
  - `POST /lan/v1/sessions/{sessionId}/upload?file_id=...&offset=<bytes>`: Appends from `offset` (verifies `Content-Range` before continuing).
