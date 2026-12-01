# API Contract (Initial Baseline)

Base path: `/api/v1`

All endpoints use JSON, enforce strict Pydantic validation, and return structured error payloads:
```json
{
  "error": {
    "code": "string_code",
    "message": "Human-readable description",
    "details": {}
  }
}
```

## Health & Metadata

| Method & Route | Purpose | Auth |
| --- | --- | --- |
| `GET /health` | Liveness & dependency readiness check | Public |

## Transfer Sessions

| Method & Route | Purpose | Auth / Notes |
| --- | --- | --- |
| `POST /api/v1/transfers` | Create transfer session | Optional user auth or guest session; returns transfer ID, secret sender/recipient tokens, short code (if enabled), expiry |
| `POST /api/v1/transfers/{id}/files` | Register file metadata & request upload URLs | Requires sender authorization; validates file name, size, count, quota; returns scoped presigned upload URLs |
| `POST /api/v1/transfers/{id}/complete` | Finalize upload | Requires sender authorization; verifies S3 object existence & byte size |
| `GET /api/v1/transfers/{id}` | Inspect transfer metadata | Requires valid recipient token or sender auth |
| `POST /api/v1/transfers/{id}/accept` | Accept incoming transfer | Requires valid recipient token; transitions state |
| `POST /api/v1/transfers/{id}/reject` | Reject incoming transfer | Requires valid recipient token; transitions state & prevents download |
| `POST /api/v1/transfers/{id}/download-authorizations` | Authorize download | Requires recipient token + accepted state; returns short-lived presigned GET URLs |
| `DELETE /api/v1/transfers/{id}` | Revoke/cancel transfer | Requires sender authorization; blocks future downloads and queues object deletion |
| `WS /api/v1/transfers/{id}/events` | Real-time status & progress events | Authenticated WebSocket connection; sends metadata/status events only (never file bytes) |

> **Security Note:** A transfer UUID alone never grants access. Every operation requires a valid high-entropy bearer/recipient token (stored hashed in PostgreSQL) or authenticated owner identity.
