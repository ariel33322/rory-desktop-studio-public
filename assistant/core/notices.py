"""Avisos de Rory para el escritorio: mensajes que Rory escribió por iniciativa propia.

Registro local (estado privado, nunca en el repositorio público del escritorio). Cada aviso corresponde a UN mensaje
del chat (id del mensaje = id del aviso: sin duplicados). «Leído» se sincroniza con el chat: se marca al ver esa
conversación en el chat, al escribir en ella o desde el apartado del escritorio.
"""
import json
import os
import time
from pathlib import Path

MAX = 60                     # avisos conservados (historial desplegable)
PREVIEW = 280                # caracteres del texto guardados para la vista previa


class Notices:
    def __init__(self, path=None, clock=time.time):
        self.path = Path(path) if path else None
        self.clock = clock
        self.items = []          # más reciente al final
        self.load()

    # ── persistencia ────────────────────────────────────────────────────
    def load(self):
        if not self.path or not self.path.exists():
            return
        try:
            d = json.loads(self.path.read_text())
            self.items = [i for i in d.get('items', []) if isinstance(i, dict) and 'id' in i][-MAX:]
        except (OSError, ValueError):
            self.items = []

    def save(self):
        if not self.path:
            return
        self.path.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.path.with_suffix('.tmp')
        tmp.write_text(json.dumps({'schema': 'rory-notices/1', 'items': self.items}, ensure_ascii=False))
        os.replace(tmp, self.path)

    # ── operaciones ─────────────────────────────────────────────────────
    def add(self, msg_id, conv, text, kind='', label=''):
        """Registra un mensaje por iniciativa propia. Devuelve el aviso, o None si ya existía (sin duplicados)."""
        if any(i['id'] == msg_id for i in self.items):
            return None
        item = {'id': int(msg_id), 'conv': int(conv), 'text': ' '.join(str(text).split())[:PREVIEW],
                'kind': kind, 'label': label, 't': round(self.clock(), 1), 'read': False}
        self.items.append(item)
        del self.items[:-MAX]
        self.save()
        return item

    def mark_read(self, conv=None, ids=None):
        """Marca leídos los de una conversación, unos ids concretos o (sin nada) todos. Devuelve cuántos cambió."""
        n = 0
        for i in self.items:
            if not i['read'] and (conv is None or i['conv'] == conv) and (ids is None or i['id'] in ids):
                i['read'] = True
                n += 1
        if n:
            self.save()
        return n

    def forget(self, msg_id):
        """El mensaje desapareció del chat (borrado o cancelado): su aviso también."""
        before = len(self.items)
        self.items = [i for i in self.items if i['id'] != msg_id]
        if len(self.items) != before:
            self.save()

    def get(self, msg_id):
        return next((i for i in self.items if i['id'] == msg_id), None)

    def unread(self):
        return sum(1 for i in self.items if not i['read'])

    def summary(self, limit=20, content=True):
        items = self.items[-limit:][::-1]
        if not content:
            items = [dict(i, text='') for i in items]
        return {'unread': self.unread(), 'last': items[0] if items else None, 'history': items, 'now': round(self.clock(), 1)}
