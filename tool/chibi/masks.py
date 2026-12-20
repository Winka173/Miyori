"""Build recolour masks for each sprite.

For every sprite we write `<name>-skin.webp` and `<name>-outfit.webp`:
RGB = shading relative to the painted base tone (white = base, darker =
shade), alpha = how much the pixel belongs to that region. The app multiplies
the user's chosen colour into the mask and paints it over the sprite.
"""
import colorsys
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[2]
# Raw Codex sheets, cut cells and review images (not committed).
WORK = Path(os.environ.get('MIYORI_ART_WORK', ROOT / 'build' / 'chibi-art'))
WORK.mkdir(parents=True, exist_ok=True)

DIR = ROOT / 'assets/illustrations/keobong'


def hsv(arr):
    rgb = arr[..., :3] / 255.0
    mx = rgb.max(axis=2)
    mn = rgb.min(axis=2)
    d = mx - mn
    h = np.zeros_like(mx)
    m = d > 1e-6
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    idx = m & (mx == r)
    h[idx] = ((g - b)[idx] / d[idx]) % 6
    idx = m & (mx == g)
    h[idx] = (b - r)[idx] / d[idx] + 2
    idx = m & (mx == b)
    h[idx] = (r - g)[idx] / d[idx] + 4
    h = h * 60
    s = np.where(mx > 0, d / np.maximum(mx, 1e-6), 0)
    return h, s, mx


def region(arr, who, kind):
    h, s, v = hsv(arr)
    a = arr[..., 3] / 255.0
    height = arr.shape[0]
    rows = np.arange(height)[:, None] / height
    if kind == 'skin':
        m = (h >= 12) & (h <= 38) & (s >= .08) & (s <= .42) & (v >= .82)
    elif who == 'an':
        m = (h >= 195) & (h <= 225) & (s >= .18) & (s <= .5) & (v >= .82)
    else:
        m = ((h >= 330) | (h <= 8)) & (s >= .14) & (s <= .45) & (v >= .86)
    m &= a > .5
    return m, rows


def build(name, *, source=None, quality=80, airborne=None):
    who = 'minh' if '-minh-' in name else 'an'
    bust = '-bust-' in name
    im = source if source is not None else Image.open(DIR / f'{name}.webp').convert('RGBA')
    arr = np.asarray(im).astype(np.float32)
    for kind in ['skin', 'outfit']:
        m, rows = region(arr, who, kind)
        if kind == 'skin' and name in {f'chibi-{who}-turn-{i}' for i in (6, 7)}:
            # Rear hair highlights can have the same colour as the face.
            # The visible ear, neck and limbs are below this band.
            m &= rows > .35
        if kind == 'outfit' and who == 'minh' and not bust:
            # Keep blush, the hair clip and the camera out of the dress.
            # In the airborne base drawings the sleeves rise above the
            # standing cutoff. Keep those sleeves in the outfit mask.
            raised = (name in {f'chibi-minh-jump-{i}' for i in range(4, 8)}
                      if airborne is None else airborne)
            m &= rows > (.40 if raised else .48)
            if '-camera' in name:
                # The pink camera sits on the chest: drop the pink blob
                # that the hands wrap around (the most central component).
                lab0, n0 = ndimage.label(m)
                if n0:
                    cx = arr.shape[1] / 2
                    best, score = 0, 1e9
                    for i in range(1, n0 + 1):
                        ys, xs = np.nonzero(lab0 == i)
                        if len(xs) < 200:
                            continue
                        d = abs(xs.mean() - cx) + abs(ys.mean() / arr.shape[0] - .55) * 600
                        if ys.mean() / arr.shape[0] < .62 and d < score:
                            best, score = i, d
                    if best:
                        m &= lab0 != best
        if kind == 'outfit' and who == 'minh' and bust:
            m &= rows > .72
        # Remove specks, then soften the edge by one pixel.
        m = ndimage.binary_opening(m, iterations=1)
        lab, n = ndimage.label(m)
        if n:
            sizes = ndimage.sum(m, lab, range(1, n + 1))
            keep = []
            hh, ss, vv = hsv(arr)
            hair = (hh >= 8) & (hh <= 40) & (vv >= .3) & (vv <= .78) & (ss >= .35)
            for i, sz in enumerate(sizes):
                if sz <= 60:
                    continue
                comp = lab == i + 1
                cy = np.nonzero(comp)[0].mean() / arr.shape[0]
                if kind == 'skin' and cy < (.45 if bust else .33):
                    ring = ndimage.binary_dilation(comp, iterations=4) & ~comp
                    # Hair shine: a light patch wrapped in brown hair (only
                    # in the head; legs sit between brown outlines too).
                    if sz < .12 * sizes.max() and hair[ring].mean() > .35:
                        continue
                if kind == 'outfit' and sz < .04 * sizes.max():
                    # Mouths and blush that share the dress pink.
                    continue
                keep.append(i + 1)
            m = np.isin(lab, keep)
        weight = ndimage.gaussian_filter(m.astype(np.float32), .8)
        weight = np.clip(weight * 1.6, 0, 1) * (arr[..., 3] / 255.0)
        rgb = arr[..., :3]
        if m.any():
            base = np.percentile(rgb[m], 75, axis=0)
        else:
            base = np.array([255, 255, 255], np.float32)
        lum = rgb.mean(axis=2) / max(base.mean(), 1)
        shade = np.clip(lum, 0, 1) * 255
        out = np.dstack([shade, shade, shade, weight * 255]).astype(np.uint8)
        Image.fromarray(out, 'RGBA').save(
            DIR / f'{name}-{kind}.webp', 'WEBP', quality=quality, method=6
        )
        print(name, kind, int(m.sum()), 'px base', base.round())


if __name__ == '__main__':
    names = sys.argv[1:] or sorted(
        p.stem for p in DIR.glob('chibi-*.webp')
        if not p.stem.endswith(('-skin', '-outfit'))
    )
    for name in names:
        build(name)
