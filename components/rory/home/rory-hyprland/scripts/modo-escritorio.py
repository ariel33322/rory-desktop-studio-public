#!/usr/bin/env python3
"""Modos del escritorio: modo-escritorio.py normal|juego|estudio|cine|noche|estado|reaplicar

El modo vive en $XDG_RUNTIME_DIR/rory-modo.json: dura lo que la sesión y Quickshell lo observa para
ocultar reloj, visualizador, barra y avisos. No escribe en ningún ajuste guardado: al volver a normal
se restauran los valores que tenía Hyprland.
"""
import fcntl
import json
import os
import subprocess
import sys
from pathlib import Path

AQUI = Path(__file__).resolve().parent.parent
RUN = Path(os.environ['XDG_RUNTIME_DIR'])
ESTADO = RUN / 'rory-modo.json'
# Guion opcional con --activar, --desactivar y --json; sin él, el modo juego solo oculta el escritorio.
JUEGO = Path(os.environ.get('RORY_GAME_MODE') or Path.home() / '.config/rory-hyprland/modo-juego.sh')
MODOS = {
    'normal': {},
    'juego': {},
    'estudio': {'dim_inactive': True, 'dim_strength': 0.18},
    'cine': {'dim_inactive': True, 'dim_strength': 0.55},
    'noche': {'screen_shader': str(AQUI / 'flotantes/noche.frag')},
}
OPCIONES = {'dim_inactive': 'bool', 'dim_strength': 'float', 'screen_shader': 'str'}


def ctl(*a):
    return subprocess.run(['hyprctl', *a], capture_output=True, text=True, timeout=5).stdout.strip()


def leer(op):
    for linea in ctl('getoption', 'decoration:' + op).splitlines():
        tipo, _, valor = linea.partition(': ')
        if tipo == OPCIONES[op]:
            if tipo == 'bool':
                return valor == 'true'
            if tipo == 'float':
                return float(valor)
            return '' if valor == '[[EMPTY]]' else valor
    raise RuntimeError(f'No se pudo leer decoration:{op}')


def poner(valores):
    lua = ', '.join(f'{k} = {json.dumps(v)}' for k, v in valores.items())
    r = ctl('eval', f'hl.config({{ decoration = {{ {lua} }} }})')
    if r != 'ok':
        raise RuntimeError('Hyprland rechazó el cambio: ' + r[:200])


def cargar():
    try:
        e = json.loads(ESTADO.read_text())
        return e if e.get('modo') in MODOS else {'modo': 'normal'}
    except (OSError, ValueError, AttributeError):
        return {'modo': 'normal'}


def guardar(e):
    tmp = ESTADO.with_suffix('.tmp')
    tmp.write_text(json.dumps(e))
    os.replace(tmp, ESTADO)


def juego(accion):
    """Reutiliza el modo juego de la persona. False si no está o ya lo usa un juego de Steam."""
    if not JUEGO.is_file():
        return False
    return subprocess.run(['bash', str(JUEGO), accion], capture_output=True, timeout=40).returncode == 0


def juego_manual():
    try:
        return json.loads(subprocess.run(['bash', str(JUEGO), '--json'], capture_output=True, text=True, timeout=10).stdout)['modo'] == 'manual'
    except (OSError, ValueError, KeyError, subprocess.TimeoutExpired):
        return False


def aplicar(modo):
    e = cargar()
    base = e.get('base') or {op: leer(op) for op in OPCIONES}
    propio = bool(e.get('juego'))                      # lo encendimos nosotros: solo entonces lo apagamos
    if propio and modo != 'juego' and juego('--desactivar'):
        propio = False
    poner({**base, **MODOS[modo]})
    if modo == 'juego' and not propio and not juego_manual():
        propio = juego('--activar')
    nuevo = {'modo': modo}
    if modo != 'normal':
        nuevo['base'] = base
    if propio:
        nuevo['juego'] = True
    guardar(nuevo)


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in (*MODOS, 'estado', 'reaplicar'):
        sys.exit(__doc__)
    orden = sys.argv[1]
    if orden == 'estado':
        print(cargar()['modo'])
        return
    with open(RUN / 'rory-modo.lock', 'w') as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        if orden == 'reaplicar':                       # Hyprland recargó su configuración
            e = cargar()
            if e['modo'] != 'normal':
                base = e.get('base') if isinstance(e.get('base'), dict) else {}
                poner({**base, **MODOS[e['modo']]})
            return
        aplicar(orden)
        print('Modo ' + orden)


if __name__ == '__main__':
    try:
        main()
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
        sys.exit(str(error))
