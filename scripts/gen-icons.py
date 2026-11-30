#!/usr/bin/env python3
"""Render plugins/<name>/.claude-plugin/icon.png (1024x1024 PNG) for every plugin.

Deterministic: the ICONS list below is the only input. Run on demand from the repo root
(or anywhere): python3 scripts/gen-icons.py. Exits nonzero on any failure.
"""
import io
import os
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZE = 1024
RADIUS = 180
GLYPH_BOX = 560  # the glyph's ink is scaled to fit this square
MAX_BYTES = 2 * 1024 * 1024
# First font that covers a glyph wins.
FONTS = [
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "/usr/share/fonts/truetype/noto/NotoSansSymbols-Bold.ttf",
]

# (plugin, background, glyph) — one source list for palette and glyph map.
ICONS = [
    ("ak-core", "#4E5FA8", "❖"),        # ❖
    ("ak-guard", "#B0484F", "⛨"),       # ⛨
    ("ak-git", "#C2742E", "⎇"),         # ⎇
    ("ak-quality", "#3E9468", "✓"),     # ✓
    ("ak-discipline", "#7D55A8", "✦"),  # ✦
    ("ak-team", "#3487A0", None),       # person silhouettes, drawn (no installed mono font has 👥)
    ("ak-spec", "#A8893B", "§"),        # §
    ("ak-startup", "#B5527F", "↗"),     # ↗
]


def covers(font, glyph):
    # A missing glyph renders .notdef (a box), so a non-empty mask alone proves nothing.
    mask = font.getmask(glyph)
    return mask.getbbox() is not None and bytes(mask) != bytes(font.getmask("￿"))


def pick_font(glyph):
    for path in FONTS:
        if os.path.exists(path) and covers(ImageFont.truetype(path, 600), glyph):
            return path
    sys.exit(f"no font in {FONTS} covers U+{ord(glyph):04X}")


def shade(hex_color, f):
    """Mix a #rrggbb color toward white (f>0) or black (f<0)."""
    r, g, b = (int(hex_color[i:i + 2], 16) for i in (1, 3, 5))
    if f >= 0:
        return tuple(round(c + (255 - c) * f) for c in (r, g, b))
    return tuple(round(c * (1 + f)) for c in (r, g, b))


def glyph_mask(s, glyph):
    path = pick_font(glyph)
    x0, y0, x1, y1 = ImageFont.truetype(path, 600).getbbox(glyph)
    font = ImageFont.truetype(path, round(600 * GLYPH_BOX * 2 / max(x1 - x0, y1 - y0)))
    m = Image.new("L", (s, s), 0)
    d = ImageDraw.Draw(m)
    x0, y0, x1, y1 = d.textbbox((0, 0), glyph, font=font)
    d.text(((s - x0 - x1) / 2, (s - y0 - y1) / 2), glyph, font=font, fill=255)
    return m


def team_mask(s):
    """Three overlapping person silhouettes; the front one is outlined by erasure."""
    m = Image.new("L", (s, s), 0)
    d = ImageDraw.Draw(m)
    u = s / 1024

    def bust(cx, cy, r, fill=255):
        d.ellipse((cx - r, cy - 2.75 * r, cx + r, cy - 0.75 * r), fill=fill)
        d.pieslice((cx - 1.85 * r, cy - 1.15 * r, cx + 1.85 * r, cy + 2.4 * r), 180, 360, fill=fill)

    for sx in (-1, 1):
        bust((512 + sx * 212) * u, 610 * u, 96 * u)
    bust(512 * u, 700 * u, 150 * u, 0)    # erase a gap around the front person
    bust(512 * u, 700 * u, 122 * u, 255)  # front person
    return m


def render(bg, glyph):
    # Drawn at 2x and LANCZOS-downscaled for clean antialiased edges.
    s = SIZE * 2

    # Vertical gradient background, masked to the rounded square.
    top, bot = shade(bg, 0.20), shade(bg, -0.25)
    grad = Image.new("RGB", (1, s))
    for y in range(s):
        t = y / (s - 1)
        grad.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bot)))
    mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, s - 1, s - 1), RADIUS * 2, fill=255)
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    img.paste(grad.resize((s, s)), (0, 0), mask)

    # Top highlight that fades smoothly to nothing by 55% height (no visible band edge).
    fade = Image.new("L", (1, s), 0)
    for y in range(round(s * 0.55)):
        fade.putpixel((0, y), round(54 * (1 - y / (s * 0.55)) ** 2))
    sheen = Image.new("RGBA", (s, s), (255, 255, 255, 0))
    sheen.putalpha(Image.composite(fade.resize((s, s)), Image.new("L", (s, s), 0), mask))
    img = Image.alpha_composite(img, sheen)

    # Mark (font glyph or drawn silhouettes) with a soft drop shadow; both fit inside the mask.
    mark = team_mask(s) if glyph is None else glyph_mask(s, glyph)
    shadow = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    shadow.paste((0, 0, 0, 115), (0, s // 56), mark)
    img = Image.alpha_composite(img, shadow.filter(ImageFilter.GaussianBlur(s // 72)))
    white = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    white.paste((255, 255, 255, 255), (0, 0), mark)
    img = Image.alpha_composite(img, white)

    return img.resize((SIZE, SIZE), Image.LANCZOS)


def main():
    if len({bg for _, bg, _ in ICONS}) != len(ICONS):
        sys.exit("palette colors must be distinct")
    # Render and check all icons in memory first: a failure leaves every icon.png untouched.
    # Output is byte-identical across reruns only on the same machine (font/Pillow versions).
    pngs = []
    for name, bg, glyph in ICONS:
        out = os.path.join(ROOT, "plugins", name, ".claude-plugin", "icon.png")
        if not os.path.isdir(os.path.dirname(out)):
            sys.exit(f"missing plugin dir: {os.path.dirname(out)}")
        buf = io.BytesIO()
        render(bg, glyph).save(buf, "PNG", optimize=True)
        data = buf.getvalue()
        with Image.open(io.BytesIO(data)) as check:
            if check.format != "PNG" or check.size != (SIZE, SIZE):
                sys.exit(f"{out}: got {check.format} {check.size}, want PNG {SIZE}x{SIZE}")
        if len(data) >= MAX_BYTES:
            sys.exit(f"{out}: {len(data)} bytes, must be < {MAX_BYTES}")
        pngs.append((out, data))
    for out, data in pngs:
        with open(out + ".tmp", "wb") as f:
            f.write(data)
        os.replace(out + ".tmp", out)
        print(f"{out}: ok ({len(data)} bytes)")


if __name__ == "__main__":
    main()
