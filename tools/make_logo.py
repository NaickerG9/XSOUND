#!/usr/bin/env python3
"""Genera el logo de XSOUND y todos los iconos de Android (sin depender de Flutter).

Diseño: baldosa oscura redondeada, una X formada por dos trazos redondeados
cruzados con degradado menta -> turquesa -> violeta, halo suave y brillo
superior. Se renderiza a 4x y se reduce para bordes limpios.

Salidas:
  app/assets/images/logo.png                        (1024 px, para la app)
  app/android/.../mipmap-*/ic_launcher.png          (48..192 px)
  app/android/.../mipmap-*/ic_launcher_round.png    (48..192 px, circular)
  app/android/.../mipmap-*/ic_launcher_foreground.png (adaptive, 108dp)
  app/android/.../mipmap-anydpi-v26/ic_launcher*.xml
  app/android/.../drawable/ic_launcher_background.xml
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "app" / "assets" / "images"
RES = ROOT / "app" / "android" / "app" / "src" / "main" / "res"

# ---- paleta -------------------------------------------------------------
MINT = np.array([30, 215, 96]) / 255.0
TEAL = np.array([40, 226, 186]) / 255.0
VIOLET = np.array([0x9A, 0x4B, 0xFF]) / 255.0
BG_TOP = np.array([0x16, 0x16, 0x1C]) / 255.0
BG_BOTTOM = np.array([0x05, 0x05, 0x07]) / 255.0

DENSITIES = {
    "mdpi": 1.0,
    "hdpi": 1.5,
    "xhdpi": 2.0,
    "xxhdpi": 3.0,
    "xxxhdpi": 4.0,
}
LEGACY_PX = 48  # tamaño base de un icono legacy (mdpi)


def smooth(t: np.ndarray) -> np.ndarray:
    """Curva suave para que el degradado no se vea plano."""
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def three_stop_gradient(size: int) -> np.ndarray:
    """Degradado diagonal menta -> turquesa -> violeta."""
    y, x = np.mgrid[0:size, 0:size].astype(np.float32) / (size - 1)
    t = smooth((x * 0.5 + y * 0.5))
    out = np.empty((size, size, 3), dtype=np.float32)
    lower = t < 0.5
    k = np.where(lower, t / 0.5, (t - 0.5) / 0.5)[..., None]
    c0 = np.where(lower[..., None], MINT, TEAL)
    c1 = np.where(lower[..., None], TEAL, VIOLET)
    out[:] = c0 * (1 - k) + c1 * k
    return out


def background(size: int) -> np.ndarray:
    y, x = np.mgrid[0:size, 0:size].astype(np.float32) / (size - 1)
    # luz desde arriba-izquierda
    light = np.clip(1.0 - (x * 0.35 + y * 0.65), 0.0, 1.0) ** 1.6
    bg = BG_BOTTOM + (BG_TOP - BG_BOTTOM) * light[..., None] * 1.25
    # viñeta suave
    d = np.sqrt((x - 0.5) ** 2 + (y - 0.5) ** 2) / 0.7071
    bg *= (1.0 - 0.55 * d**2.4)[..., None]
    return np.clip(bg, 0.0, 1.0)


def rounded_mask(size: int, radius_frac: float) -> Image.Image:
    big = 2  # supersample del contorno
    m = Image.new("L", (size * big, size * big), 0)
    d = ImageDraw.Draw(m)
    d.rounded_rectangle(
        [0, 0, size * big - 1, size * big - 1],
        radius=int(size * big * radius_frac),
        fill=255,
    )
    return m.resize((size, size), Image.LANCZOS)


def circle_mask(size: int) -> Image.Image:
    big = 2
    m = Image.new("L", (size * big, size * big), 0)
    d = ImageDraw.Draw(m)
    d.ellipse([0, 0, size * big - 1, size * big - 1], fill=255)
    return m.resize((size, size), Image.LANCZOS)


def x_mask(size: int, span_frac: float, width_frac: float) -> Image.Image:
    """X con trazos de extremos redondeados, dibujada con antialiasing."""
    span = size * span_frac
    width = size * width_frac
    length = span * 1.41421356

    bar_w = int(round(width))
    bar_l = int(round(length))
    bar = Image.new("L", (bar_l, bar_w), 0)
    bd = ImageDraw.Draw(bar)
    bd.rounded_rectangle([0, 0, bar_l - 1, bar_w - 1], radius=bar_w // 2, fill=255)

    mask = Image.new("L", (size, size), 0)
    for angle in (45, -45):
        rotated = bar.rotate(angle, resample=Image.BICUBIC, expand=True)
        mask.paste(rotated, ((size - rotated.width) // 2, (size - rotated.height) // 2), rotated)
    return mask


def blur(mask: Image.Image, radius: float) -> np.ndarray:
    return np.asarray(mask.filter(ImageFilter.GaussianBlur(radius)), dtype=np.float32) / 255.0


def compose(size: int, rounded: float | None, glow: float, x_span: float, x_width: float) -> Image.Image:
    """Devuelve una imagen RGBA del logo (fondo + halo + X)."""
    grad = three_stop_gradient(size)
    bg = background(size)

    mask_img = x_mask(size, x_span, x_width)
    m = np.asarray(mask_img, dtype=np.float32) / 255.0

    # halo del color de la X
    halo = blur(mask_img, size * 0.045) * 0.55 + blur(mask_img, size * 0.11) * 0.30
    bg = bg + grad * halo[..., None] * glow
    bg = np.clip(bg, 0.0, 1.0)

    # sombra bajo la X para dar profundidad
    shadow = np.asarray(
        mask_img.transform(
            mask_img.size,
            Image.AFFINE,
            (1, 0, 0, 0, 1, -size * 0.012),
            resample=Image.BICUBIC,
        ).filter(ImageFilter.GaussianBlur(size * 0.018)),
        dtype=np.float32,
    ) / 255.0
    bg *= (1.0 - 0.55 * shadow)[..., None]

    # la X
    bg = bg * (1.0 - m[..., None]) + grad * m[..., None]

    # brillo superior (cristal)
    y = np.mgrid[0:size, 0:size][0].astype(np.float32) / (size - 1)
    shine = m * np.clip(1.0 - y * 1.35, 0.0, 1.0) * 0.22
    bg = np.clip(bg + shine[..., None], 0.0, 1.0)

    out = np.concatenate([bg, np.ones((size, size, 1), dtype=np.float32)], axis=2)
    img = Image.fromarray((np.clip(out, 0.0, 1.0) * 255).astype(np.uint8), "RGBA")

    if rounded is not None:
        img.putalpha(rounded_mask(size, rounded))
    return img


def foreground(size: int) -> Image.Image:
    """Capa frontal del icono adaptativo: solo la X con su halo, sin fondo."""
    grad = three_stop_gradient(size)
    mask_img = x_mask(size, 0.56, 0.118)
    m = np.asarray(mask_img, dtype=np.float32) / 255.0
    halo = blur(mask_img, size * 0.04) * 0.70 + blur(mask_img, size * 0.09) * 0.30
    alpha = np.clip(m + halo * 0.55, 0.0, 1.0)
    rgb = grad * np.clip(m + halo, 0.0, 1.0)[..., None]
    # normaliza el color para que el halo no se lave
    out = np.concatenate([np.clip(rgb, 0, 1), alpha[..., None]], axis=2)
    return Image.fromarray((out * 255).astype(np.uint8), "RGBA")


def main() -> None:
    master = compose(2048, 0.235, 1.0, 0.60, 0.125)
    logo = master.resize((1024, 1024), Image.LANCZOS)
    ASSETS.mkdir(parents=True, exist_ok=True)
    logo.save(ASSETS / "logo.png")
    print("logo:", ASSETS / "logo.png")

    # En tamanos pequenos bajamos el halo para que la X no se vea borrosa.
    small = compose(2048, 0.235, 0.45, 0.60, 0.125)

    for name, scale in DENSITIES.items():
        folder = RES / f"mipmap-{name}"
        folder.mkdir(parents=True, exist_ok=True)
        px = int(round(LEGACY_PX * scale))
        source = small if scale <= 1.5 else master
        source.resize((px, px), Image.LANCZOS).save(folder / "ic_launcher.png")

        round_img = source.copy()
        round_img.putalpha(circle_mask(2048))
        round_img.resize((px, px), Image.LANCZOS).save(folder / "ic_launcher_round.png")

        fg_px = int(round(108 * scale))
        foreground(1080).resize((fg_px, fg_px), Image.LANCZOS).save(
            folder / "ic_launcher_foreground.png"
        )
    print("iconos legacy + adaptativos listos en", RES)

    anydpi = RES / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
"""
    (anydpi / "ic_launcher.xml").write_text(xml)
    (anydpi / "ic_launcher_round.xml").write_text(xml)

    drawable = RES / "drawable"
    drawable.mkdir(parents=True, exist_ok=True)
    (drawable / "ic_launcher_background.xml").write_text(
        """<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path android:pathData="M0,0h108v108h-108z">
        <aapt:attr name="android:fillColor">
            <gradient
                android:type="radial"
                android:centerX="38"
                android:centerY="32"
                android:gradientRadius="92">
                <item android:offset="0" android:color="#FF1A1A22" />
                <item android:offset="0.55" android:color="#FF0C0C10" />
                <item android:offset="1" android:color="#FF050507" />
            </gradient>
        </aapt:attr>
    </path>
</vector>
"""
    )
    print("adaptive xml listo en", anydpi)


if __name__ == "__main__":
    main()
