#!/bin/sh
# Universal decoration system: pure model (DecorKit.js), the QML renderer
# offscreen (DecorHost/DecorLayer/DecorParticles with every motif) and the
# import validator. Everything runs in /tmp; real settings are untouched.
set -eu
project=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
trial=$(mktemp -d /tmp/rory-decor-tests.XXXXXX)
trap 'rm -rf -- "$trial"' EXIT HUP INT TERM
export QT_QPA_PLATFORM=offscreen XDG_CONFIG_HOME="$trial" XDG_RUNTIME_DIR="$trial/runtime"
mkdir -p "$trial/runtime" && chmod 700 "$trial/runtime"
runner=${QMLTESTRUNNER:-/usr/lib/qt6/bin/qmltestrunner}

# 1. Pure model.
mkdir "$trial/unit"
cp "$project/decor/DecorKit.js" "$project/tests/tst_decor.qml" "$trial/unit/"
"$runner" -input "$trial/unit/tst_decor.qml"

# 2. Studio pages, monitor views and the real sampler inside Quickshell, with
#    isolated settings and decoration files (RORY_DECOR_SHOTS saves captures).
mkdir "$trial/ui"
cp "$project/"*.qml "$project/"*.js "$trial/ui/"
for directory in audio-layers audio-particles visualizer-layers studio-profiles decor monitor scripts assets; do
    [ -d "$project/$directory" ] && cp -R "$project/$directory" "$trial/ui/"
done
cp "$project/tests/tst_decor_ui.qml" "$trial/ui/shell.qml"
printf '[RoryWallpaper]\nvisualizerEnabled=false\nvisualizerTestMode=true\n' > "$trial/ui/.wallpaper-settings.ini"
status=0
env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE RORY_DECOR_FILE="$trial/ui/decor.json" \
    timeout 40 qs --no-color -p "$trial/ui/shell.qml" > "$trial/ui.log" 2>&1 || status=$?
if [ "$status" -ne 0 ] || ! grep -q DECOR_UI_TEST_PASS "$trial/ui.log" || grep -qE 'DECOR_UI_TEST_FAIL|Failed to load configuration' "$trial/ui.log"; then
    cat "$trial/ui.log"
    echo "DECOR_TEST_FAIL interfaz (código $status)"
    exit 1
fi
[ -n "${RORY_DECOR_LOG:-}" ] && cp "$trial/ui.log" "$RORY_DECOR_LOG"
grep -E 'TypeError|ReferenceError|Cannot assign|Unable to assign' "$trial/ui.log" && { echo "DECOR_TEST_FAIL errores de QML en tiempo de ejecución"; exit 1; }
python3 - "$trial/ui/decor.json" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
assert doc["version"] == 1 and len(doc["components"]["rorybar"]["layers"]) == 1, doc["components"]["rorybar"]
assert doc["performance"]["profile"] == "quality"
assert "Prueba" in doc["profiles"]
PY

# 3. Import validator.
python3 -m unittest discover -s "$project/tests" -p 'test_decor_import.py'

# 4. The phone carries an identical copy of the engine.
phone_dir=${CRIMSON_NOIR_DIR:-"$HOME/crimson-noir"}
if [ -d "$phone_dir/decor" ]; then
    for f in "$project"/decor/*; do
        name=$(basename "$f")
        if ! cmp -s "$f" "$phone_dir/decor/$name"; then
            echo "DECOR_TEST_FAIL decor/$name differs between $project and $phone_dir (run scripts/sync-phone-decor.sh)"
            exit 1
        fi
    done
fi
echo DECOR_TESTS_PASS
