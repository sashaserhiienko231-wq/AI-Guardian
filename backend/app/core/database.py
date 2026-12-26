from collections.abc import Generator
import os

from sqlalchemy import create_engine, inspect
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

from app.core.config import BACKEND_ROOT

INITIAL_REVISION = "20261122_001"


def database_url() -> str:
    url = os.getenv("DATABASE_URL") or "sqlite:///./ai_guardian.db"
    scheme, separator, rest = url.partition("://")
    # Hosting services show the address without the name of the installed driver.
    if scheme in {"postgres", "postgresql"}:
        return f"postgresql+psycopg{separator}{rest}"
    # Set by Cloud Run and Render, which throw the files of a server away.
    if scheme.startswith("sqlite") and (os.getenv("K_SERVICE") or os.getenv("RENDER")):
        raise RuntimeError("Set DATABASE_URL to a PostgreSQL database: "
                           "files of this hosting service disappear with every restart")
    return url


DATABASE_URL = database_url()
connect_args = {"check_same_thread": False} if DATABASE_URL.startswith("sqlite") else {}
engine = create_engine(DATABASE_URL, connect_args=connect_args, pool_pre_ping=True)
SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False)


class Base(DeclarativeBase):
    pass


def init_database() -> None:
    """Bring the schema up to date with Alembic.

    Versions before 2.1 created the tables without Alembic. Such a database is
    first marked with the initial revision so that its data is kept.
    """
    from alembic import command
    from alembic.config import Config

    config = Config()
    config.set_main_option("script_location", str(BACKEND_ROOT / "alembic").replace("%", "%%"))
    tables = set(inspect(engine).get_table_names())
    if "scan_history" in tables and "alembic_version" not in tables:
        command.stamp(config, INITIAL_REVISION)
    command.upgrade(config, "head")


def get_db() -> Generator[Session, None, None]:
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
