import asyncio
import logging
import os
from collections.abc import Callable
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app.api.v1.mail import mail_router, public_mail_router
from app.api.v1.routes import public_router, readiness, router
from app.core.config import VERSION, is_production
from app.core.database import SessionLocal, init_database
from app.core.limits import RequestLimitsMiddleware, SlidingWindowLimiter
from app.ml.inference import load_configured_classifier
from app.services import gmail, threat_lists
from app.services.history import delete_expired
from app.services.rules import UrlValidationError

logger = logging.getLogger(__name__)
_MAIL_PAUSE_SECONDS = 60
_LISTS_PAUSE_SECONDS = 600


class _WithoutQuery(logging.Filter):
    """Keeps the query out of the access log: it can hold a sign-in code of Google."""

    def filter(self, record: logging.LogRecord) -> bool:
        if isinstance(record.args, tuple) and len(record.args) == 5:
            client, method, path, *rest = record.args
            record.args = (client, method, str(path).partition("?")[0], *rest)
        return True


logging.getLogger("uvicorn.access").addFilter(_WithoutQuery())


def _check_mail() -> None:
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


@asynccontextmanager
async def lifespan(_: FastAPI):
    init_database()
    with SessionLocal() as db:
        delete_expired(db)
    # Reading the model can take longer than a client waits for its first check.
    load_configured_classifier()
    token = os.getenv("API_AUTH_TOKEN")
    if is_production() and not token:
        logger.error("API_PRODUCTION is enabled without API_AUTH_TOKEN; requests will be refused")
    if token and len(token) < 32:
        # The right token is accepted however many wrong ones came before it, so
        # only its length protects it from guessing.
        logger.warning("API_AUTH_TOKEN is short and could be guessed; use at least 32 random characters")
    work = []
    if gmail.background_enabled():
        work.append(asyncio.create_task(_regularly(_check_mail, _MAIL_PAUSE_SECONDS, _MAIL_PAUSE_SECONDS)))
    if threat_lists.update_hours():
        work.append(asyncio.create_task(_regularly(threat_lists.refresh, 0, _LISTS_PAUSE_SECONDS)))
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


@app.exception_handler(UrlValidationError)
async def url_error_handler(request: Request, exc: UrlValidationError):
    return JSONResponse(status_code=422, content={"detail": str(exc), "code": exc.code})


@app.exception_handler(gmail.MailError)
async def mail_error_handler(request: Request, exc: gmail.MailError):
    return JSONResponse(status_code=exc.status_code, content={"detail": f"Mail: {exc.code}", "code": exc.code})


@app.exception_handler(Exception)
async def internal_error_handler(request: Request, exc: Exception):
    logger.exception("Unhandled error on %s", request.url.path, exc_info=exc)
    return JSONResponse(status_code=500, content={"detail": "Internal server error"})
