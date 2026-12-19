#!/usr/bin/env python3
"""Checks the App Store listing in docs/app-store/<locale>/ against App Store Connect's limits:
every locale has every field, within its length (name and subtitle 30 characters, promotional
text 170, description 4000, keywords 100 bytes, comma-separated, without the app's name), and
the description opens with the price (transparency about it matters: it comes first).
"""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "docs/app-store"
LOCALES = ["en-US", "fr-FR", "de-DE"]
LIMITS = {"name": 30, "subtitle": 30, "promotional_text": 170, "description": 4000}


def main() -> int:
    # The listing lives only in the private repository; the public one has no docs/app-store/.
    if not ROOT.exists():
        if (ROOT.parent.parent / ".publicignore").exists():
            print("error: docs/app-store/ is missing (it lives in this repository)")
            return 1
        print("no docs/app-store/ (public repository): nothing to check")
        return 0
    problems = []
    for locale in LOCALES:
        folder = ROOT / locale
        texts = {}
        for field in [*LIMITS, "keywords"]:
            path = folder / f"{field}.txt"
            if not path.exists():
                problems.append(f"error: {path.relative_to(ROOT.parent.parent)} missing")
                continue
            texts[field] = path.read_text().strip()
        for field, limit in LIMITS.items():
            text = texts.get(field, "")
            if not text or len(text) > limit:
                problems.append(f"error: {locale}/{field}: {len(text)} characters, 1–{limit} allowed")
        keywords = texts.get("keywords", "")
        if len(keywords.encode()) > 100:
            problems.append(f"error: {locale}/keywords: {len(keywords.encode())} bytes, 100 allowed")
        words = [word.strip().lower() for word in keywords.split(",")]
        if any(not word for word in words) or texts.get("name", "").lower() in words:
            problems.append(f"error: {locale}/keywords: an empty keyword, or the app's name")
        if "2027" not in texts.get("description", "").split("\n", 1)[0]:
            problems.append(f"error: {locale}/description: the first line must state the price")
    notes = ROOT / "review_notes.txt"
    if not notes.exists() or len(notes.read_text()) > 4000:
        problems.append("error: docs/app-store/review_notes.txt missing or over 4000 characters")
    print("\n".join(problems))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
