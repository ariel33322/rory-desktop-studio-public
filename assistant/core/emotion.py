"""Sistema emocional de Rory (fase 6.2-A). Local, determinista y barato: sin IA, sin red, sin azar.

Tres capas:
  · rasgos (permanentes): equilibrio base y sensibilidad de cada variable (PARAMS; en 6.2-B los dará la personalidad)
  · ánimo (lento, horas): desplaza el equilibrio según lo vivido
  · emociones (rápidas, minutos): reaccionan a los acontecimientos y vuelven al equilibrio (rasgo + ánimo)
Variables continuas 0–100. Los acontecimientos entran como impulsos que se liberan poco a poco (sin saltos), con
rendimiento decreciente si se repiten (acumulación limitada). El tiempo actúa por fases (conversando, esperando
respuesta, inactiva, ocupada, no molestar), nunca con temporizadores aleatorios. Los estados (tranquila, alegre…) se
derivan con umbrales con histéresis y cada cambio guarda su causa.

Ausencia ≠ rechazo: sin interacción, Rory solo se aburre y desea atención de forma lenta y acotada; nunca se enfada
por ello. Solo hay paciencia/frustración por esperar si la conversación quedó a medias con el chat abierto, y con
suelo y techo. Ocupada (pantalla completa) y «no molestar» frenan esas ganas.
"""
import copy
import json
import math
import os
import time
from collections import deque

VARS = ('paciencia', 'aburrimiento', 'enfado', 'alegria', 'curiosidad', 'atencion', 'confianza', 'energia', 'frustracion')
LABELS = {'paciencia': 'Paciencia', 'aburrimiento': 'Aburrimiento', 'enfado': 'Enfado', 'alegria': 'Alegría',
          'curiosidad': 'Curiosidad', 'atencion': 'Deseo de atención', 'confianza': 'Confianza', 'energia': 'Energía',
          'frustracion': 'Frustración'}

PARAMS = {
    # rasgos: equilibrio (sin nada que lo altere), sensibilidad a los acontecimientos y vida media de la recuperación (min)
    'baseline': {'paciencia': 65, 'aburrimiento': 15, 'enfado': 5, 'alegria': 55, 'curiosidad': 55, 'atencion': 35,
                 'confianza': 50, 'energia': 75, 'frustracion': 5},
    'sensitivity': {v: 1.0 for v in VARS},
    'half_life': {'paciencia': 20, 'aburrimiento': 40, 'enfado': 15, 'alegria': 40, 'curiosidad': 25, 'atencion': 50,
                  'confianza': 720, 'energia': 120, 'frustracion': 20},
    'mood_hours': 4.0,            # constante de tiempo del ánimo
    'mood_limit': 15.0,           # el ánimo desplaza el equilibrio ±15 como mucho
    'impulse_rate': 8.0,          # puntos por segundo a los que se libera un acontecimiento
    'event_clamp': 25.0,          # un acontecimiento no mueve una variable más de esto
    'repeat_window': 600.0,       # s: ventana del rendimiento decreciente
    'max_rate': 15.0,             # puntos por minuto como mucho por la evolución continua
    'conversing_s': 180.0,        # tras el último intercambio, sigue «conversando» este tiempo
    'waiting_s': 600.0,           # espera de respuesta con el chat abierto; después cuenta como inactividad
    'back_after_s': 1200.0,       # un mensaje tras esta inactividad es un «regreso»
    'rest_after_s': 3 * 3600.0,   # tras esto sin nadie, descansa: deja de acumular aburrimiento
    'offline_cap_s': 24 * 3600.0,
    # temperamento (6.2-B: los calcula core/temperament.py a partir de los rasgos; estos son valores neutros)
    'wait_grace_s': 90.0,         # tiempo normal para leer y escribir: la espera no gasta paciencia hasta pasarlo
    'wait_drain': 4.0,            # paciencia/min mientras espera respuesta con el chat abierto
    'wait_floor': 38.0,
    'idle_attention': 0.5,        # deseo de atención/min sin nadie
    'attention_cap': 75.0,
    'idle_boredom': 1.2,
    'irritability': 1.0,          # cuánto alimenta la frustración al enfado
    'anger_ceiling': 72.0,        # techo del enfado sostenido (equilibrio + influencias); evita realimentaciones
    'grudge_max': 60.0,           # resentimiento máximo (desplaza el equilibrio del enfado) por una conversación abandonada
    'grudge_build_s': 2400.0,     # el resentimiento crece durante este tiempo como mucho…
    'grudge_hold_s': 5400.0,      # …y sin que vuelvas se mantiene hasta aquí; luego se le pasa sola
    'grudge_resolve_min': 30.0,   # vida media del resentimiento cuando vuelves
    'apology': 0.6,               # parte del resentimiento que quita una disculpa o explicación
    'pleasant': 0.08,             # parte que quita cada mensaje de una conversación normal tras volver
    'return_joy': 1.0,            # alegría al verte volver (multiplicador)
    'playful': 0.5,               # tendencia a bromear (solo diálogo)
    'close_grace_s': 120.0,       # cerrar el chat y volver a abrirlo en este tiempo no cuenta
    'recovery': 1.0,              # 6.2-E: velocidad de recuperación hacia el equilibrio (Ajustes → Memoria emocional)
    'talk_energy_floor': 42.0,    # 6.2-E: conversar no cansa por debajo de esto (una charla larga no lleva a «cansada»)
}
GRUDGE = {'enfado': 1.0, 'frustracion': 0.5, 'paciencia': -0.15, 'alegria': -0.3}   # cómo desplaza el equilibrio

# acontecimiento → (etiqueta, cambios por variable)
EVENTS = {
    'inicio_conversacion': ('Inicio de conversación', {'alegria': 8, 'atencion': -15, 'aburrimiento': -15, 'curiosidad': 5, 'confianza': 1}),
    'mensaje': ('Mensaje recibido', {'atencion': -6, 'aburrimiento': -8, 'curiosidad': 3, 'alegria': 2, 'paciencia': 2}),
    'respuesta_enviada': ('Rory respondió', {'energia': -1}),
    'escribiendo': ('El usuario escribe', {'paciencia': 3, 'frustracion': -2}),
    'despedida': ('Despedida', {'alegria': 4, 'atencion': -5, 'frustracion': -5, 'paciencia': 5, 'confianza': 1}),
    'interrumpida': ('Conversación interrumpida', {'frustracion': 8, 'paciencia': -6, 'enfado': 3}),
    'conversacion_abandonada': ('Conversación abandonada', {'frustracion': 6, 'alegria': -3}),
    'cierre_sin_despedida': ('Chat cerrado sin despedida', {'frustracion': 4, 'alegria': -2}),
    'fin_conversacion': ('Conversación terminada', {}),
    'disculpa': ('Disculpa o explicación', {'enfado': -6, 'frustracion': -6, 'paciencia': 6, 'alegria': 3, 'confianza': 0.5}),
    'fin_resentimiento': ('Se le pasó el enojo', {}),
    'iniciativa': ('Rory tomó la iniciativa', {}),
    'respuesta_fallida': ('Falló la respuesta (proveedor de IA)', {}),   # el turno pendiente es de Rory: nunca abandono
    'chat_abierto': ('Chat abierto', {'atencion': -4, 'curiosidad': 2}),
    'chat_cerrado': ('Chat cerrado', {}),
    'regreso': ('Regreso del usuario', {'alegria': 10, 'atencion': -20, 'aburrimiento': -25, 'curiosidad': 6, 'frustracion': -5}),
    'interaccion': ('Interacción directa (clic)', {'alegria': 5, 'atencion': -8, 'aburrimiento': -6, 'confianza': 0.5}),
    'juego': ('Juego (doble clic)', {'alegria': 7, 'atencion': -6, 'aburrimiento': -8, 'energia': -1}),
    'insistencia': ('Clics insistentes', {'paciencia': -5, 'enfado': 1, 'frustracion': 2}),   # saturación, no enfado
    'inactividad': ('Periodo de inactividad', {}),
    'ocupado': ('Usuario ocupado (pantalla completa)', {}),
    'libre': ('Usuario libre', {}),
    'no_molestar': ('Modo no molestar activado', {}),
    'molestar': ('Modo no molestar desactivado', {}),
    'pausa_sistema': ('Equipo suspendido, apagado o desconectado', {}),   # 6.2-E: ausencia neutral, nunca abandono
}
SIMULABLE = ('inicio_conversacion', 'mensaje', 'respuesta_enviada', 'escribiendo', 'despedida', 'interrumpida',
             'chat_abierto', 'chat_cerrado', 'regreso', 'interaccion', 'juego', 'disculpa', 'ocupado', 'libre', 'no_molestar',
             'molestar')

# estados: puntuación a partir de las variables, umbral de entrada y de salida (histéresis) y variables que la explican
STATES = {
    'alegre': (lambda v: v['alegria'], 65, 55, ('alegria',)),
    'juguetona': (lambda v: 0.45 * v['alegria'] + 0.35 * v['energia'] + 0.2 * v['atencion'] if v['energia'] > 50 else 0, 66, 58,
                  ('alegria', 'energia', 'atencion')),
    'curiosa': (lambda v: v['curiosidad'], 68, 58, ('curiosidad',)),
    'aburrida': (lambda v: v['aburrimiento'], 60, 48, ('aburrimiento',)),
    'impaciente': (lambda v: 100 - v['paciencia'], 60, 48, ('paciencia',)),
    'irritada': (lambda v: 0.7 * v['enfado'] + 0.3 * v['frustracion'], 45, 35, ('enfado', 'frustracion')),
    'enfadada': (lambda v: v['enfado'], 70, 58, ('enfado',)),
    'cansada': (lambda v: 100 - v['energia'], 70, 58, ('energia',)),
}
STATE_LABELS = {'tranquila': 'Tranquila', 'alegre': 'Alegre', 'juguetona': 'Juguetona', 'curiosa': 'Curiosa',
                'aburrida': 'Aburrida', 'impaciente': 'Impaciente', 'irritada': 'Irritada', 'enfadada': 'Enfadada',
                'cansada': 'Cansada'}
SALIENCE = {'enfadada': 18, 'irritada': 14, 'impaciente': 3}   # el enojo domina la expresión aunque otro puntúe parecido
SWITCH_MARGIN = 6.0               # el estado predominante solo cambia si otro lo supera por este margen
CLICK_BURST = (5, 30.0)           # 5 clics en 30 s → «insistencia»


def clamp(x, lo=0.0, hi=100.0):
    return lo if x < lo else hi if x > hi else x


class Emotions:
    def __init__(self, params=None, clock=time.time, path=None, simulated=False, log_size=200):
        self.p = self._merge(params)
        self.clock = clock
        self.path = path
        self.simulated = simulated
        self.listeners = []                       # fases siguientes: memoria, expresión, decisiones (no se usan aún)
        self.log = deque(maxlen=log_size)
        self.trail = deque(maxlen=24)      # (t, puntuaciones) cada ≥ 30 s: solo para la tendencia del indicador
        self.bias = {}                     # 6.2-E: desplazamiento del equilibrio que pone la memoria emocional (confianza)
        self.reset(log=False)
        if path:
            self.load()

    @staticmethod
    def _merge(params):
        p = copy.deepcopy(PARAMS)
        for k, v in (params or {}).items():
            p[k] = {**p[k], **v} if isinstance(p.get(k), dict) else v
        return p

    def set_params(self, params, cause='perfil de personalidad actualizado'):
        """Temperamento nuevo en caliente: cambia equilibrios y sensibilidades; los valores van hacia ellos poco a poco."""
        self.tick()
        p = self._merge(params)
        if p != self.p:
            self.p = p
            self._log('system', 'temperamento', cause)
            self.dirty = True

    # ── estado ───────────────────────────────────────────────────────────
    def reset(self, log=True):
        now = self.clock()
        self.v = dict(self.p['baseline'])
        self.mood = {k: 0.0 for k in VARS}
        self.pending = {k: 0.0 for k in VARS}
        self.contrib = {k: {} for k in VARS}
        self.recent = deque(maxlen=200)          # (t, acontecimiento) para el rendimiento decreciente
        self.clicks = deque(maxlen=CLICK_BURST[0])
        self.flags = {'dnd': getattr(self, 'flags', {}).get('dnd', False), 'busy': False, 'chat_visible': False}
        self.paused = getattr(self, 'paused', False)
        self.last_t = now
        self.last_interaction = None              # último contacto real con el usuario (mensaje, clic, escribir)
        self.waiting_since = None                 # Rory respondió y espera (con el chat abierto)
        self.abandon_noted = False
        self.failed_turn = False                  # la última respuesta falló por el proveedor: el turno es de Rory
        self.milestones = set()
        self.engaged = 0                          # mensajes del usuario en la conversación actual
        self.asked = False                        # la última respuesta de Rory terminaba en pregunta
        self.farewell_t = None
        self.closed_at = None                     # chat cerrado a media conversación (pendiente de confirmar)
        self.grudge = None                        # resentimiento por una conversación abandonada
        self.active = {'tranquila'}
        self.predominant = 'tranquila'
        self.dirty = True
        if log:
            self._log('system', 'reset', 'restablecimiento manual')

    def equilibrium(self, k):
        g = self.grudge['g'] * GRUDGE.get(k, 0) if self.grudge else 0.0
        eq = clamp(self.p['baseline'][k] + self.mood[k] + g + self.bias.get(k, 0.0))
        return min(eq, self.p['anger_ceiling']) if k == 'enfado' else eq

    def phase(self, now=None):
        now = self.clock() if now is None else now
        if self.flags['dnd']:
            return 'no_molestar'
        if self.flags['busy']:
            return 'ocupado'
        idle = None if self.last_interaction is None else now - self.last_interaction
        if self.waiting_since is not None and self.flags['chat_visible'] and now - self.waiting_since < self.p['waiting_s']:
            return 'esperando'
        if idle is not None and idle < self.p['conversing_s']:
            return 'conversando'
        if idle is not None and idle >= self.p['rest_after_s']:
            return 'descanso'
        return 'inactiva'

    # ── acontecimientos ──────────────────────────────────────────────────
    def event(self, name, cause=None, source='real', asked=False):
        """Registra un acontecimiento. Con el sistema en pausa se anota sin efecto."""
        if name not in EVENTS:
            raise ValueError(f'acontecimiento desconocido: {name}')
        self.tick()
        now = self.clock()
        label, deltas = EVENTS[name]
        deltas = dict(deltas)
        gr = self.grudge
        if name in ('inicio_conversacion', 'regreso'):
            self.engaged = 0
        if name == 'regreso':
            deltas['alegria'] *= self.p['return_joy'] * (1 - min(0.8, gr['g'] / 50.0)) if gr else self.p['return_joy']
        if gr and not self.paused:
            if name == 'disculpa':
                gr['g'] *= 1 - self.p['apology']
                gr['apologized'] = now
                gr['returned'] = gr.get('returned') or now
            elif name == 'mensaje' and gr.get('returned'):
                gr['g'] *= 1 - self.p['pleasant']       # una conversación normal también la va suavizando
        if name == 'mensaje':
            if gr and not gr.get('returned'):
                gr['returned'] = now                       # volviste: el resentimiento deja de crecer
            self.closed_at = None
        if name == 'chat_abierto':
            self.closed_at = None
        if name == 'despedida':
            self.farewell_t = now
            self.closed_at = None
        if name == 'respuesta_fallida':
            # error del proveedor: Rory no llegó a responder. Ni esperar respuesta ni cerrar el chat es abandonar.
            self.failed_turn = True
            self.waiting_since = None
            self.closed_at = None
        if name in ('respuesta_enviada', 'mensaje'):
            self.failed_turn = False
        if name == 'chat_cerrado' and self.flags['chat_visible'] and self._conversation_open(now) and not self.failed_turn \
                and not (self.flags['dnd'] or self.flags['busy']) and self._weight() >= 0.5:
            self.closed_at = now
        # efectos de contexto (fases)
        if name in ('mensaje', 'escribiendo', 'interaccion', 'juego', 'inicio_conversacion', 'regreso'):
            gap = None if self.last_interaction is None else now - self.last_interaction
            if name == 'mensaje' and (gap is None or gap >= self.p['back_after_s']):
                self.event('regreso' if gap is not None else 'inicio_conversacion', 'primer mensaje tras la inactividad', source)
            elif name == 'mensaje' and gap >= self.p['conversing_s'] and self.waiting_since is None:
                self.event('inicio_conversacion', 'mensaje tras una pausa', source)
            self.last_interaction = now
            self.waiting_since = None
            self.abandon_noted = False
            self.milestones.clear()
            if name == 'mensaje':
                self.engaged += 1
                self.farewell_t = None
        if name == 'respuesta_enviada':
            self.last_interaction = now
            self.waiting_since = now if self.farewell_t is None else None
            self.abandon_noted = False
            self.asked = bool(asked)
        if name in ('despedida', 'chat_cerrado', 'interrumpida'):
            self.waiting_since = None
        if name == 'interaccion':
            self.clicks.append(now)
            if len(self.clicks) == CLICK_BURST[0] and now - self.clicks[0] <= CLICK_BURST[1]:
                self.clicks.clear()
                self.event('insistencia', f'{CLICK_BURST[0]} clics en menos de {int(CLICK_BURST[1])} s', source)
        flag = {'ocupado': ('busy', True), 'libre': ('busy', False), 'no_molestar': ('dnd', True), 'molestar': ('dnd', False)}.get(name)
        if flag:
            self.flags[flag[0]] = flag[1]
        if name in ('chat_abierto', 'chat_cerrado'):
            self.flags['chat_visible'] = name == 'chat_abierto'
        # impulso con rendimiento decreciente
        n = sum(1 for t, e in self.recent if e == name and now - t < self.p['repeat_window'])
        k = 1.0 / (1.0 + 0.5 * n)
        self.recent.append((now, name))
        applied = {}
        if not self.paused:
            for var, d in deltas.items():
                d = clamp(d * k * self.p['sensitivity'][var], -self.p['event_clamp'], self.p['event_clamp'])
                self.pending[var] += d
                applied[var] = round(d, 2)
                self._contrib(var, label, d)
        entry = self._log('event', name, cause or label, deltas=applied, factor=round(k, 2), paused=self.paused, source=source)
        self.dirty = True
        return entry

    def _conversation_open(self, now):
        """¿Hay una conversación a medias? (intercambio reciente y sin despedida)"""
        return self.farewell_t is None and self.last_interaction is not None and (
            self.waiting_since is not None or now - self.last_interaction < self.p['conversing_s'])

    def _weight(self):
        """Implicación de la conversación: 1 mensaje suelto ≈ 0,2; varios con una pregunta pendiente → hasta 1,2."""
        return min(1.2, 0.2 * self.engaged + (0.3 if self.asked else 0.0))

    def _start_grudge(self, w, cause, t, left=None):
        target = w * self.p['grudge_max']
        if self.grudge and self.grudge['target'] >= target and not self.grudge.get('returned'):
            return
        g0 = self.grudge['g'] if self.grudge else 0.0
        self.grudge = {'g': g0, 'target': max(target, g0), 't0': t, 'w': round(w, 2), 'cause': cause, 'left': left or t}

    def system_pause(self, seconds, kind='suspensión', source='real'):
        """6.2-E: el equipo estuvo suspendido, apagado o desconectado. Es una ausencia neutral: lo que estaba
        pendiente (esperar respuesta, chat cerrado a medias) se da por terminado sin abandono ni resentimiento nuevo."""
        self.waiting_since = None
        self.closed_at = None
        self.abandon_noted = True
        self._log('event', 'pausa_sistema', f'{kind} de {int(seconds // 60)} min: ausencia neutral, no es abandono', source=source)
        self.dirty = True

    def set_flag(self, name, value, source='real'):
        ev = {('busy', True): 'ocupado', ('busy', False): 'libre', ('dnd', True): 'no_molestar', ('dnd', False): 'molestar',
              ('chat_visible', True): 'chat_abierto', ('chat_visible', False): 'chat_cerrado'}[(name, bool(value))]
        if self.flags.get(name) != bool(value):
            self.event(ev, source=source)

    # ── evolución en el tiempo ───────────────────────────────────────────
    def tick(self):
        """Avanza hasta ahora en pasos de 30 s como mucho (estable para cualquier intervalo). Devuelve los cambios de estado."""
        now = self.clock()
        dt_total = now - self.last_t
        if dt_total <= 0:
            return []
        if dt_total > self.p['offline_cap_s']:
            dt_total = self.p['offline_cap_s']
        changes = []
        t = now - dt_total
        while dt_total > 1e-6:
            dt = min(30.0, dt_total)
            t += dt
            if not self.paused:
                self._step(dt, t)
                changes += self._states(t)
                self._trail_add(t)
            dt_total -= dt
        self.last_t = now
        return changes

    def _drive(self, var, rate, dt, cap=None, floor=None, source=''):
        """Empuje continuo (puntos/min) con techo o suelo: nunca lleva la variable más allá."""
        x = self.v[var]
        d = rate * dt / 60.0
        if d > 0 and cap is not None:
            d = min(d, max(0.0, cap - x))
        if d < 0 and floor is not None:
            d = max(d, min(0.0, floor - x))
        if d:
            self.v[var] = clamp(x + d)
            self._contrib(var, source, d)

    def _step(self, dt, t):
        v, p = self.v, self.p
        before = dict(v)
        # 1 · impulsos pendientes (acontecimientos), liberados gradualmente
        budget = p['impulse_rate'] * dt
        for k in VARS:
            if self.pending[k]:
                d = max(-budget, min(budget, self.pending[k]))
                v[k] = clamp(v[k] + d)
                self.pending[k] -= d
                if abs(self.pending[k]) < 1e-3 or v[k] in (0.0, 100.0):
                    self.pending[k] = 0.0
        # 2 · fase actual (señales reales del sistema)
        ph = self.phase(t)
        en = v['energia'] / 100.0
        if ph == 'conversando':
            self._drive('aburrimiento', -3.0, dt, floor=5, source='conversación activa')
            self._drive('atencion', -3.0, dt, floor=10, source='conversación activa')
            self._drive('energia', -0.15, dt, floor=p['talk_energy_floor'], source='conversación activa')
            self._drive('curiosidad', 0.3, dt, cap=75, source='conversación activa')
        elif ph == 'esperando' and t - self.waiting_since >= p['wait_grace_s']:
            self._drive('paciencia', -p['wait_drain'], dt, floor=p['wait_floor'], source='esperando respuesta')
            self._drive('frustracion', 0.3, dt, cap=25, source='esperando respuesta')
        elif ph == 'inactiva':
            self._drive('aburrimiento', p['idle_boredom'] * (0.4 + 0.6 * en), dt, cap=70, source='inactividad')
            self._drive('atencion', p['idle_attention'], dt, cap=p['attention_cap'], source='inactividad')
        elif ph == 'ocupado':
            self._drive('aburrimiento', 0.12, dt, cap=40, source='usuario ocupado')
            self._drive('atencion', 0.08, dt, cap=45, source='usuario ocupado')
        elif ph == 'no_molestar':
            self._drive('atencion', -0.5, dt, floor=p['baseline']['atencion'] - 10, source='no molestar')
        elif ph == 'descanso':
            self._drive('energia', 0.4, dt, cap=95, source='descanso')
        # hitos: abandono (una vez) e inactividad (para poder explicar los cambios)
        if self.waiting_since is not None and not self.abandon_noted and self.flags['chat_visible'] \
                and t - self.waiting_since >= p['waiting_s'] and not (self.flags['dnd'] or self.flags['busy']):
            self.abandon_noted = True
            w = self._weight()
            if w < 0.25 or self.farewell_t is not None:      # un mensaje suelto ya respondido: terminó con normalidad
                self._log('event', 'fin_conversacion', 'la conversación terminó sin más (normal, no es rechazo)', t=t)
            else:
                cause = f'sin respuesta en {int(p["waiting_s"] // 60)} min con el chat abierto, sin despedida'
                self._schedule_event('conversacion_abandonada', cause, t, w)
                self._start_grudge(w, 'Conversación abandonada', t, self.waiting_since)
        if self.closed_at is not None and t - self.closed_at >= p['close_grace_s']:
            w = 0.6 * self._weight()
            left, self.closed_at = self.closed_at, None
            self.waiting_since = None
            if not (self.flags['dnd'] or self.flags['busy']):
                self._schedule_event('cierre_sin_despedida', 'cerró el chat a media conversación y no volvió', t, w)
                self._start_grudge(w, 'Chat cerrado sin despedida', t, left)
        gr = self.grudge
        if gr:
            age = t - gr['t0']
            if gr.get('returned'):
                hl = p['grudge_resolve_min'] * 60.0 / p['recovery']
            elif age > p['grudge_hold_s']:
                hl = p['grudge_resolve_min'] * 90.0 / p['recovery']   # sola, más despacio
            else:
                hl = None
            if hl:
                gr['g'] *= math.exp(-math.log(2) * dt / hl)
            elif age < p['grudge_build_s'] and not (self.flags['dnd'] or self.flags['busy']):
                gr['g'] += (gr['target'] - gr['g']) * (1 - math.exp(-dt / 600.0))
            if gr['g'] < 3.0 and (gr.get('returned') or age > p['grudge_hold_s']):
                self.grudge = None
                why = 'tras la disculpa y la conversación' if gr.get('apologized') else (
                    'tras volver a hablar' if gr.get('returned') else 'con el tiempo, sola')
                self._log('event', 'fin_resentimiento', why, t=t)
        if self.last_interaction is not None and ph in ('inactiva', 'descanso'):
            idle = t - self.last_interaction
            for m in (600, 3600, p['rest_after_s']):
                if idle >= m and m not in self.milestones:
                    self.milestones.add(m)
                    self._log('event', 'inactividad', f'{int(m // 60)} min sin interacción ({"descanso" if m >= p["rest_after_s"] else "inactividad, no rechazo"})',
                              t=t, source='simulado' if self.simulated else 'real')
        # 3 · influencia entre variables (puntos/min, solo por encima de umbrales)
        c = []
        if v['frustracion'] > 30:
            c.append(('enfado', 0.05 * p['irritability'] * (v['frustracion'] - 30), 'frustración acumulada', p['anger_ceiling']))
        if v['aburrimiento'] > 50:
            c += [('paciencia', -0.04 * (v['aburrimiento'] - 50), 'aburrimiento', None, p['baseline']['paciencia'] - 12),
                  ('atencion', 0.03 * (v['aburrimiento'] - 50), 'aburrimiento', p['attention_cap'])]
        if v['alegria'] > 60:
            c += [('enfado', -0.05 * (v['alegria'] - 60), 'alegría'), ('frustracion', -0.04 * (v['alegria'] - 60), 'alegría')]
        if v['energia'] < 30:
            c += [('curiosidad', -0.05 * (30 - v['energia']), 'cansancio'), ('alegria', -0.02 * (30 - v['energia']), 'cansancio')]
        if v['enfado'] > 50:
            c += [('paciencia', -0.05 * (v['enfado'] - 50), 'enfado', None, 35)]
        if v['enfado'] > 30:                    # enojada, lo demás pasa a segundo plano
            c += [('curiosidad', -0.06 * (v['enfado'] - 30), 'enfado', None, 25), ('alegria', -0.04 * (v['enfado'] - 30), 'enfado', None, 20)]
        if v['curiosidad'] > 60 and v['energia'] > 50:
            c.append(('aburrimiento', -0.03 * (v['curiosidad'] - 60), 'curiosidad'))
        for var, rate, src, *lim in c:          # (variable, ritmo, causa[, techo[, suelo]])
            lim += [None, None]
            self._drive(var, rate, dt, cap=lim[0], floor=lim[1], source=src)
        # 4 · recuperación natural hacia el equilibrio (rasgo + ánimo); la confianza acelera la del enfado
        for k in VARS:
            hl = p['half_life'][k] * 60.0 / p['recovery']
            if k == 'enfado':
                hl *= 1.5 - v['confianza'] / 100.0
                if self.grudge and not self.grudge.get('returned') and self.equilibrium(k) > v[k]:
                    hl *= 0.5                         # el resentimiento que crece se nota antes
            f = math.exp(-math.log(2) * dt / hl)
            eq = self.equilibrium(k)
            nv = eq + (v[k] - eq) * f
            if self.grudge and k in GRUDGE and (nv - v[k]) * GRUDGE[k] > 0:
                self._contrib(k, 'resentimiento', nv - v[k])     # el resentimiento empuja: queda como causa
            v[k] = nv
            for src in list(self.contrib[k]):
                self.contrib[k][src] *= f
                if abs(self.contrib[k][src]) < 0.05:
                    del self.contrib[k][src]
        # 5 · sin cambios bruscos: tope de velocidad para todo lo que no es un acontecimiento
        lim = p['max_rate'] * dt / 60.0 + p['impulse_rate'] * dt
        for k in VARS:
            d = v[k] - before[k]
            if abs(d) > lim:
                v[k] = before[k] + math.copysign(lim, d)
            v[k] = clamp(v[k])
        # 6 · ánimo: sigue despacio a las emociones (horas), acotado
        tau = p['mood_hours'] * 3600.0
        for k in VARS:
            g = self.grudge['g'] * GRUDGE.get(k, 0) if self.grudge else 0.0   # el resentimiento ya es memoria: no se cuenta dos veces
            target = clamp(v[k] - p['baseline'][k] - g - self.bias.get(k, 0.0), -p['mood_limit'], p['mood_limit'])   # la memoria tampoco
            self.mood[k] += (target - self.mood[k]) * (1 - math.exp(-dt / tau))
        self.dirty = True

    def _schedule_event(self, name, cause, t, w=1.0):
        label, deltas = EVENTS[name]
        deltas = {k: d * w for k, d in deltas.items()}
        for var, d in deltas.items():
            d *= self.p['sensitivity'][var]
            self.pending[var] += d
            self._contrib(var, label, d)
        self.recent.append((t, name))
        self._log('event', name, cause, t=t, deltas={k: round(d, 2) for k, d in deltas.items()},
                  source='simulado' if self.simulated else 'real')

    def _contrib(self, var, src, d):
        if src:
            self.contrib[var][src] = self.contrib[var].get(src, 0.0) + d

    # ── estados ──────────────────────────────────────────────────────────
    def scores(self):
        s = {k: clamp(f(self.v)) for k, (f, *_r) in STATES.items()}
        s['tranquila'] = clamp(100 - max(s['aburrida'], s['impaciente'], s['irritada'], s['enfadada'], s['cansada'], 0.6 * s['juguetona']))
        return s

    def _states(self, t):
        s = self.scores()
        active = set()
        for k, (_f, enter, leave, _vars) in STATES.items():
            if s[k] >= enter or (k in self.active and s[k] >= leave):
                active.add(k)
        if not active & {'aburrida', 'impaciente', 'irritada', 'enfadada', 'cansada'} and s['tranquila'] >= 45:
            active.add('tranquila')
        if not active:
            active.add('tranquila')
        if 'enfadada' in active:
            active.discard('irritada')                # enfadada incluye irritada
        changes = []
        for k in sorted(active - self.active):
            changes.append(self._log('state', k, self.cause_of(k), t=t, change='entra', score=round(s[k], 1)))
        for k in sorted(self.active - active):
            changes.append(self._log('state', k, self.cause_of(k, leaving=True), t=t, change='sale', score=round(s[k], 1)))
        self.active = active
        best = max(active, key=lambda k: s[k] + SALIENCE.get(k, 0))
        cur = self.predominant
        if cur not in active or s[best] + SALIENCE.get(best, 0) >= s[cur] + SALIENCE.get(cur, 0) + SWITCH_MARGIN:
            if best != cur:
                changes.append(self._log('state', best, self.cause_of(best), t=t, change='predomina', score=round(s[best], 1)))
            self.predominant = best
        for ch in changes:
            for cb in self.listeners:
                try:
                    cb(ch, self)
                except Exception:  # noqa: BLE001
                    pass
        return changes

    def cause_of(self, state, leaving=False):
        """Fuente que más ha empujado las variables del estado en la dirección del cambio."""
        if state == 'tranquila':
            vars_, sign = ('aburrimiento', 'paciencia', 'enfado', 'frustracion', 'energia'), 0
        else:
            vars_ = STATES[state][3]
            sign = -1 if state in ('impaciente', 'cansada') else 1
            if leaving:
                sign = -sign
        best, val = None, 0.0
        for var in vars_:
            for src, d in self.contrib[var].items():
                score = d * sign if sign else abs(d)
                if score > val:
                    best, val = src, score
        return best or ('recuperación natural' if leaving or state == 'tranquila' else 'evolución gradual')

    # ── consultas ────────────────────────────────────────────────────────
    def outlook(self):
        """Estado que se verá en cuanto se liberen los impulsos ya decididos (para el diálogo: sin ir un mensaje por
        detrás). No modifica nada."""
        self.tick()
        now = self.clock()
        saved = self.v
        self.v = {k: clamp(saved[k] + self.pending[k]) for k in VARS}
        try:
            s = self.scores()
        finally:
            self.v = saved
        active = {k for k, (_f, enter, leave, _v) in STATES.items() if s[k] >= enter or (k in self.active and s[k] >= leave)}
        if 'enfadada' in active:
            active.discard('irritada')
        if not active & {'aburrida', 'impaciente', 'irritada', 'enfadada', 'cansada'}:
            active.add('tranquila')
        sal = lambda k: s[k] + SALIENCE.get(k, 0)
        best = max(active, key=sal)
        pred = self.predominant if self.predominant in active and sal(best) < sal(self.predominant) + SWITCH_MARGIN else best
        cause = self.cause_of(pred) if pred != 'tranquila' else None
        ago = None
        if self.grudge and (cause == 'resentimiento' or pred in ('impaciente', 'irritada', 'enfadada')):
            cause, ago = self.grudge['cause'], now - self.grudge.get('left', self.grudge['t0'])
        elif cause:
            ago = next((now - e['t'] for e in reversed(self.log) if e['kind'] == 'event' and e['label'] == cause), None)
        last = {e['name']: now - e['t'] for e in self.log if e['kind'] == 'event' and not e.get('paused')}
        return {'predominant': pred, 'intensity': round(s[pred], 1), 'active': sorted(active, key=lambda k: -s[k]),
                'cause': cause, 'cause_ago': ago, 'returned': last.get('regreso', 1e9) < 300,
                'apologized': bool(self.grudge and self.grudge.get('apologized')) or last.get('disculpa', 1e9) < 600}

    def snapshot(self, log_n=40):
        self.tick()
        s = self.scores()
        now = self.clock()
        return {
            'values': {k: round(self.v[k], 1) for k in VARS}, 'equilibrium': {k: round(self.equilibrium(k), 1) for k in VARS},
            'baseline': dict(self.p['baseline']), 'mood': {k: round(self.mood[k], 1) for k in VARS}, 'labels': LABELS,
            'pending': {k: round(self.pending[k], 1) for k in VARS if abs(self.pending[k]) >= 0.1},
            'predominant': self.predominant, 'intensity': round(s[self.predominant], 1),
            'states': sorted(({'state': k, 'label': STATE_LABELS[k], 'score': round(s[k], 1)} for k in self.active), key=lambda x: -x['score']),
            'scores': {k: round(x, 1) for k, x in s.items()}, 'state_labels': STATE_LABELS,
            'phase': self.phase(now), 'flags': dict(self.flags), 'paused': self.paused, 'simulated': self.simulated,
            'grudge': None if not self.grudge else {'level': round(self.grudge['g'], 1), 'cause': self.grudge['cause'],
                                                    'since_s': round(now - self.grudge['t0']), 'returned': bool(self.grudge.get('returned')),
                                                    'apologized': bool(self.grudge.get('apologized'))},
            'engaged': self.engaged,
            'idle_s': None if self.last_interaction is None else round(now - self.last_interaction),
            'log': list(self.log)[-log_n:][::-1] if log_n > 0 else [], 'now': now,
            'cause': self.cause_of(self.predominant), 'since_s': self._since(now), 'trend': self.trend(),
        }

    # ── lectura para el indicador del chat (solo consulta: no cambia ninguna regla) ──
    def _since(self, now):
        """Segundos desde que el estado predominante actual empezó a predominar (None si ya no está en el registro)."""
        for e in reversed(self.log):
            if e.get('kind') == 'state' and e.get('change') == 'predomina':
                return round(now - e['t']) if e['name'] == self.predominant else None
        return None

    def _trail_add(self, t):
        if not self.trail or t - self.trail[-1][0] >= 29.9:
            self.trail.append((t, self.scores()))

    def trend(self):
        """Hacia dónde va la alteración del estado predominante: 'aumentando', 'estable' o 'recuperandose'.
        Compara su intensidad actual con la de hace hasta 10 min (registro interno) y con los impulsos pendientes.
        En calma se mide la alteración (100 − tranquila). Solo consulta: no cambia nada."""
        k = self.predominant
        alt = (lambda sc: 100 - sc[k]) if k == 'tranquila' else (lambda sc: sc[k])
        now_s = self.scores()
        cur = alt(now_s)
        saved = self.v
        self.v = {j: clamp(saved[j] + self.pending[j]) for j in VARS}
        try:
            soon = alt(self.scores())
        finally:
            self.v = saved
        t = self.clock()
        past = next((sc for tt, sc in self.trail if t - tt <= 600), None)   # hasta ~10 min atrás
        delta = (soon - cur) + (cur - alt(past) if past else 0.0)
        if delta > 2:
            return 'aumentando'
        if delta < -2:
            return 'recuperandose'
        return 'estable'

    def _log(self, kind, name, cause, t=None, source=None, **extra):
        e = {'t': round(self.clock() if t is None else t, 1), 'kind': kind, 'name': name,
             'label': EVENTS[name][0] if kind == 'event' and name in EVENTS else STATE_LABELS.get(name, name), 'cause': cause,
             'source': source or ('simulado' if self.simulated else 'real'), **extra}
        self.log.append(e)
        return e

    def pause(self, paused):
        self.tick()
        self.paused = bool(paused)
        self.last_t = self.clock()
        self._log('system', 'pausa' if paused else 'reanuda', 'pausado a mano' if paused else 'reanudado a mano')
        self.dirty = True

    # ── persistencia (solo el sistema real) ──────────────────────────────
    def save(self):
        if not self.path or self.simulated:
            return
        data = {'schema': 'rory-emotions/1', 'saved_at': self.clock(), 'v': self.v, 'mood': self.mood, 'pending': self.pending,
                'flags': {'dnd': self.flags['dnd']}, 'paused': self.paused, 'last_interaction': self.last_interaction,
                'active': sorted(self.active), 'predominant': self.predominant, 'log': list(self.log)[-60:],
                'grudge': self.grudge, 'farewell_t': self.farewell_t}
        tmp = self.path.with_suffix('.tmp')
        tmp.write_text(json.dumps(data, ensure_ascii=False))
        os.replace(tmp, self.path)
        self.dirty = False

    def load(self):
        try:
            raw = self.path.read_text()
        except OSError:
            return False
        try:
            d = json.loads(raw)
        except ValueError:
            d = None
        if not isinstance(d, dict) or d.get('schema') != 'rory-emotions/1':
            if d is not None or raw.strip():
                self._quarantine(raw)
            return False
        keep = copy.deepcopy({k: v for k, v in self.__dict__.items() if k not in ('clock', 'listeners', 'path')})
        try:
            self._apply_loaded(d)
        except (TypeError, ValueError, AttributeError, KeyError, OverflowError):
            # E1: estado con tipos o valores imposibles → se conserva una copia y se arranca con el estado inicial
            self.__dict__.update(keep)
            self._quarantine(raw)
            return False
        return True

    def _quarantine(self, raw):
        try:
            q = self.path.with_name(self.path.name + '.defectuoso-' + time.strftime('%Y%m%d-%H%M%S'))
            q.write_text(raw)
            os.chmod(q, 0o600)
        except OSError:
            pass

    def _apply_loaded(self, d):
        def fin(x):
            x = float(x)
            if not math.isfinite(x):
                raise ValueError('valor no finito')
            return x
        for k in VARS:
            self.v[k] = clamp(fin(d['v'].get(k, self.v[k])))
            self.mood[k] = clamp(fin(d['mood'].get(k, 0)), -self.p['mood_limit'], self.p['mood_limit'])
            self.pending[k] = fin(d.get('pending', {}).get(k, 0))
        self.flags['dnd'] = bool(d.get('flags', {}).get('dnd'))
        self.paused = bool(d.get('paused'))
        self.last_interaction = d.get('last_interaction')
        self.active = set(d.get('active') or ['tranquila']) & (set(STATES) | {'tranquila'}) or {'tranquila'}
        self.predominant = d.get('predominant') if d.get('predominant') in self.active else 'tranquila'
        lg = d.get('log') or []
        if not isinstance(lg, list):
            raise TypeError('registro inválido')
        self.log.extend(e for e in lg if isinstance(e, dict))
        gr = d.get('grudge')
        if isinstance(gr, dict) and isinstance(gr.get('g'), (int, float)) and isinstance(gr.get('t0'), (int, float)):
            self.grudge = {**gr, 'g': clamp(float(gr['g']), 0, 100), 'target': clamp(float(gr.get('target', gr['g'])), 0, 100)}
        self.farewell_t = d.get('farewell_t')
        # el núcleo estuvo apagado: ese tiempo cuenta como ausencia (recupera y descansa), nunca como rechazo
        self.last_t = min(float(d.get('saved_at') or self.clock()), self.clock())
        if self.clock() - self.last_t > 600:      # 6.2-E: queda anotado como ausencia neutral
            self.system_pause(self.clock() - self.last_t, 'núcleo apagado')
        self.tick()

    def sandbox(self, clock):
        """Copia para simular: mismo estado, reloj propio, sin archivo ni oyentes. Lo que pase en ella no toca este."""
        sb = Emotions.__new__(Emotions)
        sb.__dict__.update(copy.deepcopy({k: v for k, v in self.__dict__.items() if k not in ('clock', 'listeners', 'path')}))
        sb.clock, sb.listeners, sb.path, sb.simulated = clock, [], None, True
        sb.last_t = clock()
        if sb.last_interaction is not None:
            sb.last_interaction = clock() - (self.clock() - self.last_interaction)
        shift = clock() - self.clock()
        for attr in ('waiting_since', 'farewell_t', 'closed_at'):
            if getattr(sb, attr) is not None:
                setattr(sb, attr, getattr(sb, attr) + shift)
        if sb.grudge:
            for k in ('t0', 'returned', 'apologized', 'left'):
                if sb.grudge.get(k):
                    sb.grudge[k] += shift
        sb.log = deque([dict(e, copia=True) for e in list(self.log)[-5:]], maxlen=self.log.maxlen)
        sb._log('system', 'simulacion', 'inicio de la simulación (copia del estado real)')
        return sb


class SimClock:
    """Reloj manual para simulaciones y pruebas: avanza solo cuando se le pide."""

    def __init__(self, t=1_000_000.0):
        self.t = t

    def __call__(self):
        return self.t

    def advance(self, seconds):
        self.t += seconds
