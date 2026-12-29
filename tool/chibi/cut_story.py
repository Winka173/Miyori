"""Cut the welcome story's paintings (drawn on one flat green) and export them.

  py -3 tool/chibi/cut_story.py <folder with raw-*.png>

The green is also taken out of closed gaps (between arms, inside the globe).
Singles keep the 600x850 canvas and foot line of the other poses, duo scenes
900x850, the cat 400x400.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

ART = Path(__file__).resolve().parents[2] / 'assets/illustrations/keobong'
# name: (file, canvas, height of the drawing, foot line)
OUT = {
    'an-morning': ('chibi-an-morning', (600, 850), None, 830),
    'an-tincan': ('chibi-an-tincan', (600, 850), None, 830),
    'an-teddy': ('chibi-an-teddy', (600, 850), None, 830),
    'minh-sleepy': ('chibi-minh-sleepy', (600, 850), None, 830),
    'minh-letter': ('chibi-minh-letter', (600, 850), None, 830),
    'minh-tincan': ('chibi-minh-tincan', (600, 850), None, 830),
    'duo-plane': ('duo/duo-plane', (900, 850), None, None),
    'duo-fort': ('duo/duo-fort', (900, 850), None, 838),
    'duo-globe': ('duo/duo-globe', (1000, 1000), None, 990),
    'pet-box': ('pet/pet-box', (400, 400), 372, 390),
    'pet-heart': ('pet/pet-heart', (400, 400), None, 390),
    'pet-nap': ('pet/pet-nap', (400, 400), None, 390),
}


def cutout(path):
    rgb = np.asarray(Image.open(path).convert('RGB')).astype(np.float32)
    edge = np.concatenate([rgb[:6].reshape(-1, 3), rgb[-6:].reshape(-1, 3)])
    bg = np.median(edge, axis=0)
    # How green a pixel is, against its strongest other channel.
    spill = rgb[..., 1] - np.maximum(rgb[..., 0], rgb[..., 2])
    full = bg[1] - max(bg[0], bg[2])
    near = np.sqrt(((rgb - bg) ** 2).sum(axis=2)) < 46
    alpha = np.where(near, 0, np.clip(1 - spill / full, 0, 1))
    # Only pixels beside the background may be see-through.
    ring = ndimage.binary_dilation(near, iterations=4)
    alpha = np.where(ring, alpha, 1)
    alpha = np.where(alpha > .97, 1, alpha)
    a = np.clip(alpha, .02, 1)[..., None]
    colour = np.clip((rgb - bg * (1 - a)) / a, 0, 255)
    # No green rim is left.
    limit = np.maximum(colour[..., 0], colour[..., 2])
    colour[..., 1] = np.where(ring, np.minimum(colour[..., 1], limit), colour[..., 1])
    solid, n = ndimage.label(alpha > .5)
    if n > 1:
        sizes = ndimage.sum(alpha > .5, solid, range(1, n + 1))
        keep = np.isin(solid, [i + 1 for i, s in enumerate(sizes) if s > 500])
        alpha = np.where(ndimage.binary_dilation(keep, iterations=3), alpha, 0)
    return Image.fromarray(np.dstack([colour, alpha * 255]).astype(np.uint8), 'RGBA')


def bbox(im):
    return im.getchannel('A').point(lambda v: 255 if v > 24 else 0).getbbox()


work = Path(sys.argv[1])
for name, (out, (w, h), tall, foot) in OUT.items():
    im = cutout(work / f'raw-{name}.png')
    im = im.crop(bbox(im))
    if tall is None:
        tall = {600: 800, 900: 830, 1000: 980, 400: 372}[w]
    k = min(tall / im.height, w * .985 / im.width)
    im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
    page = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    top = (h - im.height) // 2 if foot is None else foot - im.height
    page.alpha_composite(im, ((w - im.width) // 2, max(0, top)))
    page.save(ART / f'{out}.webp', quality=90, method=6)
    print(out, page.size, bbox(page))
