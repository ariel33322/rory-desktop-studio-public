"""Separación texto/comportamiento y director del avatar.

El modelo termina su respuesta con una etiqueta:
    <rory>{"emocion": "alegria", "intensidad": 0.5, "gesto": "ninguno"}</rory>
El filtro de streaming la oculta del texto visible; `parse_tag` la valida contra listas cerradas. Si falta o es
incorrecta → comportamiento neutral (nunca se envía al avatar nada fuera de la lista blanca).
"""
import asyncio
import json
import re
import time
import unicodedata

EMOTIONS = ('neutral', 'alegria', 'curiosidad', 'molestia', 'sorpresa', 'tristeza', 'pensativa')
GESTURES = ('ninguno', 'asentir', 'negar', 'reir', 'saludar', 'despedirse')
SYNONYMS = {
    'feliz': 'alegria', 'contenta': 'alegria', 'contento': 'alegria', 'happy': 'alegria', 'joy': 'alegria', 'diversion': 'alegria',
    'curiosa': 'curiosidad', 'curioso': 'curiosidad', 'interes': 'curiosidad', 'curious': 'curiosidad',
    'enfado': 'molestia', 'enojo': 'molestia', 'molesta': 'molestia', 'irritacion': 'molestia', 'fastidio': 'molestia', 'annoyed': 'molestia',
    'sorprendida': 'sorpresa', 'asombro': 'sorpresa', 'surprise': 'sorpresa',
    'triste': 'tristeza', 'sad': 'tristeza', 'pena': 'tristeza',
    'pensativo': 'pensativa', 'reflexiva': 'pensativa', 'thinking': 'pensativa', 'calma': 'neutral', 'tranquila': 'neutral',
    'asiente': 'asentir', 'nod': 'asentir', 'niega': 'negar', 'shake': 'negar', 'risa': 'reir', 'reirse': 'reir', 'laugh': 'reir',
    'saludo': 'saludar', 'wave': 'saludar', 'despedida': 'despedirse', 'goodbye': 'despedirse', 'ninguna': 'ninguno', 'none': 'ninguno',
}

PROTOCOL = ('Al terminar cada respuesta añade, en una línea aparte, una etiqueta con tu estado de ánimo, por ejemplo:\n'
            '<rory>{"emocion":"alegria","intensidad":0.5,"gesto":"ninguno"}</rory>\n'
            'emocion: neutral, alegria, curiosidad, molestia, sorpresa, tristeza o pensativa. '
            'gesto: exactamente una de estas palabras: ninguno, asentir, negar, reir, saludar, despedirse '
            '(casi siempre ninguno; saludar solo si el usuario saluda, despedirse solo si se despide). '
            'intensidad: de 0 a 1. La etiqueta no se muestra al usuario.')
# Solo con cerebro en la nube: pide a sus manos (core/hands.py) lo que las reglas no entendieron, en la misma respuesta.
PROTOCOL_HANDS = (' Tus manos: cuando el usuario te pida algo en la computadora, lo sugiera o acepte lo que propusiste, añade a la etiqueta "hacer" con 1 a 3 '
                  'órdenes "acción: valor". Acciones: abrir (programa o sitio conocido), cerrar (programa), ir (a una ventana), buscar (en la web), imagenes (buscar imágenes o memes), '
                  'youtube (abre ese video o canción a la vista), musica (suena sin ventana), pausa, seguir, siguiente, anterior, callar, volumen (0 a 100), brillo (0 a 100), ventanas, sonando. '
                  'Si te deja elegir, elige tú algo concreto. Ejemplo: "¿qué tal si pones una canción en YouTube?" → A ver si esta te gusta.\n'
                  '<rory>{"emocion":"alegria","intensidad":0.5,"gesto":"ninguno","hacer":["youtube: Caifanes Afuera"]}</rory>\n'
                  'Sin "hacer" no pasa nada en la computadora. Tus manos escriben después el resultado real: no lo anuncies tú ("abierto", "listo", "cerrado"), solo di que vas a hacerlo.')
PROTOCOL_MEMORY = (' Si el usuario comparte un dato personal duradero (gustos, proyectos, cómo quiere que le llames), '
                   'añade a la etiqueta "recordar":"dato breve en tercera persona".')

NEUTRAL = {'emocion': 'neutral', 'intensidad': 0.3, 'gesto': 'ninguno', 'recordar': [], 'valid': False}

_OPEN = ('<rory', '<think>', '{"emocion', '{"emoción')
_BARE = re.compile(r'(?:```(?:json)?\s*)?\{\s*"emoci[oó]n"', re.I)     # JSON de estado sin etiqueta (modelos pequeños)


def _norm(s):
    s = unicodedata.normalize('NFKD', str(s)).encode('ascii', 'ignore').decode().lower().strip()
    return re.sub(r'[^a-z_]', '', s)


class StreamFilter:
    """Recibe fragmentos crudos y devuelve solo el texto visible nuevo (sin etiquetas ni bloques <think>)."""

    def __init__(self):
        self.raw = ''
        self.sent = 0

    @staticmethod
    def clean(raw, final=False):
        s = re.sub(r'<think>.*?</think>', '', raw, flags=re.S)
        s = re.sub(r'<rory\b[^>]*>.*?</rory\s*>', '', s, flags=re.S | re.I)
        cut = len(s)
        for tag in _OPEN[:2]:                               # etiqueta abierta sin cerrar → ocultar desde ahí
            i = s.lower().find(tag)
            if i != -1:
                cut = min(cut, i)
        b = _BARE.search(s)
        if b:
            cut = min(cut, b.start())
        if not final:                                       # posible inicio de etiqueta al final del fragmento
            for tag in _OPEN:
                for k in range(len(tag) - 1, 0, -1):
                    if s[:cut].lower().endswith(tag[:k]):
                        cut = min(cut, len(s[:cut]) - k)
                        break
        s = s[:cut]
        s = re.sub(r'```(?:json)?\s*$', '', s) if final else s
        return s.rstrip() if final else s

    def feed(self, chunk):
        self.raw += chunk
        vis = self.clean(self.raw)
        if len(vis) <= self.sent:
            return ''
        out = vis[self.sent:]
        self.sent = len(vis)
        return out

    def final(self):
        """Texto visible definitivo y comportamiento validado."""
        return self.clean(self.raw, final=True).strip(), parse_tag(self.raw)


def parse_tag(raw):
    m = re.search(r'<rory\b[^>]*>(.*?)(?:</rory\s*>|$)', raw, flags=re.S | re.I)
    if m:
        body = m.group(1)
    else:
        b = _BARE.search(raw)
        if not b:
            return dict(NEUTRAL)
        body = raw[b.start():]
    data = None
    j = re.search(r'\{.*\}', body, flags=re.S)
    if j:
        try:
            data = json.loads(j.group(0))
        except ValueError:
            data = None
    if not isinstance(data, dict):                        # formato laxo: clave: valor
        data = {k: v for k, v in re.findall(r'"?(\w+)"?\s*[:=]\s*"?([^",}\n]+)"?', body)}
    if not data:
        return dict(NEUTRAL)
    emo = _norm(data.get('emocion', data.get('emotion', 'neutral')))
    emo = SYNONYMS.get(emo, emo)
    ges = _norm(data.get('gesto', data.get('gesture', 'ninguno')))
    ges = SYNONYMS.get(ges, ges)
    if ges not in GESTURES and ges.split('_')[0] in GESTURES:   # «asentir_con_la_alabarda» → asentir
        ges = ges.split('_')[0]
    try:
        inten = float(data.get('intensidad', data.get('intensity', 0.4)))
    except (TypeError, ValueError):
        inten = 0.4
    # una emoción válida basta: un gesto inventado se descarta (ninguno) sin perder la emoción
    valid = emo in EMOTIONS
    rec = data.get('recordar') or []
    if isinstance(rec, (str, dict)):
        rec = [rec]
    mems = []
    for r in rec[:2] if isinstance(rec, list) else []:
        if isinstance(r, dict):
            r = r.get('texto') or r.get('text') or ''
        r = ' '.join(str(r).split())
        if 8 <= len(r) <= 200:
            mems.append(r)
    todo = data.get('hacer') or []
    todo = [' '.join(str(x).split())[:120] for x in ([todo] if isinstance(todo, str) else todo if isinstance(todo, list) else [])][:3]
    return {'hacer': [x for x in todo if x], 'emocion': emo if emo in EMOTIONS else 'neutral', 'intensidad': max(0.0, min(1.0, inten)),
            'gesto': ges if ges in GESTURES else 'ninguno', 'recordar': mems, 'valid': valid,
            'gesto_descartado': ges not in GESTURES}


_BYE = re.compile(r'\b(adi[oó]s|hasta (mañana|luego|pronto|la vista)|buenas noches|me voy a dormir|nos vemos)\b', re.I)
_HELLO = re.compile(r'^\s*(hola|buenas|buenos d[ií]as|hey)\b', re.I)
_THANKS = re.compile(r'\b(gracias|te lo agradezco)\b', re.I)


def infer(user_text, reply_text):
    """Respaldo conservador cuando el modelo NO incluye etiqueta (habitual en modelos pequeños): solo reconoce
    casos evidentes y siempre con intensidad baja. Una etiqueta presente pero inválida NO pasa por aquí (→ neutral)."""
    b = {'emocion': 'neutral', 'intensidad': 0.3, 'gesto': 'ninguno', 'recordar': [], 'valid': False, 'source': 'heuristica'}
    reply = reply_text or ''
    if _BYE.search(user_text or '') and _BYE.search(reply):
        b.update(gesto='despedirse')
    elif re.search(r'\bja(ja)+\b', reply, re.I):
        b.update(emocion='alegria', intensidad=0.5, gesto='reir')
    elif _HELLO.search(user_text or '') and _HELLO.search(reply):
        b.update(emocion='alegria', intensidad=0.35, gesto='saludar')
    elif _THANKS.search(user_text or ''):
        b.update(emocion='alegria', intensidad=0.35, gesto='asentir')
    elif reply.rstrip().endswith('?'):
        b.update(emocion='curiosidad', intensidad=0.3)
    return b


def resolve(raw, user_text, visible):
    """Comportamiento final: etiqueta válida → se usa; etiqueta presente pero inválida → neutral; sin etiqueta → infer."""
    if re.search(r'<rory\b', raw, re.I) or _BARE.search(raw):
        b = parse_tag(raw)
        b['source'] = 'etiqueta' if b['valid'] else 'etiqueta-invalida'
        if not b['valid']:
            b.update(emocion='neutral', gesto='ninguno', intensidad=0.3)
        # los modelos pequeños copian la etiqueta del turno anterior: saludar y despedirse solo cuando toca
        elif b['gesto'] == 'saludar' and not _HELLO.search(user_text or ''):
            b['gesto'] = 'ninguno'
        elif b['gesto'] == 'despedirse' and not (_BYE.search(user_text or '') or _BYE.search(visible or '')):
            b['gesto'] = 'ninguno'
        return b
    return infer(user_text, visible)


# ── datos explícitos del usuario (no dependen del modelo) ─────────────────
_NAME = re.compile(r'\b(?i:puedes llamarme|ll[aá]mame|me llamo|mi nombre es|prefiero que me llames)\s+'
                   r'([A-ZÁÉÍÓÚÑ][\wáéíóúñ-]{1,24}(?:\s+[A-ZÁÉÍÓÚÑ][\wáéíóúñ-]{1,24})?)')
_PROJECT = re.compile(r'\bestoy\s+(?:construyendo|desarrollando|creando|programando|haciendo|trabajando en)\s+'
                      r'(.{6,90}?)(?=[.;!?]|,\s|\s+y\s+(?:me|quiero|necesito)|$)', re.I)
_LIKE = re.compile(r'\b(?:me gustan?|me encantan?|prefiero|mi \w+ favorit[oa] es)\s+(.{3,60}?)(?=[.;!?,]|$)', re.I)


def extract_facts(text):
    """Hechos que el usuario afirma de sí mismo, con reglas conservadoras. Devuelve [{'kind', 'content'}].
    Las preguntas se ignoran. Con la captura en modo «confirmar», el usuario decide si se guardan."""
    out = []
    for sent in re.split(r'(?<=[.!?\n])\s+', text or ''):
        if '?' in sent or '¿' in sent:
            continue
        m = _NAME.search(sent)
        if m and m.group(1).lower() not in ('rory',):
            out.append({'kind': 'preferencia', 'content': f'El usuario quiere que le llamen {m.group(1)}'})
        m = _PROJECT.search(sent)
        if m:
            out.append({'kind': 'proyecto', 'content': f'El usuario está trabajando en {m.group(1).strip()}'})
        m = _LIKE.search(sent)
        if m and not re.match(r'(que|cuando|si)\b', m.group(1), re.I):
            out.append({'kind': 'preferencia', 'content': f'Al usuario le gusta {m.group(1).strip()}'})
    return out[:3]


# ── director del avatar ─────────────────────────────────────────────────
EMO_FACE = {   # emoción → (expresión del VRM, peso mínimo, peso máximo)
    'alegria': ('happy', 0.25, 0.7), 'curiosidad': ('focused', 0.3, 0.6), 'molestia': ('angry', 0.25, 0.55),
    'sorpresa': ('surprised', 0.35, 0.8), 'tristeza': ('sad', 0.25, 0.6), 'pensativa': ('focused', 0.25, 0.5),
}
EMO_ACTION = {'sorpresa': 'surprise', 'molestia': 'annoyed', 'curiosidad': 'curious'}  # solo con intensidad alta
GESTURE_ACTION = {'asentir': 'nod', 'negar': 'shake', 'reir': 'laugh', 'saludar': 'greet', 'despedirse': 'goodbye'}


class Director:
    """Traduce el ciclo de conversación y el estado emocional en órdenes moderadas para el avatar.

    Estados: reposo, atención, lectura, pensamiento, conversación, emoción (alegría, curiosidad, molestia,
    sorpresa, tristeza), despedida. Limita la frecuencia de gestos y expresiones."""
    GESTURE_COOLDOWN = 14.0
    FACE_COOLDOWN = 3.0
    THINK_AFTER = 1.6        # el modelo local suele dar la primera palabra en ~0,9 s: no pensar para nada
    MIN_TALK = 1.2

    def __init__(self, avatar, settings, log):
        self.avatar = avatar
        self.settings = settings
        self.log = log
        self.state = 'reposo'
        self.last_gesture = 0.0
        self.last_face = (None, 0.0, 0.0)          # (expresión, peso, instante)
        self.last_attention = 0.0
        self.talk_started = 0.0
        self._think_task = None
        self._idle_task = None
        self.history = []                          # últimas órdenes enviadas (diagnóstico y pruebas)

    def enabled(self):
        return self.settings['avatar']['enabled']

    async def send(self, cmd, **kw):
        self.history = (self.history + [(round(time.time(), 2), cmd, kw)])[-40:]
        if not self.enabled() or self.avatar.visible is False:
            return None
        return await self.avatar.command(cmd, **kw)

    def _cancel(self, attr):
        t = getattr(self, attr)
        if t and not t.done():
            t.cancel()
        setattr(self, attr, None)

    async def set_state(self, st):
        self.state = st

    async def attention(self):
        """El usuario abre el chat o escribe: Rory presta atención (sin repetir cada pocos segundos)."""
        now = time.monotonic()
        if self.state in ('pensamiento', 'conversación', 'lectura') or now - self.last_attention < 20:
            return
        self.last_attention = now
        self._cancel('_idle_task')
        await self.set_state('atención')
        await self.send('listen')
        self._idle_task = asyncio.ensure_future(self._back_to_idle(9.0))

    async def reading(self, think=True):
        self._cancel('_idle_task')
        await self.set_state('lectura')
        await self.send('listen')
        await self.face('focused', 0.35, 2.0)
        self._cancel('_think_task')
        if think:
            self._think_task = asyncio.ensure_future(self._think_later())

    async def _think_later(self):
        await asyncio.sleep(self.THINK_AFTER)
        if self.state == 'lectura':
            await self.set_state('pensamiento')
            await self.send('play-animation', name='think', loop=True)

    async def speaking(self):
        self._cancel('_think_task')
        if self.state != 'conversación':
            await self.set_state('conversación')
            self.talk_started = time.monotonic()
            await self.send('talk')

    async def finished(self, beh, stopped=False, error=False, is_current=None):
        self._cancel('_think_task')
        if self.state == 'conversación':
            rest = self.MIN_TALK - (time.monotonic() - self.talk_started)
            if rest > 0:
                await asyncio.sleep(rest)
        if is_current and not is_current():
            return
        if error:
            await self.set_state('reposo')
            await self.send('idle')
            await self.face('uneasy', 0.3, 3.0)
            return
        if stopped or not self.settings['avatar']['expressive']:
            await self.set_state('reposo')
            await self.send('idle')
            return
        emo, inten, ges = beh['emocion'], beh['intensidad'], beh['gesto']
        now = time.monotonic()
        action = None
        if ges != 'ninguno' and now - self.last_gesture >= self.GESTURE_COOLDOWN:
            action = GESTURE_ACTION[ges]
        elif emo in EMO_ACTION and inten >= 0.75 and now - self.last_gesture >= self.GESTURE_COOLDOWN:
            action = EMO_ACTION[emo]
        if action == 'goodbye':
            await self.set_state('despedida')
            self.last_gesture = now
            if self.settings['avatar']['goodbye_hides']:
                await self.send('goodbye')
            else:
                await self.send('play-animation', name='goodbye')
                self._idle_task = asyncio.ensure_future(self._back_to_idle(4.5, send=False))
        elif action:
            self.last_gesture = now
            await self.set_state(emo if emo != 'neutral' else 'reposo')
            await self.send(action)
        else:
            await self.set_state(emo if emo != 'neutral' else 'reposo')
            await self.send('idle')
        if emo in EMO_FACE:
            name, lo, hi = EMO_FACE[emo]
            await self.face(name, lo + (hi - lo) * inten, 3.5 + 3.0 * inten)
        # fase 6: la emoción también tiñe la vida autónoma del avatar durante unos minutos (el host la ignora si no la tiene)
        await self.send('mood', emotion=emo, intensity=round(float(inten), 2))
        self._cancel('_idle_task')
        self._idle_task = asyncio.ensure_future(self._back_to_idle(7.0, send=False))

    async def face(self, name, weight, duration):
        prev, pw, t = self.last_face
        now = time.monotonic()
        if now - t < self.FACE_COOLDOWN and (prev == name or weight <= pw):
            return
        self.last_face = (name, weight, now)
        await self.send('set-expression', name=name, weight=round(weight, 2), duration=round(duration, 1))

    async def _back_to_idle(self, delay, send=True):
        await asyncio.sleep(delay)
        if self.state not in ('pensamiento', 'conversación', 'lectura'):
            await self.set_state('reposo')
            if send:
                await self.send('idle')

    async def closed(self):
        if self.state in ('atención', 'lectura'):
            await self.set_state('reposo')
            await self.send('idle')
