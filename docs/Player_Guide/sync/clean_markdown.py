"""Turn the Google Doc's Markdown export into Markdown that renders cleanly on GitHub."""

import re
from html.parser import HTMLParser
from urllib.parse import unquote

ANCHOR_RE = re.compile(r"^(#{1,6})?[ \t]*(.*?)[ \t]*\{#([^}]+)\}[ \t]*$")
EMPTY_HEADING_RE = re.compile(r"^#{1,6}(?:[ \t*]|<br>)*$")
RULE_RE = re.compile(r"^(#{1,6}[ \t*]*)?-{3,}[ \t*]*$")
BLOCK_RE = re.compile(r"^( {4,})`?([^\n`]*\{)`?[ \t]*\n((?:.*\n)*?)\1`?\}`?[ \t]*\n", re.MULTILINE)


#: Google Drive file id -> the copy kept in this repo (path relative to the guide folder).
HOSTED = {
    "1S4etEyegRbCLdYpkM7odO8LIaB-Mgi0s": "images/install_drive_error.png",
    "1SgkBEmm96J51FHaeIHy_M98efwyTJwN8": "images/security_cert_error.png",
    "15asbzrF_-IEAt7VxpxK-2SnuO-axi4EB": "images/find_replays_win_r.png",
}
DRIVE_RE = re.compile(r"https://drive\.google\.com/(?:file/d/|uc\?(?:export=\w+&)?id=)([\w-]+)[^)\s\"]*")
# The Doc links to the files on GitHub; inside the guide those are relative.
GITHUB_RE = re.compile(r"https://github\.com/DavoDC/SSF2_Resources/(?:blob|raw)/(?:main|[0-9a-f]{7,40})/docs/Player_Guide/(images/[^)\s\"?#]+)[^)\s\"]*")


def localise(text):
    text = DRIVE_RE.sub(lambda m: HOSTED.get(m[1], m[0]), text)
    return GITHUB_RE.sub(r"\1", text)


def slug(heading):
    """The anchor GitHub gives a heading, from its Markdown source."""
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading)
    text = re.sub(r"\\(.)", r"\1", text).replace("*", "")
    return re.sub(r"[^\w\- ]", "", text.strip().lower()).replace(" ", "-")


def fence(match):
    """A `name { ... }` block is shell code: fence it and undo the export's escaping."""
    indent, opening, inside = match[1], match[2], match[3]
    lines = [re.sub(r"\\(.)", r"\1", line.strip().strip("`")) for line in inside.splitlines() if line.strip()]
    body = [opening, *(f"    {line}" for line in lines), "}"]
    return "".join(f"{indent}{line}\n" for line in ["```bash", *body, "```"])


IMAGE_HEADING_RE = re.compile(r"^#{1,6}[ \t*]*((?:<img [^>]*>[ \t*]*)+)$", re.M)


def tidy(text):
    """Remove anchors, empty headings and doubled rules. Returns (text, {anchor id: slug})."""
    out, ids, seen, current = [], {}, {}, None
    for line in text.split("\n"):
        anchor = ANCHOR_RE.match(line)
        if anchor:
            hashes, title, name = anchor.groups()
            if title and hashes:
                line = f"{hashes} {title}"
            else:
                if current:
                    ids[name] = current
                if not title:
                    continue
                line = title
        rule = RULE_RE.match(line)
        if not rule and EMPTY_HEADING_RE.match(line):
            continue
        previous = next((o for o in reversed(out) if o.strip()), "")
        if rule:
            # GitHub already underlines headings, and one rule is enough.
            if previous == "---" or previous.startswith("#"):
                continue
            if out and out[-1].strip():
                out.append("")
            out.extend(["---", ""])
            continue
        if line.startswith("#"):
            base = slug(line.lstrip("#"))
            number = seen.get(base, 0)
            seen[base] = number + 1
            current = f"{base}-{number}" if number else base
            if anchor:
                ids[anchor[3]] = current
        out.append(line)
    return re.sub(r"\n{3,}", "\n\n", "\n".join(out)).rstrip() + "\n", ids


MONO_RE = re.compile(r"Mono|Courier|Consolas|Source Code")
BLOCKS = ("p", "li", "h1", "h2", "h3", "h4", "h5", "h6", "td")


class _Doc(HTMLParser):
    """Collect (paragraph text, [code runs]) from the Doc's web page export."""

    def __init__(self, mono):
        super().__init__(convert_charrefs=True)
        self.mono, self.spans, self.found = mono, [], []
        self.reset_block()

    def reset_block(self):
        self.text, self.runs, self.open_run = [], [], False

    def flush(self):
        runs = [["".join(part).replace("\xa0", " ").strip() for part in [run]][0] for run in self.runs]
        if any(runs):
            self.found.append(("".join(self.text), [run for run in runs if run and "`" not in run]))
        self.reset_block()

    def handle_starttag(self, tag, attrs):
        if tag in BLOCKS:
            self.flush()
        elif tag == "span":
            self.spans.append(bool(self.mono & set((dict(attrs).get("class") or "").split())))

    def handle_endtag(self, tag):
        if tag in BLOCKS:
            self.flush()
        elif tag == "span" and self.spans:
            self.spans.pop()

    def handle_data(self, data):
        self.text.append(data)
        if not (self.spans and self.spans[-1]):
            self.open_run = False
        elif self.open_run:
            self.runs[-1].append(data)
        else:
            self.runs.append([data])
            self.open_run = True


def code_paragraphs(page_html):
    mono = {name for name, rules in re.findall(r"\.(c\d+)\{([^}]*)\}", page_html)
            if (font := re.search(r'font-family:"([^"]+)"', rules)) and MONO_RE.search(font[1])}
    parser = _Doc(mono)
    parser.feed(re.sub(r"<style.*?</style>", "", page_html, flags=re.S))
    parser.close()
    parser.flush()
    return parser.found


def _letters(line):
    line = re.sub(r"\]\((?:\\.|[^()\\]|\([^()]*\))*\)", "]", line)
    line = re.sub(r"(?<!\\)<[^>]+>", "", line)
    line = re.sub(r"^\s*(?:[-*+]|\d+\.)\s+", "", line)
    return "".join(c for c in line.lower() if c.isalnum())


def mark_code(body, paragraphs):
    """Put backticks back around the text the Doc sets in a code font."""
    lines = body.split("\n")
    letters, fenced = [], False
    for line in lines:
        fence_line = line.lstrip().startswith("```")
        letters.append("" if fenced or fence_line else _letters(line))
        fenced ^= fence_line
    start = 0
    for text, runs in paragraphs:
        wanted = "".join(c for c in text.lower() if c.isalnum())
        index = next((i for i in range(start, len(lines)) if wanted and letters[i] == wanted), None)
        if index is None:
            continue
        line, position = lines[index], 0
        if len(runs) == 1 and "".join(c for c in runs[0].lower() if c.isalnum()) == wanted:
            prefix = re.match(r"\s*(?:(?:[-*+]|\d+\.|#{1,6})\s+)?", line)[0]
            lines[index], start = f"{prefix}`{runs[0]}`{line[len(line.rstrip()):]}", index + 1
            continue
        for run in runs:
            pattern = "".join(r"\s+" if c.isspace() else r"\\?" + re.escape(c) for c in run)
            match = re.compile(pattern).search(line, position)
            if match:
                code = f"`{run}`"
                line = line[: match.start()] + code + line[match.end():]
                position = match.start() + len(code)
        lines[index], start = line, index + 1
    return "\n".join(lines)


def renumber(text):
    """Outdent numbered items the export nested under their own previous sibling."""
    out, last, shift, floor = [], {}, 0, 0
    for line in text.split("\n"):
        indent = len(line) - len(line.lstrip(" "))
        if shift and line.strip() and indent < floor:
            shift = 0
        item = re.match(r" *(\d+)\. ", line)
        if item:
            number, at = int(item[1]), indent - shift
            if number > 1 and last.get(at) != number - 1:
                above = [i for i, n in last.items() if n == number - 1 and i < at]
                if above:
                    shift, floor, at = indent - max(above), indent, max(above)
            last = {i: n for i, n in last.items() if i < at}
            last[at] = number
        elif line.strip() and not indent:
            last = {}
        out.append(line[shift:] if shift and line.strip() else line)
    return "\n".join(out)


def nest_contents(pages):
    """Indent a run of bare section links by the level of the heading each one points to."""
    levels = {}
    for name, text in pages.items():
        for line in text.split("\n"):
            if match := re.match(r"(#{1,6}) +(.*)", line):
                levels[(name, slug(match[2]))] = len(match[1])
    link = r"\[[^\n]*\]\(([\w.-]*)#([\w-]+)\)[ \t]*"
    run = re.compile(rf"^{link}(?:\n\n{link}){{2,}}$", re.M)

    def listed(name, block):
        items = []
        for line in (line.strip() for line in block.split("\n") if line.strip()):
            page, anchor = re.fullmatch(link, line).groups()
            items.append("  " * (levels.get((page or name, anchor), 1) - 1) + "- " + line)
        return "\n".join(items)

    return {name: run.sub(lambda m: listed(name, m[0]), text) for name, text in pages.items()}


def clean(pages, bookmarks=None):
    """pages is {file name: markdown}; links between sections need them all at once."""
    pages = {name: renumber(IMAGE_HEADING_RE.sub(lambda m: m[1].rstrip(" *\t"), localise(text))) for name, text in pages.items()}
    cleaned, targets = {}, {}
    for name, text in pages.items():
        lines = [
            line.replace("\x0b", "<br>") if line.startswith("|") else line.replace("\x0b", "  \n")
            for line in text.split("\n")
        ]
        cleaned[name], ids = tidy(BLOCK_RE.sub(fence, "\n".join(lines)))
        targets.update({anchor: (name, target) for anchor, target in ids.items()})

    for bookmark, heading in (bookmarks or {}).items():
        for name, text in cleaned.items():
            if any(slug(line.lstrip("#")) == slug(heading) for line in text.split("\n") if line.startswith("#")):
                targets[f"bookmark={bookmark}"] = (name, slug(heading))
                break

    def relink(name, match):
        found = targets.get(unquote(match[1].replace("\\", "")).strip())
        if not found:
            return match[0]
        page, target = found
        return f"]({'' if page == name else page}#{target})"

    linked = {name: re.sub(r"\]\(#((?:\\[()]|\([^()\s]*\)|[^()\s])+)\)", lambda m: relink(name, m), text) for name, text in cleaned.items()}
    return nest_contents(linked)
