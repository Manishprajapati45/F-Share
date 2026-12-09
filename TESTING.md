# F-Share — Testing Guide

This document defines the exact automated, integration, stress, security, and real-device test procedures for **F-Share**.

---

## 1. Automated Test Suites

### Repo Environment & Config Check
```bash
python3 -m unittest scripts/verify_phase1.py -v
./scripts/check_env.sh
```

### Backend Lint & Pytest (`services/api`)
```bash
cd services/api
.venv/bin/ruff check .
.venv/bin/pytest -v
```
- Verified coverage (**32 Pytest cases**, SQLite test DB + `FakeObjectStorage` + in-memory ephemeral fallback):
  - Cloud single & multipart transfers, revocation, expiry & background S3 object cleanup.
  - Email OTP auth, 5-attempt OTP lockout (`429 otp_locked`), cross-user Inbox isolation (`403`), and device presence/pairing lifecycle.
  - Security headers (`X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`), MIME header injection rejection, null-byte & path-traversal rejection matrix on `relative_path`, 5-attempt password lockout (`transfer_password_locked`), strict `max_downloads` enforcement, and forged device token blocking (`401`).

### Flutter Analyzer & Widget/Unit/Stress Tests (`apps/client_flutter`)
```bash
cd apps/client_flutter
flutter analyze
flutter test
```
- Verified coverage (**32 Flutter tests**):
  - Navigation (`Home` | `Receive` | `More` on mobile, desktop sidebar), dark/light themes, risky extension badges, speed/ETA formatters, and phone-only QR camera scanner gating.
  - Cloud API multipart pause (`TransferPausedException`), `/resume-state` skip-completed parts, HTTP `Range` partial download resume, tampered SHA-256 rejection, and OTP `Bearer` inbox auth.
  - **`16 MiB` LAN TLS Stress & Interruption Test:** Streams `16 MiB` over `LocalLanServer`/`LocalLanClient` with ECDSA TLS pinning, pauses at `>= 2 MiB`, verifies `.part` checkpoint, resumes via `X-File-Offset`, and confirms exact SHA-256 match.
  - **LAN Security Matrix:** Rejects oversized `/lan/v1/prepare` payloads (`413`) with clean socket teardown, enforces `401` bearer auth, rejects invalid IDs (`400`), and neutralizes `../../` traversal attempts.
  - mDNS self-echo IPv4/port/fingerprint filtering and `90s` stale peer pruning.

---

## 2. Live Docker Stack & 20 MiB Stress E2E Verification

Start PostgreSQL, Redis, MinIO, and FastAPI:
```bash
docker compose up -d --build
docker exec fileshare_api alembic upgrade head
./services/api/.venv/bin/python scripts/verify_phase5_live.py
```
`scripts/verify_phase5_live.py` executes end-to-end against live containers:
1. Live `/health` & security headers.
2. Live Redis OTP lockout (`429`) and verified cross-user Inbox isolation (`403`).
3. Live Postgres + Redis device heartbeat & 6-digit pairing lifecycle.
4. Real **`20 MiB` (`3`-part `8 + 8 + 4 MiB`) S3/MinIO multipart upload**, simulated network drop after Part 2, `/resume-state` verification, Part 3 completion, `2x` interrupted HTTP `Range` (`206 Partial Content`) downloads, and full SHA-256 match.

---

## 3. Android Studio & Physical Device Testing (**iQOO Z6 Lite 5G**)

### Connect Physical Phone via ADB
1. On **iQOO Z6 Lite 5G**: enable **Settings -> About Phone -> tap Software/Build Number 7x -> System -> Developer Options -> USB Debugging**.
2. Connect via USB (or Wireless Debugging on Android 11+) and verify:
   ```bash
   /opt/homebrew/share/android-commandlinetools/platform-tools/adb devices -l
   ```
3. Run F-Share directly on your phone (pointing Cloud mode to your Mac's current Wi-Fi IP):
   ```bash
   MAC_IP=$(ipconfig getifaddr en0)
   cd apps/client_flutter
   flutter run --dart-define=API_BASE_URL="http://${MAC_IP}:8000"
   ```

### Physical-Device Verification Matrix (Before Phase 6 Release)
- [ ] **Local Discovery & Direct Transfer:** Mac (`F-Share`) <-> iQOO Z6 Lite 5G on same Wi-Fi (zero internet), verify no ghost self-peer, verify SHA-256 match, inspect saved file in Android **Files / Downloads/F-Share**.
- [ ] **Phone Camera QR Scan:** Generate Cloud/LAN QR on laptop -> scan with iQOO Z6 Lite 5G camera inside `Receive -> Scan QR Code` or `Nearby -> Scan QR` -> verify automatic inspection/pairing & download.
- [ ] **Cloud Gmail Share & Inbox:** Send file from Mac -> Gmail -> verify OTP & accept on iQOO Z6 Lite 5G across mobile data (different network from Wi-Fi).
- [ ] **Large File & Pause/Resume:** Transfer a `>= 500 MB` file; toggle Airplane Mode / lock screen mid-transfer -> reconnect -> resume without restarting from `0%`.
- [ ] **Permission Denial Handling:** Deny Camera / Nearby Wi-Fi / Notifications cleanly and confirm friendly guidance (no crash).

---

## 4. Desktop Verification Targets (Phases 5–6)
- **macOS:** Requires full **Xcode.app + CocoaPods** installed locally (or runs via `.github/workflows/release.yml` on `macos-latest`) to produce `F-Share.app` and `FileShare-macos.dmg`. Notice **Android `assembleRelease`** on Apple Silicon requires Rosetta / Linux CI (or `flutter precache --android`) because Apple-bundled `darwin-x64/gen_snapshot` was absent locally.
- **Windows & Linux:** Built & packaged via GitHub Actions CI (`.github/workflows/release.yml`). Runtime checks on physical/VM Windows & Linux hosts (firewall port prompt, `avahi-daemon` UDP `5353`) remain pending on dedicated target machines.
