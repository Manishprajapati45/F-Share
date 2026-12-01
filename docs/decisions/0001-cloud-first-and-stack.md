# ADR 0001: Cloud-First MVP, Clean Transfer Engine, and Tech Stack

- **Date:** 2026-12-01
- **Status:** Accepted

## Context
We are building a cross-platform file-sharing system combining cloud/server transfers (Blip-style) and local network transfers (LocalSend-style). Local discovery (mDNS) and direct peer-to-peer LAN HTTPS vary across iOS, Android, macOS, Windows, and Linux due to OS sandboxing, permissions, and firewall rules.

## Decision
1. **Build the Cloud Transfer MVP first (Phases 1–7)** before implementing mDNS discovery and direct LAN transport (Phases 8–9).
2. **Keep file bytes out of FastAPI and PostgreSQL:** Use short-lived presigned URLs (and tus/multipart for large resumable uploads) directly against private S3/MinIO object storage.
3. **Separate UI from Transfer Engine:** Define transport-agnostic transfer interfaces in Flutter so `CloudTransferProvider` and `LocalTransferProvider` share progress, history, and verification UX.
4. **Use standard, reviewed cryptography only:** TLS/HTTPS, OS CSPRNG tokens (`secrets.token_urlsafe`), SHA-256 integrity checks, and Argon2/bcrypt for optional passwords.

## Consequences
- We reach a working, end-to-end testable product much faster.
- Every target OS's LAN permissions (macOS Local Network privacy, iOS `NSLocalNetworkUsageDescription`, Android `NEARBY_WIFI_DEVICES` / multicast lock, Windows Firewall) can be validated systematically in Phases 8–9 without blocking the cloud core.
