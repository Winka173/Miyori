"""Cut Codex chibi renders out of their white background and export webp.

Background = pixels close to the border colour that are connected to the
image border (flood fill), so white highlights inside the outline stay.
Edge pixels get a soft alpha from their distance to the background colour.
"""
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



def cutout(path: Path) -> Image.Image:
    rgb = np.asarray(Image.open(path).convert('RGB')).astype(np.float32)
    h, w, _ = rgb.shape
    border = np.concatenate([rgb[0], rgb[-1], rgb[:, 0], rgb[:, -1]])
    bg = np.median(border, axis=0)
    dist = np.sqrt(((rgb - bg) ** 2).sum(axis=2))
    near = dist < 38
    labels, _ = ndimage.label(near)
    edge_labels = np.unique(
        np.concatenate([labels[0], labels[-1], labels[:, 0], labels[:, -1]])
    )
    edge_labels = edge_labels[edge_labels != 0]
    background = np.isin(labels, edge_labels)
    # Grow the background one pixel and give the ring a soft alpha.
    grown = ndimage.binary_dilation(background, iterations=2)
    ring = grown & ~background
    alpha = np.where(background, 0.0, 1.0)
    soft = np.clip((dist - 10) / 70, 0, 1)
    alpha = np.where(ring, np.minimum(alpha, soft), alpha)
    # Un-premultiply the white fringe out of edge pixels.
    a = np.clip(alpha, 1e-3, 1)[..., None]
    colour = np.clip((rgb - bg * (1 - a)) / a, 0, 255)
    colour = np.where(alpha[..., None] > 0, colour, 0)
    out = np.dstack([colour, alpha * 255]).astype(np.uint8)
    # Drop tiny specks not attached to the character.
    solid = alpha > .5
    lab, n = ndimage.label(solid)
    if n > 1:
        sizes = ndimage.sum(solid, lab, range(1, n + 1))
        keep = np.isin(lab, [i + 1 for i, s in enumerate(sizes) if s > 400])
        keep = ndimage.binary_dilation(keep, iterations=3)
        out[..., 3] = np.where(keep, out[..., 3], 0)
    return Image.fromarray(out, 'RGBA')


def bbox(im: Image.Image):
    return im.getchannel('A').point(lambda v: 255 if v > 24 else 0).getbbox()


if __name__ == '__main__':
    for name in sys.argv[1:]:
        im = cutout(WORK / f'raw-{name}.png')
        im.save(WORK / f'cut-{name}.png')
        print(name, im.size, bbox(im))
