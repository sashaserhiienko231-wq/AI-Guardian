import concurrent.futures
import logging
import math
import os
import re
import socket
import string
import threading
import time
from ipaddress import ip_address
from urllib.parse import SplitResult, unquote, urlsplit

import httpx

from app.core.config import VERSION
from app.services.rules import (
    RULES, Findings, UrlValidationError, build_result,
    contains_word, risk_category,
)
from app.services.threat_lists import check_state, is_blocklisted

logger = logging.getLogger(__name__)

URL_RULES = RULES["url"]
EMAIL_RULES = RULES["email"]
QR_RULES = RULES["qr"]

_DNS_TIMEOUT_SECONDS = 3.0
_dns_pool = concurrent.futures.ThreadPoolExecutor(max_workers=16, thread_name_prefix="dns")

_SAFE_BROWSING_CACHE: dict[str, tuple[float, bool]] = {}
_SAFE_BROWSING_CACHE_SECONDS = 300
_SAFE_BROWSING_CACHE_LIMIT = 2048
_safe_browsing_lock = threading.Lock()

_HOMOGLYPHS = str.maketrans({"0": "o", "1": "l", "3": "e", "4": "a", "5": "s", "7": "t", "8": "b"})


# --------------------------------------------------------------------------
# Address validation
# --------------------------------------------------------------------------

def _split_url(raw_url: str) -> SplitResult:
    text = raw_url.strip()
    if not text or len(text) > 2048:
        raise UrlValidationError("EMPTY_URL")
    try:
        parsed = urlsplit(text)
        hostname = parsed.hostname
    except ValueError as exc:
        raise UrlValidationError("INVALID_HOST") from exc
    if parsed.scheme not in {"http", "https"}:
        raise UrlValidationError("UNSUPPORTED_SCHEME")
    if not hostname:
        raise UrlValidationError("INVALID_HOST")
    return parsed


def _validate_host(host: str) -> str:
    """Return the ASCII form of a public host or raise ``UrlValidationError``."""
    if host in {"localhost", "localhost.localdomain"} or host.endswith((".localhost", ".local")):
        raise UrlValidationError("PRIVATE_ADDRESS")
    try:
        literal = ip_address(host)
    except ValueError:
        literal = None
    if literal is not None:
        if not literal.is_global or literal.is_multicast:
            raise UrlValidationError("PRIVATE_ADDRESS")
        return host

    try:
        ascii_host = host.encode("idna").decode("ascii").lower()
    except UnicodeError as exc:
        raise UrlValidationError("INVALID_HOST") from exc
    labels = ascii_host.split(".")
    allowed = set(string.ascii_lowercase + string.digits + "-")
    valid = (
        len(ascii_host) <= 253
        and len(labels) >= 2
        and 2 <= len(labels[-1]) <= 63
        and not labels[-1].isdigit()
        and all(
            1 <= len(label) <= 63
            and label[0] != "-"
            and label[-1] != "-"
            and set(label) <= allowed
            for label in labels
        )
    )
    if not valid:
        raise UrlValidationError("INVALID_HOST")
    return ascii_host


def _validate_parsed(parsed: SplitResult, *, allow_userinfo: bool = False) -> tuple[str, int]:
    if not allow_userinfo and (parsed.username or parsed.password):
        raise UrlValidationError("URL_CREDENTIALS")
    try:
        port = parsed.port
    except ValueError as exc:
        raise UrlValidationError("INVALID_PORT") from exc
    if port is not None and port not in {80, 443}:
        raise UrlValidationError("NONSTANDARD_PORT")
    ascii_host = _validate_host(parsed.hostname.lower().rstrip("."))
    return ascii_host, port or (443 if parsed.scheme == "https" else 80)


def _resolve(ascii_host: str, port: int) -> str:
    """Resolve a host. Returns ``resolved``, ``unresolved`` or ``timeout``."""
    future = _dns_pool.submit(socket.getaddrinfo, ascii_host, port, type=socket.SOCK_STREAM)
    try:
        addresses = future.result(timeout=_DNS_TIMEOUT_SECONDS)
    except concurrent.futures.TimeoutError:
        future.cancel()
        return "timeout"
    except (OSError, UnicodeError):
        return "unresolved"
    if not addresses:
        return "unresolved"
    for address in addresses:
        resolved = ip_address(address[4][0].split("%", 1)[0])
        if not resolved.is_global or resolved.is_multicast:
            raise UrlValidationError("PRIVATE_ADDRESS")
    return "resolved"


def resolve(host: str) -> str:
    """Whether a name exists, asked now. See ``_resolve``."""
    return _resolve(host, 443)


def validate_url_syntax(raw_url: str) -> str:
    """Validate an address without any network access and return its ASCII host."""
    return _validate_parsed(_split_url(raw_url))[0]


def validate_public_url(raw_url: str) -> str:
    """Validate an address and make sure that it does not resolve to a private host."""
    ascii_host, port = _validate_parsed(_split_url(raw_url))
    try:
        ip_address(ascii_host)
        return "resolved"
    except ValueError:
        return _resolve(ascii_host, port)


# --------------------------------------------------------------------------
# Reputation sources
# --------------------------------------------------------------------------

def _belongs_to(host: str, domain: str) -> bool:
    return host == domain or host.endswith("." + domain)


def safe_browsing_configured() -> bool:
    return bool(os.getenv("GOOGLE_SAFE_BROWSING_API_KEY", "").strip())


class SafeBrowsingError(Exception):
    """Why Google gave no verdict. The code is explained by the application."""

    def __init__(self, code: str) -> None:
        super().__init__(code)
        self.code = code


def ask_safe_browsing(urls: list[str]) -> bool:
    """Whether one of up to 500 addresses is dangerous, as Google knows it now."""
    try:
        response = httpx.post(
            "https://safebrowsing.googleapis.com/v4/threatMatches:find",
            # The key travels in a header because request URLs end up in logs.
            headers={"X-Goog-Api-Key": os.getenv("GOOGLE_SAFE_BROWSING_API_KEY", "").strip()},
            json={
                "client": {"clientId": "ai-guardian", "clientVersion": VERSION},
                "threatInfo": {
                    "threatTypes": [
                        "MALWARE", "SOCIAL_ENGINEERING", "UNWANTED_SOFTWARE",
                        "POTENTIALLY_HARMFUL_APPLICATION",
                    ],
                    "platformTypes": ["ANY_PLATFORM"],
                    "threatEntryTypes": ["URL"],
                    "threatEntries": [{"url": url} for url in urls],
                },
            },
            timeout=5.0,
        )
    except httpx.HTTPError as exc:
        raise SafeBrowsingError("timeout" if isinstance(exc, httpx.TimeoutException) else "unreachable") from exc
    if response.is_success:
        try:
            return bool(response.json().get("matches"))
        except (ValueError, AttributeError) as exc:
            raise SafeBrowsingError("unexpected_answer") from exc
    if "API_KEY_INVALID" in response.text or response.status_code == 401:
        raise SafeBrowsingError("invalid_key")
    if response.status_code == 403:
        raise SafeBrowsingError("api_disabled" if "SERVICE_DISABLED" in response.text else "permission_denied")
    if response.status_code == 429:
        raise SafeBrowsingError("limit")
    raise SafeBrowsingError("unreachable" if response.status_code >= 500 else "bad_request")


def _ask_safe_browsing(urls: list[str]) -> bool | None:
    """The same, but ``None`` without an answer, which is never a clean result."""
    try:
        return ask_safe_browsing(urls)
    except SafeBrowsingError as exc:
        logger.warning("Safe Browsing gave no answer: %s", exc.code)
        return None


def check_safe_browsing(url: str) -> str:
    """Query Google Safe Browsing.

    Returns ``not_configured``, ``unavailable``, ``clean`` or ``unsafe``. A failed
    request is reported as ``unavailable`` and is never treated as a clean result.
    """
    if not safe_browsing_configured():
        return "not_configured"
    now = time.monotonic()
    with _safe_browsing_lock:
        cached = _SAFE_BROWSING_CACHE.get(url)
    if cached and now - cached[0] < _SAFE_BROWSING_CACHE_SECONDS:
        return "unsafe" if cached[1] else "clean"
    dangerous = _ask_safe_browsing([url])
    if dangerous is None:
        return "unavailable"
    with _safe_browsing_lock:
        if len(_SAFE_BROWSING_CACHE) >= _SAFE_BROWSING_CACHE_LIMIT:
            _SAFE_BROWSING_CACHE.pop(next(iter(_SAFE_BROWSING_CACHE)))
        _SAFE_BROWSING_CACHE[url] = (now, dangerous)
    return "unsafe" if dangerous else "clean"


def add_link_reputation(links: list[str], findings: Findings) -> None:
    """Look links up in the lists of known threats without contacting their sites.

    Even a DNS request could tell the author of a message that it was read.
    """
    for link in links:
        try:
            host = analyze_url_offline(link)["target"]
        except UrlValidationError:
            continue
        if is_blocklisted(host):
            findings.add("LOCAL_BLOCKLIST")
            break
    if links and safe_browsing_configured() and _ask_safe_browsing(links[:500]):
        findings.add("SAFE_BROWSING")


# --------------------------------------------------------------------------
# Brand rules
# --------------------------------------------------------------------------

def _levenshtein(left: str, right: str) -> int:
    previous = list(range(len(right) + 1))
    for i, left_char in enumerate(left, 1):
        current = [i]
        for j, right_char in enumerate(right, 1):
            current.append(min(current[-1] + 1, previous[j] + 1,
                               previous[j - 1] + (left_char != right_char)))
        previous = current
    return previous[-1]


def split_registrable(host: str) -> tuple[str, str]:
    """Split a host into its registrable domain and its public suffix."""
    labels = host.split(".")
    if len(labels) >= 3 and len(labels[-1]) == 2 and labels[-2] in URL_RULES["second_level_labels"]:
        return ".".join(labels[-3:]), ".".join(labels[-2:])
    return ".".join(labels[-2:]), labels[-1]


def is_official_domain(host: str) -> bool:
    """True for domains that belong to one of the brands in the rule table."""
    registrable, suffix = split_registrable(host)
    for brand, entry in URL_RULES["brands"].items():
        if any(_belongs_to(host, domain) for domain in entry["domains"]):
            return True
        regional = entry.get("regional")
        if regional and registrable == f"{brand}.{suffix}":
            top_level = suffix.rsplit(".", 1)[-1]
            if (regional == "*" and len(top_level) == 2) or suffix in regional:
                return True
    return False


def is_user_content_host(host: str) -> bool:
    return any(_belongs_to(host, domain) for domain in URL_RULES["user_content_hosts"])


def _imitates(token: str, brand: str) -> bool:
    normalized = token.translate(_HOMOGLYPHS).replace("rn", "m").replace("vv", "w")
    for candidate in {token, normalized}:
        if candidate == brand:
            return True
        if brand in candidate:
            before, _, after = candidate.partition(brand)
            rest = [part for part in (before, after) if part]
            if all(part in URL_RULES["brand_affixes"] or part.isdigit() for part in rest):
                return True
    return len(brand) >= 6 and abs(len(token) - len(brand)) <= 1 and _levenshtein(token, brand) == 1


def find_brand_similarity(host: str) -> str | None:
    """Return the imitated brand, or ``None`` for official and unrelated hosts."""
    host = host.lower().rstrip(".")
    if is_official_domain(host) or is_user_content_host(host):
        return None
    # Exact addresses of real services such as cloud.oracle.com. Whatever stands in
    # front of one is still checked.
    known = (domain for domain in URL_RULES["lookalike_exceptions"] if _belongs_to(host, domain))
    suffix = next(known, None) or split_registrable(host)[1]
    name = host[: -len(suffix) - 1]
    tokens = [token for label in name.split(".") for token in label.split("-") if token]
    for brand in URL_RULES["brands"]:
        if any(_imitates(token, brand) for token in tokens):
            return brand
    return None


_CONFUSABLES = str.maketrans(URL_RULES["confusables"])


def _latin_lookalike(ascii_host: str) -> str | None:
    """Spell an internationalized host with the Latin letters that it looks like."""
    if "xn--" not in ascii_host:
        return None
    try:
        spelled = ascii_host.encode("ascii").decode("idna").translate(_CONFUSABLES)
    except UnicodeError:
        return None
    return spelled if spelled.isascii() else None


def _imitates_brand(ascii_host: str) -> bool:
    if find_brand_similarity(ascii_host):
        return True
    lookalike = _latin_lookalike(ascii_host)
    return lookalike is not None and (
        is_official_domain(lookalike) or find_brand_similarity(lookalike) is not None)


# --------------------------------------------------------------------------
# URL analysis
# --------------------------------------------------------------------------

def _collect_url_findings(text: str, parsed: SplitResult, ascii_host: str) -> tuple[Findings, bool]:
    """Apply the offline rules. The Flutter client implements the same steps."""
    findings = Findings()
    host = parsed.hostname.lower().rstrip(".")
    official = is_official_domain(ascii_host)
    user_content = is_user_content_host(ascii_host)

    if parsed.username or parsed.password:
        findings.add("USERINFO_DECEPTION")
    if parsed.scheme == "http":
        findings.add("NO_TLS")
    try:
        ip_address(host)
        is_ip = True
    except ValueError:
        is_ip = False
    if is_ip:
        findings.add("IP_HOST")
    if any(ord(char) > 127 for char in host):
        findings.add("UNICODE_DOMAIN")
    elif "xn--" in host:
        findings.add("PUNYCODE")
    if ascii_host in URL_RULES["shorteners"]:
        findings.add("SHORTENER")
    if not is_ip:
        labels = ascii_host.split(".")
        if len(labels) > 5:
            findings.add("EXCESSIVE_SUBDOMAINS")
        if labels[-1] in URL_RULES["risky_tlds"]:
            findings.add("RISKY_TLD")
        if not official and not user_content:
            tokens = {token for label in labels[:-1] for token in label.split("-")}
            if tokens & set(URL_RULES["keywords"]):
                findings.add("SUSPICIOUS_KEYWORD")
            if _imitates_brand(ascii_host):
                findings.add("BRAND_IMPERSONATION")
    if user_content:
        findings.add("USER_CONTENT_HOST")
    if "%40" in parsed.netloc:
        findings.add("ENCODED_AT")
    if re.search(r"[?&][^=&#]{1,40}=https?(?::|%3a)", text, re.I):
        findings.add("REDIRECT_PARAM")
    filename = unquote(parsed.path).lower().rsplit("/", 1)[-1]
    if "." in filename and filename.rsplit(".", 1)[-1] in URL_RULES["executable_extensions"]:
        findings.add("DANGEROUS_FILE")
    return findings, official and not user_content


def analyze_url_offline(raw_url: str) -> dict:
    """Rule-only verdict without network access, identical to the client engine."""
    text = raw_url.strip()
    parsed = _split_url(text)
    ascii_host, _ = _validate_parsed(parsed, allow_userinfo=True)
    findings, trusted = _collect_url_findings(text, parsed, ascii_host)
    return _url_result(parsed, ascii_host, findings, trusted)


def _url_result(parsed: SplitResult, ascii_host: str, findings: Findings, trusted: bool) -> dict:
    category = risk_category(findings.score, trusted and not findings.codes)
    actions: list[str] = []
    if findings.score >= 40:
        actions += ["DO_NOT_OPEN", "TYPE_ADDRESS", "NO_SECRETS"]
    elif category == "Safe":
        actions += ["NO_SECRETS"]
    else:
        if not findings.codes:
            actions.append("NO_SIGNS_NOT_PROOF")
        actions += ["VERIFY_SOURCE", "NO_SECRETS"]
    if parsed.scheme == "http":
        actions.append("PREFER_HTTPS")
    return build_result(findings, category, actions, ascii_host)


def analyze_url(raw_url: str) -> dict:
    text = raw_url.strip()
    parsed = _split_url(text)
    ascii_host, port = _validate_parsed(parsed, allow_userinfo=True)
    findings, trusted = _collect_url_findings(text, parsed, ascii_host)

    dns = "resolved"
    if "IP_HOST" not in findings.codes:
        dns = _resolve(ascii_host, port)
        if dns == "unresolved":
            findings.add("DNS_UNRESOLVED")
    if is_blocklisted(ascii_host):
        findings.add("LOCAL_BLOCKLIST")
    safe_browsing = check_safe_browsing(text)
    if safe_browsing == "unsafe":
        findings.add("SAFE_BROWSING")

    # "Not listed by Google" is also true for a phishing site made an hour ago.
    result = _url_result(parsed, ascii_host, findings, trusted and dns == "resolved")
    result["checks"] = {
        "rules": "completed",
        "dns": dns,
        "blocklist": check_state(),
        "safe_browsing": safe_browsing,
    }
    return result


# --------------------------------------------------------------------------
# Links inside a text
# --------------------------------------------------------------------------

# Letters of any script, digits, "_" and "-". Written out, because "\w" means
# something else in the Dart copy of this pattern.
_NAME = r"0-9A-Za-z_\u00c0-\u1fff\u2c00-\u2dff\u3040-\ud7ff-"
_LINK_PATTERN = re.compile(
    r"(?P<link>https?://[^\s<>\"']+)"
    # An e-mail address is recognised only to skip it.
    rf"|(?<![{_NAME}.+])[{_NAME}.+]+@[{_NAME}]+(?:\.[{_NAME}]+)+(?![{_NAME}/]|\.[{_NAME}])"
    rf"|(?<![{_NAME}/\\])(?P<name>[{_NAME}]+(?:\.[{_NAME}]+)+)(?P<rest>(?::[0-9]+)?(?:[/?#][^\s<>\"']*)?)",
    re.I)
_NEXT_SENTENCE = re.compile(r"(?:\.[^.A-Z]+\.[A-Z]|\.[^.]+\.[^\x00-\x7f])[^.]*$")
_TOP_LEVEL_DOMAINS = frozenset(URL_RULES["top_level_domains"])


def _is_top_level_domain(label: str) -> bool:
    if label in _TOP_LEVEL_DOMAINS:
        return True
    try:
        return label.startswith("xn--") and label.encode().decode("idna") in _TOP_LEVEL_DOMAINS
    except UnicodeError:
        return False


def _complete_link(name: str, rest: str) -> str | None:
    """Turn a dotted name into a link, or return ``None`` for a file name or a word."""
    if re.fullmatch(r"[0-9]{1,3}(?:\.[0-9]{1,3}){3}", name):
        # Without a page this is as likely a version number or a network mask.
        return f"https://{name}{rest}" if re.match(r"(?::[0-9]+)?/[A-Za-z]", rest) else None
    labels = name.lstrip("-_.").split(".")
    is_file = labels[-1].lower() in URL_RULES["file_extensions"] and labels[0].lower() != "www"
    if is_file and not re.match(r"(?::[0-9]+)?/", rest):
        return None
    # "shop.com.Pay now": the space after the full stop is missing.
    if not _is_top_level_domain(labels[-1].lower()) and _NEXT_SENTENCE.search(name):
        labels.pop()
        rest = ""
    if len(labels) < 2 or not _is_top_level_domain(labels[-1].lower()):
        return None
    return f"https://{'.'.join(labels)}{rest}"


def extract_links(text: str) -> list[str]:
    """Every different link in a text, also without ``https://`` as in most SMS."""
    links = (match["link"] or (match["name"] and _complete_link(match["name"], match["rest"]))
             for match in _LINK_PATTERN.finditer(text))
    return list(dict.fromkeys(link.rstrip(".,;:!?)]}") for link in links if link))


def _link_score(url: str) -> tuple[int, str]:
    # An unusual port is refused when one address is checked, but inside a message
    # it must not hide the site.
    url = re.sub(r"^([^/]+//[^/?#]*):[0-9]+(?=[/?#]|$)", r"\1", url)
    try:
        result = analyze_url_offline(url)
    except UrlValidationError:
        return 0, ""
    return result["risk_score"], result["target"]


def _score_links(links: list[str], findings: Findings) -> list[tuple[int, str]]:
    scored = [_link_score(link) for link in links]
    worst = max((score for score, _ in scored), default=0)
    if worst >= 40:
        findings.add("DANGEROUS_LINK")
    elif worst >= 20:
        findings.add("SUSPICIOUS_LINK")
    return scored


# --------------------------------------------------------------------------
# Email analysis
# --------------------------------------------------------------------------

TEXT_SIGNS = ("URGENT_LANGUAGE", "CREDENTIAL_REQUEST", "FINANCIAL_REQUEST", "ACCOUNT_VERIFICATION",
              "PRIZE_LURE", "DELIVERY_LURE", "DEBT_THREAT")


def names_risky_file(text: str) -> bool:
    """True when a text mentions a program, a macro file or a double extension."""
    programs = "|".join(URL_RULES["executable_extensions"] + EMAIL_RULES["macro_extensions"])
    documents = "|".join(EMAIL_RULES["document_extensions"])
    return re.search(
        rf"[^\s/\\.]\.(?:(?:{programs})|(?:{documents})\.[a-z0-9]{{2,4}})(?![a-z0-9.])", text) is not None


def _imitates_sender(display_name: str, domain: str) -> bool:
    """The name or the domain claims a brand that the address does not belong to."""
    names = EMAIL_RULES["sender_names"]
    if any(contains_word(display_name, [name]) and not any(_belongs_to(domain, own) for own in domains)
           for name, domains in names.items()):
        return True
    if is_official_domain(domain) and domain not in EMAIL_RULES["free_mail"]:
        return False
    named = re.split(r"[^a-z0-9]+", display_name)
    return find_brand_similarity(domain) is not None or any(token in URL_RULES["brands"] for token in named)


def collect_email_findings(subject: str, body: str, sender: str,
                           headers: dict[str, str] | None = None) -> tuple[Findings, list[str], str]:
    """Findings, links and the domain of the sender."""
    text = f"{subject}\n{body}".lower()
    findings = Findings()
    words = EMAIL_RULES["words"]
    for code in TEXT_SIGNS:
        if contains_word(text, words[code]):
            findings.add(code)

    links = extract_links(f"{subject}\n{body}")
    without_links = re.sub(r"https?://[^\s<>\"']+", " ", text)
    if names_risky_file(without_links) or contains_word(text, words["ATTACHMENT_RISK"]):
        findings.add("ATTACHMENT_RISK")

    sender_domain = ""
    if "@" in sender:
        sender_domain = sender.rsplit("@", 1)[1].strip().strip(">").strip().lower().rstrip(".")

    if links:
        findings.add("LINK_PRESENT")
        scored = _score_links(links, findings)
        if "." in sender_domain:
            own = split_registrable(sender_domain)[0]
            if any(host and split_registrable(host)[0] != own for _, host in scored):
                findings.add("DOMAIN_MISMATCH")

    if "." in sender_domain:
        address = sender.rsplit("@", 1)[0].lower()
        display_name = address.rpartition("<")[0]
        if _imitates_sender(address, sender_domain):
            findings.add("SENDER_BRAND_MISMATCH")
        elif sender_domain in EMAIL_RULES["free_mail"] and contains_word(
                display_name, EMAIL_RULES["office_words"]):
            findings.add("SENDER_FREE_MAIL")

    if headers:
        normalized = {key.lower(): value.lower() for key, value in headers.items()}
        authentication = normalized.get("authentication-results", "")
        if re.match(r"\s*(?:soft|perm)?(?:fail|error)", normalized.get("received-spf", "")):
            findings.add("SPF_FAIL")
        for mechanism in ("spf", "dkim", "dmarc"):
            if re.search(rf"(?<![a-z0-9]){mechanism}\s*=\s*(?:hard|soft|perm)?(?:fail|error)", authentication):
                findings.add(f"{mechanism.upper()}_FAIL")
        reply_to = _address_domain(normalized.get("reply-to", ""))
        # Mailing services use their own Return-Path, so it counts only without a sender.
        origin = sender_domain if "." in sender_domain else _address_domain(normalized.get("return-path", ""))
        if reply_to and origin and split_registrable(reply_to)[0] != split_registrable(origin)[0]:
            findings.add("REPLY_PATH_MISMATCH")
    return findings, links, sender_domain


def email_result(findings: Findings, sender_domain: str) -> dict:
    actions = ["NO_REPLY"]
    if findings.codes:
        actions.append("VERIFY_SOURCE")
    if findings.score >= 40:
        actions += ["DO_NOT_OPEN", "REPORT_DELETE"]
    return build_result(findings, risk_category(findings.score), actions, sender_domain)


def analyze_email(subject: str, body: str, sender: str, headers: dict[str, str] | None = None) -> dict:
    findings, _, sender_domain = collect_email_findings(subject, body, sender, headers)
    return email_result(findings, sender_domain)


def _address_domain(value: str) -> str:
    match = re.search(r"@([a-z0-9.-]+\.[a-z0-9-]+)", value)
    return match.group(1).rstrip(".") if match else ""


# --------------------------------------------------------------------------
# QR analysis
# --------------------------------------------------------------------------

def _analyze_qr_text(text: str) -> dict:
    lower = text.lower()
    findings = Findings()
    if lower.startswith(tuple(QR_RULES["dangerous_schemes"])):
        findings.add("DANGEROUS_SCHEME")
        return build_result(findings, "MALICIOUS", ["DO_NOT_OPEN", "VERIFY_SOURCE"], "script")
    if lower.startswith(tuple(QR_RULES["payment_schemes"])):
        findings.add("PAYMENT_REQUEST")
        return build_result(findings, "SUSPICIOUS", ["CHECK_CONTEXT", "VERIFY_SOURCE"], "payment")
    is_action = lower.startswith(tuple(QR_RULES["action_schemes"]))
    if not is_action and contains_word(lower, QR_RULES["sensitive_words"]):
        findings.add("SENSITIVE_REQUEST")
        return build_result(findings, "SUSPICIOUS", ["NO_SECRETS", "VERIFY_SOURCE"], "text")
    findings.add("DEVICE_ACTION" if is_action else "NON_URL_CONTENT")
    target = re.split(r"[:;]", lower, maxsplit=1)[0] if is_action else "text"
    _score_links(extract_links(text), findings)
    actions = ["CHECK_CONTEXT", "NO_SECRETS"]
    if findings.score >= 40:
        actions.insert(0, "DO_NOT_OPEN")
    return build_result(findings, risk_category(findings.score), actions, target)


def _qr_as_url(content: str) -> str | None:
    lower = content.lower()
    if lower.startswith(("http://", "https://")):
        return content
    completed = f"https://{content}"
    if lower.startswith("www.") and not re.search(r"\s", content):
        return completed
    return completed if extract_links(content) == [completed] else None


def _analyze_qr(content: str, analyzer) -> dict:
    if not content or not content.strip():
        raise ValueError("QR content is required")
    if len(content) > 10000:
        raise ValueError("QR content exceeds 10000 characters")
    text = content.strip()
    url = _qr_as_url(text)
    if url is None:
        return _analyze_qr_text(text)
    try:
        return analyzer(url)
    except UrlValidationError as error:
        findings = Findings()
        findings.add("LOCAL_ADDRESS")
        result = build_result(findings, "UNKNOWN", ["CHECK_CONTEXT", "NO_SECRETS"], "address")
        result["reason_code"] = error.code
        return result


def analyze_qr(content: str) -> dict:
    return _analyze_qr(content, analyze_url)


def analyze_qr_offline(content: str) -> dict:
    return _analyze_qr(content, analyze_url_offline)


# --------------------------------------------------------------------------
# Password analysis (library use only, never exposed through the API)
# --------------------------------------------------------------------------

COMMON_PASSWORDS = {"password", "123456", "12345678", "qwerty", "admin", "letmein", "welcome", "password1"}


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
    strength = max(0, min(100, score))
    if strength < 25:
        category = "Critical"
    elif strength < 45:
        category = "High"
    elif strength < 65:
        category = "Medium"
    elif strength < 80:
        category = "Low"
    else:
        category = "Safe"
    return {"risk_score": 100 - strength, "risk_category": category,
            "indicators": indicators, "explanations": explanations,
            "entropy_bits": entropy,
            "recommended_actions": ["Use at least 16 characters.", "Use a unique password for every account.", "Use a reputable password manager."]}
