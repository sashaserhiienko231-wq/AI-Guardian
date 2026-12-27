"""Google Safe Browsing: what is sent to Google, and how every kind of its answer is understood."""
import logging
from urllib.parse import quote

import httpx
import pytest

from app.services import protection, safe_browsing
from app.services.security import analyze_email, analyze_url

KEY = "secret-browsing-key"
TEST_PAGE = protection.SAFE_BROWSING_TEST


def refusal(status: int, word: str, reason: str = "") -> tuple[int, dict]:
    """An error in the format of the real service, seen on 26 December 2026."""
    details = [{"@type": "type.googleapis.com/google.rpc.ErrorInfo", "reason": reason}] if reason else []
    return status, {"error": {"code": status, "status": word, "message": "...", "details": details}}


class SafeBrowsing:
    """Answers like the real service, which knows one dangerous page here."""

    def __init__(self) -> None:
        self.dangerous = {TEST_PAGE.removeprefix("http://")}
        self.kind = "SOCIAL_ENGINEERING"
        self.keep = "300s"
        self.failure = None  # For every request.
        self.once = []  # For the next ones.
        self.asked = []

    def __call__(self, url, *, params, headers, timeout):
        assert url == "https://safebrowsing.googleapis.com/v5/urls:search" and timeout <= 10
        assert headers["X-Goog-Api-Key"] == KEY and KEY not in str(params), "an address ends up in logs"
        assert ("alt", "json") in params, "without it Google answers in a binary format"
        addresses = [value for name, value in params if name == "urls"]
        self.asked.append(addresses)
        failure = self.once.pop(0) if self.once else self.failure
        if isinstance(failure, Exception):
            raise failure
        status, payload = failure or self._answer(addresses)
        return httpx.Response(status, json=payload, request=httpx.Request("GET", url))

    def _answer(self, addresses):
        if not addresses:
            return 200, {}
        if len(addresses) > 50 or sum(len(quote(item, safe="")) + 6 for item in addresses) > 15_000:
            return refusal(400, "INVALID_ARGUMENT")
        found = [item.split("://")[1] for item in addresses if item.split("://")[1] in self.dangerous]
        threats = {"threats": [{"url": item, "threatTypes": [self.kind]} for item in found]} if found else {}
        return 200, {**threats, "cacheDuration": self.keep}


@pytest.fixture
def browsing(monkeypatch):
    fake = SafeBrowsing()
    monkeypatch.setenv("GOOGLE_SAFE_BROWSING_API_KEY", KEY)
    monkeypatch.setattr(safe_browsing.httpx, "get", fake)
    monkeypatch.setattr(safe_browsing, "_RETRY_SECONDS", 0)
    return fake


def codes(result: dict) -> set[str]:
    return {item["code"] for item in result["indicators"]}


# --- One address ------------------------------------------------------------------

def test_a_dangerous_page_is_told_from_a_harmless_one(browsing):
    assert safe_browsing.check(TEST_PAGE) == "unsafe"
    assert safe_browsing.check("https://www.google.com/") == "clean"
    result = analyze_url(TEST_PAGE)
    assert "SAFE_BROWSING" in codes(result) and result["checks"]["safe_browsing"] == "unsafe"
    hidden = analyze_url(f"https://www.google.com/url?q={quote(TEST_PAGE, safe='')}")
    assert "SAFE_BROWSING" in codes(hidden) and hidden["checks"]["safe_browsing"] == "unsafe"
    assert result["risk_category"] == "Critical"


@pytest.mark.parametrize(("typed", "sent"), [
    ("  https://Site.com  ", "https://site.com/"),
    ("https://user:secret@site.com:443/a?b=c#private", "https://site.com/a?b=c"),
    ("https://приклад.укр/й", "https://xn--80aikifvh.xn--j1amh/й"),
    ("https://site.com./", "https://site.com/"), ("https://[2606:4700::1111]/", "https://[2606:4700::1111]/"),
])
def test_google_gets_the_address_and_nothing_private(browsing, typed, sent):
    assert safe_browsing.check(typed) == "clean"
    assert browsing.asked == [[sent]]


def test_an_answer_is_kept_as_long_as_google_says(browsing, monkeypatch):
    clock = [1000.0]
    monkeypatch.setattr(safe_browsing.time, "monotonic", lambda: clock[0])
    for passed, requests in ((0, 1), (299, 1), (2, 2)):
        clock[0] += passed
        assert safe_browsing.check(TEST_PAGE) == "unsafe" and len(browsing.asked) == requests
    browsing.keep = "0.500s"
    assert safe_browsing.check("https://site.com/") == "clean"
    clock[0] += 1
    assert safe_browsing.check("https://site.com/") == "clean"
    assert len(browsing.asked) == 4, "every answer brings its own time"


def test_an_unknown_kind_of_threat_is_ignored_as_google_asks(browsing):
    browsing.kind = "THREAT_TYPE_UNSPECIFIED"
    assert safe_browsing.check(TEST_PAGE) == "clean"


@pytest.mark.parametrize("answer", [
    {},  # What Google answers when no address has arrived.
    {"threats": []}, {"threats": [{"url": "site.com/"}], "cacheDuration": "300s"}, {"cacheDuration": 300}, [], None,
])
def test_an_answer_that_makes_no_sense_is_never_a_clean_one(browsing, answer):
    browsing.failure = (200, answer)
    assert safe_browsing.check("https://site.com/") == "unavailable"


def test_without_a_key_nothing_is_sent(browsing, monkeypatch):
    monkeypatch.setenv("GOOGLE_SAFE_BROWSING_API_KEY", "  ")
    assert safe_browsing.check(TEST_PAGE) == "not_configured"
    assert safe_browsing.any_dangerous([TEST_PAGE]) is None
    assert browsing.asked == []


def test_a_key_with_a_letter_of_another_alphabet_is_a_wrong_key(client, browsing, monkeypatch):
    monkeypatch.setenv("GOOGLE_SAFE_BROWSING_API_KEY", "АIzaKey")
    result = client.post("/api/v1/protection/safe_browsing/check").json()
    assert (result["state"], result["code"], result["request_sent"]) == ("error", "invalid_key", False)


# --- Failures ---------------------------------------------------------------------

@pytest.mark.parametrize("failure", [(503, {}), httpx.ConnectError("offline"), httpx.RemoteProtocolError("closed")])
def test_a_short_failure_is_repeated_once(browsing, failure):
    browsing.once = [failure]
    assert safe_browsing.check(TEST_PAGE) == "unsafe" and len(browsing.asked) == 2
    browsing.failure = failure
    assert safe_browsing.check("https://site.com/") == "unavailable" and len(browsing.asked) == 4


@pytest.mark.parametrize("failure", [
    httpx.ReadTimeout("slow"), httpx.ConnectTimeout("slow"), refusal(429, "RESOURCE_EXHAUSTED"),
    refusal(403, "PERMISSION_DENIED"), refusal(400, "INVALID_ARGUMENT", "API_KEY_INVALID"),
])
def test_other_failures_are_not_repeated(browsing, failure):
    browsing.failure = failure
    assert safe_browsing.check(TEST_PAGE) == "unavailable" and len(browsing.asked) == 1


def test_after_a_used_up_limit_google_is_left_alone_for_a_minute(client, browsing, monkeypatch):
    clock = [1000.0]
    monkeypatch.setattr(safe_browsing.time, "monotonic", lambda: clock[0])
    browsing.once = [refusal(429, "RESOURCE_EXHAUSTED", "RATE_LIMIT_EXCEEDED")]
    for number in range(5):
        assert safe_browsing.check(f"https://site{number}.com/") == "unavailable"
    assert len(browsing.asked) == 1
    clock[0] += 61
    assert safe_browsing.check(TEST_PAGE) == "unsafe"

    browsing.once = [refusal(429, "RESOURCE_EXHAUSTED")]
    assert safe_browsing.check("https://site.com/") == "unavailable"
    # A person who presses the button gets a real answer, and it ends the pause.
    assert client.post("/api/v1/protection/safe_browsing/check").json()["state"] == "connected"
    assert safe_browsing.check("https://site.com/") == "clean"


# --- Several links of a message -----------------------------------------------------

@pytest.mark.parametrize("broken", [
    "http://site.com:99999999/", "http://[1::2::3]/", "http://[fe80::1%25eth0]/", "http://.../", "http:///x",
    "http://" + ".".join(["abcdefgh"] * 60) + ".com/", "http://" + "a" * 64 + ".com/", "https://\ud800.com/",
    "http://localhost/", "http://si$te.com/", "http://приклад。/",
])
def test_a_broken_link_cannot_hide_a_dangerous_one(browsing, broken):
    """Google refuses a whole request because of one address that it cannot read."""
    assert safe_browsing.any_dangerous([broken, TEST_PAGE]) is True
    sent = browsing.asked[0]
    assert TEST_PAGE in sent and broken not in sent
    assert safe_browsing.any_dangerous([broken]) in (None, False)


def test_the_links_of_a_message_are_checked_together(browsing):
    def found(text: str) -> bool:
        return "SAFE_BROWSING" in codes(analyze_email("", text, ""))

    assert found(f"Дивіться: https://site.com/a, http://my_shop.example.com:8443/pay та {TEST_PAGE}")
    # Unusual ports and names are refused in the scanner, but a browser would open them.
    assert browsing.asked == [["https://site.com/a", "http://my_shop.example.com/pay", TEST_PAGE]]
    assert not found("Рахунок: https://site.com/b") and not found("Без посилань") and len(browsing.asked) == 2


def test_many_links_are_divided_as_google_requires(browsing):
    links = [f"https://site{number}.com/" for number in range(120)]
    assert safe_browsing.any_dangerous(links) is False
    assert [len(asked) for asked in browsing.asked] == [50, 50, 20]
    assert safe_browsing.any_dangerous(links) is False and len(browsing.asked) == 3, "all of them are kept"

    browsing.asked.clear()
    long = [f"https://long{number}.com/" + "a" * 5000 for number in range(12)]
    assert safe_browsing.any_dangerous([*long, TEST_PAGE]) is True
    assert all(len(address) <= 2048 for asked in browsing.asked for address in asked)
    assert [len(asked) for asked in browsing.asked] == [5, 5, 3]


def test_a_refused_portion_does_not_stop_the_next_one(browsing):
    links = [f"https://site{number}.com/" for number in range(50)]
    browsing.once = [refusal(400, "INVALID_ARGUMENT")]
    assert safe_browsing.any_dangerous([*links, TEST_PAGE]) is True
    browsing.once = [refusal(400, "INVALID_ARGUMENT")]
    assert safe_browsing.any_dangerous([*links, "https://other.com/"]) is None, "not everything was checked"
    browsing.asked.clear()
    browsing.failure = httpx.ReadTimeout("slow")
    assert safe_browsing.any_dangerous([f"https://new{number}.com/" for number in range(200)]) is None
    assert len(browsing.asked) == 1, "nobody waits for four timeouts"


# --- The diagnosis for the application ------------------------------------------------

def test_the_diagnosis_tells_every_step(client, browsing):
    result = client.post("/api/v1/protection/safe_browsing/check").json()
    assert (result["state"], result["code"]) == ("connected", "")
    assert browsing.asked == [[TEST_PAGE, protection.SAFE_BROWSING_CLEAN]], "one request is enough"
    assert (result["key_loaded"], result["api_version"], result["request_sent"]) == (True, "v5", True)
    assert result["http_status"] == 200 and isinstance(result["answer_ms"], int)
    assert result["last_success_at"] and result["last_error"] is None

    browsing.failure = refusal(400, "INVALID_ARGUMENT", "API_KEY_INVALID")
    failed = client.post("/api/v1/protection/safe_browsing/check").json()
    assert (failed["state"], failed["code"], failed["http_status"]) == ("error", "invalid_key", 400)
    assert failed["reason"] == failed["last_error"]["reason"] == "API_KEY_INVALID"
    assert failed["last_success_at"] == result["last_success_at"], "the last good answer is remembered"

    browsing.failure = None
    again = client.post("/api/v1/protection/safe_browsing/check").json()
    assert again["state"] == "connected" and again["last_error"]["code"] == "invalid_key"


@pytest.mark.parametrize(("failure", "sent"), [
    (httpx.ConnectError("offline"), False), (httpx.ConnectTimeout("slow"), False), (httpx.ReadTimeout("slow"), True),
])
def test_the_diagnosis_knows_whether_google_was_reached(client, browsing, failure, sent):
    browsing.failure = failure
    result = client.post("/api/v1/protection/safe_browsing/check").json()
    assert (result["state"], result["request_sent"]) == ("unavailable", sent)
    assert result["http_status"] is None and result["answer_ms"] is None


def test_neither_the_key_nor_the_address_is_shown_anywhere(client, browsing, caplog):
    caplog.set_level(logging.DEBUG)
    shown = []
    for number, failure in enumerate((
            None, (200, {}), refusal(403, "PERMISSION_DENIED", f"see {KEY}"), (500, {"error": KEY}),
            httpx.ConnectError(f"{KEY} secret-page"))):
        browsing.failure = failure
        safe_browsing.check(f"https://site{number}.com/secret-page")
        shown.append(client.post("/api/v1/protection/safe_browsing/check").text)
    text = caplog.text + " ".join(shown)
    assert "Safe Browsing gave no answer" in text
    assert KEY not in text and "secret-page" not in text and "testsafebrowsing" not in text
    assert logging.getLogger("httpx").level >= logging.WARNING, "it writes whole addresses"
