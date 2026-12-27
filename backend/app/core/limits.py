"""Request limits applied before a request reaches the application."""
import json
import threading
import time
from collections import deque

from starlette.datastructures import Headers
from starlette.exceptions import HTTPException
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.core.config import env_int, has_valid_token

MAX_BODY_BYTES = 1_048_576
_WINDOW_SECONDS = 60.0

_BASE_HEADERS = {
    b"x-content-type-options": b"nosniff",
    b"x-frame-options": b"DENY",
    b"referrer-policy": b"no-referrer",
    b"permissions-policy": b"camera=(), geolocation=(), microphone=()",
    b"cache-control": b"no-store",
}
_API_POLICY = b"default-src 'none'; frame-ancestors 'none'"
# Swagger UI loads its script and styles from a CDN and starts inline.
_DOCS_POLICY = (
    b"default-src 'none'; connect-src 'self'; frame-ancestors 'none'; "
    b"script-src 'unsafe-inline' https://cdn.jsdelivr.net; "
    b"style-src 'unsafe-inline' https://cdn.jsdelivr.net; "
    b"img-src data: https://fastapi.tiangolo.com; worker-src blob:"
)


class SlidingWindowLimiter:
    """Counts requests per client over the last minute, with bounded memory."""

    def __init__(self, max_clients: int = 10_000) -> None:
        self._requests: dict[str, deque[float]] = {}
        self._lock = threading.Lock()
        self._max_clients = max_clients

    def allow(self, key: str, limit: int) -> bool:
        now = time.monotonic()
        with self._lock:
            window = self._requests.get(key)
            if window is None:
                if len(self._requests) >= self._max_clients:
                    self._drop_idle(now)
                window = self._requests.setdefault(key, deque())
            while window and now - window[0] > _WINDOW_SECONDS:
                window.popleft()
            if len(window) >= limit:
                return False
            window.append(now)
            return True

    def _drop_idle(self, now: float) -> None:
        idle = [key for key, window in self._requests.items()
                if not window or now - window[-1] > _WINDOW_SECONDS]
        for key in idle:
            del self._requests[key]
        while len(self._requests) >= self._max_clients:
            del self._requests[next(iter(self._requests))]

    def clear(self) -> None:
        with self._lock:
            self._requests.clear()


async def _reject(send: Send, status: int, detail: str, code: str) -> None:
    body = json.dumps({"detail": detail, "code": code}).encode()
    headers = [(b"content-type", b"application/json"), (b"content-length", str(len(body)).encode())]
    if status == 429:
        headers.append((b"retry-after", b"60"))
    await send({"type": "http.response.start", "status": status, "headers": headers})
    await send({"type": "http.response.body", "body": body})


class RequestLimitsMiddleware:
    """Rate limit, body size limit and security headers.

    The body is counted while it is read, so a chunked request without a
    ``Content-Length`` header cannot get around the limit.
    """

    def __init__(self, app: ASGIApp, limiter: SlidingWindowLimiter) -> None:
        self.app = app
        self.limiter = limiter

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        is_docs = scope["path"] in {"/docs", "/redoc"}

        async def send_with_headers(message: Message) -> None:
            if message["type"] == "http.response.start":
                present = {name.lower() for name, _ in message["headers"]}
                extra = {**_BASE_HEADERS,
                         b"content-security-policy": _DOCS_POLICY if is_docs else _API_POLICY}
                message["headers"] = [
                    *message["headers"],
                    *((name, value) for name, value in extra.items() if name not in present),
                ]
            await send(message)

        client = scope["client"][0] if scope.get("client") else "unknown"
        limit = env_int("API_RATE_LIMIT_PER_MINUTE", 120, 1)
        # Counted apart, so that strangers cannot use up the requests of the people
        # who have the token, even when both share one address.
        if has_valid_token(Headers(scope=scope).get("authorization")):
            client = f"token {client}"
        elif not scope["path"].startswith(("/api/", "/health", "/ready")):
            # The browser version consists of about thirty files, and the people of
            # one home share an address.
            client, limit = f"page {client}", limit * 5
        if not self.limiter.allow(client, limit):
            await _reject(send_with_headers, 429, "API rate limit exceeded", "rate_limited")
            return

        declared = dict(scope["headers"]).get(b"content-length")
        if declared is not None:
            if not declared.isdigit():
                await _reject(send_with_headers, 400, "Invalid Content-Length header", "bad_request")
                return
            if int(declared) > MAX_BODY_BYTES:
                await _reject(send_with_headers, 413, "Request body too large", "body_too_large")
                return

        received = 0

        async def limited_receive() -> Message:
            nonlocal received
            message = await receive()
            if message["type"] == "http.request":
                received += len(message.get("body", b""))
                if received > MAX_BODY_BYTES:
                    # FastAPI passes an HTTPException from the receive channel through.
                    raise HTTPException(status_code=413, detail="Request body too large")
            return message

        await self.app(scope, limited_receive, send_with_headers)
