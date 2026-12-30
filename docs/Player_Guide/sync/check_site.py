#!/usr/bin/env python3
"""Check the links and images of the built website.

    cd docs/Player_Guide && npm ci && npm run build
    python sync/check_site.py                 # list broken links, anchors and images
    python sync/check_site.py --shots         # also screenshot every page to RAW/site/

--url checks the screenshots against a live site instead of the local build.
Exit codes: 0 clean, 1 problems found.
"""

import argparse
import functools
import sys
import threading
from html.parser import HTMLParser
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote

GUIDE_DIR = Path(__file__).resolve().parent.parent
BASE = "/SSF2_Resources/"


class _Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.ids, self.links = set(), []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if attrs.get("id"):
            self.ids.add(attrs["id"])
        for name in ("href", "src"):
            if attrs.get(name):
                self.links.append(attrs[name])


def read(path):
    page = _Page()
    page.feed(path.read_text(encoding="utf-8"))
    return page


def problems(site, base=BASE):
    pages = {p.relative_to(site).as_posix(): read(p) for p in sorted(site.rglob("*.html"))}
    found = []
    for name, page in pages.items():
        for link in page.links:
            if "drive.google.com" in link:
                found.append(f"{name}: Google Drive link {link}")
            if link.startswith(("//", "data:")) or ":" in link.split("/")[0]:
                continue
            path, _, anchor = unquote(link).partition("#")
            path = path.split("?")[0]
            if path.startswith("/"):
                if not path.startswith(base):
                    found.append(f"{name}: link outside the site {link}")
                    continue
                target = path[len(base):] or "index.html"
            elif path:
                folder = name.rpartition("/")[0]
                target = f"{folder}/{path}".lstrip("/").replace("./", "")
            else:
                target = name
            if not (site / target).is_file():
                found.append(f"{name}: link to missing file {link}")
            elif anchor and target in pages and anchor not in pages[target].ids:
                found.append(f"{name}: link to missing anchor {link}")
    return found


def screenshots(url, names, folder):
    from playwright.sync_api import sync_playwright

    folder.mkdir(parents=True, exist_ok=True)
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(channel="msedge" if sys.platform == "win32" else None)
        for device, size in (("desktop", {"width": 1280, "height": 900}), ("phone", {"width": 390, "height": 800})):
            tab = browser.new_page(viewport=size)
            for name in names:
                tab.goto(url + name, wait_until="networkidle")
                tab.screenshot(path=folder / f"{device}-{Path(name).stem}.png")
                broken = tab.evaluate("[...document.images].filter(i => i.complete && !i.naturalWidth).map(i => i.src)")
                for source in broken:
                    print(f"{name}: image did not load: {source}")
        browser.close()


def serve(site):
    """Serve the build under BASE, as GitHub Pages does."""

    class Handler(SimpleHTTPRequestHandler):
        def translate_path(self, path):
            return super().translate_path(path.replace(BASE, "/", 1))

        def log_message(self, *args):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=str(site)))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return f"http://localhost:{server.server_port}{BASE}"


def main():
    parser = argparse.ArgumentParser(description="Check the built Player Guide website.")
    parser.add_argument("--site", type=Path, default=GUIDE_DIR / ".vitepress" / "dist", help="build folder")
    parser.add_argument("--shots", action="store_true", help="screenshot every page")
    parser.add_argument("--url", help="screenshot this live site (ends with /) instead of the build")
    args = parser.parse_args()

    if not (args.site / "index.html").is_file():
        print(f"No build in {args.site}: run `npm run build` first.")
        return 1
    found = problems(args.site)
    if args.shots:
        names = sorted(p.name for p in args.site.glob("[0i]*.html"))
        screenshots(args.url or serve(args.site), names, GUIDE_DIR / "RAW" / "site")
    print("\n".join(found) if found else "No problems found.")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
