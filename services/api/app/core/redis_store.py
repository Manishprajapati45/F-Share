import json
import logging
import time
from threading import Lock
from typing import Any

import redis

logger = logging.getLogger("fileshare.redis")


class EphemeralStore:
    """Redis-backed ephemeral store for OTPs, presence, and rate-limits with in-memory fallback."""

    def __init__(self) -> None:
        self._lock = Lock()
        self._memory_kv: dict[str, tuple[float, str]] = {}
        self._client: redis.Redis | None = None
        self._client_url: str | None = None

    def configure(self, redis_url: str | None) -> None:
        normalized = redis_url.strip() if redis_url else None
        if normalized == self._client_url:
            return
        self._client_url = normalized
        if normalized:
            self._client = redis.Redis.from_url(
                normalized,
                decode_responses=True,
                socket_connect_timeout=2,
                socket_timeout=2,
            )
        else:
            self._client = None

    def reset_memory(self) -> None:
        with self._lock:
            self._memory_kv.clear()

    def set_json(self, key: str, payload: dict[str, Any], *, ttl_seconds: int) -> None:
        serialized = json.dumps(payload, separators=(",", ":"))
        if self._client is not None:
            try:
                self._client.setex(key, ttl_seconds, serialized)
                return
            except redis.RedisError as exc:
                logger.warning("Redis setex failed (%s); falling back to memory", exc)
        with self._lock:
            self._memory_kv[key] = (time.time() + ttl_seconds, serialized)

    def get_json(self, key: str) -> dict[str, Any] | None:
        if self._client is not None:
            try:
                raw = self._client.get(key)
                if raw is None:
                    return None
                return json.loads(raw)
            except redis.RedisError as exc:
                logger.warning("Redis get failed (%s); falling back to memory", exc)
        with self._lock:
            entry = self._memory_kv.get(key)
            if entry is None:
                return None
            expires_at, raw = entry
            if time.time() >= expires_at:
                self._memory_kv.pop(key, None)
                return None
            return json.loads(raw)

    def delete(self, key: str) -> None:
        if self._client is not None:
            try:
                self._client.delete(key)
            except redis.RedisError:
                pass
        with self._lock:
            self._memory_kv.pop(key, None)

    def get_ttl_remaining(self, key: str) -> int:
        if self._client is not None:
            try:
                ttl = int(self._client.ttl(key))
                if ttl > 0:
                    return ttl
            except redis.RedisError:
                pass
        with self._lock:
            entry = self._memory_kv.get(key)
            if entry is None:
                return 0
            return max(0, int(entry[0] - time.time()))

    def ping(self) -> bool:
        if self._client is None:
            return False
        try:
            return bool(self._client.ping())
        except redis.RedisError:
            return False

    def get_client(self) -> redis.Redis | None:
        return self._client


ephemeral_store = EphemeralStore()
