from collections.abc import Generator
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.orm import Session, sessionmaker

from app.api.dependencies import get_storage
from app.core.config import Settings
from app.core.filename_utils import safe_content_disposition_filename
from app.core.rate_limit import rate_limiter
from app.db.base import Base
from app.db.session import create_db_engine, get_db
from app.main import create_app
from app.services.storage_service import PresignedPartInstruction, UploadInstruction


class FakeObjectStorage:
    """In-memory S3-compatible test double preserving size & multipart verification."""

    def __init__(self) -> None:
        self.objects: dict[str, bytes] = {}
        self.multipart_buffers: dict[str, dict[int, tuple[str, bytes]]] = {}
        self.deleted_keys: list[str] = []

    def ensure_private_bucket(self) -> None:
        return None

    def create_single_upload_url(
        self,
        *,
        object_key: str,
        content_type: str,
        expires_in_seconds: int,
    ) -> UploadInstruction:
        return UploadInstruction(
            strategy="single_put",
            upload_url=f"https://fake-s3.local/put/{object_key}?exp={expires_in_seconds}",
        )

    def create_multipart_upload(
        self,
        *,
        object_key: str,
        content_type: str,
        size_bytes: int,
        part_size_bytes: int,
        expires_in_seconds: int,
    ) -> UploadInstruction:
        upload_id = f"mpu_{len(self.multipart_buffers) + 1}"
        self.multipart_buffers[upload_id] = {}
        total_parts = max(1, (size_bytes + part_size_bytes - 1) // part_size_bytes)
        parts = [
            PresignedPartInstruction(
                part_number=p,
                url=f"https://fake-s3.local/part/{object_key}?uploadId={upload_id}&part={p}",
            )
            for p in range(1, total_parts + 1)
        ]
        return UploadInstruction(
            strategy="multipart",
            upload_id=upload_id,
            part_size_bytes=part_size_bytes,
            parts=parts,
        )

    def sign_multipart_parts(
        self,
        *,
        object_key: str,
        upload_id: str,
        part_numbers: list[int],
        expires_in_seconds: int,
    ) -> list[PresignedPartInstruction]:
        return [
            PresignedPartInstruction(
                part_number=p,
                url=f"https://fake-s3.local/part/{object_key}?uploadId={upload_id}&part={p}&exp={expires_in_seconds}",
            )
            for p in part_numbers
        ]

    def complete_multipart_upload(
        self,
        *,
        object_key: str,
        upload_id: str,
        parts: list[tuple[int, str]],
    ) -> None:
        part_map = self.multipart_buffers.get(upload_id, {})
        assembled = b"".join(part_map[p_num][1] for p_num, _etag in sorted(parts))
        self.objects[object_key] = assembled

    def verify_object_size(self, *, object_key: str, expected_size_bytes: int) -> bool:
        data = self.objects.get(object_key)
        return data is not None and len(data) == expected_size_bytes

    def create_download_url(
        self,
        *,
        object_key: str,
        filename: str,
        expires_in_seconds: int,
    ) -> str:
        safe = safe_content_disposition_filename(filename)
        return f"https://fake-s3.local/get/{object_key}?filename={safe}&exp={expires_in_seconds}"

    def delete_objects(self, object_keys: list[str]) -> None:
        for key in object_keys:
            self.deleted_keys.append(key)
            self.objects.pop(key, None)


@pytest.fixture()
def fake_storage() -> FakeObjectStorage:
    return FakeObjectStorage()


@pytest.fixture()
def db_session_factory(tmp_path: Path) -> Generator[sessionmaker[Session], None, None]:
    db_file = tmp_path / "test_fileshare.db"
    engine = create_db_engine(f"sqlite:///{db_file}")
    Base.metadata.create_all(bind=engine)
    factory = sessionmaker(bind=engine, autoflush=False, autocommit=False, expire_on_commit=False)
    try:
        yield factory
    finally:
        Base.metadata.drop_all(bind=engine)
        engine.dispose()


@pytest.fixture()
def test_settings() -> Settings:
    return Settings(
        app_env="test",
        secret_key="test-secret-key-with-sufficient-entropy-1234",
        token_pepper="test-pepper-key-with-sufficient-entropy-1234",
        multipart_threshold_bytes=1024,
        multipart_chunk_size_bytes=512,
    )


@pytest.fixture()
def client(
    db_session_factory: sessionmaker[Session],
    test_settings: Settings,
    fake_storage: FakeObjectStorage,
) -> Generator[TestClient, None, None]:
    app = create_app(test_settings)

    def _override_get_db() -> Generator[Session, None, None]:
        db = db_session_factory()
        try:
            yield db
        finally:
            db.close()

    app.dependency_overrides[get_db] = _override_get_db
    app.dependency_overrides[get_storage] = lambda: fake_storage
    rate_limiter.reset()
    with TestClient(app) as test_client:
        yield test_client
