#!/bin/sh
# Rory Clock Studio resource use: CPU seconds and peak RSS of an offscreen shell
# running only the clock for SECONDS (default 20) per case. Real timers run.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
seconds=${SECONDS_PER_CASE:-20}
cases=${CASES:-"legacy studio animated feed audio"}
test_dir=$(mktemp -d /tmp/rory-clock-perf.XXXXXX)
trap '[ -n "${KEEP_DIR:-}" ] && cp -r "$test_dir" "$KEEP_DIR"; rm -rf "$test_dir"' EXIT HUP INT TERM
cp "$project/"*.qml "$project/"*.js "$test_dir/"
cp -R "$project/decor" "$project/monitor" "$test_dir/"
for directory in audio-layers audio-particles visualizer-layers studio-profiles scripts assets; do cp -R "$project/$directory" "$test_dir/"; done
cp "$project/tests/clock-studio-harness.qml" "$test_dir/shell.qml"
cp "$project/.clock-settings.ini" "$test_dir/.clock-settings.ini"
# LIVE=1: real Wayland session (layer-shell clock under the windows, vsync, GPU).
[ -n "${LIVE:-}" ] || python3 - "$test_dir" <<'PY'
from pathlib import Path
import sys
for name in ("ClockWidget.qml", "ClockEditor.qml"):
  p = Path(sys.argv[1]) / name; s = p.read_text()
  s = s.replace("import QtQuick\n", "import QtQuick\nimport QtQuick.Window\n", 1)
  s = s.replace("PanelWindow {", "Window {", 1).replace("    screen: modelData", "    width: modelData.width; height: modelData.height", 1)
  start = s.index("    anchors { top: true;"); i = s.index("    mask: Region {"); depth = 0
  while True:
      if s[i] == "{": depth += 1
      if s[i] == "}":
          depth -= 1
          if depth == 0: break
      i += 1
  keep = [l for l in s[start:s.index("    mask: Region {")].split("\n") if "visible:" in l or "property" in l]
  p.write_text(s[:start] + "\n".join(keep) + "\n" + s[i + 1:])
PY
mkdir -p "$test_dir/runtime"; chmod 700 "$test_dir/runtime"
tick=$(getconf CLK_TCK)
printf "%-10s %10s %12s %12s %10s\n" caso "CPU (s)" "CPU (%)" "RSS máx (kB)" "GPU (%)"
# GPU busy time of the process from DRM fdinfo (each client id counted once).
gpu_ns() { for f in /proc/"$1"/fdinfo/*; do awk '/^drm-client-id/{id=$2} /^drm-engine-render/{print id, $2}' "$f" 2>/dev/null; done | sort -u -k1,1 | awk '{s+=$2} END{print s+0}'; }
for c in $cases; do
    if [ -n "${LIVE:-}" ]; then
        CLOCK_STUDIO_PHASE="perf-$c" qs --no-color -p "$test_dir/shell.qml" > "$test_dir/$c.log" 2>&1 &
    else
    env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$test_dir/runtime" QT_QPA_PLATFORM=offscreen \
        QT_QUICK_BACKEND=${BACKEND:-software} CLOCK_STUDIO_PHASE="perf-$c" qs --no-color -p "$test_dir/shell.qml" > "$test_dir/$c.log" 2>&1 &
    fi
    launcher=$!
    pid=""
    for _ in $(seq 1 100); do
        pid=""
        for candidate in $(pgrep -f -- "-p $test_dir/shell.qml" || true); do
            tr '\0' '\n' < "/proc/$candidate/environ" 2>/dev/null | grep -qx "CLOCK_STUDIO_PHASE=perf-$c" && pid=$candidate
        done
        grep -q "PERF_READY" "$test_dir/$c.log" 2>/dev/null && [ -n "$pid" ] && break
        sleep 0.1
    done
    sleep 2
    read -r a < "/proc/$pid/stat"; t0=$(echo "$a" | awk '{print $14+$15}'); g0=$(gpu_ns "$pid")
    peak=0; n=0
    while [ "$n" -lt "$seconds" ]; do
        r=$(awk '/VmRSS/{print $2}' "/proc/$pid/status"); [ "$r" -gt "$peak" ] && peak=$r
        sleep 1; n=$((n + 1))
    done
    read -r a < "/proc/$pid/stat"; t1=$(echo "$a" | awk '{print $14+$15}'); g1=$(gpu_ns "$pid")
    kill "$pid" 2>/dev/null || true; wait "$launcher" 2>/dev/null || true
    while kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
    awk -v c="$c" -v d=$((t1 - t0)) -v hz="$tick" -v s="$seconds" -v p="$peak" -v g=$((g1 - g0)) 'BEGIN{printf "%-10s %10.2f %11.2f%% %12d %9.2f%%\n", c, d/hz, d/hz/s*100, p, g/1e9/s*100}'
    grep -E "TypeError|ReferenceError" "$test_dir/$c.log" | head -3 || true
done
