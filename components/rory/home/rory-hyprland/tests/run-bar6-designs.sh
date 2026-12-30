#!/bin/sh
# Rory Bar Studio fase 6 · capturas REALES de los 12 diseños preestablecidos
# (barras y sus menús, con servicios simulados) en una instancia Wayland AISLADA.
# Sin clics ni teclado. Un fondo neutro propio tapa el escritorio durante la
# captura (no recibe el puntero) y desaparece al terminar.
# OUT=dir de las capturas; THUMBS=dir de las miniaturas para la biblioteca.
set -u
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
code=${CODE:-$project}
out=${OUT:-/tmp/rory-bar6-designs-out}
mkdir -p "$out"
d=$(mktemp -d "${TMPDIR:-/tmp}/rory-bar6-designs.XXXXXX")
pid=""
cleanup() { [ -n "$pid" ] && kill "$pid" 2>/dev/null; sleep .5; command cp -f "$d/qs.log" "$out/qs.log" 2>/dev/null; rm -rf "$d"; }
trap cleanup EXIT HUP INT TERM
cp "$code/"*.qml "$code/"*.js "$d/"
cp -R "$code/decor" "$code/edit" "$code/monitor" "$code/assets" "$code/scripts" "$d/"
command cp -f "$project/tests/bar6-designs.qml" "$d/shell.qml"
mkdir -p "$d/data"
RORY_BAR_SESSION_DRYRUN=1 XDG_DATA_HOME="$d/data" qs -n -d -p "$d/shell.qml" >"$d/qs.log" 2>&1
for i in 1 2 3 4 5 6 7 8 9 10; do pid=$(pgrep -f "^qs -n -d -p $d/shell.qml" || true); [ -n "$pid" ] && break; sleep .5; done
[ -z "$pid" ] && { echo "no arrancó"; cat "$d/qs.log"; exit 1; }
sleep 3
t() { qs ipc -p "$d/shell.qml" call bar6designs "$@"; }
js() { python3 -c "import json,sys; d=json.loads(sys.argv[1]); print(eval(sys.argv[2]))" "$1" "$2"; }
W=$(hyprctl monitors -j | python3 -c 'import json,sys;m=json.load(sys.stdin)[0];print(int(m["width"]/m["scale"]))')
H=$(hyprctl monitors -j | python3 -c 'import json,sys;m=json.load(sys.stdin)[0];print(int(m["height"]/m["scale"]))')
grab() { g=$1; x=$(js "$g" 'max(0,d["x"]-16)'); y=$(js "$g" 'max(0,d["y"]-16)'); w=$(js "$g" 'd["w"]+32'); h=$(js "$g" 'd["h"]+32'); grim -g "$x,$y ${w}x${h}" "$2"; }
t prepare; for i in 1 2 3 4 5 6 7 8 9 10; do [ "$(t ready)" = "true" ] && break; sleep .5; done
status=0
k=0
for id in $(t catalog | python3 -c 'import json,sys; print(" ".join(json.load(sys.stdin)))'); do
  k=$((k + 1))
  light=false; [ "$id" = "minimal-white" ] && light=true
  t backdrop true $light
  r=$(t design "$id"); sleep 2.5
  [ "$id" = "adaptive-desktop" ] && { t forceShow; sleep 3; }
  [ "$id" = "command-center" ] && sleep 12   # el recolector del sistema tarda en dar la primera lectura
  echo "· $k $id: $r · $(t barRects | cut -c1-400)"
  grim -g "0,0 ${W}x${H}" "$out/$k-$id-pantalla.png"
  rr=$(t rect); [ -n "$rr" ] && grab "$rr" "$out/$k-$id-barras.png"
  m=$(js "$r" 'd["menus"]')
  for i in $(seq 0 $((m - 1))); do
    t openMenu $i >/dev/null; sleep 1.2
    mr=$(t menuRect $i)
    if [ -n "$mr" ]; then grab "$mr" "$out/$k-$id-menu$((i + 1)).png"; echo "  menú $((i + 1)): $(js "$mr" 'd["name"]+" "+str(d["w"])+"x"+str(d["h"])')"
    else echo "  FALLO menú $((i + 1)) no se abrió"; status=1; fi
    t closeMenus; sleep .4
  done
  e=$(t errors); [ "$e" != " | " ] && echo "  avisos: $e"
done
t clear; t backdrop false false
# Miniaturas para la biblioteca: de las capturas reales (no son imágenes conceptuales).
if [ -n "${THUMBS:-}" ]; then
  mkdir -p "$THUMBS"
  python3 - "$out" "$THUMBS" <<'PY'
import glob, os, re, sys
from PIL import Image
src, dst = sys.argv[1], sys.argv[2]
for f in glob.glob(os.path.join(src, "*-pantalla.png")):
    k, ident = re.match(r".*/(\d+)-(.+)-pantalla\.png$", f).groups()
    bars = os.path.join(src, f"{k}-{ident}-barras.png")
    im = Image.open(bars if os.path.exists(bars) else f).convert("RGB")
    if im.height > 220:          # composición que ocupa la pantalla: vista completa
        im = Image.open(f).convert("RGB").resize((640, 360), Image.LANCZOS)
    elif im.width > 1300:        # barra a todo el ancho: mitad izquierda sobre mitad derecha
        h = im.height; half = im.width // 2
        two = Image.new("RGB", (half, h * 2 + 4), (40, 40, 40))
        two.paste(im.crop((0, 0, half, h)), (0, 0)); two.paste(im.crop((half, 0, half * 2, h)), (0, h + 4))
        im = two.resize((640, max(1, round(two.height * 640 / two.width))), Image.LANCZOS)
    elif im.width > 640:
        im = im.resize((640, max(1, round(im.height * 640 / im.width))), Image.LANCZOS)
    im.save(os.path.join(dst, f"{ident}.png"), optimize=True)
    for m in glob.glob(os.path.join(src, f"{k}-{ident}-menu*.png")):
        n = re.search(r"-menu(\d+)\.png$", m).group(1)
        mi = Image.open(m).convert("RGB")
        if mi.width > 400: mi = mi.resize((400, round(mi.height * 400 / mi.width)), Image.LANCZOS)
        mi.save(os.path.join(dst, f"{ident}-menu{n}.png"), optimize=True)
print("miniaturas:", len(os.listdir(dst)))
PY
fi
grep -E "TypeError|ReferenceError|Binding loop|is not a type|Error" "$d/qs.log" | sort | uniq -c | head -20
[ $status = 0 ] && echo "RORY_BAR6_DESIGNS_DONE" || echo "RORY_BAR6_DESIGNS_FAIL"
