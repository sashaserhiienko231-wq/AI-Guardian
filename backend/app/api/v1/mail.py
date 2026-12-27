"""Endpoints of the Gmail protection."""
import html
from typing import Annotated, Any

from fastapi import APIRouter, Body, Depends, HTTPException, Query, Request
from fastapi.responses import HTMLResponse, JSONResponse
from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from app.api.v1.security import owner, require_authorization
from app.core.database import get_db
from app.core.limits import SlidingWindowLimiter
from app.models.models import MailAccount, MailFinding, utcnow
from app.schemas.schemas import MailCode, MailItem, MailPage, MailSettings
from app.services import gmail
from app.services.ai_common import AssistantError
from app.services.gmail import MailError

public_mail_router = APIRouter(prefix="/api/v1/mail")
mail_router = APIRouter(prefix="/api/v1/mail", dependencies=[Depends(require_authorization)])
_mail_requests = SlidingWindowLimiter()


def account(key: str = Depends(owner), db: Session = Depends(get_db)) -> MailAccount:
    return gmail.require_account(db, key)


def _limit(key: str, limit: int) -> None:
    if not _mail_requests.allow(key, limit):
        raise HTTPException(status_code=429, detail="Mail check rate limit exceeded",
                            headers={"Retry-After": "60"})


def _own_finding(finding_id: str, current: MailAccount = Depends(account),
                 db: Session = Depends(get_db)) -> MailFinding:
    finding = db.get(MailFinding, finding_id)
    if finding is None or finding.account_id != current.id:
        raise MailError("not_found", 404)
    return finding


@mail_router.get("/status")
def mail_status(key: str = Depends(owner), db: Session = Depends(get_db)):
    return gmail.status(db, key)


@mail_router.post("/connect")
def mail_connect(key: str = Depends(owner), db: Session = Depends(get_db)):
    """The address of Google's sign-in page. The person opens it in a browser."""
    _limit(f"connect {key}", 6)
    return {"auth_url": gmail.start_sign_in(db, key)}


@mail_router.post("/confirm")
def mail_confirm(payload: MailCode, key: str = Depends(owner), db: Session = Depends(get_db)):
    """The number that the browser showed after the sign-in."""
    _limit(f"confirm {key}", 10)
    gmail.confirm_sign_in(db, key, payload.code)
    return gmail.status(db, key)


@mail_router.post("/settings")
def mail_settings(payload: MailSettings, current: MailAccount = Depends(account),
                  db: Session = Depends(get_db)):
    for name, value in payload.model_dump(exclude_none=True).items():
        setattr(current, name, value)
    if payload.ai_consent is False:
        # Taking the consent back also removes what was made with it.
        for finding in db.scalars(select(MailFinding).where(MailFinding.account_id == current.id)):
            finding.ai_report = None
    db.commit()
    return gmail.status(db, current.mailbox)


@mail_router.post("/check")
def mail_check(key: str = Depends(owner), current: MailAccount = Depends(account), db: Session = Depends(get_db)):
    _limit(f"check {current.id}", 6)
    found = gmail.check_mailbox(db, current)
    return {**gmail.status(db, key), "found": found}


@mail_router.get("/findings", response_model=MailPage)
def mail_findings(limit: int = Query(50, ge=1, le=200), current: MailAccount = Depends(account),
                  db: Session = Depends(get_db)):
    return {"items": db.scalars(
        select(MailFinding).where(MailFinding.account_id == current.id)
        .order_by(MailFinding.received_at.desc()).limit(limit)).all()}


@mail_router.post("/findings/{finding_id}/explain", response_model=MailItem)
def mail_explain(finding: MailFinding = Depends(_own_finding), current: MailAccount = Depends(account),
                 db: Session = Depends(get_db)):
    _limit(f"explain {current.id}", 10)
    try:
        return gmail.explain(db, current, finding)
    except AssistantError as exc:
        return JSONResponse({"detail": exc.message, "code": exc.code, "provider_message": exc.provider_message},
                            status_code=exc.status_code)


@mail_router.delete("/findings", status_code=204)
def mail_clear(current: MailAccount = Depends(account), db: Session = Depends(get_db)):
    db.execute(delete(MailFinding).where(MailFinding.account_id == current.id))
    db.commit()


@mail_router.delete("/findings/{finding_id}", status_code=204)
def mail_delete(finding: MailFinding = Depends(_own_finding), db: Session = Depends(get_db)):
    db.delete(finding)
    db.commit()


@mail_router.post("/disconnect")
def mail_disconnect(current: MailAccount = Depends(account), db: Session = Depends(get_db)):
    return {"revoked": gmail.disconnect(db, current)}


@mail_router.post("/run")
def mail_run(db: Session = Depends(get_db)):
    """For an external timer, when the server does not run all the time."""
    _limit("run", 6)
    return {"checked": gmail.run_due(db), "time": utcnow()}


@public_mail_router.post("/push")
def mail_push(request: Request, body: Annotated[dict[str, Any], Body()], db: Session = Depends(get_db)):
    """New mail announced by Google Pub/Sub; the signature is checked, not our token."""
    return {"checked": gmail.handle_push(db, request.headers.get("authorization"), body)}


_PAGE = """<!DOCTYPE html><html lang="uk"><meta charset="utf-8">
<meta name="viewport" content="width=device-width"><title>AI Guardian</title>
<style>body{{font:18px/1.5 system-ui,sans-serif;max-width:34rem;margin:15vh auto;padding:0 1.5rem;
background:#070b18;color:#eef3ff}}h1{{font-size:1.5rem}}p{{color:#a9b6d3}}</style>
<h1>{title}</h1><p>{text}</p></html>"""
_CALLBACK_TEXTS = {
    "sign_in_cancelled": "Ви скасували вхід. Поверніться до AI Guardian, щоб спробувати ще раз.",
    "sign_in_expired": "Це посилання вже використане або застаріло. Почніть підключення в AI Guardian ще раз.",
    "scope_missing": "Google не надав дозволу на читання пошти. Почніть ще раз і залиште позначку біля цього дозволу.",
    "wrong_client": "Google відхилив налаштування сервера. Перевірте GOOGLE_CLIENT_ID, GOOGLE_CLIENT_SECRET "
                    "і GOOGLE_REDIRECT_URI.",
    "api_disabled": "У проєкті Google Cloud не ввімкнено Gmail API.",
}


@public_mail_router.get("/callback", response_class=HTMLResponse)
def mail_callback(state: str = "", code: str = "", db: Session = Depends(get_db)):
    """Google sends the browser here. The page never shows the code or a token."""
    try:
        email, number = gmail.finish_sign_in(db, state[:200], code[:2000])
        status, email = 200, html.escape(email)
        if number:
            title = f"Код: {number}"
            text = (f"Введіть цей код у своєму AI Guardian, щоб під’єднати {email}. Він діє 10 хвилин. "
                    "Нікому його не надсилайте: хто має код, той побачить підозрілі листи з цієї скриньки. "
                    "Якщо підключення почали не ви, просто закрийте сторінку: доступ скасується сам.")
        else:
            title = "Пошту підключено"
            text = (f"AI Guardian може лише читати листи {email}. "
                    "Поверніться до застосунку. Якщо підключення почали не ви, скасуйте доступ на сторінці "
                    "myaccount.google.com/permissions.")
    except MailError as error:
        title, status = "Пошту не підключено", error.status_code
        text = _CALLBACK_TEXTS.get(error.code, "Google не відповів. Спробуйте ще раз трохи пізніше.")
    return HTMLResponse(_PAGE.format(title=title, text=text), status_code=status, headers={
        "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'"})
