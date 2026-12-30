#!/bin/sh
# Rory Bar Studio fase 6 · «Editar en el escritorio» REAL para barras y menús en
# la sesión Wayland, con una instancia AISLADA. Ratón virtual (uinput): mover y
# redimensionar una capa de una barra y de un menú, deshacer, y comprobar que
# hacer clic en un control del menú mientras se edita lo SELECCIONA sin ejecutar
# nada (el Wi-Fi real no cambia). Sin teclado. Devuelve el cursor y cierra todo.
set -u
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
code=${CODE:-$project}
out=${OUT:-/tmp/rory-bar6-edit-out}
mkdir -p "$out"
pos=$(hyprctl cursorpos)
d=$(mktemp -d "${TMPDIR:-/tmp}/rory-bar6-edit.XXXXXX")
pid=""
cleanup() { hyprctl dispatch "hl.dsp.cursor.move({x=${pos%,*},y=${pos#*, }})" >/dev/null 2>&1; [ -n "$pid" ] && kill "$pid" 2>/dev/null; sleep .5; command cp -f "$d/qs.log" "$out/qs.log" 2>/dev/null; rm -rf "$d"; }
trap cleanup EXIT HUP INT TERM
cp "$code/"*.qml "$code/"*.js "$d/"
cp -R "$code/decor" "$code/edit" "$code/monitor" "$code/assets" "$code/scripts" "$d/"
command cp -f "$project/tests/bar6-edit.qml" "$d/shell.qml"
mkdir -p "$d/data"
RORY_BAR_SESSION_DRYRUN=1 XDG_DATA_HOME="$d/data" qs -n -d -p "$d/shell.qml" >"$d/qs.log" 2>&1
for i in 1 2 3 4 5 6 7 8 9 10; do pid=$(pgrep -f "^qs -n -d -p $d/shell.qml" || true); [ -n "$pid" ] && break; sleep .5; done
[ -z "$pid" ] && { echo "no arrancó"; cat "$d/qs.log"; exit 1; }
sleep 3
t() { qs ipc -p "$d/shell.qml" call bar6edit "$@"; }
js() { python3 -c "import json,sys; d=json.loads(sys.argv[1]); print(eval(sys.argv[2]))" "$1" "$2"; }
move() { hyprctl dispatch "hl.dsp.cursor.move({x=$1,y=$2})" >/dev/null; sleep "${3:-.5}"; }
drag() { python3 "$project/tests/bar6-drag.py" "$1" "$2"; sleep .8; }
status=0
expect() { if [ "$1" = "$2" ]; then echo "  ok   $3"; else echo "  FALLO $3 (esperado «$2», obtenido «$1»)"; status=1; fi; }
ok() { if [ "$1" = "True" ] || [ "$1" = "1" ]; then echo "  ok   $2"; else echo "  FALLO $2"; status=1; fi; }
wifi0=$(nmcli -t radio wifi 2>/dev/null)
t setup >/dev/null; sleep 2

for which in bar menu; do
  echo "· Editar en el escritorio: $which"
  if [ $which = bar ]; then t editBar true; else t editMenu true; fi
  sleep 2
  e=$(t editing); echo "  estado: $e"
  ok "$(js "$e" "d['$which']")" "la superficie está en modo edición"
  r=$(t layerRect $which); g0=$(t layerGeo $which)
  [ -z "$r" ] && { echo "  FALLO sin superficie"; status=1; continue; }
  grim -g "$(js "$r" 'str(max(0,d["x"]-60))+","+str(max(0,d["y"]-40))') 320x120" "$out/$which-antes.png"
  # Mover: arrastrar desde el centro de la capa.
  move $(js "$r" 'd["x"]+d["w"]//2') $(js "$r" 'd["y"]+d["h"]//2') .6
  if [ $which = menu ]; then mdx=-50; else mdx=50; fi
  moved=$(drag $mdx 6)
  g1=$(t layerGeo $which)
  echo "  arrastre real $moved px → capa $(js "$g0" '(d["x"],d["y"])') → $(js "$g1" '(d["x"],d["y"])')"
  ok "$(js "$g1" "str(abs(d['x']-($(js "$g0" 'd["x"]')+$mdx))<=8 and abs(d['y']-($(js "$g0" 'd["y"]')+6))<=8)")" "la capa se movió con el arrastre real"
  grim -g "$(js "$r" 'str(max(0,d["x"]-60))+","+str(max(0,d["y"]-40))') 320x120" "$out/$which-movida.png"
  # Redimensionar: tirador de la esquina inferior derecha.
  r=$(t layerRect $which)
  move $(js "$r" 'd["x"]+d["w"]') $(js "$r" 'd["y"]+d["h"]') .6
  sized=$(drag 24 10)
  g2=$(t layerGeo $which)
  echo "  tirador $sized px → tamaño $(js "$g1" '(d["w"],d["h"])') → $(js "$g2" '(d["w"],d["h"])')"
  ok "$(js "$g2" "str(d['w']>$(js "$g1" 'd["w"]')+10 and d['h']>$(js "$g1" 'd["h"]')+4)")" "la capa se redimensionó con el tirador"
  # Deshacer dos veces: vuelve a la geometría inicial.
  t undo; t undo; sleep .6
  expect "$(t layerGeo $which)" "$g0" "deshacer recupera la posición y el tamaño"
  if [ $which = menu ]; then
    # Clic real en el interruptor de Wi-Fi del menú MIENTRAS se edita: se selecciona, no se ejecuta.
    c=$(t ctlRect); p0=$(t pending)
    if [ -n "$c" ] && [ "${c#\{}" != "$c" ]; then
      move $(js "$c" 'd["x"]+d["w"]-20') $(js "$c" 'd["y"]+d["h"]//2') .6
      python3 "$project/tests/bar3-click.py" left; sleep .8
      expect "$(t pending)" "$p0" "editar el interruptor no envía nada al servicio"
      echo "  selección tras el clic: $(t selection)"
    else echo "  FALLO no se encontró el interruptor ($c)"; status=1; fi
    t editMenu false
  else t editBar false; fi
  sleep 1
done
expect "$(nmcli -t radio wifi 2>/dev/null)" "$wifi0" "el Wi-Fi real no cambió"
t clear
grep -E "TypeError|ReferenceError|Binding loop|is not a type" "$d/qs.log" | sort | uniq -c | head
[ $status = 0 ] && echo "RORY_BAR6_EDIT_PASS" || echo "RORY_BAR6_EDIT_FAIL"
exit $status
