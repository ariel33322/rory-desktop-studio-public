"""Adjuntos de imagen del chat (fase 6.2-C.1): validación, reducción, almacenamiento local y limpieza.

- Solo PNG, JPEG y WebP, comprobados por su contenido (firma + decodificación completa), nunca por la extensión.
- El archivo original del usuario nunca se toca: la página lo lee y el host deja una copia temporal en
  RUNTIME/entrada (0600) que este módulo procesa y borra.
- Se guarda la versión que se envía al modelo en DATA/adjuntos/<sha256>.<ext> (direccionado por contenido: la misma
  imagen procesada con los mismos ajustes no se duplica) y una miniatura <sha256>.t.webp para el historial.
- Con «compresión automática» se vuelve a codificar siempre (sin metadatos EXIF/GPS). Sin ella se conserva el archivo
  tal cual si cabe en los límites (incluidos sus metadatos).
- Las capturas con texto (PNG, WebP sin pérdida o con transparencia) se guardan sin pérdida si caben en LOSSLESS_MAX;
  si no, WebP con calidad ≥ 90. Las fotografías, JPEG con la calidad configurada.
"""
import base64
import hashlib
import io
import os
import re
import stat
import tempfile
import time

from . import paths

DIR = paths.DATA / 'adjuntos'
INBOX = paths.RUNTIME / 'entrada'
MIME = {'PNG': 'image/png', 'JPEG': 'image/jpeg', 'WEBP': 'image/webp'}
EXT = {'image/png': 'png', 'image/jpeg': 'jpg', 'image/webp': 'webp'}
MAX_PIXELS = 50_000_000          # imágenes más grandes: rechazo (protección contra «bombas» de descompresión)
MAX_DIM = 16384
LOSSLESS_MAX = 3 * 1024 * 1024
THUMB = 360
REQUEST_MAX = 15 * 1024 * 1024   # suma de las imágenes de un mensaje (Gemini admite ~20 MB por petición en base64)
SHA = re.compile(r'[0-9a-f]{64}')
STORED = re.compile(r'([0-9a-f]{64})\.(png|jpg|webp|t\.webp)')
PENDING_TTL = 6 * 3600           # adjuntos subidos pero aún no enviados: se conservan este tiempo


class AttachmentError(ValueError):
    pass


def sniff(data):
    if data[:8] == b'\x89PNG\r\n\x1a\n':
        return 'PNG'
    if data[:3] == b'\xff\xd8\xff':
        return 'JPEG'
    if data[:4] == b'RIFF' and data[8:12] == b'WEBP':
        return 'WEBP'
    return None


def clean_name(name):
    name = os.path.basename(str(name or '')).strip()
    name = ''.join(c for c in name if c.isprintable() and c not in '<>"\\')[:80]
    return name or 'imagen'


def path_of(sha, mime):
    if not SHA.fullmatch(sha or '') or mime not in EXT:
        raise AttachmentError('adjunto inválido')
    return DIR / f'{sha}.{EXT[mime]}'


def thumb_of(sha):
    return DIR / f'{sha}.t.webp'


def exists(att):
    try:
        return path_of(att['sha'], att['mime']).is_file()
    except (AttachmentError, KeyError, TypeError):
        return False


def b64(att):
    return base64.b64encode(path_of(att['sha'], att['mime']).read_bytes()).decode('ascii')


def _write(path, data):
    if path.exists():
        return
    with tempfile.NamedTemporaryFile(dir=path.parent, suffix='.tmp', delete=False) as f:
        tmp = f.name
        try:
            f.write(data)
            f.close()
            os.replace(tmp, path)
        finally:
            try:
                os.unlink(tmp)
            except FileNotFoundError:
                pass


def ingest(data, name, cfg):
    """Valida y procesa una imagen. cfg = settings['vision']. Devuelve el descriptor que se guarda en el mensaje."""
    from PIL import Image, ImageOps   # perezoso: el núcleo no carga Pillow hasta el primer adjunto
    Image.MAX_IMAGE_PIXELS = MAX_PIXELS
    max_bytes = int(cfg['max_file_mb']) * 1024 * 1024
    if not data:
        raise AttachmentError('archivo vacío')
    if len(data) > max_bytes:
        raise AttachmentError(f'«{clean_name(name)}» pesa {len(data) / 1048576:.1f} MB; el máximo es {cfg["max_file_mb"]} MB '
                              '(Ajustes → IA → Imágenes y visión)')
    fmt = sniff(data)
    if not fmt:
        raise AttachmentError(f'«{clean_name(name)}» no es una imagen PNG, JPEG ni WebP')
    try:
        img = Image.open(io.BytesIO(data))
        if img.format != fmt:
            raise AttachmentError(f'«{clean_name(name)}»: el contenido no coincide con su formato')
        w0, h0 = img.size
        if w0 > MAX_DIM or h0 > MAX_DIM or w0 * h0 > MAX_PIXELS:
            raise AttachmentError(f'«{clean_name(name)}» es demasiado grande ({w0}×{h0} px)')
        animated = getattr(img, 'n_frames', 1) > 1
        img.seek(0)
        img.load()
    except AttachmentError:
        raise
    except (Image.DecompressionBombError, Image.DecompressionBombWarning):
        raise AttachmentError(f'«{clean_name(name)}» es demasiado grande') from None
    except Exception:  # noqa: BLE001  (Pillow lanza varios tipos ante archivos dañados)
        raise AttachmentError(f'«{clean_name(name)}» está dañada o no se puede leer') from None
    lossless = fmt == 'PNG' or (fmt == 'WEBP' and 'lossless' in str(img.info.get('compression', ''))) or \
        img.mode in ('RGBA', 'LA', 'P', 'PA') and fmt != 'JPEG'
    alpha = img.mode in ('RGBA', 'LA', 'PA') or (img.mode == 'P' and 'transparency' in img.info)
    rotated = img.getexif().get(0x0112, 1) not in (1, None)
    if rotated:
        ImageOps.exif_transpose(img, in_place=True)
    side = int(cfg['max_side'])
    needs_resize = max(img.size) > side
    if not cfg['auto_compress'] and not needs_resize and not rotated and not animated:
        out, mime = data, MIME[fmt]
    else:
        if needs_resize:
            img.thumbnail((side, side), Image.LANCZOS, reducing_gap=3.0)
        out = None
        if lossless:
            im = img if img.mode in ('RGB', 'RGBA', 'L', 'LA') else img.convert('RGBA' if alpha else 'RGB')
            buf = io.BytesIO()
            im.save(buf, 'PNG', optimize=True)
            if buf.tell() <= LOSSLESS_MAX:
                out, mime = buf.getvalue(), 'image/png'
            else:
                buf = io.BytesIO()
                im.save(buf, 'WEBP', quality=max(90, int(cfg['quality'])), method=4)
                out, mime = buf.getvalue(), 'image/webp'
        if out is None:
            im = img.convert('RGB') if img.mode != 'RGB' else img
            q = int(cfg['quality'])
            buf = io.BytesIO()
            im.save(buf, 'JPEG', quality=q, optimize=True, subsampling=0 if q >= 90 else 2)
            out, mime = buf.getvalue(), 'image/jpeg'
        if not needs_resize and not rotated and not animated and len(out) >= len(data) and not cfg['auto_compress']:
            out, mime = data, MIME[fmt]
    sha = hashlib.sha256(out).hexdigest()
    DIR.mkdir(parents=True, exist_ok=True)
    os.chmod(DIR, 0o700)
    _write(path_of(sha, mime), out)
    if not thumb_of(sha).exists():
        t = img.copy()
        t.thumbnail((THUMB, THUMB), Image.LANCZOS)
        if t.mode not in ('RGB', 'RGBA'):
            t = t.convert('RGBA' if alpha else 'RGB')
        buf = io.BytesIO()
        t.save(buf, 'WEBP', quality=80, method=4)
        _write(thumb_of(sha), buf.getvalue())
    w, h = img.size
    return {'sha': sha, 'mime': mime, 'w': w, 'h': h, 'bytes': len(out), 'name': clean_name(name),
            'src': {'w': w0, 'h': h0, 'bytes': len(data), 'format': fmt}, 'resized': needs_resize,
            **({'animated': True} if animated else {})}


def inbox_name(path):
    p = os.path.abspath(path)
    if os.path.dirname(p) != str(INBOX.resolve()) or not re.fullmatch(r'[a-zA-Z0-9_-]+\.bin', os.path.basename(p)):
        raise AttachmentError('ruta de adjunto no permitida')
    return os.path.basename(p)


def discard_input(path):
    try:
        (INBOX / inbox_name(path)).unlink(missing_ok=True)
    except (OSError, ValueError):
        pass


def prune_inbox():
    if INBOX.is_dir():
        for p in INBOX.glob('*.bin'):
            try:
                if time.time() - p.lstat().st_mtime > 600:
                    discard_input(str(p))
            except FileNotFoundError:
                pass


def read_input(path, cap):
    name_inbox = inbox_name(path)
    directory = os.open(INBOX, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fd = os.open(name_inbox, os.O_PATH | os.O_NOFOLLOW, dir_fd=directory)
        try:
            st = os.fstat(fd)
            if (not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or st.st_nlink != 1
                    or not 0 < st.st_size <= cap):
                raise AttachmentError('copia de adjunto inválida o fuera de los límites')
            with open(f'/proc/self/fd/{fd}', 'rb') as f:
                data = f.read(cap + 1)
        finally:
            os.close(fd)
        return data
    finally:
        try:
            os.unlink(name_inbox, dir_fd=directory)
        except FileNotFoundError:
            pass
        finally:
            os.close(directory)


def import_file(path, name, cfg):
    return ingest(read_input(path, int(cfg['max_file_mb']) * 1024 * 1024), name, cfg)

def usage():
    n, total = 0, 0
    if DIR.is_dir():
        for f in DIR.iterdir():
            match = STORED.fullmatch(f.name)
            if match:
                try:
                    total += f.stat().st_size
                    n += match[2] != 't.webp'
                except FileNotFoundError:
                    pass
    return {'count': n, 'bytes': total, 'dir': str(DIR)}


def gc(referenced, pending=(), everything=False):
    """Todo salvo archivos reservados por borradores o por el proveedor."""
    removed, freed = 0, 0
    if not DIR.is_dir():
        return {'removed': 0, 'freed': 0}
    now = time.time()
    for f in DIR.iterdir():
        match = STORED.fullmatch(f.name)
        try:
            if f.name.endswith('.tmp'):
                if now - f.stat().st_mtime > 600:
                    f.unlink()
                continue
            if not match or match[1] in pending:
                continue
            st = f.stat()
            if not everything and (match[1] in referenced or now - st.st_mtime < 600):
                continue
            f.unlink()
            removed += match[2] != 't.webp'
            freed += st.st_size
        except FileNotFoundError:
            continue
    return {'removed': removed, 'freed': freed}
