#!/bin/sh
# Rory Bar Studio · menú lateral, selector de barra, dock y apertura automática (copia temporal).
# TASKBARS=ruta de un .taskbars.ini (p. ej. una COPIA del real) para probar la migración
# con esos datos; STUDIO=ruta de un .studio-settings.ini (copia) para los ajustes de RoryBar.
# Nunca se escriben los archivos de origen. STAGING=dir prueba los archivos de una copia de trabajo.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_dir=${STAGING:-$project}
scratch=$(mktemp -d /tmp/rory-barnav.XXXXXX)
trap '[ -n "${KEEP_DIR:-}" ] && cp -r "$scratch" "$KEEP_DIR"; rm -rf "$scratch"' EXIT HUP INT TERM
cp "$source_dir/"*.qml "$source_dir/"*.js "$scratch/"
cp -R "$source_dir/decor" "$source_dir/edit" "$source_dir/monitor" "$source_dir/assets" "$source_dir/scripts" "$scratch/"
for dir in audio-layers audio-particles visualizer-layers studio-profiles; do cp -R "$source_dir/$dir" "$scratch/"; done
cp "$project/tests/tst_bar_nav.qml" "$scratch/shell.qml"
cp "$project/tests/BarPanelShim.qml" "$scratch/"
python3 - "$scratch/BarSurface.qml" "$scratch/BarMenuHost.qml" <<'PY'
import re, sys
for p in sys.argv[1:]:
    s = open(p).read()
    s = s.replace("PanelWindow {", "BarPanelShim {", 1)
    s = re.sub(r"(?m)^    screen: [^\n]*\n", "", s)
    s = re.sub(r"(?m)^    WlrLayershell\.[^\n]*\n", "", s)
    open(p, "w").write(s)
PY
printf '[RoryWallpaper]\nvisualizerEnabled=false\nvisualizerTestMode=true\n' > "$scratch/.wallpaper-settings.ini"
original=""
if [ -n "${TASKBARS:-}" ]; then
    cp "$TASKBARS" "$scratch/.taskbars.ini"
    original="$scratch/original-data.txt"
    python3 - "$TASKBARS" "$original" <<'PY'
import configparser, json, sys
c = configparser.RawConfigParser(); c.optionxform = str; c.read(sys.argv[1])
v = c['Taskbars']['data']
open(sys.argv[2], 'w').write(json.loads(v) if v.startswith('"') else v)
PY
fi
[ -n "${STUDIO:-}" ] && cp "$STUDIO" "$scratch/.studio-settings.ini"
mkdir -p "$scratch/out" "$scratch/data"
mkdir -m 700 "$scratch/runtime"
status=0
env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$scratch/runtime" XDG_DATA_HOME="$scratch/data" \
    QT_QPA_PLATFORM=offscreen RORY_SYSMON_DISABLED=1 RORY_BAR_SESSION_DRYRUN=1 RORY_TEST_OUT="$scratch/out" RORY_TEST_ORIGINAL_FILE="$original" \
    timeout 600 qs --no-color -p "$scratch/shell.qml" > "$scratch/run.log" 2>&1 || true
grep -E "BARNAV_TEST|Failed to load|caused by|TypeError|ReferenceError|Binding loop|Cannot assign|is not defined|Unable to assign|QML .*Error|error:" "$scratch/run.log" | head -30 || true
if ! grep -q "BARNAV_TEST_PASS" "$scratch/run.log" || grep -qE "BARNAV_TEST_FAIL|Failed to load|TypeError|ReferenceError|Binding loop|Cannot assign" "$scratch/run.log"; then status=1; fi
[ -n "${SHOW_LOG:-}" ] && cat "$scratch/run.log"
exit $status
