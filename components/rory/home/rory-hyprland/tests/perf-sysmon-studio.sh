#!/bin/sh
# Rory System Monitor Studio resource use: CPU of the shell plus its collector
# (scripts/rory-sysmon.py), peak RSS and GPU busy time, SECONDS_PER_CASE
# (default 20) per case, real collector and timers. Cases: original overlay,
# migrated + static indicators, history graphs, neon + animations, 40
# distributed indicators. LIVE=1 runs on the real Wayland session (temporary
# extra shell; the running Rory instance is not touched).
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
seconds=${SECONDS_PER_CASE:-20}
cases=${CASES:-"original static history neon many"}
test_dir=$(mktemp -d /tmp/rory-sysmon-perf.XXXXXX)
trap '[ -n "${KEEP_DIR:-}" ] && cp -r "$test_dir" "$KEEP_DIR"; rm -rf "$test_dir"' EXIT HUP INT TERM
cp "$project/"*.qml "$project/"*.js "$test_dir/"
for directory in decor monitor scripts assets audio-layers audio-particles visualizer-layers studio-profiles; do cp -R "$project/$directory" "$test_dir/"; done
[ -n "${STAGING:-}" ] && cp "$STAGING/"*.qml "$test_dir/" 2>/dev/null || true
cp "$project/tests/sysmon-studio-harness.qml" "$test_dir/shell.qml"
python3 - "$project/.studio-settings.ini" "$test_dir/.studio-settings.ini" <<'PY'
import sys, re
s = open(sys.argv[1]).read()
s = re.sub(r"\n\[RoryMonitorStudio\][^\[]*", "\n", s)
open(sys.argv[2], "w").write(s)
PY
cp "$test_dir/.studio-settings.ini" "$test_dir/clean.ini"
[ -n "${LIVE:-}" ] || python3 - "$test_dir" <<'PY'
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
    s = p.read_text().replace("import QtQuick\n", "import QtQuick\nimport QtQuick.Window\n", 1).replace("PanelWindow {", "Window {", 1)
    for key in ("    anchors {", "    margins {", "    mask: Region {"):
        while key in s:
            a = s.index(key); s = s[:a] + s[block(s, a):]
    s = re.sub(r"\n    (screen: modelData|exclusionMode:[^\n]*|WlrLayershell\.[^\n]*)", "", s)
    s = s.replace("    implicitWidth:", "    width:").replace("    implicitHeight:", "    height:")
    p.write_text(s)
PY
(echo '{"interval":500,"rory":false,"procs":false}'; sleep 1.2) | timeout 2 python3 "$project/scripts/rory-sysmon.py" > "$test_dir/fixture.jsonl" 2>/dev/null || true
mkdir -p "$test_dir/runtime"; chmod 700 "$test_dir/runtime"
tick=$(getconf CLK_TCK)
printf "%-9s %9s %9s %9s %13s %8s\n" caso "qs (%)" "colector" "total (%)" "RSS máx (kB)" "GPU (%)"
gpu_ns() { for f in /proc/"$1"/fdinfo/*; do awk '/^drm-client-id/{id=$2} /^drm-engine-render/{print id, $2}' "$f" 2>/dev/null; done | sort -u -k1,1 | awk '{s+=$2} END{print s+0}'; }
cpu_of() { [ -n "$1" ] && [ -r "/proc/$1/stat" ] && awk '{print $14+$15}' "/proc/$1/stat" || echo 0; }
for c in $cases; do
    cp "$test_dir/clean.ini" "$test_dir/.studio-settings.ini"
    if [ -n "${LIVE:-}" ]; then
        SYSMON_STUDIO_PHASE="perf-$c" SYSMON_STUDIO_FIXTURE="$test_dir/fixture.jsonl" qs --no-color -p "$test_dir/shell.qml" > "$test_dir/$c.log" 2>&1 &
    else
        env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$test_dir/runtime" QT_QPA_PLATFORM=offscreen \
            QT_QUICK_BACKEND=${BACKEND:-software} SYSMON_STUDIO_PHASE="perf-$c" SYSMON_STUDIO_FIXTURE="$test_dir/fixture.jsonl" \
            qs --no-color -p "$test_dir/shell.qml" > "$test_dir/$c.log" 2>&1 &
    fi
    launcher=$!
    pid=""
    for _ in $(seq 1 150); do
        pid=""
        for candidate in $(pgrep -f -- "-p $test_dir/shell.qml" || true); do
            tr '\0' '\n' < "/proc/$candidate/environ" 2>/dev/null | grep -qx "SYSMON_STUDIO_PHASE=perf-$c" && pid=$candidate
        done
        grep -q "PERF_READY" "$test_dir/$c.log" 2>/dev/null && [ -n "$pid" ] && break
        sleep 0.1
    done
    sleep 3
    child=$(pgrep -P "$pid" -f rory-sysmon.py | head -1 || true)
    t0=$(cpu_of "$pid"); k0=$(cpu_of "$child"); g0=$(gpu_ns "$pid")
    peak=0; n=0
    while [ "$n" -lt "$seconds" ]; do
        r=$(awk '/VmRSS/{print $2}' "/proc/$pid/status"); [ "$r" -gt "$peak" ] && peak=$r
        sleep 1; n=$((n + 1))
    done
    t1=$(cpu_of "$pid"); k1=$(cpu_of "$child"); g1=$(gpu_ns "$pid")
    kill "$pid" 2>/dev/null || true; wait "$launcher" 2>/dev/null || true
    while kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
    awk -v c="$c" -v d=$((t1 - t0)) -v k=$((k1 - k0)) -v hz="$tick" -v s="$seconds" -v p="$peak" -v g=$((g1 - g0)) \
        'BEGIN{printf "%-9s %8.2f%% %8.2f%% %8.2f%% %13d %7.2f%%\n", c, d/hz/s*100, k/hz/s*100, (d+k)/hz/s*100, p, g/1e9/s*100}'
    grep -E "PERF_READY" "$test_dir/$c.log" | sed 's/^.*PERF_READY/   /' | head -1
    grep -E "FRAMES" "$test_dir/$c.log" | sed 's/^.*FRAMES/   cuadros en 10 s:/' | tail -2
    [ -n "${TWEENS:-}" ] && grep TWEEN "$test_dir/$c.log" | sort | uniq -c | sort -rn | head -5
    grep -E "TypeError|ReferenceError|Binding loop" "$test_dir/$c.log" | head -3 || true
done
