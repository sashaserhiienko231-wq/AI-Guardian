"""Two people share one server and its token, and never see each other's data."""
from datetime import timedelta
from urllib.parse import parse_qs, urlsplit

import httpx
import pytest
from cryptography.fernet import Fernet
from sqlalchemy import select, text

from app.core.database import SessionLocal
from app.models.models import MailAccount, MailFinding, MailSignIn, ScanHistory, utcnow
from app.services import gmail
from test_mail import PHISHING, letter

OLENA = {"X-Mailbox-Key": "olena-device-" + "o" * 32}
TARAS = {"X-Mailbox-Key": "taras-device-" + "t" * 32}
SHARED_SERVER = "https://guardian.example/api/v1/mail/callback"


# --- Checks and lessons ---------------------------------------------------------

@pytest.fixture
def shared(client, monkeypatch):
    """Both know the token of the server, as friends of its owner would."""
    monkeypatch.setenv("API_PRODUCTION", "true")
    monkeypatch.setenv("API_AUTH_TOKEN", "one-token-for-all-friends-" + "x" * 16)
    del client.headers["X-Mailbox-Key"]
    client.headers["Authorization"] = "Bearer one-token-for-all-friends-" + "x" * 16
    yield client
    with SessionLocal() as db:
        for table in ("scan_history", "learning_progress"):
            db.execute(text(f"DELETE FROM {table}"))
        db.commit()


def test_history_belongs_to_one_person(shared):
    mine = shared.post("/api/v1/scanner/url", headers=OLENA, json={"url": "https://paypal-login7.top/"}).json()
    theirs = shared.post("/api/v1/scanner/url", headers=TARAS, json={"url": "https://garden.com/"}).json()

    for me, own, foreign, site in ((OLENA, mine, theirs, "paypal-login7.top"), (TARAS, theirs, mine, "garden.com")):
        page = shared.get("/api/v1/history", headers=me).json()
        assert page["total"] == 1 and [item["target"] for item in page["items"]] == [site]
        assert shared.get(f"/api/v1/history/{own['id']}", headers=me).status_code == 200
        assert shared.get(f"/api/v1/history/{foreign['id']}", headers=me).status_code == 404
        assert shared.delete(f"/api/v1/history/{foreign['id']}", headers=me).status_code == 404
        assert shared.get("/api/v1/history?q=.", headers=me).json()["total"] == 1
        for kind in ("csv", "json"):
            exported = shared.get(f"/api/v1/history/export?format={kind}", headers=me).text
            assert site in exported and foreign["target"] not in exported

    olena, taras = (shared.get("/api/v1/dashboard/statistics", headers=me).json() for me in (OLENA, TARAS))
    assert (olena["total_scans"], olena["threats_detected"], olena["security_score"]) == (1, 1, 0)
    assert (taras["total_scans"], taras["threats_detected"], taras["security_score"]) == (1, 0, 100)
    assert sum(day["total"] for day in olena["activity"]) == 1

    assert shared.delete("/api/v1/history", headers=OLENA).status_code == 204
    assert shared.get("/api/v1/history", headers=OLENA).json()["total"] == 0
    assert shared.get("/api/v1/history", headers=TARAS).json()["total"] == 1, "the other history is kept"


def test_lessons_belong_to_one_person(shared):
    shared.post("/api/v1/learning/progress", headers=OLENA, json={"completed_lessons": ["phishing"]})
    assert shared.get("/api/v1/learning/progress", headers=TARAS).json()["completed_lessons"] == []
    shared.post("/api/v1/learning/progress", headers=TARAS, json={"completed_lessons": ["passwords"]})
    assert shared.get("/api/v1/learning/progress", headers=OLENA).json()["completed_lessons"] == ["phishing"]


def test_without_a_key_nothing_is_stored_or_shown(shared):
    answer = shared.post("/api/v1/scanner/url", json={"url": "https://paypal-login7.top/"})
    assert answer.status_code == 200 and answer.json()["risk_score"] >= 40, "the check itself still works"
    with SessionLocal() as db:
        assert db.scalars(select(ScanHistory)).all() == []
    for path in ("/history", "/history/export", "/dashboard/statistics", "/learning/progress"):
        assert shared.get(f"/api/v1{path}").status_code == 422
    assert shared.delete("/api/v1/history").status_code == 422


def test_checks_from_before_the_separation_are_shown_to_nobody(shared):
    with SessionLocal() as db:
        db.add(ScanHistory(scan_type="url", risk_score=0, risk_category="UNKNOWN", target="old.example"))
        db.commit()
    for me in (OLENA, TARAS):
        assert shared.get("/api/v1/history", headers=me).json()["total"] == 0
        assert shared.get("/api/v1/dashboard/statistics", headers=me).json()["total_scans"] == 0
        assert "old.example" not in shared.get("/api/v1/history/export", headers=me).text


# --- Mailboxes --------------------------------------------------------------------

class Google:
    """Two Google accounts. Every request is answered for the person of its token."""

    def __init__(self) -> None:
        self.inboxes = {"olena": [], "taras": []}
        self.revoked: list[str] = []
        self.read: list[str] = []
        self.broken: set[str] = set()
        self.before_answer = lambda person, path: None

    def __call__(self, method, url, **kwargs):
        status, payload = self._answer(method, url, kwargs)
        return httpx.Response(status, json=payload, request=httpx.Request(method, url))

    def _answer(self, method, url, kwargs):
        data = kwargs.get("data") or {}
        if url == gmail.TOKEN_URL:
            person = data["code"] if "code" in data else data["refresh_token"].removeprefix("refresh-")
            if f"refresh-{person}" in self.revoked and "code" not in data:
                return 400, {"error": "invalid_grant"}
            return 200, {"access_token": f"access-{person}", "refresh_token": f"refresh-{person}",
                         "expires_in": 3599, "scope": gmail.SCOPE}
        if url == gmail.REVOKE_URL:
            self.revoked.append(data["token"])
            return 200, {}
        person = kwargs["headers"]["Authorization"].removeprefix("Bearer access-")
        path, inbox = url.removeprefix(gmail.API_URL), self.inboxes[person]
        self.read.append(f"{person} {method} {path}")
        self.before_answer(person, path)
        if person in self.broken:
            raise RuntimeError("something nobody expected")
        if path == "/profile":
            return 200, {"emailAddress": f"{person}@gmail.com", "historyId": "1"}
        if path == "/messages":
            return 200, {"messages": [{"id": item["id"]} for item in inbox]}
        if path == "/history":
            return 200, {"historyId": "1", "history": []}
        found = [item for item in inbox if path == f"/messages/{item['id']}"]
        return (200, found[0]) if found else (404, {"error": {"code": 404}})


@pytest.fixture
def google(monkeypatch, client):
    fake = Google()
    for name, value in {"GOOGLE_CLIENT_ID": "client-id", "GOOGLE_CLIENT_SECRET": "client-secret",
                        "MAIL_TOKEN_KEY": Fernet.generate_key().decode()}.items():
        monkeypatch.setenv(name, value)
    monkeypatch.setattr(gmail.httpx, "request", fake)
    fake.inboxes["olena"] = [letter("o1", **PHISHING)]
    fake.inboxes["taras"] = [letter("t1", **PHISHING | {"subject": "Лист Тараса"}), letter("t2", plain="Hello")]
    yield fake
    with SessionLocal() as db:
        for table in ("mail_findings", "mail_accounts", "mail_sign_ins"):
            db.execute(text(f"DELETE FROM {table}"))
        db.commit()


def sign_in(client, me, person):
    url = client.post("/api/v1/mail/connect", headers=me).json()["auth_url"]
    state = parse_qs(urlsplit(url).query)["state"][0]
    return client.get("/api/v1/mail/callback", params={"state": state, "code": person})


def mail(client, me, path="status"):
    return client.get(f"/api/v1/mail/{path}", headers=me).json()


def test_two_accounts_are_connected_and_read_apart(client, google):
    for me, person in ((OLENA, "olena"), (TARAS, "taras")):
        assert f"{person}@gmail.com" in sign_in(client, me, person).text
    for me in (OLENA, TARAS):
        client.post("/api/v1/mail/check", headers=me)

    olena, taras = mail(client, OLENA), mail(client, TARAS)
    assert (olena["email"], olena["checked"], olena["threats"]) == ("olena@gmail.com", 1, 1)
    assert (taras["email"], taras["checked"], taras["threats"]) == ("taras@gmail.com", 2, 1)
    assert "taras" not in str(olena) and "olena" not in str(taras)
    mine, theirs = mail(client, OLENA, "findings")["items"], mail(client, TARAS, "findings")["items"]
    assert [item["subject"] for item in mine] == ["Рахунок заблоковано"]
    assert [item["subject"] for item in theirs] == ["Лист Тараса"]
    assert not [line for line in google.read if line.startswith("olena") and "/t" in line.split("/messages")[-1]]

    foreign = theirs[0]["id"]
    assert client.delete(f"/api/v1/mail/findings/{foreign}", headers=OLENA).status_code == 404
    assert client.post(f"/api/v1/mail/findings/{foreign}/explain", headers=OLENA).status_code == 404
    client.delete("/api/v1/mail/findings", headers=OLENA)
    assert len(mail(client, TARAS, "findings")["items"]) == 1

    with SessionLocal() as db:
        tokens = db.scalars(select(MailAccount.refresh_token)).all()
        assert sorted(map(gmail._decrypt, tokens)) == ["refresh-olena", "refresh-taras"]
        assert "refresh-" not in str(tokens)


@pytest.mark.parametrize("minutes", gmail.INTERVALS)
def test_every_mailbox_has_its_own_interval(client, google, minutes):
    other = next(value for value in gmail.INTERVALS if value != minutes)
    for me, person, interval in ((OLENA, "olena", minutes), (TARAS, "taras", other)):
        sign_in(client, me, person)
        client.post("/api/v1/mail/settings", headers=me, json={"interval_minutes": interval})

    def due_after(passed: int) -> set[str]:
        with SessionLocal() as db:
            for account in db.scalars(select(MailAccount)):
                account.last_check_at = utcnow() - timedelta(minutes=passed)
            db.commit()
            google.read.clear()
            gmail.run_due(db)
        return {line.split()[0] for line in google.read}

    assert ("olena" in due_after(minutes - 1), "olena" in due_after(minutes + 1)) == (False, True)
    assert ("taras" in due_after(other - 1), "taras" in due_after(other + 1)) == (False, True)


def test_trouble_with_one_mailbox_does_not_stop_the_others(client, google, caplog):
    sign_in(client, OLENA, "olena")
    sign_in(client, TARAS, "taras")
    google.broken = {"olena"}
    with SessionLocal() as db:
        assert gmail.run_due(db) == 1
    assert mail(client, OLENA)["last_error"] == "check_failed", "it must not look like a clean mailbox"
    assert mail(client, TARAS)["last_error"] == "" and mail(client, TARAS)["threats"] == 1
    assert "something nobody expected" not in caplog.text

    google.broken = set()
    google.revoked = ["refresh-olena"]
    with SessionLocal() as db:
        for account in db.scalars(select(MailAccount)):
            account.last_check_at = None
        db.commit()
        gmail._access_tokens.clear()
        assert gmail.run_due(db) == 1
    assert mail(client, OLENA)["access"] == "expired" and mail(client, TARAS)["access"] == "active"


def test_disconnecting_stops_only_the_own_check(client, google):
    sign_in(client, OLENA, "olena")
    sign_in(client, TARAS, "taras")
    assert client.post("/api/v1/mail/disconnect", headers=OLENA).json() == {"revoked": True}
    assert google.revoked == ["refresh-olena"]
    google.read.clear()
    with SessionLocal() as db:
        assert gmail.run_due(db) == 1
        assert [account.email for account in db.scalars(select(MailAccount))] == ["taras@gmail.com"]
    assert {line.split()[0] for line in google.read} == {"taras"}
    assert mail(client, OLENA)["connected"] is False


def test_disconnecting_during_a_check_leaves_nothing(client, google):
    sign_in(client, OLENA, "olena")

    def disconnect(person, path):
        if path == "/messages/o1":
            google.before_answer = lambda *_: None
            assert client.post("/api/v1/mail/disconnect", headers=OLENA).status_code == 200

    google.before_answer = disconnect
    answer = client.post("/api/v1/mail/check", headers=OLENA)
    assert answer.status_code == 404 and answer.json()["code"] == "not_connected"
    with SessionLocal() as db:
        assert not db.scalars(select(MailAccount)).all() and not db.scalars(select(MailFinding)).all()


def test_another_account_on_the_same_device_starts_from_nothing(client, google):
    sign_in(client, OLENA, "olena")
    client.post("/api/v1/mail/check", headers=OLENA)
    client.post("/api/v1/mail/settings", headers=OLENA, json={"ai_consent": True})
    sign_in(client, OLENA, "taras")
    state = mail(client, OLENA)
    assert (state["email"], state["checked"], state["ai_consent"]) == ("taras@gmail.com", 0, False)
    assert mail(client, OLENA, "findings")["items"] == []
    assert google.revoked == ["refresh-olena"], "the access to the former mailbox ends"


# --- A link to the sign-in sent to another person -----------------------------------

@pytest.fixture
def public(client, google, monkeypatch):
    monkeypatch.setenv("GOOGLE_REDIRECT_URI", SHARED_SERVER)
    return client


def number_on(page) -> str:
    return page.text.split("Код: ")[1][:6]


def test_a_shared_server_connects_only_with_the_code_from_the_browser(public, google):
    # Taras starts the sign-in and sends the link to Olena, who agrees at Google.
    page = sign_in(public, TARAS, "olena")
    state = mail(public, TARAS)
    assert state["connected"] is False and state["confirm"] is True
    assert "olena" not in str(state), "not even the address is told"
    assert public.post("/api/v1/mail/check", headers=TARAS).status_code == 404

    number = number_on(page)
    wrong = f"{(int(number) + 1) % 10 ** 6:06}"
    assert public.post("/api/v1/mail/confirm", headers=OLENA, json={"code": number}).status_code == 400
    codes = [public.post("/api/v1/mail/confirm", headers=TARAS, json={"code": wrong}).json()["code"]
             for _ in range(gmail.CODE_ATTEMPTS)]
    assert codes == ["wrong_code"] * 4 + ["sign_in_expired"]
    assert public.post("/api/v1/mail/confirm", headers=TARAS, json={"code": number}).status_code == 400
    assert google.revoked == ["refresh-olena"] and mail(public, TARAS)["confirm"] is False


def test_the_right_code_connects_the_own_mailbox_once(public, google):
    number = number_on(sign_in(public, OLENA, "olena"))
    with SessionLocal() as db:
        row = db.scalar(select(MailSignIn))
        assert number not in str((row.code, row.state)) and "refresh-olena" not in row.refresh_token
    state = public.post("/api/v1/mail/confirm", headers=OLENA, json={"code": number}).json()
    assert state["connected"] and state["email"] == "olena@gmail.com" and state["confirm"] is False
    assert public.post("/api/v1/mail/confirm", headers=OLENA, json={"code": number}).status_code == 400
    assert public.post("/api/v1/mail/confirm", headers=OLENA, json={"code": "12"}).status_code == 422


def test_an_unconfirmed_permission_ends_by_itself(public, google):
    number = number_on(sign_in(public, OLENA, "olena"))
    with SessionLocal() as db:
        db.scalar(select(MailSignIn)).created_at = utcnow() - timedelta(minutes=11)
        db.commit()
    assert mail(public, OLENA)["confirm"] is False
    assert public.post("/api/v1/mail/confirm", headers=OLENA, json={"code": number}).status_code == 400
    with SessionLocal() as db:
        gmail.run_due(db)
        assert db.scalar(select(MailSignIn)) is None
    assert google.revoked == ["refresh-olena"]
