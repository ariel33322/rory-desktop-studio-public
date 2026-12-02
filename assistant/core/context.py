"""Selección del contexto que se envía al proveedor (control de tokens y de caché).

No se envía el historial completo. El contexto se organiza para que su PREFIJO sea estable entre mensajes, porque
los motores locales (llama.cpp) y los proveedores en la nube reutilizan el prefijo ya procesado; en este equipo
procesar un prefijo nuevo cuesta segundos.

  [sistema estable]  perfil + recuerdos fijados y preferencias + resumen de lo antiguo + fecha (día) + protocolo
  [historial]        ventana de mensajes recientes que solo avanza a saltos (histéresis), no en cada turno
  [último mensaje]   + nota breve: hora exacta y recuerdos relacionados con ese mensaje (lo único variable)
"""
import time

from . import behavior, persona

DAYS = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo']
MONTHS = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre',
          'noviembre', 'diciembre']
KIND_LABEL = {'recuerdo': 'Recuerdo', 'preferencia': 'Preferencia', 'proyecto': 'Proyecto'}
KEEP_AFTER_CUT = 0.55        # al avanzar la ventana se conserva este porcentaje del presupuesto


def tokens(text):
    """Estimación prudente para español (≈3,6 caracteres por token en tokenizadores BPE modernos)."""
    return int(len(text) / 3.6) + 4


def date_text(t=None):
    t = t or time.localtime()
    return f'{DAYS[t.tm_wday]} {t.tm_mday} de {MONTHS[t.tm_mon - 1]} de {t.tm_year}'


def now_text():
    t = time.localtime()
    return f'{date_text(t)}, {t.tm_hour:02d}:{t.tm_min:02d}'


def _content(m):
    """Texto tal como lo vio o lo produjo el modelo, para que el prefijo coincida byte a byte con el turno anterior
    (los modelos híbridos, como Qwen 3.5, solo reutilizan la caché si el prefijo es idéntico)."""
    c = m['content']
    meta = m.get('meta') or {}
    if m['role'] == 'user' and meta.get('note'):
        return f"{c}\n\n{meta['note']}"
    if m['role'] == 'assistant':
        if m['status'] == 'ok' and meta.get('raw'):
            return meta['raw']
        if m['status'] in ('stopped', 'interrupted') and c:
            c += ' […]'
    return c


def window(history, start_id, budget, max_messages):
    """Mensajes enviables desde `start_id`. Si exceden el presupuesto, la ventana avanza de golpe hasta ocupar
    KEEP_AFTER_CUT del presupuesto. Devuelve (mensajes, nuevo_start_id)."""
    usable = [m for m in history if m['status'] != 'error' and m['content'].strip()]
    if start_id:
        usable_w = [m for m in usable if m['id'] >= start_id]
    else:
        usable_w = usable
    cost = sum(tokens(_content(m)) for m in usable_w)
    if cost <= budget and len(usable_w) <= max_messages:
        return usable_w, start_id
    keep, used = [], 0
    target = budget * KEEP_AFTER_CUT
    for m in reversed(usable_w):
        t = tokens(_content(m))
        if keep and (used + t > target or len(keep) >= max_messages // 2):
            break
        keep.append(m)
        used += t
    keep.reverse()
    while len(keep) > 1 and keep[0]['role'] != 'user':     # la ventana empieza por un mensaje del usuario
        keep.pop(0)
    return keep, keep[0]['id']


def build(store, settings, prof, conv, history, kind, capture=True):
    """history: mensajes activos de la conversación (el último es el del usuario).
    Devuelve (messages, info). info['window_start'] debe persistirse en la conversación."""
    ctxs = settings['ai']['context']
    local = kind in ('local', 'mock')
    budget = ctxs['local_history_tokens'] if local else ctxs['cloud_history_tokens']
    mem_on = settings['memory']['enabled'] and conv.get('use_memory', True)
    capture = capture and mem_on and settings['memory']['capture'] != 'off'

    # ventana de historial con histéresis
    msgs_w, start = window(history, conv.get('window_start'), budget, ctxs['max_messages'])
    if msgs_w and tokens(_content(msgs_w[-1])) > budget:      # un único mensaje enorme: se recorta
        last = dict(msgs_w[-1])
        last['content'] = '…' + last['content'][-int(budget * 3.6):]
        msgs_w = msgs_w[:-1] + [last]
    first_id = msgs_w[0]['id'] if msgs_w else None
    dropped = [m for m in history if first_id is not None and m['id'] < first_id]

    # sistema estable. La parte que depende de datos cambiantes (recuerdos fijados/preferencias y resumen) se toma de
    # una «instantánea» por conversación que solo se renueva cuando la ventana avanza: así añadir un recuerdo no
    # invalida la caché. Lo nuevo desde la instantánea viaja en la nota del mensaje (que queda en el historial).
    snap = conv.get('snapshot')
    moved = start != conv.get('window_start')
    current = []
    if mem_on:
        current = store.q('SELECT * FROM memories WHERE enabled AND (pinned OR kind=\'preferencia\') '
                          'ORDER BY pinned DESC, id LIMIT ?', 6 if local else 12)
    if snap is None or moved:
        snap = {'mem': [m['id'] for m in current], 'summary': conv.get('summary'), 'noted': conv.get('summary')}
    snap_ids = set(snap['mem'])
    stable = [m for m in current if m['id'] in snap_ids]
    fresh = [m for m in current if m['id'] not in snap_ids]
    system = [persona.compose(prof, compact=local)]
    if stable:
        system.append('Lo que sabes del usuario (úsalo con naturalidad, sin enumerarlo):\n' +
                      '\n'.join(f"- {KIND_LABEL[m['kind']]}: {m['content']}" for m in stable))
    if dropped and snap.get('summary'):
        system.append('Resumen de la parte anterior de esta conversación:\n' + snap['summary'])
    system.append(f'Hoy es {date_text()}.')
    system.append(behavior.PROTOCOL + (behavior.PROTOCOL_MEMORY if capture else ''))

    # nota variable en el último mensaje del usuario (se guarda con él para que el prefijo siga idéntico)
    last_user = next((m['content'] for m in reversed(history) if m['role'] == 'user'), '')
    dynamic = []
    if mem_on:
        seen = {m['id'] for m in current}
        k = ctxs['memories_k'] if not local else max(2, ctxs['memories_k'] - 3)
        dynamic = [m for m in store.mem_relevant(last_user, k=k) if m['id'] not in seen][:k]
    last_meta = (msgs_w[-1].get('meta') or {}) if msgs_w and msgs_w[-1]['role'] == 'user' else {}
    if last_meta.get('note'):                                 # regenerar: misma nota que la primera vez
        note = last_meta['note']
    else:
        t = time.localtime()
        parts = [f'Hora: {t.tm_hour:02d}:{t.tm_min:02d}']
        if fresh:
            parts.append('Datos nuevos del usuario: ' + '; '.join(m['content'] for m in fresh))
        if dynamic:
            parts.append('Recuerdos relacionados: ' + '; '.join(m['content'] for m in dynamic))
        if dropped and conv.get('summary') and conv.get('summary') != snap.get('noted'):
            parts.append('Resumen de lo anterior: ' + conv['summary'])
            snap = {**snap, 'noted': conv['summary']}
        note = '(' + '. '.join(parts) + ')'
    stable = stable + fresh

    out = [{'role': 'system', 'content': '\n\n'.join(system)}]
    for i, m in enumerate(msgs_w):
        c = _content(m)
        if i == len(msgs_w) - 1 and m['role'] == 'user':
            c = f"{m['content']}\n\n{note}"
        out.append({'role': m['role'], 'content': c})
    used = sum(tokens(_content(m)) for m in msgs_w)
    info = {'history_messages': len(msgs_w), 'history_tokens': used, 'dropped': len(dropped),
            'memories': [m['id'] for m in stable + dynamic], 'summary': bool(dropped and snap.get('summary')),
            'system_tokens': tokens(out[0]['content']), 'budget': budget, 'window_start': start,
            'window_moved': moved, 'note': note, 'snapshot': snap}
    return out, info


def system_only(store, settings, prof, kind):
    """Prefijo estable para precargar la caché del motor local al abrir el chat."""
    conv = {'use_memory': True, 'window_start': None, 'summary': None}
    msgs, _ = build(store, settings, prof, conv, [{'id': 1, 'role': 'user', 'content': '.', 'status': 'ok'}], kind)
    return msgs[:1]


def summary_request(prev_summary, msgs):
    """Mensajes para resumir lo que ya no cabe en la ventana."""
    convo = '\n'.join(f"{'Usuario' if m['role'] == 'user' else 'Rory'}: {m['content'][:1200]}" for m in msgs)
    sys = ('Resume la conversación en español en un máximo de 8 viñetas breves: hechos, decisiones, peticiones '
           'pendientes y datos del usuario. Sin introducción ni etiquetas.')
    user = (f'Resumen previo:\n{prev_summary}\n\n' if prev_summary else '') + f'Conversación a resumir:\n{convo}'
    return [{'role': 'system', 'content': sys}, {'role': 'user', 'content': user}]
