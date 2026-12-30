#!/usr/bin/env python3
"""Travesuras (6.3-A) dentro de un núcleo REAL aislado (RORY_HOME temporal, proveedor simulado, sin red) con un avatar
FALSO por socket que registra cada orden: ejecución solo por `life-suggest` (prank), nada no implementado llega al avatar,
protecciones (no molestar, pausa, autonomía), cancelación por ajustes, por el usuario, por el botón y por arrastre,
rechazo, pérdida de conexión, recuperación tras un cierre brusco y ordenado, simulador, persistencia y consumo.
La Rory del usuario no se toca. Uso: python3 tests/test_mischief_core.py"""
import json, os, signal, socket, subprocess, sys, tempfile, threading, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TMP = Path(tempfile.mkdtemp(prefix='rory-misc-', dir=os.environ.get('RORY_TEST_TMP')))
os.environ['RORY_HOME'] = str(TMP / 'home')
AVSOCK = Path(tempfile.mkdtemp(prefix='av-', dir=os.environ.get('XDG_RUNTIME_DIR'))) / 'c.sock'
os.environ['RORY_AVATAR_SOCK'] = str(AVSOCK)
os.environ['RORY_RUNTIME'] = tempfile.mkdtemp(prefix='rt-', dir=os.environ.get('XDG_RUNTIME_DIR'))
os.environ['RORY_SECRETS_BACKEND'] = 'file'
sys.path.insert(0, str(ROOT))
(TMP / 'home/config').mkdir(parents=True)
(TMP / 'home/config/settings.json').write_text(json.dumps({'ai': {'simulate': True}, 'chat': {'shortcut': ''}}))
from core import paths  # noqa: E402

fails, n = [], 0


def check(c, msg, **d):
    global n
    n += 1
    print(('ok   ' if c else 'FAIL ') + msg + (f'  {d}' if d else ''), flush=True)
    if not c:
        fails.append(msg)


class FakeAvatar:
    """Host del avatar falso: responde como el real a lo que usa el núcleo y anota cada orden."""
    def __init__(self):
        self.cmds, self.conns, self.plan = [], [], None
        self.auto, self.reject = True, False
        self.pointer = {'on': True, 'dist_m': 0.5, 'height_m': 1.1, 'dx_m': 0.3, 'reach_top_m': 1.7, 'reachable': True, 'idle_s': 2.0}
        self.outcome = None
        self.windows = {'open': [{'class': 'kitty', 'title': 'notas', 'floating': True, 'active': False}],
                        'peek': [{'class': 'kitty', 'title': 'notas'}], 'sit': [], 'push': [{'class': 'kitty', 'title': 'notas'}],
                        'moved': [], 'hyprland': True}
        self.srv = socket.socket(socket.AF_UNIX)
        self.srv.bind(str(AVSOCK)); self.srv.listen(4)
        self.alive = True
        threading.Thread(target=self._accept, daemon=True).start()

    def _accept(self):
        while self.alive:
            try:
                s, _ = self.srv.accept()
            except OSError:
                return
            self.conns.append(s)
            threading.Thread(target=self._serve, args=(s,), daemon=True).start()

    def send(self, obj):
        for s in list(self.conns):
            try:
                s.sendall((json.dumps(obj) + '\n').encode())
            except OSError:
                pass

    def _serve(self, s):
        f = s.makefile('rb')
        for line in f:
            req = json.loads(line)
            cmd = req.get('cmd')
            self.cmds.append(req)
            res, ok = {}, True
            if cmd == 'subscribe':
                res = {'visible': True}
            elif cmd == 'life':
                res = {'available': True, 'running': True, 'visible': True, 'posture': 'stand', 'support': {'kind': 'floor'},
                       'grabbed': False, 'plan': self.plan, 'prankRun': getattr(self, 'run', None) if self.plan else None,
                       'brain': {'engaged': False},
                       'settings': {'enabled': True, 'allow_walk': True, 'allow_cursor_play': True, 'allow_perch': True,
                                    'allow_halberd': True, 'allow_move_windows': False},
                       'clips': ['idle', 'mischief', 'laugh', 'hop_joy', 'walk', 'run', 'swat_r', 'swat_l'], 'pointer': self.pointer,
                       'windows': self.windows}
            elif cmd == 'life-suggest':
                if self.reject:
                    ok = False
                else:
                    self.plan = req['names'][0]
                    self.run = req.get('run')                  # T1: el avatar devuelve el identificador de ejecución
                    res = {'plan': self.plan, 'run': self.run}
                    if self.auto:
                        threading.Timer(0.4, self.end, args=('hecha',)).start()
            elif cmd == 'windows-restore':
                res = {'ok': True, 'results': [{'class': 'kitty', 'restored': True, 'reason': None}]}
            elif cmd == 'prank-cancel':
                hit = bool(self.plan) and req.get('run') in (None, getattr(self, 'run', None))
                res = {'cancelled': hit}
                if hit:
                    self.plan = None
            elif cmd == 'windows-policy':
                self.policy = req
            elif cmd == 'hello':                       # bloque 1.1: contrato negociado
                res = {'proto': 2, 'caps': ['prank-run', 'windows-policy', 'windows-grant']}
            msg = {'id': req.get('id'), 'ok': ok, 'result': res} if ok else {'id': req.get('id'), 'ok': False,
                                                                              'error': 'no le parece oportuno ahora'}
            try:
                s.sendall((json.dumps(msg) + '\n').encode())
            except OSError:
                return

    def end(self, result, reason=''):
        if self.plan:
            self.send({'event': 'prank', 'plan': self.plan, 'run': getattr(self, 'run', None), 'result': result, 'reason': reason, 'posture': 'stand',
                       'outcome': self.outcome if self.plan != 'prank_celebrate' else None})
            self.plan = None

    def close(self):
        self.alive = False
        for s in self.conns:
            try:
                s.shutdown(socket.SHUT_RDWR); s.close()
            except OSError:
                pass
        self.srv.close()
        AVSOCK.unlink(missing_ok=True)

    def count(self, cmd, **match):
        return sum(1 for c in self.cmds if c.get('cmd') == cmd and all(c.get(k) == v for k, v in match.items()))


class C:
    def __init__(self):
        self.s = socket.socket(socket.AF_UNIX)
        self.s.connect(str(paths.CORE_SOCK))
        self.f = self.s.makefile('rb')
        self.i = 0

    def call(self, cmd, **kw):
        self.i += 1
        self.s.sendall((json.dumps({'cmd': cmd, 'id': self.i, **kw}) + '\n').encode())
        while True:
            m = json.loads(self.f.readline())
            if m.get('id') == self.i:
                if not m.get('ok'):
                    raise RuntimeError(m.get('error'))
                return m['result']


def start():
    p = subprocess.Popen([sys.executable, '-m', 'core.service'], cwd=ROOT, stdout=open(TMP / 'core.out', 'a'), stderr=subprocess.STDOUT)
    for _ in range(80):
        try:
            c = C()
            break
        except OSError:
            time.sleep(0.1)
    else:
        raise RuntimeError('el núcleo no arrancó')
    for _ in range(60):                                  # espera a que conecte con el avatar falso
        if c.call('mischief.state')['avatar']['connected']:
            break
        time.sleep(0.2)
    return p, c


def until(fn, secs=6):
    t = time.time()
    while time.time() - t < secs:
        v = fn()
        if v:
            return v
        time.sleep(0.15)
    return None


def last(c):
    h = c.call('mischief.state')['history']
    return h[0] if h else {'result': None}


av = FakeAvatar()
core, c = start()
try:
    g = c.call('mischief.get')
    cat = {x['name']: x for x in g['catalog']}
    check(len(cat) == 11 and g['is_default'], 'catálogo de 11 y ajustes predeterminados')
    check([k for k, x in cat.items() if x['implemented']] == ['perseguir_puntero', 'atrapar_puntero', 'golpear_puntero',
                                                              'asomarse_ventana', 'sentarse_ventana', 'empujar_ventana', 'celebrar'],
          'implementadas: celebrar, las tres del puntero y las tres de ventanas')
    check(all(any('no implementado' in b for b in x['blocked']) for x in cat.values() if not x['implemented']),
          'los no implementados aparecen bloqueados con su motivo')
    check(any('travesura reciente' in b for b in cat['celebrar']['blocked']), '«celebrar» sin travesura previa: bloqueada y explicada')
    st = c.call('mischief.state')
    check(st['preview']['chosen'] is None and st['preview']['reason'], 'diagnóstico: motivo de la decisión actual', reason=st['preview']['reason'])

    # prueba segura con el avatar
    r = c.call('mischief.try', only='celebrar')
    check(r['decision']['chosen'] == 'celebrar', 'prueba: elige celebrar', reason=r['decision']['reason'])
    check(av.count('life-suggest', prank=True, names=['prank_celebrate']) == 1, 'se pide al cerebro de vida con prank=true (sin otro sistema)')
    check(av.count('life-suggest', prank=True, preempt=True) == 1, 'la prueba manual pide interrumpir el gesto en curso (preempt)')
    h = until(lambda: (lambda x: x if x['result'] == 'hecha' else None)(last(c)))
    check(h and h['source'] == 'prueba', 'el avatar confirma el final → «hecha» en el historial', h=h)
    check(c.call('mischief.state')['current'] is None and c.call('mischief.state')['last_hour'] == 0, 'la prueba no cuenta en los límites')

    # 6.3-B: puntero — parámetros, variante por estado, resultado real
    av.outcome = {'ok': True, 'outcome': 'golpeó el puntero', 'detail': '1/1'}
    r = c.call('mischief.try', only='golpear_puntero', mood='irritada')
    check(r['decision']['chosen'] == 'golpear_puntero', 'prueba: golpear el puntero', reason=r['decision']['reason'])
    sug = [x for x in av.cmds if x.get('cmd') == 'life-suggest'][-1]
    check(sug.get('names') == ['prank_swat'] and sug.get('params', {}).get('state') == 'irritada' and 'detect_m' in sug['params'],
          'se pide prank_swat con la variante (irritada) y los ajustes', params=sug.get('params'))
    h = until(lambda: (lambda x: x if x['name'] == 'golpear_puntero' and x['result'] else None)(last(c)))
    check(h and h['result'] == 'hecha' and 'golpeó' in h['detail'], 'resultado real en el historial', h=h)
    av.outcome = {'ok': False, 'outcome': 'se rinde', 'detail': 'tiempo máximo de persecución'}
    av.pointer = dict(av.pointer, dist_m=2.5, dx_m=2.4, reachable=False)
    r = c.call('mischief.try', only='perseguir_puntero')
    h = until(lambda: (lambda x: x if x['name'] == 'perseguir_puntero' else None)(last(c)))
    check(h and h['result'] == 'sin éxito' and 'se rinde' in h['detail'], 'se rinde → «sin éxito» (no se celebra)', h=h)
    av.pointer = {'on': False}
    b0 = av.count('life-suggest')
    r = c.call('mischief.try', only='atrapar_puntero')
    check(not r['decision']['chosen'] and av.count('life-suggest') == b0 and 'monitor' in r['decision']['reason'],
          'puntero fuera del monitor → no lo intenta y lo explica', reason=r['decision']['reason'])
    av.pointer, av.outcome = {'on': True, 'dist_m': 0.5, 'height_m': 1.1, 'dx_m': 0.3, 'reach_top_m': 1.7, 'reachable': True, 'idle_s': 2.0}, None
    try:
        c.call('mischief.try', only='golpear_puntero', mood='furiosa'); bad = False
    except Exception:
        bad = True
    check(bad, 'estado de prueba desconocido → rechazado')

    # 6.3-C: ventanas
    av.outcome = {'ok': True, 'outcome': 'se asomó', 'detail': '2 vez/veces'}
    r = c.call('mischief.try', only='asomarse_ventana')
    sug = [x for x in av.cmds if x.get('cmd') == 'life-suggest'][-1]
    h = until(lambda: (lambda x: x if x['name'] == 'asomarse_ventana' and x['result'] else None)(last(c)))
    check(sug.get('names') == ['prank_peek'] and 'exclude' in sug.get('params', {}) and h and h['result'] == 'hecha',
          'asomarse: se pide prank_peek con exclusiones y termina', h=h and h.get('detail'))
    r = c.call('mischief.try', only='sentarse_ventana')
    check(not r['decision']['chosen'] and 'sentarse' in r['decision']['reason'], 'sentarse: sin borde libre → lo explica', reason=r['decision']['reason'])
    r = c.call('mischief.try', only='empujar_ventana')
    check(not r['decision']['chosen'] and 'desactivada' in r['decision']['reason'], 'empujar: apagada de fábrica', reason=r['decision']['reason'])
    c.call('mischief.set', config={'behaviors': {'empujar_ventana': True}, 'intensity': 70})
    b0 = av.count('life-suggest')
    r = c.call('mischief.try', only='empujar_ventana')
    check(not r['decision']['chosen'] and av.count('life-suggest') == b0 and 'autorizado' in r['decision']['reason'],
          'empujar: sin autorización nunca llega al avatar', reason=r['decision']['reason'])
    c.call('mischief.set', config={'push_allow': [{'app': 'kitty'}], 'behaviors': {'empujar_ventana': True}})
    check(until(lambda: (getattr(av, 'policy', None) or {}).get('apps') == ['kitty']), 'W1: la política vigente llega al avatar al cambiar',
          policy=getattr(av, 'policy', None))
    av.outcome = {'ok': True, 'outcome': 'la empujó', 'detail': '120 px'}
    r = c.call('mischief.try', only='empujar_ventana', mood='juguetona')
    sug = [x for x in av.cmds if x.get('cmd') == 'life-suggest'][-1]
    check(r['decision']['chosen'] == 'empujar_ventana' and 'push_allow' not in sug['params'] and sug.get('run'),
          'empujar: autorizada → se pide con su identificador; los permisos no viajan en la orden', reason=r['decision']['reason'])
    until(lambda: (lambda x: x if x['name'] == 'empujar_ventana' and x['result'] else None)(last(c)))
    w = c.call('mischief.windows')
    check(w['windows']['open'][0]['class'] == 'kitty' and w['push_allow'], 'panel: ventanas a la vista y permisos')
    rr = c.call('mischief.restore_windows')
    check(av.count('windows-restore') == 1 and rr['results'][0]['restored'], 'restaurar ventanas desplazadas → orden al avatar')
    c.call('mischief.set', config={'push_allow': [], 'behaviors': {'empujar_ventana': False}, 'intensity': 50})

    # lo no implementado nunca llega al avatar
    before = av.count('life-suggest')
    for name in [k for k, x in cat.items() if not x['implemented']]:
        r = c.call('mischief.try', only=name)
        if r['decision']['chosen']:
            break
    check(av.count('life-suggest') == before and not r['decision']['chosen'], 'ninguna travesura no implementada llega al avatar (10 intentos)')

    # protecciones
    for label, on, off in (('modo no molestar', ('emotion.dnd', {'enabled': True}), ('emotion.dnd', {'enabled': False})),
                           ('sistema emocional en pausa', ('emotion.pause', {'paused': True}), ('emotion.pause', {'paused': False})),
                           ('autonomía en pausa', ('autonomy.set', {'config': {'enabled': False}}), ('autonomy.set', {'config': {'enabled': True}})),
                           ('travesuras desactivadas', ('mischief.set', {'config': {'enabled': False}}), ('mischief.set', {'config': {'enabled': True}}))):
        c.call(on[0], **on[1]); b0 = av.count('life-suggest')
        r = c.call('mischief.try', only='celebrar')
        check(not r['decision']['chosen'] and av.count('life-suggest') == b0 and label in ' '.join(r['decision']['blocked']),
              f'protección: {label} → no actúa', reason=r['decision']['reason'])
        c.call(off[0], **off[1])
    c.call('mischief.set', config={'behaviors': {'celebrar': False}})
    r = c.call('mischief.try', only='celebrar')
    check(not r['decision']['chosen'], 'interruptor individual apagado → no actúa', reason=r['decision']['reason'])
    c.call('mischief.set', config={'behaviors': {'celebrar': True}})

    # cancelaciones
    av.auto = False

    def run_and(action, expect, label, result='cancelada'):
        k0 = av.count('prank-cancel')
        c.call('mischief.try', only='celebrar')
        check(c.call('mischief.state')['current'] is not None and av.plan == 'prank_celebrate', f'{label}: en curso')
        action()
        h = until(lambda: (lambda x: x if x['result'] == result else None)(last(c)))
        check(h and expect in h['detail'] and c.call('mischief.state')['current'] is None, f'{label}: «{result}» ({expect})', h=h)
        return av.count('prank-cancel') - k0

    k = run_and(lambda: c.call('mischief.set', config={'enabled': False}), 'travesuras desactivadas', 'desactivar las travesuras')
    check(k >= 1 and until(lambda: av.plan is None), 'desactivar: el avatar recibe prank-cancel al instante')
    c.call('mischief.set', config={'enabled': True})
    k = run_and(lambda: c.call('chat.typing'), 'el usuario interactúa', 'el usuario escribe')
    check(k >= 1, 'interacción del usuario: prank-cancel enviado')
    r = c.call('mischief.try', only='celebrar')
    check(not r['decision']['chosen'] and 'conversación activa' in ' '.join(r['decision']['blocked']),
          'tras escribir el usuario: conversación activa → no actúa', reason=r['decision']['reason'])
    c.call('emotion.reset')                       # estado aislado de la prueba: vuelve al reposo
    k = run_and(lambda: c.call('mischief.cancel'), 'cancelada por el usuario', 'botón «Cancelar travesura actual»')
    check(k >= 1, 'botón: prank-cancel enviado')
    run_and(lambda: av.end('cancelada', 'arrastre del avatar'), 'arrastre del avatar', 'arrastre del avatar (aviso del host)')
    k = run_and(lambda: c.call('emotion.dnd', enabled=True), 'modo no molestar', 'activar no molestar')
    c.call('emotion.dnd', enabled=False)
    av.reject = True
    c.call('mischief.try', only='celebrar')
    h = until(lambda: (lambda x: x if x['result'] == 'rechazada' else None)(last(c)))
    check(h and c.call('mischief.state')['current'] is None, 'rechazo del cerebro de vida → «rechazada», sin quedar pendiente', h=h)
    av.reject = False

    # simulador y ajustes
    sim = c.call('mischief.simulate', state='todos', hours=4, assume_all=True)
    check(len(sim['results']) == 9 and sim['simulated'], 'simulador aislado por IPC: nueve estados')
    check(av.count('life-suggest') == sum(1 for x in av.cmds if x.get('cmd') == 'life-suggest'), 'el simulador no envía nada al avatar')
    c.call('mischief.set', config={'frequency': 70, 'behaviors': {'empujar_ventana': True}})

    # pérdida de conexión con una travesura en curso
    c.call('mischief.try', only='celebrar')
    av.close()
    h = until(lambda: (lambda x: x if x['result'] == 'error' else None)(last(c)))
    check(h and 'conexión' in h['detail'], 'pérdida de conexión → se detiene («error»)', h=h)
    check(c.call('mischief.state')['current'] is None, 'sin conexión no queda nada pendiente')
    r = c.call('mischief.try', only='celebrar')
    check(not r['decision']['chosen'], 'sin avatar no se plantea ninguna', reason=r['decision']['reason'])
    checks = c.call('conv.list')
    check(not (checks.get('convs') if isinstance(checks, dict) else checks), 'ninguna conversación ni llamada a la IA')

    # recuperación tras cierre brusco con una en curso
    av = FakeAvatar(); av.auto = False
    until(lambda: c.call('mischief.state')['avatar']['connected'], 8)
    c.call('mischief.try', only='celebrar')
    check(c.call('mischief.state')['current'] is not None, 'en curso antes del cierre brusco')
    core.send_signal(signal.SIGKILL); core.wait()
    core, c = start()
    st = c.call('mischief.state')
    check(st['current'] is None and st['recovered'] and st['history'][0]['result'] == 'interrumpida', 'tras cierre brusco: no se reanuda y queda anotada', rec=st['recovered'])
    g = c.call('mischief.get')
    check(g['config']['frequency'] == 70 and g['config']['behaviors']['empujar_ventana'], 'ajustes conservados tras reiniciar')
    # cierre ordenado con una en curso: se cancela en el avatar
    av.plan = None
    c.call('mischief.try', only='celebrar')
    k0 = av.count('prank-cancel')
    core.send_signal(signal.SIGTERM); core.wait(10)
    check(av.count('prank-cancel') > k0, 'cierre ordenado: el avatar recibe prank-cancel')
    core, c = start()
    check(c.call('mischief.state')['history'][0]['result'] == 'interrumpida', 'cierre ordenado: anotada como interrumpida')
    g = c.call('mischief.reset')
    check(g['is_default'], 'restaurar valores predeterminados')

    # consumo en reposo con el bucle de travesuras activo
    pid = core.pid
    def cpu():
        f = open(f'/proc/{pid}/stat').read().split(')')[-1].split()
        return int(f[11]) + int(f[12])
    l0 = av.count('life')
    a, t0 = cpu(), time.time(); time.sleep(20); b = cpu()
    lifes = av.count('life') - l0
    pct = (b - a) / os.sysconf('SC_CLK_TCK') / (time.time() - t0) * 100
    rss = int(next(x for x in open(f'/proc/{pid}/status') if x.startswith('VmRSS')).split()[1]) / 1024
    check(pct < 1.0, 'CPU del núcleo en reposo < 1 % (20 s)', cpu=round(pct, 2), rss_mb=round(rss, 1))
    check(lifes <= 2, 'consulta al avatar solo al evaluar (cada 30 s) en reposo', life_cmds=lifes)
finally:
    try:
        core.terminate(); core.wait(10)
    except Exception:  # noqa: BLE001
        core.kill()
    av.close()

print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
