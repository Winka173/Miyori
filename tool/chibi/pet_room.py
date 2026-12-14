"""Register generated Mochi cels and measure the room's photo slots.

Run `python tool/chibi/pet_room.py WORK --output OUTPUT`. WORK contains
sources.json, the transparent cat art, and the opaque room illustration.
Each pet pose names two [source PNG, crop box] entries, its first cel's body
height at output scale, and optional per-cel lift or horizontal offsets.
Use second_body_height when an independently drawn second cel needs its own scale.
Room floor and seat anchors are measured on the 1200 x 900 background.
"""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage


ART = Path(__file__).resolve().parents[2] / 'assets/illustrations/keobong'
POSES = ('sit', 'sleep', 'happy', 'sad', 'hungry', 'purr')
PET_SIZE = 400
GROUND = PET_SIZE - 8  # Exclusive bottom edge in Pillow coordinates.
ROOM_SIZE = (1200, 900)
PHOTO_GREY = 154
RESAMPLE = Image.Resampling.LANCZOS


def crop_cel(work, source):
    name, box = source
    with Image.open(work / name) as sheet:
        cel = sheet.convert('RGBA').crop(box)
    alpha = np.asarray(cel.getchannel('A'))
    labels, count = ndimage.label(alpha >= 128, structure=np.ones((3, 3)))
    if not count:
        raise ValueError(f'No visible cat in {name}, crop {box}')

    areas = np.bincount(labels.ravel())[1:]
    body_index = int(areas.argmax())
    body = ndimage.find_objects(labels)[body_index]
    # Preserve detached hearts, tear and bowl, and drop tiny alpha specks.
    kept = np.flatnonzero(areas >= max(10, areas[body_index] * .0015)) + 1
    edges = ndimage.binary_dilation(np.isin(labels, kept), iterations=2)
    cel.putalpha(Image.fromarray(np.where(edges, alpha, 0)))
    ink = cel.getbbox()
    if ink[0] == 0 or ink[1] == 0 or ink[2] == cel.width or ink[3] == cel.height:
        raise ValueError(f'Cat artwork touches a crop edge in {name}, crop {box}')
    rows, cols = body
    center = (cols.start + cols.stop) / 2 - ink[0]
    return cel.crop(ink), center, rows.stop - rows.start


def export_pets(work, output, specs):
    output.mkdir(parents=True, exist_ok=True)
    for pose in POSES:
        spec = specs[pose]
        cels = [crop_cel(work, source) for source in spec['sources']]
        if len(cels) != 2:
            raise ValueError(f'{pose} needs two cels')
        scale = spec['body_height'] / cels[0][2]
        scales = [scale, scale]
        if 'second_body_height' in spec:
            scales[1] = spec['second_body_height'] / cels[1][2]
        lifts = spec.get('lift', [0, 0])
        offsets = spec.get('offset', [0, 0])
        placements = zip(cels, scales, lifts, offsets, strict=True)
        for index, ((cel, center, _), scale, lift, offset) in enumerate(placements):
            cel = cel.resize((round(cel.width * scale), round(cel.height * scale)), RESAMPLE)
            x = round(PET_SIZE / 2 - center * scale + offset)
            y = GROUND - lift - cel.height
            if not (0 <= x and x + cel.width <= PET_SIZE and 0 <= y < GROUND):
                raise ValueError(f'pet-{pose}-{index} would be cropped')
            sprite = Image.new('RGBA', (PET_SIZE, PET_SIZE))
            sprite.paste(cel, (x, y))
            sprite.save(output / f'pet-{pose}-{index}.webp', quality=82, method=6)


def largest_rectangle(mask):
    """Find the largest all-true axis-aligned rectangle, with exclusive edges."""
    heights = [0] * mask.shape[1] + [0]
    best = (0, 0, 0, 0)
    best_area = 0
    for y, row in enumerate(mask):
        stack = []
        for x, filled in enumerate([*row, False]):
            heights[x] = heights[x] + 1 if filled else 0
            left = x
            while stack and stack[-1][1] > heights[x]:
                left, height = stack.pop()
                area = (x - left) * height
                if area > best_area:
                    best = (left, y + 1 - height, x, y + 1)
                    best_area = area
            if not stack or stack[-1][1] < heights[x]:
                stack.append((left, heights[x]))
    return best


def grey_rectangles(mask):
    labels, _ = ndimage.label(mask)
    rectangles = []
    for label, slices in enumerate(ndimage.find_objects(labels), start=1):
        rows, cols = slices
        if min(rows.stop - rows.start, cols.stop - cols.start) < 22:
            continue
        component = labels[slices] == label
        x0, y0, x1, y1 = largest_rectangle(component)
        if (x1 - x0) * (y1 - y0) >= 1000:
            rectangles.append((cols.start + x0, rows.start + y0,
                               cols.start + x1, rows.start + y1))
    return sorted(rectangles)


def square_opening(room, rect):
    """Fit a square insert to the closest opening using the existing rim color."""
    x0, y0, x1, y1 = rect
    width, height = x1 - x0, y1 - y0
    side = min(width, height)
    if abs(width - height) > side * .1:
        raise ValueError(f'Could not find a near-square opening: {rect}')
    if width == height:
        return rect

    # Extend the painted rim by a few pixels where the source is slightly oblong.
    if width < height:
        y = y0 + (height - side) // 2
        top = room.crop((x0, y0 - 3, x1, y0 - 2)).resize((1, 1)).getpixel((0, 0))
        bottom = room.crop((x0, y1 + 2, x1, y1 + 3)).resize((1, 1)).getpixel((0, 0))
        room.paste(top, (x0, y0 - 1, x1, y))
        room.paste(bottom, (x0, y + side, x1, y1 + 1))
        return (x0, y, x1, y + side)

    x = x0 + (width - side) // 2
    left = room.crop((x0 - 3, y0, x0 - 2, y1)).resize((1, 1)).getpixel((0, 0))
    right = room.crop((x1 + 2, y0, x1 + 3, y1)).resize((1, 1)).getpixel((0, 0))
    room.paste(left, (x0 - 1, y0, x, y1))
    room.paste(right, (x + side, y0, x1 + 1, y1))
    return (x, y0, x + side, y1)


def export_room(work, output, spec):
    output.mkdir(parents=True, exist_ok=True)
    with Image.open(work / spec['source']) as generated:
        room = generated.convert('RGB').resize(ROOM_SIZE, RESAMPLE)
    # Locate each grey opening before solidifying its fill for photo compositing.
    rgb = np.asarray(room).astype(np.int16)
    neutral = (np.ptp(rgb, axis=2) <= 14) & (abs(rgb.mean(axis=2) - PHOTO_GREY) <= 24)
    source_rects = grey_rectangles(neutral)
    if len(source_rects) != 5:
        raise ValueError(f'Expected five grey openings in the source, found {source_rects}')
    aspects = [(x1 - x0) / (y1 - y0) for x0, y0, x1, y1 in source_rects]
    square = min(range(len(aspects)), key=lambda i: abs(aspects[i] - 1))
    source_rects[square] = square_opening(room, source_rects[square])
    source_rects.sort()
    for rect in source_rects:
        room.paste((PHOTO_GREY,) * 3, rect)

    # Lossless coding preserves exactly #9a9a9a, including the insert edges.
    path = output / 'room.webp'
    room.save(path, lossless=True, method=6)
    with Image.open(path) as saved:
        final_rects = grey_rectangles(np.all(np.asarray(saved) == PHOTO_GREY, axis=2))
    if final_rects != source_rects:
        raise ValueError(f'Decoded photo rectangles differ from the detected openings: {final_rects}')

    frames = [{'x': x0, 'y': y0, 'w': x1 - x0, 'h': y1 - y0}
              for x0, y0, x1, y1 in final_rects]
    layout = {'size': list(ROOM_SIZE), 'frames': frames,
              'floor': spec['floor'], 'sofa': spec['sofa']}
    (output / 'room.json').write_text(json.dumps(layout, indent=2) + '\n', encoding='utf-8')
    return layout


def stand(name):
    with Image.open(ART / f'chibi-{name}-stand.webp') as file:
        sprite = file.convert('RGBA')
    return sprite.crop(sprite.getbbox())


def review_pets(work, output):
    scale = .7
    cell_width, cell_height = 280, 284
    sheet = Image.new('RGB', (4 * cell_width + 400, 3 * cell_height), '#fff6f3')
    draw = ImageDraw.Draw(sheet)
    for i, pose in enumerate(POSES):
        row, column = divmod(i, 2)
        for index in range(2):
            x = (column * 2 + index) * cell_width
            baseline = (row + 1) * cell_height - 39
            draw.rectangle((x + 3, row * cell_height + 3, x + cell_width - 4,
                            (row + 1) * cell_height - 4), fill='#f9ece6')
            draw.line((x + 12, baseline, x + cell_width - 12, baseline), fill='#c2a59b')
            name = f'pet-{pose}-{index}'
            with Image.open(output / f'{name}.webp') as file:
                cel = file.convert('RGBA').resize((cell_width, cell_width), RESAMPLE)
            sheet.paste(cel, (x, baseline - round(GROUND * scale)), cel)
            draw.text((x + 14, baseline + 13), name, fill='#62372e')
    an = stand('an')
    an = an.resize((round(an.width * scale), round(an.height * scale)), RESAMPLE)
    baseline = sheet.height - 39
    draw.line((4 * cell_width + 10, baseline, sheet.width - 10, baseline), fill='#c2a59b')
    sheet.paste(an, (sheet.width - 200 - an.width // 2, baseline - an.height), an)
    draw.text((4 * cell_width + 14, baseline + 13), 'An (shipped stand), same scale', fill='#62372e')
    sheet.save(work / 'review-pet.png')


def review_room(work, output, layout):
    with Image.open(output / 'room.webp') as file:
        room = file.convert('RGBA')
    overlay = Image.new('RGBA', room.size)
    draw = ImageDraw.Draw(overlay)
    test_colors = ('#f19bb6', '#95c6e7', '#adcfa5', '#dfb2e7', '#f9c66e')
    for rect, color in zip(layout['frames'], test_colors, strict=True):
        room.paste(color, (rect['x'], rect['y'], rect['x'] + rect['w'], rect['y'] + rect['h']))
    top, bottom = layout['floor']['top'], layout['floor']['bottom']
    draw.rectangle((0, top, room.width - 1, bottom), fill=(130, 94, 183, 48))
    for y in (top, bottom):
        draw.line((0, y, room.width - 1, y), fill='#825eb7', width=2)
    x, y, width = (layout['sofa'][key] for key in ('x', 'y', 'w'))
    draw.line((x, y, x + width - 1, y), fill='#4a9b84', width=3)
    room.alpha_composite(overlay)
    for name, x, y in [('an', 355, top + (bottom - top) // 3),
                       ('minh', 765, bottom - 15)]:
        sprite = stand(name)
        sprite = sprite.resize((round(sprite.width * 300 / sprite.height), 300), RESAMPLE)
        room.alpha_composite(sprite, (x - sprite.width // 2, y - sprite.height))
    room.convert('RGB').save(work / 'review-room.png')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('work', type=Path)
    parser.add_argument('--output', type=Path, default=ART)
    args = parser.parse_args()
    sources = json.loads((args.work / 'sources.json').read_text(encoding='utf-8-sig'))
    export_pets(args.work, args.output / 'pet', sources['pets'])
    review_pets(args.work, args.output / 'pet')
    layout = export_room(args.work, args.output / 'room', sources['room'])
    review_room(args.work, args.output / 'room', layout)


if __name__ == '__main__':
    main()
