"""Preview recolouring like the app does: sprite + colour * mask."""
import os
import sys
from pathlib import Path
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
# Raw Codex sheets, cut cells and review images (not committed).
WORK = Path(os.environ.get('MIYORI_ART_WORK', ROOT / 'build' / 'chibi-art'))
WORK.mkdir(parents=True, exist_ok=True)
DIR = ROOT / 'assets/illustrations/keobong'
def tint(name, skin, outfit):
    base = np.asarray(Image.open(DIR / f'{name}.webp').convert('RGBA')).astype(np.float32) / 255
    out = base.copy()
    for kind, col in (('skin', skin), ('outfit', outfit)):
        if col is None: continue
        m = np.asarray(Image.open(DIR / f'{name}-{kind}.webp').convert('RGBA')).astype(np.float32) / 255
        c = np.array([int(col[i:i+2], 16) for i in (0, 2, 4)]) / 255
        src = m[..., :3] * c
        a = m[..., 3:4]
        out[..., :3] = src * a + out[..., :3] * (1 - a)
    return Image.fromarray((out * 255).astype(np.uint8), 'RGBA')
names = sys.argv[1:]
combos = [(None, None), ('8a5a40', 'bfe3b6'), ('b97e5a', 'c9b6f2'), ('e3b089', 'ffc9a8')]
W = 220
sheet = Image.new('RGBA', (W * len(combos), W * len(names)), (255, 236, 241, 255))
for r, n in enumerate(names):
    for c, (sk, of) in enumerate(combos):
        im = tint(n, sk, of); im.thumbnail((W, W)); sheet.alpha_composite(im, (c * W, r * W))
sheet.save('recolor_preview.png')
