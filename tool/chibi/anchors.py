"""Head and neck anchors for every chibi sprite frame -> lib/ui/chibi_anchors.dart.

Face = the largest skin component (from the `-skin` mask alpha) in the upper
part of the sprite. Per sprite we store, in sprite pixels:
  [faceX, faceY, faceW, faceH, top, angle, chinY]
faceX/faceY is the face-box centre, top the highest opaque pixel above the
face (hair top), chinY the bottom of the face box and angle the head tilt in
radians relative to the pose's frame A (clockwise positive), found by
matching the rotated frame-A face mask.
"""
import json
import math
import re
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[2]
# Raw Codex sheets, cut cells and review images (not committed).
WORK = Path(os.environ.get('MIYORI_ART_WORK', ROOT / 'build' / 'chibi-art'))
WORK.mkdir(parents=True, exist_ok=True)

ASSETS = ROOT / 'assets/illustrations/keobong'
DART = ROOT / 'lib/ui/chibi_anchors.dart'
WALK = re.compile(r'chibi-(an|minh)-[a-z0-9]+-walk-[1-6]$')
BASE_MOTION = re.compile(
    r'chibi-(an|minh)-(walk-side-(1[0-2]|[1-9])|turn-[1-7]|jump-(1[0-4]|[1-9])|'
    r'(lean-left|lean-right|head-tilt)-[1-9]|settle-[1-6])$'
)
MOTION = re.compile(
    r'chibi-(an|minh)-[a-z0-9]+-'
    r'((walk|run)-[1-6]|(sit|sit-upward|sit-knees|wave|peek|carry|brake|heart-hands|hang)-[12]|nap|'
    r'((back|front)-walk|turn|stretch-yawn|jog-heart|skip-hop|jump-land|tiptoe|trip|climb)-[1-4]|'
    r'(blow-kiss|catch-heart|tab-peek-(left|right)|slide)-[1-3])$'
)


def face(name):
    base = np.asarray(Image.open(ASSETS / f'{name}.webp').convert('RGBA'))
    skin = np.asarray(Image.open(ASSETS / f'{name}-skin.webp').convert('RGBA'))[..., 3] > 100
    h = skin.shape[0]
    bust = '-bust-' in name
    limit = h if bust else int(h * .66)
    skin[limit:] = False
    # Eyes, mouth, blush and outlines cut the face skin into pieces: bridge
    # them, fill the holes, then keep the biggest blob.
    k = max(3, round(skin.shape[1] * .018))
    ball = ndimage.generate_binary_structure(2, 1)
    skin = np.pad(skin, k + 2)
    skin = ndimage.binary_closing(skin, ball, iterations=k)[k + 2:-k - 2, k + 2:-k - 2]
    skin = ndimage.binary_fill_holes(skin)
    lab, n = ndimage.label(skin)
    sizes = ndimage.sum(skin, lab, range(1, n + 1))
    comp = lab == (int(np.argmax(sizes)) + 1)
    # The chin is the first row below the widest one where the skin narrows
    # to the neck.
    widths = comp.sum(axis=1)
    widest = int(np.argmax(widths))
    narrow = np.nonzero(widths[widest:] < widths[widest] * .62)[0]
    if narrow.size:
        comp[widest + int(narrow[0]):] = False
    ys, xs = np.nonzero(comp)
    x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
    alpha = base[..., 3] > 60
    cx = (x0 + x1) / 2
    outfit_file = ASSETS / f'{name}-outfit.webp'
    if outfit_file.exists():
        # Neck items hang from the collar: the highest outfit pixel next to
        # the neck, which is steadier than the chin curve.
        outfit = np.asarray(Image.open(outfit_file).convert('RGBA'))[..., 3] > 100
        band = outfit[:, int(cx - (x1 - x0) * .3): int(cx + (x1 - x0) * .3)]
        rows = np.nonzero(band.any(axis=1))[0]
        if rows.size:
            y1 = min(int(rows.min()), h - 1)
    cols = alpha[:, int(cx - (x1 - x0) * .3): int(cx + (x1 - x0) * .3)]
    top = int(np.nonzero(cols.any(axis=1))[0].min())
    return comp, dict(x=float(cx), y=float((y0 + y1) / 2), w=float(x1 - x0), h=float(y1 - y0), top=float(top), chin=float(y1))


def gray(name):
    im = Image.open(ASSETS / f'{name}.webp').convert('RGBA')
    bg = Image.new('RGBA', im.size, 'white')
    bg.alpha_composite(im)
    return np.asarray(bg.convert('L')).astype(np.float32) / 255


def match(ref_name, ref, name):
    """Find the stand pose's head (box from `ref`) in another full sprite.

    Normalised cross-correlation over translation for rotations of -12..12
    degrees; returns the moved anchor dict.
    """
    from scipy.signal import fftconvolve
    src, dst = gray(ref_name), gray(name)
    x0 = int(ref['x'] - ref['w'] * .62)
    x1 = int(ref['x'] + ref['w'] * .62)
    y0 = int(ref['top'])
    y1 = int(ref['chin'])
    tpl0 = src[y0:y1, x0:x1]
    best = (-2, 0, 0, 0)
    for deg in np.arange(-12, 12.5, 1.5):
        tpl = ndimage.rotate(tpl0, -deg, reshape=False, order=1, mode='nearest')
        t = tpl - tpl.mean()
        tn = np.sqrt((t ** 2).sum())
        corr = fftconvolve(dst - dst.mean(), t[::-1, ::-1], mode='valid')
        ones = np.ones_like(t)
        d2 = fftconvolve((dst - dst.mean()) ** 2, ones, mode='valid')
        d1 = fftconvolve(dst - dst.mean(), ones, mode='valid')
        var = np.maximum(d2 - d1 ** 2 / t.size, 1e-6)
        ncc = corr / (np.sqrt(var) * tn)
        iy, ix = np.unravel_index(int(np.argmax(ncc)), ncc.shape)
        if ncc[iy, ix] > best[0]:
            best = (float(ncc[iy, ix]), iy - y0, ix - x0, deg)
    _, dy, dx, deg = best
    return dict(
        x=ref['x'] + dx, y=ref['y'] + dy, w=ref['w'], h=ref['h'],
        top=ref['top'] + dy, chin=ref['chin'] + dy, angle=math.radians(deg),
    )


def tilt(ref, cur):
    """Angle (radians) that best rotates the frame-A face onto this one."""
    ry, rx = ndimage.center_of_mass(ref)
    cy, cx = ndimage.center_of_mass(cur)
    best, err = 0.0, 1e18
    for deg in np.arange(-12, 12.5, 1):
        rot = ndimage.rotate(ref.astype(np.float32), -deg, reshape=False, order=1) > .5
        oy, ox = ndimage.center_of_mass(rot)
        shifted = ndimage.shift(rot.astype(np.float32), (cy - oy, cx - ox), order=1) > .5
        e = np.logical_xor(shifted, cur).sum()
        if e < err:
            best, err = deg, e
    return math.radians(best)


def motion_anchor(name):
    """Use the painted face or rear silhouette for non-standing frames."""
    base = Image.open(ASSETS / f'{name}.webp').convert('RGBA')
    if ('-back-walk-' in name
            or (name.endswith('-turn-4') and not BASE_MOTION.fullmatch(name))
            or (name.endswith(('-turn-6', '-turn-7')) and BASE_MOTION.fullmatch(name))):
        # The skin components are the hands and neck. Fit hats and hair
        # accessories to the upper silhouette of the head instead.
        alpha = base.getchannel('A')
        _, top, _, floor = alpha.getbbox()
        chin = top + round((floor - top) * .53)
        left, _, right, _ = alpha.crop((0, top, base.width, chin)).getbbox()
        return dict(x=(left + right) / 2, y=(top + chin) / 2,
                    w=(right - left) * .7, h=chin - top, top=top, angle=0, chin=chin)
    skin = np.asarray(Image.open(ASSETS / f'{name}-skin.webp').convert('RGBA'))[..., 3]
    labels, count = ndimage.label(skin > 100)
    sizes = np.bincount(labels.ravel(), minlength=count + 1)
    ys, xs = np.where(labels == 1 + np.argmax(sizes[1:]))
    x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
    alpha = base.getchannel('A')
    if any(f'-{pose}-' in name for pose in ('stretch-yawn', 'jump-land', 'hang', 'jump')):
        # Raised hands may reach above the ears. Measure the hair in a
        # face-centred strip so they cannot shift or enlarge a hat.
        pad = round((x1 - x0) * .3)
        start = max(0, x0 - pad)
        head = alpha.crop((start, 0, min(base.width, x1 + pad), y1 + 1))
        left, top, right, _ = head.getbbox()
        left += start
        right += start
    else:
        head = alpha.crop((0, 0, base.width, y1 + 1))
        left, top, right, _ = head.getbbox()
    w = (right - left) * .7
    x = (left + right + x0 + x1) / 4
    return dict(x=x, y=(y0 + y1) / 2, w=w, h=y1 - y0, top=top, angle=0, chin=y1)


def painted_motion_anchor(name, neutral_faces):
    anchor = motion_anchor(name)
    if any(f'-{pose}-' in name for pose in ('lean-left', 'lean-right', 'head-tilt')):
        neutral = f'{name.rsplit("-", 1)[0]}-1'
        if name != neutral:
            if neutral not in neutral_faces:
                neutral_faces[neutral] = face(neutral)[1]
            anchor['angle'] = match(neutral, neutral_faces[neutral], name)['angle']
    return anchor


def dart_entry(key, a):
    vals = [a['x'], a['y'], a['w'], a['h'], a['top'], a['angle'], a['chin']]
    return f"  '{key}': [{', '.join(f'{v:.1f}' if i != 5 else f'{v:.3f}' for i, v in enumerate(vals))}],"


def main():
    names = sorted(
        p.stem for p in ASSETS.glob('chibi-*.webp')
        if not p.stem.endswith(('-skin', '-outfit'))
        and (ASSETS / f'{p.stem}-skin.webp').exists()
    )
    neutral_faces = {}
    if sys.argv[1:] in (['--walk-only'], ['--motion-only'], ['--base-motion-only']):
        mode = sys.argv[1]
        def selected(name):
            if mode == '--walk-only':
                return WALK.fullmatch(name)
            return BASE_MOTION.fullmatch(name) or (mode == '--motion-only' and MOTION.fullmatch(name))

        header, _, current = DART.read_text(encoding='utf-8').partition('{\n')
        entries = {
            match[1]: match[0]
            for match in re.finditer(r"^  '([^']+)': \[.*?\],$", current, re.M | re.S)
            if not selected('chibi-' + match[1])
        }
        motion = [name for name in names if selected(name)]
        for name in motion:
            key = name.removeprefix('chibi-')
            entries[key] = dart_entry(key, painted_motion_anchor(name, neutral_faces))
        DART.write_text(header + '{\n' + '\n'.join(entries[key] for key in sorted(entries)) + '\n};\n', encoding='utf-8')
        print(len(motion), 'motion anchors')
        return
    out = {}
    refs = {}
    stands = {}
    for name in names:
        if MOTION.fullmatch(name) or BASE_MOTION.fullmatch(name):
            out[name.removeprefix('chibi-')] = painted_motion_anchor(name, neutral_faces)
            continue
        root = re.sub(r'-[123]$', '', name)
        if '-bust-' not in name:
            # Full body: hands touch the face in some poses, so locate the
            # head by matching the standing pose's head (same costume).
            # Every pose and costume shares the base standing head.
            stand = re.sub(r'^chibi-(an|minh)-.*$', r'chibi-\1-stand', root)
            if stand not in stands:
                stands[stand] = face(stand)[1]
            if name == stand:
                a = dict(stands[stand], angle=0.0)
            else:
                a = match(stand, stands[stand], name)
            out[name.removeprefix('chibi-')] = a
            continue
        comp, a = face(name)
        if root == name:
            refs[root] = comp
            a['angle'] = 0.0
        else:
            if root not in refs:
                refs[root] = face(root)[0]
            a['angle'] = tilt(refs[root], comp)
        out[name.removeprefix('chibi-')] = a
    (WORK / 'anchors.json').write_text(json.dumps(out, indent=1))
    lines = [
        '// Generated by the chibi wardrobe pipeline (anchors.py). Do not edit.',
        '//',
        '// Sprite pixels per frame: [faceX, faceY, faceW, faceH, top, angle,',
        '// chinY]; angle is the head tilt in radians against frame A.',
        'const chibiAnchors = <String, List<double>>{',
    ]
    for k, a in out.items():
        lines.append(dart_entry(k, a))
    lines.append('};')
    DART.write_text('\n'.join(lines) + '\n', encoding='utf-8')
    print(len(out), 'anchors')
    # Debug overlay of frame A sprites.
    roots = [n for n in names if not re.search(r'-[123]$', n)]
    cell = 200
    sheet = Image.new('RGB', (cell * 8, cell * ((len(roots) + 7) // 8)), 'white')
    for i, n in enumerate(roots):
        im = Image.open(ASSETS / f'{n}.webp').convert('RGBA')
        bg = Image.new('RGBA', im.size, 'white')
        bg.alpha_composite(im)
        d = ImageDraw.Draw(bg)
        a = out[n.removeprefix('chibi-')]
        d.rectangle([a['x'] - a['w'] / 2, a['y'] - a['h'] / 2, a['x'] + a['w'] / 2, a['y'] + a['h'] / 2], outline='blue', width=3)
        d.line([a['x'] - 60, a['top'], a['x'] + 60, a['top']], fill='red', width=4)
        d.line([a['x'] - 60, a['chin'], a['x'] + 60, a['chin']], fill='green', width=4)
        bg.thumbnail((cell, cell))
        sheet.paste(bg.convert('RGB'), ((i % 8) * cell, (i // 8) * cell))
    sheet.save(WORK / 'anchors.png')


if __name__ == '__main__':
    main()
