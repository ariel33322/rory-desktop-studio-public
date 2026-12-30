#!/bin/sh
# Rory Clock Studio: engine unit tests, pixel compatibility of the converted
# design, behaviour (AM/PM, time changes, animations), editor and persistence.
# Everything runs offscreen on temporary copies; live INIs are only read.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
test_dir=$(mktemp -d /tmp/rory-clock-studio-tests.XXXXXX)
trap '[ -n "${KEEP_DIR:-}" ] && cp -r "$test_dir" "$KEEP_DIR"; rm -rf "$test_dir"' EXIT HUP INT TERM
phases=${PHASES:-"unit compat behaviour editor persist"}
cp "$project/"*.qml "$project/"*.js "$test_dir/"
cp -R "$project/decor" "$project/edit" "$project/monitor" "$test_dir/"
for directory in audio-layers audio-particles visualizer-layers studio-profiles scripts assets; do cp -R "$project/$directory" "$test_dir/"; done
cp "$project/tests/clock-studio-harness.qml" "$test_dir/shell.qml"
cp "$project/tests/tst_clock_studio.qml" "$test_dir/" 2>/dev/null || true
# Native panels become plain windows offscreen; the clock timer is frozen so
# every capture shows the same instant.
python3 - "$test_dir" <<'PY'
from pathlib import Path
import sys
d = Path(sys.argv[1])
for name in ("ClockWidget.qml", "ClockEditor.qml"):
    p = d / name
    s = p.read_text().replace("import QtQuick\n", "import QtQuick\nimport QtQuick.Window\n", 1)
    s = s.replace("PanelWindow {", "Window {", 1)
    s = s.replace("    screen: modelData", "    width: modelData.width; height: modelData.height", 1)
    start = s.index("    anchors { top: true;")
    end = s.index("\n", s.index("    mask: Region {"))
    depth, i = 0, s.index("    mask: Region {")
    while True:
        c = s[i]
        if c == "{": depth += 1
        if c == "}":
            depth -= 1
            if depth == 0: break
        i += 1
    keep = s[s.index("\n", start) + 1:s.index("    mask: Region {")] if name == "ClockEditor.qml" else ""
    lines = [l for l in s[start:s.index("    mask: Region {")].split("\n") if "visible:" in l or "property" in l or "readonly" in l]
    s = s[:start] + "\n".join(lines) + "\n" + s[i + 1:]
    if name == "ClockWidget.qml":
        s = s.replace("        running: clock.visible\n        triggeredOnStart: true", "        running: false\n        triggeredOnStart: false", 1)
    p.write_text(s)
PY
cp "$project/.clock-settings.ini" "$test_dir/.clock-settings.ini"
# Fixture de «instalación»: tus perfiles tal cual, pero el diseño actual sin la
# sección [RoryClockStudio] (como quien nunca usó el estudio). Sin esto la prueba
# dependería de si TU diseño actual usa el estudio. Solo afecta a la copia temporal.
python3 - "$test_dir/.clock-settings.ini" <<'PY'
import sys, re
p = sys.argv[1]; s = open(p, encoding="utf-8").read()
s = re.sub(r"(?ms)^\[RoryClockStudio\]\n.*?(?=^\[|\Z)", "", s)
open(p, "w", encoding="utf-8").write(s)
PY
mkdir -p "$test_dir/runtime" "$test_dir/out"; chmod 700 "$test_dir/runtime"
status=0
for phase in $phases; do
    if [ "$phase" = unit ]; then
        QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input "$test_dir/tst_clock_studio.qml" 2>&1 | grep -E "^(FAIL|QWARN|Totals)|Loc:" || true
        QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input "$test_dir/tst_clock_studio.qml" >/dev/null 2>&1 || status=1
        continue
    fi
    env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$test_dir/runtime" QT_QPA_PLATFORM=offscreen \
        QT_QUICK_BACKEND=${BACKEND:-software} CLOCK_STUDIO_PHASE="$phase" CLOCK_STUDIO_OUT="$test_dir/out" \
        timeout 120 qs --no-color -p "$test_dir/shell.qml" > "$test_dir/$phase.log" 2>&1 || true
    grep -E "CHECK FAILED|CLOCK_STUDIO_|TypeError|ReferenceError|Binding loop|Error:|error:" "$test_dir/$phase.log" | head -40 || true
    if ! grep -q "CLOCK_STUDIO_PASS" "$test_dir/$phase.log" || grep -qE "TypeError|ReferenceError|Binding loop" "$test_dir/$phase.log"; then status=1; fi
    if [ "$phase" = shots ]; then [ -n "${KEEP_OUT:-}" ] && cp -r "$test_dir/out" "$KEEP_OUT"; continue; fi
    if [ "$phase" = compat ]; then
        python3 - "$test_dir/out" <<'PY' || status=1
from pathlib import Path
from PIL import Image, ImageChops
import sys
d = Path(sys.argv[1]); bad = 0
names = sorted(p.name[:-11] for p in d.glob("*-legacy.png"))
for n in names:
    a = Image.open(d / f"{n}-legacy.png").convert("RGBA"); b = Image.open(d / f"{n}-studio.png").convert("RGBA")
    if a.size != b.size: print(f"{n}: size {a.size} vs {b.size}"); bad += 1; continue
    # Compare what is visible: both captures composited over a dark and a light wallpaper.
    px = strong = 0
    for color in ((16, 9, 15, 255), (200, 200, 200, 255)):
        bg = Image.new("RGBA", a.size, color)
        diff = ImageChops.difference(Image.alpha_composite(bg, a).convert("RGB"), Image.alpha_composite(bg, b).convert("RGB"))
        values = list(diff.get_flattened_data() if hasattr(diff, "get_flattened_data") else diff.getdata())
        px = max(px, sum(1 for v in values if max(v) > 8)); strong = max(strong, sum(1 for v in values if max(v) > 48))
    ink = sum(1 for v in (a.get_flattened_data() if hasattr(a, "get_flattened_data") else a.getdata()) if v[3] > 8)
    print(f"compat {n}: {px} px differ by more than 8/255, {strong} by more than 48/255, of {ink} drawn px")
    if strong: bad += 1
print("COMPAT_RESULT", "PASS" if bad == 0 and names else "FAIL", len(names))
sys.exit(1 if bad or not names else 0)
PY
        [ -n "${KEEP_OUT:-}" ] && cp -r "$test_dir/out" "$KEEP_OUT" || true
    fi
done
[ "$status" -eq 0 ] && echo "CLOCK_STUDIO_TESTS_PASS" || echo "CLOCK_STUDIO_TESTS_FAIL"
exit "$status"
