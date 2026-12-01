import logging
from datetime import UTC, datetime

from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.core.config import get_settings
from app.db.session import get_session_factory
from app.models.entities import Transfer, TransferEvent
from app.services.storage_service import StoragePort, get_storage_service

logger = logging.getLogger("fileshare.cleanup")


def cleanup_expired_transfers(db: Session, storage: StoragePort) -> int:
    """Delete storage objects for expired transfers and clear active short codes."""
    now = datetime.now(UTC)
    stmt = (
        select(Transfer)
        .options(selectinload(Transfer.files))
        .where(
            Transfer.expires_at <= now,
            Transfer.status != "expired",
        )
    )
    expired_transfers = db.execute(stmt).scalars().all()
    if not expired_transfers:
        return 0

    cleaned_count = 0
    for transfer in expired_transfers:
        object_keys = [f.object_key for f in transfer.files]
        if object_keys:
            storage.delete_objects(object_keys)

        transfer.status = "expired"
        transfer.short_code = None
        transfer.token_version += 1
        for f in transfer.files:
            f.upload_status = "deleted"

        db.add(
            TransferEvent(
                transfer_id=transfer.id,
                event_type="expired",
                safe_metadata={
                    "reason": "scheduled_cleanup",
                    "objects_deleted": len(object_keys),
                },
            )
        )
        cleaned_count += 1

    db.commit()
    logger.info("cleaned_expired_transfers=%d", cleaned_count)
    return cleaned_count


def main() -> None:
    settings = get_settings()
    factory = get_session_factory(settings)
    storage = get_storage_service(settings)
    with factory() as db:
        count = cleanup_expired_transfers(db, storage)
    print(f"Cleaned {count} expired transfer(s).")


if __name__ == "__main__":
    main()
