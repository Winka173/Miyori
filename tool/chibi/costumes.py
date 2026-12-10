"""Costume sheets -> sprites.

`<who>-<costume>-stand`: 2x2 idle sheet, frames A-D like the base poses
(scale from frame A to the standard 770 px character height, feet locked).
`<who>-<costume>-bust`: 2x2 of smile, blink (saved as `sleep`), happy and
love, scaled to the base bust's head width and bottom-aligned.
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
W, H, FLOOR, TARGET_H, BW = 600, 850, 832, 770, 512


def cells(sheet_name):
    sheet = Image.open(WORK / f'sheet-{sheet_name}.png').convert('RGB')
    w, h = sheet.size
    out = []
    for r in range(2):
        for c in range(2):
            tmp = WORK / f'_cell-{sheet_name}-{r}{c}.png'
            sheet.crop((c * w // 2, r * h // 2, (c + 1) * w // 2, (r + 1) * h // 2)).save(tmp)
            out.append(cutout(tmp))
            tmp.unlink()
    return out


def bbox(im):
    return im.getchannel('A').point(lambda v: 255 if v > 24 else 0).getbbox()


def feet(im):
    a = np.asarray(im.getchannel('A')) > 24
    ys, xs = np.nonzero(a)
    bottom, top = ys.max(), ys.min()
    band = ys > bottom - (bottom - top) * .06
    return xs[band].mean(), bottom


def place(im, scale, cw, ch, floor):
    im = im.resize((round(im.width * scale), round(im.height * scale)), Image.LANCZOS)
    fx, fb = feet(im)
    canvas = Image.new('RGBA', (cw, ch), (0, 0, 0, 0))
    canvas.paste(im, (round(cw / 2 - fx), round(floor - 1 - fb)), im)
    return canvas


def save(im, name):
    im.save(OUT / f'chibi-{name}.webp', 'WEBP', quality=88, method=6)


def stand(who, costume):
    frames = cells(f'{who}-{costume}-stand')
    b = bbox(frames[0])
    scale = TARGET_H / (b[3] - b[1])
    if (b[2] - b[0]) * scale > W - 8:
        scale = (W - 8) / (b[2] - b[0])
    for i, f in enumerate(frames):
        save(place(f, scale, W, H, FLOOR), f'{who}-{costume}-stand' + ('' if i == 0 else f'-{i}'))


def bust(who, costume):
    faces = cells(f'{who}-{costume}-bust')
    ref = Image.open(OUT / f'chibi-{who}-bust-smile.webp').convert('RGBA')
    rb, b = bbox(ref), bbox(faces[0])
    scale = (rb[2] - rb[0]) / (b[2] - b[0])
    for mood, f in zip(['smile', 'sleep', 'happy', 'love'], faces):
        save(place(f, scale, BW, BW, BW), f'{who}-{costume}-bust-{mood}')


if __name__ == '__main__':
    for arg in sys.argv[1:]:
        who, costume = arg.split('-')
        stand(who, costume)
        bust(who, costume)
        print('done', arg)
