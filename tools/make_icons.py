#!/usr/bin/env python3
"""Generate AppIcon (1024) + Login logo (72/144/216) PNGs into the asset catalog.
Drawing mirrors static/favicon.svg of the web app (64-unit grid).
Needs Pillow:  pip3 install pillow
"""
from pathlib import Path
from PIL import Image, ImageDraw

BG = (0x17, 0x35, 0x2c)
RING = (0xd9, 0xb8, 0x81)
LINE = (0xf4, 0xea, 0xd8)
DOT = (0xc9, 0xa2, 0x67)


def draw_mark(size, rounded=False, ss=4):
    S = size * ss
    k = S / 64.0
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if rounded:
        d.rounded_rectangle((0, 0, S - 1, S - 1), radius=15 * k, fill=BG + (255,))
    else:
        d.rectangle((0, 0, S, S), fill=BG + (255,))
    # gold ring at 65% opacity
    cx, cy, r = 32 * k, 32 * k, 24 * k
    ring = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(ring).ellipse((cx - r, cy - r, cx + r, cy + r),
                                 outline=RING + (255,), width=max(1, int(round(1.6 * k))))
    ring.putalpha(ring.getchannel("A").point(lambda a: int(a * 0.65)))
    img = Image.alpha_composite(img, ring)
    d = ImageDraw.Draw(img)
    # three ruled lines with round caps
    w = int(round(3.2 * k))
    rr = w / 2.0 + 0.6 * k
    for (x1, y1, x2, y2) in [(21, 21, 43, 21), (21, 32, 39, 32), (21, 43, 34, 43)]:
        d.line((x1 * k, y1 * k, x2 * k, y2 * k), fill=LINE + (255,), width=w)
        for (x, y) in ((x1, y1), (x2, y2)):
            d.ellipse((x * k - rr, y * k - rr, x * k + rr, y * k + rr), fill=LINE + (255,))
    # gold dot
    dr = 5 * k
    d.ellipse((44 * k - dr, 43 * k - dr, 44 * k + dr, 43 * k + dr), fill=DOT + (255,))
    return img.resize((size, size), Image.LANCZOS)


def main():
    root = Path(__file__).resolve().parent.parent
    assets = root / "Shiguang" / "Assets.xcassets"
    appicon = assets / "AppIcon.appiconset"
    logo = assets / "Logo.imageset"
    appicon.mkdir(parents=True, exist_ok=True)
    logo.mkdir(parents=True, exist_ok=True)

    icon = draw_mark(1024, rounded=False, ss=2).convert("RGB")
    icon.save(appicon / "icon-1024.png", optimize=True)
    for name, px in [("logo.png", 72), ("logo@2x.png", 144), ("logo@3x.png", 216)]:
        draw_mark(px, rounded=True, ss=4).save(logo / name, optimize=True)
    print("icons written:", appicon / "icon-1024.png", logo)


if __name__ == "__main__":
    main()
