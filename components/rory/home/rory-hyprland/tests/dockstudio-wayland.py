#!/usr/bin/env python3
"""Studio amplio + propiedades del dock (barra principal): prueba REAL en Wayland sobre
una instancia AISLADA (ver run-dockstudio-wayland.sh). Ratón virtual (uinput) para
clics y arrastres; el estado se lee por IPC. No pulsa teclas.
Fase 1: ventana (tamaño inicial, bordes, esquina, mover, memoria) y dock (clic derecho,
deslizador, ajuste de alto, visible al editar, ocultación al cerrar).
Fase 2 (--after-restart): todo lo anterior sigue igual tras reiniciar la instancia."""
import json, os, subprocess, sys, time

shell, tests, out = sys.argv[1], sys.argv[2], sys.argv[3]
after = "--after-restart" in sys.argv
statef = os.path.join(out, "estado-antes.json")
fails = []


def ipc(*a):
    r = subprocess.run(["qs", "ipc", "-p", shell, "call", "docktest", *a], capture_output=True, text=True, timeout=20)
    return r.stdout.strip()


def js(code):
    v = ipc("js", code)
    try:
        return json.loads(v)
    except Exception:
        return v


def geo(name):
    v = ipc("geo", name)
    return json.loads(v) if v and v != "null" else None


def move(x, y):
    subprocess.run(["python3", tests + "/unify-click.py", str(int(x)), str(int(y)), "none"], capture_output=True)


def click_at(x, y, btn="left", wait=1.0):
    subprocess.run(["python3", tests + "/unify-click.py", str(int(x)), str(int(y)), btn], capture_output=True)
    time.sleep(wait)


def drag(x, y, dx, dy, wait=1.0):
    move(x, y); time.sleep(.4)
    subprocess.run(["python3", tests + "/bar6-drag.py", str(dx), str(dy)], capture_output=True)
    time.sleep(wait)


def shot(name, g=None):
    subprocess.run(["grim"] + (["-g", g] if g else []) + [os.path.join(out, name + ".png")], capture_output=True)


def check(cond, msg):
    print(("  ok    " if cond else "  FALLO ") + msg, flush=True)
    if not cond:
        fails.append(msg)


def card():
    tl, br = geo("studioResizeTopLeft"), geo("studioResizeGrip")
    if not tl or not br:
        return None
    return {"x": tl["x"], "y": tl["y"], "w": br["x"] + br["w"] - tl["x"], "h": br["y"] + br["h"] - tl["y"]}


def near(a, b, tol=3):
    return abs(a - b) <= tol


MAIN = 'taskbars.surfaces.find(s => s.barId === "rorybar")'


def bar_state():
    return js('JSON.stringify({icon: studio.roryBarStyle.iconSize, scale: studio.roryBarStyle.scale, h: taskbars.mainBar.height, '
              'shown: ' + MAIN + ' && ' + MAIN + '.fxBar ? ' + MAIN + '.fxBar.fxShown : null, renderer: taskbars.mainBar.main.renderer, '
              'frame: studio.editStore.frame})')


if not after:
    print("· Ventana de Studio")
    js('studio.barsTarget = "rory"; studio.open("taskbars", Quickshell.screens[0]); 1')
    time.sleep(3)
    c = card()
    check(bool(c) and near(c["w"], 1320) and near(c["h"], 860), "tamaño inicial 1320 × 860: %s" % c)
    check(bool(c) and near(c["x"], 300) and near(c["y"], 110), "centrada en 1920 × 1080")
    shot("01-ventana-inicial")
    # Borde izquierdo: 120 px más ancha hacia la izquierda.
    g = geo("studioResizeLeft")
    drag(g["x"] + g["w"] / 2, g["y"] + 200, -120, 0)
    c2 = card()
    check(bool(c2) and near(c2["w"], c["w"] + 120, 6) and near(c2["x"], c["x"] - 120, 6), "borde izquierdo redimensiona: %s" % c2)
    # Esquina inferior derecha: más pequeña.
    g = geo("studioResizeGrip")
    drag(g["x"] + 9, g["y"] + 9, -260, -140)
    c3 = card()
    check(bool(c3) and near(c3["w"], c2["w"] - 260, 6) and near(c3["h"], c2["h"] - 140, 6), "esquina redimensiona: %s" % c3)
    # Borde superior.
    g = geo("studioResizeTop")
    drag(g["x"] + 300, g["y"] + 3, 0, 60)
    c4 = card()
    check(bool(c4) and near(c4["h"], c3["h"] - 60, 6) and near(c4["y"], c3["y"] + 60, 6), "borde superior redimensiona: %s" % c4)
    # Mínimo: no baja de 640 × 440.
    g = geo("studioResizeGrip")
    drag(g["x"] + 9, g["y"] + 9, -1200, -900)
    c5 = card()
    check(bool(c5) and c5["w"] >= 638 and c5["h"] >= 438, "tamaño mínimo respetado: %s" % c5)
    shot("02-ventana-minima")
    # Volver a un tamaño cómodo y mover arrastrando la cabecera.
    g = geo("studioResizeGrip")
    drag(g["x"] + 9, g["y"] + 9, 640, 380)
    c6 = card()
    drag(c6["x"] + 260, c6["y"] + 30, -80, 40)
    c7 = card()
    # (el arrastre de la cabecera tiene un umbral de unos 12 px antes de empezar a mover)
    check(bool(c7) and c6["x"] - 85 <= c7["x"] <= c6["x"] - 55 and c6["y"] + 20 <= c7["y"] <= c6["y"] + 45 and c7["w"] == c6["w"], "mover con la cabecera: %s → %s" % (c6, c7))
    js('studio.close(); 1'); time.sleep(1.2)
    js('studio.barsTarget = "rory"; studio.open("taskbars", Quickshell.screens[0]); 1'); time.sleep(2.5)
    c8 = card()
    check(c8 == c7, "recuerda tamaño y posición al cerrar y abrir: %s" % c8)
    shot("03-ventana-movida")
    js('studio.close(); 1'); time.sleep(1.5)

    print("· Dock (barra principal) desde el escritorio")
    b0 = bar_state()
    # Revelar la barra de la instancia de prueba (ocultación automática) y esperar a que se vea.
    for _ in range(3):
        move(760, 0)
        for _ in range(10):
            time.sleep(.3)
            if bar_state()["shown"] is not False: break
        if bar_state()["shown"] is not False: break
        move(760, 400); time.sleep(.5)
    move(760, 22); time.sleep(.6)
    click_at(760, 22, "right", 3)
    s = js('JSON.stringify({page: studio.page, target: studio.barsTarget, cat: ed() ? ed().shownCategory : "", bar: taskbars.bar ? taskbars.bar.id : ""})')
    check(s.get("page") == "taskbars" and s.get("target") == "rory" and s.get("cat") == "maindock" and s.get("bar") == "rorybar",
          "clic derecho sobre la barra abre Propiedades del dock: %s" % s)
    time.sleep(1.5)
    b1 = bar_state()
    check(b1["shown"] is not False, "la barra queda a la vista mientras se edita: %s" % b1["shown"])
    shot("04-propiedades-dock")
    # Deslizador real: tamaño de los iconos (clic al 80 % del recorrido).
    g = geo("mainDockIconSize")
    check(bool(g), "deslizador de tamaño de iconos visible")
    if g:
        click_at(g["x"] + g["w"] * .62, g["y"] + g["h"] * .72)
    b2 = bar_state()
    check(b2["icon"] != b0["icon"], "el clic real cambia el tamaño de los iconos: %s → %s" % (b0["icon"], b2["icon"]))
    shot("05-barra-iconos", "0,0 1920x110")
    shot("05b-studio-iconos")
    # Ajustar el alto a los iconos (botón real).
    ipc("reveal", "mainDockFit"); time.sleep(.8)
    g = geo("mainDockFit")
    if g and g["w"] > 0:
        click_at(g["x"] + g["w"] / 2, g["y"] + g["h"] / 2)
    fit = js('find(launcher().contentItem, "mainBarDockPanel").fitHeight')
    b3 = bar_state()
    check(b3["h"] == fit, "«Ajustar el alto a los iconos» deja la barra en %s px: %s" % (fit, b3["h"]))
    layers = subprocess.run(["hyprctl", "layers"], capture_output=True, text=True).stdout
    pid = subprocess.run(["pgrep", "-f", "^qs -n -d -p " + shell], capture_output=True, text=True).stdout.strip()
    line = [l for l in layers.splitlines() if "pid: " + pid in l and "rory-bar-rorybar" in l]
    check(bool(line) and ("1920 %d," % (b3["h"] + 10)) in line[0], "la capa real de la barra mide %s px de alto: %s" % (b3["h"] + 10, line))
    shot("06-barra-alto", "0,0 1920x120")
    # Cerrar Studio: la barra vuelve a ocultarse sola (ocultación automática intacta).
    move(960, 600); time.sleep(.3)
    js('studio.close(); 1')
    for _ in range(16):
        time.sleep(.5)
        b4 = bar_state()
        if b4["shown"] is False: break
    check(b4["shown"] is False or b4["shown"] is None, "al cerrar Studio la ocultación sigue funcionando: %s" % b4["shown"])
    json.dump({"bar": b3, "frame": c7}, open(statef, "w"))
else:
    print("· Tras reiniciar la instancia")
    before = json.load(open(statef))
    b = bar_state()
    check(b["icon"] == before["bar"]["icon"] and b["h"] == before["bar"]["h"] and b["scale"] == before["bar"]["scale"],
          "el dock conserva iconos %s, alto %s y escala %s" % (b["icon"], b["h"], b["scale"]))
    js('studio.barsTarget = "rory"; studio.open("taskbars", Quickshell.screens[0]); 1'); time.sleep(3)
    c = card()
    check(c == before["frame"], "Studio conserva tamaño y posición: %s" % c)
    s = js('ed() ? ed().shownCategory : ""')
    check(s == "maindock", "Studio vuelve a Propiedades del dock: %s" % s)
    shot("07-tras-reiniciar")
    shot("08-barra-tras-reiniciar", "0,0 1920x120")
    js('studio.close(); 1'); time.sleep(1)

print("\nFALLOS: %d" % len(fails))
for f in fails:
    print("  - " + f)
sys.exit(1 if fails else 0)
