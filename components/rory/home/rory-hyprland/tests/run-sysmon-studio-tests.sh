#!/bin/sh
# Rory System Monitor Studio: engine unit tests, collector tests, pixel
# compatibility of the migrated design, representations and states,
# behaviour (thresholds, hysteresis, animations), persistence and editor.
# Runs offscreen on temporary copies; the live INI is only read.
# STAGING=dir overlays files not yet applied to the project.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
test_dir=$(mktemp -d /tmp/rory-sysmon-studio-tests.XXXXXX)
trap '[ -n "${KEEP_DIR:-}" ] && cp -r "$test_dir" "$KEEP_DIR"; rm -rf "$test_dir"' EXIT HUP INT TERM
phases=${PHASES:-"unit collector compat render behaviour persist editor"}
cp "$project/"*.qml "$project/"*.js "$test_dir/"
for directory in decor edit monitor scripts assets audio-layers audio-particles visualizer-layers studio-profiles; do cp -R "$project/$directory" "$test_dir/"; done
[ -n "${STAGING:-}" ] && cp "$STAGING/"*.qml "$test_dir/" 2>/dev/null || true
cp "$project/tests/sysmon-studio-harness.qml" "$test_dir/shell.qml"
mkdir -p "$test_dir/tests"; cp "$project/tests/tst_sysmon_studio.qml" "$test_dir/tests/"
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
cp "$project/.studio-settings.ini" "$test_dir/.studio-settings.ini"
# A clean start: no stored design nor profiles from the live session.
python3 - "$test_dir/.studio-settings.ini" <<'PY'
import sys, re
p = sys.argv[1]; s = open(p).read()
s = re.sub(r"(?ms)^\[RoryMonitorStudio\]\n.*?(?=^\[|\Z)", "", s)
open(p, "w").write(s)
PY
cp "$test_dir/.studio-settings.ini" "$test_dir/clean.ini"
(echo '{"interval":500,"rory":false,"procs":false}'; sleep 2.2) | timeout 3 python3 "$project/scripts/rory-sysmon.py" > "$test_dir/template.jsonl" 2>/dev/null || true
python3 "$project/tests/sysmon-studio-fixture.py" "$test_dir/template.jsonl" 60 > "$test_dir/fixture.jsonl"
mkdir -p "$test_dir/runtime" "$test_dir/out"; chmod 700 "$test_dir/runtime"
status=0
for phase in $phases; do
    case "$phase" in
    unit)
        QT_PLUGIN_PATH= QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input "$test_dir/tests/tst_sysmon_studio.qml" > "$test_dir/unit.log" 2>&1 || status=1
        grep -E "^(FAIL|Totals)|Loc:" "$test_dir/unit.log" || true
        continue ;;
    collector)
        python3 "$project/tests/test_sysmon.py" > "$test_dir/collector.log" 2>&1 || status=1
        python3 "$project/tests/test_sysmon_studio_collector.py" >> "$test_dir/collector.log" 2>&1 || status=1
        grep -E "^(Ran|OK|FAILED|FAIL:|ERROR:)" "$test_dir/collector.log" || true
        continue ;;
    esac
    cp "$test_dir/clean.ini" "$test_dir/.studio-settings.ini"
    env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$test_dir/runtime" QT_QPA_PLATFORM=offscreen \
        QT_QUICK_BACKEND=${BACKEND:-rhi} SYSMON_STUDIO_PHASE="$phase" SYSMON_STUDIO_OUT="$test_dir/out" \
        SYSMON_STUDIO_FIXTURE="$test_dir/fixture.jsonl" SYSMON_STUDIO_THEME="${THEME:-sakura}" RORY_SYSMON_DISABLED=1 \
        timeout 120 qs --no-color -p "$test_dir/shell.qml" > "$test_dir/$phase.log" 2>&1 || true
    grep -E "CHECK FAILED|SYSMON_STUDIO_|TypeError|ReferenceError|Binding loop|Error:|error:|Cannot|Unable" "$test_dir/$phase.log" | head -40 || true
    if ! grep -q "SYSMON_STUDIO_PASS" "$test_dir/$phase.log" || grep -qE "TypeError|ReferenceError|Binding loop" "$test_dir/$phase.log"; then status=1; fi
    if [ "$phase" = compat ]; then
        python3 "$project/tests/sysmon-studio-compare.py" "$test_dir/out" || status=1
    fi
done
[ -n "${KEEP_OUT:-}" ] && cp -r "$test_dir/out/." "$KEEP_OUT/" 2>/dev/null || true
exit $status
