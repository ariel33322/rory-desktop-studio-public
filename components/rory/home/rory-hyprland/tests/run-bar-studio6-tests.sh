#!/bin/sh
# Rory Bar Studio fase 6: diseños, portabilidad y seguridad fuera de pantalla, copia temporal.
# Biblioteca, plantillas y datos en directorios temporales (no toca los del usuario).
# STAGING=dir prueba los archivos de una copia de trabajo.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_dir=${STAGING:-$project}
scratch=$(mktemp -d /tmp/rory-bar6.XXXXXX)
trap '[ -n "${KEEP_DIR:-}" ] && cp -r "$scratch" "$KEEP_DIR"; rm -rf "$scratch"' EXIT HUP INT TERM
cp "$source_dir/"*.qml "$source_dir/"*.js "$scratch/"
cp -R "$source_dir/decor" "$source_dir/edit" "$source_dir/monitor" "$source_dir/assets" "$source_dir/scripts" "$scratch/"
for dir in audio-layers audio-particles visualizer-layers studio-profiles; do cp -R "$source_dir/$dir" "$scratch/"; done
cp "$project/tests/tst_bar_studio6.qml" "$scratch/shell.qml"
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
mkdir -p "$scratch/out" "$scratch/data"
mkdir -m 700 "$scratch/runtime"
status=0
env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$scratch/runtime" XDG_DATA_HOME="$scratch/data" \
    QT_QPA_PLATFORM=offscreen RORY_SYSMON_DISABLED=1 RORY_BAR_SESSION_DRYRUN=1 RORY_PERF_ONLY="${RORY_PERF_ONLY:-}" RORY_PERF_LEGACY="${RORY_PERF_LEGACY:-}" RORY_TEST_OUT="$scratch/out" RORY_TEST_FIXTURES="$project/tests/fixtures" \
    RORY_TEST_ASSETS="$scratch/assets/bar-studio-demo" \
    timeout 600 qs --no-color -p "$scratch/shell.qml" > "$scratch/run.log" 2>&1 || true
grep -E "BAR6_TEST|BAR6_PERF|RoryBarFx|RoryMenu|Failed to load|caused by|TypeError|ReferenceError|Binding loop|Cannot assign|is not defined|Unable to assign|QML .*Error|error:" "$scratch/run.log" | head -30 || true
if ! grep -q "BAR6_TEST_PASS" "$scratch/run.log" || grep -qE "BAR6_TEST_FAIL|Failed to load|TypeError|ReferenceError|Binding loop|Cannot assign" "$scratch/run.log"; then status=1; fi
[ -n "${SHOW_LOG:-}" ] && cat "$scratch/run.log"
exit $status
