#!/usr/bin/env python3
"""Tono de los avisos de Rory en un núcleo REAL aislado (RORY_HOME temporal, proveedor simulado):
predeterminado, volumen, activar/desactivar, importar WAV/MP3/OGG (validados por contenido), restaurar,
persistencia, prueba sin solapes, tono por emoción preparado y que un cambio de ánimo no produce ningún aviso."""
import base64, json, os, shutil, socket, subprocess, sys, tempfile, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TMP = Path(tempfile.mkdtemp(prefix='rory-tono-', dir=os.environ.get('RORY_TEST_TMP')))
os.environ['RORY_HOME'] = str(TMP / 'home')
os.environ['RORY_AVATAR_SOCK'] = str(TMP / 'sin-avatar.sock')
os.environ['RORY_RUNTIME'] = tempfile.mkdtemp(prefix='rt-', dir=os.environ.get('XDG_RUNTIME_DIR'))
os.environ['RORY_SECRETS_BACKEND'] = 'file'
sys.path.insert(0, str(ROOT))
(TMP / 'home/config').mkdir(parents=True)
(TMP / 'home/config/settings.json').write_text(json.dumps({'ai': {'simulate': True}, 'chat': {'shortcut': ''}}))
from core import paths, tones  # noqa: E402

fails, n = [], 0


def check(c, msg, **d):
    global n
    n += 1
    print(('ok   ' if c else 'FAIL ') + msg + (f'  {d}' if d else ''), flush=True)
    if not c:
        fails.append(msg)


class C:
    def __init__(self, role=None):
        self.s = socket.socket(socket.AF_UNIX); self.s.connect(str(paths.CORE_SOCK)); self.f = self.s.makefile('rb'); self.i = 0; self.ev = []
        if role:
            self.call('subscribe', role=role)

    def call(self, cmd, **kw):
        self.i += 1
        self.s.sendall((json.dumps({'cmd': cmd, 'id': self.i, **kw}) + '\n').encode())
        while True:
            m = json.loads(self.f.readline())
            if m.get('id') == self.i:
                if not m.get('ok'):
                    raise RuntimeError(m.get('error'))
                return m['result']
            if 'ev' in m:
                self.ev.append(m)


def start():
    p = subprocess.Popen([sys.executable, '-m', 'core.service'], cwd=ROOT, stdout=open(TMP / 'core.out', 'a'), stderr=subprocess.STDOUT)
    for _ in range(80):
        try:
            return p, C()
        except OSError:
            time.sleep(0.1)
    raise RuntimeError('el núcleo no arrancó')


def media(kind):
    out = TMP / f'tono.{kind}'
    subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'anullsrc=r=22050:cl=mono', '-t', '0.3', str(out)], check=True)
    return out


check(tones.default().is_file() and tones.DEFAULT.read_bytes()[:4] == b'RIFF', 'el tono predeterminado se sintetiza en los datos de Rory', ruta=str(tones.DEFAULT))
core, c = start()
try:
    st = c.call('desk.state', content=False)
    check(st['sound'] and st['sound']['file'] == str(tones.DEFAULT) and st['sound']['volume'] == 0.7, 'activado por defecto con el tono del arpa y volumen 70 %', sonido=st['sound'])
    # importar
    ok = []
    for kind in ('wav', 'mp3', 'ogg'):
        r = c.call('notify.import', name=f'Mi tono {kind}.{kind}', data=base64.b64encode(media(kind).read_bytes()).decode())
        ok.append(r['id'].endswith('.' + kind) and (paths.DATA / 'tonos' / r['id']).is_file())
    check(all(ok), 'importa tonos WAV, MP3 y OGG a los datos privados (y deja seleccionado el último)', ids=[t['id'] for t in c.call('notify.tones')['tones']])
    bad = []
    for name, data in (('falso.mp3', b'esto no es audio' * 10), ('x.flac', media('wav').read_bytes()), ('grande.wav', b'RIFF0000WAVE' + b'0' * 2_600_000)):
        try:
            c.call('notify.import', name=name, data=base64.b64encode(data).decode()); bad.append(False)
        except RuntimeError:
            bad.append(True)
    check(all(bad), 'rechaza contenido falso, formatos no admitidos y archivos de más de 2,5 MB')
    sel = c.call('settings.get')['settings']['notify']['tone']
    check(c.call('desk.state', content=False)['sound']['file'].endswith(sel), 'el escritorio recibe la ruta del tono elegido')
    # volumen, desactivar, restaurar
    c.call('settings.set', changes={'notify': {'volume': 0.35}})
    check(c.call('desk.state', content=False)['sound']['volume'] == 0.35, 'control de volumen independiente')
    c.call('settings.set', changes={'notify': {'sound': False}})
    check(c.call('desk.state', content=False)['sound'] is None, 'desactivar el sonido: el escritorio no reproduce nada')
    c.call('settings.set', changes={'notify': {'sound': True}})
    # prueba (a volumen 0, sin ruido) y sin solapes
    c.call('notify.test', volume=0); p1 = c.call('notify.test', volume=0)
    time.sleep(0.3)
    plays = subprocess.run(['pgrep', '-f', 'pw-play --volume 0.00 '], capture_output=True, text=True).stdout.split()
    check(p1['file'].endswith(sel) and len(plays) <= 1, 'reproducción de prueba sin solapes (la anterior se corta)', procesos=len(plays))
    # tono por emoción (estructura preparada)
    c.call('settings.set', changes={'notify': {'by_emotion': {'alegre': 'default'}}})
    core_tone = c.call('settings.get')['settings']['notify']
    check(set(core_tone['by_emotion']) == set(tones.EMOTIONS), 'estructura preparada: un tono por cada una de las 9 emociones', claves=sorted(core_tone['by_emotion']))
    try:
        c.call('settings.set', changes={'notify': {'by_emotion': {'feliz': 'x'}}}); okk = False
    except RuntimeError:
        okk = True
    check(okk, 'emociones desconocidas rechazadas')
    # un cambio de ánimo no genera avisos (ni sonido)
    d = C('desk')
    c.call('emotion.sim', op='start'); c.call('emotion.sim', op='event', name='disculpa'); c.call('emotion.sim', op='stop')
    c.call('emotion.event', name='interaccion') if False else None
    time.sleep(6); d.call('desk.state', content=False)
    check(not [e for e in d.ev if e['ev'] == 'desk.notice'], 'los cambios de estado emocional no producen avisos ni sonido')
    c.call('settings.set', changes={'notify': {'tone': 'default', 'volume': 0.7}})
finally:
    c.call('quit'); core.wait(10)
core, c = start()
try:
    nn = c.call('settings.get')['settings']['notify']
    check(nn['tone'] == 'default' and nn['volume'] == 0.7 and nn['sound'] and nn['by_emotion']['alegre'] == 'default', 'los ajustes persisten tras reiniciar (y restaurar deja el predeterminado)', notify=nn)
    os.remove(paths.DATA / 'tonos' / [t for t in c.call('notify.tones')['tones'] if t['id'] != 'default'][0]['id'])
    c.call('settings.set', changes={'notify': {'tone': 'no-existe.wav'}})
    check(c.call('desk.state', content=False)['sound']['file'] == str(tones.DEFAULT), 'un tono que falta vuelve al predeterminado')
finally:
    c.call('quit'); core.wait(10)
shutil.rmtree(TMP, ignore_errors=True); shutil.rmtree(os.environ['RORY_RUNTIME'], ignore_errors=True)
print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
