"""Composes the README's pictures from snapshots.

Run with: swift run Tallow --snapshots snapshots && python3 Tools/make_images.py
Needs Pillow.
"""
import sys
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFilter

shots, out = Path(sys.argv[1] if len(sys.argv) > 1 else "snapshots"), Path("docs/images")
BLUE, PINK, GREEN, YELLOW, LILAC = (226, 238, 251), (252, 233, 236), (228, 244, 235), (253, 246, 224), (238, 232, 250)
W = 2400


def rounded(size, radius):
    big = Image.new("L", (size[0] * 2, size[1] * 2), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, size[0] * 2 - 1, size[1] * 2 - 1), radius * 2, fill=255)
    return big.resize(size, Image.LANCZOS)


def place(canvas, name, x, y, scale=1.0, radius=22, buttons=False):
    """A window with rounded corners, a hairline edge and a soft shadow."""
    shot = Image.open(shots / f"{name}.png").convert("RGB")
    if scale != 1:
        shot = shot.resize((round(shot.width * scale), round(shot.height * scale)), Image.LANCZOS)
    if buttons:
        dots = Image.new("RGB", (400, 100), "white")
        for i, color in enumerate([(255, 95, 87), (254, 188, 46), (40, 200, 64)]):
            ImageDraw.Draw(dots).ellipse((40 + i * 92, 24, 92 + i * 92, 76), fill=color)
        dots = dots.resize((round(200 * scale), round(50 * scale)), Image.LANCZOS)
        shot.paste(dots, (round(8 * scale), round(8 * scale)))
    mask = rounded(shot.size, radius)
    shadow = Image.new("L", canvas.size, 0)
    shadow.paste(mask.point(lambda v: v * 34 // 255), (x, y + 24))
    canvas.paste((30, 40, 60), mask=shadow.filter(ImageFilter.GaussianBlur(36)))
    edge = Image.new("L", canvas.size, 0)
    grown = rounded((shot.width + 4, shot.height + 4), radius + 2)
    edge.paste(grown.point(lambda v: v * 36 // 255), (x - 2, y - 2))
    canvas.paste((30, 40, 60), mask=edge)
    canvas.paste(shot, (x, y), mask)
    return shot.size


def save(canvas, name):
    """Rounds the picture itself, so it sits well on light and dark pages."""
    canvas.putalpha(rounded(canvas.size, 40))
    canvas.save(out / name, optimize=True)


def window(name, shot, color, height=1520, scale=1.0):
    canvas = Image.new("RGB", (W, height), color)
    place(canvas, shot, (W - round(Image.open(shots / f"{shot}.png").width * scale)) // 2, 110, scale, buttons=True)
    save(canvas, name)


hero = Image.new("RGB", (W, 1560), BLUE)
place(hero, "dashboard-day", 110, 110, buttons=True)
panel = Image.open(shots / "named-light.png")
place(hero, "named-light", W - panel.width - 110, 1560 - panel.height - 110, radius=28)
save(hero, "hero.png")

window("welcome.png", "welcome", GREEN, 1380)
window("week.png", "dashboard-week", LILAC, 1580)
window("friends.png", "friends", YELLOW, 1580)

names = ["named-light", "pomodoro-light", "break-light"]
sizes = [Image.open(shots / f"{n}.png").size for n in names]
gap = (W - sum(w for w, _ in sizes)) // 4
tall = max(h for _, h in sizes)
panels = Image.new("RGB", (W, tall + 220), GREEN)
x = gap
for n, (w, h) in zip(names, sizes):
    place(panels, n, x, 110, radius=28)
    x += w + gap
save(panels, "timer.png")

pair = Image.new("RGB", (W, 1236), PINK)
for i, n in enumerate(["friend-detail", "edit-profile"]):
    shot = Image.open(shots / f"{n}.png")
    s = 1040 / shot.width
    place(pair, n, 110 + i * 1140, 110, s, radius=22)
save(pair, "profiles.png")
