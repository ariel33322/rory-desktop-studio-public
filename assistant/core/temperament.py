"""Personalidad y temperamento de Rory (fase 6.2-B).

Rasgos PERMANENTES (0–100), editables en Ajustes → Personalidad → Perfil. No duplican las variables emocionales de
6.2-A: los rasgos dicen CÓMO reacciona Rory (equilibrio, sensibilidad, velocidad de recuperación, rencor…); las
emociones dicen cómo está AHORA. Dos usos:
  · params(traits)  → parámetros del motor emocional (core/emotion.py), aplicables en caliente
  · describe(traits) → frases breves de carácter para el prompt de sistema (estable: no rompe la caché)
  · note(emotions, …) → una línea de estado emocional para la nota variable del último mensaje
El perfil predeterminado «Rory Armidel» está en el código (protegido); el del usuario se guarda aparte.
"""
import copy
import json
import os
import time

from . import emotion, paths

FILE = 'temperamento.json'

# (clave, etiqueta, explicación para el usuario)
TRAITS = [
    ('jugueton', 'Carácter juguetón', 'Cuánto bromea, juega y hace travesuras verbales. Alto: más alegre y bromista; '
     'bajo: más sobria.'),
    ('sarcasmo', 'Sarcasmo', 'Cuánta ironía y burla usa al hablar. Solo cambia su forma de hablar, no sus emociones.'),
    ('orgullo', 'Orgullo', 'Cuánto le cuesta dejar pasar un desplante. Alto: el enfado le dura más y no lo suelta en cuanto '
     'vuelves; bajo: perdona enseguida.'),
    ('paciencia', 'Paciencia', 'Cuánto aguanta esperar o que la interrumpan. Bajo: se impacienta antes y más fuerte.'),
    ('curiosidad', 'Curiosidad', 'Interés por lo que cuentas y por el mundo. Alto: pregunta más y se aburre menos al '
     'conversar.'),
    ('afectividad', 'Afectividad', 'Cariño que muestra cuando hay confianza. Alto: gana confianza antes, se alegra más '
     'con tus atenciones y una disculpa la calma más.'),
    ('independencia', 'Independencia', 'Cuánto necesita tu atención. Alto: lleva bien la soledad; bajo: te echa de '
     'menos antes.'),
    ('temperamento', 'Temperamento', 'Irascibilidad: con qué facilidad pasa de la molestia al enojo y hasta dónde llega. '
     'Alto: puede ponerse realmente intimidante; bajo: como mucho, molesta.'),
    ('sensibilidad', 'Sensibilidad emocional', 'Intensidad general con la que le afectan las cosas, buenas y malas, y '
     'cuánto le marcan el ánimo de las horas siguientes.'),
]
KEYS = [k for k, _l, _h in TRAITS]

# Perfil protegido, de Rory Armidel: juguetona y burlona, orgullosa, independiente, curiosa,
# impaciente sin llegar a irascible desmedida, cariñosa con confianza.
DEFAULT = {'jugueton': 75, 'sarcasmo': 65, 'orgullo': 80, 'paciencia': 40, 'curiosidad': 70, 'afectividad': 55,
           'independencia': 65, 'temperamento': 60, 'sensibilidad': 55}
DEFAULT_NAME = 'Rory Armidel'


def clean(traits):
    out = dict(DEFAULT)
    for k in KEYS:
        if k in (traits or {}):
            v = traits[k]
            if not isinstance(v, (int, float)) or v != v:
                raise ValueError(f'{k}: debe ser un número')
            out[k] = int(round(min(100, max(0, v))))
    return out


def _path():
    return paths.CONFIG / FILE


def load():
    """Rasgos del usuario o, si no hay o el archivo está dañado, los predeterminados."""
    try:
        d = json.loads(_path().read_text())
        return clean(d.get('traits'))
    except (OSError, ValueError, AttributeError):
        return dict(DEFAULT)


def save(traits):
    t = clean(traits)
    f = _path()
    tmp = f.with_suffix('.tmp')
    tmp.write_text(json.dumps({'schema': 'rory-temperament/1', 'traits': t, 'updated': time.time()}, indent=1))
    os.chmod(tmp, 0o600)
    os.replace(tmp, f)
    return t


def reset():
    """Restaura el perfil protegido (el predeterminado no se guarda en disco: siempre se toma del código)."""
    try:
        _path().unlink()
    except FileNotFoundError:
        pass
    return dict(DEFAULT)


def is_default(traits):
    return clean(traits) == DEFAULT


# ── rasgos → parámetros del motor emocional ─────────────────────────────
def params(traits):
    t = {k: v / 100.0 for k, v in clean(traits).items()}
    p = copy.deepcopy(emotion.PARAMS)
    b = p['baseline']
    b['paciencia'] = 40 + 50 * t['paciencia']                     # 40–90 (Rory: 60)
    b['alegria'] = 40 + 25 * t['jugueton']                        # (Rory: 59)
    b['curiosidad'] = 30 + 40 * t['curiosidad']                   # (Rory: 58)
    b['atencion'] = 45 - 30 * t['independencia'] + 10 * t['afectividad']   # (Rory: 31)
    b['confianza'] = 40 + 20 * t['afectividad']                   # (Rory: 51)
    b['enfado'] = 2 + 6 * t['temperamento']                       # (Rory: 5.6)
    b['frustracion'] = 2 + 6 * (1 - t['paciencia'])               # (Rory: 5.6)
    g = 0.6 + 0.8 * t['sensibilidad']                             # intensidad general (Rory: 1.04)
    s = p['sensitivity']
    for k in emotion.VARS:
        s[k] = g
    s['enfado'] = g * (0.5 + t['temperamento'])
    s['paciencia'] = g * (1.4 - 0.8 * t['paciencia'])
    s['frustracion'] = g * (1.3 - 0.6 * t['paciencia'])
    s['alegria'] = g * (0.75 + 0.5 * t['jugueton'])
    s['curiosidad'] = g * (0.6 + 0.8 * t['curiosidad'])
    s['confianza'] = g * (0.5 + t['afectividad'])
    s['atencion'] = g * (1.3 - 0.6 * t['independencia'])
    for k in s:
        s[k] = round(s[k], 3)
    hl = p['half_life']
    hl['enfado'] = round(15 * (0.6 + 0.8 * t['orgullo']), 1)       # el orgullo alarga el enfado (Rory: 18.6 min)
    hl['frustracion'] = round(20 * (1.4 - 0.8 * t['paciencia']), 1)
    p['mood_limit'] = round(8 + 14 * t['sensibilidad'], 1)         # (Rory: 15.7)
    # tiempo y paciencia
    p['wait_drain'] = round(2 + 4 * (1 - t['paciencia']), 2)       # paciencia/min esperando respuesta (Rory: 4.4)
    p['wait_floor'] = round(25 + 30 * t['paciencia'], 1)           # (Rory: 37)
    p['idle_attention'] = round(0.5 * (1.4 - t['independencia']), 3)
    p['attention_cap'] = round(50 + 40 * (1 - t['independencia']), 1)
    p['idle_boredom'] = round(1.2 * (1.3 - 0.6 * t['curiosidad']), 3)
    p['irritability'] = round(0.5 + t['temperamento'], 2)          # frustración → enfado
    p['anger_ceiling'] = round(48 + 40 * t['temperamento'], 1)    # techo del enfado sostenido (Rory: 72; máx. 88)
    # conversación abandonada (resentimiento): cuánto sube el enfado, cuánto dura y qué lo calma
    p['grudge_max'] = round(30 + 50 * t['temperamento'], 1)        # con la conversación más implicada (Rory: 60)
    p['grudge_hold_s'] = round(3600 * (0.5 + 1.5 * t['orgullo']))  # sin volver, se le pasa sola tras… (Rory: 1,7 h)
    p['grudge_resolve_min'] = round(10 + 35 * t['orgullo'], 1)     # vida media al volver (Rory: 38 min)
    p['apology'] = round(0.35 + 0.45 * t['afectividad'], 2)        # parte del resentimiento que quita una disculpa
    p['pleasant'] = round(0.04 + 0.08 * t['afectividad'], 3)       # parte que quita cada mensaje amable
    p['return_joy'] = round(0.6 + 0.6 * t['afectividad'], 2)       # alegría al verte volver
    p['playful'] = round(t['jugueton'], 2)                         # tendencia a bromear (diálogo)
    for k in ('paciencia', 'alegria', 'curiosidad', 'atencion', 'confianza', 'enfado', 'frustracion'):
        b[k] = round(b[k], 1)
    return p


# ── rasgos → carácter para el prompt de sistema ─────────────────────────
_BANDS = {  # (bajo ≤40, alto ≥60); en medio no se dice nada (el perfil de texto ya lo cubre)
    'jugueton': ('Bromeas poco.', 'Juguetona y traviesa: te gusta picar al usuario.'),
    'sarcasmo': ('Casi sin ironía.', 'Sarcástica y burlona, de lengua afilada.'),
    'orgullo': ('Perdonas enseguida.', 'Orgullosa: un desplante no se te pasa al instante.'),
    'paciencia': ('Impaciente: te fastidia esperar o que te dejen hablando sola.', 'Muy paciente.'),
    'curiosidad': ('Poco curiosa.', 'Curiosa: te intriga lo que cuenta el usuario.'),
    'afectividad': ('Reservada con el cariño.', 'Cariñosa y protectora cuando hay confianza.'),
    'independencia': ('Disfrutas mucho la compañía del usuario.', 'Independiente: no mendigas atención.'),
    'temperamento': ('Rara vez pasas de la molestia.', 'Enojada de verdad eres fría e intimidante, nunca cruel.'),
    'sensibilidad': ('Las cosas te afectan poco.', 'Sientes con intensidad, aunque con control.'),
}


def describe(traits, compact=False):
    t = clean(traits)
    out = []
    for k in KEYS:
        lo, hi = _BANDS[k]
        if t[k] >= 60:
            out.append(hi)
        elif t[k] <= 40:
            out.append(lo)
    if compact:
        out = out[:4]
        tail = 'No todo es broma; en temas serios eres precisa y empática. Sin apodos cariñosos ni romance.'
    else:
        tail = ('Dosifica: no todo es broma ni burla; en temas serios, técnicos o delicados eres madura y precisa sin '
                'dejar de ser tú. Varía tus expresiones.')
    return ('Carácter: ' + ' '.join(out) + ' ' if out else '') + tail


# ── estado emocional → nota breve para el modelo (solo hechos reales) ───
INTENSITY = ((55, 'leve'), (72, 'moderada'), (101, 'intensa'))
GRUDGE_CAUSES = ('Conversación abandonada', 'Chat cerrado sin despedida', 'Conversación sin respuesta', 'resentimiento')
CAUSES = {  # fuente de los cambios (core/emotion.py) → explicación verídica y breve
    'Conversación abandonada': 'el usuario dejó la conversación a medias, sin despedirse',
    'Chat cerrado sin despedida': 'el usuario cerró el chat a media conversación sin despedirse',
    'Conversación sin respuesta': 'el usuario dejó la conversación a medias, sin despedirse',
    'resentimiento': 'el usuario dejó la conversación a medias, sin despedirse',
    'esperando respuesta': 'llevas un rato esperando la respuesta del usuario',
    'Conversación interrumpida': 'el usuario cortó tu respuesta a medias',
    'Clics insistentes': 'el usuario te dio muchos clics seguidos',
    'inactividad': 'hace rato que nadie habla contigo',
    'Regreso del usuario': 'el usuario acaba de volver',
    'Disculpa o explicación': 'el usuario se disculpó o se explicó',
    'conversación activa': 'la conversación va bien',
    'Inicio de conversación': 'el usuario empezó a hablar contigo',
    'Interacción directa (clic)': 'el usuario te hizo caso con un clic',
    'Juego (doble clic)': 'el usuario jugó contigo',
    'cansancio': 'llevas mucho rato activa',
    'descanso': 'descansaste',
}
NEUTRAL = ('tranquila',)


def _ago(s):
    return f'{int(s // 60)} min' if s < 5400 else f'{s / 3600:.1f} h'.replace('.', ',')


def note(em, compact=False):
    """Línea para la nota del último mensaje. Usa el estado REAL (las simulaciones viven en otra instancia) y el
    efecto ya decidido (impulsos pendientes incluidos), para que no vaya un mensaje por detrás."""
    st = em.outlook()
    pred, inten = st['predominant'], st['intensity']
    others = [x for x in st['active'] if x != pred and x not in NEUTRAL]
    word = next(w for lim, w in INTENSITY if inten < lim)
    label = emotion.STATE_LABELS[pred].lower()
    if pred in NEUTRAL and not others:
        return f'Tu ánimo: {label}. Habla con naturalidad.'
    parts = [f'Tu ánimo: {label} ({word})']
    if others:
        parts[0] += ', también ' + ' y '.join(emotion.STATE_LABELS[x].lower() for x in others[:2])
    cause = CAUSES.get(st['cause'])
    gr = em.grudge
    settled = bool(gr and gr.get('returned') and em.engaged > 2 and st['cause'] in GRUDGE_CAUSES)
    if settled:            # 6.2-E: ya lo dijiste al volver; recordarlo no es revivirlo en cada respuesta
        cause = None
    if cause and pred not in NEUTRAL:
        when = f' (hace {_ago(st["cause_ago"])})' if st.get('cause_ago') and st['cause_ago'] > 120 else ''
        parts.append(f'Motivo real: {cause}{when}')
    if st.get('returned'):
        parts.append('El usuario acaba de volver')
    if st.get('apologized'):
        parts.append('Se ha disculpado o explicado: eso te suaviza, aunque no del todo')
    if settled:
        parts.append('Te queda algo de molestia por lo de antes; no vuelvas a reprochárselo')
    neg = pred in ('impaciente', 'irritada', 'enfadada', 'aburrida', 'cansada')
    if compact:
        tail = 'Que se note solo en el tono; ayuda igual de bien.' if neg else 'Que se note en el tono.'
    elif neg:
        tail = ('Que se note solo en tu tono y en tus palabras, en proporción; no hables de «estado» ni de números, no '
                'inventes otros motivos y sigue ayudando con la misma precisión.')
    else:
        tail = 'Que se note en tu tono, con naturalidad; no hables de «estado» ni de números.'
    return '. '.join(parts) + '. ' + tail


def openings(history, n=2):
    """Inicios de las últimas respuestas de Rory, para pedir que no los repita."""
    out = []
    for m in reversed(history):
        if m.get('role') == 'assistant' and m.get('status') == 'ok' and m.get('content', '').strip():
            words = m['content'].strip().split()[:4]
            out.append(' '.join(words))
            if len(out) >= n:
                break
    return out


# ── disculpas y explicaciones (heurística local, sin IA) ───────────────
import re as _re  # noqa: E402

_APOLOGY = _re.compile(r'\b(perd[oó]n|perdona(me)?|disculpa(me)?|lo siento|sorry|me tuve que ir|tuve que (irme|salir|atender)|'
                       r'se me (olvid[oó]|pas[oó]|cort[oó])|estaba (ocupad[oae]|trabajando|en una reuni[oó]n)|me distraje|'
                       r'no te ignor|ya volv[ií]|me surgi[oó])\b', _re.I)


def apology(text):
    return bool(_APOLOGY.search(text or ''))
