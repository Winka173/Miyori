"""Cuts the love tree and effect paintings into the app's sizes.

  python -I tool/chibi/tree_art.py <folder with cut PNGs>

Trees also get a `-leaf` mask: the shading of everything green, white at the
base colour, which the app tints for the season and the species.
"""
import pathlib
import sys

import numpy as np
from PIL import Image

SRC = pathlib.Path(sys.argv[1])
OUT = pathlib.Path(__file__).resolve().parents[2] / "assets/illustrations/keobong"
BASE = np.array([143, 211, 160], float)
OUTLINE = np.array([94, 42, 51], float)
# Heights in pixels at 3x, by the size each is drawn at.
TREES = {"tree-0": 200, "tree-1": 270, "tree-2": 370, "tree-3": 500, "tree-4": 660,
         "tree-5": 720, "tree-6": 780, "willow-4": 720, "willow-6": 780}
FX = ["birdhouse", "bow", "can", "drop", "firefly", "kiss", "lantern-gold",
      "lantern-pink", "leaf-1", "petal-1", "petal-2", "plane", "rosette",
      "confetti-pink", "confetti-mint", "confetti-gold"]


def fit(image, height):
    if image.height <= height:
        return image
    # Resize premultiplied, so that no edge picks up the colour outside it.
    return image.convert("RGBa").resize(
        (round(image.width * height / image.height), height), Image.LANCZOS
    ).convert("RGBA")


def save(image, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, quality=92, alpha_quality=100, method=6)
    print(path.name, image.size, path.stat().st_size // 1024, "KB")


def leaf(image):
    a = np.asarray(image).astype(float)
    rgb, alpha = a[..., :3], a[..., 3] / 255
    green = np.clip((rgb[..., 1] - rgb[..., [0, 2]].max(-1)) / 40, 0, 1)
    g = np.where(green > 0.05,
                 (rgb[..., 1] - (1 - green) * OUTLINE[1]) / np.maximum(green, 0.05), 0)
    shade = np.clip(g / BASE[1], 0, 1) * 255
    out = np.stack([shade] * 3 + [green * alpha * 255], -1)
    return Image.fromarray(out.round().astype("uint8"), "RGBA")


for name, height in TREES.items():
    image = fit(Image.open(SRC / f"{name}.png").convert("RGBA"), height)
    save(image, OUT / f"tree/{name}.webp")
    if name != "tree-0":
        save(leaf(image), OUT / f"tree/{name}-leaf.webp")
for name in ("meadow", "hills", "lake", "snow"):
    image = Image.open(SRC / f"ground-{name}.png").convert("RGBA")
    image = image.resize((1300, round(image.height * 1300 / image.width)), Image.LANCZOS)
    save(image, OUT / f"tree/ground-{name}.webp")
for name in FX:
    save(fit(Image.open(SRC / f"{name}.png").convert("RGBA"), 256), OUT / f"fx/{name}.webp")
