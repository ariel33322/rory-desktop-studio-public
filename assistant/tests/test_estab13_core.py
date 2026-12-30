#!/usr/bin/env python3
"""Bloque de estabilización 1.3 · ciclo de vida de reservas, reconciliaciones y negociación (núcleo real en proceso).

Barreras DETERMINISTAS (sin esperas temporales): escritores falsos por conexión que pueden RETENER la respuesta de una
orden hasta liberarla a mano, el candado de escritura del cliente (`_lock._waiters`) y la reconexión simulada (generación
y escritor nuevos). Reproduce exactamente T1.2-A y T1.2-B de la verificación de Codex y añade secuencias adversas.
Invariantes comprobadas:
  I1 una reserva cancelada (o terminada) nunca emite `life-suggest` ni ninguna otra orden de su ejecución salvo la
     cancelación por su propio `run`;
  I2 toda orden de una ejecución o de una reconciliación sale solo por la conexión (generación) a la que pertenece;
  I3 ninguna cancelación sin `run` sale del núcleo;
  I4 una tarea vieja no termina, reactiva ni cancela una ejecución posterior;
  I5 una negociación por generación; un fallo tardío no borra capacidades válidas; `compat` estricto.
Uso: PYTHONPATH=. python3 tests/test_estab13_core.py
"""
import asyncio
import json
import os
import sys
import tempfile
from pathlib import Path

WORK = tempfile.TemporaryDirectory(prefix='rory-estab13-')
ROOT = Path(WORK.name)
os.environ.update(RORY_HOME=str(ROOT / 'home'), RORY_AVATAR_SOCK=str(ROOT / 'avatar-inexistente'),
                  RORY_RUNTIME=str(ROOT / 'run'), RORY_SECRETS_BACKEND='file')
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from core import service  # noqa: E402

n, fails = 0, []
WRITERS = []
HOOK = []          # observadores síncronos de cada escritura (para comprobar invariantes en el INSTANTE de escribir)


def check(c, msg, **d):
    global n
    n += 1
    print(('ok   ' if c else 'FAIL ') + msg + (f'  {d}' if d and not c else ''), flush=True)
    if not c:
        fails.append(msg)


LIFE = {'available': True, 'running': True, 'visible': True, 'posture': 'stand', 'support': {'kind': 'floor'},
        'grabbed': False, 'plan': None, 'prankRun': None, 'brain': {'engaged': False},
        'settings': {'enabled': True, 'allow_walk': True, 'allow_cursor_play': True, 'allow_perch': True,
                     'allow_halberd': True, 'allow_move_windows': False},
        'clips': ['idle', 'mischief', 'laugh', 'hop_joy', 'walk', 'run', 'swat_r', 'swat_l']}
CAPS = {'proto': 2, 'caps': ['prank-run', 'windows-policy', 'windows-grant']}


class Writer:
    """Escritor falso de UNA conexión. `hold`: órdenes cuya respuesta queda retenida hasta `release`."""
    def __init__(self, client, gen):
        self.c, self.gen, self.lines, self.hold, self.held = client, gen, [], set(), []
        WRITERS.append(self)

    def write(self, data):
        req = json.loads(data)
        self.lines.append(req)
        for h in HOOK:
            h(self, req)
        fut = self.c.pending.get(req['id'])
        cmd = req['cmd']
        res = (CAPS if cmd == 'hello' else LIFE if cmd == 'life' else
               {'plan': req['names'][0], 'run': req.get('run')} if cmd == 'life-suggest' else {})
        msg = {'ok': True, 'result': res, 'id': req['id']}
        if cmd in self.hold:
            self.held.append((cmd, fut, msg))
        elif fut and not fut.done():
            asyncio.get_running_loop().call_soon(lambda: fut.done() or fut.set_result(msg))

    def release(self, cmd, **over):
        """Entrega (tarde) la respuesta retenida de `cmd`, con `over` sustituyendo campos de `result` (o `ok`)."""
        for i, (c, fut, msg) in enumerate(self.held):
            if c == cmd:
                del self.held[i]
                msg = dict(msg, ok=over.pop('ok', msg['ok']))
                msg['result'] = over.pop('result', dict(msg['result'], **over))
                if fut and not fut.done():
                    fut.set_result(msg)
                return True
        return False

    async def drain(self):
        pass

    def cmds(self, cmd=None):
        return [x['cmd'] for x in self.lines if cmd in (None, x['cmd'])]

    def of(self, cmd):
        return [x for x in self.lines if x['cmd'] == cmd]


def connect(a, caps=True):
    """Como `_loop` al conectar: generación nueva, capacidades vacías, escritor nuevo. `caps`: ya negociadas."""
    a.gen += 1
    a.caps, a.caps_gen = None, -1
    a.connected, a.writer = True, Writer(a, a.gen)
    if caps:
        a.caps, a.caps_gen = set(CAPS['caps']), a.gen
    return a.writer


async def until(cond, k=2000):
    """Barrera sin tiempo: cede el bucle hasta que se cumpla `cond`."""
    for _ in range(k):
        if cond():
            return True
        await asyncio.sleep(0)
    return False


async def settle(c):
    if c._prank_task:
        await asyncio.wait_for(asyncio.gather(c._prank_task, return_exceptions=True), 5)
    for _ in range(50):
        await asyncio.sleep(0)


def invariants(label):
    bad = [x for w in WRITERS for x in w.lines if x['cmd'] in ('prank-cancel', 'life-suggest') and not x.get('run')]
    check(not bad, f'I3 ({label}): ninguna cancelación ni travesura sale sin identificador de ejecución', bad=bad)


async def main():
    c = service.Core()
    c.loop = asyncio.get_running_loop()
    c.emit = lambda *_: None
    c.mischief.cfg['enabled'] = True
    c.mischief.cfg['behaviors']['celebrar'] = True
    a = c.avatar
    step = lambda: c.mischief_step(only='celebrar', test=True)  # noqa: E731
    try:
        # ── T1.2-A · reproducción exacta de Codex: cancelar en la misma iteración, antes de que arranque el despacho ──
        w = connect(a)
        d = await step()
        run = (c.mischief.current or {}).get('run')
        c.mischief_cancel('cancelada por la prueba')
        await settle(c)
        check(d and d.get('chosen') == 'celebrar' and run, 'barrera: reserva hecha (celebrar) antes de cancelar', d=d)
        check(not w.of('life-suggest'), 'T1.2-A: reserva cancelada antes del despacho → nunca emite life-suggest', w=w.cmds())
        check(all(x.get('run') == run for x in w.of('prank-cancel')),
              'T1.2-A: la cancelación de esa reserva lleva su propio run', pc=w.of('prank-cancel'))

        # ── cancelar mientras la orden espera el candado de escritura ──
        w = connect(a)
        await step()
        await a._lock.acquire()
        await until(lambda: a._lock._waiters)
        c.mischief_cancel('cancelada con la orden en cola')
        a._lock.release()
        await settle(c)
        check(not w.of('life-suggest'), 'I1: reserva cancelada con la orden esperando el candado → no sale', w=w.cmds())

        # ── Codex: la tarea de una reserva YA cancelada se entrega tras preparar otra generación negociada ──
        w1 = connect(a)
        await step()
        c.mischief_cancel('cancelada')
        w2 = connect(a)                                      # nueva conexión con capacidades ya negociadas
        await settle(c)
        check(not w1.of('life-suggest') and not w2.of('life-suggest'),
              'T1.2-A: reserva cancelada + nueva generación negociada → nada en ningún escritor', w1=w1.cmds(), w2=w2.cmds())

        # ── reserva VIGENTE (sin cancelar) hecha con la conexión 1 y despachada con la 2 ya negociada ──
        w1 = connect(a)
        await step()
        run = c.mischief.current['run']
        w2 = connect(a)
        await settle(c)
        check(not w2.of('life-suggest') and not w1.of('life-suggest'),
              'I2: una reserva de la conexión 1 nunca se despacha por la conexión 2 (aunque esté negociada)', w2=w2.cmds())
        check(c.mischief.current is None or c.mischief.current.get('run') != run,
              'I2: esa reserva queda en un estado terminal (no «en curso»)', cur=c.mischief.current)
        c.mischief.finished('cancelada', run=run)            # aislamiento entre escenarios (sin efecto si ya terminó)

        # ── cancelar tras el despacho y antes del acuse; luego llega el acuse ──
        w = connect(a)
        w.hold.add('life-suggest')
        await step()
        run = c.mischief.current['run']
        await until(lambda: w.of('life-suggest'))
        c.mischief_cancel('cancelada antes del acuse')
        await until(lambda: w.of('prank-cancel'))
        w.release('life-suggest')
        await settle(c)
        pc = w.of('prank-cancel')
        check(pc and all(x.get('run') == run for x in pc) and len(w.of('life-suggest')) == 1,
              'I1: cancelación entre despacho y acuse → solo prank-cancel con ese run, sin reenvíos', pc=pc)
        check(c.mischief.current is None, 'I1: el acuse tardío no reactiva la reserva cancelada', cur=c.mischief.current)
        hist = len(c.mischief.history)
        c.on_prank_event({'event': 'prank', 'plan': 'prank_celebrate', 'run': run, 'result': 'hecha'})
        check(c.mischief.current is None and len(c.mischief.history) == hist,
              'I1: un evento final tardío de la ejecución cancelada no la reabre ni cuenta de nuevo')

        # ── I4: una tarea vieja (en cola) frente a una ejecución nueva ──
        w = connect(a)
        await step()
        old = c.mischief.current['run']
        await a._lock.acquire()
        await until(lambda: a._lock._waiters)
        c.mischief_cancel('cancelada: llega otra')
        c.mischief.started('celebrar', 'prueba', test=True, run='nuevo13')   # otra ejecución ya reservada
        a._lock.release()
        await settle(c)
        check(not [x for x in w.of('life-suggest') if x.get('run') == old] and (c.mischief.current or {}).get('run') == 'nuevo13',
              'I4: la tarea de la reserva cancelada no despacha ni termina la ejecución posterior', w=w.lines[-4:])
        c.mischief.finished('cancelada', run='nuevo13')

        # ── T1.2-B · reproducción exacta: reconciliación obsoleta + host legado sin prankRun ──
        w1 = connect(a)
        w1.hold.add('life')
        t = asyncio.ensure_future(c.avatar_reconcile())
        await until(lambda: w1.of('life'))
        w2 = connect(a)                                      # reconexión mientras la reconciliación espera `life`
        w1.release('life', plan='prank_celebrate', prankRun=None)
        await asyncio.wait_for(t, 5)
        check(not w2.lines, 'T1.2-B: la reconciliación de la conexión 1 no envía nada por la conexión 2', w2=w2.lines)

        # ── reconciliación vigente ante un plan legado sin identificador: no hay cancelación genérica ──
        w = connect(a)
        w.hold.add('life')
        t = asyncio.ensure_future(c.avatar_reconcile())
        await until(lambda: w.of('life'))
        w.release('life', plan='prank_celebrate', prankRun=None)
        await asyncio.wait_for(t, 5)
        check(not w.of('prank-cancel'), 'T1.2-B: sin identificador no se envía una cancelación genérica', w=w.cmds())
        w = connect(a)
        w.hold.add('life')
        t = asyncio.ensure_future(c.avatar_reconcile())
        await until(lambda: w.of('life'))
        w.release('life', plan='prank_celebrate', prankRun='huerfana1')
        await asyncio.wait_for(t, 5)
        check([x.get('run') for x in w.of('prank-cancel')] == ['huerfana1'],
              'reconciliación: una travesura huérfana identificada se cancela por su run', w=w.of('prank-cancel'))

        # ── T1.2-B · acuse tardío sin eco de run para el primer plan, con un segundo ya reservado ──
        w = connect(a)
        w.hold.add('life-suggest')
        await step()
        await until(lambda: w.of('life-suggest'))
        c.mischief_cancel('cancelada')
        t_old = c._prank_task
        w.hold.discard('life-suggest')
        await step()
        second = c.mischief.current['run']
        await settle(c)
        w.release('life-suggest', run=None)                  # acuse malformado del PRIMER plan
        await asyncio.wait_for(asyncio.gather(t_old, return_exceptions=True), 5)
        await until(lambda: False, 50)
        check(not [x for x in w.of('prank-cancel') if x.get('run') in (None, second)] and c.mischief.current
              and c.mischief.current['run'] == second,
              'T1.2-B: un acuse tardío malformado no cancela el plan siguiente', pc=w.of('prank-cancel'))
        c.mischief.finished('cancelada', run=second)

        # ── caducidad tras reconectar: la cancelación va por la conexión de la ejecución, con su run ──
        w1 = connect(a)
        await step()
        await settle(c)
        run = c.mischief.current['run']
        w2 = connect(a)
        c.mischief.current['deadline'] = 0
        c.mischief_guard()
        await until(lambda: False, 50)
        check(not w2.of('prank-cancel'), 'T1.2-B: la cancelación por caducidad no sale por la conexión nueva', w2=w2.cmds())

        # ── cierre del núcleo: identifica la ejecución ──
        w = connect(a)
        await step()
        await settle(c)
        run = c.mischief.current['run']
        sd = getattr(c, 'cancel_current_for_shutdown', None)
        if sd:
            await sd()
        else:                                                # 1.2: el fragmento de shutdown, tal cual
            c.mischief.finished('interrumpida', 'cierre del núcleo')
            await c.avatar.command('prank-cancel', reason='cierre del núcleo')
        check([x.get('run') for x in w.of('prank-cancel')] == [run], 'cierre del núcleo: prank-cancel con el run en curso',
              pc=w.of('prank-cancel'))

        invariants('todas las secuencias')

        # ── I5 · negociación ──
        w = connect(a, caps=False)
        w.hold.add('hello')
        t1 = asyncio.ensure_future(c.avatar_caps())
        t2 = asyncio.ensure_future(c.avatar_caps())
        await until(lambda: len(w.held) >= 1)
        await until(lambda: False, 20)
        hellos = len(w.of('hello'))
        w.release('hello')
        w.release('hello', ok=False, result=None)            # si hubo un segundo `hello`, su fallo llega después
        await asyncio.wait_for(asyncio.gather(t1, t2), 5)
        check(hellos == 1, 'I5: negociaciones simultáneas de una generación comparten un único hello', hellos=hellos)
        check(c.prank_compatible(), 'I5: un fallo tardío no borra las capacidades válidas de la generación', caps=a.caps)
        bad = {k: c.parse_hello({'proto': 3, 'compat': v, 'caps': CAPS['caps']}) for k, v in
               {'2.0': [2.0], 'True': [True], "'2'": ['2'], 'no lista': 2}.items()}
        check(all(not v for v in bad.values()), 'I5: compat estricto (solo el entero 2 en una lista)', bad=bad)
        check(c.PRANK_CAPS <= c.parse_hello({'proto': 3, 'compat': [1, 2], 'caps': CAPS['caps']}),
              'I5: compat [1, 2] con proto 3 se acepta')
        await fuzz(c)
    finally:
        c.router.shutdown()
        c.store.db.close()


async def fuzz(c, seqs=300, steps=25):
    """Intercalados adversos con semilla fija: reservar, cancelar, reconectar, retener/soltar acuses (bien, sin eco o
    con error), caducar, eventos finales y cesiones del bucle. En el INSTANTE de cada escritura: life-suggest solo de la
    reserva vigente y por la conexión con la que se reservó; prank-cancel siempre con run y por la conexión de esa
    reserva. Al final de cada secuencia: nada queda «en curso» sin reserva viva."""
    import random
    a, bad = c.avatar, []
    rgen = {}                                            # run → generación de la reserva (copia independiente)

    def watch(w, req):
        run = req.get('run')
        if req['cmd'] == 'life-suggest':
            cur = c.mischief.current or {}
            if cur.get('run') != run or rgen.get(run) != w.gen:
                bad.append(('life-suggest fuera de su reserva o conexión', run, w.gen, rgen.get(run), cur.get('run')))
        elif req['cmd'] == 'prank-cancel':
            if not run or rgen.get(run) not in (None, w.gen):
                bad.append(('prank-cancel sin run o por otra conexión', run, w.gen, rgen.get(run)))
    HOOK.append(watch)
    orig_started = c.mischief.started

    def started(name, *k, run=None, **kw):              # la reserva: generación vigente al reservar (cualquier versión)
        rgen[run] = a.gen
        return orig_started(name, *k, run=run, **kw)
    c.mischief.started = started
    rnd = random.Random(1303)
    ops = ['step', 'step', 'cancel', 'reconnect', 'hold', 'release_ok', 'release_noecho', 'release_err', 'expire',
           'event', 'yield', 'yield']
    try:
        for _ in range(seqs):
            w = connect(a)
            for _ in range(steps):
                op = rnd.choice(ops)
                w = a.writer
                if op == 'step':
                    await asyncio.wait_for(c.mischief_step(only='celebrar', test=True), 5)
                elif op == 'cancel':
                    c.mischief_cancel('fuzz')
                elif op == 'reconnect':                    # como `_loop`: aviso de desconexión y de conexión
                    a.connected = False
                    for f in list(a.pending.values()):
                        if not f.done():
                            f.set_result({'ok': False, 'error': 'avatar desconectado'})
                    a.pending.clear()
                    c.emit_avatar_state()
                    connect(a)
                    c.emit_avatar_state()
                elif op == 'hold':
                    w.hold.add('life-suggest')
                elif op.startswith('release'):
                    for ww in WRITERS[-4:]:
                        if op == 'release_ok':
                            ww.release('life-suggest')
                        elif op == 'release_noecho':
                            ww.release('life-suggest', run=None)
                        else:
                            ww.release('life-suggest', ok=False, result=None)
                    w.hold.discard('life-suggest')
                elif op == 'expire' and c.mischief.current:
                    c.mischief.current['deadline'] = 0
                    c.mischief_guard()
                elif op == 'event' and c.mischief.current:
                    c.on_prank_event({'event': 'prank', 'plan': 'prank_celebrate', 'run': c.mischief.current['run'],
                                      'result': 'hecha'})
                for _ in range(rnd.randint(0, 6)):
                    await asyncio.sleep(0)
            for ww in WRITERS[-6:]:                           # vaciar lo retenido y cerrar la secuencia
                ww.hold.clear()
                while ww.release('life-suggest'):
                    pass
            await settle(c)
            cur = c.mischief.current
            if cur and not (rgen.get(cur['run']) == a.gen and a.connected):
                bad.append(('en curso con una reserva de otra conexión', cur))
            c.mischief_cancel('fin de secuencia')
            await settle(c)
            del WRITERS[:-8]
    finally:
        HOOK.remove(watch)
        c.mischief.started = orig_started
    check(not bad, f'fuzz: {seqs} secuencias × {steps} pasos sin violar I1–I4 en el instante de escribir', bad=bad[:5])
    lim = getattr(c, 'LEASES_MAX', 32)
    check(len(getattr(c, '_leases', getattr(c, '_run_gen', {}))) <= lim, f'fuzz: reservas acotadas (≤ {lim})')


asyncio.run(main())
print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
raise SystemExit(1 if fails else 0)
