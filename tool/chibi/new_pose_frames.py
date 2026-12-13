"""Prepare tiled pose templates and register 2x2 idle sheets for review.

Input and output stay in MIYORI_ART_WORK. The reviewed exports can then be
installed without running a cutter over the already shipped sprites.
"""
import argparse

from PIL import Image, ImageDraw

from cut import WORK, bbox, cutout

WIDTH, HEIGHT = 600, 850
SIZE = (WIDTH, HEIGHT)
FLOORS = {'an': 830, 'minh': 831}


def flatten(sprite):
    white = Image.new('RGBA', sprite.size, 'white')
    white.alpha_composite(sprite)
    return white.convert('RGB')


def register(sprite, scale, center, floor):
    left, top, right, bottom = bbox(sprite)
    # Leave room for antialiasing beyond the bounds used for registration.
    sprite = sprite.crop((left - 4, top - 4, right + 4, bottom + 4))
    sprite = sprite.resize(tuple(round(n * scale) for n in sprite.size), Image.Resampling.LANCZOS)
    left, top, right, bottom = bbox(sprite)
    x = round(center - (left + right - 1) / 2)
    y = floor + 1 - bottom
    if x + left < 1 or x + right >= WIDTH or y + top < 1:
        raise ValueError('Registration would clip artwork')
    canvas = Image.new('RGBA', SIZE)
    canvas.alpha_composite(sprite, (x, y))
    return canvas


def prepare(name, target_height):
    sprite = cutout(WORK / f'raw-{name}.png')
    left, top, right, bottom = bbox(sprite)
    scale = min(target_height / (bottom - top), (WIDTH - 20) / (right - left))
    who = name.split('-', 1)[0]
    master = register(sprite, scale, (WIDTH - 1) / 2, FLOORS[who])
    master.save(WORK / f'cut-{name}.png')
    white = flatten(master)
    white.save(WORK / f'master-{name}.png')
    template = Image.new('RGB', (2 * WIDTH, 2 * HEIGHT), 'white')
    for i in range(4):
        template.paste(white, (i % 2 * WIDTH, i // 2 * HEIGHT))
    template.save(WORK / f'anchor-{name}.png')


def cells(name):
    with Image.open(WORK / f'sheet-{name}.png') as sheet:
        for i in range(4):
            x, y = i % 2, i // 2
            cell = sheet.crop((x * sheet.width // 2, y * sheet.height // 2,
                               (x + 1) * sheet.width // 2, (y + 1) * sheet.height // 2))
            path = WORK / f'cell-{name}-{i}.png'
            cell.save(path)
            yield cutout(path)


def export(name):
    frames = list(cells(name))
    who = name.split('-', 1)[0]
    master = Image.open(WORK / f'cut-{name}.png').convert('RGBA')
    _, top, _, bottom = bbox(master)
    _, cell_top, _, cell_bottom = bbox(frames[0])
    scale = (bottom - top) / (cell_bottom - cell_top)
    widths = [bbox(f)[2] - bbox(f)[0] for f in frames]
    scale = min(scale, (WIDTH - 12) / max(widths))
    frames = [master, *(register(f, scale, (WIDTH - 1) / 2, FLOORS[who]) for f in frames[1:])]
    output = WORK / 'frames'
    output.mkdir(exist_ok=True)
    for i, frame in enumerate(frames):
        suffix = f'-{i}' if i else ''
        frame.save(output / f'chibi-{name}{suffix}.webp', quality=90, method=4)


def review(who, names):
    output = WORK / 'frames'
    reference = Image.open(WORK / f'master-{who}-stand.png')
    tile_width, tile_height = 180, 255
    label_height = 22
    row_height = tile_height + label_height
    sheet = Image.new('RGB', (tile_width * 5, row_height * len(names)), 'white')
    draw = ImageDraw.Draw(sheet)
    for row, name in enumerate(names):
        top = row * row_height
        for i in range(5):
            x = i * tile_width
            suffix = f'-{i - 1}' if i > 1 else ''
            art = reference if i == 0 else flatten(Image.open(output / f'chibi-{name}{suffix}.webp'))
            sheet.paste(art.resize((tile_width, tile_height), Image.Resampling.LANCZOS), (x, top + label_height))
            draw.text((x + 6, top + 4), 'Shipped stand' if i == 0 else f'{name}{suffix}', fill='#56383b')
        floor = top + label_height + round((FLOORS[who] + 1) * tile_height / HEIGHT)
        draw.line((0, floor, sheet.width - 1, floor), fill='#ded0d0')
    sheet.save(WORK / f'review-{who}-poses.png')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('step', choices=('prepare', 'export', 'review'))
    parser.add_argument('names', nargs='+')
    parser.add_argument('--height', type=int, default=770)
    args = parser.parse_args()
    if args.step == 'review':
        review(args.names[0].split('-', 1)[0], args.names)
    for name in args.names:
        if args.step == 'prepare':
            prepare(name, args.height)
        elif args.step == 'export':
            export(name)
