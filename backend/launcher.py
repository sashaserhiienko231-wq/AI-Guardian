from __future__ import annotations

import ctypes
import json
import logging
import os
import secrets
import sqlite3
import sys
import threading
from ctypes import wintypes
from logging.handlers import RotatingFileHandler
from pathlib import Path

from dotenv import dotenv_values
import uvicorn

from migration_runner import run_migrations
from app.services.launcher_auth import set_launcher_secret


_CONFIG_KEYS = {
    "AI_PROVIDER",
    "AI_TIMEOUT_SECONDS",
    "API_RATE_LIMIT_PER_MINUTE",
    "AI_RATE_LIMIT_PER_MINUTE",
    "GEMINI_MODEL",
    "OPENAI_API_KEY",
    "OPENAI_MODEL",
    "OLLAMA_BASE_URL",
    "OLLAMA_MODEL",
    "SAFE_BROWSING_API_KEY",
}
_CRYPTPROTECT_UI_FORBIDDEN = 0x1
_SYNCHRONIZE = 0x00100000
_WAIT_OBJECT_0 = 0
_WAIT_TIMEOUT = 258
_WAIT_FAILED = 0xFFFFFFFF
_LAUNCHER_TOKEN_ARGUMENT = "--launcher-token-handle="
_PROVIDER_CREDENTIALS_FILE = "provider-credentials.dpapi"


class _DataBlob(ctypes.Structure):
    _fields_ = [
        ("cbData", wintypes.DWORD),
        ("pbData", ctypes.POINTER(ctypes.c_byte)),
    ]


def _data_blob(value: bytes) -> tuple[_DataBlob, object]:
    buffer = (ctypes.c_byte * len(value)).from_buffer_copy(value)
    return _DataBlob(len(value), ctypes.cast(buffer, ctypes.POINTER(ctypes.c_byte))), buffer


def _protect_with_dpapi(
    value: bytes,
    description: str = "AI Guardian authentication signing key",
) -> bytes:
    if os.name != "nt":
        raise OSError("Windows DPAPI is required to protect the signing key")
    crypt32 = ctypes.WinDLL("crypt32", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    source, source_buffer = _data_blob(value)
    protected = _DataBlob()
    crypt32.CryptProtectData.argtypes = [
        ctypes.POINTER(_DataBlob),
        wintypes.LPCWSTR,
        ctypes.POINTER(_DataBlob),
        wintypes.LPVOID,
        wintypes.LPVOID,
        wintypes.DWORD,
        ctypes.POINTER(_DataBlob),
    ]
    crypt32.CryptProtectData.restype = wintypes.BOOL
    kernel32.LocalFree.argtypes = [wintypes.HLOCAL]
    kernel32.LocalFree.restype = wintypes.HLOCAL
    if not crypt32.CryptProtectData(
        ctypes.byref(source),
        description,
        None,
        None,
        None,
        _CRYPTPROTECT_UI_FORBIDDEN,
        ctypes.byref(protected),
    ):
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        return ctypes.string_at(protected.pbData, protected.cbData)
    finally:
        kernel32.LocalFree(protected.pbData)
        del source_buffer


def _unprotect_with_dpapi(value: bytes) -> bytes:
    if os.name != "nt":
        raise OSError("Windows DPAPI is required to read the signing key")
    crypt32 = ctypes.WinDLL("crypt32", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    source, source_buffer = _data_blob(value)
    plaintext = _DataBlob()
    description = wintypes.LPWSTR()
    crypt32.CryptUnprotectData.argtypes = [
        ctypes.POINTER(_DataBlob),
        ctypes.POINTER(wintypes.LPWSTR),
        ctypes.POINTER(_DataBlob),
        wintypes.LPVOID,
        wintypes.LPVOID,
        wintypes.DWORD,
        ctypes.POINTER(_DataBlob),
    ]
    crypt32.CryptUnprotectData.restype = wintypes.BOOL
    kernel32.LocalFree.argtypes = [wintypes.HLOCAL]
    kernel32.LocalFree.restype = wintypes.HLOCAL
    if not crypt32.CryptUnprotectData(
        ctypes.byref(source),
        ctypes.byref(description),
        None,
        None,
        None,
        _CRYPTPROTECT_UI_FORBIDDEN,
        ctypes.byref(plaintext),
    ):
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        return ctypes.string_at(plaintext.pbData, plaintext.cbData)
    finally:
        kernel32.LocalFree(plaintext.pbData)
        if description:
            kernel32.LocalFree(description)
        del source_buffer


def _decode_signing_key(value: bytes) -> str:
    try:
        key = value.decode("utf-8")
    except UnicodeDecodeError as error:
        raise RuntimeError(
            "The protected signing key is invalid; it was not replaced."
        ) from error
    if len(key) < 32:
        raise RuntimeError("The protected signing key is invalid; it was not replaced.")
    return key


def _read_launcher_secret(arguments: list[str] | None = None) -> bytes | None:
    arguments = sys.argv[1:] if arguments is None else arguments
    handles = [
        argument[len(_LAUNCHER_TOKEN_ARGUMENT) :]
        for argument in arguments
        if argument.startswith(_LAUNCHER_TOKEN_ARGUMENT)
    ]
    if not handles:
        return None
    if len(handles) != 1 or os.name != "nt":
        raise RuntimeError("The launcher's secure startup channel is invalid.")
    try:
        handle_value = int(handles[0], 10)
    except ValueError as error:
        raise RuntimeError(
            "The launcher's secure startup channel is invalid."
        ) from error
    if handle_value <= 0:
        raise RuntimeError("The launcher's secure startup channel is invalid.")

    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel32.ReadFile.argtypes = [
        wintypes.HANDLE,
        wintypes.LPVOID,
        wintypes.DWORD,
        ctypes.POINTER(wintypes.DWORD),
        wintypes.LPVOID,
    ]
    kernel32.ReadFile.restype = wintypes.BOOL
    kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
    kernel32.CloseHandle.restype = wintypes.BOOL
    pipe_handle = wintypes.HANDLE(handle_value)
    secret_buffer = (ctypes.c_ubyte * 32)()
    bytes_read = wintypes.DWORD()
    try:
        if not kernel32.ReadFile(
            pipe_handle,
            secret_buffer,
            len(secret_buffer),
            ctypes.byref(bytes_read),
            None,
        ) or bytes_read.value != len(secret_buffer):
            raise RuntimeError(
                "The launcher's secure startup channel could not be read."
            )
        return bytes(secret_buffer)
    finally:
        kernel32.CloseHandle(pipe_handle)
        ctypes.memset(secret_buffer, 0, len(secret_buffer))


def load_or_create_signing_key(path: Path, initial_secret: str | None = None) -> str:
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists():
        return _decode_signing_key(_unprotect_with_dpapi(path.read_bytes()))

    key = initial_secret or secrets.token_hex(32)
    key_bytes = key.encode("utf-8")
    if len(key_bytes) < 32:
        raise RuntimeError("AUTH_SIGNING_KEY must contain at least 32 characters.")
    protected = _protect_with_dpapi(key_bytes)
    try:
        with path.open("xb") as key_file:
            key_file.write(protected)
            key_file.flush()
            os.fsync(key_file.fileno())
    except FileExistsError:
        return _decode_signing_key(_unprotect_with_dpapi(path.read_bytes()))
    return key


def load_or_create_provider_credentials(
    path: Path,
    initial_key: str | None = None,
    initial_model: str | None = None,
    initial_provider: str | None = None,
) -> dict[str, str]:
    if path.exists():
        return _read_provider_credentials(path)
    if not initial_key or not initial_key.strip():
        return {}

    credentials = {
        "GEMINI_API_KEY": initial_key.strip(),
        "AI_PROVIDER": initial_provider or "gemini",
    }
    if initial_model:
        credentials["GEMINI_MODEL"] = initial_model
    protected = _protect_with_dpapi(
        json.dumps(credentials, separators=(",", ":")).encode("utf-8"),
        "AI Guardian AI provider credentials",
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        with path.open("xb") as credentials_file:
            credentials_file.write(protected)
            credentials_file.flush()
            os.fsync(credentials_file.fileno())
    except FileExistsError:
        return _read_provider_credentials(path)
    return credentials


def _read_provider_credentials(path: Path) -> dict[str, str]:
    try:
        value = _unprotect_with_dpapi(path.read_bytes())
        credentials = json.loads(value)
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as error:
        raise RuntimeError(
            "The protected AI provider credentials are invalid; they were not replaced."
        ) from error
    if not isinstance(credentials, dict):
        raise RuntimeError(
            "The protected AI provider credentials are invalid; they were not replaced."
        )
    api_key = credentials.get("GEMINI_API_KEY")
    if not isinstance(api_key, str) or not api_key.strip():
        raise RuntimeError(
            "The protected AI provider credentials are invalid; they were not replaced."
        )
    result = {"GEMINI_API_KEY": api_key}
    for key in ("AI_PROVIDER", "GEMINI_MODEL"):
        setting = credentials.get(key)
        if isinstance(setting, str) and setting:
            result[key] = setting
    return result


def _legacy_environment_values() -> dict[str, str | None]:
    legacy_env_path = os.environ.get("AI_GUARDIAN_LEGACY_ENV_FILE")
    if legacy_env_path is None and not getattr(sys, "frozen", False):
        source_env = Path(__file__).resolve().parent.parent / ".env"
        if source_env.is_file():
            legacy_env_path = str(source_env)
    if not legacy_env_path:
        return {}
    legacy_env = Path(legacy_env_path)
    if not legacy_env.is_file():
        return {}
    return dotenv_values(legacy_env)


def copy_legacy_database(source_path: Path | None, target_path: Path) -> bool:
    if target_path.exists() or source_path is None:
        return False
    source_path = source_path.resolve()
    if not source_path.is_file() or source_path == target_path.resolve():
        return False
    target_path.parent.mkdir(parents=True, exist_ok=True)
    source = sqlite3.connect(f"file:{source_path.as_posix()}?mode=ro", uri=True)
    target = sqlite3.connect(target_path)
    try:
        source.backup(target)
    except Exception:
        target.close()
        target_path.unlink(missing_ok=True)
        raise
    else:
        target.close()
    finally:
        source.close()
    return True


def _configure_environment(data_dir: Path) -> Path:
    config_path = Path(
        os.environ.get("AI_GUARDIAN_CONFIG_FILE", data_dir / "config.env")
    )
    config_values = dotenv_values(config_path) if config_path.is_file() else {}
    for key in _CONFIG_KEYS:
        value = config_values.get(key)
        if value is not None:
            os.environ.setdefault(key, value)

    signing_key_path = data_dir / "auth-signing-key.dpapi"
    provider_credentials_path = data_dir / _PROVIDER_CREDENTIALS_FILE
    legacy_values = (
        _legacy_environment_values()
        if not signing_key_path.exists() or not provider_credentials_path.exists()
        else {}
    )
    for key in ("AI_PROVIDER", "GEMINI_MODEL"):
        value = legacy_values.get(key)
        if value and key not in os.environ:
            os.environ[key] = value

    initial_signing_key = None
    if not signing_key_path.exists():
        initial_signing_key = os.environ.get("AUTH_SIGNING_KEY")
        legacy_env_path = os.environ.get("AI_GUARDIAN_LEGACY_ENV_FILE")
        if initial_signing_key is None and legacy_env_path:
            initial_signing_key = legacy_values.get("AUTH_SIGNING_KEY")
        if initial_signing_key is None and not getattr(sys, "frozen", False):
            initial_signing_key = legacy_values.get("AUTH_SIGNING_KEY")
    os.environ.pop("AUTH_SIGNING_KEY", None)
    os.environ["AUTH_SIGNING_KEY"] = load_or_create_signing_key(
        signing_key_path, initial_signing_key
    )

    initial_gemini_key = (
        os.environ.get("GEMINI_API_KEY")
        or os.environ.get("GOOGLE_API_KEY")
        or config_values.get("GEMINI_API_KEY")
        or config_values.get("GOOGLE_API_KEY")
        or legacy_values.get("GEMINI_API_KEY")
        or legacy_values.get("GOOGLE_API_KEY")
    )
    initial_provider = (
        os.environ.get("AI_PROVIDER")
        or config_values.get("AI_PROVIDER")
        or legacy_values.get("AI_PROVIDER")
    )
    if initial_gemini_key and (
        not initial_provider or initial_provider.lower() == "local"
    ):
        initial_provider = "gemini"
        os.environ["AI_PROVIDER"] = "gemini"
    initial_model = (
        os.environ.get("GEMINI_MODEL")
        or config_values.get("GEMINI_MODEL")
        or legacy_values.get("GEMINI_MODEL")
    )
    provider_credentials = load_or_create_provider_credentials(
        provider_credentials_path,
        initial_gemini_key,
        initial_model,
        initial_provider,
    )
    os.environ.pop("GOOGLE_API_KEY", None)
    if provider_credentials:
        os.environ["GEMINI_API_KEY"] = provider_credentials["GEMINI_API_KEY"]
        if os.environ.get("AI_PROVIDER", "local").lower() == "local":
            stored_provider = provider_credentials.get("AI_PROVIDER", "gemini")
            os.environ["AI_PROVIDER"] = (
                "gemini" if stored_provider.lower() == "local" else stored_provider
            )
        if "GEMINI_MODEL" not in os.environ and "GEMINI_MODEL" in provider_credentials:
            os.environ["GEMINI_MODEL"] = provider_credentials["GEMINI_MODEL"]

    os.environ["APP_ENV"] = "production"
    os.environ["AUTH_REQUIRED"] = "true"

    database_path = data_dir / "data" / "ai_guardian.db"
    database_path.parent.mkdir(parents=True, exist_ok=True)
    database_url = f"sqlite:///{database_path.resolve().as_posix()}"
    legacy_database = os.environ.get("AI_GUARDIAN_LEGACY_DATABASE")
    copy_legacy_database(
        Path(legacy_database) if legacy_database else None,
        database_path,
    )
    os.environ["DATABASE_URL"] = database_url
    return database_path


def _run_migrations(database_url: str) -> None:
    run_migrations(database_url)


def _start_shutdown_watcher(server: uvicorn.Server, event_name: str) -> None:
    if os.name != "nt" or not event_name:
        return

    def watch() -> None:
        kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel32.OpenEventW.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.LPCWSTR]
        kernel32.OpenEventW.restype = wintypes.HANDLE
        kernel32.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
        kernel32.WaitForSingleObject.restype = wintypes.DWORD
        kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
        handle = kernel32.OpenEventW(_SYNCHRONIZE, False, event_name)
        if not handle:
            logging.getLogger(__name__).error("Could not open launcher shutdown event.")
            return
        try:
            while not server.should_exit:
                result = kernel32.WaitForSingleObject(handle, 250)
                if result == _WAIT_OBJECT_0:
                    server.should_exit = True
                    return
                if result == _WAIT_FAILED:
                    logging.getLogger(__name__).error("Could not monitor launcher shutdown event.")
                    return
                if result != _WAIT_TIMEOUT:
                    logging.getLogger(__name__).error("Unexpected launcher shutdown event result.")
                    return
        finally:
            kernel32.CloseHandle(handle)

    threading.Thread(target=watch, name="launcher-shutdown", daemon=True).start()


def _configure_logging(data_dir: Path) -> None:
    log_dir = data_dir / "logs"
    log_dir.mkdir(parents=True, exist_ok=True)
    handler = RotatingFileHandler(
        log_dir / "backend.log",
        maxBytes=2_000_000,
        backupCount=3,
        encoding="utf-8",
    )
    logging.basicConfig(
        level=logging.INFO,
        handlers=[handler],
        format="%(asctime)s %(levelname)s %(name)s %(message)s",
    )


def main() -> int:
    data_dir = Path(
        os.environ.get(
            "AI_GUARDIAN_DATA_DIR",
            Path(os.environ.get("LOCALAPPDATA", Path.home())) / "AI Guardian",
        )
    ).resolve()
    try:
        set_launcher_secret(_read_launcher_secret())
        _configure_logging(data_dir)
        database_path = _configure_environment(data_dir)
        database_url = os.environ["DATABASE_URL"]
        _run_migrations(database_url)

        from app.main import app

        config = uvicorn.Config(
            app,
            host="127.0.0.1",
            port=int(os.environ.get("AI_GUARDIAN_PORT", "8000")),
            log_config=None,
            access_log=False,
            timeout_graceful_shutdown=5,
        )
        server = uvicorn.Server(config)
        _start_shutdown_watcher(
            server,
            os.environ.get("AI_GUARDIAN_STOP_EVENT", ""),
        )
        logging.getLogger(__name__).info(
            "Starting local API with database at %s", database_path
        )
        server.run()
        return 0
    except Exception:
        logging.getLogger(__name__).exception("Backend startup or runtime failed.")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
