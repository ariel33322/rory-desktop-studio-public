"""Almacenamiento local en SQLite (biblioteca estándar, un solo archivo, transacciones y FTS5 para buscar).

Capas de memoria:
  - historial completo  → tabla messages (todas las conversaciones, con variantes regeneradas)
  - contexto inmediato  → se calcula al vuelo (context.py), no se almacena
  - resumen             → conversations.summary (lo anterior a la ventana de contexto)
  - recuerdos           → memories.kind = 'recuerdo'
  - preferencias        → memories.kind = 'preferencia'
  - proyectos           → memories.kind = 'proyecto'
"""
import json
import os
import re
import sqlite3
import time

SCHEMA_VERSION = 1
KINDS = ('recuerdo', 'preferencia', 'proyecto')

SCHEMA = """
CREATE TABLE IF NOT EXISTS conversations(
  id INTEGER PRIMARY KEY, title TEXT NOT NULL, created REAL NOT NULL, updated REAL NOT NULL,
  summary TEXT, summary_upto INTEGER, use_memory INTEGER NOT NULL DEFAULT 1, title_auto INTEGER NOT NULL DEFAULT 1);
CREATE TABLE IF NOT EXISTS messages(
  id INTEGER PRIMARY KEY, conv_id INTEGER NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  role TEXT NOT NULL CHECK(role IN ('user','assistant')), content TEXT NOT NULL, created REAL NOT NULL,
  status TEXT NOT NULL DEFAULT 'ok' CHECK(status IN ('ok','streaming','stopped','error','interrupted')),
  meta TEXT NOT NULL DEFAULT '{}', active INTEGER NOT NULL DEFAULT 1, reply_to INTEGER);
CREATE INDEX IF NOT EXISTS messages_conv ON messages(conv_id, id);
CREATE TABLE IF NOT EXISTS memories(
  id INTEGER PRIMARY KEY, kind TEXT NOT NULL CHECK(kind IN ('recuerdo','preferencia','proyecto')),
  content TEXT NOT NULL, enabled INTEGER NOT NULL DEFAULT 1, pinned INTEGER NOT NULL DEFAULT 0,
  source TEXT NOT NULL DEFAULT 'usuario', conv_id INTEGER, created REAL NOT NULL, updated REAL NOT NULL,
  used_count INTEGER NOT NULL DEFAULT 0, last_used REAL);
CREATE VIRTUAL TABLE IF NOT EXISTS memories_fts USING fts5(content, content='memories', content_rowid='id',
  tokenize='unicode61 remove_diacritics 2');
CREATE TRIGGER IF NOT EXISTS memories_ai AFTER INSERT ON memories BEGIN
  INSERT INTO memories_fts(rowid, content) VALUES (new.id, new.content); END;
CREATE TRIGGER IF NOT EXISTS memories_ad AFTER DELETE ON memories BEGIN
  INSERT INTO memories_fts(memories_fts, rowid, content) VALUES ('delete', old.id, old.content); END;
CREATE TRIGGER IF NOT EXISTS memories_au AFTER UPDATE OF content ON memories BEGIN
  INSERT INTO memories_fts(memories_fts, rowid, content) VALUES ('delete', old.id, old.content);
  INSERT INTO memories_fts(rowid, content) VALUES (new.id, new.content); END;
CREATE VIRTUAL TABLE IF NOT EXISTS messages_fts USING fts5(content, content='messages', content_rowid='id',
  tokenize='unicode61 remove_diacritics 2');
CREATE TRIGGER IF NOT EXISTS messages_ai AFTER INSERT ON messages BEGIN
  INSERT INTO messages_fts(rowid, content) VALUES (new.id, new.content); END;
CREATE TRIGGER IF NOT EXISTS messages_ad AFTER DELETE ON messages BEGIN
  INSERT INTO messages_fts(messages_fts, rowid, content) VALUES ('delete', old.id, old.content); END;
CREATE TRIGGER IF NOT EXISTS messages_au AFTER UPDATE OF content ON messages BEGIN
  INSERT INTO messages_fts(messages_fts, rowid, content) VALUES ('delete', old.id, old.content);
  INSERT INTO messages_fts(rowid, content) VALUES (new.id, new.content); END;
CREATE TABLE IF NOT EXISTS msg_attachments(
  msg_id INTEGER NOT NULL REFERENCES messages(id) ON DELETE CASCADE, pos INTEGER NOT NULL, sha TEXT NOT NULL,
  PRIMARY KEY(msg_id, pos));
CREATE INDEX IF NOT EXISTS msg_attachments_sha ON msg_attachments(sha);
CREATE TABLE IF NOT EXISTS msg_documents(
  msg_id INTEGER NOT NULL REFERENCES messages(id) ON DELETE CASCADE, pos INTEGER NOT NULL, sha TEXT NOT NULL,
  PRIMARY KEY(msg_id, pos));
CREATE INDEX IF NOT EXISTS msg_documents_sha ON msg_documents(sha);
CREATE TABLE IF NOT EXISTS kv(key TEXT PRIMARY KEY, value TEXT NOT NULL);
"""

STOP = set('el la los las un una unos unas de del al a en y o u que qué es son ser estar está estoy me mi mis tu tus '
           'te se lo le les con por para como cómo pero muy ya no sí si su sus yo tú él ella eso esto esta este hay '
           'fue era más menos hola rory gracias favor puedes podrías quiero sabes dime algo'.split())


def fts_query(text, max_terms=8):
    """Convierte texto libre en una consulta FTS5 segura (OR de términos significativos)."""
    words = [w for w in re.findall(r'\w+', text.lower()) if len(w) > 2 and w not in STOP and not w.isdigit()]
    seen, terms = set(), []
    for w in words:
        if w not in seen:
            seen.add(w)
            terms.append('"' + w.replace('"', '') + '"*')
    return ' OR '.join(terms[:max_terms])


def row(r):
    d = dict(r)
    if 'meta' in d and isinstance(d['meta'], str):
        d['meta'] = json.loads(d['meta'] or '{}')
    for k in ('enabled', 'pinned', 'use_memory', 'active', 'title_auto'):
        if k in d:
            d[k] = bool(d[k])
    return d


class Store:
    def __init__(self, path):
        new = not os.path.exists(path)
        self.db = sqlite3.connect(path, isolation_level=None, check_same_thread=False)
        self.db.row_factory = sqlite3.Row
        self.db.execute('PRAGMA journal_mode=WAL')
        self.db.execute('PRAGMA synchronous=NORMAL')
        self.db.execute('PRAGMA foreign_keys=ON')
        self.db.executescript(SCHEMA)
        # Recupera referencias ausentes de mensajes confirmados por versiones anteriores.
        if not self.db.execute("SELECT 1 FROM kv WHERE key='attachment_ref_repair_v1'").fetchone():
            self.db.execute("""
                INSERT OR IGNORE INTO msg_attachments(msg_id, pos, sha)
                SELECT m.id, a.key,
                       json_extract(CASE a.type WHEN 'object' THEN a.value ELSE '{}' END, '$.sha')
                FROM messages m,
                     json_each(CASE WHEN json_valid(m.meta) THEN m.meta ELSE '{}' END, '$.attachments') a
                WHERE typeof(a.key) = 'integer' AND a.type = 'object'
                  AND length(json_extract(CASE a.type WHEN 'object' THEN a.value ELSE '{}' END, '$.sha')) = 64
            """)
            self.db.execute("INSERT OR IGNORE INTO kv VALUES ('attachment_ref_repair_v1', 'true')")
        if new:
            os.chmod(path, 0o600)
        cols = {r['name'] for r in self.db.execute('PRAGMA table_info(conversations)')}
        if 'window_start' not in cols:                     # migración: ventana de contexto con histéresis
            self.db.execute('ALTER TABLE conversations ADD COLUMN window_start INTEGER')
        self.db.execute("INSERT OR IGNORE INTO kv VALUES ('schema_version', ?)", (str(SCHEMA_VERSION),))
        # recuperación: respuestas que quedaron a medias por un cierre inesperado
        self.recovered = self.db.execute(
            "UPDATE messages SET status='interrupted' WHERE status='streaming'").rowcount

    def q(self, sql, *a):
        return [row(r) for r in self.db.execute(sql, a)]

    def one(self, sql, *a):
        r = self.db.execute(sql, a).fetchone()
        return row(r) if r else None

    # ── conversaciones ──────────────────────────────────────────────────
    def conv_create(self, title='Nueva conversación'):
        t = time.time()
        cid = self.db.execute('INSERT INTO conversations(title, created, updated) VALUES (?,?,?)', (title, t, t)).lastrowid
        return self.conv_get(cid)

    def conv_get(self, cid):
        return self.one('SELECT c.*, (SELECT COUNT(*) FROM messages m WHERE m.conv_id=c.id AND m.active) AS n '
                        'FROM conversations c WHERE c.id=?', cid)

    def conv_list(self, limit=200):
        return self.q('SELECT c.id, c.title, c.created, c.updated, c.use_memory, '
                      '(SELECT COUNT(*) FROM messages m WHERE m.conv_id=c.id AND m.active) AS n, '
                      "(SELECT substr(content,1,90) FROM messages m WHERE m.conv_id=c.id AND m.active ORDER BY id DESC LIMIT 1) AS preview "
                      'FROM conversations c ORDER BY updated DESC LIMIT ?', limit)

    def conv_rename(self, cid, title, auto=False):
        title = ' '.join(str(title).split())[:120] or 'Conversación'
        self.db.execute('UPDATE conversations SET title=?, title_auto=? WHERE id=?', (title, int(auto), cid))
        return self.conv_get(cid)

    def conv_set(self, cid, **kw):
        allowed = {'use_memory', 'summary', 'summary_upto', 'window_start'}
        for k, v in kw.items():
            if k in allowed:
                self.db.execute(f'UPDATE conversations SET {k}=? WHERE id=?', (v, cid))

    def conv_delete(self, cid):
        self.db.execute('DELETE FROM kv WHERE key=?', (f'ctx:{cid}',))
        return self.db.execute('DELETE FROM conversations WHERE id=?', (cid,)).rowcount > 0

    def conv_touch(self, cid):
        self.db.execute('UPDATE conversations SET updated=? WHERE id=?', (time.time(), cid))

    def search(self, text, limit=30):
        q = fts_query(text)
        if not q:
            return []
        return self.q('SELECT m.id, m.conv_id, c.title, snippet(messages_fts, 0, "«", "»", "…", 12) AS snippet '
                      'FROM messages_fts JOIN messages m ON m.id=messages_fts.rowid JOIN conversations c ON c.id=m.conv_id '
                      'WHERE messages_fts MATCH ? AND m.active ORDER BY rank LIMIT ?', q, limit)

    def elsewhere(self, cid, since, limit=40):
        """Lo último hablado en las otras conversaciones que comparten memoria."""
        return self.q('SELECT m.*, c.title FROM messages m JOIN conversations c ON c.id=m.conv_id WHERE m.conv_id!=? AND c.use_memory '
                      "AND m.active AND m.status='ok' AND m.created>? ORDER BY m.id DESC LIMIT ?", cid, since, limit)

    def elsewhere_about(self, cid, text, limit=12):
        """Lo hablado en esas conversaciones sobre lo que dice `text`, de cualquier fecha."""
        q = fts_query(text)
        return self.q('SELECT m.*, c.title FROM messages_fts JOIN messages m ON m.id=messages_fts.rowid JOIN conversations c ON c.id=m.conv_id '
                      "WHERE messages_fts MATCH ? AND m.conv_id!=? AND c.use_memory AND m.active AND m.status='ok' ORDER BY rank LIMIT ?",
                      q, cid, limit) if q else []

    # ── mensajes ────────────────────────────────────────────────────────
    def msg_add(self, cid, role, content, status='ok', meta=None, reply_to=None):
        self.db.execute('SAVEPOINT message_and_attachments')
        try:
            mid = self.db.execute('INSERT INTO messages(conv_id, role, content, created, status, meta, reply_to) VALUES (?,?,?,?,?,?,?)',
                                  (cid, role, content, time.time(), status, json.dumps(meta or {}, ensure_ascii=False), reply_to)).lastrowid
            for i, a in enumerate((meta or {}).get('attachments') or []):     # referencias: borrado en cascada y limpieza
                self.db.execute('INSERT INTO msg_attachments(msg_id, pos, sha) VALUES (?,?,?)', (mid, i, a['sha']))
            for i, doc in enumerate((meta or {}).get('documents') or []):
                self.db.execute('INSERT INTO msg_documents(msg_id, pos, sha) VALUES (?,?,?)', (mid, i, doc['sha']))
            self.conv_touch(cid)
        except BaseException:
            self.db.execute('ROLLBACK TO message_and_attachments')
            raise
        finally:
            self.db.execute('RELEASE message_and_attachments')
        return self.msg_get(mid)

    def refer(self, mid, items):
        """Imágenes que un mensaje usa además de sus adjuntos (las que comparte Rory): la limpieza las conserva."""
        self.db.execute('DELETE FROM msg_attachments WHERE msg_id=? AND pos>=100', (mid,))
        for i, a in enumerate(items):
            self.db.execute('INSERT OR REPLACE INTO msg_attachments(msg_id, pos, sha) VALUES (?,?,?)', (mid, 100 + i, a['sha']))

    def msg_get(self, mid):
        return self.one('SELECT * FROM messages WHERE id=?', mid)

    def msg_update(self, mid, content=None, status=None, meta=None):
        if content is not None:
            self.db.execute('UPDATE messages SET content=? WHERE id=?', (content, mid))
        if status is not None:
            self.db.execute('UPDATE messages SET status=? WHERE id=?', (status, mid))
        if meta is not None:
            self.db.execute('UPDATE messages SET meta=? WHERE id=?', (json.dumps(meta, ensure_ascii=False), mid))
        return self.msg_get(mid)

    def messages(self, cid, active_only=True):
        return self.q('SELECT * FROM messages WHERE conv_id=? ' + ('AND active ' if active_only else '') + 'ORDER BY id', cid)

    def deactivate(self, mid):
        self.db.execute('UPDATE messages SET active=0 WHERE id=?', (mid,))

    def variants(self, user_mid):
        return self.q("SELECT id, active, status, created FROM messages WHERE reply_to=? AND role='assistant' ORDER BY id", user_mid)

    def attachment_refs(self):
        return {r['sha'] for r in self.q('SELECT DISTINCT sha FROM msg_attachments')}

    def detach_document(self, message, sha):
        mid = message['id']
        meta = dict(message['meta'])
        meta['documents'] = [a for a in meta['documents'] if a['sha'] != sha]
        self.db.execute('SAVEPOINT detach_document')
        try:
            self.db.execute('DELETE FROM msg_documents WHERE msg_id=? AND sha=?', (mid, sha))
            result = self.msg_update(mid, meta=meta)
        except BaseException:
            self.db.execute('ROLLBACK TO detach_document')
            raise
        finally:
            self.db.execute('RELEASE detach_document')
        return result

    def document_refs(self):
        return {r['sha']: r['n'] for r in self.q('SELECT sha, count(*) AS n FROM msg_documents GROUP BY sha')}

    # ── memoria ─────────────────────────────────────────────────────────
    def mem_add(self, kind, content, source='usuario', conv_id=None, pinned=False, enabled=True):
        if kind not in KINDS:
            raise ValueError(f'tipo de memoria inválido: {kind}')
        content = ' '.join(str(content).split())
        if not 3 <= len(content) <= 600:
            raise ValueError('el recuerdo debe tener entre 3 y 600 caracteres')
        dup = self.one('SELECT id FROM memories WHERE lower(content)=lower(?) AND kind=?', content, kind)
        if dup:
            return self.mem_get(dup['id'])
        t = time.time()
        mid = self.db.execute('INSERT INTO memories(kind, content, enabled, pinned, source, conv_id, created, updated) '
                              'VALUES (?,?,?,?,?,?,?,?)', (kind, content, int(enabled), int(pinned), source, conv_id, t, t)).lastrowid
        return self.mem_get(mid)

    def mem_get(self, mid):
        return self.one('SELECT * FROM memories WHERE id=?', mid)

    def mem_list(self, kind=None, text=None, limit=500):
        if text:
            q = fts_query(text)
            if not q:
                return []
            return self.q('SELECT m.* FROM memories_fts JOIN memories m ON m.id=memories_fts.rowid '
                          'WHERE memories_fts MATCH ? ' + ('AND m.kind=? ' if kind else '') + 'ORDER BY rank LIMIT ?',
                          *([q, kind, limit] if kind else [q, limit]))
        return self.q('SELECT * FROM memories ' + ('WHERE kind=? ' if kind else '') + 'ORDER BY pinned DESC, updated DESC LIMIT ?',
                      *([kind, limit] if kind else [limit]))

    def mem_update(self, mid, **kw):
        cur = self.mem_get(mid)
        if not cur:
            raise KeyError(mid)
        sets = []
        vals = []
        if 'content' in kw:
            c = ' '.join(str(kw['content']).split())
            if not 3 <= len(c) <= 600:
                raise ValueError('el recuerdo debe tener entre 3 y 600 caracteres')
            sets.append('content=?'); vals.append(c)
        if 'kind' in kw:
            if kw['kind'] not in KINDS:
                raise ValueError('tipo inválido')
            sets.append('kind=?'); vals.append(kw['kind'])
        for k in ('enabled', 'pinned'):
            if k in kw:
                sets.append(f'{k}=?'); vals.append(int(bool(kw[k])))
        if sets:
            sets.append('updated=?'); vals.append(time.time())
            self.db.execute(f'UPDATE memories SET {", ".join(sets)} WHERE id=?', (*vals, mid))
        return self.mem_get(mid)

    def mem_delete(self, mid):
        return self.db.execute('DELETE FROM memories WHERE id=?', (mid,)).rowcount > 0

    def mem_relevant(self, text, k=6):
        """Recuerdos activos para el contexto: fijados + preferencias recientes + coincidencias con el mensaje."""
        out, seen = [], set()

        def add(rows):
            for r in rows:
                if r['id'] not in seen:
                    seen.add(r['id'])
                    out.append(r)
        add(self.q('SELECT * FROM memories WHERE enabled AND pinned ORDER BY updated DESC LIMIT 5'))
        q = fts_query(text or '')
        if q:
            add(self.q('SELECT m.* FROM memories_fts JOIN memories m ON m.id=memories_fts.rowid '
                       'WHERE memories_fts MATCH ? AND m.enabled ORDER BY rank LIMIT ?', q, k))
        add(self.q("SELECT * FROM memories WHERE enabled AND kind='preferencia' ORDER BY updated DESC LIMIT 3"))
        out = out[:k + 5]
        t = time.time()
        for r in out:
            self.db.execute('UPDATE memories SET used_count=used_count+1, last_used=? WHERE id=?', (t, r['id']))
        return out

    # ── valores sueltos ─────────────────────────────────────────────────
    def kv_get(self, key, default=None):
        r = self.one('SELECT value FROM kv WHERE key=?', key)
        return json.loads(r['value']) if r else default

    def kv_set(self, key, value):
        self.db.execute('INSERT INTO kv VALUES (?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value',
                        (key, json.dumps(value, ensure_ascii=False)))

    def stats(self):
        return {k: self.one(f'SELECT COUNT(*) AS n FROM {k}')['n'] for k in ('conversations', 'messages', 'memories')}
