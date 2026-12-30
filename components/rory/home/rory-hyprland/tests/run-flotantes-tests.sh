#!/bin/sh
# Lógica del buscador y del selector de ventanas, y modos con Hyprland simulado. No toca la sesión.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
dir=$(mktemp -d /tmp/rory-flotantes-tests.XXXXXX)
trap 'rm -rf "$dir"' EXIT HUP INT TERM
cp "$project/flotantes/Escritorio.js" "$project/tests/tst_flotantes.qml" "$dir/"
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input "$dir/tst_flotantes.qml"
python3 "$project/tests/test_modo_escritorio.py"
python3 "$project/tests/test_flotantes_scripts.py"
