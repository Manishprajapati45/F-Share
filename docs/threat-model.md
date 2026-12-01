# Threat Model & Security Controls

## 1. Key Assets to Protect
- User files in transit (cloud and LAN) and at rest (MinIO/S3).
- Transfer access tokens, short transfer codes, and user/device credentials.
- Object storage credentials (never shipped to Flutter clients).
- Recipient devices (protection against malicious executables or path traversal).

## 2. Primary Threats & Implemented Mitigations

| Threat | Implemented Mitigation |
| --- | --- |
| **Transfer enumeration / IDOR** | UUID transfer IDs paired with SHA-256-hashed high-entropy receiver/sender capability tokens (`token_version` checked on every HTTP & WebSocket call, invalidated on revoke/expire). |
| **Brute-forcing short transfer codes** | Short codes (`XXXX-XXXX`, 8 unambiguous alphanumeric chars) expire independently (`short_code_expires_at`, 15 min default), are rate-limited per IP on `POST /api/v1/transfers/resolve-code`, and never expose unauthenticated file downloads. |
| **Unauthorized S3 bucket access** | MinIO/S3 buckets remain private; API issues short-lived single-object presigned `PUT`/`GET` URLs scoped to randomized `object_key` paths (`AUTO_CREATE_BUCKET=false` recommended in production). |
| **File tampering in transit** | Nginx TLS 1.2/1.3 + HSTS for cloud control plane; direct LAN uses ephemeral ECDSA X.509 certificates with SHA-256 fingerprint pinning (`LanTlsIdentity` / `LocalLanClient`); SHA-256 verification enforced on receiver completion/download. |
| **Path traversal / malicious filenames** | `original_name` sanitized on both server (`filename_utils.sanitize_filename`) and Flutter client (stripping directory components, normalizing Unicode, rejecting control chars); `mime_type` validated strictly against RFC-style `type/subtype` regex (`is_valid_mime_type`). |
| **Malicious executable execution** | Clients never auto-open/auto-execute received files; risky extensions (`.exe`, `.bat`, `.cmd`, `.sh`, `.apk`, `.dmg`, `.pkg`, `.app`, `.msi`, etc.) are flagged in the UI before transfer acceptance. |
| **DoS / memory exhaustion** | Streaming chunked uploads/downloads directly to S3/disk; `client_max_body_size 16m` on Nginx control plane; max file size/count caps; per-IP rate limiting on `POST /api/v1/transfers` and `resolve-code`. |
| **Stale sensitive data** | Server-side `expires_at` enforcement on all endpoints; in-process `lifespan` cleanup loop and standalone production `cleanup` worker (`python -m app.services.cleanup_service`) delete expired S3 objects, clear short codes, bump `token_version`, and mark records `expired`/`deleted`. |
| **LAN spoofing / MITM** | Ephemeral ECDSA P-256 TLS certificate advertised with SHA-256 fingerprint over mDNS/pairing link, pinned in `LocalLanClient`, paired with explicit recipient approval modal before sending bytes. |
