#!/usr/bin/env python3
"""Genera el logo de XSOUND y todos los iconos de Android.

La marca es una X blanca con cortes en diagonal dentro de un cuadrado negro
redondeado (squircle) con una textura muy sutil de puntos. Todo se dibuja en
SVG y se rasteriza con rsvg-convert:

    python3 tools/make_logo.py
"""
from __future__ import annotations

import math
import pathlib
import random
import subprocess

ROOT = pathlib.Path(__file__).resolve().parent.parent
RES = ROOT / "android/app/src/main/res"
ASSETS = ROOT / "assets/images"

INK = "#0B0B0F"
WHITE = "#FFFFFF"


def squircle_points(cx: float, cy: float, r: float, n: float = 4.2, steps: int = 220):
    """Contorno de un squircle (superelipse) como lista de puntos."""
    pts = []
    for i in range(steps):
        t = 2 * math.pi * i / steps
        c, s = math.cos(t), math.sin(t)
        x = cx + r * math.copysign(abs(c) ** (2 / n), c)
        y = cy + r * math.copysign(abs(s) ** (2 / n), s)
        pts.append((x, y))
    return pts


def polygon(points, fill: str, extra: str = "") -> str:
    data = " ".join(f"{x:.2f},{y:.2f}" for x, y in points)
    return f'<polygon points="{data}" fill="{fill}" {extra}/>'


def bar(a, b, width: float):
    """Paralelogramo (barra) entre dos puntos, con extremos rectos."""
    ax, ay = a
    bx, by = b
    dx, dy = bx - ax, by - ay
    length = math.hypot(dx, dy) or 1
    nx, ny = -dy / length * width / 2, dx / length * width / 2
    return [
        (ax + nx, ay + ny),
        (bx + nx, by + ny),
        (bx - nx, by - ny),
        (ax - nx, ay - ny),
    ]


def x_mark(scale: float = 1.0) -> str:
    """La X: cuatro brazos con las puntas biseladas por líneas paralelas."""
    cx, cy = 512.0, 512.0
    # Dirección de los cuatro brazos y longitud hasta la punta.
    arms = [
        (0.68, -0.73),   # arriba-derecha
        (-0.68, -0.73),  # arriba-izquierda
        (0.68, 0.73),    # abajo-derecha
        (-0.68, 0.73),   # abajo-izquierda
    ]
    length = 286 * scale
    width = 202 * scale
    # Cada punta se corta con una línea girada 18 grados respecto a la
    # perpendicular del brazo: un bisel limpio, como el icono de referencia.
    cut_angle = math.radians(15)

    out = []
    for dx, dy in arms:
        # Normal del brazo y dirección del corte (normal girada 18°).
        nx, ny = -dy, dx
        ux = nx * math.cos(cut_angle) - ny * math.sin(cut_angle)
        uy = nx * math.sin(cut_angle) + ny * math.cos(cut_angle)
        tip = (cx + dx * length, cy + dy * length)
        pts = []
        for side in (1, -1):
            # Punto del borde del brazo en el centro.
            ox = cx + nx * side * width / 2
            oy = cy + ny * side * width / 2
            # Intersección del borde con la línea de corte que pasa por la punta.
            rx, ry = tip[0] - ox, tip[1] - oy
            den = dx * uy - dy * ux
            t = (rx * uy - ry * ux) / den
            pts.append((ox + dx * t, oy + dy * t))
        # base izquierda, base derecha, punta derecha, punta izquierda
        base = [
            (cx + nx * width / 2, cy + ny * width / 2),
            (cx - nx * width / 2, cy - ny * width / 2),
        ]
        poly = [base[0], pts[0], pts[1], base[1]]
        out.append(polygon(poly, WHITE))
    return "\n  ".join(out)


def dots() -> str:
    """Textura de puntos apenas visible dentro del squircle."""
    rng = random.Random(35)
    out = []
    for _ in range(46):
        # Puntos dentro del squircle, evitando el centro de la X.
        while True:
            x = rng.uniform(90, 934)
            y = rng.uniform(90, 934)
            if abs(x - 512) > 300 or abs(y - 512) > 330:
                break
        r = rng.uniform(2.0, 5.5)
        o = rng.uniform(0.05, 0.13)
        out.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r:.1f}" fill="{WHITE}" opacity="{o:.2f}"/>')
    return "\n  ".join(out)


def squircle_svg(fill: str = INK, dots_on: bool = True) -> str:
    pts = squircle_points(512, 512, 500)
    return polygon(pts, fill) + ("\n  " + dots() if dots_on else "")


def logo_svg(scale: float = 1.0, background: bool = False, round_icon: bool = False) -> str:
    """SVG completo. `background=False` deja la X sola (para la interfaz)."""
    layers = []
    if background:
        if round_icon:
            layers.append(f'<circle cx="512" cy="512" r="500" fill="{INK}"/>')
        else:
            layers.append(squircle_svg())
    layers.append(x_mark(scale))
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  {''.join(layers)}
</svg>
"""


def rasterize(svg_text: str, size: int, target: pathlib.Path) -> None:
    tmp = target.with_suffix(".svg")
    tmp.write_text(svg_text)
    target.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["rsvg-convert", "-w", str(size), "-h", str(size), "-o", str(target), str(tmp)],
        check=True,
    )
    tmp.unlink()


def round_icon(source: pathlib.Path, target: pathlib.Path) -> None:
    """Version circular del icono clasico (Android 7 y anteriores)."""
    from PIL import Image, ImageDraw

    img = Image.open(source).convert("RGBA")
    size = img.width
    mask = Image.new("L", (size * 4, size * 4), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, size * 4 - 1, size * 4 - 1), fill=255)
    mask = mask.resize((size, size), Image.LANCZOS)
    img.putalpha(mask)
    img.save(target)


def main() -> None:
    # 1) Marca para la interfaz: X blanca sobre fondo transparente.
    rasterize(logo_svg(scale=0.94), 512, ASSETS / "logo.png")

    # 2) Iconos clasicos: squircle negro con la X.
    legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    for density, size in legacy.items():
        folder = RES / f"mipmap-{density}"
        rasterize(logo_svg(scale=1.0, background=True), size, folder / "ic_launcher.png")
        rasterize(
            logo_svg(scale=0.9, background=True, round_icon=True),
            size,
            folder / "ic_launcher_round.png",
        )

    # 3) Icono adaptativo: la X sola; el fondo lo pone Android (color oscuro).
    foreground = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
    for density, size in foreground.items():
        rasterize(logo_svg(scale=0.72), size, RES / f"mipmap-{density}/ic_launcher_foreground.png")

    # 4) Pantalla de arranque y notificacion (blanco sobre transparente).
    rasterize(logo_svg(scale=0.94), 288, RES / "drawable-nodpi/launch_logo.png")
    rasterize(logo_svg(scale=0.94), 96, RES / "drawable-nodpi/xsound_notification.png")

    print("Logo e iconos generados.")


if __name__ == "__main__":
    main()
