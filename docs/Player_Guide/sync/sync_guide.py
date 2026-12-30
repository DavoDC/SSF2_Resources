#!/usr/bin/env python3
"""Sync this folder with the SSF2 Player Guide Google Doc.

    python docs/Player_Guide/sync/sync_guide.py           # download and update
    python docs/Player_Guide/sync/sync_guide.py --check   # report drift, write nothing

Text and image order come from the Doc's Markdown export. Full-size images and
display widths come from its Web Page export. The Web Page export numbers its
image files arbitrarily, so images are matched by their position in the document,
never by file name.

Exit codes: 0 in sync or updated, 1 drift found by --check, 2 bad export.
"""

import argparse
import base64
import hashlib
import html
import io
import json
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from clean_markdown import clean, code_paragraphs, mark_code  # noqa: E402

DOC_URL = "https://docs.google.com/document/d/1l5VrAaWmLozu9qnwdjz6MGA9GyurlkgNF8t72eZ4-54"
GUIDE_DIR = Path(__file__).resolve().parent.parent
SECTIONS = [
    "01-setup.md",
    "02-configuration.md",
    "03-online-play.md",
    "04-replays.md",
    "05-resources.md",
    "06-terminology.md",
    "07-remarks.md",
]

HEADING_RE = re.compile(r"^# \*\*(\d+)\\\.", re.MULTILINE)
DEFINITION_RE = re.compile(r"^\[(image\d+)\]:\s*<data:image/\w+;base64,([^>]+)>", re.MULTILINE)
REF_RE = re.compile(r"!\[[^\]]*\]\[(image\d+)\]")
IMG_TAG_RE = re.compile(r"<img\b[^>]*>")
# Lines that must read differently in this copy than in the Doc (see SYNC_PROCESS.md).
DIFFERENCES = [
    # The Doc sends readers to the website; the website sends them back to the Doc.
    (
        re.compile(r"^\*This guide is also available .*\*[ \t]*$", re.MULTILINE),
        f"*This guide is also available as a [Google Doc]({DOC_URL}).*",
    ),
]
SYNCED_RE =re.compile(r"^Synced from the \[Google Doc\]\([^)]*\) on (\d+ \w+ \d{4})\.", re.MULTILINE)


class ExportError(Exception):
    pass


def download(folder):
    for fmt, name in (("md", "guide.md"), ("zip", "guide.zip")):
        print(f"Downloading the {fmt} export...")
        with urllib.request.urlopen(f"{DOC_URL}/export?format={fmt}", timeout=120) as response:
            if "text/html" in response.headers.get_content_type():
                raise ExportError("Google returned a web page instead of an export. Is the Doc still public?")
            (folder / name).write_bytes(response.read())


def aspect(data):
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    width, height = struct.unpack(">II", data[16:24])
    return width / height


def load_export(folder):
    """Return (markdown body, images in document order as (png bytes, width))."""
    markdown = (folder / "guide.md").read_text(encoding="utf-8")
    definitions = {m[1]: base64.b64decode(m[2]) for m in DEFINITION_RE.finditer(markdown)}
    body = DEFINITION_RE.split(markdown, maxsplit=1)[0]
    refs = REF_RE.findall(body)

    with zipfile.ZipFile(io.BytesIO((folder / "guide.zip").read_bytes())) as archive:
        page = next(n for n in archive.namelist() if n.endswith(".html"))
        page_html = archive.read(page).decode("utf-8")
        tags = IMG_TAG_RE.findall(page_html)
        if len(tags) != len(refs):
            raise ExportError(f"Markdown export has {len(refs)} images, Web Page export has {len(tags)}.")

        images = []
        for number, (ref, tag) in enumerate(zip(refs, tags), 1):
            source = re.search(r'\bsrc="(images/[^"]+)"', tag)
            if not source or ref not in definitions:
                raise ExportError(f"Cannot read image {number} from the export.")
            data = archive.read(source[1])
            expected, actual = aspect(definitions[ref]), aspect(data)
            if expected is None or actual is None or abs(expected - actual) / expected > 0.05:
                raise ExportError(f"The two exports disagree about image {number} (shape differs or not a PNG).")
            width = re.search(r"(?<![-\w])width:\s*([\d.]+)px", tag)
            images.append((data, round(float(width[1])) if width else None))
    return mark_code(body, code_paragraphs(page_html)), images, bookmarks_in(page_html)


def bookmarks_in(page_html):
    """Map each Doc bookmark to the text of the heading it sits under."""
    found, heading = {}, None
    for match in re.finditer(r'<h[1-6][^>]*>(.*?)</h[1-6]>|id="(id\.[^"]+)"', page_html, re.S):
        if match[2] and heading:
            found[match[2]] = heading
        elif match[1] is not None:
            text = html.unescape(re.sub(r"<[^>]+>", "", match[1])).strip()
            heading = text or heading
            found.update({name: heading for name in re.findall(r'id="(id\.[^"]+)"', match[1])})
    return found


def build_pages(body, images, bookmarks, synced):
    numbers = iter(range(1, len(images) + 1))

    def link(_match):
        number = next(numbers)
        width = images[number - 1][1]
        size = f' width="{width}"' if width else ""
        return f'<img src="images/image{number}.png"{size}>'

    text = REF_RE.sub(link, body)
    headings = list(HEADING_RE.finditer(text))
    found = [int(m[1]) for m in headings]
    if found != list(range(1, len(SECTIONS) + 1)):
        raise ExportError(f"Expected sections 1 to {len(SECTIONS)}, found {found}.")

    front = text[: headings[0].start()]
    for pattern, replacement in DIFFERENCES:
        front = pattern.sub(replacement, front)
    pages = {
        "index.md": (
            front.strip()+ "\n\n---\n\n"
            f"Synced from the [Google Doc]({DOC_URL}) on {synced}. [About this copy]"
            "(https://github.com/DavoDC/SSF2_Resources/tree/main/docs/Player_Guide).\n"
        )
    }
    starts = [m.start() for m in headings] + [len(text)]
    for name, start, end in zip(SECTIONS, starts, starts[1:]):
        pages[name] = text[start:end].strip() + "\n"
    return clean(pages, bookmarks)


def find_oxipng():
    local = sorted((GUIDE_DIR / "RAW").glob("oxipng-*/oxipng*"))
    return shutil.which("oxipng") or next((str(p) for p in local if p.stem == "oxipng"), None)


def compress(data, tool):
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "image.png"
        path.write_bytes(data)
        subprocess.run([tool, "-o", "4", "--quiet", str(path)], check=True)
        return path.read_bytes()


def sync(source, out, check, use_compression):
    body, images, bookmarks = load_export(source)
    today = f"{date.today().day} {date.today():%B %Y}"
    index = out / "index.md"
    dated = SYNCED_RE.search(index.read_text(encoding="utf-8")) if index.exists() else None
    # Built with the old date first, so that a new day alone is not a change.
    pages = build_pages(body, images, bookmarks, dated[1] if dated else today)
    wanted = {f"image{n}.png": data for n, (data, _width) in enumerate(images, 1)}

    # Hashes of the uncompressed sources, so compression never looks like drift.
    record_path = out / "images" / "sources.json"
    record = json.loads(record_path.read_text(encoding="utf-8")) if record_path.exists() else {}
    hashes = {name: hashlib.sha256(data).hexdigest() for name, data in wanted.items()}

    changed_images = [n for n in wanted if record.get(n) != hashes[n] or not (out / "images" / n).exists()]
    stale = [p for p in (out / "images").glob("image*.png") if p.name not in wanted]
    changed_pages = [
        n for n, text in pages.items() if not (out / n).exists() or (out / n).read_text(encoding="utf-8") != text
    ]
    changes = changed_pages + changed_images + [p.name for p in stale]

    if not changes:
        print("In sync with the Google Doc.")
        return 0
    print(f"{len(changes)} file(s) differ: {', '.join(changes)}")
    if check:
        return 1
    pages = build_pages(body, images, bookmarks, today)
    if "index.md" not in changed_pages:
        changed_pages.append("index.md")

    tool = find_oxipng() if use_compression else None
    if use_compression and not tool:
        print("oxipng not found: images are saved uncompressed (see SYNC_PROCESS.md).")
    (out / "images").mkdir(parents=True, exist_ok=True)
    for name in changed_images:
        data = wanted[name]
        (out / "images" / name).write_bytes(compress(data, tool) if tool else data)
    for path in stale:
        path.unlink()
    record_path.write_text(json.dumps(hashes, indent=2) + "\n", encoding="utf-8", newline="\n")
    for name in changed_pages:
        (out / name).write_text(pages[name], encoding="utf-8", newline="\n")
    print("Updated. Review with git diff before committing.")
    return 0


def main():
    parser = argparse.ArgumentParser(description="Sync the Player Guide with its Google Doc.")
    parser.add_argument("--check", action="store_true", help="report drift and write nothing")
    parser.add_argument("--from", dest="source", type=Path, help="use guide.md and guide.zip from this folder")
    parser.add_argument("--out", type=Path, default=GUIDE_DIR, help="guide folder to update")
    parser.add_argument("--no-compress", action="store_true", help="skip oxipng")
    args = parser.parse_args()

    try:
        with tempfile.TemporaryDirectory() as folder:
            source = args.source
            if not source:
                source = Path(folder)
                download(source)
            return sync(source, args.out, args.check, not args.no_compress)
    except (ExportError, OSError, zipfile.BadZipFile) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
