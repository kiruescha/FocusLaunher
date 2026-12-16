#!/usr/bin/env python3
"""Zeichnet das App-Symbol (die „Fokus-Taste“) und schreibt Resources/AppIcon.icns
sowie die PNGs für Assets.xcassets. Aufruf: python3 scripts/make_icon.py"""
import math
import os
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
S = 2048  # Arbeitsgröße (2× von 1024), wird am Ende verkleinert


def rounded_mask(size, box, radius):
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius=radius, fill=255)
    return mask


def vertical_gradient(size, top, bottom):
    img = Image.new("RGB", (1, size))
    px = img.load()
    for y in range(size):
        t = y / (size - 1)
        px[0, y] = tuple(round(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
    return img.resize((size, size))


def make():
    canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    m = 200  # Rand (bei 1024: 100)
    box = (m, m, S - m, S - m)
    radius = 372

    # Schatten
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((m, m + 24, S - m, S - m + 24), radius=radius, fill=(0, 0, 0, 150))
    canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(28)))

    # Gehäuse
    body = vertical_gradient(S, (0x2A, 0x2A, 0x2E), (0x10, 0x10, 0x12)).convert("RGBA")
    canvas.paste(body, (0, 0), rounded_mask(S, box, radius))
    d = ImageDraw.Draw(canvas)
    # Lichtkante und Rahmen
    d.rounded_rectangle(box, radius=radius, outline=(0x3A, 0x3A, 0x3F, 255), width=6)
    d.rounded_rectangle((m + 6, m + 6, S - m - 6, S - m - 6), radius=radius - 6, outline=(255, 255, 255, 18), width=4)

    c = S / 2
    # Vertiefung (Tastenmulde)
    well_r = 600
    well = vertical_gradient(S, (0x0C, 0x0C, 0x0E), (0x1A, 0x1A, 0x1D)).convert("RGBA")
    well_mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(well_mask).ellipse((c - well_r, c - well_r, c + well_r, c + well_r), fill=255)
    canvas.paste(well, (0, 0), well_mask)
    d = ImageDraw.Draw(canvas)
    d.ellipse((c - well_r, c - well_r, c + well_r, c + well_r), outline=(0x34, 0x34, 0x38, 255), width=5)

    # Skala: 60 Teilstriche, jeder fünfte länger; das erste Viertel leuchtet orange
    orange = (0xFF, 0x5A, 0x1F, 255)
    for i in range(60):
        major = i % 5 == 0
        a = i / 60 * 2 * math.pi - math.pi / 2
        r2 = well_r - 44
        r1 = r2 - (92 if major else 52)
        col = orange if i <= 15 else ((0x6A, 0x69, 0x64, 255) if major else (0x45, 0x45, 0x49, 255))
        d.line((c + math.cos(a) * r1, c + math.sin(a) * r1, c + math.cos(a) * r2, c + math.sin(a) * r2),
               fill=col, width=18 if major else 11)

    # Ring mit Schein und Punkt
    ring_r, ring_w = 300, 58
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse((c - ring_r, c - ring_r, c + ring_r, c + ring_r), outline=(0xFF, 0x5A, 0x1F, 150), width=ring_w + 30)
    canvas.alpha_composite(glow.filter(ImageFilter.GaussianBlur(40)))
    d = ImageDraw.Draw(canvas)
    d.ellipse((c - ring_r, c - ring_r, c + ring_r, c + ring_r), outline=orange, width=ring_w)
    dot = 84
    d.ellipse((c - dot, c - dot, c + dot, c + dot), fill=orange)

    # Status-LED oben rechts
    lx, ly, lr = S - m - 190, m + 190, 30
    led_glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(led_glow).ellipse((lx - lr * 2, ly - lr * 2, lx + lr * 2, ly + lr * 2), fill=(0x3D, 0xDC, 0x84, 120))
    canvas.alpha_composite(led_glow.filter(ImageFilter.GaussianBlur(22)))
    d = ImageDraw.Draw(canvas)
    d.ellipse((lx - lr, ly - lr, lx + lr, ly + lr), fill=(0x3D, 0xDC, 0x84, 255))
    d.ellipse((lx - lr + 10, ly - lr + 8, lx - lr + 28, ly - lr + 26), fill=(255, 255, 255, 120))

    return canvas.resize((1024, 1024), Image.LANCZOS)


def main():
    icon = make()
    icon.save(os.path.join(ROOT, "Resources", "AppIcon.icns"),
              sizes=[(16, 16), (32, 32), (64, 64), (128, 128), (256, 256), (512, 512), (1024, 1024)])
    assets = os.path.join(ROOT, "FokusLauncher", "Assets.xcassets", "AppIcon.appiconset")
    for base in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            name = f"icon_{base}x{base}{'@2x' if scale == 2 else ''}.png"
            icon.resize((base * scale, base * scale), Image.LANCZOS).save(os.path.join(assets, name))
    print("App-Symbol geschrieben.")
    return icon


if __name__ == "__main__":
    main()
