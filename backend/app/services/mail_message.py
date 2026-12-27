"""Turns a message of the Gmail API into a verdict of the common mail check.

Nothing here opens a link or loads an attachment: file names are enough to
notice a dangerous one.
"""
from __future__ import annotations

import base64
import binascii
import re
from dataclasses import dataclass, field
from email.errors import HeaderParseError
from email.header import decode_header, make_header
from html.parser import HTMLParser
from urllib.parse import unquote, urlsplit

from app.services.rules import Findings, risk_category
from app.services.security import (
    EMAIL_RULES, TEXT_SIGNS, URL_RULES, UrlValidationError, add_link_reputation, analyze_url_offline,
    collect_email_findings, email_result, extract_links, is_official_domain, names_risky_file,
    split_registrable,
)

MAX_TEXT = 100_000
MAX_LINKS = 500
MAX_REDIRECTS = 3
_AUTHENTICATION_SERVER = re.compile(r"\s*mx\.google\.com\s*;", re.I)

# A verdict needs signs of two different kinds. An exception is made for signs
# that already combine several observations or come from a list of known threats.
_KINDS = (
    set(TEXT_SIGNS),
    {"SUSPICIOUS_LINK", "LINK_TEXT_MISMATCH", "DOMAIN_MISMATCH"},
    {"SENDER_BRAND_MISMATCH", "SENDER_FREE_MAIL", "REPLY_PATH_MISMATCH"},
    {"SPF_FAIL", "DKIM_FAIL", "DMARC_FAIL"},
    {"ATTACHMENT_RISK"},
)
_SUFFICIENT = {"DANGEROUS_LINK", "LOCAL_BLOCKLIST", "SAFE_BROWSING"}
_BELOW_THREAT = 39


@dataclass
class MailMessage:
    id: str
    sender: str = ""
    subject: str = ""
    text: str = ""
    received_ms: int = 0
    headers: dict[str, str] = field(default_factory=dict)
    attachments: list[str] = field(default_factory=list)
    links: list[str] = field(default_factory=list)
    # Sites shown as the text of links that lead to another site.
    misleading_sites: set[str] = field(default_factory=set)


class _Html(HTMLParser):
    """Collects the visible text and the real target of every link."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.parts: list[str] = []
        self.links: list[str] = []
        self.misleading: set[str] = set()
        self._hidden = 0
        self._target = ""
        self._label: list[str] = []

    def handle_starttag(self, tag, attrs):
        if tag in {"script", "style", "title"}:
            self._hidden += 1
        elif tag == "a":
            self._close_link()
            self._target = (dict(attrs).get("href") or "").strip()
        elif tag in {"br", "p", "div", "tr", "li", "h1", "h2", "h3", "td"}:
            self.parts.append("\n")

    def handle_endtag(self, tag):
        if tag in {"script", "style", "title"}:
            self._hidden = max(0, self._hidden - 1)
        elif tag == "a":
            self._close_link()

    def handle_data(self, data):
        if self._hidden:
            return
        self.parts.append(data)
        if self._target:
            self._label.append(data)

    def close(self):
        super().close()
        self._close_link()

    def _close_link(self) -> None:
        target, label = self._target, "".join(self._label)
        self._target, self._label = "", []
        if not target.lower().startswith(("http://", "https://")):
            return
        self.links.append(target)
        real = _host(target)
        for shown in extract_links(label[:2000]):
            site = _site(shown)
            if real and site != split_registrable(real)[0]:
                self.misleading.add(site)


def _host(url: str) -> str:
    try:
        return (urlsplit(url).hostname or "").lower().rstrip(".")
    except ValueError:
        return ""


def _site(url: str) -> str:
    return split_registrable(_host(url))[0]


def _decoded(value: str) -> str:
    try:
        value = str(make_header(decode_header(value)))
    except (HeaderParseError, LookupError, ValueError):
        pass
    # What no database can store would stop the check of the whole mailbox.
    return value.replace("\0", "").encode("utf-8", "ignore").decode("utf-8")


def _body(part: dict) -> str:
    data = (part.get("body") or {}).get("data") or ""
    try:
        return base64.urlsafe_b64decode(data + "=" * (-len(data) % 4)).decode("utf-8", "replace")
    except (binascii.Error, ValueError):
        return ""


def parse_message(payload: dict) -> MailMessage:
    """Read ``users.messages.get`` with ``format=full``."""
    message = MailMessage(id=str(payload.get("id") or ""),
                          received_ms=int(payload.get("internalDate") or 0))
    root = payload.get("payload") or {}
    for item in root.get("headers") or []:
        name, value = str(item.get("name") or "").lower(), str(item.get("value") or "")
        # Gmail puts its own results on top. Anything below may be forged by the sender.
        if name == "authentication-results" and not _AUTHENTICATION_SERVER.match(value):
            continue
        if name in {"from", "subject", "reply-to", "return-path", "authentication-results", "received-spf"}:
            message.headers.setdefault(name, value)
    message.sender = _decoded(message.headers.pop("from", ""))[:500]
    message.subject = _decoded(message.headers.pop("subject", ""))[:1000]

    texts: list[str] = []
    queue = [root]
    while queue:
        part = queue.pop(0)
        queue[:0] = part.get("parts") or []
        name, kind = str(part.get("filename") or ""), str(part.get("mimeType") or "").lower()
        if name:
            message.attachments.append(name[:255])
        elif kind == "text/plain":
            texts.append(_body(part))
        elif kind == "text/html":
            html = _Html()
            html.feed(_body(part))
            html.close()
            texts.append(re.sub(r"\s*\n\s*", "\n", re.sub(r"[ \t\xa0]+", " ", "".join(html.parts))))
            message.links += html.links
            message.misleading_sites |= html.misleading
    # A message may show harmless text and hide the rest in its second version.
    message.text = "\n".join(texts)[:MAX_TEXT]
    message.links = list(dict.fromkeys(message.links))[:MAX_LINKS]
    return message


def _is_risky_attachment(name: str) -> bool:
    extension = name.lower().rsplit(".", 1)[-1]
    return "." in name and (extension in EMAIL_RULES["risky_attachments"]
                            or extension in URL_RULES["executable_extensions"]
                            or names_risky_file(name.lower()))


def _redirects(url: str) -> list[tuple[str, str]]:
    """Web addresses in the parameters of a link, also nested ones, as (from, to)."""
    steps: list[tuple[str, str]] = []
    queue = [url]
    # One step above the limit is enough to know that there are too many.
    while queue and len(steps) <= MAX_REDIRECTS:
        link = queue.pop()
        targets = [unquote(target) for target in re.findall(
            r"[?&][^=&#]{1,40}=(https?(?::|%3a)[^&#]*)", link, re.I)]
        steps += [(link, target) for target in targets]
        queue += targets
    return steps


def _is_usual_in_confirmed_mail(url: str, own_site: str) -> bool:
    """No sign except a long service address or a redirect that hides nothing.

    Such a redirect stays on one site, or it starts or ends on the site of the sender.
    Every address on the way must be fine as a direct link.
    """
    steps = _redirects(url)
    if len(steps) > MAX_REDIRECTS:
        return False
    for start, target in steps:
        sites = {_site(start), _site(target)}
        if len(sites) > 1 and own_site not in sites:
            return False
    for link in (url, *(target for _, target in steps)):
        findings = Findings()
        try:
            findings.codes = [item["code"] for item in analyze_url_offline(link)["indicators"]
                              if item["code"] not in {"EXCESSIVE_SUBDOMAINS", "REDIRECT_PARAM"}]
        except UrlValidationError:
            return False
        if findings.score >= 20:  # The limit of SUSPICIOUS_LINK.
            return False
    return True


def analyze_message(message: MailMessage) -> dict:
    """The common mail check, completed with what only the mailbox knows."""
    # Real targets of links are added to the text, so the check sees them all.
    body = "\n".join([message.text, *message.links])
    findings, links, domain = collect_email_findings(
        message.subject, body, message.sender, message.headers)
    confirmed = re.search(
        r"(?<![a-z0-9])dmarc\s*=\s*pass", message.headers.get("authentication-results", ""), re.I) is not None
    own_site = "" if domain in EMAIL_RULES["free_mail"] else split_registrable(domain)[0]
    # Mailing services count clicks, so a confirmed sender may show its own address.
    if message.misleading_sites - ({own_site} if confirmed else set()):
        findings.add("LINK_TEXT_MISMATCH")
    if any(_is_risky_attachment(name) for name in message.attachments):
        findings.add("ATTACHMENT_RISK")

    if confirmed:
        # Confirmed mail of shops and newsletters is full of links to other sites.
        expected = {"LINK_PRESENT", "DOMAIN_MISMATCH"}
        if own_site and is_official_domain(domain):
            expected |= {*TEXT_SIGNS, "LINK_TEXT_MISMATCH", "REPLY_PATH_MISMATCH"}
            own_site = ""  # Big platforms also send links of their users.
        if "SUSPICIOUS_LINK" in findings.codes and all(
                _is_usual_in_confirmed_mail(link, own_site) for link in links):
            expected.add("SUSPICIOUS_LINK")
        findings.codes = [code for code in findings.codes if code not in expected]
    # Known threats are also found behind a redirect.
    add_link_reputation(
        [*links, *(target for link in links for _, target in _redirects(link)[:MAX_REDIRECTS])], findings)

    result = email_result(findings, domain)
    kinds = sum(bool(kind & set(findings.codes)) for kind in _KINDS)
    if result["risk_score"] > _BELOW_THREAT and kinds < 2 and not _SUFFICIENT & set(findings.codes):
        result["risk_score"] = _BELOW_THREAT
        result["risk_category"] = risk_category(_BELOW_THREAT)
    # Where the links really lead, not what the text shows.
    result["links"] = list(dict.fromkeys(filter(None, map(_host, message.links or links))))[:10]
    return result


# --- Text for the assistant ----------------------------------------------------

def for_assistant(message: MailMessage, limit: int = 4000) -> str:
    """The smallest part of a message that is enough to explain it.

    Personal parts are removed: addresses of people, long numbers such as codes
    and cards, and everything after the domain of a link.
    """
    def shorten(text: str) -> str:
        text = re.sub(r"(?i)(https?://[^\s/<>\"'?#]+)[^\s<>\"']*", r"\1/…", text)
        text = re.sub(r"[\w.+-]+@([\w-]+(?:\.[\w-]+)+)", r"…@\1", text)
        return re.sub(r"\d(?:[ -]?\d){3,}", "[number]", text)

    hosts = list(dict.fromkeys(filter(None, map(_host, message.links))))[:20]
    results = message.headers.get("authentication-results", "")
    checks = ", ".join(dict.fromkeys(re.findall(r"(?i)\b(?:spf|dkim|dmarc)=[a-z]+", results)))
    return "\n".join([
        f"From: {shorten(message.sender)}",
        f"Reply-To: {shorten(message.headers.get('reply-to', '')) or '-'}",
        f"Authentication: {checks or '-'}",
        f"Subject: {shorten(message.subject)}",
        f"Attachments: {', '.join(message.attachments[:10]) or '-'}",
        f"Link domains: {', '.join(hosts) or '-'}",
        "",
        shorten(message.text)[:limit],
    ])

