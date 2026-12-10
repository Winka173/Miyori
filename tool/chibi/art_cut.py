"""Cut the Kẹo bông feature icons, print stickers, gifts and app icon.

Run after batch_art.ps1:
  py -3 tool/chibi/art_cut.py [icons] [stickers] [gifts] [appicon] [scene] [illus]
With no arguments every group whose sheets exist is cut.
"""
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
WORK = Path(os.environ.get('MIYORI_ART_WORK', ROOT / 'build' / 'chibi-art'))
sys.path.insert(0, str(Path(__file__).parent))
from accessories import clear_holes  # noqa: E402
from cut import cutout  # noqa: E402

ART = ROOT / 'assets/illustrations/keobong'
# Sheet cells in reading order; the ids are the file names icon-<id>.webp
# and must match featureArt in lib/ui/keobong_icons.dart.
ICONS = {
    'icons-1': ['camera', 'album', 'journal', 'galaxy', 'tree', 'capsule', 'letter', 'wish', 'calendar'],
    'icons-2': ['checkin', 'question', 'ping', 'distance', 'avatars', 'timeline', 'settings', 'date',
                'wishlist'],
    'icons-3': ['notes', 'expense', 'doodle', 'coupon', 'gift', 'lovelang', 'fortune', 'passport', 'firsts'],
    'icons-4': ['playlist', 'offline', 'unlinked', 'folder', 'bookmark', 'bell', 'mailbox', 'history',
                'compass'],
}
STICKERS = {
    'deco-1': ['heart', 'daisy', 'sparkle', 'cloud', 'rainbow', 'moon', 'bow', 'blossom', 'snowflake'],
    'deco-2': ['strawberry', 'sun', 'loveletter', 'bubbletea', 'cupcake', 'clover', 'balloons', 'chick',
               'rose'],
    'deco-3': ['star', 'leaf', 'butterfly', 'shell', 'starfish', 'mushroom', 'cherry', 'lollipop',
               'ladybug'],
}
# Empty, state and onboarding vignettes: keobong/illus/<id>.webp.
ILLUS = ['journal', 'nopartner', 'offline', 'error', 'meet', 'together', 'private']
HOLES = {'unlinked', 'balloons', 'rainbow'}
# Gift backdrops (Kẹo bông candy tones): the gift screens show the art as
# an opaque square tile with BoxFit.cover.
GIFTS = {'bouquet': ((228, 244, 221), (200, 232, 190)), 'heart': ((253, 227, 233), (247, 196, 210)),
         'teddy': ((255, 240, 196), (247, 220, 150)), 'postcard': ((225, 239, 252), (196, 222, 246))}


def cell(sheet, i):
    im = Image.open(WORK / f'sheet-{sheet}.png').convert('RGB')
    w, h = im.size
    r, c = divmod(i, 3)
    return im.crop((c * w // 3, r * h // 3, (c + 1) * w // 3, (r + 1) * h // 3))


def cut(im, name, holes=False):
    tmp = WORK / f'_cut-{name}.png'
    im.save(tmp)
    part = cutout(tmp)
    tmp.unlink()
    if holes:
        part = clear_holes(part)
    box = part.getchannel('A').point(lambda v: 255 if v > 24 else 0).getbbox()
    return part.crop(box)


def square(part, size, fill=.9):
    """Centre on a transparent square with the long side at `fill`."""
    scale = size * fill / max(part.size)
    part = part.resize((round(part.width * scale), round(part.height * scale)), Image.LANCZOS)
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.alpha_composite(part, ((size - part.width) // 2, (size - part.height) // 2))
    return out


def sheets(table, folder, prefix, size):
    dest = ART / folder
    dest.mkdir(parents=True, exist_ok=True)
    done = []
    for sheet, ids in table.items():
        if not (WORK / f'sheet-{sheet}.png').exists():
            print('missing', sheet)
            continue
        for i, item in enumerate(ids):
            part = cut(cell(sheet, i), item, item in HOLES)
            square(part, size).save(dest / f'{prefix}-{item}.webp', 'WEBP', quality=88, method=6)
            done.append(item)
    review(dest, prefix, done)
    print(len(done), prefix)


def review(dest, prefix, ids, cell_px=150):
    if not ids:
        return
    sheet = Image.new('RGB', (cell_px * 9, cell_px * ((len(ids) + 8) // 9)), 'white')
    for k, item in enumerate(ids):
        bg = Image.new('RGBA', (cell_px, cell_px), (255, 236, 242, 255))
        part = Image.open(dest / f'{prefix}-{item}.webp').convert('RGBA')
        part.thumbnail((cell_px - 10, cell_px - 10))
        bg.alpha_composite(part, ((cell_px - part.width) // 2, (cell_px - part.height) // 2))
        sheet.paste(bg.convert('RGB'), ((k % 9) * cell_px, (k // 9) * cell_px))
    sheet.save(WORK / f'{prefix}-review.png')


def gifts():
    for g in GIFTS:
        src = WORK / f'sheet-gift-{g}.png'
        if not src.exists():
            print('missing gift', g)
            continue
        part = square(cut(Image.open(src).convert('RGB'), f'gift-{g}'), 1024, .8)
        inner, outer = GIFTS[g]
        # Soft radial glow from the centre tone to the edge tone.
        yy, xx = np.mgrid[0:1024, 0:1024]
        t = np.clip(np.hypot(xx - 512, yy - 512) / 724, 0, 1)[..., None]
        bg = (np.array(inner) * (1 - t) + np.array(outer) * t).astype(np.uint8)
        tile = Image.fromarray(bg, 'RGB').convert('RGBA')
        tile.alpha_composite(part)
        tile.convert('RGB').save(ROOT / f'assets/illustrations/gift-{g}.webp', 'WEBP', quality=86,
                                 method=6)
        print('gift', g)


def appicon():
    src = WORK / 'sheet-app-icon.png'
    if not src.exists():
        print('missing app icon')
        return
    im = Image.open(src).convert('RGB').resize((1024, 1024), Image.LANCZOS)
    im.save(ART / 'app-icon.webp', 'WEBP', quality=90, method=6)
    res = ROOT / 'android/app/src/main/res'
    # Legacy square icons, plus the adaptive foreground: a 108 dp layer of
    # which launchers show only about the middle 72 dp, so the art is shrunk
    # into that zone over its own sampled pink (also the background colour).
    pink = im.getpixel((8, 512))
    for dpi, legacy in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
        im.resize((legacy, legacy), Image.LANCZOS).save(res / f'mipmap-{dpi}/ic_launcher.png')
        fg = round(legacy * 108 / 48)
        inner = round(fg * 74 / 108)
        layer = Image.new('RGB', (fg, fg), pink)
        layer.paste(im.resize((inner, inner), Image.LANCZOS), ((fg - inner) // 2, (fg - inner) // 2))
        layer.save(res / f'mipmap-{dpi}/ic_launcher_foreground.png')
    brand = res / 'values/miyori_brand.xml'
    text = brand.read_text(encoding='utf-8')
    import re
    text = re.sub(r'(<color name="miyori_icon_background">)#[0-9A-Fa-f]{6}(</color>)',
                  r'\g<1>#%02X%02X%02X\g<2>' % pink, text)
    brand.write_text(text, encoding='utf-8')
    ios = ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    for f in ios.glob('Icon-App-*.png'):
        side = Image.open(f).size[0]
        im.resize((side, side), Image.LANCZOS).save(f)
    print('app icon')


def scene():
    """Painted clouds (SkyDecor) and the flower hill strip (FlowerHill)."""
    dest = ART / 'scene'
    dest.mkdir(parents=True, exist_ok=True)
    if (WORK / 'sheet-clouds.png').exists():
        for i in range(9):
            part = cut(cell('clouds', i), f'cloud-{i + 1}')
            part.thumbnail((384, 384), Image.LANCZOS)
            part.save(dest / f'cloud-{i + 1}.webp', 'WEBP', quality=88, method=6)
        review(dest, 'cloud', [str(i + 1) for i in range(9)])
        print('clouds')
    src = WORK / 'sheet-hill.png'
    if src.exists():
        part = cut(Image.open(src).convert('RGB'), 'hill')
        part = part.resize((1170, round(part.height * 1170 / part.width)), Image.LANCZOS)
        part.save(dest / 'hill.webp', 'WEBP', quality=86, method=6)
        print('hill', part.size)


def illus():
    dest = ART / 'illus'
    dest.mkdir(parents=True, exist_ok=True)
    done = []
    for item in ILLUS:
        src = WORK / f'sheet-illus-{item}.png'
        if not src.exists():
            print('missing illus', item)
            continue
        part = cut(Image.open(src).convert('RGB'), f'illus-{item}')
        part.thumbnail((900, 900), Image.LANCZOS)
        part.save(dest / f'{item}.webp', 'WEBP', quality=86, method=6)
        done.append(item)
    print(len(done), 'illus')


def main(groups):
    groups = set(groups) or {'icons', 'stickers', 'gifts', 'appicon', 'scene', 'illus'}
    if 'icons' in groups:
        sheets(ICONS, 'icons', 'icon', 256)
    if 'stickers' in groups:
        sheets(STICKERS, 'stickers', 'sticker', 384)
    if 'gifts' in groups:
        gifts()
    if 'appicon' in groups:
        appicon()
    if 'scene' in groups:
        scene()
    if 'illus' in groups:
        illus()


if __name__ == '__main__':
    main(sys.argv[1:])
