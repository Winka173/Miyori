"""Render Miyori's two lantern sprites into platform launcher assets."""
from pathlib import Path
from PIL import Image, ImageDraw
import json
import math
import random

ROOT = Path(__file__).resolve().parents[1]
SIZE = 1024
INK = (57, 28, 46)
PAPER = (255, 248, 236)
MOON = (255, 206, 173)
PETAL = (244, 191, 211)

def scene(size=SIZE):
    image = Image.new("RGB", (size, size))
    pixels = image.load()
    for y in range(size):
        for x in range(size):
            t = (x + 2 * y) / (3 * size)
            glimmer = math.exp(-11 * ((x / size - .74) ** 2 + (y / size - .29) ** 2))
            pixels[x, y] = (
                int(42 + 62 * t + 42 * glimmer),
                int(18 + 24 * t + 18 * glimmer),
                int(37 + 33 * t + 21 * glimmer),
            )
    draw = ImageDraw.Draw(image)
    def point(x, y):
        return x * size, y * size
    def oval(box, fill=None, outline=None, width=1):
        draw.ellipse(tuple(round(v * size) for v in box), fill=fill, outline=outline, width=width)
    randomizer = random.Random(110)
    for _ in range(115):
        x, y = randomizer.uniform(.06, .94), randomizer.uniform(.06, .88)
        r = randomizer.uniform(.001, .0035)
        oval((x-r,y-r,x+r,y+r), (137,113,161))
    oval((.56,.19,.84,.42), outline=(146,106,129), width=max(1,size//510))
    oval((.643,.23,.766,.353), MOON)
    draw.polygon([point(0,.82),point(.22,.76),point(.53,.75),point(.79,.69),point(1,.73),
                  point(1,1),point(0,1)], fill=(72,35,61))
    draw.polygon([point(0,.91),point(.25,.84),point(.53,.83),point(.78,.87),point(1,.84),
                  point(1,1),point(0,1)], fill=(94,44,68))
    def sprite(x, y, s, coat):
        def bubble(a,b,c,d,color):
            oval((x+a*s,y+b*s,x+c*s,y+d*s), color)
        bubble(-.45,.30,.47,.51,(62,49,83))
        bubble(-.25,-.49,-.08,-.04,coat)
        bubble(.05,-.51,.21,-.05,coat)
        bubble(-.43,-.32,.43,.39,coat)
        bubble(-.13,-.059,-.053,.016,INK)
        bubble(.056,-.059,.133,.016,INK)
        bubble(-.28,.038,-.145,.097,(235,147,154))
        bubble(.15,.038,.285,.097,(235,147,154))
        draw.arc(tuple(round(v*size) for v in (x-.059*s,y-.027*s,x+.059*s,y+.097*s)),
                 8,175,fill=INK,width=max(1,int(size*s*.013)))
    sprite(.423,.595,.45,PETAL)
    sprite(.688,.667,.34,MOON)
    return image

icon = scene()
assets = ROOT/"assets"/"brand"
assets.mkdir(parents=True,exist_ok=True)
icon.save(assets/"miyori-icon.png", optimize=True)
android = ROOT/"android/app/src/main/res"
for folder, size in {"mdpi":48,"hdpi":72,"xhdpi":96,"xxhdpi":144,"xxxhdpi":192}.items():
    icon.resize((size,size),Image.Resampling.LANCZOS).save(android/f"mipmap-{folder}/ic_launcher.png")
ios = ROOT/"ios/Runner/Assets.xcassets/AppIcon.appiconset"
contents = json.loads((ios/"Contents.json").read_text(encoding="utf-8"))
for image in contents["images"]:
    size = round(float(image["size"].split("x")[0]) * int(image["scale"][0]))
    icon.resize((size,size),Image.Resampling.LANCZOS).save(ios/image["filename"],optimize=True)

launch = ROOT/"ios/Runner/Assets.xcassets/LaunchImage.imageset"
for filename, size in [("LaunchImage.png", 104),("LaunchImage@2x.png", 208),("LaunchImage@3x.png", 312)]:
    if (launch/filename).exists():
        icon.resize((size,size),Image.Resampling.LANCZOS).save(launch/filename,optimize=True)
(android/"drawable-nodpi").mkdir(exist_ok=True)
icon.resize((208,208),Image.Resampling.LANCZOS).save(android/"drawable-nodpi/miyori_launch.png",optimize=True)

