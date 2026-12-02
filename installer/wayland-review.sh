#!/usr/bin/env bash
# Graphical review only. No modification to the current home, Hyprland settings or keyring.
set -euo pipefail
if [[ $# != 1 || ! -f "$1" ]]; then
  printf 'Usage: %s /path/to/authorized-avatar.vrm\n' "$0" >&2
  exit 2
fi
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
avatar=$(realpath -- "$1")
: "${XDG_RUNTIME_DIR:?Open a terminal in the Hyprland session}"
: "${WAYLAND_DISPLAY:?Open a terminal in the Hyprland session}"
python3 - <<'PY'
import os, socket
path = os.path.join(os.environ['XDG_RUNTIME_DIR'], os.environ['WAYLAND_DISPLAY'])
with socket.socket(socket.AF_UNIX) as sock:
    sock.settimeout(2)
    try:
        sock.connect(path)
    except OSError as error:
        raise SystemExit(f'Wayland unavailable: {type(error).__name__}, errno {error.errno}')
PY
command -v dbus-run-session >/dev/null
trial=$(mktemp -d "$XDG_RUNTIME_DIR/rory-alpha.XXXXXXXX")
chmod 700 "$trial"
export HOME="$trial/home"
mkdir -m 700 "$HOME" "$trial/ipc"
export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
export XDG_STATE_HOME="$HOME/.local/state" XDG_CACHE_HOME="$HOME/.cache"
export RORY_HOME="$trial/assistant" RORY_RUNTIME="$trial/ipc/core"
export RORY_AVATAR_SOCK="$trial/ipc/avatar/control.sock" RORY_SECRETS_BACKEND=file
# Keep the compositor instance so the phone can exercise its real Wayland
# focus/IPC. All on-disk settings and Quickshell config paths stay private.
: "${HYPRLAND_INSTANCE_SIGNATURE:?Open Ghostty inside the Hyprland session}"
export CRIMSON_NOIR_START_HIDDEN=1
unset CRIMSON_NOIR_DIR RORY_PHONE_SETTINGS RORY_STUDIO_SHELL RORY_DECOR_FILE
export RORY_PHONE_SETTINGS="$HOME/rory-hyprland/.phone-settings.json"
export RORY_STUDIO_SHELL="$HOME/rory-hyprland/shell.qml"
for name in ${!RORY_@}; do
  case "$name" in RORY_*_API_KEY|RORY_CHAT_DEBUG|RORY_ELEVENLABS_URL) unset "$name";; esac
done
mkdir -m 700 -p "$RORY_HOME/config"
printf '%s\n' '{"ai":{"simulate":true,"mode":"local"},"chat":{"shortcut":""},"voice":{"shortcut":"","mic_enabled":false,"wake":false,"tts_mode":"offline"}}' > "$RORY_HOME/config/settings.json"
chmod 600 "$RORY_HOME/config/settings.json"
cd "$root"
python3 install.py personalizada --componentes rory crimson-noir assistant --confirmar > "$trial/install.log"
export PATH="$HOME/.local/bin:$PATH"
rory-avatar import "$avatar" >/dev/null
printf 'Private review directory: %s\n' "$trial"
# Use the installed configuration as a template, with a private socket directory.
python3 - "$root/installer/review-dbus.conf" "$trial/ipc" > "$trial/dbus.conf" <<'PYBUS'
import sys
from pathlib import Path
from urllib.parse import quote
config = Path(sys.argv[1]).read_text()
print(config.replace('unix:tmpdir=/tmp', 'unix:dir=' + quote(sys.argv[2], safe='/')))
PYBUS
dbus-run-session --config-file="$trial/dbus.conf" -- bash --noprofile --norc -c '
set -e
qs -n -p "$HOME/rory-hyprland/shell.qml" > "$RORY_HOME/studio.log" 2>&1 &
studio=$!
qs -n -p "$HOME/crimson-noir/shell.qml" > "$RORY_HOME/crimson.log" 2>&1 &
crimson=$!
cleanup() { rory stop --all || true; kill "$studio" "$crimson" 2>/dev/null || true; wait "$studio" "$crimson" 2>/dev/null || true; }
trap cleanup EXIT
trap "exit 130" INT
trap "exit 143" HUP TERM
printf "%s\n" "$studio" "$crimson" > "$RORY_HOME/review-qs.pids"
rory start
rory chat open
printf "%s\n" "Review shell. Offline simulation active. Use rory diagnose for shareable output."   "Open only the isolated configurations. Type exit to stop the review."
bash --noprofile --norc -i
'
