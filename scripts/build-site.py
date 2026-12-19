#!/usr/bin/env python3
"""Builds mull's public pages in site/ from their Markdown sources:

  docs/privacy.md -> site/privacy/index.html   (linked from Settings and App Store Connect)
  docs/imprint.md -> site/imprint/index.html   (the German Impressum)

  scripts/build-site.py            write the pages
  scripts/build-site.py --check    fail if a page doesn't match its source (check.sh)
  scripts/build-site.py --release  also fail while the imprint still has [PLACEHOLDERS]

GitHub Pages serves site/ once the repository is public (see the release checklist). Edit the Markdown,
never the HTML. Only the Markdown these pages use is understood: headings, paragraphs (a line
break stays one), tables, [links](…) and `code`."""

from __future__ import annotations
import argparse
import html
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PAGES = {
    "docs/privacy.md": ("site/privacy/index.html", "Privacy policy"),
    "docs/imprint.md": ("site/imprint/index.html", "Imprint"),
}
PLACEHOLDER = re.compile(r"\[[A-Z][A-Z ]+\]")


def inline(text: str) -> str:
    out = html.escape(text, quote=False)
    out = re.sub(r"`([^`]+)`", r"<code>\1</code>", out)
    return re.sub(
        r"\[([^\]]+)\]\(([^)]+)\)",
        lambda m: f'<a href="{html.escape(m.group(2))}">{m.group(1)}</a>',
        out,
    )


def body(markdown: str) -> tuple[str, str]:
    """The page's title (its first heading) and its HTML."""
    title, parts = "", []
    for block in re.split(r"\n\s*\n", markdown.strip()):
        lines = block.splitlines()
        if lines[0].startswith("# "):
            title = lines[0][2:].strip()
            parts.append(f"<h1>{inline(title)}</h1>")
        elif lines[0].startswith("## "):
            parts.append(f"<h2>{inline(lines[0][3:].strip())}</h2>")
        elif lines[0].startswith("|"):
            rows = [
                [cell.strip() for cell in line.strip().strip("|").split("|")]
                for line in lines
                if not re.fullmatch(r"\|?[-| :]+\|?", line.strip())
            ]
            head = "".join(f"<th>{inline(c)}</th>" for c in rows[0])
            rest = "".join(
                "<tr>" + "".join(f"<td>{inline(c)}</td>" for c in row) + "</tr>" for row in rows[1:]
            )
            parts.append(
                f'<div class="table"><table><thead><tr>{head}</tr></thead>'
                f"<tbody>{rest}</tbody></table></div>"
            )
        else:
            parts.append("<p>" + "<br>\n".join(inline(line) for line in lines) + "</p>")
    return title, "\n".join(parts)


def page(markdown: str, name: str) -> str:
    title, content = body(markdown)
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>mull · {html.escape(name)}</title>
<link rel="icon" href="../icon.svg">
<link rel="stylesheet" href="../style.css">
</head>
<body>
<header><a href="../"><img src="../icon.svg" alt="" width="28" height="28"> mull</a></header>
<main>
{content}
</main>
<footer><a href="../privacy/">Privacy policy</a> · <a href="../imprint/">Imprint</a></footer>
</body>
</html>
"""


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--release", action="store_true")
    args = parser.parse_args()
    problems = []
    for source, (target, name) in PAGES.items():
        markdown = (ROOT / source).read_text()
        built = page(markdown, name)
        path = ROOT / target
        if args.check or args.release:
            if not path.exists() or path.read_text() != built:
                problems.append(f"error: {target} is out of date: run scripts/build-site.py")
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(built)
        if args.release:
            for found in sorted(set(PLACEHOLDER.findall(markdown))):
                problems.append(f"error: {source} still has {found}: fill it in before release")
    print("\n".join(problems))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
