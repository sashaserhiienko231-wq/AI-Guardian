import os

import httpx


class AssistantProvider:
    def chat(self, message: str) -> dict:
        raise NotImplementedError


class LocalAssistant(AssistantProvider):
    def chat(self, message: str) -> dict:
        text = message.lower()
        if any(word in text for word in ("phish", "фіш", "шахрай")):
            answer = "Phishing tries to create urgency or imitate a trusted organization. Verify the sender through an official channel."
        elif any(word in text for word in ("url", "посил", "link")):
            answer = "Inspect the hostname and scheme. HTTPS proves encryption, not legitimacy."
        elif any(word in text for word in ("password", "парол")):
            answer = "Use a unique passphrase of at least 16 characters and a reputable password manager."
        else:
            answer = "I can explain phishing, suspicious links, password safety, QR codes, and security reports."
        return {"answer": answer, "provider": "local", "ai_generated": True, "verified": False}


class OllamaAssistant(AssistantProvider):
    def __init__(self) -> None:
        self.base_url = os.getenv("OLLAMA_BASE_URL", "http://127.0.0.1:11434")
        self.model = os.getenv("OLLAMA_MODEL", "llama3.2")

    def status(self) -> dict:
        try:
            response = httpx.get(f"{self.base_url.rstrip('/')}/api/tags",
                                 timeout=float(os.getenv("AI_TIMEOUT_SECONDS", "10")))
            response.raise_for_status()
            models = [item["name"] for item in response.json().get("models", [])]
            return {"provider": "ollama", "available": True, "models": models, "selected_model": self.model}
        except (httpx.HTTPError, httpx.TimeoutException, ValueError):
            return {"provider": "ollama", "available": False, "models": [], "selected_model": self.model}

    def chat(self, message: str) -> dict:
        try:
            response = httpx.post(
                f"{self.base_url.rstrip('/')}/api/generate",
                json={"model": self.model, "prompt": message, "stream": False},
                timeout=float(os.getenv("AI_TIMEOUT_SECONDS", "10")),
            )
            response.raise_for_status()
            return {"answer": response.json().get("response", ""), "provider": "ollama", "ai_generated": True, "verified": False}
        except (httpx.HTTPError, httpx.TimeoutException, ValueError) as exc:
            raise RuntimeError("AI provider is unavailable") from exc


class OpenAIAssistant(AssistantProvider):
    def __init__(self) -> None:
        self.api_key = os.getenv("OPENAI_API_KEY")
        self.model = os.getenv("OPENAI_MODEL", "gpt-4o-mini")

    def chat(self, message: str) -> dict:
        if not self.api_key:
            raise RuntimeError("OpenAI API key is not configured")
        try:
            response = httpx.post(
                "https://api.openai.com/v1/chat/completions",
                headers={"Authorization": f"Bearer {self.api_key}", "Content-Type": "application/json"},
                json={"model": self.model, "messages": [{"role": "user", "content": message}], "temperature": 0.2},
                timeout=float(os.getenv("AI_TIMEOUT_SECONDS", "10")),
            )
            response.raise_for_status()
            answer = response.json()["choices"][0]["message"]["content"]
            return {"answer": answer, "provider": "openai", "ai_generated": True, "verified": False}
        except (httpx.HTTPError, httpx.TimeoutException, KeyError, ValueError) as exc:
            raise RuntimeError("AI provider is unavailable") from exc


class GeminiAssistant(AssistantProvider):
    """Google Gemini provider; the SDK and API key remain server-side."""

    def __init__(self) -> None:
        self.api_key = os.getenv("GEMINI_API_KEY", "").strip()
        self.model = os.getenv("GEMINI_MODEL", "gemini-2.0-flash")
        self._client_instance = None

    def _client(self):
        if not self.api_key:
            raise RuntimeError("Gemini API key is not configured")
        try:
            from google import genai
        except ImportError as exc:
            raise RuntimeError("Gemini provider SDK is not installed") from exc
        if self._client_instance is None:
            self._client_instance = genai.Client(api_key=self.api_key)
        return self._client_instance

    def status(self) -> dict:
        if not self.api_key:
            return {"provider": "gemini", "available": False, "configured": False, "model": self.model}
        try:
            self._client()
            return {"provider": "gemini", "available": True, "configured": True, "model": self.model}
        except (RuntimeError, OSError):
            return {"provider": "gemini", "available": False, "configured": True, "model": self.model}

    def chat(self, message: str) -> dict:
        if not message.strip():
            raise RuntimeError("AI message cannot be empty")
        try:
            response = self._client().models.generate_content(model=self.model, contents=message)
            answer = getattr(response, "text", None) or ""
            if not answer.strip():
                raise RuntimeError("Gemini returned an empty response")
            return {"answer": answer, "provider": "gemini", "ai_generated": True, "verified": False}
        except RuntimeError:
            raise
        except Exception as exc:
            raise RuntimeError("Gemini provider is unavailable") from exc


def get_assistant_provider() -> AssistantProvider:
    provider = os.getenv("AI_PROVIDER", "local").lower()
    if provider == "ollama":
        return OllamaAssistant()
    if provider == "openai":
        return OpenAIAssistant()
    if provider == "gemini":
        return GeminiAssistant()
    return LocalAssistant()
