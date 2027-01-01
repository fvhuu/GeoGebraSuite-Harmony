#!/usr/bin/env python3
"""Generate HarmonyOS layered launcher icons for GeoGebraSuite-Harmony.

Outputs (1024x1024 PNG):
  AppScope/resources/base/media/background.png  - diagonal purple gradient
  AppScope/resources/base/media/foreground.png  - transparent glyph (axes + parabola + amber vertex)
  entry/src/main/resources/base/media/{background,foreground}.png
  entry/src/main/resources/base/media/startIcon.png - 512px rounded cover icon
"""
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
APP_MEDIA = ROOT / "AppScope" / "resources" / "base" / "media"
ENTRY_MEDIA = ROOT / "entry" / "src" / "main" / "resources" / "base" / "media"

SS = 2
BASE = 1024


def lerp(a, b, t):
    return a + (b - a) * t


def quad_point(p0, p1, p2, t):
    x = (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t ** 2 * p2[0]
    y = (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t ** 2 * p2[1]
    return x, y


def make_gradient(size, c0=(0x7C, 0x6D, 0xFF), c1=(0x4A, 0x3D, 0xD0)):
    img = Image.new("RGB", (size, size))
    px = img.load()
    denom = float((size - 1) * 2)
    for y in range(size):
        for x in range(size):
            t = (x + y) / denom
            px[x, y] = (
                int(lerp(c0[0], c1[0], t)),
                int(lerp(c0[1], c1[1], t)),
                int(lerp(c0[2], c1[2], t)),
            )
    return img


def render_glyph(size):
    """Transparent 1024 glyph layer using the 108-unit Android design viewport."""
    big = size * SS
    u = big / 108.0
    glyph = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glyph)

    def P(x, y):
        return x * u, y * u

    white = (255, 255, 255, 255)
    amber = (0xFF, 0xC9, 0x4D, 255)

    def thick_line(p0, p1, width_u, color=white):
        x0, y0 = P(*p0)
        x1, y1 = P(*p1)
        w = max(2, int(round(width_u * u)))
        gd.line([(x0, y0), (x1, y1)], fill=color, width=w)
        r = w / 2.0
        gd.ellipse([x0 - r, y0 - r, x0 + r, y0 + r], fill=color)
        gd.ellipse([x1 - r, y1 - r, x1 + r, y1 + r], fill=color)

    thick_line((27, 72), (81, 72), 2.4)
    thick_line((54, 86), (54, 24), 2.4)

    def arrow(points):
        gd.polygon([P(*p) for p in points], fill=white)

    arrow([(82.6, 72), (77.8, 69.4), (77.8, 74.6)])
    arrow([(54, 22.4), (51.4, 27.2), (56.6, 27.2)])

    p0, p1, p2 = (31, 76), (54, 6), (77, 76)
    steps = 120
    pts = [P(*quad_point(p0, p1, p2, i / steps)) for i in range(steps + 1)]
    pw = max(2, int(round(4.4 * u)))
    gd.line(pts, fill=white, width=pw, joint="curve")
    r = pw / 2.0
    for (x, y) in pts:
        gd.ellipse([x - r, y - r, x + r, y + r], fill=white)

    vx, vy = P(54, 41)
    vr = 3.6 * u
    gd.ellipse([vx - vr, vy - vr, vx + vr, vy + vr], fill=amber)

    return glyph.resize((size, size), Image.LANCZOS)


def rounded_cover(size):
    bg = make_gradient(size).convert("RGBA")
    bg.alpha_composite(render_glyph(size))
    mask = Image.new("L", (size, size), 0)
    md = ImageDraw.Draw(mask)
    md.rounded_rectangle([0, 0, size - 1, size - 1], radius=int(size * 0.215), fill=255)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(bg, (0, 0), mask)
    return out


def main():
    bg = make_gradient(BASE)
    fg = render_glyph(BASE)
    for media in (APP_MEDIA, ENTRY_MEDIA):
        media.mkdir(parents=True, exist_ok=True)
        bg.save(media / "background.png")
        fg.save(media / "foreground.png")
        print("wrote", media)
    rounded_cover(512).save(ENTRY_MEDIA / "startIcon.png")
    print("wrote", ENTRY_MEDIA / "startIcon.png")


if __name__ == "__main__":
    main()
