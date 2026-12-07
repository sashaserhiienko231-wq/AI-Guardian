import sys
import types

import pytest

from app.services.ai_assistant import GeminiAssistant, get_assistant_provider


class _FakeModels:
    def __init__(self, text="Gemini response"):
        self.text = text

    def generate_content(self, *, model, contents):
        assert model == "test-gemini"
        assert contents == "Explain phishing"
        return types.SimpleNamespace(text=self.text)


class _FakeClient:
    def __init__(self, api_key):
        assert api_key == "test-key"
        self.models = _FakeModels()


def _install_fake_sdk(monkeypatch):
    fake_genai = types.SimpleNamespace(Client=_FakeClient)
    monkeypatch.setitem(sys.modules, "google", types.SimpleNamespace(genai=fake_genai))


def test_gemini_chat_uses_server_key_and_configured_model(monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "test-key")
    monkeypatch.setenv("GEMINI_MODEL", "test-gemini")
    _install_fake_sdk(monkeypatch)
    result = GeminiAssistant().chat("Explain phishing")
    assert result["provider"] == "gemini"
    assert result["answer"] == "Gemini response"
    assert "test-key" not in str(result)


def test_gemini_missing_key_is_clear(monkeypatch):
    monkeypatch.delenv("GEMINI_API_KEY", raising=False)
    with pytest.raises(RuntimeError, match="not configured"):
        GeminiAssistant().chat("Hello")


def test_provider_selection_supports_gemini(monkeypatch):
    monkeypatch.setenv("AI_PROVIDER", "gemini")
    monkeypatch.setenv("GEMINI_API_KEY", "test-key")
    assert isinstance(get_assistant_provider(), GeminiAssistant)
