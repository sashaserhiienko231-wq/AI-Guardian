from collections.abc import Generator
import os
from pathlib import Path

from dotenv import load_dotenv
from sqlalchemy import create_engine
from sqlalchemy.engine import make_url
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker


BACKEND_ROOT = Path(__file__).resolve().parents[2]
if os.getenv("APP_ENV", "development").lower() != "production":
    load_dotenv(BACKEND_ROOT.parent / ".env", override=False)


def resolve_database_url(value: str) -> str:
    url = make_url(value)
    database = url.database
    if (
        url.get_backend_name() != "sqlite"
        or not database
        or database == ":memory:"
        or database.startswith("file:")
    ):
        return value

    path = Path(database)
    if not path.is_absolute():
        path = (BACKEND_ROOT / path).resolve()
        url = url.set(database=str(path))
    return url.render_as_string(hide_password=False)


DATABASE_URL = resolve_database_url(
    os.getenv("DATABASE_URL", "sqlite:///./ai_guardian.db")
)
connect_args = {"check_same_thread": False} if DATABASE_URL.startswith("sqlite") else {}
engine = create_engine(DATABASE_URL, connect_args=connect_args)
SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False)


class Base(DeclarativeBase):
    pass


def get_db() -> Generator[Session, None, None]:
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
