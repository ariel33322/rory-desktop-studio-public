#!/bin/sh
# Studio › Fondos y perfiles with five components (clock, visualizer, monitor,
# phone, taskbar): switching wallpapers, copies, defaults, restart and the
# preservation of the live settings. Offscreen, temporary copies; live files
# are only read. STAGING=dir runs the files of a staging copy.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_dir=${STAGING:-$project}
test_dir=$(mktemp -d /tmp/rory-fondos-tests.XXXXXX)
trap '[ -n "${KEEP_DIR:-}" ] && cp -r "$test_dir" "$KEEP_DIR"; rm -rf "$test_dir"' EXIT HUP INT TERM
phases=${PHASES:-"five restart1 restart2 preserve"}
cp "$source_dir/"*.qml "$source_dir/"*.js "$test_dir/"
for directory in decor edit monitor scripts assets audio-layers audio-particles visualizer-layers studio-profiles; do cp -R "$source_dir/$directory" "$test_dir/"; done
cp "$project/tests/fondos-harness.qml" "$test_dir/shell.qml"
# Expected values for the preservation phase, read from the live files.
python3 - "$project" "$test_dir/expected.json" <<'PY'
import configparser, json, sys
p, out = sys.argv[1], sys.argv[2]
def ini(name, section, key):
    c = configparser.RawConfigParser(); c.optionxform = str; c.read(f"{p}/{name}")
    raw = c[section][key]
    return json.loads(raw) if raw.startswith('"') else raw
assoc = json.loads(ini(".studio-associations.ini", "RoryStudioAssociations", "data"))
phone = json.load(open(f"{p}/.phone-settings.json"))
json.dump({"entries": json.dumps(assoc["entries"], separators=(",", ":")), "defaults": assoc["defaults"],
           "monitor": ini(".studio-settings.ini", "RoryMonitorStudio", "data"),
           "key": ini(".studio-settings.ini", "RoryMonitorStudio", "current"),
           "phone": json.dumps(phone["settings"], separators=(",", ":")),
           "taskbars": json.dumps(json.loads(ini(".taskbars.ini", "Taskbars", "data")), separators=(",", ":"))},
          open(out, "w"), ensure_ascii=False)
PY
phone_data=${PHONE_DATA:-$HOME/.local/share/quickshell/by-shell/$(printf '%s' "$HOME/crimson-noir/shell.qml" | md5sum | cut -d' ' -f1)}
mkdir -p "$test_dir/runtime" "$test_dir/out"; chmod 700 "$test_dir/runtime"
status=0
for phase in $phases; do
    case "$phase" in
    five|restart1)
        rm -f "$test_dir"/.*.ini "$test_dir/.phone-settings.json"
        rm -rf "$test_dir/phone-data"; mkdir -p "$test_dir/phone-data"
        echo "file:///tmp/inicio-original.png" > "$test_dir/phone-data/fondo.txt"
        echo "file:///tmp/bloqueo-original.png" > "$test_dir/phone-data/fondo-bloqueo.txt" ;;
    preserve)
        rm -f "$test_dir"/.*.ini "$test_dir/.phone-settings.json"
        for f in .studio-settings.ini .studio-associations.ini .clock-settings.ini .taskbars.ini .phone-settings.json .studio-profiles.ini .visualizer-layers.ini .audio-layers.ini .audio-particles.ini; do
            [ -f "$project/$f" ] && cp "$project/$f" "$test_dir/$f"
        done
        rm -rf "$test_dir/phone-data"; mkdir -p "$test_dir/phone-data"
        cp "$phone_data/fondo.txt" "$phone_data/fondo-bloqueo.txt" "$test_dir/phone-data/"
        key=$(python3 -c "import json;print(json.load(open('$test_dir/expected.json'))['key'])")
        printf '[RoryWallpaper]\nimageUrl=%s\n' "$key" > "$test_dir/.wallpaper-settings.ini" ;;
    esac
    env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$test_dir/runtime" QT_QPA_PLATFORM=offscreen \
        FONDOS_PHASE="$phase" FONDOS_OUT="$test_dir/out" FONDOS_EXPECTED="$test_dir/expected.json" RORY_PHONE_DATA="$test_dir/phone-data" RORY_SYSMON_DISABLED=1 \
        timeout 120 qs --no-color -p "$test_dir/shell.qml" > "$test_dir/$phase.log" 2>&1 || true
    if [ "$phase" = preserve ]; then
        for f in fondo.txt fondo-bloqueo.txt; do cmp -s "$phone_data/$f" "$test_dir/phone-data/$f" || { echo "CHECK FAILED: phone $f changed"; status=1; }; done
    fi
    grep -E "CHECK FAILED|FONDOS_|TypeError|ReferenceError|Binding loop" "$test_dir/$phase.log" | head -40 || true
    if ! grep -q "FONDOS_PASS" "$test_dir/$phase.log" || grep -qE "TypeError|ReferenceError|Binding loop" "$test_dir/$phase.log"; then status=1; fi
done
exit $status
