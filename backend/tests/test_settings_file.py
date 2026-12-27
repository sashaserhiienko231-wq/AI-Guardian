"""The ``.env`` file: which one is read, when, and what it can change in a running server."""
import os
import threading

import pytest
from cryptography.fernet import Fernet
from fastapi.testclient import TestClient

from app import main
from app.api.v1 import routes
from app.core import config
from app.services import gemini, gmail, safe_browsing
from test_safe_browsing import KEY, SafeBrowsing

NAME = "GOOGLE_SAFE_BROWSING_API_KEY"
GMAIL = f"GOOGLE_CLIENT_ID=i\nGOOGLE_CLIENT_SECRET=s\nMAIL_TOKEN_KEY={Fernet.generate_key().decode()}\n"


@pytest.fixture
def files(monkeypatch, tmp_path):
    """The two places of the settings file, both still without one."""
    before = dict(os.environ)
    places = (tmp_path / "backend" / ".env", tmp_path / ".env")
    places[0].parent.mkdir()
    monkeypatch.setattr(config, "ENV_FILES", places)
    monkeypatch.setattr(config, "_from_files", {})
    monkeypatch.setattr(config, "_files_seen", [])
    monkeypatch.delenv("AI_GUARDIAN_SKIP_DOTENV")
    yield places
    os.environ.clear()
    os.environ.update(before)


@pytest.fixture
def google(monkeypatch):
    fake = SafeBrowsing()
    monkeypatch.setattr(safe_browsing.httpx, "get", fake)
    return fake


def check(client) -> dict:
    return client.post("/api/v1/protection/safe_browsing/check").json()


def test_the_file_is_found_from_every_folder(files, monkeypatch, tmp_path):
    root = config.BACKEND_ROOT
    assert (root / "app" / "main.py").is_file() and root.is_absolute()
    elsewhere = tmp_path / "elsewhere"
    elsewhere.mkdir()
    (elsewhere / ".env").write_text(f"{NAME}=of-a-stranger", encoding="utf-8")
    monkeypatch.chdir(elsewhere)
    assert config.load_environment() == set() and NAME not in os.environ
    files[1].write_text(f"{NAME}={KEY}", encoding="utf-8")
    assert config.load_environment() == {NAME} and os.environ[NAME] == KEY


def test_the_template_is_never_used_as_the_settings():
    assert {file.name for file in config.ENV_FILES} == {".env"}


def test_a_new_key_works_without_a_restart(client, files, google):
    files[1].write_text(f"# --- Links\n{NAME}=\n", encoding="utf-8")
    before = check(client)
    assert (before["state"], before["key_loaded"], google.asked) == ("not_configured", False, [])
    assert client.get("/ready").json()["components"]["safe_browsing"] == "not_configured"

    files[1].write_text(f"# --- Links\n{NAME}={KEY}\n", encoding="utf-8")
    after = check(client)
    assert (after["state"], after["key_loaded"], len(google.asked)) == ("connected", True, 1)
    assert client.get("/ready").json()["components"]["safe_browsing"] == "configured"
    assert client.post("/api/v1/scanner/url", json={"url": "https://site.com/"}).json()["checks"]["safe_browsing"] == "clean"


def test_the_panel_notices_a_new_key_by_itself(client, files, google):
    files[1].write_text(f"{NAME}=", encoding="utf-8")
    assert client.get("/api/v1/protection").json()["components"]["safe_browsing"]["state"] == "not_configured"
    files[1].write_text(f"{NAME}={KEY}", encoding="utf-8")
    assert client.get("/api/v1/protection").json()["components"]["safe_browsing"]["state"] == "connected"


@pytest.mark.parametrize(("path", "answer"), [("/assistant/diagnostics", "key"), ("/mail/status", "configured")])
def test_every_part_of_the_server_sees_new_keys_at_once(client, files, monkeypatch, path, answer):
    monkeypatch.setattr(routes, "diagnose_gemini", lambda language: {"key": gemini.is_configured()})

    def ask() -> bool:
        return client.request("POST" if "diagnostics" in path else "GET", f"/api/v1{path}").json()[answer]

    assert ask() is False
    files[1].write_text(f"GEMINI_API_KEY=key\n{GMAIL}", encoding="utf-8")
    assert ask() is True


def test_a_new_access_token_is_required_at_once(client, files):
    assert client.get("/api/v1/session").status_code == 200
    files[1].write_text("API_AUTH_TOKEN=token", encoding="utf-8")
    assert client.get("/api/v1/session").status_code == 401
    assert client.get("/api/v1/session", headers={"Authorization": "Bearer token"}).status_code == 200


def test_mail_is_checked_regularly_when_its_settings_come_later(files, monkeypatch):
    checked = threading.Event()
    monkeypatch.setattr(main, "_MAIL_PAUSE_SECONDS", 0.02)
    monkeypatch.setattr(gmail, "run_due", lambda db: checked.set())
    with TestClient(main.app):  # No request is needed.
        assert not checked.wait(0.2), "nothing to check yet"
        files[1].write_text(GMAIL, encoding="utf-8")
        assert checked.wait(5)
        files[1].write_text(GMAIL + "MAIL_BACKGROUND_CHECK=0", encoding="utf-8")
        checked.clear()
        checked.wait(0.1)  # A check may just have been on its way.
        checked.clear()
        assert not checked.wait(0.2), "switched off again"


def test_a_removed_key_stops_the_source(client, files, google):
    files[1].write_text(f"{NAME}={KEY}\nOTHER=1", encoding="utf-8")
    assert check(client)["state"] == "connected"
    files[1].write_text("OTHER=1", encoding="utf-8")
    assert check(client)["state"] == "not_configured"


def test_a_real_environment_variable_wins(files, monkeypatch):
    monkeypatch.setenv(NAME, "from-the-system")
    files[1].write_text(f"{NAME}=from-the-file\nGEMINI_MODEL=m", encoding="utf-8")
    assert config.load_environment() == {"GEMINI_MODEL"}
    files[1].write_text(f"{NAME}=changed\nGEMINI_MODEL=m", encoding="utf-8")
    assert config.load_environment() == set() and os.environ[NAME] == "from-the-system"


def test_of_two_files_the_one_of_the_server_wins(files):
    files[0].write_text(f"{NAME}=first", encoding="utf-8")
    files[1].write_text(f"{NAME}=second\nGEMINI_MODEL=m", encoding="utf-8")
    config.load_environment()
    assert (os.environ[NAME], os.environ["GEMINI_MODEL"]) == ("first", "m")


def test_a_file_that_is_just_being_written_changes_nothing(files):
    files[1].write_text(f"{NAME}={KEY}\nAPI_AUTH_TOKEN=token", encoding="utf-8")
    config.load_environment()
    files[1].write_text("", encoding="utf-8")
    assert config.load_environment() == set() and os.environ["API_AUTH_TOKEN"] == "token"
    files[1].write_text("API_AUTH_TOKEN=token", encoding="utf-8")
    assert config.load_environment() == {NAME}


def test_a_file_saved_by_notepad_is_read_completely(files):
    files[1].write_text(f'{NAME}="{KEY}"\r\n', encoding="utf-8-sig")
    config.load_environment()
    assert os.environ[NAME] == KEY


def test_an_unreadable_file_does_not_break_the_panel(client, files, google):
    files[1].write_text(f"{NAME}={KEY}", encoding="utf-8")
    assert check(client)["state"] == "connected"
    files[1].write_text(f"{NAME}={KEY}", encoding="utf-16")
    assert check(client)["state"] == "connected", "the earlier settings stay in use"


def test_the_names_of_the_changed_settings_are_logged_but_not_their_values(client, files, google, caplog):
    caplog.set_level("INFO")
    files[1].write_text(f"{NAME}={KEY}", encoding="utf-8")
    check(client)
    assert NAME in caplog.text and KEY not in caplog.text
