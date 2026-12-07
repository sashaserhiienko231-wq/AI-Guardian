"""Data retention enforcement for scan history and authentication sessions."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
import os
import threading
import time

from sqlalchemy.orm import Session

from app.models.models import ScanHistory, Session as AuthSession

_PURGE_LOCK = threading.Lock()
_LAST_PURGE_AT: float | None = None
_PURGE_INTERVAL_SECONDS = 3600.0


def get_retention_days() -> int:
    """Return the configured scan history retention period in days."""
    raw = os.getenv("SCAN_RETENTION_DAYS", "365").strip()
    try:
        days = int(raw)
    except ValueError:
        return 365
    return max(1, days)


def purge_expired_data(
    db: Session,
    *,
    retention_days: int | None = None,
    now: datetime | None = None,
) -> dict[str, int]:
    """Delete scan history past retention and expired or stale revoked sessions."""
    effective_now = now or datetime.now(timezone.utc)
    days = get_retention_days() if retention_days is None else max(1, retention_days)
    scan_cutoff = effective_now - timedelta(days=days)
    revoked_cutoff = effective_now - timedelta(days=min(days, 30))

    deleted_scans = (
        db.query(ScanHistory)
        .filter(ScanHistory.created_at < scan_cutoff)
        .delete(synchronize_session=False)
    )
    deleted_sessions = (
        db.query(AuthSession)
        .filter(
            (AuthSession.expires_at < effective_now)
            | ((AuthSession.revoked.is_(True)) & (AuthSession.created_at < revoked_cutoff))
        )
        .delete(synchronize_session=False)
    )
    db.commit()
    return {
        "deleted_scans": int(deleted_scans or 0),
        "deleted_sessions": int(deleted_sessions or 0),
    }


def maybe_purge_expired_data(db: Session, *, force: bool = False) -> dict[str, int] | None:
    """Run retention cleanup at most once per interval unless forced."""
    global _LAST_PURGE_AT
    now_mono = time.monotonic()
    with _PURGE_LOCK:
        if not force and _LAST_PURGE_AT is not None and now_mono - _LAST_PURGE_AT < _PURGE_INTERVAL_SECONDS:
            return None
        _LAST_PURGE_AT = now_mono
    return purge_expired_data(db)
