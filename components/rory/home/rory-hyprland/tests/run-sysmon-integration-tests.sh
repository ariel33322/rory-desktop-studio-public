#!/bin/sh
# Rory System Monitor Studio · integration: «Monitor de rendimiento» in the
# Studio menu and one composition per wallpaper (switching, independence,
# copies, default, restart, and the preservation of the user's design).
# Offscreen, on temporary copies; live INIs are only read.
# ORIGINAL_INI=file: pre-integration .studio-settings.ini for the preservation
# phases (default: the newest .backups/sysmon-integration-*/ copy).
# ORIGINAL_KEY=url: wallpaper the design must stay associated with.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
test_dir=$(mktemp -d /tmp/rory-sysmon-integration.XXXXXX)
trap '[ -n "${KEEP_DIR:-}" ] && cp -r "$test_dir" "$KEEP_DIR"; rm -rf "$test_dir"' EXIT HUP INT TERM
phases=${PHASES:-"menu switch restart1 restart2 preserve1 preserve2"}
original_ini=${ORIGINAL_INI:-$(ls -d "$project"/.backups/sysmon-integration-*/ 2>/dev/null | sort | tail -1).studio-settings.ini}
original_key=${ORIGINAL_KEY:-"file:///tmp/fondo-de-prueba.webp"}
cp "$project/"*.qml "$project/"*.js "$test_dir/"
for directory in decor edit monitor scripts assets audio-layers audio-particles visualizer-layers studio-profiles; do cp -R "$project/$directory" "$test_dir/"; done
cp "$project/tests/sysmon-integration-harness.qml" "$test_dir/shell.qml"
python3 - "$test_dir" <<'PY'
from pathlib import Path
import re, sys
d = Path(sys.argv[1])
def block(s, start):
    i = s.index("{", start); depth = 0
    while True:
        if s[i] == "{": depth += 1
        elif s[i] == "}":
            depth -= 1
            if depth == 0: return s.index("\n", i) + 1
        i += 1
for name in ("SysMonOverlay.qml", "SysMonStudioLayer.qml", "SysMonStudioEditor.qml"):
    p = d / name
    s = p.read_text().replace("import QtQuick\n", "import QtQuick\nimport QtQuick.Window\n", 1)
    s = s.replace("PanelWindow {", "Window {", 1)
    for key in ("    anchors {", "    margins {", "    mask: Region {"):
        while key in s:
            a = s.index(key); s = s[:a] + s[block(s, a):]
    s = re.sub(r"\n    (screen: modelData|exclusionMode:[^\n]*|WlrLayershell\.[^\n]*)", "", s)
    s = s.replace("    implicitWidth:", "    width:").replace("    implicitHeight:", "    height:")
    if name == "SysMonStudioEditor.qml":
        s = s.replace("    visible: shown ||", "    width: modelData.width; height: modelData.height\n    visible: shown ||", 1)
    p.write_text(s)
PY
# Clean INIs: nothing from the live session except the monitor's own settings.
python3 - "$project/.studio-settings.ini" "$test_dir/clean.ini" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
s = re.sub(r"(?ms)^\[RoryMonitorStudio\]\n.*?(?=^\[|\Z)", "", s)
open(sys.argv[2], "w").write(s)
PY
# The user's design exactly as stored before the integration.
python3 - "$original_ini" "$test_dir/original.txt" <<'PY'
import configparser, json, sys
c = configparser.RawConfigParser(); c.optionxform = str; c.read(sys.argv[1])
raw = c["RoryMonitorStudio"]["data"]
text = json.loads(raw) if raw.startswith('"') else raw
open(sys.argv[2], "w").write(text)
PY
mkdir -p "$test_dir/runtime" "$test_dir/out"; chmod 700 "$test_dir/runtime"
status=0
for phase in $phases; do
    case "$phase" in
    menu|switch|restart1)
        cp "$test_dir/clean.ini" "$test_dir/.studio-settings.ini"
        rm -f "$test_dir/.wallpaper-settings.ini" "$test_dir/.studio-associations.ini" "$test_dir/.clock-settings.ini" ;;
    preserve1)
        cp "$original_ini" "$test_dir/.studio-settings.ini"
        rm -f "$test_dir/.studio-associations.ini" "$test_dir/.clock-settings.ini"
        printf '[RoryWallpaper]\nimageUrl=%s\n' "$original_key" > "$test_dir/.wallpaper-settings.ini" ;;
    esac
    env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$test_dir/runtime" QT_QPA_PLATFORM=offscreen \
        INTEG_PHASE="$phase" INTEG_OUT="$test_dir/out" INTEG_ORIGINAL="$test_dir/original.txt" INTEG_KEY="$original_key" RORY_SYSMON_DISABLED=1 \
        timeout 120 qs --no-color -p "$test_dir/shell.qml" > "$test_dir/$phase.log" 2>&1 || true
    grep -E "CHECK FAILED|INTEG_|TypeError|ReferenceError|Binding loop" "$test_dir/$phase.log" | head -40 || true
    if ! grep -q "INTEG_PASS" "$test_dir/$phase.log" || grep -qE "TypeError|ReferenceError|Binding loop" "$test_dir/$phase.log"; then status=1; fi
done
if [ -f "$test_dir/out/before.png" ]; then
    python3 - "$test_dir/out" <<'PY' || status=1
import sys
from pathlib import Path
from PIL import Image, ImageChops
d = Path(sys.argv[1])
base = Image.open(d / "before.png").convert("RGBA")
for name in ("after", "restart"):
    f = d / (name + ".png")
    if not f.exists(): continue
    img = Image.open(f).convert("RGBA")
    if img.size != base.size: print(f"{name}: tamaño distinto {img.size} {base.size}"); sys.exit(1)
    diff = sum(1 for px in ImageChops.difference(img, base).getdata() if any(px))
    print(f"diseño actual · {name} vs antes: {img.size[0]}x{img.size[1]} px · distintos {diff}")
    if diff: sys.exit(1)
PY
fi
exit $status
