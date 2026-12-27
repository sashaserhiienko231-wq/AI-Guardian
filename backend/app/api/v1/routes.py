import os
import time
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from fastapi.encoders import jsonable_encoder
from fastapi.responses import JSONResponse, Response
from sqlalchemy import delete, select, text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.api.v1.security import owner, owner_if_known, require_authorization
from app.core.config import VERSION, access_tokens, env_int, has_valid_token
from app.core.database import get_db
from app.core.limits import SlidingWindowLimiter
from app.ml.inference import load_configured_classifier
from app.models.models import LearningProgressRow, ScanHistory
from app.schemas.schemas import (
    AssistantRequest, EmailScanRequest, HistoryItem, HistoryPage, LearningProgress,
    QRScanRequest, ScanResult, UrlScanRequest,
)
from app.services import gemini, gmail, protection, safe_browsing, threat_lists
from app.services.ai_assistant import (
    AssistantError, OllamaAssistant, active_provider_name, diagnose_gemini, get_assistant_provider,
)
from app.services.history import (
    export_csv, find_scans, retention_days, save_scan, statistics,
)
from app.services.security import analyze_email, analyze_qr, analyze_url

ML_DISCLOSURE = "Probabilistic model output, not a confirmed threat."


public_router = APIRouter(prefix="/api/v1")
router = APIRouter(prefix="/api/v1", dependencies=[Depends(require_authorization)])
_assistant_requests = SlidingWindowLimiter()
_protection_requests = SlidingWindowLimiter()


def _limit(limiter: SlidingWindowLimiter, request: Request, group: str, limit: int) -> None:
    key = f"{group} {request.client.host if request.client else 'unknown'}"
    if not limiter.allow(key, limit):
        raise HTTPException(status_code=429, detail="Rate limit exceeded", headers={"Retry-After": "60"})


# --- Service state ----------------------------------------------------------

@public_router.get("/health")
def health():
    return {"status": "ok", "service": "AI Guardian", "version": VERSION}


def database_state(db: Session) -> str:
    try:
        db.execute(text("SELECT 1"))
        return "ready"
    except SQLAlchemyError:
        return "not_ready"


# Every question wakes a sleeping database, and the free hours of a hosted one are limited:
# strangers who ask all day get the last good answer for so long.
_DATABASE_ANSWER_SECONDS = 1800
_database_answered = float("-inf")


@public_router.get("/ready")
def readiness(request: Request, db: Session = Depends(get_db)):
    global _database_answered
    stranger = access_tokens() and not has_valid_token(request.headers.get("authorization"))
    if stranger and time.monotonic() - _database_answered < _DATABASE_ANSWER_SECONDS:
        database = "ready"
    elif (database := database_state(db)) == "ready":
        _database_answered = time.monotonic()
    components = {
        "database": database,
        "ml_model": "ready" if load_configured_classifier() else "not_configured",
        "ai_local": "ready",
        "ai_provider": active_provider_name(),
        "safe_browsing": "configured" if safe_browsing.is_configured() else "not_configured",
        "blocklist": threat_lists.state(),
        "mail": "configured" if gmail.is_configured() else "not_configured",
    }
    ready = components["database"] == "ready"
    return JSONResponse(
        {"status": "ready" if ready else "not_ready", "components": components},
        status_code=200 if ready else 503,
    )


@router.get("/session")
def session():
    """Lets a client confirm that its address and access token are accepted."""
    return {"status": "ok", "version": VERSION}


@router.get("/protection")
def protection_state():
    """The result of real tests, at most a few minutes old."""
    return {"assistant": active_provider_name(), "components": protection.overview()}


@router.post("/protection/{component}/check")
def protection_check(component: Literal[protection.COMPONENTS], request: Request):
    """Test one component again, now. The threat lists are downloaded again."""
    _limit(_protection_requests, request, component, 6)
    return protection.check(component, forced=True)


# --- Scanners ---------------------------------------------------------------

@router.post("/scanner/url", response_model=ScanResult, response_model_exclude_unset=True)
def scan_url(payload: UrlScanRequest, me: str | None = Depends(owner_if_known),
             db: Session = Depends(get_db)):
    result = analyze_url(payload.url)
    classifier = load_configured_classifier()
    if classifier and "USERINFO_DECEPTION" not in {item["code"] for item in result["indicators"]}:
        prediction, disclosure = classifier.predict(payload.url), ML_DISCLOSURE
    else:
        prediction, disclosure = None, "The model was not applied to this address."
    return {**save_scan(db, me, "url", result), "engine": "server",
            "ml_prediction": prediction, "ml_disclosure": disclosure}


@router.post("/scanner/url/ml")
def scan_url_ml(payload: UrlScanRequest):
    classifier = load_configured_classifier()
    if not classifier:
        raise HTTPException(status_code=503, detail="No trained ML model is currently loaded")
    return {"url": payload.url, "ml_prediction": classifier.predict(payload.url),
            "disclosure": ML_DISCLOSURE}


@router.post("/scanner/email", response_model=ScanResult, response_model_exclude_unset=True)
def scan_email(payload: EmailScanRequest, me: str | None = Depends(owner_if_known),
               db: Session = Depends(get_db)):
    if not (payload.subject.strip() or payload.body.strip() or payload.sender.strip()):
        raise HTTPException(status_code=422, detail="Provide a sender, a subject or a message body")
    result = analyze_email(payload.subject, payload.body, payload.sender, payload.headers)
    return {**save_scan(db, me, "email", result), "engine": "server"}


@router.post("/scanner/qr", response_model=ScanResult, response_model_exclude_unset=True)
def scan_qr(payload: QRScanRequest, me: str | None = Depends(owner_if_known),
            db: Session = Depends(get_db)):
    return {**save_scan(db, me, "qr", analyze_qr(payload.content)), "engine": "server"}


# --- History ----------------------------------------------------------------
# People who share a server share its token. Their checks are kept apart by the
# random key of each device, and an unknown identifier looks like a foreign one.

def own_scan(scan_id: str, me: str = Depends(owner), db: Session = Depends(get_db)) -> ScanHistory:
    item = db.get(ScanHistory, scan_id)
    if item is None or item.owner != me:
        raise HTTPException(status_code=404, detail="Scan not found")
    return item


@router.get("/history", response_model=HistoryPage)
def history(page: int = Query(1, ge=1, le=100_000), limit: int = Query(20, ge=1, le=100),
            scan_type: Literal["url", "email", "qr"] | None = None,
            q: str | None = Query(None, max_length=200),
            level: Literal["low", "elevated", "high", "unknown"] | None = None,
            period: Literal["day", "week", "month"] | None = None,
            sort: Literal["newest", "oldest", "risk_high", "risk_low"] = "newest",
            me: str = Depends(owner), db: Session = Depends(get_db)):
    items, total = find_scans(db, me, page=page, limit=limit, scan_type=scan_type, search=q,
                              level=level, period=period, sort=sort)
    return {"items": items, "page": page, "limit": limit, "total": total}


@router.get("/history/export")
def export_history(format: Literal["json", "csv"] = "json", me: str = Depends(owner),
                   db: Session = Depends(get_db)):
    rows = list(db.scalars(select(ScanHistory).where(ScanHistory.owner == me).order_by(ScanHistory.created_at.desc())))
    disposition = {"Content-Disposition": f"attachment; filename=ai_guardian_history.{format}"}
    if format == "csv":
        return Response(export_csv(rows), media_type="text/csv; charset=utf-8", headers=disposition)
    return JSONResponse(jsonable_encoder([HistoryItem.model_validate(row) for row in rows]),
                        headers=disposition)


@router.get("/history/{scan_id}", response_model=HistoryItem)
def history_detail(item: ScanHistory = Depends(own_scan)):
    return item


@router.delete("/history", status_code=204)
def clear_history(me: str = Depends(owner), db: Session = Depends(get_db)):
    db.execute(delete(ScanHistory).where(ScanHistory.owner == me))
    db.commit()


@router.delete("/history/{scan_id}", status_code=204)
def delete_history(item: ScanHistory = Depends(own_scan), db: Session = Depends(get_db)):
    db.delete(item)
    db.commit()


@router.get("/dashboard/statistics")
def dashboard(period: Literal["all", "day", "week", "month"] = "all",
              utc_offset: int = Query(0, ge=-840, le=840, description="Client offset in minutes"),
              me: str = Depends(owner), db: Session = Depends(get_db)):
    return statistics(db, me, period, utc_offset)


# --- Assistant --------------------------------------------------------------

@router.post("/assistant/chat")
def assistant_chat(payload: AssistantRequest, request: Request):
    _limit(_assistant_requests, request, "chat", env_int("AI_RATE_LIMIT_PER_MINUTE", 20, 1))
    try:
        return get_assistant_provider().chat(
            payload.message, [turn.model_dump() for turn in payload.history], payload.language)
    except AssistantError as exc:
        return JSONResponse(
            {"detail": exc.message, "code": exc.code, "provider_message": exc.provider_message},
            status_code=exc.status_code)


@router.post("/assistant/diagnostics")
def assistant_diagnostics(request: Request, language: Literal["uk", "en"] = "uk"):
    """Asks Gemini five real questions, so it is limited more strictly than the chat."""
    _limit(_assistant_requests, request, "diagnostics", 3)
    return diagnose_gemini(language)


@router.get("/assistant/providers")
def assistant_providers():
    active = active_provider_name()
    providers = [
        {"name": "local", "available": True, "configured": active == "local"},
        {"name": "gemini", "available": gemini.is_configured(), "configured": active == "gemini",
         "selected_model": gemini.model_name()},
        {"name": "ollama", "available": False, "configured": active == "ollama"},
        {"name": "openai", "available": bool((os.getenv("OPENAI_API_KEY") or "").strip()),
         "configured": active == "openai"},
    ]
    if active == "ollama":
        providers[2] = {**providers[2], **OllamaAssistant().status()}
    return {"active_provider": active, "providers": providers}


@router.get("/assistant/models/ollama")
def ollama_models():
    return OllamaAssistant().status()


# --- Learning ---------------------------------------------------------------

# The same lessons as in apps/mobile/assets/data/lessons.json.
LESSONS = [
    ("cyber-basics", "Cybersecurity basics", "Основи кібербезпеки", "beginner"),
    ("phishing", "Phishing awareness", "Як розпізнати фішинг", "beginner"),
    ("scam-sites", "Scam websites", "Шахрайські сайти", "beginner"),
    ("passwords", "Password security", "Безпека паролів", "beginner"),
    ("two-factor", "Two-factor protection", "Двофакторний захист", "beginner"),
    ("mail-safety", "Safe mail and attachments", "Безпека пошти та вкладень", "beginner"),
    ("social-media", "Safety in social networks", "Безпека в соцмережах", "beginner"),
    ("phone-basics", "Smartphone safety basics", "Основи безпеки смартфона", "beginner"),
    ("safe-browsing", "Safe browsing", "Безпечний перегляд", "beginner"),
    ("url-analysis", "URL analysis, forged domains and Punycode", "Аналіз URL, підроблені домени та Punycode", "intermediate"),
    ("qr-safety", "QR code safety", "Безпека QR-кодів", "intermediate"),
    ("mail-headers", "Mail headers, SPF, DKIM and DMARC", "Заголовки листів, SPF, DKIM і DMARC", "intermediate"),
    ("phone-scams", "Social engineering: calls and messengers", "Соціальна інженерія: дзвінки та месенджери", "intermediate"),
    ("public-networks", "Public Wi-Fi, DNS and DoH", "Публічні Wi-Fi, DNS і DoH", "intermediate"),
    ("malware", "Malicious software", "Шкідливі програми", "intermediate"),
    ("windows-safety", "Windows security", "Безпека Windows", "intermediate"),
    ("android-permissions", "Android permissions", "Дозволи Android", "intermediate"),
    ("password-managers", "Password managers and passkeys", "Менеджери паролів і Passkeys", "intermediate"),
    ("oauth-safety", "Signing in safely with Google and others", "Безпечний вхід через Google та інші сервіси", "intermediate"),
    ("phishing-domains", "In-depth analysis of phishing domains", "Глибокий аналіз фішингових доменів", "advanced"),
    ("http-tls", "HTTP headers and TLS certificates", "HTTP-заголовки та TLS-сертифікати", "advanced"),
    ("forensics", "Basics of digital forensics", "Основи цифрової криміналістики", "advanced"),
    ("windows-processes", "Processes and network connections of Windows", "Процеси та мережеві з’єднання Windows", "advanced"),
    ("traffic-analysis", "Basics of network traffic analysis", "Основи аналізу мережевого трафіку", "advanced"),
    ("siem-detection", "SIEM and threat detection", "SIEM і виявлення загроз", "advanced"),
    ("ransomware", "Countering ransomware", "Протидія програмам-вимагачам", "advanced"),
    ("threat-intelligence", "Threat intelligence and attack analysis", "Threat Intelligence та аналіз атак", "advanced"),
    ("api-oauth", "Security of APIs, OAuth and tokens", "Безпека API, OAuth і токенів", "advanced"),
    ("threat-modeling", "Threat modelling and infrastructure protection", "Моделювання загроз і захист інфраструктури", "advanced"),
    ("incident-response", "Incident response", "Реагування на інциденти", "advanced"),
    ("cloud-security", "Security of cloud services", "Безпека хмарних сервісів", "advanced"),
]


@router.get("/learning/lessons")
def learning_lessons():
    return [
        {"id": lesson_id, "title": english, "localized_title": {"uk": ukrainian, "en": english}, "level": level}
        for lesson_id, english, ukrainian, level in LESSONS
    ]


@router.get("/learning/progress", response_model=LearningProgress)
def get_progress(me: str = Depends(owner), db: Session = Depends(get_db)):
    return db.get(LearningProgressRow, me) or LearningProgress()


@router.post("/learning/progress", response_model=LearningProgress)
def update_progress(progress: LearningProgress, me: str = Depends(owner), db: Session = Depends(get_db)):
    row = db.merge(LearningProgressRow(
        id=me,
        completed_lessons=list(dict.fromkeys(progress.completed_lessons)),
        quiz_results=progress.quiz_results,
    ))
    db.commit()
    return row


@router.delete("/me")
def forget_me(me: str = Depends(owner), db: Session = Depends(get_db)):
    """Delete all data of one person and end the access to their mailbox at Google."""
    revoked = gmail.forget(db, me)
    db.execute(delete(ScanHistory).where(ScanHistory.owner == me))
    db.execute(delete(LearningProgressRow).where(LearningProgressRow.id == me))
    db.commit()
    return {"revoked": revoked}


@router.get("/settings")
def settings():
    return {"language": "uk", "theme": "dark", "retention_days": retention_days()}
