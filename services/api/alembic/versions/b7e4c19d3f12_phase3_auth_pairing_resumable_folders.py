"""phase 3 auth pairing resumable uploads and folder manifests

Revision ID: b7e4c19d3f12
Revises: a4c9e21f7b30
Create Date: 2026-12-09 12:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "b7e4c19d3f12"
down_revision: str | Sequence[str] | None = "a4c9e21f7b30"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema for Phase 3 auth, pairings, folder paths, and resumable parts."""
    op.add_column(
        "users",
        sa.Column("email_verified_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.add_column("devices", sa.Column("tls_fingerprint", sa.String(length=64), nullable=True))
    op.add_column("devices", sa.Column("app_version", sa.String(length=32), nullable=True))
    op.add_column(
        "transfer_files",
        sa.Column("relative_path", sa.String(length=512), nullable=True),
    )

    op.create_table(
        "device_pairings",
        sa.Column("id", sa.Uuid(as_uuid=True), nullable=False),
        sa.Column("initiator_device_id", sa.Uuid(as_uuid=True), nullable=False),
        sa.Column("target_device_id", sa.Uuid(as_uuid=True), nullable=True),
        sa.Column("pairing_code_hash", sa.String(length=128), nullable=False),
        sa.Column("status", sa.String(length=24), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("paired_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["initiator_device_id"], ["devices.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["target_device_id"], ["devices.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_device_pairings_initiator_device_id",
        "device_pairings",
        ["initiator_device_id"],
        unique=False,
    )
    op.create_index(
        "ix_device_pairings_target_device_id",
        "device_pairings",
        ["target_device_id"],
        unique=False,
    )
    op.create_index(
        "ix_device_pairings_pairing_code_hash",
        "device_pairings",
        ["pairing_code_hash"],
        unique=False,
    )
    op.create_index(
        "ix_device_pairings_status",
        "device_pairings",
        ["status"],
        unique=False,
    )

    op.create_table(
        "transfer_file_parts",
        sa.Column("id", sa.Uuid(as_uuid=True), nullable=False),
        sa.Column("file_id", sa.Uuid(as_uuid=True), nullable=False),
        sa.Column("part_number", sa.Integer(), nullable=False),
        sa.Column("etag", sa.String(length=255), nullable=False),
        sa.Column("size_bytes", sa.BigInteger(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["file_id"], ["transfer_files.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("file_id", "part_number", name="uq_transfer_file_part"),
    )
    op.create_index(
        "ix_transfer_file_parts_file_id",
        "transfer_file_parts",
        ["file_id"],
        unique=False,
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_index("ix_transfer_file_parts_file_id", table_name="transfer_file_parts")
    op.drop_table("transfer_file_parts")
    op.drop_index("ix_device_pairings_status", table_name="device_pairings")
    op.drop_index("ix_device_pairings_pairing_code_hash", table_name="device_pairings")
    op.drop_index("ix_device_pairings_target_device_id", table_name="device_pairings")
    op.drop_index("ix_device_pairings_initiator_device_id", table_name="device_pairings")
    op.drop_table("device_pairings")
    op.drop_column("transfer_files", "relative_path")
    op.drop_column("devices", "app_version")
    op.drop_column("devices", "tls_fingerprint")
    op.drop_column("users", "email_verified_at")
