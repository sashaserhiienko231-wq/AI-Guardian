"""Loads the rule tables shared by the backend and the Flutter application.

``app/data/security_rules.json`` is the single source of truth. The mobile and
desktop client bundles a byte-identical copy so both engines give the same
verdict; ``tests/test_shared_data.py`` fails when the copies drift apart.
"""
from __future__ import annotations

import json
import re
from functools import lru_cache
from pathlib import Path

DATA_DIRECTORY = Path(__file__).resolve().parents[1] / "data"

# Letters that belong to a word in the languages covered by the rules. Written
# out because Dart's RegExp treats ``\b`` and ``\w`` as ASCII-only.
WORD_CHARACTERS = "a-z0-9_а-яіїєґё"


def _load(name: str) -> dict:
    return json.loads((DATA_DIRECTORY / name).read_text(encoding="utf-8"))


RULES: dict = _load("security_rules.json")


class UrlValidationError(ValueError):
    """An address that cannot be analysed, with a stable machine-readable code."""

    def __init__(self, code: str) -> None:
        super().__init__(RULES["errors"][code]["en"])
        self.code = code


@lru_cache(maxsize=64)
def _word_pattern(words: tuple[str, ...]) -> re.Pattern[str]:
    parts = [
        re.escape(word[:-1]) + f"[{WORD_CHARACTERS}]*" if word.endswith("*") else re.escape(word)
        for word in words
    ]
    return re.compile(
        f"(?<![{WORD_CHARACTERS}])(?:{'|'.join(parts)})(?![{WORD_CHARACTERS}])"
    )


def contains_word(text: str, words: list[str]) -> bool:
    """True when lower-case ``text`` contains a listed word; ``*`` marks a stem."""
    return _word_pattern(tuple(words)).search(text) is not None


class Findings:
    """Collects rule matches and turns them into a verdict."""

    def __init__(self) -> None:
        self.codes: list[str] = []

    def add(self, code: str) -> None:
        if code not in self.codes:
            self.codes.append(code)

    @property
    def score(self) -> int:
        return min(100, sum(RULES["indicators"][code]["points"] for code in self.codes))

    def _strongest_first(self) -> list[str]:
        return sorted(self.codes, key=lambda code: -RULES["indicators"][code]["points"])

    def indicators(self) -> list[dict[str, str]]:
        return [
            {"code": code, "title": RULES["indicators"][code]["title"]["en"]}
            for code in self._strongest_first()
        ]

    def explanations(self) -> list[str]:
        return [RULES["indicators"][code]["explanation"]["en"] for code in self._strongest_first()]


def risk_category(score: int, trusted: bool = False) -> str:
    """Map a score to a category.

    A low score means that no strong warning sign was found. That is not proof
    of safety, so the category is ``UNKNOWN`` unless a trusted source confirms
    the address.
    """
    if score >= 85:
        return "Critical"
    if score >= 65:
        return "High"
    if score >= 40:
        return "Medium"
    if score >= 20:
        return "Low"
    return "Safe" if trusted else "UNKNOWN"


def build_result(findings: Findings, category: str, actions: list[str], target: str) -> dict:
    unique_actions = list(dict.fromkeys(actions))
    return {
        "risk_score": findings.score,
        "risk_category": category,
        "indicators": findings.indicators(),
        "explanations": findings.explanations(),
        "recommended_actions": [RULES["actions"][code]["en"] for code in unique_actions],
        "action_codes": unique_actions,
        "target": target.replace("\0", "")[:255],  # PostgreSQL refuses this character.
    }
