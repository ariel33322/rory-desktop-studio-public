#!/bin/sh
# Rory Bar Studio fase 6 · mediciones de rendimiento en la sesión Wayland REAL con
# una instancia AISLADA (copia temporal, catálogo y datos propios). Solo IPC: no
# mueve el cursor, no hace clics ni pulsa teclas. Las barras se crean sin reservar
# espacio y se retiran al terminar. CODE=<dir> mide ese código (p. ej. el respaldo
# de la fase 5); por omisión, el staging. LABEL da nombre a la serie.
set -u
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
code=${CODE:-$project}
label=${LABEL:-$(basename "$code")}
d=$(mktemp -d "${TMPDIR:-/tmp}/rory-bar6-perf.XXXXXX")
pid=""
cleanup() { [ -n "$pid" ] && kill "$pid" 2>/dev/null; sleep .5; rm -rf "$d"; }
trap cleanup EXIT HUP INT TERM
cp "$code/"*.qml "$code/"*.js "$d/"
cp -R "$code/decor" "$code/edit" "$code/monitor" "$code/assets" "$code/scripts" "$d/"
command cp -f "$project/tests/bar6-perf.qml" "$d/shell.qml"
mkdir -p "$d/data"
RORY_BAR_SESSION_DRYRUN=1 XDG_DATA_HOME="$d/data" qs -n -d -p "$d/shell.qml" >"$d/qs.log" 2>&1
for i in 1 2 3 4 5 6 7 8 9 10; do pid=$(pgrep -f "^qs -n -d -p $d/shell.qml" || true); [ -n "$pid" ] && break; sleep .5; done
[ -z "$pid" ] && { echo "no arrancó"; cat "$d/qs.log"; exit 1; }
sleep 3
t() { qs ipc -p "$d/shell.qml" call bar6perf "$@"; }
pss() { awk '/^Pss:/{print int($2/1024)}' /proc/$pid/smaps_rollup; }
# CPU (% de un núcleo) y GPU (ms de motor de render por segundo, clientes DRM únicos) en N segundos.
gpu_ns() { for f in /proc/$pid/fdinfo/*; do awk '/^drm-client-id:/{c=$2} /^drm-engine-render:/{print c, $2}' "$f" 2>/dev/null; done | sort -u | awk '{s+=$2} END{print s+0}'; }
measure() {
  a=$(awk '{print $14+$15}' /proc/$pid/stat); g0=$(gpu_ns); sleep "$1"
  b=$(awk '{print $14+$15}' /proc/$pid/stat); g1=$(gpu_ns)
  echo "PSS $(pss) MiB · CPU $(echo "scale=2; ($b-$a)/$(getconf CLK_TCK)/$1*100" | bc)% · GPU render $(echo "scale=2; ($g1-$g0)/1000000/$1" | bc) ms/s"
}
stats() { python3 -c "import json,sys,statistics as s; v=[x for x in json.loads(sys.argv[1]) if x>=0]; bad=len(json.loads(sys.argv[1]))-len(v); print(f'mediana {s.median(v):.0f} ms · min {min(v)} · máx {max(v)} · n={len(v)}' + (f' · {bad} sin abrir' if bad else ''))" "$1"; }
echo "== $label =="
echo "· memoria base (sin barras, 10 s): $(measure 10)"
t legacy >/dev/null; sleep 4
echo "· 4 barras clásicas (10 s, inactivo): $(measure 10)"
t clear; sleep 2
t compose Sistema "clock,battery-capsule,volume,wifi,bluetooth,workspaces-numbers,cpu-graph,ram,notifications,rory-icon,media-player,session" >/dev/null; sleep 4
echo "· 12 módulos (10 s): $(measure 10)"
t clear; sleep 2
heavy=$(python3 -c 'print(",".join(["cpu-graph","battery-ring","clock","volume-bar","workspaces-dots","net-speed","ram","audio-viz"]*5))')
t compose Pesada "$heavy" >/dev/null; sleep 5
echo "· 40 módulos (10 s): $(measure 10)"
t clear; sleep 2; t dropUndo >/dev/null; t collect; sleep 2
t demo fx-keyframes >/dev/null; sleep 3
t fpsStart
echo "· animaciones sin fin, fx-keyframes (10 s): $(measure 10)"
echo "  fotogramas del planificador por segundo: $(t fpsStop)"
t clear; sleep 2
t makeMenu >/dev/null; sleep 1
syncs="["
for k in $(seq 1 15); do syncs="$syncs$(t openTimed),"; sleep .5; t close; sleep .5; done
echo "· apertura del menú de controles (hasta tener tamaño): $(stats "$(t openTimes)")"
echo "  de ellos, trabajo síncrono de mm.open: $(stats "${syncs%,}]")"
for c in 1 2 3; do
  for k in $(seq 1 10); do t openTimed >/dev/null; sleep .3; t close; sleep .35; done
  sleep 1; t collect; sleep 2
  echo "· tras $((c * 10)) aperturas y cierres más: PSS $(pss) MiB · menús abiertos $(t menus)"
done
t openTimes >/dev/null
t clear; sleep 1
t makeProfiles >/dev/null; sleep 3
t collect; sleep 2; echo "· memoria con los dos perfiles creados: $(pss) MiB"
for c in 1 2 3; do
  for k in $(seq 1 10); do t switchTo b >/dev/null; sleep 1.2; t switchTo a >/dev/null; sleep 1.2; done
  t dropUndo >/dev/null; t collect; sleep 3
  echo "· tras $((c * 20)) cambios de perfil: PSS $(pss) MiB · barras $(t count)"
done
echo "· cambio de perfil por fondo (4 clásicas ↔ 12 módulos, 60 cambios): $(stats "$(t switchTimes)") · ahora $(t profileNow)"
grep -E "TypeError|ReferenceError|Binding loop|is not a type" "$d/qs.log" | head -5
echo "== fin $label =="
