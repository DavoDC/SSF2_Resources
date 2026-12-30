# SSF2 Player Guide - Sync Process

The [Google Doc](https://docs.google.com/document/d/1l5VrAaWmLozu9qnwdjz6MGA9GyurlkgNF8t72eZ4-54) is the source of truth. Edit the Doc, never the section files or images here, because the next sync overwrites them.

## Sync

```bash
python docs/Player_Guide/sync/sync_guide.py           # download the Doc and update this folder
python docs/Player_Guide/sync/sync_guide.py --check   # exit 1 if this folder is out of date
git diff docs/Player_Guide/                           # review, then commit
```

Only Python is needed. No login or manual export: the script downloads the Doc's public export links.

## How it works

| Taken from | What |
|------------|------|
| Markdown export | text, and which image goes where |
| Web Page export | full-size images and the width each one has in the Doc |

The Web Page export numbers its image files arbitrarily (`image12.png` can be the first picture in the Doc), so the script matches images by their position in the document and names them `images/image1.png`, `image2.png` and so on in reading order. It stops without writing anything if the two exports disagree on the number or shape of the images, or if the seven numbered headings are not all there.

`images/sources.json` records a hash of each downloaded image, so compressed files are not reported as changed.

## Compression (optional)

If [oxipng](https://github.com/oxipng/oxipng/releases) is on `PATH`, or extracted to `docs/Player_Guide/RAW/oxipng-*/`, new images are compressed losslessly. Without it they are saved as downloaded.

## Known limitation

The table of contents in `index.md` uses Google Doc anchors, which do not navigate between files.
