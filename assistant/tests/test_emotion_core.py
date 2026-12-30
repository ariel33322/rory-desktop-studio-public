#!/usr/bin/env python3
"""Sistema emocional dentro de un núcleo REAL aislado (RORY_HOME temporal, proveedor simulado, sin avatar ni red):
señales reales (mensaje, respuesta, interrupción, despedida, chat abierto/cerrado), IPC del panel, simulación aislada,
pausa, restablecer, no molestar, persistencia tras reiniciar y consumo en reposo.
Uso: python3 tests/test_emotion_core.py"""
import json, os, shutil, socket, subprocess, sys, tempfile, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TMP = Path(tempfile.mkdtemp(prefix='rory-emo-', dir=os.environ.get('RORY_TEST_TMP')))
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


core, c = start()
try:
    st = c.call('emotion.state')['real']
    check(st['predominant'] == 'tranquila' and not st['paused'], 'núcleo nuevo: tranquila, sistema en marcha')
    c.call('ui.state', visible=True)
    r = c.call('chat.send', text='Hola Rory')
    wait_reply(c, r['conv'])
    st = c.call('emotion.state')['real']
    ev = names(st)
    check({'chat_abierto', 'inicio_conversacion', 'mensaje', 'respuesta_enviada'} <= set(ev) and all(e['source'] == 'real' for e in st['log']),
          'señales reales: chat abierto, inicio, mensaje y respuesta', eventos=ev[:6])
    check(st['phase'] == 'esperando', 'tras responder con el chat abierto, Rory espera respuesta', fase=st['phase'])
    r2 = c.call('chat.send', conv=r['conv'], text='[[lento]] [[larga]] respuesta que voy a cortar')
    time.sleep(0.6)
    c.call('chat.stop', conv=r['conv'])
    time.sleep(0.8)
    check('interrumpida' in names(c.call('emotion.state')['real']), 'detener una respuesta = conversación interrumpida')
    wait_reply(c, r['conv'])
    r3 = c.call('chat.send', conv=r['conv'], text='Adiós Rory, hasta luego')
    wait_reply(c, r['conv'])
    st = c.call('emotion.state')['real']
    check('despedida' in names(st), '«Adiós» → despedida (por la etiqueta o la heurística de comportamiento)')
    c.call('ui.state', visible=False)
    st = c.call('emotion.state')['real']
    check(names(st)[0] == 'chat_cerrado' and st['phase'] != 'esperando', 'cerrar el chat termina la espera (no es rechazo)', fase=st['phase'])
    c.call('chat.typing')
    c.call('chat.typing')
    check(names(c.call('emotion.state')['real']).count('escribiendo') == 1, 'escribir cuenta una vez por minuto como mucho')

    # simulación aislada
    real = c.call('emotion.state')['real']
    s = c.call('emotion.sim', op='start')['sim']
    check(s['simulated'] and s['values'] == real['values'], 'la simulación arranca como copia del estado real')
    for _ in range(4):
        c.call('emotion.sim', op='event', name='interrumpida')
    s = c.call('emotion.sim', op='advance', seconds=8 * 3600)['sim']
    real2 = c.call('emotion.state')['real']
    n_int = lambda st: sum(1 for e in st['log'] if e['name'] == 'interrumpida')
    check(not any(e['source'] == 'simulado' for e in real2['log']) and n_int(real2) == n_int(real)
          and real2['values']['frustracion'] <= real['values']['frustracion'] + 0.5, 'lo simulado no contamina el estado real ni su registro',
          frustracion=(real['values']['frustracion'], real2['values']['frustracion']))
    check(any(e['source'] == 'simulado' and e['name'] == 'interrumpida' for e in s['log']) and s['phase'] == 'descanso', '8 h simuladas al instante (reloj simulado)', fase=s['phase'])
    try:
        c.call('emotion.sim', op='event', name='inactividad')
        check(False, 'solo se simulan acontecimientos de la lista')
    except RuntimeError:
        check(True, 'solo se simulan acontecimientos de la lista')
    c.call('emotion.sim', op='stop')
    check('sim' not in c.call('emotion.state'), 'terminar la simulación la descarta')

    # pausa, no molestar, restablecer
    c.call('emotion.pause', paused=True)
    v0 = c.call('emotion.state')['real']['values']
    c.call('chat.send', conv=r['conv'], text='otra vez')
    wait_reply(c, r['conv'])
    st = c.call('emotion.state')['real']
    check(st['paused'] and st['values'] == v0 and st['log'][0].get('paused'), 'en pausa: se anota pero no cambia nada')
    c.call('emotion.pause', paused=False)
    c.call('emotion.dnd', enabled=True)
    check(c.call('emotion.state')['real']['phase'] == 'no_molestar', 'no molestar se activa desde el panel')
    c.call('emotion.reset')
    st = c.call('emotion.state')['real']
    check(st['values'] == st['baseline'] and st['flags']['dnd'], 'restablecer vuelve al equilibrio (y respeta no molestar)')

    # consumo en reposo
    t = lambda: sum(int(x) for x in open(f'/proc/{core.pid}/stat').read().split()[13:15])
    a = t(); time.sleep(20); b = t()
    cpu = (b - a) / os.sysconf('SC_CLK_TCK') / 20 * 100
    check(cpu < 1.0, 'núcleo en reposo con el sistema emocional: < 1 % de CPU', cpu_pct=round(cpu, 3))
finally:
    c.call('quit')
    core.wait(10)

f = paths.STATE / 'emocion.json'
check(f.is_file() and json.loads(f.read_text())['flags']['dnd'], 'al cerrar, el estado se guarda (emocion.json)')
core, c = start()
try:
    st = c.call('emotion.state')['real']
    check(st['flags']['dnd'] and any(e['name'] == 'reset' for e in st['log']), 'tras reiniciar el núcleo conserva no molestar y el registro')
finally:
    c.call('quit')
    core.wait(10)
shutil.rmtree(TMP, ignore_errors=True)
shutil.rmtree(os.environ['RORY_RUNTIME'], ignore_errors=True)
print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
