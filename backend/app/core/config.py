"""Environment configuration shared by the whole backend."""
import os
import secrets
from pathlib import Path

from dotenv import load_dotenv

VERSION = "3.0.0"
BACKEND_ROOT = Path(__file__).resolve().parents[2]


def load_environment() -> None:
    """Load ``.env`` from the project root. Real environment variables win."""
    if os.getenv("AI_GUARDIAN_SKIP_DOTENV"):
        return
    for candidate in (BACKEND_ROOT / ".env", BACKEND_ROOT.parent / ".env"):
        if candidate.is_file():
            load_dotenv(candidate, override=False)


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
