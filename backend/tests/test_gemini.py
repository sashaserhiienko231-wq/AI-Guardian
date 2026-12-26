"""Gemini: what is sent to Google, and how every kind of its answer is explained."""
import httpx
import pytest

from app.services import gemini
from app.services.ai_assistant import TOPICS

KEY = "secret-gemini-key"


class Google:
    """Answers like generativelanguage.googleapis.com."""

    def __init__(self) -> None:
        self.requests: list[dict] = []
        self.failures: list[tuple[int, object]] = []
        self.models = ["gemini-helium", "gemini-3.5-flash-lite"]
        self.answer = lambda question: f"Answer to: {question}"
        self.status = "completed"

    def __call__(self, method, url, **kwargs):
        self.requests.append({"method": method, "url": url, **kwargs})
        request = httpx.Request(method, url)
        if self.failures:
            status, payload = self.failures.pop(0)
            if isinstance(payload, Exception):
                raise payload
            return httpx.Response(status, json=payload, request=request)
        if url.endswith("/models"):
            return httpx.Response(200, request=request, json={"models": [
                *({"name": f"models/{name}", "supportedGenerationMethods": ["generateContent"]}
                  for name in self.models),
                {"name": "models/gemini-embedding-2", "supportedGenerationMethods": ["embedContent"]},
            ]})
        question = kwargs["json"]["input"][-1]["content"][0]["text"]
        text = gemini.TEST_PHRASE if gemini.TEST_PHRASE in question else self.answer(question)
        return httpx.Response(200, request=request, json={
            "id": "v1_x", "status": self.status, "model": kwargs["json"]["model"],
            "steps": [{"type": "thought", "signature": "c2lnbmF0dXJl"},
                      {"type": "model_output", "content": [{"type": "text", "text": text}]}],
            "usage": {"total_input_tokens": 7, "total_output_tokens": 5, "total_thought_tokens": 3},
        })


@pytest.fixture
def google(monkeypatch):
    fake = Google()
    monkeypatch.setenv("GEMINI_API_KEY", KEY)
    monkeypatch.setattr(gemini.httpx, "request", fake)
    monkeypatch.setattr(gemini.time, "sleep", lambda _: None)
    return fake


def ask(client, message="Що таке DNS?", **fields):
    return client.post("/api/v1/assistant/chat", json={"message": message, **fields})


def test_a_key_is_enough_to_use_gemini(client, google):
    response = ask(client).json()
    assert response["provider"] == "gemini" and response["ai_generated"] is True
    assert response["answer"] == "Answer to: Що таке DNS?"
    sent = google.requests[0]
    assert sent["headers"]["x-goog-api-key"] == KEY and KEY not in sent["url"]
    assert sent["json"]["store"] is False
    assert client.get("/ready").json()["components"]["ai_provider"] == "gemini"


def test_different_questions_get_different_answers(client, google):
    answers = {ask(client, question).json()["answer"] for question in ("Погода завтра", "Столиця Франції?")}
    assert len(answers) == 2
    assert not answers & set(TOPICS["fallback"].values())


def test_without_a_key_the_guide_answers_and_says_so(client):
    response = ask(client).json()
    assert response["provider"] == "local" and response["ai_generated"] is False


def test_the_conversation_is_returned_to_gemini_unchanged(client, google):
    first = ask(client, "Мене звати Олена").json()
    ask(client, "Як мене звати?", history=[
        {"role": "user", "content": "Мене звати Олена"},
        {"role": "assistant", "content": first["answer"], "steps": first["steps"]},
        {"role": "user", "content": "Дякую"}, {"role": "assistant", "content": "Прошу"},
    ])
    steps = google.requests[1]["json"]["input"]
    assert [step["type"] for step in steps] == [
        "user_input", "thought", "model_output", "user_input", "model_output", "user_input"]
    assert steps[1] == {"type": "thought", "signature": "c2lnbmF0dXJl"}
    assert steps[-1]["content"][0]["text"] == "Як мене звати?"


def test_the_question_decides_the_language(client, google):
    ask(client, "Что такое фишинг?", language="uk")
    assert "language of the user's latest message" in " ".join(
        google.requests[0]["json"]["system_instruction"].split())


def test_long_messages_are_accepted(client, google):
    assert ask(client, "слово " * 2500).status_code == 200


OLD_FORMAT = [{"error": {"code": 400, "message": "API key not valid. Please pass a valid API key.",
                         "status": "INVALID_ARGUMENT", "details": [{"reason": "API_KEY_INVALID"}]}}]


@pytest.mark.parametrize(("status", "payload", "code"), [
    (400, OLD_FORMAT, "invalid_key"),  # The real answer of Google to a wrong key.
    (401, {"error": {"code": "authentication", "message": "bad"}}, "invalid_key"),
    (402, {"error": {"code": "payment_required", "message": "credits"}}, "payment_required"),
    (403, {"error": {"code": "permission_denied", "message": "denied"}}, "permission_denied"),
    (403, {"error": {"code": 403, "message": "Your API key was reported as leaked."}}, "invalid_key"),
    (404, {"error": {"code": "model_not_found", "message": "no model"}}, "model_not_found"),
    (429, {"error": {"code": "quota_exceeded", "message": "daily"}}, "provider_quota"),
    (429, {"error": {"code": 429, "details": [{"violations": [{"quotaId": "RequestsPerDayPerProject"}]}]}},
     "provider_quota"),
    (400, {"error": {"code": 400, "message": "User location is not supported for the API use."}},
     "region_not_supported"),
    (400, {"error": {"code": "safety", "message": "blocked"}}, "blocked"),
    (400, {"error": {"code": "invalid_request", "message": f"wrong {KEY}"}}, "bad_request"),
    (400, "not an object", "bad_request"),
])
def test_every_refusal_has_its_own_reason(client, google, monkeypatch, status, payload, code):
    monkeypatch.setenv("GEMINI_BACKUP_MODEL", "")
    google.failures = [(status, payload)]
    response = ask(client)
    assert response.status_code >= 400 and response.json()["code"] == code
    assert KEY not in response.text
    assert len(google.requests) == 1


def test_short_overload_is_repeated_and_a_long_one_is_reported(client, google, monkeypatch):
    monkeypatch.setenv("GEMINI_BACKUP_MODEL", "")
    busy = (429, {"error": {"code": "rate_limit_exceeded", "message": "slow down"}})
    google.failures = [busy, (503, {})]
    assert ask(client).status_code == 200
    google.failures = [busy] * 3
    assert ask(client).json()["code"] == "provider_rate_limited"


@pytest.mark.parametrize("failure", [
    (503, {"error": {"message": "high demand"}}), (0, httpx.ReadTimeout("slow")),
    (429, {"error": {"code": "quota_exceeded"}}),
])
def test_another_model_answers_while_the_main_one_is_busy(client, google, failure):
    google.failures = [failure]
    response = ask(client).json()
    assert response["answer"] == "Answer to: Що таке DNS?" and response["model"] == "gemini-3.5-flash-lite"
    main, backup = google.requests
    assert (main["json"]["model"], backup["json"]["model"]) == ("gemini-helium", "gemini-3.5-flash-lite")
    # Both have to fit into the time that the application waits.
    assert main["timeout"].read == gemini.MAIN_MODEL_PATIENCE and backup["timeout"].read == 60


def test_the_reason_of_the_main_model_is_reported_when_both_fail(client, google):
    google.failures = [(0, httpx.ReadTimeout("slow")), (404, {})]
    assert ask(client).json()["code"] == "timeout"


def test_another_model_does_not_hide_a_wrong_key(client, google):
    google.failures = [(401, {})]
    answer = ask(client).json()
    assert answer["code"] == "invalid_key" and len(google.requests) == 1
    assert answer["detail"] == "Gemini rejected the configured API key"


@pytest.mark.parametrize(("error", "code"), [
    (httpx.ReadTimeout("slow"), "timeout"), (httpx.ConnectError("offline"), "provider_unreachable"),
])
def test_network_errors_are_told_apart(client, google, error, code):
    google.failures = [(0, error)] * 2
    answer = ask(client).json()
    assert answer["code"] == code and "slow" not in str(answer) and "offline" not in str(answer)


def test_an_empty_answer_is_an_error(client, google):
    google.answer = lambda question: " "
    assert ask(client).json()["code"] == "empty_answer"


def test_a_cut_answer_is_marked(client, google):
    google.status = "incomplete"
    assert ask(client).json()["truncated"] is True


# --- Connection test ---------------------------------------------------------

def diagnose(client):
    response = client.post("/api/v1/assistant/diagnostics")
    assert KEY not in response.text
    return response.json()


def test_the_connection_test_asks_real_questions(client, google):
    report = diagnose(client)
    assert report["ok"] is True and report["error"] is None
    assert [check["id"] for check in report["checks"]] == [
        "key", "authorization", "model", "generation", "different_answers"]
    assert [item["question"] for item in report["answers"]][1:] == list(gemini.TEST_QUESTIONS)
    assert report["models"] == ["gemini-3.5-flash-lite", "gemini-helium"]
    assert report["output_tokens"] == 5 * 8


def test_the_connection_test_names_every_model_that_answered(client, google, monkeypatch):
    original = google.__call__
    def busy(method, url, **kwargs):
        if "фишинг" in str(kwargs.get("json", {}).get("input")) and kwargs["json"]["model"] == "gemini-helium":
            return httpx.Response(503, json={}, request=httpx.Request(method, url))
        return original(method, url, **kwargs)
    monkeypatch.setattr(gemini.httpx, "request", busy)
    report = diagnose(client)
    assert report["ok"] is True and report["model"] == "gemini-helium, gemini-3.5-flash-lite"
    assert [item["model"] for item in report["answers"]].count("gemini-3.5-flash-lite") == 1


def test_the_connection_test_reports_a_missing_key(client):
    report = diagnose(client)
    assert report["ok"] is False and report["error"]["code"] == "not_configured"


def test_a_prepared_answer_is_not_a_success(client, google):
    google.answer = lambda question: TOPICS["fallback"]["uk"]
    assert diagnose(client)["error"]["code"] == "same_answers"
    google.answer = lambda question: "Я можу відповісти лише на це."
    assert diagnose(client)["error"]["code"] == "same_answers"


def test_an_unknown_model_is_reported_with_the_available_ones(client, google, monkeypatch):
    monkeypatch.setenv("GEMINI_MODEL", "gemini-0")
    report = diagnose(client)
    assert report["error"]["code"] == "model_not_found" and "gemini-helium" in report["models"]


def test_the_connection_test_is_limited(client, google):
    statuses = [client.post("/api/v1/assistant/diagnostics").status_code for _ in range(4)]
    assert statuses == [200, 200, 200, 429]
