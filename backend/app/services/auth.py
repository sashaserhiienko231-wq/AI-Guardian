import base64
import hashlib
import hmac
import os
import secrets
import time
from datetime import datetime, timedelta, timezone

from fastapi import Header, HTTPException
from sqlalchemy.orm import Session as DbSession

from app.models.models import Session, User


def _key() -> bytes:
    value = os.getenv("AUTH_SIGNING_KEY", "")
    if len(value) < 32:
        raise RuntimeError("AUTH_SIGNING_KEY must be configured with at least 32 characters")
    return value.encode()


def validate_auth_configuration() -> None:
    _key()


def hash_password(password: str) -> str:
    salt = secrets.token_bytes(16)
    digest = hashlib.scrypt(password.encode(), salt=salt, n=2**14, r=8, p=1)
    return base64.urlsafe_b64encode(salt + digest).decode()


def verify_password(password: str, encoded: str) -> bool:
    try:
        raw = base64.urlsafe_b64decode(encoded.encode())
        salt, expected = raw[:16], raw[16:]
        actual = hashlib.scrypt(password.encode(), salt=salt, n=2**14, r=8, p=1)
        return hmac.compare_digest(actual, expected)
    except (ValueError, TypeError):
        return False


def _encode(user_id: str, session_id: str, expires: int) -> str:
    payload = f"access|{user_id}|{session_id}|{expires}".encode()
    signature = hmac.new(_key(), payload, hashlib.sha256).digest()
    return base64.urlsafe_b64encode(payload + b"." + signature).decode()


def decode_access(token: str) -> tuple[str, str]:
    try:
        raw = base64.urlsafe_b64decode(token.encode())
        signature_size = hashlib.sha256().digest_size
        separator_index = len(raw) - signature_size - 1
        if separator_index < 0 or raw[separator_index:separator_index + 1] != b".":
            raise ValueError
        payload = raw[:separator_index]
        signature = raw[separator_index + 1:]
        if not hmac.compare_digest(hmac.new(_key(), payload, hashlib.sha256).digest(), signature):
            raise ValueError
        kind, user_id, session_id, expiry = payload.decode().split("|")
        if kind != "access" or int(expiry) <= int(time.time()):
            raise ValueError
        return user_id, session_id
    except Exception as exc:
        raise HTTPException(status_code=401, detail="Invalid or expired access token") from exc


def issue_tokens(db: DbSession, user: User) -> dict[str, str | int]:
    access_ttl = int(os.getenv("ACCESS_TOKEN_TTL_SECONDS", "900"))
    refresh_ttl = int(os.getenv("REFRESH_TOKEN_TTL_SECONDS", "2592000"))
    refresh = secrets.token_urlsafe(48)
    session = Session(
        user_id=user.id,
        refresh_token_hash=hashlib.sha256(refresh.encode()).hexdigest(),
        expires_at=datetime.now(timezone.utc) + timedelta(seconds=refresh_ttl),
    )
    db.add(session)
    db.flush()
    access = _encode(user.id, session.id, int(time.time()) + access_ttl)
    db.commit()
    return {"access_token": access, "refresh_token": refresh,
            "token_type": "bearer", "expires_in": access_ttl}


def current_user(authorization: str | None, db: DbSession) -> User:
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(status_code=401, detail="Authorization required")
    user_id, session_id = decode_access(authorization[7:].strip())
    session = db.get(Session, session_id)
    expires_at = (
        session.expires_at.replace(tzinfo=timezone.utc)
        if session and session.expires_at.tzinfo is None
        else (session.expires_at if session else None)
    )
    if (
        not session
        or session.user_id != user_id
        or session.revoked
        or expires_at <= datetime.now(timezone.utc)
    ):
        raise HTTPException(status_code=401, detail="Invalid or expired session")
    user = db.get(User, user_id)
    if not user:
        raise HTTPException(status_code=401, detail="Invalid session")
    return user


def auth_dependency(authorization: str | None = Header(default=None)):
    return authorization
