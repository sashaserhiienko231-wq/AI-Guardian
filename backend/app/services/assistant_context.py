import base64
import hashlib
import hmac
import json
import os
import time
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit


_CONTEXT_TTL_SECONDS = 30 * 60
_PROCESS_CONTEXT_KEY = os.urandom(32)
_SAFE_CONTEXT_SEGMENTS = {
    "account",
    "accounts",
    "auth",
    "login",
    "password",
    "reset",
    "security",
    "signin",
    "verify",
}


def _is_sensitive_path_segment(segment: str) -> bool:
    decoded = segment.lower()
    if "%" in decoded:
        return True
    if decoded not in _SAFE_CONTEXT_SEGMENTS:
        return True
    return False


def redact_url_for_assistant(url: str) -> str:
    parts = urlsplit(url)
    path = "/".join(
        "[redacted]" if _is_sensitive_path_segment(segment) else segment
        for segment in parts.path.split("/")
    )
    query = urlencode(
        [(name, "[redacted]") for name, _ in parse_qsl(parts.query, keep_blank_values=True)]
    )
    return urlunsplit((parts.scheme, parts.netloc, path, query, ""))


def _context_signing_key() -> bytes:
    auth_key = os.getenv("AUTH_SIGNING_KEY", "")
    if len(auth_key) >= 32:
        return hmac.new(
            auth_key.encode("utf-8"),
            b"AI Guardian URL Scanner assistant context v1",
            hashlib.sha256,
        ).digest()
    return _PROCESS_CONTEXT_KEY


def issue_scan_context_token(context: dict, owner_id: str | None) -> str:
    payload = {
        "context": context,
        "expires_at": int(time.time()) + _CONTEXT_TTL_SECONDS,
        "owner_id": owner_id,
    }
    encoded = json.dumps(
        payload,
        ensure_ascii=False,
        separators=(",", ":"),
        sort_keys=True,
    ).encode("utf-8")
    token_payload = base64.urlsafe_b64encode(encoded).rstrip(b"=")
    signature = hmac.new(_context_signing_key(), token_payload, hashlib.sha256)
    return f"{token_payload.decode('ascii')}.{signature.hexdigest()}"


def verify_scan_context_token(
    token: str,
    owner_id: str | None,
) -> dict:
    try:
        encoded, provided_signature = token.split(".", 1)
        expected_signature = hmac.new(
            _context_signing_key(),
            encoded.encode("ascii"),
            hashlib.sha256,
        ).hexdigest()
        if not hmac.compare_digest(provided_signature, expected_signature):
            raise ValueError
        payload_bytes = base64.urlsafe_b64decode(
            encoded + "=" * (-len(encoded) % 4)
        )
        payload = json.loads(payload_bytes)
        context = payload["context"]
        if (
            not isinstance(payload, dict)
            or payload.get("owner_id") != owner_id
            or not isinstance(payload.get("expires_at"), int)
            or payload["expires_at"] < int(time.time())
            or not isinstance(context, dict)
        ):
            raise ValueError
        return context
    except (ValueError, KeyError, TypeError, UnicodeError, json.JSONDecodeError) as exc:
        raise ValueError("Invalid or expired URL Scanner context") from exc
