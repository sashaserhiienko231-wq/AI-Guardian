import gzip

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.core.browser_app import add_browser_app
from app.core.limits import RequestLimitsMiddleware, SlidingWindowLimiter

SCRIPT = b"console.log(1);" * 10_000


@pytest.fixture
def browser(tmp_path):
    (tmp_path / "index.html").write_text("<title>AI Guardian</title>")
    (tmp_path / "main.dart.js").write_bytes(SCRIPT)
    (tmp_path / "main.dart.js.gz").write_bytes(gzip.compress(SCRIPT))
    (tmp_path / "canvaskit.wasm").write_bytes(b"\0asm")
    app = FastAPI()
    app.get("/api/v1/health")(lambda: {"status": "ok"})
    app.add_middleware(RequestLimitsMiddleware, limiter=SlidingWindowLimiter())
    add_browser_app(app, tmp_path)
    return TestClient(app)


def test_the_page_and_the_api_share_one_address(browser):
    page = browser.get("/")
    assert page.status_code == 200 and "AI Guardian" in page.text
    assert page.headers["content-type"].startswith("text/html")
    assert browser.get("/api/v1/health").json() == {"status": "ok"}
    for path in ("/api/v1/none", "/none.js", "/../conftest.py", "/%2e%2e/conftest.py"):
        assert browser.get(path).status_code == 404, path
    assert browser.post("/").status_code == 405
    assert browser.post("/api/v1/none").status_code == 404


def test_only_the_page_may_use_the_camera_and_run_scripts(browser):
    page, api = browser.get("/").headers, browser.get("/api/v1/health").headers
    assert "camera=(self)" in page["permissions-policy"] and "camera=()" in api["permissions-policy"]
    policy = page["content-security-policy"]
    assert "script-src 'self' 'wasm-unsafe-eval';" in policy and "frame-ancestors 'none'" in policy
    assert api["content-security-policy"] == "default-src 'none'; frame-ancestors 'none'"
    for headers in (page, api):
        assert headers["x-frame-options"] == "DENY" and headers["x-content-type-options"] == "nosniff"


def test_files_are_packed_and_not_sent_twice(browser):
    packed = browser.get("/main.dart.js")
    assert packed.headers["content-encoding"] == "gzip" and packed.content == SCRIPT
    assert int(packed.headers["content-length"]) < len(SCRIPT) / 50
    assert packed.headers["content-type"].startswith("text/javascript")
    assert browser.get("/canvaskit.wasm").headers["content-type"] == "application/wasm"
    plain = browser.get("/main.dart.js", headers={"Accept-Encoding": "identity"})
    assert "content-encoding" not in plain.headers and plain.content == SCRIPT
    assert plain.headers["etag"] != packed.headers["etag"]
    again = browser.get("/main.dart.js", headers={"If-None-Match": packed.headers["etag"]})
    assert again.status_code == 304 and not again.content
    # A browser replaces the saved headers by these: a stricter policy would stop the page.
    for name in ("cache-control", "content-security-policy", "permissions-policy", "vary", "etag"):
        assert again.headers[name] == packed.headers[name], name


def test_strangers_cannot_download_without_end(browser, monkeypatch):
    monkeypatch.setenv("WEB_MEGABYTES_PER_DAY", "1")
    whole = {"Accept-Encoding": "identity"}
    answers = [browser.get("/main.dart.js", headers=whole) for _ in range(8)]
    assert [answer.status_code for answer in answers] == [200] * 6 + [503] * 2
    assert answers[-1].headers["retry-after"] == "3600"
    # The page and an unchanged file cost nothing.
    assert browser.get("/").status_code == 200
    assert browser.get("/main.dart.js", headers=whole | {"If-None-Match": answers[0].headers["etag"]}).status_code == 304


def test_the_files_do_not_use_up_the_requests_of_the_api(browser, monkeypatch):
    monkeypatch.setenv("API_RATE_LIMIT_PER_MINUTE", "4")
    assert [browser.get("/").status_code for _ in range(21)] == [200] * 20 + [429]
    assert [browser.get("/api/v1/health").status_code for _ in range(5)] == [200] * 4 + [429]


def test_a_server_without_the_browser_version_works(tmp_path):
    app = FastAPI()
    add_browser_app(app, tmp_path)
    assert TestClient(app).get("/").status_code == 404
