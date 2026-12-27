import os
from typing import Annotated

from fastapi import Header, HTTPException

from app.core.config import has_valid_token, is_production
from app.services.gmail import mailbox_id
from app.services.protection import follow_settings

DeviceKey = Header(alias="X-Mailbox-Key", min_length=32, max_length=128)


def require_authorization(authorization: str | None = Header(default=None)) -> None:
    """Require the bearer token once it is configured; production always needs one."""
    follow_settings()
    if not os.getenv("API_AUTH_TOKEN"):
        if is_production():
            raise HTTPException(status_code=503, detail="Production API token is not configured")
        return
    if not has_valid_token(authorization):
        raise HTTPException(status_code=401, detail="Authorization required",
                            headers={"WWW-Authenticate": "Bearer"})


def owner(key: Annotated[str, DeviceKey]) -> str:
    """Whose data is meant. People share the access token, but never this random key."""
    return mailbox_id(key)


def owner_if_known(key: Annotated[str | None, DeviceKey] = None) -> str | None:
    """For checks: they also work without a key, but then nothing is stored."""
    return mailbox_id(key) if key else None
