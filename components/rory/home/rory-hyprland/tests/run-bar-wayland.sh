#!/bin/sh
# Rory Bar Studio fase 1 en la sesión Wayland REAL, con una instancia aislada
# (copia temporal y catálogo propio; no toca la configuración del usuario).
# Dibuja barras de ejemplo unos segundos, mide capas, zona reservada, regiones
# de entrada (mueve el cursor y lo devuelve) y memoria; después las cierra.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_dir=${STAGING:-$project}
dir=$(mktemp -d "${TMPDIR:-/tmp}/rory-bar-wayland.XXXXXX")
cp "$source_dir/"*.qml "$source_dir/"*.js "$dir/"
cp -R "$source_dir/decor" "$source_dir/edit" "$source_dir/monitor" "$source_dir/assets" "$source_dir/scripts" "$dir/"
command cp -f "$project/tests/bar-wayland.qml" "$dir/shell.qml"
grep -q barstest "$dir/shell.qml" || { echo "shell de prueba incorrecta"; exit 1; }
mkdir -p "$dir/data"; XDG_DATA_HOME="$dir/data" qs -n -d -p "$dir/shell.qml" >/dev/null 2>&1
pid=""; for i in 1 2 3 4 5 6 7 8 9 10; do pid=$(pgrep -f "^qs -n -d -p $dir/shell.qml" || true); [ -n "$pid" ] && break; sleep .5; done
cleanup() { [ -n "$pid" ] && kill "$pid" 2>/dev/null; rm -rf "$dir"; }
trap cleanup EXIT HUP INT TERM
sleep 2
t() { qs ipc -p "$dir/shell.qml" call barstest "$@"; }
layers() { hyprctl layers -j | python3 -c '
import json,sys
names={"0":"background","1":"bottom","2":"top","3":"overlay"}
for mon,m in json.load(sys.stdin).items():
  for lv,ls in m["levels"].items():
    for l in ls:
      if l["namespace"].startswith("rory-bar-"): print(names[lv],l["x"],l["y"],l["w"],l["h"])'; }
status=0
expect() { if [ "$1" = "$2" ]; then echo "  ok   $3"; else echo "  FALLO $3 (esperado «$2», obtenido «$1»)"; status=1; fi; }
reserved() { hyprctl monitors -j | python3 -c 'import json,sys;print(json.load(sys.stdin)[0]["reserved"][3])'; }
before=$(reserved)
t preset traditional >/dev/null; sleep 1.5
expect "$(reserved)" "$((before + 40))" "la barra tradicional reserva 40 px abajo"
t clear >/dev/null; t preset capsules >/dev/null; t preset side >/dev/null; sleep 1.5
expect "$(reserved)" "$before" "sin reservar, no hay zona reservada"
expect "$(layers | grep -c . )" "2" "una superficie por barra"
h=$(hyprctl monitors -j | python3 -c 'import json,sys;print(json.load(sys.stdin)[0]["height"])')
expect "$(layers | awk '$5==1080 || $5=='"$h"' {print "alto"}' | head -1)" "alto" "la barra lateral no es desplazada por otras zonas"
pos=$(hyprctl cursorpos); move() { hyprctl dispatch "hl.dsp.cursor.move({x=$1,y=$2})" >/dev/null; sleep .6; }
inside() { t surfaces | python3 -c 'import json,sys;print(str({x["name"]:x["inside"] for x in json.loads(sys.stdin.read())}["capsules"]).lower())'; }
y=$((h - 26)); move 500 $y; expect "$(inside)" "false" "el hueco entre cápsulas deja pasar el puntero"
w=$(hyprctl monitors -j | python3 -c 'import json,sys;print(json.load(sys.stdin)[0]["width"])'); move $((w / 2)) $y; expect "$(inside)" "true" "la cápsula central recibe el puntero"
move "${pos%,*}" "${pos#*, }"
for s in below:bottom above:top top:overlay; do t setBar capsules stacking "\"${s%%:*}\"" >/dev/null; sleep .8; expect "$(layers | grep -c "^${s#*:} 0 $((h - 46)) ")" "1" "capa «${s%%:*}» = ${s#*:} en Hyprland"; done
echo "  memoria (PSS) con 2 barras: $(awk '/^Pss:/{print int($2/1024)" MiB"}' /proc/$pid/smaps_rollup)"
[ $status = 0 ] && echo "RORY_BAR_WAYLAND_PASS" || echo "RORY_BAR_WAYLAND_FAIL"
exit $status
