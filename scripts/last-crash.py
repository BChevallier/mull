#!/usr/bin/env python3
"""The newest mull crash on this Mac: when, which copy of the app, why, and the crashed thread.

  scripts/last-crash.py          the newest one
  scripts/last-crash.py --list   every mull crash report, newest first

Reads macOS's reports in ~/Library/Logs/DiagnosticReports (Mull-*.ips). A crash in a build folder
(DerivedData) is a development build; /Applications/Mull.app is the installed one."""

from __future__ import annotations
import json
import sys
from pathlib import Path

REPORTS = Path.home() / "Library/Logs/DiagnosticReports"
FRAMES = 15


def reports() -> list[Path]:
    """Mull's crash reports, newest first."""
    return sorted(REPORTS.glob("Mull-*.ips"), key=lambda p: p.stat().st_mtime, reverse=True)


def describe(path: Path) -> str:
    """The report in a few lines: header, reason, then the crashed thread's frames."""
    body = json.loads(path.read_text().split("\n", 1)[1])
    exception = body.get("exception", {})
    lines = [
        f"{path.name}  {body.get('captureTime', '?')}",
        f"app: {body.get('procPath', '?')}",
        f"why: {exception.get('type', '?')} {exception.get('signal', '')}"
        f" ({body.get('termination', {}).get('indicator', '?')})",
    ]
    images = body.get("usedImages", [])
    crashed = next((t for t in body.get("threads", []) if t.get("triggered")), None)
    if crashed:
        lines.append(f"thread {body.get('faultingThread', '?')}, {crashed.get('queue', '')}:")
        for frame in crashed.get("frames", [])[:FRAMES]:
            image = images[frame["imageIndex"]].get("name", "?") if "imageIndex" in frame else "?"
            where = ""
            if "sourceFile" in frame:
                where = f"  {frame['sourceFile']}:{frame.get('sourceLine', '?')}"
            lines.append(f"  {frame.get('symbol', '?')}  [{image}]{where}")
    return "\n".join(lines)


def main() -> None:
    found = reports()
    if not found:
        print("No mull crash reports.")
        return
    if "--list" in sys.argv:
        for path in found:
            app = json.loads(path.read_text().split("\n", 1)[1]).get("procPath", "?")
            print(f"{path.name}  {app}")
        return
    print(describe(found[0]))


if __name__ == "__main__":
    main()
