"""Keeps the backend and the copy of its rules inside the application in step.

Run ``python tests/test_shared_data.py`` after changing the rules: it refreshes
the client copy and the expected verdicts used by the Flutter tests.
"""
import json
import shutil
import sys
from pathlib import Path

import pytest

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))

from app.ml.features import extract_url_features  # noqa: E402
from app.ml.inference import load_configured_classifier  # noqa: E402
from app.services.ai_assistant import LocalAssistant  # noqa: E402
from app.services.rules import DATA_DIRECTORY, RULES, UrlValidationError  # noqa: E402
from app.services.security import (  # noqa: E402
    analyze_email, analyze_qr_offline, analyze_url_offline, extract_links,
)

CLIENT = BACKEND.parent / "apps" / "mobile"
CLIENT_DATA = CLIENT / "assets" / "data"
FIXTURE = CLIENT / "test" / "fixtures" / "engine_verdicts.json"
FILES = ["security_rules.json", "assistant_topics.json", "url_model.json"]

pytestmark = pytest.mark.skipif(not CLIENT.exists(), reason="The client is not part of this checkout")

URLS = [
    "https://example.com", " https://example.com/path?q=1#top ", "http://example.com/login",
    "HTTPS://EXAMPLE.COM/", "https://example.com.", "https://example.com:443/", "http://example.com:80/",
    "https://example.com:8443/", "https://example.com:99999/", "https://example.com:abc/", "ftp://example.com",
    "javascript:alert(1)", "example.com", "", "https://", "https:///path", "https://localhost/",
    "https://printer.local/", "http://192.168.1.1/", "http://10.0.0.1/", "http://127.0.0.1/",
    "http://169.254.1.1/", "http://100.64.0.1/", "http://8.8.8.8/login", "http://224.0.0.1/",
    "http://[::1]/", "http://[2001:4860:4860::8888]/", "http://[fe80::1]/", "http://[fc00::1]/",
    "http://[::ffff:10.0.0.1]/", "http://256.1.1.1/", "http://2130706433/", "https://a..b.com/",
    "https://-bad.com/", "https://exa_mple.com/", "https://example.c/",
    "https://user:pass@example.com/", "https://paypal.com@evil-host.net/login", "https://@example.com/",
    "https://paypal.com%40evil.net/", "https://bit.ly/abc", "https://secure.login.a.b.c.example.com/",
    "https://файл.укр/", "https://приклад.укр/login", "https://münchen.de/", "https://xn--e1afmkfd.example.com/",
    "https://раураl.com/", "https://аpple.com/", "https://xn--pple-43d.com/", "https://gооgle.com/", "https://paypa1.com/", "https://paypal-login.top/", "https://arnazon.com/",
    "https://privat24-bonus.xyz/", "https://google.co.uk/", "https://www.amazon.de/", "https://amazon.xyz/",
    "https://pineapple.com/", "https://login.microsoftonline.com/", "https://sites.google.com/view/x",
    "https://paypal-help.github.io/", "https://docs.google.com/forms/d/1", "https://example.com/setup.exe",
    "https://example.com/a%2Eexe", "https://example.com/readme.txt", "https://example.com/file.apk?x=1",
    "https://site.com/?next=https://evil.com", "https://site.com/?u=https%3A%2F%2Fevil.com",
    "https://site.com/?q=http", "https://free-prize.click/", "https://www.paypal.com/signin",
    "https://medium.com/@author/story", "https://steamcommunlty.com/", "https://monobank.ua/",
    "https://novaposhta-pay.com.ua/", "https://goo.gl/abc", "https://t.me/channel", "https://faceb00k.com/",
    "https://verify-account.example.org/", "https://example.com/?a=1&redirect=http%3a//x.com",
    "https://example.com/%zz", "https://ex ample.com/", "https://example.com/a b",
    "https://finance.yahoo.com/quote/AAPL", "https://uk.finance.yahoo.com/", "https://cloud.oracle.com/",
    "https://finance-login.top/", "https://finance.yahoo.com.evil-host.net/", "https://1cloud.com/",
    "https://paypal-login.cloud.oracle.com/", "https://www.google-analytics.com/",
    "https://teams.cloud.microsoft/", "https://forms.cloud.microsoft/r/x",
    "https://bucket.s3.eu-west-1.amazonaws.com/login.html",
]
EMAILS = [
    ("Терміново підтвердіть акаунт", "Рахунок заблоковано. Надішліть код із SMS: https://bit.ly/x1",
     "support@paypa1-secure.com", {}),
    ("Meeting", "See you on Monday.", "colleague@example.com", {}),
    ("Urgent account verification", "Immediately send your password to verify your account.",
     "security@example.net", {}),
    ("Терміново! Ваш акаунт заблоковано", "Підтвердіть пароль протягом 24 годин: https://privat24-bonus.xyz/login",
     "ПриватБанк <support@privat24-bonus.xyz>", {}),
    ("Срочно", "Введите код из смс и подтвердите оплату https://paypa1.com.", "PayPal <pay@mail-host.net>", {}),
    ("Newsletter", "Read more: https://news.example.com/post", "news@example.com", {}),
    ("Invoice", "Open invoice.pdf.exe please", "billing@example.org", {}),
    ("Report", "The report is in report.docm", "a@example.org", {}),
    ("Report", "The report is in report.pdf", "a@example.org", {}),
    ("Hi", "Hello", "a@example.com",
     {"Authentication-Results": "mx; spf=pass; dkim=fail; dmarc=softfail", "Reply-To": "x@one.com",
      "Return-Path": "<y@two.org>"}),
    ("Hi", "Hello", "a@example.com", {"Received-SPF": "SoftFail (domain)"}),
    ("Hi", "Hello", "a@example.com", {"Received-SPF": "Pass (domain)", "Reply-To": "x@mail.one.com",
                                      "Return-Path": "<y@one.com>"}),
    ("You have won", "Claim your gift card: http://8.8.8.8/win", "", {}),
    ("Вітаємо", "Ви виграли приз! Заберіть подарунок.", "promo@shop.ua", {}),
    ("", "http://192.168.0.1/ and https://example.com, https://github.com/a", "it@example.com", {}),
    ("Apple ID", "Your account is locked", "Apple Support <no-reply@apple.com>", {}),
    ("Apple ID", "Your account is locked", "Apple Support <no-reply@apple-id.support>", {}),
    ("Ваша посилка: ukrposhta-delivery.top/track", "Дякуємо", "", {}),
    ("Заборгованість", "Справу передано до суду, сплатіть штраф", "Виконавча служба <sud.info@ukr.net>", {}),
    ("Вхід", "Новий вхід", "Нова Пошта <info@novaposhta.ua>", {}),
    ("Вхід", "Новий вхід", "Нова Пошта <info@poshta-nova.com>", {}),
    ("Trade", "New trade offer", "Steam Support <noreply@steampowered.com>", {}),
    ("Trade", "New trade offer", "Steam Support <noreply@steam-trade.com>", {}),
    ("Sign-in", "Unusual sign-in", "Microsoft account team <security@outlook.com>", {}),
    ("Hi", "Photos from Sunday", "Anna Koval <anna@gmail.com>", {}),
    ("Hi", "See attached", "Customer Service <help.desk@gmail.com>", {}),
    ("Hi", "Hello", "a@example.com", {"Reply-To": "b@example.com", "Return-Path": "<bounce@mailer.net>"}),
    ("Hi", "Hello", "", {"Reply-To": "b@example.com", "Return-Path": "<bounce@mailer.net>"}),
    # Links without a scheme, names that only look like one, and many links.
    *(("", text, "anna@example.org", {}) for text in (
        "Мама, глянь: ukrposhta-delivery.top/track", "Детальніше:bit.ly/3xYz.", "Сплатіть paypa1.com.Дякуємо",
        "Click paypa1.com.Thanks", "(www.shop.com.ua)", "Зайдіть на магазин.укр, будь ласка", "раураl.com/login",
        "xn--80ak6aa92e.com/login", "xn--e1afmkfd.xn--j1amh", "evil-host.net:8443/pay?id=1",
        "https://paypa1.com:8443/login", "45.33.32.156/pay", "Маска 10.0.0.0/8", "192.168.1.1",
        "paypal.com@evil-host.net/login", "-paypa1.com", "microsoft-login.zip/login", "microsoft-login.zip",
        "www.microsoft-login.zip", "Звіт report.pdf, архів фото.zip, readme.md, main.py:42",
        "backup.tar.gz, rakhunok.ua.pdf, node.js", "C:\\Users\\Anna\\site.com docs/shop.com",
        "support@paypa1.com", "anna.koval@mail.example.com.", "me@shop.com.ua/x", "12.05.2026 о 10.30, 2.1.0",
        "Дякую.До зустрічі, О.І.Коваль, і т.д.", "Microsoft.Office.Interop.Excel System.IO.File", "a..com .com",
        "PAYPA1.COM/LOGIN", "HTTPS://Paypa1.com", "«paypa1.com»", "paypa1.com,оплатіть", "monobank.ua",
        " ".join([*(f"https://example.org/{number}" for number in range(60)), "paypa1-secure.com/login"]),
    )),
]
QR = [
    "Table 12", "https://example.com", "www.example.com/menu", "www.not a link", "javascript:alert(1)",
    "JavaScript:alert(1)", "data:text/html,x", "bitcoin:1Boat", "WIFI:T:WPA;S:Cafe;P:secret-password;;",
    "tel:+380441234567", "mailto:a@example.com", "BEGIN:VCARD\nFN:Anna\nEND:VCARD", "Send your password here",
    "Введіть пароль", "http://192.168.0.1/setup", "https://paypa1.com/", "market://details?id=x", "",
    "https://user:pw@evil-host.net/", "смс-код: 1234", "http://",
    "paypa1-secure.com/login", "PAYPA1-SECURE.COM/login", " shop.com.ua ", "магазин.укр/меню", "report.pdf",
    "info@shop.com", "shop.com, перший поверх", "Оплата паркування paypa1-secure.com/login",
    "Оплата: https://paypa1-secure.com/login", "Меню: https://bit.ly/abc", "SMSTO:+380441234567:paypa1.com/login",
    "BEGIN:VCARD\nURL:paypa1-secure.com\nEND:VCARD", "Введіть пароль на paypa1.com", "45.33.32.156/pay",
    "example.com:8443/x", "javascript:location='https://paypa1.com'",
]
QUESTIONS = [
    "How do I recognise phishing?", "Як розпізнати фішинг?", "How to make a strong password?",
    "Що робити, якщо мене зламали?", "Чи безпечний цей QR-код?", "What is two-factor authentication?",
    "Is public wifi safe?", "Погода завтра", "Hello", "Як перевірити посилання?", "I clicked a bad link",
    "Мені подзвонили з банку", "How to update my phone?", "What is a virus?",
]


def _outcome(analyzer, *arguments) -> dict:
    try:
        result = analyzer(*arguments)
    except UrlValidationError as error:
        return {"error": error.code}
    except ValueError:
        return {"error": "INVALID"}
    outcome = {
        "score": result["risk_score"], "category": result["risk_category"],
        "codes": [item["code"] for item in result["indicators"]],
        "actions": result["action_codes"], "target": result["target"],
    }
    if "reason_code" in result:
        outcome["reason"] = result["reason_code"]
    return outcome


def _model(url: str) -> dict | None:
    if "error" in _outcome(analyze_url_offline, url):
        return None
    try:
        prediction = load_configured_classifier().predict(url)
    except UrlValidationError:
        return None
    return {"evaluated": prediction["evaluated_url"], "phishing": prediction["phishing_probability"]}


def build_fixture() -> dict:
    return {
        "urls": [{"input": url, "expected": _outcome(analyze_url_offline, url), "model": _model(url)}
                 for url in URLS],
        "emails": [{"subject": subject, "body": body, "sender": sender, "headers": headers,
                    "links": extract_links(body),
                    "expected": _outcome(analyze_email, subject, body, sender, headers)}
                   for subject, body, sender, headers in EMAILS],
        "qr": [{"input": content, "expected": _outcome(analyze_qr_offline, content)} for content in QR],
        "questions": [{"input": question, "topic": LocalAssistant().chat(question)["topic"]}
                      for question in QUESTIONS],
    }


@pytest.mark.parametrize("name", FILES)
def test_client_bundles_the_same_data(name):
    assert (DATA_DIRECTORY / name).read_bytes() == (CLIENT_DATA / name).read_bytes()


def test_expected_client_verdicts_are_current():
    assert json.loads(FIXTURE.read_text(encoding="utf-8")) == build_fixture()


def test_every_rule_text_exists_in_both_languages():
    for group in ("indicators", "actions", "errors"):
        for code, entry in RULES[group].items():
            texts = [entry["title"], entry["explanation"]] if group == "indicators" else [entry]
            assert all(text["en"].strip() and text["uk"].strip() for text in texts), code


def test_exported_model_uses_known_features():
    model = json.loads((DATA_DIRECTORY / "url_model.json").read_text(encoding="utf-8"))
    assert model["features"] == list(extract_url_features("https://example.com"))


def test_lesson_list_is_the_same_as_in_the_application():
    from app.api.v1.routes import LESSONS
    lessons = json.loads((CLIENT_DATA / "lessons.json").read_text(encoding="utf-8"))["lessons"]
    assert LESSONS == [(item["id"], item["title"]["en"], item["title"]["uk"], item["level"]) for item in lessons]


if __name__ == "__main__":
    for file_name in FILES:
        shutil.copyfile(DATA_DIRECTORY / file_name, CLIENT_DATA / file_name)
    FIXTURE.parent.mkdir(parents=True, exist_ok=True)
    FIXTURE.write_text(json.dumps(build_fixture(), ensure_ascii=False, indent=1) + "\n",
                       encoding="utf-8", newline="\n")
    print(f"Updated {FIXTURE}")
