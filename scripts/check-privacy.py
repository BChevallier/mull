#!/usr/bin/env python3
"""Fails when a privacy manifest or the Mac App Store category goes missing.

App Store Connect refuses an upload whose code uses a "required reason" API (Apple's list in
"Describing use of required reason API") without declaring it in a privacy manifest, and Apple
wants that manifest in the bundle of the very executable that calls the API: the app's for
Sources/App, JournalCore.framework's for Sources/JournalCore. This scans each target's Swift
for those APIs and checks its PrivacyInfo.xcprivacy declares them, with no tracking and no
collected data ("Data Not Collected").

With --built <Mull.app>, it also checks the manifests ended up inside the built bundles.
"""

from __future__ import annotations

import argparse
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = "PrivacyInfo.xcprivacy"
CATEGORY = "public.app-category.entertainment"

# Each target's sources, and where its manifest sits in the built Mull.app (macOS layout).
TARGETS = {
    "Sources/App": "Contents/Resources",
    "Sources/JournalCore": "Contents/Frameworks/JournalCore.framework/Resources",
    "Sources/SafariExtension": "Contents/PlugIns/SafariExtension.appex/Contents/Resources",
}

# Required reason API categories: the calls that use them, and the reason mull declares.
CATEGORIES = {
    "NSPrivacyAccessedAPICategoryUserDefaults": (
        r"\bUserDefaults\b|@AppStorage\b",
        # Only mull's own defaults (zoom, grid, price screen seen, last vault, language).
        "CA92.1",
    ),
    "NSPrivacyAccessedAPICategoryFileTimestamp": (
        r"\b(creationDate|modificationDate|fileModificationDate|contentModificationDateKey"
        r"|creationDateKey|getattrlist\w*|fgetattrlist|stat|fstat|fstatat|lstat)\b",
        # Cached covers' age, in the app's own container.
        "C617.1",
    ),
    "NSPrivacyAccessedAPICategorySystemBootTime": (
        r"\b(systemUptime|mach_absolute_time)\b",
        None,
    ),
    "NSPrivacyAccessedAPICategoryDiskSpace": (
        r"\b(volumeAvailableCapacity\w*|volumeTotalCapacityKey|systemFreeSize|systemSize"
        r"|statfs|statvfs|fstatfs|fstatvfs)\b",
        None,
    ),
    "NSPrivacyAccessedAPICategoryActiveKeyboards": (r"\bactiveInputModes\b", None),
}


def used_categories(folder: Path) -> dict[str, list[str]]:
    """Category -> 'file:line' of each use in the folder's Swift."""
    found: dict[str, list[str]] = {}
    for file in sorted(folder.rglob("*.swift")):
        for number, line in enumerate(file.read_text().splitlines(), 1):
            code = line.split("//", 1)[0]
            for category, (pattern, _) in CATEGORIES.items():
                if re.search(pattern, code):
                    found.setdefault(category, []).append(f"{file.relative_to(ROOT)}:{number}")
    return found


def check_manifest(folder: str) -> list[str]:
    used = used_categories(ROOT / folder)
    path = ROOT / folder / MANIFEST
    if not path.exists():
        if used:
            return [f"error: {folder}/{MANIFEST} missing; required reason APIs used: {used}"]
        return []
    with open(path, "rb") as file:
        manifest = plistlib.load(file)
    problems = []
    if manifest.get("NSPrivacyTracking") is not False:
        problems.append(f"error: {folder}/{MANIFEST}: NSPrivacyTracking should be false")
    for key in ("NSPrivacyTrackingDomains", "NSPrivacyCollectedDataTypes"):
        if manifest.get(key) != []:
            problems.append(f"error: {folder}/{MANIFEST}: {key} should be an empty array")
    declared = {
        entry.get("NSPrivacyAccessedAPIType"): entry.get("NSPrivacyAccessedAPITypeReasons")
        for entry in manifest.get("NSPrivacyAccessedAPITypes", [])
    }
    for category, places in used.items():
        reason = CATEGORIES[category][1]
        if reason is None:
            problems.append(f"error: {category} used ({places[0]}): choose its reason in this script")
        elif declared.get(category) != [reason]:
            problems.append(
                f"error: {folder}/{MANIFEST}: {category} used ({places[0]}) needs reasons [{reason!r}]"
                f", has {declared.get(category)!r}"
            )
    for category in declared.keys() - used.keys():
        problems.append(f"error: {folder}/{MANIFEST}: declares {category}, no longer used")
    return problems


def check_category() -> list[str]:
    # The Mac app's Info.plist carries the primary App Store category (one value; the secondary
    # one, Productivity, is chosen in App Store Connect).
    project = (ROOT / "project.yml").read_text()
    wanted = f'"INFOPLIST_KEY_LSApplicationCategoryType[sdk=macosx*]": {CATEGORY}'
    return [] if wanted in project else [f"error: project.yml: Mull needs {wanted}"]


def check_built(app: Path) -> list[str]:
    problems = []
    for folder, inside in TARGETS.items():
        if (ROOT / folder / MANIFEST).exists() and not (app / inside / MANIFEST).exists():
            problems.append(f"error: {app.name}/{inside}/{MANIFEST} missing from the build")
    with open(app / "Contents/Info.plist", "rb") as file:
        category = plistlib.load(file).get("LSApplicationCategoryType")
    if category != CATEGORY:
        problems.append(f"error: built Info.plist LSApplicationCategoryType is {category!r}")
    return problems


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--built", type=Path, help="a built macOS Mull.app to inspect")
    args = parser.parse_args()
    problems = check_category()
    for folder in TARGETS:
        problems += check_manifest(folder)
    if args.built:
        problems += check_built(args.built)
    print("\n".join(problems))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
