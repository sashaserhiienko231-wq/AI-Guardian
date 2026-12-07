import os
import sqlite3
from pathlib import Path

import pytest

from launcher import (
    _configure_environment,
    copy_legacy_database,
    load_or_create_signing_key,
)


def test_legacy_database_backup_preserves_source_and_data(tmp_path):
    source = tmp_path / "legacy.db"
    target = tmp_path / "user-data" / "ai_guardian.db"
    with sqlite3.connect(source) as db:
        db.execute("CREATE TABLE preserved (value TEXT NOT NULL)")
        db.execute("INSERT INTO preserved VALUES ('history remains')")

    assert copy_legacy_database(source, target) is True
    with sqlite3.connect(source) as db:
        assert db.execute("SELECT value FROM preserved").fetchone() == (
            "history remains",
        )
    with sqlite3.connect(target) as db:
        assert db.execute("SELECT value FROM preserved").fetchone() == (
            "history remains",
        )


def test_existing_user_database_is_never_overwritten(tmp_path):
    source = tmp_path / "legacy.db"
    target = tmp_path / "user-data" / "ai_guardian.db"
    target.parent.mkdir()
    with sqlite3.connect(source) as db:
        db.execute("CREATE TABLE preserved (value TEXT NOT NULL)")
        db.execute("INSERT INTO preserved VALUES ('legacy')")
    with sqlite3.connect(target) as db:
        db.execute("CREATE TABLE preserved (value TEXT NOT NULL)")
        db.execute("INSERT INTO preserved VALUES ('current')")

    assert copy_legacy_database(source, target) is False
    with sqlite3.connect(target) as db:
        assert db.execute("SELECT value FROM preserved").fetchone() == ("current",)


@pytest.mark.skipif(os.name != "nt", reason="DPAPI is available only on Windows")
def test_signing_key_is_generated_once_and_stored_encrypted(tmp_path):
    path = tmp_path / "auth-signing-key.dpapi"

    first_key = load_or_create_signing_key(path)
    encrypted_file = path.read_bytes()
    second_key = load_or_create_signing_key(path)

    assert len(first_key) >= 32
    assert second_key == first_key
    assert path.read_bytes() == encrypted_file
    assert first_key.encode("utf-8") not in encrypted_file


@pytest.mark.skipif(os.name != "nt", reason="DPAPI is available only on Windows")
def test_legacy_signing_key_is_migrated_without_rotation(tmp_path):
    path = tmp_path / "auth-signing-key.dpapi"
    legacy_key = "legacy-signing-key-that-is-at-least-32-characters"

    assert load_or_create_signing_key(path, legacy_key) == legacy_key
    assert load_or_create_signing_key(path) == legacy_key


@pytest.mark.skipif(os.name != "nt", reason="DPAPI is available only on Windows")
def test_legacy_environment_signing_key_is_protected_on_first_launch(
    tmp_path, monkeypatch
):
    legacy_key = "existing-auth-signing-key-that-is-at-least-32-chars"
    legacy_env = tmp_path / "legacy.env"
    legacy_env.write_text(f"AUTH_SIGNING_KEY={legacy_key}\n", encoding="utf-8")
    data_directory = tmp_path / "user-data"
    monkeypatch.delenv("AUTH_SIGNING_KEY", raising=False)
    monkeypatch.setenv("AI_GUARDIAN_LEGACY_ENV_FILE", str(legacy_env))
    monkeypatch.delenv("AI_GUARDIAN_LEGACY_DATABASE", raising=False)
    monkeypatch.setenv("DATABASE_URL", "sqlite:///before-launcher-test.db")

    database_path = _configure_environment(data_directory)

    assert os.environ["AUTH_SIGNING_KEY"] == legacy_key
    assert database_path == data_directory / "data" / "ai_guardian.db"
    assert load_or_create_signing_key(
        data_directory / "auth-signing-key.dpapi"
    ) == legacy_key


@pytest.mark.skipif(os.name != "nt", reason="DPAPI is available only on Windows")
def test_legacy_google_api_key_is_migrated_to_dpapi_without_editing_env(
    tmp_path, monkeypatch
):
    api_key = "test-only-google-api-key"
    legacy_env = tmp_path / "legacy.env"
    legacy_env.write_text(
        f"GOOGLE_API_KEY={api_key}\nGEMINI_MODEL=gemini-test\n",
        encoding="utf-8",
    )
    original_env = legacy_env.read_bytes()
    data_directory = tmp_path / "user-data"
    monkeypatch.setenv(
        "AUTH_SIGNING_KEY",
        "test-only-signing-key-that-is-at-least-32-characters",
    )
    monkeypatch.setenv("AI_GUARDIAN_LEGACY_ENV_FILE", str(legacy_env))
    monkeypatch.delenv("GEMINI_API_KEY", raising=False)
    monkeypatch.delenv("GOOGLE_API_KEY", raising=False)
    monkeypatch.delenv("AI_PROVIDER", raising=False)
    monkeypatch.delenv("GEMINI_MODEL", raising=False)

    _configure_environment(data_directory)

    protected_credentials = data_directory / "provider-credentials.dpapi"
    protected_contents = protected_credentials.read_bytes()
    assert os.environ["GEMINI_API_KEY"] == api_key
    assert "GOOGLE_API_KEY" not in os.environ
    assert os.environ["AI_PROVIDER"] == "gemini"
    assert os.environ["GEMINI_MODEL"] == "gemini-test"
    assert api_key.encode("utf-8") not in protected_contents
    assert legacy_env.read_bytes() == original_env

    legacy_env.write_text(
        "GEMINI_API_KEY=test-only-different-key\nAI_PROVIDER=local\n",
        encoding="utf-8",
    )
    monkeypatch.delenv("GEMINI_API_KEY", raising=False)
    monkeypatch.delenv("AI_PROVIDER", raising=False)
    monkeypatch.delenv("GEMINI_MODEL", raising=False)

    _configure_environment(data_directory)

    assert os.environ["GEMINI_API_KEY"] == api_key
    assert os.environ["AI_PROVIDER"] == "gemini"
    assert protected_credentials.read_bytes() == protected_contents
    assert legacy_env.read_text(encoding="utf-8") == (
        "GEMINI_API_KEY=test-only-different-key\nAI_PROVIDER=local\n"
    )


@pytest.mark.skipif(os.name != "nt", reason="DPAPI is available only on Windows")
def test_invalid_protected_key_is_not_replaced(tmp_path):
    path = tmp_path / "auth-signing-key.dpapi"
    path.write_bytes(b"not a DPAPI blob")
    original = path.read_bytes()

    with pytest.raises(OSError):
        load_or_create_signing_key(path)

    assert path.read_bytes() == original
