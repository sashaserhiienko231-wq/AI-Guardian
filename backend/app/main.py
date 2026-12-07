from collections import defaultdict, deque
from contextlib import asynccontextmanager
import logging
import os
import time

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app.api.v1.routes import router
from app.core.database import SessionLocal, engine
from app.core.retention import maybe_purge_expired_data

_MAX_REQUEST_BODY_BYTES = 1_048_576
_MAX_RATE_LIMIT_BUCKETS = 10_000
_SENSITIVE_NO_STORE_PREFIXES = ("/api/v1/auth/", "/api/v1/history")


def _is_production() -> bool:
    return (
        os.getenv("APP_ENV", "development").lower() == "production"
        or os.getenv("API_PRODUCTION", "false").lower() in {"1", "true", "yes"}
    )


@asynccontextmanager
async def lifespan(_app: FastAPI):
    """Enforce retention cleanup at application startup."""
    db = SessionLocal()
    try:
        maybe_purge_expired_data(db, force=True)
    except Exception as exc:  # pragma: no cover - defensive startup guard
        logging.getLogger(__name__).warning("Startup retention cleanup skipped: %s", exc)
    finally:
        db.close()
    yield


app = FastAPI(
    title="AI Guardian API",
    version="2.0.0",
    lifespan=lifespan,
    docs_url=None if _is_production() else "/docs",
    redoc_url=None if _is_production() else "/redoc",
    openapi_url=None if _is_production() else "/openapi.json",
)
allowed_origins = [
    origin.strip()
    for origin in os.getenv(
        "CORS_ORIGINS",
        "http://localhost,http://localhost:3000,http://localhost:8080",
    ).split(",")
    if origin.strip()
]
app.add_middleware(
    CORSMiddleware,
    allow_origins=allowed_origins,
    allow_credentials=False,
    allow_methods=["GET", "POST", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type", "X-AI-Guardian-Challenge"],
)
app.include_router(router)


@app.get("/health")
def root_health():
    return {"status": "ok", "service": "AI Guardian", "version": "2.0.0"}


@app.get("/ready")
def root_ready():
    components: dict[str, str] = {"process": "ready"}
    try:
        with engine.connect() as connection:
            connection.exec_driver_sql("SELECT 1")
        components["database"] = "ready"
    except Exception:
        components["database"] = "not_ready"
    return {
        "status": "ready" if components["database"] == "ready" else "not_ready",
        "components": components,
    }


_api_requests: dict[str, deque[float]] = defaultdict(deque)


@app.middleware("http")
async def security_middleware(request: Request, call_next):
    content_length = request.headers.get("content-length")
    if content_length is not None:
        try:
            declared_length = int(content_length)
        except ValueError:
            return JSONResponse(status_code=400, content={"detail": "Invalid Content-Length header"})
        if declared_length < 0:
            return JSONResponse(status_code=400, content={"detail": "Invalid Content-Length header"})
        if declared_length > _MAX_REQUEST_BODY_BYTES:
            return JSONResponse(status_code=413, content={"detail": "Request body too large"})
    elif request.method in {"POST", "PUT", "PATCH"}:
        total = 0
        chunks: list[bytes] = []
        async for chunk in request.stream():
            total += len(chunk)
            if total > _MAX_REQUEST_BODY_BYTES:
                return JSONResponse(status_code=413, content={"detail": "Request body too large"})
            chunks.append(chunk)
        request._body = b"".join(chunks)

    limit = max(1, int(os.getenv("API_RATE_LIMIT_PER_MINUTE", "120")))
    key = request.client.host if request.client else "unknown"
    now = time.monotonic()
    if key not in _api_requests and len(_api_requests) >= _MAX_RATE_LIMIT_BUCKETS:
        stale_keys = [
            bucket_key
            for bucket_key, timestamps in _api_requests.items()
            if not timestamps or now - timestamps[-1] > 60
        ]
        for bucket_key in stale_keys:
            del _api_requests[bucket_key]
        if len(_api_requests) >= _MAX_RATE_LIMIT_BUCKETS:
            _api_requests.clear()
    window = _api_requests[key]
    while window and now - window[0] > 60:
        window.popleft()
    if len(window) >= limit:
        return JSONResponse(status_code=429, content={"detail": "API rate limit exceeded"})
    window.append(now)

    response = await call_next(request)
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["X-Frame-Options"] = "DENY"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["Content-Security-Policy"] = "default-src 'none'; frame-ancestors 'none'"
    response.headers["Permissions-Policy"] = "camera=(self), geolocation=(), microphone=()"
    if any(request.url.path.startswith(prefix) for prefix in _SENSITIVE_NO_STORE_PREFIXES):
        response.headers["Cache-Control"] = "no-store"
    if _is_production() and (
        request.url.scheme == "https"
        or request.headers.get("x-forwarded-proto", "").lower() == "https"
    ):
        response.headers["Strict-Transport-Security"] = "max-age=31536000; includeSubDomains"
    return response


@app.exception_handler(ValueError)
async def value_error_handler(request: Request, exc: ValueError):
    return JSONResponse(status_code=422, content={"detail": str(exc)})


@app.exception_handler(Exception)
async def internal_error_handler(request: Request, exc: Exception):
    return JSONResponse(status_code=500, content={"detail": "Internal server error"})
