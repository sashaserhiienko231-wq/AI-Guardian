import concurrent.futures
import time
import uuid
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from app.main import app
from app.services import auth
from app.core.database import SessionLocal
from app.models.models import (
    Session as AuthSession,
    User,
    UserLearningProgress,
)


def _register(client: TestClient) -> tuple[dict, dict]:
    email = f"{uuid.uuid4().hex}@example.com"
    response = client.post("/api/v1/auth/register", json={"email": email, "password": "TestPassword123!"})
    assert response.status_code == 200
    payload = response.json()
    return payload, {"Authorization": f"Bearer {payload['access_token']}"}


def test_registration_can_be_followed_by_login_after_request_boundary(monkeypatch):
    monkeypatch.setenv("AUTH_SIGNING_KEY", "local-test-signing-key-01234567890123456789")
    monkeypatch.setenv("AUTH_REQUIRED", "false")
    email = f"  {uuid.uuid4().hex}@Example.COM  "
    password = "  ExamplePassword123!  "

    with TestClient(app) as client:
        registration = client.post(
            "/api/v1/auth/register",
            json={"email": email, "password": password},
        )
        assert registration.status_code == 200
        registered = registration.json()

        login = client.post(
            "/api/v1/auth/login",
            json={"email": email.strip().lower(), "password": password},
        )

        assert login.status_code == 200
        assert login.json()["user"]["id"] == registered["user"]["id"]
        assert login.json()["user"]["email"] == email.strip().lower()
        me = client.get(
            "/api/v1/auth/me",
            headers={"Authorization": f"Bearer {login.json()['access_token']}"},
        )
        assert me.status_code == 200
        assert me.json()["id"] == registered["user"]["id"]


def test_missing_signing_key_does_not_create_an_account(monkeypatch):
    monkeypatch.delenv("AUTH_SIGNING_KEY", raising=False)
    email = f"{uuid.uuid4().hex}@example.com"
    response = TestClient(app).post(
        "/api/v1/auth/register",
        json={"email": email, "password": "TestPassword123!"},
    )

    assert response.status_code == 503
    with SessionLocal() as db:
        assert db.query(User).filter(User.email == email).first() is None


def test_two_user_scan_isolation(monkeypatch):
    monkeypatch.setenv("AUTH_SIGNING_KEY", "local-test-signing-key-01234567890123456789")
    monkeypatch.setenv("AUTH_REQUIRED", "true")
    client = TestClient(app)
    _, user_a = _register(client)
    _, user_b = _register(client)
    scan = client.post("/api/v1/scanner/qr", headers=user_a, json={"content": "owner-a"})
    assert scan.status_code == 200
    scan_id = scan.json()["id"]
    assert client.get(f"/api/v1/history/{scan_id}", headers=user_b).status_code == 404
    assert client.delete(f"/api/v1/history/{scan_id}", headers=user_b).status_code == 404
    assert client.get("/api/v1/history/export", headers=user_b).status_code == 200
    assert client.get("/api/v1/dashboard/statistics", headers=user_a).json()["total_scans"] == 1
    assert client.get("/api/v1/dashboard/statistics", headers=user_b).json()["total_scans"] == 0
    assert client.get("/api/v1/dashboard/statistics").status_code == 401


def test_authenticated_users_are_scoped_in_guest_enabled_development(monkeypatch):
    monkeypatch.setenv("AUTH_SIGNING_KEY", "local-test-signing-key-01234567890123456789")
    monkeypatch.setenv("AUTH_REQUIRED", "false")
    client = TestClient(app)
    _, user_a = _register(client)
    _, user_b = _register(client)
    scan = client.post("/api/v1/scanner/qr", headers=user_a, json={"content": "private"})
    assert scan.status_code == 200
    scan_id = scan.json()["id"]

    assert client.get(f"/api/v1/history/{scan_id}", headers=user_b).status_code == 404
    assert client.get(f"/api/v1/history/{scan_id}").status_code == 404
    assert client.get("/api/v1/history", headers=user_a).json()["total"] == 1
    assert client.get("/api/v1/history", headers=user_b).json()["total"] == 0
    guest_history = client.get("/api/v1/history").json()["items"]
    assert scan_id not in {item["id"] for item in guest_history}


def test_refresh_rotation_rejects_replay(monkeypatch):
    monkeypatch.setenv("AUTH_SIGNING_KEY", "local-test-signing-key-01234567890123456789")
    client = TestClient(app)
    payload, _ = _register(client)
    first = client.post("/api/v1/auth/refresh", json={"refresh_token": payload["refresh_token"]})
    assert first.status_code == 200
    replay = client.post("/api/v1/auth/refresh", json={"refresh_token": payload["refresh_token"]})
    assert replay.status_code == 401


def test_logout_revokes_the_access_session(monkeypatch):
    monkeypatch.setenv("AUTH_SIGNING_KEY", "local-test-signing-key-01234567890123456789")
    client = TestClient(app)
    payload, headers = _register(client)

    logout = client.post(
        "/api/v1/auth/logout",
        json={"refresh_token": payload["refresh_token"]},
    )

    assert logout.status_code == 200
    assert client.get("/api/v1/auth/me", headers=headers).status_code == 401


def test_access_token_signature_can_contain_separator_byte(monkeypatch):
    monkeypatch.setenv("AUTH_SIGNING_KEY", "local-test-signing-key-01234567890123456789")
    monkeypatch.setattr(
        auth.hmac,
        "new",
        lambda *args, **kwargs: SimpleNamespace(digest=lambda: b"." * 32),
    )

    token = auth._encode("test-user", "test-session", int(time.time()) + 60)

    assert auth.decode_access(token) == ("test-user", "test-session")


@pytest.mark.parametrize("workers", [5, 10])
def test_refresh_rotation_has_one_winner_under_concurrency(monkeypatch, workers):
    monkeypatch.setenv("AUTH_SIGNING_KEY", "local-test-signing-key-01234567890123456789")
    client = TestClient(app)
    payload, _ = _register(client)
    user_id = payload["user"]["id"]
    refresh_token = payload["refresh_token"]

    def rotate(_):
        with TestClient(app) as concurrent_client:
            return concurrent_client.post(
                "/api/v1/auth/refresh",
                json={"refresh_token": refresh_token},
            ).status_code

    try:
        with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
            statuses = list(pool.map(rotate, range(workers)))

        assert statuses.count(200) == 1
        assert statuses.count(401) == workers - 1
    finally:
        db = SessionLocal()
        try:
            db.query(AuthSession).filter(AuthSession.user_id == user_id).delete(
                synchronize_session=False,
            )
            db.query(User).filter(User.id == user_id).delete(synchronize_session=False)
            db.commit()
        finally:
            db.close()


def test_learning_progress_is_isolated_by_authenticated_user(monkeypatch):
    monkeypatch.setenv("AUTH_SIGNING_KEY", "local-test-signing-key-01234567890123456789")
    monkeypatch.setenv("AUTH_REQUIRED", "true")
    client = TestClient(app)
    user_a, headers_a = _register(client)
    user_b, headers_b = _register(client)

    try:
        updated = client.post(
            "/api/v1/learning/progress",
            headers=headers_a,
            json={"completed_lessons": ["phishing"], "quiz_results": [{"score": 1}]},
        )
        assert updated.status_code == 200
        assert client.get(
            "/api/v1/learning/progress",
            headers=headers_a,
        ).json()["completed_lessons"] == ["phishing"]
        assert client.get(
            "/api/v1/learning/progress",
            headers=headers_b,
        ).json() == {"completed_lessons": [], "quiz_results": []}
        assert client.get("/api/v1/learning/progress").status_code == 401
        assert client.post(
            "/api/v1/learning/progress",
            json={"completed_lessons": ["passwords"], "quiz_results": []},
        ).status_code == 401
    finally:
        db = SessionLocal()
        try:
            user_ids = [user_a["user"]["id"], user_b["user"]["id"]]
            db.query(UserLearningProgress).filter(
                UserLearningProgress.user_id.in_(user_ids),
            ).delete(synchronize_session=False)
            db.query(AuthSession).filter(AuthSession.user_id.in_(user_ids)).delete(
                synchronize_session=False,
            )
            db.query(User).filter(User.id.in_(user_ids)).delete(
                synchronize_session=False,
            )
            db.commit()
        finally:
            db.close()


def test_production_requires_auth_even_without_auth_required_flag(monkeypatch):
    monkeypatch.setenv("AUTH_REQUIRED", "false")
    monkeypatch.setenv("APP_ENV", "production")
    monkeypatch.setenv("API_PRODUCTION", "false")

    response = TestClient(app).get("/api/v1/dashboard/statistics")

    assert response.status_code == 401
