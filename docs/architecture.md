# System Architecture

## 1. High-Level Overview

The system separates the **UI**, the **Transfer Engine**, the **Control Plane (FastAPI + PostgreSQL)**, and the **Data Plane (S3/MinIO for Cloud, Direct LAN HTTPS for Local)**.

A core architectural invariant: **file bytes never flow through the PostgreSQL database, and in Local Mode, file bytes never flow through the backend server.** Even in Cloud Mode, large file bytes flow directly between the client and S3-compatible object storage via short-lived, narrowly scoped presigned URLs (or tus resumable upload endpoints backed by object storage).

```
+-------------------------------------------------------------------+
|                        Flutter Client App                         |
|  UI Screens (10)  -->  Transfer Engine Abstraction                |
|                         |-- CloudTransferProvider (HTTPS + S3)    |
|                         +-- LocalTransferProvider (mDNS + LAN)    |
+--------------------------+-----------------------+----------------+
                           |                       |
          Control Plane    |                       | Direct LAN Bytes
          (REST + WS)      v                       v (HTTPS + PIN/Cert)
+--------------------------+------+        +------------------------+
|       Nginx Reverse Proxy       |        |   Peer Flutter Client  |
+--------------------------+------+        +------------------------+
                           |
                           v
+---------------------------------+
|   FastAPI Backend (Control)     |
|   - Sessions, Tokens, Expiry    |
|   - Presigned URLs, WebSockets  |
+--------+---------------+--------+
         |               |
         v               v
+----------------+  +--------------------+
|   PostgreSQL   |  | S3 / MinIO Bucket  |
|  (Metadata)    |  | (Private Objects)  |
+----------------+  +--------------------+
         ^
         | Direct Client Upload / Download (Presigned / Resumable)
         +----------------------------------- (From Flutter Client)
```

## 2. Cloud Transfer Flow

1. **Create Session:** Sender calls `POST /api/v1/transfers`. Backend generates a UUID transfer ID, a high-entropy random access token, stores `SHA-256(token)` (never raw bearer tokens), and returns the secret share material + expiry.
2. **Register Files & Get Upload Auth:** Sender calculates local SHA-256 and file metadata, then calls `POST /api/v1/transfers/{id}/files`. Backend validates limits/quotas and returns short-lived, object-scoped presigned upload instructions (or multipart/resumable upload URLs).
3. **Direct Upload:** Sender streams file chunks directly to private MinIO/S3 storage while reporting byte-accurate progress.
4. **Finalize Upload:** Sender calls `POST /api/v1/transfers/{id}/complete`. Backend verifies the object exists in S3/MinIO with the expected byte size and transitions state to `ready`.
5. **Share:** Sender shares the URL, QR code, or short transfer code (mapped safely via rate-limited lookup + token).
6. **Recipient Preview & Explicit Approval:** Recipient opens link/code -> `GET /api/v1/transfers/{id}` shows sender identity, file names, sizes, and risky-extension warnings. Recipient clicks **Accept** (`POST /api/v1/transfers/{id}/accept`) or **Reject**.
7. **Authorized Download & Verification:** Only after acceptance does `POST /api/v1/transfers/{id}/download-authorizations` issue a short-lived presigned GET URL. Recipient streams download to a user-chosen/app-controlled path, verifies SHA-256 matches the expected digest, and never auto-executes files.
8. **Expiry & Cleanup:** Background cleanup job deletes expired objects from S3/MinIO and updates metadata state.

## 3. Local Network (LAN) Transfer Flow

1. **Join Same LAN:** Sender and receiver are connected to the same local Wi-Fi/Ethernet subnet with multicast enabled.
2. **Service Discovery (mDNS / DNS-SD):** Each participating device advertises `_fileshare._tcp.local.` (or app-specific service type) with TXT records containing non-sensitive metadata (device alias, device ID fingerprint, protocol version, port, capability flags).
3. **Device Selection:** Sender sees nearby devices in the **Nearby Devices** screen.
4. **Session Handshake & TLS:** Sender initiates an HTTPS request to the peer's advertised LAN endpoint (verifying TLS certificate fingerprint pinned/exchanged via mDNS TXT or short pairing PIN).
5. **Explicit Recipient Approval:** Receiver sees an incoming transfer prompt with sender name, file list, and total size, and must click **Accept** before bytes are sent.
6. **Direct Stream & Integrity Check:** Sender streams files directly over LAN HTTPS to the receiver; receiver computes SHA-256 on arrival and reports completion. Zero bytes touch the cloud API or S3.

## 4. Hybrid Transfer Selection

- **Auto / Recommended Mode:**
  - If the target device is discovered on the same LAN and reachable over local HTTPS, recommend **Local Transfer** (faster, zero cloud bandwidth, private to LAN).
  - If the recipient is remote, on a guest/isolated Wi-Fi, or local handshake fails, recommend **Cloud Transfer**.
- **Transparency Rule:** Never silently switch from Local to Cloud without user confirmation, because uploading to a remote server changes privacy and data-usage expectations.

## 5. Flutter Client Architecture (Clean Architecture)

- `lib/app/`: App router, theme (Material 3 light/dark), dependency injection, top-level navigation shell.
- `lib/core/`: Config, secure storage, cryptographic hashing (SHA-256), file utilities, HTTP/WebSocket clients, transfer engine interfaces.
- `lib/features/`: Feature-sliced modules matching the 10 screens:
  1. `home` (Home Dashboard)
  2. `send` (Send Files)
  3. `receive` (Receive Files)
  4. `nearby` (Nearby Devices)
  5. `cloud_transfer` (Cloud Transfer)
  6. `qr_share` (QR Code Sharing)
  7. `transfer_progress` (Transfer Progress)
  8. `history` (Transfer History)
  9. `devices` (Device Management)
  10. `settings` (Settings)
