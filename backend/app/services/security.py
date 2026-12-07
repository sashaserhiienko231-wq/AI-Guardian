import math
import os
import re
import string
import socket
import time
from datetime import datetime, timezone
from ipaddress import ip_address, ip_network
from urllib.parse import urldefrag, urlparse

import httpx

SUSPICIOUS_SHORTENERS = {"bit.ly", "tinyurl.com", "t.co", "is.gd", "cutt.ly", "goo.gl"}

SIMILAR_BRANDS = {
    "paypal": ("paypal.com",),
    "google": ("google.com", "accounts.google.com"),
    "microsoft": ("microsoft.com", "live.com", "office.com"),
    "apple": ("apple.com", "icloud.com"),
    "amazon": ("amazon.com",),
    "facebook": ("facebook.com", "meta.com"),
    "instagram": ("instagram.com",),
    "netflix": ("netflix.com",),
    "coinbase": ("coinbase.com",),
    "binance": ("binance.com",),
}

_SAFE_BROWSING_CACHE: dict[str, tuple[float, bool | None]] = {}
_SAFE_BROWSING_CACHE_SECONDS = 300
_SAFE_BROWSING_CACHE_MAX_ENTRIES = 1024


def external_reputation_enabled() -> bool:
    """Return whether external URL reputation lookups (Google Safe Browsing) are enabled."""
    return os.getenv("ALLOW_EXTERNAL_REPUTATION_CHECKS", "true").strip().lower() in {
        "1",
        "true",
        "yes",
    }


def _google_safe_browsing_check(url: str) -> bool | None:
    if not external_reputation_enabled():
        return None
    api_key = os.getenv("GOOGLE_SAFE_BROWSING_API_KEY", "").strip()
    if not api_key:
        return None
    canonical_url, _ = urldefrag(url)
    cached = _SAFE_BROWSING_CACHE.get(canonical_url)
    now = time.monotonic()
    if cached and now - cached[0] < _SAFE_BROWSING_CACHE_SECONDS:
        return cached[1]
    try:
        response = httpx.post(
            "https://safebrowsing.googleapis.com/v4/threatMatches:find",
            headers={"X-Goog-Api-Key": api_key},
            json={
                "client": {"clientId": "ai-guardian", "clientVersion": "2.0.0"},
                "threatInfo": {
                    "threatTypes": ["MALWARE_THREAT", "SOCIAL_ENGINEERING", "UNWANTED_SOFTWARE_THREAT"],
                    "platformTypes": ["ANY_PLATFORM"],
                    "threatEntryTypes": ["URL"],
                    "threatEntries": [{"url": canonical_url}],
                },
            },
            timeout=float(os.getenv("AI_TIMEOUT_SECONDS", "10")),
        )
        response.raise_for_status()
        payload = response.json()
        if not isinstance(payload, dict) or (
            "matches" in payload and not isinstance(payload["matches"], list)
        ):
            return None
        dangerous = bool(payload.get("matches"))
    except (httpx.HTTPError, httpx.TimeoutException, ValueError):
        return None
    if len(_SAFE_BROWSING_CACHE) >= _SAFE_BROWSING_CACHE_MAX_ENTRIES:
        _SAFE_BROWSING_CACHE.clear()
    _SAFE_BROWSING_CACHE[canonical_url] = (now, dangerous)
    return dangerous


def check_phishing_blocklists(
    raw_url: str,
    host: str,
    outcomes: dict[str, str] | None = None,
    *,
    check_external: bool = True,
) -> list[dict[str, str]]:
    findings: list[dict[str, str]] = []
    host = host.lower().rstrip(".")
    blocklist, blocklist_status = _loaded_blocklist()
    if outcomes is not None:
        outcomes["local_blocklist"] = blocklist_status
    for blocked in blocklist:
        if host == blocked or host.endswith("." + blocked):
            findings.append({
                "code": "LOCAL_BLOCKLIST",
                "title": "Listed by local phishing blocklist",
                "explanation": "The hostname is present in the configured phishing blocklist.",
            })
            break
    external_allowed = check_external and external_reputation_enabled()
    safe_browsing = _google_safe_browsing_check(raw_url) if external_allowed else None
    if outcomes is not None:
        key_configured = bool(os.getenv("GOOGLE_SAFE_BROWSING_API_KEY", "").strip())
        outcomes["google_safe_browsing"] = (
            "not_checked" if not check_external
            else "disabled" if not external_reputation_enabled()
            else "not_configured" if safe_browsing is None and not key_configured
            else "unavailable" if safe_browsing is None
            else "checked"
        )
    if safe_browsing is True:
        findings.append({
            "code": "SAFE_BROWSING",
            "title": "Known phishing or unsafe URL",
            "explanation": "Google Safe Browsing reported this URL as unsafe.",
        })
    return findings


def find_brand_similarity(host: str) -> list[dict[str, str]]:
    host = host.lower().rstrip(".")
    findings: list[dict[str, str]] = []
    labels = host.split(".")
    registered = ".".join(labels[-2:]) if len(labels) >= 2 else host
    for brand, official_domains in SIMILAR_BRANDS.items():
        if registered in official_domains or any(host == domain or host.endswith("." + domain)
                                                 for domain in official_domains):
            continue
        candidates = set(labels[:-1] + [registered])
        candidates.update(part.strip("-") for label in labels for part in label.split("-"))
        for candidate in candidates:
            if len(candidate) < 4:
                continue
            if brand in candidate:
                distance = 0
            else:
                distance = _levenshtein(candidate, brand)
            if brand in candidate or (len(candidate) >= len(brand) - 1 and distance <= 1):
                findings.append({
                    "code": "BRAND_IMPERSONATION",
                    "title": f"Possible {brand.title()} impersonation",
                    "explanation": f"The hostname resembles the trusted brand '{brand}' but is not on its official domain.",
                })
                break
        if findings:
            break
    return findings


PRIVATE_NETWORKS = (
    ip_network("10.0.0.0/8"),
    ip_network("127.0.0.0/8"),
    ip_network("169.254.0.0/16"),
    ip_network("172.16.0.0/12"),
    ip_network("192.168.0.0/16"),
    ip_network("100.64.0.0/10"),
    ip_network("0.0.0.0/8"),
    ip_network("::1/128"),
    ip_network("fc00::/7"),
    ip_network("fe80::/10"),
)


def validate_public_url(raw_url: str, *, resolve_dns: bool = True) -> None:
    text = raw_url.strip()
    if not text or len(text) > 2048:
        raise ValueError("URL must contain between 1 and 2048 characters")
    parsed = urlparse(text)
    if parsed.scheme not in {"http", "https"}:
        raise ValueError("Only HTTP and HTTPS URLs are supported")
    if parsed.username or parsed.password:
        raise ValueError("URLs containing credentials are not allowed")
    if not parsed.hostname:
        raise ValueError("URL has no valid hostname")
    try:
        port = parsed.port
    except ValueError as exc:
        raise ValueError("URL contains an invalid port") from exc
    if port is not None and port not in {80, 443}:
        raise ValueError("Only standard HTTP/HTTPS ports are allowed")

    host = parsed.hostname.lower().rstrip(".")
    if host in {"localhost", "localhost.localdomain"} or host.endswith(".localhost"):
        raise ValueError("Local and loopback hosts are not allowed")
    try:
        literal = ip_address(host)
    except ValueError:
        literal = None
    if literal is not None:
        if not literal.is_global:
            raise ValueError("Private, loopback, link-local, or reserved IP addresses are not allowed")
    else:
        try:
            ascii_host = host.encode("idna").decode("ascii").lower()
        except UnicodeError as exc:
            raise ValueError("Hostname is not valid IDNA") from exc
        labels = ascii_host.split(".")
        valid_hostname = bool(ascii_host) and len(ascii_host) <= 253 and len(labels) >= 2
        if valid_hostname:
            for label in labels:
                if not 1 <= len(label) <= 63 or label[0] == "-" or label[-1] == "-":
                    valid_hostname = False
                    break
                if any(char not in string.ascii_lowercase + string.digits + "-" for char in label):
                    valid_hostname = False
                    break
            else:
                valid_hostname = 2 <= len(labels[-1]) <= 63
        if not valid_hostname:
            raise ValueError("Hostname format is invalid")
        if not resolve_dns:
            return
        try:
            addresses = socket.getaddrinfo(ascii_host, port or (443 if parsed.scheme == "https" else 80),
                                           type=socket.SOCK_STREAM)
        except socket.gaierror as exc:
            return
        if not addresses:
            raise ValueError("Hostname resolved to no addresses")
        for address in addresses:
            resolved = ip_address(address[4][0].split("%", 1)[0])
            if not resolved.is_global:
                raise ValueError("Hostname resolves to a private or restricted address")


def analyze_url(
    raw_url: str,
    *,
    resolve_dns: bool = True,
    check_external: bool = True,
) -> dict:
    text = raw_url.strip()
    validate_public_url(text, resolve_dns=resolve_dns)
    if not re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*://", text):
        raise ValueError("URL must include a supported scheme")

    parsed = urlparse(text)
    if parsed.scheme not in {"http", "https"}:
        raise ValueError("Only HTTP and HTTPS URLs are supported")
    if not parsed.hostname:
        raise ValueError("URL has no valid hostname")

    score = 0
    indicators: list[dict[str, str]] = []
    explanations: list[str] = []
    actions: list[str] = []
    methods = ["hostname_validation", "rule_based_indicators", "domain_similarity"]
    checked_at = datetime.now(timezone.utc).isoformat()
    host = parsed.hostname.lower().rstrip(".")
    suspicious_keywords = ("login", "verify", "secure", "account", "update", "bonus", "wallet", "confirm")

    def add(score_delta: int, code: str, title: str, explanation: str):
        nonlocal score
        score += score_delta
        indicators.append({"code": code, "title": title})
        explanations.append(explanation)

    if parsed.scheme == "http":
        add(
            18,
            "NO_TLS",
            "Unencrypted connection",
            "The URL uses HTTP without TLS encryption; this is a privacy risk, not proof of fraud.",
        )
    try:
        ip_address(host)
        add(35, "IP_HOST", "IP address used as host", "Legitimate services commonly use domain names.")
    except ValueError:
        pass
    if "。" in text or any(ord(char) > 127 for char in host):
        add(18, "UNICODE_DOMAIN", "Internationalized domain", "Unicode domains require careful homograph review.")
    try:
        if parsed.port is not None and parsed.port not in {80, 443}:
            add(18, "UNUSUAL_PORT", "Suspicious or unusual port", "The URL uses a port rarely associated with normal web traffic.")
    except ValueError:
        add(18, "INVALID_PORT", "Invalid URL port", "The URL contains an invalid or malformed port.")
    if any(keyword in host for keyword in suspicious_keywords):
        add(12, "SUSPICIOUS_KEYWORD", "Suspicious domain keyword", "Security-related words in a hostname can imitate trusted brands.")
    if "xn--" in host:
        add(30, "PUNYCODE", "Punycode domain", "Unicode or homograph deception may be involved.")
    if host in SUSPICIOUS_SHORTENERS:
        add(25, "SHORTENER", "URL shortener", "The final destination is hidden.")
    labels = host.split(".")
    if len(labels) > 5:
        add(20, "EXCESSIVE_SUBDOMAINS", "Excessive subdomains", "Long subdomain chains are commonly used to obscure destinations.")
    if re.search(r"[@\s]", text) or re.search(r"%40", text, re.I):
        add(25, "SUSPICIOUS_AT", "Suspicious encoded or @ character", "The URL may disguise its actual destination.")
    if re.search(r"(redirect|url|next|dest|destination|continue)=https?%?3A", text, re.I):
        add(22, "REDIRECT_PARAM", "Redirect parameter", "The URL redirects to a separate destination.")
    if any(char in host for char in "_~"):
        add(12, "UNUSUAL_HOST_CHARS", "Unusual hostname characters", "The hostname contains uncommon characters.")
    if not indicators:
        actions.append("The URL has no rule-based indicators; verify the sender and destination before visiting.")

    reputation_outcomes: dict[str, str] = {}
    for finding in check_phishing_blocklists(
        text,
        host,
        reputation_outcomes,
        check_external=check_external,
    ):
        add(70 if finding["code"] == "LOCAL_BLOCKLIST" else 80,
            finding["code"], finding["title"], finding["explanation"])
    for finding in find_brand_similarity(host):
        add(35, finding["code"], finding["title"], finding["explanation"])
    if reputation_outcomes.get("google_safe_browsing") not in {"not_configured", "not_checked", "disabled"}:
        methods.append("google_safe_browsing")
    if reputation_outcomes.get("local_blocklist") != "not_configured":
        methods.append("local_phishing_blocklist")
    if parsed.scheme == "http":
        actions.append("Prefer HTTPS or use a known official page.")
    actions.extend(["Do not enter credentials or payment details.", "Open only after confirming the source."])

    score = min(100, score)
    reputation_failed = any(status == "unavailable" for status in reputation_outcomes.values())
    reputation_checked = reputation_outcomes.get("google_safe_browsing") == "checked"
    confirmed_match = any(
        item["code"] in {"LOCAL_BLOCKLIST", "SAFE_BROWSING"}
        for item in indicators
    )
    if confirmed_match:
        status = "Dangerous"
        category = "CRITICAL" if score >= 85 else "HIGH"
    elif reputation_failed:
        status = "Scan Failed"
        category = "UNKNOWN"
        explanations.append(
            "A configured reputation source could not be reached; only local indicators were evaluated."
        )
    elif score >= 20:
        status = "Suspicious"
        category = "MEDIUM"
    elif reputation_checked and parsed.scheme == "https" and not indicators:
        status = "Safe"
        category = "SAFE"
    else:
        status = "Unknown"
        category = "UNKNOWN"
        explanations.append(
            "No high-risk indicators were found, but URL reachability was not tested and safety is not confirmed."
        )
    return {
        "risk_score": score,
        "risk_category": category,
        "indicators": indicators,
        "explanations": explanations,
        "recommended_actions": list(dict.fromkeys(actions)),
        "status": status,
        "checked_at": checked_at,
        "methods": methods,
        "reputation_sources": reputation_outcomes,
        "score_semantics": (
            "Rule-based risk score from local URL indicators, scaled 0-100. "
            "It is not a probability, calibrated confidence, or safety guarantee."
        ),
        "evidence_level": (
            "confirmed_reputation_match"
            if confirmed_match
            else "heuristic_indicators"
            if indicators
            else "no_indicators"
        ),
        "redirects_followed": False,
    }


def analyze_email(
    subject: str,
    body: str,
    sender: str,
    headers: dict[str, str] | None = None,
    attachments: list[dict[str, str]] | None = None,
) -> dict:
    text = f"{subject}\n{body}".lower()
    score = 0
    indicators: list[dict[str, str]] = []
    explanations: list[str] = []

    checks = [
        (r"\b(urgent|immediately|right now|терміново|негайно)\b", 15, "URGENT_LANGUAGE", "Urgent language", "Urgency is often used to bypass careful decisions."),
        (r"\b(password|credentials|пароль|облікові дані|login)\b", 22, "CREDENTIAL_REQUEST", "Credential request", "Requests for passwords or credentials are a phishing warning sign."),
        (r"\b(bank|payment|invoice|wire|crypto|bitcoin|банк|оплата|переказ)\b", 12, "FINANCIAL_REQUEST", "Financial language", "Financial requests should be independently verified."),
        (r"\b(verify|confirmed|account suspended|locked|підтверд|аккаунт заблок)\b", 18, "ACCOUNT_VERIFICATION", "Account verification", "Fake account warnings frequently request dangerous actions."),
        (r"https?://", 12, "LINK_PRESENT", "Link included", "Links in unsolicited messages require destination verification."),
        (r"\b(download|attachment|invoice\.exe|\.scr|\.js)\b", 15, "ATTACHMENT_RISK", "Suspicious attachment", "Unexpected executable or disguised attachments are dangerous."),
    ]
    for pattern, points, code, title, explanation in checks:
        if re.search(pattern, text):
            score += points
            indicators.append({"code": code, "title": title})
            explanations.append(explanation)

    if headers:
        normalized = {key.lower(): value.lower() for key, value in headers.items()}
        authentication_results = normalized.get("authentication-results", "")
        for mechanism in ("spf", "dkim", "dmarc"):
            if mechanism in authentication_results and "fail" in authentication_results:
                score += 20
                indicators.append({"code": f"{mechanism.upper()}_FAIL", "title": f"{mechanism.upper()} failure"})
                explanations.append(f"The supplied authentication headers indicate {mechanism.upper()} failure.")
        reply_to = normalized.get("reply-to", "")
        return_path = normalized.get("return-path", "")
        if reply_to and return_path and reply_to.split("@")[-1] != return_path.split("@")[-1]:
            score += 18
            indicators.append({"code": "REPLY_PATH_MISMATCH", "title": "Reply-To/Return-Path mismatch"})
            explanations.append("Reply-To and Return-Path domains differ in the supplied headers.")

    sender_domain = ""
    if "@" in sender:
        sender_domain = sender.rsplit("@", 1)[1].lower().strip(">")
    urls = list(dict.fromkeys(
        match.rstrip(".,);]") for match in re.findall(r"https?://[^\s<>]+", body)
    ))[:10]
    for url in urls:
        try:
            host = urlparse(url).hostname or ""
            if sender_domain and host and not host.endswith("." + sender_domain) and host != sender_domain:
                score += 18
                indicators.append({"code": "DOMAIN_MISMATCH", "title": "Sender/link domain mismatch"})
                explanations.append("A message link points to a domain unrelated to the claimed sender.")
                break
        except ValueError:
            pass

    analyzed_links = []
    for url in urls:
        try:
            result = analyze_url(url, resolve_dns=False, check_external=False)
        except ValueError as exc:
            result = {
                "status": "Scan Failed",
                "risk_score": None,
                "indicators": [],
                "explanations": [f"Link rejected by scanner validation: {exc}"],
                "methods": ["URL validation"],
            }
        analyzed_links.append({
            "url": url,
            "status": result["status"],
            "risk_score": result["risk_score"],
            "indicators": result["indicators"],
            "explanations": result["explanations"],
        })
        if result["status"] == "Dangerous":
            score += 30
            indicators.append({"code": "DANGEROUS_LINK", "title": "Dangerous link indicator"})
            explanations.append("A link in the message contains high-risk URL indicators.")
        elif result["status"] == "Suspicious":
            score += 18
            indicators.append({"code": "SUSPICIOUS_LINK", "title": "Suspicious link indicator"})
            explanations.append("A link in the message contains suspicious URL indicators.")

    score = min(100, score)
    if score >= 65:
        status = "Dangerous"
        category = "CRITICAL" if score >= 85 else "HIGH"
    elif score >= 20:
        status = "Suspicious"
        category = "MEDIUM"
    else:
        status = "Unknown"
        category = "UNKNOWN"
    actions = ["Do not reply with credentials or payment details."]
    if indicators:
        actions.append("Verify the sender using a known official channel.")
    actions.append("Report and delete suspicious messages.")

    suspicious_extensions = {".exe", ".scr", ".js", ".vbs", ".bat", ".cmd", ".lnk", ".msi", ".hta", ".iso"}
    attachment_findings = []
    for attachment in attachments or []:
        name = (attachment.get("name") or "").lower()
        content_type = (attachment.get("content_type") or "").lower()
        if any(name.endswith(extension) for extension in suspicious_extensions) or "application/x-msdownload" in content_type:
            score = min(100, score + 35)
            attachment_findings.append({"name": name, "risk": "suspicious", "executed": False})
            indicators.append({"code": "SUSPICIOUS_ATTACHMENT", "title": "Suspicious attachment"})
            explanations.append("An attachment has a dangerous executable type or extension. It was not opened or executed.")

    if score >= 65:
        status = "Dangerous"
        category = "CRITICAL" if score >= 85 else "HIGH"
    elif score >= 20:
        status = "Suspicious"
        category = "MEDIUM"

    links = []
    for match in re.findall(r"https?://[^\s<>]+", body):
        cleaned = match.rstrip(".,);]")
        links.append(cleaned)

    return {"risk_score": score, "risk_category": category, "indicators": indicators,
            "explanations": explanations, "recommended_actions": actions,
            "status": status,
            "checked_at": datetime.now(timezone.utc).isoformat(),
            "sender": sender, "subject": subject, "links": analyzed_links,
            "attachments": attachment_findings,
            "methods": ["email_header_and_content_rules", "local_url_structure_checks"]}


COMMON_PASSWORDS = {"password", "123456", "12345678", "qwerty", "admin", "letmein", "welcome", "password1"}


def analyze_qr(content: str, *, allow_external: bool = True) -> dict:
    if not content or not content.strip():
        raise ValueError("QR content is required")
    if len(content) > 10000:
        raise ValueError("QR content exceeds 10000 characters")
    text = content.strip()
    lower = text.lower()
    dangerous_schemes = ("javascript:", "data:", "vbscript:", "file:", "ftp:")
    if lower.startswith(dangerous_schemes):
        return {
            "risk_score": 95,
            "risk_category": "MALICIOUS",
            "indicators": [{"code": "DANGEROUS_SCHEME", "title": "Dangerous QR scheme"}],
            "explanations": ["The QR code requests execution or direct access through a non-web scheme."],
            "recommended_actions": ["Do not open or execute this QR content.", "Delete or report the QR source."],
        }
    if lower.startswith(("http://", "https://")):
        return analyze_url(text, check_external=allow_external)
    if re.search(r"(password|seed phrase|private key|otp|парол|приватн)", lower):
        return {
            "risk_score": 75,
            "risk_category": "SUSPICIOUS",
            "indicators": [{"code": "SENSITIVE_REQUEST", "title": "Sensitive-data request"}],
            "explanations": ["The QR content appears to request sensitive account information."],
            "recommended_actions": ["Do not provide secrets.", "Verify the source through an official channel."],
        }
    return {
        "risk_score": 50,
        "risk_category": "UNKNOWN",
        "indicators": [{"code": "NON_URL_CONTENT", "title": "Unverified QR content"}],
        "explanations": ["The QR content is not a web URL, and safety is not confirmed."],
        "recommended_actions": ["Verify the context manually.", "Do not share sensitive decoded content."],
    }


def analyze_password(password: str) -> dict:
    if not password:
        raise ValueError("Password is required")
    if len(password) > 1024:
        raise ValueError("Password exceeds 1024 characters")
    score = 0
    indicators: list[dict[str, str]] = []
    explanations: list[str] = []
    if len(password) >= 16:
        score += 35
    elif len(password) >= 12:
        score += 25
    elif len(password) >= 8:
        score += 12
    else:
        score -= 25
        indicators.append({"code": "SHORT_PASSWORD", "title": "Short password"})
        explanations.append("Passwords shorter than 12 characters are vulnerable to faster guessing.")

    classes = sum(bool(re.search(pattern, password)) for pattern in [
        r"[a-z]", r"[A-Z]", r"[0-9]", r"[^A-Za-z0-9]"
    ])
    score += classes * 12
    if classes < 3:
        indicators.append({"code": "LOW_DIVERSITY", "title": "Low character diversity"})
        explanations.append("Use a mix of letter case, numbers, and symbols.")
    if password.lower() in COMMON_PASSWORDS:
        score -= 35
        indicators.append({"code": "COMMON_PASSWORD", "title": "Common password"})
        explanations.append("This password is widely used and appears in password-guessing lists.")
    if re.search(r"(.)\1{2,}", password) or re.search(r"(0123|1234|abcd|qwerty)", password.lower()):
        score -= 15
        indicators.append({"code": "PATTERN", "title": "Predictable pattern"})
        explanations.append("Repeated or sequential characters are easy to guess.")

    pool = 0
    pool += 26 if re.search(r"[a-z]", password) else 0
    pool += 26 if re.search(r"[A-Z]", password) else 0
    pool += 10 if re.search(r"[0-9]", password) else 0
    pool += 32 if re.search(r"[^A-Za-z0-9]", password) else 0
    entropy = round(len(password) * math.log2(pool), 1) if pool else 0.0
    final_score = max(0, min(100, score))
    category = "Critical" if final_score < 25 else "High" if final_score < 45 else "Medium" if final_score < 65 else "Low" if final_score < 85 else "Safe"
    return {"risk_score": 100 - final_score, "risk_category": "Safe" if category == "Low" else "Low" if category == "Safe" else category,
            "indicators": indicators, "explanations": explanations,
            "entropy_bits": entropy,
            "recommended_actions": ["Use at least 16 characters.", "Use a unique password for every account.", "Use a reputable password manager."]}
