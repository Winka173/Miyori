"""Slice a 2x2 Codex idle sheet into registered app frames.

Frame A replaces `chibi-<name>.webp`; B, C, D become `-1`, `-2`, `-3`.
One scale (from frame A) for all frames, so breathing and tilts survive;
each frame is placed by its own feet (bottom 6% of the figure) so the
root never slides. Writes a GIF preview next to the sheet.
"""
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
# Raw Codex sheets, cut cells and review images (not committed).
WORK = Path(os.environ.get('MIYORI_ART_WORK', ROOT / 'build' / 'chibi-art'))
WORK.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(Path(__file__).parent))
from cut import cutout  # noqa: E402

OUT = ROOT / 'assets/illustrations/keobong'
W, H, FLOOR, TARGET_H = 600, 850, 832, 770
BW = 512


def solid(im):
    return np.asarray(im.getchannel('A')) > 24


def feet(im):
    a = solid(im)
    ys, xs = np.nonzero(a)
    top, bottom = ys.min(), ys.max()
    band = ys > bottom - (bottom - top) * .06
    return xs[band].mean(), bottom, top


def run(name, bust=False):
    sheet = Image.open(WORK / f'sheet-{name}.png').convert('RGB')
    w, h = sheet.size
    cells = []
    for r in range(2):
        for c in range(2):
            cell = sheet.crop((c * w // 2, r * h // 2, (c + 1) * w // 2, (r + 1) * h // 2))
            path = WORK / f'_cell-{name}-{r * 2 + c}.png'
            cell.save(path)
            cells.append(cutout(path))
            path.unlink()
    box = cells[0].getchannel('A').point(lambda v: 255 if v > 24 else 0).getbbox()
    bw, bh = box[2] - box[0], box[3] - box[1]
    if bust:
        # Match the shipped bust's head size so the frameless moods (wink,
        # cry, sleep) keep the same scale.
        old = Image.open(OUT / f'chibi-{name}.webp').convert('RGBA')
        ob = old.getchannel('A').point(lambda v: 255 if v > 24 else 0).getbbox()
        scale = (ob[2] - ob[0]) / bw
    else:
        scale = TARGET_H / bh
        if bw * scale > W - 8:
            scale = (W - 8) / bw
    cw, ch = (BW, BW) if bust else (W, H)
    floor = BW if bust else FLOOR
    frames = []
    # Jumps keep their flight: every frame reuses frame A's placement (the
    # anchor template gave all cells one root). Grounded poses lock feet.
    airborne = '-cheer' in name
    anchor = None
    for i, cell in enumerate(cells):
        im = cell.resize((round(cell.width * scale), round(cell.height * scale)), Image.LANCZOS)
        fx, fb, _ = feet(im)
        canvas = Image.new('RGBA', (cw, ch), (0, 0, 0, 0))
        if anchor is None or not airborne:
            anchor = (round(cw / 2 - fx), round(floor - 1 - fb))
        dx, dy = anchor
        canvas.paste(im, (dx, dy), im)
        frames.append(canvas)
        suffix = '' if i == 0 else f'-{i}'
        canvas.save(OUT / f'chibi-{name}{suffix}.webp', 'WEBP', quality=88, method=6)
    # Preview: A B A D A C (breath, accent, blink) on white, 2x speed steps.
    seq = [0, 1, 0, 1, 0, 3, 0, 2]
    gif = []
    for i in seq:
        bg = Image.new('RGBA', (cw, ch), 'white')
        bg.alpha_composite(frames[i])
        gif.append(bg.convert('P', palette=Image.ADAPTIVE).resize((cw // 2, ch // 2)))
    gif[0].save(WORK / f'preview-{name}.gif', save_all=True, append_images=gif[1:], duration=220, loop=0)
    strip = Image.new('RGBA', (cw * 4 // 2, ch // 2), 'white')
    for i, f in enumerate(frames):
        strip.alpha_composite(f.resize((cw // 2, ch // 2)), (i * cw // 2, 0))
    strip.convert('RGB').save(WORK / f'strip-{name}.png')
    print(name, 'scale', round(scale, 3), [feet(f)[2] for f in frames])


if __name__ == '__main__':
    for n in sys.argv[1:]:
        run(n, bust='-bust-' in n)
