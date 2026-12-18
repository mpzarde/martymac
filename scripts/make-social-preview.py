#!/usr/bin/env python3
"""Draw the GitHub social preview card (the link preview image) with Pillow.

    python3 scripts/make-social-preview.py

Reads packaging/AppIcon-1024.png and docs/images/clipboard-history.png.
Writes docs/social-preview.png, 1280x640 as GitHub recommends. Upload it in
the repo's Settings > General > Social preview; GitHub has no API for it.
"""
import os

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
W, H = 1280, 640
SS = 2                                   # supersampling factor
FONT = "/System/Library/Fonts/HelveticaNeue.ttc"


def font(size, index):
    # HelveticaNeue.ttc: 0 regular, 1 bold, 7 medium
    return ImageFont.truetype(FONT, size * SS, index=index)


def rounded(im, radius):
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, im.width - 1, im.height - 1], radius, fill=255)
    out = im.convert("RGBA")
    out.putalpha(mask)
    return out


def main():
    w, h = W * SS, H * SS

    # Background: dark vertical gradient, close to the app's panel color,
    # with a soft blue glow behind the screenshot.
    grad = Image.linear_gradient("L").resize((w, h))
    card = Image.composite(Image.new("RGBA", (w, h), (12, 14, 22, 255)),
                           Image.new("RGBA", (w, h), (34, 40, 60, 255)), grad)
    glow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([700 * SS, 80 * SS, 1300 * SS, 560 * SS], fill=(70, 110, 255, 70))
    card.alpha_composite(glow.filter(ImageFilter.GaussianBlur(120 * SS)))

    # Screenshot of the history panel, on the right.
    shot = Image.open(os.path.join(ROOT, "docs/images/clipboard-history.png"))
    sh = int(440 * SS)
    shot = shot.resize((int(shot.width * sh / shot.height), sh), Image.LANCZOS)
    shot = rounded(shot, 14 * SS)
    x, y = w - 44 * SS - shot.width, (h - sh) // 2
    shadow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [x, y + 16 * SS, x + shot.width, y + sh + 16 * SS], 14 * SS, fill=(0, 0, 0, 170))
    card.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(24 * SS)))
    card.alpha_composite(shot, (x, y))

    # Icon, name, tagline.
    icon = Image.open(os.path.join(ROOT, "packaging/AppIcon-1024.png")).convert("RGBA")
    icon = icon.resize((150 * SS, 150 * SS), Image.LANCZOS)
    left = 72 * SS
    card.alpha_composite(icon, (left - 10 * SS, 110 * SS))

    d = ImageDraw.Draw(card)
    d.text((left, 285 * SS), "MartyMac", font=font(76, 1), fill=(255, 255, 255))
    tagline = ["Clipboard history, screenshots", "and annotation, from the", "macOS menu bar."]
    for i, line in enumerate(tagline):
        d.text((left, (385 + i * 40) * SS), line, font=font(31, 0), fill=(200, 206, 222))
    d.text((left, 528 * SS), "Free  ·  macOS 15+  ·  notarized", font=font(22, 7), fill=(122, 162, 255))

    out = os.path.join(ROOT, "docs/social-preview.png")
    card.resize((W, H), Image.LANCZOS).convert("RGB").save(out, optimize=True)
    print("wrote", os.path.relpath(out, ROOT))


if __name__ == "__main__":
    main()
