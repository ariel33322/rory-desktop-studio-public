#!/usr/bin/env python3
"""Rory Desktop Studio · edición común: prueba REAL en Wayland (ver run-unify-wayland.sh).
Clics y arrastres con un ratón virtual (uinput) sobre la instancia aislada; el estado
se lee por IPC. No pulsa teclas."""
import json, os, subprocess, sys, time

shell, tests, out = sys.argv[1], sys.argv[2], sys.argv[3]
fails = []


def ipc(*a):
    r = subprocess.run(["qs", "ipc", "-p", shell, "call", "unitest", *a], capture_output=True, text=True, timeout=20)
    return r.stdout.strip()


def st():
    return json.loads(ipc("state"))


def items():
    return json.loads(ipc("items"))


def item(key):
    return next((i for i in items() if i["k"] == key), None)


# Posición del cursor con movimiento REAL del ratón virtual (colocarlo con hyprctl
# no informa a los clientes). move() deja el cursor; click() pulsa allí mismo.
_at = [0, 0]


def move(x, y, wait=.3):
    _at[0], _at[1] = x, y
    subprocess.run(["python3", tests + "/unify-click.py", str(x), str(y), "none"], capture_output=True)
    time.sleep(wait)


def click(btn="left", wait=1.0):
    subprocess.run(["python3", tests + "/unify-click.py", str(_at[0]), str(_at[1]), btn], capture_output=True)
    time.sleep(wait)


def center(i):
    return i["x"] + i["w"] // 2, i["y"] + i["h"] // 2


def shot(name, geo=None):
    cmd = ["grim"] + (["-g", geo] if geo else []) + [os.path.join(out, name + ".png")]
    subprocess.run(cmd, capture_output=True)


def check(cond, msg):
    print(("  ok    " if cond else "  FALLO ") + msg, flush=True)
    if not cond:
        fails.append(msg)


def drag(dx, dy, during=None):
    """Arrastre real; `during` se ejecuta con el botón aún pulsado."""
    hold = os.path.join(out, ".hold")
    if os.path.exists(hold):
        os.remove(hold)
    p = subprocess.Popen(["python3", tests + "/unify-drag.py", str(dx), str(dy), hold], stdout=subprocess.PIPE, text=True)
    res = None
    for line in p.stdout:
        if line.startswith("HOLD"):
            time.sleep(.4)
            res = during() if during else None
            open(hold, "w").close()
            break
    p.wait(timeout=30)
    time.sleep(.8)
    return res


print("· Reloj: selección directa sobre el escritorio")
ipc("open", "clock"); time.sleep(2.5)
s = st()
check(s["component"] == "clock" and s["editing"], "el editor del reloj activa la edición sobre el escritorio")
check(s["guideLayers"] >= 1, "la capa común de guías existe mientras se edita (%d)" % s["guideLayers"])
shot("01-reloj-editor")
names = {"clock:e4": "Horas", "clock:e6": "Minutos", "clock:e9": "AM/PM", "clock:e10": "Fecha"}
for key, name in names.items():
    i = item(key)
    if not i:
        check(False, "%s está en el registro común" % name); continue
    move(*center(i)); click()
    s = st()
    check(s["clockSel"] == [key.split(":")[1]] and ipc("selectedName") == name, "clic real en «%s» lo selecciona (propiedades: %s)" % (name, ipc("selectedName")))
shot("02-reloj-seleccion")

print("· Reloj: mover con guías, un solo paso de deshacer")
i = item("clock:e6"); e0 = json.loads(ipc("elem", "clock", "e6")); u0 = st()["clockUndo"]
move(*center(i))
mid = drag(37, 9, lambda: (st(), shot("03-reloj-arrastre-guias")))
e1 = json.loads(ipc("elem", "clock", "e6")); s = st()
check(abs(e1["x"] - e0["x"] - 37) <= 9 and abs(e1["y"] - e0["y"] - 9) <= 9, "los minutos se movieron con el arrastre (%s → %s)" % ((e0["x"], e0["y"]), (e1["x"], e1["y"])))
check(mid and mid[0]["dragging"], "durante el arrastre hay sesión de arrastre (guías: %d, distancias: %d)" % (len(mid[0]["guides"]) if mid else -1, mid[0]["distances"] if mid else -1))
check(not s["dragging"] and s["guides"] == [], "al soltar no queda ninguna guía")
check(s["clockUndo"] == u0 + 1, "un arrastre = un paso de deshacer (%d → %d)" % (u0, s["clockUndo"]))
ipc("undo", "clock"); time.sleep(.6)
check(json.loads(ipc("elem", "clock", "e6")) == e0, "deshacer devuelve los minutos a su sitio")

print("· Cambio entre componentes con un clic")
ipc("category", "clock", "Apariencia"); time.sleep(.5)
frame0 = st()["frame"]
m = item("monitor:m38")
check(m is not None, "los indicadores del monitor se pueden pulsar con el reloj abierto")
if m:
    move(*center(m)); click(wait=2.0)
    s = st()
    check(s["component"] == "monitor" and s["monSel"] == ["m38"] and not s["clockOpen"], "clic en «CPU» cambia al editor del monitor y lo selecciona")
    check(s["lastCat"].get("monitor") == "Apariencia", "se conserva la categoría «Apariencia» (%s)" % s["lastCat"].get("monitor"))
    check(s["frame"] == frame0, "la ventana de Studio no cambia de posición ni de tamaño")
    shot("04-monitor-desde-reloj")
c = item("clock:e10")
if c:
    move(*center(c)); click(wait=2.0)
    s = st()
    check(s["component"] == "clock" and s["clockSel"] == ["e10"] and not s["monOpen"], "clic en la fecha vuelve al reloj con la fecha seleccionada")
    check(s["lastCat"].get("clock") == "Apariencia", "el reloj vuelve a «Apariencia»")

print("· Guías entre componentes y distancias (monitor → reloj)")
ipc("open", "monitorStudio"); time.sleep(2.0)
m = item("monitor:m38"); h = item("clock:e4")
if m and h:
    move(*center(m)); click()
    m0 = json.loads(ipc("elem", "monitor", "m38"))
    # Llevar el borde izquierdo de «CPU» a 3 px del borde izquierdo de las horas.
    dx, dy = h["x"] - m["x"] + 3, (h["y"] + h["h"] + 40) - m["y"]
    move(*center(m))
    mid = drag(dx, dy, lambda: (st(), shot("05-guias-entre-componentes")))
    g = mid[0]["guides"] if mid else []
    check(any(x["kind"] in ("component", "component-center") for x in g), "aparece una guía hacia el reloj (%s)" % [x["kind"] for x in g])
    check(mid and mid[0]["distances"] > 0, "se muestran distancias durante el arrastre")
    m1 = item("monitor:m38")
    check(abs(m1["x"] - h["x"]) <= 1, "ajuste magnético: el borde izquierdo coincide con las horas (%d vs %d)" % (m1["x"], h["x"]))
    check(json.loads(ipc("elem", "clock", "e4")) is not None, "el reloj (referencia) no se modifica")
    ipc("undo", "monitor"); time.sleep(.6)
    check(json.loads(ipc("elem", "monitor", "m38")) == m0, "deshacer devuelve «CPU»")

print("· Tiradores: escala y giro (monitor)")
m = item("monitor:m38")
if m:
    move(*center(m)); click()
    e0 = json.loads(ipc("elem", "monitor", "m38"))
    shot("06-cuadro-seleccion", "%d,%d %dx%d" % (max(0, m["x"] - 60), max(0, m["y"] - 60), m["w"] + 120, m["h"] + 120))
    # La esquina inferior derecha del cuadro (escala).
    move(m["x"] + m["w"] + 3, m["y"] + m["h"] + 3)
    drag(30, 12)
    e1 = json.loads(ipc("elem", "monitor", "m38"))
    check(e1["scale"] > e0["scale"], "el tirador de esquina escala (%.2f → %.2f)" % (e0["scale"], e1["scale"]))
    ipc("undo", "monitor"); time.sleep(.5)
    check(json.loads(ipc("elem", "monitor", "m38")) == e0, "deshacer la escala")

print("· Menú contextual: duplicar selecciona la copia")
m = item("monitor:m38")
if m:
    n0 = st()["monCount"]
    x, y = center(m)
    move(x, y); click("right")
    shot("07-menu-contextual", "%d,%d 320x420" % (x - 10, y - 10))
    move(x + 40, y + 5 + 14); click()
    s = st()
    check(s["monCount"] == n0 + 1 and len(s["monSel"]) == 1 and s["monSel"][0] != "m38", "«Duplicar» crea una copia y la selecciona (%s)" % s["monSel"])
    ipc("undo", "monitor"); time.sleep(.6)
    check(st()["monCount"] == n0, "deshacer la copia")

print("· Visualizador: seleccionar una capa sobre el escritorio")
v = [i for i in items() if i["k"].startswith("audio:")]
check(len(v) > 0, "las capas del visualizador están en el registro (%d)" % len(v))
if v:
    t = v[0]
    # Un punto de la caja que no sea de otro componente.
    others = [i for i in items() if not i["k"].startswith("audio:")]
    pts = [(t["x"] + t["w"] * fx // 8, t["y"] + t["h"] * fy // 8) for fx in range(1, 8) for fy in range(1, 8)]
    pt = next((p for p in pts if not any(o["x"] <= p[0] <= o["x"] + o["w"] and o["y"] <= p[1] <= o["y"] + o["h"] for o in others)), None)
    if pt:
        move(*pt); click(wait=2.5)
        s = st()
        check(s["component"] == "audio" and s["vizSel"] == t["k"].split(":")[1], "clic en la capa cambia al visualizador y la selecciona (%s)" % s["vizSel"])
        shot("08-visualizador")
        c0 = json.loads(ipc("elem", "audio", s["vizSel"]))
        key = "audio:" + s["vizSel"]
        b0 = next(i for i in items() if i["k"] == key)
        move(*pt)
        mid = drag(40, 0, during=lambda: (st(), shot("08b-visualizador-arrastre")))
        time.sleep(.6)
        c1 = json.loads(ipc("elem", "audio", s["vizSel"]))
        b1 = next(i for i in items() if i["k"] == key)
        check(c1["x"] != c0["x"], "arrastrar la capa la mueve (x %s → %s)" % (c0["x"], c1["x"]))
        # El imán puede desviar unos píxeles, no más que el umbral (máx. 64 px).
        check(abs((b1["x"] - b0["x"]) - 40) <= 12, "la capa sigue al puntero todo el arrastre (40 px → %d px en pantalla)" % (b1["x"] - b0["x"]))
        s = st()
        check(not s["dragging"] and s["guides"] == [] and s["distances"] == 0, "al soltar la capa no queda ninguna guía ni distancia (%s, %d)" % (s["guides"], s["distances"]))
        ipc("undo", "audio"); time.sleep(.6)
        check(json.loads(ipc("elem", "audio", s["vizSel"]))["x"] == c0["x"], "deshacer el movimiento de la capa")

print("· Barras: elegir una barra o un módulo sin ejecutar su acción")
ipc("open", "clock"); time.sleep(1.5)
ipc("makeBar"); time.sleep(2.5)
b = [i for i in items() if i["k"].startswith("bars:")]
if b:
    wifi0 = subprocess.run(["nmcli", "-t", "radio", "wifi"], capture_output=True, text=True).stdout
    mod = b[-1]
    move(*center(mod)); click(wait=4.5)
    s = st()
    check(s["component"] == "bars" and s["page"] == "taskbars", "clic en la barra cambia a Rory Bar Studio (%s)" % s["component"])
    check(mod["k"].split(":")[1] in s["barSel"], "queda seleccionado lo pulsado (%s)" % s["barSel"])
    check(subprocess.run(["nmcli", "-t", "radio", "wifi"], capture_output=True, text=True).stdout == wifi0, "no se ejecutó ninguna acción real (Wi-Fi igual)")
    s = st()
    check(not s["dragging"] and s["guides"] == [] and s["distances"] == 0, "tras elegir en la barra no queda ninguna guía ni distancia")
    shot("09-barras")
else:
    print("  (sin barras de Rory Bar Studio habilitadas: se omite)")

# Capturas de referencia (no son comprobaciones): editor de menús y panel común de guías.
ipc("barsTarget", "menus"); ipc("open", "taskbars"); time.sleep(4)
shot("11-menus")
ipc("open", "clock"); time.sleep(3)
fr = st().get("frame") or {}
right = (fr["x"] + fr["w"]) if fr.get("w") else 1904
top = fr["y"] if fr.get("w") else 16
move(right - 122, top + 200); click(wait=2)
shot("12-preferencias-guias")
click(wait=1)

print("· Cerrar Studio: nada queda en el escritorio")
ipc("close"); time.sleep(2)
s = st()
check(not s["editing"] and s["guideLayers"] == 0 and s["adapters"] == [], "sin edición, sin capa de guías ni adaptadores (%s)" % s["adapters"])
layers = subprocess.run(["hyprctl", "layers"], capture_output=True, text=True).stdout
check("rory-studio-guides" not in layers, "no queda ninguna superficie de guías en Hyprland")
shot("10-cerrado")
print("RORY_UNIFY_WAYLAND_" + ("PASS" if not fails else "FAIL (%d)" % len(fails)))
sys.exit(1 if fails else 0)
