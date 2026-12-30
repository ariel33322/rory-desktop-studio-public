#!/bin/sh
# Instancia AISLADA de la copia de trabajo con copias de los datos reales, para
# explorar y probar en Wayland real. start [dir] | stop. Escribe el dir en $STATE.
set -u
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
code=${CODE:-$project}
data=${DATA:-$HOME/rory-hyprland}
STATE=${STATE:-/tmp/rory-docklive.dir}
case "${1:-start}" in
stop)
  [ -f "$STATE" ] || exit 0
  d=$(cat "$STATE"); pid=$(pgrep -f "^qs -n -d -p $d/shell.qml" || true)
  [ -n "$pid" ] && kill $pid; sleep .5; [ "${KEEP:-0}" = 1 ] || rm -rf "$d"; rm -f "$STATE"; exit 0;;
esac
d=${2:-$(mktemp -d "${TMPDIR:-/tmp}/rory-docklive.XXXXXX")}
cp "$code/"*.qml "$code/"*.js "$d/"
for x in decor edit monitor assets scripts audio-layers audio-particles visualizer-layers studio-profiles; do [ -d "$code/$x" ] && cp -R "$code/$x" "$d/"; done
if [ "${KEEPDATA:-0}" != 1 ] || [ ! -f "$d/.taskbars.ini" ]; then
for f in .clock-settings.ini .studio-settings.ini .studio-associations.ini .studio-profiles.ini .taskbars.ini .wallpaper-settings.ini .visualizer-layers.ini .audio-layers.ini .audio-particles.ini .phone-settings.json .rory-decor.json; do
  [ -f "$data/$f" ] && command cp -f "$data/$f" "$d/$f"
done
fi
python3 - "$d/shell.qml" "$project/tests/dock-ipc.qml.in" <<'PY'
import sys
p, ipc = sys.argv[1], open(sys.argv[2]).read()
s = open(p).read()
s = s.replace("enabledReceiver: studio.notificationOptions.receive", "enabledReceiver: false", 1)
s = s.replace("active: studio.roryAssistantOptions.show || studio.roryAssistantOptions.popups || studio.roryAssistantOptions.sound", "active: false", 1)
i = s.rindex("}")
s = s[:i] + ipc + "}\n"
open(p, "w").write(s)
PY
mkdir -p "$d/data"
RORY_PHONE_DATA="$d/phone-data" RORY_DECOR_FILE="$d/.rory-decor.json" RORY_BAR_SESSION_DRYRUN=1 XDG_DATA_HOME="$d/data" qs -n -d -p "$d/shell.qml" >"$d/qs.log" 2>&1
echo "$d" > "$STATE"
for i in 1 2 3 4 5 6 7 8 9 10; do pid=$(pgrep -f "^qs -n -d -p $d/shell.qml" || true); [ -n "$pid" ] && break; sleep .5; done
[ -z "$pid" ] && { echo "no arrancó"; cat "$d/qs.log"; exit 1; }
echo "$d"
