"""Lo que hay en la pantalla, solo mientras la persona lo permite desde el chat y solo para el modelo local.

- Se mira cuando el modelo lo pide, no en bucle: siempre es la pantalla de ese instante y en reposo no cuesta nada.
- La captura vive en memoria: ni se guarda ni sale de la computadora. El modelo recibe nombres de ventanas y texto (OCR), no la imagen.
- El chat, los gestores de claves y las ventanas que piden contraseñas se tapan antes de leer.
- El permiso caduca solo, y se retira al pulsar «Detener» o al cerrar el chat. Una lectura a medias se descarta.
"""
import io
import json
import os
import re
import shutil
import subprocess
import threading
import time
from concurrent.futures import ThreadPoolExecutor

MINUTES = (5, 30)
SECRET = re.compile(r'keepass|bitwarden|1password|proton.?pass|kwallet|seahorse|polkit|pinentry|askpass|contrase[nñ]a|password', re.I)
MAX_WINDOWS = 4
MAX_TEXT = 5600


class ScreenError(Exception):
    pass


def run(args, data=None):
    return subprocess.run(args, input=data, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=8, check=True,
                          env={**os.environ, 'OMP_THREAD_LIMIT': '2'}).stdout


def query(what):
    return json.loads(run(['hyprctl', what, '-j']))


def missing():
    """Qué falta en esta computadora para poder mirar ('' si nada)."""
    lack = [x for x in ('grim', 'tesseract', 'hyprctl') if not shutil.which(x)]
    try:
        import PIL.Image  # noqa: F401
    except ImportError:
        lack.append('Pillow')
    return ', '.join(lack)


_langs = None


def langs():
    global _langs
    if _langs is None:
        have = run(['tesseract', '--list-langs']).decode().split()
        _langs = '+'.join(x for x in ('spa', 'eng') if x in have) or 'eng'
    return _langs


def tidy(raw):
    """Quita lo que el OCR inventa al leer dibujos e iconos."""
    out = []
    for line in raw.splitlines():
        line = ' '.join(line.split())
        solid = sum(c.isalnum() for c in line)
        if re.search(r'\w{2}', line) and solid >= 0.55 * len(line.replace(' ', '')) and (not out or out[-1] != line):
            out.append(line)
    return '\n'.join(out)


def read(img):
    from PIL import ImageOps, ImageStat
    mask = img.info.get('mask')
    img = img.convert('L')
    if mask is not None:
        st = ImageStat.Stat(img, mask)
        if not st.count[0]:
            return ''
        mean = st.mean[0]
    else:
        mean = ImageStat.Stat(img).mean[0]
    if mean < 128:                                 # tesseract lee mejor letra oscura sobre fondo claro
        img = ImageOps.invert(img)
    if mask is not None:
        img.paste(255, mask=ImageOps.invert(mask))
    img = img.resize((img.width * 3 // 2, img.height * 3 // 2))
    buf = io.BytesIO()
    img.save(buf, 'PPM')
    return tidy(run(['tesseract', 'stdin', 'stdout', '-l', langs(), '--psm', '11'], buf.getvalue()).decode(errors='replace'))


def look():
    """Texto con las ventanas visibles, de la que está en uso a la de más atrás."""
    from PIL import Image, ImageDraw
    monitors, clients, layers = query('monitors'), query('clients'), query('layers')
    shown = {w['id'] for m in monitors for w in (m['activeWorkspace'], m.get('specialWorkspace') or {}) if w.get('id')}
    wins = sorted((c for c in clients if c['mapped'] and not c['hidden'] and c['workspace']['id'] in shown),
                  key=lambda c: (c['focusHistoryID'] < 0, c['focusHistoryID']))
    shot = Image.open(io.BytesIO(run(['grim', '-t', 'ppm', '-']))).convert('RGB')
    x0, y0 = min(m['x'] for m in monitors), min(m['y'] for m in monitors)
    turned = [(m, m['transform'] % 2) for m in monitors]
    scale = shot.width / (max(m['x'] + (m['height'] if t else m['width']) / m['scale'] for m, t in turned) - x0)

    def box(x, y, w, h):
        a = [round(v * scale) for v in (x - x0, y - y0, x - x0 + w, y - y0 + h)]
        a = [max(0, min(v, top)) for v, top in zip(a, (shot.width, shot.height) * 2)]
        return a if a[2] - a[0] > 20 and a[3] - a[1] > 20 else None

    def secret(c):
        return bool(SECRET.search(f"{c['class']} {c['title']}"))

    mon_xy = {m['name']: (m['x'], m['y']) for m in monitors if 'name' in m}
    chat = [box(s['x'] + mon_xy.get(name, (0, 0))[0], s['y'] + mon_xy.get(name, (0, 0))[1], s['w'], s['h'])
            for name, m in layers.items() for lv in m['levels'].values() for s in lv if s['namespace'] == 'rory-chat']
    hide = [b for b in chat + [box(*c['at'], *c['size']) for c in wins if secret(c)] if b]
    valid = Image.new('L', shot.size, 255)
    pen, vpen = ImageDraw.Draw(shot), ImageDraw.Draw(valid)
    for b in hide:
        pen.rectangle(b, fill=(0, 0, 0))
        vpen.rectangle(b, fill=0)
    crops = []
    for c in wins[:MAX_WINDOWS]:
        b = None if secret(c) else box(*c['at'], *c['size'])
        if not b:
            crops.append(None)
            continue
        part, pmask = shot.crop(b), valid.crop(b)
        pen, mpen = ImageDraw.Draw(part), ImageDraw.Draw(pmask)
        for o in wins:                              # lo que flota encima no es texto de esta ventana
            f = box(*o['at'], *o['size']) if o is not c and o['floating'] and (not c['floating'] or o['focusHistoryID'] < c['focusHistoryID']) else None
            if f:
                rel = [f[0] - b[0], f[1] - b[1], f[2] - b[0], f[3] - b[1]]
                pen.rectangle(rel, fill=(0, 0, 0))
                mpen.rectangle(rel, fill=0)
        part.info['mask'] = pmask
        crops.append(part)
    with ThreadPoolExecutor(2) as pool:
        texts = list(pool.map(lambda i: read(i) if i else None, crops))
    out = [f'Pantalla ahora mismo ({time.strftime("%H:%M:%S")}). Ventanas a la vista: {len(wins)}.']
    if not wins:
        out.append('No hay ventanas abiertas a la vista: solo el fondo del escritorio.')
    room = MAX_TEXT
    for i, c in enumerate(wins):
        if secret(c):
            out.append('\n[Ventana privada: no se lee]')
            continue
        out.append(f"\n[{'En uso' if i == 0 else 'Detrás o al lado'}] {c['class']} · «{c['title'][:160]}»")
        if i < len(texts):
            text = texts[i][:min(room, 3600 if i == 0 else 1600)]
            room -= len(text)
            out.append(text or '(sin texto legible: puede ser un video, un juego o una imagen)')
    away = [f"{c['class']} · «{c['title'][:80]}»" for c in clients if c['mapped'] and c not in wins and not secret(c)]
    if away:
        out.append('\nAbiertas en otros escritorios: ' + '; '.join(away[:10]))
    return '\n'.join(out)


class Screen:
    """El permiso. Cada concesión es una sesión distinta: lo que empezó en una no vale para la siguiente."""

    def __init__(self, looker=look):
        self.lock = threading.Lock()
        self.looker = looker
        self.session, self.until = None, 0.0

    def grant(self, minutes=5):
        if minutes not in MINUTES:
            raise ValueError('duración no válida')
        with self.lock:
            self.session, self.until = object(), time.monotonic() + minutes * 60

    def stop(self):
        """¿Había permiso?"""
        with self.lock:
            had, self.session = self.session is not None, None
            return had

    def current(self):
        with self.lock:
            if self.session is not None and time.monotonic() >= self.until:
                self.session = None
            return self.session

    def left(self):
        return max(0, round(self.until - time.monotonic())) if self.current() is not None else 0

    def read(self):
        session = self.current()
        if session is None:
            raise ScreenError('no tienes permiso para ver la pantalla; la persona puede darlo con «Ver escritorio», en el chat')
        try:
            text = self.looker()
        except (OSError, subprocess.SubprocessError, ValueError, KeyError) as e:
            raise ScreenError(f'no se pudo mirar la pantalla ({type(e).__name__})') from None
        if self.current() is not session:
            raise ScreenError('la persona acaba de retirar el permiso para ver la pantalla')
        return text
