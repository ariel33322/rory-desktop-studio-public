#!/bin/sh
# Monitoreo de IA (v2): pruebas del lector (Python) y de la interfaz (QML fuera de pantalla) en una copia temporal,
# con HOME, XDG_* y una CLI de Codex FALSOS. Nunca toca ~/.claude, ~/.codex ni los ajustes reales del monitor.
# STAGING=dir prueba los archivos de una copia de trabajo.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_dir=${STAGING:-$project}
status=0
echo "== lector (Python)"
python3 -IB "$source_dir/ai-monitor/test_monitor.py" 2>&1 | grep -E "^Ran|^OK|FAIL|ERROR|Error" || true
python3 -IB "$source_dir/ai-monitor/test_monitor.py" >/dev/null 2>&1 || status=1

echo "== interfaz (QML)"
scratch=$(mktemp -d /tmp/rory-aimon.XXXXXX)
trap '[ -n "${KEEP_DIR:-}" ] && cp -r "$scratch" "$KEEP_DIR"; rm -rf "$scratch"' EXIT HUP INT TERM
mkdir -p "$scratch/shell" "$scratch/home/bin" "$scratch/config/rory-ai-monitor" "$scratch/state/rory-ai-monitor"
mkdir -m 700 "$scratch/runtime"
cp "$source_dir/"*.qml "$source_dir/"*.js "$scratch/shell/"
cp -R "$source_dir/ai-monitor" "$source_dir/edit" "$source_dir/assets" "$scratch/shell/"
rm -rf "$scratch/shell/ai-monitor/__pycache__"
cp "$project/tests/tst_ai_monitor.qml" "$scratch/shell/shell.qml"
cat > "$scratch/home/bin/codex" <<'PY'
#!/usr/bin/python3 -I
import json, os, sys, time
count = os.path.join(os.environ["HOME"], "codex-calls")
n = int(open(count).read()) if os.path.exists(count) else 0
open(count, "w").write(str(n + 1))
if sys.argv[1:] != ["app-server"]:
    sys.exit(2)
for line in sys.stdin:
    msg = json.loads(line)
    if msg.get("method") == "initialize":
        print(json.dumps({"id": msg["id"], "result": {}}), flush=True)
    elif msg.get("method") == "account/rateLimits/read":
        now = int(time.time())
        w = lambda u, mins, r: {"usedPercent": u, "windowDurationMins": mins, "resetsAt": r}
        main = {"limitId": "codex", "primary": w(45 if n == 0 else 92, 300, now + 7300), "secondary": w(7, 10080, now + 86400 * 3), "planType": "plus"}
        extra = {"limitId": "codex_bengalfox", "limitName": "GPT-5.3-Codex-Spark", "primary": w(12, 300, now + 1800)}
        print(json.dumps({"id": msg["id"], "result": {"rateLimits": main, "rateLimitsByLimitId": {"codex": main, "codex_bengalfox": extra}, "accountId": "SECRET"}}), flush=True)
PY
cat > "$scratch/home/bin/agy" <<'SH'
#!/bin/sh
[ "$*" = "usage --json" ] || exit 2
echo '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","id":"gemini-weekly","remaining_fraction":0.0019,"reset_time":"2090-01-01T00:00:00Z"},{"window":"5h","id":"gemini-5h","remaining_fraction":0.6,"reset_time":"2090-01-01T00:00:00Z"}]},{"name":"Claude and GPT models","buckets":[{"window":"weekly","id":"other-weekly","remaining_fraction":1},{"window":"5h","id":"other-5h","remaining_fraction":1}]}]}}}'
SH
chmod +x "$scratch/home/bin/codex" "$scratch/home/bin/agy"
now=$(date +%s)
old=$((now - 2400))
printf '{"enabled":true,"show":true,"codexQuery":true,"codexQueryInterval":3600,"interval":5}' > "$scratch/config/rory-ai-monitor/settings.json"
# Última lectura de Claude Code de una sesión ya cerrada (hace 40 min), como la deja la línea de estado.
cat > "$scratch/state/rory-ai-monitor/quotas.json" <<EOF
{"claude":{"limits":{"session":{"id":"session","kind":"session","label":"Cuota de 5 horas","window":300,"used":62,"remaining":38,"reset":$((now + 6000)),"at":$old,"source":"statusline","model":null},
"week":{"id":"week","kind":"week","label":"Cuota semanal","window":10080,"used":14,"remaining":86,"reset":$((now + 300000)),"at":$old,"source":"statusline","model":null}},
"conn":{},"feed":$old,"model":"claude-opus-5-5"}}
EOF
env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE HOME="$scratch/home" PATH="$scratch/home/bin:/usr/bin:/bin" \
    XDG_CONFIG_HOME="$scratch/config" XDG_STATE_HOME="$scratch/state" XDG_RUNTIME_DIR="$scratch/runtime" XDG_DATA_HOME="$scratch/data" \
    QT_QPA_PLATFORM=offscreen timeout 150 qs --no-color -p "$scratch/shell/shell.qml" > "$scratch/run.log" 2>&1 || true
grep -E "AIMON_TEST|Failed to load|caused by|TypeError|ReferenceError|Binding loop|Cannot assign|is not defined|Unable to assign|QML .*Error|error:" "$scratch/run.log" | head -30 || true
if ! grep -q "AIMON_TEST_PASS" "$scratch/run.log" || grep -qE "AIMON_TEST_FAIL|Failed to load|TypeError|ReferenceError|Binding loop|Cannot assign" "$scratch/run.log"; then status=1; fi
[ -n "${SHOW_LOG:-}" ] && cat "$scratch/run.log"
exit $status
