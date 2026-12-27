import asyncio
import logging
import os
from collections.abc import Callable
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy.exc import DataError, OperationalError
from sqlalchemy.exc import TimeoutError as PoolTimeout

from app.api.v1.mail import mail_router, public_mail_router
from app.api.v1.routes import public_router, readiness, router
from app.core.browser_app import add_browser_app
from app.core.config import ENV_FILES, MINIMUM_TOKEN, VERSION, access_tokens, is_production
from app.core.database import SessionLocal, init_database
from app.core.limits import RequestLimitsMiddleware, SlidingWindowLimiter
from app.ml.inference import load_configured_classifier
from app.services import gmail, protection, threat_lists
from app.services.history import delete_expired
from app.services.rules import UrlValidationError

logger = logging.getLogger(__name__)
_MAIL_PAUSE_SECONDS = 60
_LISTS_PAUSE_SECONDS = 600
_DATABASE_PAUSE_SECONDS = 10
_PATIENCE_SECONDS = 20


class _WithoutQuery(logging.Filter):
    """Keeps the query out of the access log: it can hold a sign-in code of Google."""

    def filter(self, record: logging.LogRecord) -> bool:
        if isinstance(record.args, tuple) and len(record.args) == 5:
            client, method, path, *rest = record.args
            record.args = (client, method, str(path).partition("?")[0], *rest)
        return True


logging.getLogger("uvicorn.access").addFilter(_WithoutQuery())
# Its messages contain the whole address of a request, with the link that is being checked.
logging.getLogger("httpx").setLevel(logging.WARNING)
_KEYS = ("GEMINI_API_KEY", "GOOGLE_SAFE_BROWSING_API_KEY", "GOOGLE_CLIENT_SECRET", "MAIL_TOKEN_KEY", "OPENAI_API_KEY")


def _check_mail() -> None:
    protection.follow_settings()
    if not gmail.background_enabled():
        return
    with SessionLocal() as db:
        gmail.run_due(db)


async def _regularly(action: Callable[[], None], first: float, pause: float) -> None:
    await asyncio.sleep(first)
    while True:
        try:
            await asyncio.to_thread(action)
        except Exception as error:  # One failure must not end the protection.
            logger.error("Regular work failed: %s in %s", type(error).__name__, action.__name__)
        await asyncio.sleep(pause)


def _open_database() -> None:
    init_database()
    with SessionLocal() as db:
        delete_expired(db)
        gmail.tidy(db)  # A server that sleeps between requests has no other time for it.


async def _until_the_database_opens() -> None:
    while True:
        try:
            return await asyncio.to_thread(_open_database)
        except OperationalError as error:
            logger.error("The database cannot be reached, trying again: %s", error.orig)
        await asyncio.sleep(_DATABASE_PAUSE_SECONDS)


def _report_failure(database: asyncio.Task) -> None:
    if not database.cancelled() and (error := database.exception()):
        logger.critical("The tables cannot be prepared, so nothing is stored until the next start", exc_info=error)


@asynccontextmanager
async def lifespan(_: FastAPI):
    logging.getLogger("uvicorn.error").info(
        "Settings file: %s. Keys found: %s",
        next((file for file in ENV_FILES if file.is_file()), "none"),
        ", ".join(name for name in _KEYS if os.getenv(name)) or "none")
    # Links and messages can be checked without the database, so the start does not wait for ever.
    database = asyncio.create_task(_until_the_database_opens())
    # Meanwhile, because the first person after a pause waits for all of this.
    model = asyncio.create_task(asyncio.to_thread(load_configured_classifier))
    before = {database}
    if gmail.server_sleeps():
        # Between requests there is no time for a download.
        before.add(asyncio.create_task(asyncio.to_thread(threat_lists.refresh)))
    await asyncio.wait(before, timeout=_PATIENCE_SECONDS)
    if database.done():
        database.result()  # A migration that fails must stop the start.
    else:
        database.add_done_callback(_report_failure)
    # Reading the model can take longer than a client waits for its first check.
    await model
    tokens = access_tokens()
    if is_production() and not tokens:
        logger.error("API_PRODUCTION is enabled without API_AUTH_TOKEN; requests will be refused")
    if tokens and len(tokens[0]) < MINIMUM_TOKEN:
        # The right token is accepted however many wrong ones came before it, so
        # only its length protects it from guessing.
        logger.warning("API_AUTH_TOKEN is short and could be guessed; use at least 32 random characters")
    # Whether there is anything to do is decided each time: the settings can change meanwhile.
    work = [
        database,
        asyncio.create_task(_regularly(_check_mail, _MAIL_PAUSE_SECONDS, _MAIL_PAUSE_SECONDS)),
        asyncio.create_task(_regularly(threat_lists.refresh, 0, _LISTS_PAUSE_SECONDS)),
    ]
    yield
    for task in work:
        task.cancel()


_docs = {"docs_url": None, "redoc_url": None, "openapi_url": None} if is_production() else {}
app = FastAPI(title="AI Guardian API", version=VERSION, lifespan=lifespan, **_docs)

allowed_origins = [
    origin.strip()
    for origin in (os.getenv("CORS_ORIGINS")
                   or "http://localhost,http://localhost:3000,http://localhost:8080").split(",")
    if origin.strip()
]
request_limiter = SlidingWindowLimiter()
app.add_middleware(RequestLimitsMiddleware, limiter=request_limiter)
# Added last so that it is outermost: a browser must also be able to read 413 and 429.
app.add_middleware(
    CORSMiddleware,
    allow_origins=allowed_origins,
    allow_credentials=False,
    allow_methods=["GET", "POST", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type", "X-Mailbox-Key"],
)
app.include_router(public_router)
app.include_router(router)
app.include_router(public_mail_router)
app.include_router(mail_router)


@app.get("/health")
def root_health():
    return {"status": "ok", "service": "AI Guardian", "version": VERSION}


app.add_api_route("/ready", readiness, methods=["GET"])
add_browser_app(app)


@app.exception_handler(UrlValidationError)
async def url_error_handler(request: Request, exc: UrlValidationError):
    return JSONResponse(status_code=422, content={"detail": str(exc), "code": exc.code})


@app.exception_handler(gmail.MailError)
async def mail_error_handler(request: Request, exc: gmail.MailError):
    return JSONResponse(status_code=exc.status_code, content={"detail": f"Mail: {exc.code}", "code": exc.code})


@app.exception_handler(DataError)
async def refused_value_handler(request: Request, exc: DataError):
    logger.warning("The database refused a value on %s: %s", request.url.path, exc.orig)
    return JSONResponse(status_code=422, content={"detail": "A value cannot be stored", "code": "invalid_value"})


@app.exception_handler(OperationalError)
@app.exception_handler(PoolTimeout)
async def database_error_handler(request: Request, exc: OperationalError | PoolTimeout):
    logger.error("The database did not answer on %s: %s", request.url.path, getattr(exc, "orig", exc))
    return JSONResponse(status_code=503, headers={"Retry-After": "10"},
                        content={"detail": "The database is unavailable", "code": "database_unavailable"})


@app.exception_handler(Exception)
async def internal_error_handler(request: Request, exc: Exception):
    logger.exception("Unhandled error on %s", request.url.path, exc_info=exc)
    return JSONResponse(status_code=500, content={"detail": "Internal server error"})
