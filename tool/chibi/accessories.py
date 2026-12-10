"""Slice the 3x3 accessory sheets into trimmed webp files + aspect table.

White regions enclosed by the item (glasses lenses, the holes of a lei or a
halo) are cleared too when they are large; small white highlights stay.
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

sys.path.insert(0, str(Path(__file__).parent))
from cut import cutout  # noqa: E402

OUT = ROOT / 'assets/illustrations/keobong/wardrobe'
DART = ROOT / 'lib/ui/wardrobe_data.dart'
SHEETS = {
    'acc-hats1': ['beanie', 'bucket', 'beret', 'cap', 'sunhat', 'crown', 'flowercrown', 'bunny', 'cat'],
    'acc-hats2': ['bear', 'santa', 'witch', 'party', 'chef', 'gradcap', 'headphones', 'bow', 'tiara'],
    'acc-hats3': ['frog', 'strawberry', 'halo', 'horns', 'sprout', 'sunflower', 'pearlberet', 'sailor', 'chick'],
    'acc-face': ['roundglasses', 'squareglasses', 'heartshades', 'starshades', 'aviators', 'nerdglasses', 'cateye', 'cheekhearts', 'mask'],
    'acc-neck': ['scarf', 'stripescarf', 'bowtie', 'pearls', 'heartnecklace', 'bandana', 'lei', 'collarbow', 'bell'],
    'acc-world': [None, 'kanzashi', 'hibiscus', 'tam', 'fez', 'chullo', 'alpine', 'paperflowers', 'boater'],
    'acc-outing': [None, None, 'earmuffs', 'rainhat', 'cowboy', 'trapper', 'bandanaband', None,
                   'goggleshead'],
    # Front-view bands; they replace the ring-shaped first drafts above.
    'acc-bands': ['nonla', 'sweatband', 'headlamp', 'visor', 'aliceband', 'earwarmer', 'sheeptowel',
                  'pearlband', 'silkscarf'],
    # None: drawn but not shipped (the veil hid the face).
    'acc-hats4': ['nightcap', None, 'pirate', 'tophat', 'sleepmaskup', 'laurel', 'unicorn', 'antlers', 'panda'],
    'acc-face2': ['skigoggles', 'snorkel', 'retroshades', 'sportshades', 'masquerade', 'pixelshades',
                  'rainbowpaint', 'nosebandage', 'starstickers'],
    'acc-face3': ['sleepmask', 'moustache', 'clownnose', 'freckles', 'whiskers', 'sparkles', 'blush', 'bandaids',
                  'vrheadset'],
    'acc-neck2': ['camera', 'lanyard', 'medal', 'shells', 'jade', 'marigold', 'tartanscarf', 'binoculars', 'towel'],
    'acc-neck3': ['stethoscope', 'necktie', 'boa', 'whistle', 'corsage', 'pawpendant', 'xmasscarf', 'clover',
                  'starpendant'],
}
# Items whose enclosed white is see-through, not paint.
HOLES = {'roundglasses', 'squareglasses', 'nerdglasses', 'cateye', 'halo', 'lei', 'pearls',
         'heartnecklace', 'bunny', 'cat', 'bear', 'horns', 'headphones', 'flowercrown', 'tiara',
         'bell', 'scarf', 'stripescarf', 'bandana',
         'sweatband', 'earmuffs', 'headlamp', 'goggleshead', 'skigoggles', 'masquerade', 'camera',
         'lanyard', 'medal', 'shells', 'jade', 'marigold', 'tartanscarf', 'binoculars', 'laurel',
         'stethoscope', 'boa', 'whistle', 'pawpendant', 'xmasscarf', 'clover', 'starpendant',
         'antlers', 'panda'}


# Cheek pairs: Codex draws the two halves too close together. Re-space them
# so the centres sit `ratio` piece-widths apart; wardrobe.dart then scales the
# item so the centres land on the cheeks (k = 0.6 * (ratio + 1) / ratio).
SPREAD = {'cheekhearts': 2.8, 'rainbowpaint': 2.8, 'starstickers': 2.8, 'blush': 2.4}


def spread(im, ratio):
    a = np.asarray(im.getchannel('A')) > 24
    cols = np.nonzero(a.any(axis=0))[0]
    gaps = np.diff(cols)
    cut = cols[np.argmax(gaps)] + 1  # widest empty run between the halves
    halves = []
    for x0, x1 in ((cols[0], cut), (cut, cols[-1] + 1)):
        piece = im.crop((x0, 0, x1, im.height))
        halves.append(piece.crop(piece.getchannel('A').getbbox()))
    wp = max(h.width for h in halves)
    hp = max(h.height for h in halves)
    out = Image.new('RGBA', (round(wp * (ratio + 1)), hp), (0, 0, 0, 0))
    for cx, h in zip((wp / 2, wp / 2 + wp * ratio), halves):
        out.alpha_composite(h, (round(cx - h.width / 2), (hp - h.height) // 2))
    return out


def clear_holes(im):
    arr = np.asarray(im).copy()
    rgb = arr[..., :3].astype(np.float32)
    white = (rgb.min(axis=2) > 236) & (arr[..., 3] > 0)
    lab, n = ndimage.label(white)
    if not n:
        return im
    area = (arr[..., 3] > 24).sum()
    sizes = ndimage.sum(white, lab, range(1, n + 1))
    big = np.isin(lab, [i + 1 for i, s in enumerate(sizes) if s > area * .012])
    # Soft edge: fade the ring around each cleared hole.
    ring = ndimage.binary_dilation(big, iterations=2) & ~big
    a = arr[..., 3].astype(np.float32)
    a[big] = 0
    light = rgb.min(axis=2)
    a[ring] = np.minimum(a[ring], np.clip((255 - light[ring]) * 4, 0, 255))
    arr[..., 3] = a.astype(np.uint8)
    return Image.fromarray(arr, 'RGBA')


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    aspects = {}
    for sheet, ids in SHEETS.items():
        im = Image.open(WORK / f'sheet-{sheet}.png').convert('RGB')
        w, h = im.size
        for i, item in enumerate(ids):
            if item is None:
                continue
            r, c = divmod(i, 3)
            cell = im.crop((c * w // 3, r * h // 3, (c + 1) * w // 3, (r + 1) * h // 3))
            tmp = WORK / f'_cell-{item}.png'
            cell.save(tmp)
            part = cutout(tmp)
            tmp.unlink()
            if item in HOLES:
                part = clear_holes(part)
            box = part.getchannel('A').point(lambda v: 255 if v > 24 else 0).getbbox()
            if box is None:
                # Tiny marks (freckles) fall below cutout()'s speck filter:
                # take alpha straight from how far each pixel is from white.
                rgb = np.asarray(cell).astype(np.float32)
                a = np.clip((255 - rgb.min(axis=2) - 12) * 4, 0, 255).astype(np.uint8)
                part = Image.fromarray(np.dstack([np.asarray(cell), a]), 'RGBA')
                box = part.getchannel('A').point(lambda v: 255 if v > 24 else 0).getbbox()
            part = part.crop((box[0] - 3, box[1] - 3, box[2] + 3, box[3] + 3))
            if item in SPREAD:
                part = spread(part, SPREAD[item])
            scale = min(1.0, 360 / max(part.size))
            part = part.resize((round(part.width * scale), round(part.height * scale)), Image.LANCZOS)
            part.save(OUT / f'acc-{item}.webp', 'WEBP', quality=88, method=6)
            aspects[item] = part.width / part.height
    lines = [
        '// Generated by the chibi wardrobe pipeline (accessories.py). Do not edit.',
        '//',
        '// Width / height of each accessory image in',
        '// assets/illustrations/keobong/wardrobe/.',
        'const wearAspects = <String, double>{',
        *[f"  '{k}': {v:.3f}," for k, v in aspects.items()],
        '};',
    ]
    DART.write_text('\n'.join(lines) + '\n', encoding='utf-8')
    # Review sheet on a checkerboard so holes show.
    cell = 160
    ids = [i for ids in SHEETS.values() for i in ids if i]
    sheet = Image.new('RGB', (cell * 9, cell * ((len(ids) + 8) // 9)), 'white')
    for k, item in enumerate(ids):
        bg = Image.new('RGBA', (cell, cell), (255, 214, 226, 255))
        for y in range(0, cell, 20):
            for x in range((y // 20 % 2) * 20, cell, 40):
                bg.paste((205, 232, 255, 255), (x, y, x + 20, y + 20))
        part = Image.open(OUT / f'acc-{item}.webp').convert('RGBA')
        part.thumbnail((cell - 12, cell - 12))
        bg.alpha_composite(part, ((cell - part.width) // 2, (cell - part.height) // 2))
        sheet.paste(bg.convert('RGB'), ((k % 9) * cell, (k // 9) * cell))
    sheet.save(WORK / 'acc-review.png')
    print(len(aspects), 'accessories')


if __name__ == '__main__':
    main()
