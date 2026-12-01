"""Generates the ZaveDown launcher icon (legacy + adaptive) and the brand logo.

The mark is an angular, interlocking "ZD" monogram in the Flutter-logo palette
(#54C5F8 light / #01579B dark / #29B6F6 where the two letters overlap), on a
transparent background — the same construction as the in-app ZavLogo painter,
so the icon and the header logo are the same mark.

Run:  python3 tool/gen_icon.py
"""
import os

from PIL import Image, ImageDraw

LIGHT = (84, 197, 248, 255)   # #54C5F8
DARK = (1, 87, 155, 255)      # #01579B
MID = (41, 182, 246, 255)     # #29B6F6

SS = 8          # supersample factor
# Mark bounding box inside the 100-unit design space (x0, y0, x1, y1).
BB = (8, 14, 92, 86)

# --- geometry, mirrored in lib/core/anim.dart -----------------------------
Z_POLY = [(8, 14), (48, 14), (48, 29), (28, 71), (48, 71), (48, 86),
          (8, 86), (8, 71), (28, 29), (8, 29)]
D_STEM = (44, 14, 58, 86)
D_BOWL = [(58, 14), (78, 14), (92, 32), (92, 68), (78, 86), (58, 86)]
D_HOLE = [(58, 29), (74, 29), (80, 42), (80, 58), (74, 71), (58, 71)]

HERE = os.path.dirname(__file__)
RES = os.path.join(HERE, "..", "android", "app", "src", "main", "res")
BRAND = os.path.join(HERE, "..", "assets", "brand")

LEGACY = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
# Adaptive foreground canvas is 108dp; only the middle 66dp is guaranteed safe.
FOREGROUND = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}


def _masks(size, scale):
    """(z_mask, d_mask) 8-bit images; mark width fitted to `scale` of canvas."""
    n = size * SS
    unit = n * scale / (BB[2] - BB[0])            # px per design unit
    offx = (n - (BB[2] - BB[0]) * unit) / 2 - BB[0] * unit
    offy = (n - (BB[3] - BB[1]) * unit) / 2 - BB[1] * unit

    def pt(p):
        return (p[0] * unit + offx, p[1] * unit + offy)

    mz = Image.new("L", (n, n), 0)
    ImageDraw.Draw(mz).polygon([pt(p) for p in Z_POLY], fill=255)

    md = Image.new("L", (n, n), 0)
    d = ImageDraw.Draw(md)
    d.rectangle([pt((D_STEM[0], D_STEM[1])), pt((D_STEM[2], D_STEM[3]))], fill=255)
    d.polygon([pt(p) for p in D_BOWL], fill=255)
    d.polygon([pt(p) for p in D_HOLE], fill=0)
    return mz, md


def mark(size, scale):
    """The ZD mark on a transparent canvas."""
    mz, md = _masks(size, scale)
    n = size * SS
    out = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    out.paste(Image.new("RGBA", (n, n), DARK), (0, 0), md)
    out.paste(Image.new("RGBA", (n, n), LIGHT), (0, 0), mz)
    inter = Image.new("L", (n, n), 0)
    inter.paste(mz, (0, 0), md)
    out.paste(Image.new("RGBA", (n, n), MID), (0, 0), inter)
    return out.resize((size, size), Image.Resampling.LANCZOS)


def tile(size):
    """Icon with a white backing so the mark stays legible on any launcher."""
    m = mark(size, 0.78)
    bg = Image.new("RGBA", (size, size), (255, 255, 255, 255))
    return Image.alpha_composite(bg, m)


def main():
    for dens, size in LEGACY.items():
        out = os.path.join(RES, f"mipmap-{dens}")
        os.makedirs(out, exist_ok=True)
        icon = tile(size)
        icon.save(os.path.join(out, "ic_launcher.png"))
        icon.save(os.path.join(out, "ic_launcher_round.png"))

    for dens, size in FOREGROUND.items():
        out = os.path.join(RES, f"mipmap-{dens}")
        os.makedirs(out, exist_ok=True)
        # 0.45 of the 108dp canvas keeps the wide mark inside the 66dp circle.
        mark(size, 0.45).save(os.path.join(out, "ic_launcher_foreground.png"))

    os.makedirs(BRAND, exist_ok=True)
    mark(512, 0.92).save(os.path.join(BRAND, "logo.png"))
    tile(512).save(os.path.join(BRAND, "logo_tile.png"))
    print("wrote launcher icons +", os.path.abspath(BRAND))


if __name__ == "__main__":
    main()
