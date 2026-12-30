"""Iniciativa propia de Rory (fase 6.2-C): motor de decisiones local, sin IA y sin E/S.

Cada evaluación (≈ 1 min, o al instante ante un acontecimiento real) puntúa las acciones disponibles a partir del
estado emocional (6.2-A), los rasgos (6.2-B) y el contexto VERIFICABLE (chat visible, conversación en curso, no
molestar, pantalla completa, avatar, proveedor). Cada acción tiene motivación, prioridad, requisitos, duración y
periodo de recuperación; «quedarse tranquila» siempre compite. La variabilidad es controlada (azar con semilla,
±20 % sobre las prioridades) y nunca decide sola: sin motivación suficiente no hay acción.

El motor solo DECIDE. Quien ejecuta es el núcleo: las acciones verbales pasan por la generación normal (una sola
intervención autorizada, sin reintentos) y los movimientos se piden al cerebro de vida del avatar con `life-suggest`,
que los rechaza si no le parecen oportunos (no hay un segundo sistema de autonomía).
"""
import json
import math
import os
import random
import time
from collections import deque

from . import paths

FILE = 'autonomia.json'
DEFAULTS = {
    'enabled': True,
    'free': False,               # sin límites: te escribe cuando quiera (ni por hora, ni al día, ni espera mínima)
    'intensity': 50,             # 0–100: cuánto pesan sus motivaciones
    'frequency': 50,             # 0–100: umbral para pasar de la motivación a la acción
    'allow_conversation': True,  # mensajes espontáneos en el chat
    'allow_voice': False,        # decirlos en voz alta (si la voz está activa); de fábrica no, para no gastar voz
    'allow_movement': True,      # pedir movimientos al cerebro de vida del avatar
    'allow_greetings': True,     # saludar al volver
    'allow_finds': True,         # compartir una imagen o curiosidad de internet (core/web.finds)
    'min_interval_min': 20,      # minutos mínimos entre intervenciones verbales
    'max_per_hour': 3,           # intervenciones verbales por hora como máximo
    'verbal_per_day': 12,        # presupuesto diario de intervenciones verbales (llamadas al modelo)
}
LIMITS = {'intensity': (0, 100), 'frequency': (0, 100), 'min_interval_min': (2, 240), 'max_per_hour': (0, 12),
          'verbal_per_day': (0, 60)}
META = [  # (clave, etiqueta, explicación)
    ('enabled', 'Iniciativa propia', 'Rory puede actuar sin que se lo pidas: hablarte, saludarte o moverse por su cuenta.'),
    ('free', 'Sin límites: cuando quiera', 'Te escribe cuando le nace, a cualquier hora y aunque no hayas contestado. Ignora el tiempo mínimo, el límite por hora y el presupuesto diario. Respeta «no molestar» y la pantalla completa.'),
    ('intensity', 'Intensidad de autonomía', 'Cuánto pesan sus ganas (aburrimiento, curiosidad, alegría…) al decidir.'),
    ('frequency', 'Frecuencia de intervenciones', 'Alta: actúa con menos motivo. Baja: solo cuando tiene ganas de verdad.'),
    ('allow_conversation', 'Conversaciones espontáneas', 'Puede escribirte primero en el chat (sin abrirlo ni quitarte el foco).'),
    ('allow_voice', 'Comentarios por voz', 'Si la voz está activada, dice en voz alta lo que te escribe por iniciativa propia.'),
    ('allow_movement', 'Movimientos autónomos', 'Puede decidir caminar, sentarse, descansar o entretenerse (con las acciones existentes).'),
    ('allow_greetings', 'Saludos espontáneos', 'Te saluda cuando vuelves tras un rato.'),
    ('allow_finds', 'Compartir hallazgos', 'De vez en cuando te manda una imagen o curiosidad de internet que ella eligió, con su fuente. Como mucho, una cada tres horas.'),
    ('min_interval_min', 'Tiempo mínimo entre intervenciones (min)', 'Nunca te hablará por iniciativa propia más seguido.'),
    ('max_per_hour', 'Límite por hora', 'Intervenciones verbales por iniciativa propia en una hora, como máximo.'),
    ('verbal_per_day', 'Presupuesto diario', 'Intervenciones verbales al día (cada una es una llamada al modelo de IA).'),
]
SCENARIOS = {
    'aburrimiento': 'Una hora de aburrimiento (sin nadie, chat abierto)',
    'abandono': 'Conversación abandonada',
    'regreso': 'Regreso del usuario tras un abandono',
    'alegre': 'Estado de ánimo alegre',
    'enfado': 'Estado de enfado',
    'jornada': 'Jornada con poca interacción (8 h)',
    'no_molestar': 'Modo no molestar',
    'ocupado': 'Usuario ocupado (pantalla completa)',
    'sin_proveedor': 'Proveedor de IA no disponible',
}


def clean(cfg):
    out = dict(DEFAULTS)
    for k, v in (cfg or {}).items():
        if k not in DEFAULTS:
            raise ValueError(f'opción desconocida: {k}')
        if isinstance(DEFAULTS[k], bool):
            if not isinstance(v, bool):
                raise ValueError(f'{k}: debe ser verdadero o falso')
            out[k] = v
        else:
            if isinstance(v, bool) or not isinstance(v, (int, float)) or v != v:
                raise ValueError(f'{k}: debe ser un número')
            lo, hi = LIMITS[k]
            out[k] = int(round(min(hi, max(lo, v))))
    return out


def load():
    try:
        return clean(json.loads((paths.CONFIG / FILE).read_text()).get('config'))
    except (OSError, ValueError, AttributeError):
        return dict(DEFAULTS)


def save(cfg):
    c = clean(cfg)
    f = paths.CONFIG / FILE
    tmp = f.with_suffix('.tmp')
    tmp.write_text(json.dumps({'schema': 'rory-autonomy/1', 'config': c, 'updated': time.time()}, indent=1))
    os.chmod(tmp, 0o600)
    os.replace(tmp, f)
    return c


def reset():
    try:
        (paths.CONFIG / FILE).unlink()
    except FileNotFoundError:
        pass
    return dict(DEFAULTS)


# ── acciones ─────────────────────────────────────────────────────────────
class Action:
    def __init__(self, name, label, kind, priority, cooldown_s, duration_s, motive, life=(), intent='', trigger=None, firm=False):
        self.name, self.label, self.kind = name, label, kind          # kind: verbal | move | none
        self.priority, self.cooldown_s, self.duration_s = priority, cooldown_s, duration_s
        self.motive = motive          # ctx → (puntuación 0–1, motivo legible)
        self.life = life              # comportamientos del cerebro de vida, por orden de preferencia
        self.intent = intent          # instrucción para el modelo (verbal)
        self.firm = firm              # su recuperación se respeta también «sin límites»
        self.trigger = trigger        # solo se considera ante este acontecimiento (reactiva)


def _v(c, k):
    return c['v'][k] / 100.0


def _pos(x):
    return max(0.0, min(1.0, x))


INTENT_TAIL = ('Escribe UN mensaje breve (una o dos frases) que inicias tú: el usuario no ha escrito nada ahora. No inventes '
               'qué está haciendo, dónde está ni qué ve; no digas que ves su pantalla. No exijas respuesta ni explicaciones, '
               'no reproches ni hagas sentir culpa. No preguntes dónde estuvo ni por qué no respondió, ni supongas qué hizo.')

ACTIONS = [
    # reactivas (ante un acontecimiento real)
    Action('saludo_regreso', 'Saludar al volver', 'verbal', 0.9, 1800, 20,
           lambda c: (0.75 + 0.25 * _v(c, 'alegria'), 'el usuario vuelve tras {ausencia} (abrió el chat)'),
           intent='El usuario acaba de abrir el chat tras {ausencia} sin hablar contigo. Salúdale a tu manera, breve; no '
                  'supongas qué estuvo haciendo.', trigger='regreso'),
    Action('sigue_molesta', 'Mostrar que sigue molesta', 'verbal', 0.95, 1800, 20,
           lambda c: (_pos(0.5 + c['v']['enfado'] / 100), 'vuelve tras dejar la conversación a medias; sigue molesta'),
           intent='El usuario vuelve después de dejar la conversación a medias sin despedirse. Sigues algo molesta: que se '
                  'note con orgullo y en proporción, y deja la puerta abierta a retomar lo pendiente.', trigger='regreso_molesta'),
    Action('retomar', 'Retomar el asunto pendiente', 'verbal', 0.85, 1800, 20,
           lambda c: (0.7 + 0.3 * _v(c, 'curiosidad'), 'vuelve y quedó un asunto pendiente'),
           intent='El usuario vuelve y la conversación anterior quedó a medias. Retómala brevemente, con naturalidad.',
           trigger='regreso_pendiente'),
    Action('impaciencia', 'Comentario de impaciencia', 'verbal', 0.8, 3600, 15,
           lambda c: (_pos(0.35 + 0.6 * (1 - c['t']['paciencia']) + 0.3 * c['t']['temperamento'] - 0.4 * c['t']['independencia']),
                      'conversación abandonada; impaciencia según su temperamento'),
           intent='El usuario dejó de responder con la conversación a medias. Haz UN comentario breve de impaciencia, con tu '
                  'carácter. No insistas ni pidas que responda.', trigger='abandono'),
    Action('dar_por_terminada', 'Dar por terminada la conversación', 'verbal', 0.75, 3600, 15,
           lambda c: (_pos(0.2 + 0.5 * c['t']['orgullo'] + 0.3 * c['t']['independencia'] - 0.2 * (1 - c['t']['paciencia'])),
                      'conversación abandonada; su orgullo prefiere cerrarla'),
           intent='El usuario dejó de responder con la conversación a medias. Da por terminada la conversación con una frase '
                  'breve y digna, sin reproches.', trigger='abandono'),
    Action('esperar', 'Esperar', 'none', 0.7, 0, 0,
           lambda c: (_pos(0.3 + 0.6 * c['t']['paciencia'] + 0.2 * (1 - c['t']['temperamento'])), 'conversación abandonada; prefiere esperar'),
           trigger='abandono'),
    Action('alejarse', 'Alejarse', 'move', 0.7, 1800, 30,
           lambda c: (_pos(0.25 + 0.4 * c['t']['orgullo'] + 0.3 * c['t']['independencia']), 'conversación abandonada; se aleja a lo suyo'),
           life=('wander', 'look_away'), trigger='abandono'),
    # espontáneas
    Action('iniciar_conversacion', 'Iniciar una conversación', 'verbal', 0.55, 7200, 30,
           lambda c: (_pos((0.45 * _v(c, 'atencion') + 0.3 * _v(c, 'aburrimiento') + 0.25 * _v(c, 'curiosidad')) * (1.25 - c['t']['independencia'])),
                      'ganas de compañía y de hablar'),
           intent='Inicia tú una conversación sobre algo que te interese o te intrigue (tu mundo, tus gustos, algo de lo hablado '
                  'antes). Termina con algo que invite a contestar, sin presionar.'),
    Action('comentario', 'Comentario espontáneo', 'verbal', 0.5, 5400, 15,
           lambda c: (_pos((0.4 * _v(c, 'alegria') + 0.3 * _v(c, 'curiosidad') + 0.3 * _v(c, 'energia')) - 0.35), 'buen ánimo y energía'),
           intent='Haz un comentario espontáneo y breve, propio de ti (la hora del día, algo que te ronda la cabeza, algo de lo '
                  'que hablaron antes).'),
    Action('pregunta_curiosa', 'Preguntar por curiosidad', 'verbal', 0.5, 5400, 15,
           lambda c: (_pos((c['v']['curiosidad'] - 50) / 40 * (0.5 + 0.6 * c['t']['curiosidad'])), 'curiosidad alta'),
           intent='Hazle una pregunta breve por curiosidad: sobre sus gustos, sus planes o algo de lo que te contó antes. Usa '
                  'formas neutras de género.'),
    Action('buscar_atencion', 'Buscar atención', 'verbal', 0.5, 5400, 15,
           lambda c: (_pos(((c['v']['aburrimiento'] + c['v']['atencion']) / 2 - 40) / 40 * (1.3 - c['t']['independencia'])),
                      'aburrida y con ganas de atención'),
           intent='Estás aburrida: llama su atención con una frase breve y juguetona, sin reclamar ni insistir.'),
    Action('bromear', 'Bromear', 'verbal', 0.5, 5400, 15,
           lambda c: (_pos((c['v']['alegria'] - 55) / 35 * (0.4 + 0.8 * c['t']['jugueton'])), 'de buen humor y juguetona'),
           intent='Estás de buen humor: suelta una broma o un comentario travieso breve, con tu estilo.'),
    Action('compartir_hallazgo', 'Compartir algo interesante', 'verbal', 0.6, 10800, 30,
           lambda c: (_pos((c['v']['curiosidad'] - 25) / 45 * (0.5 + 0.6 * c['t']['curiosidad'])), 'encontró algo que le pareció interesante'),
           intent='Encontraste en internet algo que te pareció interesante y se lo compartes, con su imagen debajo de tu mensaje. Cuéntalo a tu manera en dos o tres '
                  'frases: qué es y por qué te llamó la atención. Usa solo los datos de abajo, sin inventar otros ni escribir la dirección.', firm=True),
    Action('pasear', 'Caminar', 'move', 0.4, 900, 20,
           lambda c: (_pos(0.35 * _v(c, 'aburrimiento') + 0.35 * _v(c, 'energia') - 0.15), 'inquieta y con energía'),
           life=('wander',)),
    Action('sentarse', 'Sentarse', 'move', 0.4, 1800, 60,
           lambda c: (_pos((75 - c['v']['energia']) / 60), 'algo cansada'), life=('sit_floor', 'perch')),
    Action('descansar', 'Descansar', 'move', 0.45, 3600, 300,
           lambda c: (_pos((50 - c['v']['energia']) / 35 + (0.3 if c['phase'] == 'descanso' else 0)), 'cansada o sin nadie desde hace horas'),
           life=('nap',)),
    Action('entretenerse', 'Entretenerse sola', 'move', 0.45, 1800, 25,
           lambda c: (_pos(_v(c, 'aburrimiento') * (0.6 + 0.8 * c['t']['independencia']) + 0.15 * _v(c, 'curiosidad') - 0.1),
                      'aburrida pero independiente: se entretiene sola'),
           life=('halberd', 'edge_swing', 'look_around', 'stretch')),
    Action('tranquila', 'Quedarse tranquila', 'none', 0.45, 0, 0,
           lambda c: (_pos(0.35 + 0.35 * c['t']['independencia'] + 0.2 * (1 - c['intensity']) + (0.15 if 'tranquila' in c['active'] else 0)),
                      'no tiene motivo suficiente para hacer nada'),
           ),
]
BY_NAME = {a.name: a for a in ACTIONS}
MOVE_MAX_PER_HOUR = 3
FREE_COOLDOWN_S = 1500        # sin límites: no repite el MISMO tipo de mensaje antes de 25 min
PRESENCE_S = 1800.0           # contacto real en los últimos 30 min: hay alguien


def ago_text(s):
    return f'{int(s // 60)} min' if s < 5400 else f'{s / 3600:.1f} h'.replace('.', ',')


class Engine:
    def __init__(self, config=None, clock=time.time, rng=None, simulated=False):
        self.cfg = clean(config)
        self.clock = clock
        self.rng = rng or random.Random()
        self.simulated = simulated
        self.last_done = {}                 # acción → t
        self.verbal_log = deque(maxlen=200)  # t de intervenciones verbales (límites)
        self.move_log = deque(maxlen=50)
        self.history = deque(maxlen=30)     # iniciativas ejecutadas (con resultado)
        self.decisions = deque(maxlen=30)   # evaluaciones (consideradas, bloqueadas, elegida)
        self.ignored = 0                    # cuántos seguidos sin respuesta (sin límites: le van quitando las ganas)
        self.unanswered = None              # t de una intervención espontánea sin respuesta: no insiste
        self.provider_backoff_until = 0.0
        self.provider_failures = 0
        self.pending = None                 # acción verbal en curso (para cancelarla)
        self.texts = deque(maxlen=6)        # inicios de sus últimos mensajes por iniciativa (antirrepetición)

    def set_config(self, cfg):
        self.cfg = clean(cfg)

    # ── señales ──────────────────────────────────────────────────────────
    def user_interacted(self):
        """Contacto real del usuario: deja de haber mensaje sin responder y se cancela lo que esté en curso."""
        self.unanswered, self.ignored = None, 0
        p, self.pending = self.pending, None
        return p

    def provider_failed(self):
        self.provider_failures += 1
        wait = min(4 * 3600, 1800 * 2 ** (self.provider_failures - 1))
        self.provider_backoff_until = self.clock() + wait
        return wait

    def provider_ok(self):
        self.provider_failures = 0
        self.provider_backoff_until = 0.0

    # ── evaluación ───────────────────────────────────────────────────────
    def _count(self, log, window):
        now = self.clock()
        return sum(1 for t in log if now - t < window)

    def _cooldown(self, a):
        return min(a.cooldown_s, FREE_COOLDOWN_S) if self.cfg['free'] and a.kind == 'verbal' and not a.firm else a.cooldown_s

    def _reluctance(self):
        """Sin límites no hay prohibición de insistir: callarte le quita ganas (0,35 por mensaje, hasta 0,7) y se le pasa en horas."""
        if not self.cfg['free'] or self.unanswered is None:
            return 1.0
        return 1.0 - min(0.7, 0.35 * self.ignored) * math.exp(-(self.clock() - self.unanswered) / 7200)

    def _requirements(self, a, c):
        """Lista de motivos de bloqueo (vacía = permitida)."""
        cfg, now, out = self.cfg, self.clock(), []
        if not cfg['enabled']:
            return ['iniciativa propia desactivada']
        if a.trigger and a.trigger != c.get('trigger'):
            return ['solo ante su acontecimiento']
        if a.kind == 'none':
            return out
        if c['generating'] or c['voice_active']:
            out.append('Rory está respondiendo o hablando')
        if c['phase'] == 'conversando' and not a.trigger:
            out.append('hay una conversación activa')
        if c['busy']:
            out.append('usuario ocupado (pantalla completa)')
        since = now - self.last_done.get(a.name, -1e12)
        cool = self._cooldown(a)
        if since < cool:
            out.append(f'en recuperación ({ago_text(cool - since)})')
        if a.kind == 'verbal':
            if c['dnd']:
                out.append('modo no molestar')
            if not cfg['allow_conversation']:
                out.append('conversaciones espontáneas desactivadas')
            if a.trigger in ('regreso', 'regreso_molesta', 'regreso_pendiente') and not cfg['allow_greetings']:
                out.append('saludos espontáneos desactivados')
            if a.name == 'compartir_hallazgo' and not (cfg['allow_finds'] and c.get('web')):
                out.append('hallazgos de internet desactivados')
            free = cfg['free']
            if self.unanswered is not None and not free:
                out.append('ya te escribió y no respondiste: no insiste')
            last_v = max(self.verbal_log) if self.verbal_log else -1e12
            if not free and now - last_v < cfg['min_interval_min'] * 60:
                out.append(f'tiempo mínimo entre intervenciones ({ago_text(cfg["min_interval_min"] * 60 - (now - last_v))})')
            if not free and self._count(self.verbal_log, 3600) >= cfg['max_per_hour']:
                out.append('límite por hora alcanzado')
            if not free and self._count(self.verbal_log, 86400) >= cfg['verbal_per_day']:
                out.append('presupuesto diario agotado')
            if now < self.provider_backoff_until or not c['provider_ok']:
                out.append('proveedor de IA no disponible (se omite, sin reintentos)')
            if not free and not a.trigger and not (c['chat_visible'] or (c['idle_s'] is not None and c['idle_s'] < PRESENCE_S)):
                out.append('el usuario no parece estar (sin contacto reciente)')
            if not a.trigger and c['grudge']:
                out.append('sigue molesta: no busca conversación')
            elif not a.trigger and c['predominant'] in ('irritada', 'enfadada'):
                out.append('está molesta: no le apetece charlar')
            if not free and not a.trigger and c['phase'] == 'esperando':
                out.append('espera tu respuesta: no insiste')
            if not a.trigger and c.get('farewell_ago') is not None and c['farewell_ago'] < 2700:
                out.append('se despidieron hace poco')
        if a.kind == 'move':
            if not cfg['allow_movement']:
                out.append('movimientos autónomos desactivados')
            if not (c['avatar'].get('connected') and c['avatar'].get('visible')):
                out.append('avatar no disponible o oculto')
            elif not c['avatar'].get('life', True):
                out.append('la vida autónoma del avatar está desactivada')
            if self._count(self.move_log, 3600) >= MOVE_MAX_PER_HOUR:
                out.append('ya se movió bastante esta hora')
        return out

    def evaluate(self, c, trigger=None, record=True, only=None):
        """c: contexto (context_from). Devuelve la decisión (dict) y la anota (record). No ejecuta nada.
        only: considerar solo esa acción y «quedarse tranquila» (diagnóstico; con los mismos requisitos y límites)."""
        rng = self.rng if record else random.Random(0)
        now = self.clock()
        c = dict(c, trigger=trigger, intensity=self.cfg['intensity'] / 100.0)
        boost = 0.5 + self.cfg['intensity'] / 100.0
        thr = 0.42 - 0.22 * (self.cfg['frequency'] - 50) / 50.0
        considered = []
        for a in ACTIONS:
            if a.trigger and a.trigger != trigger:
                continue
            if trigger and not a.trigger:
                continue                                     # ante un acontecimiento solo compiten sus reacciones
            if only and a.name != only and a.kind != 'none':
                continue
            score, why = a.motive(c)
            if a.kind == 'verbal' and not a.trigger:          # la independencia frena TODA intervención espontánea
                score *= (1.2 - 0.7 * c['t']['independencia']) * self._reluctance()
            score = round(_pos(score * (boost if a.kind != 'none' else 1.0)), 3)
            blocked = self._requirements(a, c)
            considered.append({'name': a.name, 'label': a.label, 'kind': a.kind, 'score': score,
                               'priority': round(score * a.priority, 3), 'why': why.format(**c.get('fmt', {})),
                               'blocked': blocked})
        ok = [x for x in considered if not x['blocked'] and (x['kind'] == 'none' or x['score'] >= thr)]
        if only:
            ok = [x for x in ok if x['name'] == only] or ok
        chosen = None
        if ok:
            weights = [x['priority'] ** 2 * rng.uniform(0.8, 1.2) for x in ok]
            r = rng.uniform(0, sum(weights))
            for w, x in zip(weights, ok):
                r -= w
                if r <= 0:
                    chosen = x
                    break
            chosen = chosen or ok[-1]
        if chosen is None or chosen['kind'] == 'none':
            near = sorted((x for x in considered if x['kind'] != 'none'), key=lambda x: -x['priority'])
            top = near[0] if near else None
            if chosen:
                reason = f'decidió «{chosen["label"].lower()}»: {chosen["why"]}'
            elif top and top['blocked']:
                reason = f'no actúa: «{top["label"]}» bloqueada ({top["blocked"][0]})'
            else:
                reason = 'no actúa: ninguna motivación supera el umbral'
            wanted = next((x for x in near if x['blocked'] and x['score'] >= thr), None)
            if chosen and wanted:
                reason += f' · quería «{wanted["label"].lower()}», pero: {wanted["blocked"][0]}'
        else:
            reason = f'actúa: {chosen["why"]}'
        d = {'t': round(now, 1), 'trigger': trigger, 'threshold': round(thr, 3), 'chosen': chosen and chosen['name'],
             'kind': chosen and chosen['kind'], 'reason': reason,
             'considered': sorted(considered, key=lambda x: -x['priority'])[:8],
             'source': 'simulado' if self.simulated else 'real'}
        if not record:
            return d
        self.decisions.append(d)
        if chosen and chosen['kind'] == 'none':
            self.last_done[chosen['name']] = now
        return d

    def intent(self, name, c):
        a = BY_NAME[name]
        txt = a.intent.format(**c.get('fmt', {})) + ' ' + INTENT_TAIL
        if self.texts:
            txt += ' No empieces como tus mensajes anteriores (' + '; '.join(f'«{t}…»' for t in list(self.texts)[-3:]) + ').'
        return txt

    def started(self, name, kind):
        now = self.clock()
        self.last_done[name] = now
        if kind == 'verbal':
            self.verbal_log.append(now)
        elif kind == 'move':
            self.move_log.append(now)

    def finished(self, name, kind, result, detail='', text=''):
        """result: hecho | omitido | rechazado | cancelado | error."""
        now = self.clock()
        if kind == 'verbal' and result == 'hecho':
            self.unanswered = now
            self.ignored += 1
            self.provider_ok()
            if text:
                self.texts.append(' '.join(text.split()[:4]))
        if kind == 'verbal' and result in ('omitido', 'error', 'cancelado'):
            if self.verbal_log and now - self.verbal_log[-1] < 600:
                self.verbal_log.pop()                       # no cuenta como intervención
        if kind == 'move' and result == 'rechazado':
            self.last_done[name] = now - BY_NAME[name].cooldown_s + 300    # reintentar no antes de 5 min
            if self.move_log:
                self.move_log.pop()
        self.history.append({'t': round(now, 1), 'name': name, 'label': BY_NAME[name].label, 'kind': kind, 'result': result,
                             'detail': detail, 'source': 'simulado' if self.simulated else 'real'})

    def state(self):
        now = self.clock()
        cds = {a.name: round(self._cooldown(a) - (now - self.last_done[a.name])) for a in ACTIONS
               if a.name in self.last_done and now - self.last_done[a.name] < self._cooldown(a)}
        last_v = max(self.verbal_log) if self.verbal_log else None
        return {'config': self.cfg, 'decisions': list(self.decisions)[::-1], 'history': list(self.history)[::-1],
                'cooldowns': cds, 'verbal_last_hour': self._count(self.verbal_log, 3600),
                'verbal_today': self._count(self.verbal_log, 86400), 'last_verbal_ago': None if last_v is None else round(now - last_v),
                'unanswered': self.unanswered is not None,
                'provider_backoff_s': max(0, round(self.provider_backoff_until - now)), 'pending': self.pending,
                'now': now, 'simulated': self.simulated}


def context_from(em, traits, *, generating=False, voice_active=False, avatar=None, provider_ok=True, web=False):
    """Contexto de decisión a partir de señales reales (o de una simulación)."""
    st = em.outlook()
    now = em.clock()
    idle = None if em.last_interaction is None else now - em.last_interaction
    return {'v': {k: em.v[k] + em.pending[k] for k in em.v}, 't': {k: x / 100.0 for k, x in traits.items()},
            'active': st['active'], 'predominant': st['predominant'], 'phase': em.phase(now),
            'dnd': em.flags['dnd'], 'busy': em.flags['busy'], 'chat_visible': em.flags['chat_visible'],
            'grudge': bool(em.grudge), 'idle_s': idle, 'generating': generating, 'voice_active': voice_active,
            'avatar': avatar if avatar is not None else {'connected': True, 'visible': not em.flags['busy'], 'life': True},
            'provider_ok': provider_ok, 'web': web, 'farewell_ago': None if em.farewell_t is None else now - em.farewell_t, 'fmt': {'ausencia': ago_text(idle or 0)}}


def return_trigger(em, idle_before, pending_topic):
    """¿Qué reacción toca al abrir el chat? (None si no es un regreso)"""
    if em.grudge and em.v['enfado'] + em.pending['enfado'] > 20:
        return 'regreso_molesta'
    if idle_before is not None and idle_before >= em.p['back_after_s']:
        return 'regreso_pendiente' if pending_topic else 'regreso'
    return None


# ── simulación aislada (sin mensajes, voz, avatar ni red) ───────────────
def simulate(scenario, traits, config, params, seed=7):
    """Ejecuta un escenario con reloj simulado sobre copias. Devuelve la cronología de decisiones."""
    from . import emotion as E
    if scenario not in SCENARIOS:
        raise ValueError(f'escenario desconocido: {scenario}')
    clk = E.SimClock()
    em = E.Emotions(params=params, clock=clk, simulated=True)
    eng = Engine(config, clock=clk, rng=random.Random(seed), simulated=True)
    provider = scenario != 'sin_proveedor'
    timeline = []

    def ctx():
        return context_from(em, traits, avatar={'connected': True, 'visible': not em.flags['busy'], 'life': True}, provider_ok=provider)

    def decide(trigger=None):
        d = eng.evaluate(ctx(), trigger)
        if d['chosen'] and d['kind'] != 'none':
            eng.started(d['chosen'], d['kind'])
            eng.finished(d['chosen'], d['kind'], 'hecho', 'simulado: no se envía nada', text=d['chosen'])
            em.event('iniciativa', f'simulado: {d["chosen"]}', source='simulado')
        timeline.append({'min': round((clk() - start) / 60), **{k: d[k] for k in ('trigger', 'chosen', 'kind', 'reason')},
                         'state': em.predominant})

    def wait(minutes, step=60):
        for _ in range(int(minutes * 60 // step)):
            clk.advance(step)
            em.tick()
            decide()

    def talk(n=4, ask=True):
        em.event('chat_abierto', source='simulado')
        for i in range(n):
            em.event('mensaje', source='simulado'); eng.user_interacted(); clk.advance(20); em.tick()
            em.event('respuesta_enviada', source='simulado', asked=ask and i == n - 1); clk.advance(40); em.tick()

    start = clk()
    if scenario == 'no_molestar':
        em.event('no_molestar', source='simulado')
    if scenario == 'ocupado':
        em.event('ocupado', source='simulado')
    if scenario in ('aburrimiento', 'no_molestar', 'ocupado', 'sin_proveedor'):
        talk(2, False); em.event('despedida', source='simulado')
        wait(60)
    elif scenario == 'abandono':
        talk(5, True)
        for _ in range(12):
            clk.advance(60); em.tick()
            if any(e['name'] == 'conversacion_abandonada' for e in em.log):
                break
        decide('abandono')
        wait(50)
    elif scenario == 'regreso':
        talk(5, True); wait(45, 300)
        idle = clk() - em.last_interaction
        em.event('chat_cerrado', source='simulado'); clk.advance(60); em.event('chat_abierto', source='simulado')
        decide(return_trigger(em, idle, True))
        wait(10)
    elif scenario == 'alegre':
        talk(4, False)
        for _ in range(4):
            em.event('juego', source='simulado'); clk.advance(30); em.tick()
        clk.advance(200); em.tick()
        wait(60)
    elif scenario == 'enfado':                      # enojo real: resentimiento por una conversación abandonada
        talk(5, True)
        for _ in range(55):
            clk.advance(60); em.tick()
        wait(40)
    elif scenario == 'jornada':
        for h in range(8):
            if h in (1, 5):
                talk(3, False); em.event('despedida', source='simulado'); em.event('chat_cerrado', source='simulado')
            wait(60, 120)
    acted = [x for x in timeline if x['chosen'] and x['kind'] != 'none']
    return {'scenario': scenario, 'label': SCENARIOS[scenario], 'minutes': round((clk() - start) / 60),
            'evaluations': len(timeline), 'acted': acted[:40], 'verbal': sum(1 for x in acted if x['kind'] == 'verbal'),
            'moves': sum(1 for x in acted if x['kind'] == 'move'),
            'quiet_reasons': _top_reasons([x['reason'] for x in timeline if not x['chosen'] or x['kind'] == 'none']),
            'final_state': em.predominant, 'simulated': True}


def _top_reasons(reasons, n=4):
    cnt = {}
    for r in reasons:
        cnt[r] = cnt.get(r, 0) + 1
    return [{'reason': r, 'times': k} for r, k in sorted(cnt.items(), key=lambda x: -x[1])[:n]]
