#!/usr/bin/env python3
"""Genera los iconos de XSOUND para Android (sin dependencias externas de Flutter)."""
from PIL import Image, ImageDraw
from pathlib import Path
import math

ROOT = Path(__file__).resolve().parent.parent / "app" / "android" / "app" / "src" / "main" / "res"
SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}

GREEN = (30, 215, 96, 255)
DARK = (10, 10, 12, 255)


def draw_icon(size: int) -> Image.Image:
    scale = 8
    s = size * scale
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # fondo redondeado negro
    radius = int(s * 0.24)
    d.rounded_rectangle([0, 0, s - 1, s - 1], radius=radius, fill=DARK)

    # circulo verde
    pad = int(s * 0.13)
    d.ellipse([pad, pad, s - pad, s - pad], fill=GREEN)

    # barras de ecualizador negras
    bars = [0.30, 0.58, 0.85, 0.58, 0.30]
    bar_w = s * 0.075
    gap = s * 0.055
    total = len(bars) * bar_w + (len(bars) - 1) * gap
    x = (s - total) / 2
    cy = s / 2
    for h in bars:
        height = s * 0.46 * h
        top = cy - height / 2
        d.rounded_rectangle(
            [x, top, x + bar_w, top + height],
            radius=bar_w / 2,
            fill=DARK,
        )
        x += bar_w + gap

    return img.resize((size, size), Image.LANCZOS)


def main():
    for folder, size in SIZES.items():
        out = ROOT / folder / "ic_launcher.png"
        draw_icon(size).save(out)
        print("icono", out, f"{size}x{size}")

    # icono grande para la ventana / documentacion
    big = Path(__file__).resolve().parent.parent / "app" / "assets" / "images" / "icon.png"
    big.parent.mkdir(parents=True, exist_ok=True)
    draw_icon(512).save(big)
    print("icono", big, "512x512")


if __name__ == "__main__":
    main()
