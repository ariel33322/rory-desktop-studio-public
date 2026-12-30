#!/bin/sh
# Studio amplio + propiedades del dock: prueba REAL en Wayland con una instancia AISLADA
# de la copia de trabajo (copias de los datos actuales; nada del Rory en uso cambia).
# Ratón virtual; espacio de trabajo vacío y vuelta al original; reinicio intermedio
# de la instancia para comprobar la persistencia. OUT=directorio de capturas.
set -u
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
out=${OUT:-/tmp/rory-dockstudio-wayland-out}
mkdir -p "$out"
pos=$(hyprctl cursorpos)
ws0=$(hyprctl activeworkspace | sed -n '1s/^workspace \([0-9-]*\) .*/\1/p')
wst=$(for n in 77 78 79 9 8; do hyprctl workspaces | grep -q "^workspace $n " || { echo $n; break; }; done)
export STATE="$out/.instancia"
d=$(mktemp -d "${TMPDIR:-/tmp}/rory-dockstudio.XXXXXX")
cleanup() { [ -n "$ws0" ] && hyprctl dispatch "hl.dsp.focus({workspace=$ws0})" >/dev/null 2>&1; hyprctl dispatch "hl.dsp.cursor.move({x=${pos%,*},y=${pos#*, }})" >/dev/null 2>&1; command cp -f "$d/qs.log" "$out/qs.log" 2>/dev/null; KEEP=0 "$project/tests/dock-live.sh" stop; rm -rf "$d"; }
trap cleanup EXIT HUP INT TERM
"$project/tests/dock-live.sh" start "$d" >/dev/null || exit 1
sleep 6
[ -n "$wst" ] && hyprctl dispatch "hl.dsp.focus({workspace=$wst})" >/dev/null && sleep 1.2
python3 "$project/tests/dockstudio-wayland.py" "$d/shell.qml" "$project/tests" "$out"; s1=$?
KEEP=1 "$project/tests/dock-live.sh" stop; sleep 1
KEEPDATA=1 "$project/tests/dock-live.sh" start "$d" >/dev/null || exit 1
sleep 6
python3 "$project/tests/dockstudio-wayland.py" "$d/shell.qml" "$project/tests" "$out" --after-restart; s2=$?
grep -E "TypeError|ReferenceError|Binding loop|is not a type|unavailable" "$d/qs.log" | sort | uniq -c | head -20
[ $s1 -eq 0 ] && [ $s2 -eq 0 ]
