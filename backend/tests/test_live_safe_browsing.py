"""Real requests to Google Safe Browsing with the key from ``.env``. No answer is invented here.

They need a key and the internet, so they run only when somebody asks for them:

    $env:AI_GUARDIAN_LIVE_TESTS = "1"; python -m pytest tests/test_live_safe_browsing.py
"""
import os
import socket

import conftest
import pytest
from dotenv import dotenv_values

from app.core import config
from app.services import protection, safe_browsing

NAME = "GOOGLE_SAFE_BROWSING_API_KEY"

pytestmark = pytest.mark.skipif(
    not os.getenv("AI_GUARDIAN_LIVE_TESTS"), reason="real requests are made only with AI_GUARDIAN_LIVE_TESTS=1")


@pytest.fixture(autouse=True)
def requests(monkeypatch):
    """The real key, the real network, and a count of what was really sent."""
    keys = [dotenv_values(file).get(NAME) for file in config.ENV_FILES if file.is_file()]
    key = next(filter(None, keys), None)
    if not key:
        pytest.skip(f"{NAME} is missing in the .env file")
    monkeypatch.setenv(NAME, key)
    monkeypatch.setattr(socket, "getaddrinfo", conftest._real_getaddrinfo)
    sent, real_get = [], safe_browsing.httpx.get
    monkeypatch.setattr(safe_browsing.httpx, "get", lambda *args, **options: sent.append(1) or real_get(*args, **options))
    return sent


def check(client) -> dict:
    return client.post("/api/v1/protection/safe_browsing/check").json()


def scan(client, url: str):
    return client.post("/api/v1/scanner/url", json={"url": url})


def test_the_connection_is_confirmed_by_the_test_page_of_google(client, requests):
    result = check(client)
    assert (result["state"], result["code"], result["http_status"]) == ("connected", "", 200), result
    assert result["key_loaded"] and result["request_sent"] and result["answer_ms"] > 0 and len(requests) == 1


def test_the_test_page_of_google_is_dangerous(client, requests):
    result = scan(client, protection.SAFE_BROWSING_TEST).json()
    assert result["checks"]["safe_browsing"] == "unsafe" and len(requests) == 1
    assert "SAFE_BROWSING" in {item["code"] for item in result["indicators"]}


@pytest.mark.parametrize("url", ["https://www.google.com/", "https://testsafebrowsing.appspot.com/"])
def test_a_harmless_page_is_clean(client, requests, url):
    """The second one only lists the test pages and is in no list itself."""
    assert scan(client, url).json()["checks"]["safe_browsing"] == "clean" and len(requests) == 1


@pytest.mark.parametrize("url", ["", "   ", "not an address", "http://", "http://site.com:99999999/"])
def test_a_broken_address_is_refused_before_google(client, requests, url):
    assert scan(client, url).status_code == 422 and not requests


def test_google_refuses_a_wrong_key(client, monkeypatch):
    monkeypatch.setenv(NAME, "AIza" + "x" * 35)
    result = check(client)
    assert (result["state"], result["code"]) == ("error", "invalid_key"), result
    assert (result["http_status"], result["reason"]) == (400, "API_KEY_INVALID")
    assert scan(client, "https://site.com/").json()["checks"]["safe_browsing"] == "unavailable"


def test_without_a_key_nothing_is_sent(client, requests, monkeypatch):
    monkeypatch.delenv(NAME)
    assert (check(client)["state"], len(requests)) == ("not_configured", 0)
    assert scan(client, "https://site.com/").json()["checks"]["safe_browsing"] == "not_configured"


def test_a_real_failure_of_the_connection(client, monkeypatch):
    # Nothing listens on this port, so the connection is really refused.
    monkeypatch.setattr(safe_browsing, "_METHOD", "https://127.0.0.1:1/v5/urls:search")
    result = check(client)
    assert (result["state"], result["code"], result["request_sent"]) == ("unavailable", "unreachable", False), result
    assert scan(client, protection.SAFE_BROWSING_TEST).json()["checks"]["safe_browsing"] == "unavailable"


def test_a_broken_link_in_a_message_does_not_hide_the_dangerous_one():
    links = ["http://site.com:99999999/", "http://[1::2::3]/", protection.SAFE_BROWSING_TEST, "https://приклад.укр/й"]
    assert safe_browsing.any_dangerous(links) is True


def test_google_takes_the_largest_requests_that_are_ever_sent():
    links = [f"https://example.com/{number}/" + "a" * 215 for number in range(49)] + ["https://example.com/" + "й" * 3000]
    assert safe_browsing.any_dangerous(links) is False, "there is an answer about every portion"
