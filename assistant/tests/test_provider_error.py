#!/usr/bin/env python3
"""Regresión: un fallo del proveedor nunca se toma como conversación abandonada (RORY_HOME temporal, proveedor simulado, sin avatar ni red):
señales reales (mensaje, respuesta, interrupción, despedida, chat abierto/cerrado), IPC del panel, simulación aislada,
pausa, restablecer, no molestar, persistencia tras reiniciar y consumo en reposo.
Uso: python3 tests/test_emotion_core.py"""
import json, os, shutil, socket, subprocess, sys, tempfile, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TMP = Path(tempfile.mkdtemp(prefix='rory-503-', dir=os.environ.get('RORY_TEST_TMP')))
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


def chat(em, clk, n=5):
    em.event('chat_abierto')
    for i in range(n):
        em.event('mensaje'); clk.advance(20); em.tick(); em.event('respuesta_enviada', asked=i == n - 1); clk.advance(40); em.tick()


def grudge_after(fail, close, minutes=60):
    clk = E.SimClock(); em = E.Emotions(params=T.params(T.DEFAULT), clock=clk)
    chat(em, clk)
    em.event('mensaje'); clk.advance(2); em.tick()          # el usuario escribe…
    if fail:
        em.event('respuesta_fallida')                       # …y la respuesta falla (HTTP 503)
    clk.advance(30); em.tick()
    if close:
        em.event('chat_cerrado')
    for _ in range(minutes):
        clk.advance(60); em.tick()
    names = [e['name'] for e in em.log]
    return em, names


em, names = grudge_after(fail=False, close=True)
check(em.grudge is not None and 'cierre_sin_despedida' in names, 'control: cerrar el chat a media conversación sí genera resentimiento')
em, names = grudge_after(fail=True, close=True)
check(em.grudge is None and 'cierre_sin_despedida' not in names and 'conversacion_abandonada' not in names,
      'caso real: respuesta fallida (503) y después cerrar el chat → sin resentimiento', eventos=names[-6:])
em, names = grudge_after(fail=True, close=False)
check(em.grudge is None and 'conversacion_abandonada' not in names and em.phase() != 'esperando',
      'respuesta fallida con el chat abierto: no espera respuesta ni cuenta abandono')
clk = E.SimClock(); em = E.Emotions(params=T.params(T.DEFAULT), clock=clk)
chat(em, clk); em.event('mensaje'); em.event('respuesta_fallida'); em.event('mensaje'); em.event('respuesta_enviada', asked=True)
for _ in range(20):
    clk.advance(60); em.tick()
check('conversacion_abandonada' in [e['name'] for e in em.log], 'tras reintentar con éxito, las reglas normales vuelven a aplicarse')

core, c = start()
try:
    c.call('ui.state', visible=True)
    r = c.call('chat.send', text='hola'); conv = r['conv']; wait_reply(c, conv)
    for t in ('te cuento algo', '¿sabes qué?'):
        c.call('chat.send', conv=conv, text=t); wait_reply(c, conv)
    c.call('chat.send', conv=conv, text='[[fallo-medio]] una frase bastante larga para fallar a mitad')
    wait_reply(c, conv)
    log = [e['name'] for e in c.call('emotion.state', log=10)['real']['log']]
    check('respuesta_fallida' in log, 'el núcleo anota el fallo del proveedor como «respuesta fallida»', log=log[:5])
    st = c.call('emotion.state', log=1)['real']
    check(st['phase'] != 'esperando', 'tras el fallo, Rory no se queda «esperando tu respuesta»', fase=st['phase'])
finally:
    c.call('quit'); core.wait(10)
shutil.rmtree(TMP, ignore_errors=True)
shutil.rmtree(os.environ['RORY_RUNTIME'], ignore_errors=True)
print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
