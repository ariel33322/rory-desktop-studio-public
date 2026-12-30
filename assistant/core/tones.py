"""Tonos de los avisos de Rory. El escritorio solo recibe la ruta y el volumen del tono que toca.
Predeterminado: un arpegio de arpa que Rory sintetiza la primera vez; no se distribuye ningún audio.
Importados: $XDG_DATA_HOME/rory-assistant/tonos/. Ajustes: settings['notify']; `by_emotion` (estado → tono, '' = el
general) queda preparado para asignar tonos a las emociones; solo suena al llegar un aviso, nunca por un cambio de estado."""
import array
import math
import os
import re
import wave
from pathlib import Path

from . import paths

DEFAULT = paths.DATA / 'tono-arpa.wav'      # fuera de tonos/, que solo guarda los importados
DEFAULT_NAME = 'Arpa (predeterminado)'
DIR = paths.DATA / 'tonos'
EXTS = {'.wav', '.mp3', '.ogg'}
MAX_BYTES = 2_500_000
EMOTIONS = ('tranquila', 'alegre', 'juguetona', 'curiosa', 'aburrida', 'impaciente', 'irritada', 'enfadada', 'cansada')


def default():
    """El tono predeterminado, creado si falta: cinco notas en la menor con caída exponencial, 1,8 s mono."""
    if DEFAULT.is_file():
        return DEFAULT
    rate, notes = 22050, (440.0, 523.25, 659.26, 880.0, 1046.5)
    mix = [0.0] * int(rate * 1.8)
    for n, f in enumerate(notes):
        start = int(rate * 0.11 * n)
        for i in range(len(mix) - start):
            t = i / rate
            mix[start + i] += min(1, t / 0.004) * sum(
                math.sin(2 * math.pi * f * h * t) * math.exp(-t * (3.2 + 2.2 * h)) / h ** 1.6 for h in (1, 2, 3))
    fade = int(rate * 0.1)
    for i in range(fade):
        mix[-1 - i] *= i / fade
    top = max(map(abs, mix))
    DEFAULT.parent.mkdir(parents=True, exist_ok=True)
    tmp = DEFAULT.with_suffix(f'.{os.getpid()}.part')
    with wave.open(str(tmp), 'wb') as w:
        w.setparams((1, 2, rate, 0, 'NONE', ''))
        w.writeframes(array.array('h', (int(v / top * 22000) for v in mix)).tobytes())
    tmp.replace(DEFAULT)
    return DEFAULT


def listing():
    out = [{'id': 'default', 'name': DEFAULT_NAME}]
    if DIR.exists():
        out += [{'id': p.name, 'name': p.stem} for p in sorted(DIR.iterdir()) if p.suffix.lower() in EXTS]
    return out


def resolve(tone):
    """Ruta del tono (si falta o no es válido, el predeterminado)."""
    if tone and tone != 'default' and '/' not in tone and not tone.startswith('.'):
        p = DIR / tone
        if p.is_file() and p.suffix.lower() in EXTS:
            return p
    return default()


def _kind(data):
    if data[:4] == b'RIFF' and data[8:12] == b'WAVE':
        return '.wav'
    if data[:4] == b'OggS':
        return '.ogg'
    if data[:3] == b'ID3' or (len(data) > 1 and data[0] == 0xFF and data[1] & 0xE0 == 0xE0):
        return '.mp3'
    return None


def import_tone(name, data):
    """Guarda un tono importado (WAV, MP3 u OGG comprobados por su contenido). Devuelve su id."""
    ext = Path(str(name)).suffix.lower()
    if ext not in EXTS:
        raise ValueError('formato no admitido (usa WAV, MP3 u OGG)')
    if not data or len(data) > MAX_BYTES:
        raise ValueError('el archivo está vacío o supera 2,5 MB')
    if _kind(data) != ext:
        raise ValueError('el contenido no corresponde a un archivo ' + ext[1:].upper())
    stem = re.sub(r'[^\w\- áéíóúñÁÉÍÓÚÑ]', '', Path(str(name)).stem).strip()[:60] or 'tono'
    DIR.mkdir(parents=True, exist_ok=True)
    p = DIR / (stem + ext)
    n = 2
    while p.exists():
        p = DIR / f'{stem} ({n}){ext}'
        n += 1
    p.write_bytes(data)
    return p.name
