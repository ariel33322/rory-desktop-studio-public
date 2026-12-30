#!/bin/sh
# Rory Bar Studio fase 3 en la sesión Wayland REAL, instancia AISLADA (copia
# temporal, catálogo propio). Compone barras con módulos funcionales, comprueba
# datos reales, clics reales (ratón virtual uinput) sobre los módulos, menús
# existentes, regiones del puntero, sesión en SIMULACIÓN, capturas (grim) y
# consumo. Devuelve el cursor a su sitio y cierra todo al terminar.
set -u
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_dir=${STAGING:-$project}
out=${OUT:-/tmp/rory-bar3-wayland-out}
mkdir -p "$out"
dir=$(mktemp -d "${TMPDIR:-/tmp}/rory-bar3-wayland.XXXXXX")
cp "$source_dir/"*.qml "$source_dir/"*.js "$dir/"
cp -R "$source_dir/decor" "$source_dir/edit" "$source_dir/monitor" "$source_dir/assets" "$source_dir/scripts" "$dir/"
command cp -f "$project/tests/bar3-wayland.qml" "$dir/shell.qml"
mkdir -p "$dir/data"
RORY_BAR_SESSION_DRYRUN=1 XDG_DATA_HOME="$dir/data" qs -n -d -p "$dir/shell.qml" >/dev/null 2>&1
pid=""; for i in 1 2 3 4 5 6 7 8 9 10; do pid=$(pgrep -f "^qs -n -d -p $dir/shell.qml" || true); [ -n "$pid" ] && break; sleep .5; done
pos=$(hyprctl cursorpos)
cleanup() { hyprctl dispatch "hl.dsp.cursor.move({x=${pos%,*},y=${pos#*, }})" >/dev/null 2>&1; [ -n "$pid" ] && kill "$pid" 2>/dev/null; rm -rf "$dir"; }
trap cleanup EXIT HUP INT TERM
sleep 2
t() { qs ipc -p "$dir/shell.qml" call bar3test "$@"; }
status=0
expect() { if [ "$1" = "$2" ]; then echo "  ok   $3"; else echo "  FALLO $3 (esperado «$2», obtenido «$1»)"; status=1; fi; }
js() { python3 -c "import json,sys; d=json.loads(sys.argv[1]); print(eval(sys.argv[2]))" "$1" "$2"; }
move() { hyprctl dispatch "hl.dsp.cursor.move({x=$1,y=$2})" >/dev/null; sleep .5; }
center() { r=$(t rect "$1" "$2"); cx=$(js "$r" 'd["x"]+d["w"]//2'); cy=$(js "$r" 'd["y"]+d["h"]//2'); }
click() { center "$1" "$2"; move $cx $cy; python3 "$project/tests/bar3-click.py" "$3"; sleep .6; }
pss() { awk '/^Pss:/{print int($2/1024)}' /proc/$pid/smaps_rollup; }
cpu() { a=$(awk '{print $14+$15}' /proc/$pid/stat); sleep "$1"; b=$(awk '{print $14+$15}' /proc/$pid/stat); echo "scale=2; ($b-$a)/$(getconf CLK_TCK)/$1*100" | bc; }

W=$(hyprctl monitors -j | python3 -c 'import json,sys;m=json.load(sys.stdin)[0];print(int(m["width"]/m["scale"]))')
H=$(hyprctl monitors -j | python3 -c 'import json,sys;m=json.load(sys.stdin)[0];print(int(m["height"]/m["scale"]))')
echo "· memoria base sin barras: $(pss) MiB"
if [ -n "${LEGACY_CYCLES:-}" ]; then
  # Comparación con la fase 2: los mismos ciclos con barras de módulos clásicos.
  for i in 1 2 3 4; do
    for p in traditional capsules floating side; do t preset $p >/dev/null; done; sleep 4; m=$(pss); t clear; sleep 2; t collect; sleep 2
    echo "· clásicas ciclo $i: con 4 barras $m MiB · al quitarlas y recolectar $(pss) MiB"
  done
  exit 0
fi
ids=$(t compose Sistema "clock,battery-capsule,volume,wifi,bluetooth,workspaces-numbers,cpu-graph,ram,notifications,rory-icon,media-player,session" top)
sleep 3
n=$(js "$ids" 'len(d)'); expect "$n" "12" "12 módulos añadidos"
expect "$(t count)" "1" "una superficie para la barra"
h=$(t hub)
expect "$(js "$h" 'd["counts"].get("battery",0)')" "1" "batería: una fuente compartida"
expect "$(js "$h" '",".join(sorted(d["sysmon"]))')" "cpu,mem" "el recolector solo lee cpu y memoria"
expect "$(js "$h" 'str(d["seconds"]).lower()')" "false" "sin reloj por segundos (ningún texto los muestra)"
echo "  datos reales: batería=$(js "$h" '(d.get("battery") or {}).get("percent")')% $(js "$h" '(d.get("battery") or {}).get("state")') · volumen=$(js "$h" 'd["audio"].get("volume")') · wifi=$(js "$h" 'd["wifi"].get("status")')/$(js "$h" 'd["wifi"].get("ssid")') · bt=$(js "$h" 'd["bluetooth"].get("label")') · cpu=$(js "$h" 'd["cpu"].get("usage")')"
echo "  textos: $(t texts Sistema | cut -c1-300)"
grim -g "0,0 ${W}x60" "$out/barra-sistema.png" && echo "  captura: $out/barra-sistema.png"

wid() { js "$ids" "d[$1]"; }
# Clics reales sobre módulos.
click Sistema "$(wid 0)" left; expect "$(t menu Sistema | cut -d'|' -f1)" "calendar" "clic en el reloj abre el calendario"
grim -g "0,0 ${W}x420" "$out/menu-calendario.png" 2>/dev/null
t closeMenu Sistema; sleep .4
click Sistema "$(wid 2)" left; expect "$(t menu Sistema | cut -d'|' -f1)" "audio" "clic en el volumen abre el panel de audio existente"
grim -g "0,0 ${W}x760" "$out/menu-audio.png" 2>/dev/null
t closeMenu Sistema; sleep .4
v0=$(t hub | python3 -c 'import json,sys;print(json.load(sys.stdin)["audio"]["volume"])')
click Sistema "$(wid 2)" up; v1=$(t hub | python3 -c 'import json,sys;print(json.load(sys.stdin)["audio"]["volume"])')
click Sistema "$(wid 2)" down; v2=$(t hub | python3 -c 'import json,sys;print(json.load(sys.stdin)["audio"]["volume"])')
echo "  rueda sobre el volumen: $v0 → $v1 → $v2"
[ "$v2" = "$v0" ] && echo "  ok   la rueda sube y baja el volumen y vuelve al valor inicial" || { echo "  FALLO volumen no restaurado ($v0 → $v2)"; status=1; }
click Sistema "$(wid 11)" left; expect "$(t menu Sistema | cut -d'|' -f1-2)" "confirm|session:logout" "clic en «Cerrar sesión» del grupo de sesión pide confirmación"
t closeMenu Sistema; sleep .4
expect "$(t menu Sistema | cut -d'|' -f3)" "" "cancelado: no se ejecutó nada"
t run Sistema menu:power ""; sleep 1; expect "$(t menu Sistema | cut -d'|' -f1)" "power" "«menu:power» abre el menú de sesión existente"
grim -g "0,0 ${W}x520" "$out/menu-sesion.png" 2>/dev/null
t closeMenu Sistema; sleep .4
t run Sistema session:poweroff ""; sleep 1.5
expect "$(t menu Sistema | cut -d'|' -f1-2)" "confirm|session:poweroff" "apagar pide confirmación"
grim -g "0,0 ${W}x300" "$out/confirmar-apagado.png" 2>/dev/null
t confirm Sistema; sleep .5
expect "$(t menu Sistema | cut -d'|' -f3)" "systemctl poweroff" "confirmado: orden simulada (no se apaga)"
t run Sistema session:lock ""; sleep 1.5
echo "  bloqueo: $(t sessionReady Sistema) (sin bloqueador instalado debe ser ok=false)"
t closeMenu Sistema
# Regiones del puntero: un módulo decorativo deja pasar el cursor.
ids2=$(t compose Deco "decor-pill,label" bottom); sleep 2
d0=$(js "$ids2" 'd[0]'); center Deco "$d0"; move $cx $cy
expect "$(t inside Deco)" "false" "la decoración deja pasar el puntero"
center Sistema "$(wid 2)"; move $cx $cy
expect "$(t inside Sistema)" "true" "el módulo con acciones recibe el puntero"
echo "· consumo con 12 módulos + 2 decorativos: PSS $(pss) MiB · CPU $(cpu 10)% (10 s, inactivo)"
# Composición pesada: 40 módulos.
t clear; sleep 1
heavy=$(python3 -c 'print(",".join(["cpu-graph","battery-ring","clock","volume-bar","workspaces-dots","net-speed","ram","audio-viz"]*5))')
t compose Pesada "$heavy" top >/dev/null; sleep 4
h=$(t hub); echo "  composición pesada: fuentes=$(js "$h" 'd["counts"]') historial=$(js "$h" 'd["history"]')"
echo "· consumo con 40 módulos: PSS $(pss) MiB · CPU $(cpu 10)% (10 s)"
grim -g "0,0 ${W}x60" "$out/barra-pesada.png" 2>/dev/null
t clear; sleep 3
h=$(t hub); expect "$(js "$h" 'len(d["counts"])')" "0" "sin barras: ninguna fuente activa"
expect "$(t procs)" "false" "sin consumidores: el recolector se detiene"
echo "· memoria al terminar sin barras: $(pss) MiB"
# Más ciclos pesados (con recolección de JS): si la memoria se estabiliza, no hay fuga.
for i in 2 3 4; do
  t compose "Pesada$i" "$heavy" top >/dev/null; sleep 4; m2=$(pss); t clear; sleep 2; t collect; sleep 2; m3=$(pss)
  u=$(t dropUndo); t collect; sleep 2
  echo "· ciclo $i: con 40 módulos $m2 MiB · al quitarlos y recolectar $m3 MiB · sin las $u copias del historial de deshacer $(pss) MiB"
done
[ $status = 0 ] && echo "RORY_BAR3_WAYLAND_PASS" || echo "RORY_BAR3_WAYLAND_FAIL"
exit $status
