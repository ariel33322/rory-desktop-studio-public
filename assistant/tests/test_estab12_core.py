#!/usr/bin/env python3
"""Bloque de estabilización 1.2 · T1: vínculo entre negociación y despacho (núcleo real en proceso, sin sockets).

Barreras DETERMINISTAS (sin esperas temporales): se retiene el candado de escritura del cliente del avatar, se espera a
que la orden quede en su cola (`_lock._waiters`), se simula la reconexión (generación y escritor nuevos, host antiguo) y
se libera. Invariantes:
  · una orden nunca sale por una conexión distinta de aquella con la que se negoció (ni `life-suggest`, ni `hello`, ni
    `prank-cancel`, ni ninguna otra: nada se redirige);
  · una respuesta tardía de otra generación no guarda capacidades;
  · las órdenes de la conexión vigente siguen saliendo (no se bloquea de más);
  · la respuesta `hello` se valida por forma (sin `TypeError`) y versión.
Uso: PYTHONPATH=. python3 tests/test_estab12_core.py
"""
import asyncio
import json
import os
import sys
import tempfile
from pathlib import Path

WORK = tempfile.TemporaryDirectory(prefix='rory-estab12-')
ROOT = Path(WORK.name)
os.environ.update(RORY_HOME=str(ROOT / 'home'), RORY_AVATAR_SOCK=str(ROOT / 'avatar-inexistente'),
                  RORY_RUNTIME=str(ROOT / 'run'), RORY_SECRETS_BACKEND='file')
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from core import service  # noqa: E402

n, fails = 0, []


def check(c, msg, **d):
    global n
    n += 1
    print(('ok   ' if c else 'FAIL ') + msg + (f'  {d}' if d and not c else ''), flush=True)
    if not c:
        fails.append(msg)


class Writer:
    """Escritor falso de UNA conexión. `legacy`: como el host anterior (sin `hello`, inicia sin devolver `run`)."""
    def __init__(self, client, gen, legacy=False):
        self.c, self.gen, self.legacy, self.lines = client, gen, legacy, []

    def write(self, data):
        req = json.loads(data)
        self.lines.append(req)
        fut = self.c.pending.get(req['id'])
        if self.legacy and req['cmd'] in ('hello', 'windows-policy'):
            res = {'ok': False, 'error': f'orden desconocida: {req["cmd"]}'}
        elif req['cmd'] == 'hello':
            res = {'ok': True, 'result': {'proto': 2, 'caps': ['prank-run', 'windows-policy', 'windows-grant']}}
        elif req['cmd'] == 'life-suggest':
            res = {'ok': True, 'result': {'plan': req['names'][0]} if self.legacy else {'plan': req['names'][0], 'run': req.get('run')}}
        else:
            res = {'ok': True, 'result': {}}
        if fut and not fut.done():
            asyncio.get_running_loop().call_soon(fut.set_result, dict(res, id=req['id']))

    async def drain(self):
        pass

    def cmds(self, cmd=None):
        return [x['cmd'] for x in self.lines if cmd in (None, x['cmd'])]


def connect(a, legacy=False):
    """Como `_loop` al conectar: generación nueva, capacidades vacías, escritor nuevo."""
    a.gen = getattr(a, 'gen', 0) + 1
    a.caps, a.caps_gen = None, -1
    a.connected, a.writer = True, Writer(a, a.gen, legacy)
    return a.writer


async def queued(lock):
    """Barrera: espera (sin tiempo) a que haya una orden esperando el candado."""
    for _ in range(1000):
        if lock._waiters:
            return True
        await asyncio.sleep(0)
    return False


async def main():
    c = service.Core()
    c.loop = asyncio.get_running_loop()
    c.emit = lambda *_: None
    a = c.avatar
    try:
        # ── T1.a · travesura en cola mientras se reconecta a un host antiguo ──
        w1 = connect(a)
        await c.avatar_caps()
        check(c.prank_compatible(), 'T1: capacidades negociadas con la conexión 1')
        c.mischief.started('celebrar', 'prueba', test=True, run='r12a')
        if hasattr(c, '_lease_new'):                      # 1.3: la reserva (como en mischief_step), con la conexión 1
            c._lease_new('r12a', a.gen)
        await a._lock.acquire()
        t = asyncio.ensure_future(c.prank_run('celebrar', True, 'juguetona', 'r12a'))
        in_q = await queued(a._lock)
        w2 = connect(a, legacy=True)                      # reconexión: el host nuevo es el antiguo
        a._lock.release()
        await asyncio.wait_for(t, 5)
        check(in_q, 'barrera: la orden quedó esperando el candado de escritura')
        check(not w2.cmds('life-suggest') and not w1.cmds('life-suggest'),
              'T1.a: una travesura negociada con la conexión 1 nunca sale por la conexión 2 (ni por la 1, ya cerrada)',
              w1=w1.cmds(), w2=w2.cmds())
        h = c.mischief.history[-1] if c.mischief.history else {}
        check(c.mischief.current is None and h.get('result') in ('rechazada', 'error'),
              'T1.a: la ejecución queda cerrada (sin quedar «en curso»)', h=h)

        # ── T1.a · cancelación y otras órdenes: tampoco se redirigen ──
        await a._lock.acquire()
        t = asyncio.ensure_future(a.command('prank-cancel', run='r12a'))
        await queued(a._lock)
        w3 = connect(a)
        a._lock.release()
        r = await asyncio.wait_for(t, 5)
        check(not w3.lines and not (r or {}).get('ok'), 'T1.a: ninguna orden en cola se redirige a la conexión nueva', r=r, w3=w3.cmds())

        # ── respuesta tardía: `hello` de la generación anterior no guarda capacidades ──
        await a._lock.acquire()
        t = asyncio.ensure_future(c.avatar_caps())
        await queued(a._lock)
        w4 = connect(a, legacy=True)
        a._lock.release()
        caps = await asyncio.wait_for(t, 5)
        check(not w4.cmds('hello') and not caps and a.caps is None,
              'T1.a: un `hello` pendiente no se envía a la conexión nueva ni reactiva capacidades', caps=caps, w4=w4.cmds())
        await c.avatar_caps()
        check(not c.prank_compatible(), 'T1: la conexión nueva (antigua) se negocia por sí misma → incompatible')

        # ── sin bloqueo de más: la conexión vigente funciona ──
        w5 = connect(a)
        await c.avatar_caps()
        r = await a.command('ping')
        check(c.prank_compatible() and (r or {}).get('ok') and w5.cmds() == ['hello', 'ping'],
              'T1: con la conexión vigente las órdenes salen con normalidad', w5=w5.cmds())

        # ── forma de `hello` ──
        async def caps_for(res):
            connect(a)
            orig = a.command

            async def fake(cmd, *k, **kw):
                return res
            a.command = fake
            try:
                return await c.avatar_caps()
            except Exception as e:  # noqa: BLE001
                return f'excepción {type(e).__name__}'
            finally:
                a.command = orig
        ok3 = {'proto': 2, 'caps': ['prank-run', 'windows-policy', 'windows-grant']}
        out = {k: await caps_for({'ok': True, 'result': v}) for k, v in {
            'caps numérico': {'proto': 2, 'caps': 7}, 'caps con no-texto': {'proto': 2, 'caps': ['prank-run', 3]},
            'proto texto': {'proto': '2', 'caps': ok3['caps']}, 'proto 1': {'proto': 1, 'caps': ok3['caps']},
            'proto 999 sin compat': {'proto': 999, 'caps': ok3['caps']}, 'result lista': [1]}.items()}
        check(all(isinstance(v, set) and not (c.PRANK_CAPS <= v) for v in out.values()),
              'T1.b: respuestas `hello` malformadas o de otra versión → incompatible, sin excepciones', out=out)
        good = await caps_for({'ok': True, 'result': ok3})
        fut = await caps_for({'ok': True, 'result': {'proto': 3, 'compat': [2], 'caps': ok3['caps']}})
        check(c.PRANK_CAPS <= good and c.PRANK_CAPS <= fut,
              'T1.b: proto 2, o una versión futura que declare compatibilidad con 2 (`compat`), se aceptan', good=good, fut=fut)
    finally:
        c.router.shutdown()
        c.store.db.close()


asyncio.run(main())
print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
raise SystemExit(1 if fails else 0)
