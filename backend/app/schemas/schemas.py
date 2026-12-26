from datetime import datetime, timezone
from typing import Annotated, Any, Literal

from pydantic import AfterValidator, BaseModel, ConfigDict, Field


def _as_utc(value: datetime) -> datetime:
    """SQLite drops the time zone, so a naive value read back is UTC."""
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


UtcDatetime = Annotated[datetime, AfterValidator(_as_utc)]


class UrlScanRequest(BaseModel):
    url: str = Field(min_length=1, max_length=2048)


class EmailScanRequest(BaseModel):
    subject: str = Field(default="", max_length=1000)
    body: str = Field(default="", max_length=100000)
    sender: str = Field(default="", max_length=500)
    headers: dict[Annotated[str, Field(max_length=200)], Annotated[str, Field(max_length=10000)]] = Field(
        default_factory=dict, max_length=100)


class QRScanRequest(BaseModel):
    content: str = Field(min_length=1, max_length=10000)


class Indicator(BaseModel):
    code: str
    title: str


class ScanResult(BaseModel):
    id: str
    type: str
    risk_score: int = Field(ge=0, le=100)
    risk_category: str
    indicators: list[Indicator]
    explanations: list[str]
    recommended_actions: list[str]
    action_codes: list[str]
    target: str
    timestamp: UtcDatetime
    engine: Literal["server"] = "server"
    checks: dict[str, str] | None = None
    reason_code: str | None = None
    ml_prediction: dict[str, Any] | None = None
    ml_disclosure: str | None = None


class HistoryItem(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    scan_type: str
    risk_score: int
    risk_category: str
    indicators: list[Any]
    summary: str
    target: str
    created_at: UtcDatetime


class HistoryPage(BaseModel):
    items: list[HistoryItem]
    page: int
    limit: int
    total: int


class ModelStep(BaseModel):
    """A step of an earlier Gemini answer, returned to it as received."""
    model_config = ConfigDict(extra="allow")

    type: Literal["thought", "model_output"]


class ChatTurn(BaseModel):
    role: Literal["user", "assistant"]
    content: str = Field(min_length=1, max_length=20000)
    steps: list[ModelStep] = Field(default_factory=list, max_length=20)


class AssistantRequest(BaseModel):
    message: str = Field(min_length=1, max_length=16000)
    history: list[ChatTurn] = Field(default_factory=list, max_length=40)
    language: Literal["uk", "en"] | None = None


class LearningProgress(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    completed_lessons: list[Annotated[str, Field(max_length=64)]] = Field(default_factory=list, max_length=200)
    quiz_results: list[dict[str, Any]] = Field(default_factory=list, max_length=200)


class MailSettings(BaseModel):
    """Only the given settings change."""
    auto_check: bool | None = None
    interval_minutes: Literal[15, 30, 60, 180] | None = None
    ai_consent: bool | None = None


class MailCode(BaseModel):
    code: str = Field(pattern=r"^\d{6}$")


class MailItem(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    sender: str
    subject: str
    links: list[str]
    risk_score: int
    risk_category: str
    indicators: list[str]
    ai_report: dict[str, Any] | None
    received_at: UtcDatetime
    created_at: UtcDatetime


class MailPage(BaseModel):
    items: list[MailItem]
