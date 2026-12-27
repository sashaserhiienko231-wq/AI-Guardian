"""Storage and statistics of scan results."""
import csv
import io
import logging
import threading
import time
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from sqlalchemy import and_, case, delete, desc, func, or_, select
from sqlalchemy.exc import OperationalError
from sqlalchemy.orm import Session

from app.core.config import env_int
from app.models.models import ScanHistory

logger = logging.getLogger(__name__)

RECOMMENDATIONS = {
    "REVIEW_THREATS": "Review the high-risk findings in the history.",
    "RUN_FIRST_SCAN": "Run a check to start building your security history.",
    "UNIQUE_PASSWORDS": "Use a unique password for every account.",
}
PERIOD_DAYS = {"day": 1, "week": 7, "month": 30}
_CLEANUP_INTERVAL_SECONDS = 3600
_cleanup_lock = threading.Lock()
_last_cleanup = float("-inf")


def retention_days() -> int:
    """Days to keep the history; ``0`` keeps it forever."""
    return env_int("HISTORY_RETENTION_DAYS", 365)


def delete_expired(db: Session) -> int:
    days = retention_days()
    if days == 0:
        return 0
    cutoff = datetime.now(timezone.utc) - timedelta(days=days)
    removed = db.execute(delete(ScanHistory).where(ScanHistory.created_at < cutoff)).rowcount
    db.commit()
    return removed


def _delete_expired_periodically(db: Session) -> None:
    global _last_cleanup
    now = time.monotonic()
    with _cleanup_lock:
        if now - _last_cleanup < _CLEANUP_INTERVAL_SECONDS:
            return
        _last_cleanup = now
    delete_expired(db)


def save_scan(db: Session, owner: str | None, scan_type: str, result: dict) -> dict:
    """Store a check for its owner. Without an owner it is only answered."""
    row = ScanHistory(
        id=str(uuid4()),
        owner=owner or "",
        scan_type=scan_type,
        risk_score=result["risk_score"],
        risk_category=result["risk_category"],
        indicators=result["indicators"],
        summary=" ".join(result["explanations"])[:500],
        target=result["target"],
        created_at=datetime.now(timezone.utc),
    )
    if owner:
        try:
            db.add(row)
            db.commit()
            _delete_expired_periodically(db)
        except OperationalError as error:
            # The result matters more than its place in the history.
            db.rollback()
            logger.error("A check could not be stored: %s", error.orig)
    return {**result, "id": row.id, "type": scan_type, "timestamp": row.created_at}


def _level_condition(level: str):
    score = ScanHistory.risk_score
    known = ScanHistory.risk_category != "UNKNOWN"
    return {
        "unknown": ScanHistory.risk_category == "UNKNOWN",
        "low": and_(known, score < 20),
        "elevated": and_(known, score >= 20, score < 40),
        "high": and_(known, score >= 40),
    }[level]


def find_scans(db: Session, owner: str, *, page: int, limit: int, scan_type: str | None, search: str | None,
               level: str | None, period: str | None, sort: str) -> tuple[list[ScanHistory], int]:
    conditions = [ScanHistory.owner == owner]
    if scan_type:
        conditions.append(ScanHistory.scan_type == scan_type)
    if search:
        conditions.append(or_(ScanHistory.target.icontains(search, autoescape=True),
                              ScanHistory.summary.icontains(search, autoescape=True)))
    if level:
        conditions.append(_level_condition(level))
    if period in PERIOD_DAYS:
        since = datetime.now(timezone.utc) - timedelta(days=PERIOD_DAYS[period])
        conditions.append(ScanHistory.created_at >= since)
    newest = desc(ScanHistory.created_at)
    order = {
        "newest": [newest],
        "oldest": [ScanHistory.created_at.asc()],
        "risk_high": [desc(ScanHistory.risk_score), newest],
        "risk_low": [ScanHistory.risk_score.asc(), newest],
    }[sort]
    total = db.scalar(select(func.count(ScanHistory.id)).where(*conditions)) or 0
    items = db.scalars(
        select(ScanHistory).where(*conditions).order_by(*order, ScanHistory.id)
        .offset((page - 1) * limit).limit(limit)
    ).all()
    return list(items), total


def daily_activity(db: Session, owner: str, utc_offset_minutes: int, days: int = 7) -> list[dict]:
    """Checks per calendar day of the client, oldest day first, today included."""
    zone = timezone(timedelta(minutes=utc_offset_minutes))
    today = datetime.now(zone).date()
    counts = {today - timedelta(days=back): [0, 0] for back in range(days - 1, -1, -1)}
    since = datetime.combine(min(counts), datetime.min.time(), zone)
    rows = db.execute(
        select(ScanHistory.created_at, _level_condition("high"))
        .where(ScanHistory.owner == owner, ScanHistory.created_at >= since.astimezone(timezone.utc))
    )
    for created, is_threat in rows:
        aware = created if created.tzinfo else created.replace(tzinfo=timezone.utc)
        day = counts.get(aware.astimezone(zone).date())
        if day:
            day[0] += 1
            day[1] += bool(is_threat)
    return [{"date": day.isoformat(), "total": total, "threats": threats}
            for day, (total, threats) in counts.items()]


def statistics(db: Session, owner: str, period: str, utc_offset_minutes: int = 0) -> dict:
    conditions = [ScanHistory.owner == owner]
    if period in PERIOD_DAYS:
        since = datetime.now(timezone.utc) - timedelta(days=PERIOD_DAYS[period])
        conditions.append(ScanHistory.created_at >= since)

    def count(level: str):
        return func.coalesce(func.sum(case((_level_condition(level), 1), else_=0)), 0)

    def count_type(name: str):
        return func.coalesce(func.sum(case((ScanHistory.scan_type == name, 1), else_=0)), 0)

    total, unknown, safe, elevated, threats, links, messages, last = db.execute(
        select(
            func.count(ScanHistory.id), count("unknown"), count("low"), count("elevated"), count("high"),
            count_type("url"), count_type("email"),
            func.max(ScanHistory.created_at),
        ).where(*conditions)
    ).one()
    categories = db.execute(
        select(ScanHistory.risk_category, func.count(ScanHistory.id)).where(*conditions)
        .group_by(ScanHistory.risk_category)
    ).all()
    codes = []
    if threats:
        codes.append("REVIEW_THREATS")
    if total == 0:
        codes.append("RUN_FIRST_SCAN")
    codes.append("UNIQUE_PASSWORDS")
    return {
        "period": period,
        "security_score": 100 - round(threats * 100 / total) if total else None,
        "security_score_formula": "100 - rounded percentage of scans with risk_score >= 40",
        "total_scans": total,
        "threats_detected": threats,
        "elevated_scans": elevated,
        "safe_scans": safe,
        "unknown_scans": unknown,
        "suspicious_scans": elevated + threats,
        "links_checked": links,
        "messages_checked": messages,
        "threat_distribution": [{"category": name, "count": amount} for name, amount in categories],
        "recommendation_codes": codes,
        "recommendations": [RECOMMENDATIONS[code] for code in codes],
        "activity": daily_activity(db, owner, utc_offset_minutes),
        "last_scan_timestamp": last.replace(tzinfo=timezone.utc) if last and last.tzinfo is None else last,
    }


def _csv_cell(value: object) -> str:
    """Neutralise spreadsheet formulas in exported text."""
    text = str(value)
    return "'" + text if text[:1] in {"=", "+", "-", "@", "\t", "\r"} else text


def export_csv(rows: list[ScanHistory]) -> str:
    output = io.StringIO(newline="")
    writer = csv.writer(output)
    writer.writerow(["id", "scan_type", "target", "risk_score", "risk_category", "summary", "created_at"])
    for row in rows:
        created = row.created_at if row.created_at.tzinfo else row.created_at.replace(tzinfo=timezone.utc)
        writer.writerow([_csv_cell(value) for value in (
            row.id, row.scan_type, row.target, row.risk_score, row.risk_category, row.summary,
            created.isoformat())])
    return output.getvalue()
