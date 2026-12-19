#!/usr/bin/env python3
"""Writes scripts/translations/<lang>.json into the app's string catalogs.

  scripts/apply-translations.py fr

The JSON maps each English key to its translation, or to {"one": …, "other": …} for counts.
Keys of the form "… ${applicationName} …" go to AppShortcuts.xcstrings (Siri phrases), the rest
to Localizable.xcstrings. Fails if a catalog key has no translation in the JSON. No-break spaces
go in where a line must not break (5 €, 3 h, « », z. B., "Sichern …"; see typeset).

The JSON is the source of truth: edit translations there, not in Xcode's catalog editor (the
next run overwrites the catalogs). The Safari extension's _locales are edited by hand."""

from __future__ import annotations
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOGS = {
    "Localizable": f"{ROOT}/Sources/App/Localizable.xcstrings",
    "AppShortcuts": f"{ROOT}/Sources/App/AppShortcuts.xcstrings",
}
NBSP = " "


def typeset(lang: str, text: str) -> str:
    """No-break spaces where a line must not break, and typographic apostrophes."""
    text = text.replace(" €", f"{NBSP}€").replace(" %%", f"{NBSP}%%")
    text = re.sub(r"(%lld|\d) (h|min)\b", rf"\1{NBSP}\2", text)
    if lang == "fr":
        for mark in "?!:;»":
            text = text.replace(f" {mark}", f"{NBSP}{mark}")
        return text.replace("« ", f"«{NBSP}").replace("'", "’")
    if lang == "de":
        # z. B., Kap. 3, Ø 5 h, and Apple's "Umbenennen …": a space before an ellipsis.
        text = text.replace("z. B.", f"z.{NBSP}B.").replace("u. a.", f"u.{NBSP}a.")
        text = text.replace("Kap. ", f"Kap.{NBSP}").replace("Ø ", f"Ø{NBSP}")
        text = re.sub(r"(?<=[^\s(])…", f"{NBSP}…", text)
    return text


def unit(value: str) -> dict:
    return {"stringUnit": {"state": "translated", "value": value}}


def localization(lang: str, value) -> dict:
    if isinstance(value, dict):
        return {"variations": {"plural": {form: unit(typeset(lang, text))
                                          for form, text in value.items()}}}
    return unit(typeset(lang, value))


def main() -> None:
    lang = sys.argv[1]
    with open(f"{ROOT}/scripts/translations/{lang}.json") as file:
        table: dict = json.load(file)
    shortcuts = {key for key in table if "${applicationName}" in key}
    missing = []
    for name, path in CATALOGS.items():
        if os.path.exists(path):
            with open(path) as file:
                data = json.load(file)
        else:
            data = {"sourceLanguage": "en", "strings": {}, "version": "1.0"}
        strings = data["strings"]
        if name == "AppShortcuts":
            for key in shortcuts:
                strings.setdefault(key, {})
        for key, entry in strings.items():
            if key not in table:
                missing.append(key)
                continue
            entry.setdefault("localizations", {})[lang] = localization(lang, table[key])
        with open(path, "w") as file:
            file.write(json.dumps(data, indent=2, ensure_ascii=False, separators=(",", ": ")))
            file.write("\n")
    if missing:
        sys.exit("no translation for:\n" + "\n".join(f"  {key!r}" for key in missing))
    print(f"{lang}: {len(table)} translations written.")


main()
