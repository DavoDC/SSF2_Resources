"""Cuts the website's tab icon (images/favicon.png) from the logo. Needs Pillow."""

from pathlib import Path

from PIL import Image

IMAGES = Path(__file__).resolve().parent.parent / "images"

crop = Image.open(IMAGES / "image1.png").convert("RGBA")
crop = crop.crop(crop.getbbox())
side = max(crop.size)
square = Image.new("RGBA", (side, side))
square.paste(crop, ((side - crop.width) // 2, (side - crop.height) // 2))
square.resize((128, 128), Image.LANCZOS).save(IMAGES / "favicon.png", optimize=True)
