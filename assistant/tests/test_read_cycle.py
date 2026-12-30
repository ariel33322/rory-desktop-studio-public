#!/usr/bin/env python3
"""Ciclo de lectura de los avisos de Rory, de extremo a extremo en la sesión Wayland real:
núcleo REAL aislado (RORY_HOME temporal, proveedor simulado), ventana de chat REAL y escritorio REAL
(banco tests/rory-assistant-harness.qml de ~/rory-hyprland en una instancia de Quickshell propia).
Los avisos los genera la iniciativa propia de verdad. Uso: python3 tests/test_read_cycle.py"""
import json, os, shutil, socket, subprocess, sys, tempfile, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DESK = Path(os.environ.get('RORY_DESKTOP', Path.home() / 'rory-hyprland'))
if not (DESK / 'tests/rory-assistant-harness.qml').exists():
    print('omitida: no está Rory Desktop Studio'); sys.exit(0)
TMP = Path(tempfile.mkdtemp(prefix='rory-read-', dir=os.environ.get('RORY_TEST_TMP')))
os.environ['RORY_HOME'] = str(TMP / 'home')
os.environ['RORY_AVATAR_SOCK'] = str(TMP / 'sin-avatar.sock')
os.environ['RORY_RUNTIME'] = tempfile.mkdtemp(prefix='rt-', dir=os.environ.get('XDG_RUNTIME_DIR'))
os.environ['RORY_SECRETS_BACKEND'] = 'file'
sys.path.insert(0, str(ROOT))
(TMP / 'home/config').mkdir(parents=True)
(TMP / 'home/config/settings.json').write_text(json.dumps({'ai': {'simulate': True}, 'chat': {'shortcut': '', 'close_after_s': 0}, 'notify': {'volume': 0.0}}))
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
        self.s = socket.socket(socket.AF_UNIX); self.s.connect(str(paths.CORE_SOCK)); self.f = self.s.makefile('rb'); self.i = 0

    def call(self, cmd, **kw):
        self.i += 1
        self.s.sendall((json.dumps({'cmd': cmd, 'id': self.i, **kw}) + '\n').encode())
        while True:
            m = json.loads(self.f.readline())
            if m.get('id') == self.i:
                if not m.get('ok'):
                    raise RuntimeError(m.get('error'))
                return m['result']


def seed_presence():
    """Contacto real hace 10 min: «hay alguien», pero sin conversación activa (la iniciativa puede hablar)."""
    p = paths.STATE / 'emocion.json'
    if p.exists():
        d = json.loads(p.read_text())
        d['last_interaction'] = time.time() - 600
        p.write_text(json.dumps(d))


core = None


def start():
    global core
    seed_presence()
    core = subprocess.Popen([sys.executable, '-m', 'core.service'], cwd=ROOT, stdout=open(TMP / 'core.out', 'a'), stderr=subprocess.STDOUT)
    for _ in range(80):
        try:
            c = C(); break
        except OSError:
            time.sleep(0.1)
    c.call('autonomy.set', config={'frequency': 100, 'intensity': 100, 'min_interval_min': 0, 'max_per_hour': 12, 'verbal_per_day': 50})
    return c


def stop(c):
    try:
        c.call('quit')
    except Exception:  # noqa: BLE001
        pass
    core.wait(15)
    for k in subprocess.run(['pgrep', '-f', str(ROOT / 'chat' / 'rory_chat.py')], capture_output=True, text=True).stdout.split():
        env = Path(f'/proc/{k}/environ').read_bytes() if Path(f'/proc/{k}/environ').exists() else b''
        if os.environ['RORY_HOME'].encode() in env:
            os.kill(int(k), 15)              # solo la ventana de chat de ESTA prueba


TD = Path(tempfile.mkdtemp(prefix='desk-', dir=TMP))
for f in ['RoryAssistantLink.qml', 'RoryAssistantEmblem.qml', 'RoryAssistantSection.qml', 'RoryAssistantNotifier.qml', 'RoryAssistantLook.js',
          'RoryTheme.js', 'RoryButton.qml', 'RoryGlyph.qml', 'RoryAssistantBarIcon.qml', 'RoryAssistantCenter.qml']:
    shutil.copy(DESK / f, TD / f)
shutil.copy(DESK / 'tests/rory-assistant-harness.qml', TD / 'shell.qml')
ENV = {**os.environ, 'RORY_ASSISTANT_SOCK': str(paths.CORE_SOCK), 'RORY_TEST_SETTINGS': str(TD / 'a.ini'),
       'RORY_TEST_SOUND': '/dev/null'}


def qs(*a):
    return subprocess.run(['qs', '-p', str(TD / 'shell.qml'), *a], capture_output=True, text=True, env=ENV)


def desk():
    try:
        return json.loads(qs('ipc', 'call', 'rorytest', 'dump').stdout)
    except ValueError:
        return None


def wait(fn, s=8):
    end = time.time() + s
    while time.time() < end:
        r = fn()
        if r:
            return r
        time.sleep(0.15)
    return None


def notice(c, acts=('comentario', 'pregunta_curiosa', 'bromear', 'buscar_atencion', 'iniciar_conversacion')):
    for a in acts:
        r = c.call('autonomy.try', only=a)
        if r['decision']['chosen'] == a:
            h = c.call('desk.state', content=False)['history']
            return h[0]
    return None


def synced(mid, read):
    """núcleo, centro, icono y emergente coinciden en el estado del aviso `mid`."""
    st = c.call('desk.state', content=False); d = desk()
    core_ok = any(h['id'] == mid and h['read'] == read for h in st['history'])
    desk_ok = d and [mid, read] in d['history'] and d['unread'] == st['unread'] and d['iconUnread'] == st['unread'] \
        and d['centerPending'] == st['unread']
    return core_ok and desk_ok and (d if not read or not d['popupOpen'] else None)


proc = subprocess.Popen(['qs', '-n', '-p', str(TD / 'shell.qml')], env=ENV, stdout=open(TD / 'qs.log', 'w'), stderr=subprocess.STDOUT)
c = None
try:
    def restart():
        global c
        stop(c); c = start()
        wait(lambda: (desk() or {}).get('available'), 15)
    def state():
        return c.call('desk.state', content=False)
    # 1) aviso con el chat cerrado → emergente → pulsarla
    c = start(); c.call('chat.typing'); restart()                          # deja guardado un contacto de hace 10 min
    it = notice(c)
    check(bool(it) and not it['read'], 'llega un aviso real por iniciativa (chat cerrado): pendiente', aviso=it and it['id'])
    d = wait(lambda: (lambda x: x if x and x['popupOpen'] else None)(desk()), 6)
    harp = str(ROOT / 'assets/sounds/rory-aviso-arpa.wav')
    played = wait(lambda: subprocess.run(['pgrep', '-f', f'pw-play --volume 0.00 {harp}'], capture_output=True).returncode == 0, 3)
    check(bool(played) and (desk() or {}).get('sounds') == 1, 'aviso real: suena una vez el tono del arpa con el volumen de Rory (0 en la prueba)')
    check(bool(d) and d['iconUnread'] == 1 and d['centerPending'] == 1, 'emergente visible, contador del icono y pendiente en el centro',
          d=d and {k: d[k] for k in ('iconUnread', 'centerPending', 'popupOpen')})
    time.sleep(2)
    check(state()['unread'] == 1, 'mirar el centro de Rory (abierto todo el rato en el banco) no marca nada como leído')
    qs('ipc', 'call', 'rorytest', 'open', str(it['id']))                    # lo mismo que pulsar la emergente o su fila
    d = wait(lambda: synced(it['id'], True), 4)
    check(bool(d), 'pulsar el aviso: leído en el núcleo, fuera de pendientes, contador a 0, emergente retirada, sigue en el historial',
          d=d and {k: d[k] for k in ('unread', 'iconUnread', 'centerPending', 'popupOpen', 'history')})
    st = wait(lambda: (lambda x: x if x['chat_visible'] and x['chat_conv'] == it['conv'] else None)(state()), 10)
    check(bool(st), 'y el chat real se abre en esa conversación', chat=st and st['chat_conv'])
    # 2) chat en «Nueva conversación» y oculto: un aviso nuevo → el chat se coloca en su conversación → abrir con el atajo
    restart()
    check(bool(wait(lambda: synced(it['id'], True), 6)), 'tras reiniciar el núcleo los leídos siguen leídos (no reaparecen)')
    c.call('ui.toggle'); time.sleep(3)                                       # chat real abierto (en la conversación del aviso)
    c.call('conv.delete', conv=it['conv'])        # el chat real pasa solo a «Nueva conversación» (y lo comunica)
    check(bool(wait(lambda: (lambda x: x if x['chat_conv'] is None and x['chat_visible'] else None)(state()), 4)),
          'el chat informa al núcleo de que ya no muestra ninguna conversación')
    c.call('ui.close'); time.sleep(1)                                        # oculto, con el proceso vivo
    it2 = notice(c)
    check(bool(it2) and not it2['read'], 'chat oculto en otra vista: el aviso queda pendiente', aviso=it2 and it2['id'])
    st = wait(lambda: (lambda x: x if x['chat_conv'] == it2['conv'] else None)(state()), 6)
    check(bool(st) and not st['chat_visible'] and state()['unread'] == 1, 'el chat oculto se coloca en la conversación del aviso, sin abrirse ni marcarlo')
    c.call('ui.toggle')                                                      # atajo de teclado
    check(bool(wait(lambda: synced(it2['id'], True), 5)), 'abrir el chat (atajo) muestra el mensaje y lo marca leído en núcleo, centro e icono')
    # 3) chat visible en «Nueva conversación»: un aviso de otra conversación queda pendiente hasta que se muestra
    restart()
    c.call('ui.toggle'); time.sleep(3)
    c.call('conv.delete', conv=it2['conv']); time.sleep(1)                   # chat visible en «Nueva conversación»
    it3 = notice(c)
    check(bool(it3) and not it3['read'], 'chat visible sin esa conversación en pantalla: el aviso no se da por leído', aviso=it3 and it3['id'])
    c.call('ui.conv', conv=it3['conv'])                                      # el usuario abre esa conversación en el chat
    check(bool(wait(lambda: synced(it3['id'], True), 4)), 'al mostrar esa conversación, su aviso pasa a leído en el centro y el icono')
    c.call('ui.close'); time.sleep(0.5)
    restart()
    st = state()
    check(st['unread'] == 0 and len(st['history']) == 1 and st['history'][0]['id'] == it3['id'] and st['history'][0]['read'],
          'tras otro reinicio: historial conservado y ninguno reaparece como pendiente', historial=[(h['id'], h['read']) for h in st['history']])
finally:
    subprocess.run(['qs', 'kill', '-p', str(TD / 'shell.qml')], capture_output=True)
    if c:
        stop(c)
    log = (TD / 'qs.log').read_text()
    errs = [l for l in log.splitlines() if any(k in l for k in ('TypeError', 'ReferenceError', 'Binding loop'))]
    check(not errs, 'sin errores de QML', errores=errs[:3])
    shutil.rmtree(TMP, ignore_errors=True); shutil.rmtree(os.environ['RORY_RUNTIME'], ignore_errors=True)
print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
