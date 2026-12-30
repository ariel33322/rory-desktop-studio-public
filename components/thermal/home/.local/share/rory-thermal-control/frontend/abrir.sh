#!/usr/bin/env bash
# Muestra u oculta Rory Thermal Control. Lo usa el atajo Super+O.
# Cerrada: la abre. Oculta o detrás: la trae al frente. Delante: la oculta, sin terminarla: la ventilación automática sigue.
# Para terminarla de verdad se cierra la ventana (Alt+F4); entonces suelta el perfil.
app="$(dirname "$(realpath "$0")")/rory_thermal.py"
dir="${XDG_RUNTIME_DIR:-/tmp}"
oculto="special:rory-thermal"
manda() { hyprctl dispatch "$1" >/dev/null; }
# La aplicación hereda el candado y lo conserva mientras vive: dos pulsaciones seguidas no abren dos ventanas.
exec 9>>"$dir/rory-thermal-control.lock"
# Solo oculta si ya estaba delante al pulsar: una segunda pulsación mientras se abre no la esconde.
activa=$(hyprctl activewindow -j 2>/dev/null | jq -r 'select(.class == "rory-thermal-control") | .address // empty' 2>/dev/null)
if [[ $activa ]]; then
    manda "hl.dsp.window.move({ workspace = \"$oculto\", follow = false, window = \"address:$activa\" })"
    exit
fi
# Hasta 12 s: cubre una ventana que todavía se está abriendo o una aplicación que aún está soltando el perfil al cerrarse.
for _ in {1..48}; do
    read -r ventana escritorio < <(hyprctl clients -j 2>/dev/null | jq -r 'first(.[] | select(.class == "rory-thermal-control") | "\(.address) \(.workspace.name)") // empty' 2>/dev/null)
    if [[ $ventana ]]; then
        if [[ $escritorio == "$oculto" ]]; then
            manda "hl.dsp.window.move({ workspace = $(hyprctl activeworkspace -j | jq .id), follow = false, window = \"address:$ventana\" })"
        fi
        manda "hl.dsp.focus({ window = \"address:$ventana\" })"
        exit
    fi
    if flock -n 9; then
        exec /usr/bin/python3 "$app" >"$dir/rory-thermal-control.log" 2>&1
    fi
    sleep .25
done
notify-send --app-name="Rory Thermal Control" "Rory Thermal Control no responde" "Hay una copia en marcha sin ventana. Registro: $dir/rory-thermal-control.log"
exit 1
