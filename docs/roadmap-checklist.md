# Implementation Checklist

This document tracks progress across all 10 phases of the project. Do not advance to the next phase while critical errors in the current phase remain unresolved.

## Phase 1: Project Planning and Environment Setup
- [x] Read and analyze full project roadmap PDF
- [x] Define final architecture (Cloud, Local, Hybrid) & threat model
- [x] Create monorepo directory structure & initialize Git
- [x] Create `.env.example`, `.gitignore`, `docker-compose.yml`, and environment check script
- [x] Verify local toolchain on MacBook Air M5 (`flutter`, `dart`, `docker`, `python3`, `git`, `.env`)

## Phase 2: Flutter Frontend Foundation
- [x] Initialize Flutter app in `apps/client_flutter` (macOS, Android, iOS, Linux, Windows runners)
- [x] Configure Material 3 light/dark themes, responsive shell (desktop sidebar + mobile bottom bar/drawer), and navigation
- [x] Scaffold all 10 application screens with clean architecture layers (`app/`, `core/`, `features/`)
- [x] Add unit & widget tests and verify `flutter analyze` and `flutter test` pass (9/9 tests passing)

## Phase 3: FastAPI Backend Foundation
- [x] Initialize Python project (`services/api`) with FastAPI, Pydantic Settings, Ruff, Pytest
- [x] Implement `/health` & `/api/v1/health`, structured error handling, CORS, security headers, and request-ID logging
- [x] Build API container image (`infra/docker/api.Dockerfile`) and verify `ruff` + `pytest` pass (7/7 tests passing)

## Phase 4: PostgreSQL Database and Models
- [x] Configure SQLAlchemy 2.0 engine, session lifecycle, & Alembic migrations
- [x] Implement & migrate tables: `users`, `devices`, `transfers`, `transfer_files`, `transfer_events`
- [x] Implement device registration, transfer creation, authorized lookup, expiry, and revocation endpoints + tests (10/10 Pytest passing)

## Phase 5: Cloud File Upload and Download
- [x] Integrate MinIO / S3-compatible private bucket client (`cgr.dev/chainguard/minio` + `boto3` s3v4 path-style)
- [x] Implement presigned single-PUT & multipart resumable upload + scoped download authorization endpoints
- [x] Implement Flutter streaming upload/download (`http.StreamedRequest`) & chunked SHA-256 verification
- [x] Add end-to-end transfer tests (12/12 Pytest, 11/11 Flutter tests, and live MinIO + PostgreSQL roundtrip)

## Phase 6: Sharing Links, QR Codes, and Transfer Codes
- [x] Generate unguessable share links, QR code UI (`qr_flutter`), and rate-limited short transfer codes (`POST /api/v1/transfers/resolve-code`)
- [x] Implement recipient preview screen + explicit Accept / Reject flow with filename privacy when password-locked
- [x] Add optional scrypt password protection, brute-force lockout, short-code expiry, and download-count limits (15/15 Pytest, 11/11 Flutter tests)

## Phase 7: Real-Time Transfer Progress
- [x] Implement authenticated WebSocket endpoint (`WS /api/v1/transfers/{id}/events`) and pub/sub hub
- [x] Stream real-time byte-accurate upload/download progress (`POST /api/v1/transfers/{id}/progress`) & recipient status updates
- [x] Add Flutter `TransferRealtimeClient` with automatic HTTP polling fallback (`17/17` Pytest, `13/13` Flutter tests passing)

## Phase 8: Local Device Discovery
- [x] Implement mDNS / DNS-SD advertisement and discovery (`_fileshare._tcp` via `bonsoir 7.1.6`)
- [x] Configure OS permissions & entitlements (`macOS`, `iOS`, `Android`) and document platform requirements (`docs/lan-platform-notes.md`)
- [x] Populate **Nearby Devices** screen with live peer availability and selection (`16/16` Flutter tests passing)

## Phase 9: Direct LAN File Transfer
- [x] Implement embedded local HTTPS server (`LocalLanServer`) & ECDSA X.509 certificate pinning (`LanTlsIdentity`, `LocalLanClient`)
- [x] Implement incoming LAN transfer approval prompt, streaming SHA-256 verification, & zero-cloud-byte direct LAN transfers
- [x] Implement Hybrid mode route recommendation without silent fallback (`19/19` Flutter tests passing)

## Phase 10: Security, Testing, and Deployment
- [x] Add rate limiting, MIME/signature checks, cleanup background worker, and Nginx TLS config
- [x] Run full Pytest (`21/21`), Flutter (`19/19`), repo (`3/3`), and live Docker + MinIO E2E smoke checks
- [x] Prepare platform build checklists (`macOS`, `Android`, `Windows`, `Linux`, `iOS`) & production deployment guide (`docs/deployment.md`)
