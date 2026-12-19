#!/usr/bin/env python3
"""Fails when mull's version numbers disagree.

The version users see is MARKETING_VERSION in project.yml, set once for the app and once for the
Safari extension: App Store Connect warns or refuses when an extension's version differs from its
app's. The extension's manifest.json carries its own copy, which Safari shows in its settings.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "project.yml"
MANIFEST = ROOT / "Sources/SafariExtension/Resources/manifest.json"


def main() -> int:
    versions = re.findall(r'^\s*MARKETING_VERSION:\s*"([^"]*)"', PROJECT.read_text(), re.M)
    manifest = json.loads(MANIFEST.read_text()).get("version")
    errors = []
    if len(versions) != 2:
        errors.append(f"project.yml: expected 2 MARKETING_VERSION lines (app, extension), found {len(versions)}")
    if len(set(versions)) > 1:
        errors.append(f"project.yml: MARKETING_VERSION differs between targets: {versions}")
    if versions and manifest != versions[0]:
        errors.append(f"manifest.json version {manifest!r} != project.yml MARKETING_VERSION {versions[0]!r}")
    for version in set(versions):
        if not re.fullmatch(r"\d+\.\d+\.\d+", version):
            errors.append(f"project.yml: MARKETING_VERSION {version!r} is not X.Y.Z")
    for error in errors:
        print(f"error: {error}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
