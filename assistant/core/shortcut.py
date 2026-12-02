"""Atajo global del chat mediante Hyprland, en tiempo de ejecución (`hyprctl eval hl.bind …`).

No modifica ningún archivo de configuración (ni hyprland.lua ni Crimson Noir): el atajo existe mientras el núcleo
está en marcha, se retira al cerrarlo y se vuelve a aplicar si Hyprland recarga su configuración.
"""
import asyncio
import json
import os
import re
import shlex
import subprocess

VALID = re.compile(r'^((SUPER|SHIFT|CTRL|CONTROL|ALT|MOD5|MOD3) \+ ){0,3}[A-Za-z0-9_]{1,24}$')


def hyprctl(*args, timeout=3):
    try:
        r = subprocess.run(['hyprctl', *args], capture_output=True, text=True, timeout=timeout)
        return r.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ''


class Shortcut:
    def __init__(self, log, rory_bin, command="chat toggle", release=None):
        self.log = log
        self.bin = rory_bin
        self.command = command
        self.release = release
        self.current = None
        self.error = None

    @staticmethod
    def normalize(keys):
        keys = ' + '.join(p.strip().upper() if len(p.strip()) > 1 and p.strip().upper() in
                          ('SUPER', 'SHIFT', 'CTRL', 'CONTROL', 'ALT', 'MOD3', 'MOD5') else p.strip().upper()
                          for p in str(keys).split('+'))
        if not VALID.match(keys):
            raise ValueError(f'atajo inválido: {keys} (ejemplo: SUPER + C)')
        return keys

    def in_use(self, keys):
        """¿Ya existe un atajo con esa combinación (que no sea el nuestro)?"""
        mods = {'SHIFT': 1, 'CTRL': 4, 'CONTROL': 4, 'ALT': 8, 'MOD3': 32, 'SUPER': 64, 'MOD5': 128}
        parts = keys.split(' + ')
        mask = sum(mods[p] for p in parts[:-1])
        key = parts[-1]
        try:
            binds = json.loads(hyprctl('binds', '-j') or '[]')
        except ValueError:
            return False
        return any(b.get('modmask') == mask and b.get('key', '').upper() == key
                   for b in binds)

    def apply(self, keys):
        self.remove()
        self.error = None
        if not keys:
            return
        if not os.environ.get('HYPRLAND_INSTANCE_SIGNATURE'):
            self.error = 'Hyprland no detectado'
            return
        try:
            keys = self.normalize(keys)
        except ValueError as e:
            self.error = str(e)
            self.log(self.error)
            return
        if self.in_use(keys):
            self.error = f'{keys} ya está asignado a otra acción; elige otra combinación'
            self.log('atajo:', self.error)
            return
        cmd = json.dumps(f'{shlex.quote(self.bin)} {self.command}', ensure_ascii=False)
        out = hyprctl('eval', f'hl.bind("{keys}", hl.dsp.exec_cmd({cmd}))')
        if out == 'ok' and self.release:
            up = json.dumps(f'{shlex.quote(self.bin)} {self.release}', ensure_ascii=False)
            out = hyprctl('eval', f'hl.bind("{keys}", hl.dsp.exec_cmd({up}), {{release = true}})')
            if out != 'ok':
                hyprctl('eval', f'hl.unbind("{keys}")')
        if out.strip() == 'ok':
            self.current = keys
            self.log('atajo:', self.command, keys)
        else:
            self.error = f'Hyprland rechazó el atajo: {out[:120]}'
            self.log(self.error)

    def remove(self):
        if self.current:
            hyprctl('eval', f'hl.unbind("{self.current}")')
            self.log('atajo retirado:', self.current)
            self.current = None

    def status(self):
        return {'keys': self.current, 'error': self.error}

    def watch(self, loop):
        """Escucha socket2 de Hyprland: tras 'configreloaded' vuelve a aplicar el atajo."""
        sig = os.environ.get('HYPRLAND_INSTANCE_SIGNATURE')
        xdg = os.environ.get('XDG_RUNTIME_DIR')
        if not sig or not xdg:
            return
        path = f'{xdg}/hypr/{sig}/.socket2.sock'

        async def run():
            while True:
                try:
                    reader, _w = await asyncio.open_unix_connection(path)
                    while True:
                        line = await reader.readline()
                        if not line:
                            break
                        if line.startswith(b'configreloaded') and self.current:
                            keys, self.current = self.current, None
                            await asyncio.sleep(0.3)
                            await asyncio.to_thread(self.apply, keys)
                except (OSError, ConnectionError):
                    pass
                await asyncio.sleep(10)
        loop.create_task(run())
