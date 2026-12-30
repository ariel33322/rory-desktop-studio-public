#!/usr/bin/env python3
"""Rory Bar Studio · menú lateral, selector, dock y selección cruzada: prueba REAL en
Wayland sobre una instancia AISLADA (ver run-barnav-wayland.sh). Clics con un ratón
virtual (uinput); el estado se lee por IPC. No pulsa teclas."""
import json, os, subprocess, sys, time

shell, tests, out = sys.argv[1], sys.argv[2], sys.argv[3]
fails = []


def ipc(*a):
    r = subprocess.run(["qs", "ipc", "-p", shell, "call", "navtest", *a], capture_output=True, text=True, timeout=20)
    return r.stdout.strip()


def st():
    return json.loads(ipc("state"))


def geo(name):
    v = ipc("geo", name)
    return json.loads(v) if v and v != "null" else None


def click_at(x, y, btn="left", wait=1.0):
    subprocess.run(["python3", tests + "/unify-click.py", str(int(x)), str(int(y)), btn], capture_output=True)
    time.sleep(wait)


def click(name, wait=1.0):
    g = geo(name)
    if not g:
        check(False, "existe en pantalla: " + name)
        return False
    click_at(g["x"] + min(g["w"] // 2, 60), g["y"] + g["h"] // 2, wait=wait)
    return True


def shot(name, geo_=None):
    cmd = ["grim"] + (["-g", geo_] if geo_ else []) + [os.path.join(out, name + ".png")]
    subprocess.run(cmd, capture_output=True)


def check(cond, msg):
    print(("  ok    " if cond else "  FALLO ") + msg, flush=True)
    if not cond:
        fails.append(msg)


def items():
    return json.loads(ipc("items"))


print("· Studio › Barras con el menú lateral")
ipc("barsTarget", "rory")
ipc("open", "taskbars"); time.sleep(3)
s = st()
check(s["page"] == "taskbars", "Barras abierto")
nav = geo("barStudioNav")
check(bool(nav) and nav["w"] > 150, "menú lateral desplegado a la izquierda: %s" % nav)
check(geo("barTargetPicker") is not None, "selector de barra visible en la cabecera fija")
check(geo("barsProfileBar") is not None and geo("editUndo") is not None and geo("editDesktop") is not None, "perfiles, deshacer/rehacer y edición sobre el escritorio visibles")
check(geo("barsCategory_transform") is None, "ya no hay filas de categorías")
shot("01-barras-menu-lateral")

print("· Navegación con clics reales")
click("barNavSection_appearance")
check(geo("barNavItem_shapes") is not None, "la sección Apariencia se despliega")
click("barNavItem_shapes")
s = st()
check(s["category"] == "shapes", "Apariencia › Formas abre Formas: " + s["category"])
shot("02-apariencia-formas")
click("barNavSection_interaction"); click("barNavItem_fx-zones")
s = st()
check(s["category"] == "fx-zones", "Interacción › Zonas de activación: " + s["category"])
click("barNavSection_structure"); click("barNavItem_dock")
s = st()
check(s["target"] == "modular" and s["category"] == "dock", "Estructura › Dock cambia a barras modulares y abre Dock: %s/%s" % (s["target"], s["category"]))
shot("03-dock-sin-dock")

print("· Dock: crear (solo en la copia) y editar")
click("dockCreate", wait=2.0)
s = st()
check(any("Dock" in n for n in s["bars"]) and s["category"] == "dock" and s["node"] != "", "dock creado y su módulo elegido: %s" % s["bars"])
check(geo("dockTools") is not None and geo("dockModuleOptions") is not None, "herramientas y opciones del dock en el mismo lugar")
shot("04-dock-creado")
click("dockTransform")
s = st()
check(s["category"] == "transform" and s["node"] == "", "«Posición y tamaño» abre Transformación con el dock: " + s["category"])
shot("05-dock-transformacion")

print("· Selección sobre el escritorio")
ipc("navigate", "bars", "modular"); time.sleep(.6)
ipc("desktop", "true"); time.sleep(1.2)
s = st()
check(s["editing"], "edición sobre el escritorio activa")
dock = next((i for i in items() if "Dock" in i["n"] or "Ventanas" in i["n"] or "Lanzador" in i["n"]), None)
print("    elementos:", [(i["n"], i["x"], i["y"], i["w"], i["h"]) for i in items()][:12])
if dock:
    click_at(dock["x"] + dock["w"] // 2, dock["y"] + dock["h"] // 2, wait=1.5)
    s = st()
    check(s["category"] == "dock", "pulsar el dock en el escritorio abre la vista del dock: %s (sel %s)" % (s["category"], s["sel"]))
    shot("06-dock-desde-escritorio")
else:
    check(False, "el dock tiene elementos seleccionables en el escritorio")
main = next((i for i in items() if "RoryBar" in i["n"] and i["y"] < 80 and i["w"] < 400), None)
if main:
    ipc("navigate", "profiles", ""); time.sleep(.6)
    click_at(main["x"] + main["w"] // 2, main["y"] + main["h"] // 2, wait=1.5)
    s = st()
    check(s["target"] == "rory" and s["category"] in ("content", "module", "transform"), "pulsar una parte de RoryBar desde Perfiles abre sus propiedades: %s/%s" % (s["target"], s["category"]))
    shot("07-rorybar-desde-escritorio")
else:
    print("    (sin partes de RoryBar seleccionables; se omite)")
ipc("desktop", "false"); time.sleep(.8)

print("· Menú plegado")
click("barStudioNavFold", wait=1.2)
s = st()
nav = geo("barStudioNav")
check(s["collapsed"] and nav and nav["w"] < 60, "el menú se contrae a iconos: %s" % nav)
click("barNavSection_animations", wait=1.0)
check(geo("barNavItem_fx-timeline") is not None, "un icono abre sus subcategorías al lado")
shot("08-menu-plegado-flyout")
click("barNavItem_fx-timeline")
s = st()
check(s["category"] == "fx-timeline", "Animaciones › Línea de tiempo desde el menú plegado: " + s["category"])
shot("09-linea-de-tiempo")

print("· Memoria al cerrar y volver a abrir")
ipc("close"); time.sleep(1.5)
ipc("open", "taskbars"); time.sleep(2.5)
s = st()
check(s["category"] == "fx-timeline" and s["collapsed"], "recuerda categoría y menú plegado: %s %s" % (s["category"], s["collapsed"]))
click("barStudioNavFold", wait=1.0)
ipc("pick", ""); time.sleep(1)
s = st()
check(s["target"] == "rory", "selector de barra vuelve a la barra principal")
shot("10-final")
ipc("close"); time.sleep(1)

print("RESULTADO:", "PASA" if not fails else "FALLA (%d)" % len(fails))
for f in fails:
    print("  -", f)
sys.exit(1 if fails else 0)
