#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
run=$(mktemp -d "${TMPDIR:-/tmp}/rory-panel-ownership.XXXXXX")
trap 'rm -rf "$run"' EXIT HUP INT TERM
mkdir -m 700 "$run/runtime"
/usr/lib/qt6/bin/qmllint "$here/RoryBar.qml" "$here/BarMenuHost.qml" "$here/tests/tst_bar_panel_ownership.qml"
python3 "$here/tests/test_bar_panel_ownership.py"
env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$run/runtime" \
    QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
    /usr/lib/qt6/bin/qmltestrunner -input "$here/tests/tst_bar_panel_ownership.qml"
