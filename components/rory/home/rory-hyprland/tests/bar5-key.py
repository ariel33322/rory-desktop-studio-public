#!/usr/bin/env python3
"""Teclado virtual (uinput) para las pruebas de Rory Bar Studio fase 5 en la
sesión real: pulsa las teclas pedidas («esc», «tab», «down», «enter») y se
cierra. Solo se usa con un menú de la instancia de prueba abierto, que recibe
el teclado en exclusiva mientras está abierto."""
import sys, time
from evdev import UInput, ecodes as e

keys = {"esc": e.KEY_ESC, "tab": e.KEY_TAB, "down": e.KEY_DOWN, "up": e.KEY_UP, "enter": e.KEY_ENTER, "right": e.KEY_RIGHT, "left": e.KEY_LEFT}
with UInput({e.EV_KEY: list(keys.values())}, name="rory-bar5-test-keyboard") as ui:
    time.sleep(1.0)
    for cmd in sys.argv[1:]:
        k = keys[cmd]
        ui.write(e.EV_KEY, k, 1); ui.syn(); time.sleep(.04)
        ui.write(e.EV_KEY, k, 0); ui.syn()
        time.sleep(.25)
