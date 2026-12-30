#!/bin/sh
# Visualizer effects, looks and gallery (tst_viz_effects.qml). Offscreen, in a temporary copy.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
test_dir=$(mktemp -d "${TMPDIR:-/tmp}/rory-viz-effects.XXXXXX")
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
cp "$project/"*.js "$test_dir/"
# Only components without Quickshell imports can load in qmltestrunner.
for file in "$project/"*.qml; do grep -q '^import Quickshell' "$file" || cp "$file" "$test_dir/"; done
for directory in audio-layers audio-particles visualizer-layers assets; do cp -R "$project/$directory" "$test_dir/"; done
cp "$project/tests/tst_viz_effects.qml" "$test_dir/"
# FileView is not available in qmltestrunner; the fixture writes V2 directly.
cat > "$test_dir/visualizer-layers/LegacySettingsReader.qml" <<'QML'
import QtQml
QtObject {
    readonly property var values: ({})
    readonly property string error: ""
}
QML
mkdir -m 700 "$test_dir/runtime"
env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$test_dir/runtime" QT_QPA_PLATFORM=offscreen \
    QT_QUICK_BACKEND=software QT_SCALE_FACTOR=1 timeout 180 /usr/lib/qt6/bin/qmltestrunner \
    -input "$test_dir/tst_viz_effects.qml" > "$test_dir/output.log" 2>&1 && status=0 || status=$?
grep -E '^(PASS|FAIL|Totals)|^   (Actual|Expected|Loc)|Error|Binding loop' "$test_dir/output.log" || cat "$test_dir/output.log"
if grep -qE 'TypeError|ReferenceError|Binding loop' "$test_dir/output.log"; then status=1; fi
exit "$status"
