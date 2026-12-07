import json
import sqlite3
from pathlib import Path

from alembic import command
from alembic.config import Config
import pytest


BACKEND_ROOT = Path(__file__).resolve().parents[1]
REVISION_002 = "20261202_002"
REVISION_003 = "20261202_003"


def _upgrade(database_path: Path, revision: str) -> None:
    database_url = "sqlite:///" + database_path.resolve().as_posix()
    config = Config(str(BACKEND_ROOT / "alembic.ini"))
    config.set_main_option("script_location", str(BACKEND_ROOT / "alembic"))
    config.set_main_option("sqlalchemy.url", database_url.replace("%", "%%"))
    command.upgrade(config, revision)


def _revision(database_path: Path) -> str:
    with sqlite3.connect(database_path) as connection:
        return connection.execute(
            "SELECT version_num FROM alembic_version"
        ).fetchone()[0]


def _integrity(database_path: Path) -> str:
    with sqlite3.connect(database_path) as connection:
        return connection.execute("PRAGMA integrity_check").fetchone()[0]


def _create_learning_progress_table(database_path: Path) -> None:
    with sqlite3.connect(database_path) as connection:
        connection.execute(
            """
            CREATE TABLE user_learning_progress (
                user_id VARCHAR(36) NOT NULL,
                completed_lessons JSON NOT NULL,
                quiz_results JSON NOT NULL,
                updated_at DATETIME NOT NULL,
                PRIMARY KEY (user_id),
                FOREIGN KEY(user_id) REFERENCES users (id)
            )
            """
        )
        connection.execute(
            """
            INSERT INTO users (id, email, password_hash, created_at)
            VALUES (?, ?, ?, ?)
            """,
            (
                "migration-test-user",
                "migration-test@example.com",
                "not-a-real-password-hash",
                "2026-12-03T00:00:00",
            ),
        )
        connection.execute(
            """
            INSERT INTO user_learning_progress
                (user_id, completed_lessons, quiz_results, updated_at)
            VALUES (?, ?, ?, ?)
            """,
            (
                "migration-test-user",
                json.dumps(["lesson-1", "lesson-2"]),
                json.dumps([{"quiz_id": "quiz-1", "score": 90}]),
                "2026-12-03T00:00:00",
            ),
        )


def test_empty_database_runs_all_migrations_and_is_healthy(tmp_path):
    database_path = tmp_path / "empty.db"

    _upgrade(database_path, "head")

    assert _revision(database_path) == REVISION_003
    with sqlite3.connect(database_path) as connection:
        assert connection.execute(
            "PRAGMA table_info(user_learning_progress)"
        ).fetchall()
    assert _integrity(database_path) == "ok"


def test_revision_002_without_table_runs_standard_migration(tmp_path):
    database_path = tmp_path / "revision-002.db"
    _upgrade(database_path, REVISION_002)
    with sqlite3.connect(database_path) as connection:
        assert connection.execute(
            """
            SELECT 1 FROM sqlite_master
            WHERE type = 'table' AND name = 'user_learning_progress'
            """
        ).fetchone() is None

    _upgrade(database_path, "head")

    assert _revision(database_path) == REVISION_003
    assert _integrity(database_path) == "ok"


def test_matching_existing_table_is_reconciled_without_data_loss(tmp_path):
    database_path = tmp_path / "existing-matching-table.db"
    _upgrade(database_path, REVISION_002)
    _create_learning_progress_table(database_path)

    _upgrade(database_path, "head")

    assert _revision(database_path) == REVISION_003
    with sqlite3.connect(database_path) as connection:
        row = connection.execute(
            """
            SELECT completed_lessons, quiz_results
            FROM user_learning_progress WHERE user_id = ?
            """,
            ("migration-test-user",),
        ).fetchone()
        assert json.loads(row[0]) == ["lesson-1", "lesson-2"]
        assert json.loads(row[1]) == [{"quiz_id": "quiz-1", "score": 90}]
        assert connection.execute(
            "PRAGMA foreign_key_check(user_learning_progress)"
        ).fetchall() == []
    assert _integrity(database_path) == "ok"

    _upgrade(database_path, "head")
    assert _revision(database_path) == REVISION_003
    assert _integrity(database_path) == "ok"


def test_incompatible_existing_table_is_preserved_and_diagnosed(tmp_path):
    database_path = tmp_path / "existing-incompatible-table.db"
    _upgrade(database_path, REVISION_002)
    with sqlite3.connect(database_path) as connection:
        connection.execute(
            """
            CREATE TABLE user_learning_progress (
                user_id INTEGER PRIMARY KEY,
                completed_lessons TEXT,
                legacy_notes TEXT
            )
            """
        )
        connection.execute(
            """
            INSERT INTO user_learning_progress
                (user_id, completed_lessons, legacy_notes)
            VALUES (?, ?, ?)
            """,
            (7, '["keep-me"]', "preserve this row"),
        )

    with pytest.raises(RuntimeError) as error:
        _upgrade(database_path, "head")

    message = str(error.value)
    assert "missing columns: quiz_results, updated_at" in message
    assert "unexpected columns: legacy_notes" in message
    assert "foreign keys are" in message
    assert "Expected schema:" in message
    assert "Actual schema:" in message
    assert _revision(database_path) == REVISION_002
    with sqlite3.connect(database_path) as connection:
        assert connection.execute(
            """
            SELECT user_id, completed_lessons, legacy_notes
            FROM user_learning_progress
            """
        ).fetchone() == (7, '["keep-me"]', "preserve this row")
    assert _integrity(database_path) == "ok"
