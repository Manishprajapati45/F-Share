import asyncio
import uuid
from collections import defaultdict
from datetime import UTC, datetime
from threading import Lock
from typing import Any


class TransferRealtimeHub:
    """In-process pub/sub hub broadcasting real transfer status & byte-progress events."""

    def __init__(self) -> None:
        self._lock = Lock()
        self._subscribers: dict[
            uuid.UUID, set[tuple[asyncio.AbstractEventLoop, asyncio.Queue[dict[str, Any]]]]
        ] = defaultdict(set)

    def subscribe(
        self, transfer_id: uuid.UUID
    ) -> tuple[asyncio.AbstractEventLoop, asyncio.Queue[dict[str, Any]]]:
        loop = asyncio.get_running_loop()
        queue: asyncio.Queue[dict[str, Any]] = asyncio.Queue(maxsize=100)
        with self._lock:
            self._subscribers[transfer_id].add((loop, queue))
        return loop, queue

    def unsubscribe(
        self,
        transfer_id: uuid.UUID,
        subscription: tuple[asyncio.AbstractEventLoop, asyncio.Queue[dict[str, Any]]],
    ) -> None:
        with self._lock:
            subs = self._subscribers.get(transfer_id)
            if not subs:
                return
            subs.discard(subscription)
            if not subs:
                self._subscribers.pop(transfer_id, None)

    def publish(
        self,
        transfer_id: uuid.UUID,
        *,
        event_type: str,
        payload: dict[str, Any],
    ) -> None:
        """Broadcast an event safely from either sync worker threads or async handlers."""
        envelope = {
            "type": event_type,
            "transfer_id": str(transfer_id),
            "timestamp": datetime.now(UTC).isoformat(),
            "data": payload,
        }
        with self._lock:
            targets = list(self._subscribers.get(transfer_id, ()))

        for loop, queue in targets:
            if loop.is_closed():
                continue
            try:
                loop.call_soon_threadsafe(_enqueue_drop_oldest, queue, envelope)
            except RuntimeError:
                pass


def _enqueue_drop_oldest(
    queue: asyncio.Queue[dict[str, Any]],
    item: dict[str, Any],
) -> None:
    if queue.full():
        try:
            queue.get_nowait()
        except asyncio.QueueEmpty:
            pass
    try:
        queue.put_nowait(item)
    except asyncio.QueueFull:
        pass


realtime_hub = TransferRealtimeHub()
