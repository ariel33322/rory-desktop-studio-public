#!/usr/bin/env python3
"""Ratón virtual (uinput) para las pruebas de Rory Bar Studio fase 3 en la
sesión real: emite la acción pedida («left», «right», «middle», «double», «up»,
«down») como un ratón y se cierra. Sin movimiento: el cursor lo coloca el
script con hyprctl."""
import sys, time
from evdev import UInput, ecodes as e

caps = {e.EV_KEY: [e.BTN_LEFT, e.BTN_RIGHT, e.BTN_MIDDLE], e.EV_REL: [e.REL_X, e.REL_Y, e.REL_WHEEL]}
with UInput(caps, name="rory-bar3-test-mouse") as ui:
    time.sleep(1.0)
    def click(btn):
        ui.write(e.EV_KEY, btn, 1); ui.syn(); time.sleep(.04)
        ui.write(e.EV_KEY, btn, 0); ui.syn()
    for cmd in sys.argv[1:]:
        if cmd == "left": click(e.BTN_LEFT)
        elif cmd == "right": click(e.BTN_RIGHT)
        elif cmd == "middle": click(e.BTN_MIDDLE)
        elif cmd == "double": click(e.BTN_LEFT); time.sleep(.08); click(e.BTN_LEFT)
        elif cmd in ("up", "down"):
            ui.write(e.EV_REL, e.REL_WHEEL, 1 if cmd == "up" else -1); ui.syn()
        time.sleep(.3)
