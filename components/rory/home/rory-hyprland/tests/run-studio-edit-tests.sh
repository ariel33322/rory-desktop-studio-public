#!/bin/sh
# Sistema común de edición de Rory Desktop Studio: motor de guías/ajuste (StudioSnap.js)
# y núcleo común (edit/EditBus.qml) con adaptadores de prueba. Sin ventanas ni servicios.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
test_dir=$(mktemp -d /tmp/rory-studio-edit-tests.XXXXXX)
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
mkdir "$test_dir/runtime"; chmod 700 "$test_dir/runtime"
run() {
    rm -rf "$test_dir/t"; mkdir "$test_dir/t"
    cp "$project/"*.js "$test_dir/t/"; cp -R "$project/edit" "$test_dir/t/"
    cp "$project/tests/$1" "$test_dir/t/shell.qml"
    status=0
    env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR="$test_dir/runtime" QT_QPA_PLATFORM=offscreen timeout 30 qs --no-color -n -p "$test_dir/t/shell.qml" > "$test_dir/out.log" 2>&1 || status=$?
    grep -E "$2_(PASS|FAIL)|Error" "$test_dir/out.log" || true
    [ "$status" -eq 0 ] || exit "$status"
    grep -q "$2_PASS" "$test_dir/out.log" && ! grep -q "$2_FAIL" "$test_dir/out.log" || exit 1
}
run tst_studio_snap.qml STUDIO_SNAP
run tst_studio_edit.qml STUDIO_EDIT
echo "RORY_STUDIO_EDIT_TESTS_PASS"
