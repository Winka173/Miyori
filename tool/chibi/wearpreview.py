import os
"""Compose accessories on sprites with the same maths as placeWear()."""
import json, math, re, sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
# Raw Codex sheets, cut cells and review images (not committed).
WORK = Path(os.environ.get('MIYORI_ART_WORK', ROOT / 'build' / 'chibi-art'))
WORK.mkdir(parents=True, exist_ok=True)
A = ROOT / 'assets/illustrations/keobong'
src = (ROOT / 'lib/ui/wardrobe.dart').read_text(encoding='utf-8')
anchors = json.loads((WORK / 'anchors.json').read_text())
wears = {}
for m in re.finditer(r"Wear\(\s*'(\w+)',\s*'[^']*',\s*WearSlot\.(\w+),([^)]*)\)", src):
    wid, slot, rest = m.groups()
    def num(k, d):
        mm = re.search(rf'\b{k}: (-?[\d.]+)', rest); return float(mm.group(1)) if mm else d
    ref = 'top' if 'ref: _hat' in rest else re.search(r'ref: WearRef\.(\w+)', rest).group(1)
    wears[wid] = dict(slot=slot, ref=ref, k=num('k', 1.2), dy=num('dy', 0), ay=num('ay', 1))
def put(canvas, sprite, wid):
    a = anchors[sprite]; w = wears[wid]
    img = Image.open(A / 'wardrobe' / f'acc-{wid}.webp').convert('RGBA')
    ww = w['k'] * a['w']; hh = ww / (img.width / img.height)
    y = {'top': a['top'], 'face': a['y'], 'chin': a['chin']}[w['ref']] + w['dy'] * a['h']
    left, top = a['x'] - ww / 2, y - w['ay'] * hh
    img = img.resize((max(1, round(ww)), max(1, round(hh))), Image.LANCZOS)
    ang = 0 if w['slot'] == 'neck' else a['angle']
    if ang:
        # rotate around the face centre: pad a layer the size of the canvas
        layer = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
        layer.alpha_composite(img, (round(left), round(top)))
        layer = layer.rotate(-math.degrees(ang), center=(a['x'], a['y']), resample=Image.BICUBIC)
        canvas.alpha_composite(layer)
    else:
        canvas.alpha_composite(img, (round(left), round(top)))
def render(sprite, items):
    base = Image.open(A / f'chibi-{sprite}.webp').convert('RGBA')
    c = Image.new('RGBA', (base.width + 200, base.height + 200), (0, 0, 0, 0))
    c.alpha_composite(base, (100, 100))
    a = dict(anchors[sprite]); 
    for k in ('x', 'y', 'top', 'chin'): a[k] += 100
    anchors['_'] = a
    for wid in items: put(c, '_', wid)
    bg = Image.new('RGBA', c.size, (255, 240, 245, 255)); bg.alpha_composite(c)
    return bg.convert('RGB')
if __name__ == '__main__':
    sprites = sys.argv[1].split(',')
    sets = [s.split('+') for s in sys.argv[2].split(',')]
    cell = 220
    out = Image.new('RGB', (cell * len(sets), cell * len(sprites)), 'white')
    for r, sp in enumerate(sprites):
        for c, items in enumerate(sets):
            im = render(sp, [i for i in items if i]); im.thumbnail((cell, cell))
            out.paste(im, (c * cell, r * cell))
    out.save(WORK / sys.argv[3])
