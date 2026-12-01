# Threat Model & Security Controls

## 1. Key Assets to Protect
- User files in transit (cloud and LAN) and at rest (MinIO/S3).
- Transfer access tokens, short transfer codes, and user/device credentials.
- Object storage credentials (never shipped to Flutter clients).
- Recipient devices (protection against malicious executables or path traversal).

## 2. Primary Threats & Mitigations

| Threat | Mitigation |
| --- | --- |
| **Transfer enumeration / IDOR** | Use UUIDv4/random IDs AND require a separate high-entropy secret token (stored as SHA-256 hash in DB) on every read/accept/download call. |
| **Brute-forcing short transfer codes** | Make short codes optional/time-bounded (e.g., 10–15 min TTL), pair with strict IP/session rate limiting and max attempt lockout, and require explicit sender/recipient verification where applicable. |
| **Unauthorized S3 bucket access** | Keep MinIO/S3 buckets 100% private; disable bucket listing; issue short-lived presigned URLs scoped to a single random `object_key`. |
| **File tampering in transit** | Enforce HTTPS/TLS for API & S3; use HTTPS over LAN with peer fingerprint/PIN verification; verify SHA-256 digest on receiver before marking transfer complete. |
| **Path traversal / malicious filenames** | Treat `original_name` and `mime_type` as untrusted. Strip directory components, normalize Unicode, reject control characters, and generate safe local save paths. |
| **Malicious executable execution** | Never auto-open or auto-execute downloaded files. Flag risky extensions (`.exe`, `.bat`, `.sh`, `.apk`, `.dmg`, `.pkg`, `.app`, `.msi`, etc.) in the UI before acceptance and after download. |
| **DoS / memory exhaustion** | Stream uploads/downloads directly to S3/disk; enforce max file size, max files per transfer, and per-IP/user rate limits. |
| **Stale sensitive data** | Enforce server-side `expires_at` checks on all endpoints; run periodic cleanup jobs to delete expired S3 objects and scrub/expire records. |
| **LAN spoofing / MITM** | Use TLS with certificate pinning or ephemeral shared pairing secret/PIN confirmation before transferring bytes over LAN. |
