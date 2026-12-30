"""Autorizaciones persistentes para enviar imágenes a un destino externo (proveedor + endpoint + modelo efectivo).

El identificador es el `id` de providers.image_destination (sha256 de proveedor, modelo, endpoint y vía): si cambia
cualquiera de ellos, el destino es otro y vuelve a pedirse autorización. Archivo privado (0600) en la configuración.
Independiente de la autorización para guardar información visual en la memoria permanente.
"""
import json
import os
import time

from . import attachments, paths

PATH = paths.CONFIG / 'vision-autorizaciones.json'


def load():
    try:
        d = json.loads(PATH.read_text())
        return {k: v for k, v in d.items() if attachments.SHA.fullmatch(k) and isinstance(v, dict)}
    except (OSError, ValueError, AttributeError):
        return {}


def _save(d):
    tmp = PATH.with_suffix('.tmp')
    tmp.write_text(json.dumps(d, ensure_ascii=False, indent=1))
    os.chmod(tmp, 0o600)
    tmp.replace(PATH)


def allowed(dest_id):
    return bool(dest_id) and dest_id in load()


def grant(dest):
    d = load()
    d[dest['id']] = {'label': dest['label'], 'granted': time.time()}
    _save(d)


def revoke(dest_id=None):
    d = load()
    n = len(d) if dest_id is None else int(dest_id in d)
    if dest_id is None:
        d = {}
    else:
        d.pop(dest_id, None)
    _save(d)
    return n


def listing():
    return [{'id': k, **v} for k, v in sorted(load().items(), key=lambda kv: kv[1].get('granted', 0))]
