import hashlib
import os
import threading
from pathlib import Path
from urllib.parse import urlsplit

import joblib
import pandas as pd

from app.ml.features import extract_url_features
from app.services.security import validate_url_syntax


def site_address(url: str) -> str:
    """Reduce a URL to its scheme and host.

    Every legitimate address in the training set is a home page, so the model
    learned that any path means phishing. Outside that distribution its output
    is meaningless: with a path it called Wikipedia and GitHub phishing. Scoring
    the site address keeps the input in the distribution the model knows.
    """
    parsed = urlsplit(url.strip())
    return f"{parsed.scheme.lower()}://{(parsed.hostname or '').rstrip('.')}"


class MlUrlClassifier:
    def __init__(self, model_path: Path) -> None:
        if not model_path.exists():
            raise FileNotFoundError(f"ML model not found: {model_path}")
        self.model = joblib.load(model_path)
        self.model_path = model_path
        self.model_version = "phiusiil-v1"
        self.model_sha256 = hashlib.sha256(model_path.read_bytes()).hexdigest()

    def predict(self, url: str) -> dict:
        if not isinstance(url, str) or not url.strip():
            raise ValueError("URL is required")
        validate_url_syntax(url)
        evaluated = site_address(url)
        frame = pd.DataFrame([extract_url_features(evaluated)])
        probability_legitimate = float(self.model.predict_proba(frame)[0][1])
        phishing_probability = 1.0 - probability_legitimate
        return {
            "prediction": "LEGITIMATE" if probability_legitimate >= 0.5 else "PHISHING",
            "phishing_probability": round(phishing_probability, 6),
            "legitimate_probability": round(probability_legitimate, 6),
            "confidence": round(max(phishing_probability, probability_legitimate), 6),
            "evaluated_url": evaluated,
            "verified_threat": False,
            "model_version": self.model_version,
            "model_sha256": self.model_sha256,
        }


_classifiers: dict[tuple[Path, float], MlUrlClassifier] = {}
_classifier_lock = threading.Lock()


def load_configured_classifier() -> MlUrlClassifier | None:
    """Return the classifier, reading the model file only when it changes."""
    configured = os.getenv("ML_MODEL_PATH")
    path = Path(configured) if configured else (
        Path(__file__).resolve().parents[2] / "models" / "phishing-v1" / "phishing-model.joblib"
    )
    if not path.exists():
        return None
    key = (path, path.stat().st_mtime)
    with _classifier_lock:
        if key not in _classifiers:
            _classifiers.clear()
            _classifiers[key] = MlUrlClassifier(path)
        return _classifiers[key]
