import shutil
import tempfile
from pathlib import Path
import os

import pytest


BACKEND_ROOT = Path(__file__).resolve().parents[1]
TEST_DATA_DIRECTORY = Path(
    tempfile.mkdtemp(prefix="ai-guardian-backend-tests-")
)
TEST_DATABASE_PATH = TEST_DATA_DIRECTORY / "tests.db"
TEST_DATABASE_URL = (
    "sqlite:///" + TEST_DATABASE_PATH.resolve().as_posix()
)
os.environ["DATABASE_URL"] = TEST_DATABASE_URL
os.environ["APP_ENV"] = "production"

from migration_runner import run_migrations


run_migrations(TEST_DATABASE_URL)


@pytest.fixture(autouse=True)
def isolate_auth_configuration(monkeypatch):
    monkeypatch.setenv("AUTH_REQUIRED", "false")
    monkeypatch.setenv("APP_ENV", "development")
    monkeypatch.setenv("API_PRODUCTION", "false")
    monkeypatch.delenv("API_AUTH_TOKEN", raising=False)


def pytest_sessionfinish(session, exitstatus):
    from app.core.database import engine

    engine.dispose()
    shutil.rmtree(TEST_DATA_DIRECTORY)
