"""Add the scan target and persistent learning progress

Revision ID: 20261225_002
Revises: 20261122_001
"""
from alembic import op
import sqlalchemy as sa

revision = "20261225_002"
down_revision = "20261122_001"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "scan_history",
        sa.Column("target", sa.String(length=255), nullable=False, server_default=""),
    )
    op.create_table(
        "learning_progress",
        sa.Column("id", sa.String(length=32), primary_key=True),
        sa.Column("completed_lessons", sa.JSON(), nullable=False),
        sa.Column("quiz_results", sa.JSON(), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
    )


def downgrade() -> None:
    op.drop_table("learning_progress")
    with op.batch_alter_table("scan_history") as batch:
        batch.drop_column("target")
