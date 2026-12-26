"""What every AI provider shares: one kind of error and one time limit."""
from __future__ import annotations

import os

import httpx


class AssistantError(RuntimeError):
    """A provider failure with a stable code and an HTTP status for the client."""

    def __init__(self, message: str, code: str, status_code: int = 503,
                 provider_message: str = "") -> None:
        super().__init__(message)
        self.message = message
        self.code = code
        self.status_code = status_code
        # The provider's own words, so that a person can see the exact reason.
        self.provider_message = provider_message


def ai_timeout() -> httpx.Timeout:
    try:
        seconds = float(os.getenv("AI_TIMEOUT_SECONDS") or 60)
    except ValueError:
        seconds = 60.0
    return httpx.Timeout(seconds, connect=min(5.0, seconds))
