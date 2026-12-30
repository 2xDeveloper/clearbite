"""Draws the app icon: a violet-to-pink circle with a bite out of it and a white sparkle, on near-black.

Run: python tools/make_icon.py [output.png]   (needs Pillow; the default output is the icon in the asset catalog)
"""
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw

ICON = Path(__file__).resolve().parents[1] / "App/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
SCALE = 4  # Drawn at four times the size, then shrunk for smooth edges.
SIZE = 1024 * SCALE
VIOLET, PINK = (139, 92, 246), (236, 72, 153)


def circle(draw, x, y, radius, fill=255):
    draw.ellipse([(x - radius) * SCALE, (y - radius) * SCALE, (x + radius) * SCALE, (y + radius) * SCALE], fill=fill)


def sparkle(draw, x, y, radius, waist=0.2):
    """A four-point star. waist is how far in the sides pinch."""
    points = []
    for i in range(8):
        angle = math.pi / 2 * (i // 2) + (0 if i % 2 == 0 else math.pi / 4)
        reach = radius if i % 2 == 0 else radius * waist
        points.append(((x + reach * math.cos(angle)) * SCALE, (y - reach * math.sin(angle)) * SCALE))
    draw.polygon(points, fill=255)


def background():
    """Near-black with a faint lift at the top, so it isn't a dead square on the home screen."""
    lift = Image.new("L", (1, 256))
    for y in range(256):
        lift.putpixel((0, y), int(30 * (1 - y / 255) ** 2))
    return Image.composite(
        Image.new("RGB", (SIZE, SIZE), (40, 36, 58)), Image.new("RGB", (SIZE, SIZE), (10, 10, 15)), lift.resize((SIZE, SIZE))
    )


def gradient():
    """Violet to pink, top left to bottom right."""
    small = Image.new("RGB", (256, 256))
    for y in range(256):
        for x in range(256):
            t = min(1, (x + y) / 510)
            small.putpixel((x, y), tuple(int(a + (b - a) * t) for a, b in zip(VIOLET, PINK)))
    return small.resize((SIZE, SIZE), Image.BICUBIC)


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else ICON
    icon = background()

    # The plate: a big circle with overlapping bites taken out of its top right.
    plate = Image.new("L", (SIZE, SIZE), 0)
    draw = ImageDraw.Draw(plate)
    circle(draw, 500, 530, 330)
    for x, y, radius in [(750, 300, 118), (620, 212, 92), (822, 438, 84)]:
        circle(draw, x, y, radius, fill=0)
    icon.paste(gradient(), (0, 0), plate)

    # One big sparkle slightly left of center, and a small one next to it.
    stars = Image.new("L", (SIZE, SIZE), 0)
    draw = ImageDraw.Draw(stars)
    sparkle(draw, 455, 585, 150)
    sparkle(draw, 610, 420, 52)
    icon.paste(Image.new("RGB", (SIZE, SIZE), (255, 255, 255)), (0, 0), stars)

    icon.resize((1024, 1024), Image.LANCZOS).save(out)
    print("wrote", out)


if __name__ == "__main__":
    main()
