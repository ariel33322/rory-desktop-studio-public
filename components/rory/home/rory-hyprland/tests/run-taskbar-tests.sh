#!/bin/sh
# Rory Bar Studio fase 1: motor modular fuera de pantalla, copia temporal.
# STAGING=dir prueba los archivos de una copia de trabajo.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_dir=${STAGING:-$project}
scratch=$(mktemp -d /tmp/rory-taskbars.XXXXXX)
trap '[ -n "${KEEP_DIR:-}" ] && cp -r "$scratch" "$KEEP_DIR"; rm -rf "$scratch"' EXIT HUP INT TERM
cp "$source_dir/"*.qml "$source_dir/"*.js "$scratch/"
cp -R "$source_dir/decor" "$source_dir/edit" "$source_dir/monitor" "$source_dir/assets" "$scratch/"
for dir in audio-layers audio-particles visualizer-layers studio-profiles; do cp -R "$source_dir/$dir" "$scratch/"; done
cp "$project/tests/tst_taskbars.qml" "$scratch/shell.qml"
cp "$project/tests/BarPanelShim.qml" "$scratch/"
# Sin compositor no hay PanelWindow: misma superficie sobre el sustituto.
python3 - "$scratch/BarSurface.qml" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
s = s.replace("PanelWindow {", "BarPanelShim {", 1)
s = re.sub(r"(?m)^    screen: output\n", "", s)
s = re.sub(r"(?m)^    WlrLayershell\.[^\n]*\n", "", s)
open(p, "w").write(s)
PY
printf '[RoryWallpaper]\nvisualizerEnabled=false\nvisualizerTestMode=true\n' > "$scratch/.wallpaper-settings.ini"
# Catálogo v1 con una barra (como lo guardaba el motor anterior).
python3 - "$scratch/.taskbars.ini" <<'PY'
import json, sys
bar = {"id":"legacy","name":"Anterior","enabled":True,"theme":"crimson","edge":"top","orientation":"horizontal","output":"",
 "width":720,"height":48,"x":50,"y":90,"margin":8,"inset":4,"spacing":6,"padding":6,"background":"#231820","opacity":.94,
 "border":"#795164","borderWidth":1,"radius":12,"iconColor":"#f4d9e7","textColor":"#f4e6ee","activeColor":"#824259",
 "iconSize":22,"textSize":13,"shadow":4,"blur":False,"autohide":False,"hideCovered":False,"duration":170,"delay":500,"trigger":4,
 "modules":[{"id":m,"enabled":m!="media"} for m in ["workspaces","windows","launcher","clock","audio","battery","network","tray","media"]],
 "workspaceGap":4,"groupWindows":True,"favorites":"","launcher":"","date":True,"hour24":True,"dateFormat":"ddd dd MMM",
 "volumeStep":5,"hideBattery":True,"network":"","hideMedia":True,
 "center":{"enabled":True,"theme":"crimson","width":510,"height":820,"x":0,"y":8,"opacity":.95,"background":"#130a11","border":"#8a2445","accent":"#e94978",
   "borderWidth":1,"radius":20,"spacing":12,"iconSize":23,"duration":0,"decorative":True,"decoration":"","closeAfterAction":True,"openOnHover":False,
   "cards":[{"id":c,"enabled":True} for c in ["wifi","bluetooth","media","brightness","volume","kde"]],
   "quick":[{"id":q,"enabled":True} for q in ["flash","airplane","dnd","power","record","night","capture","settings"]]},
 "hoverColor":"#604457","easing":"cubic","entrance":"fade","slide":14,"hoverScale":1}
doc = {"version":1,"layouts":[{"id":"global","name":"Global","bars":[bar]}]}
raw = json.dumps(json.dumps(doc, separators=(",",":")))
open(sys.argv[1],"w").write("[Taskbars]\ndata=" + raw + "\n")
open(sys.argv[1]+".v1","w").write(json.dumps(doc, separators=(",",":")))
PY
mkdir -m 700 "$scratch/runtime"
status=0
for phase in exercise restart; do
    env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$scratch/runtime" \
        QT_QPA_PLATFORM=offscreen RORY_TASKBAR_PHASE="$phase" RORY_SYSMON_DISABLED=1 \
        timeout 60 qs --no-color -p "$scratch/shell.qml" > "$scratch/$phase.log" 2>&1 || true
    grep -E "TASKBAR_TEST|TypeError|ReferenceError|Binding loop|Cannot assign" "$scratch/$phase.log" | head -20 || true
    if ! grep -q "TASKBAR_TEST_PASS" "$scratch/$phase.log" || grep -qE "TASKBAR_TEST_FAIL|TypeError|ReferenceError|Binding loop|Cannot assign" "$scratch/$phase.log"; then status=1; fi
done
# El documento v1 original queda guardado intacto para restaurarlo.
python3 - "$scratch/.taskbars.ini" <<'PY' || status=1
import configparser, json, sys
c = configparser.RawConfigParser(); c.optionxform = str; c.read(sys.argv[1])
v = lambda k: json.loads(c["Taskbars"][k]) if c["Taskbars"][k].startswith('"') else c["Taskbars"][k]
orig = open(sys.argv[1]+".v1").read()
ok = v("dataV1") == orig and json.loads(v("data"))["version"] == 4
print(("  v1 conservado intacto en dataV1: " + ("sí" if ok else "NO")))
sys.exit(0 if ok else 1)
PY
exit $status
