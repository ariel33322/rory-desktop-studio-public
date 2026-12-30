#!/bin/sh
# Rory Bar Studio fase 2: editor avanzado fuera de pantalla, copia temporal.
# Biblioteca y datos en un XDG_DATA_HOME temporal (no toca los del usuario).
# STAGING=dir prueba los archivos de una copia de trabajo.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_dir=${STAGING:-$project}
scratch=$(mktemp -d /tmp/rory-bar2.XXXXXX)
trap '[ -n "${KEEP_DIR:-}" ] && cp -r "$scratch" "$KEEP_DIR"; rm -rf "$scratch"' EXIT HUP INT TERM
cp "$source_dir/"*.qml "$source_dir/"*.js "$scratch/"
cp -R "$source_dir/decor" "$source_dir/edit" "$source_dir/monitor" "$source_dir/assets" "$source_dir/scripts" "$scratch/"
for dir in audio-layers audio-particles visualizer-layers studio-profiles; do cp -R "$source_dir/$dir" "$scratch/"; done
cp "$project/tests/tst_bar_studio2.qml" "$scratch/shell.qml"
cp "$project/tests/BarPanelShim.qml" "$scratch/"
python3 - "$scratch/BarSurface.qml" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
s = s.replace("PanelWindow {", "BarPanelShim {", 1)
s = re.sub(r"(?m)^    screen: output\n", "", s)
s = re.sub(r"(?m)^    WlrLayershell\.[^\n]*\n", "", s)
open(p, "w").write(s)
PY
printf '[RoryWallpaper]\nvisualizerEnabled=false\nvisualizerTestMode=true\n' > "$scratch/.wallpaper-settings.ini"
mkdir -p "$scratch/out" "$scratch/data"
# SVG con contenido activo (debe quedar solo su trazado) y paquete manipulado.
cat > "$scratch/out/activo.svg" <<'SVG'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10" onload="alert(1)"><script>alert(2)</script><foreignObject><p>x</p></foreignObject><path d="M1 1H9V9Z"/></svg>
SVG
python3 - "$scratch/out/malo.rorybar" <<'PY'
import json, sys
bar = {"id":"x","type":"bar","name":"Mala","layers":[{"id":"l1","type":"layer","kind":"image","name":"i","image":{"resource":"../../../etc/passwd"}}]}
json.dump({"format":"rory-bar-bundle","version":1,"profile":{"format":"rory-bar-profile","version":3,"name":"Mala","bars":[bar]},
           "resources":{"../../x":{"ext":"png","data":""}}}, open(sys.argv[1],"w"))
PY
mkdir -m 700 "$scratch/runtime"
status=0
env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$scratch/runtime" XDG_DATA_HOME="$scratch/data" \
    QT_QPA_PLATFORM=offscreen RORY_SYSMON_DISABLED=1 RORY_TEST_ASSETS="$scratch/assets/bar-studio-demo" \
    RORY_TEST_SVG="$scratch/out/activo.svg" RORY_TEST_OUT="$scratch/out" RORY_TEST_BAD="$scratch/out/malo.rorybar" \
    timeout 120 qs --no-color -p "$scratch/shell.qml" > "$scratch/run.log" 2>&1 || true
grep -E "BAR2_TEST|TypeError|ReferenceError|Binding loop|Cannot assign" "$scratch/run.log" | head -20 || true
if ! grep -q "BAR2_TEST_PASS" "$scratch/run.log" || grep -qE "BAR2_TEST_FAIL|TypeError|ReferenceError|Binding loop|Cannot assign" "$scratch/run.log"; then status=1; fi
[ -n "${SHOW_LOG:-}" ] && cat "$scratch/run.log"
# La biblioteca quedó en el directorio temporal, no en el del usuario.
if [ -z "$(find "$scratch/data" -name '*.gif' | head -1)" ]; then echo "  biblioteca fuera del directorio temporal: NO"; status=1; else echo "  biblioteca aislada en el directorio temporal: sí"; fi
exit $status
