"""Synthesizes Tallow's alarm sounds from sine waves. Usage: make_sounds.py <folder>"""
import math, random, struct, sys, wave
from pathlib import Path

RATE = 44100
random.seed(7)

def strike(buf, at, partials, level=1.0, click=0.0):
    """partials: (frequency, loudness, decay in seconds)"""
    start = int(at * RATE)
    for i in range(len(buf) - start):
        t = i / RATE
        v = sum(a * math.exp(-t / d) * math.sin(2 * math.pi * f * t) for f, a, d in partials)
        if t < 0.006:
            v += click * random.uniform(-1, 1) * (1 - t / 0.006)
        buf[start + i] += level * v * min(1, t / 0.0008)

def save(path, buf):
    peak = max(abs(v) for v in buf)
    fade = int(0.08 * RATE)
    out = [v / peak * 0.8 * min(1, (len(buf) - i) / fade) for i, v in enumerate(buf)]
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(v * 32767)) for v in out))

def blank(seconds): return [0.0] * int(seconds * RATE)

folder = Path(sys.argv[1]); folder.mkdir(parents=True, exist_ok=True)

# A nail drops, bounces and settles on a metal dish. Twice, so it isn't missed.
dish = [(1180, 1.0, .42), (1934, .7, .30), (2871, .5, .2), (4127, .35, .11), (6050, .2, .05)]
b = blank(3.4)
for base in (0.0, 1.5):
    for at, level in ((0, 1), (.21, .5), (.34, .3), (.42, .18), (.47, .1)):
        strike(b, base + at, [(f * (1 + .012 * level), a, d) for f, a, d in dish], level, .5)
save(folder / "nail.wav", b)

bell = [(784, 1.0, 1.1), (1573, .5, .7), (2360, .3, .45), (3290, .14, .25)]
b = blank(3.6)
for at in (0, .9): strike(b, at, bell)
save(folder / "bell.wav", b)

b = blank(1.6)
for at, f in ((0, 620), (.2, 620), (.4, 830), (.9, 620), (1.1, 830)):
    strike(b, at, [(f, 1, .05), (f * 2.7, .4, .022)], 1, .4)
save(folder / "woodblock.wav", b)
