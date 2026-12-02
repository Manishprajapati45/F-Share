# Deployment, Operations & Platform Build Guide

This guide covers local development, production deployment with Docker Compose + Nginx TLS, database operations, expired-transfer cleanup, and native client build requirements.

---

## 1. Local Development Quickstart (macOS / Linux / Windows)

### Prerequisites
- Docker Desktop / Docker Engine with Compose v2
- Python 3.12+ (for local backend testing)
- Flutter SDK 3.x+ (for running/testing the client app)

### Backend Stack
1. Copy `.env.example` to `.env` (or generate strong local secrets) and configure `POSTGRES_PASSWORD`, `MINIO_ROOT_PASSWORD`, `JWT_SECRET_KEY`, `S3_ENDPOINT`, and `S3_PUBLIC_ENDPOINT`.
2. Start PostgreSQL, MinIO, and the FastAPI control plane:
   ```bash
   docker compose up -d --build
   ```
3. Run database migrations (first boot or after pulling schema updates):
   ```bash
   docker compose exec api alembic upgrade head
   ```
4. Verify health:
   ```bash
   curl -fsS http://localhost:8000/health
   ```
   Expected response includes `"status": "ok"` and `"database": "ok"`.

### Flutter Client
```bash
cd apps/client_flutter
flutter pub get
flutter run --dart-define=API_BASE_URL=http://localhost:8000
```
- For a physical device on the same LAN, replace `localhost` with your Mac/PC LAN IP (for example, `http://192.168.1.42:8000`) and ensure `S3_PUBLIC_ENDPOINT` in `.env` uses that same reachable LAN IP so presigned MinIO URLs work from mobile devices.

---

## 2. Production Deployment (Docker Compose + Nginx TLS)

1. Provision a server with Docker and a DNS `A`/`AAAA` record pointing to the host (for example `fileshare.example.com`).
2. Issue TLS certificates (for example with Certbot) under `/etc/letsencrypt/live/fileshare.example.com/`.
3. Update [fileshare.conf](../infra/nginx/fileshare.conf) `server_name` and certificate paths to match your domain.
4. Set production values in `.env`:
   - `APP_ENV=production`
   - Strong random `POSTGRES_PASSWORD`, `MINIO_ROOT_PASSWORD`, and `JWT_SECRET_KEY`
   - `CORS_ALLOWED_ORIGINS` restricted to your frontend origin(s)
   - `S3_PUBLIC_ENDPOINT` pointing to your public HTTPS object-storage endpoint (or `https://fileshare.example.com/s3` if proxying MinIO through Nginx)
5. Validate the merged Compose configuration:
   ```bash
   docker compose -f docker-compose.yml -f infra/deployment/docker-compose.prod.yml config >/dev/null
   ```
6. Start the production stack (which hides `postgres`, `minio`, and `api` host ports behind `nginx` and runs the `cleanup` worker):
   ```bash
   docker compose -f docker-compose.yml -f infra/deployment/docker-compose.prod.yml up -d --build
   ```
7. Apply Alembic migrations:
   ```bash
   docker compose -f docker-compose.yml -f infra/deployment/docker-compose.prod.yml exec api alembic upgrade head
   ```

---

## 3. Operations, Cleanup & Data Retention

### Retention Policy & Cleanup Worker
- Transfers expire automatically after `expires_in_hours` (default `24h`, capped at `168h` via `MAX_TRANSFER_EXPIRY_HOURS`).
- **In-process API cleanup:** When `APP_ENV != test`, the FastAPI `lifespan` runs a periodic cleanup loop every `CLEANUP_INTERVAL_SECONDS` (default `300s`).
- **Dedicated production worker / cron:** `infra/deployment/docker-compose.prod.yml` runs a standalone `cleanup` service calling:
  ```bash
  python -m app.services.cleanup_service
  ```
- Each pass deletes expired objects from S3/MinIO, clears `short_code`, increments `token_version` (invalidating issued receiver/sender tokens), marks transfers `expired` and file upload rows `deleted`, and writes safe metadata audit logs.

### PostgreSQL Backup & Restore
- **Backup:**
  ```bash
  docker compose exec -T postgres pg_dump -U "${POSTGRES_USER:-fileshare}" "${POSTGRES_DB:-fileshare}" > backup_$(date +%Y%m%d_%H%M%S).sql
  ```
- **Restore:**
  ```bash
  cat backup.sql | docker compose exec -T postgres psql -U "${POSTGRES_USER:-fileshare}" "${POSTGRES_DB:-fileshare}"
  ```

---

## 4. Platform Build & Verification Matrix

### Verified on Current Development Host (Apple Silicon macOS)
| Component | Verification Status | Notes |
| --- | --- | --- |
| FastAPI Control Plane + PostgreSQL + MinIO | Implemented & tested | `ruff`, `pytest`, and Docker integration checks verified locally |
| Flutter Shared UI, Cloud Transfer, LAN Discovery, TLS Direct LAN, Hybrid Fallback | Implemented & unit/widget tested | `flutter analyze` and `flutter test` verified locally |
| Native macOS / iOS Release Builds | Not compiled on this machine | Full Xcode (with iOS/macOS platform SDKs & CocoaPods signing) is required on macOS |
| Native Android APK / AAB Release Builds | Not compiled on this machine | Android Studio / Android SDK `cmdline-tools` + signing keystore required |
| Windows / Linux Desktop Builds | Code structured, not compiled on this machine | Must be built on target Windows (`flutter build windows`) and Linux (`flutter build linux`) hosts |

### Automated Multi-Platform Builds via GitHub Actions
The repository includes [ci.yml](../.github/workflows/ci.yml) (runs on every push/PR) and [release.yml](../.github/workflows/release.yml) (builds and attaches release packages to **GitHub Releases**):

1. Optional: In GitHub **Settings -> Secrets and variables -> Actions -> Variables**, add `API_BASE_URL` (for example `https://share.yourdomain.com`).
2. Either push a version tag:
   ```bash
   git tag v1.0.0
   git push origin v1.0.0
   ```
   **or** open GitHub **Actions -> Build & Publish Multi-Platform Releases -> Run workflow** (you can pass `tag_name` and `api_base_url` directly in the UI).
3. GitHub Actions builds and publishes:
   - `FileShare-android.apk` & `FileShare-android.aab`
   - `FileShare-windows-x64.zip`
   - `FileShare-linux-x64.tar.gz`
   - `FileShare-macos.dmg` & `FileShare-macos.zip`
   - `FileShare-ios-unsigned.zip` (unsigned iOS bundle; TestFlight / App Store installation on iPhones requires Apple Developer signing in Xcode/App Store Connect)

### Release Build Commands (Target Host / CI)
- **macOS:** `flutter build macos --release --dart-define=API_BASE_URL=https://fileshare.example.com` (requires full Xcode + notarization entitlements for mDNS/LAN network access)
- **iOS:** `flutter build ipa --release --dart-define=API_BASE_URL=https://fileshare.example.com` (requires Xcode, Apple Developer provisioning profile, and `NSLocalNetworkUsageDescription` + `_fileshare._tcp` Bonjour entries in `Info.plist`)
- **Android:** `flutter build appbundle --release --dart-define=API_BASE_URL=https://fileshare.example.com` (requires Android SDK, release `key.properties`, and runtime Wi-Fi/location/nearby permissions)
- **Windows:** `flutter build windows --release --dart-define=API_BASE_URL=https://fileshare.example.com` (Windows 10/11 + Visual Studio C++ Desktop workload + firewall rule for direct LAN TCP port)
- **Linux:** `flutter build linux --release --dart-define=API_BASE_URL=https://fileshare.example.com` (GTK3/Ninja + `avahi-daemon` / `libnss-mdns` for mDNS discovery)
