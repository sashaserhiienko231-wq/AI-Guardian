"""Published lists of dangerous domains and an own one.

The lists are downloaded in the background and kept as files, so a restart or a
source without a connection does not leave the server without protection. Every
download is checked before it replaces the previous one, and an old list is
called old instead of current.
"""
from __future__ import annotations

import logging
import os
import re
import threading
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from pathlib import Path

import httpx

from app.core.config import env_int
from app.services.rules import DATA_DIRECTORY, RULES

logger = logging.getLogger(__name__)

OWN_LIST = DATA_DIRECTORY.parents[1] / "data" / "phishing-blocklist.txt"
DOWNLOADS = DATA_DIRECTORY.parents[1] / "data" / "downloaded"
STALE_AFTER = timedelta(hours=48)
RETRY_AFTER = timedelta(minutes=10)
MINIMUM_DOMAINS = 1000  # The real lists are a hundred times longer.
MINIMUM_VALID_SHARE = 0.9
MAXIMUM_BYTES = 30_000_000


@dataclass(frozen=True)
class Source:
    name: str
    url: str
    homepage: str


SOURCES = {
    # The national incident response team of Poland. Free for every purpose.
    "cert-polska": Source("CERT Polska", "https://hole.cert.pl/domains/v2/domains.txt",
                          "https://cert.pl/en/warning-list/"),
    # Joins PhishTank, OpenPhish, urlscan.io and others; free for non-commercial use.
    "phishing-army": Source("Phishing Army", "https://phishing.army/download/phishing-army-domains.txt",
                            "https://phishing.army/"),
}

_HOST = re.compile(r"(?=.{4,253}$)(?:[a-z0-9_](?:[a-z0-9_-]{0,61}[a-z0-9_])?\.)+(?:[a-z]{2,63}|xn--[a-z0-9-]{2,59})")
_UPDATED = "# updated "


def _with_parents(host: str) -> list[str]:
    labels = host.split(".")
    return [".".join(labels[index:]) for index in range(len(labels) - 1)]


# A list also covers the subdomains of its entries. An entry like "github.io" or
# "paypal.com" would therefore block countless genuine pages.
# Shorteners of large newsletter services and the former address of VKontakte were
# really in the joined list on 26 December 2026.
_SHARED_BY_MANY = {"conta.cc", "hubs.ly", "vkontakte.ru"}
_BRANDS = {domain for brand in RULES["url"]["brands"].values() for domain in brand["domains"]}
_USER_CONTENT = frozenset(RULES["url"]["user_content_hosts"])
_NEVER_WHOLE = _SHARED_BY_MANY | {
    parent for host in [*_USER_CONTENT, *RULES["url"]["shorteners"], *_BRANDS] for parent in _with_parents(host)
}


def _runs_itself(host: str) -> bool:
    """A known service runs this host itself, so nobody else can put a page there.

    The joined list really had notifications.googleapis.com on 27 December 2026:
    every link in a message of Google Classroom leads through it.
    """
    parents = _with_parents(host)
    return not _BRANDS.isdisjoint(parents) and _USER_CONTENT.isdisjoint(parents)


_lock = threading.Lock()
_cache: dict[Path, tuple[float, frozenset[str], datetime | None]] = {}
_attempts: dict[str, tuple[datetime, str]] = {}


def _now() -> datetime:
    return datetime.now(timezone.utc)


def active_sources() -> dict[str, Source]:
    """``BLOCKLIST_SOURCES``: names divided by commas, ``none``, or empty for all."""
    chosen = (os.getenv("BLOCKLIST_SOURCES") or "").strip().lower()
    if not chosen:
        return SOURCES
    names = {name.strip() for name in chosen.split(",")}
    return {name: source for name, source in SOURCES.items() if name in names}


def update_hours() -> int:
    """Hours between downloads; ``0`` switches them off."""
    return env_int("BLOCKLIST_UPDATE_HOURS", 6)


def _own_path() -> Path:
    configured = (os.getenv("PHISHING_BLOCKLIST_PATH") or "").strip()
    return Path(configured) if configured else OWN_LIST


def _read(path: Path) -> tuple[frozenset[str], datetime | None]:
    """The domains of a file and when they were downloaded."""
    try:
        modified = path.stat().st_mtime
        cached = _cache.get(path)
        if cached and cached[0] == modified:
            return cached[1], cached[2]
        text = path.read_text(encoding="utf-8")
    except FileNotFoundError:
        return frozenset(), None
    except (OSError, UnicodeDecodeError):
        logger.warning("A list of dangerous domains could not be read")
        return frozenset(), None
    updated = None
    if text.startswith(_UPDATED):
        try:
            updated = datetime.fromisoformat(text.partition("\n")[0].removeprefix(_UPDATED).strip())
        except ValueError:
            pass
    domains = frozenset(line.strip().lower().rstrip(".") for line in text.splitlines()
                        if line.strip() and not line.lstrip().startswith("#"))
    _cache[path] = (modified, domains, updated)
    return domains, updated


def _file(name: str) -> Path:
    return DOWNLOADS / f"{name}.txt"


def _lists() -> list[frozenset[str]]:
    return [_read(_own_path())[0], *(_read(_file(name))[0] for name in active_sources())]


def is_blocklisted(*hosts: str) -> bool:
    lists = _lists()
    return any(parent in domains for host in hosts for parent in _with_parents(host) for domains in lists)


# --- Downloading ----------------------------------------------------------------

def parse(text: str) -> frozenset[str]:
    """The usable domains of a downloaded list. Raises ``ValueError`` for other content."""
    lines = [line.strip().lower().rstrip(".") for line in text.splitlines()]
    entries = [line for line in lines if line and not line.startswith("#")]
    valid = {entry for entry in entries if _HOST.fullmatch(entry)}
    if len(valid) < MINIMUM_DOMAINS or len(valid) < MINIMUM_VALID_SHARE * len(set(entries)):
        raise ValueError("not a list of domains")
    return frozenset(entry for entry in valid - _NEVER_WHOLE if not _runs_itself(entry))


def _download(source: Source) -> str:
    with httpx.stream("GET", source.url, timeout=30.0, follow_redirects=False,
                      headers={"User-Agent": "ai-guardian"}) as response:
        response.raise_for_status()
        content = bytearray()
        for chunk in response.iter_bytes():
            content += chunk
            if len(content) > MAXIMUM_BYTES:
                raise ValueError("the list is too long")
    return content.decode("utf-8")


def _update(name: str, source: Source) -> str:
    """Replace one list. Returns why it stayed as it was, or an empty text."""
    try:
        domains = parse(_download(source))
        DOWNLOADS.mkdir(exist_ok=True)
        fresh = _file(name).with_suffix(".new")
        fresh.write_text(f"{_UPDATED}{_now().isoformat(timespec='seconds')}\n"
                         f"# {source.name}, {source.homepage}\n" + "\n".join(sorted(domains)) + "\n",
                         encoding="utf-8")
        # At once, so that a check never reads half a list.
        fresh.replace(_file(name))
        return ""
    except httpx.HTTPStatusError as error:
        logger.warning("The list of %s was refused: HTTP %s", source.name, error.response.status_code)
        return "refused"
    except httpx.HTTPError as error:
        logger.warning("The list of %s is unreachable: %s", source.name, type(error).__name__)
        return "unreachable"
    except ValueError as error:
        logger.warning("The list of %s was not accepted: %s", source.name, type(error).__name__)
        return "unexpected_content"
    except OSError as error:
        logger.warning("The list of %s could not be saved: %s", source.name, type(error).__name__)
        return "not_saved"


def refresh(*, force: bool = False) -> None:
    """Download every list that is due. A failed download is repeated after a pause."""
    if not force and not update_hours():
        return
    with _lock:
        for name, source in active_sources().items():
            updated = _read(_file(name))[1]
            attempt, problem = _attempts.get(name, (None, ""))
            if not force and updated and _now() - updated < timedelta(hours=update_hours()):
                continue
            if not force and problem and _now() - attempt < RETRY_AFTER:
                continue
            _attempts[name] = (_now(), _update(name, source))


# --- State ----------------------------------------------------------------------

def state() -> str:
    own = _read(_own_path())[0]
    downloaded = [(domains, updated) for domains, updated in (_read(_file(name)) for name in active_sources())
                  if domains]
    if own or any(updated and _now() - updated < STALE_AFTER for _, updated in downloaded):
        return "ready"
    if downloaded:
        return "stale"
    if any(_attempts.get(name, (None, ""))[1] for name in active_sources()):
        return "unavailable"
    # Before the first download has finished, or without anything to download.
    return "checking" if active_sources() and update_hours() else "not_configured"


def overview() -> dict:
    """What the lists hold now, where it comes from and how old it is."""
    sources = []
    for name, source in active_sources().items():
        domains, updated = _read(_file(name))
        sources.append({
            "id": name, "name": source.name, "homepage": source.homepage, "domains": len(domains),
            "updated_at": updated, "current": updated is not None and _now() - updated < STALE_AFTER,
            "error": _attempts.get(name, (None, ""))[1]})
    return {
        "state": state(), "domains": len(frozenset().union(*_lists())),  # The lists repeat each other.
        "own_domains": len(_read(_own_path())[0]), "sources": sources,
        "updated_at": max((item["updated_at"] for item in sources if item["updated_at"]), default=None)}


def check_state() -> str:
    """For the result of one check: ``completed``, ``stale`` or ``empty``."""
    return {"ready": "completed", "stale": "stale"}.get(state(), "empty")
