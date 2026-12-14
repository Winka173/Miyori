"""Cut transparent duo idle sheets into registered WebP frames.

Pass a work folder containing sheet-<scene>.png and duo-layout.json. Each sheet
is a 2×2 in A/B/C/D order, with transparent gutters. The layout maps each scene
to `head_heights`, a pair of frame A crown-to-chin measurements in source pixels
(An first, Minh second). Airborne scenes can specify `lift`, four output-pixel
offsets above the common floor. Use `--out` to stage the frames for review.
"""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage


ART = Path(__file__).resolve().parents[2] / 'assets/illustrations/keobong'
SCENES = (
    'hug', 'piggyback', 'hands', 'umbrella', 'cheekkiss', 'backtoback',
    'headpat', 'highfive', 'boba', 'blanket', 'selfie', 'dance',
)
WIDTH, HEIGHT = 900, 850
FLOOR = HEIGHT - 8
MARGIN = 8
SOLID_ALPHA = 24
# Measured from the visible crown to the underside of the chin on the stands.
STAND_HEADS = (412, 383)


def clean_cell(cell):
    rgba = np.array(cell)
    alpha = rgba[..., 3]
    solid = alpha > SOLID_ALPHA
    if solid[0].any() or solid[-1].any() or solid[:, 0].any() or solid[:, -1].any():
        raise ValueError('Artwork touches a cell boundary')

    # Preserve small intentional details such as raindrops and the kiss heart,
    # along with their antialiasing. Discard isolated specks and near-clear haze.
    neighbors = np.ones((3, 3), dtype=bool)
    labels, _ = ndimage.label(solid, structure=neighbors)
    count = np.bincount(labels.ravel())
    keep = (labels != 0) & (count[labels] >= 30)
    edge = ndimage.binary_dilation(keep, structure=neighbors, iterations=2)
    rgba[~edge | (alpha <= 5)] = 0
    cleaned = Image.fromarray(rgba)
    bounds = cleaned.getbbox()
    if bounds is None:
        raise ValueError('Cell has no visible artwork')
    return cleaned.crop(bounds)


def gutter(occupied):
    # Generated sheets can drift a few pixels from their nominal midpoint.
    mid = len(occupied) // 2
    cuts = np.flatnonzero(~(occupied[:-1] | occupied[1:])) + 1
    cuts = cuts[np.abs(cuts - mid) <= len(occupied) * .05]
    if not cuts.size:
        raise ValueError('No transparent gutter near the sheet midpoint')
    return int(cuts[np.abs(cuts - mid).argmin()])


def read_cells(path):
    with Image.open(path) as source:
        sheet = source.convert('RGBA')
    width, height = sheet.size
    solid = np.asarray(sheet.getchannel('A')) > SOLID_ALPHA
    cells = []
    try:
        center_y = gutter(solid.any(axis=1))
        for top, bottom in ((0, center_y), (center_y, height)):
            center_x = gutter(solid[top:bottom].any(axis=0))
            for left, right in ((0, center_x), (center_x, width)):
                cells.append(clean_cell(sheet.crop((left, top, right, bottom))))
    except ValueError as error:
        frame = 'ABCD'[len(cells)]
        raise ValueError(f'{path.name}, frame {frame}: {error}') from error
    return cells


def foot_center(cell):
    alpha = np.asarray(cell.getchannel('A'))
    ys, xs = np.nonzero(alpha > SOLID_ALPHA)
    band = ys >= ys.max() - cell.height * .08
    return float(xs[band].mean())


def frame_name(scene, index):
    suffix = f'-{index}' if index else ''
    return f'duo-{scene}{suffix}.webp'


def export_scene(scene, work, out, layout):
    cells = read_cells(work / f'sheet-{scene}.png')
    head_heights = layout['head_heights']
    lifts = layout.get('lift', [0] * 4)
    centers = [foot_center(cell) for cell in cells]
    left = max(centers)
    right = max(cell.width - center for cell, center in zip(cells, centers))

    # One scale and horizontal root for the whole loop. Caps allow for a
    # tilted pose or tall prop without cropping any frame to hit a head size.
    head_scale = np.mean([
        target / source for target, source in zip(STAND_HEADS, head_heights)
    ])
    width_limit = (WIDTH - 2 * MARGIN - 2) / (left + right)
    height_limit = min(
        (FLOOR - lift - MARGIN) / cell.height for cell, lift in zip(cells, lifts)
    )
    scale = min(head_scale, width_limit, height_limit)
    root_x = (WIDTH + (left - right) * scale) / 2

    for index, (cell, center, lift) in enumerate(zip(cells, centers, lifts)):
        width, height = round(cell.width * scale), round(cell.height * scale)
        frame = cell.resize((width, height), Image.Resampling.LANCZOS)
        x = round(root_x - center * scale)
        y = FLOOR - lift - height
        if x < 0 or y < 0 or x + width > WIDTH or y + height > HEIGHT:
            raise ValueError(f'{scene}, frame {index} exceeds the export canvas')
        canvas = Image.new('RGBA', (WIDTH, HEIGHT))
        canvas.alpha_composite(frame, (x, y))
        canvas.save(out / frame_name(scene, index), 'WEBP', quality=90, method=6)

    heads = [round(height * scale) for height in head_heights]
    print(f'{scene}: {scale:.3f}x, frame A heads {heads[0]}/{heads[1]} px')


def review_sheet(path, out):
    scenes = [scene for scene in SCENES if all(
        (out / frame_name(scene, i)).is_file() for i in range(4)
    )]
    # Every frame and reference is displayed at the same 40% zoom.
    zoom = .4
    width, height = round(WIDTH * zoom), round(HEIGHT * zoom)
    gutter, label_height = 12, 24
    row_height = height + label_height + gutter
    sheet = Image.new('RGB', (4 * width + 5 * gutter, (1 + len(scenes)) * row_height + gutter), '#eee6e7')
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.load_default()

    def tile(image_path, label, col, row):
        x = gutter + col * (width + gutter)
        y = gutter + row * row_height
        draw.text((x + 3, y + 2), label, fill='#432930', font=font)
        y += label_height
        draw.rectangle((x, y, x + width - 1, y + height - 1), fill='#f7f2f4')
        floor = y + round(FLOOR * zoom)
        draw.line((x, floor, x + width - 1, floor), fill='#e7dade')
        with Image.open(image_path) as image:
            rgba = image.convert('RGBA')
        scaled = rgba.resize((round(rgba.width * zoom), round(rgba.height * zoom)), Image.Resampling.LANCZOS)
        sheet.paste(scaled, (x + (width - scaled.width) // 2, y), scaled)

    tile(ART / 'chibi-an-stand.webp', 'An · shipped stand', 0, 0)
    tile(ART / 'chibi-minh-stand.webp', 'Minh · shipped stand', 1, 0)
    for row, scene in enumerate(scenes, start=1):
        for index, letter in enumerate('ABCD'):
            tile(out / frame_name(scene, index), f'{scene} · {letter}', index, row)
    sheet.save(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--work', required=True, type=Path)
    parser.add_argument('--out', type=Path, default=ART / 'duo')
    parser.add_argument('scenes', nargs='*', metavar='scene')
    args = parser.parse_args()
    scenes = args.scenes or SCENES
    if set(scenes) - set(SCENES):
        parser.error('unknown scene; use one of ' + ', '.join(SCENES))

    layout = json.loads((args.work / 'duo-layout.json').read_text(encoding='utf-8'))
    args.out.mkdir(parents=True, exist_ok=True)
    for scene in scenes:
        export_scene(scene, args.work, args.out, layout[scene])
    review_sheet(args.work / 'review-duo.png', args.out)


if __name__ == '__main__':
    main()
