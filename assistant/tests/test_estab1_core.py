#!/usr/bin/env python3
"""Bloque de estabilización 1 (auditoría integral de Codex), lado del núcleo. Núcleo REAL aislado (RORY_HOME temporal,
proveedor simulado, sin red) frente a un avatar FALSO por socket que anota cada orden. La Rory del usuario no se toca.
  T1 · dos solicitudes simultáneas → una sola travesura; identificador de ejecución en orden, cancelación y evento final;
       confirmaciones tardías de ejecuciones anteriores ignoradas; host sin identificador → no se ejecuta.
  T2 · desconexión durante una travesura y reinicio del núcleo → al reconectar se cancela lo que siguiera vivo en el
       avatar y el núcleo queda coherente.
  W2 · reglas «Solo esta ventana» antiguas (con título) migradas sin ampliar permisos; el permiso individual viaja como
       identidad de instancia al avatar, nunca como título.
  W1 · la política de permisos vigente se envía al avatar (versión) y revocar durante el empuje lo cancela.
  E1 · memoria emocional y estado de travesuras malformados: el núcleo arranca, guarda una copia del defectuoso y
       conserva los recuerdos válidos.
Uso: python3 tests/test_estab1_core.py"""
import json, math, os, socket, subprocess, sys, tempfile, threading, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TMP = Path(tempfile.mkdtemp(prefix='rory-e1-', dir=os.environ.get('RORY_TEST_TMP')))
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
    """Avatar falso con el contrato nuevo: devuelve el identificador de ejecución (`run`) y lo informa en `life`."""
    def __init__(self):
        self.cmds, self.conns, self.plan, self.run = [], [], None, None
        self.life_delay, self.legacy = 0.0, False
        self.started = []                        # travesuras que el «avatar» llegó a INICIAR (aunque luego se cancelen)
        self.barrier, self.held = 0, []          # barrera: retiene N lecturas `life` y las responde en una sola escritura
        self.windows = {'open': [], 'peek': [], 'sit': [], 'push': [{'class': 'kitty', 'title': 'notas'}], 'moved': [], 'hyprland': True}
        self.srv = socket.socket(socket.AF_UNIX)
        self.srv.bind(str(AVSOCK)); self.srv.listen(8)
        threading.Thread(target=self._accept, daemon=True).start()

    def _accept(self):
        while True:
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
        try:
            for line in s.makefile('rb'):
                req = json.loads(line)
                threading.Thread(target=self._answer, args=(s, req), daemon=True).start()   # como el host: no bloquea
        except (OSError, ValueError):
            pass

    def _answer(self, s, req):
        cmd = req.get('cmd')
        self.cmds.append(req)
        res, ok, err = {}, True, ''
        if self.legacy and cmd in ('hello', 'windows-policy', 'windows-allow', 'windows-revoke'):
            ok, err = False, f'orden desconocida: {cmd}'        # como el host anterior al bloque 1
        elif cmd == 'subscribe':
            res = {'visible': True}
        elif cmd == 'life':
            time.sleep(self.life_delay)
            extra = {} if self.legacy else {'prankRun': self.run}
            res = {'available': True, 'running': True, 'visible': True, 'posture': 'stand', 'support': {'kind': 'floor'},
                   'grabbed': False, 'plan': self.plan, 'brain': {'engaged': False},
                   'settings': {'enabled': True, 'allow_walk': True, 'allow_cursor_play': True, 'allow_perch': True,
                                'allow_halberd': True, 'allow_move_windows': False},
                   'clips': ['idle', 'mischief', 'laugh', 'hop_joy', 'walk'], 'windows': self.windows,
                   'pointer': {'on': False}, **extra}
        elif cmd == 'life-suggest':
            self.plan = req['names'][0]
            self.run = req.get('run')
            res = {'plan': self.plan} if self.legacy else {'plan': self.plan, 'run': self.run}
            if req.get('prank'):
                self.started.append(self.plan)
        elif cmd == 'prank-cancel':
            hit = self.plan and (not req.get('run') or req.get('run') == self.run)
            res = {'cancelled': bool(hit)}
            if hit:
                self.plan = self.run = None
        elif cmd in ('windows-policy', 'windows-allow', 'windows-revoke'):
            res = {'ok': True}
        elif cmd == 'hello':
            res = {'proto': 2, 'caps': ['prank-run', 'windows-policy', 'windows-grant']}
        msg = {'id': req.get('id'), 'ok': ok, 'result': res} if ok else {'id': req.get('id'), 'ok': False, 'error': err}
        if cmd == 'life' and self.barrier:
            self.held.append(msg)
            if len(self.held) < self.barrier:
                return
            data, self.held, self.barrier = b''.join((json.dumps(x) + '\n').encode() for x in self.held), [], 0
            try:
                s.sendall(data)
            except OSError:
                pass
            return
        try:
            s.sendall((json.dumps(msg) + '\n').encode())
        except OSError:
            pass

    def end(self, result='hecha', run=None):
        self.send({'event': 'prank', 'plan': self.plan or 'prank_celebrate', 'run': run if run is not None else self.run,
                   'result': result, 'reason': '', 'posture': 'stand', 'outcome': None})
        self.plan = self.run = None

    def drop(self):
        """Corta las conexiones (como un avatar que se cuelga un momento); el plan sigue vivo en el «avatar»."""
        for s in list(self.conns):
            try:
                s.shutdown(socket.SHUT_RDWR); s.close()
            except OSError:
                pass
        self.conns.clear()

    def count(self, cmd, **match):
        return sum(1 for c in self.cmds if c.get('cmd') == cmd and all(c.get(k) == v for k, v in match.items()))

    def last(self, cmd):
        return next((c for c in reversed(self.cmds) if c.get('cmd') == cmd), None)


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
    for _ in range(60):
        try:
            c = C()
            break
        except OSError:
            if p.poll() is not None:
                return p, None
            time.sleep(0.1)
    else:
        return p, None
    for _ in range(60):
        if c.call('mischief.state')['avatar']['connected']:
            break
        time.sleep(0.2)
    return p, c


def stop(p):
    p.terminate()
    try:
        p.wait(10)
    except subprocess.TimeoutExpired:
        p.kill()


def until(fn, secs=8):
    t = time.time()
    while time.time() - t < secs:
        v = fn()
        if v:
            return v
        time.sleep(0.1)
    return None


def safe(title, fn):
    try:
        fn()
    except Exception as e:  # noqa: BLE001
        check(False, f'{title}: excepción {type(e).__name__}: {e}')


# reglas antiguas en disco ANTES de arrancar (migración W2)
paths.CONFIG.mkdir(parents=True, exist_ok=True)
(paths.CONFIG / 'travesuras.json').write_text(json.dumps({'schema': 'rory-mischief/1', 'config': {
    'push_allow': [{'app': 'demo', 'title': 'Nota'}, {'app': 'kitty', 'title': ''}, {'app': 'vacia', 'title': ''}]}}))
av = FakeAvatar()
core, c = start()
try:
    def w2_migration():
        cfg = c.call('mischief.get')['config']
        check(cfg['push_allow'] == [{'app': 'kitty'}, {'app': 'vacia'}],
              'W2: migración: los permisos de aplicación se conservan; los individuales antiguos (con título) no autorizan nada',
              push_allow=cfg['push_allow'])
        check(cfg.get('push_allow_pending') == [{'app': 'demo', 'title': 'Nota'}], 'W2: las reglas individuales antiguas quedan para volver a confirmar',
              pending=cfg.get('push_allow_pending'))
        try:
            c.call('mischief.set', config={'push_allow': [{'app': 'demo', 'title': 'Copia'}]})
            ok = False
        except RuntimeError:
            ok = True
        check(ok, 'W2: un permiso con título ya no se acepta como regla persistente')
    safe('W2 migración', w2_migration)

    def w2_instance():
        n0 = av.count('windows-allow')
        r = c.call('mischief.allow_window', window='180000fa')
        check(av.count('windows-allow') == n0 + 1 and av.last('windows-allow').get('stable') == '180000fa',
              'W2: «Solo esta ventana» envía la identidad de la instancia (stableId), no el título', r=r)
        c.call('mischief.revoke_window', window='180000fa')
        check(av.last('windows-revoke') and av.last('windows-revoke').get('stable') == '180000fa', 'W2: revocar el permiso individual')
    safe('W2 instancia', w2_instance)

    def w1_policy():
        pol = av.last('windows-policy')
        check(pol and pol.get('apps') == ['kitty', 'vacia'] and isinstance(pol.get('ver'), int), 'W1: la política vigente se envía al avatar al conectar', pol=pol)
        v0 = pol and pol['ver']
        c.call('mischief.set', config={'push_allow': [{'app': 'kitty'}]})
        pol = av.last('windows-policy')
        check(pol and pol['apps'] == ['kitty'] and pol['ver'] > v0, 'W1: cada cambio de permisos o exclusiones envía una versión nueva', pol=pol)
    safe('W1 política', w1_policy)

    def w1_revoke():
        c.call('mischief.set', config={'behaviors': {'empujar_ventana': True}, 'intensity': 70, 'push_allow': [{'app': 'kitty'}]})
        r = c.call('mischief.try', only='empujar_ventana', mood='juguetona')
        check(r['decision']['chosen'] == 'empujar_ventana', 'empujar autorizado: elegido', reason=r['decision']['reason'])
        run = av.last('life-suggest').get('run')
        c.call('mischief.set', config={'push_allow': []})
        st = c.call('mischief.state')
        h = st['history'][0] if st['history'] else {}
        check(st['current'] is None and h.get('result') == 'cancelada' and 'permiso' in (h.get('detail') or ''),
              'W1: revocar el permiso durante el empuje cancela la ejecución', h=h)
        check(av.plan is None and av.last('prank-cancel') and av.last('prank-cancel').get('run') == run,
              'W1: el avatar recibe la cancelación de ESA ejecución', cancel=av.last('prank-cancel'))
        c.call('mischief.set', config={'behaviors': {'empujar_ventana': False}, 'intensity': 50})
    safe('W1 revocar', w1_revoke)

    # ── T1 ──
    def t1_race():
        av.barrier = 3                               # como la barrera de Codex: las tres esperan la lectura del avatar
        n0 = av.count('life-suggest')
        res = []

        def go():
            cc = C()
            res.append(cc.call('mischief.try', only='celebrar'))
        ts = [threading.Thread(target=go) for _ in range(3)]
        for t in ts:
            t.start()
        for t in ts:
            t.join(20)
        av.barrier, av.held = 0, []
        chosen = [r['decision']['chosen'] for r in res if r.get('decision')]
        check(av.count('life-suggest') - n0 == 1 and chosen.count('celebrar') == 1,
              'T1: tres solicitudes simultáneas → una sola travesura', suggests=av.count('life-suggest') - n0, chosen=chosen)
        if av.plan:
            av.end()
        until(lambda: c.call('mischief.state')['current'] is None, 5)
    safe('T1 carrera', t1_race)

    def t1_run():
        c.call('mischief.try', only='celebrar')
        run1 = av.last('life-suggest').get('run')
        check(bool(run1) and isinstance(run1, str), 'T1: la orden lleva un identificador de ejecución', run=run1)
        c.call('mischief.cancel')
        ok = until(lambda: (av.last('prank-cancel') or {}).get('run') == run1, 3)
        check(ok, 'T1: la cancelación lleva el mismo identificador', last=av.last('prank-cancel'))
        time.sleep(0.3)
        c.call('mischief.try', only='celebrar')
        run2 = av.last('life-suggest').get('run')
        av.send({'event': 'prank', 'plan': 'prank_celebrate', 'run': run1 or 'viejo', 'result': 'hecha', 'posture': 'stand'})
        time.sleep(0.5)
        st = c.call('mischief.state')
        check(st['current'] is not None and run2 != run1, 'T1: una confirmación tardía de la ejecución anterior no termina la nueva',
              current=st['current'], hist=st['history'][:1])
        av.send({'event': 'prank', 'plan': 'prank_celebrate', 'result': 'hecha', 'posture': 'stand'})     # sin identificador
        time.sleep(0.4)
        check(c.call('mischief.state')['current'] is not None, 'T1: un evento sin identificador no termina nada')
        av.end('hecha')
        h = until(lambda: (lambda st: st['history'][0] if st['current'] is None else None)(c.call('mischief.state')), 5)
        check(h and h['result'] == 'hecha', 'T1: el evento con su identificador sí la termina', h=h)
    safe('T1 identificador', t1_run)

    def t1_legacy():
        av.legacy = True
        time.sleep(0.2)
        r = c.call('mischief.try', only='celebrar')
        st = c.call('mischief.state')
        h = st['history'][0] if st['history'] else {}
        check(st['current'] is None and h.get('result') == 'rechazada' and av.plan is None,
              'T1: un avatar que no confirma el identificador no ejecuta la travesura', h=h)
        av.legacy = False
    safe('T1 sin identificador', t1_legacy)

    # ── T2 ──
    def t2_drop():
        time.sleep(0.3)
        c.call('mischief.try', only='celebrar')
        run = av.last('life-suggest').get('run')
        k0 = av.count('prank-cancel')
        av.drop()
        until(lambda: not c.call('mischief.state')['avatar']['connected'], 6)
        ok = until(lambda: c.call('mischief.state')['avatar']['connected'], 12)
        until(lambda: av.plan is None, 4)
        st = c.call('mischief.state')
        check(ok and av.plan is None and av.count('prank-cancel') > k0, 'T2: al reconectar se cancela en el avatar la ejecución huérfana',
              plan=av.plan, cancels=av.count('prank-cancel') - k0)
        check(st['current'] is None and st['history'][0]['result'] in ('error', 'interrumpida'), 'T2: el núcleo queda sin travesura en curso', h=st['history'][0])
    safe('T2 desconexión', t2_drop)

    def t2_restart():
        global core, c
        time.sleep(0.3)
        c.call('mischief.try', only='celebrar')
        stop(core)                                    # el núcleo se cierra; el avatar sigue con su plan
        av.plan, av.run = 'prank_celebrate', av.run or 'r-anterior'
        k0 = av.count('prank-cancel')
        core, c = start()
        until(lambda: av.plan is None, 6)
        check(av.plan is None and av.count('prank-cancel') > k0, 'T2: al arrancar el núcleo, la travesura que siguiera en el avatar se cancela')
    safe('T2 reinicio', t2_restart)

    # ── Bloque 1.1 · T1: compatibilidad entre versiones ──
    def reconnect(legacy):
        av.legacy = legacy
        av.drop()
        until(lambda: not c.call('mischief.state')['avatar']['connected'], 6)
        ok = until(lambda: c.call('mischief.state')['avatar']['connected'], 12)
        time.sleep(0.5)
        return ok

    def t11_legacy():
        if av.plan:
            av.end()
        until(lambda: c.call('mischief.state')['current'] is None, 5)
        reconnect(True)                               # el avatar del usuario sigue siendo el antiguo
        s0, n0 = len(av.started), av.count('life-suggest', prank=True)
        r = c.call('mischief.try', only='celebrar')
        time.sleep(0.6)
        check(len(av.started) == s0 and av.count('life-suggest', prank=True) == n0 and av.plan is None,
              '1.1 T1: con un avatar antiguo la travesura NUNCA comienza (no se envía life-suggest)',
              started=av.started[s0:], decision=r.get('decision', {}).get('reason'))
        check(not r['decision']['chosen'] and 'versión' in (r['decision']['reason'] or ''),
              '1.1 T1: el motivo lo explica (avatar de una versión anterior)', reason=r['decision']['reason'])
        w = c.call('mischief.windows')
        check(isinstance(w.get('windows'), dict) and c.call('mischief.state')['avatar']['connected'],
              '1.1 T1: lo que no depende del contrato nuevo sigue disponible (lectura de ventanas, conexión)', w=list(w))
        reconnect(False)                              # se actualiza el avatar: capacidades renegociadas
        r = c.call('mischief.try', only='celebrar')
        check(r['decision']['chosen'] == 'celebrar' and len(av.started) == s0 + 1,
              '1.1 T1: con el avatar nuevo se renegocia y vuelve a funcionar', reason=r['decision']['reason'])
        av.end()
        until(lambda: c.call('mischief.state')['current'] is None, 5)
        reconnect(True)                               # reconexión rápida a uno antiguo: lo negociado antes no vale
        s1 = len(av.started)
        c.call('mischief.try', only='celebrar')
        time.sleep(0.6)
        check(len(av.started) == s1, '1.1 T1: al desconectar se invalidan las capacidades (no se reutilizan con otro avatar)',
              started=av.started[s1:])
        reconnect(False)
    safe('1.1 T1 compatibilidad', t11_legacy)

    def t11_policy_session():
        pol = av.last('windows-policy') or {}
        check(isinstance(pol.get('sess'), str) and len(pol['sess']) >= 8 and isinstance(pol.get('ver'), int),
              '1.1 W1/W2: la política lleva la sesión de control del núcleo y su versión', pol=pol)
        s0 = pol.get('sess')
        global core, c
        stop(core)
        core, c = start()
        until(lambda: (av.last('windows-policy') or {}).get('sess') not in (None, s0), 8)
        check((av.last('windows-policy') or {}).get('sess') not in (None, s0), '1.1: otro proceso del núcleo = otra sesión de control')
    safe('1.1 W1/W2 sesión', t11_policy_session)
finally:
    stop(core)

# ── E1 · memoria emocional malformada ─────────────────────────────────────
from core import emomemory  # noqa: E402

D = TMP / 'e1'
D.mkdir()
NOW = time.time() - 3600                              # recuerdo reciente: el olvido normal no lo borra
good = {'id': 1, 't': NOW, 'last': NOW, 'kind': 'juego', 'label': 'Jugó con ella', 'valence': 1, 'intensity': 0.2, 'count': 2}
cases = {
    'raiz-lista': [],
    'familiaridad-texto': {'schema': emomemory.SCHEMA, 'items': [good], 'familiarity': 'x'},
    'nan': {'schema': emomemory.SCHEMA, 'items': [good], 'familiarity': float('nan'), 'bias': float('inf')},
    'recuerdos-malos': {'schema': emomemory.SCHEMA, 'items': [good, dict(good, id=2, count=0), dict(good, id=3, intensity='alta'),
                                                               dict(good, id=4, valence=7), dict(good, id=5, t=float('nan')), 'x', None],
                        'familiarity': 40},
    'items-objeto': {'schema': emomemory.SCHEMA, 'items': {'a': 1}, 'contact_days': 'tres'},
    'truncado': '{"schema": "rory-emotional-memory/1", "items": [',
}
for name, data in cases.items():
    f = D / f'{name}.json'
    f.write_text(data if isinstance(data, str) else json.dumps(data))
    try:
        mem = emomemory.EmotionalMemory(f, {})
        st = mem.snapshot()                                   # el panel y el ciclo emocional deben poder leerla
        mem.context_line(); mem.target_bias()
        mem.prune()
        bad = list(D.glob(f'{name}.json.defectuoso*'))
        finite = all(math.isfinite(x) for x in (mem.familiarity, mem.bias)) and 0 <= mem.familiarity <= 100
        ok = finite and bool(bad) and all(it['count'] >= 1 for it in mem.items)
        if name == 'recuerdos-malos':
            ok = ok and [it['id'] for it in mem.items] == [1] and mem.familiarity == 40
        check(ok, f'E1: «{name}» → arranca, copia del defectuoso, recuerdos válidos conservados', items=len(mem.items), copia=len(bad),
              fam=mem.familiarity)
    except Exception as e:  # noqa: BLE001
        check(False, f'E1: «{name}» → excepción {type(e).__name__}: {e}')

(paths.STATE).mkdir(parents=True, exist_ok=True)
(paths.STATE / 'memoria-emocional.json').write_text('[]')
(paths.STATE / 'travesuras.json').write_text(json.dumps({'last_done': [], 'log': [[1]], 'history': 'x', 'current': 'celebrar'}))
core, c = start()
try:
    ok = c is not None and c.call('mischief.state') is not None and c.call('emotion.state') is not None if c else False
except Exception:  # noqa: BLE001
    ok = False
check(ok, 'E1: el núcleo arranca con memoria emocional y estado de travesuras malformados')
check(bool(list(paths.STATE.glob('memoria-emocional.json.defectuoso*'))), 'E1: la copia del estado defectuoso queda para diagnóstico')
stop(core)

print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
raise SystemExit(1 if fails else 0)
