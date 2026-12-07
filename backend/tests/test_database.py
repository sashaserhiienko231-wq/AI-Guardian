from pathlib import Path

from sqlalchemy.engine import URL, make_url

from app.core.database import BACKEND_ROOT, resolve_database_url


def test_relative_sqlite_url_is_anchored_to_backend_directory():
    url = make_url(resolve_database_url("sqlite:///./ai_guardian.db"))

    assert Path(url.database) == (BACKEND_ROOT / "ai_guardian.db").resolve()
    assert Path(url.database).is_absolute()


def test_absolute_database_urls_are_preserved():
    value = URL.create(
        "sqlite",
        database=str((BACKEND_ROOT / "absolute.db").resolve()),
    ).render_as_string(hide_password=False)

    assert make_url(resolve_database_url(value)) == make_url(value)
