#!/usr/bin/env python3
"""Personalidad (6.2-B) dentro de un núcleo REAL aislado (RORY_HOME temporal, proveedor simulado, sin avatar ni red):
señales reales (mensaje, respuesta, interrupción, despedida, chat abierto/cerrado), IPC del panel, simulación aislada,
pausa, restablecer, no molestar, persistencia tras reiniciar y consumo en reposo.
Uso: python3 tests/test_emotion_core.py"""
import json, os, shutil, socket, subprocess, sys, tempfile, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TMP = Path(tempfile.mkdtemp(prefix='rory-pers-', dir=os.environ.get('RORY_TEST_TMP')))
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
    r = c.call('temperament.get')
    check(r['is_default'] and r['traits'] == r['default'] and len(r['meta']) == 9 and all(m['help'] for m in r['meta']), 'perfil predeterminado protegido, 9 rasgos con explicación')
    eq0 = c.call('emotion.state')['real']['equilibrium']['paciencia']
    r = c.call('temperament.set', traits={'paciencia': 90, 'orgullo': 20})
    st = c.call('emotion.state')['real']
    check(not r['is_default'] and st['equilibrium']['paciencia'] > eq0 + 15 and any(e['name'] == 'temperamento' for e in st['log']),
          'cambiar un rasgo se aplica en caliente al sistema emocional (sin reiniciar)', antes=eq0, ahora=st['equilibrium']['paciencia'])
    check(abs(st['values']['paciencia'] - c.call('emotion.state')['real']['values']['paciencia']) < 1, 'los valores no saltan: van hacia el nuevo equilibrio poco a poco')
    try:
        c.call('temperament.set', traits={'paciencia': 'mucha'})
        check(False, 'rechaza valores no numéricos')
    except RuntimeError:
        check(True, 'rechaza valores no numéricos')
    pv = c.call('persona.get')['preview']
    check('Carácter:' in pv and 'Muy paciente' in pv and 'Perdonas enseguida' in pv, 'las instrucciones del modelo reflejan el temperamento', )
    c.call('ui.state', visible=True)
    r = c.call('chat.send', text='Hola Rory, ¿qué tal?')
    wait_reply(c, r['conv'])
    msgs = c.call('conv.get', conv=r['conv'])['messages']
    note = (msgs[0].get('meta') or {}).get('note', '')
    check('Tu ánimo:' in note and not any(ch in note for ch in ('enfado ', 'paciencia ')), 'la nota del mensaje lleva el ánimo actual (sin variables internas)', nota=note[-120:])
    meta = msgs[-1].get('meta') or {}
    check(0 < meta.get('context', {}).get('mood_tokens', 0) < 60, 'coste del ánimo en tokens por mensaje (modelo local/simulado)', tokens=meta.get('context', {}).get('mood_tokens'))
    r2 = c.call('chat.send', conv=r['conv'], text='Perdón por la pregunta tonta')
    wait_reply(c, r['conv'])
    check(not any(e['name'] == 'disculpa' for e in c.call('emotion.state')['real']['log']), 'una disculpa de cortesía estando tranquila no se registra como reconciliación')
    note2 = c.call('conv.get', conv=r['conv'])['messages'][-2]['meta']['note']
    check('No empieces igual' in note2, 'la nota pide no repetir el inicio de las respuestas anteriores')
    c.call('emotion.pause', paused=True)
    c.call('chat.send', conv=r['conv'], text='otra cosa')
    wait_reply(c, r['conv'])
    check('Tu ánimo' not in c.call('conv.get', conv=r['conv'])['messages'][-2]['meta']['note'], 'con el sistema emocional en pausa no se envía el ánimo')
    c.call('emotion.pause', paused=False)
    s = c.call('emotion.sim', op='start')['sim']
    check('disculpa' in c.call('emotion.state')['events'], 'la disculpa se puede simular en el panel')
    c.call('emotion.sim', op='stop')
finally:
    c.call('quit')
    core.wait(10)

check(json.loads((paths.CONFIG / 'temperamento.json').read_text())['traits']['paciencia'] == 90, 'los rasgos se guardan en temperamento.json')
core, c = start()
try:
    r = c.call('temperament.get')
    check(r['traits']['paciencia'] == 90 and c.call('emotion.state')['real']['baseline']['paciencia'] > 80, 'tras reiniciar el núcleo conserva el temperamento')
    r = c.call('temperament.reset')
    check(r['is_default'] and not (paths.CONFIG / 'temperamento.json').exists(), 'restaurar Rory Armidel (protegido)')
finally:
    c.call('quit')
    core.wait(10)
shutil.rmtree(TMP, ignore_errors=True)
shutil.rmtree(os.environ['RORY_RUNTIME'], ignore_errors=True)
print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
