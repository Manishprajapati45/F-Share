# File-Sharing System (Blip + LocalSend Inspired)

A cross-platform file-sharing application supporting **Cloud/Server transfers** (across any network via short-lived links, QR codes, and short transfer codes), **Nearby LAN transfers** (direct device-to-device over Wi-Fi/LAN without routing file bytes through the cloud), and **Hybrid route selection**.

## Project Status

- **Completed:**
  - Phase 1 — Project Planning & Environment Setup
  - Phase 2 — Flutter Frontend Foundation (`flutter analyze`: 0 issues; `flutter test`: 9/9 passing)
  - Phase 3 — FastAPI Backend Foundation (`ruff check`: 0 issues; `pytest`: 7/7 passing)
  - Phase 4 — PostgreSQL Database & Models (Alembic migration applied; `pytest`: 10/10 passing)
  - Phase 5 — Cloud File Upload & Download (MinIO private S3 + multipart + streaming SHA-256)
  - Phase 6 — Sharing Links, QR Codes & Transfer Codes (QR UI, rate-limited codes, scrypt passwords)
  - Phase 7 — Real-Time Transfer Progress (Authenticated WebSockets, byte-accurate progress, polling fallback)
  - Phase 8 — Local Device Discovery (mDNS/DNS-SD via Bonsoir + macOS/iOS/Android permissions)
  - Phase 9 — Direct LAN File Transfer (HTTPS over LAN, TLS fingerprint pinning, Hybrid route prompt)
  - Phase 10 — Security Hardening, Full Testing & Production Deployment (`21/21` Pytest, `19/19` Flutter, `3/3` repo checks, live Docker/MinIO verified)
- **Status:** All 10 planned phases implemented (native macOS/iOS/Android/Windows/Linux release compilation requires target-platform SDKs/Xcode)
- **Architecture Strategy:** Cloud-first MVP, followed by Nearby LAN discovery and direct encrypted LAN transfer, unified under a clean transfer engine.

See [`docs/roadmap-checklist.md`](docs/roadmap-checklist.md) for the live phase-by-phase progress tracker.

## Download & Install (End Users)

- **Android, Windows, Linux, macOS:** Download prebuilt binaries from the repository's [GitHub Releases](https://github.com/Manishprajapati45/file-sharing-app/releases) page (built automatically by [`.github/workflows/release.yml`](.github/workflows/release.yml) when you push a `v*.*.*` tag or run the workflow manually in GitHub Actions).
  - **Nearby LAN Mode** works out of the box on the same Wi-Fi without any backend server.
  - **Cloud Mode** (across different networks) uses your deployed HTTPS backend URL — bake it in via the workflow's `api_base_url` input / `API_BASE_URL` repository variable, or enter it inside the app under **Settings -> Backend URL**.
- **iPhone / iPad:** Apple does not permit direct unsigned website `.ipa` installs for end users; distribute signed builds via **TestFlight** or the **App Store** using a Mac with full Xcode and an Apple Developer Program account (an unsigned iOS bundle artifact is also produced by CI for verification/signing).

## Technology Stack

| Layer | Choice | Purpose |
| --- | --- | --- |
| Client | Flutter + Dart (Material 3) | Cross-platform UI and modular transfer engine |
| Backend API | Python + FastAPI + WebSockets | Auth, transfer sessions, authorization, real-time events |
| Database | PostgreSQL + SQLAlchemy + Alembic | Transfer metadata, devices, events, expiry (never file bytes) |
| Object Storage | S3-compatible (MinIO locally) | Private buckets + short-lived presigned upload/download URLs |
| Local Discovery | mDNS / DNS-SD (RFC 6762 / 6763) | Zero-conf peer discovery on the same LAN |
| Local Transport | HTTPS over LAN | Authenticated, encrypted direct device-to-device transfer |
| Infrastructure | Docker, Docker Compose, Nginx | Local services & production reverse proxy |
| Testing | Pytest + Flutter Test | Unit, API, and integration tests |

## Quick Start (Phase 1 Environment)

1. Copy the environment template:
   ```bash
   cp .env.example .env
   ```
2. Run the environment check script to verify required tools on macOS:
   ```bash
   ./scripts/check_env.sh
   ```
3. Once Docker is installed, validate the Compose configuration:
   ```bash
   docker compose config
   ```

## Documentation

- [System Architecture](docs/architecture.md)
- [Initial API Contract](docs/api.md)
- [Threat Model & Security Controls](docs/threat-model.md)
- [Implementation Checklist](docs/roadmap-checklist.md)
- [Deployment & Platform Build Guide](docs/deployment.md)
- [ADR 0001: Cloud-First MVP & Stack Decisions](docs/decisions/0001-cloud-first-and-stack.md)
