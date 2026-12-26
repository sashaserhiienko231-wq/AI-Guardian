import uuid
from datetime import datetime, timezone

from sqlalchemy import JSON, Boolean, DateTime, ForeignKey, Integer, String, Text, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from app.core.database import Base


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class ScanHistory(Base):
    __tablename__ = "scan_history"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    # SHA-256 of the random key of the device. Empty in rows from before 3.0: nobody sees them.
    owner: Mapped[str] = mapped_column(String(64), nullable=False, default="", server_default="", index=True)
    scan_type: Mapped[str] = mapped_column(String(32), nullable=False, index=True)
    risk_score: Mapped[int] = mapped_column(Integer, nullable=False)
    risk_category: Mapped[str] = mapped_column(String(32), nullable=False, index=True)
    indicators: Mapped[list] = mapped_column(JSON, nullable=False, default=list)
    summary: Mapped[str] = mapped_column(Text, nullable=False, default="")
    # Host or content kind only. Paths, queries and message text are never stored.
    target: Mapped[str] = mapped_column(String(255), nullable=False, default="", server_default="")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, index=True)


class LearningProgressRow(Base):
    __tablename__ = "learning_progress"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)  # The owner, like in ScanHistory
    completed_lessons: Mapped[list] = mapped_column(JSON, nullable=False, default=list)
    quiz_results: Mapped[list] = mapped_column(JSON, nullable=False, default=list)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, onupdate=utcnow)


class MailSignIn(Base):
    """A sign-in that waits for the answer of Google, then for the code from the browser."""
    __tablename__ = "mail_sign_ins"

    state: Mapped[str] = mapped_column(String(64), primary_key=True)  # SHA-256
    mailbox: Mapped[str] = mapped_column(String(64), nullable=False)
    verifier: Mapped[str] = mapped_column(Text, nullable=False)  # Encrypted
    # Filled in once Google has agreed and only the code is missing.
    email: Mapped[str] = mapped_column(String(320), nullable=False, default="", server_default="")
    refresh_token: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")  # Encrypted
    code: Mapped[str] = mapped_column(Text, nullable=False, default="", server_default="")  # Encrypted
    attempts: Mapped[int] = mapped_column(Integer, nullable=False, default=0, server_default="0")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class MailAccount(Base):
    __tablename__ = "mail_accounts"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    # SHA-256 of the random key of the device, so devices do not see each other's mail.
    mailbox: Mapped[str] = mapped_column(String(64), nullable=False, unique=True)
    email: Mapped[str] = mapped_column(String(320), nullable=False, default="", index=True)
    refresh_token: Mapped[str] = mapped_column(Text, nullable=False, default="")  # Encrypted
    history_id: Mapped[str] = mapped_column(String(32), nullable=False, default="")
    auto_check: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    interval_minutes: Mapped[int] = mapped_column(Integer, nullable=False, default=15)
    ai_consent: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    checked_count: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    last_error: Mapped[str] = mapped_column(String(40), nullable=False, default="")
    connected_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    seen_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    last_check_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    watch_expires_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class MailFinding(Base):
    """A suspicious message. Its text is never stored."""
    __tablename__ = "mail_findings"
    __table_args__ = (UniqueConstraint("account_id", "message_id"),)

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    account_id: Mapped[str] = mapped_column(
        String(36), ForeignKey("mail_accounts.id", ondelete="CASCADE"), nullable=False, index=True)
    message_id: Mapped[str] = mapped_column(String(64), nullable=False)
    sender: Mapped[str] = mapped_column(String(320), nullable=False, default="")
    subject: Mapped[str] = mapped_column(String(200), nullable=False, default="")
    links: Mapped[list] = mapped_column(JSON, nullable=False, default=list)  # Domains only
    risk_score: Mapped[int] = mapped_column(Integer, nullable=False)
    risk_category: Mapped[str] = mapped_column(String(32), nullable=False)
    indicators: Mapped[list] = mapped_column(JSON, nullable=False, default=list)
    ai_report: Mapped[dict | None] = mapped_column(JSON(none_as_null=True))
    received_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, index=True)
