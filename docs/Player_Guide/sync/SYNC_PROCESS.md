# SSF2 Player Guide - Sync Process

The [Google Doc](https://docs.google.com/document/d/1l5VrAaWmLozu9qnwdjz6MGA9GyurlkgNF8t72eZ4-54) is the source of truth. Edit the Doc, never the section files or images here, because the next sync overwrites them.

## Linked files

Files the guide links to live in `images/`, not on Google Drive. `HOSTED` in `clean_markdown.py` maps each old Drive id to its repo file, and the sync also turns the Doc's GitHub links to these files back into relative links (both `main` links and commit permalinks). To host another file, save it in `images/` under a descriptive name (not `imageN.png`, which the sync manages) and add it to `HOSTED`. `check_guide.py` reports any Drive link that is left.

## Sync

```bash
python docs/Player_Guide/sync/sync_guide.py           # download the Doc and update this folder
python docs/Player_Guide/sync/sync_guide.py --check   # exit 1 if this folder is out of date
git diff docs/Player_Guide/                           # review, then commit
```

Only Python is needed. No login or manual export: the script downloads the Doc's public export links.

The front page ends with the date of the last sync that changed something. Google's public export carries no version number.

## Where the copy differs from the Doc

The website and the GitHub files are the same Markdown. Only these differ from the Doc, on purpose:

| What | Google Doc | Website and GitHub |
|------|------------|--------------------|
| "Also available" line | points to the website | points to the Google Doc |
| Foot of the front page | nothing | sync date and "About this copy" |
| Linked screenshots | GitHub links | the image files themselves |
| Contents and cross-references | links inside the Doc | links between section files |

To change a line's wording for this copy, add it to `DIFFERENCES` in `sync_guide.py` and to this table.

## How it works

| Taken from | What |
|------------|------|
| Markdown export | text, and which image goes where |
| Web Page export | full-size images and the width each one has in the Doc |

The Web Page export numbers its image files arbitrarily (`image12.png` can be the first picture in the Doc), so the script matches images by their position in the document and names them `images/image1.png`, `image2.png` and so on in reading order. It stops without writing anything if the two exports disagree on the number or shape of the images, or if the seven numbered headings are not all there.

`images/sources.json` records a hash of each downloaded image, so compressed files are not reported as changed.

## Formatting clean-up

Google's Markdown export does not render well on GitHub, so `clean_markdown.py` repairs it during the sync:

| Export problem | Fix |
|----------------|-----|
| `{#anchor}` text in headings, empty headings, stray `---` | removed |
| links that only work inside one Google Doc | point at the matching section file and heading |
| commands set in a code font lose it | backticks restored from the Web Page export |
| shell blocks shown as prose with backslashes | fenced as `bash` |
| line breaks shown as unknown symbols | real line breaks |
| numbered steps shown as plain text, flat contents list | real nested lists |

## Check the rendering

```bash
python docs/Player_Guide/sync/check_guide.py                        # broken links, headings, symbols
python docs/Player_Guide/sync/check_guide.py --doc DIR --shots      # also compare with the Doc and screenshot
```

`DIR` holds the Doc's two exports, saved as `guide.md` and `guide.zip`. Screenshots of each page (and of the Doc, as `doc-NN.png`) go to `docs/Player_Guide/RAW/preview/`. It needs `markdown-it-py`, plus `beautifulsoup4` for `--doc` and `playwright` for `--shots`.

The preview is a close local stand-in for GitHub, not an exact copy. It does not show the Doc's dark theme, colours or centring, which GitHub does not allow.

## Website

The [website](https://davodc.github.io/SSF2_Resources/) is built by VitePress straight from the section files, and `.github/workflows/pages.yml` publishes it whenever they change on `main`. The sidebar is read from the headings, so there is nothing to keep in step by hand. To build and check it locally (Node.js needed):

```bash
cd docs/Player_Guide
npm ci && npm run build
python sync/check_site.py --shots     # broken links and anchors; screenshots go to RAW/site/
npm run preview                       # browse it on localhost
```

## Compression (optional)

If [oxipng](https://github.com/oxipng/oxipng/releases) is on `PATH`, or extracted to `docs/Player_Guide/RAW/oxipng-*/`, new images are compressed losslessly. Without it they are saved as downloaded.

