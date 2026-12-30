#!/usr/bin/env python3
"""Historial del portapapeles (texto e imágenes) en $XDG_RUNTIME_DIR/rory-portapapeles.

Guarda solo en memoria temporal de sesión (0700, se borra al cerrar sesión) e ignora
contraseñas marcadas por gestores compatibles con Wayland (x-kde-passwordManagerHint).
"""
import ctypes
import fcntl
import hashlib
import json
import os
import signal
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path

MAX_ITEMS = 40
MAX_TEXT_BYTES = 64 * 1024
MAX_IMAGE_BYTES = 10 * 1024 * 1024
MAX_TOTAL_IMAGE_BYTES = 40 * 1024 * 1024

IMAGE_MIMES = (
    ('image/png', 'png'),
    ('image/webp', 'webp'),
    ('image/jpeg', 'jpg'),
)
TEXT_MIMES = (
    'text/plain;charset=utf-8',
    'text/plain',
    'UTF8_STRING',
    'STRING',
    'TEXT',
)
SENSITIVE_HINTS = (
    'x-kde-passwordmanagerhint',
    'application/x-keepass',
)


def base_dir():
    override = os.environ.get('RORY_CLIP_DIR')
    if override:
        root = Path(override)
    else:
        runtime = os.environ.get('XDG_RUNTIME_DIR')
        if not runtime:
            raise RuntimeError('XDG_RUNTIME_DIR no disponible')
        root = Path(runtime) / 'rory-portapapeles'
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(root, 0o700)
    return root


def index_path(root):
    return root / 'index.json'


def load_items(root):
    p = index_path(root)
    if not p.is_file():
        return []
    try:
        data = json.loads(p.read_text(encoding='utf-8'))
        return data if isinstance(data, list) else []
    except (OSError, ValueError):
        return []


def prune_and_save(root, items):
    kept = []
    img_bytes = 0
    for it in items:
        if len(kept) >= MAX_ITEMS:
            break
        if it.get('kind') == 'image':
            p = Path(it.get('path', ''))
            if not p.is_file() or p.parent != root:
                continue
            sz = p.stat().st_size
            if img_bytes + sz > MAX_TOTAL_IMAGE_BYTES and kept:
                continue
            img_bytes += sz
            it['size'] = sz
        kept.append(it)

    live_paths = {it['path'] for it in kept if it.get('kind') == 'image' and it.get('path')}
    for f in root.iterdir():
        if f.name in ('index.json', 'index.tmp', 'lock'):
            continue
        if str(f) not in live_paths:
            f.unlink(missing_ok=True)

    p = index_path(root)
    with tempfile.NamedTemporaryFile(mode='w', encoding='utf-8', dir=root, prefix='index-', suffix='.tmp', delete=False) as tmp:
        tmp_path = Path(tmp.name)
        try:
            json.dump(kept, tmp, ensure_ascii=False)
            tmp.flush()
            os.chmod(tmp_path, 0o600)
            os.replace(tmp_path, p)
        finally:
            tmp_path.unlink(missing_ok=True)
    return kept


def with_lock(root, fn):
    with open(root / 'lock', 'a') as lf:
        fcntl.flock(lf, fcntl.LOCK_EX)
        return fn()


def list_types():
    r = subprocess.run(['wl-paste', '--list-types'], capture_output=True, text=True, timeout=2)
    if r.returncode != 0:
        return []
    return [line.strip() for line in r.stdout.splitlines() if line.strip()]


def read_clip(mime, max_bytes):
    with subprocess.Popen(['wl-paste', '--no-newline', '--type', mime], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as proc:
        try:
            data = proc.stdout.read(max_bytes + 1)
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()
            return None
        if proc.returncode != 0 or not data or len(data) > max_bytes:
            return None
        return data


def add_entry(root, entry):
    def op():
        items = load_items(root)
        sha = entry['sha']
        if items and items[0].get('sha') == sha and items[0].get('kind') == entry['kind']:
            items[0]['time'] = entry['time']
            prune_and_save(root, items)
            return False
        items = [it for it in items if not (it.get('sha') == sha and it.get('kind') == entry['kind'])]
        items.insert(0, entry)
        prune_and_save(root, items)
        return True
    return with_lock(root, op)


def cmd_capture(root):
    types = list_types()
    if not types:
        return False
    lower = {t.lower() for t in types}
    if any(h in lower for h in SENSITIVE_HINTS):
        return False

    for mime, ext in IMAGE_MIMES:
        if mime in types:
            data = read_clip(mime, MAX_IMAGE_BYTES)
            if not data:
                return False
            sha = hashlib.sha256(data).hexdigest()
            img_path = root / f'{sha[:24]}.{ext}'
            if not img_path.is_file():
                with tempfile.NamedTemporaryFile(dir=root, prefix='img-', suffix='.' + ext, delete=False) as tmp:
                    tmp_path = Path(tmp.name)
                    try:
                        tmp.write(data)
                        tmp.flush()
                        os.chmod(tmp_path, 0o600)
                        os.replace(tmp_path, img_path)
                    finally:
                        tmp_path.unlink(missing_ok=True)
            size_kb = max(1, round(len(data) / 1024))
            label = f'Imagen {ext.upper()} · {size_kb} KB' if size_kb < 1024 else f'Imagen {ext.upper()} · {len(data) / (1024 * 1024):.1f} MB'
            return add_entry(root, {
                'id': uuid.uuid4().hex[:12],
                'kind': 'image',
                'sha': sha,
                'time': int(time.time()),
                'mime': mime,
                'path': str(img_path),
                'size': len(data),
                'label': label,
            })

    text_mime = next((m for m in TEXT_MIMES if m in types), None)
    if text_mime:
        raw = read_clip(text_mime, MAX_TEXT_BYTES)
        if not raw:
            return False
        try:
            text = raw.decode('utf-8')
        except UnicodeDecodeError:
            text = raw.decode('latin-1', errors='replace')
        if not text.strip():
            return False
        sha = hashlib.sha256(text.encode('utf-8')).hexdigest()
        collapsed = ' '.join(text.split())
        preview = collapsed[:180] + ('…' if len(collapsed) > 180 else '')
        lines = text.count('\n') + 1
        return add_entry(root, {
            'id': uuid.uuid4().hex[:12],
            'kind': 'text',
            'sha': sha,
            'time': int(time.time()),
            'preview': preview,
            'text': text,
            'chars': len(text),
            'lines': lines,
        })
    return False


def cmd_copy(root, item_id):
    def op():
        items = load_items(root)
        target = next((it for it in items if it.get('id') == item_id), None)
        if not target:
            return None
        items = [it for it in items if it.get('id') != item_id]
        target['time'] = int(time.time())
        items.insert(0, target)
        prune_and_save(root, items)
        return target

    item = with_lock(root, op)
    if not item:
        raise RuntimeError('Elemento no encontrado')
    if item['kind'] == 'image':
        p = Path(item['path'])
        if not p.is_file():
            raise RuntimeError('La imagen ya no existe')
        with p.open('rb') as f:
            subprocess.run(['wl-copy', '--type', item.get('mime', 'image/png')], stdin=f, check=True, timeout=3)
    else:
        subprocess.run(['wl-copy'], input=item['text'].encode('utf-8'), check=True, timeout=3)


def cmd_delete(root, item_id):
    def op():
        items = [it for it in load_items(root) if it.get('id') != item_id]
        prune_and_save(root, items)
    with_lock(root, op)


def cmd_clear(root):
    def op():
        prune_and_save(root, [])
    with_lock(root, op)


def set_pdeathsig():
    try:
        libc = ctypes.CDLL('libc.so.6')
        libc.prctl(1, signal.SIGTERM)  # PR_SET_PDEATHSIG = 1
    except OSError:
        pass


def cmd_watch(root):
    set_pdeathsig()
    # Garantiza que exista index.json para que FileView lo observe desde el arranque.
    with_lock(root, lambda: prune_and_save(root, load_items(root)))
    child = None

    def stop(*_a):
        if child and child.poll() is None:
            child.terminate()
        sys.exit(0)

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)

    env = dict(os.environ)
    env['RORY_CLIP_DIR'] = str(root)
    cmd = ['wl-paste', '--watch', sys.executable, str(Path(__file__).resolve()), 'capture']
    while True:
        child = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, env=env)
        for line in child.stdout:
            if line.strip():
                print(line.strip(), flush=True)
        code = child.wait()
        if code == 0:
            break
        time.sleep(1.5)


def main():
    if len(sys.argv) < 2:
        sys.exit('Uso: portapapeles.py watch|capture|list|copy ID|delete ID|clear')
    op = sys.argv[1]
    root = base_dir()
    if op == 'watch':
        cmd_watch(root)
    elif op == 'capture':
        if cmd_capture(root):
            print('updated', flush=True)
    elif op == 'list':
        print(json.dumps(load_items(root), ensure_ascii=False))
    elif op == 'copy' and len(sys.argv) == 3:
        cmd_copy(root, sys.argv[2])
    elif op == 'delete' and len(sys.argv) == 3:
        cmd_delete(root, sys.argv[2])
    elif op == 'clear':
        cmd_clear(root)
    else:
        sys.exit('Operación no reconocida')


if __name__ == '__main__':
    try:
        main()
    except (OSError, RuntimeError, subprocess.SubprocessError) as err:
        print(str(err), file=sys.stderr)
        sys.exit(1)
