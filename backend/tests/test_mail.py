"""Gmail: the sign-in, reading without changes, verdicts and what is stored."""
import base64
import json
import re
import time
from datetime import timedelta
from types import SimpleNamespace
from urllib.parse import parse_qs, urlsplit

import httpx
import jwt
import pytest
from cryptography.fernet import Fernet
from cryptography.hazmat.primitives.asymmetric import rsa
from sqlalchemy import select, text

from app.core.database import SessionLocal
from app.models.models import MailAccount, MailFinding, MailSignIn, utcnow
from app.services import gemini, gmail
from app.services.mail_message import analyze_message, for_assistant, parse_message

KEY = {"X-Mailbox-Key": "device-one-" + "a" * 32}
OTHER = {"X-Mailbox-Key": "device-two-" + "b" * 32}
PASS = "mx.google.com; dkim=pass header.i=@x; spf=pass; dmarc=pass (p=REJECT)"
FAIL = "mx.google.com; dkim=fail; spf=softfail; dmarc=fail"
SECRET_TEXT = "Ваш пароль недійсний, терміново підтвердіть його"


def encoded(content: str) -> str:
    return base64.urlsafe_b64encode(content.encode()).decode().rstrip("=")


def letter(identifier="m1", sender="Anna <anna@example.com>", subject="Hi", plain="", html="", files=(),
           authentication=PASS, **headers) -> dict:
    parts = [{"mimeType": f"text/{kind}", "filename": "", "body": {"data": encoded(content)}}
             for kind, content in (("plain", plain), ("html", html)) if content]
    parts += [{"mimeType": "application/octet-stream", "filename": name, "body": {"attachmentId": "a1"}}
              for name in files]
    named = {"From": sender, "Subject": subject, "Authentication-Results": authentication,
             **{key.replace("_", "-"): value for key, value in headers.items()}}
    return {"id": identifier, "internalDate": "1798300000000", "labelIds": ["INBOX", "UNREAD"],
            "payload": {"mimeType": "multipart/mixed", "parts": parts,
                        "headers": [{"name": name, "value": value} for name, value in named.items()]}}


PHISHING = dict(
    sender="ПриватБанк <security@privat24-bonus.xyz>", subject="Рахунок заблоковано", authentication=FAIL,
    html=f'<p>{SECRET_TEXT}: <a href="https://privat24-bonus.xyz/login?id=77">https://privatbank.ua</a></p>')


SIGN_IN_LINK = ('<a href="https://accounts.google.com/AccountChooser?continue=https://classroom.google.com/c/1'
                '&Email=anna@example.com">Open</a>')
OWN_REDIRECT = '<a href="https://team.example/r?link=https://social.example/team">Open</a>'


def nested_redirect(last: str) -> str:
    """team.example leads to social.example, which leads to the last site."""
    return ('<a href="https://team.example/r?link=https%3A%2F%2Fsocial.example%2Fin%3Fback%3D'
            f'https%253A%252F%252F{last}%252Fa&id=1">Open</a>')


def codes(message: dict) -> set[str]:
    return {item["code"] for item in analyze_message(parse_message(message))["indicators"]}


def score(message: dict) -> int:
    return analyze_message(parse_message(message))["risk_score"]


class Google:
    """Answers like accounts.google.com and gmail.googleapis.com."""

    def __init__(self) -> None:
        self.calls: list[tuple[str, str, dict]] = []
        self.inbox: list[dict] = []
        self.email = "olena@gmail.com"
        self.scope = gmail.SCOPE
        self.failure: tuple[str, int, dict] | None = None

    def __call__(self, method, url, **kwargs):
        self.calls.append((method, url, kwargs))
        status, payload = self._answer(method, url, kwargs)
        return httpx.Response(status, json=payload, request=httpx.Request(method, url))

    def _answer(self, method, url, kwargs):
        if self.failure and self.failure[0] in url:
            return self.failure[1:]
        if url == gmail.TOKEN_URL:
            return 200, {"access_token": "access-1", "refresh_token": "refresh-1", "expires_in": 3599,
                         "scope": self.scope}
        if url == gmail.REVOKE_URL:
            return 200, {}
        path = url.removeprefix(gmail.API_URL)
        if path == "/profile":
            return 200, {"emailAddress": self.email, "historyId": str(1000 + len(self.inbox))}
        if path == "/messages":
            return 200, {"messages": [{"id": item["id"]} for item in reversed(self.inbox)]}
        if path == "/history":
            start = int(kwargs["params"]["startHistoryId"]) - 1000
            return 200, {"historyId": str(1000 + len(self.inbox)), "history": [
                {"id": str(1001 + index), "messagesAdded": [{"message": {"id": item["id"], "labelIds": ["INBOX"]}}]}
                for index, item in enumerate(self.inbox) if index >= start]}
        if path == "/watch":
            return 200, {"historyId": "1", "expiration": str(int((time.time() + 7 * 86400) * 1000))}
        found = [item for item in self.inbox if path == f"/messages/{item['id']}"]
        return (200, found[0]) if found else (404, {"error": {"code": 404}})

    def paths(self) -> list[str]:
        return [f"{method} {url}" for method, url, _ in self.calls]


@pytest.fixture
def google(monkeypatch, client):
    fake = Google()
    for name, value in {"GOOGLE_CLIENT_ID": "client-id", "GOOGLE_CLIENT_SECRET": "client-secret",
                        "MAIL_TOKEN_KEY": Fernet.generate_key().decode()}.items():
        monkeypatch.setenv(name, value)
    monkeypatch.setattr(gmail.httpx, "request", fake)
    yield fake
    with SessionLocal() as db:
        for table in ("mail_findings", "mail_accounts", "mail_sign_ins"):
            db.execute(text(f"DELETE FROM {table}"))
        db.commit()


def connect(client, headers=KEY, **answer):
    url = client.post("/api/v1/mail/connect", headers=headers).json()["auth_url"]
    query = {name: values[0] for name, values in parse_qs(urlsplit(url).query).items()}
    answer = {"state": query["state"], "code": "code-1"} | answer
    return query, client.get("/api/v1/mail/callback", params=answer)


# --- Sign-in ---------------------------------------------------------------------

def test_without_settings_the_server_says_what_is_missing(client):
    state = client.get("/api/v1/mail/status", headers=KEY).json()
    assert state["configured"] is False and state["connected"] is False
    assert state["missing"] == ["GOOGLE_CLIENT_ID", "GOOGLE_CLIENT_SECRET", "MAIL_TOKEN_KEY"]
    refused = client.post("/api/v1/mail/connect", headers=KEY)
    assert refused.status_code == 503 and refused.json()["code"] == "not_configured"


def test_sign_in_asks_only_for_reading(client, google):
    query, page = connect(client)
    assert query["scope"] == "https://www.googleapis.com/auth/gmail.readonly"
    assert query["access_type"] == "offline" and query["code_challenge_method"] == "S256"
    assert "client-secret" not in str(query)
    assert page.status_code == 200 and "olena@gmail.com" in page.text
    assert "code-1" not in page.text and "refresh-1" not in page.text
    exchange = next(kwargs["data"] for _, url, kwargs in google.calls if url == gmail.TOKEN_URL)
    assert exchange["code"] == "code-1" and len(exchange["code_verifier"]) >= 43

    state = client.get("/api/v1/mail/status", headers=KEY).json()
    assert state["connected"] and state["email"] == "olena@gmail.com" and state["access"] == "active"


def test_the_token_is_stored_encrypted(client, google):
    connect(client)
    with SessionLocal() as db:
        rows = [str(tuple(row)) for table in ("mail_accounts", "mail_sign_ins")
                for row in db.execute(text(f"SELECT * FROM {table}"))]
        assert rows and "refresh-1" not in str(rows) and KEY["X-Mailbox-Key"] not in str(rows)
        assert gmail._decrypt(db.scalar(select(MailAccount.refresh_token))) == "refresh-1"


def test_a_sign_in_works_once_and_not_for_long(client, google):
    query, _ = connect(client)
    again = client.get("/api/v1/mail/callback", params={"state": query["state"], "code": "code-2"})
    assert again.status_code == 400 and "застаріло" in again.text
    assert client.get("/api/v1/mail/callback", params={"state": "invented", "code": "x"}).status_code == 400

    client.post("/api/v1/mail/connect", headers=OTHER)
    with SessionLocal() as db:
        db.scalar(select(MailSignIn)).created_at = utcnow() - timedelta(minutes=11)
        db.commit()
    url = client.post("/api/v1/mail/connect", headers=KEY).json()["auth_url"]
    with SessionLocal() as db:
        assert len(db.scalars(select(MailSignIn)).all()) == 1, "the old one is removed"
        db.scalar(select(MailSignIn)).created_at = utcnow() - timedelta(minutes=11)
        db.commit()
    state = parse_qs(urlsplit(url).query)["state"][0]
    assert client.get("/api/v1/mail/callback", params={"state": state, "code": "x"}).status_code == 400


def test_refusing_the_permission_is_explained(client, google):
    assert "скасували" in connect(client, code="")[1].text
    google.scope = "openid"
    _, page = connect(client)
    assert page.status_code == 409 and "дозволу" in page.text
    assert client.get("/api/v1/mail/status", headers=KEY).json()["connected"] is False


# --- Checking ----------------------------------------------------------------------

def test_new_mail_is_found_once_and_nothing_is_changed(client, google):
    google.inbox = [letter("m1", plain="See you on Monday"), letter("m2", **PHISHING)]
    connect(client)
    first = client.post("/api/v1/mail/check", headers=KEY).json()
    assert (first["checked"], first["found"], first["threats"]) == (2, 1, 1)
    assert client.post("/api/v1/mail/check", headers=KEY).json()["checked"] == 2

    google.inbox += [letter("m3", plain="Lunch?"), letter("m4", **PHISHING)]
    third = client.post("/api/v1/mail/check", headers=KEY).json()
    assert (third["checked"], third["found"], third["threats"]) == (4, 1, 2)
    assert third["last_error"] == "" and third["last_check_at"]
    changed = [path for path in google.paths() if not path.startswith("GET") and "oauth2" not in path]
    assert changed == [], "the mailbox is only read"
    assert not any("attachments" in path or "privat24" in path for path in google.paths())


@pytest.mark.parametrize("subject", ["=?utf-7?q?Bank+2AA-?=", "=?utf-8?q?Bank=00?=", "=?utf-8\x00?q?Bank?="])
def test_a_forged_subject_cannot_stop_the_check(client, google, subject):
    """No database stores such characters, so one letter would have ended the protection."""
    connect(client)
    google.inbox = [letter("m1", **PHISHING | {"subject": subject, "sender": subject + " <a@evil.top>"})]
    assert client.post("/api/v1/mail/check", headers=KEY).status_code == 200
    item, = client.get("/api/v1/mail/findings", headers=KEY).json()["items"]
    for value in (item["subject"], item["sender"]):
        assert "Bank" in value and "\x00" not in value and value.encode()


def test_the_text_of_a_message_is_not_stored(client, google, caplog):
    google.inbox = [letter(**PHISHING)]
    connect(client)
    client.post("/api/v1/mail/check", headers=KEY)
    item = client.get("/api/v1/mail/findings", headers=KEY).json()["items"][0]
    assert item["subject"] == "Рахунок заблоковано" and item["risk_score"] >= 40
    assert item["links"] == ["privat24-bonus.xyz"], "domains only"
    with SessionLocal() as db:
        stored = str([tuple(row) for row in db.execute(text("SELECT * FROM mail_findings"))])
    assert SECRET_TEXT not in stored and "id=77" not in stored
    assert SECRET_TEXT not in caplog.text


def test_a_long_absence_is_read_in_portions(client, google, monkeypatch):
    connect(client)
    client.post("/api/v1/mail/check", headers=KEY)
    monkeypatch.setattr(gmail, "MESSAGES_PER_CHECK", 2)
    google.inbox = [letter(f"n{number}", plain="Hello") for number in range(5)]
    counts = [client.post("/api/v1/mail/check", headers=KEY).json()["checked"] for _ in range(4)]
    assert counts == [2, 4, 5, 5]


def test_an_expired_history_falls_back_to_the_newest_messages(client, google):
    connect(client)
    client.post("/api/v1/mail/check", headers=KEY)
    google.inbox = [letter("m1", **PHISHING)]
    google.failure = ("/history", 404, {"error": {"code": 404}})
    assert client.post("/api/v1/mail/check", headers=KEY).json()["found"] == 1


@pytest.mark.parametrize(("failure", "code"), [
    ((gmail.TOKEN_URL, 400, {"error": "invalid_grant"}), "access_expired"),
    ((gmail.TOKEN_URL, 401, {"error": "invalid_client"}), "wrong_client"),
    (("/messages", 429, {"error": {}}), "google_limit"),
    (("/messages", 403, {"error": {"errors": [{"reason": "accessNotConfigured"}]}}), "api_disabled"),
    (("/messages", 500, {}), "google_unreachable"),
])
def test_failures_are_named_and_never_look_like_a_clean_mailbox(client, google, failure, code):
    google.inbox = [letter()]
    connect(client)
    google.failure = failure
    answer = client.post("/api/v1/mail/check", headers=KEY)
    assert answer.status_code >= 400 and answer.json()["code"] == code
    state = client.get("/api/v1/mail/status", headers=KEY).json()
    assert state["last_error"] == code and state["checked"] == 0
    assert state["access"] == ("expired" if code == "access_expired" else "active")


def test_regular_check_respects_the_settings(client, google):
    google.inbox = [letter(**PHISHING)]
    connect(client)
    with SessionLocal() as db:
        assert gmail.run_due(db) == 1
        assert gmail.run_due(db) == 0, "the interval has not passed"
        db.scalar(select(MailAccount)).last_check_at = utcnow() - timedelta(minutes=16)
        db.commit()
        assert gmail.run_due(db) == 1
    changed = client.post("/api/v1/mail/settings", headers=KEY,
                          json={"auto_check": False, "interval_minutes": 60}).json()
    assert changed["auto_check"] is False and changed["interval_minutes"] == 60
    with SessionLocal() as db:
        db.scalar(select(MailAccount)).last_check_at = None
        db.commit()
        assert gmail.run_due(db) == 0
    assert client.post("/api/v1/mail/settings", headers=KEY, json={"interval_minutes": 1}).status_code == 422


def test_an_abandoned_mailbox_is_forgotten(client, google):
    connect(client)
    with SessionLocal() as db:
        db.scalar(select(MailAccount)).seen_at = utcnow() - timedelta(days=91)
        db.commit()
        gmail.run_due(db)
        assert db.scalar(select(MailAccount)) is None
    assert f"POST {gmail.REVOKE_URL}" in google.paths()


# --- Separate devices and disconnecting ----------------------------------------------

def test_devices_do_not_see_each_other(client, google):
    google.inbox = [letter(**PHISHING)]
    connect(client)
    client.post("/api/v1/mail/check", headers=KEY)
    finding = client.get("/api/v1/mail/findings", headers=KEY).json()["items"][0]["id"]
    assert client.get("/api/v1/mail/status", headers=OTHER).json()["connected"] is False
    assert client.get("/api/v1/mail/findings", headers=OTHER).status_code == 404
    connect(client, OTHER)
    assert client.get("/api/v1/mail/findings", headers=OTHER).json()["items"] == []
    assert client.delete(f"/api/v1/mail/findings/{finding}", headers=OTHER).status_code == 404
    del client.headers["X-Mailbox-Key"]
    assert client.get("/api/v1/mail/status").status_code == 422, "a key is required"


def test_disconnecting_revokes_the_access_and_deletes_everything(client, google):
    google.inbox = [letter(**PHISHING)]
    connect(client)
    client.post("/api/v1/mail/check", headers=KEY)
    connect(client, OTHER)
    # Google would end the access of the second device as well.
    assert client.post("/api/v1/mail/disconnect", headers=OTHER).json() == {"revoked": False}
    assert client.post("/api/v1/mail/disconnect", headers=KEY).json() == {"revoked": True}
    assert google.calls[-1][2]["data"] == {"token": "refresh-1"}
    with SessionLocal() as db:
        assert not db.scalars(select(MailAccount)).all() and not db.scalars(select(MailFinding)).all()


def test_findings_can_be_deleted(client, google):
    google.inbox = [letter("m1", **PHISHING), letter("m2", **PHISHING)]
    connect(client)
    client.post("/api/v1/mail/check", headers=KEY)
    items = client.get("/api/v1/mail/findings", headers=KEY).json()["items"]
    assert client.delete(f"/api/v1/mail/findings/{items[0]['id']}", headers=KEY).status_code == 204
    assert len(client.get("/api/v1/mail/findings", headers=KEY).json()["items"]) == 1
    assert client.delete("/api/v1/mail/findings", headers=KEY).status_code == 204
    assert client.get("/api/v1/mail/findings", headers=KEY).json()["items"] == []


# --- Verdicts --------------------------------------------------------------------------

def test_a_forged_bank_letter_is_a_threat():
    message = letter(**PHISHING)
    assert {"SENDER_BRAND_MISMATCH", "LINK_TEXT_MISMATCH", "DANGEROUS_LINK", "DMARC_FAIL",
            "CREDENTIAL_REQUEST", "URGENT_LANGUAGE"} <= codes(message)
    assert score(message) >= 85


@pytest.mark.parametrize("message", [
    letter(sender="Google <no-reply@accounts.google.com>", subject="Security alert",
           html='Verify your password <a href="https://accounts.google.com/x">here</a>'),
    letter(sender="ПриватБанк <info@privatbank.ua>", subject="Рахунок", plain="Оплата рахунку, код підтвердження"),
    letter(sender="Anna <anna@example.com>", plain="Зустріч о 10:00"),
    # Services of one owner send people from the sign-in page to the page they need.
    letter(sender="Class <no-reply@classroom.google.com>", subject="Нове завдання", html=SIGN_IN_LINK),
    letter(sender="Tracker <news@team.example>",
           html='<a href="https://web.prod-east.frontend.public.files.example/a">Open</a>'),
    # A mailing service counts clicks: the shown address is the sender's own.
    letter(sender="Shop <hello@news.shop.example>", html='<a href="https://e.mailer.example/c/1">https://shop.example</a>'),
    # The sender's own site counts clicks, or its link names a picture of another site.
    letter(sender="Team <hello@team.example>", html=OWN_REDIRECT),
    letter(sender="Team <hello@team.example>", html=nested_redirect("news.team.example")),
    letter(sender="Shop <a@mail.shop.example>",
           html='<a href="https://www.shop.example/p?banner=https%3A%2F%2Fpictures.example%2F1.jpg&id=2">Open</a>'),
    letter(sender="Ubisoft <no-reply@account.ubisoft.com>", subject="Верифікація", plain="Ваш security code: 123456. Пароль"),
])
def test_genuine_mail_is_not_reported(message):
    assert score(message) < gmail.MINIMUM_RISK


@pytest.mark.parametrize(("sign", "message"), [
    # Another site at the end of the way, also when it is hidden behind a second redirect.
    ("SUSPICIOUS_LINK", letter(html='<a href="https://shop.example/?next=https://other.example/">Open</a>')),
    ("SUSPICIOUS_LINK", letter(html='<a href="https://shop.example/?a=https://shop.example/&b=https://other.example/">Open</a>')),
    ("SUSPICIOUS_LINK", letter(
        html='<a href="https://shop.example/?next=https%3A%2F%2Fshop.example%2F%3Fu%3Dhttps%253A%252F%252Fother.example">Open</a>')),
    # Browsers read the backslash as the end of the site name.
    ("SUSPICIOUS_LINK", letter(html='<a href="https://shop.example/?next=https://other.example\\.shop.example/">Open</a>')),
    # Other weak signs of a link still count in confirmed mail.
    ("SUSPICIOUS_LINK", letter(html='<a href="https://bit.ly/abc">Open</a>')),
    ("SUSPICIOUS_LINK", letter(html='<a href="https://shop.example/setup.exe">Open</a>')),
    # The sender's own site leads to an address that is suspicious itself.
    ("SUSPICIOUS_LINK", letter(sender="Team <hello@team.example>",
                               html='<a href="https://team.example/r?link=https://bit.ly/abc">Open</a>')),
    ("SUSPICIOUS_LINK", letter(sender="Team <hello@team.example>",
                               html='<a href="https://team.example/r?link=https://paypal-login.top/">Open</a>')),
    ("SUSPICIOUS_LINK", letter(sender="Team <hello@team.example>", html=nested_redirect("other.example"))),
    # The mail service or a big platform confirms only itself: the link comes from its user.
    ("SUSPICIOUS_LINK", letter(sender="Anna <anna@gmail.com>",
                               html='<a href="https://gmail.com/r?link=https://other.example/">Open</a>')),
    ("SUSPICIOUS_LINK", letter(sender="Docs <comments-noreply@docs.google.com>",
                               html='<a href="https://www.google.com/url?q=https://other.example/">Open</a>')),
    ("SENDER_BRAND_MISMATCH", letter(sender="Ubisoft <help@ubisoft-login.com>", plain="Hello")),
    # The sender is not confirmed.
    ("SUSPICIOUS_LINK", letter(sender="Team <hello@team.example>", html=OWN_REDIRECT, authentication=FAIL)),
    ("SUSPICIOUS_LINK", letter(sender="Class <no-reply@classroom.google.com>", html=SIGN_IN_LINK, authentication=FAIL)),
    ("LINK_TEXT_MISMATCH", letter(sender="Shop <hello@shop.example>", authentication=FAIL,
                                  html='<a href="https://e.mailer.example/c/1">https://shop.example</a>')),
    # A foreign address is shown, or the address of a mail service that anybody can use.
    ("LINK_TEXT_MISMATCH", letter(sender="Shop <hello@shop.example>",
                                  html='<a href="https://shop.example/c/1">https://bank.example</a>')),
    ("LINK_TEXT_MISMATCH", letter(sender="Anna <anna@gmail.com>",
                                  html='<a href="https://other.example/">https://gmail.com</a>')),
])
def test_confirmed_mail_cannot_hide_where_a_link_leads(sign, message):
    assert sign in codes(message) and score(message) >= gmail.MINIMUM_RISK


def test_words_alone_are_not_a_threat():
    shop = letter(sender="Shop <info@shop.example>", subject="Payment confirmed",
                  html='Invoice, payment, urgent prize, password <a href="https://click.mailer.example/1">Open</a>')
    assert gmail.MINIMUM_RISK <= score(shop) < gmail.THREAT_RISK
    # A forwarded message often loses its signature; this is also only one kind of sign.
    assert score(letter(plain="Photos", authentication=FAIL)) < gmail.THREAT_RISK


def test_attachments_are_judged_by_their_names():
    assert "ATTACHMENT_RISK" in codes(letter(files=["invoice.pdf.exe"]))
    assert "ATTACHMENT_RISK" in codes(letter(files=["Оплата.HTML"]))
    assert "ATTACHMENT_RISK" not in codes(letter(files=["report.pdf", "photo.jpg"]))


def test_forged_results_of_authentication_are_ignored():
    message = letter(**{**PHISHING, "sender": "PayPal <x@paypal.com>"})
    message["payload"]["headers"].append({"name": "Authentication-Results", "value": PASS})
    assert "DMARC_FAIL" in codes(message)
    message["payload"]["headers"][2]["value"] = "mx.evil.net; dmarc=pass"
    message["payload"]["headers"].pop()
    assert parse_message(message).headers.get("authentication-results") is None


def test_threat_lists_are_used_without_contacting_the_site(monkeypatch):
    from app.services import security
    monkeypatch.setattr(security, "is_blocklisted", lambda *hosts: "calm-garden.example" in hosts)
    monkeypatch.setattr(security, "_resolve", lambda *_: pytest.fail("no DNS request for mail"))
    for html in (
        '<a href="https://calm-garden.example/a">Open</a>',
        '<a href="https://calm-garden.example:8443/a">Open</a>',
        '<a href="https://example.com/r?link=https%3A%2F%2Fcalm-garden.example%2Fa">Open</a>',
        nested_redirect("calm-garden.example"),
    ):
        message = letter(html=html)
        assert "LOCAL_BLOCKLIST" in codes(message) and score(message) >= gmail.THREAT_RISK


def test_hidden_second_version_of_the_text_is_checked():
    message = letter(plain="Hello", html="<style>p{}</style><p>Надішліть код із СМС</p>")
    assert "CREDENTIAL_REQUEST" in codes(message)
    assert "p{}" not in parse_message(message).text


def test_broken_messages_do_not_stop_the_check():
    assert parse_message({"id": "x"}).text == ""
    message = letter(html='<a href="https://[broken">https://a.com</a><a href="https://ok.com')
    message["payload"]["parts"][0]["body"]["data"] += "!"
    analyze_message(parse_message(message))


# --- Gemini --------------------------------------------------------------------------------

REPORT = {"summary": "Шахрайський лист.", "risk_level": "high", "signs": ["Підроблений домен"],
          "sender_analysis": "Не банк.", "links_analysis": "Чужий домен.", "reasoning": "Кілька ознак.",
          "recommendations": ["Видаліть лист."]}


@pytest.fixture
def assistant(monkeypatch):
    questions = []

    def generate(steps, **options):
        questions.append(steps[0]["content"][0]["text"])
        assert options["schema"] is gmail.AI_SCHEMA
        return SimpleNamespace(text=json.dumps(REPORT), model="gemini-helium")

    monkeypatch.setenv("GEMINI_API_KEY", "key")
    monkeypatch.setattr(gemini, "generate", generate)
    return questions


def test_gemini_gets_mail_only_with_consent(client, google, assistant):
    google.inbox = [letter("m1", **PHISHING)]
    connect(client)
    client.post("/api/v1/mail/check", headers=KEY)
    finding = client.get("/api/v1/mail/findings", headers=KEY).json()["items"][0]
    refused = client.post(f"/api/v1/mail/findings/{finding['id']}/explain", headers=KEY)
    assert refused.status_code == 403 and refused.json()["code"] == "consent_missing"
    assert assistant == [] and finding["ai_report"] is None

    client.post("/api/v1/mail/settings", headers=KEY, json={"ai_consent": True})
    explained = client.post(f"/api/v1/mail/findings/{finding['id']}/explain", headers=KEY).json()
    assert explained["ai_report"] == REPORT | {"model": "gemini-helium"}

    google.inbox += [letter("m2", plain="Hello"), letter("m3", **PHISHING)]
    client.post("/api/v1/mail/check", headers=KEY)
    assert len(assistant) == 2, "ordinary mail is never sent to Gemini"

    client.post("/api/v1/mail/settings", headers=KEY, json={"ai_consent": False})
    assert all(item["ai_report"] is None for item in client.get("/api/v1/mail/findings", headers=KEY).json()["items"])


def test_gemini_does_not_see_personal_parts():
    message = parse_message(letter(
        sender="Bank <a@b.com>", plain="Olena olena.k@gmail.com, code 12 34 56, card 4111 1111 1111 1111, "
                                       "https://b.com/reset?token=abc"))
    sent = for_assistant(message)
    assert not re.search(r"olena\.k|4111|34 56|token|reset", sent)
    assert "https://b.com/…" in sent and "dmarc=pass" in sent


def test_a_failure_of_gemini_does_not_lose_the_finding(client, google, monkeypatch):
    def fail(*_, **__):
        raise gemini.AssistantError("no", "provider_quota", 503, "Quota")
    monkeypatch.setenv("GEMINI_API_KEY", "key")
    monkeypatch.setattr(gemini, "generate", fail)
    google.inbox = [letter(**PHISHING)]
    connect(client)
    client.post("/api/v1/mail/settings", headers=KEY, json={"ai_consent": True})
    assert client.post("/api/v1/mail/check", headers=KEY).json()["found"] == 1
    finding = client.get("/api/v1/mail/findings", headers=KEY).json()["items"][0]["id"]
    answer = client.post(f"/api/v1/mail/findings/{finding}/explain", headers=KEY)
    assert answer.status_code == 503
    assert answer.json() == {"detail": "no", "code": "provider_quota", "provider_message": "Quota"}


@pytest.mark.parametrize("event", ["the request is cut off", "the finding is deleted", "the mailbox is disconnected"])
def test_findings_are_stored_before_gemini_is_asked(client, google, monkeypatch, event):
    """Its answer can take longer than the hosting service allows for a request."""
    stored = []

    def generate(*_, **__):
        items = client.get("/api/v1/mail/findings", headers=KEY).json()["items"]
        state = client.get("/api/v1/mail/status", headers=KEY).json()
        stored.append((len(items), state["checked"], state["last_check_at"] is not None))
        if event == "the request is cut off":
            raise SystemExit
        client.delete("/api/v1/mail/findings", headers=KEY) if event == "the finding is deleted" else client.post(
            "/api/v1/mail/disconnect", headers=KEY)
        return SimpleNamespace(text=json.dumps(REPORT), model="gemini-helium")

    monkeypatch.setenv("GEMINI_API_KEY", "key")
    monkeypatch.setattr(gemini, "generate", generate)
    google.inbox = [letter(**PHISHING)]
    connect(client)
    client.post("/api/v1/mail/settings", headers=KEY, json={"ai_consent": True})
    if event == "the request is cut off":
        with SessionLocal() as db, pytest.raises(SystemExit):
            gmail.check_mailbox(db, db.scalar(select(MailAccount)))
        assert client.get("/api/v1/mail/status", headers=KEY).json()["threats"] == 1
    else:
        answer = client.post("/api/v1/mail/check", headers=KEY)
        assert answer.status_code == 200 and answer.json()["connected"] == (event == "the finding is deleted")
    assert stored == [(1, 1, True)]


def test_a_long_check_does_not_start_another_explanation(client, google, assistant, monkeypatch):
    google.inbox = [letter(f"m{number}", **PHISHING) for number in range(4)]
    connect(client)
    client.post("/api/v1/mail/settings", headers=KEY, json={"ai_consent": True})
    monkeypatch.setattr(gmail, "AI_REPORTS_SECONDS", -1)
    assert client.post("/api/v1/mail/check", headers=KEY).json()["found"] == 4 and assistant == []


def test_three_findings_of_a_check_are_explained(client, google, assistant):
    google.inbox = [letter(f"m{number}", **PHISHING) for number in range(4)]
    connect(client)
    client.post("/api/v1/mail/settings", headers=KEY, json={"ai_consent": True})
    client.post("/api/v1/mail/check", headers=KEY)
    items = client.get("/api/v1/mail/findings", headers=KEY).json()["items"]
    assert len(assistant) == sum(item["ai_report"] is not None for item in items) == 3 and len(items) == 4


# --- Announcements ----------------------------------------------------------------------------

@pytest.fixture
def signed(monkeypatch, google):
    private = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    for name, value in {"GMAIL_PUBSUB_TOPIC": "projects/p/topics/t", "GMAIL_PUSH_AUDIENCE": "https://a.example/push",
                        "GMAIL_PUSH_ACCOUNT": "push@p.iam.gserviceaccount.com"}.items():
        monkeypatch.setenv(name, value)
    monkeypatch.setattr(gmail._google_keys, "get_signing_key_from_jwt",
                        lambda _: SimpleNamespace(key=private.public_key()))

    def sign(key=private, **claims):
        return {"Authorization": "Bearer " + jwt.encode({
            "iss": "https://accounts.google.com", "aud": "https://a.example/push",
            "email": "push@p.iam.gserviceaccount.com", "email_verified": True,
            "exp": int(time.time()) + 600, **claims}, key, algorithm="RS256")}
    return sign


def announcement(email="olena@gmail.com") -> dict:
    return {"message": {"data": encoded(json.dumps({"emailAddress": email, "historyId": 5}))}}


def test_an_announcement_starts_a_check(client, google, signed, monkeypatch):
    monkeypatch.setenv("API_AUTH_TOKEN", "service-token")
    allowed = {"Authorization": "Bearer service-token"}
    url = client.post("/api/v1/mail/connect", headers=KEY | allowed).json()["auth_url"]
    client.get("/api/v1/mail/callback", params={"state": parse_qs(urlsplit(url).query)["state"][0], "code": "c"})
    google.inbox = [letter(**PHISHING)]
    assert client.post("/api/v1/mail/push", json=announcement(), headers=signed()).json() == {"checked": 1}
    assert client.get("/api/v1/mail/status", headers=KEY | allowed).json()["threats"] == 1
    assert client.post("/api/v1/mail/push", json=announcement("x@y.z"), headers=signed()).json() == {"checked": 0}
    assert client.post("/api/v1/mail/push", json={"message": {}}, headers=signed()).status_code == 200
    # Gmail was asked to announce new mail, and the request is not repeated every time.
    assert google.paths().count(f"POST {gmail.API_URL}/watch") == 1


def test_forged_announcements_are_refused(client, signed):
    stranger = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    for headers in ({}, {"Authorization": "Bearer nonsense"}, signed(key=stranger),
                    signed(aud="https://other.example"), signed(email="someone@else.com"),
                    signed(email_verified=False), signed(iss="https://evil.example"),
                    signed(exp=int(time.time()) - 60)):
        assert client.post("/api/v1/mail/push", json=announcement(), headers=headers).status_code == 401


# --- Logs ------------------------------------------------------------------------------------------

def test_the_access_log_does_not_contain_the_sign_in_code():
    import logging
    record = logging.LogRecord("uvicorn.access", logging.INFO, "", 0, '%s - "%s %s HTTP/%s" %d', (
        "1.2.3.4", "GET", "/api/v1/mail/callback?state=s&code=secret", "1.1", 200), None)
    assert all(item.filter(record) for item in logging.getLogger("uvicorn.access").filters)
    assert record.getMessage() == '1.2.3.4 - "GET /api/v1/mail/callback HTTP/1.1" 200'
