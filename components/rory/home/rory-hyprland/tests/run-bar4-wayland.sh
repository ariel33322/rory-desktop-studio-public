#!/bin/sh
# Rory Bar Studio fase 4 en la sesión Wayland REAL, instancia AISLADA (copia
# temporal, catálogo propio). Islas (clic real, expansión, contracción e
# interrupción repetidas), hover real, dock con ampliación (cursor real),
# autoocultar con zona de borde, ocultación inteligente con una ventana real,
# señales entre barras, audio sintético, capturas (grim) y consumo comparado con
# la fase 3 (BASELINE=dir con el código de la fase 3). Devuelve el cursor a su
# sitio y cierra todo al terminar.
set -u
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_dir=${STAGING:-$project}
out=${OUT:-/tmp/rory-bar4-wayland-out}
mkdir -p "$out"
pos=$(hyprctl cursorpos)
dirs=""; pids=""
start() {   # start <código> <shell de prueba>
  d=$(mktemp -d "${TMPDIR:-/tmp}/rory-bar4-wayland.XXXXXX")
  cp "$1/"*.qml "$1/"*.js "$d/"
  cp -R "$1/decor" "$1/edit" "$1/monitor" "$1/assets" "$1/scripts" "$d/"
  command cp -f "$2" "$d/shell.qml"
  mkdir -p "$d/data"
  RORY_BAR_SESSION_DRYRUN=1 XDG_DATA_HOME="$d/data" qs -n -d -p "$d/shell.qml" >/dev/null 2>&1
  p=""; for i in 1 2 3 4 5 6 7 8 9 10; do p=$(pgrep -f "^qs -n -d -p $d/shell.qml" || true); [ -n "$p" ] && break; sleep .5; done
  dirs="$dirs $d"; pids="$pids $p"; dir=$d; pid=$p
  sleep 2
}
cleanup() { hyprctl dispatch "hl.dsp.cursor.move({x=${pos%,*},y=${pos#*, }})" >/dev/null 2>&1; for p in $pids; do kill "$p" 2>/dev/null; done; for d in $dirs; do rm -rf "$d"; done; }
trap cleanup EXIT HUP INT TERM
status=0
expect() { if [ "$1" = "$2" ]; then echo "  ok   $3"; else echo "  FALLO $3 (esperado «$2», obtenido «$1»)"; status=1; fi; }
ok() { if [ "$1" = "1" ]; then echo "  ok   $2"; else echo "  FALLO $2"; status=1; fi; }
js() { python3 -c "import json,sys; d=json.loads(sys.argv[1]); print(eval(sys.argv[2]))" "$1" "$2"; }
move() { hyprctl dispatch "hl.dsp.cursor.move({x=$1,y=$2})" >/dev/null; sleep "${3:-.5}"; }
pss() { awk '/^Pss:/{print int($2/1024)}' /proc/$pid/smaps_rollup; }
cpu() { a=$(awk '{print $14+$15}' /proc/$pid/stat); sleep "$1"; b=$(awk '{print $14+$15}' /proc/$pid/stat); echo "scale=2; ($b-$a)/$(getconf CLK_TCK)/$1*100" | bc; }
W=$(hyprctl monitors -j | python3 -c 'import json,sys;m=json.load(sys.stdin)[0];print(int(m["width"]/m["scale"]))')
H=$(hyprctl monitors -j | python3 -c 'import json,sys;m=json.load(sys.stdin)[0];print(int(m["height"]/m["scale"]))')
off() { move $((W - 40)) $((H / 2)) "${1:-.8}"; }

# ---------------------------------------------------------------- referencia fase 3
if [ -n "${BASELINE:-}" ]; then
  start "$BASELINE" "$project/tests/bar3-wayland.qml"
  t3() { qs ipc -p "$dir/shell.qml" call bar3test "$@"; }
  off
  echo "· FASE 3 (referencia) memoria base: $(pss) MiB · CPU $(cpu 10)%"
  for p in traditional capsules floating side; do t3 preset $p >/dev/null; done; sleep 4
  echo "· FASE 3 con 4 barras clásicas: PSS $(pss) MiB · CPU $(cpu 10)% (10 s, inactivo)"
  kill "$pid" 2>/dev/null; sleep 1
fi

start "$source_dir" "$project/tests/bar4-wayland.qml"
t() { qs ipc -p "$dir/shell.qml" call bar4test "$@"; }
off
echo "· FASE 4 memoria base: $(pss) MiB · CPU $(cpu 10)%"
t legacy >/dev/null; sleep 4
echo "· FASE 4 con las mismas 4 barras clásicas (sin comportamientos): PSS $(pss) MiB · CPU $(cpu 10)% (10 s, inactivo)"
expect "$(js "$(t frames)" 'd["frames"]')" "0" "barras sin comportamientos: el planificador no corre"
t clear; sleep 2

# ---------------------------------------------------------------- isla multimedia (clic real)
echo "· Isla multimedia"
t demo fx-media >/dev/null; sleep 2
r=$(t rect "Isla multimedia"); echo "  reposo: $r"
cx=$(js "$r" 'd["x"]+d["w"]//2'); cy=$(js "$r" 'd["y"]+d["h"]//2')
expect "$(t size 'Isla multimedia')" "190x36" "compacta al cargar"
grim -g "$((W/2-260)),0 520x110" "$out/isla-compacta.png"
move $cx $cy; python3 "$project/tests/bar3-click.py" left; sleep .15
mid=$(t size "Isla multimedia"); echo "  durante la expansión: $mid"
sleep .8
expect "$(t state 'Isla multimedia')" "expanded" "clic real: expandida"
expect "$(t size 'Isla multimedia')" "460x64" "tamaño expandido"
grim -g "$((W/2-260)),0 520x110" "$out/isla-expandida.png"
move $((cx - 210)) $cy; python3 "$project/tests/bar3-click.py" left; sleep .9   # zona vacía de la isla (no el reproductor)
expect "$(t state 'Isla multimedia')" "normal" "segundo clic: contraída"
expect "$(t size 'Isla multimedia')" "190x36" "vuelve al tamaño compacto"
# Expandir/contraer/interrumpir repetidamente (sin saltos: cada interrupción parte del tamaño visible).
jumps=0
for i in $(seq 1 30); do
  t setManual "Isla multimedia" expanded; sleep .$((RANDOM % 3 + 1))
  r2=$(t interrupt "Isla multimedia" ""); [ "${r2%|*}" != "${r2#*|}" ] && { jumps=$((jumps + 1)); echo "  salto: $r2"; }
done
expect "$jumps" "0" "30 interrupciones sin saltos de tamaño"
sleep 1
expect "$(t state 'Isla multimedia')" "normal" "termina en reposo"
expect "$(js "$(t frames)" 'd["running"]')" "False" "planificador detenido en reposo"
off; t clear; sleep 1

# ---------------------------------------------------------------- transiciones geométricas (hover real)
echo "· Hover real"
t demo fx-geometric >/dev/null; sleep 2
r=$(t rect "Transiciones geométricas"); cx=$(js "$r" 'd["x"]+d["w"]//2'); cy=$(js "$r" 'd["y"]+d["h"]//2')
move $cx $cy 1.0
expect "$(t state 'Transiciones geométricas')" "hover" "puntero encima: estado Hover"
expect "$(t size 'Transiciones geométricas')" "720x44" "se ensancha a 720"
grim -g "$((W/2-380)),$((H-80)) 760x80" "$out/geometrica-hover.png"
# Bucle de hover: al crecer, el borde no debe expulsar al puntero (sin oscilación).
s1=$(t state "Transiciones geométricas"); sleep 1; s2=$(t state "Transiciones geométricas")
expect "$s1$s2" "hoverhover" "sin bucle de hover"
off 1.0
expect "$(t state 'Transiciones geométricas')" "normal" "puntero fuera: vuelve a Normal"
t clear; sleep 1

# ---------------------------------------------------------------- dock con ampliación (cursor real)
echo "· Dock con ampliación"
t demo fx-dock >/dev/null; sleep 2
r=$(t rect "Dock con ampliación"); x0=$(js "$r" 'd["x"]'); w0=$(js "$r" 'd["w"]'); cy=$(js "$r" 'd["y"]+d["h"]//2')
echo "  reposo: $(t mag 'Dock con ampliación')"
move $((x0 + w0 / 2)) $cy 1.0
m=$(t mag "Dock con ampliación"); echo "  puntero en el centro: $m"
ok "$(js "$m" '1 if max(d) > 1.5 else 0')" "el icono señalado crece"
ok "$(js "$m" '1 if d[0] < max(d) and d[-1] < max(d) else 0')" "los extremos crecen menos"
grim -g "$((x0 - 80)),$((H - 170)) $((w0 + 160))x170" "$out/dock-ampliado.png"
# Barrido lento por todo el dock.
for x in $(seq $((x0 + 20)) 12 $((x0 + w0 - 20))); do move $x $cy .08; done
echo "  barrido completado: $(t mag 'Dock con ampliación')"
off 1.2
ok "$(js "$(t mag 'Dock con ampliación')" '1 if max(d) < 1.05 else 0')" "fuera: vuelve al tamaño normal"
t clear; sleep 1

# ---------------------------------------------------------------- autoocultar con zona de borde
echo "· Lateral por proximidad"
t demo fx-side >/dev/null; sleep 3
st=$(t shown "Lateral por proximidad"); echo "  $st"
expect "$(js "$st" 'd["shown"]')" "False" "oculta lejos del puntero"
expect "$(js "$st" 'd["input"]')" "0" "oculta: no recibe el puntero"
r=$(t rect "Lateral por proximidad"); cy=$(js "$r" 'd["y"]+d["h"]//2')
move 30 $cy 1.2
st=$(t shown "Lateral por proximidad"); echo "  $st"
expect "$(js "$st" 'd["shown"]')" "True" "aparece al acercar el puntero"
grim -g "0,$((cy - 240)) 120x480" "$out/lateral-visible.png"
off 1.6
expect "$(js "$(t shown 'Lateral por proximidad')" 'd["shown"]')" "False" "se oculta al alejarse"
t clear; sleep 1

# ---------------------------------------------------------------- ocultación inteligente con una ventana real
echo "· Ocultación inteligente"
t demo fx-smart >/dev/null; sleep 2
# Tus ventanas reales pueden ocupar ya la franja: la decisión debe coincidir con el solapamiento real.
for phase in antes con-ventana despues; do
  [ $phase = con-ventana ] && { t blocker true; sleep 2.5; }
  [ $phase = despues ] && { t blocker false; sleep 2.5; }
  ov=$(t overlapped "Tradicional inteligente"); st=$(t shown "Tradicional inteligente")
  want=$([ "$ov" = "true" ] && echo False || echo True)
  expect "$(js "$st" 'd["shown"]')" "$want" "$phase: solapada=$ov → visible=$want"
done
echo "  ventanas: $(t windows | cut -c1-260)"
t clear; sleep 1

# ---------------------------------------------------------------- cápsulas comunicadas (clic real + señal)
echo "· Cápsulas comunicadas"
t demo fx-capsules >/dev/null; sleep 2
expect "$(js "$(t shown 'Cápsula · panel')" 'd["shown"]')" "False" "panel oculto al empezar"
r=$(t rect "Cápsula · control"); cx=$(js "$r" 'd["x"]+d["w"]//2'); cy=$(js "$r" 'd["y"]+d["h"]//2')
move $cx $cy; python3 "$project/tests/bar3-click.py" left; sleep 1
expect "$(js "$(t shown 'Cápsula · panel')" 'd["shown"]')" "True" "clic real en el control: el panel aparece"
expect "$(t state 'Cápsula · control')" "active" "el control pasa a Activo"
grim -g "$((W/2-420)),$((H-80)) 840x80" "$out/capsulas.png"
python3 "$project/tests/bar3-click.py" left; sleep 1
expect "$(js "$(t shown 'Cápsula · panel')" 'd["shown"]')" "False" "segundo clic: se oculta"
off; t clear; sleep 1

# ---------------------------------------------------------------- isla de notificaciones (simulada)
echo "· Isla de notificaciones (evento simulado: no se envía ninguna notificación)"
t demo fx-notify >/dev/null; sleep 2
t simulate notif.new '{"notifications.count": 2}' >/dev/null; sleep .8
expect "$(t state 'Isla de notificaciones')" "alert" "nueva notificación: se expande"
grim -g "$((W/2-220)),0 440x90" "$out/isla-notificacion.png"
sleep 4
expect "$(t state 'Isla de notificaciones')" "normal" "a los 4 s vuelve sola"
t preview false; t clear; sleep 1

# ---------------------------------------------------------------- audio (espectro sintético)
echo "· Reactiva al audio (espectro sintético; no se inicia captura)"
t demo fx-audio >/dev/null; sleep 2
v0=$(t layerValues "Reactiva al audio"); echo "  sin audio: $(echo "$v0" | cut -c1-200)"
t audio 1; sleep 1.5
v=$(t layerValues "Reactiva al audio"); echo "  con audio: $(echo "$v" | cut -c1-200)"
ok "$( [ -n "$v" ] && [ "$v" != "$v0" ] && echo 1 || echo 0)" "las capas reaccionan al espectro"
grim -g "$((W/2-380)),$((H-70)) 760x70" "$out/audio.png"
echo "· consumo con audio sintético (30 FPS): PSS $(pss) MiB · CPU $(cpu 5)%"
t audio 0; sleep 3
expect "$(js "$(t frames)" 'd["running"]')" "False" "sin audio vuelve al reposo y se detiene"
t clear; sleep 1

# ---------------------------------------------------------------- composición con fotogramas
echo "· Composición con fotogramas clave"
t demo fx-keyframes >/dev/null; sleep 2
grim -g "$((W/2-340)),$((H-70)) 680x70" "$out/fotogramas.png"
echo "· consumo con animaciones sin fin (1 barra, 5 capas): PSS $(pss) MiB · CPU $(cpu 10)% · $(t frames | cut -c1-80)"
t clear; sleep 2

# ---------------------------------------------------------------- consumo: todas las demostraciones a la vez
for d in fx-media fx-notify fx-dock fx-smart fx-side fx-capsules fx-audio fx-geometric fx-app fx-keyframes; do t demo $d >/dev/null; done; sleep 5
off
echo "· consumo con las 10 demostraciones (13 barras) a la vez: PSS $(pss) MiB · CPU $(cpu 10)% · $(t frames | cut -c1-80)"
f0=$(js "$(t frames)" 'd["frames"]'); sleep 5; f1=$(js "$(t frames)" 'd["frames"]')
echo "  fotogramas en 5 s: $((f1 - f0)) (límite 30 FPS → ≤ 150)"
ok "$( [ $((f1 - f0)) -le 160 ] && echo 1 || echo 0)" "límite de 30 FPS respetado"
t clear; sleep 3
for i in 1 2 3; do
  for d in fx-media fx-dock fx-keyframes fx-audio; do t demo $d >/dev/null; done; sleep 3; m=$(pss); t clear; sleep 2; t dropUndo >/dev/null; t collect; sleep 2
  echo "· ciclo $i: con 5 barras $m MiB · al quitarlas y recolectar $(pss) MiB"
done
echo "  avisos del motor: $(js "$(t frames)" 'd["notes"]')"
[ $status = 0 ] && echo "RORY_BAR4_WAYLAND_PASS" || echo "RORY_BAR4_WAYLAND_FAIL"
exit $status
