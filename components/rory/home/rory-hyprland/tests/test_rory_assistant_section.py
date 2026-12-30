#!/usr/bin/env python3
"""Apartado de Rory Assistant en una sesión Wayland REAL, con un núcleo FALSO controlado por la prueba.

Lanza una instancia propia de Quickshell (tests/rory-assistant-harness.qml + los componentes RoryAssistant*), sin tocar
la shell en uso, y comprueba: sin asistente, conexión y reconexión, estado emocional, contador, emergente sin foco,
duplicados, No molestar de la barra, aviso marcado por el asistente como silencioso, pantalla completa, duración,
sonido opcional, persistencia de ajustes, pulsar un aviso y CPU en reposo.
Uso: python3 tests/test_rory_assistant_section.py [capturas_dir]"""
import json, os, shutil, socket, subprocess, sys, tempfile, threading, time, wave
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RUN = Path(os.environ['XDG_RUNTIME_DIR'])
TD = Path(tempfile.mkdtemp(prefix='rory-sec-', dir=os.environ.get('TMPDIR')))
SHOTS = Path(sys.argv[1]) if len(sys.argv) > 1 else None
SOCK = RUN / f'rory-sec-{os.getpid()}.sock'
for f in ['RoryAssistantLink.qml', 'RoryAssistantEmblem.qml', 'RoryAssistantSection.qml', 'RoryAssistantNotifier.qml',
          'RoryAssistantLook.js', 'RoryTheme.js', 'RoryButton.qml', 'RoryGlyph.qml', 'RoryAssistantBarIcon.qml', 'RoryAssistantCenter.qml']:
    shutil.copy(ROOT / f, TD / f)
shutil.copy(ROOT / 'tests/rory-assistant-harness.qml', TD / 'shell.qml')
SOUND = TD / 'silencio.wav'
with wave.open(str(SOUND), 'wb') as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000); w.writeframes(b'\0\0' * 8000 * 2)
ENV = {**os.environ, 'RORY_ASSISTANT_SOCK': str(SOCK), 'RORY_TEST_SETTINGS': str(TD / 'ajustes.ini'), 'RORY_TEST_SOUND': str(SOUND)}
res, fails = [], []


def check(cond, msg, **d):
    print(('ok   ' if cond else 'FAIL ') + msg + (f'  {d}' if d else ''), flush=True)
    res.append(msg)
    if not cond:
        fails.append(msg)


def wait(fn, secs=10, step=0.2):
    end = time.time() + secs
    while time.time() < end:
        try:
            v = fn()
            if v:
                return v
        except Exception:  # noqa: BLE001
            pass
        time.sleep(step)
    return None


class FakeCore:
    """Habla el protocolo del escritorio de Rory Assistant (subscribe role=desk, desk.state, desk.notice…)."""
    def __init__(self):
        self.clients, self.calls = [], []
        self.state = {'available': True, 'name': 'Rory', 'quiet': [], 'chat_visible': False, 'unread': 0, 'last': None, 'history': [], 'now': time.time(),
                      'emotion': {'state': 'tranquila', 'label': 'Tranquila', 'intensity': 60, 'trend': 'estable', 'cause': 'recuperación natural',
                                  'since_s': None, 'paused': False, 'secondary': []}}
        if SOCK.exists():
            SOCK.unlink()
        self.srv = socket.socket(socket.AF_UNIX); self.srv.bind(str(SOCK)); self.srv.listen(4)
        threading.Thread(target=self.accept, daemon=True).start()

    def accept(self):
        while True:
            try:
                c, _ = self.srv.accept()
            except OSError:
                return
            threading.Thread(target=self.serve, args=(c,), daemon=True).start()

    def serve(self, c):
        self.clients.append(c)
        try:
            for line in c.makefile('rb'):
                m = json.loads(line)
                self.calls.append(m)
                if m.get('cmd') == 'subscribe':
                    self.send(c, {'ok': True, 'id': m['id'], 'result': {'subscribed': True, 'state': self.state}})
                else:
                    self.send(c, {'ok': True, 'id': m.get('id'), 'result': {}})
        except (OSError, ValueError):
            pass
        if c in self.clients:
            self.clients.remove(c)

    def send(self, c, obj):
        try:
            c.sendall((json.dumps(obj, ensure_ascii=False) + '\n').encode())
        except OSError:
            pass

    def emit(self, obj):
        for c in list(self.clients):
            self.send(c, obj)

    def push(self, **kw):
        self.state = {**self.state, **kw, 'now': time.time()}
        self.emit({'ev': 'desk.state', 'state': self.state})

    def notice(self, mid, text, popup=True, **extra):
        item = {'id': mid, 'conv': 1, 'text': text, 'kind': 'comentario', 'label': 'Comentario espontáneo', 't': time.time(), 'read': False, **extra}
        hist = [item] + [h for h in self.state['history'] if h['id'] != mid]
        self.state = {**self.state, 'history': hist, 'last': item, 'unread': sum(1 for h in hist if not h['read'])}
        self.emit({'ev': 'desk.notice', 'item': item, 'popup': popup})
        self.push()

    def close(self):
        for c in list(self.clients):
            try:
                c.shutdown(socket.SHUT_RDWR); c.close()
            except OSError:
                pass
        self.srv.close()
        if SOCK.exists():
            SOCK.unlink()


def qs(*args):
    return subprocess.run(['qs', '-p', str(TD / 'shell.qml'), *args], capture_output=True, text=True, timeout=10)


def dump():
    r = qs('ipc', 'call', 'rorytest', 'dump')
    return json.loads(r.stdout.strip()) if r.returncode == 0 and r.stdout.strip().startswith('{') else None


def ipc(fn, *a):
    return qs('ipc', 'call', 'rorytest', fn, *[str(x) for x in a])


def layer(ns):
    d = json.loads(subprocess.run(['hyprctl', 'layers', '-j'], capture_output=True, text=True).stdout)
    return [l for mon in d.values() for lv in mon['levels'].values() for l in lv if l['namespace'] == ns]


def shot(name, geom=None):
    if SHOTS:
        SHOTS.mkdir(parents=True, exist_ok=True)
        subprocess.run(['grim'] + (['-g', geom] if geom else []) + [str(SHOTS / f'{name}.png')])


def qs_pid():
    for p in Path('/proc').iterdir():
        if p.name.isdigit():
            try:
                cmd = (p / 'cmdline').read_bytes().split(b'\0')
                if cmd and cmd[0].endswith(b'qs') and str(TD / 'shell.qml').encode() in cmd:
                    return int(p.name)
            except OSError:
                pass
    return None


def cpu(pid):
    return sum(int(x) for x in open(f'/proc/{pid}/stat').read().split()[13:15])


proc = subprocess.Popen(['qs', '-n', '-p', str(TD / 'shell.qml')], env=ENV, stdout=open(TD / 'qs.log', 'w'), stderr=subprocess.STDOUT)
core = None
try:
    d = wait(dump, 20)
    check(bool(d) and not d['available'] and d['unread'] == 0, 'sin Rory Assistant: el apartado carga, muestra solo la cabecera y no falla', d=d)
    shot('1-sin-asistente', '30,50 440x120')
    core = FakeCore()
    d = wait(lambda: (lambda x: x if x and x['available'] else None)(dump()), 12)
    check(bool(d) and d['emotion'] == 'tranquila' and d['unread'] == 0, 'con el asistente: conecta solo (reintentos) y muestra el estado emocional real recibido', d=d)
    shot('2-sin-mensajes', '30,50 440x200')
    core.push(emotion={**core.state['emotion'], 'state': 'alegre', 'label': 'Alegre', 'intensity': 78, 'trend': 'aumentando'})
    check(bool(wait(lambda: dump()['emotion'] == 'alegre', 5)), 'actualización emocional en tiempo real (evento desk.state)')
    d = dump()
    check(d['iconTint'].lower() == '#d9ad55' and not d['iconBadge'] and d['iconAnimate'], 'icono de la barra: color de la emoción, sin contador sin mensajes', d=d)
    core.push(wants_talk={'action': 'comentario', 'label': 'Comentario espontáneo', 'blocked': True})
    check(bool(wait(lambda: dump()['iconWants'], 4)), 'icono de la barra: punto cuando Rory quiere hablar')
    # emergente
    core.notice(101, 'Estaba pensando en lo de Oaxaca: cinco días se te van a quedar cortos.')
    lay = wait(lambda: layer('rory-assistant-notice'), 5)
    d = dump()
    check(bool(lay) and d['popups'] == 1 and d['unread'] == 1 and d['last'] == 101, 'mensaje por iniciativa: emergente, contador a 1 y último mensaje', d=d)
    check(d['iconBadge'] and d['iconUnread'] == 1 and not d['iconWants'], 'icono de la barra: contador de sin leer (sustituye al punto)', d=d)
    shot('2b-icono-y-centro', '470,50 440x330')
    check(bool(lay) and lay[0].get('keyboardInteractivity', 0) in (0, None) if lay else False, 'la emergente no toma el foco del teclado', capa=lay and {k: lay[0].get(k) for k in ('namespace', 'keyboardInteractivity')})
    shot('3-emergente-y-apartado')
    core.notice(101, 'Estaba pensando en lo de Oaxaca: cinco días se te van a quedar cortos.')
    time.sleep(1)
    check(dump()['popups'] == 1, 'el mismo aviso repetido no vuelve a mostrarse (sin duplicados)')
    ipc('opt', 'popupSeconds', 2)
    core.notice(102, 'Otro comentario.')
    t0 = time.time()
    wait(lambda: dump()['popups'] == 2, 5)
    gone = wait(lambda: not layer('rory-assistant-notice'), 8)
    check(bool(gone) and time.time() - t0 < 5.5, 'duración configurable de la emergente (2 s)', s=round(time.time() - t0, 1))
    ipc('quiet', 'true')
    check(not dump()['iconAnimate'], 'No molestar de la barra: el icono deja de animarse')
    core.notice(103, 'Con no molestar.')
    time.sleep(1.5)
    check(dump()['popups'] == 2 and dump()['unread'] == 3, 'No molestar de la barra: sin emergente, pero el aviso queda registrado')
    ipc('quiet', 'false')
    core.notice(104, 'El asistente dice que no interrumpa.', popup=False)
    time.sleep(1.5)
    check(dump()['popups'] == 2, 'aviso silencioso del asistente (no molestar de Rory, pantalla completa o chat visible): sin emergente')
    core.push(quiet=['pantalla_completa'])
    core.notice(105, 'Con quiet en el estado.')
    time.sleep(1.5)
    check(dump()['popups'] == 2, 'motivos de silencio publicados por el asistente: sin emergente')
    core.push(quiet=[])
    # pantalla completa real en Hyprland (ventana de prueba propia)
    title = 'rory-prueba-pantalla-completa'
    win = subprocess.Popen([sys.executable, '-c', f"import gi; gi.require_version('Gtk','3.0'); from gi.repository import Gtk\nw=Gtk.Window(title='{title}'); w.add(Gtk.Label(label='prueba')); w.connect('destroy',Gtk.main_quit); w.show_all(); Gtk.main()"])
    addr = wait(lambda: next((c['address'] for c in json.loads(subprocess.run(['hyprctl', 'clients', '-j'], capture_output=True, text=True).stdout) if c['title'] == title), None), 10)
    if addr:
        subprocess.run(['hyprctl', 'dispatch', f'hl.dsp.focus({{window="address:{addr}"}})'], capture_output=True)
        subprocess.run(['hyprctl', 'dispatch', f'hl.dsp.window.fullscreen({{window="address:{addr}"}})'], capture_output=True)
        full = wait(lambda: json.loads(subprocess.run(['hyprctl', 'activewindow', '-j'], capture_output=True, text=True).stdout).get('fullscreen', 0) > 0, 5)
        core.notice(106, 'Con una ventana a pantalla completa.')
        time.sleep(1.5)
        check(bool(full) and dump()['popups'] == 2, 'ventana a pantalla completa en Hyprland: sin emergente', full=full)
    else:
        check(False, 'ventana a pantalla completa en Hyprland: sin emergente', motivo='no apareció la ventana de prueba')
    win.terminate()
    time.sleep(1)
    # sonido opcional (archivo de silencio: no suena nada en los altavoces)
    ipc('opt', 'sound', 'true')
    core.notice(107, 'Con sonido.')
    played = wait(lambda: subprocess.run(['pgrep', '-f', f'pw-play --volume 0.55 {SOUND}'], capture_output=True).returncode == 0, 3, 0.05)
    check(bool(played), 'sonido opcional con pw-play (independiente de la voz del asistente)')
    ipc('opt', 'sound', 'false')
    # tono indicado por Rory Assistant en cada aviso (ruta y volumen propios; manda sobre el ajuste de Studio)
    time.sleep(2.5); s0 = dump()['sounds']           # el silencio anterior (2 s) ya terminó: nunca se solapan
    core.notice(108, 'Con el tono de Rory.', sound={'file': str(SOUND), 'volume': 0.3})
    played = wait(lambda: subprocess.run(['pgrep', '-f', f'pw-play --volume 0.30 {SOUND}'], capture_output=True).returncode == 0, 3, 0.05)
    check(bool(played) and dump()['sounds'] == s0 + 1, 'reproduce el tono y el volumen que indica Rory (aunque el sonido de respaldo de Studio esté apagado)')
    time.sleep(1.2)
    core.notice(108, 'Repetido.', sound={'file': str(SOUND), 'volume': 0.3}); time.sleep(1.2)
    check(dump()['sounds'] == s0 + 1, 'el mismo aviso repetido no vuelve a sonar')
    core.notice(109, 'Sonido desactivado en Rory.', sound=None); time.sleep(1.5)
    check(dump()['sounds'] == s0 + 1, 'sonido desactivado en Rory: no suena')
    ipc('quiet', 'true'); core.notice(110, 'No molestar.', sound={'file': str(SOUND), 'volume': 0.3}); time.sleep(1.5); ipc('quiet', 'false')
    check(dump()['sounds'] == s0 + 1, 'No molestar: no suena')
    # pulsar un aviso: pide al asistente abrir esa conversación
    ipc('open', 101)
    check(bool(wait(lambda: any(c.get('cmd') == 'notices.open' and c.get('msg') == 101 for c in core.calls), 3)), 'pulsar un aviso pide abrir su conversación (notices.open)')
    core.state['history'] = [dict(h, read=True) for h in core.state['history']]
    core.push(unread=0, last=dict(core.state['last'], read=True))
    check(bool(wait(lambda: dump()['unread'] == 0, 3)), 'leído en el chat: el contador se sincroniza al instante')
    shot('4-leidos', '30,50 440x260')
    # reconexión
    core.close(); time.sleep(1)
    check(bool(wait(lambda: not dump()['available'], 5)), 'si el núcleo se cierra, el apartado lo indica sin errores')
    core = FakeCore()
    check(bool(wait(lambda: dump()['available'], 12)), 'al reiniciar el núcleo, vuelve a conectarse solo')
    # animaciones de los 9 estados y CPU
    ipc('full', 'true'); time.sleep(0.3)
    check(not dump()['iconAnimate'], 'pantalla completa: el icono deja de animarse')
    ipc('full', 'false')
    ipc('gallery', 'true'); time.sleep(1.2)
    shot('5-galeria-barra-a', '470,50 440x60'); time.sleep(0.4); shot('5-galeria-barra-b', '470,50 440x60')
    shot('5-galeria-a', '30,50 440x300'); time.sleep(0.35); shot('5-galeria-b', '30,50 440x300')
    NEUTRAL = {'glow': 0.28, 'dx': 0, 'dy': 0, 'tilt': 0, 'zoom': 1, 'dim': 1, 'sparkle': 0}
    def sweep(seconds=3.2):
        dev = {}
        end = time.time() + seconds
        while time.time() < end:
            r = qs('ipc', 'call', 'rorytest', 'probe')
            try:
                pr = json.loads(r.stdout)
            except ValueError:
                continue
            for st, v in pr.items():
                for k, n0 in NEUTRAL.items():
                    dev.setdefault(st, {}).setdefault(k, 0.0)
                    dev[st][k] = max(dev[st][k], abs(v[k] - n0))
            time.sleep(0.03)
        return dev
    hi = sweep()
    moved = {st: sorted(k for k, x in v.items() if x > 0.02) for st, v in hi.items()}
    check(len(hi) == 9 and all(moved.values()) and len({tuple(m) for m in moved.values()}) >= 6,
          'cada uno de los 9 estados tiene su propia animación (propiedades distintas)', movimiento=moved)
    ipc('intensity', 15)
    time.sleep(3)                       # las ráfagas ya iniciadas conservan la intensidad con la que empezaron
    lo = sweep()
    ratio = {st: round(sum(lo[st].values()) / max(1e-6, sum(hi[st].values())), 2) for st in hi}
    check(all(r < 0.85 for r in ratio.values()), 'la intensidad emocional modula la intensidad visual (15 frente a 80)', proporcion=ratio)
    ipc('gallery', 'false'); ipc('onlyIcon', 'true')
    pid = qs_pid()
    if pid:
        time.sleep(3)
        a = cpu(pid); time.sleep(20); b = cpu(pid)
        pct = (b - a) / os.sysconf('SC_CLK_TCK') / 20 * 100
        check(pct < 2.0, 'CPU en reposo con el icono permanente de la barra y animaciones activadas (ráfagas cada 45 s)', cpu=round(pct, 2))
    ipc('onlyIcon', 'false')
    # persistencia
    ipc('opt', 'collapsed', 'true'); ipc('opt', 'popupSeconds', 9)
    time.sleep(1)
finally:
    subprocess.run(['qs', 'kill', '-p', str(TD / 'shell.qml')], capture_output=True)
    try:
        proc.wait(5)
    except subprocess.TimeoutExpired:
        proc.kill()
proc = subprocess.Popen(['qs', '-n', '-p', str(TD / 'shell.qml')], env=ENV, stdout=open(TD / 'qs2.log', 'w'), stderr=subprocess.STDOUT)
try:
    d = wait(dump, 20)
    check(bool(d) and d['collapsed'] and d['popupSeconds'] == 9, 'los ajustes persisten entre reinicios', d=d)
    ipc('restore')
    time.sleep(0.5)
    d = dump()
    check(not d['collapsed'] and d['popupSeconds'] == 6 and not d['sound'], 'restaurar valores predeterminados')
finally:
    subprocess.run(['qs', 'kill', '-p', str(TD / 'shell.qml')], capture_output=True)
    try:
        proc.wait(5)
    except subprocess.TimeoutExpired:
        proc.kill()
    if core:
        core.close()
log = (TD / 'qs.log').read_text() + (TD / 'qs2.log').read_text()
errs = [l for l in log.splitlines() if any(k in l for k in ('TypeError', 'ReferenceError', 'Binding loop', 'Cannot assign', ' ERROR', 'WARN qml'))]
check(not errs, 'sin errores de QML en el registro', errores=errs[:5])
shutil.rmtree(TD, ignore_errors=True)
print(f'\n{len(res) - len(fails)}/{len(res)} comprobaciones correctas')
sys.exit(1 if fails else 0)
