"""Selección del contexto que se envía al proveedor (control de tokens y de caché).

No se envía el historial completo. El contexto se organiza para que su PREFIJO sea estable entre mensajes, porque
los motores locales (llama.cpp) y los proveedores en la nube reutilizan el prefijo ya procesado; en este equipo
procesar un prefijo nuevo cuesta segundos.

  [sistema estable]  perfil + recuerdos fijados y preferencias + resumen de lo antiguo + fecha (día) + protocolo
  [historial]        ventana de mensajes recientes que solo avanza a saltos (histéresis), no en cada turno
  [último mensaje]   + nota breve: hora exacta y recuerdos relacionados con ese mensaje (lo único variable)
"""
import time
from itertools import zip_longest

from . import attachments, behavior, documents, hands, persona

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


def _content(m, cloud=False):
    """Texto tal como lo vio o lo produjo el modelo, para que el prefijo coincida byte a byte con el turno anterior
    (los modelos híbridos, como Qwen 3.5, solo reutilizan la caché si el prefijo es idéntico).
    En la nube no hay esa caché y cada token cuenta: las notas de turnos pasados (hora, ánimo, avisos) no se reenvían."""
    c = m['content']
    meta = m.get('meta') or {}
    if m['role'] == 'user' and cloud:
        return c.strip() or '(mensaje sin texto)'
    if m['role'] == 'user' and meta.get('note'):
        return f"{c}\n\n{meta['note']}".strip()      # sin texto (solo imágenes): igual que en build
    if m['role'] == 'assistant':
        if cloud and meta.get('local_only'):
            return '(Respuesta hecha con archivos de la computadora: se queda en ella y aquí no se incluye)'
        if documents.derived(m):
            return '(Respuesta anterior sobre documentos guardada en el chat)'
        if m['status'] == 'ok' and meta.get('raw'):
            return meta['raw']
        if m['status'] in ('stopped', 'interrupted') and c:
            c += ' […]'
    return c


def atts(m):
    return (m.get('meta') or {}).get('attachments') or []


def n_img(n):
    return f'{n} imagen' if n == 1 else f'{n} imágenes'


def images_for(msgs_w, vision):
    """Decide qué imágenes viajan con cada mensaje. Las del último mensaje del usuario van siempre (si el modelo ve);
    de las anteriores, solo las `cap` más recientes. Las que no viajan se marcan con un texto honesto, nunca con una
    descripción inventada. Devuelve ({id: [imágenes]}, {id: marcador}, enviadas, omitidas)."""
    send, marks, sent, omitted = {}, {}, 0, 0
    ok = bool(vision and vision.get('ok'))
    cap = int((vision or {}).get('cap', 0))
    last_user = next((m['id'] for m in reversed(msgs_w) if m['role'] == 'user'), None)
    for m in reversed(msgs_w):
        a = atts(m)
        if not a:
            continue
        present = [x for x in a if attachments.exists(x)]
        notes = []
        if len(present) < len(a):
            notes.append(f'[{n_img(len(a) - len(present))} eliminada(s) del equipo]')
        if not ok:
            if present:
                notes.append(f'[El usuario adjuntó {n_img(len(present))}, pero este modelo no puede verlas]')
                omitted += len(present)
        elif m['id'] == last_user or sent + len(present) <= cap:
            if present:
                send[m['id']] = present
                sent += len(present)
        else:
            keep = max(0, cap - sent)
            if keep:
                send[m['id']] = present[-keep:]
                sent += keep
            if len(present) > keep:
                notes.append(f'[Aquí se compartieron {n_img(len(present) - keep)} que ya no se reenvían; ahora no puedes verlas]')
                omitted += len(present) - keep
        for i, image in enumerate(send.get(m['id'], []), 1):
            if image.get('video_seconds'):
                notes.append(f"[Imagen {i}: vídeo de {image['video_seconds']} s, seis muestras en orden "
                             "de izquierda a derecha y de arriba abajo. Puedes perder eventos breves. "
                             + (f"Lo que se oye, transcrito automáticamente (puede fallar): «{image['video_text']}»]" if image.get('video_text')
                                else 'No hay voz reconocible: no sabes qué suena.]'))
        if notes:
            marks[m['id']] = ' '.join(notes)
    return send, marks, sent, omitted


def window(history, start_id, budget, max_messages, cloud=False):
    """Mensajes enviables desde `start_id`. Si exceden el presupuesto, la ventana avanza de golpe hasta ocupar
    KEEP_AFTER_CUT del presupuesto. Devuelve (mensajes, nuevo_start_id)."""
    usable = [m for m in history if m['status'] != 'error' and (m['content'].strip() or atts(m) or documents.descriptors(m))]
    if start_id:
        usable_w = [m for m in usable if m['id'] >= start_id]
    else:
        usable_w = usable
    cost = sum(tokens(_content(m, cloud)) for m in usable_w)
    if cost <= budget and len(usable_w) <= max_messages:
        return usable_w, start_id
    keep, used = [], 0
    target = budget * KEEP_AFTER_CUT
    for m in reversed(usable_w):
        t = tokens(_content(m, cloud))
        if keep and (used + t > target or len(keep) >= max_messages // 2):
            break
        keep.append(m)
        used += t
    keep.reverse()
    while len(keep) > 1 and keep[0]['role'] != 'user':     # la ventana empieza por un mensaje del usuario
        keep.pop(0)
    return keep, keep[0]['id']


def other_talks(store, conv, text, seen, local):
    """Lo hablado con la misma persona en otras conversaciones (su chat, la voz, Armidel): lo reciente que aún no se le contó aquí y
    lo antiguo que venga al caso. Respeta «usar memoria» de cada conversación y deja fuera lo que lleve imágenes o documentos, que
    tienen su propio permiso. Devuelve (texto, ids contados)."""
    def ok(m):
        return m['id'] not in seen and m['content'].strip() and (local or not (m.get('meta') or {}).get('local_only')) and not (atts(m) or documents.descriptors(m) or documents.derived(m))

    room, n_new, n_old = (130, 4, 1) if local else (250, 4, 3)
    new = [m for m in store.elsewhere(conv['id'], time.time() - 3 * 86400) if ok(m)][:n_new]
    ids = {m['id'] for m in new}
    old = [m for m in store.elsewhere_about(conv['id'], text) if ok(m) and m['id'] not in ids][:n_old]
    kept = []
    for m in [x for pair in zip_longest(new, old) for x in pair if x]:      # lo reciente y lo que viene al caso, a partes iguales
        said = ' '.join(m['content'].split())
        t = time.localtime(m['created'])
        line = f"{t.tm_mday:02d}/{t.tm_mon:02d} {t.tm_hour:02d}:{t.tm_min:02d}, «{m['title'][:40]}», {'el usuario' if m['role'] == 'user' else 'tú'}: {said[:180]}{'…' if len(said) > 180 else ''}"
        if tokens(line) <= room:
            room -= tokens(line)
            kept.append((m['id'], line))
    kept.sort()
    return ('[De tus otras conversaciones con este mismo usuario; las recuerdas, menciónalas solo si vienen al caso:\n' +
            '\n'.join(x for _, x in kept) + ']' if kept else ''), [i for i, _ in kept]


def build(store, settings, prof, conv, history, kind, capture=True, mood=None, vision=None, act=False):
    """history: mensajes activos de la conversación (el último es el del usuario).
    vision (6.2-C.1): {'ok': ¿el modelo ve imágenes?, 'cap': imágenes anteriores que se reenvían}.
    mood (6.2-B, opcional): {'character': texto estable del temperamento, 'line': ánimo actual, 'openings': [...]}.
    Devuelve (messages, info). info['window_start'] debe persistirse en la conversación."""
    mood = mood or {}
    ctxs = settings['ai']['context']
    local = kind in ('local', 'mock')
    budget = ctxs['local_history_tokens'] if local else ctxs['cloud_history_tokens']
    mem_on = settings['memory']['enabled'] and conv.get('use_memory', True)
    capture = capture and mem_on and settings['memory']['capture'] != 'off'

    # ventana de historial con histéresis
    msgs_w, start = window(history, conv.get('window_start'), budget, ctxs['max_messages'], not local)
    if msgs_w and tokens(_content(msgs_w[-1], not local)) > budget:      # un único mensaje enorme: se recorta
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
    if not local:      # sin notas viejas, lo que sabe va siempre en el sistema y al día
        snap = {**snap, 'mem': [m['id'] for m in current], 'summary': conv.get('summary'), 'noted': conv.get('summary')}
    snap_ids = set(snap['mem'])
    stable = [m for m in current if m['id'] in snap_ids]
    fresh = [m for m in current if m['id'] not in snap_ids]
    system = [persona.compose(prof, compact=local, character=mood.get('character'))]
    if settings['hands']['enabled'] and not act:      # con `act`, el protocolo ya se lo explica
        system.append(persona.MANOS)
    if stable:
        system.append('Lo que sabes del usuario (úsalo con naturalidad, sin enumerarlo):\n' +
                      '\n'.join(f"- {KIND_LABEL[m['kind']]}: {m['content']}" for m in stable))
    if dropped and snap.get('summary'):
        system.append('Resumen de la parte anterior de esta conversación:\n' + snap['summary'])
    system.append(f'Hoy es {date_text()}.')
    system.append(behavior.PROTOCOL + (behavior.PROTOCOL_MEMORY if capture else '') + (behavior.PROTOCOL_HANDS if act else ''))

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
        if mood.get('line'):
            parts.append(mood['line'].rstrip('.'))
        if mood.get('openings'):
            parts.append('No empieces igual que tus últimas respuestas (' + '; '.join(f'«{o}…»' for o in mood['openings']) + ')')
        note = '(' + '. '.join(parts) + ')'
        if mem_on and conv.get('id'):
            said, ids = other_talks(store, conv, last_user, set(snap.get('others', ())) if local else set(), local)
            if said:
                note += '\n' + said
                snap = {**snap, 'others': (snap.get('others', []) + [x for x in ids if x not in snap.get('others', [])])[-200:]}
        if act:
            note += '\n' + persona.CON_MANOS
        elif settings['hands']['enabled'] and (kind == 'local' or hands.touchy(msgs_w)):      # el local presume de más: se le recuerda siempre
            note += '\n' + persona.SIN_MANOS
    stable = stable + fresh

    send_img, marks, n_sent, n_omitted = images_for(msgs_w, vision)
    out = [{'role': 'system', 'content': '\n\n'.join(system)}]
    for i, m in enumerate(msgs_w):
        c = _content(m, not local)
        if i == len(msgs_w) - 1 and m['role'] == 'user':
            c = f"{m['content']}\n\n{note}".strip()
        if m['id'] in marks:
            c = f"{c}\n\n{marks[m['id']]}".strip()
        if len(out) == 1 and m['role'] == 'assistant':          # conversación iniciada por Rory (6.2-C)
            out.append({'role': 'user', 'content': '(Rory inicia la conversación)'})
        if m['role'] == 'assistant' and out[-1]['role'] == 'assistant':   # dos de Rory seguidos (iniciativa): se unen
            out[-1] = {'role': m['role'], 'content': out[-1]['content'] + '\n\n' + c}
        else:
            out.append({'role': m['role'], 'content': c})
            if send_img.get(m['id']):
                out[-1]['images'] = send_img[m['id']]
    used = sum(tokens(_content(m, not local)) for m in msgs_w)
    info = {'history_messages': len(msgs_w), 'history_tokens': used, 'dropped': len(dropped),
            'memories': [m['id'] for m in stable + dynamic], 'summary': bool(dropped and snap.get('summary')),
            'system_tokens': tokens(out[0]['content']), 'budget': budget, 'window_start': start,
            'window_moved': moved, 'note': note, 'images': n_sent, 'images_omitted': n_omitted, 'snapshot': snap, 'mood_tokens': tokens(mood.get('line') or '') if mood else 0}
    return out, info


def system_only(store, settings, prof, kind, character=None, act=False):
    """Prefijo estable para precargar la caché del motor local al abrir el chat (mismo carácter que en build)."""
    conv = {'use_memory': True, 'window_start': None, 'summary': None}
    msgs, _ = build(store, settings, prof, conv, [{'id': 1, 'role': 'user', 'content': '.', 'status': 'ok'}], kind,
                    mood={'character': character}, act=act)
    return msgs[:1]


def summary_request(prev_summary, msgs):
    """Mensajes para resumir lo que ya no cabe en la ventana."""
    convo = '\n'.join(f"{'Usuario' if m['role'] == 'user' else 'Rory'}: {m['content'][:1200]}"
                      + (f' [compartió {n_img(len(atts(m)))}]' if atts(m) else '') for m in msgs)
    sys = ('Resume la conversación en español latinoamericano (sin «vosotros») en un máximo de 8 viñetas breves: hechos, decisiones, peticiones '
           'pendientes y datos del usuario. Sin introducción ni etiquetas.')
    user = (f'Resumen previo:\n{prev_summary}\n\n' if prev_summary else '') + f'Conversación a resumir:\n{convo}'
    return [{'role': 'system', 'content': sys}, {'role': 'user', 'content': user}]
