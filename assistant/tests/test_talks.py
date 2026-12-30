#!/usr/bin/env python3
"""Rory recuerda lo hablado en sus otras conversaciones. Sin red ni núcleo."""
import os
import sys
import tempfile
import time
from pathlib import Path

os.environ.update(RORY_HOME=tempfile.mkdtemp(prefix='rory-charlas-'), RORY_SECRETS_BACKEND='file')
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from core import config, context, paths, persona, store  # noqa: E402

paths.ensure()
s = store.Store(Path(os.environ['RORY_HOME']) / 'p.db')
cfg = config.Settings()
a, b, c = (s.conv_create(t) for t in ('Escritorio', 'Armidel', 'Privada'))
bad = []


def check(name, cond, detail=''):
    print(('  ok   ' if cond else '  FALLA ') + name + ('' if cond else f' — {detail}'))
    if not cond:
        bad.append(name)


def turn(conv, text, kind='cloud', snap=None):
    s.msg_add(conv['id'], 'user', text)
    msgs, info = context.build(s, cfg, persona.load('rory'), dict(s.conv_get(conv['id']), snapshot=snap), s.messages(conv['id']), kind)
    return msgs[-1]['content'], info


old = s.msg_add(a['id'], 'user', 'Mi gata se llama Obsidiana y nació en Oaxaca')
s.db.execute('UPDATE messages SET created=? WHERE id=?', (time.time() - 90 * 86400, old['id']))
s.msg_add(a['id'], 'user', 'Mañana tengo examen de cálculo')
s.msg_add(a['id'], 'assistant', 'Entonces deja de distraerte conmigo.')
s.msg_add(c['id'], 'user', 'Esto es secreto: zanahoria')
s.conv_set(c['id'], use_memory=0)
doc = s.msg_add(a['id'], 'user', 'lee mi contrato confidencial', meta={'documents': [{'sha': 'x' * 64, 'name': 'c.pdf'}]})

n, i = turn(b, 'hola', 'local')
check('sabe lo reciente de otra', 'examen de cálculo' in n and 'tú: Entonces' in n, n)
check('no la conversación sin memoria', 'zanahoria' not in n, n)
check('no lo que lleva documentos', 'contrato' not in n, n)
check('lo antiguo solo si viene al caso', 'Obsidiana' not in n, n)
n, i = turn(b, '¿cómo se llama mi gata?', 'local', snap=i['snapshot'])
check('lo antiguo que viene al caso', 'Obsidiana' in n, n)
check('no repite lo ya contado', 'examen' not in n, n)
s.msg_add(b['id'], 'assistant', 'Obsidiana, claro.')
check('y al revés', 'Obsidiana, claro' in turn(a, 'qué tal')[0])
check('la conversación sin memoria no recibe nada', 'cálculo' not in turn(c, 'hola examen')[0])
for k in range(30):
    s.msg_add(a['id'], 'user', f'relleno {k} ' + 'palabra ' * 60)
for kind, top in (('cloud', 620), ('local', 260)):
    n, _ = turn(b, 'sigue', kind)
    check(f'cabe en su sitio ({kind}, {context.tokens(n)})', context.tokens(n) < top)
s.conv_set(b['id'], window_start=None)
big = s.conv_create('Larga')
s.conv_set(big['id'], summary='Hablaron de música.')
top = 0
for k in range(120):
    n, i = turn(big, f'mensaje {k} ' + 'hola ' * 12, snap=s.kv_get('x'))
    s.kv_set('x', i['snapshot'])
    s.conv_set(big['id'], window_start=i['window_start'])
    u = s.messages(big['id'])[-1]
    s.msg_update(u['id'], meta={'note': i['note']})
    s.msg_add(big['id'], 'assistant', 'respuesta ' * 15)
    top = max(top, i['history_tokens'])
    msgs, _ = context.build(s, cfg, persona.load('rory'), dict(s.conv_get(big['id']), snapshot=s.kv_get('x')), s.messages(big['id'])[:-1], 'cloud')
check(f'el historial no crece ({top})', top <= 1400, top)
check('las notas viejas no se reenvían a la nube', sum('(Hora:' in m['content'] for m in msgs) == 1)
check('el resumen sí', 'Hablaron de música' in msgs[0]['content'])
msgs, _ = context.build(s, cfg, persona.load('rory'), dict(s.conv_get(big['id']), snapshot=s.kv_get('x')), s.messages(big['id'])[:-1], 'local')
check('en local se conservan, por su caché', sum('(Hora:' in m['content'] for m in msgs) > 1)
print('PASA' if not bad else f'FALLAN {bad}')
sys.exit(bool(bad))
