"""Slice a 3x3 Codex action sheet (`sheet9-<name>.png`) into 12 fps frames.

All nine sheet frames become `chibi-<name>-4.webp` ... `-12.webp` (after
the 2x2 idle frames -1..-3). Sheet frame 1 is used too, not the shipped
master: Codex redraws the master slightly differently, and mixing the two
makes the loop pop once per cycle.
All frames share one scale, matched to the shipped `chibi-<name>.webp` so
the action plays at the same size as the idle loop. Full-body frames are
placed by their feet (airborne frames keep the sheet's own height above the
ground line); busts sit on the bottom edge. Writes `preview9-<name>.gif`.

    py -3 tool/chibi/action_frames.py an-wave minh-bust-love ...
"""
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
WORK = Path(os.environ.get('MIYORI_ART_WORK', ROOT / 'build' / 'chibi-art'))
sys.path.insert(0, str(Path(__file__).parent))
from cut import cutout  # noqa: E402

OUT = ROOT / 'assets/illustrations/keobong'
FIRST = 4  # file suffix of sheet frame 2


def solid(im):
    return np.asarray(im.getchannel('A')) > 24


def box(im):
    return im.getchannel('A').point(lambda v: 255 if v > 24 else 0).getbbox()


def feet(im):
    ys, xs = np.nonzero(solid(im))
    top, bottom = ys.min(), ys.max()
    band = ys > bottom - (bottom - top) * .06
    return xs[band].mean(), bottom


def cells(name):
    sheet = Image.open(WORK / f'sheet9-{name}.png').convert('RGB')
    w, h = sheet.size
    out = []
    for i in range(9):
        r, c = divmod(i, 3)
        tmp = WORK / f'_cell9-{name}-{i}.png'
        sheet.crop((c * w // 3, r * h // 3, (c + 1) * w // 3, (r + 1) * h // 3)).save(tmp)
        out.append(cutout(tmp))
        tmp.unlink()
    return out


def run(name):
    bust = '-bust-' in name
    base = Image.open(OUT / f'chibi-{name}.webp').convert('RGBA')
    frames = cells(name)
    b0, bb = box(frames[0]), box(base)
    # Same width (busts) or height (full body) as the shipped master.
    scale = (bb[2] - bb[0]) / (b0[2] - b0[0]) if bust else (bb[3] - bb[1]) / (b0[3] - b0[1])
    fx0, fy0 = feet(frames[0])
    bfx, bfy = feet(base)
    cx0 = (b0[0] + b0[2]) / 2
    bcx = (bb[0] + bb[2]) / 2
    written = []
    for i, f in enumerate(frames):
        im = f.resize((round(f.width * scale), round(f.height * scale)), Image.LANCZOS)
        canvas = Image.new('RGBA', base.size, (0, 0, 0, 0))
        if bust:
            # Bottom edge on the canvas bottom; centre by the bust's box.
            ib = box(im)
            x = bcx - (ib[0] + ib[2]) / 2
            y = base.height - ib[3]
        else:
            fx, fy = feet(im)
            # Feet of this cell relative to frame 1's feet, in sheet pixels.
            _, sy = feet(f)
            lift = (fy0 - sy) * scale if sy < fy0 - 6 else 0  # airborne
            # Frame 1 itself defines the ground line.
            x = bfx - fx
            y = bfy - fy - lift
        canvas.alpha_composite(im, (round(x), round(y)))
        canvas.save(OUT / f'chibi-{name}-{FIRST + i}.webp', 'WEBP', quality=88, method=6)
        written.append(canvas)
    preview = []
    for im in written:
        bg = Image.new('RGBA', im.size, (255, 240, 245, 255))
        bg.alpha_composite(im)
        preview.append(bg.convert('RGB').resize((im.width // 2, im.height // 2)))
    preview[0].save(WORK / f'preview9-{name}.gif', save_all=True, append_images=preview[1:],
                    duration=83, loop=0)
    print('done', name)


if __name__ == '__main__':
    for n in sys.argv[1:]:
        run(n)
