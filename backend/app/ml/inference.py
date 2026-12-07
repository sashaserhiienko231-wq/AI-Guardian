from pathlib import Path
import hashlib
import hmac
import os

import joblib
import pandas as pd

from app.ml.features import extract_url_features
from app.services.security import validate_public_url

BUNDLED_MODEL_PATH = (
    Path(__file__).resolve().parents[2] / "models" / "phishing-v1" / "phishing-model.joblib"
)
BUNDLED_MODEL_SHA256 = (
    "4c757eab8ea0eb21724d26fc2fd7c0e41d05047612d7a70e4133ce55e9cd08d5"
)


def _verify_model_integrity(model_path: Path, expected_sha256: str | None) -> str:
    """Compute SHA-256 of the serialized model and enforce integrity before deserialization."""
    if not model_path.is_file():
        raise FileNotFoundError(f"ML model not found: {model_path}")
    actual_sha256 = hashlib.sha256(model_path.read_bytes()).hexdigest()
    if expected_sha256 is not None:
        if not hmac.compare_digest(actual_sha256.lower(), expected_sha256.strip().lower()):
            raise RuntimeError("ML model SHA-256 verification failed; refusing to deserialize untrusted model.")
    return actual_sha256


class MlUrlClassifier:
    def __init__(self, model_path: Path, *, expected_sha256: str | None = None) -> None:
        if not model_path.exists():
            raise FileNotFoundError(f"ML model not found: {model_path}")
        resolved_expected = expected_sha256
        if resolved_expected is None:
            env_sha = os.getenv("ML_MODEL_SHA256", "").strip()
            if env_sha:
                resolved_expected = env_sha
            elif model_path.resolve() == BUNDLED_MODEL_PATH.resolve():
                resolved_expected = BUNDLED_MODEL_SHA256
        self.model_sha256 = _verify_model_integrity(model_path, resolved_expected)
        self.model = joblib.load(model_path)
        self.model_path = model_path
        self.model_version = "phiusiil-v1"

    def predict(self, url: str) -> dict:
        if not isinstance(url, str) or not url.strip():
            raise ValueError("URL is required")
        if len(url) > 2048:
            raise ValueError("URL exceeds 2048 characters")
        validate_public_url(url)
        frame = pd.DataFrame([extract_url_features(url)])
        class_probabilities = self.model.predict_proba(frame)[0]
        predicted_label = int(self.model.predict(frame)[0])
        return {
            "prediction": "LEGITIMATE" if predicted_label == 1 else "PHISHING",
            "model_score": round(float(max(class_probabilities)) * 100, 2),
            "score_semantics": (
                "Uncalibrated classifier output scaled 0-100; not a statistical "
                "probability, confidence, or verified threat."
            ),
            "verified_threat": False,
            "model_version": self.model_version,
            "model_sha256": self.model_sha256,
        }


def load_configured_classifier() -> MlUrlClassifier | None:
    configured = os.getenv("ML_MODEL_PATH")
    path = Path(configured) if configured else (
        Path(__file__).resolve().parents[2] / "models" / "phishing-v1" / "phishing-model.joblib"
    )
    return MlUrlClassifier(path) if path.exists() else None
