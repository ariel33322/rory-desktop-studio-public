#!/bin/sh
# Advanced bar appearance tests (fill/outline, colour modes, neon, colour spans, compatibility).
# Offscreen, Qt software rendering, temporary copy: nothing is shown and no real CAVA is started.
# Usage: tests/run-bar-appearance-tests.sh [project-dir]   (default: this tree)
set -u
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
project=$(CDPATH= cd -- "${1:-$here}" && pwd)
test_dir=$(mktemp -d "${TMPDIR:-/tmp}/rory-bar-appearance.XXXXXX")
[ -n "${KEEP_TEST_DIR:-}" ] && echo "test_dir=$test_dir" || trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
mkdir -m 700 "$test_dir/runtime"
cp "$project/"*.js "$project/RadialSpectrum.qml" "$project/BarSilence.qml" "$project/CutPreview.qml" "$here/tests/tst_bar_appearance.qml" "$test_dir/"
for directory in audio-layers audio-particles visualizer-layers; do cp -R "$project/$directory" "$test_dir/"; done
cat > "$test_dir/visualizer-layers/LegacySettingsReader.qml" <<'QML'
import QtQml
QtObject {
    readonly property var values: ({})
    readonly property string error: ""
}
QML
env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$test_dir/runtime" QT_QPA_PLATFORM=offscreen \
    QT_QUICK_BACKEND=software QT_SCALE_FACTOR=1 timeout 300 /usr/lib/qt6/bin/qmltestrunner \
    -input "$test_dir/tst_bar_appearance.qml" ${TESTS:-} > "$test_dir/run.log" 2>&1
status=$?
echo "== 1 · motor de apariencia ($project)"
grep -E "^(PASS|FAIL|Totals)|^   (Actual|Expected|Loc)|TypeError|ReferenceError|Error:|COSTE_DIBUJO|DEFAULT_LOOK" "$test_dir/run.log"
[ -n "${TESTS:-}" ] && exit $status

# 2 · Editor sections, then a fresh shell on the same INI (persistence across restarts).
echo "== 2 · editor y persistencia ($project)"
ui="$test_dir/ui"; mkdir -p "$ui"
cp "$project/"*.qml "$project/"*.js "$ui/"
for directory in audio-layers audio-particles visualizer-layers studio-profiles decor edit monitor scripts assets; do
    [ -d "$project/$directory" ] && cp -R "$project/$directory" "$ui/"
done
cp "$here/tests/bar-appearance-ui-harness.qml" "$ui/shell.qml"
cat > "$ui/.wallpaper-settings.ini" <<'INI'
[RoryVisualizerLinear]
data="{\"direction\":\"horizontal\",\"edge\":\"top\",\"x\":50,\"y\":70,\"inset\":0,\"length\":700,\"height\":80,\"thickness\":5,\"gap\":3,\"count\":96}"

[RoryWallpaper]
visualizerEnabled=false
visualizerTestMode=true
visualizerEffect=linear
INI
for phase in edit reload; do
    env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE PHASE=$phase XDG_RUNTIME_DIR="$test_dir/runtime" QT_QPA_PLATFORM=offscreen \
        QT_QUICK_BACKEND=software timeout 60 qs --no-color -p "$ui/shell.qml" > "$test_dir/ui-$phase.log" 2>&1
    grep -E "BARUI_(OK|FAIL|RESULT)|TypeError|ReferenceError" "$test_dir/ui-$phase.log"
    grep -q "BARUI_RESULT 0 fallos" "$test_dir/ui-$phase.log" || status=1
done
exit $status
