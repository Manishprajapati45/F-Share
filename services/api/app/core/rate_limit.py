import time
from collections import deque
from threading import Lock

import redis
from fastapi import status

from app.core.errors import AppError
from app.core.redis_store import ephemeral_store


class SlidingWindowRateLimiter:
    """Thread-safe Redis-backed sliding window rate limiter with in-memory fallback."""

    def __init__(self) -> None:
        self._lock = Lock()
        self._buckets: dict[str, deque[float]] = {}

    def check(self, key: str, *, max_requests: int, window_seconds: int = 60) -> None:
        client = ephemeral_store.get_client()
        if client is not None:
            try:
                now_ms = int(time.time() * 1000)
                cutoff_ms = now_ms - (window_seconds * 1000)
                redis_key = f"rl:{key}"
                pipe = client.pipeline()
                pipe.zremrangebyscore(redis_key, 0, cutoff_ms)
                pipe.zcard(redis_key)
                _, current_count = pipe.execute()
                if int(current_count) >= max_requests:
                    raise AppError(
                        status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                        code="rate_limit_exceeded",
                        message="Too many requests. Please wait a moment before trying again.",
                        details={"retry_after_seconds": window_seconds},
                    )
                pipe2 = client.pipeline()
                pipe2.zadd(redis_key, {f"{now_ms}:{time.monotonic_ns()}": now_ms})
                pipe2.expire(redis_key, window_seconds + 5)
                pipe2.execute()
                return
            except AppError:
                raise
            except redis.RedisError:
                pass

        now = time.monotonic()
        cutoff = now - window_seconds
        with self._lock:
            bucket = self._buckets.setdefault(key, deque())
            while bucket and bucket[0] <= cutoff:
                bucket.popleft()
            if len(bucket) >= max_requests:
                raise AppError(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    code="rate_limit_exceeded",
                    message="Too many requests. Please wait a moment before trying again.",
                    details={"retry_after_seconds": window_seconds},
                )
            bucket.append(now)

    def reset(self) -> None:
        with self._lock:
            self._buckets.clear()
        ephemeral_store.reset_memory()


rate_limiter = SlidingWindowRateLimiter()
