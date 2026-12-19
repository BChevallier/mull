#!/usr/bin/env python3
"""A change to what's stored (an attribute of a SwiftData @Model class) needs a journal saved
by the version before, as an upgrade test fixture: this fails when the branch
changes stored attributes (name or type) but adds no Tests/JournalCoreTests/Fixtures/*.store.

  scripts/check-store-fixture.py [--base <ref>] [--head <ref>]

Defaults: base = where the branch left origin/main (else main), head = the working tree. In
the pre-push hook (MULL_PRE_PUSH=1) only committed fixtures count. To skip it for a change
that really needs no fixture, set MULL_NO_FIXTURE="<why>"."""

from __future__ import annotations
import argparse
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCES = "Sources/JournalCore"
FIXTURES = "Tests/JournalCoreTests/Fixtures"
ATTRIBUTE = re.compile(r"^  (?:@\w+(?:\([^)]*\))?\s+)*var\s+(\w+)\s*:\s*([^={]+?)\s*(?:=.*)?$")


def git(*args: str) -> str:
    """Output of a git command; exits with git's error when it fails."""
    result = subprocess.run(["git", "-C", ROOT, *args], capture_output=True, text=True)
    if result.returncode != 0:
        sys.exit(f"error: git {' '.join(args)}: {result.stderr.strip()}")
    return result.stdout


def resolves(ref: str) -> bool:
    return subprocess.run(["git", "-C", ROOT, "rev-parse", "--verify", "--quiet", ref],
                          capture_output=True).returncode == 0


def stored_attributes(source: str) -> set[str]:
    """`Class.name: Type` for each stored attribute (no "{": not computed) of each @Model class."""
    found: set[str] = set()
    for match in re.finditer(r"@Model\s+(?:final\s+)?class\s+(\w+)[^{]*\{(.*?)\n\}", source, re.S):
        for line in match.group(2).splitlines():
            line = line.split("//")[0].rstrip()
            attribute = ATTRIBUTE.match(line)
            if attribute and "{" not in line:
                found.add(f"{match.group(1)}.{attribute.group(1)}: {attribute.group(2)}")
    return found


def sources_at(ref: str | None) -> list[str]:
    if ref is None:
        return [open(os.path.join(folder, name)).read()
                for folder, _, names in os.walk(f"{ROOT}/{SOURCES}")
                for name in names if name.endswith(".swift")]
    names = git("ls-tree", "-r", "--name-only", ref, "--", SOURCES).split("\n")
    return [git("show", f"{ref}:{name}") for name in names if name.endswith(".swift")]


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--base")
    parser.add_argument("--head")
    args = parser.parse_args()
    base = args.base
    if base is None:
        upstream = next((ref for ref in ("origin/main", "main") if resolves(ref)), None)
        if upstream is None:
            print("warning: no origin/main or main to compare with; store fixture check skipped")
            return
        base = git("merge-base", upstream, args.head or "HEAD").strip()
    for ref in (base, args.head):
        if ref is not None and not resolves(ref):
            sys.exit(f"error: unknown ref {ref}")
    before = set().union(*map(stored_attributes, sources_at(base)))
    after = set().union(*map(stored_attributes, sources_at(args.head)))
    if before == after:
        return
    fixtures = git("diff", "--name-only", "--no-renames", "--diff-filter=A", base, *([args.head] if args.head else []),
                   "--", f"{FIXTURES}/*.store").split()
    if args.head is None and not os.environ.get("MULL_PRE_PUSH"):
        fixtures += git("ls-files", "--others", "--exclude-standard", "--", f"{FIXTURES}/*.store").split()
    if fixtures:
        return
    if os.environ.get("MULL_NO_FIXTURE"):
        print(f"Stored attributes changed; no fixture ({os.environ['MULL_NO_FIXTURE']}).")
        return
    for line in sorted(before - after):
        print(f"  removed: {line}")
    for line in sorted(after - before):
        print(f"  added:   {line}")
    print("error: stored attributes changed but no upgrade fixture was added (committed, when "
          "pushing). Save a journal with the version before the change (see StoreUpgradeTests) "
          f"into {FIXTURES}/ and test that it opens. If none is needed: "
          "MULL_NO_FIXTURE=\"<why>\" scripts/check.sh")
    sys.exit(1)


main()
