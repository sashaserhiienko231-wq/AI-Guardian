import base64
import hashlib
import hmac
import json
import os
import secrets
import time
from datetime import datetime, timedelta, timezone

from sqlalchemy.orm import Session as DbSession

from app.models.models import Session, User

ACCESS_TTL = 15 * 60
REFRESH_TTL = 30 * 24 * 60 * 60


def _key() -> bytes:
    value = os.getenv("AUTH_SIGNING_KEY", "")
    if len(value) < 32:
        raise RuntimeError("AUTH_SIGNING_KEY must contain at least 32 characters")
    return value.encode()


def hash_password(password: str) -> str:
    salt = secrets.token_bytes(16)
    digest = hashlib.scrypt(password.encode(), salt=salt, n=2**14, r=8, p=1)
    return "scrypt$16384$8$1$" + base64.urlsafe_b64encode(salt + digest).decode()


def verify_password(password: str, encoded: str) -> bool:
    try:
        prefix, value = encoded.split("$", 1)
        if prefix != "scrypt":
            return False
        _, n, r, p, payload = value.split("$", 4)
        raw = base64.urlsafe_b64decode(payload.encode())
        salt, expected = raw[:16], raw[16:]
        actual = hashlib.scrypt(password.encode(), salt=salt, n=int(n), r=int(r), p=int(p), dklen=len(expected))
        return hmac.compare_digest(actual, expected)
    except (ValueError, TypeError):
        return False


def _encode(payload: dict) -> str:
    body = base64.urlsafe_b64encode(json.dumps(payload, separators=(",", ":")).encode()).rstrip(b"=")
    signature = hmac.new(_key(), body, hashlib.sha256).digest()
    return body.decode() + "." + base64.urlsafe_b64encode(signature).rstrip(b"=").decode()


def _decode(token: str) -> dict:
    try:
        body, signature = token.split(".", 1)
        expected = hmac.new(_key(), body.encode(), hashlib.sha256).digest()
        actual = base64.urlsafe_b64decode(signature + "=" * (-len(signature) % 4))
        if not hmac.compare_digest(actual, expected):
            raise ValueError
        payload = json.loads(base64.urlsafe_b64decode(body + "=" * (-len(body) % 4)))
        if int(payload["exp"]) <= int(time.time()):
            raise ValueError
        return payload
    except (ValueError, KeyError, TypeError, json.JSONDecodeError):
        raise ValueError("Invalid or expired access token")


def issue_access(user: User, session: Session) -> str:
    now = int(time.time())
    return _encode({"sub": user.id, "sid": session.id, "iat": now, "exp": now + ACCESS_TTL})


def new_refresh(db: DbSession, user: User) -> tuple[Session, str]:
    raw = secrets.token_urlsafe(48)
    session = Session(user_id=user.id, refresh_token_hash=hashlib.sha256(raw.encode()).hexdigest(),
                      expires_at=datetime.now(timezone.utc) + timedelta(seconds=REFRESH_TTL))
    db.add(session)
    db.flush()
    return session, raw


def refresh_hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def decode_access(token: str) -> dict:
    return _decode(token)
