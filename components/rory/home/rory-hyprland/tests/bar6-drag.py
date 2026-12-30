#!/usr/bin/env python3
"""Ratón virtual (uinput) para Rory Bar Studio fase 6: arrastre REAL en la sesión.
Uso: bar6-drag.py DX DY — pulsa el botón izquierdo donde está el cursor, lo
mueve DX, DY píxeles con movimientos relativos pequeños (en lazo cerrado con
`hyprctl cursorpos`, porque Hyprland acelera el movimiento) y suelta.
No pulsa teclas. El script de la prueba coloca antes el cursor y lo devuelve."""
import subprocess, sys, time
from evdev import UInput, ecodes as e


def pos():
    out = subprocess.run(["hyprctl", "cursorpos"], capture_output=True, text=True).stdout.strip()
    x, y = out.split(",")
    return float(x), float(y)


dx, dy = float(sys.argv[1]), float(sys.argv[2])
caps = {e.EV_KEY: [e.BTN_LEFT, e.BTN_RIGHT, e.BTN_MIDDLE], e.EV_REL: [e.REL_X, e.REL_Y]}
with UInput(caps, name="rory-bar6-test-mouse") as ui:
    time.sleep(1.0)
    x0, y0 = pos()
    tx, ty = x0 + dx, y0 + dy
    ui.write(e.EV_KEY, e.BTN_LEFT, 1); ui.syn(); time.sleep(.12)
    for _ in range(400):
        x, y = pos()
        ex, ey = tx - x, ty - y
        if abs(ex) < 1 and abs(ey) < 1:
            break
        sx = max(-3, min(3, round(ex))) if abs(ex) >= 1 else 0
        sy = max(-3, min(3, round(ey))) if abs(ey) >= 1 else 0
        ui.write(e.EV_REL, e.REL_X, int(sx)); ui.write(e.EV_REL, e.REL_Y, int(sy)); ui.syn()
        time.sleep(.012)
    time.sleep(.15)
    ui.write(e.EV_KEY, e.BTN_LEFT, 0); ui.syn(); time.sleep(.2)
    x, y = pos()
    print("%d,%d" % (round(x - x0), round(y - y0)))
