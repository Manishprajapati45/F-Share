"""add sender and recipient email columns to transfers

Revision ID: a4c9e21f7b30
Revises: f83b5893b43c
Create Date: 2026-12-04 22:50:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "a4c9e21f7b30"
down_revision: str | Sequence[str] | None = "f83b5893b43c"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column("transfers", sa.Column("sender_email", sa.String(length=255), nullable=True))
    op.add_column("transfers", sa.Column("recipient_email", sa.String(length=255), nullable=True))
    op.create_index("ix_transfers_sender_email", "transfers", ["sender_email"], unique=False)
    op.create_index("ix_transfers_recipient_email", "transfers", ["recipient_email"], unique=False)


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_index("ix_transfers_recipient_email", table_name="transfers")
    op.drop_index("ix_transfers_sender_email", table_name="transfers")
    op.drop_column("transfers", "recipient_email")
    op.drop_column("transfers", "sender_email")
