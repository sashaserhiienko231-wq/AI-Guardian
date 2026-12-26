"""Address rules, reputation sources and the promises made about them."""
import socket
import time

import httpx
import pytest

from app.services import security
from app.services.rules import UrlValidationError
from app.services.security import (
    analyze_email, analyze_qr_offline, analyze_url, analyze_url_offline, check_safe_browsing,
    extract_links,
)


def codes(result):
    return {item["code"] for item in result["indicators"]}


@pytest.mark.parametrize("url", [
    "https://www.google.com/search?q=1", "https://google.co.uk/", "https://www.google.de/maps",
    "https://www.amazon.de/dp/B000", "https://www.amazon.co.uk/", "https://pineapple.com/recipes",
    "https://login.microsoftonline.com/common/oauth2", "https://paypal.me/someone",
    "https://online.privatbank.ua/", "https://приклад.укр/", "https://münchen.de/", "https://medium.com/@author/story", "https://snapple.com/",
])
def test_legitimate_addresses_are_not_called_brand_fakes(url):
    result = analyze_url_offline(url)
    assert "BRAND_IMPERSONATION" not in codes(result)
    assert result["risk_score"] < 20


@pytest.mark.parametrize("url", [
    "https://paypa1.com/", "https://paypal-login.top/", "https://secure-paypal.com.account-check.net/",
    "https://privat24-bonus.xyz/", "https://arnazon.com/", "https://micros0ft-support.com/",
    "https://amazon.xyz/", "https://monobank-gift.online/", "https://раураl.com/", "https://аpple.com/",
    "https://xn--pple-43d.com/",
])
def test_brand_fakes_are_detected(url):
    result = analyze_url_offline(url)
    assert "BRAND_IMPERSONATION" in codes(result)
    assert result["risk_score"] >= 40


# Real services whose names are one letter away from Binance, iCloud, PayPal and Telegram.
@pytest.mark.parametrize("url", [
    "https://finance.yahoo.com/quote/AAPL", "https://uk.finance.yahoo.com/", "https://finance.ua/",
    "https://www.finance.gov.au/", "https://finance.ec.europa.eu/", "https://cloud.oracle.com/",
    "https://cloud.ibm.com/login", "https://account.cloud.mongodb.com/", "https://cloud.hetzner.com/",
    "https://www.ncloud.com/", "https://paypay.ne.jp/", "https://telegraf.com.ua/",
    "https://www.google-analytics.com/", "https://ai.google.dev/", "https://teams.cloud.microsoft/",
])
def test_known_services_with_similar_names_are_not_brand_fakes(url):
    assert "BRAND_IMPERSONATION" not in codes(analyze_url_offline(url))


@pytest.mark.parametrize("url", [
    # The exceptions are exact domains, so the same words elsewhere stay suspicious.
    "https://finance-login.top/", "https://finance.verify-account.xyz/", "https://1cloud.com/",
    "https://finance.yahoo.com.evil-host.net/", "https://finance.yahoo.com-login.net/",
    "https://cloud.oracle.co/", "https://cloud.oracle.com.evil-host.net/",
    # Another brand in front of an exception is checked as before.
    "https://paypal-login.cloud.oracle.com/", "https://privat24.finance.ua/",
    # Real fakes, also as a subdomain.
    "https://binnance.com/", "https://lcloud.com/", "https://binance.wallet-check.top/",
    "https://googIe-analytics.com/", "https://google-analytics.com.evil.net/",
    "https://cloud.rnicrosoft.com/",
])
def test_exceptions_do_not_hide_fakes(url):
    result = analyze_url_offline(url)
    assert "BRAND_IMPERSONATION" in codes(result)
    assert result["risk_score"] >= 40


def test_text_before_at_sign_is_reported_as_deception():
    result = analyze_url("https://paypal.com@evil-host.net/login")
    assert "USERINFO_DECEPTION" in codes(result)
    assert result["target"] == "evil-host.net"
    assert result["risk_score"] >= 40


def test_missing_domain_is_never_safe():
    result = analyze_url("https://missing-shop.com/")
    assert "DNS_UNRESOLVED" in codes(result)
    assert result["checks"]["dns"] == "unresolved"
    assert result["risk_category"] != "Safe"


def test_official_domain_that_resolves_is_safe():
    assert analyze_url("https://www.paypal.com/signin")["risk_category"] == "Safe"


def test_unknown_domain_without_findings_is_unknown():
    result = analyze_url("https://my-garden-notes.com/")
    assert (result["risk_score"], result["risk_category"]) == (0, "UNKNOWN")
    assert "NO_SIGNS_NOT_PROOF" in result["action_codes"]


def test_public_name_with_private_address_is_rejected(monkeypatch):
    monkeypatch.setattr(security.socket, "getaddrinfo",
                        lambda *args, **kwargs: [(2, 1, 6, "", ("10.0.0.5", 443))])
    with pytest.raises(UrlValidationError) as error:
        analyze_url("https://rebind.example.com/")
    assert error.value.code == "PRIVATE_ADDRESS"


def test_slow_dns_does_not_block_the_scan(monkeypatch):
    monkeypatch.setattr(security, "_DNS_TIMEOUT_SECONDS", 0.05)

    def slow(*args, **kwargs):
        time.sleep(0.4)
        raise socket.gaierror

    monkeypatch.setattr(security.socket, "getaddrinfo", slow)
    result = analyze_url("https://slow-name-server.com/")
    assert result["checks"]["dns"] == "timeout"
    assert result["risk_category"] == "UNKNOWN"


@pytest.mark.parametrize("url", [
    "https://site.com/?next=https://evil.com", "https://site.com/?u=https%3A%2F%2Fevil.com",
])
def test_redirect_parameter_is_detected(url):
    assert "REDIRECT_PARAM" in codes(analyze_url_offline(url))


# --- Safe Browsing ----------------------------------------------------------

GOOGLE_THREAT_TYPES = {
    "MALWARE", "SOCIAL_ENGINEERING", "UNWANTED_SOFTWARE", "POTENTIALLY_HARMFUL_APPLICATION",
}


def _google_answers(monkeypatch, status, payload):
    sent = []

    def fake_post(url, **kwargs):
        sent.append((url, kwargs))
        return httpx.Response(status, json=payload, request=httpx.Request("POST", url))

    monkeypatch.setenv("GOOGLE_SAFE_BROWSING_API_KEY", "test-key")
    monkeypatch.setattr(security.httpx, "post", fake_post)
    return sent


def test_safe_browsing_request_is_valid_and_hides_the_key(monkeypatch):
    sent = _google_answers(monkeypatch, 200, {})
    assert check_safe_browsing("https://site.com/") == "clean"
    url, kwargs = sent[0]
    assert "test-key" not in url
    assert set(kwargs["json"]["threatInfo"]["threatTypes"]) <= GOOGLE_THREAT_TYPES


def test_safe_browsing_match_is_critical(monkeypatch):
    _google_answers(monkeypatch, 200, {"matches": [{"threatType": "MALWARE"}]})
    result = analyze_url("https://site.com/")
    assert "SAFE_BROWSING" in codes(result)
    assert result["risk_category"] == "Critical"


@pytest.mark.parametrize("url", ["https://brand-new-shop.com/pay", "https://8.8.8.8/pay"])
def test_an_address_that_google_does_not_list_is_not_confirmed(monkeypatch, url):
    _google_answers(monkeypatch, 200, {})
    result = analyze_url(url)
    assert result["checks"]["safe_browsing"] == "clean"
    assert result["risk_category"] != "Safe"


def test_official_domain_stays_confirmed_with_safe_browsing(monkeypatch):
    _google_answers(monkeypatch, 200, {})
    assert analyze_url("https://www.paypal.com/signin")["risk_category"] == "Safe"


@pytest.mark.parametrize("url", [
    "https://t.me/privatbank_bonus_bot", "https://wa.me/380441234567", "https://paypal.me/someone",
    "https://bucket.s3.eu-west-1.amazonaws.com/login.html", "https://shop.z6.web.core.windows.net/",
    "https://vm.westeurope.cloudapp.azure.com/", "https://script.google.com/macros/s/x/exec",
    "https://1.2.3.4.bc.googleusercontent.com/", "https://onedrive.live.com/view.aspx",
    "https://forms.cloud.microsoft/r/x", "https://bank.page.app.goo.gl/x",
])
def test_pages_that_anyone_can_publish_are_never_confirmed(url):
    result = analyze_url(url)
    assert "USER_CONTENT_HOST" in codes(result)
    assert result["risk_category"] != "Safe"


@pytest.mark.parametrize("status", [400, 403, 429, 500])
def test_failed_safe_browsing_is_not_a_clean_result(monkeypatch, status):
    _google_answers(monkeypatch, status, {"error": {}})
    result = analyze_url("https://site.com/")
    assert result["checks"]["safe_browsing"] == "unavailable"
    assert result["risk_category"] == "UNKNOWN"


# --- QR and email -----------------------------------------------------------

def test_plain_text_qr_is_not_a_threat():
    result = security.analyze_qr("Table 12")
    assert (result["risk_score"], result["risk_category"]) == (0, "UNKNOWN")


@pytest.mark.parametrize(("content", "category"), [
    ("javascript:alert(1)", "MALICIOUS"), ("bitcoin:1BoatSLRHtKNngkdXEeobR76b53LETtpyT", "SUSPICIOUS"),
    ("WIFI:T:WPA;S:Cafe;P:secret-password;;", "UNKNOWN"), ("http://192.168.0.1/setup", "UNKNOWN"),
])
def test_qr_categories(content, category):
    assert security.analyze_qr(content)["risk_category"] == category


def test_qr_never_stores_the_wifi_password():
    result = security.analyze_qr("WIFI:T:WPA;S:Cafe;P:top-secret-99;;")
    assert "top-secret-99" not in str(result)


def test_only_the_failed_mail_check_is_reported():
    headers = {"Authentication-Results": "mx.example.com; spf=pass; dkim=pass; dmarc=fail"}
    result = security.analyze_email("Hi", "Hello", "a@example.com", headers)
    assert {"SPF_FAIL", "DKIM_FAIL", "DMARC_FAIL"} & codes(result) == {"DMARC_FAIL"}


def test_ukrainian_phishing_is_detected():
    result = security.analyze_email(
        "Терміново! Ваш акаунт заблоковано",
        "Підтвердіть пароль протягом 24 годин: https://privat24-bonus.xyz/login",
        "ПриватБанк <support@privat24-bonus.xyz>",
    )
    assert {"URGENT_LANGUAGE", "CREDENTIAL_REQUEST", "ACCOUNT_VERIFICATION", "DANGEROUS_LINK",
            "SENDER_BRAND_MISMATCH"} <= codes(result)
    assert result["risk_category"] == "Critical"


def test_ordinary_letter_is_not_a_threat():
    result = security.analyze_email("Meeting notes", "See you on Monday. The agenda has two items.",
                                    "colleague@example.com")
    assert result["risk_score"] < 20


# --- Links without a scheme ---------------------------------------------------

@pytest.mark.parametrize(("text", "expected"), [
    ("Ваша посилка чекає: ukrposhta-delivery.top/track", ["https://ukrposhta-delivery.top/track"]),
    ("Детальніше:bit.ly/3xYz.", ["https://bit.ly/3xYz"]),
    ("Сплатіть paypa1.com.Дякуємо", ["https://paypa1.com"]),
    ("(www.shop.com.ua)", ["https://www.shop.com.ua"]),
    ("Зайдіть на магазин.укр, будь ласка", ["https://магазин.укр"]),
    ("xn--80ak6aa92e.com/login", ["https://xn--80ak6aa92e.com/login"]),
    ("Login: evil-host.net:8443/pay?id=1", ["https://evil-host.net:8443/pay?id=1"]),
    ("45.33.32.156/pay", ["https://45.33.32.156/pay"]),
    ("paypal.com@evil-host.net/login", ["https://paypal.com", "https://evil-host.net/login"]),
    ("-paypa1.com", ["https://paypa1.com"]),
    ("evil.zip/login та www.evil.zip", ["https://evil.zip/login", "https://www.evil.zip"]),
    ("HTTPS://Example.com/A і example.com/A", ["HTTPS://Example.com/A", "https://example.com/A"]),
    ("https://a.com/x, https://a.com/x.", ["https://a.com/x"]),
])
def test_links_are_found_without_a_scheme(text, expected):
    assert extract_links(text) == expected


@pytest.mark.parametrize("text", [
    "Звіт у файлі report.pdf", "Архів фото.zip і photo.2026.zip", "readme.md, main.py, setup.sh, lib.rs",
    "backup.tar.gz", "rakhunok.ua.pdf", "invoice.pdf.exe", "video.mov", "node.js та script.ts",
    "C:\\Users\\Anna\\site.com", "docs/notes.md", "src/app/shop.com", "main.py:42",
    "support@example.com", "Пишіть на anna.koval@mail.example.com.", "12.05.2026 о 10.30",
    "Версія 2.1.0, ціна 1.299.00", "192.168.1.1", "Маска 10.0.0.0/8", "і т.д. та ін.", "О.І.Коваль",
    "Дякую.До зустрічі", "Microsoft.Office.Interop.Excel", "System.IO.File", "a..com", ".com", "_.com", "",
])
def test_file_names_and_ordinary_text_are_not_links(text):
    assert extract_links(text) == []


@pytest.mark.parametrize("address", [
    "ukrposhta-delivery.top/track", "https://ukrposhta-delivery.top/track",
    "ukrposhta-delivery.top:8443/track", "https://ukrposhta-delivery.top:8443",
])
def test_a_message_gets_the_same_verdict_for_every_spelling_of_a_link(address):
    result = analyze_email("", f"Мама, глянь: {address}", "")
    assert "DANGEROUS_LINK" in codes(result)
    assert result["risk_score"] >= 40


def test_a_link_in_the_subject_is_checked():
    result = analyze_email("Ваша посилка: ukrposhta-delivery.top/track", "Дякуємо", "")
    assert "DANGEROUS_LINK" in codes(result)


@pytest.mark.parametrize("content", [
    "paypa1-secure.com/login", "PAYPA1-SECURE.COM/login", " www.paypa1-secure.com ",
])
def test_an_address_without_a_scheme_in_a_qr_code_is_checked(content):
    result = analyze_qr_offline(content)
    assert "BRAND_IMPERSONATION" in codes(result)
    assert result["target"].removeprefix("www.") == "paypa1-secure.com"


@pytest.mark.parametrize("content", [
    "Оплата паркування paypa1-secure.com/login", "Оплата: https://paypa1-secure.com/login",
    "SMSTO:+380441234567:paypa1-secure.com/login", "BEGIN:VCARD\nURL:paypa1-secure.com\nEND:VCARD",
])
def test_a_dangerous_link_inside_the_text_of_a_qr_code_is_reported(content):
    result = analyze_qr_offline(content)
    assert "DANGEROUS_LINK" in codes(result)
    assert result["risk_score"] >= 40


@pytest.mark.parametrize("content", ["report.pdf", "Table 12", "info@shop.com", "WIFI:T:WPA;S:Cafe;P:my.zip;;"])
def test_other_qr_content_is_not_an_address(content):
    assert not codes(analyze_qr_offline(content)) & {"DANGEROUS_LINK", "SUSPICIOUS_LINK", "BRAND_IMPERSONATION"}


# --- Many links -----------------------------------------------------------------

@pytest.mark.parametrize("harmless", [
    [f"https://example.org/{number}" for number in range(300)],
    ["https://example.org/same"] * 300,
    [f"shop{number}.example.org" for number in range(300)],
], ids=["pages", "repeated", "sites"])
def test_a_dangerous_link_cannot_hide_behind_harmless_ones(harmless):
    result = analyze_email("", " ".join([*harmless, "paypa1-secure.com/login"]), "")
    assert "DANGEROUS_LINK" in codes(result)


@pytest.mark.parametrize("body", [
    " ".join(f"{number:x}.com" for number in range(13_000)),
    "a" * 100_000, "a." * 50_000, "a-" * 50_000, "a..a" * 25_000, "a@a." * 25_000, "a.b@" * 25_000,
    "-" * 100_000, "http://" * 14_000, "a.com:" * 16_000, "a.com.Б" * 14_000,
], ids=lambda body: body[:6])
def test_the_largest_message_is_checked_in_reasonable_time(body):
    started = time.perf_counter()
    analyze_email("", body[:100_000], "a@example.com")
    assert time.perf_counter() - started < 5
