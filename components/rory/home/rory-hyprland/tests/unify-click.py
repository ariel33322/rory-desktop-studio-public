#!/usr/bin/env python3
"""Ratón virtual (uinput) para la prueba de la edición común.
Uso: unify-click.py X Y [left|right|none]
Lleva el cursor hasta (X, Y) con movimientos RELATIVOS reales (lazo cerrado con
`hyprctl cursorpos`): colocar el cursor con hyprctl no envía movimiento a los
clientes, así que la superficie no sabría dónde está el puntero. Después pulsa
el botón pedido («none» = solo mover). No pulsa teclas."""
import subprocess, sys, time
from evdev import UInput, ecodes as e


def pos():
    x, y = subprocess.run(["hyprctl", "cursorpos"], capture_output=True, text=True).stdout.strip().split(",")
    return float(x), float(y)


tx, ty = float(sys.argv[1]), float(sys.argv[2])
what = sys.argv[3] if len(sys.argv) > 3 else "left"
# Empezar cerca (a 24 px) para que haya un recorrido real corto.
subprocess.run(["hyprctl", "dispatch", "hl.dsp.cursor.move({x=%d,y=%d})" % (tx - 24, ty - 12)], capture_output=True)
caps = {e.EV_KEY: [e.BTN_LEFT, e.BTN_RIGHT, e.BTN_MIDDLE], e.EV_REL: [e.REL_X, e.REL_Y]}
with UInput(caps, name="rory-unify-test-click") as ui:
    time.sleep(1.0)
    for _ in range(400):
        x, y = pos()
        ex, ey = tx - x, ty - y
        if abs(ex) < 1 and abs(ey) < 1:
            break
        sx = max(-3, min(3, round(ex))) if abs(ex) >= 1 else 0
        sy = max(-3, min(3, round(ey))) if abs(ey) >= 1 else 0
        ui.write(e.EV_REL, e.REL_X, int(sx)); ui.write(e.EV_REL, e.REL_Y, int(sy)); ui.syn()
        time.sleep(.012)
    time.sleep(.25)
    if what != "none":
        btn = e.BTN_RIGHT if what == "right" else e.BTN_LEFT
        ui.write(e.EV_KEY, btn, 1); ui.syn(); time.sleep(.05)
        ui.write(e.EV_KEY, btn, 0); ui.syn(); time.sleep(.2)
