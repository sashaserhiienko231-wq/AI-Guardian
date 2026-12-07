import ctypes
import hashlib
import json
import os
import socket
import sqlite3
import subprocess
import sys
import tempfile
import time
import urllib.request
import uuid
from ctypes import wintypes
from pathlib import Path


_REVISION_BEFORE = "20261202_002"
_REVISION_AFTER = "20261202_003"
_LESSONS = ["lesson-1", "lesson-2"]
_QUIZ_RESULTS = [{"quiz_id": "quiz-1", "score": 90}]


def _create_existing_schema(database_path: Path) -> None:
    database = sqlite3.connect(database_path)
    try:
        database.execute("PRAGMA foreign_keys = ON")
        database.executescript(
            """
            CREATE TABLE alembic_version (
                version_num VARCHAR(32) NOT NULL,
                CONSTRAINT alembic_version_pkc PRIMARY KEY (version_num)
            );
            INSERT INTO alembic_version VALUES ('20261202_002');
            CREATE TABLE users (
                id VARCHAR(36) NOT NULL PRIMARY KEY,
                email VARCHAR(320) NOT NULL UNIQUE,
                password_hash VARCHAR(512) NOT NULL,
                created_at DATETIME NOT NULL
            );
            CREATE TABLE sessions (
                id VARCHAR(36) NOT NULL PRIMARY KEY,
                user_id VARCHAR(36) NOT NULL REFERENCES users(id),
                refresh_token_hash VARCHAR(64) NOT NULL UNIQUE,
                expires_at DATETIME NOT NULL,
                revoked BOOLEAN NOT NULL DEFAULT 0,
                created_at DATETIME NOT NULL
            );
            CREATE TABLE scan_history (
                id VARCHAR(36) NOT NULL PRIMARY KEY,
                scan_type VARCHAR(32) NOT NULL,
                risk_score INTEGER NOT NULL,
                risk_category VARCHAR(32) NOT NULL,
                indicators JSON NOT NULL,
                summary TEXT NOT NULL,
                created_at DATETIME NOT NULL,
                owner_id VARCHAR(36) REFERENCES users(id)
            );
            CREATE TABLE user_learning_progress (
                user_id VARCHAR(36) NOT NULL,
                completed_lessons JSON NOT NULL,
                quiz_results JSON NOT NULL,
                updated_at DATETIME NOT NULL,
                PRIMARY KEY (user_id),
                FOREIGN KEY(user_id) REFERENCES users (id)
            );
            INSERT INTO users
                (id, email, password_hash, created_at)
            VALUES
                ('migration-smoke-user', 'migration-smoke@example.invalid',
                 'test-only-hash', '2026-12-03T00:00:00');
            INSERT INTO user_learning_progress
                (user_id, completed_lessons, quiz_results, updated_at)
            VALUES
                ('migration-smoke-user', '["lesson-1","lesson-2"]',
                 '[{"quiz_id":"quiz-1","score":90}]',
                 '2026-12-03T00:00:00');
            """
        )
    finally:
        database.close()


def _database_state(database_path: Path) -> tuple[str, dict[str, int], tuple]:
    database = sqlite3.connect(database_path)
    try:
        revision = database.execute(
            "SELECT version_num FROM alembic_version"
        ).fetchone()[0]
        tables = [
            row[0]
            for row in database.execute(
                "SELECT name FROM sqlite_master "
                "WHERE type='table' AND name NOT LIKE 'sqlite_%'"
            )
        ]
        counts = {
            table: database.execute(
                'SELECT COUNT(*) FROM "' + table.replace('"', '""') + '"'
            ).fetchone()[0]
            for table in tables
        }
        progress = database.execute(
            "SELECT completed_lessons, quiz_results "
            "FROM user_learning_progress WHERE user_id = ?",
            ("migration-smoke-user",),
        ).fetchone()
        integrity = database.execute("PRAGMA integrity_check").fetchone()[0]
        foreign_key_violations = database.execute(
            "PRAGMA foreign_key_check"
        ).fetchall()
    finally:
        database.close()
    if integrity != "ok" or foreign_key_violations:
        raise RuntimeError("Packaged Backend left the SQLite database inconsistent.")
    return revision, counts, progress


def _free_local_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
        listener.bind(("127.0.0.1", 0))
        return listener.getsockname()[1]


def _stop_event_api():
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel32.CreateEventW.argtypes = [
        wintypes.LPVOID,
        wintypes.BOOL,
        wintypes.BOOL,
        wintypes.LPCWSTR,
    ]
    kernel32.CreateEventW.restype = wintypes.HANDLE
    kernel32.SetEvent.argtypes = [wintypes.HANDLE]
    kernel32.SetEvent.restype = wintypes.BOOL
    kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
    kernel32.CloseHandle.restype = wintypes.BOOL
    return kernel32


def _run_backend(
    backend_executable: Path,
    data_directory: Path,
    run: int,
    legacy_env_path: Path,
) -> dict:
    kernel32 = _stop_event_api()
    event_name = "Local\\AI_Guardian_MigrationSmoke_{}_{}".format(
        os.getpid(), run
    )
    event_handle = kernel32.CreateEventW(None, True, False, event_name)
    if not event_handle:
        raise ctypes.WinError(ctypes.get_last_error())

    port = _free_local_port()
    environment = os.environ.copy()
    for name in (
        "AUTH_SIGNING_KEY",
        "DATABASE_URL",
        "APP_ENV",
        "AI_GUARDIAN_DATA_DIR",
        "AI_GUARDIAN_CONFIG_FILE",
        "AI_GUARDIAN_STOP_EVENT",
        "AI_GUARDIAN_LEGACY_ENV_FILE",
        "AI_GUARDIAN_LEGACY_DATABASE",
        "AI_GUARDIAN_PORT",
        "GEMINI_API_KEY",
        "GOOGLE_API_KEY",
        "GEMINI_MODEL",
        "OPENAI_API_KEY",
        "SAFE_BROWSING_API_KEY",
    ):
        environment.pop(name, None)
    environment.update(
        {
            "AI_GUARDIAN_DATA_DIR": str(data_directory),
            "AI_GUARDIAN_CONFIG_FILE": str(data_directory / "config.env"),
            "AI_GUARDIAN_LEGACY_ENV_FILE": str(legacy_env_path),
            "AI_GUARDIAN_STOP_EVENT": event_name,
            "AI_GUARDIAN_PORT": str(port),
            "AI_PROVIDER": "local",
        }
    )
    process = None
    try:
        process = subprocess.Popen(
            [str(backend_executable)],
            cwd=str(backend_executable.parent),
            env=environment,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
        deadline = time.monotonic() + 60
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise RuntimeError(
                    "Packaged Backend exited before its readiness endpoint "
                    "became available."
                )
            try:
                with urllib.request.urlopen(
                    f"http://127.0.0.1:{port}/api/v1/ready", timeout=1
                ) as response:
                    readiness = json.loads(response.read().decode("utf-8"))
                if (
                    response.status == 200
                    and readiness.get("components", {}).get("database")
                    == "ready"
                ):
                    break
            except (OSError, ValueError):
                time.sleep(0.2)
        else:
            raise RuntimeError("Packaged Backend readiness timed out.")
    finally:
        if process is not None and process.poll() is None:
            if not kernel32.SetEvent(event_handle):
                process.terminate()
                process.wait(timeout=10)
                raise ctypes.WinError(ctypes.get_last_error())
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired as error:
                process.terminate()
                process.wait(timeout=10)
                raise RuntimeError(
                    "Packaged Backend did not stop after the graceful shutdown signal."
                ) from error
        kernel32.CloseHandle(event_handle)
    if process is None or process.returncode != 0:
        raise RuntimeError("Packaged Backend exited with an error.")
    return readiness


def main() -> int:
    if os.name != "nt":
        raise RuntimeError("This packaged Backend smoke test requires Windows.")
    if len(sys.argv) != 2:
        raise RuntimeError("Usage: smoke_packaged_backend.py <backend-executable>")
    backend_executable = Path(sys.argv[1]).resolve()
    if not backend_executable.is_file():
        raise FileNotFoundError("Packaged Backend executable is missing.")

    with tempfile.TemporaryDirectory(prefix="ai-guardian-packaged-backend-") as root:
        data_directory = Path(root) / "AI Guardian"
        legacy_env_path = Path(root) / "legacy.env"
        test_api_key = "test-only-packaged-gemini-credential"
        legacy_env_path.write_text(
            f"AI_PROVIDER=local\nGEMINI_API_KEY={test_api_key}\n",
            encoding="utf-8",
        )
        database_path = data_directory / "data" / "ai_guardian.db"
        database_path.parent.mkdir(parents=True)
        _create_existing_schema(database_path)
        initial_state = _database_state(database_path)
        if initial_state[0] != _REVISION_BEFORE:
            raise RuntimeError("Migration smoke fixture has the wrong starting revision.")

        key_path = data_directory / "auth-signing-key.dpapi"
        provider_credentials_path = (
            data_directory / "provider-credentials.dpapi"
        )
        encrypted_provider_credentials = None
        prior_key_hash = None
        for run in (1, 2):
            if run == 2:
                legacy_env_path.write_text(
                    "AI_PROVIDER=local\n"
                    "GEMINI_API_KEY=test-only-different-packaged-key\n",
                    encoding="utf-8",
                )
            readiness = _run_backend(
                backend_executable, data_directory, run, legacy_env_path
            )
            components = readiness.get("components", {})
            if (
                components.get("ai_provider") != "gemini"
                or components.get("ai_provider_state") != "configured"
                or test_api_key in json.dumps(readiness)
            ):
                raise RuntimeError(
                    "Packaged Backend did not load Gemini configuration safely."
                )
            current_provider_credentials = provider_credentials_path.read_bytes()
            if test_api_key.encode("utf-8") in current_provider_credentials:
                raise RuntimeError(
                    "Packaged Backend stored Gemini credentials without DPAPI protection."
                )
            if encrypted_provider_credentials is None:
                encrypted_provider_credentials = current_provider_credentials
            elif current_provider_credentials != encrypted_provider_credentials:
                raise RuntimeError(
                    "Packaged Backend replaced persisted Gemini credentials."
                )
            log_path = data_directory / "logs" / "backend.log"
            if test_api_key in log_path.read_text(encoding="utf-8"):
                raise RuntimeError("Packaged Backend wrote a Gemini key to its logs.")

            state = _database_state(database_path)
            if state[0] != _REVISION_AFTER:
                raise RuntimeError("Packaged Backend did not reach revision 003.")
            if state[1] != initial_state[1] or state[2] != initial_state[2]:
                raise RuntimeError("Packaged Backend changed existing user data.")
            key_hash = hashlib.sha256(key_path.read_bytes()).hexdigest()
            if prior_key_hash is not None and key_hash != prior_key_hash:
                raise RuntimeError("Packaged Backend changed the persisted signing key.")
            prior_key_hash = key_hash
        print(
            "Packaged Backend migration/data preservation, DPAPI Gemini "
            "credential migration/restart, integrity, and graceful-shutdown "
            "smoke test passed."
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
