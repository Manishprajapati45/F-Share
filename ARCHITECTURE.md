# F-Share — System Architecture

## 1. Architectural Invariant & UI Preservation Rule

1. **Existing Frontend Is Immutable Design Source:** The F-Share Flutter app (`apps/client_flutter`) defines the authoritative layouts, Black & Gold design language, logo, navigation (`Home`, `Receive`, `More` on mobile; sidebar on desktop), and user flows. New capabilities plug into `AppState` and backend services without redesigning existing screens.
2. **Control Plane vs. Data Plane Separation:** Large file bytes **never pass through FastAPI or PostgreSQL**.
   - **Local Mode (LAN):** Bytes stream directly peer-to-peer over pinned HTTPS (`LocalLanServer` <-> `LocalLanClient`).
   - **Internet Mode (Cloud / Relay):** Bytes stream directly between clients and private S3/MinIO object storage via short-lived presigned single-PUT or multipart URLs.

---

## 2. High-Level Target System Diagram (Phase 2 Blueprint)

```
+-----------------------------------------------------------------------+
|                       F-Share Flutter Client                          |
|  Android  |  Windows  |  macOS  |  Linux  |  (iOS compatible)         |
|                                                                       |
|  Existing UI Layer (Preserved Black & Gold Theme)                     |
|    └── AppState + Transfer Engine + Local Persistence (Prefs/History) |
|         ├── CloudTransferClient  (HTTPS REST + WebSocket + S3Stream)  |
|         ├── LocalDiscovery       (mDNS _fshare._tcp + QR IP Pairing)  |
|         └── LocalLanTransport    (Persisted ECDSA TLS + OffsetResume) |
+----------------------+---------------------------------+--------------+
                       |                                 |
     Control Plane     | HTTPS / WSS                     | Direct LAN HTTPS
     + S3 Presigned    v                                 v (Zero Internet)
+----------------------+-------+               +------------------------+
|    Nginx TLS Reverse Proxy   |               |   Peer F-Share Device  |
+----------------------+-------+               +------------------------+
                       |
                       v
+--------------------------------------+
|       FastAPI Backend (Control)      |
|  - Email OTP Auth & Device Sessions  |
|  - Pairing, Short Codes, Passwords   |
|  - Transfer State & Resume Manifests |
|  - WebSocket Hub                     |
+---+--------------------+-------------+
    |                    |                  +------------------------+
    v                    v                  |      Object Storage    |
+------------+   +--------------+           |  MinIO (Dev) / S3/R2   |
| PostgreSQL |   |    Redis 7   |           |  Private Bucket + TTL  |
| (Durable   |   | (OTPs, Rate  | <-------> |  Presigned PUT / GET / |
|  Metadata) |   |  Limits, WS, |  Control  |  Multipart + Range     |
+------------+   |  Presence)   |           +------------------------+
                 +--------------+
                       ^
                       | Direct Streaming Upload / Download / Range Resume
                       +----------------------- (From Flutter Clients)
```

---

## 3. Dual Independent Transfer Planes

### Plane A: Local Network (Zero-Internet Direct LAN)
1. **Persistent Identity:** Device stores a stable UUID (`device_id`) and persistent ECDSA P-256 TLS keypair/certificate in platform app support storage (`fshare_identity.json`) so TLS fingerprints remain constant across restarts.
2. **Discovery (Dual-Path):**
   - **Automatic:** mDNS/DNS-SD broadcast (`_fileshare._tcp`) filtering out own `device_id`, own local NIC IPs, and stale entries via periodic expiry.
   - **Manual / QR Fallback:** When public/campus Wi-Fi blocks UDP `5353` multicast (AP isolation), sender or receiver displays a LAN pairing QR containing `{ip, port, device_id, fp, pin}` for direct connection.
3. **Pairing & Explicit Approval:** Peer verifies TLS certificate SHA-256 matches the advertised fingerprint (`badCertificateCallback`), registers or verifies paired trust state, and awaits explicit recipient Accept.
4. **Resumable Direct Stream:** Sender streams chunks over HTTPS with `X-File-Offset` / partial byte offset support; receiver appends to `.part` (`_staging` -> verify SHA-256 -> atomic move to public `Downloads/F-Share`).

### Plane B: Internet Transfer (Authenticated Cloud Relay + Optional Direct Upgrade)
1. **Authentication:** User verifies their Gmail/Email via one-time 6-digit OTP (`Redis` TTL 10 min) and registers their device (`POST /api/v1/devices`), receiving a revocable bearer session token.
2. **Session & Presigned Multipart Upload:** Sender creates a transfer (`POST /api/v1/transfers`), registers files/folders, and streams file chunks directly to private S3/MinIO URLs (`8 MiB` parts for files `>16 MiB`).
3. **Cloud Pause & Resume:** Client persists `(transfer_id, file_id, upload_id, completed_parts[{part_number, etag}])` locally; on pause or network drop, resume picks up from the next unuploaded part instead of re-uploading from `0%`. Downloads resume via HTTP `Range: bytes=<existingPartBytes>-`.
4. **Delivery Channels:**
   - **Direct Gmail/Email Inbox:** Recipient authenticated under `recipient_email` fetches authorized transfers (`GET /api/v1/transfers/inbox`) and gets live WebSocket alerts.
   - **Share Link / QR / Short Code:** Recipient scans QR (phones) or enters 6-char code / URL.
5. **Cleanup:** `cleanup_service` deletes expired MinIO objects and invalidates tokens automatically after TTL (`24h` default, `168h` max).

---

## 4. Folder Transfer Architecture

- **Preserving Hierarchy Safely:** Folders picked via `FilePicker.getDirectoryPath()` are walked recursively client-side to build a flat manifest of files with sanitized **POSIX relative paths** (e.g. `Photos/2026/img1.jpg`).
- **Path-Traversal Guard:** Both server and receiving client reject `..`, leading `/`, Windows drive letters, NUL bytes, and symlinks outside the chosen target root directory.

---

## 5. Encryption Model Clarity (Honest Guarantees)

- **Current & Phase 3 Baseline:** **Transport-Encrypted + Private Scoped Storage** — TLS 1.2/1.3 (Cloud) and pinned ECDSA TLS (LAN) encrypt data in transit; MinIO objects sit in private buckets with server-side expiry and random UUID keys. The backend/storage operator *can* technically access stored Cloud bytes prior to deletion.
- **Optional Zero-Knowledge E2EE Upgrade (Phase 4 Option):** If enabled, the client generates a random 256-bit data key per transfer, encrypts each chunk locally using `AES-256-GCM` or `XChaCha20-Poly1305` before upload, and puts the decryption key only inside the URL fragment `#key=...` (or derives it via Argon2id/scrypt from the shared password) so the FastAPI server never receives the key. Until implemented and verified, F-Share does **not** claim Cloud zero-knowledge E2EE.
