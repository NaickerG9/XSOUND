#!/usr/bin/env python3
"""Clic sintetico via XTEST (para probar la app en el PC durante el desarrollo)."""
import sys
import time

from Xlib import X, display
from Xlib.ext import xtest

d = display.Display(':0')


def move(x, y):
    xtest.fake_input(d, X.MotionNotify, x=int(x), y=int(y))
    d.sync()


def click(x, y, button=1):
    move(x, y)
    time.sleep(0.12)
    xtest.fake_input(d, X.ButtonPress, button)
    d.sync()
    time.sleep(0.07)
    xtest.fake_input(d, X.ButtonRelease, button)
    d.sync()


def type_text(text):
    from Xlib import XK
    for ch in text:
        keysym = XK.string_to_keysym(ch) if ch != ' ' else XK.XK_space
        if not keysym:
            continue
        code = d.keysym_to_keycode(keysym)
        xtest.fake_input(d, X.KeyPress, code)
        d.sync()
        xtest.fake_input(d, X.KeyRelease, code)
        d.sync()
        time.sleep(0.03)


def key(name):
    from Xlib import XK
    code = d.keysym_to_keycode(XK.string_to_keysym(name))
    xtest.fake_input(d, X.KeyPress, code)
    d.sync()
    xtest.fake_input(d, X.KeyRelease, code)
    d.sync()


if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'click':
        click(int(sys.argv[2]), int(sys.argv[3]))
    elif cmd == 'move':
        move(int(sys.argv[2]), int(sys.argv[3]))
    elif cmd == 'type':
        type_text(sys.argv[2])
    elif cmd == 'key':
        key(sys.argv[2])
