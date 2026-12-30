"""Tests for docs/Player_Guide/sync/sync_guide.py. Offline: builds a tiny fake export."""

import base64
import re
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile
import zlib
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "docs/Player_Guide/sync/sync_guide.py"


def png(width, height, shade):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))

    rows = b"".join(b"\x00" + bytes([shade]) * width for _ in range(height))
    header = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


# Document order is wide, tall, square. The zip file names are deliberately scrambled.
ORDERED = [png(40, 10, 10), png(10, 40, 20), png(20, 20, 30)]
ZIP_NAMES = ["image3.png", "image1.png", "image2.png"]


def make_export(folder, md_images=ORDERED, sections=7):
    body = "Contents\n\n"
    for n in range(1, sections + 1):
        body += f"# **{n}\\. Part** {{#part-{n}}}\n\ntext {n}\n\n"
        if n <= len(md_images):
            body += f"* ![][image{n}]\n\n"
    defs = "".join(
        f"[image{n}]: <data:image/png;base64,{base64.b64encode(data).decode()}>\n\n"
        for n, data in enumerate(md_images, 1)
    )
    (folder / "guide.md").write_text(body + "\n" + defs, encoding="utf-8")
    html = "".join(
        f'<span><img alt="" src="images/{name}" style="width: {100 + i}.50px; height: 9px;"></span>'
        for i, name in enumerate(ZIP_NAMES)
    )
    with zipfile.ZipFile(folder / "guide.zip", "w") as z:
        z.writestr("Guide.html", html)
        for name, data in zip(ZIP_NAMES, ORDERED):
            z.writestr(f"images/{name}", data)


class SyncGuideTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.src = Path(tmp.name) / "export"
        self.out = Path(tmp.name) / "guide"
        self.src.mkdir()
        self.out.mkdir()

    def run_sync(self, *extra):
        return subprocess.run(
            [sys.executable, str(SCRIPT), "--from", str(self.src), "--out", str(self.out), "--no-compress", *extra],
            capture_output=True,
            text=True,
        )

    def test_images_are_named_by_document_order_not_zip_name(self):
        make_export(self.src)
        result = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        for n, data in enumerate(ORDERED, 1):
            self.assertEqual((self.out / "images" / f"image{n}.png").read_bytes(), data, f"image{n}")

    def test_sections_link_images_at_document_width(self):
        make_export(self.src)
        self.run_sync()
        text = (self.out / "02-configuration.md").read_text(encoding="utf-8")
        self.assertIn('<img src="images/image2.png" width="102">', text)
        self.assertNotIn("base64", (self.out / "07-remarks.md").read_text(encoding="utf-8"))
        self.assertIn("Contents", (self.out / "index.md").read_text(encoding="utf-8"))

    def test_stale_images_are_removed(self):
        make_export(self.src)
        (self.out / "images").mkdir()
        (self.out / "images" / "image99.png").write_bytes(ORDERED[0])
        self.run_sync()
        self.assertFalse((self.out / "images" / "image99.png").exists())

    def test_check_reports_drift_without_writing(self):
        make_export(self.src)
        result = self.run_sync("--check")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_check_passes_after_sync(self):
        make_export(self.src)
        self.run_sync()
        result = self.run_sync("--check")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_front_page_ends_with_when_it_was_synced(self):
        make_export(self.src)
        self.run_sync()
        text = (self.out / "index.md").read_text(encoding="utf-8")
        self.assertTrue(text.startswith("Contents"), text[:80])
        self.assertRegex(text.rstrip().splitlines()[-1], r"Synced from the \[Google Doc\]\(.+\) on \d+ \w+ \d{4}\.")

    def test_sync_date_only_moves_when_the_guide_changes(self):
        make_export(self.src)
        self.run_sync()
        index = self.out / "index.md"
        old = re.sub(r"on \d+ \w+ \d{4}\.", "on 1 January 2000.", index.read_text(encoding="utf-8"))
        index.write_text(old, encoding="utf-8", newline="\n")
        self.assertEqual(self.run_sync("--check").returncode, 0)

    def test_the_docs_website_line_points_back_to_the_doc_here(self):
        make_export(self.src)
        guide = self.src / "guide.md"
        line = r"*This guide is also available on GitHub pages at: [https\://x](https://davodc.github.io/SSF2_Resources/)*"
        guide.write_text(guide.read_text(encoding="utf-8").replace("Contents", line, 1), encoding="utf-8")
        self.run_sync()
        text = (self.out / "index.md").read_text(encoding="utf-8")
        self.assertIn("*This guide is also available as a [Google Doc](https://docs.google.com/", text)
        self.assertNotIn("davodc.github.io", text)

    def test_mismatched_exports_abort_without_writing(self):
        make_export(self.src, md_images=[ORDERED[1], ORDERED[0], ORDERED[2]])
        result = self.run_sync()
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn("image 1", result.stderr)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_missing_section_aborts_without_writing(self):
        make_export(self.src, sections=6)
        result = self.run_sync()
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertEqual(list(self.out.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
