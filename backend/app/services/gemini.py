"""Gemini through Google's Interactions API. The key stays on this server.

Reference: https://ai.google.dev/gemini-api/docs/interactions-overview
"""
from __future__ import annotations

import json
import logging
import os
import re
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Any

import httpx

from app.services.ai_common import AssistantError, ai_timeout

logger = logging.getLogger(__name__)

BASE_URL = "https://generativelanguage.googleapis.com/v1beta"
API_REVISION = "2026-05-20"
# Available on the free tier too, see https://ai.google.dev/gemini-api/docs/pricing
DEFAULT_MODEL = "gemini-helium"
DEFAULT_BACKUP_MODEL = "gemini-3.5-flash-lite"
# Seconds that the main model gets while another one can still answer in time.
MAIN_MODEL_PATIENCE = 20.0
RETRY_DELAYS = (1.0, 2.5)
_TEMPORARY = {"provider_rate_limited", "provider_down"}
# A refusal of one text says nothing about the connection.
_ABOUT_THE_TEXT = {"blocked", "bad_request", "empty_answer"}
# Load and limits are counted for every model apart, so another one may be free.
_OTHER_MODEL_MAY_HELP = _TEMPORARY | {"provider_quota", "timeout"}

_REASONS: dict[str, tuple[str, int]] = {
    "invalid_key": ("Gemini rejected the configured API key", 503),
    "permission_denied": ("The Gemini project of this key has no access", 503),
    "payment_required": ("The prepaid Gemini credits are used up", 503),
    "model_not_found": ("The configured Gemini model does not exist or is not available", 503),
    "region_not_supported": ("Gemini is not offered in the region of this server", 503),
    "provider_quota": ("The daily Gemini quota is exhausted", 503),
    "provider_rate_limited": ("Too many Gemini requests in a short time", 503),
    "provider_down": ("Gemini is temporarily overloaded or down", 503),
    "blocked": ("Gemini refused this text because of its content rules", 422),
    "bad_request": ("Gemini did not accept the request", 502),
}
_BLOCKED = {"safety", "recitation", "language", "prohibited_content", "spii", "blocklist", "content_blocked"}


@dataclass(frozen=True)
class Generation:
    text: str
    steps: list[dict[str, Any]]
    model: str
    truncated: bool
    input_tokens: int
    output_tokens: int


@dataclass(frozen=True)
class Outcome:
    """How the last request for an answer ended; ``code`` is empty after a success."""
    time: datetime
    model: str
    code: str


_last_generation: Outcome | None = None
_outcome_lock = threading.Lock()


def last_generation() -> Outcome | None:
    return _last_generation


def _remember(model: str, code: str = "") -> None:
    global _last_generation
    with _outcome_lock:
        _last_generation = Outcome(datetime.now(timezone.utc), model, code)


def _key() -> str:
    return (os.getenv("GEMINI_API_KEY") or "").strip()


def is_configured() -> bool:
    return bool(_key())


def model_name() -> str:
    return (os.getenv("GEMINI_MODEL") or DEFAULT_MODEL).strip().removeprefix("models/")


def backup_model() -> str:
    """The model that answers while the main one is overloaded; empty when there is none."""
    name = os.getenv("GEMINI_BACKUP_MODEL", DEFAULT_BACKUP_MODEL).strip().removeprefix("models/")
    return "" if name == model_name() else name


def user_step(text: str) -> dict[str, Any]:
    return {"type": "user_input", "content": [{"type": "text", "text": text}]}


def _failure(response: httpx.Response) -> AssistantError:
    """Google answers in two formats: the documented one and the older one of its gateway."""
    try:
        payload = response.json()
    except ValueError:
        payload = None
    if isinstance(payload, list):
        payload = payload[0] if payload else None
    error = payload.get("error") if isinstance(payload, dict) else None
    error = error if isinstance(error, dict) else {}
    message = str(error.get("message") or "")
    details = json.dumps(error.get("details") or [])
    words = {str(error.get("code")).lower(), str(error.get("status")).lower()}
    status, lowered = response.status_code, message.lower()

    if status == 401 or "API_KEY_INVALID" in details or "authentication" in words or (
            status in {400, 403} and re.search(r"api key (not valid|expired|not found)|leaked", lowered)):
        code = "invalid_key"
    elif status == 402:
        code = "payment_required"
    elif "location is not supported" in lowered:
        code = "region_not_supported"
    elif status == 403:
        code = "permission_denied"
    elif status == 404:
        code = "model_not_found"
    elif status == 429:
        daily = "quota_exceeded" in words or "PerDay" in details
        code = "provider_quota" if daily else "provider_rate_limited"
    elif words & _BLOCKED:
        code = "blocked"
    elif status >= 500:
        code = "provider_down"
    else:
        code = "bad_request"
    return _error(code, message)


def _error(code: str, message: str = "") -> AssistantError:
    text, status = _REASONS[code]
    key = _key()
    return AssistantError(text, code, status, (message.replace(key, "***") if key else message)[:300])


def _request(method: str, path: str, *, patience: float | None = None, **arguments) -> dict[str, Any]:
    """With ``patience`` the request is made once and does not wait longer."""
    if not is_configured():
        raise AssistantError("GEMINI_API_KEY is not configured", "not_configured")
    headers = {"x-goog-api-key": _key(), "Api-Revision": API_REVISION}
    timeout = ai_timeout()
    if patience and patience < (timeout.read or patience):
        timeout = httpx.Timeout(patience, connect=timeout.connect)
    for delay in (None,) if patience else (*RETRY_DELAYS, None):
        try:
            response = httpx.request(method, f"{BASE_URL}{path}", headers=headers,
                                     timeout=timeout, **arguments)
        except httpx.TimeoutException as exc:
            raise AssistantError("Gemini did not answer in time", "timeout", 504) from exc
        except httpx.HTTPError as exc:
            logger.warning("Gemini request failed: %s", type(exc).__name__)
            raise AssistantError("This server cannot reach Gemini", "provider_unreachable") from exc
        if response.is_success:
            try:
                payload = response.json()
            except ValueError as exc:
                raise _error("provider_down") from exc
            if not isinstance(payload, dict):
                raise _error("provider_down")
            return payload
        failure = _failure(response)
        if failure.code not in _TEMPORARY or delay is None:
            logger.warning("Gemini refused a request: %s (HTTP %s)", failure.code, response.status_code)
            raise failure
        time.sleep(delay)
    raise AssertionError("unreachable")


def available_models(patience: float | None = None) -> list[str]:
    """Text models this key may use, as Google reports them."""
    items = _request("GET", "/models", patience=patience, params={"pageSize": 1000}).get("models")
    return sorted(
        str(item.get("name", "")).removeprefix("models/")
        for item in items if isinstance(item, dict)
        and "generateContent" in (item.get("supportedGenerationMethods") or [])
    ) if isinstance(items, list) else []


def generate(steps: list[dict[str, Any]], *, system: str = "", max_tokens: int = 4096,
             schema: dict[str, Any] | None = None) -> Generation:
    """Ask Gemini and remember whether it has answered."""
    try:
        answer = _main_or_backup(steps, system=system, max_tokens=max_tokens, schema=schema)
    except AssistantError as failure:
        if failure.code not in _ABOUT_THE_TEXT | {"not_configured"}:
            _remember(model_name(), failure.code)
        raise
    _remember(answer.model)
    return answer


def _main_or_backup(steps: list[dict[str, Any]], **options: Any) -> Generation:
    """Ask the main model, and the backup one when the main one is overloaded."""
    backup = backup_model()
    if not backup:
        return _generate(model_name(), steps, **options)
    try:
        return _generate(model_name(), steps, patience=MAIN_MODEL_PATIENCE, **options)
    except AssistantError as failure:
        if failure.code not in _OTHER_MODEL_MAY_HELP:
            raise
        try:
            return _generate(backup, steps, **options)
        except AssistantError:
            # The person chose the main model, so its reason is the one that matters.
            raise failure from None


def _generate(model: str, steps: list[dict[str, Any]], *, system: str, max_tokens: int,
              schema: dict[str, Any] | None, patience: float | None = None) -> Generation:
    config: dict[str, Any] = {"max_output_tokens": max_tokens}
    if not model.startswith("gemini-2"):  # Those models know only a token budget.
        config["thinking_level"] = "low"
    body: dict[str, Any] = {
        "model": model,
        "input": steps,
        # Otherwise Google keeps the conversation on its side.
        "store": False,
        "generation_config": config,
    }
    if system:
        body["system_instruction"] = system
    if schema:
        body["response_format"] = {"type": "text", "mime_type": "application/json", "schema": schema}
    payload = _request("POST", "/interactions", patience=patience, json=body)

    result_steps = [step for step in payload.get("steps") or [] if isinstance(step, dict)
                    and step.get("type") in {"thought", "model_output"}]
    text = "".join(
        str(part.get("text") or "")
        for step in result_steps if step["type"] == "model_output"
        for part in step.get("content") or [] if isinstance(part, dict) and part.get("type") == "text"
    ).strip()
    if not text:
        raise AssistantError("Gemini returned an empty answer", "empty_answer", 502,
                             str(payload.get("status") or ""))
    usage = payload.get("usage") if isinstance(payload.get("usage"), dict) else {}
    return Generation(
        text=text, steps=result_steps, model=str(payload.get("model") or model),
        truncated=payload.get("status") == "incomplete",
        input_tokens=int(usage.get("total_input_tokens") or 0),
        output_tokens=int(usage.get("total_output_tokens") or 0)
        + int(usage.get("total_thought_tokens") or 0),
    )


# --- Connection test ---------------------------------------------------------

TEST_PHRASE = "AI GUARDIAN API WORKS"
TEST_QUESTIONS = (
    "Привет, представься",
    "Что такое фишинг?",
    "Объясни, как защищать аккаунты в интернете",
    "Назови три способа защиты почты",
)


def _plain(text: str) -> str:
    return re.sub(r"[\W_]+", " ", text.lower()).strip()


def _timed(action, *arguments, **options) -> tuple[Any, int]:
    started = time.perf_counter()
    result = action(*arguments, **options)
    return result, round((time.perf_counter() - started) * 1000)


def diagnose(system: str, known_answers: list[str]) -> dict[str, Any]:
    """A real round trip. An answer known in advance never counts as success.

    ``known_answers`` are the texts of the built-in guide: seeing one of them
    here would mean that the guide answered instead of the model.
    """
    report: dict[str, Any] = {
        "ok": False, "provider": "gemini", "model": model_name(), "models": [],
        "checks": [], "answers": [], "error": None,
        "input_tokens": 0, "output_tokens": 0,
        "checked_at": datetime.now(timezone.utc).isoformat(),
    }

    def passed(name: str, latency: int | None = None) -> None:
        report["checks"].append({"id": name, "ok": True, "latency_ms": latency})

    def count(answer: Generation) -> None:
        report["input_tokens"] += answer.input_tokens
        report["output_tokens"] += answer.output_tokens

    step = "key"
    try:
        if not is_configured():
            raise AssistantError("GEMINI_API_KEY is not configured", "not_configured")
        passed("key")

        step = "authorization"
        report["models"], latency = _timed(available_models)
        passed("authorization", latency)

        step = "model"
        if report["model"] not in report["models"]:
            raise _error("model_not_found")
        passed("model")

        step = "generation"
        answer, latency = _timed(generate, [user_step(f"Ответь ровно: {TEST_PHRASE}")])
        count(answer)
        report["answers"].append({"question": f"Ответь ровно: {TEST_PHRASE}", "answer": answer.text,
                                  "model": answer.model, "latency_ms": latency})
        report["model"] = answer.model
        if _plain(answer.text) != _plain(TEST_PHRASE):
            raise AssistantError("Gemini did not repeat the test phrase", "unexpected_answer", 502)
        passed("generation", latency)

        step = "different_answers"
        with ThreadPoolExecutor(max_workers=len(TEST_QUESTIONS)) as pool:
            results = list(pool.map(
                lambda question: _timed(generate, [user_step(question)], system=system), TEST_QUESTIONS))
        for question, (answer, latency) in zip(TEST_QUESTIONS, results):
            count(answer)
            report["answers"].append({"question": question, "answer": answer.text,
                                      "model": answer.model, "latency_ms": latency})
        # More than one name means that the backup model had to help.
        report["model"] = ", ".join(dict.fromkeys(item["model"] for item in report["answers"]))
        texts = {_plain(answer.text) for answer, _ in results}
        if len(texts) < len(TEST_QUESTIONS) or texts & {_plain(text) for text in known_answers}:
            raise AssistantError("Different questions got the same prepared answer", "same_answers", 502)
        passed("different_answers", max(latency for _, latency in results))
        report["ok"] = True
    except AssistantError as exc:
        report["checks"].append({"id": step, "ok": False, "latency_ms": None})
        report["error"] = {"code": exc.code, "message": str(exc), "provider_message": exc.provider_message}
    return report
