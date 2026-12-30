#!/usr/bin/env python3
"""Iniciativa propia (6.2-C) dentro de un núcleo REAL aislado (RORY_HOME temporal, proveedor simulado, sin avatar ni red):
señales reales (mensaje, respuesta, interrupción, despedida, chat abierto/cerrado), IPC del panel, simulación aislada,
pausa, restablecer, no molestar, persistencia tras reiniciar y consumo en reposo.
Uso: python3 tests/test_emotion_core.py"""
import json, os, shutil, socket, subprocess, sys, tempfile, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TMP = Path(tempfile.mkdtemp(prefix='rory-ini-', dir=os.environ.get('RORY_TEST_TMP')))
os.environ['RORY_HOME'] = str(TMP / 'home')
os.environ['RORY_AVATAR_SOCK'] = str(TMP / 'sin-avatar.sock')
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
            return p, C()
        except OSError:
            time.sleep(0.1)
    raise RuntimeError('el núcleo no arrancó')


def names(st, kind='event'):
    return [e['name'] for e in st['log'] if e['kind'] == kind]


def wait_reply(c, conv):
    for _ in range(100):
        g = c.call('conv.get', conv=conv)
        if g['messages'] and g['messages'][-1]['role'] == 'assistant' and g['messages'][-1].get('status', 'ok') != 'streaming' and not c.call('status').get('generating'):
            time.sleep(0.3)
            return
        time.sleep(0.1)


def msgs(conv):
    return c.call('conv.get', conv=conv)['messages']


core, c = start()
try:
    r = c.call('autonomy.get')
    check(r['is_default'] and len(r['meta']) == 12 and len(r['scenarios']) == 9, 'ajustes predeterminados, 12 opciones y 9 escenarios')
    st = c.call('autonomy.state')
    check(st['preview']['reason'] and st['preview']['considered'] and not st['history'], 'diagnóstico: qué consideraría ahora y por qué, sin haber actuado')
    c.call('autonomy.set', config={'frequency': 100, 'intensity': 100, 'min_interval_min': 2})
    check(c.call('autonomy.get')['config']['frequency'] == 100, 'los cambios se aplican sin reiniciar')
    c.call('ui.state', visible=True)
    time.sleep(0.5)
    t = c.call('autonomy.try', only='comentario')
    convs = c.call('conv.list')
    cl = convs['items'] if isinstance(convs, dict) else convs
    conv = cl[0]['id'] if cl else None
    m = msgs(conv) if conv else []
    check(t['history'] and t['history'][0]['result'] == 'hecho' and m and m[-1]['role'] == 'assistant' and m[-1]['meta'].get('initiative') == 'comentario',
          'conversación espontánea: Rory escribe primero y queda en el historial normal', resultado=t['history'][:1], mensajes=len(m))
    check(not any(x['role'] == 'user' for x in m), 'la instrucción interna no aparece como mensaje del usuario')
    t2 = c.call('autonomy.try', only='comentario')
    check(t2['decision']['chosen'] != 'comentario' and any('no insiste' in b or 'recuperación' in b for x in t2['decision']['considered'] for b in x['blocked']),
          'sin respuesta, no vuelve a escribir', razon=t2['decision']['reason'][-80:])
    r = c.call('chat.send', conv=conv, text='Hola Rory, ¿qué contabas?')
    wait_reply(c, conv)
    m = msgs(conv)
    check(m[-1]['role'] == 'assistant' and m[-1]['status'] == 'ok' and not c.call('autonomy.state')['unanswered'], 'el usuario responde con normalidad y Rory contesta')
    real_log = [e['name'] for e in c.call('emotion.state', log=60)['real']['log']]
    check('iniciativa' in real_log, 'la iniciativa queda anotada en el sistema emocional (sin contar como contacto del usuario)')
    n_before = len(msgs(conv))
    s = c.call('autonomy.simulate', scenario='abandono')
    s2 = c.call('autonomy.simulate', scenario='jornada')
    check(s['simulated'] and len(msgs(conv)) == n_before and [e['name'] for e in c.call('emotion.state', log=60)['real']['log']][:len(real_log)] == real_log[:len(real_log)],
          'las simulaciones no generan mensajes ni tocan el estado real')
    c.call('emotion.dnd', enabled=True)
    t3 = c.call('autonomy.try', only='bromear')
    check(t3['decision']['kind'] != 'verbal' and any('no molestar' in b for x in t3['decision']['considered'] for b in x['blocked']), 'no molestar bloquea las intervenciones')
    c.call('emotion.dnd', enabled=False)
    t4 = c.call('autonomy.try', only='pasear')
    check(t4['decision']['kind'] != 'move' and any('avatar' in b for x in t4['decision']['considered'] for b in x['blocked']), 'sin avatar no intenta moverlo')
    cpu = lambda: sum(int(x) for x in open(f'/proc/{core.pid}/stat').read().split()[13:15])
    a = cpu(); time.sleep(20); b = cpu()
    check((b - a) / os.sysconf('SC_CLK_TCK') / 20 * 100 < 1.0, 'núcleo en reposo con la iniciativa activa: < 1 % de CPU', cpu=round((b - a) / os.sysconf('SC_CLK_TCK') / 20 * 100, 3))
finally:
    c.call('quit')
    core.wait(10)

core, c = start()
try:
    check(c.call('autonomy.get')['config']['frequency'] == 100, 'la configuración persiste tras reiniciar el núcleo')
    # proveedor sin clave (sin red): una sola tentativa, sin burbuja de error y con pausa
    c.call('emotion.reset'); c.call('ui.state', visible=True)
    c.call('settings.set', changes={'ai': {'simulate': False, 'mode': 'cloud', 'cloud': {'provider': 'gemini', 'external_consent': 'gemini'}}})
    conv = c.call('conv.list')
    conv = (conv['items'] if isinstance(conv, dict) else conv)[0]['id']
    n0 = len(msgs(conv))
    t5 = c.call('autonomy.try', only='pregunta_curiosa')
    st = c.call('autonomy.state')
    check(t5['history'] and t5['history'][0]['result'] in ('error', 'omitido') and st['provider_backoff_s'] > 1000 and len(msgs(conv)) == n0,
          'proveedor no disponible: una tentativa, sin mensaje de error en el chat, y pausa', resultado=t5['history'][:1], pausa=st['provider_backoff_s'])
    t6 = c.call('autonomy.try', only='bromear')
    check(len(c.call('autonomy.state')['history']) == 1 and any('proveedor' in b for x in t6['decision']['considered'] for b in x['blocked']),
          'no reintenta en bucle: queda bloqueado por la pausa del proveedor')
    c.call('settings.set', changes={'ai': {'simulate': True, 'mode': 'auto'}})
    check(c.call('autonomy.reset')['is_default'], 'restaurar valores predeterminados')
finally:
    c.call('quit')
    core.wait(10)
shutil.rmtree(TMP, ignore_errors=True)
shutil.rmtree(os.environ['RORY_RUNTIME'], ignore_errors=True)
print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
