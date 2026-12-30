#!/usr/bin/env python3
"""Regresión de la fase 6.1 (auditoría M10): el botón «Avatar» decide por «cargado», no por «visible», y detener el
avatar comprueba el resultado. Sin procesos reales (subprocess sustituido). Uso: python3 tests/test_avatar_switch.py"""
import asyncio
import subprocess
import sys
import types
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from core import service  # noqa: E402

fails, count = [], 0


def check(cond, msg):
    global count
    count += 1
    if not cond:
        fails.append(msg)
        print('  FALLO:', msg)


def fake_run(rc, stdout):
    return lambda *a, **k: subprocess.CompletedProcess(a, rc, stdout=stdout, stderr='')


orig = service.subprocess.run
service.subprocess.run = fake_run(1, '{"ok": false, "error": "el host no terminó (procesos vivos: [123])"}\n')
try:
    service.stop_avatar()
    check(False, 'M10: un fallo al detener debe notificarse')
except ValueError as e:
    check('no terminó' in str(e), f'M10: el error del CLI llega al chat ({e})')
service.subprocess.run = fake_run(0, '{"ok": true, "result": {"stopped": true, "pids": [1, 2]}}\n')
try:
    service.stop_avatar()
    check(True, '')
except ValueError as e:
    check(False, f'M10: una parada correcta no debe fallar ({e})')
service.subprocess.run = orig

# el núcleo: «start» con el host cargado pero oculto lo muestra; «stop» con él cargado lo cierra
calls = []


class Av:
    connected, visible = True, False

    async def command(self, cmd, **kw):
        calls.append(cmd)


c = types.SimpleNamespace(avatar=Av(), avatar_busy=None, emit_avatar_state=lambda: None)
c.avatar_state = lambda: {'running': c.avatar.connected, 'visible': c.avatar.connected and c.avatar.visible is not False, 'busy': c.avatar_busy}
st = c.avatar_state()
check(st['running'] and not st['visible'], 'M10: cargado y oculto se distingue de apagado')
js = (ROOT / 'chat/ui/chat.js').read_text()
check("S.avatar?.running ? 'stop' : 'start'" in js, 'M10: el botón decide por «cargado» (running), no por «visible»')
asyncio.run(service.avatar_switch(c, 'start'))
check(calls == ['show'], f'M10: con el host cargado, «start» solo lo muestra ({calls})')

print(f'\n{count - len(fails)}/{count} comprobaciones correctas')
sys.exit(1 if fails else 0)
