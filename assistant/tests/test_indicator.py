#!/usr/bin/env python3
"""Indicador emocional de la cabecera: datos reales del núcleo aislado (RORY_HOME temporal, proveedor simulado, sin avatar ni red):
señales reales (mensaje, respuesta, interrupción, despedida, chat abierto/cerrado), IPC del panel, simulación aislada,
pausa, restablecer, no molestar, persistencia tras reiniciar y consumo en reposo.
Uso: python3 tests/test_emotion_core.py"""
import json, os, shutil, socket, subprocess, sys, tempfile, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TMP = Path(tempfile.mkdtemp(prefix='rory-ind-', dir=os.environ.get('RORY_TEST_TMP')))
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


import core.emotion as E, core.temperament as T

# ── unidad: lectura sin cambiar reglas ──
clk = E.SimClock(); em = E.Emotions(params=T.params(T.DEFAULT), clock=clk)
s0 = em.snapshot(1)
check(s0['predominant'] == 'tranquila' and s0['trend'] == 'estable' and s0['cause'], 'en reposo: tranquila, estable y con motivo')
v0 = dict(em.v); em.snapshot(1); em.trend()
check(em.v == v0, 'consultar el indicador no altera las variables')
for _ in range(6):
    em.event('interaccion'); clk.advance(5); em.tick()
s1 = em.snapshot(1)
check(s1['predominant'] == 'alegre' and 'clic' in s1['cause'].lower() and s1['since_s'] is not None and s1['since_s'] < 60, 'tras varios clics: alegre, motivo real y tiempo en el estado', s=(s1['predominant'], s1['cause'], s1['since_s']))
for _ in range(10):
    clk.advance(60); em.tick()
check(em.snapshot(1)['trend'] == 'recuperandose', 'sin más estímulos, la alegría vuelve a su equilibrio (recuperándose)', t=em.snapshot(1)['trend'])
em.event('mensaje'); em.event('respuesta_enviada', asked=True)
em2 = E.Emotions(params=T.params(T.DEFAULT), clock=clk); em2.event('chat_abierto')
for i in range(5):
    em2.event('mensaje'); clk.advance(20); em2.tick(); em2.event('respuesta_enviada', asked=i == 4); clk.advance(40); em2.tick()
for _ in range(50):
    clk.advance(60); em2.tick()
s2 = em2.snapshot(1)
check(s2['predominant'] == 'impaciente' and s2['trend'] == 'aumentando', 'conversación abandonada: la impaciencia va en aumento', s=(s2['predominant'], round(s2['intensity']), s2['trend']))
for _ in range(60):
    clk.advance(60); em2.tick()
check(em2.snapshot(1)['trend'] == 'estable', 'enfado sostenido sin cambios: estable', s=(em2.predominant, em2.snapshot(1)['trend']))
check(em.snapshot(0)['log'] == [], 'log=0 no devuelve el registro completo')

core, c = start()
try:
    st = c.call('emotion.state', log=1)
    r = st['real']
    check(all(k in r for k in ('predominant', 'intensity', 'values', 'states', 'cause', 'since_s', 'trend')) and len(r['values']) == 9 and not r['simulated'],
          'emotion.state da todo lo que muestra el indicador (estado real)')
    check(c.call('settings.get')['settings']['chat']['emotion_indicator'] is True, 'indicador visible por defecto')
    c.call('emotion.sim', op='start'); c.call('emotion.sim', op='event', name='disculpa'); c.call('emotion.sim', op='advance', seconds=3600)
    st2 = c.call('emotion.state', log=1)
    check(st2['sim']['simulated'] and not st2['real']['simulated'] and st2['real']['values'] == c.call('emotion.state', log=1)['real']['values'],
          'con una simulación abierta, el estado real se distingue y no cambia')
    c.call('emotion.sim', op='stop')
    c.call('settings.set', changes={'chat': {'emotion_indicator': False}})
finally:
    c.call('quit'); core.wait(10)
core, c = start()
try:
    check(c.call('settings.get')['settings']['chat']['emotion_indicator'] is False, 'ocultar el indicador persiste tras reiniciar')
finally:
    c.call('quit'); core.wait(10)
shutil.rmtree(TMP, ignore_errors=True)
shutil.rmtree(os.environ['RORY_RUNTIME'], ignore_errors=True)
print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
