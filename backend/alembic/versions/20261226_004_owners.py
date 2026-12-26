"""Give every check and every learning progress an owner, and confirm sign-ins

Rows from before have no known owner. They are kept but shown to nobody, because
several people may have shared the server; HISTORY_RETENTION_DAYS removes them.

Revision ID: 20261226_004
Revises: 20261226_003
"""
from alembic import op
import sqlalchemy as sa

revision = "20261226_004"
down_revision = "20261226_003"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("scan_history") as table:
        table.add_column(sa.Column("owner", sa.String(length=64), nullable=False, server_default=""))
        table.create_index("ix_scan_history_owner", ["owner"])
    with op.batch_alter_table("learning_progress") as table:
        table.alter_column("id", existing_type=sa.String(length=32), type_=sa.String(length=64),
                           existing_nullable=False)
    with op.batch_alter_table("mail_sign_ins") as table:
        table.add_column(sa.Column("email", sa.String(length=320), nullable=False, server_default=""))
        table.add_column(sa.Column("refresh_token", sa.Text(), nullable=False, server_default=""))
        table.add_column(sa.Column("code", sa.Text(), nullable=False, server_default=""))
        table.add_column(sa.Column("attempts", sa.Integer(), nullable=False, server_default="0"))


def downgrade() -> None:
    with op.batch_alter_table("mail_sign_ins") as table:
        for name in ("attempts", "code", "refresh_token", "email"):
            table.drop_column(name)
    with op.batch_alter_table("scan_history") as table:
        table.drop_index("ix_scan_history_owner")
        table.drop_column("owner")
