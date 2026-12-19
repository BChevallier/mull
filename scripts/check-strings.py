#!/usr/bin/env python3
"""Compare the strings the app's code uses (from the compiler's .stringsdata files of the last
macOS build) with Sources/App/Localizable.xcstrings. Exit 1 if any are missing or unused.

  scripts/check-strings.py [--fix] [<Objects-normal folder>]

--fix adds the missing keys and removes unused ones that have no translations yet (keys with
translations are only reported).

Every language the app declares (CFBundleLocalizations in Sources/App/Info.plist) must translate
every key, here, in AppShortcuts.xcstrings (Siri phrases) and in the Safari extension's
_locales; missing translations are reported and fail the check (--fix can't write them). Run it after a macOS build, e.g. when check.sh failed on
"strings". Without a folder, it asks xcodebuild where the last build is."""

from __future__ import annotations
import argparse
import glob
import json
import os
import plistlib
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = f"{ROOT}/Sources/App/Localizable.xcstrings"
SHORTCUTS = f"{ROOT}/Sources/App/AppShortcuts.xcstrings"
INFO_PLIST = f"{ROOT}/Sources/App/Info.plist"
SAFARI_LOCALES = f"{ROOT}/Sources/SafariExtension/Resources/_locales"


def languages() -> list[str]:
    """The languages the app declares, besides English (the source)."""
    with open(INFO_PLIST, "rb") as file:
        declared = plistlib.load(file).get("CFBundleLocalizations", [])
    return [lang for lang in declared if lang != "en"]


def is_done(unit: dict) -> bool:
    string = unit.get("stringUnit", {})
    return string.get("state") == "translated" and bool(string.get("value"))


def is_translated(entry: dict, lang: str) -> bool:
    unit = entry.get("localizations", {}).get(lang, {})
    if "variations" in unit:
        forms = [form for kind in unit["variations"].values() for form in kind.values()]
        return bool(forms) and all(is_done(form) for form in forms)
    return is_done(unit)


def core_localization_leaks() -> list[str]:
    """JournalCore writes the exports (vault, Markdown): they stay English whatever the
    app's language, so Obsidian headings and links never change. Nothing in it is localized."""
    problems = []
    for path in sorted(glob.glob(f"{ROOT}/Sources/JournalCore/**/*.swift", recursive=True)):
        with open(path) as file:
            for number, line in enumerate(file, 1):
                if "String(localized" in line or "LocalizedStringResource" in line:
                    name = os.path.relpath(path, ROOT)
                    problems.append(f"  exports must stay English, but {name}:{number} is localized")
    return problems


def untranslated() -> list[str]:
    """One line per key a declared language doesn't translate."""
    problems = []
    for lang in languages():
        for path in (CATALOG, SHORTCUTS):
            if not os.path.exists(path):
                continue
            with open(path) as file:
                strings = json.load(file)["strings"]
            for key, entry in strings.items():
                if entry.get("shouldTranslate") is False:
                    continue
                if not is_translated(entry, lang):
                    problems.append(f"  no {lang} translation in {os.path.basename(path)}: {key!r}")
        with open(f"{SAFARI_LOCALES}/en/messages.json") as file:
            english = set(json.load(file))
        path = f"{SAFARI_LOCALES}/{lang}/messages.json"
        translated = set()
        if os.path.exists(path):
            with open(path) as file:
                translated = set(json.load(file))
        problems += [f"  no {lang} translation in the Safari extension: {key!r}"
                     for key in sorted(english - translated)]
    return problems


def build_folder() -> str:
    settings = subprocess.run(
        ["xcodebuild", "-project", f"{ROOT}/Mull.xcodeproj", "-scheme", "Mull",
         "-destination", "platform=macOS,arch=arm64", "-showBuildSettings"],
        capture_output=True, text=True, check=True).stdout
    objroot = next(line.split(" = ", 1)[1] for line in settings.splitlines()
                   if line.strip().startswith("OBJROOT = "))
    return f"{objroot}/mull.build/Debug/mull.build/Objects-normal"


def used_keys(build: str) -> set[str]:
    files = glob.glob(f"{build}/**/*.stringsdata", recursive=True)
    if not files:
        # Without a build every key would look unused (and --fix would empty the catalog).
        sys.exit(f"error: no .stringsdata in {build}: build the macOS app first")
    used: set[str] = set()
    for path in files:
        with open(path) as file:
            data = json.load(file)
        if not os.path.exists(data.get("source", "")):
            continue  # left over from a deleted source file
        used |= {entry["key"] for entry in data.get("tables", {}).get("Localizable", [])}
    # Keys without a letter ("%@", " ") are formatting, not text to translate.
    return {key for key in used if any(c.isalpha() for c in key.replace("%lld", "").replace("%@", ""))}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--fix", action="store_true")
    parser.add_argument("build", nargs="?")
    args = parser.parse_args()
    used = used_keys(args.build or build_folder())
    with open(CATALOG) as file:
        raw = file.read()
    data = json.loads(raw)
    strings: dict = data["strings"]
    missing, unused = sorted(used - set(strings)), sorted(set(strings) - used)
    translated = [key for key in unused if strings[key]]
    if args.fix:
        was_sorted = list(strings) == sorted(strings)
        for key in unused:
            if key not in translated:
                strings.pop(key)
        for key in missing:
            strings[key] = {}
        if was_sorted:
            data["strings"] = dict(sorted(strings.items()))
        with open(CATALOG, "w") as file:
            file.write(json.dumps(data, indent=2, ensure_ascii=False, separators=(",", ": ")))
            file.write("\n" if raw.endswith("\n") else "")
        print(f"Catalog fixed: {len(missing)} added, {len(unused) - len(translated)} removed.")
        for key in translated:
            print(f"  unused but translated (left in, remove by hand): {key!r}")
        sys.exit(1 if translated else 0)
    for key in missing:
        print(f"  missing from the catalog: {key!r}")
    for key in unused:
        print(f"  in the catalog but unused: {key!r}")
    if missing or unused:
        print(f"{len(missing)} missing, {len(unused)} unused. Fix: scripts/check-strings.py --fix")
        sys.exit(1)
    problems = untranslated() + core_localization_leaks()
    for line in problems:
        print(line)
    if problems:
        print(f"{len(problems)} problems: add the translations (scripts/apply-translations.py).")
        sys.exit(1)


main()
