"""The state of every protection source follows from real requests, never from the settings alone."""
import socket
from datetime import datetime, timedelta, timezone

import httpx
import pytest

from app.main import _regularly
from app.services import gemini, protection, security, threat_lists
from app.services.security import analyze_url
from test_gemini import KEY, Google
from test_safe_browsing import browsing, refusal  # noqa: F401 (a fixture)


def state(client, name: str) -> dict:
    return client.get("/api/v1/protection").json()["components"][name]


def recheck(client, name: str) -> dict:
    return client.post(f"/api/v1/protection/{name}/check").json()


def test_every_source_is_named_and_dated(client):
    components = client.get("/api/v1/protection").json()["components"]
    assert set(components) == {"database", "dns", "gemini", "safe_browsing", "blocklist", "ml_model", "mail"}
    assert all(item["checked_at"] and isinstance(item["latency_ms"], int) for item in components.values())
    assert components["database"]["state"] == components["dns"]["state"] == "ready"
    assert {components[name]["state"] for name in ("gemini", "safe_browsing", "mail")} == {"not_configured"}
    assert client.post("/api/v1/protection/invented/check").status_code == 422


def test_results_are_kept_for_minutes_and_repeated_on_request(client, monkeypatch):
    asked = []
    monkeypatch.setattr(security, "resolve", lambda host: asked.append(host) or
                        ("unresolved" if host.endswith(".invalid") else "resolved"))
    first = state(client, "dns")
    assert state(client, "dns") == first and len(asked) == 3
    assert recheck(client, "dns")["state"] == "ready" and len(asked) == 6
    answers = [client.post("/api/v1/protection/dns/check").status_code for _ in range(8)]
    assert answers.count(429) == 3, "a person cannot send requests without end"


# --- DNS --------------------------------------------------------------------------

def test_dns_without_the_internet(client, monkeypatch):
    def offline(*_, **__):
        raise socket.gaierror("no network")

    monkeypatch.setattr("app.services.security.socket.getaddrinfo", offline)
    assert (state(client, "dns")["state"], state(client, "dns")["code"]) == ("unavailable", "unreachable")


def test_dns_that_does_not_answer(client, monkeypatch):
    monkeypatch.setattr(security, "resolve", lambda host: "timeout")
    assert (state(client, "dns")["state"], state(client, "dns")["code"]) == ("unavailable", "timeout")


def test_dns_that_invents_answers_is_an_error(client, monkeypatch):
    monkeypatch.setattr(security, "resolve", lambda host: "resolved")
    assert (state(client, "dns")["state"], state(client, "dns")["code"]) == ("error", "dns_invents")


def test_dns_that_leads_everywhere_to_a_private_page_is_an_error(client, monkeypatch):
    """A network with a sign-in page answers every name with its own address."""
    monkeypatch.setattr("app.services.security.socket.getaddrinfo",
                        lambda host, port, **_: [(2, 1, 6, "", ("10.0.0.1", port))])
    assert (state(client, "dns")["state"], state(client, "dns")["code"]) == ("error", "dns_invents")


# --- Gemini -----------------------------------------------------------------------

@pytest.fixture
def google(monkeypatch):
    fake = Google()
    monkeypatch.setenv("GEMINI_API_KEY", KEY)
    monkeypatch.setattr(gemini.httpx, "request", fake)
    monkeypatch.setattr(gemini.time, "sleep", lambda _: None)
    return fake


def test_gemini_is_verified_only_by_a_real_answer(client, google):
    accepted = state(client, "gemini")
    assert (accepted["state"], accepted["model"]) == ("connected", "gemini-helium")
    assert [request["method"] for request in google.requests] == ["GET"], "the panel costs no tokens"
    assert client.post("/api/v1/assistant/diagnostics").json()["ok"] is True
    verified = state(client, "gemini")
    assert verified["state"] == "verified" and verified["verified_at"]


def test_an_old_answer_of_gemini_proves_nothing(client, google, monkeypatch):
    old = datetime.now(timezone.utc) - protection.VERIFIED_FOR - timedelta(minutes=1)
    monkeypatch.setattr(gemini, "_last_generation", gemini.Outcome(old, "gemini-helium", ""))
    assert state(client, "gemini")["state"] == "connected"


@pytest.mark.parametrize(("failure", "shown", "code"), [
    ((400, {"error": {"message": "API key not valid.", "details": [{"reason": "API_KEY_INVALID"}]}}),
     "error", "invalid_key"),
    ((403, {"error": {"code": "permission_denied"}}), "error", "permission_denied"),
    ((429, {"error": {"code": "quota_exceeded"}}), "unavailable", "provider_quota"),
    ((503, {}), "unavailable", "provider_down"),
    ((0, httpx.ConnectError("offline")), "unavailable", "provider_unreachable"),
    ((0, httpx.ReadTimeout("slow")), "unavailable", "timeout"),
])
def test_gemini_failures_have_their_own_state(client, google, failure, shown, code):
    google.failures = [failure]
    result = state(client, "gemini")
    assert (result["state"], result["code"]) == (shown, code)
    assert KEY not in str(result)


def test_a_used_up_limit_is_shown_although_the_key_is_accepted(client, google, monkeypatch):
    monkeypatch.setenv("GEMINI_BACKUP_MODEL", "")
    google.failures = [(429, {"error": {"code": "quota_exceeded"}})]
    client.post("/api/v1/assistant/chat", json={"message": "Що таке DNS?"})
    result = state(client, "gemini")
    assert (result["state"], result["code"]) == ("unavailable", "provider_quota")


def test_a_refused_text_is_no_failure_of_the_connection(client, google, monkeypatch):
    monkeypatch.setenv("GEMINI_BACKUP_MODEL", "")
    client.post("/api/v1/assistant/chat", json={"message": "Що таке DNS?"})
    google.failures = [(400, {"error": {"code": "safety"}})]
    client.post("/api/v1/assistant/chat", json={"message": "..."})
    assert state(client, "gemini")["state"] == "verified"


def test_an_unknown_model_is_an_error(client, google, monkeypatch):
    monkeypatch.setenv("GEMINI_MODEL", "gemini-invented")
    assert state(client, "gemini")["code"] == "model_not_found"


# --- Google Safe Browsing -----------------------------------------------------------

def test_safe_browsing_that_misses_its_own_test_page_is_an_error(client, browsing):
    browsing.dangerous = set()
    result = state(client, "safe_browsing")
    assert (result["state"], result["code"]) == ("error", "test_page_not_listed")
    browsing.dangerous = {"testsafebrowsing.appspot.com/s/phishing.html", "www.google.com/"}
    assert recheck(client, "safe_browsing")["code"] == "unexpected_answer", "everything is dangerous: a broken answer"


@pytest.mark.parametrize(("failure", "shown", "code"), [
    (refusal(400, "INVALID_ARGUMENT", "API_KEY_INVALID"), "error", "invalid_key"),
    (refusal(401, "UNAUTHENTICATED"), "error", "invalid_key"),
    (refusal(403, "PERMISSION_DENIED", "SERVICE_DISABLED"), "error", "api_disabled"),
    (refusal(403, "PERMISSION_DENIED", "API_KEY_SERVICE_BLOCKED"), "error", "permission_denied"),
    (refusal(400, "INVALID_ARGUMENT"), "error", "bad_request"), ((404, None), "error", "bad_request"),
    ((200, {}), "error", "unexpected_answer"), (refusal(429, "RESOURCE_EXHAUSTED"), "unavailable", "limit"),
    ((500, {}), "unavailable", "google_down"), (httpx.ConnectError("offline"), "unavailable", "unreachable"),
    (httpx.ReadTimeout("slow"), "unavailable", "timeout"),
])
def test_safe_browsing_failures_have_their_own_state(client, browsing, failure, shown, code):
    browsing.failure = failure
    result = state(client, "safe_browsing")
    assert (result["state"], result["code"]) == (shown, code)
    assert analyze_url("https://site.com/")["checks"]["safe_browsing"] == "unavailable"


# --- Lists of dangerous domains -------------------------------------------------------

DOMAINS = [f"bad-shop-{number}.example" for number in range(1500)]


@pytest.fixture
def lists(monkeypatch):
    """Two sources whose answers a test can change."""
    answers = {source.url: "\n".join(DOMAINS) for source in threat_lists.SOURCES.values()}
    asked = []

    def stream(method, url, **options):
        asked.append(url)
        answer = answers[url]
        if isinstance(answer, Exception):
            raise answer
        status, content = answer if isinstance(answer, tuple) else (200, answer)
        response = httpx.Response(status, content=content.encode(), request=httpx.Request(method, url))

        class Context:
            def __enter__(self):
                return response

            def __exit__(self, *_):
                return False
        return Context()

    monkeypatch.setenv("BLOCKLIST_UPDATE_HOURS", "6")
    monkeypatch.setattr(threat_lists.httpx, "stream", stream)
    return type("Lists", (), {"answers": answers, "asked": asked})


POLAND, ARMY = (source.url for source in threat_lists.SOURCES.values())


def test_an_empty_list_is_never_called_ready(client, monkeypatch):
    monkeypatch.setenv("BLOCKLIST_SOURCES", "none")
    result = state(client, "blocklist")
    assert (result["state"], result["domains"], result["sources"]) == ("not_configured", 0, [])
    assert analyze_url("https://site.com/")["checks"]["blocklist"] == "empty"


def test_lists_are_downloaded_and_used(client, lists):
    assert state(client, "blocklist")["state"] == "checking"
    lists.answers[POLAND] = "# comment\nBAD-SHOP-1.example.\nbad-shop-1.example\n" + "\n".join(DOMAINS)
    lists.answers[ARMY] = "\n".join(DOMAINS[:1200])
    result = recheck(client, "blocklist")
    assert (result["state"], result["domains"]) == ("ready", 1500), "both lists together, without repetitions"
    assert [(item["name"], item["domains"], item["error"]) for item in result["sources"]] == [
        ("CERT Polska", 1500, ""), ("Phishing Army", 1200, "")], "every domain once"
    assert all(item["current"] and item["updated_at"] and item["homepage"] for item in result["sources"])

    found = analyze_url("https://login.bad-shop-7.example/")
    assert "LOCAL_BLOCKLIST" in {item["code"] for item in found["indicators"]} and found["risk_score"] >= 40
    assert found["checks"]["blocklist"] == "completed"
    assert "LOCAL_BLOCKLIST" not in {item["code"] for item in analyze_url("https://garden.com/")["indicators"]}


def test_a_list_cannot_block_a_whole_genuine_service(lists):
    lists.answers[POLAND] = "\n".join([*DOMAINS, "github.io", "google.com", "vercel.app", "paypal.com", "com", "hubs.ly",
                                       "fake-bank.vercel.app", "notifications.googleapis.com",
                                       "fake-bank.storage.googleapis.com"])
    threat_lists.refresh()
    assert not any(map(threat_lists.is_blocklisted, ("someone.github.io", "docs.google.com", "www.paypal.com", "hubs.ly",
                                                     "notifications.googleapis.com")))
    assert threat_lists.is_blocklisted("fake-bank.vercel.app")
    assert threat_lists.is_blocklisted("fake-bank.storage.googleapis.com"), "strangers keep their files there"


@pytest.mark.parametrize(("kind", "field"), [("email", "body"), ("qr", "content")])
@pytest.mark.parametrize("link", [
    "https://login.bad-shop-7.example/pay", "https://bad-shop-7.example:8443/pay",
    "https://site.com/r?link=https%3A%2F%2Fbad-shop-7.example%2Fpay",
], ids=["subdomain", "port", "redirect"])
def test_links_inside_a_text_are_looked_up(client, lists, monkeypatch, kind, field, link):
    threat_lists.refresh()
    monkeypatch.setattr(security, "_resolve", lambda *_: pytest.fail("a request could tell that the text was read"))
    found = client.post(f"/api/v1/scanner/{kind}", json={field: f"Рахунок за світло: {link}"}).json()
    assert "LOCAL_BLOCKLIST" in {item["code"] for item in found["indicators"]} and found["risk_score"] >= 40


@pytest.mark.parametrize(("kind", "field"), [("url", "url"), ("qr", "content")])
def test_the_scanner_looks_behind_a_redirect(client, lists, kind, field):
    threat_lists.refresh()

    def codes(target: str) -> set[str]:
        found = client.post(f"/api/v1/scanner/{kind}", json={field: f"https://www.google.com/url?q={target}"}).json()
        return {item["code"] for item in found["indicators"]}

    listed = {"REDIRECT_PARAM", "LOCAL_BLOCKLIST"}
    assert codes("https%3A%2F%2Flogin.bad-shop-7.example%2Fpay") == listed
    assert codes("https://site.com/?next=https://bad-shop-7.example:8443/") == listed
    assert codes("https%3A%2F%2Fgarden.com%2F") == codes("https://localhost/") == {"REDIRECT_PARAM"}


@pytest.mark.parametrize(("answer", "error"), [
    ("<!DOCTYPE html>\n" + "<p>Sign in to continue</p>\n" * 2000, "unexpected_content"),
    ("", "unexpected_content"), ("\n".join(DOMAINS[:20]), "unexpected_content"),
    ((410, "Gone"), "refused"), ((302, ""), "refused"),
    (httpx.ConnectError("offline"), "unreachable"), (httpx.ReadTimeout("slow"), "unreachable"),
])
def test_a_bad_answer_never_replaces_a_good_list(client, lists, answer, error):
    threat_lists.refresh()
    lists.answers[POLAND] = answer
    result = recheck(client, "blocklist")
    poland, army = result["sources"]
    assert (poland["domains"], poland["error"], army["error"]) == (1500, error, "")
    assert result["state"] == "ready" and threat_lists.is_blocklisted("bad-shop-3.example")


def test_nothing_was_downloaded_yet_and_the_sources_are_unreachable(client, lists):
    lists.answers.update({POLAND: httpx.ConnectError("x"), ARMY: httpx.ConnectError("x")})
    result = recheck(client, "blocklist")
    assert (result["state"], result["domains"]) == ("unavailable", 0)


def test_an_old_list_is_used_but_called_old(client, lists, monkeypatch):
    threat_lists.refresh()
    later = datetime.now(timezone.utc) + threat_lists.STALE_AFTER + timedelta(hours=1)
    monkeypatch.setattr(threat_lists, "_now", lambda: later)
    result = state(client, "blocklist")
    assert result["state"] == "stale" and not any(item["current"] for item in result["sources"])
    answer = analyze_url("https://bad-shop-7.example/")
    assert answer["checks"]["blocklist"] == "stale" and answer["risk_score"] >= 40


def test_lists_are_refreshed_on_time_and_not_more_often(lists, monkeypatch):
    start = datetime.now(timezone.utc)
    for passed, downloads in ((0, 2), (1, 2), (5.9, 2), (6.1, 4), (7, 4)):
        monkeypatch.setattr(threat_lists, "_now", lambda: start + timedelta(hours=passed))
        threat_lists.refresh()
        assert len(lists.asked) == downloads, passed
    # After a failure the source is asked again soon, but not at once.
    lists.answers[POLAND] = httpx.ConnectError("offline")
    for minutes, downloads in ((0, 6), (5, 6), (11, 7)):
        monkeypatch.setattr(threat_lists, "_now", lambda: start + timedelta(hours=13, minutes=minutes))
        threat_lists.refresh()
        assert len(lists.asked) == downloads, minutes


def test_downloads_can_be_switched_off(lists, monkeypatch):
    monkeypatch.setenv("BLOCKLIST_UPDATE_HOURS", "0")
    threat_lists.refresh()
    monkeypatch.setenv("BLOCKLIST_UPDATE_HOURS", "6")
    monkeypatch.setenv("BLOCKLIST_SOURCES", "cert-polska")
    threat_lists.refresh()
    assert lists.asked == [POLAND]


def test_regular_work_goes_on_after_a_failure(monkeypatch):
    import asyncio
    done = []

    def work():
        done.append(1)
        raise RuntimeError("secret detail")

    async def run():
        task = asyncio.create_task(_regularly(work, 0, 0.01))
        await asyncio.sleep(0.3)
        task.cancel()

    asyncio.run(run())
    assert len(done) > 1
