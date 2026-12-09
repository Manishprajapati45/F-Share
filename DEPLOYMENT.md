# F-Share — Deployment & Build Guide

This guide documents **actual environment variables** read by `services/api/app/core/config.py` (`Settings`), production VPS rollout, Android release signing, and multi-platform builds.

---

## 1. Environment Variables (Exact Keys from `config.py`)

Copy `.env.example` -> `.env` and set strong values:

| Variable | Local Dev Default | Production Requirement |
| :--- | :--- | :--- |
| `APP_ENV` | `development` | `production` |
| `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD` | `fileshare`, `fileshare_user`, random | Strong random password |
| `DATABASE_URL` | Set by Docker Compose | Same PostgreSQL connection string |
| `SECRET_KEY` | dev placeholder | **32+ random chars** (API fails fast if weak in production) |
| `TOKEN_PEPPER` | dev placeholder | **32+ random chars** (do not rotate casually; invalidates existing hashed tokens) |
| `PUBLIC_SHARE_BASE_URL` | `http://<MAC_LAN_IP>:8000` | `https://share.yourdomain.com` |
| `S3_ENDPOINT_URL` | `http://minio:9000` (inside Compose) | `http://minio:9000` or managed S3 endpoint |
| `S3_PUBLIC_ENDPOINT_URL` | `http://<MAC_LAN_IP>:9000` | Public HTTPS S3/MinIO subdomain (e.g., `https://s3.yourdomain.com`; avoid path rewrites for AWS SigV4) |
| `S3_BUCKET_NAME`, `S3_ACCESS_KEY`, `S3_SECRET_KEY` | `fileshare-private` + MinIO keys | Strong MinIO/S3 keys (`AUTO_CREATE_BUCKET=false` after bucket init) |
| `CORS_ORIGINS` | `["http://localhost:3000","http://localhost:8080"]` | Restrict to your web/admin origin(s) |
| `REDIS_URL` | `redis://localhost:6379/0` (Compose uses `redis://redis:6379/0`) | Internal Compose Redis 7 (`ports: !reset []` in prod) |
| `SMTP_HOST`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_FROM_EMAIL` | Empty (dev OTP returns locally) | Configure real SMTP TLS credentials for production Email OTP delivery |
| `MINIO_ROOT_USER`, `MINIO_ROOT_PASSWORD` | Set in `.env` | Strong root credentials |

Generate strong secrets locally with Python:
```bash
python3 -c 'import secrets; print("SECRET_KEY=" + secrets.token_urlsafe(48)); print("TOKEN_PEPPER=" + secrets.token_urlsafe(48))'
```

---

## 2. Local Development Stack (Docker Compose)

```bash
cp .env.example .env
docker compose up -d --build
docker exec fileshare_api alembic upgrade head
curl -fsS http://localhost:8000/health
```

- When testing on a physical phone (**iQOO Z6 Lite 5G**) over home Wi-Fi, set `PUBLIC_SHARE_BASE_URL=http://<YOUR_MAC_WIFI_IP>:8000` and `S3_PUBLIC_ENDPOINT_URL=http://<YOUR_MAC_WIFI_IP>:9000` in `.env`, then run `docker compose up -d`.

---

## 3. Production Server Deployment (VPS + Nginx + TLS)

1. Point DNS (`A`/`AAAA`) for `share.yourdomain.com` and `s3.yourdomain.com` to your Linux VPS.
2. Open firewall ports **`80/tcp`**, **`443/tcp`**, and SSH **`22/tcp`** only (keep PostgreSQL `5432`, Redis `6379`, and MinIO `9000/9001` internal).
3. Obtain Let's Encrypt TLS certificates with Certbot under `/etc/letsencrypt/live/...`.
4. Update `infra/nginx/fileshare.conf` with your domain and dedicated `s3.` server block for MinIO presigned URLs.
5. Launch production stack with the cleanup worker and run DB migrations:
   ```bash
   docker compose -f docker-compose.yml -f infra/deployment/docker-compose.prod.yml up -d --build
   docker exec fileshare_api alembic upgrade head
   ```
6. Schedule encrypted PostgreSQL backups (`pg_dump`) off-host.

---

## 4. Android Release Signing & Network Security

- Release builds enforce HTTPS (`apps/client_flutter/android/app/src/main/res/xml/network_security_config.xml`) with loopback-only exceptions; debug builds (`src/debug/...`) continue allowing local LAN HTTP testing.
- **Local Keystore Setup:**
  1. Generate a Java release keystore (keep it backed up safely outside Git):
     ```bash
     keytool -genkey -v -keystore apps/client_flutter/android/upload-keystore.jks \
       -keyalg RSA -keysize 2048 -validity 10000 -alias fshare
     ```
  2. Copy `apps/client_flutter/android/key.properties.example` to `apps/client_flutter/android/key.properties` and fill your passwords (`.gitignore` excludes both `.properties` and `.jks`).
- **GitHub Actions CI Signing Secrets:** Add `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` under repository **Settings -> Secrets and variables -> Actions**.

---

## 5. Multi-Platform Client Builds (`apps/client_flutter`)

Replace `https://share.yourdomain.com` with your production API URL:

- **Android Debug APK:**
  ```bash
  cd apps/client_flutter
  flutter build apk --debug --dart-define=API_BASE_URL=https://share.yourdomain.com
  ```
- **Android Release APK & AAB (`build.gradle.kts` auto-signs when `key.properties` exists):**
  ```bash
  flutter build apk --release --dart-define=API_BASE_URL=https://share.yourdomain.com
  flutter build appbundle --release --dart-define=API_BASE_URL=https://share.yourdomain.com
  ```
- **macOS Release App / DMG (`F-Share.app` — requires Xcode):**
  ```bash
  flutter build macos --release --dart-define=API_BASE_URL=https://share.yourdomain.com
  ```
- **Windows Release (`F-Share.exe` — run on Windows 10/11):**
  ```powershell
  flutter build windows --release --dart-define=API_BASE_URL=https://share.yourdomain.com
  ```
- **Linux Release (`./f-share` — run on Ubuntu/Debian with `libgtk-3-dev`):**
  ```bash
  flutter build linux --release --dart-define=API_BASE_URL=https://share.yourdomain.com
  ```
- **GitHub Actions Multi-Platform Release:** Pushing a tag (`v*.*.*`) triggers [`.github/workflows/release.yml`](.github/workflows/release.yml) to build and publish `F-Share-android.apk`, `F-Share-android.aab`, `F-Share-windows-x64.zip`, `F-Share-linux-x64.tar.gz`, `F-Share-macos.dmg`, `F-Share-macos.zip`, and `F-Share-ios-unsigned.zip`.
