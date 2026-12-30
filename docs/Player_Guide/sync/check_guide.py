#!/usr/bin/env python3
"""Render the Player Guide locally and report what looks wrong.

    python docs/Player_Guide/sync/check_guide.py                  # list problems
    python docs/Player_Guide/sync/check_guide.py --shots          # also screenshot each page
    python docs/Player_Guide/sync/check_guide.py --doc DIR        # also compare with DIR/guide.zip

Preview pages and screenshots go to RAW/preview/ (not committed). With --doc,
--shots also screenshots the Doc itself (doc-NN.png) for side-by-side reading.
Needs markdown-it-py; --doc needs beautifulsoup4; --shots needs playwright.
Exit codes: 0 clean, 1 problems found.
"""

import argparse
import html
import re
import sys
import unicodedata
import zipfile
from pathlib import Path
from urllib.parse import unquote

from markdown_it import MarkdownIt

from clean_markdown import code_paragraphs

GUIDE_DIR = Path(__file__).resolve().parent.parent
STYLE = (
    "body{font:16px/1.5 'Segoe UI',sans-serif;max-width:900px;margin:24px auto;padding:0 16px}"
    "h1,h2{border-bottom:1px solid #ddd;padding-bottom:.3em}img{max-width:100%}"
    "table{border-collapse:collapse}td,th{border:1px solid #ccc;padding:6px 12px}"
    "pre{background:#f6f8fa;padding:12px;overflow:auto}code{background:#f6f8fa}"
)


def render(markdown):
    return MarkdownIt("commonmark", {"html": True}).enable(["table", "strikethrough"]).render(markdown)


def plain(fragment):
    return html.unescape(re.sub(r"<[^>]+>", "", fragment))


def slug(heading_text):
    """The anchor GitHub gives a heading."""
    return re.sub(r"[^\w\- ]", "", heading_text.strip().lower()).replace(" ", "-")


def anchors(body):
    seen, found = {}, set(re.findall(r'<a (?:id|name)="([^"]+)"', body))
    for text in re.findall(r"<h[1-6][^>]*>(.*?)</h[1-6]>", body, re.S):
        base = slug(plain(text))
        number = seen.get(base, 0)
        seen[base] = number + 1
        found.add(f"{base}-{number}" if number else base)
    return found


def problems(pages, folder):
    """pages is {file name: markdown}. Returns a list of readable problem lines."""
    rendered = {name: render(text) for name, text in pages.items()}
    known = {name: anchors(body) for name, body in rendered.items()}
    found = []
    for name, body in rendered.items():
        for text in re.findall(r"<h[1-6][^>]*>(.*?)</h[1-6]>", body, re.S):
            if not plain(text).strip(" -*"):
                found.append(f"{name}: empty or dashes-only heading")
        visible = plain(re.sub(r"<(pre|code)>.*?</\1>", "", body, flags=re.S))
        for match in re.finditer(r"\{#[^}]*\}|\*\*|\]\(", visible):
            found.append(f"{name}: raw markdown visible: {visible[match.start() - 30:match.end() + 10]!r}")
        prose = re.sub(r"<pre>.*?</pre>", "", body, flags=re.S)
        for match in re.finditer(r"(?:<br />|<li>)\s*(\d+\. [^\n<]{0,40})", prose):
            found.append(f"{name}: list number shown as text: {match[1]!r}")
        for code in re.findall(r"<pre>(.*?)</pre>", body, re.S):
            if "`" in plain(code):
                found.append(f"{name}: stray backtick in code block")
            for line in plain(code).splitlines():
                if re.search(r"\\[\\`*_{}\[\]()#+\-.!~|$:]", line):
                    found.append(f"{name}: stray backslash in code: {line.strip()!r}")
        for char in sorted(set(plain(body))):
            if unicodedata.category(char) in ("Co", "Cc", "Cn") and char not in "\n\t" or char == "\ufffd":
                found.append(f"{name}: unprintable character U+{ord(char):04X}")
        for target in re.findall(r'<a href="([^"]+)"', body):
            if "drive.google.com" in target:
                found.append(f"{name}: Google Drive link, host the file in images/: {target}")
            if re.match(r"[a-z]+:", target):
                continue
            path, _, anchor = unquote(target).partition("#")
            page = path or name
            if path and not (folder / path).exists():
                found.append(f"{name}: link to missing file {target}")
            elif anchor and page in known and anchor not in known[page]:
                found.append(f"{name}: link to missing anchor {target}")
        for source in re.findall(r'<img [^>]*src="([^"]+)"', body):
            if not (folder / source).exists():
                found.append(f"{name}: missing image {source}")
    return found


def squash(text):
    return "".join(c for c in unicodedata.normalize("NFKC", text).lower() if c.isalnum())


def unmarked_code(page_html, pages):
    """Text the Doc sets in a code font that the guide shows as ordinary text."""
    bodies = "".join(render(text) for text in pages.values())
    code = squash("".join(plain(c) for c in re.findall(r"<code[^>]*>(.*?)</code>", bodies, re.S)))
    runs = [run for _, runs in code_paragraphs(page_html) for run in runs if len(squash(run)) >= 3]
    return [f"code font lost: {run[:80]!r}" for run in runs if squash(run) not in code]


def read_doc(doc_zip):
    with zipfile.ZipFile(doc_zip) as archive:
        name = next(n for n in archive.namelist() if n.endswith(".html"))
        return name, archive.read(name).decode("utf-8")


def missing_from(doc_zip, pages):
    """Paragraphs of the Google Doc whose text is not in the rendered guide."""
    from bs4 import BeautifulSoup

    soup = BeautifulSoup(read_doc(doc_zip)[1], "html.parser")
    guide = squash("".join(plain(render(text)) for text in pages.values()))
    paragraphs = (p.get_text() for p in soup.body.find_all(["p", "li", "h1", "h2", "h3", "h4", "h5", "h6"]))
    return [f"Doc text not in guide: {p.strip()[:90]!r}" for p in paragraphs if squash(p) and squash(p) not in guide]


def screenshots(files, preview):
    """files is {screenshot name: html file}."""
    from playwright.sync_api import sync_playwright

    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(channel="msedge" if sys.platform == "win32" else None)
        tab = browser.new_page(viewport={"width": 950, "height": 1400})
        for stem, file in files.items():
            tab.goto(file.as_uri())
            height = tab.evaluate("document.body.scrollHeight")
            for number, top in enumerate(range(0, height, 1400), 1):
                tab.evaluate(f"window.scrollTo(0, {top})")
                tab.screenshot(path=preview / f"{stem}-{number:02}.png")
        browser.close()


def main():
    parser = argparse.ArgumentParser(description="Check how the Player Guide renders.")
    parser.add_argument("--dir", type=Path, default=GUIDE_DIR, help="guide folder")
    parser.add_argument("--doc", type=Path, help="folder holding guide.zip, to compare text with the Doc")
    parser.add_argument("--shots", action="store_true", help="screenshot every page")
    args = parser.parse_args()

    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    pages = {p.name: p.read_text(encoding="utf-8") for p in sorted(args.dir.glob("[0i]*.md"))}
    preview = args.dir.resolve() / "RAW" / "preview"
    preview.mkdir(parents=True, exist_ok=True)
    base = f'<base href="{args.dir.resolve().as_uri()}/">'
    for name, text in pages.items():
        page = f'<!DOCTYPE html><meta charset="utf-8">{base}<style>{STYLE}</style>{render(text)}'
        (preview / name).with_suffix(".html").write_text(page, encoding="utf-8")

    found = problems(pages, args.dir)
    if args.doc:
        found += missing_from(args.doc / "guide.zip", pages)
        found += unmarked_code(read_doc(args.doc / "guide.zip")[1], pages)
    if args.shots:
        files = {Path(name).stem: (preview / name).with_suffix(".html") for name in pages}
        if args.doc:
            with zipfile.ZipFile(args.doc / "guide.zip") as archive:
                archive.extractall(preview / "doc")
            files["doc"] = preview / "doc" / read_doc(args.doc / "guide.zip")[0]
        screenshots(files, preview)
    print("\n".join(found) if found else "No problems found.")
    print(f"{len(found)} problem(s). Preview: {(preview / 'index.html').as_uri()}")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
