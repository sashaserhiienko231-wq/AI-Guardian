"""Isolated test environment: temporary database, no .env file, no real DNS."""
import os
import shutil
import socket
import tempfile
from ipaddress import ip_address
from pathlib import Path

import pytest

_workspace = Path(tempfile.mkdtemp(prefix="ai-guardian-tests-"))
os.environ["AI_GUARDIAN_SKIP_DOTENV"] = "1"
# No test downloads the real lists of dangerous domains.
os.environ["BLOCKLIST_UPDATE_HOURS"] = "0"
# An empty PostgreSQL database for the tests: GitHub also uses the kind of the server in the cloud.
os.environ["DATABASE_URL"] = os.getenv("TEST_DATABASE_URL") or f"sqlite:///{(_workspace / 'test.db').as_posix()}"
for _name in (
    "AI_PROVIDER", "API_AUTH_TOKEN", "API_PRODUCTION", "API_RATE_LIMIT_PER_MINUTE",
    "AI_RATE_LIMIT_PER_MINUTE", "GEMINI_API_KEY", "GEMINI_MODEL", "GOOGLE_SAFE_BROWSING_API_KEY",
    "GOOGLE_CLIENT_ID", "GOOGLE_CLIENT_SECRET", "GOOGLE_REDIRECT_URI", "MAIL_TOKEN_KEY", "MAIL_BACKGROUND_CHECK",
    "GMAIL_PUBSUB_TOPIC", "GMAIL_PUSH_AUDIENCE", "GMAIL_PUSH_ACCOUNT", "HISTORY_RETENTION_DAYS", "ML_MODEL_PATH", "OPENAI_API_KEY", "PHISHING_BLOCKLIST_PATH",
    "BLOCKLIST_SOURCES",
):
    os.environ.pop(_name, None)

_real_getaddrinfo = socket.getaddrinfo
# The random key of the device that most tests act for.
ME = {"X-Mailbox-Key": "tests-device-" + "m" * 32}


def pytest_sessionstart(session):
    from app.core.database import init_database

    init_database()


def pytest_sessionfinish(session, exitstatus):
    from app.core.database import engine

    engine.dispose()
    shutil.rmtree(_workspace, ignore_errors=True)


def _fake_getaddrinfo(host, port, *args, **kwargs):
    """Resolve every public name to one public address; keep literals real."""
    try:
        ip_address(host)
        return _real_getaddrinfo(host, port, *args, **kwargs)
    except ValueError:
        pass
    if host in {"localhost", None}:
        return _real_getaddrinfo(host, port, *args, **kwargs)
    if host.startswith("missing") or host.endswith(".invalid"):
        raise socket.gaierror("Name or service not known")
    return [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("93.184.215.14", port))]


@pytest.fixture(autouse=True)
def isolated_state(monkeypatch, tmp_path):
    from app.api.v1.mail import _mail_requests
    from app.api.v1.routes import _assistant_requests, _protection_requests
    from app.main import request_limiter
    from app.services import gemini, protection, safe_browsing, threat_lists

    monkeypatch.setattr("app.services.security.socket.getaddrinfo", _fake_getaddrinfo)
    _assistant_requests.clear()
    _mail_requests.clear()
    request_limiter.clear()
    safe_browsing.forget()
    _protection_requests.clear()
    protection.forget()
    monkeypatch.setattr(gemini, "_last_generation", None)
    monkeypatch.setattr(threat_lists, "DOWNLOADS", tmp_path / "downloaded")
    threat_lists._attempts.clear()


@pytest.fixture
def client():
    from fastapi.testclient import TestClient

    from app.main import app

    return TestClient(app, headers=ME)


@pytest.fixture
def empty_history(client):
    assert client.delete("/api/v1/history").status_code == 204
    return client
