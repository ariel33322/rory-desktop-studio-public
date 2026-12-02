#!/bin/sh
# Phone launcher (Crimson Noir): settings model, organization, the real phone
# shell offscreen (two runs: behavior and persistence) and Studio's PhoneSettings.
# Everything runs in /tmp; the user's phone, its data and settings are untouched.
set -eu
project=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
phone_dir=${CRIMSON_NOIR_DIR:-"$HOME/crimson-noir"}
trial=$(mktemp -d /tmp/rory-phone-tests.XXXXXX)
trap 'rm -rf -- "$trial"' EXIT HUP INT TERM

# 1. Both copies of the shared settings model must be identical.
if ! cmp -s "$project/PhoneStyle.js" "$phone_dir/PhoneStyle.js"; then
    echo "PHONE_TEST_FAIL PhoneStyle.js differs between $project and $phone_dir"
    exit 1
fi

# 2. Pure logic.
mkdir "$trial/unit"
cp "$project/PhoneStyle.js" "$phone_dir/PhoneOrganizer.js" "$project/tests/tst_phone.qml" "$trial/unit/"
QT_QPA_PLATFORM=offscreen ${QMLTESTRUNNER:-/usr/lib/qt6/bin/qmltestrunner} -input "$trial/unit/tst_phone.qml"

# 3. The real phone shell, as a floating window offscreen, driven by a test timer.
mkdir "$trial/phone" "$trial/data" "$trial/runtime"
chmod 700 "$trial/runtime"
cp "$phone_dir"/*.qml "$phone_dir"/*.js "$trial/phone/"
# Decorations come from Rory's engine (synced into the phone by scripts/sync-phone-decor.sh).
cp -R "$project/decor" "$trial/phone/decor"
python3 - "$trial/phone/shell.qml" "$project/tests/phone-driver.qml.part" <<'PY'
from pathlib import Path
import re, sys
path, driver = Path(sys.argv[1]), Path(sys.argv[2]).read_text()
source = path.read_text()
source = source.replace("    PanelWindow {", "    FloatingWindow {", 1)
source = re.sub(r"\n        anchors \{\n(?:            .*\n)+?        \}\n", "\n", source, count=1)
for line in ["        exclusiveZone: 0\n", "        focusable: true\n"]:
    assert line in source, line
    source = source.replace(line, "", 1)
end = source.rstrip().rfind("\n    }")
path.write_text(source[:end] + "\n" + driver + source[end:])
PY
echo '{"version":1,"settings":{"animate":false}}' > "$trial/settings.json"
for test in behavior restart; do
    status=0
    env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE QT_QPA_PLATFORM=offscreen \
        XDG_RUNTIME_DIR="$trial/runtime" XDG_DATA_HOME="$trial/data" XDG_STATE_HOME="$trial/data" \
        RORY_PHONE_SETTINGS="$trial/settings.json" RORY_DECOR_FILE="$trial/decor.json" RORY_STUDIO_SHELL=/nonexistent PHONE_TEST="$test" \
        CRIMSON_NOIR_START_HIDDEN=1 timeout 20 qs --no-color -p "$trial/phone/shell.qml" > "$trial/phone.log" 2>&1 || status=$?
    rg -v 'INFO|UPower|untracked property' "$trial/phone.log" || true
    if [ "$status" -ne 0 ] || ! rg -q PHONE_TEST_PASS "$trial/phone.log" \
        || rg -q 'PHONE_TEST_FAIL|Failed to load configuration|TypeError|ReferenceError' "$trial/phone.log"; then
        echo "PHONE_TEST_FAIL phone shell ($test)"
        exit 1
    fi
done

# 4. Studio's PhoneSettings: edit, live theme sync, restart.
mkdir "$trial/studio"
cp "$project/PhoneSettings.qml" "$project/PhoneStyle.js" "$trial/studio/"
cat > "$trial/studio/shell.qml" <<'QML'
import QtQuick
import Quickshell
ShellRoot {
    PhoneSettings { id: phone; path: Quickshell.env("PHONE_FILE"); studioTheme: "sakura" }
    Timer {
        running: true; interval: 50
        onTriggered: {
            const fails = []
            const check = (ok, text) => { if (!ok) fails.push(text) }
            if (Quickshell.env("PHONE_TEST") === "restart") {
                check(phone.config.rows === 5, "rows persisted")
                check(phone.config.colors.sakura.accent === "#00ff00", "color persisted")
                check(phone.document.studioTheme === "sakura", "theme written")
                check(phone.config.openMs === 590, "category reset persisted")
            } else {
                check(phone.document.studioTheme === "sakura", "document created with the Studio theme")
                check(phone.edit("rows", 5), "edit")
                check(!phone.edit("rows", 50), "out of range rejected")
                check(phone.error !== "", "error reported")
                check(phone.editColor("sakura", "accent", "#00FF00"), "color edit")
                check(phone.edit("openMs", 900) && phone.reset("animation") && phone.config.openMs === 590, "reset")
                check(phone.applyPreset("elegant") && phone.config.easing === "quint", "preset")
                check(phone.reset("animation"), "reset again")
                check(!phone.ipcEnabled, "no IPC offscreen")
                check(phone.phoneTheme === "crimson", "default theme mode")
            }
            console.log(fails.length ? "PHONE_SETTINGS_FAIL " + fails.join(", ") : "PHONE_SETTINGS_PASS")
            Qt.quit()
        }
    }
}
QML
for test in edit restart; do
    status=0
    env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE QT_QPA_PLATFORM=offscreen XDG_RUNTIME_DIR="$trial/runtime" \
        PHONE_FILE="$trial/studio-phone.json" PHONE_TEST="$test" timeout 15 qs --no-color -p "$trial/studio/shell.qml" > "$trial/studio.log" 2>&1 || status=$?
    rg -v INFO "$trial/studio.log" || true
    if [ "$status" -ne 0 ] || ! rg -q PHONE_SETTINGS_PASS "$trial/studio.log"; then
        echo "PHONE_TEST_FAIL PhoneSettings ($test)"
        exit 1
    fi
done

# 5. Studio › Teléfono editor: every category is built and exercised offscreen.
mkdir "$trial/editor"
cp "$project"/*.qml "$project"/*.js "$trial/editor/"
cp -R "$project/decor" "$project/monitor" "$trial/editor/"
for directory in audio-layers audio-particles visualizer-layers studio-profiles assets; do cp -R "$project/$directory" "$trial/editor/"; done
cat > "$trial/editor/shell.qml" <<'QML'
import QtQuick
import QtQuick.Controls
import Quickshell
ShellRoot {
    FloatingWindow {
        implicitWidth: 540; implicitHeight: 900
        color: "#120b14"
        QtObject {
            id: fakeStudio
            property var phone: phoneSettings
            property var roryCrimsonInputs: QtObject {
                property var pending: []
                function beginTransaction() {}
                function endTransaction() {}
                function setInputPending(item, dirty) {}
                function finish() {}
            }
        }
        PhoneSettings { id: phoneSettings; path: Quickshell.env("PHONE_FILE"); studioTheme: "sakura" }
        Item {
            anchors.fill: parent
            palette.window: "#120b14"
            ScrollView {
                anchors.fill: parent
                PhoneEditor { id: editor; width: 520; studio: fakeStudio }
            }
        }
        Timer {
            running: true; interval: 60; repeat: true
            property int step: 0
            onTriggered: {
                const ids = ["general", "appearance", "icons", "animation", "behavior", "advanced"]
                if (step < ids.length) { editor.category = ids[step]; step++; return }
                editor.colorTheme = "crimson"
                phoneSettings.edit("tileShape", "circle")
                phoneSettings.applyPreset("playful")
                console.log(editor.category === "advanced" && phoneSettings.config.tileShape === "circle" ? "PHONE_EDITOR_PASS" : "PHONE_EDITOR_FAIL")
                Qt.quit()
            }
        }
    }
}
QML
status=0
env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE QT_QPA_PLATFORM=offscreen XDG_RUNTIME_DIR="$trial/runtime" \
    PHONE_FILE="$trial/editor-phone.json" timeout 20 qs --no-color -p "$trial/editor/shell.qml" > "$trial/editor.log" 2>&1 || status=$?
rg -v 'INFO|window masks|wl_display' "$trial/editor.log" || true
if [ "$status" -ne 0 ] || ! rg -q PHONE_EDITOR_PASS "$trial/editor.log" \
    || rg -q 'TypeError|ReferenceError|unavailable|Cannot assign|Unable to assign|is not defined|undefined' "$trial/editor.log"; then
    echo "PHONE_TEST_FAIL Studio phone editor"
    exit 1
fi
echo "PHONE_TESTS_PASS"
