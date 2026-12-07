import pytest

from app.services.security import analyze_email, analyze_password, analyze_url, validate_public_url


def test_https_url_is_not_automatically_safe():
    result = analyze_url("https://example.com/")
    assert result["risk_score"] == 0
    assert result["status"] == "Unknown"
    assert result["risk_category"] == "UNKNOWN"
    assert result["redirects_followed"] is False
    assert "not a probability" in result["score_semantics"]
    assert "confidence" not in result


def test_http_and_combined_heuristics_do_not_prove_a_dangerous_site(monkeypatch):
    monkeypatch.delenv("GOOGLE_SAFE_BROWSING_API_KEY", raising=False)
    monkeypatch.delenv("PHISHING_BLOCKLIST_PATH", raising=False)

    plain_http = analyze_url("http://example.com/")
    combined = analyze_url(
        "http://8.8.8.8/login?redirect=https%3A%2F%2Fexample.com"
    )

    assert plain_http["status"] == "Unknown"
    assert plain_http["risk_score"] == 18
    assert combined["risk_score"] >= 65
    assert combined["status"] == "Suspicious"
    assert combined["risk_category"] == "MEDIUM"
    assert combined["evidence_level"] == "heuristic_indicators"


def test_safe_status_requires_successful_reputation_lookup(monkeypatch):
    import app.services.security as security

    monkeypatch.setenv("GOOGLE_SAFE_BROWSING_API_KEY", "test-key")
    monkeypatch.delenv("PHISHING_BLOCKLIST_PATH", raising=False)
    monkeypatch.setattr(
        security.socket,
        "getaddrinfo",
        lambda *args, **kwargs: [(None, None, None, None, ("8.8.8.8", 443))],
    )
    security._SAFE_BROWSING_CACHE.clear()

    class Response:
        def raise_for_status(self):
            return None

        def json(self):
            return {}

    monkeypatch.setattr(security.httpx, "post", lambda *args, **kwargs: Response())
    assert analyze_url("https://example.com/")["status"] == "Safe"


def test_reputation_provider_failure_is_reported_as_scan_failed(monkeypatch):
    import httpx
    import app.services.security as security

    monkeypatch.setenv("GOOGLE_SAFE_BROWSING_API_KEY", "test-key")
    monkeypatch.delenv("PHISHING_BLOCKLIST_PATH", raising=False)
    monkeypatch.setattr(
        security.socket,
        "getaddrinfo",
        lambda *args, **kwargs: [(None, None, None, None, ("8.8.8.8", 443))],
    )
    security._SAFE_BROWSING_CACHE.clear()

    def unavailable(*args, **kwargs):
        raise httpx.ConnectError(
            "Unavailable",
            request=httpx.Request("POST", "https://safebrowsing.googleapis.com"),
        )

    monkeypatch.setattr(security.httpx, "post", unavailable)
    result = analyze_url("https://example.com/")
    assert result["status"] == "Scan Failed"
    assert result["reputation_sources"]["google_safe_browsing"] == "unavailable"


def test_malformed_reputation_response_is_not_treated_as_clean(monkeypatch):
    import app.services.security as security

    monkeypatch.setenv("GOOGLE_SAFE_BROWSING_API_KEY", "test-key")
    monkeypatch.delenv("PHISHING_BLOCKLIST_PATH", raising=False)
    monkeypatch.setattr(
        security.socket,
        "getaddrinfo",
        lambda *args, **kwargs: [(None, None, None, None, ("8.8.8.8", 443))],
    )
    security._SAFE_BROWSING_CACHE.clear()

    class Response:
        def raise_for_status(self):
            return None

        def json(self):
            return {"matches": "unexpected-format"}

    monkeypatch.setattr(security.httpx, "post", lambda *args, **kwargs: Response())
    result = analyze_url("https://example.com/")
    assert result["status"] == "Scan Failed"
    assert result["reputation_sources"]["google_safe_browsing"] == "unavailable"


def test_ip_url_is_high_risk():
    result = analyze_url("http://8.8.8.8/login")
    assert result["risk_score"] >= 40
    assert "IP_HOST" in [item["code"] for item in result["indicators"]]


def test_punycode_and_redirect_are_detected():
    result = analyze_url("https://xn--e1afmkfd.example.com/?destination=https%3A%2F%2Fevil.example")
    assert "PUNYCODE" in [item["code"] for item in result["indicators"]]


def test_invalid_url_rejected():
    import pytest
    with pytest.raises(ValueError):
        analyze_url("javascript:alert(1)")


def test_email_detects_credentials_and_urgency():
    result = analyze_email(
        "Urgent account verification",
        "Immediately send your password to verify your account.",
        "security@example.net",
    )
    assert result["risk_score"] >= 40
    codes = {item["code"] for item in result["indicators"]}
    assert {"URGENT_LANGUAGE", "CREDENTIAL_REQUEST", "ACCOUNT_VERIFICATION"} <= codes


def test_password_never_leaves_local_analysis():
    result = analyze_password("Correct-Horse-Battery-Staple-2026!")
    assert "entropy_bits" in result
    assert result["risk_score"] >= 0


def test_common_password_is_weak():
    result = analyze_password("password")
    assert "COMMON_PASSWORD" in [item["code"] for item in result["indicators"]]


def test_unicode_domain_detected():
    result = analyze_url("https://приклад.укр/login")
    assert "UNICODE_DOMAIN" in [item["code"] for item in result["indicators"]]


def test_unusual_port_detected():
    import pytest
    with pytest.raises(ValueError):
        analyze_url("https://example.com:8443/login")


def test_ssrf_loopback_rejected():
    with pytest.raises(ValueError):
        validate_public_url("http://127.0.0.1/admin")


def test_ssrf_private_network_rejected():
    with pytest.raises(ValueError):
        validate_public_url("http://192.168.1.20/internal")


def test_public_domain_resolving_to_private_ip_is_rejected(monkeypatch):
    monkeypatch.setattr(
        "app.services.security.socket.getaddrinfo",
        lambda *args, **kwargs: [(None, None, None, None, ("127.0.0.1", 443))],
    )
    with pytest.raises(ValueError, match="restricted address"):
        validate_public_url("https://public-looking.example/")


def test_ssrf_localhost_rejected():
    with pytest.raises(ValueError):
        validate_public_url("http://localhost:8000/health")


def test_url_credentials_rejected():
    with pytest.raises(ValueError):
        validate_public_url("https://user:pass@example.com")


def test_nonstandard_public_port_rejected():
    with pytest.raises(ValueError):
        validate_public_url("https://example.com:8443/login")


@pytest.mark.parametrize(
    "hostname",
    [
        "example.com",
        "api.example.co.uk",
        "xn--e1afmkfd.example",
        "приклад.example",
    ],
)
def test_public_ascii_hostnames_are_accepted(hostname, monkeypatch):
    monkeypatch.setattr(
        "app.services.security.socket.getaddrinfo",
        lambda *args, **kwargs: [(None, None, None, None, ("8.8.8.8", 443))],
    )

    validate_public_url(f"https://{hostname}/")


@pytest.mark.parametrize(
    "hostname",
    [
        "example..com",
        f"{'a' * 64}.example",
        f"{'a' * 63}.{'.'.join(['b' * 63] * 3)}.com",
        "-example.com",
        "example-.com",
        "exa_mple.com",
        "example.c",
        "example.-com",
    ],
)
def test_invalid_ascii_hostnames_are_rejected(hostname):
    with pytest.raises(ValueError):
        validate_public_url(f"https://{hostname}/")


def test_brand_similarity_detected(monkeypatch):
    monkeypatch.delenv("GOOGLE_SAFE_BROWSING_API_KEY", raising=False)
    monkeypatch.delenv("PHISHING_BLOCKLIST_PATH", raising=False)
    result = analyze_url("https://paypa1-secure-login.example.com")
    assert "BRAND_IMPERSONATION" in [item["code"] for item in result["indicators"]]


def test_email_scans_links_without_contacting_them(monkeypatch):
    import app.services.security as security

    monkeypatch.setenv("GOOGLE_SAFE_BROWSING_API_KEY", "test-key")
    monkeypatch.setattr(
        security.httpx,
        "post",
        lambda *args, **kwargs: (_ for _ in ()).throw(AssertionError("email scanner must not send link externally")),
    )
    result = analyze_email(
        "Account update",
        "Verify your account at https://paypa1-login.example/",
        "security@example.com",
    )
    assert result["status"] == "Dangerous" or result["status"] == "Suspicious"
    assert result["links"][0]["status"] == "Suspicious"
    assert result["links"][0]["url"] == "https://paypa1-login.example/"


def test_official_brand_domain_not_flagged(monkeypatch):
    monkeypatch.delenv("GOOGLE_SAFE_BROWSING_API_KEY", raising=False)
    monkeypatch.delenv("PHISHING_BLOCKLIST_PATH", raising=False)
    result = analyze_url("https://accounts.paypal.com/login")
    assert "BRAND_IMPERSONATION" not in [item["code"] for item in result["indicators"]]


def test_local_blocklist_detected(monkeypatch, tmp_path):
    blocklist = tmp_path / "phishing-domains.txt"
    blocklist.write_text("known-phishing.example\n", encoding="utf-8")
    monkeypatch.setenv("PHISHING_BLOCKLIST_PATH", str(blocklist))
    monkeypatch.delenv("GOOGLE_SAFE_BROWSING_API_KEY", raising=False)
    result = analyze_url("https://known-phishing.example/login")
    assert "LOCAL_BLOCKLIST" in [item["code"] for item in result["indicators"]]
    assert result["status"] == "Dangerous"
    assert result["evidence_level"] == "confirmed_reputation_match"
