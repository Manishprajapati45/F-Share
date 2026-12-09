# F-Share — Security Architecture & Threat Model

## 1. Core Security Principles

1. **Zero Secret Leakage:** No database passwords, S3 access keys, or signing peppers are ever shipped inside Flutter client binaries.
2. **Honest Cryptography Claims:** F-Share guarantees **Transport Encryption (HTTPS/TLS)** in both Cloud and LAN modes plus **Private Scoped Object Storage** with short expiry. F-Share will **not** claim Zero-Knowledge Cloud End-to-End Encryption (E2EE) unless client-side chunk AEAD encryption (`#key=` never sent to server) is implemented and verified.
3. **Never Auto-Execute Received Files:** All downloads require explicit recipient approval, verify SHA-256 digests into `.part` staging before moving, sanitize filenames/relative paths, and warn before accepting risky executable types.

---

## 2. Currently Implemented Controls (Verified in Codebase)

| Control | Implementation | Location |
| :--- | :--- | :--- |
| **Capability Token & Session Auth** | Sender, recipient, device tokens, and `sess1.*` user session tokens use CSPRNG / `HMAC-SHA256` with constant-time `hmac.compare_digest`; Email OTP protects `GET /api/v1/transfers/inbox` (`401`/`403`) | `services/api/app/core/security.py`, `auth_service.py` |
| **Revocable Short-Code Claims** | Short codes (6 chars, `30m` expiry) mint HMAC-signed `claim1.<payload>.<sig>` bound to `transfer_id` + `token_version` | `services/api/app/core/security.py` |
| **Password Lockout** | Optional transfer passwords hashed with memory-hard `scrypt(n=16384,r=8,p=1)` and locked at `423 Locked` after 5 wrong attempts | `services/api/app/services/transfer_service.py` |
| **Private Object Storage** | MinIO bucket is private; presigned `PUT`/`GET` URLs are scoped per object key with `900s` TTL (`safe_content_disposition_filename` forced) | `services/api/app/services/storage_service.py` |
| **Filename & MIME Validation** | Directory components & control chars stripped server-side and client-side; `type/subtype` MIME regex enforced | `services/api/app/core/filename_utils.py`, `formatters.dart` |
| **LAN TLS Fingerprint Pinning** | Embedded LAN server generates ECDSA P-256 X.509 cert; `LocalLanClient` verifies cert DER SHA-256 against advertised fingerprint | `lan_tls_identity.dart`, `local_lan_client.dart` |
| **Production Fail-Fast Secrets** | `Settings.validate_production_safety()` rejects default/insecure `secret_key` or `token_pepper` in `staging`/`production` | `services/api/app/core/config.py` |
| **TTL Cleanup** | Expired transfers delete MinIO objects, clear `short_code`, bump `token_version`, and reject further access (`410 Gone`) | `services/api/app/services/cleanup_service.py` |

---

## 3. Open Security Gaps (Tracked for Phases 3–6)

| Priority | Gap / Risk | Mitigation Plan |
| :--- | :--- | :--- |
| **P0 (Resolved in Phase 3)** | ~~`GET /api/v1/transfers/inbox?email=...` had no auth~~ — Now enforces verified Email OTP `sess1.*` bearer session matching `recipient_email`. | Complete on backend; Flutter client integration in Phase 4. |
| **P1 (High)** | **Global Android Cleartext HTTP (`cleartextTrafficPermitted="true"`):** Allows plain HTTP to remote hosts on Android if misconfigured. | Restrict cleartext HTTP strictly to local RFC-1918 LAN IPs or dev builds; enforce HTTPS in production release flavor. |
| **P1 (High)** | **Unwired Flutter Auth & Device Credentials:** Flutter `AppState` does not yet call `/auth/otp/*`, `/devices`, or `/pairings` endpoints. | Wire persisted `device_id`, `device_token`, and OTP session login cleanly in Phase 4. |
| **P1 (High)** | **Android Release Signed with Debug Key (`build.gradle.kts`):** Debug keys cannot ship safely to Play Store or protect app updates. | Add release `signingConfig` backed by gitignored `android/key.properties` and private `.jks` keystore in Phase 6. |
| **P2 (Medium)** | **Single-Process WebSocket Hub & Unbounded LAN Pre-Accept Queue:** Redis now backs rate limits/OTP/presence, while `realtime_hub` WS broadcast remains in-process and LAN `/prepare` lacks queue caps. | Add Redis pub/sub fan-out for multi-worker WS if scaling >1 Uvicorn worker, plus LAN session caps in Phase 4. |
| **P2 (Medium)** | **LAN Ephemeral Identity:** Regenerating TLS cert on every launch prevents persistent trusted device pinning. | Persist `LanTlsIdentity` cert + keypair cleanly in app support directory so paired devices verify stable fingerprints. |
| **P3 (Optional)** | **Cloud Content Privacy vs. Server Admin:** MinIO stores unencrypted file bytes temporarily until expiry. | Document transport-only model transparently; offer optional client-side AEAD encryption (`#key=` URL fragment) as an opt-in Phase 4 enhancement. |

---

## 4. Reporting & Production Checklist

- Never commit `.env`, `.jks` keystores, or TLS private keys.
- In production (`APP_ENV=production`), configure HTTPS via Nginx + Let's Encrypt (`infra/nginx/fileshare.conf`), set `AUTO_CREATE_BUCKET=false`, restrict `CORS_ORIGINS`, and run the dedicated `cleanup` service.
