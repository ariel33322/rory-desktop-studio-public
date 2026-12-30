#!/bin/sh
# Rory Bar Studio fase 2 · rendimiento en la sesión Wayland REAL con una
# instancia aislada (copia temporal, catálogo y biblioteca propios).
# Mide memoria (PSS) y CPU media en reposo (5 s) en varios escenarios.
# SOURCE=dir mide otra copia (p. ej. la fase 1 en uso) con los escenarios que admita.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_dir=${SOURCE:-${STAGING:-$project}}
dir=$(mktemp -d "${TMPDIR:-/tmp}/rory-bar-perf.XXXXXX")
cp "$source_dir/"*.qml "$source_dir/"*.js "$dir/"
cp -R "$source_dir/decor" "$source_dir/monitor" "$source_dir/assets" "$dir/"
[ -d "$source_dir/scripts" ] && cp -R "$source_dir/scripts" "$dir/"
command cp -f "$project/tests/bar-wayland.qml" "$dir/shell.qml"
phase2=1; [ -f "$dir/BarDemos.js" ] || { phase2=0; sed -i '/BarDemos.js/d; /Fase 2: recursos propios/,/function error()/d' "$dir/shell.qml"; }
mkdir -p "$dir/data"
XDG_DATA_HOME="$dir/data" qs -n -d -p "$dir/shell.qml" >/dev/null 2>&1
pid=""; for i in 1 2 3 4 5 6 7 8 9 10; do pid=$(pgrep -f "^qs -n -d -p $dir/shell.qml" || true); [ -n "$pid" ] && break; sleep .5; done
cleanup() { [ -n "$pid" ] && kill "$pid" 2>/dev/null; rm -rf "$dir"; }
trap cleanup EXIT HUP INT TERM
sleep 3
t() { qs ipc -p "$dir/shell.qml" call barstest "$@"; }
ticks() { awk '{print $14+$15}' /proc/$pid/stat; }
hz=$(getconf CLK_TCK)
measure() {   # $1 = escenario
    sleep 3
    a=$(ticks); sleep 5; b=$(ticks)
    cpu=$(python3 -c "print(round(($b-$a)/$hz/5*100,1))")
    pss=$(awk '/^Pss:/{print int($2/1024)}' /proc/$pid/smaps_rollup)
    printf '  %-52s PSS %4s MiB · CPU %5s %%\n' "$1" "$pss" "$cpu"
}
measure "sin barras"
t preset floating >/dev/null; measure "1 barra estática"
t preset capsules >/dev/null; t preset side >/dev/null; t preset dock >/dev/null; measure "4 barras estáticas"
t clear >/dev/null; measure "tras borrarlas"
i=0; while [ $i -lt 10 ]; do t preset floating >/dev/null; t clear >/dev/null; i=$((i+1)); done; measure "tras 10 ciclos crear/borrar"
[ $phase2 = 1 ] || exit 0
t assets "$dir/assets/bar-studio-demo" >/dev/null; for i in 1 2 3 4 5 6 7 8 9 10; do [ "$(t ready)" = true ] && break; sleep .5; done
for d in 0 1 2 3 4 5 6; do name=$(t demo $d); measure "$name"; done
t demo 5 >/dev/null; t setBar "GIF animado" enabled false >/dev/null; measure "GIF animado con la barra oculta"
t demo 3 >/dev/null; t setBar "Stickers" "appearance.effects.shadow.enabled" true >/dev/null; t setBar "Stickers" "appearance.effects.glow.enabled" true >/dev/null
t setBar "Stickers" "appearance.effects.neon.enabled" true >/dev/null; measure "Stickers + sombra + resplandor + neón"
t setBar "Stickers" "appearance.effects.blur.enabled" true >/dev/null; t setBar "Stickers" "appearance.effects.adjust.enabled" true >/dev/null; measure "… + desenfoque del dibujo + ajustes de color"
t clear >/dev/null; measure "tras borrar todo"
