#!/usr/bin/env python3
"""Vigila capturas (~/Pictures/Rory, ~/Pictures/Screenshots) y grabaciones (~/Videos/Rory, ~/Videos/Recordings).

Usa inotify (sin consumo en reposo), espera a que termine la escritura/remux, genera
miniatura para videos en $XDG_RUNTIME_DIR/rory-capturas y permite borrar a la papelera
o reducir videos > 19 MB antes de adjuntarlos al chat de Rory.
"""
import ctypes
import fcntl
import hashlib
import json
import os
import select
import signal
import struct
import subprocess
import sys
import time
from pathlib import Path

IN_CLOSE_WRITE = 0x00000008
IN_MOVED_TO = 0x00000080
IN_MASK = IN_CLOSE_WRITE | IN_MOVED_TO
EVENT_HEADER = struct.Struct('iIII')

IMAGE_EXTS = {'.png', '.jpg', '.jpeg', '.webp'}
VIDEO_EXTS = {'.mp4', '.mkv', '.webm'}
RORY_LIMIT = 19 * 1024 * 1024
VIDEO_MAX = 100 * 1024 * 1024


def runtime_dir():
    base = Path(os.environ.get('RORY_CAPTURE_CACHE') or (Path(os.environ['XDG_RUNTIME_DIR']) / 'rory-capturas'))
    base.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(base, 0o700)
    return base


def watch_roots():
    override = os.environ.get('RORY_CAPTURE_DIRS')
    if override:
        out = []
        for entry in override.split(':'):
            if '=' in entry:
                kind, raw = entry.split('=', 1)
                out.append((kind, Path(raw)))
        return out
    home = Path.home()
    return [
        ('image', home / 'Pictures' / 'Screenshots'),
        ('video', home / 'Videos' / 'Recordings'),
        ('image', home / 'Pictures' / 'Rory'),
        ('video', home / 'Videos' / 'Rory'),
    ]


def allowed_delete(path: Path):
    try:
        resolved = path.resolve(strict=True)
    except OSError:
        return False
    if not resolved.is_file():
        return False
    for _, root in watch_roots():
        try:
            r = root.resolve(strict=True)
        except OSError:
            continue
        if resolved.parent == r or r in resolved.parents:
            return resolved.suffix.lower() in (IMAGE_EXTS | VIDEO_EXTS)
    return False


def recording_locked():
    lock = Path(os.environ.get('XDG_RUNTIME_DIR', '')) / 'hypr-screen-record' / 'lock'
    if not lock.exists():
        return False
    try:
        with lock.open('rb') as f:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            fcntl.flock(f, fcntl.LOCK_UN)
        return False
    except BlockingIOError:
        return True
    except OSError:
        return False


def format_size(n):
    if n < 1024:
        return f'{n} B'
    if n < 1024 * 1024:
        return f'{round(n / 1024)} KB'
    return f'{n / (1024 * 1024):.1f} MB'


def format_duration(secs):
    if not secs or secs <= 0:
        return ''
    total = int(round(secs))
    m, s = divmod(total, 60)
    h, m = divmod(m, 60)
    return f'{h}:{m:02d}:{s:02d}' if h else f'{m}:{s:02d}'


def probe_duration(path: Path):
    try:
        r = subprocess.run(
            ['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', str(path)],
            capture_output=True, text=True, timeout=4,
        )
        return float(r.stdout.strip()) if r.returncode == 0 and r.stdout.strip() else 0.0
    except (OSError, ValueError, subprocess.SubprocessError):
        return 0.0


def video_thumb(path: Path):
    cache = runtime_dir()
    key = hashlib.sha256(f'{path}:{path.stat().st_mtime_ns}'.encode()).hexdigest()[:16]
    out = cache / f'thumb-{key}.jpg'
    if not out.is_file():
        for ss in ('0.5', '0'):
            try:
                r = subprocess.run(
                    ['ffmpeg', '-nostdin', '-v', 'error', '-y', '-ss', ss, '-i', str(path),
                     '-vframes', '1', '-vf', 'scale=360:-2', str(out)],
                    capture_output=True, timeout=8,
                )
                if r.returncode == 0 and out.is_file() and out.stat().st_size > 0:
                    break
            except (OSError, subprocess.SubprocessError):
                pass
    # Limpia miniaturas antiguas
    thumbs = sorted(cache.glob('thumb-*.jpg'), key=lambda p: p.stat().st_mtime, reverse=True)
    for old in thumbs[20:]:
        old.unlink(missing_ok=True)
    return str(out) if out.is_file() else ''


def build_event(kind, path: Path):
    if not path.is_file():
        return None
    size = path.stat().st_size
    if size <= 0:
        return None
    if kind == 'video':
        dur = probe_duration(path)
        dur_txt = format_duration(dur)
        detail = ' · '.join(x for x in ('Grabación', dur_txt, format_size(size)) if x)
        return {
            'kind': 'video',
            'path': str(path),
            'thumb': video_thumb(path),
            'name': path.name,
            'size': size,
            'duration': dur_txt,
            'detail': detail,
        }
    return {
        'kind': 'image',
        'path': str(path),
        'thumb': str(path),
        'name': path.name,
        'size': size,
        'duration': '',
        'detail': f'Captura · {format_size(size)}',
    }


def set_pdeathsig():
    try:
        libc = ctypes.CDLL('libc.so.6')
        libc.prctl(1, signal.SIGTERM)
    except OSError:
        pass


def cmd_watch():
    set_pdeathsig()
    libc = ctypes.CDLL('libc.so.6', use_errno=True)
    fd = libc.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
    if fd < 0:
        raise RuntimeError('No se pudo iniciar inotify')

    watches = {}      # wd -> (kind, Path)
    watched_paths = set()

    def register_dirs():
        for kind, root in watch_roots():
            if root in watched_paths or not root.is_dir():
                continue
            wd = libc.inotify_add_watch(fd, os.fsencode(str(root)), IN_MASK)
            if wd >= 0:
                watches[wd] = (kind, root)
                watched_paths.add(root)

    register_dirs()
    pending = {}      # Path -> (kind, ready_monotonic, last_size)
    emitted = {}      # Path -> mtime_ns
    last_scan = time.monotonic()

    try:
        while True:
            timeout = 0.25 if pending else 4.0
            rlist, _, _ = select.select([fd], [], [], timeout)
            now = time.monotonic()
            if rlist:
                try:
                    buf = os.read(fd, 16384)
                except BlockingIOError:
                    buf = b''
                pos = 0
                while pos + EVENT_HEADER.size <= len(buf):
                    wd, mask, _cookie, length = EVENT_HEADER.unpack_from(buf, pos)
                    pos += EVENT_HEADER.size
                    raw_name = buf[pos:pos + length].split(b'\0', 1)[0]
                    pos += length
                    if wd not in watches or not raw_name:
                        continue
                    name = os.fsdecode(raw_name)
                    if name.startswith('.') or name.endswith(('.tmp', '.part')):
                        continue
                    kind, root = watches[wd]
                    p = root / name
                    ext = p.suffix.lower()
                    if (kind == 'image' and ext not in IMAGE_EXTS) or (kind == 'video' and ext not in VIDEO_EXTS):
                        continue
                    try:
                        sz = p.stat().st_size
                    except OSError:
                        continue
                    pending[p] = (kind, now + (0.55 if kind == 'video' else 0.25), sz)

            # Procesa archivos ya estables
            for p, (kind, ready_at, prev_sz) in list(pending.items()):
                if now < ready_at:
                    continue
                if kind == 'video' and recording_locked():
                    pending[p] = (kind, now + 0.5, prev_sz)
                    continue
                try:
                    st = p.stat()
                except OSError:
                    pending.pop(p, None)
                    continue
                if st.st_size != prev_sz or st.st_size == 0:
                    pending[p] = (kind, now + 0.35, st.st_size)
                    continue
                pending.pop(p, None)
                if emitted.get(p) == st.st_mtime_ns:
                    continue
                emitted[p] = st.st_mtime_ns
                ev = build_event(kind, p)
                if ev:
                    print(json.dumps(ev, ensure_ascii=False), flush=True)

            if now - last_scan > 15:
                register_dirs()
                last_scan = now
    finally:
        os.close(fd)


def cmd_prepare(raw_path):
    p = Path(raw_path)
    if not p.is_file():
        raise RuntimeError('El archivo ya no existe')
    ext = p.suffix.lower()
    size = p.stat().st_size
    if ext in IMAGE_EXTS or size <= RORY_LIMIT:
        print(str(p))
        return
    if ext not in VIDEO_EXTS:
        raise RuntimeError('Formato no compatible')
    if size > VIDEO_MAX:
        raise RuntimeError('El video supera los 100 MB que admite Rory')
    dur = probe_duration(p)
    if dur > 600:
        raise RuntimeError('Rory admite videos de hasta 10 minutos')
    cache = runtime_dir()
    key = hashlib.sha256(f'{p}:{p.stat().st_mtime_ns}'.encode()).hexdigest()[:16]
    target = cache / f'rory-{key}.mp4'
    if not target.is_file() or target.stat().st_size == 0:
        r = subprocess.run(
            ['ffmpeg', '-nostdin', '-v', 'error', '-y', '-i', str(p),
             '-map', '0:V:0', '-map', '0:a:0?', '-vf', "fps=4,scale='min(854,iw)':-2",
             '-c:v', 'libx264', '-preset', 'ultrafast', '-crf', '30', '-pix_fmt', 'yuv420p',
             '-c:a', 'aac', '-ac', '1', '-b:a', '48k', '-map_metadata', '-1', str(target)],
            capture_output=True, text=True, timeout=120,
        )
        if r.returncode != 0 or not target.is_file() or not 0 < target.stat().st_size <= RORY_LIMIT:
            target.unlink(missing_ok=True)
            raise RuntimeError('No se pudo preparar ese video para Rory')
    # Limpia videos temporales antiguos
    vids = sorted(cache.glob('rory-*.mp4'), key=lambda f: f.stat().st_mtime, reverse=True)
    for old in vids[5:]:
        old.unlink(missing_ok=True)
    print(str(target))


def cmd_delete(raw_path):
    p = Path(raw_path)
    if not allowed_delete(p):
        raise RuntimeError('Ruta fuera de las carpetas de capturas y grabaciones')
    r = subprocess.run(['gio', 'trash', str(p)], capture_output=True, text=True, timeout=5)
    if r.returncode != 0:
        p.unlink()


def main():
    if len(sys.argv) < 2:
        sys.exit('Uso: capturas-vigia.py watch | prepare RUTA | delete RUTA')
    op = sys.argv[1]
    if op == 'watch':
        cmd_watch()
    elif op == 'prepare' and len(sys.argv) == 3:
        cmd_prepare(sys.argv[2])
    elif op == 'delete' and len(sys.argv) == 3:
        cmd_delete(sys.argv[2])
    else:
        sys.exit('Operación no reconocida')


if __name__ == '__main__':
    try:
        main()
    except (OSError, RuntimeError, subprocess.SubprocessError) as err:
        print(str(err), file=sys.stderr)
        sys.exit(1)
