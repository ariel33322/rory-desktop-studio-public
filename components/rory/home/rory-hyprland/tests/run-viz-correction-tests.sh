#!/bin/sh
# Audio visualizer correction tests (Codex audit). Everything runs offscreen with Qt software
# rendering in a temporary copy: nothing is shown on the desktop and no real CAVA is started.
# Usage: tests/run-viz-correction-tests.sh [project-dir]   (default: this tree)
# The project directory may be the original tree to reproduce the defects ("before").
set -u
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
project=$(CDPATH= cd -- "${1:-$here}" && pwd)
test_dir=$(mktemp -d "${TMPDIR:-/tmp}/rory-viz-tests.XXXXXX")
[ -n "${KEEP_TEST_DIR:-}" ] && echo "test_dir=$test_dir" || trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
cp "$project/"*.qml "$project/"*.js "$test_dir/"
for directory in audio-layers audio-particles visualizer-layers studio-profiles decor edit monitor scripts assets; do
    [ -d "$project/$directory" ] && cp -R "$project/$directory" "$test_dir/"
done
cp "$here/tests/tst_viz_correction.qml" "$here/tests/viz-ui-harness.qml" "$here/tests/viz-cava-harness.qml" "$test_dir/"
mkdir -m 700 "$test_dir/runtime" "$test_dir/render"
status=0

# 1 · Renderer, geometry, cut editor and sampling (qmltestrunner). FileView is not available in
# qmltestrunner, so the legacy reader is an empty stub (the fixture writes V2 directly).
cp -R "$test_dir/visualizer-layers" "$test_dir/render/"
cp "$test_dir/"*.js "$test_dir/RadialSpectrum.qml" "$test_dir/BarSilence.qml" "$test_dir/CutPreview.qml" "$test_dir/tst_viz_correction.qml" "$test_dir/render/"
cp -R "$test_dir/audio-layers" "$test_dir/audio-particles" "$test_dir/render/"
cat > "$test_dir/render/visualizer-layers/LegacySettingsReader.qml" <<'QML'
import QtQml
QtObject {
    readonly property var values: ({})
    readonly property string error: ""
}
QML
echo "== 1 · motor, geometría, recortes y muestreo ($project)"
env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$test_dir/runtime" QT_QPA_PLATFORM=offscreen \
    QT_QUICK_BACKEND=software QT_SCALE_FACTOR=1 timeout 120 /usr/lib/qt6/bin/qmltestrunner \
    -input "$test_dir/render/tst_viz_correction.qml" > "$test_dir/render.log" 2>&1 || status=1
grep -E "^(PASS|FAIL|Totals)|^   (Actual|Expected)|TypeError|ReferenceError" "$test_dir/render.log"

# 2 · Editor controls against what the renderer draws (Quickshell, offscreen, temporary INI).
echo "== 2 · editor ($project)"
cp "$test_dir/viz-ui-harness.qml" "$test_dir/shell.qml"
cat > "$test_dir/.wallpaper-settings.ini" <<'INI'
[RoryVisualizerLinear]
data="{\"direction\":\"horizontal\",\"edge\":\"left\",\"x\":37,\"y\":60,\"inset\":40,\"length\":250,\"height\":80,\"thickness\":54,\"gap\":4,\"count\":83}"

[RoryWallpaper]
visualizerEnabled=false
visualizerTestMode=true
visualizerEffect=linear
visualizerBarCount=140
INI
env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$test_dir/runtime" QT_QPA_PLATFORM=offscreen \
    QT_QUICK_BACKEND=software timeout 30 qs --no-color -p "$test_dir/shell.qml" > "$test_dir/ui.log" 2>&1
grep -E "VIZUI_(OK|FAIL|RESULT)|TypeError|ReferenceError" "$test_dir/ui.log"
grep -q "VIZUI_RESULT 0 fallos" "$test_dir/ui.log" || status=1

# 3 · CAVA lifecycle with a fake `cava` first in PATH (no audio capture, no PipeWire).
echo "== 3 · ciclo de vida de CAVA ($project)"
rm -f "$test_dir/.wallpaper-settings.ini" "$test_dir/.visualizer-layers.ini"
cp "$test_dir/viz-cava-harness.qml" "$test_dir/shell.qml"
mkdir -p "$test_dir/fakebin"
cat > "$test_dir/fakebin/cava" <<'SH'
#!/bin/sh
# Fake CAVA. Scenario chosen by the harness through $test_dir/scenario.
dir=$(dirname "$0")/..
for pid in $(cat "$dir/cava-starts" 2>/dev/null); do kill -0 "$pid" 2>/dev/null && echo "$pid" >> "$dir/cava-concurrent"; done
echo "$$" >> "$dir/cava-starts"; echo "$$ $(date +%s.%N) $(cat "$dir/scenario" 2>/dev/null)" >> "$dir/cava-log"
frame=$(i=0; while [ $i -lt 96 ]; do printf '%s;' 500; i=$((i+1)); done)
case "$(cat "$dir/scenario" 2>/dev/null)" in
    exit0)   printf '%s\n' "$frame"; exec sleep 0.3 ;;
    exit1)   echo "fallo simulado" >&2; exit 1 ;;
    stall)   printf '%s\n' "$frame"; exec sleep 3 ;;
    grammar) printf '%s\n' "$frame"; printf '%s\n' "$(echo "$frame" | sed 's/500;500;/500;;/')"; printf '%s\n' "1;2;3;4;5;6;7;8;9;10"; exec sleep 3 ;;
    *)       exec sleep 3 ;;
esac
SH
chmod +x "$test_dir/fakebin/cava"
cat > "$test_dir/.wallpaper-settings.ini" <<'INI'
[RoryWallpaper]
visualizerEnabled=true
visualizerTestMode=false
visualizerEffect=linear
INI
env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE PATH="$test_dir/fakebin:$PATH" XDG_RUNTIME_DIR="$test_dir/runtime" \
    QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software timeout 60 qs --no-color -p "$test_dir/shell.qml" > "$test_dir/cava.log" 2>&1
grep -E "VIZCAVA_(OK|FAIL|RESULT)|TypeError|ReferenceError" "$test_dir/cava.log"
grep -q "VIZCAVA_RESULT 0 fallos" "$test_dir/cava.log" || status=1
exit $status
