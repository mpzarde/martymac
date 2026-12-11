#!/usr/bin/env python3
"""Draw MartyMac's app icon and menu bar template icon with Pillow.

    python3 scripts/make-icons.py

Writes:
  packaging/AppIcon.icns            app icon, every size macOS uses (16 px to 1024 px)
  packaging/AppIcon-1024.png        master artwork, for previews
  packaging/MenuBarIcon.png         18x18 template (black + alpha)
  packaging/MenuBarIcon@2x.png      36x36 template

Motif: a clipboard sheet (clipboard history) holding a screenshot selection
(blue corner brackets) that has been annotated (yellow highlight, red arrow).
"""
import io
import math
import os
import struct

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "packaging")
SS = 4                       # supersampling factor
N = 1024 * SS                # working canvas size


def s(v):
    """Scale 1024-grid units to the working canvas."""
    return int(round(v * SS))


def box(x0, y0, x1, y1):
    return [s(x0), s(y0), s(x1), s(y1)]


def vertical_gradient(size, top, bottom):
    mask = Image.linear_gradient("L").resize(size)
    return Image.composite(Image.new("RGBA", size, bottom), Image.new("RGBA", size, top), mask)


def shadow(mask, blur, offset_y, opacity):
    sh = Image.new("RGBA", mask.size, (0, 0, 0, 0))
    alpha = mask.point(lambda a: int(a * opacity))
    sh.putalpha(alpha)
    sh = sh.filter(ImageFilter.GaussianBlur(s(blur)))
    shifted = Image.new("RGBA", mask.size, (0, 0, 0, 0))
    shifted.paste(sh, (0, s(offset_y)))
    return shifted


def arrow_shapes(draw, start, end, width, head, fill):
    (x0, y0), (x1, y1) = start, end
    ang = math.atan2(y1 - y0, x1 - x0)
    spread = math.pi / 6.5
    shaft_end = (x1 - math.cos(ang) * head * 0.7, y1 - math.sin(ang) * head * 0.7)
    draw.line([s(x0), s(y0), s(shaft_end[0]), s(shaft_end[1])], fill=fill, width=s(width))
    r = width / 2
    draw.ellipse(box(x0 - r, y0 - r, x0 + r, y0 + r), fill=fill)  # round tail cap
    pts = [
        (x1, y1),
        (x1 - math.cos(ang - spread) * head, y1 - math.sin(ang - spread) * head),
        (x1 - math.cos(ang + spread) * head, y1 - math.sin(ang + spread) * head),
    ]
    draw.polygon([(s(x), s(y)) for x, y in pts], fill=fill)


def brackets(draw, x0, y0, x1, y1, arm, width, fill):
    w = s(width)
    for (cx, cy, dx, dy) in [(x0, y0, 1, 1), (x1, y0, -1, 1), (x0, y1, 1, -1), (x1, y1, -1, -1)]:
        draw.line([s(cx), s(cy), s(cx + dx * arm), s(cy)], fill=fill, width=w)
        draw.line([s(cx), s(cy), s(cx), s(cy + dy * arm)], fill=fill, width=w)
        r = width / 2
        for px, py in [(cx, cy), (cx + dx * arm, cy), (cx, cy + dy * arm)]:
            draw.ellipse(box(px - r, py - r, px + r, py + r), fill=fill)


def app_icon():
    canvas = Image.new("RGBA", (N, N), (0, 0, 0, 0))

    # Squircle body on Apple's icon grid (824 px body inside 1024).
    body_mask = Image.new("L", (N, N), 0)
    ImageDraw.Draw(body_mask).rounded_rectangle(box(100, 100, 924, 924), radius=s(186), fill=255)
    canvas.alpha_composite(shadow(body_mask, 14, 10, 0.35))
    body = vertical_gradient((N, N), (92, 140, 255, 255), (84, 52, 205, 255))
    sheen = vertical_gradient((N, N), (255, 255, 255, 46), (255, 255, 255, 0))
    body.alpha_composite(sheen)
    canvas.paste(body, (0, 0), body_mask)

    # Back sheet, tilted: "there's a history behind this one".
    back = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    ImageDraw.Draw(back).rounded_rectangle(box(290, 250, 760, 820), radius=s(46), fill=(255, 255, 255, 120))
    back = back.rotate(-9, resample=Image.BICUBIC, center=(s(525), s(535)))
    canvas.alpha_composite(back)

    # Front sheet.
    sheet_mask = Image.new("L", (N, N), 0)
    ImageDraw.Draw(sheet_mask).rounded_rectangle(box(262, 262, 732, 842), radius=s(48), fill=255)
    canvas.alpha_composite(shadow(sheet_mask, 18, 14, 0.30))
    sheet = vertical_gradient((N, N), (255, 255, 255, 255), (238, 241, 248, 255))
    canvas.paste(sheet, (0, 0), sheet_mask)

    d = ImageDraw.Draw(canvas)

    # Clipboard clip.
    clip_mask = Image.new("L", (N, N), 0)
    ImageDraw.Draw(clip_mask).rounded_rectangle(box(392, 222, 602, 300), radius=s(30), fill=255)
    canvas.alpha_composite(shadow(clip_mask, 8, 6, 0.30))
    d.rounded_rectangle(box(392, 222, 602, 300), radius=s(30), fill=(44, 48, 78, 255))
    d.rounded_rectangle(box(460, 240, 534, 262), radius=s(11), fill=(110, 118, 160, 255))

    # Placeholder text lines.
    grey = (200, 206, 220, 255)
    for y, x1 in [(372, 610), (414, 540)]:
        d.rounded_rectangle(box(318, y - 9, x1, y + 9), radius=s(9), fill=grey)

    # Screenshot selection with a highlighted line inside.
    d.rounded_rectangle(box(338, 512, 600, 560), radius=s(10), fill=(255, 212, 0, 210))
    for y, x1 in [(536, 560), (604, 640), (650, 520)]:
        d.rounded_rectangle(box(350, y - 9, x1, y + 9), radius=s(9), fill=(120, 128, 150, 255) if y == 536 else grey)
    brackets(d, 314, 470, 678, 700, arm=70, width=22, fill=(48, 112, 255, 255))

    # Annotation arrow pointing at the highlight.
    arrow_layer = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    arrow_shapes(ImageDraw.Draw(arrow_layer), (676, 800), (552, 600), width=34, head=96, fill=(255, 64, 54, 255))
    arrow_mask = arrow_layer.getchannel("A")
    canvas.alpha_composite(shadow(arrow_mask, 6, 5, 0.28))
    canvas.alpha_composite(arrow_layer)

    return canvas.resize((1024, 1024), Image.LANCZOS)


def menubar_template(px):
    """Black-on-transparent glyph: clipboard outline with selection brackets inside."""
    g = 64 * SS                       # draw on a 64-unit grid, then downsample
    u = lambda v: int(round(v * g / 64))
    img = Image.new("L", (g, g), 0)
    d = ImageDraw.Draw(img)
    # Sheet outline
    d.rounded_rectangle([u(12), u(8), u(52), u(60)], radius=u(7), outline=255, width=u(5))
    # Clip (filled) knocking out the outline behind it
    d.rounded_rectangle([u(21), u(3), u(43), u(14)], radius=u(4), fill=0)
    d.rounded_rectangle([u(23), u(4), u(41), u(13)], radius=u(3.5), fill=255)
    # Selection brackets
    w = u(4.5)
    x0, y0, x1, y1, arm = 20, 24, 44, 50, 7
    for cx, cy, dx, dy in [(x0, y0, 1, 1), (x1, y0, -1, 1), (x0, y1, 1, -1), (x1, y1, -1, -1)]:
        d.line([u(cx), u(cy), u(cx + dx * arm), u(cy)], fill=255, width=w)
        d.line([u(cx), u(cy), u(cx), u(cy + dy * arm)], fill=255, width=w)
    alpha = img.resize((px, px), Image.LANCZOS)
    out = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    out.putalpha(alpha)
    return out


# (icns type, pixel size): every slot macOS looks for, as PNG entries.
ICNS_ENTRIES = [
    (b"icp4", 16), (b"icp5", 32), (b"icp6", 64), (b"ic07", 128), (b"ic08", 256),
    (b"ic09", 512), (b"ic10", 1024), (b"ic11", 32), (b"ic12", 64), (b"ic13", 256), (b"ic14", 512),
]


def write_icns(master, path):
    chunks = []
    for kind, px in ICNS_ENTRIES:
        buf = io.BytesIO()
        master.resize((px, px), Image.LANCZOS).save(buf, format="PNG", optimize=True)
        data = buf.getvalue()
        chunks.append(kind + struct.pack(">I", len(data) + 8) + data)
    body = b"".join(chunks)
    with open(path, "wb") as f:
        f.write(b"icns" + struct.pack(">I", len(body) + 8) + body)


def main():
    icon = app_icon()
    icon.save(os.path.join(OUT, "AppIcon-1024.png"))
    write_icns(icon, os.path.join(OUT, "AppIcon.icns"))
    menubar_template(18).save(os.path.join(OUT, "MenuBarIcon.png"))
    menubar_template(36).save(os.path.join(OUT, "MenuBarIcon@2x.png"))
    print("wrote icons to", OUT)


if __name__ == "__main__":
    main()
