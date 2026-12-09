import math
from dataclasses import dataclass
from typing import Protocol

import boto3
from botocore.client import Config
from botocore.exceptions import ClientError

from app.core.config import Settings
from app.core.filename_utils import safe_content_disposition_filename


@dataclass(frozen=True)
class PresignedPartInstruction:
    part_number: int
    url: str


@dataclass(frozen=True)
class UploadInstruction:
    strategy: str  # "single_put" or "multipart"
    upload_url: str | None = None
    upload_id: str | None = None
    part_size_bytes: int | None = None
    parts: list[PresignedPartInstruction] | None = None


class StoragePort(Protocol):
    def ensure_private_bucket(self) -> None: ...

    def create_single_upload_url(
        self,
        *,
        object_key: str,
        content_type: str,
        expires_in_seconds: int,
    ) -> UploadInstruction: ...

    def create_multipart_upload(
        self,
        *,
        object_key: str,
        content_type: str,
        size_bytes: int,
        part_size_bytes: int,
        expires_in_seconds: int,
    ) -> UploadInstruction: ...

    def sign_multipart_parts(
        self,
        *,
        object_key: str,
        upload_id: str,
        part_numbers: list[int],
        expires_in_seconds: int,
    ) -> list[PresignedPartInstruction]: ...

    def complete_multipart_upload(
        self,
        *,
        object_key: str,
        upload_id: str,
        parts: list[tuple[int, str]],
    ) -> None: ...

    def verify_object_size(self, *, object_key: str, expected_size_bytes: int) -> bool: ...

    def create_download_url(
        self,
        *,
        object_key: str,
        filename: str,
        expires_in_seconds: int,
    ) -> str: ...

    def delete_objects(self, object_keys: list[str]) -> None: ...


class S3ObjectStorageService:
    """S3-compatible (MinIO / AWS S3) private object storage adapter."""

    def __init__(self, settings: Settings) -> None:
        self._bucket = settings.s3_bucket_name
        client_config = Config(
            signature_version="s3v4",
            s3={"addressing_style": "path"},
        )
        self._client = boto3.client(
            "s3",
            endpoint_url=settings.s3_endpoint_url,
            aws_access_key_id=settings.s3_access_key,
            aws_secret_access_key=settings.s3_secret_key,
            region_name=settings.s3_region,
            use_ssl=settings.s3_use_ssl,
            config=client_config,
        )
        public_endpoint = settings.s3_public_endpoint_url or settings.s3_endpoint_url
        if public_endpoint == settings.s3_endpoint_url:
            self._signer_client = self._client
        else:
            self._signer_client = boto3.client(
                "s3",
                endpoint_url=public_endpoint,
                aws_access_key_id=settings.s3_access_key,
                aws_secret_access_key=settings.s3_secret_key,
                region_name=settings.s3_region,
                use_ssl=public_endpoint.startswith("https://"),
                config=client_config,
            )

    def ensure_private_bucket(self) -> None:
        try:
            self._client.head_bucket(Bucket=self._bucket)
        except ClientError as exc:
            error_code = str(exc.response.get("Error", {}).get("Code", ""))
            if error_code in {"404", "NoSuchBucket", "NotFound"}:
                self._client.create_bucket(Bucket=self._bucket)
            else:
                raise

    def create_single_upload_url(
        self,
        *,
        object_key: str,
        content_type: str,
        expires_in_seconds: int,
    ) -> UploadInstruction:
        self.ensure_private_bucket()
        url = self._signer_client.generate_presigned_url(
            "put_object",
            Params={
                "Bucket": self._bucket,
                "Key": object_key,
                "ContentType": content_type,
            },
            ExpiresIn=expires_in_seconds,
        )
        return UploadInstruction(strategy="single_put", upload_url=url)

    def create_multipart_upload(
        self,
        *,
        object_key: str,
        content_type: str,
        size_bytes: int,
        part_size_bytes: int,
        expires_in_seconds: int,
    ) -> UploadInstruction:
        self.ensure_private_bucket()
        resp = self._client.create_multipart_upload(
            Bucket=self._bucket,
            Key=object_key,
            ContentType=content_type,
        )
        upload_id = resp["UploadId"]
        total_parts = max(1, math.ceil(size_bytes / part_size_bytes))
        part_urls: list[PresignedPartInstruction] = []
        for part_num in range(1, total_parts + 1):
            part_url = self._signer_client.generate_presigned_url(
                "upload_part",
                Params={
                    "Bucket": self._bucket,
                    "Key": object_key,
                    "UploadId": upload_id,
                    "PartNumber": part_num,
                },
                ExpiresIn=expires_in_seconds,
            )
            part_urls.append(PresignedPartInstruction(part_number=part_num, url=part_url))

        return UploadInstruction(
            strategy="multipart",
            upload_id=upload_id,
            part_size_bytes=part_size_bytes,
            parts=part_urls,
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
                part_number=part_num,
                url=self._signer_client.generate_presigned_url(
                    "upload_part",
                    Params={
                        "Bucket": self._bucket,
                        "Key": object_key,
                        "UploadId": upload_id,
                        "PartNumber": part_num,
                    },
                    ExpiresIn=expires_in_seconds,
                ),
            )
            for part_num in part_numbers
        ]

    def complete_multipart_upload(
        self,
        *,
        object_key: str,
        upload_id: str,
        parts: list[tuple[int, str]],
    ) -> None:
        self._client.complete_multipart_upload(
            Bucket=self._bucket,
            Key=object_key,
            UploadId=upload_id,
            MultipartUpload={
                "Parts": [
                    {"PartNumber": part_num, "ETag": etag}
                    for part_num, etag in sorted(parts, key=lambda item: item[0])
                ]
            },
        )

    def verify_object_size(self, *, object_key: str, expected_size_bytes: int) -> bool:
        try:
            head = self._client.head_object(Bucket=self._bucket, Key=object_key)
        except ClientError:
            return False
        return int(head.get("ContentLength", -1)) == expected_size_bytes

    def create_download_url(
        self,
        *,
        object_key: str,
        filename: str,
        expires_in_seconds: int,
    ) -> str:
        safe_name = safe_content_disposition_filename(filename)
        return self._signer_client.generate_presigned_url(
            "get_object",
            Params={
                "Bucket": self._bucket,
                "Key": object_key,
                "ResponseContentDisposition": f'attachment; filename="{safe_name}"',
            },
            ExpiresIn=expires_in_seconds,
        )

    def delete_objects(self, object_keys: list[str]) -> None:
        if not object_keys:
            return
        for key in object_keys:
            try:
                self._client.delete_object(Bucket=self._bucket, Key=key)
            except ClientError:
                pass


def get_storage_service(settings: Settings) -> StoragePort:
    """Factory dependency returning the configured S3/MinIO storage adapter."""
    return S3ObjectStorageService(settings)
