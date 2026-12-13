"""Compose captioned Play screenshots (1080x1920) for Miyori, en-US and vi."""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

SP = Path(sys.argv[1])
OUT = Path(sys.argv[2])  # android/fastlane/metadata/android
FONT = Path(sys.argv[3])  # Baloo2-800.ttf

W, H = 1080, 1920
INK = (94, 51, 64)
TOP, BOTTOM = (255, 226, 236), (255, 246, 249)

SHOTS = [
    ('s1', 'Count every day|together', 'Đếm từng ngày|bên nhau'),
    ('s2', 'Feel their heartbeat|in your hand', 'Cảm nhận nhịp tim|người ấy trong tay'),
    ('s3', 'Thumb kiss, live,|from anywhere', 'Chạm ngón trực tiếp,|dù ở đâu'),
    ('s4', 'A daily question|for two', 'Mỗi ngày một câu hỏi|cho hai người'),
    ('w3', 'Widgets for your|home screen', 'Widget ngay|màn hình chính'),
    ('s6', 'Journal, voice diary|and memories', 'Nhật ký, giọng nói|và kỷ niệm'),
    ('s7', 'A private space|just for two', 'Không gian riêng|chỉ hai người'),
    ('s8', 'One Plus,|for both of you', 'Một gói Plus,|cả hai cùng dùng'),
]


def background():
    bg = Image.new('RGB', (W, H))
    draw = ImageDraw.Draw(bg)
    for y in range(H):
        t = y / H
        draw.line([(0, y), (W, y)], fill=tuple(round(a + (b - a) * t) for a, b in zip(TOP, BOTTOM)))
    return bg


def screen(name, lang):
    vi = SP / f'{name}-vi-full.png'
    im = Image.open(vi if lang == 'vi' and vi.exists() else SP / f'{name}-full.png').convert('RGB')
    if name == 'w3':
        # Widgets on the host's slate ground: swap the ground for a soft
        # lavender home-screen wallpaper.
        im = im.crop((0, 66, im.width, 1880))
        wall = Image.new('RGB', im.size)
        d = ImageDraw.Draw(wall)
        for y in range(im.height):
            t = y / im.height
            d.line([(0, y), (im.width, y)], fill=(round(214 + 20 * t), round(205 + 25 * t), 245))
        px = im.load()
        mask = Image.new('L', im.size, 0)
        mp = mask.load()
        for y in range(im.height):
            for x in range(im.width):
                r, g, b = px[x, y]
                if abs(r - 58) < 14 and abs(g - 74) < 14 and abs(b - 90) < 14:
                    mp[x, y] = 255
        im = Image.composite(wall, im, mask)
        return im
    bottom = 1880 if name == 's8' else im.height - 66
    return im.crop((0, 66, im.width, bottom))


def caption(draw, text, font_path):
    # Lines are broken by hand ("|") so Vietnamese compounds stay together.
    lines = text.split('|')
    size = 84
    while True:
        font = ImageFont.truetype(str(font_path), size)
        if all(draw.textlength(line, font=font) <= W - 120 for line in lines) or size <= 52:
            break
        size -= 4
    total = len(lines) * size * 1.12
    y = (330 - total) / 2 + 22
    for line in lines:
        w = draw.textlength(line, font=font)
        draw.text(((W - w) / 2, y), line, font=font, fill=INK)
        y += size * 1.12


def compose(name, text, lang):
    canvas = background()
    shot = screen(name, lang)
    target_h = 1500
    scale = min(target_h / shot.height, 860 / shot.width)
    shot = shot.resize((round(shot.width * scale), round(shot.height * scale)), Image.LANCZOS)
    x, y = (W - shot.width) // 2, 370
    radius = 46
    mask = Image.new('L', shot.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, shot.width - 1, shot.height - 1], radius, fill=255)
    shadow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [x - 4, y + 10, x + shot.width + 4, y + shot.height + 18], radius + 6, fill=(150, 60, 90, 70))
    shadow = shadow.filter(ImageFilter.GaussianBlur(18))
    canvas = Image.alpha_composite(canvas.convert('RGBA'), shadow)
    frame = Image.new('RGBA', (shot.width + 16, shot.height + 16), (0, 0, 0, 0))
    ImageDraw.Draw(frame).rounded_rectangle(
        [0, 0, frame.width - 1, frame.height - 1], radius + 8, fill=(255, 255, 255, 255))
    canvas.alpha_composite(frame, (x - 8, y - 8))
    canvas.paste(shot, (x, y), mask)
    caption(ImageDraw.Draw(canvas), text, FONT)
    return canvas.convert('RGB')


for lang, index in (('en-US', 1), ('vi', 2)):
    folder = OUT / lang / 'images' / 'phoneScreenshots'
    for old in folder.glob('*.png'):
        old.unlink()
    for i, shot in enumerate(SHOTS, 1):
        compose(shot[0], shot[index], lang).save(folder / f'{i:02d}.png', optimize=True)
    print(lang, len(list(folder.glob('*.png'))))
