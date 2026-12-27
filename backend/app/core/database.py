from collections.abc import Generator
import os

from sqlalchemy import create_engine, inspect
from sqlalchemy.exc import OperationalError
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

from app.core.config import BACKEND_ROOT

INITIAL_REVISION = "20261122_001"


def database_url() -> str:
    url = (os.getenv("DATABASE_URL") or "").strip() or "sqlite:///./ai_guardian.db"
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
# A database that sleeps wakes up within seconds; one that is away must not hold a request for minutes.
connect_args = {"check_same_thread": False} if DATABASE_URL.startswith("sqlite") else {"connect_timeout": 10}
# Errors are written to the log, and the values in them can be private. A connection that was
# idle for longer may be cut off on the way without a sign, and testing it would take minutes.
engine = create_engine(DATABASE_URL, connect_args=connect_args, pool_pre_ping=True, pool_recycle=300,
                       hide_parameters=True)
# While the tables are created or changed. The server answers meanwhile when the database was away at its start.
preparing = False


class _Session(Session):
    """Until the tables are ready, the database counts as away."""

    def get_bind(self, *args, **options):
        if preparing:
            raise OperationalError("", {}, Exception("its tables are not ready"))
        return super().get_bind(*args, **options)


SessionLocal = sessionmaker(bind=engine, class_=_Session, autoflush=False, autocommit=False)


class Base(DeclarativeBase):
    pass


def init_database() -> None:
    """Bring the schema up to date with Alembic.

    Versions before 2.1 created the tables without Alembic. Such a database is
    first marked with the initial revision so that its data is kept.
    """
    global preparing
    from alembic import command
    from alembic.config import Config

    preparing = True
    config = Config()
    config.set_main_option("script_location", str(BACKEND_ROOT / "alembic").replace("%", "%%"))
    tables = set(inspect(engine).get_table_names())
    if "scan_history" in tables and "alembic_version" not in tables:
        command.stamp(config, INITIAL_REVISION)
    command.upgrade(config, "head")
    preparing = False


def get_db() -> Generator[Session, None, None]:
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
