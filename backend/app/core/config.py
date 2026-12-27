"""Environment configuration shared by the whole backend."""
import os
import secrets
import threading
from pathlib import Path

from dotenv import dotenv_values

VERSION = "3.0.0"
BACKEND_ROOT = Path(__file__).resolve().parents[2]
# They follow from this file, not from the folder in which the server was started.
# A name in both files has the value of the first one.
ENV_FILES = (BACKEND_ROOT / ".env", BACKEND_ROOT.parent / ".env")
_from_files: dict[str, str] = {}
_files_seen: list[tuple[Path, int, int]] = []
_env_lock = threading.Lock()


def load_environment() -> set[str]:
    """Take over the settings of the ``.env`` files, again whenever they have changed.

    So a new key works without a restart. Real environment variables win. Returns the
    names, never the values, of the settings that are different now.
    """
    global _files_seen
    if os.getenv("AI_GUARDIAN_SKIP_DOTENV"):
        return set()
    with _env_lock:
        found = [(file, file.stat()) for file in ENV_FILES if file.is_file()]
        seen = [(file, state.st_mtime_ns, state.st_size) for file, state in found]
        if seen == _files_seen:
            return set()
        settings: dict[str, str] = {}
        for file, _ in reversed(found):
            # Notepad of Windows may put an invisible mark in front of the first line.
            values = dotenv_values(file, encoding="utf-8-sig")
            settings.update({name: value for name, value in values.items() if value is not None})
        if _from_files and not settings:
            return set()  # An editor is writing the file at this very moment.
        _files_seen = seen
        changed = {name for name in settings.keys() | _from_files.keys()
                   if settings.get(name) != _from_files.get(name)
                   and (name in _from_files or name not in os.environ)}
        for name in changed:
            if name in settings:
                os.environ[name] = _from_files[name] = settings[name]
            else:
                del _from_files[name]
                os.environ.pop(name, None)
        return changed


def env_int(name: str, default: int, minimum: int = 0) -> int:
    try:
        return max(minimum, int(os.getenv(name) or default))
    except ValueError:
        return default


def is_production() -> bool:
    return (os.getenv("API_PRODUCTION") or "false").strip().lower() in {"1", "true", "yes"}


def has_valid_token(authorization: str | None) -> bool:
    token = os.getenv("API_AUTH_TOKEN")
    return bool(token) and secrets.compare_digest(
        (authorization or "").encode(), f"Bearer {token}".encode())


load_environment()
