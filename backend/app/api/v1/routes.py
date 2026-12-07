from collections import defaultdict, deque
import csv
from datetime import datetime, timedelta, timezone
import hashlib
import io
import os
import time
from uuid import uuid4

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request
from fastapi.responses import JSONResponse, StreamingResponse
from sqlalchemy import desc, func, text, update
from sqlalchemy.exc import IntegrityError, OperationalError
from sqlalchemy.orm import Session

from app.core.database import get_db
from app.core.retention import get_retention_days, maybe_purge_expired_data
from app.ml.inference import load_configured_classifier
from app.models.models import (
    ScanHistory,
    Session as AuthSession,
    User,
    UserLearningProgress,
)
from app.schemas.schemas import (
    AssistantRequest,
    AuthCredentials,
    DeleteAccountRequest,
    EmailScanRequest,
    LearningProgress,
    QRScanRequest,
    RefreshRequest,
    UrlScanRequest,
)
from app.services.ai_assistant import (
    _guard_answer,
    external_ai_enabled,
    get_assistant_provider,
    get_gemini_api_key,
    get_gemini_provider_status,
)
from app.services.assistant_context import (
    issue_scan_context_token,
    redact_url_for_assistant,
    verify_scan_context_token,
)
from app.services.auth import (
    auth_dependency,
    current_user,
    hash_password,
    issue_tokens,
    validate_auth_configuration,
    verify_password,
)
from app.services.launcher_auth import proof_for_challenge
from app.services.security import (
    analyze_email,
    analyze_qr,
    analyze_url,
    external_reputation_enabled,
)

router = APIRouter(prefix="/api/v1")
_assistant_requests: dict[str, deque[float]] = defaultdict(deque)
_auth_requests: dict[str, deque[float]] = defaultdict(deque)
_MAX_RATE_LIMIT_KEYS = 10_000


def _enforce_window_rate_limit(
    buckets: dict[str, deque[float]],
    key: str,
    limit: int,
    detail: str,
) -> None:
    now = time.monotonic()
    if key not in buckets and len(buckets) >= _MAX_RATE_LIMIT_KEYS:
        stale = [k for k, q in buckets.items() if not q or now - q[-1] > 60]
        for k in stale:
            del buckets[k]
        if len(buckets) >= _MAX_RATE_LIMIT_KEYS:
            buckets.clear()
    window = buckets[key]
    while window and now - window[0] > 60:
        window.popleft()
    if len(window) >= max(1, limit):
        raise HTTPException(status_code=429, detail=detail)
    window.append(now)


def _safe_csv_cell(value: object) -> str:
    text_value = "" if value is None else str(value)
    if text_value.startswith(("=", "+", "-", "@", "\t", "\r")):
        return "'" + text_value
    return text_value


def require_user_if_enabled(
    authorization: str | None = Header(default=None),
    db: Session = Depends(get_db),
):
    enabled_values = {"1", "true", "yes"}
    auth_required = os.getenv("AUTH_REQUIRED", "true").lower() in enabled_values
    production = (
        os.getenv("APP_ENV", "development").lower() == "production"
        or os.getenv("API_PRODUCTION", "false").lower() in enabled_values
    )
    if auth_required or production or authorization is not None:
        return current_user(authorization, db)
    return None


@router.post("/auth/register")
def register(payload: AuthCredentials, request: Request, db: Session = Depends(get_db)):
    host = request.client.host if request.client else "unknown"
    _enforce_window_rate_limit(
        _auth_requests,
        f"register:{host}",
        int(os.getenv("AUTH_RATE_LIMIT_PER_MINUTE", "10")),
        "Too many authentication attempts; please wait before retrying",
    )
    try:
        validate_auth_configuration()
    except RuntimeError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc
    email = payload.email.strip().lower()
    if db.query(User).filter(User.email == email).first():
        raise HTTPException(status_code=409, detail="Account already exists")
    user = User(email=email, password_hash=hash_password(payload.password))
    db.add(user)
    try:
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(status_code=409, detail="Account already exists") from exc
    db.refresh(user)
    return {"user": {"id": user.id, "email": user.email}, **issue_tokens(db, user)}


@router.post("/auth/login")
def login(payload: AuthCredentials, request: Request, db: Session = Depends(get_db)):
    host = request.client.host if request.client else "unknown"
    _enforce_window_rate_limit(
        _auth_requests,
        f"login:{host}",
        int(os.getenv("AUTH_RATE_LIMIT_PER_MINUTE", "10")),
        "Too many authentication attempts; please wait before retrying",
    )
    try:
        validate_auth_configuration()
    except RuntimeError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc
    user = db.query(User).filter(User.email == payload.email.strip().lower()).first()
    if not user or not verify_password(payload.password, user.password_hash):
        raise HTTPException(status_code=401, detail="Invalid credentials")
    return {"user": {"id": user.id, "email": user.email}, **issue_tokens(db, user)}


@router.get("/auth/me")
def me(authorization: str | None = Depends(auth_dependency), db: Session = Depends(get_db)):
    user = current_user(authorization, db)
    return {"id": user.id, "email": user.email}


@router.delete("/auth/me")
def delete_account(
    payload: DeleteAccountRequest,
    authorization: str | None = Depends(auth_dependency),
    db: Session = Depends(get_db),
):
    """Permanently delete the authenticated user's account and all associated data."""
    user = current_user(authorization, db)
    if not verify_password(payload.password, user.password_hash):
        raise HTTPException(status_code=401, detail="Invalid credentials")
    db.query(ScanHistory).filter(ScanHistory.owner_id == user.id).delete(synchronize_session=False)
    db.query(UserLearningProgress).filter(UserLearningProgress.user_id == user.id).delete(synchronize_session=False)
    db.query(AuthSession).filter(AuthSession.user_id == user.id).delete(synchronize_session=False)
    db.query(User).filter(User.id == user.id).delete(synchronize_session=False)
    db.commit()
    return {"status": "deleted"}


@router.post("/auth/refresh")
def refresh(payload: RefreshRequest, request: Request, db: Session = Depends(get_db)):
    host = request.client.host if request.client else "unknown"
    _enforce_window_rate_limit(
        _auth_requests,
        f"refresh:{host}",
        int(os.getenv("AUTH_RATE_LIMIT_PER_MINUTE", "20")),
        "Too many token refresh attempts; please wait before retrying",
    )
    token_hash = hashlib.sha256(payload.refresh_token.encode()).hexdigest()
    session = db.query(AuthSession).filter(AuthSession.refresh_token_hash == token_hash).first()
    expires_at = session.expires_at.replace(tzinfo=timezone.utc) if session and session.expires_at.tzinfo is None else (session.expires_at if session else None)
    if not session or session.revoked or expires_at <= datetime.now(timezone.utc):
        raise HTTPException(status_code=401, detail="Invalid refresh token")
    try:
        rotation = db.execute(
            update(AuthSession)
            .where(
                AuthSession.id == session.id,
                AuthSession.revoked.is_(False),
            )
            .values(revoked=True)
            .execution_options(synchronize_session=False)
        )
        if rotation.rowcount != 1:
            db.rollback()
            raise HTTPException(status_code=401, detail="Invalid refresh token")
        db.commit()
    except OperationalError as exc:
        db.rollback()
        raise HTTPException(status_code=401, detail="Invalid refresh token") from exc
    user = db.get(User, session.user_id)
    if not user:
        raise HTTPException(status_code=401, detail="Invalid session")
    return {"user": {"id": user.id, "email": user.email}, **issue_tokens(db, user)}


@router.post("/auth/logout")
def logout(payload: RefreshRequest, db: Session = Depends(get_db)):
    token_hash = hashlib.sha256(payload.refresh_token.encode()).hexdigest()
    session = db.query(AuthSession).filter(AuthSession.refresh_token_hash == token_hash).first()
    if session:
        session.revoked = True
        db.commit()
    return {"status": "ok"}


def save_scan(db: Session, scan_type: str, result: dict, owner: User | None = None) -> dict:
    scan_id = str(uuid4())
    row = ScanHistory(
        id=scan_id,
        scan_type=scan_type,
        risk_score=result["risk_score"],
        risk_category=result["risk_category"],
        indicators=result["indicators"],
        summary="; ".join(result["explanations"])[:500],
        owner_id=owner.id if owner else None,
    )
    db.add(row)
    db.commit()
    db.refresh(row)
    response = {
        "id": scan_id, "type": scan_type, "risk_score": result["risk_score"],
        "risk_category": result["risk_category"], "indicators": result["indicators"],
        "explanations": result["explanations"],
        "recommended_actions": result["recommended_actions"],
        "timestamp": row.created_at,
    }
    for key in (
        "status",
        "confidence",
        "checked_at",
        "methods",
        "reachability",
        "reputation_sources",
        "score_semantics",
        "evidence_level",
        "redirects_followed",
        "sender",
        "subject",
        "links",
        "attachments",
    ):
        if key in result:
            response[key] = result[key]
    return response


@router.get("/health")
def health():
    return {"status": "ok", "service": "AI Guardian", "version": "2.0.0"}


@router.get("/ready")
def readiness(request: Request, db: Session = Depends(get_db)):
    components: dict[str, str] = {}
    try:
        db.execute(text("SELECT 1"))
        components["database"] = "ready"
    except Exception:
        components["database"] = "not_ready"
    classifier = load_configured_classifier()
    components["ml_model"] = "ready" if classifier else "not_configured"
    components["ai_local"] = "ready"
    provider = os.getenv("AI_PROVIDER", "local").lower()
    components["ai_provider"] = provider
    if provider == "gemini":
        gemini_status = get_gemini_provider_status()["state"]
        provider_state = {
            "active": "ready",
            "configured": "configured",
            "degraded": "unavailable",
            "not_configured": "not_configured",
        }[gemini_status]
    elif provider == "openai":
        provider_state = "configured" if os.getenv("OPENAI_API_KEY") else "not_configured"
    elif provider == "ollama":
        from app.services.ai_assistant import OllamaAssistant

        provider_state = (
            "ready"
            if OllamaAssistant().status(timeout_seconds=1.0)["available"]
            else "unavailable"
        )
    elif provider == "local":
        provider_state = "not_configured"
    else:
        provider_state = "unsupported"
    components["ai_provider_state"] = provider_state
    ready = components["database"] == "ready"
    response = {
        "status": "ready" if ready else "not_ready",
        "components": components,
    }
    challenge = request.headers.get("x-ai-guardian-challenge")
    if challenge:
        proof = proof_for_challenge(challenge)
        if proof is not None:
            response["launcher_proof"] = proof
    return response


@router.post("/scanner/url")
def scan_url(payload: UrlScanRequest, db: Session = Depends(get_db), owner: User | None = Depends(require_user_if_enabled)):
    maybe_purge_expired_data(db)
    try:
        result = analyze_url(payload.url, check_external=payload.allow_external)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    response = save_scan(db, "url", result, owner)
    classifier = load_configured_classifier()
    if classifier:
        response["ml_prediction"] = classifier.predict(payload.url)
        response["ml_disclosure"] = (
            "Uncalibrated model score; not a probability or confirmed threat."
        )
    else:
        response["ml_prediction"] = None
        response["ml_disclosure"] = "No trained ML model is currently loaded."
    response["assistant_context_token"] = issue_scan_context_token(
        {
            "scan_id": response["id"],
            "url": redact_url_for_assistant(payload.url),
            "status": result.get("status", "Unknown"),
            "risk_score": result.get("risk_score"),
            "risk_category": result.get("risk_category", "UNKNOWN"),
            "indicators": result.get("indicators", []),
            "explanations": result.get("explanations", []),
            "recommended_actions": result.get("recommended_actions", []),
            "methods": result.get("methods", []),
            "reputation_sources": result.get("reputation_sources", {}),
            "checked_at": result.get("checked_at"),
            "score_semantics": result.get("score_semantics"),
            "evidence_level": result.get("evidence_level", "heuristic_indicators"),
            "redirects_followed": result.get("redirects_followed", False),
            "ml_prediction": response.get("ml_prediction"),
        },
        owner_id=owner.id if owner else None,
    )
    return response


@router.post("/scanner/url/ml")
def scan_url_ml(
    payload: UrlScanRequest,
    _owner: User | None = Depends(require_user_if_enabled),
):
    classifier = load_configured_classifier()
    if not classifier:
        raise HTTPException(status_code=503, detail="No trained ML model is currently loaded")
    try:
        prediction = classifier.predict(payload.url)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    return {
        "url": payload.url,
        "ml_prediction": prediction,
        "disclosure": "Probabilistic model output, not a confirmed threat.",
    }


@router.post("/scanner/email")
def scan_email(payload: EmailScanRequest, db: Session = Depends(get_db), owner: User | None = Depends(require_user_if_enabled)):
    maybe_purge_expired_data(db)
    result = analyze_email(
        payload.subject,
        payload.body,
        payload.sender,
        payload.headers,
        payload.attachments,
    )
    return save_scan(db, "email", result, owner)


@router.post("/scanner/qr")
def scan_qr(payload: QRScanRequest, db: Session = Depends(get_db), owner: User | None = Depends(require_user_if_enabled)):
    maybe_purge_expired_data(db)
    try:
        result = analyze_qr(payload.content, allow_external=payload.allow_external)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    return save_scan(db, "qr", result, owner)




@router.get("/history")
def history(page: int = Query(1, ge=1), limit: int = Query(20, ge=1, le=100),
            scan_type: str | None = None, q: str | None = None,
            risk_min: int | None = Query(None, ge=0, le=100),
            risk_max: int | None = Query(None, ge=0, le=100),
            created_after: datetime | None = None,
            sort: str = Query("newest", pattern="^(newest|oldest|risk_high|risk_low)$"),
            db: Session = Depends(get_db), owner: User | None = Depends(require_user_if_enabled)):
    maybe_purge_expired_data(db)
    query = db.query(ScanHistory)
    query = query.filter(
        ScanHistory.owner_id == owner.id if owner else ScanHistory.owner_id.is_(None)
    )
    if scan_type:
        query = query.filter(ScanHistory.scan_type == scan_type)
    if q:
        query = query.filter(ScanHistory.summary.contains(q, autoescape=True))
    if risk_min is not None:
        query = query.filter(ScanHistory.risk_score >= risk_min)
    if risk_max is not None:
        query = query.filter(ScanHistory.risk_score <= risk_max)
    if created_after is not None:
        query = query.filter(ScanHistory.created_at >= created_after)
    if sort == "oldest":
        query = query.order_by(ScanHistory.created_at.asc())
    elif sort == "risk_high":
        query = query.order_by(desc(ScanHistory.risk_score))
    elif sort == "risk_low":
        query = query.order_by(ScanHistory.risk_score.asc())
    else:
        query = query.order_by(desc(ScanHistory.created_at))
    total = query.count()
    items = query.offset((page - 1) * limit).limit(limit).all()
    return {"items": items, "page": page, "limit": limit, "total": total}


@router.delete("/history")
def clear_history(db: Session = Depends(get_db), owner: User | None = Depends(require_user_if_enabled)):
    """Delete all scan history belonging to the authenticated user (or guest scope when enabled)."""
    deleted = (
        db.query(ScanHistory)
        .filter(ScanHistory.owner_id == owner.id if owner else ScanHistory.owner_id.is_(None))
        .delete(synchronize_session=False)
    )
    db.commit()
    return {"deleted": int(deleted or 0)}


@router.get("/history/export")
def export_history(format: str = Query("json", pattern="^(json|csv)$"), db: Session = Depends(get_db), owner: User | None = Depends(require_user_if_enabled)):
    maybe_purge_expired_data(db)
    query = db.query(ScanHistory)
    query = query.filter(
        ScanHistory.owner_id == owner.id if owner else ScanHistory.owner_id.is_(None)
    )
    items = query.order_by(desc(ScanHistory.created_at)).all()
    rows = [
        {
            "id": item.id,
            "scan_type": item.scan_type,
            "risk_score": item.risk_score,
            "risk_category": item.risk_category,
            "indicators": item.indicators,
            "summary": item.summary,
            "created_at": item.created_at.isoformat(),
        }
        for item in items
    ]
    if format == "csv":
        output = io.StringIO()
        writer = csv.DictWriter(output, fieldnames=["id", "scan_type", "risk_score", "risk_category", "summary", "created_at"])
        writer.writeheader()
        for row in rows:
            writer.writerow({key: _safe_csv_cell(row[key]) for key in writer.fieldnames})
        return StreamingResponse(io.BytesIO(output.getvalue().encode("utf-8")), media_type="text/csv",
                                 headers={"Content-Disposition": "attachment; filename=ai_guardian_history.csv"})
    return JSONResponse(rows, headers={"Content-Disposition": "attachment; filename=ai_guardian_history.json"})


@router.get("/history/{scan_id}")
def history_detail(scan_id: str, db: Session = Depends(get_db), owner: User | None = Depends(require_user_if_enabled)):
    item = db.get(ScanHistory, scan_id)
    if item and (item.owner_id != owner.id if owner else item.owner_id is not None):
        item = None
    if not item:
        raise HTTPException(status_code=404, detail="Scan not found")
    return item


@router.delete("/history/{scan_id}", status_code=204)
def delete_history(scan_id: str, db: Session = Depends(get_db), owner: User | None = Depends(require_user_if_enabled)):
    item = db.get(ScanHistory, scan_id)
    if item and (item.owner_id != owner.id if owner else item.owner_id is not None):
        item = None
    if not item:
        raise HTTPException(status_code=404, detail="Scan not found")
    db.delete(item)
    db.commit()
    return None


@router.get("/dashboard/statistics")
def dashboard(period: str = Query("all", pattern="^(all|day|week|month)$"),
              db: Session = Depends(get_db), owner: User | None = Depends(require_user_if_enabled)):
    base_query = db.query(ScanHistory)
    base_query = base_query.filter(
        ScanHistory.owner_id == owner.id if owner else ScanHistory.owner_id.is_(None)
    )
    if period != "all":
        days = {"day": 1, "week": 7, "month": 30}[period]
        base_query = base_query.filter(ScanHistory.created_at >= datetime.now(timezone.utc) - timedelta(days=days))
    total = base_query.count()
    threats = base_query.filter(ScanHistory.risk_score >= 40).count()
    safe = base_query.filter(ScanHistory.risk_score < 20).count()
    suspicious = base_query.filter(ScanHistory.risk_score >= 20).count()
    last = base_query.order_by(desc(ScanHistory.created_at)).first()
    categories = base_query.with_entities(ScanHistory.risk_category, func.count(ScanHistory.id)).group_by(
        ScanHistory.risk_category).all()
    score = 100 - round(threats * 100 / max(total, 1))
    return {
        "period": period, "security_score": max(0, score), "total_scans": total, "threats_detected": threats,
        "safe_scans": safe, "suspicious_scans": suspicious,
        "security_score_formula": "100 - rounded percentage of scans with risk_score >= 40",
        "threat_distribution": [{"category": category, "count": count} for category, count in categories],
        "recommendations": ["Review high-risk findings.", "Keep software updated.", "Use unique passwords."],
        "last_scan_timestamp": last.created_at if last else None,
    }


@router.post("/assistant/chat")
def assistant_chat(
    payload: AssistantRequest,
    request: Request,
    _user: User | None = Depends(require_user_if_enabled),
):
    limit = int(os.getenv("AI_RATE_LIMIT_PER_MINUTE", "20"))
    key = (
        f"user:{_user.id}"
        if _user is not None
        else f"ip:{request.client.host if request.client else 'unknown'}"
    )
    _enforce_window_rate_limit(
        _assistant_requests,
        key,
        limit,
        "AI assistant rate limit exceeded",
    )
    try:
        history = [item.model_dump() for item in payload.history]
        scan_context = None
        if payload.scan_context_token:
            try:
                scan_context = verify_scan_context_token(
                    payload.scan_context_token,
                    owner_id=_user.id if _user else None,
                )
            except ValueError as exc:
                raise HTTPException(
                    status_code=422,
                    detail="Attached URL Scanner result is invalid or expired; rerun the scan.",
                ) from exc
        result = get_assistant_provider().chat(
            payload.message,
            history,
            scan_context=scan_context,
        )
        if isinstance(result, dict) and isinstance(result.get("answer"), str):
            result["answer"] = _guard_answer(
                result["answer"],
                payload.message,
                scan_context,
            )
        return result
    except RuntimeError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc


@router.get("/assistant/providers")
def assistant_providers(_user=Depends(require_user_if_enabled)):
    provider = os.getenv("AI_PROVIDER", "local").lower()
    cloud_allowed = external_ai_enabled()
    gemini_status = get_gemini_provider_status()
    providers = [
        {
            "name": "local",
            "available": False,
            "configured": False,
            "supported": False,
            "external_transfer": False,
            "destination": "None (AI Chat disabled)",
        },
        {
            "name": "ollama",
            "available": False,
            "configured": provider == "ollama",
            "supported": True,
            "external_transfer": False,
            "destination": "Configured Ollama server",
        },
        {
            "name": "openai",
            "available": None,
            "configured": bool(os.getenv("OPENAI_API_KEY")) and cloud_allowed,
            "selected": provider == "openai",
            "supported": True,
            "external_transfer": True,
            "destination": "OpenAI API (api.openai.com)",
        },
        {
            "name": "gemini",
            "available": (
                True
                if gemini_status["state"] == "active" and cloud_allowed
                else False
                if gemini_status["state"] in {"degraded", "not_configured"} or not cloud_allowed
                else None
            ),
            "configured": bool(get_gemini_api_key()) and cloud_allowed,
            "selected": provider == "gemini",
            "supported": True,
            "status": "disabled" if not cloud_allowed else gemini_status["state"],
            "reason": "Disabled by ALLOW_EXTERNAL_AI=false" if not cloud_allowed else gemini_status["reason"],
            "external_transfer": True,
            "destination": "Google Gemini API (generativelanguage.googleapis.com)",
        },
    ]
    from app.services.ai_assistant import OllamaAssistant
    if provider == "ollama":
        providers[1] = OllamaAssistant().status()
        providers[1]["name"] = "ollama"
        providers[1]["configured"] = True
        providers[1]["external_transfer"] = False
        providers[1]["destination"] = "Configured Ollama server"
    return {
        "active_provider": provider,
        "external_ai_allowed": cloud_allowed,
        "providers": providers,
    }


@router.get("/assistant/models/ollama")
def ollama_models(_user=Depends(require_user_if_enabled)):
    from app.services.ai_assistant import OllamaAssistant
    return OllamaAssistant().status()


@router.get("/protection/status")
def protection_status(_user=Depends(require_user_if_enabled)):
    provider = os.getenv("AI_PROVIDER", "local").lower()
    ai_state = "Not configured"
    ai_status_detail = None
    if provider == "local":
        ai_configured = False
    elif provider == "gemini":
        gemini_status = get_gemini_provider_status()
        ai_state = {
            "active": "Active",
            "configured": "Configured",
            "degraded": "Degraded",
            "not_configured": "Not configured",
        }[gemini_status["state"]]
        ai_status_detail = gemini_status["reason"]
        ai_configured = gemini_status["state"] != "not_configured"
    elif provider == "openai":
        ai_configured = bool(os.getenv("OPENAI_API_KEY"))
    elif provider == "ollama":
        from app.services.ai_assistant import OllamaAssistant
        ai_configured = OllamaAssistant().status()["available"]
    else:
        ai_configured = False
    email_credentials_present = bool(
        os.getenv("GMAIL_CLIENT_ID")
        and os.getenv("GMAIL_CLIENT_SECRET")
    ) or bool(
        os.getenv("OUTLOOK_CLIENT_ID")
        and os.getenv("OUTLOOK_CLIENT_SECRET")
    )
    return {
        "overall_status": "Partially Active",
        "modules": [
            {
                "name": "URL Scanner",
                "state": "Active",
                "checks": "Hostname, URL structure, domain similarity, local blocklist, optional Safe Browsing",
                "threats": "Phishing links, suspicious domains, URL indicators",
            },
            {
                "name": "Email Protection",
                "state": "Not implemented",
                "checks": "Manual text/header analysis only; mailbox OAuth and polling are not implemented",
                "threats": "Manual analysis can identify phishing indicators, suspicious links and attachment types",
            },
            {
                "name": "AI Assistant",
                "state": (
                    ai_state
                    if provider == "gemini"
                    else "Active" if ai_configured else "Not configured"
                ),
                "checks": "Configured provider chat with conversation context",
                "threats": "Security explanation and incident interpretation",
                "status_detail": ai_status_detail,
                "disclosure": "Live provider availability is verified when a request is made.",
            },
            {
                "name": "Windows Process Review",
                "state": "Platform-specific",
                "checks": "Read-only selected Windows process paths",
                "threats": "Suspicious user-writable executable locations",
            },
            {
                "name": "Password Center",
                "state": "Active",
                "checks": "Local password pattern and entropy review",
                "threats": "Weak and predictable passwords",
            },
        ],
        "email": {
            "automatic": False,
            "status": "Not implemented",
            "accounts": [],
            "last_scan": None,
            "credentials_present": email_credentials_present,
            "gmail_configured": bool(os.getenv("GMAIL_CLIENT_ID") and os.getenv("GMAIL_CLIENT_SECRET")),
            "outlook_configured": bool(os.getenv("OUTLOOK_CLIENT_ID") and os.getenv("OUTLOOK_CLIENT_SECRET")),
        },
        "provider": provider,
    }


_progress = LearningProgress()


@router.get("/learning/lessons")
def learning_lessons():
    return [
        {"id": "phishing", "title": "Phishing awareness", "localized_title": {"uk": "Усвідомлення фішингу", "en": "Phishing awareness"}, "level": "beginner"},
        {"id": "passwords", "title": "Password security", "localized_title": {"uk": "Безпека паролів", "en": "Password security"}, "level": "beginner"},
        {"id": "safe-browsing", "title": "Safe browsing", "localized_title": {"uk": "Безпечний перегляд", "en": "Safe browsing"}, "level": "intermediate"},
        {"id": "qr-safety", "title": "QR code safety", "localized_title": {"uk": "Безпека QR-кодів", "en": "QR code safety"}, "level": "beginner"},
    ]


@router.get("/learning/progress")
def get_progress(
    db: Session = Depends(get_db),
    owner: User | None = Depends(require_user_if_enabled),
):
    if owner is None:
        return _progress
    progress = db.get(UserLearningProgress, owner.id)
    if progress is None:
        return LearningProgress()
    return LearningProgress(
        completed_lessons=progress.completed_lessons,
        quiz_results=progress.quiz_results,
    )


@router.post("/learning/progress")
def update_progress(
    progress: LearningProgress,
    db: Session = Depends(get_db),
    owner: User | None = Depends(require_user_if_enabled),
):
    global _progress
    if owner is None:
        _progress = progress
        return _progress
    record = db.get(UserLearningProgress, owner.id)
    if record is None:
        record = UserLearningProgress(
            user_id=owner.id,
            completed_lessons=progress.completed_lessons,
            quiz_results=progress.quiz_results,
        )
        db.add(record)
    else:
        record.completed_lessons = progress.completed_lessons
        record.quiz_results = progress.quiz_results
    db.commit()
    return progress


@router.get("/settings")
def settings(_owner: User | None = Depends(require_user_if_enabled)):
    return {
        "language": "uk",
        "theme": "dark",
        "retention_days": get_retention_days(),
        "external_reputation_enabled": external_reputation_enabled(),
        "google_safe_browsing_configured": bool(
            os.getenv("GOOGLE_SAFE_BROWSING_API_KEY", "").strip()
        ),
        "external_ai_enabled": external_ai_enabled(),
        "ai_provider": os.getenv("AI_PROVIDER", "local").lower(),
    }
