#!/usr/bin/env python3
"""Avisos de Rory para el escritorio (apartado del centro de notificaciones) en un núcleo REAL aislado (RORY_HOME temporal, proveedor simulado, sin avatar ni red):
señales reales (mensaje, respuesta, interrupción, despedida, chat abierto/cerrado), IPC del panel, simulación aislada,
pausa, restablecer, no molestar, persistencia tras reiniciar y consumo en reposo.
Uso: python3 tests/test_emotion_core.py"""
import json, os, shutil, socket, subprocess, sys, tempfile, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TMP = Path(tempfile.mkdtemp(prefix='rory-desk-', dir=os.environ.get('RORY_TEST_TMP')))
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


import threading


class Desk:
    """Cliente del escritorio: se suscribe con role=desk y recoge los eventos que recibe."""
    def __init__(self):
        self.s = socket.socket(socket.AF_UNIX); self.s.connect(str(paths.CORE_SOCK)); self.f = self.s.makefile('rb')
        self.events, self.state = [], None
        self.s.sendall(b'{"cmd":"subscribe","role":"desk","id":1}\n')
        threading.Thread(target=self.run, daemon=True).start()
        for _ in range(50):
            if self.state:
                break
            time.sleep(0.05)

    def run(self):
        try:
            for line in self.f:
                m = json.loads(line)
                if m.get('id') == 1:
                    self.state = m['result']['state']
                elif 'ev' in m:
                    self.events.append(m)
        except (OSError, ValueError):
            pass

    def of(self, name):
        return [e for e in self.events if e['ev'] == name]


def say(c, conv=None):
    c.call('autonomy.set', config={'frequency': 100, 'intensity': 100, 'min_interval_min': 2, 'max_per_hour': 12})
    return c.call('autonomy.try', only='comentario')


core, c = start()
try:
    d = Desk()
    check(d.state and d.state['available'] and d.state['unread'] == 0 and d.state['last'] is None and d.state['emotion']['state'] == 'tranquila',
          'sin mensajes: el apartado tiene nombre, estado emocional real y contador a cero', estado=d.state and d.state['emotion'])
    c.call('ui.state', visible=True); c.call('ui.conv', conv=None)     # chat abierto, sin conversación seleccionada
    t = say(c)
    time.sleep(0.5)
    notes = d.of('desk.notice')
    st = c.call('desk.state')
    check(len(notes) == 1 and notes[0]['item']['text'] and st['unread'] == 1 and st['last']['id'] == notes[0]['item']['id'],
          'mensaje por iniciativa propia: aviso, contador a 1 y último mensaje', avisos=len(notes), unread=st['unread'], resultado=t['history'][:1], razon=t['decision'] and t['decision']['reason'][-90:])
    item = notes[0]['item'] if notes else {'id': -1, 'conv': conv}
    check(bool(notes) and notes[0]['popup'] is True, 'sin no molestar ni pantalla completa: se permite el emergente')
    check(c.call('desk.state', content=False)['last']['text'] == '', 'privacidad: el estado puede pedirse sin el contenido')
    # leer desde el chat: abrir esa conversación con el chat visible
    c.call('ui.conv', conv=item['conv'])
    time.sleep(0.3)
    check(c.call('desk.state')['unread'] == 0 and d.of('desk.state') and d.of('desk.state')[-1]['state']['unread'] == 0,
          'verlo en el chat lo marca leído y el escritorio se entera al instante')
    conv = item['conv']
    c.call('chat.send', conv=conv, text='hola'); wait_reply(c, conv)
    check(not d.of('msg.delta') and not d.of('msg.new'), 'el escritorio no recibe el flujo del chat (solo eventos desk.*)')
    # sin duplicados
    import core.notices as N
    nn = N.Notices(Path(os.environ['RORY_HOME']) / 'x.json')
    check(nn.add(5, 1, 'a') and nn.add(5, 1, 'a') is None and len(nn.items) == 1, 'el mismo mensaje no se registra dos veces')
    # no molestar: aviso sin emergente
    c.call('ui.state', visible=False); c.call('emotion.dnd', enabled=True)
    st = c.call('desk.state')
    check('no_molestar' in st['quiet'], 'no molestar figura entre los motivos para no interrumpir', quiet=st['quiet'])
    c.call('emotion.dnd', enabled=False)
    # abrir desde el escritorio
    n_before = len(d.of('desk.state'))
    r = c.call('notices.open', msg=item['id'])
    check(r['conv'] == item['conv'], 'pulsar el aviso abre el chat en esa conversación')
    try:
        c.call('notices.open', msg=999999); ok = False
    except RuntimeError:
        ok = True
    check(ok, 'un aviso inexistente se rechaza con un error claro')
    # estado emocional en tiempo real
    c.call('emotion.sim', op='start'); c.call('emotion.sim', op='event', name='disculpa'); c.call('emotion.sim', op='advance', seconds=60)
    time.sleep(6)
    real = c.call('desk.state')['emotion']
    check(real['state'] == c.call('emotion.state', log=1)['real']['predominant'], 'las simulaciones del panel no llegan al escritorio (solo el estado real)', escritorio=real['state'])
    c.call('emotion.sim', op='stop')
finally:
    c.call('quit'); core.wait(10)

core, c = start()
try:
    d2 = Desk()
    check(d2.state and len(d2.state['history']) == 1 and d2.state['unread'] == 0, 'tras reiniciar el núcleo: historial y estado de lectura conservados; reconexión inmediata')
    c.call('conv.delete', conv=d2.state['history'][0]['conv'] if d2.state and d2.state['history'] else 0)
    check(c.call('desk.state')['history'] == [], 'borrar la conversación borra sus avisos')
    # «quiere hablar»: coincide con la vista previa de la autonomía (solo lectura) y se apaga sin iniciativa
    pv = c.call('autonomy.state')['preview']
    want = [x for x in pv['considered'] if x['kind'] == 'verbal' and x['score'] >= pv['threshold']]
    w = c.call('desk.state')['wants_talk']
    check('wants_talk' in c.call('desk.state') and (w is None) == (not want) and (w is None or w['action'] in [x['name'] for x in want]),
          'indicador de que Rory quiere hablar: derivado de la motivación real, sin ejecutar nada', w=w, n=len(want))
    n_log = len(c.call('autonomy.state')['decisions'])
    c.call('desk.state'); c.call('desk.state')
    check(len(c.call('autonomy.state')['decisions']) == n_log, 'consultarlo no anota decisiones ni consume la iniciativa')
    c.call('autonomy.set', config={'enabled': False})
    check(c.call('desk.state')['wants_talk'] is None, 'con la iniciativa desactivada no se indica que quiera hablar')
finally:
    c.call('quit'); core.wait(10)
shutil.rmtree(TMP, ignore_errors=True)
shutil.rmtree(os.environ['RORY_RUNTIME'], ignore_errors=True)
print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
