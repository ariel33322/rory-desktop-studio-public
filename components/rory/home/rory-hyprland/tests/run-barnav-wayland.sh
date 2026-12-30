#!/bin/sh
# Rory Bar Studio · menú lateral/dock: prueba REAL en la sesión Wayland con una
# instancia AISLADA del shell de staging (copias de los datos actuales; nada del
# shell en vivo se modifica). Ratón virtual (uinput); sin teclado. Devuelve el
# cursor y cierra la instancia al terminar.
set -u
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
code=${CODE:-$project}
data=${DATA:-$HOME/rory-hyprland}
out=${OUT:-/tmp/rory-barnav-wayland-out}
mkdir -p "$out"
pos=$(hyprctl cursorpos)
# El reloj, el monitor y el visualizador viven bajo las ventanas: la prueba usa un
# espacio de trabajo vacío y vuelve al original al terminar.
ws0=$(hyprctl activeworkspace | sed -n '1s/^workspace \([0-9-]*\) .*/\1/p')
wst=$(for n in 9 8 7 6; do hyprctl workspaces | grep -q "^workspace $n " || { echo $n; break; }; done)
d=$(mktemp -d "${TMPDIR:-/tmp}/rory-barnav.XXXXXX")
pid=""
cleanup() { [ -n "$ws0" ] && hyprctl dispatch "hl.dsp.focus({workspace=$ws0})" >/dev/null 2>&1; hyprctl dispatch "hl.dsp.cursor.move({x=${pos%,*},y=${pos#*, }})" >/dev/null 2>&1; [ -n "$pid" ] && kill "$pid" 2>/dev/null; sleep .5; command cp -f "$d/qs.log" "$out/qs.log" 2>/dev/null; rm -rf "$d"; }
trap cleanup EXIT HUP INT TERM
cp "$code/"*.qml "$code/"*.js "$d/"
for x in decor edit monitor assets scripts audio-layers audio-particles visualizer-layers studio-profiles; do [ -d "$code/$x" ] && cp -R "$code/$x" "$d/"; done
# Copias de los datos (diseños, perfiles, asociaciones) para que la prueba use los reales.
for f in .clock-settings.ini .studio-settings.ini .studio-associations.ini .studio-profiles.ini .taskbars.ini .wallpaper-settings.ini .visualizer-layers.ini .audio-layers.ini .audio-particles.ini .phone-settings.json .rory-decor.json; do
  [ -f "$data/$f" ] && command cp -f "$data/$f" "$d/$f"
done
python3 - "$d/shell.qml" "$project/tests/barnav-ipc.qml.in" <<'PY'
import sys
p, ipc = sys.argv[1], open(sys.argv[2]).read()
s = open(p).read()
# Sin receptor de notificaciones ni enlace con el asistente en la copia de prueba.
s = s.replace("enabledReceiver: studio.notificationOptions.receive", "enabledReceiver: false", 1)
s = s.replace("active: studio.roryAssistantOptions.show || studio.roryAssistantOptions.popups || studio.roryAssistantOptions.sound", "active: false", 1)
i = s.rindex("}")
s = s[:i] + ipc + "}\n"
open(p, "w").write(s)
PY
mkdir -p "$d/data"
RORY_PHONE_DATA="$d/phone-data" RORY_DECOR_FILE="$d/.rory-decor.json" RORY_BAR_SESSION_DRYRUN=1 XDG_DATA_HOME="$d/data" qs -n -d -p "$d/shell.qml" >"$d/qs.log" 2>&1
for i in 1 2 3 4 5 6 7 8 9 10; do pid=$(pgrep -f "^qs -n -d -p $d/shell.qml" || true); [ -n "$pid" ] && break; sleep .5; done
[ -z "$pid" ] && { echo "no arrancó"; cat "$d/qs.log"; exit 1; }
sleep 5
[ -n "$wst" ] && hyprctl dispatch "hl.dsp.focus({workspace=$wst})" >/dev/null && sleep 1.5
python3 "$project/tests/barnav-wayland.py" "$d/shell.qml" "$project/tests" "$out"
status=$?
grep -E "TypeError|ReferenceError|Binding loop|is not a type|unavailable" "$d/qs.log" | sort | uniq -c | head -20
exit $status
