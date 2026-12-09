# F-Share — Changelog

All notable changes to **F-Share** are documented here.

---

## [v1.1.0] — 2026-12-09 (`c995179` .. HEAD)

### Added
- **Phase 6 Release Hardening & Multi-Platform Packaging:**
  - Added optional Android release keystore signing (`apps/client_flutter/android/app/build.gradle.kts` + `key.properties.example` + `.gitignore` rules) and split `src/debug` vs `src/main` `network_security_config.xml` so production APKs enforce HTTPS on public hosts.
  - Updated `.github/workflows/release.yml` with `F-Share-*` release artifact filenames (`F-Share-android.apk`, `F-Share-android.aab`, `F-Share-windows-x64.zip`, `F-Share-linux-x64.tar.gz`, `F-Share-macos.dmg`, `F-Share-macos.zip`, `F-Share-ios-unsigned.zip`) and optional CI Android keystore decoding.
  - Finalized production Nginx/TLS guidance (`infra/nginx/fileshare.conf`, `DEPLOYMENT.md`) and user quick-start (`README.md`).
- **Phase 5 Testing, Stress & Security Verification:**
  - Added backend Phase 5 security suite (`services/api/tests/test_security_phase5.py`): null-byte & path-traversal rejection matrix, 5-attempt password brute-force lockout, strict `max_downloads` enforcement, cross-user Inbox `403`, forged device token blocking (`401`), and security headers verification (`32` total Pytest cases passing).
  - Added Flutter Phase 5 stress & security suite (`apps/client_flutter/test/phase5_stress_security_test.dart`): `16 MiB` LAN TLS pause/resume + SHA-256 match, LAN `413`/auth/traversal hardening, Cloud HTTP `Range` pause/resume + tampered SHA-256 rejection, and History terminal status preservation (`32` total Flutter tests passing).
  - Added live Docker integration script (`scripts/verify_phase5_live.py`) verifying `20 MiB` (`3`-part `8+8+4 MiB`) MinIO multipart upload pause/resume, `2x` HTTP `Range` (`206`) download + SHA-256 integrity, Redis OTP lockout, and device pairing against live containers.
- **Phase 4 Cross-Platform Client & Native Integration:**
  - **OTP Auth & Device Pairing Wiring:** Connected `AppState`, `ReceiveScreen`, `SettingsScreen`, and `DevicesScreen` to `/api/v1/auth/otp/*`, device registration + 45s heartbeats, and 6-digit pairing request/confirm/list/revoke flows.
  - **Pause, Resume, Cancel & Retry (Cloud + LAN):** Added `TransferStatus.paused`, Cloud multipart checkpoint recording (`/files/{id}/parts` + `/resume-state`), HTTP `Range:` download resume preserving `.part` files, and LAN offset resume (`GET /lan/v1/sessions/{id}/status` + `X-File-Offset`).
  - **Folder Sending (`Pick Folder` / `stageFolder`):** Recursive directory staging with safe sanitized `relativePath` reconstruction across Cloud & LAN transfers.
  - **Persistent Identity, History & Offline Fixes:** Persisted `localDeviceId` (`fshare_prefs.json`), `LanTlsIdentity` (`fshare_identity.json`), and resumable transfer history (`fshare_history.json`) with server sync (`syncServerHistory`), interactive history sheet, Open Downloads, and Clear History; filtered ghost self-echoes by local IP & stale `90s` TTL.
  - **Android Native Storage & Foreground Service:** Added `MainActivity.kt` (`MethodChannel("com.fshare.app/platform")`), `FShareTransferService.kt`, `PlatformBridge`, runtime `POST_NOTIFICATIONS` / `NEARBY_WIFI_DEVICES` prompts, and `MediaStore.Downloads` export into public `Downloads/F-Share/`.
  - **Manual LAN QR & IP Fallback:** Added `Show LAN QR` (`fshare-lan://pair?...&fp=...` TLS-pinned) and `Connect IP` fallback in `NearbyScreen` (keeping camera QR scanner strictly on Android/iOS phones).
  - **Phase 4 Test Suite:** Added `test/phase4_resume_folders_test.dart` covering folder manifests, path traversal safety, Cloud OTP + multipart pause/resume, LAN offset resume, and stale self-peer filtering (28 total Flutter tests passing).
- **Phase 3 Backend Hardening:**
  - Added Redis 7 service (`docker-compose.yml`), Redis-backed OTP store, `60s` device online presence (`POST /api/v1/devices/heartbeat`), and Redis sliding-window rate limiter with test fallback.
  - Added Email OTP verification (`POST /api/v1/auth/otp/request`, `/verify`, `GET /api/v1/auth/me`) and secured `GET /api/v1/transfers/inbox` with verified session bearer tokens (`401`/`403`).
  - Added cryptographic device metadata & pairing endpoints (`/api/v1/devices/me`, `/api/v1/pairings/*`).
  - Added resumable Cloud multipart part tracking (`POST /files/{file_id}/parts`, `GET /resume-state`), safe folder `relative_path` validation, durable `/api/v1/transfers/history`, and Alembic migration `b7e4c19d3f12`.
- **Phase 1 & 2 Project Documentation Suite:** Added root `ARCHITECTURE.md`, `API_DOCUMENTATION.md`, `DATABASE_SCHEMA.md`, `SECURITY.md`, `DEVELOPMENT_STATUS.md`, `TESTING.md`, `DEPLOYMENT.md`, and `CHANGELOG.md`.
- **Cloud Email Sharing & Inbox (`c995179`):** Added `sender_email` and `recipient_email` columns (`a4c9e21f7b30`), `GET /api/v1/transfers/inbox`, Home `Cloud` Gmail quick-send card, Receive `Cloud Inbox (Gmail)`, and Settings email persistence (`fshare_prefs.json`).
- **Phone-Only In-App QR Scanner (`c995179`, `0e368a3`):** Integrated `mobile_scanner` on Android & iOS phones while keeping laptops/desktops (`macOS`, `Windows`, `Linux`) QR-generation-only.

### Changed
- Standardized native executable/bundle names from `client_flutter`/`FileShare` to **`F-Share`** across Windows (`F-Share.exe`), Linux (`f-share`), and macOS (`F-Share.app`, `Info.plist`).
- **Mobile Navigation (`c995179`):** Swapped bottom navigation tabs to **`Home` | `Receive` | `More`**, removed `Live Sharing & Speed` from `More`, and placed **`Transfer History`** inside `More`.

### Fixed
- Rejected embedded `\x00` null bytes cleanly (`422`) in backend `sanitize_relative_path` (`services/api/app/core/filename_utils.py`) and added `"PATCH"` to CORS `allow_methods` (`services/api/app/main.py`).
- Closed keep-alive connections cleanly on HTTP `413` aborts and validated `/lan/v1/prepare` file IDs (`400` instead of `500`) in `LocalLanServer`.
- Preserved local `Completed`/`Cancelled`/`Rejected` status badges during `AppState.syncServerHistory()` and mapped `'downloading'`/`'transferring'` in `CloudApiClient._parseStatus`.
- Styled dark-mode `SnackBarThemeData`, removed duplicate Cloud Email card in `SettingsScreen`, replaced raw socket stack traces with user-friendly messages, hid the redundant Settings icon when already viewing `Settings`, and fixed `LocalLanClient` pause abort handling.
- Aligned `infra/deployment/docker-compose.prod.yml` environment variables with `services/api/app/core/config.py` and added internal `redis`.
- Pinned `opentelemetry-api>=1.20.0,<1.46.0` in `services/api/pyproject.toml` to resolve a Docker runtime `TypeError` in `fastapi.telemetry._asgi`.

---

## [v1.0.4] — 2026-12-03
- Rebranded application to **F-Share** ("Secure and Fast") with custom Gold-F logo across Android, macOS, iOS, Windows, and Linux.

## [v1.0.3] — 2026-12-03
- Redesigned Black & Gold F-Share UI, added real-time sharing speed display, and automatic LAN/Cloud hybrid routing.

## [v1.0.2] — 2026-12-02
- Fixed dual-stack LAN server binding, IPv4 mDNS TXT advertisement, automatic LAN discovery startup, macOS entitlements, and Android HTTP network security config.

## [v1.0.1] — 2026-12-02
- Added macOS `.dmg` packaging to `.github/workflows/release.yml`.

## [v1.0.0] — 2026-12-02
- Initial multi-platform release configuration and verified debug Android APK pipeline (`file_picker 13.4.1`, SDK 36).
