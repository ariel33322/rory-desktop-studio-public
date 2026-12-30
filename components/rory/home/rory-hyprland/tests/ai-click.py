#!/usr/bin/env python3
"""Clic real (uinput) en x,y para la prueba Wayland del Monitoreo de IA: crea primero el ratón virtual (tarda ~1 s en
registrarse) y SOLO después coloca el cursor y pulsa, sin pausa, para que un movimiento del ratón físico durante la
espera no desvíe el clic. Uso: ai-click.py X Y"""
import subprocess, sys, time
from evdev import UInput, ecodes as e

x, y = sys.argv[1], sys.argv[2]
caps = {e.EV_KEY: [e.BTN_LEFT, e.BTN_RIGHT], e.EV_REL: [e.REL_X, e.REL_Y]}
with UInput(caps, name="rory-ai-test-mouse") as ui:
    time.sleep(1.0)
    subprocess.run(["hyprctl", "dispatch", f"hl.dsp.cursor.move({{x={x},y={y}}})"], capture_output=True)
    time.sleep(.04)
    ui.write(e.EV_KEY, e.BTN_LEFT, 1); ui.syn(); time.sleep(.04)
    ui.write(e.EV_KEY, e.BTN_LEFT, 0); ui.syn()
    time.sleep(.2)
