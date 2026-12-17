"""Synthesizes Miyori's soft UI sounds (assets/sounds/*.wav).

Only the Python standard library is used and the noise is seeded, so the
files are reproducible: `python tool/sounds/synth.py`. 44.1 kHz, 16-bit mono,
peaks kept low (the app also plays them at volume 0.45).

- rustle:  paper unfolding (Envelope, Treasure notes, Develop)
- thud:    a soft rubber-stamp landing (Stamp)
- twinkle: three bell notes (sparkle bursts, FlipCard reveals)
- purr:    Mochi being stroked (pet.dart)
"""

import math
import random
import struct
import wave
from pathlib import Path

RATE = 44100
OUT = Path(__file__).resolve().parents[2] / "assets" / "sounds"


def write(name, samples, peak=0.55):
    top = max(1e-9, max(abs(s) for s in samples))
    scale = peak / top
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(
            b"".join(
                struct.pack("<h", int(max(-1, min(1, s * scale)) * 32767))
                for s in samples
            )
        )


def fade(samples, ms=6):
    n = int(RATE * ms / 1000)
    for i in range(min(n, len(samples))):
        samples[i] *= i / n
        samples[-1 - i] *= i / n
    return samples


def rustle():
    rng = random.Random(11)
    length = int(RATE * 0.38)
    out = [0.0] * length
    # A few crinkles: band-limited noise grains with fast attacks.
    for start_ms in (0, 40, 95, 130, 190, 260):
        start = int(RATE * start_ms / 1000)
        grain = int(RATE * rng.uniform(0.05, 0.09))
        lp = hp = 0.0
        for i in range(grain):
            if start + i >= length:
                break
            n = rng.uniform(-1, 1)
            lp += 0.35 * (n - lp)  # soften the top
            hp = lp - 0.92 * hp  # drop the rumble
            env = (1 - i / grain) ** 2 * min(1, i / 60)
            out[start + i] += hp * env * rng.uniform(0.6, 1)
    return fade(out)


def thud():
    rng = random.Random(5)
    length = int(RATE * 0.22)
    out = []
    phase = 0.0
    lp = 0.0
    for i in range(length):
        t = i / RATE
        freq = 55 + 70 * math.exp(-t * 30)
        phase += 2 * math.pi * freq / RATE
        body = math.sin(phase) * math.exp(-t * 22)
        lp += 0.2 * (rng.uniform(-1, 1) - lp)
        click = lp * math.exp(-t * 160) * 0.8
        out.append(body + click)
    return fade(out, 3)


def twinkle():
    length = int(RATE * 0.62)
    out = [0.0] * length
    for k, (freq, start_ms) in enumerate(
        ((1318.5, 0), (1661.2, 70), (1975.5, 140))
    ):
        start = int(RATE * start_ms / 1000)
        for i in range(length - start):
            t = i / RATE
            env = math.exp(-t * (9 + k * 2)) * min(1, i / 40)
            s = math.sin(2 * math.pi * freq * t)
            s += 0.3 * math.sin(2 * math.pi * freq * 2.76 * t) * math.exp(-t * 20)
            out[start + i] += s * env * (0.9 - 0.15 * k)
    return fade(out)


def purr():
    rng = random.Random(3)
    length = int(RATE * 0.95)
    out = []
    lp = 0.0
    for i in range(length):
        t = i / RATE
        # ~24 Hz flutter over a low hum and soft breathy noise.
        flutter = 0.55 + 0.45 * math.sin(2 * math.pi * 24 * t) ** 2
        lp += 0.04 * (rng.uniform(-1, 1) - lp)
        hum = math.sin(2 * math.pi * 92 * t) * 0.5 + math.sin(2 * math.pi * 184 * t) * 0.2
        breath = 0.5 + 0.5 * math.sin(math.pi * t / 0.95)
        out.append((hum + lp * 3) * flutter * breath)
    return fade(out, 30)


if __name__ == "__main__":
    write("rustle", rustle(), peak=0.45)
    write("thud", thud(), peak=0.6)
    write("twinkle", twinkle(), peak=0.4)
    write("purr", purr(), peak=0.45)
    print("wrote rustle, thud, twinkle, purr")
