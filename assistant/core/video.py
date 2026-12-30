"""Muestreo acotado de clips para el modelo de imágenes, y su voz para el reconocimiento local. No conservar el original."""
import io
import math
import subprocess
import tempfile

from .attachments import AttachmentError

RATE = 16000
HEARD = 180                    # segundos de sonido que se transcriben


def _run(data, tool, before, after, seconds=5):
    fmt = 'mov' if data[4:8] == b'ftyp' else 'matroska'
    with tempfile.TemporaryFile() as source:
        source.write(data)
        source.seek(0)
        fd = source.fileno()
        # Sólo este descriptor: ni red ni referencias externas a otros archivos.
        cmd = [tool, '-v', 'error', '-max_alloc', '67108864', *before,
               '-protocol_whitelist', 'fd', '-f', fmt, '-fd', str(fd), '-i', 'fd:', *after]
        try:
            return subprocess.run(cmd, stdin=subprocess.DEVNULL, pass_fds=(fd,),
                                  stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                  check=True, timeout=seconds).stdout
        except (OSError, subprocess.SubprocessError):
            raise AttachmentError('No pude leer el vídeo. Prueba un MP4 corto en H.264.') from None


def storyboard(data):
    from PIL import Image
    info = _run(data, 'ffprobe', [], ['-select_streams', 'V:0', '-show_entries',
                                      'stream=width,height:format=duration', '-of', 'csv=p=0'])
    try:
        dims, duration = info.splitlines()
        w, h = map(int, dims.strip(b',').split(b','))
        seconds = float(duration)
        if not (0 < w <= 4096 and 0 < h <= 4096 and w*h <= 9000000
                and math.isfinite(seconds) and 0 < seconds <= 600):
            raise ValueError
    except ValueError:
        raise AttachmentError('Usa un vídeo de hasta 10 minutos y resolución máxima 4K.') from None
    sheet = Image.new('RGB', (1152, 972))
    for i in range(6):
        raw = _run(data, 'ffmpeg', ['-threads', '2', '-ss', str(i*seconds/6)],
                   ['-map', '0:V:0', '-frames:v', '1', '-vf',
                    'scale=576:324:force_original_aspect_ratio=decrease,pad=576:324:(ow-iw)/2:(oh-ih)/2',
                    '-threads', '1', '-pix_fmt', 'rgb24', '-f', 'rawvideo', 'pipe:1'])
        if len(raw) != 576*324*3:
            raise AttachmentError('No pude extraer las seis muestras del vídeo.')
        sheet.paste(Image.frombytes('RGB', (576, 324), raw), (i%2*576, i//2*324))
    out = io.BytesIO()
    sheet.save(out, 'JPEG', quality=90)
    return out.getvalue(), round(seconds, 3)


def sound(data):
    """PCM mono de 16 bits a 16 kHz del principio del clip; vacío si no trae sonido."""
    try:
        return _run(data, 'ffmpeg', ['-threads', '2'], ['-map', '0:a:0', '-t', str(HEARD), '-ac', '1', '-ar', str(RATE), '-f', 's16le', 'pipe:1'], 20)
    except AttachmentError:
        return b''
