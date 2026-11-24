#!/usr/bin/env python3
"""Utilidades de ventana (Xlib) para desarrollo: listar, enfocar y redimensionar."""
import sys
import time

from Xlib import X, display

d = display.Display(':0')
root = d.screen().root


def walk(win, depth=0):
    out = []
    try:
        name = win.get_wm_name()
    except Exception:
        name = None
    try:
        geom = win.get_geometry()
    except Exception:
        return out
    if name:
        try:
            abs_pos = win.translate_coords(root, 0, 0)
            ax, ay = -abs_pos.x, -abs_pos.y
        except Exception:
            ax, ay = geom.x, geom.y
        out.append((name, win.id, ax, ay, geom.width, geom.height, depth))
    try:
        for child in win.query_tree().children:
            out.extend(walk(child, depth + 1))
    except Exception:
        pass
    return out


def find(name_part):
    return [w for w in walk(root) if name_part.lower() in (w[0] or '').lower()]


def raise_window(win):
    win.configure(stack_mode=X.Above)
    d.sync()
    try:
        win.set_input_focus(X.RevertToParent, X.CurrentTime)
        d.sync()
    except Exception:
        pass


def activate(win):
    """Pide al WM que active la ventana (_NET_ACTIVE_WINDOW); funciona en KWin."""
    NET_ACTIVE = d.intern_atom('_NET_ACTIVE_WINDOW')
    ev = __import__('Xlib.protocol.event', fromlist=['ClientMessage']).ClientMessage(
        window=win,
        client_type=NET_ACTIVE,
        data=(2, X.CurrentTime, 0, 0, 0),
    )
    root.send_event(ev, event_mask=X.SubstructureRedirectMask | X.SubstructureNotifyMask)
    d.sync()


def resize(win, w, h):
    win.configure(width=w, height=h)
    d.sync()
    time.sleep(0.4)


if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'list':
        for name, wid, x, y, w, h, depth in walk(root):
            print(f'{wid:#x} {x:5d},{y:5d} {w:4d}x{h:4d} d{depth} {name!r}')
    elif cmd == 'raise':
        for name, wid, x, y, w, h, depth in find(sys.argv[2]):
            print('raising', name, hex(wid))
            win = d.create_resource_object('window', wid)
            raise_window(win)
            break
    elif cmd == 'activate':
        for name, wid, x, y, w, h, depth in find(sys.argv[2]):
            print('activating', name, hex(wid))
            activate(d.create_resource_object('window', wid))
            raise_window(d.create_resource_object('window', wid))
            break
    elif cmd == 'resize':
        target = sys.argv[2]
        w, h = int(sys.argv[3]), int(sys.argv[4])
        for name, wid, x, y, cw, ch, depth in find(target):
            if cw > 200 and ch > 200:
                print('resizing', name, hex(wid), '->', w, h)
                win = d.create_resource_object('window', wid)
                resize(win, w, h)
                break
