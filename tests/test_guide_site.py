"""Tests for docs/Player_Guide/sync/check_site.py, which checks the built website. Offline."""

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "docs/Player_Guide/sync"))
sys.dont_write_bytecode = True

from check_site import problems  # noqa: E402


class SiteCheckTest(unittest.TestCase):
    def check(self, body):
        with tempfile.TemporaryDirectory() as folder:
            site = Path(folder)
            (site / "images").mkdir()
            (site / "images" / "a b.png").write_bytes(b"x")
            (site / "other.html").write_text('<h2 id="here">h</h2>', encoding="utf-8")
            (site / "index.html").write_text(body, encoding="utf-8")
            return "\n".join(problems(site, "/Repo/"))

    def test_good_links_pass(self):
        body = (
            '<h1 id="top">t</h1><a href="#top">a</a><a href="/Repo/other.html#here">b</a>'
            '<a href="./other.html">c</a><img src="images/a%20b.png"><a href="https://example.com/x">d</a>'
            '<link href="/Repo/" rel="home">'
        )
        self.assertEqual(self.check(body), "")

    def test_each_broken_link_is_reported(self):
        cases = {
            '<a href="/Repo/gone.html">x</a>': "missing file",
            '<img src="images/gone.png">': "missing file",
            '<a href="other.html#nope">x</a>': "missing anchor",
            '<a href="#nope">x</a>': "missing anchor",
            '<a href="/elsewhere.html">x</a>': "outside the site",
            '<a href="https://drive.google.com/file/d/q/view">x</a>': "Google Drive",
        }
        for body, expected in cases.items():
            with self.subTest(body=body):
                self.assertIn(expected, self.check(body))


class FaviconTest(unittest.TestCase):
    def test_site_declares_a_square_tab_icon(self):
        guide = Path(__file__).resolve().parent.parent / "docs/Player_Guide"
        config = (guide / ".vitepress/config.mjs").read_text(encoding="utf-8")
        self.assertIn("rel: 'icon'", config)
        self.assertIn("images/favicon.png", config)
        header = (guide / "images/favicon.png").read_bytes()[:24]
        self.assertEqual(header[16:20], header[20:24], "width and height differ")


if __name__ == "__main__":
    unittest.main()
