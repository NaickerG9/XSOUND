#!/usr/bin/env python3
"""Captura fiel de la ventana XSOUND (coordenadas X reales) usando Xlib."""
import sys
from PIL import Image
from Xlib import X, display

d = display.Display(':0')
root = d.screen().root

wid = None
if len(sys.argv) > 2 and sys.argv[1] == 'win':
    wid = int(sys.argv[2], 0)
    win = d.create_resource_object('window', wid)
    g = win.get_geometry()
    pos = win.translate_coords(root, 0, 0)
    x, y, w, h = -pos.x, -pos.y, g.width, g.height
else:
    x, y, w, h = 0, 0, root.get_geometry().width, root.get_geometry().height

raw = root.get_image(x, y, w, h, X.ZPixmap, 0xFFFFFFFF)
img = Image.frombytes('RGB', (w, h), raw.data, 'raw', 'BGRX')
out = sys.argv[3] if len(sys.argv) > 3 else '/tmp/grab.png'
img.save(out)
print(f'{out} {w}x{h} at {x},{y}')
