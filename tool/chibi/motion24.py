"""Export the painted 24 fps pack from MI-MOTION-1 keyframes and Codex sheets.

Use MIYORI_ART_WORK for the archive (mi-motion1-webp) and sheet24 PNGs.
Run without --install for a preview. The archive is read-only.
"""
import argparse
from contextlib import redirect_stdout
from io import StringIO

import numpy as np
from PIL import Image

from motion_frames import (
    CHARACTERS, OUT, WORK, box, extract, feet, foot_center, head_center, solid, write_preview,
)
from masks import build as build_masks

ARCHIVE = WORK / 'mi-motion1-webp'
SPRITE_QUALITY = 81
MASK_QUALITY = 72
WALK_SPEED = 1.7  # Canvas widths per second, ChibiGait.speed in the app.

# Integers are MI-MOTION-1 keyframes. Strings are cells on the new sheets.
SEQUENCES = {
    'walk-side': [1, 2, 'walk-turn:1', 3, 4, 'walk-turn:2',
                  5, 6, 'walk-turn:3', 7, 8, 'walk-turn:4'],
    'turn': [1, 2, 'walk-turn:5', 3, 4, 'walk-turn:6', 'walk-turn:7'],
    'jump': [1, 2, 'jump-settle:1', 3, 4, 'jump-settle:2', 5, 6,
             'jump-settle:3', 7, 8, 'jump-settle:4', 9, 10],
    'lean-left': [1, 'leans:1', 2, 3, 4, 'leans:2', 5, 'leans:3', 6],
    'lean-right': [1, 'leans:4', 2, 3, 4, 'leans:5', 5, 'leans:6', 6],
    'head-tilt': [1, 'leans:7', 2, 3, 4, 'leans:8', 5, 'leans:9', 6],
    'settle': [1, 'jump-settle:5', 2, 3, 'jump-settle:6', 4],
}


def rgba(path):
    with Image.open(path) as source:
        return source.convert('RGBA')


def drawing(who, location, name, index):
    replacement = WORK / f'cell24-{name}-{index + 1}.png'
    if replacement.exists():
        return extract(rgba(replacement))
    sheet, number = location.split(':')
    row, col = divmod(int(number) - 1, 3)
    with Image.open(WORK / f'sheet24-{who}-{sheet}.png') as source:
        w, h = source.size
        return extract(source.crop((col * w // 3, row * h // 3,
                                    (col + 1) * w // 3, (row + 1) * h // 3)))


def register(drawn, before, after, pose, index):
    bounds = box(drawn)
    if not bounds or 0 in bounds or bounds[2] == drawn.width or bounds[3] == drawn.height:
        raise ValueError('The drawing is empty or touches the crop edge')
    previous, following = box(before), box(after)
    height = ((previous[3] - previous[1]) + (following[3] - following[1])) / 2
    scale = height / (bounds[3] - bounds[1])
    drawn = drawn.resize((round(drawn.width * scale), round(drawn.height * scale)),
                         Image.Resampling.LANCZOS)
    left, _, right, _ = box(drawn)
    center = head_center if pose == 'walk-side' else foot_center
    x = round((center(before) + center(after)) / 2 - center(drawn))
    # Both airborne in-betweens keep the interpolated sole height. For
    # grounded art, the adjacent keyframes share the standing floor.
    y = round((feet(before)[1] + feet(after)[1]) / 2 - feet(drawn)[1])
    # The full rear turn is grounded and centred like the neutral keyframe.
    if pose == 'turn' and index >= 5:
        x = round(foot_center(after) - foot_center(drawn))
    x = max(3 - left, min(x, before.width - right - 3))
    frame = Image.new('RGBA', before.size)
    frame.alpha_composite(drawn, (x, y))
    return frame


def shift(frame, dx):
    shifted = Image.new('RGBA', frame.size)
    shifted.alpha_composite(frame, (dx, 0))
    return shifted


def register_contact(frames):
    """Pin the supporting sole in world X as the widget travels at 24 fps."""
    origin = 0
    for i, frame in enumerate(frames):
        step = i % 6
        _, floor = feet(frame)
        _, xs = np.where(solid(frame)[floor - 12:floor + 1])
        if step <= 1 and any(xs > frame.width / 2):
            # The new leading step plants to the right of the back toe.
            xs = xs[xs > frame.width / 2]
        contact = np.median(xs)
        if step == 0:
            origin = contact
        dx = round(origin - contact - step * frame.width * WALK_SPEED / 24)
        left, _, right, _ = box(frame)
        dx = max(3 - left, min(dx, frame.width - right - 3))
        yield shift(frame, dx), dx


def export(who, pose, install):
    name = f'{who}-{pose}'
    stem = f'chibi-{name}'
    sequence = SEQUENCES[pose]
    keys = {n: rgba(ARCHIVE / f'{stem}-{n}.webp') for n in sequence if isinstance(n, int)}
    floor = feet(rgba(OUT / f'chibi-{who}-stand.webp'))[1]
    frames = []
    for i, cell in enumerate(sequence):
        if isinstance(cell, int):
            frame = keys[cell]
        else:
            before = next(c for c in reversed(sequence[:i]) if isinstance(c, int))
            after = next((c for c in sequence[i + 1:] if isinstance(c, int)),
                         1 if pose == 'walk-side' else before)
            try:
                frame = register(drawing(who, cell, name, i), keys[before], keys[after], pose, i)
            except ValueError as error:
                raise ValueError(f'{name}-{i + 1}: {error}') from error
        frames.append(frame)
    if pose == 'walk-side':
        frames, offsets = zip(*register_contact(frames))
    else:
        offsets = [0] * len(frames)

    if install:
        encoded = []
        for i, (cell, frame) in enumerate(zip(sequence, frames), start=1):
            path = OUT / f'{stem}-{i}.webp'
            frame.save(path, 'WEBP', quality=SPRITE_QUALITY, method=6)
            if isinstance(cell, int):
                for mask in ('skin', 'outfit'):
                    layer = rgba(ARCHIVE / f'{stem}-{cell}-{mask}.webp')
                    if offsets[i - 1]:
                        layer = shift(layer, offsets[i - 1])
                    layer.save(
                        OUT / f'{stem}-{i}-{mask}.webp', 'WEBP', quality=MASK_QUALITY, method=6)
            else:
                with redirect_stdout(StringIO()):
                    build_masks(f'{stem}-{i}', source=frame, quality=MASK_QUALITY,
                                airborne=pose == 'jump' and 5 <= i <= 9)
            encoded.append(rgba(path))
        frames = encoded
    write_preview(name, frames, floor, fps=24, folder='review2d',
                  return_to_start=pose == 'turn')
    print(f'{name}: {len(frames)} frames')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--install', action='store_true')
    parser.add_argument('names', nargs='*', metavar='CHARACTER-POSE')
    args = parser.parse_args()
    names = [f'{who}-{pose}' for who in CHARACTERS for pose in SEQUENCES]
    for name in args.names or names:
        if name not in names:
            parser.error(f'unknown motion {name}')
        export(*name.split('-', 1), args.install)
