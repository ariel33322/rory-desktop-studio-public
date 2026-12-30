#!/bin/sh
# Monitoreo de IA en la sesión Wayland REAL, instancia AISLADA (no toca la RoryBar del usuario, sus barras ni los
# ajustes reales del monitor). Barra modular de prueba con «IA · Icono y barras» → capturas (grim) de las barras
# compactas, clic real (uinput) → panel, cierre real con Esc y con clic exterior (ventana propia de la prueba).
# Trabaja en un espacio de trabajo vacío temporal (para que Esc no llegue a otra ventana) y al terminar devuelve el
# espacio de trabajo y el cursor. AIDATA=dir con un estado del monitor a copiar (c/ s/) para usar lecturas reales.
set -u
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_dir=${STAGING:-$project}
out=${OUT:-/tmp/rory-ai-wayland-out}
mkdir -p "$out"
pos=$(hyprctl cursorpos)
ws0=$(hyprctl activeworkspace -j | python3 -c 'import json,sys;print(json.load(sys.stdin)["id"])')
d=$(mktemp -d "${TMPDIR:-/tmp}/rory-ai-wayland.XXXXXX")
cp "$source_dir/"*.qml "$source_dir/"*.js "$d/"
cp -R "$source_dir/decor" "$source_dir/edit" "$source_dir/monitor" "$source_dir/assets" "$source_dir/scripts" "$source_dir/ai-monitor" "$d/"
rm -rf "$d/ai-monitor/__pycache__"
command cp -f "$project/tests/ai-wayland.qml" "$d/shell.qml"
mkdir -p "$d/data" "$d/c/rory-ai-monitor" "$d/s"
mkdir -m 700 "$d/r"
if [ -n "${AIDATA:-}" ]; then command cp -R "$AIDATA/s/." "$d/s/"; fi
printf '{"enabled":true,"show":true,"codexQuery":false,"interval":30}' > "$d/c/rory-ai-monitor/settings.json"
pid=""
cleanup() {
  hyprctl dispatch "hl.dsp.focus({workspace=$ws0})" >/dev/null 2>&1
  hyprctl dispatch "hl.dsp.cursor.move({x=${pos%,*},y=${pos#*, }})" >/dev/null 2>&1
  [ -n "$pid" ] && kill "$pid" 2>/dev/null
  command cp -f "$d/qs.log" "$out/qs.log" 2>/dev/null; rm -rf "$d"
}
trap cleanup EXIT HUP INT TERM
status=0
ok() { if [ "$1" = "1" ]; then echo "  ok   $2"; else echo "  FALLO $2"; status=1; fi; }
js() { python3 -c "import json,sys; d=json.loads(sys.argv[1]); print(eval(sys.argv[2]))" "$1" "$2"; }
t() { qs ipc -p "$d/shell.qml" call aitest "$@"; }
move() { hyprctl dispatch "hl.dsp.cursor.move({x=$1,y=$2})" >/dev/null; sleep "${3:-.5}"; }
click() { python3 "$project/tests/bar3-click.py" left; sleep "${1:-.8}"; }
clickat() { python3 "$project/tests/ai-click.py" "$1" "$2"; sleep "${3:-.9}"; }
key() { python3 "$project/tests/bar5-key.py" "$@"; sleep .6; }
pss() { awk '/^Pss:/{print int($2/1024)}' /proc/$pid/smaps_rollup; }
cpu() { a=$(awk '{print $14+$15}' /proc/$pid/stat); sleep "$1"; b=$(awk '{print $14+$15}' /proc/$pid/stat); echo "scale=2; ($b-$a)/$(getconf CLK_TCK)/$1*100" | bc; }

hyprctl dispatch "hl.dsp.focus({workspace=77})" >/dev/null; sleep .6
nwin=$(hyprctl clients -j | python3 -c 'import json,sys;print(sum(1 for c in json.load(sys.stdin) if c["workspace"]["id"]==77))')
ok "$([ "$nwin" = 0 ] && echo 1)" "espacio de trabajo 77 vacío (Esc no puede llegar a otra ventana)"
XDG_CONFIG_HOME="$d/c" XDG_STATE_HOME="$d/s" RORY_AI_RUNTIME="$d/r" RORY_BAR_SESSION_DRYRUN=1 XDG_DATA_HOME="$d/data" qs -n -d -p "$d/shell.qml" >"$d/qs.log" 2>&1
for i in 1 2 3 4 5 6 7 8 9 10; do pid=$(pgrep -f "^qs -n -d -p $d/shell.qml" || true); [ -n "$pid" ] && break; sleep .5; done
sleep 2
ids=$(t setup); echo "· $ids"
for i in $(seq 1 30); do [ "$(t ready)" = "true" ] && break; sleep .5; done
sleep 2
wr=$(t widgetRect); echo "· módulo en pantalla: $wr"
mi=$(t moduleInfo); echo "· módulo: $mi"
ok "$([ "$(js "$mi" 'len(d["meters"])')" = 4 ] && echo 1)" "cuatro barras (Claude 5 h y semanal, Codex 5 h y semanal)"
ok "$([ "$(js "$mi" 'd["texts"]')" = 0 ] && echo 1)" "sin textos ni porcentajes en la barra"
ok "$([ "$(js "$mi" 'd["icons"]')" = 2 ] && echo 1)" "un icono por proveedor"
x=$(js "$wr" 'max(0,d["x"]-10)'); y=$(js "$wr" 'max(0,d["y"]-6)'); w=$(js "$wr" 'd["w"]+20'); h=$(js "$wr" 'd["h"]+12')
grim -g "$x,$y ${w}x${h}" "$out/barras-compactas.png" && grim -s 4 -g "$x,$y ${w}x${h}" "$out/barras-compactas-x4.png"
echo "· captura: $out/barras-compactas.png (${w}x${h})"
cx=$(js "$wr" 'd["x"]+d["w"]//2'); cy=$(js "$wr" 'd["y"]+d["h"]//2')
echo "· recursos en reposo: PSS $(pss) MiB · CPU $(cpu 20)% (20 s)"

# ---- clic real → panel
clickat "$cx" "$cy" 1.2
echo "· cursor $(hyprctl cursorpos) · página tras el clic: «$(t page)»"
ok "$([ "$(t page)" = "aiMonitor" ] && echo 1)" "clic real en el módulo → panel de Monitoreo de IA"
pr=$(t panelRect); echo "· panel: $pr"
[ -n "$pr" ] && grim -g "$(js "$pr" 'd["x"]'),$(js "$pr" 'd["y"]') $(js "$pr" 'd["w"]')x$(js "$pr" 'd["h"]')" "$out/panel.png"
txt=$(t panelText)
for s in "5 horas" "Semanal" " %" "Sesiones abiertas" "no son tokens" "Configurar"; do
  ok "$(printf '%s' "$txt" | grep -q "$s" && echo 1)" "el panel muestra «$s»"
done
# ---- Esc (el panel tiene el teclado tras el clic; no hay otras ventanas en este espacio)
key esc
ok "$([ "$(t page)" = "" ] && echo 1)" "Esc cierra el panel"
# ---- clic fuera (en una ventana propia de la prueba)
n=0; for i in 1 2 3; do n=$i; clickat "$cx" "$cy" 1.2; [ "$(t page)" = "aiMonitor" ] && break; echo "· (intento $i: la página sigue «$(t page)»)"; sleep 1; done
ok "$([ "$(t page)" = "aiMonitor" ] && echo 1)" "se vuelve a abrir con otro clic ($n intento/s)"
reopened=$([ "$(t page)" = "aiMonitor" ] && echo 1)
t showOutside true; sleep 1.2
oc=$(hyprctl clients -j | python3 -c 'import json,sys
for c in json.load(sys.stdin):
    if c["title"]=="rory-ai-outside": print(c["at"][0]+c["size"][0]//2, c["at"][1]+c["size"][1]//2)')
echo "· ventana exterior en: $oc"
clickat ${oc% *} ${oc#* } 1.2
ok "$([ "$reopened" = 1 ] && [ "$(t page)" = "" ] && echo 1)" "clic fuera cierra el panel (estaba abierto: ${reopened:-no})"
t showOutside false
# ---- indicador de la RoryBar (iconos oficiales) en una superficie propia
bw=$(t showBadge true); sleep 1.5
W=$(hyprctl monitors -j | python3 -c 'import json,sys;m=json.load(sys.stdin)[0];print(int(m["width"]/m["scale"]))')
bww=$(js "$bw" 'd["w"]'); bwh=$(js "$bw" 'd["h"]')
grim -g "$((W - 40 - bww)),60 ${bww}x${bwh}" "$out/indicador-rorybar.png" && grim -s 4 -g "$((W - 40 - bww)),60 ${bww}x${bwh}" "$out/indicador-rorybar-x4.png"
echo "· indicador RoryBar: $out/indicador-rorybar.png (${bww}x${bwh})"
t showBadge false >/dev/null
# ---- tema Sakura: el panel sigue el tema activo de la barra
echo "· tema: $(t setTheme sakura)"; sleep 1
clickat "$cx" "$cy" 1.2
pr=$(t panelRect)
ok "$([ "$(t page)" = "aiMonitor" ] && echo 1)" "panel abierto con el tema Sakura"
[ -n "$pr" ] && grim -g "$(js "$pr" 'd["x"]'),$(js "$pr" 'd["y"]') $(js "$pr" 'd["w"]')x$(js "$pr" 'd["h"]')" "$out/panel-sakura.png"
key esc
ok "$([ "$(t page)" = "" ] && echo 1)" "Esc lo cierra"
grep -E "TypeError|ReferenceError|Binding loop|Cannot assign|AiMonitor.*(Error|error)" "$d/qs.log" | head -5
ok "$(grep -qE "TypeError|ReferenceError|Binding loop|Cannot assign" "$d/qs.log" || echo 1)" "sin errores de QML en la instancia"
exit $status
