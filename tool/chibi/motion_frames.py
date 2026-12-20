"""Prepare and export the base characters' painted 16 fps motion sheets.

Set MIYORI_ART_WORK to the folder holding the source sheets. Generate templates
with --templates, then run batch_motion.ps1 to draw any missing sheets. Run
this script again to write previews and add --install after visual review.
"""
import argparse
from contextlib import redirect_stdout
from io import StringIO
from math import gcd
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
from PIL import Image, ImageDraw

from action_frames import OUT, WORK, box, feet, solid
from cut import cutout
from masks import build as build_masks


CHARACTERS = ('an', 'minh')
FRAME_COUNTS = {
    'walk-side': 8, 'turn': 4, 'jump': 10, 'lean-left': 6,
    'lean-right': 6, 'head-tilt': 6, 'settle': 4,
}
# Hair-to-canvas clearance along the drawn airborne arc, in sprite pixels.
# Tracking the top keeps tucked knees from flattening the travel at the apex.
# Grounded poses instead pin the lowest shoe (or toe at push-off).
JUMP_CLEARANCE = {4: 30, 5: 6, 6: 35, 7: 49}


def extract(image):
    rgba = image.convert('RGBA')
    if rgba.getchannel('A').getextrema()[0] == 0:
        return rgba
    with TemporaryDirectory() as folder:
        path = Path(folder) / 'cell.png'
        image.save(path)
        return cutout(path)


def cells(name):
    with Image.open(WORK / f'sheet9-motion-{name}.png') as sheet:
        for index in range(9):
            row, col = divmod(index, 3)
            x, y = col * sheet.width, row * sheet.height
            yield sheet.crop((x // 3, y // 3, (x + sheet.width) // 3, (y + sheet.height) // 3))


def foot_center(image):
    # Include the off-ground foot when the planted foot is off centre.
    ys, xs = np.nonzero(solid(image))
    feet_x = xs[ys >= ys.max() - (ys.max() - ys.min()) * .15]
    return (feet_x.min() + feet_x.max()) / 2


def head_center(image):
    left, top, right, bottom = box(image)
    band = image.getchannel('A').crop((left, top, right, top + round((bottom - top) * .44)))
    a, _, b, _ = band.point(lambda alpha: 255 if alpha > 24 else 0).getbbox()
    return left + (a + b) / 2


def register(name, master, pose):
    source = list(cells(name))
    if pose == 'jump':
        source.append(next(cells(f'{name}-end')))
    # A neutral drawing on the same sheet calibrates one scale across
    # the loop, so intentional rise and fall in the poses survives export.
    neutral = extract(source[-1])
    if not box(neutral):
        raise ValueError(f'{name}: missing neutral pose')
    stand_box = box(master)
    scale = (stand_box[3] - stand_box[1]) / (box(neutral)[3] - box(neutral)[1])
    _, floor = feet(master)
    for index, cell in enumerate(source[:FRAME_COUNTS[pose]], start=1):
        replacement = WORK / f'cell-motion-{name}-{index}.png'
        if replacement.exists():
            with Image.open(replacement) as edited:
                cell = edited.convert('RGBA').resize(cell.size, Image.Resampling.LANCZOS)
        drawing = extract(cell)
        bounds = box(drawing)
        if bounds is None:
            raise ValueError(f'{name}-{index}: empty cell')
        left, top, right, bottom = bounds
        if left == 0 or right == drawing.width or top == 0 or bottom == drawing.height:
            raise ValueError(f'{name}-{index}: figure touches the source cell edge')
        drawing = drawing.resize(
            (round(drawing.width * scale), round(drawing.height * scale)), Image.Resampling.LANCZOS,
        )
        left, top, right, bottom = box(drawing)
        _, sole = feet(drawing)
        # The last profile step should line up with the walk cycle. Blend
        # its registration into the planted stance on the bracing drawing.
        grounded_x = foot_center(master) - foot_center(drawing)
        profile_x = head_center(master) - head_center(drawing)
        if pose == 'walk-side' or (pose == 'settle' and index == 1):
            x = round(profile_x)
        elif pose == 'settle' and index == 2:
            x = round((profile_x + grounded_x) / 2)
        else:
            x = round(grounded_x)
        y = floor - sole
        if pose == 'jump' and index in JUMP_CLEARANCE:
            y = min(y - 5, JUMP_CLEARANCE[index] - top)
        # Leave a transparent safety margin on a drawn reach, with a tiny
        # root adjustment. A larger correction needs a replacement drawing.
        padded_x = max(6 - left, min(x, master.width - right - 6))
        if abs(padded_x - x) > 12 or y + top < 0 or y + bottom > master.height:
            raise ValueError(f'{name}-{index}: registered figure exceeds the 600x850 canvas')
        canvas = Image.new('RGBA', master.size)
        canvas.alpha_composite(drawing, (padded_x, y))
        yield canvas


def write_preview(name, frames, floor, *, fps=16, folder='review', return_to_start=False):
    review = WORK / folder
    review.mkdir(parents=True, exist_ok=True)
    # Light and dark backgrounds expose cutout fringes in the contact sheet.
    w, h = 250, 354
    columns = min(5, len(frames))
    rows = (len(frames) + columns - 1) // columns
    sheet = Image.new('RGB', (w * columns, (h + 18) * rows), '#ebe1e7')
    preview = []
    for index, frame in enumerate(frames):
        scaled = frame.resize((w, h), Image.Resampling.LANCZOS)
        row, col = divmod(index, columns)
        tile = Image.new('RGBA', (w, h), '#ffeff4' if index % 2 == 0 else '#b8a4bc')
        draw = ImageDraw.Draw(tile)
        y = round(floor * h / frame.height)
        draw.line((0, y, w, y), fill='#8a7890')
        tile.alpha_composite(scaled)
        sheet.paste(tile.convert('RGB'), (col * w, row * (h + 18)))
        ImageDraw.Draw(sheet).text((col * w + 8, row * (h + 18) + h + 2), str(index + 1), fill='#352738')
        bg = Image.new('RGBA', (w, h), '#ffeff4')
        bg.alpha_composite(scaled)
        preview.append(bg.convert('RGB'))
    sheet.save(review / f'chibi-{name}.png')
    if return_to_start:
        preview += preview[-2:0:-1]
    # GIF time is in centiseconds. Repeat the loop enough times to keep the
    # exact average cadence even when one loop has a fractional duration.
    preview *= fps // gcd(len(preview) * 100, fps)
    ticks = [(i * 100 + fps // 2) // fps for i in range(len(preview) + 1)]
    durations = [10 * (end - start) for start, end in zip(ticks, ticks[1:])]
    preview[0].save(review / f'chibi-{name}.gif', save_all=True, append_images=preview[1:],
                    duration=durations, loop=0, disposal=2)


def export(name, install, quality):
    who, pose = name.split('-', 1)
    master = Image.open(OUT / f'chibi-{who}-stand.webp').convert('RGBA')
    frames = list(register(name, master, pose))
    if install:
        encoded = []
        for index, frame in enumerate(frames, start=1):
            stem = f'chibi-{name}-{index}'
            path = OUT / f'{stem}.webp'
            frame.save(path, 'WEBP', quality=quality, method=6)
            with redirect_stdout(StringIO()):
                build_masks(stem)
            with Image.open(path) as sprite:
                encoded.append(sprite.convert('RGBA'))
        frames = encoded
    write_preview(name, frames, feet(master)[1])
    print(f'{name}: {len(frames)} frames')


def templates():
    WORK.mkdir(parents=True, exist_ok=True)
    for who in CHARACTERS:
        stand = Image.open(OUT / f'chibi-{who}-stand.webp').convert('RGBA')
        stand.save(WORK / f'master-{who}-stand.png')
        stand.thumbnail((300, 425), Image.Resampling.LANCZOS)
        sheet = Image.new('RGBA', (1020, 1530), 'white')
        for index in range(9):
            row, col = divmod(index, 3)
            sheet.alpha_composite(stand, (col * 340 + 20, row * 510 + 38))
        sheet.convert('RGB').save(WORK / f'anchor9-{who}-stand.png')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    names = [f'{who}-{pose}' for who in CHARACTERS for pose in FRAME_COUNTS]
    parser.add_argument('names', nargs='*', metavar='CHARACTER-POSE')
    parser.add_argument('--templates', action='store_true')
    parser.add_argument('--install', action='store_true')
    parser.add_argument('--quality', type=int, default=86, choices=range(101), metavar='0–100')
    args = parser.parse_args()
    if args.templates:
        templates()
    else:
        for name in args.names or names:
            if name not in names:
                parser.error(f'unknown motion {name}')
            export(name, args.install, args.quality)
