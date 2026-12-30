"""Tests for the formatting clean-up in sync_guide.py and the checks in check_guide.py."""

import importlib.util
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "docs/Player_Guide/sync"))
sys.dont_write_bytecode = True

from sync_guide import clean  # noqa: E402


class CleanTest(unittest.TestCase):
    def test_heading_anchor_and_rule_are_removed(self):
        out = clean({"a.md": "# **1\\. Setup** {#1.-setup}\n\n## ---\n\ntext\n"})["a.md"]
        self.assertEqual(out, "# **1\\. Setup**\n\ntext\n")

    def test_anchor_on_its_own_line_belongs_to_the_heading_above(self):
        pages = {"a.md": "## 2.2 Controllers\n\n---\n\n {#2.2-controllers}\n", "b.md": "[c](#2.2-controllers)\n"}
        out = clean(pages)
        self.assertNotIn("{#", out["a.md"])
        self.assertEqual(out["b.md"], "[c](a.md#22-controllers)\n")

    def test_links_on_the_same_page_and_percent_encoded(self):
        page = "## Format’s {#format’s}\n\n### \n\n[x](#format%E2%80%99s)\n"
        self.assertEqual(clean({"a.md": page})["a.md"], "## Format’s\n\n[x](#formats)\n")

    def test_rule_between_paragraphs_does_not_make_a_heading(self):
        self.assertEqual(clean({"a.md": "text\n---\nmore\n"})["a.md"], "text\n\n---\n\nmore\n")

    def test_bracketed_and_bookmark_links(self):
        pages = {"a.md": "## P2P (x) Failed {#3.8-(x)-failed}\n", "b.md": "[y](#3.8-(x)-failed) [z](#bookmark=id.q1%20)\n"}
        out = clean(pages, {"id.q1": "P2P (x) Failed"})["b.md"]
        self.assertEqual(out, "[y](a.md#p2p-x-failed) [z](a.md#p2p-x-failed)\n")

    def test_escaped_brackets_and_image_heading(self):
        pages = {"a.md": "## A (x)\n\n### **<img src=\"i.png\">**\n", "b.md": "[y](#a-\\(x\\))\n"}
        pages["a.md"] = pages["a.md"].replace("## A (x)", "## A (x) {#a-(x)}")
        out = clean(pages)
        self.assertEqual(out["b.md"], "[y](a.md#a-x)\n")
        self.assertIn("\n<img src=\"i.png\">", out["a.md"])
        self.assertNotIn("###", out["a.md"])

    def test_shell_function_becomes_one_code_block_without_backslashes(self):
        page = "* item\n\n    function ssf2 {\n\n            cd \\~/SSF2\\_Folder\n\n            ./SSF2\n\n    }\n\nend\n"
        out = clean({"a.md": page})["a.md"]
        self.assertIn("    ```bash\n    function ssf2 {\n        cd ~/SSF2_Folder\n        ./SSF2\n    }\n    ```\n", out)

    def test_soft_line_break_character_becomes_a_line_break(self):
        out = clean({"a.md": "| a\x0bb |\n\nc\x0bd\n"})["a.md"]
        self.assertEqual(out, "| a<br>b |\n\nc  \nd\n")


class DocStyleTest(unittest.TestCase):
    DOC = (
        "<style>.c1{font-family:\"Consolas\"}.c2{font-family:\"Open Sans\"}</style><body>"
        "<li><span class=\"c1\">sudo apt update</span></li>"
        "<p><span class=\"c2\">Pass it to \u201c</span><span class=\"c1\">wine</span><span class=\"c2\">\u201d now</span></p>"
        "<p><span class=\"c1\">cd ~/A_B</span></p></body>"
    )

    def test_code_font_becomes_inline_code(self):
        from clean_markdown import code_paragraphs, mark_code

        body = "* sudo apt update  \n\nPass it to \u201c[wine](u)\u201d now\n\n```bash\ncd ~/A_B\n```\n"
        out = mark_code(body, code_paragraphs(self.DOC))
        self.assertIn("* `sudo apt update`  ", out)
        self.assertIn("[`wine`](u)", out)
        self.assertIn("```bash\ncd ~/A_B\n```", out)

    def test_all_code_line_split_by_bold(self):
        from clean_markdown import mark_code

        out = mark_code("a \\> **\\<b\\>**  \n", [("a > <b>", ["a > <b>"])])
        self.assertEqual(out, "`a > <b>`  \n")

    def test_block_already_marked_as_code_is_still_fenced(self):
        page = "* a\n\n     `f {`  \n\n             `cd \\~/x`  \n\n     }  \n\nz\n"
        out = clean({"a.md": page})["a.md"]
        self.assertIn("     ```bash\n     f {\n         cd ~/x\n     }\n     ```\n", out)

    def test_backtick_inside_code_block_is_reported(self):
        from check_guide import problems

        with tempfile.TemporaryDirectory() as folder:
            self.assertIn("backtick", "\n".join(problems({"a.md": "```\n`x`\n```\n"}, Path(folder))))

    def test_over_indented_numbers_become_list_items(self):
        page = "1. one  \n   2. two  \n   3. three  \n      1. sub\n\ntext\n"
        out = clean({"a.md": page})["a.md"]
        self.assertEqual(out, "1. one  \n2. two  \n3. three  \n   1. sub\n\ntext\n")

    def test_contents_links_are_nested_by_heading_level(self):
        pages = {"a.md": "# 1. A\n\n## 1.1 B\n\n### 1.1.1 C\n", "index.md": "[1. A](a.md#1-a)\n\n[1.1 B](a.md#11-b)\n\n[1.1.1 C](a.md#111-c)\n"}
        out = clean(pages)["index.md"]
        self.assertEqual(out, "- [1. A](a.md#1-a)\n  - [1.1 B](a.md#11-b)\n    - [1.1.1 C](a.md#111-c)\n")


@unittest.skipUnless(importlib.util.find_spec("markdown_it"), "markdown-it-py not installed")
class CheckTest(unittest.TestCase):
    def test_list_number_shown_as_text_and_lost_code_font_are_reported(self):
        from check_guide import problems, unmarked_code

        with tempfile.TemporaryDirectory() as folder:
            found = "\n".join(problems({"a.md": "1. one  \n   2. two\n"}, Path(folder)))
        self.assertIn("list number", found)
        self.assertEqual(len(unmarked_code(DocStyleTest.DOC, {"a.md": "`wine` sudo apt update `cd ~/A_B`\n"})), 1)

    def test_each_kind_of_defect_is_reported(self):
        from check_guide import problems

        page = "# A {#a}\n\n## ---\n\n[x](#nope) [y](gone.md)\n\n```\ncd \\~/x\n```\n\nbad\x0bchar\n\n![i](none.png)\n"
        with tempfile.TemporaryDirectory() as folder:
            found = "\n".join(problems({"a.md": page}, Path(folder)))
        for expected in ("raw markdown", "dashes-only", "missing anchor", "missing file", "stray backslash", "U+000B", "missing image"):
            self.assertIn(expected, found)

    def test_clean_page_passes(self):
        from check_guide import problems

        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual(problems({"a.md": "# A\n\n[x](#a)\n"}, Path(folder)), [])


class HostedFileTest(unittest.TestCase):
    def test_drive_and_github_links_to_hosted_files_become_relative(self):
        from clean_markdown import HOSTED

        drive_id, path = next(iter(HOSTED.items()))
        github = f"https://github.com/DavoDC/SSF2_Resources/blob/main/docs/Player_Guide/{path}"
        text = (
            f"[a](https://drive.google.com/file/d/{drive_id}/view?usp=sharing) [b]({github}) "
            f"[c](https://drive.google.com/uc?export=download&id={drive_id})\n"
        )
        self.assertEqual(clean({"a.md": text})["a.md"], f"[a]({path}) [b]({path}) [c]({path})\n")

    def test_github_permalink_becomes_relative(self):
        link = f"https://github.com/DavoDC/SSF2_Resources/blob/{'a1b2c3d' * 5}/docs/Player_Guide/images/x.png"
        self.assertEqual(clean({"a.md": f"[a]({link})\n"})["a.md"], "[a](images/x.png)\n")

    def test_every_hosted_file_is_in_the_repo(self):
        from clean_markdown import HOSTED

        folder = Path(__file__).resolve().parent.parent / "docs/Player_Guide"
        self.assertEqual([p for p in HOSTED.values() if not (folder / p).is_file()], [])

    @unittest.skipUnless(importlib.util.find_spec("markdown_it"), "markdown-it-py not installed")
    def test_drive_link_is_reported(self):
        from check_guide import problems

        with tempfile.TemporaryDirectory() as folder:
            page = "[x](https://drive.google.com/file/d/abc/view)\n"
            self.assertIn("Google Drive link", "\n".join(problems({"a.md": page}, Path(folder))))


if __name__ == "__main__":
    unittest.main()
