import hashlib
import hmac


_launcher_secret: bytes | None = None


def set_launcher_secret(secret: bytes | None) -> None:
    global _launcher_secret
    if secret is not None and len(secret) != 32:
        raise ValueError("Launcher secret must be 32 bytes.")
    _launcher_secret = bytes(secret) if secret is not None else None


def proof_for_challenge(challenge: str) -> str | None:
    if _launcher_secret is None:
        return None
    try:
        challenge_bytes = bytes.fromhex(challenge)
    except ValueError:
        return None
    if len(challenge_bytes) != 32:
        return None
    return hmac.new(
        _launcher_secret, challenge_bytes, hashlib.sha256
    ).hexdigest()
