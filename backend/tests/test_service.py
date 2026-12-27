"""Authorization, limits, history, assistant and storage of the running service."""
import re
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

import httpx
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, inspect, text
from uvicorn.middleware.proxy_headers import ProxyHeadersMiddleware

from app.core.database import SessionLocal, database_url
from app.main import app
from app.models.models import ScanHistory
from app.services import ai_assistant
from app.services.gmail import mailbox_id
from conftest import ME

OWNER = mailbox_id(ME["X-Mailbox-Key"])

PROTECTED = [
    ("GET", "/api/v1/history"), ("DELETE", "/api/v1/history"), ("GET", "/api/v1/history/export"),
    ("GET", "/api/v1/dashboard/statistics"), ("POST", "/api/v1/scanner/url"),
    ("POST", "/api/v1/scanner/url/ml"), ("POST", "/api/v1/scanner/email"), ("POST", "/api/v1/scanner/qr"),
    ("POST", "/api/v1/assistant/chat"), ("POST", "/api/v1/assistant/diagnostics"), ("GET", "/api/v1/assistant/providers"),
    ("GET", "/api/v1/learning/lessons"), ("GET", "/api/v1/learning/progress"),
    ("POST", "/api/v1/learning/progress"), ("GET", "/api/v1/settings"), ("GET", "/api/v1/session"),
    ("GET", "/api/v1/mail/status"), ("POST", "/api/v1/mail/connect"), ("POST", "/api/v1/mail/settings"),
    ("POST", "/api/v1/mail/confirm"), ("GET", "/api/v1/protection"), ("POST", "/api/v1/protection/dns/check"),
    ("POST", "/api/v1/mail/check"), ("GET", "/api/v1/mail/findings"), ("DELETE", "/api/v1/mail/findings"),
    ("DELETE", "/api/v1/mail/findings/x"), ("POST", "/api/v1/mail/findings/x/explain"),
    ("POST", "/api/v1/mail/disconnect"), ("POST", "/api/v1/mail/run"), ("DELETE", "/api/v1/me"),
]


@pytest.mark.parametrize(("method", "path"), PROTECTED)
def test_every_data_endpoint_needs_the_token(client, monkeypatch, method, path):
    monkeypatch.setenv("API_AUTH_TOKEN", "service-token")
    assert client.request(method, path, json={}).status_code == 401
    assert client.request(method, path, json={}, headers={"Authorization": "Bearer no"}).status_code == 401
    assert client.request(method, path, json={},
                          headers={"Authorization": "Bearer service-token"}).status_code != 401


def test_production_without_a_token_refuses_scans(client, monkeypatch):
    monkeypatch.setenv("API_PRODUCTION", "true")
    assert client.post("/api/v1/scanner/url", json={"url": "https://site.com"}).status_code == 503
    assert client.get("/api/v1/health").status_code == 200


def test_invalid_address_returns_a_stable_code(client):
    response = client.post("/api/v1/scanner/url", json={"url": "http://192.168.1.1/"})
    assert response.status_code == 422
    assert response.json()["code"] == "PRIVATE_ADDRESS"


# --- Limits -----------------------------------------------------------------

def test_rate_limit_answer_is_readable_by_a_browser(client, monkeypatch):
    monkeypatch.setenv("API_RATE_LIMIT_PER_MINUTE", "1")
    headers = {"Origin": "http://localhost:3000"}
    assert client.get("/health", headers=headers).status_code == 200
    limited = client.get("/health", headers=headers)
    assert limited.status_code == 429
    assert limited.headers["access-control-allow-origin"] == "http://localhost:3000"
    assert limited.headers["retry-after"] == "60"


TOKEN = {"Authorization": "Bearer service-token"}


def test_requests_without_the_token_do_not_use_up_the_limit_of_its_owner(client, monkeypatch):
    monkeypatch.setenv("API_AUTH_TOKEN", "service-token")
    monkeypatch.setenv("API_RATE_LIMIT_PER_MINUTE", "3")
    for headers in ({}, {"Authorization": "Bearer wrong"}, {"Authorization": "service-token"}):
        assert client.get("/api/v1/history", headers=headers).status_code == 401
    assert client.get("/api/v1/history").status_code == 429
    assert client.get("/api/v1/history", headers={"Authorization": "Bearer wrong"}).status_code == 429

    # The owner of the token has a limit of the same size, and it is a real one.
    answers = [client.get("/api/v1/history", headers=TOKEN).status_code for _ in range(4)]
    assert answers == [200, 200, 200, 429]


@pytest.mark.parametrize(("token", "warned"), [("short-token", True), ("a" * 32, False)])
def test_a_token_that_could_be_guessed_is_reported_at_the_start(monkeypatch, caplog, token, warned):
    monkeypatch.setenv("API_AUTH_TOKEN", token)
    with TestClient(app):
        pass
    assert ("could be guessed" in caplog.text) is warned
    assert token not in caplog.text


def test_an_open_server_still_limits_everyone(client, monkeypatch):
    monkeypatch.setenv("API_RATE_LIMIT_PER_MINUTE", "2")
    answers = [client.get("/api/v1/history", headers=headers).status_code for headers in ({}, TOKEN, {})]
    assert answers == [200, 200, 429]


COMPOSE = Path(__file__).resolve().parents[2] / "docker-compose.yml"
PROXY = "10.201.83.1"


def _statuses(peer: str, forwarded: list[str], trusted: str = PROXY) -> list[int]:
    """Requests as uvicorn passes them on in Docker Compose, all from one peer."""
    http = TestClient(ProxyHeadersMiddleware(app, trusted_hosts=trusted), client=(peer, 50000))
    return [http.get("/health", headers={"X-Forwarded-For": value}).status_code for value in forwarded]


def test_people_behind_the_proxy_have_separate_limits(monkeypatch):
    monkeypatch.setenv("API_RATE_LIMIT_PER_MINUTE", "1")
    assert _statuses(PROXY, ["203.0.113.1", "203.0.113.2", "203.0.113.1"]) == [200, 200, 429]


def test_an_invented_address_does_not_help_to_avoid_the_limit(monkeypatch):
    monkeypatch.setenv("API_RATE_LIMIT_PER_MINUTE", "1")
    # The proxy adds the real address at the end, whatever the client has sent.
    assert _statuses(PROXY, ["1.1.1.1, 203.0.113.9", "2.2.2.2, 203.0.113.9"]) == [200, 429]
    # Nobody else is believed, also not another container of the same network.
    assert _statuses("10.201.83.7", ["1.1.1.1", "2.2.2.2"]) == [200, 429]


@pytest.mark.skipif(not COMPOSE.exists(), reason="The project files are not part of this checkout")
def test_compose_trusts_only_the_address_of_its_own_gateway():
    compose = COMPOSE.read_text(encoding="utf-8")
    trusted = re.search(r"FORWARDED_ALLOW_IPS: \$\{TRUSTED_PROXY_IP:-([0-9.]+)\}", compose)
    gateway = re.search(r"gateway: ([0-9.]+)", compose)
    assert trusted and gateway and trusted[1] == gateway[1] == PROXY
    # The gateway stands for this computer only while the port stays on loopback.
    assert re.findall(r'"([^"]*):8000:8000"', compose) == ["127.0.0.1"]


@pytest.mark.skipif(not COMPOSE.exists(), reason="The project files are not part of this checkout")
def test_cloud_run_believes_only_the_front_end_of_google(monkeypatch):
    service = COMPOSE.with_name("cloudrun.yaml").read_text(encoding="utf-8")
    trusted = re.search(r"FORWARDED_ALLOW_IPS\n\s+value: (\S+)", service)[1]
    monkeypatch.setenv("API_RATE_LIMIT_PER_MINUTE", "1")
    assert _statuses("169.254.169.126", ["1.1.1.1, 203.0.113.9", "2.2.2.2, 203.0.113.9", "203.0.113.8"],
                     trusted) == [200, 429, 200]
    # Secrets are named in this file, never written into it.
    for name in ("GEMINI_API_KEY", "API_AUTH_TOKEN", "DATABASE_URL", "GOOGLE_CLIENT_SECRET", "MAIL_TOKEN_KEY"):
        assert re.search(rf"name: {name}\n\s+valueFrom: {{secretKeyRef:", service), name


@pytest.mark.parametrize(("configured", "used"), [
    ("postgresql://u:p@db.example/x?sslmode=require", "postgresql+psycopg://u:p@db.example/x?sslmode=require"),
    ("postgres://u:p@db.example/x", "postgresql+psycopg://u:p@db.example/x"),
    ("postgresql+psycopg://u:p@db.example/x", "postgresql+psycopg://u:p@db.example/x"),
    ("sqlite:///./other.db", "sqlite:///./other.db"),
    ("", "sqlite:///./ai_guardian.db"),
])
def test_database_address_of_a_hosting_service_is_understood(monkeypatch, configured, used):
    monkeypatch.setenv("DATABASE_URL", configured)
    assert database_url() == used


@pytest.mark.parametrize("service", ["K_SERVICE", "RENDER"])
def test_data_is_never_kept_in_files_that_disappear(monkeypatch, service):
    monkeypatch.setenv("DATABASE_URL", "")
    monkeypatch.setenv(service, "1")
    with pytest.raises(RuntimeError, match="PostgreSQL"):
        database_url()


def test_chunked_body_cannot_bypass_the_limit(client):
    def chunks():
        yield b'{"content": "'
        for _ in range(20):
            yield b"a" * 65_536
        yield b'"}'

    response = client.post("/api/v1/scanner/qr", content=chunks(),
                           headers={"Content-Type": "application/json"})
    assert response.status_code == 413


def test_declared_large_body_is_refused(client):
    response = client.post("/api/v1/scanner/qr", content=b"a" * 1_048_577)
    assert response.status_code == 413
    assert response.headers["x-content-type-options"] == "nosniff"


def test_limiter_memory_is_bounded():
    from app.core.limits import SlidingWindowLimiter

    limiter = SlidingWindowLimiter(max_clients=50)
    for number in range(500):
        assert limiter.allow(str(number), 5)
    assert len(limiter._requests) <= 50


def test_docs_page_can_load_its_assets(client):
    response = client.get("/docs")
    assert response.status_code == 200
    policy = dict(rule.split(" ", 1) for rule in response.headers["content-security-policy"].split("; "))
    assert policy["script-src"] == policy["style-src"] == "'unsafe-inline' https://cdn.jsdelivr.net"
    assert "default-src 'none'" in client.get("/health").headers["content-security-policy"]


# --- History and statistics -------------------------------------------------

def test_history_stores_the_host_but_not_the_path(empty_history):
    empty_history.post("/api/v1/scanner/url", json={"url": "https://site.com/reset?token=private-value"})
    item = empty_history.get("/api/v1/history").json()["items"][0]
    assert item["target"] == "site.com"
    assert "private-value" not in str(item)
    assert item["created_at"].endswith(("Z", "+00:00"))


def test_history_filters_and_statistics_use_all_rows(empty_history):
    client = empty_history
    for number in range(3):
        client.post("/api/v1/scanner/url", json={"url": f"https://paypal-login{number}.top/"})
    for number in range(4):
        client.post("/api/v1/scanner/url", json={"url": f"https://garden{number}.com/"})
    client.post("/api/v1/scanner/qr", json={"content": "Table 5"})
    client.post("/api/v1/scanner/email", json={"body": "See you at noon"})

    high = client.get("/api/v1/history?level=high&limit=2").json()
    assert (high["total"], len(high["items"])) == (3, 2)
    assert client.get("/api/v1/history?level=unknown").json()["total"] == 6
    assert client.get("/api/v1/history?q=garden").json()["total"] == 4
    assert client.get("/api/v1/history?q=%25").json()["total"] == 0
    assert client.get("/api/v1/history?period=day").json()["total"] == 9

    statistics = client.get("/api/v1/dashboard/statistics").json()
    assert statistics["total_scans"] == 9
    assert statistics["threats_detected"] == 3
    assert (statistics["links_checked"], statistics["messages_checked"]) == (7, 1)
    assert statistics["unknown_scans"] == 6
    assert statistics["security_score"] == 67


def test_activity_is_grouped_by_the_calendar_day_of_the_client(empty_history):
    noon = datetime.now(timezone.utc).replace(hour=12, minute=0, second=0, microsecond=0)
    rows = [(noon - timedelta(days=1), 90, "Critical"), (noon - timedelta(days=1, hours=1), 10, "UNKNOWN"),
            (noon - timedelta(days=30), 90, "Critical"),
            # 23:30 UTC two days ago is already the next day at UTC+3.
            (noon - timedelta(days=2) + timedelta(hours=11, minutes=30), 0, "Safe")]
    with SessionLocal() as db:
        for index, (created, score, category) in enumerate(rows):
            db.add(ScanHistory(id=f"activity-{index}", owner=OWNER, scan_type="url", risk_score=score, risk_category=category,
                               indicators=[], summary="", target="example.com", created_at=created))
        db.commit()

    def totals(offset):
        activity = empty_history.get(f"/api/v1/dashboard/statistics?utc_offset={offset}").json()["activity"]
        assert len(activity) == 7
        assert [day["date"] for day in activity] == sorted(day["date"] for day in activity)
        return {day["date"]: (day["total"], day["threats"]) for day in activity if day["total"]}

    yesterday, before = ((noon - timedelta(days=back)).date().isoformat() for back in (1, 2))
    assert totals(0) == {yesterday: (2, 1), before: (1, 0)}
    assert totals(180) == {yesterday: (3, 1)}


def test_empty_statistics_have_no_invented_score(empty_history):
    statistics = empty_history.get("/api/v1/dashboard/statistics").json()
    assert statistics["security_score"] is None
    assert statistics["last_scan_timestamp"] is None


def test_csv_export_neutralises_formulas():
    from app.services.history import _csv_cell

    assert _csv_cell("=HYPERLINK(1)") == "'=HYPERLINK(1)"


def test_expired_rows_are_deleted(empty_history, monkeypatch):
    from datetime import timedelta

    from app.core.database import SessionLocal, database_url
    from app.models.models import ScanHistory, utcnow
    from app.services.history import delete_expired

    with SessionLocal() as db:
        for days in (1, 40):
            db.add(ScanHistory(owner=OWNER, scan_type="url", risk_score=0, risk_category="UNKNOWN", indicators=[],
                               summary="", target="", created_at=utcnow() - timedelta(days=days)))
        db.commit()
        monkeypatch.setenv("HISTORY_RETENTION_DAYS", "0")
        assert delete_expired(db) == 0
        monkeypatch.setenv("HISTORY_RETENTION_DAYS", "30")
        assert delete_expired(db) == 1
    assert empty_history.get("/api/v1/history").json()["total"] == 1


def test_learning_progress_is_stored_in_the_database(client):
    client.post("/api/v1/learning/progress", json={"completed_lessons": ["phishing", "phishing"]})
    from app.core.database import SessionLocal, database_url
    from app.models.models import LearningProgressRow

    with SessionLocal() as db:
        assert db.get(LearningProgressRow, OWNER).completed_lessons == ["phishing"]
    assert client.get("/api/v1/learning/progress").json()["completed_lessons"] == ["phishing"]


# --- Machine learning -------------------------------------------------------

@pytest.mark.parametrize("url", [
    "https://en.wikipedia.org/wiki/Phishing", "https://github.com/python/cpython", "https://www.bbc.com/news",
])
def test_model_does_not_flag_well_known_pages(client, url):
    prediction = client.post("/api/v1/scanner/url/ml", json={"url": url}).json()["ml_prediction"]
    assert prediction["prediction"] == "LEGITIMATE"
    assert "/wiki" not in prediction["evaluated_url"]


def test_model_file_is_read_once():
    from app.ml.inference import load_configured_classifier

    assert load_configured_classifier() is load_configured_classifier()


def test_model_is_read_before_anybody_asks():
    from fastapi.testclient import TestClient

    from app.main import app
    from app.ml import inference

    inference._classifiers.clear()
    with TestClient(app):
        until = time.monotonic() + 30
        while not inference._classifiers and time.monotonic() < until:
            time.sleep(0.05)
        assert inference._classifiers


# --- Assistant --------------------------------------------------------------

def test_builtin_guide_is_not_called_generative(client):
    response = client.post("/api/v1/assistant/chat",
                           json={"message": "Як розпізнати фішинг?", "language": "uk"}).json()
    assert response["ai_generated"] is False
    assert response["topic"] == "phishing"
    assert any("а" <= char <= "я" for char in response["answer"].lower())


def _openai(monkeypatch, status, payload):
    sent = []

    def fake_post(url, **kwargs):
        sent.append(kwargs)
        return httpx.Response(status, json=payload, request=httpx.Request("POST", url))

    monkeypatch.setenv("AI_PROVIDER", "openai")
    monkeypatch.setenv("OPENAI_API_KEY", "secret-openai-key")
    monkeypatch.setattr(ai_assistant.httpx, "post", fake_post)
    return sent


def test_openai_receives_context_and_a_token_cap(client, monkeypatch):
    sent = _openai(monkeypatch, 200, {"choices": [{"message": {"content": "Answer"}}]})
    response = client.post("/api/v1/assistant/chat", json={
        "message": "And then?", "language": "en",
        "history": [{"role": "user", "content": "What is phishing?"},
                    {"role": "assistant", "content": "A scam."}],
    })
    assert response.json()["answer"] == "Answer"
    messages = sent[0]["json"]["messages"]
    assert [item["role"] for item in messages] == ["system", "user", "assistant", "user"]
    assert sent[0]["json"]["max_completion_tokens"] > 0


@pytest.mark.parametrize(("status", "payload", "code"), [
    (200, {"choices": []}, "unavailable"), (200, {"choices": [{"message": {"content": None}}]}, "empty_answer"),
    (401, {}, "invalid_key"), (429, {}, "provider_quota"), (500, {}, "unavailable"),
])
def test_openai_failures_are_explained_without_secrets(client, monkeypatch, status, payload, code):
    _openai(monkeypatch, status, payload)
    response = client.post("/api/v1/assistant/chat", json={"message": "Hello"})
    assert response.status_code == 503
    assert response.json()["code"] == code
    assert "secret-openai-key" not in response.text


def test_long_history_is_trimmed():
    history = [{"role": "user", "content": "x" * 5000} for _ in range(12)]
    messages = ai_assistant._build_messages("question", history, "en")
    assert sum(len(item["content"]) for item in messages[1:-1]) <= ai_assistant.MAX_HISTORY_CHARACTERS


# --- Database upgrade -------------------------------------------------------

def test_database_from_an_old_version_is_upgraded_without_data_loss(tmp_path, monkeypatch):
    from app.core import database

    engine = create_engine(f"sqlite:///{(tmp_path / 'old.db').as_posix()}")
    with engine.begin() as connection:
        connection.execute(text(
            "CREATE TABLE scan_history (id VARCHAR(36) PRIMARY KEY, scan_type VARCHAR(32) NOT NULL, "
            "risk_score INTEGER NOT NULL, risk_category VARCHAR(32) NOT NULL, indicators JSON NOT NULL, "
            "summary TEXT NOT NULL, created_at DATETIME NOT NULL)"))
        connection.execute(text("INSERT INTO scan_history VALUES "
                                "('1', 'url', 10, 'Safe', '[]', 'kept', '2026-01-01 00:00:00')"))
    monkeypatch.setattr(database, "engine", engine)
    database.init_database()
    database.init_database()
    with engine.connect() as connection:
        assert connection.execute(text("SELECT summary, target FROM scan_history")).one() == ("kept", "")
    assert "learning_progress" in inspect(engine).get_table_names()
    engine.dispose()


def test_the_upgrade_to_owners_keeps_rows_and_works_in_both_directions(tmp_path, monkeypatch):
    from alembic import command
    from alembic.config import Config

    from app.core import database

    engine = create_engine(f"sqlite:///{(tmp_path / 'v3.db').as_posix()}")
    monkeypatch.setattr(database, "engine", engine)
    config = Config()
    config.set_main_option("script_location", str(database.BACKEND_ROOT / "alembic").replace("%", "%%"))
    command.upgrade(config, "20261226_003")
    with engine.begin() as connection:
        connection.execute(text("INSERT INTO scan_history (id, scan_type, risk_score, risk_category, indicators, "
                                "summary, target, created_at) VALUES ('1', 'url', 10, 'Safe', '[]', 'kept', "
                                "'a.com', '2026-12-01 00:00:00')"))
        connection.execute(text("INSERT INTO mail_accounts (id, mailbox, email, refresh_token, history_id, auto_check, "
                                "interval_minutes, ai_consent, checked_count, last_error, connected_at, seen_at) VALUES "
                                "('a', 'm', 'olena@gmail.com', 'encrypted', '5', 1, 30, 0, 25, '', "
                                "'2026-12-01', '2026-12-01')"))
    database.init_database()
    with engine.connect() as connection:
        assert connection.execute(text("SELECT summary, owner FROM scan_history")).one() == ("kept", "")
        assert connection.execute(text("SELECT email, refresh_token, interval_minutes FROM mail_accounts")).one() == (
            "olena@gmail.com", "encrypted", 30)
    command.downgrade(config, "20261226_003")
    with engine.connect() as connection:
        assert connection.execute(text("SELECT summary FROM scan_history")).one() == ("kept",)
    engine.dispose()
