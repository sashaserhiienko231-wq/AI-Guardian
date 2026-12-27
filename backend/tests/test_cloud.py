"""The server on the internet: personal tokens, a database that is away, and the files for Google Cloud."""
import json
import os
import re
import subprocess
import sys
import threading
import time
from datetime import timedelta
from pathlib import Path

import pytest
import yaml
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select, text
from sqlalchemy.exc import DatabaseError, DataError, OperationalError

from app import main
from app.api.v1 import routes
from app.core import database
from app.core.config import VERSION, access_tokens
from app.core.database import SessionLocal
from app.main import app
from app.models.models import LearningProgressRow, MailAccount, MailSignIn, ScanHistory, utcnow
from app.services import gemini, gmail
from app.services.ai_common import ai_timeout
from app.services.gmail import mailbox_id
from test_isolation import OLENA, TARAS, google, mail, sign_in  # noqa: F401  (google is a fixture)

PROJECT = Path(__file__).resolve().parents[2]
FOR_OLENA, FOR_TARAS = "o" * 43, "t" * 43


def _status(client, token: str) -> int:
    return client.get("/api/v1/session", headers={"Authorization": f"Bearer {token}"}).status_code


# --- One token for each person --------------------------------------------------

@pytest.mark.parametrize("separator", [",", ", ", "\n", "\r\n"])
def test_every_person_can_have_an_own_token(client, monkeypatch, separator):
    monkeypatch.setenv("API_AUTH_TOKEN", f"olena:{FOR_OLENA}{separator}taras:{FOR_TARAS}\n")
    assert [_status(client, token) for token in (FOR_OLENA, FOR_TARAS)] == [200, 200]
    for wrong in ("olena", "", "olena:", f"{FOR_OLENA},", FOR_OLENA[:-1], f"{FOR_OLENA}{FOR_TARAS}"):
        assert _status(client, wrong) == 401, wrong

    # Taras is shut out; Olena notices nothing.
    monkeypatch.setenv("API_AUTH_TOKEN", f"olena:{FOR_OLENA}")
    assert [_status(client, token) for token in (FOR_OLENA, FOR_TARAS)] == [200, 401]


@pytest.mark.parametrize("token", ["one-token", "with,comma", "with:colon", "with, a comma and colon: " + "x" * 9])
def test_a_token_of_an_older_version_is_not_taken_apart(client, monkeypatch, token):
    monkeypatch.setenv("API_AUTH_TOKEN", token)
    assert access_tokens() == [token], "a part of it could be guessed"
    assert _status(client, token) == 200 and _status(client, token[:4]) == 401


def test_only_spaces_are_no_token(client, monkeypatch):
    monkeypatch.setenv("API_AUTH_TOKEN", " \n")
    monkeypatch.setenv("API_PRODUCTION", "true")
    assert client.get("/api/v1/session", headers={"Authorization": "Bearer "}).status_code == 503


# --- A database that is away ----------------------------------------------------

@pytest.fixture
def away(monkeypatch):
    """The address of the database leads nowhere, as while Neon has a failure."""
    engine = create_engine("postgresql+psycopg://user:hidden-password@127.0.0.1:1/x", connect_args={"connect_timeout": 2})
    monkeypatch.setattr(database, "engine", engine)
    SessionLocal.configure(bind=engine)
    yield
    SessionLocal.configure(bind=_real_engine)
    engine.dispose()


_real_engine = database.engine


def test_a_check_is_answered_without_the_database(client, away, caplog):
    answer = client.post("/api/v1/scanner/url", json={"url": "https://paypal-login7.top/"})
    assert answer.status_code == 200 and answer.json()["risk_score"] >= 40
    assert "hidden-password" not in caplog.text


def test_everything_else_says_that_the_database_is_away(client, away, caplog):
    for path in ("/history", "/dashboard/statistics", "/learning/progress", "/mail/status"):
        answer = client.get(f"/api/v1{path}")
        assert (answer.status_code, answer.json()["code"]) == (503, "database_unavailable"), path
        assert answer.headers["retry-after"]
    assert client.get("/ready").status_code == 503 and client.get("/health").status_code == 200
    assert "hidden-password" not in caplog.text


def test_strangers_cannot_keep_the_database_awake(client, monkeypatch):
    """The free hours of a hosted database are limited, and /ready needs no token."""
    asked = []
    monkeypatch.setenv("API_AUTH_TOKEN", FOR_OLENA)
    monkeypatch.setattr(routes, "_database_answered", float("-inf"))
    monkeypatch.setattr(routes, "database_state", lambda db: asked.append(1) or "ready")
    assert [client.get("/ready").status_code for _ in range(5)] == [200] * 5 and len(asked) == 1
    client.get("/ready", headers={"Authorization": f"Bearer {FOR_OLENA}"})
    assert len(asked) == 2, "the owner gets a fresh answer"

    # Bad news are never repeated from memory: the next question may already get a better answer.
    monkeypatch.setattr(routes, "_database_answered", float("-inf"))
    monkeypatch.setattr(routes, "database_state", lambda db: asked.append(1) or "not_ready")
    assert [client.get("/ready").status_code for _ in range(2)] == [503] * 2 and len(asked) == 4


def test_a_value_that_the_database_refuses_is_the_fault_of_the_request(client, monkeypatch):
    def refuse(*_, **__):
        raise DataError("SELECT 1", {}, Exception("PostgreSQL text fields cannot contain NUL (0x00) bytes"))

    monkeypatch.setattr(routes, "find_scans", refuse)
    answer = client.get("/api/v1/history", params={"q": "\x00"})
    assert (answer.status_code, answer.json()["code"]) == (422, "invalid_value")


def test_a_zero_character_does_not_reach_the_history(client):
    result = client.post("/api/v1/scanner/email", json={"sender": "x@evil\x00.top", "body": "text"}).json()
    assert result["target"] == "evil.top"


def test_the_server_starts_without_the_database_and_opens_it_later(monkeypatch, caplog):
    attempts = []

    def open_database():
        attempts.append(1)
        if len(attempts) < 3:
            raise OperationalError("SELECT 1", {}, Exception("connection refused"))

    monkeypatch.setattr(main, "_open_database", open_database)
    monkeypatch.setattr(main, "_DATABASE_PAUSE_SECONDS", 0.05)
    monkeypatch.setattr(main, "_PATIENCE_SECONDS", 0.01)
    with TestClient(app) as client:
        assert client.get("/health").status_code == 200
        until = time.monotonic() + 10
        while len(attempts) < 3 and time.monotonic() < until:
            client.get("/health")
    assert len(attempts) == 3 and "connection refused" in caplog.text


@pytest.mark.parametrize("sleeps", [True, False])
def test_a_server_that_sleeps_updates_the_lists_before_its_first_answer(monkeypatch, sleeps):
    """Between requests it gets no time for a download; one that always runs must not wait for it."""
    updated, answered = threading.Event(), threading.Event()

    def refresh():
        answered.wait(0.5 if sleeps else 10)
        updated.set()

    monkeypatch.setenv("MAIL_BACKGROUND_CHECK", "0" if sleeps else "1")
    monkeypatch.setattr(main.threat_lists, "refresh", refresh)
    with TestClient(app) as client:
        assert updated.is_set() == sleeps
        assert client.get("/health").status_code == 200
        answered.set()


def test_a_browser_gets_the_page_while_the_model_is_still_read(monkeypatch):
    released, finished = threading.Event(), []
    monkeypatch.setattr(main, "load_configured_classifier", lambda: finished.append(released.wait(5)))
    with TestClient(app) as client:
        assert client.get("/health").status_code == 200 and not finished
        released.set()


def test_a_broken_migration_stops_the_start(monkeypatch):
    def open_database():
        raise RuntimeError("no such column")

    monkeypatch.setattr(main, "_open_database", open_database)
    with pytest.raises(RuntimeError, match="no such column"), TestClient(app):
        pass


def test_nothing_uses_a_new_database_before_its_tables_exist(client, monkeypatch):
    """It answers at once, but the tables need some seconds."""
    meanwhile = {}

    def create_tables(*_):
        meanwhile["/ready"] = client.get("/ready").status_code
        meanwhile["check"] = client.post("/api/v1/scanner/url", json={"url": "https://paypal-login7.top/"}).status_code
        answer = client.get("/api/v1/history")
        meanwhile["/history"] = answer.status_code, answer.json()["code"]

    monkeypatch.setattr("alembic.command.upgrade", create_tables)
    database.init_database()
    assert meanwhile == {"/ready": 503, "check": 200, "/history": (503, "database_unavailable")}
    assert client.get("/ready").status_code == client.get("/api/v1/history").status_code == 200


def test_a_database_without_its_tables_is_never_called_ready(client, monkeypatch, caplog):
    """The migration fails after the server has started without the database."""
    attempts = []

    def open_database():
        attempts.append(1)
        if len(attempts) < 2:
            raise OperationalError("SELECT 1", {}, Exception("connection refused"))
        database.init_database()

    def create_tables(*_):
        raise RuntimeError("no such column")

    monkeypatch.setattr("alembic.command.upgrade", create_tables)
    monkeypatch.setattr(database, "preparing", False)
    monkeypatch.setattr(main, "_open_database", open_database)
    monkeypatch.setattr(main, "_DATABASE_PAUSE_SECONDS", 0.05)
    monkeypatch.setattr(main, "_PATIENCE_SECONDS", 0.01)
    with TestClient(app):
        until = time.monotonic() + 10
        while "no such column" not in caplog.text and time.monotonic() < until:
            time.sleep(0.05)
        assert "no such column" in caplog.text, "the log names the reason while the server works"
        assert client.get("/ready").status_code == 503 and client.get("/health").status_code == 200


def test_errors_of_the_database_do_not_quote_private_values():
    with SessionLocal() as db, pytest.raises(DatabaseError) as failure:
        db.execute(text("SELECT :word FROM missing"), {"word": "private.example"})
    assert "private.example" not in str(failure.value)


# --- A server that sleeps between requests ----------------------------------------

def test_a_sleeping_server_is_asked_less_often(client, google, monkeypatch):  # noqa: F811
    monkeypatch.setenv("MAIL_BACKGROUND_CHECK", "0")
    sign_in(client, OLENA, "olena")
    state = mail(client, OLENA)
    assert state["intervals"] == [30, 60, 180] and state["interval_minutes"] == 60
    monkeypatch.setenv("MAIL_BACKGROUND_CHECK", "1")
    sign_in(client, TARAS, "taras")
    state = mail(client, TARAS)
    assert state["intervals"] == [15, 30, 60, 180] and state["interval_minutes"] == 15


def test_a_sleeping_server_ends_unconfirmed_permissions_at_the_next_start(client, google, monkeypatch):  # noqa: F811
    monkeypatch.setenv("MAIL_BACKGROUND_CHECK", "0")
    monkeypatch.setenv("GOOGLE_REDIRECT_URI", "https://guardian.example/api/v1/mail/callback")
    sign_in(client, OLENA, "olena")
    with SessionLocal() as db:
        db.scalar(select(MailSignIn)).created_at = utcnow() - timedelta(minutes=11)
        db.commit()
    with TestClient(app):
        pass
    with SessionLocal() as db:
        assert db.scalar(select(MailSignIn)) is None
    assert google.revoked == ["refresh-olena"]


# --- Leaving the server -----------------------------------------------------------

def test_a_person_can_delete_everything_and_only_their_own(client, google):  # noqa: F811
    for me, name in ((OLENA, "olena"), (TARAS, "taras")):
        sign_in(client, me, name)
        client.post("/api/v1/scanner/url", headers=me, json={"url": "https://garden.com/"})
        client.post("/api/v1/learning/progress", headers=me, json={"completed_lessons": ["phishing"]})
    client.post("/api/v1/mail/connect", headers=OLENA)

    assert client.delete("/api/v1/me", headers=OLENA).json() == {"revoked": True}
    assert google.revoked == ["refresh-olena"]
    with SessionLocal() as db:
        for table, column in ((ScanHistory, "owner"), (LearningProgressRow, "id"), (MailAccount, "mailbox"),
                              (MailSignIn, "mailbox")):
            owners = {getattr(row, column) for row in db.scalars(select(table))}
            assert mailbox_id(OLENA["X-Mailbox-Key"]) not in owners, table
    assert mail(client, TARAS)["connected"] and client.get("/api/v1/history", headers=TARAS).json()["total"] == 1

    # Nothing was connected any more, and nobody else may ask for it.
    assert client.delete("/api/v1/me", headers=OLENA).json() == {"revoked": None}
    client.delete("/api/v1/me", headers=TARAS)


# --- Files for Google Cloud -------------------------------------------------------

in_project = pytest.mark.skipif(not (PROJECT / "cloudrun.yaml").exists(), reason="Only in the whole project")


@pytest.fixture
def service():
    return yaml.safe_load((PROJECT / "cloudrun.yaml").read_text(encoding="utf-8"))


@in_project
def test_every_secret_comes_from_the_secret_manager_in_a_fixed_version(service):
    container, = service["spec"]["template"]["spec"]["containers"]
    settings = {item["name"]: item for item in container["env"]}
    secrets = {name for name, item in settings.items() if "valueFrom" in item}
    assert secrets == {"API_AUTH_TOKEN", "DATABASE_URL", "GEMINI_API_KEY", "GOOGLE_SAFE_BROWSING_API_KEY",
                       "GOOGLE_CLIENT_SECRET", "MAIL_TOKEN_KEY"}
    for name in secrets:
        reference = settings[name]["valueFrom"]["secretKeyRef"]
        # "latest" would give a restarted server another key than the one that was checked.
        assert reference == {"name": name.lower().replace("_", "-"), "key": "VERSION"}


@in_project
def test_the_cloud_server_is_protected_and_cannot_grow(service):
    container, = service["spec"]["template"]["spec"]["containers"]
    settings = {item["name"]: item.get("value") for item in container["env"]}
    assert settings["API_PRODUCTION"] == "true" and settings["MAIL_BACKGROUND_CHECK"] == "0"
    assert "*" not in settings["FORWARDED_ALLOW_IPS"] + settings["CORS_ORIGINS"]
    # A check of the mailbox may start its last question to Gemini so late, and two models get their time.
    assert service["spec"]["template"]["spec"]["timeoutSeconds"] >= (
        gmail.AI_REPORTS_SECONDS + gemini.MAIN_MODEL_PATIENCE + ai_timeout().read)
    limits = service["spec"]["template"]["metadata"]["annotations"]
    assert (limits["autoscaling.knative.dev/minScale"], limits["autoscaling.knative.dev/maxScale"]) == ("0", "1")
    assert limits["run.googleapis.com/cpu-throttling"] == "true"
    assert service["spec"]["template"]["spec"]["serviceAccountName"].startswith("ai-guardian-server@")


@in_project
def test_nothing_private_is_sent_to_the_cloud():
    for name in (".gcloudignore", ".dockerignore"):
        rules = (PROJECT / name).read_text(encoding="utf-8").splitlines()
        assert next(rule for rule in rules if not rule.startswith("#")).strip("*") == "", "first everything is left out"
        assert any(rule.endswith(".env*") for rule in rules) and any(rule.endswith("*.db*") for rule in rules)


# Stands in for gcloud: one secret with its versions and one server.
GCLOUD = """
import base64, json, sys
from pathlib import Path
file = Path(__file__).with_name("state.json")
state = json.loads(file.read_text())
versions, command = state["versions"], " ".join(sys.argv[1:])
number = next((word for word in sys.argv if word.isdigit()), "")
if "services list" in command:
    token = {"name": "API_AUTH_TOKEN", "valueFrom": {"secretKeyRef": {"key": state["server"]}}}
    print(json.dumps([{"metadata": {"name": "ai-guardian"},
                       "spec": {"template": {"spec": {"containers": [{"env": [token]}]}}},
                       "status": {"latestCreatedRevisionName": state["created"], "latestReadyRevisionName": "one",
                                  "traffic": state["traffic"]}}]))
elif "services update" in command:
    if state["broken"]:
        sys.exit("The connection was lost")
    state["server"] = command.split("api-auth-token:")[1].split()[0]
elif "versions list" in command:
    print(*(f"versions/{n} ENABLED" for n in sorted(versions, key=int, reverse=True)), sep="\\n")
elif "versions access" in command:
    print(base64.urlsafe_b64encode(versions[number].encode()).decode())
elif "versions add" in command:
    versions[str(max(map(int, versions)) + 1)] = sys.stdin.read()
elif "versions destroy" in command:
    del versions[number]
else:
    print("1")
file.write_text(json.dumps(state))
"""
# The script itself, without the network and with the clipboard left alone.
PEOPLE = f"""param([string]$Invite, [string]$Remove)
class Refused : System.Exception {{ $Response = @{{ StatusCode = 401 }} }}
function Invoke-RestMethod([string]$Uri) {{
    if ($Uri -like "*/session") {{ throw [Refused]::new() }}
    @{{ status = "ok"; version = "{VERSION}"; components = @{{ database = "ready" }} }}
}}
function Set-Clipboard([string]$Value) {{ $Value }}
& "{PROJECT / 'scripts' / 'cloud_people.ps1'}" @PSBoundParameters
"""


@in_project
@pytest.mark.skipif(os.name != "nt", reason="The scripts are for Windows PowerShell")
def test_an_interrupted_change_of_people_can_be_repeated(tmp_path):
    """The connection breaks after the new list is stored and before the server gets it."""
    owner = "owner:" + "w" * 43
    file = tmp_path / "state.json"
    file.write_text(json.dumps({"versions": {"1": f"{owner},olena:{FOR_OLENA}"}, "server": "1",
                                "created": "one", "traffic": [{"latestRevision": True}]}))
    (tmp_path / "gcloud.py").write_text(GCLOUD, encoding="utf-8")
    (tmp_path / "gcloud.cmd").write_text('@"%TEST_PYTHON%" "%~dp0gcloud.py" %*')
    (tmp_path / "people.ps1").write_text(PEOPLE, encoding="utf-8-sig")
    environment = os.environ | {"PATH": f"{tmp_path};{os.environ['PATH']}", "TEST_PYTHON": sys.executable}

    def people(*change, **now):
        file.write_text(json.dumps(json.loads(file.read_text()) | now))
        run = subprocess.run(["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                              str(tmp_path / "people.ps1"), *change], env=environment, capture_output=True, timeout=60)
        state = json.loads(file.read_text())
        return run.returncode == 0, state["versions"][state["server"]], run.stdout.decode("ascii", "replace")

    assert people("-Remove", "olena", broken=True)[:2] == (False, f"{owner},olena:{FOR_OLENA}")
    assert people("-Remove", "olena", broken=False)[:2] == (True, owner)

    assert people("-Invite", "taras", broken=True)[:2] == (False, owner)
    worked, allowed, answer = people("-Invite", "taras", broken=False)
    assert worked and allowed == f"{owner},taras:{re.search('/#(.{43})', answer)[1]}", "the invitation is a valid one"

    # A version that did not start or was taken back would not get the new list either.
    for created, traffic in (("two", [{"latestRevision": True}]), ("one", [{"latestRevision": False}]), ("one", None)):
        assert people("-Remove", "taras", created=created, traffic=traffic)[:2] == (False, allowed)
        assert len(json.loads(file.read_text())["versions"]) == 1, "and nothing is changed"

    # All tokens were renewed, and the server does not know it yet: the old ones must not come back.
    renewed = "owner:" + "n" * 43
    number, = json.loads(file.read_text())["versions"]
    worked, allowed, _ = people("-Invite", "olena", traffic=[{"latestRevision": True}],
                                versions={number: allowed, "9": renewed})
    assert worked and allowed.startswith(f"{renewed},olena:") and "taras" not in allowed
    assert list(json.loads(file.read_text())["versions"]) == ["10"], "only the version in use is kept"


@in_project
def test_scripts_contain_no_secret():
    for script in (PROJECT / "scripts").glob("*.ps1"):
        text = script.read_text(encoding="utf-8")
        assert not re.search(r"AIza\w|GOCSPX-\w|://[\w.-]+:[\w%.-]+@", text), script.name
