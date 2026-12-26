"""Add the connected mailboxes and their suspicious messages

Revision ID: 20261226_003
Revises: 20261225_002
"""
from alembic import op
import sqlalchemy as sa

revision = "20261226_003"
down_revision = "20261225_002"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "mail_sign_ins",
        sa.Column("state", sa.String(length=64), primary_key=True),
        sa.Column("mailbox", sa.String(length=64), nullable=False),
        sa.Column("verifier", sa.Text(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_table(
        "mail_accounts",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("mailbox", sa.String(length=64), nullable=False, unique=True),
        sa.Column("email", sa.String(length=320), nullable=False),
        sa.Column("refresh_token", sa.Text(), nullable=False),
        sa.Column("history_id", sa.String(length=32), nullable=False),
        sa.Column("auto_check", sa.Boolean(), nullable=False),
        sa.Column("interval_minutes", sa.Integer(), nullable=False),
        sa.Column("ai_consent", sa.Boolean(), nullable=False),
        sa.Column("checked_count", sa.Integer(), nullable=False),
        sa.Column("last_error", sa.String(length=40), nullable=False),
        sa.Column("connected_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("seen_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("last_check_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("watch_expires_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index("ix_mail_accounts_email", "mail_accounts", ["email"])
    op.create_table(
        "mail_findings",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("account_id", sa.String(length=36),
                  sa.ForeignKey("mail_accounts.id", ondelete="CASCADE"), nullable=False),
        sa.Column("message_id", sa.String(length=64), nullable=False),
        sa.Column("sender", sa.String(length=320), nullable=False),
        sa.Column("subject", sa.String(length=200), nullable=False),
        sa.Column("links", sa.JSON(), nullable=False),
        sa.Column("risk_score", sa.Integer(), nullable=False),
        sa.Column("risk_category", sa.String(length=32), nullable=False),
        sa.Column("indicators", sa.JSON(), nullable=False),
        sa.Column("ai_report", sa.JSON(), nullable=True),
        sa.Column("received_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint("account_id", "message_id"),
    )
    op.create_index("ix_mail_findings_account_id", "mail_findings", ["account_id"])
    op.create_index("ix_mail_findings_created_at", "mail_findings", ["created_at"])


def downgrade() -> None:
    op.drop_table("mail_findings")
    op.drop_table("mail_accounts")
    op.drop_table("mail_sign_ins")
