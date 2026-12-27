"""The browser version of the application, handed out by the server that it uses.

scripts/build_web.sh puts it into backend/web. One address for both means that no
other site gets access to the API and that a person needs to know only one address.
"""
import hashlib
import mimetypes
import os
import time
from functools import lru_cache
from pathlib import Path

from fastapi import FastAPI, HTTPException
from starlette.datastructures import Headers
from starlette.responses import FileResponse, Response
from starlette.staticfiles import StaticFiles

from app.core.config import env_int

FOLDER = Path(__file__).resolve().parents[2] / "web"

# Windows may know other types, and a browser refuses a script with a wrong one.
mimetypes.add_type("text/javascript", ".js")
mimetypes.add_type("application/wasm", ".wasm")

_HEADERS = {
    # The browser asks every time, and an unchanged file is not sent again.
    "Cache-Control": "no-cache",
    "Vary": "Accept-Encoding",
    "Permissions-Policy": "camera=(self), geolocation=(), microphone=()",
    "Content-Security-Policy": "; ".join((
        "default-src 'none'",
        "script-src 'self' 'wasm-unsafe-eval'",
        "style-src 'self' 'unsafe-inline'",  # Flutter styles its text fields this way.
        "img-src 'self' blob: data:",
        "font-src 'self'",
        "manifest-src 'self'",
        "worker-src 'self'",
        # Leaked passwords are looked up without the server; the letters of rare
        # languages and the emoji are too large to be a part of the application.
        "connect-src 'self' blob: https://api.pwnedpasswords.com https://fonts.gstatic.com",
        "base-uri 'self'",
        "form-action 'none'",
        "frame-ancestors 'none'",
    )),
}
_SMALL_FILE = 65_536


@lru_cache
def _fingerprint(path: str, changed: float) -> str:
    # The time of a file is new after every build, also when nothing else is.
    return f'"{hashlib.sha256(Path(path).read_bytes()).hexdigest()[:32]}"'


class BrowserApp(StaticFiles):
    def __init__(self, directory: Path) -> None:
        super().__init__(directory=directory, html=True)
        self._day = 0
        self._sent = 0

    async def get_response(self, path: str, scope) -> Response:
        if path.split(os.sep)[0] == "api":
            raise HTTPException(404)  # Not "method not allowed", which files would answer.
        return await super().get_response(path, scope)

    def file_response(self, full_path, stat_result: os.stat_result, scope, status_code: int = 200) -> Response:
        request = Headers(scope=scope)
        kind = mimetypes.guess_type(full_path)[0]
        headers = dict(_HEADERS)
        packed = f"{full_path}.gz"
        if "gzip" in request.get("accept-encoding", "") and os.path.isfile(packed):
            full_path, stat_result = packed, os.stat(packed)
            headers["Content-Encoding"] = "gzip"
        headers["ETag"] = _fingerprint(str(full_path), stat_result.st_mtime)
        response = FileResponse(full_path, status_code, headers, kind, stat_result=stat_result)
        if self.is_not_modified(response.headers, request):
            # With all headers: the browser replaces the ones that it has saved.
            return Response(status_code=304, headers=_HEADERS | {"ETag": headers["ETag"]})
        self._count(stat_result.st_size)
        return response

    def _count(self, size: int) -> None:
        """Strangers can open the page, and the owner of the server pays for the traffic."""
        # shortcut: counted by each instance alone, enough while the server has only one.
        today = int(time.time() // 86_400)
        if today != self._day:
            self._day, self._sent = today, 0
        if size > _SMALL_FILE:
            if self._sent + size > env_int("WEB_MEGABYTES_PER_DAY", 300, 1) * 1_000_000:
                raise HTTPException(503, "Too many downloads today", {"Retry-After": "3600"})
            self._sent += size


def add_browser_app(app: FastAPI, folder: Path = FOLDER) -> None:
    """Call it last: every address that nothing else answers belongs to the application."""
    if (folder / "index.html").is_file():
        app.mount("/", BrowserApp(folder), name="browser_app")
