# F-Share — Database Schema (PostgreSQL 16)

Managed with **SQLAlchemy 2.0** (`services/api/app/models/entities.py`) and **Alembic** (`services/api/alembic/versions/`).  
**Core Invariant:** PostgreSQL stores **metadata, hashes, ownership, limits, and audit events only** — never raw file bytes and never plaintext secrets.

---

## 1. Current Implemented Tables (`alembic head: b7e4c19d3f12`)

### `users`
| Column | Type | Constraints / Notes |
| :--- | :--- | :--- |
| `id` | `UUID` | Primary key |
| `email` | `VARCHAR(255)` | Unique, indexed, nullable (lowercased) |
| `display_name` | `VARCHAR(120)` | Required |
| `password_hash` | `VARCHAR(255)` | Nullable (`scrypt` if set) |
| `email_verified_at` | `TIMESTAMPTZ` | Nullable, set upon OTP verification |
| `created_at` | `TIMESTAMPTZ` | Default UTC now |

### `devices`
| Column | Type | Constraints / Notes |
| :--- | :--- | :--- |
| `id` | `UUID` | Primary key |
| `user_id` | `UUID` | FK -> `users.id` (`ON DELETE SET NULL`), nullable |
| `device_name` | `VARCHAR(120)` | Required |
| `platform` | `VARCHAR(32)` | `android`, `windows`, `macos`, `linux`, `ios`, `web` |
| `device_token_hash` | `VARCHAR(128)` | HMAC-SHA256(pepper, token), indexed |
| `tls_fingerprint` | `VARCHAR(64)` | Nullable SHA-256 hex digest of device LAN cert |
| `app_version` | `VARCHAR(32)` | Nullable client semver |
| `last_seen_at` | `TIMESTAMPTZ` | Updated on auth/heartbeat |
| `created_at` | `TIMESTAMPTZ` | Default UTC now |

### `transfers`
| Column | Type | Constraints / Notes |
| :--- | :--- | :--- |
| `id` | `UUID` | Primary key |
| `owner_id` | `UUID` | FK -> `users.id` (`ON DELETE SET NULL`), nullable |
| `device_id` | `UUID` | FK -> `devices.id` (`ON DELETE SET NULL`), nullable |
| `sender_label` | `VARCHAR(120)` | Display label (`default: "Guest Device"`) |
| `sender_email` | `VARCHAR(255)` | Indexed, nullable (lowercased) |
| `recipient_email` | `VARCHAR(255)` | Indexed, nullable (lowercased) |
| `sender_token_hash` | `VARCHAR(128)` | HMAC-SHA256, indexed |
| `recipient_token_hash` | `VARCHAR(128)` | HMAC-SHA256, indexed |
| `short_code` | `VARCHAR(16)` | Unique, indexed, nullable (cleared on revoke/expiry) |
| `short_code_expires_at` | `TIMESTAMPTZ` | Nullable |
| `password_hash` | `VARCHAR(255)` | `scrypt` digest, nullable |
| `failed_password_attempts` | `INTEGER` | `NOT NULL DEFAULT 0` |
| `token_version` | `INTEGER` | `NOT NULL DEFAULT 1` (bumped to revoke claims) |
| `mode` | `VARCHAR(16)` | `cloud` \| `hybrid` |
| `status` | `VARCHAR(32)` | `created`, `uploading`, `ready`, `accepted`, `rejected`, `revoked`, `expired` (indexed) |
| `max_downloads` | `INTEGER` | `DEFAULT 5` |
| `download_count` | `INTEGER` | `DEFAULT 0` |
| `expires_at` | `TIMESTAMPTZ` | Indexed |
| `created_at` | `TIMESTAMPTZ` | Default UTC now |
| `updated_at` | `TIMESTAMPTZ` | Auto-updated UTC |

### `transfer_files`
| Column | Type | Constraints / Notes |
| :--- | :--- | :--- |
| `id` | `UUID` | Primary key |
| `transfer_id` | `UUID` | FK -> `transfers.id` (`ON DELETE CASCADE`), indexed |
| `object_key` | `VARCHAR(255)` | Unique S3 key (`transfers/<transfer_id>/<rand>`) |
| `original_name` | `VARCHAR(255)` | Sanitized filename |
| `relative_path` | `VARCHAR(512)` | Nullable sanitized POSIX folder path (no `..`) |
| `size_bytes` | `BIGINT` | Byte length |
| `mime_type` | `VARCHAR(255)` | Validated `type/subtype` |
| `sha256` | `VARCHAR(64)` | Lowercase hex digest |
| `upload_status` | `VARCHAR(32)` | `pending`, `uploaded`, `deleted` |
| `multipart_upload_id` | `VARCHAR(255)` | S3 multipart upload ID (nullable) |
| `created_at` | `TIMESTAMPTZ` | Default UTC now |

### `transfer_events`
| Column | Type | Constraints / Notes |
| :--- | :--- | :--- |
| `id` | `UUID` | Primary key |
| `transfer_id` | `UUID` | FK -> `transfers.id` (`ON DELETE CASCADE`), indexed |
| `event_type` | `VARCHAR(64)` | `created`, `file_registered`, `upload_completed`, `accepted`, `rejected`, `download_authorized`, `revoked`, `expired`, `password_failed` |
| `safe_metadata` | `JSON` | Non-secret metadata only |
| `created_at` | `TIMESTAMPTZ` | Default UTC now |

---

### `device_pairings`
| Column | Type | Purpose |
| :--- | :--- | :--- |
| `id` | `UUID` (PK) | Pairing record ID |
| `initiator_device_id` | `UUID` (FK -> `devices.id`) | Requesting device |
| `target_device_id` | `UUID` (FK -> `devices.id`, nullable) | Claiming/approving device |
| `pairing_code_hash` | `VARCHAR(128)` | HMAC-SHA256 hashed 6-digit pairing code |
| `status` | `VARCHAR(24)` | `pending`, `paired`, `expired`, `revoked` |
| `expires_at` | `TIMESTAMPTZ` | Expiry timestamp |
| `paired_at` | `TIMESTAMPTZ` | Completion timestamp (nullable) |
| `created_at` | `TIMESTAMPTZ` | Audit timestamp |

### `transfer_file_parts`
| Column | Type | Purpose |
| :--- | :--- | :--- |
| `id` | `UUID` (PK) | Part record ID |
| `file_id` | `UUID` (FK -> `transfer_files.id` `ON DELETE CASCADE`) | Target file |
| `part_number` | `INTEGER` | 1-based S3 multipart index |
| `etag` | `VARCHAR(255)` | Uploaded S3/MinIO ETag |
| `size_bytes` | `BIGINT` | Chunk byte count |
| Unique Constraint | `(file_id, part_number)` | Idempotent resumable part tracking |

### Redis 7 Keyspaces (Active in `ephemeral_store` & `rate_limiter`)
- **Email OTP Codes:** `otp:<email>` (`600s` TTL, tracks failed attempt counter).
- **Presence:** `presence:device:<device_id>` (`60s` TTL refreshed by `/devices/heartbeat`).
- **Rate Limits:** `rl:<key>` Redis sorted-set sliding windows (falls back to memory when `REDIS_URL` is unset).
