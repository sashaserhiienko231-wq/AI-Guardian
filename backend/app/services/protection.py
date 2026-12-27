"""The real state of everything that can take part in a check.

Nothing here follows from the settings alone: a source counts as working only
after it has just answered a real request. Results are kept for a few minutes,
so opening the application often does not send many requests.
"""
from __future__ import annotations

import logging
import secrets
import threading
import time
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from typing import Any

from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

from app.core.config import load_environment
from app.core.database import SessionLocal
from app.ml.inference import load_configured_classifier
from app.services import gemini, gmail, safe_browsing, security, threat_lists
from app.services.ai_assistant import active_provider_name
from app.services.ai_common import AssistantError
from app.services.rules import UrlValidationError

# Of the loggers on this server only this one shows more than warnings.
logger = logging.getLogger("uvicorn.error")

FRESH_SECONDS = 300
VERIFIED_FOR = timedelta(hours=24)
KNOWN_HOSTS = ("example.com", "dns.google")
# Google keeps this harmless page in its own list, so that clients can be tested.
SAFE_BROWSING_TEST = "http://testsafebrowsing.appspot.com/s/phishing.html"
SAFE_BROWSING_CLEAN = "https://www.google.com/"
# Everything else needs a change of the settings, not only patience.
_PASSING = {"provider_quota", "provider_rate_limited", "provider_down", "provider_unreachable", "timeout",
            "unreachable", "limit", "google_down"}


def _state(state: str, code: str = "", **details: Any) -> dict[str, Any]:
    return {"state": state, "code": code, **details}


def _problem(code: str, **details: Any) -> dict[str, Any]:
    return _state("unavailable" if code in _PASSING else "error", code, **details)


def _database(_: bool) -> dict[str, Any]:
    try:
        with SessionLocal() as db:
            db.execute(text("SELECT 1"))
        return _state("ready")
    except SQLAlchemyError:
        return _state("error", "database")


def _dns(_: bool) -> dict[str, Any]:
    """A known name must exist, and an invented one must not."""
    try:
        answers = [security.resolve(host) for host in KNOWN_HOSTS]
        if "resolved" not in answers:
            return _state("unavailable", "timeout" if "timeout" in answers else "unreachable")
        # Names under ".invalid" can never be registered.
        if security.resolve(f"{secrets.token_hex(8)}.invalid") == "resolved":
            return _state("error", "dns_invents")
    except UrlValidationError:
        return _state("error", "dns_invents")
    return _state("ready")


def _gemini(_: bool) -> dict[str, Any]:
    active = active_provider_name() == "gemini"
    if not gemini.is_configured():
        return _state("not_configured", active=active)
    model = gemini.model_name()
    try:
        # Free of charge: Google checks the key and names the models it may use.
        if model not in gemini.available_models(patience=10.0):
            return _state("error", "model_not_found", model=model, active=active)
    except AssistantError as failure:
        return _problem(failure.code, model=model, active=active)
    last = gemini.last_generation()
    if last and datetime.now(timezone.utc) - last.time < VERIFIED_FOR:
        if last.code:
            return _problem(last.code, model=model, active=active)
        return _state("verified", model=last.model, active=active, verified_at=last.time)
    return _state("connected", "not_asked", model=model, active=active)


def _safe_browsing(_: bool) -> dict[str, Any]:
    """Connected only when Google has just recognised its own test page, and nothing else."""
    if not safe_browsing.is_configured():
        return _state("not_configured", **safe_browsing.facts())
    try:
        answer = safe_browsing.ask([SAFE_BROWSING_TEST, SAFE_BROWSING_CLEAN])
    except safe_browsing.SafeBrowsingError as failure:
        return _problem(failure.exchange.code, **safe_browsing.facts(failure.exchange))
    hosts = {page.split("/")[0] for page in answer.pages}
    code = "" if hosts == {"testsafebrowsing.appspot.com"} else "unexpected_answer" if hosts else "test_page_not_listed"
    return _state("error" if code else "connected", code, **safe_browsing.facts(answer.exchange))


def _blocklist(forced: bool) -> dict[str, Any]:
    if forced:
        threat_lists.refresh(force=True)
    overview = threat_lists.overview()
    return {**_state(overview.pop("state")), **overview}


def _ml_model(_: bool) -> dict[str, Any]:
    return _state("ready" if load_configured_classifier() else "not_configured")


def _mail(_: bool) -> dict[str, Any]:
    """Only the server side. The mailbox itself belongs to one person: see /mail/status."""
    missing = gmail.missing_settings()
    return _state("not_configured" if missing else "ready", missing=missing)


_CHECKS: dict[str, Callable[[bool], dict[str, Any]]] = {
    "database": _database, "dns": _dns, "gemini": _gemini, "safe_browsing": _safe_browsing,
    "blocklist": _blocklist, "ml_model": _ml_model, "mail": _mail,
}
COMPONENTS = tuple(_CHECKS)
# These answer at once and from this server alone, so they are never kept.
_LOCAL = {"database", "blocklist", "ml_model", "mail"}
_results: dict[str, tuple[float, dict[str, Any]]] = {}
_locks = {name: threading.Lock() for name in _CHECKS}


def follow_settings() -> None:
    """Before every request: a key just written into ``.env`` works without a restart."""
    try:
        changed = load_environment()
    except (OSError, ValueError) as error:
        logger.warning("The settings file cannot be read: %s", type(error).__name__)
        return
    if changed:
        logger.info("The settings file has changed: %s", ", ".join(sorted(changed)))
        forget()


def check(name: str, *, forced: bool = False) -> dict[str, Any]:
    """Test one component, or return the result of a test from the last minutes."""
    asked = time.monotonic()
    with _locks[name]:
        known = _results.get(name)
        # An answer that Gemini has given in the meantime is newer than the test.
        last = gemini.last_generation() if name == "gemini" else None
        if known and last and last.time > known[1]["checked_at"]:
            known = None
        # A test that ended while this request waited is new enough even for a forced one.
        if known and (known[0] > asked or not forced and name not in _LOCAL and asked - known[0] < FRESH_SECONDS):
            return known[1]
        started = time.perf_counter()
        result = _CHECKS[name](forced)
        result["checked_at"] = datetime.now(timezone.utc)
        result["latency_ms"] = round((time.perf_counter() - started) * 1000)
        _results[name] = (time.monotonic(), result)
        return result


def overview() -> dict[str, dict[str, Any]]:
    with ThreadPoolExecutor(max_workers=len(COMPONENTS)) as pool:
        return dict(zip(COMPONENTS, pool.map(check, COMPONENTS)))


def forget() -> None:
    _results.clear()
