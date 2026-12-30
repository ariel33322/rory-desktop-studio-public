#!/bin/sh
# Rory Bar Studio fase 5 · Rory Menu Studio en la sesión Wayland REAL, instancia
# AISLADA (copia temporal, catálogo propio). Clic real en un módulo → menú
# (solo calendario: no usa servicios), posición respecto al módulo y dentro de
# la pantalla, cierre real con Esc, con clic exterior (en una ventana propia de
# la prueba) y al retirar el puntero; controles con servicios SIMULADOS (clic
# real → pendiente → confirmado; nada llega al sistema), submenú encadenado,
# las 12 demostraciones (capturas con grim) y consumo comparado con la fase 4
# (BASELINE=dir con el código de la fase 4). Devuelve el cursor a su sitio y
# cierra todo al terminar.
set -u
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_dir=${STAGING:-$project}
out=${OUT:-/tmp/rory-bar5-wayland-out}
mkdir -p "$out"
pos=$(hyprctl cursorpos)
dirs=""; pids=""
start() {   # start <código> <shell de prueba>
  d=$(mktemp -d "${TMPDIR:-/tmp}/rory-bar5-wayland.XXXXXX")
  cp "$1/"*.qml "$1/"*.js "$d/"
  cp -R "$1/decor" "$1/edit" "$1/monitor" "$1/assets" "$1/scripts" "$d/"
  command cp -f "$2" "$d/shell.qml"
  mkdir -p "$d/data"
  RORY_BAR_SESSION_DRYRUN=1 XDG_DATA_HOME="$d/data" qs -n -d -p "$d/shell.qml" >"$d/qs.log" 2>&1
  p=""; for i in 1 2 3 4 5 6 7 8 9 10; do p=$(pgrep -f "^qs -n -d -p $d/shell.qml" || true); [ -n "$p" ] && break; sleep .5; done
  dirs="$dirs $d"; pids="$pids $p"; dir=$d; pid=$p
  sleep 2
}
cleanup() { hyprctl dispatch "hl.dsp.cursor.move({x=${pos%,*},y=${pos#*, }})" >/dev/null 2>&1; for p in $pids; do kill "$p" 2>/dev/null; done; for d in $dirs; do [ -f "$d/qs.log" ] && command cp -f "$d/qs.log" "$out/qs-$(basename $d).log"; rm -rf "$d"; done; }
trap cleanup EXIT HUP INT TERM
status=0
expect() { if [ "$1" = "$2" ]; then echo "  ok   $3"; else echo "  FALLO $3 (esperado «$2», obtenido «$1»)"; status=1; fi; }
ok() { if [ "$1" = "1" ]; then echo "  ok   $2"; else echo "  FALLO $2"; status=1; fi; }
js() { python3 -c "import json,sys; d=json.loads(sys.argv[1]); print(eval(sys.argv[2]))" "$1" "$2"; }
move() { hyprctl dispatch "hl.dsp.cursor.move({x=$1,y=$2})" >/dev/null; sleep "${3:-.5}"; }
click() { python3 "$project/tests/bar3-click.py" left; sleep "${1:-.6}"; }
# Centro actual del módulo (su ancho cambia con la hora).
modcenter() { wr=$(t widgetRect); cx=$(js "$wr" 'd["x"]+d["w"]//2'); cy=$(js "$wr" 'd["y"]+d["h"]//2'); }
key() { python3 "$project/tests/bar5-key.py" "$@"; sleep .6; }
# Esc SOLO si el menú indicado de la prueba está abierto y es el último de su cadena
# (tiene el teclado en exclusiva); si no, la tecla llegaría a otra ventana.
esc_to() { i=$(t info "$1"); if [ "$(js "$i" 'd.get("open") and d.get("top")')" = "True" ]; then key esc; else echo "  (Esc no enviado: el menú «$1» no está abierto)"; status=1; fi; }
pss() { awk '/^Pss:/{print int($2/1024)}' /proc/$pid/smaps_rollup; }
cpu() { a=$(awk '{print $14+$15}' /proc/$pid/stat); sleep "$1"; b=$(awk '{print $14+$15}' /proc/$pid/stat); echo "scale=2; ($b-$a)/$(getconf CLK_TCK)/$1*100" | bc; }
W=$(hyprctl monitors -j | python3 -c 'import json,sys;m=json.load(sys.stdin)[0];print(int(m["width"]/m["scale"]))')
H=$(hyprctl monitors -j | python3 -c 'import json,sys;m=json.load(sys.stdin)[0];print(int(m["height"]/m["scale"]))')
off() { move $((W - 40)) $((H / 2)) "${1:-.8}"; }
shot() { r=$1; x=$(js "$r" 'max(0,d["x"]-12)'); y=$(js "$r" 'max(0,d["y"]-12)'); w=$(js "$r" 'd["w"]+24'); h=$(js "$r" 'd["h"]+24'); grim -g "$x,$y ${w}x${h}" "$out/$2.png"; }
wifi_real() { nmcli -t radio wifi 2>/dev/null; }

# ---------------------------------------------------------------- referencia fase 4
if [ -n "${BASELINE:-}" ]; then
  start "$BASELINE" "$project/tests/bar4-wayland.qml"
  t4() { qs ipc -p "$dir/shell.qml" call bar4test "$@"; }
  off
  echo "· FASE 4 (referencia) memoria base: $(pss) MiB · CPU $(cpu 10)%"
  t4 legacy >/dev/null; sleep 4
  echo "· FASE 4 con 4 barras clásicas: PSS $(pss) MiB · CPU $(cpu 10)% (10 s, inactivo)"
  kill "$pid" 2>/dev/null; sleep 1
fi

start "$source_dir" "$project/tests/bar5-wayland.qml"
t() { qs ipc -p "$dir/shell.qml" call bar5test "$@"; }
off
echo "· FASE 5 memoria base: $(pss) MiB · CPU $(cpu 10)%"
t legacy >/dev/null; sleep 4
echo "· FASE 5 con las mismas 4 barras clásicas (sin menús abiertos): PSS $(pss) MiB · CPU $(cpu 10)% (10 s, inactivo)"
expect "$(t count)" "0" "ningún menú abierto: ninguna superficie de menú"
t clear; sleep 2
wifi0=$(wifi_real)

# ---------------------------------------------------------------- clic real en un módulo
echo "· Clic real en un módulo → menú (calendario; sin servicios)"
t setup >/dev/null; sleep 2
wr=$(t widgetRect); echo "  módulo: $wr"
cx=$(js "$wr" 'd["x"]+d["w"]//2'); cy=$(js "$wr" 'd["y"]+d["h"]//2')
move $cx $cy; click 1.0
i=$(t info cal); echo "  menú: $i"
expect "$(js "$i" 'd["open"]')" "True" "abierto con un clic real"
expect "$(js "$i" 'd["sim"]')" "False" "abierto desde la barra (servicios reales; el calendario no usa ninguno)"
ok "$(js "$i" '1 if d["x"] >= 0 and d["y"] >= 0 and d["x"]+d["w"] <= '$W' and d["y"]+d["h"] <= '$H' else 0')" "dentro de la pantalla"
wy=$(js "$wr" 'd["y"]'); wh=$(js "$wr" 'd["h"]')
ok "$(js "$i" '1 if (d["y"] >= '$((wy + wh))' or d["y"]+d["h"] <= '$wy') else 0')" "junto al módulo, sin taparlo ($(js "$i" 'd["place"]'))"
shot "$i" menu-calendario
esc_to cal
expect "$(js "$(t info cal)" 'd["open"]')" "False" "Esc real: se cierra"
sleep .6; expect "$(t count)" "0" "superficie destruida tras la animación"

echo "· Clic exterior real (en una ventana de la propia prueba)"
t showOutside true; sleep 1.2
orect=$(hyprctl clients -j | python3 -c 'import json,sys
for c in json.load(sys.stdin):
    if c["title"]=="rory-bar5-outside": print(c["at"][0]+c["size"][0]//2, c["at"][1]+c["size"][1]//2)')
echo "  ventana exterior en: $orect"
modcenter; move $cx $cy; click 1.0
[ "$(js "$(t info cal)" 'd["open"]')" = "True" ] || { echo "  (reintento: módulo $wr · $(t barAction))"; modcenter; move $cx $cy; click 1.0; }
expect "$(js "$(t info cal)" 'd["open"]')" "True" "reabierto"
if [ -n "$orect" ]; then
  move ${orect% *} ${orect#* }; click 1.0
  expect "$(js "$(t info cal)" 'd["open"]')" "False" "clic fuera: se cierra"
else echo "  FALLO no apareció la ventana exterior"; status=1; fi
t showOutside false; sleep .8

echo "· Abrir y cerrar con clics reales repetidos (toggle desde el módulo, interrupción)"
modcenter; move $cx $cy
for n in 1 2 3 4 5; do click .15; done; sleep 1
c=$(t count); echo "  instancias tras 5 clics rápidos: $c"
ok "$( [ "$c" -le 1 ] && echo 1 || echo 0)" "nunca más de una instancia del mismo menú"
t closeAll; sleep .8

# ---------------------------------------------------------------- controles con servicios simulados
echo "· Controles (servicios SIMULADOS)"
t simReset normal
t openSim ctl >/dev/null; sleep 1.2
i=$(t info ctl); echo "  menú: $i"
shot "$i" menu-controles
wr=$(t ctlRect ctl wifi.enabled)
w0=$(t simValue wifi enabled)
t simReset slow
move $(js "$wr" 'd["x"]+d["w"]-20') $(js "$wr" 'd["y"]+d["h"]//2'); click .1
expect "$(t ctlState ctl wifi.enabled)" "pending" "clic real en el interruptor: pendiente (servicio lento; sin éxito simulado)"
expect "$(t simValue wifi enabled)" "$w0" "mientras está pendiente el valor no cambia"
sleep 2.6
w1=$(t simValue wifi enabled)
ok "$( [ "$w0" != "$w1" ] && echo 1 || echo 0)" "confirmado por el servicio simulado ($w0 → $w1)"
st=$(t ctlState ctl wifi.enabled)
ok "$( [ "$st" != "disabled" ] && [ "$st" != "pending" ] && echo 1 || echo 0)" "con el Wi-Fi simulado apagado el interruptor sigue utilizable (estado: $st)"
move $(js "$wr" 'd["x"]+d["w"]-20') $(js "$wr" 'd["y"]+d["h"]//2'); click 3.0
expect "$(t simValue wifi enabled)" "$w0" "clic real: se vuelve a encender"
expect "$(wifi_real)" "$wifi0" "el Wi-Fi real no cambió"
t simReset errors
move $(js "$wr" 'd["x"]+d["w"]-20') $(js "$wr" 'd["y"]+d["h"]//2'); click 4.6
expect "$(t ctlState ctl wifi.enabled)" "error" "servicio que no confirma: error visible"
shot "$(t info ctl)" menu-controles-error
t simReset normal; sleep .4

echo "· Submenú (clic real)"
sr=$(t ctlRect ctl @submenu)
move $(js "$sr" 'd["x"]+d["w"]//2') $(js "$sr" 'd["y"]+d["h"]//2'); click 1.0
si=$(t info sub); echo "  submenú: $si"
expect "$(js "$si" 'd["open"]')" "True" "submenú abierto"
expect "$(js "$si" 'd["chain"]')" "1" "encadenado al menú de controles"
expect "$(js "$si" 'd["sim"]')" "True" "hereda la simulación"
shot "$si" submenu
esc_to sub
expect "$(js "$(t info sub)" 'd["open"]')" "False" "Esc cierra el submenú"
expect "$(js "$(t info ctl)" 'd["open"]')" "True" "el menú padre sigue abierto"
t closeAll; sleep .8
echo "  órdenes simuladas: $(t simLog)"
echo "  avisos del gestor: $(js "$(t frames)" 'd["notes"]')"

# ---------------------------------------------------------------- las 12 demostraciones
echo "· Demostraciones (simuladas)"
n=$(js "$(t demoNames)" 'len(d)')
expect "$n" "12" "12 demostraciones"
for k in $(seq 0 $((n - 1))); do
  id=$(t demo $k); sleep 1.4
  i=$(t info "$id")
  name=$(js "$(t demoNames)" "d[$k]")
  if [ "$(js "$i" 'd["open"]')" = "True" ]; then
    echo "  ok   $name · $(js "$i" 'str(d["w"])+"x"+str(d["h"])') · $(js "$i" 'd["place"]')"
    shot "$i" "demo-$((k + 1))"
  else echo "  FALLO $name no se abrió: $(t frames)"; status=1; fi
  t close "$id"; sleep .6; t removeMenu "$id"
done

# ---------------------------------------------------------------- consumo
off; t closeAll; sleep 2
echo "· consumo con los menús creados y cerrados: PSS $(pss) MiB · CPU $(cpu 10)%"
t openSim ctl >/dev/null; sleep 2
echo "· consumo con un menú de controles abierto (inactivo): PSS $(pss) MiB · CPU $(cpu 10)% · $(t frames | cut -c1-60)"
t closeAll; sleep 1
for c in 1 2 3; do
  for k in $(seq 1 10); do t openSim ctl >/dev/null; sleep .3; t close ctl; sleep .35; done
  sleep 1; t collect; sleep 2
  echo "· tras $((c * 10)) aperturas y cierres: PSS $(pss) MiB · instancias $(t count)"
done
expect "$(t count)" "0" "sin superficies abiertas tras los ciclos"
expect "$(js "$(t frames)" 'd["running"]')" "False" "planificador detenido en reposo"
expect "$(wifi_real)" "$wifi0" "el Wi-Fi real sigue igual al terminar"
[ $status = 0 ] && echo "RORY_BAR5_WAYLAND_PASS" || echo "RORY_BAR5_WAYLAND_FAIL"
exit $status
