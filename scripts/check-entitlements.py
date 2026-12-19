#!/usr/bin/env python3
"""Fails when the Mac entitlements lose what the Mac App Store and mull's features need.

check.sh builds unsigned, so entitlements are never applied there and a removed key would only
show up in review or in a broken feature. This reads the files themselves.
"""

from __future__ import annotations

import plistlib
import sys
from pathlib import Path

GROUP = "$(MULL_APP_GROUP)"
CONTAINER = "$(MULL_ICLOUD_CONTAINER)"
REQUIRED = {
    "Sources/App/mull-macOS.entitlements": {
        # The Mac App Store rejects an app without the sandbox.
        "com.apple.security.app-sandbox": True,
        # Every lookup and cover.
        "com.apple.security.network.client": True,
        # Export (Obsidian, Markdown, Backup) writes into the folder the user picks; Restore
        # and "Choose image" read the file they pick.
        "com.apple.security.files.user-selected.read-write": True,
        # The Shortcuts "Export vault" action reopens the last vault through a bookmark.
        "com.apple.security.files.bookmarks.app-scope": True,
        "com.apple.security.application-groups": [GROUP],
    },
    # iCloud on (MULL_ICLOUD = YES): the same, plus the journal's CloudKit container and push,
    # which tells the app that another device changed something.
    "Sources/App/mull-macOS-iCloud.entitlements": {
        "com.apple.security.app-sandbox": True,
        "com.apple.security.network.client": True,
        "com.apple.security.files.user-selected.read-write": True,
        "com.apple.security.files.bookmarks.app-scope": True,
        "com.apple.security.application-groups": [GROUP],
        "com.apple.developer.icloud-container-identifiers": [CONTAINER],
        "com.apple.developer.icloud-services": ["CloudKit"],
        "com.apple.developer.aps-environment": "development",
    },
    "Sources/App/mull-iOS-iCloud.entitlements": {
        "com.apple.developer.icloud-container-identifiers": [CONTAINER],
        "com.apple.developer.icloud-services": ["CloudKit"],
        "aps-environment": "development",
    },
    "Sources/SafariExtension/SafariExtension.entitlements": {
        "com.apple.security.app-sandbox": True,
        "com.apple.security.network.client": True,
        "com.apple.security.application-groups": [GROUP],
    },
}


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    problems = []
    for name, keys in REQUIRED.items():
        with open(root / name, "rb") as file:
            found = plistlib.load(file)
        for key, value in keys.items():
            if found.get(key) != value:
                problems.append(f"error: {name}: {key} should be {value!r}, is {found.get(key)!r}")
    print("\n".join(problems))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
