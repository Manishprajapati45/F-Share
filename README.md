# F-Share — Secure and Fast

A cross-platform file-sharing application inspired by **Blip** and **LocalSend**, targeting **Android**, **Windows**, **macOS**, and **Linux** (+ iOS support). **F-Share** combines **zero-internet Direct LAN transfers** (ECDSA TLS fingerprint pinning + mDNS discovery + LAN QR/IP pairing) with **authenticated Cloud transfers** (private S3/MinIO streaming, Gmail OTP Inbox, short codes, optional passwords, and resumable transfers).

---

## Core Capabilities

- **Exact Preserved Black & Gold F-Share UI:** `Home` | `Receive` | `More` mobile navigation, desktop sidebar, live transfer speed & ETA cards, and custom Gold-F branding.
- **Direct Local Wi-Fi / LAN Mode:** Zero-internet HTTPS streaming over local Wi-Fi, stale peer pruning, local-IP echo suppression, `X-File-Offset` resume, and TLS-pinned **Show LAN QR** / **Connect IP** fallback when routers isolate mDNS multicast.
- **Cloud Transfer & Email OTP Inbox:** Direct-to-S3/MinIO presigned single & `8 MiB` multipart uploads (`/files/{id}/parts` + `/resume-state`), HTTP `Range:` download resume, Gmail OTP login (`Send Code` -> `Verify`), 6-digit device pairing, and automatic expired-transfer cleanup.
- **Folders, History & Android Integration:** Recursive folder transfers (`Pick Folder` preserving safe `relativePath` trees), persistent `fshare_history.json`, public Android `Downloads/F-Share/` export via `MediaStore`, runtime permission prompts, and foreground transfer notifications.

---

## Project Documentation (Source of Truth)

| Document | Purpose |
| :--- | :--- |
| [DEVELOPMENT_STATUS.md](DEVELOPMENT_STATUS.md) | Live phase status, verified test runs, environment notes, and next steps |
| [ARCHITECTURE.md](ARCHITECTURE.md) | Split control-plane / data-plane design, LAN & Cloud flows, encryption clarity |
| [API_DOCUMENTATION.md](API_DOCUMENTATION.md) | REST, WebSocket, OTP auth, pairing, resume, and LAN HTTPS endpoints |
| [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) | PostgreSQL schema, Alembic migrations (`b7e4c19d3f12`), and Redis keyspaces |
| [SECURITY.md](SECURITY.md) | Implemented security controls and operational boundaries |
| [TESTING.md](TESTING.md) | Automated checks, `20 MiB` live Docker stress E2E, and iQOO Z6 Lite 5G QA checklist |
| [DEPLOYMENT.md](DEPLOYMENT.md) | `.env` reference, Docker prod overlay, Android keystore signing, and platform builds |
| [CHANGELOG.md](CHANGELOG.md) | Release and milestone changelog |

Additional reference notes remain in [`docs/`](docs/): [architecture](docs/architecture.md), [lan-platform-notes](docs/lan-platform-notes.md), [ADR 0001](docs/decisions/0001-cloud-first-and-stack.md).

---

## Quick Start (Local Development)

1. Configure environment variables:
   ```bash
   cp .env.example .env
   ```
2. Start PostgreSQL, Redis, MinIO, and FastAPI backend:
   ```bash
   docker compose up -d --build
   docker exec fileshare_api alembic upgrade head
   curl -fsS http://localhost:8000/health
   ```
3. Run automated verification suites:
   ```bash
   python3 -m unittest scripts/verify_phase1.py -v
   cd services/api && .venv/bin/ruff check . && .venv/bin/pytest -q
   cd ../../apps/client_flutter && flutter analyze && flutter test
   ```
4. Run F-Share locally:
   ```bash
   cd apps/client_flutter
   flutter pub get
   flutter run --dart-define=API_BASE_URL=http://localhost:8000
   ```

---

## Download & Install (End Users)

- **GitHub Releases:** Tag pushes (`v*.*.*`) publish **`F-Share-android.apk`**, **`F-Share-android.aab`**, **`F-Share-windows-x64.zip`** (`F-Share.exe`), **`F-Share-linux-x64.tar.gz`** (`./f-share`), **`F-Share-macos.dmg`** (`F-Share.app`), and **`F-Share-ios-unsigned.zip`** via [`.github/workflows/release.yml`](.github/workflows/release.yml).
- **Nearby LAN Mode** works directly on the same Wi-Fi without any internet server.
- **Cloud Mode** works across separate networks; configure your production server URL via `--dart-define=API_BASE_URL=https://...` or inside **Settings -> Cloud Backend API**.
