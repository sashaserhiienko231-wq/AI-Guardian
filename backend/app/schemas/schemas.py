from datetime import datetime
import re
from typing import Any, Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator

_EMAIL_PATTERN = re.compile(r"^[^@\s<>]+@[^@\s<>]+\.[^@\s<>]+$")


class UrlScanRequest(BaseModel):
    url: str = Field(min_length=1, max_length=2048)
    allow_external: bool = True


class EmailScanRequest(BaseModel):
    subject: str = Field(default="", max_length=1000)
    body: str = Field(default="", max_length=100000)
    sender: str = Field(default="", max_length=500)
    headers: dict[str, str] = Field(default_factory=dict)
    attachments: list[dict[str, str]] = Field(default_factory=list, max_length=100)


class QRScanRequest(BaseModel):
    content: str = Field(min_length=1, max_length=10000)
    allow_external: bool = True


class PasswordScanRequest(BaseModel):
    password: str = Field(min_length=1, max_length=1024)


class ScanResult(BaseModel):
    id: str
    type: str
    risk_score: int = Field(ge=0, le=100)
    risk_category: str
    indicators: list[dict[str, str]]
    explanations: list[str]
    recommended_actions: list[str]
    timestamp: datetime
    model_config = ConfigDict(from_attributes=True)


class HistoryItem(BaseModel):
    id: str
    scan_type: str
    risk_score: int
    risk_category: str
    indicators: list[Any]
    summary: str
    created_at: datetime
    model_config = ConfigDict(from_attributes=True)


class AssistantMessage(BaseModel):
    role: Literal["user", "assistant"]
    content: str = Field(min_length=1, max_length=5000)


class AssistantRequest(BaseModel):
    message: str = Field(min_length=1, max_length=5000)
    history: list[AssistantMessage] = Field(default_factory=list, max_length=20)
    scan_context_token: str | None = Field(default=None, max_length=12000)


class LearningProgress(BaseModel):
    completed_lessons: list[str] = Field(default_factory=list)
    quiz_results: list[dict[str, Any]] = Field(default_factory=list)


class AuthCredentials(BaseModel):
    email: str = Field(min_length=3, max_length=320)
    password: str = Field(min_length=8, max_length=1024)

    @field_validator("email")
    @classmethod
    def validate_email_format(cls, value: str) -> str:
        normalized = value.strip().lower()
        if not _EMAIL_PATTERN.match(normalized):
            raise ValueError("Enter a valid email address")
        return normalized


class RefreshRequest(BaseModel):
    refresh_token: str = Field(min_length=20, max_length=256)


class DeleteAccountRequest(BaseModel):
    password: str = Field(min_length=1, max_length=1024)
