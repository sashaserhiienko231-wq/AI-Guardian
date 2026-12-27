"""Google Safe Browsing, version 5: does Google list an address as dangerous?

Reference: https://developers.google.com/safe-browsing/reference/rest/v5/urls/search
The key stays on this server. It travels in a header, because addresses end up in logs.
"""
from __future__ import annotations

import logging
import os
import re
import string
import threading
import time
from collections.abc import Iterator
from dataclasses import asdict, dataclass
from datetime import datetime, timezone
from typing import Any, NamedTuple
from urllib.parse import quote, urlsplit

import httpx

from app.core.config import VERSION

logger = logging.getLogger(__name__)

API_VERSION = "v5"
_METHOD = f"https://safebrowsing.googleapis.com/{API_VERSION}/urls:search"
_THREATS = {"MALWARE", "SOCIAL_ENGINEERING", "UNWANTED_SOFTWARE", "POTENTIALLY_HARMFUL_APPLICATION"}
# Google takes 50 addresses at once. Above about 16,000 characters it only shows an error page.
_MOST_ADDRESSES = 50
_MOST_CHARACTERS = 12_000
_TIMEOUT_SECONDS = 5.0
_RETRY_SECONDS = 0.5
_PAUSE_SECONDS = 60.0
_CACHE_LIMIT = 2048
_HOST_CHARACTERS = frozenset(string.ascii_lowercase + string.digits + "-_.")
# These can pass within a moment. After a timeout nobody should wait a second time.
_WORTH_A_RETRY = {"unreachable", "google_down"}


@dataclass(frozen=True)
class Exchange:
    """How one request to Google ended. Holds neither the key nor a checked address."""
    at: datetime
    latency_ms: int
    code: str = ""  # Empty after a real answer.
    http_status: int | None = None
    reason: str = ""  # Google's own word for a refusal.
    sent: bool = True


class Answer(NamedTuple):
    pages: list[str]  # Dangerous ones; Google often names only the beginning of an address.
    keep_seconds: float
    exchange: Exchange


class SafeBrowsingError(Exception):
    """Google gave no verdict. The code is explained by the application."""

    def __init__(self, exchange: Exchange) -> None:
        super().__init__(f"{exchange.code} (HTTP {exchange.http_status}, {exchange.reason or 'no reason'})")
        self.exchange = exchange


_cache: dict[str, tuple[float, bool]] = {}
_last_success: Exchange | None = None
_last_failure: Exchange | None = None
_paused_until = 0.0
_lock = threading.Lock()


def _key() -> str:
    return (os.getenv("GOOGLE_SAFE_BROWSING_API_KEY") or "").strip()


def is_configured() -> bool:
    return bool(_key())


def ask(addresses: list[str]) -> Answer:
    """One real request about up to 50 addresses, repeated once after a short failure."""
    answer = _send(addresses)
    if answer.exchange.code in _WORTH_A_RETRY:
        time.sleep(_RETRY_SECONDS)
        answer = _send(addresses)
    _remember(answer.exchange)
    if answer.exchange.code:
        raise SafeBrowsingError(answer.exchange)
    return answer


def _send(addresses: list[str]) -> Answer:
    at, started = datetime.now(timezone.utc), time.perf_counter()

    def failed(code: str, **facts: Any) -> Answer:
        return Answer([], 0.0, ended(code, **facts))

    def ended(code: str = "", **facts: Any) -> Exchange:
        return Exchange(at, round((time.perf_counter() - started) * 1000), code, **facts)

    key = _key()
    if not key.isascii():
        # A letter of another alphabet, typed by mistake, cannot even be sent.
        return failed("invalid_key", sent=False)
    try:
        response = httpx.get(
            _METHOD,
            params=[("alt", "json"), *(("urls", address) for address in addresses)],
            headers={"X-Goog-Api-Key": key, "User-Agent": f"ai-guardian/{VERSION}"},
            timeout=_TIMEOUT_SECONDS,
        )
    except httpx.HTTPError as error:
        return failed("timeout" if isinstance(error, httpx.TimeoutException) else "unreachable",
                      sent=not isinstance(error, (httpx.ConnectError, httpx.ConnectTimeout)))
    status = response.status_code
    if not response.is_success:
        code, reason = _refusal(response)
        return failed(code, http_status=status, reason=reason)
    try:
        payload = response.json()
        pages = [str(threat["url"]) for threat in payload.get("threats", [])
                 if _THREATS.intersection(threat["threatTypes"])]
        # Missing only when no address has reached Google, and then nothing was checked.
        keep_seconds = float(payload["cacheDuration"].removesuffix("s"))
    except (ValueError, KeyError, TypeError, AttributeError):
        return failed("unexpected_answer", http_status=status)
    return Answer(pages, keep_seconds, ended(http_status=status))


def _refusal(response: httpx.Response) -> tuple[str, str]:
    """Why Google refused: a code for the application, and Google's own word."""
    try:
        error = response.json()["error"]
        reasons = [detail["reason"] for detail in error.get("details", []) if "reason" in detail]
        reason = str((reasons or [error.get("status")])[0])
    except (ValueError, KeyError, TypeError, AttributeError):
        reason = ""
    # Only a constant such as API_KEY_INVALID is shown, never a sentence.
    reason = reason if re.fullmatch(r"[A-Z][A-Z0-9_]{0,60}", reason) else ""
    status = response.status_code
    if reason == "API_KEY_INVALID" or status == 401:
        return "invalid_key", reason
    if status == 403:
        return "api_disabled" if reason == "SERVICE_DISABLED" else "permission_denied", reason
    if status == 429:
        return "limit", reason
    return "google_down" if status >= 500 else "bad_request", reason


def _remember(exchange: Exchange) -> None:
    global _last_success, _last_failure, _paused_until
    with _lock:
        if exchange.code:
            _last_failure = exchange
        else:
            _last_success = exchange
        # A used-up limit does not come back by asking on.
        _paused_until = time.monotonic() + _PAUSE_SECONDS if exchange.code == "limit" else 0.0


def _address(url: str) -> str | None:
    """What Google has to know of an address, or ``None`` when it leads nowhere.

    One address that Google cannot read makes it refuse the whole request, so a broken
    link in a message could hide the dangerous one next to it. The port and the sign-in
    name play no part in the lists, and what follows "#" never leaves a browser.
    """
    try:
        parts = urlsplit(url.strip())
        host = (parts.hostname or "").rstrip(".").encode("idna").decode()
        url.encode()
    except ValueError:
        return None
    if re.fullmatch(r"[0-9a-f:.]+", host) and ":" in host:
        host = f"[{host}]"
    elif len(host) > 253 or "." not in host or not all(host.split(".")) or not _HOST_CHARACTERS.issuperset(host):
        return None
    query = f"?{parts.query}" if parts.query else ""
    # Google also compares the site and its first folders, so a beginning is enough.
    return f"{parts.scheme}://{host}{parts.path or '/'}{query}"[:2048]


def _portions(addresses: list[str]) -> Iterator[list[str]]:
    portion: list[str] = []
    size = 0
    for address in addresses:
        length = len(quote(address, safe="")) + len("&urls=")
        if portion and (len(portion) == _MOST_ADDRESSES or size + length > _MOST_CHARACTERS):
            yield portion
            portion, size = [], 0
        portion.append(address)
        size += length
    if portion:
        yield portion


def _keep(addresses: list[str], dangerous: bool, seconds: float) -> None:
    """Google requires every answer to be kept for the time that it names."""
    with _lock:
        for address in addresses:
            if len(_cache) >= _CACHE_LIMIT:
                _cache.pop(next(iter(_cache)))
            _cache[address] = (time.monotonic() + seconds, dangerous)


def any_dangerous(urls: list[str]) -> bool | None:
    """Whether Google lists one of the addresses; ``None`` without an answer about all of them."""
    addresses = list(dict.fromkeys(filter(None, map(_address, urls))))
    if not addresses or not is_configured():
        return None
    now = time.monotonic()
    with _lock:
        known = {address: _cache[address][1] for address in addresses
                 if address in _cache and _cache[address][0] > now}
        paused = now < _paused_until
    if any(known.values()):
        return True
    complete = True
    for portion in _portions([address for address in addresses if address not in known]):
        if paused:
            return None
        try:
            answer = ask(portion)
        except SafeBrowsingError as failure:
            logger.warning("Safe Browsing gave no answer: %s", failure)
            if failure.exchange.code != "bad_request":
                return None
            # It was about this portion; the next one can still hold a dangerous page.
            complete = False
            continue
        if answer.pages:
            # Of several addresses it is not certain which one Google means.
            if len(portion) == 1:
                _keep(portion, True, answer.keep_seconds)
            return True
        _keep(portion, False, answer.keep_seconds)
    return False if complete else None


def check(*urls: str) -> str:
    """``not_configured``, ``unavailable``, ``clean`` or ``unsafe``. No answer is never clean."""
    if not is_configured():
        return "not_configured"
    return {None: "unavailable", False: "clean", True: "unsafe"}[any_dangerous(list(urls))]


def facts(exchange: Exchange | None = None) -> dict[str, Any]:
    """The diagnosis for the application: what happened, without the key and the address."""
    return {
        "key_loaded": is_configured(),
        "api_version": API_VERSION,
        "request_sent": bool(exchange and exchange.sent),
        "http_status": exchange.http_status if exchange else None,
        "reason": exchange.reason if exchange else "",
        "answer_ms": exchange.latency_ms if exchange and exchange.http_status else None,
        "last_success_at": _last_success.at if _last_success else None,
        "last_error": asdict(_last_failure) if _last_failure else None,
    }


def forget() -> None:
    global _last_success, _last_failure, _paused_until
    with _lock:
        _cache.clear()
        _last_success = _last_failure = None
        _paused_until = 0.0
