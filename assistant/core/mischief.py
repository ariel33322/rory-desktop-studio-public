"""Motor de travesuras de Rory (fase 6.3-A). Lógica pura y local: sin IA, sin E/S salvo su propio estado, sin GTK.

Decide QUÉ travesura haría Rory (o ninguna) a partir de lo que ya existe: estado emocional real (6.2-A), rasgos
(6.2-B), iniciativa propia (6.2-C: si está desactivada, tampoco hay travesuras), expresión (6.2-D) y memoria emocional
(6.2-E: la confianza acumulada modula cuánto se atreve). No hace ninguna llamada a la IA.

Quien ejecuta es el núcleo, y solo pidiéndoselo al cerebro de vida del avatar (`life-suggest` con `prank`): no hay un
segundo sistema de autonomía. En 6.3-A solo está implementado «celebrar una travesura» (gestos originales en el sitio,
sin tocar el puntero, las ventanas ni la alabarda); el resto del catálogo queda declarado, INACTIVO y bloqueado con el
motivo «no implementado (fase 6.3-X)»: el motor nunca lo elige fuera del simulador.

Contra la repetición y el exceso: probabilidad de no actuar siempre presente, tiempo mínimo global, límite por hora,
recuperación por travesura, habituación (cada repetición en 6 h pesa menos), variedad (penaliza la misma categoría) y
una sola travesura a la vez (nunca se acumulan pendientes; si el avatar no confirma, caduca sola).
"""
import json
import math
import os
import random
import re
import time
from collections import deque

from . import paths

FILE = 'travesuras.json'           # ajustes (en ~/.config/rory-assistant/)
STATE_FILE = 'travesuras.json'     # historial y recuperación (en ~/.local/state/rory-assistant/)
STATES = ('tranquila', 'alegre', 'juguetona', 'curiosa', 'aburrida', 'impaciente', 'irritada', 'enfadada', 'cansada')


class Prank:
    def __init__(self, name, label, category, status, phase, requires, emotions, duration, intensity, animations,
                 priority, permissions, cancel, recovery, cooldown_s, life=None, reversible=False, default_on=True, help='',
                 follow_up=False):
        self.name, self.label, self.category = name, label, category
        self.status, self.phase = status, phase              # 'disponible' | 'no_implementado'; fase que lo implementa
        self.requires = tuple(requires)                      # condiciones de contexto (ver REQUIREMENTS)
        self.emotions = dict(emotions)                       # estado → afinidad 0–1 (ausente = incompatible)
        self.duration = duration                             # (mín, máx) segundos
        self.intensity = intensity                           # 1 suave · 2 media · 3 alta
        self.animations = tuple(animations)                  # huecos de Rory Animation Studio, por preferencia
        self.priority, self.cooldown_s = priority, cooldown_s
        self.permissions = tuple(permissions)                # ajustes de vida del avatar que deben estar activos
        self.cancel, self.recovery = cancel, recovery        # cómo se cancela y cómo recupera la postura
        self.life = life                                     # comportamiento del cerebro de vida que lo ejecuta
        self.reversible, self.default_on, self.help = reversible, default_on, help
        self.follow_up = follow_up    # continuación de otra travesura: no cuenta en el tiempo mínimo ni en el límite por hora

    @property
    def implemented(self):
        return self.status == 'disponible'

    def describe(self):
        return {'name': self.name, 'label': self.label, 'category': self.category, 'status': self.status,
                'phase': self.phase, 'implemented': self.implemented, 'requires': [REQUIREMENTS[r] for r in self.requires],
                'emotions': self.emotions, 'duration': list(self.duration), 'intensity': self.intensity,
                'intensity_label': INTENSITY_LABEL[self.intensity], 'animations': list(self.animations),
                'priority': self.priority, 'permissions': list(self.permissions), 'cancel': self.cancel,
                'recovery': self.recovery, 'cooldown_s': self.cooldown_s, 'reversible': self.reversible,
                'default_on': self.default_on, 'help': self.help, 'follow_up': self.follow_up}


INTENSITY_LABEL = {1: 'suave', 2: 'media', 3: 'alta'}
REQUIREMENTS = {
    'avatar': 'avatar visible y con vida autónoma',
    'stand': 'de pie',
    'floor': 'sobre el suelo (no en el aire ni sobre una ventana)',
    'pointer': 'puntero visible y cerca de Rory',
    'window': 'una ventana normal visible cerca',
    'floating': 'una ventana flotante autorizada',
    'recent_prank': 'una travesura terminada hace menos de 90 s',
}
CATEGORIES = {'puntero': 'Puntero', 'ventanas': 'Ventanas', 'alabarda': 'Alabarda', 'celebracion': 'Celebración'}
STOP_POINTER = 'se detiene al instante; nunca mueve ni captura el puntero real'
BACK_STAND = 'vuelve a su reposo de pie en el sitio (sin saltos)'

CATALOG = [
    Prank('perseguir_puntero', 'Perseguir el puntero', 'puntero', 'disponible', '6.3-B', ('avatar', 'stand', 'floor', 'pointer'),
          {'juguetona': 1.0, 'alegre': 0.7, 'aburrida': 0.6, 'curiosa': 0.5}, (4, 45), 2, ('walk', 'run', 'hop_joy'),
          0.6, ('allow_cursor_play', 'allow_walk'), STOP_POINTER + '; detiene la marcha donde esté', BACK_STAND, 900,
          life='prank_chase', help='Camina o corre detrás del puntero por el suelo y se rinde si no lo alcanza. Solo mira dónde está; no lo toca.'),
    Prank('atrapar_puntero', 'Atrapar el puntero (visual)', 'puntero', 'disponible', '6.3-B', ('avatar', 'stand', 'floor', 'pointer'),
          {'juguetona': 1.0, 'alegre': 0.6, 'curiosa': 0.5}, (2, 9), 2, ('cursor_catch', 'idle'),
          0.55, ('allow_cursor_play',), STOP_POINTER, BACK_STAND, 900, life='prank_catch',
          help='Hace como que lo atrapa con las manos. Es solo una animación: el puntero sigue siendo tuyo.'),
    Prank('golpear_puntero', 'Golpear el puntero (visual)', 'puntero', 'disponible', '6.3-B', ('avatar', 'stand', 'pointer'),
          {'juguetona': 0.9, 'aburrida': 0.5, 'impaciente': 0.5, 'irritada': 0.3}, (1, 6), 2, ('swat_r', 'swat_l'),
          0.5, ('allow_cursor_play',), STOP_POINTER, BACK_STAND, 600, life='prank_swat',
          help='Un manotazo juguetón hacia el puntero cuando revolotea cerca. No lo mueve.'),
    Prank('asomarse_ventana', 'Asomarse por una ventana', 'ventanas', 'disponible', '6.3-C', ('avatar', 'window'),
          {'curiosa': 1.0, 'aburrida': 0.6, 'juguetona': 0.5, 'tranquila': 0.3}, (8, 180), 1, ('window_peek', 'look_around', 'walk'),
          0.5, ('allow_perch',), 'se esconde, sale de detrás de la ventana (o baja del borde) y vuelve a su capa normal',
          'regresa al suelo, fuera de la ventana, delante de todo', 1200, life='prank_peek',
          help='Se esconde detrás de una ventana y se asoma por un lateral o colgada del borde superior. No lee ni mira su contenido, ni cambia su foco, orden o tamaño.'),
    Prank('sentarse_ventana', 'Sentarse sobre una ventana', 'ventanas', 'disponible', '6.3-C', ('avatar', 'window'),
          {'tranquila': 0.5, 'aburrida': 0.6, 'cansada': 0.6, 'juguetona': 0.4}, (10, 190), 1, ('sit_edge_down', 'sit_edge_swing', 'sit_edge_up'),
          0.4, ('allow_perch',), 'se queda sentada en el borde (postura segura, sigue a la ventana)', 'baja al suelo con el salto de bajada existente', 1800,
          life='prank_sit',
          help='Como travesura: se sienta justo en la ventana activa y balancea las piernas. Distinto del «posarse» normal.'),
    Prank('empujar_ventana', 'Empujar una ventana flotante autorizada', 'ventanas', 'disponible', '6.3-C',
          ('avatar', 'stand', 'floor', 'floating'), {'juguetona': 0.9, 'aburrida': 0.7, 'impaciente': 0.4}, (3, 60), 3,
          ('walk', 'window_cursor_play', 'mischief'), 0.45, (),
          'suelta la ventana donde esté; si la mueves tú, se respeta tu posición',
          'la posición original queda guardada para «Restaurar ventanas desplazadas»', 3600,
          reversible=True, default_on=False, life='prank_push',
          help='Empuja unos centímetros una ventana flotante que hayas autorizado, y puede devolverla. Nunca la cierra.'),
    Prank('invocar_alabarda', 'Invocar y guardar la alabarda', 'alabarda', 'no_implementado', '6.3-D', ('avatar', 'stand'),
          {'juguetona': 0.6, 'alegre': 0.5, 'aburrida': 0.5, 'curiosa': 0.3}, (3, 6), 1, ('halberd_summon', 'halberd_store'),
          0.4, ('allow_halberd',), 'guarda la alabarda al instante', 'guarda la alabarda y vuelve a su reposo de pie', 1200,
          help='La hace aparecer y desaparecer con un gesto.'),
    Prank('apoyarse_alabarda', 'Apoyarse sobre la alabarda', 'alabarda', 'no_implementado', '6.3-D', ('avatar', 'stand', 'floor'),
          {'cansada': 0.7, 'aburrida': 0.6, 'tranquila': 0.5, 'impaciente': 0.4}, (10, 40), 1, ('halberd_summon', 'halberd_lean', 'halberd_store'),
          0.35, ('allow_halberd',), 'se incorpora y guarda la alabarda', 'se incorpora, guarda la alabarda y vuelve a su reposo', 1800,
          help='Se apoya en la alabarda como quien espera.'),
    Prank('jugar_alabarda', 'Jugar con la alabarda', 'alabarda', 'no_implementado', '6.3-D', ('avatar', 'stand', 'floor'),
          {'juguetona': 1.0, 'alegre': 0.7, 'aburrida': 0.6}, (3, 8), 2, ('halberd_twirl',),
          0.5, ('allow_halberd',), 'detiene el giro y guarda la alabarda', 'guarda la alabarda y vuelve a su reposo de pie', 1200,
          help='La hace girar con soltura. Reutiliza el giro original.'),
    Prank('cortes_golpes', 'Simular cortes y golpes', 'alabarda', 'no_implementado', '6.3-D', ('avatar', 'stand', 'floor'),
          {'juguetona': 0.7, 'alegre': 0.5, 'irritada': 0.4, 'impaciente': 0.4}, (3, 8), 3, ('halberd_use',),
          0.45, ('allow_halberd',), 'detiene el movimiento y guarda la alabarda', 'guarda la alabarda y vuelve a su reposo de pie', 1800,
          help='Cortes al aire, lejos de todo. Nunca contra ventanas ni contra el puntero.'),
    Prank('celebrar', 'Celebrar una travesura', 'celebracion', 'disponible', '6.3-A', ('avatar', 'recent_prank'),
          {'alegre': 1.0, 'juguetona': 1.0, 'curiosa': 0.4, 'tranquila': 0.4, 'aburrida': 0.3, 'impaciente': 0.2},
          (2, 5), 1, ('pranks', 'mischief', 'laugh', 'hop_joy'), 0.7, (),
          'vuelve al reposo de su postura al instante', 'reposo de la postura actual (de pie, en el suelo o en el borde)', 300,
          life='prank_celebrate', follow_up=True,
          help='Una risita traviesa tras salirse con la suya. Solo gestos originales, en el sitio.'),
]
BY_NAME = {p.name: p for p in CATALOG}

DEFAULTS = {
    'enabled': True,           # interruptor general
    'frequency': 40,           # 0–100: cuánto le cuesta pasar de las ganas al acto
    'intensity': 50,           # 0–100: hasta qué intensidad se permite (suave / media / alta)
    'min_interval_min': 15,    # minutos mínimos entre travesuras
    'max_per_hour': 3,
    'behaviors': {p.name: p.default_on for p in CATALOG},
    # 6.3-B: travesuras con el puntero
    'detect_cm': 90,           # a qué distancia de su cabeza «nota» el puntero (atrapar, golpear)
    'chase_max_s': 15,         # persecución máxima antes de rendirse
    'chase_speed': 60,         # 0–100: < 34 solo camina; más alto, corre antes
    'effects': True,           # efecto visual del impacto
    'effects_intensity': 60,
    'frequencies': {p.name: 50 for p in CATALOG},   # frecuencia propia de cada travesura (50 = neutra)
}
POINTER_KEYS = ('detect_cm', 'chase_max_s', 'chase_speed', 'effects', 'effects_intensity')
DEFAULTS.update({
    # 6.3-C: ventanas
    'window_max_s': 40,        # duración máxima de asomarse y de sentarse
    'push_max_px': 120,        # distancia máxima que empuja una ventana
    'push_speed': 80,          # px/s
    'push_allow': [],          # permisos PERSISTENTES por aplicación para empujar: [{'app': clase}] (W2)
    'push_allow_pending': [],  # reglas «solo esta ventana» antiguas (clase + título): ya no autorizan; para reconfirmar
    'window_exclude': [],      # clases de aplicaciones que nunca se usan (además de las del sistema)
})
WINDOW_KEYS = ('window_max_s', 'push_max_px', 'push_speed', 'push_allow', 'push_allow_pending', 'window_exclude')
CLASS_RE = re.compile(r'^[\w.+@:/ -]{1,120}$')
LIMITS = {'frequency': (0, 100), 'intensity': (0, 100), 'min_interval_min': (2, 240), 'max_per_hour': (0, 12),
          'detect_cm': (40, 250), 'chase_max_s': (5, 40), 'chase_speed': (0, 100), 'effects_intensity': (0, 100),
          'window_max_s': (10, 180), 'push_max_px': (20, 400), 'push_speed': (20, 250)}
META = [
    ('enabled', 'Travesuras', 'Rory puede hacer pequeñas travesuras visuales por su cuenta. Nunca toca tu teclado, tus clics ni tus archivos.'),
    ('frequency', 'Frecuencia', 'Alta: hace travesuras con menos motivo. Baja: solo cuando tiene muchas ganas.'),
    ('intensity', 'Intensidad', 'Hasta dónde llega: suaves (gestos), medias (puntero) o altas (empujar ventanas, golpes con la alabarda).'),
    ('min_interval_min', 'Tiempo mínimo entre travesuras (min)', 'Nunca hará una travesura más seguido.'),
    ('max_per_hour', 'Límite por hora', 'Travesuras por hora como máximo.'),
]
POINTER_META = [
    ('detect_cm', 'Distancia de detección (cm)', 'A qué distancia de su cabeza nota el puntero para atraparlo o darle un manotazo.'),
    ('chase_max_s', 'Persecución máxima (s)', 'Si no lo alcanza en este tiempo, se rinde.'),
    ('chase_speed', 'Velocidad de persecución', 'Baja: solo camina. Alta: corre antes y salta si lo tiene justo encima.'),
    ('effects', 'Efectos visuales', 'Un destello discreto al tocar el puntero. Nunca bloquea clics.'),
    ('effects_intensity', 'Intensidad de los efectos', 'Tamaño y brillo del destello.'),
]
WINDOW_META = [
    ('window_max_s', 'Duración máxima (s)', 'Cuánto puede durar como mucho asomarse o sentarse sobre una ventana.'),
    ('push_max_px', 'Distancia máxima de empuje (px)', 'Cuánto puede desplazar una ventana autorizada en una travesura.'),
    ('push_speed', 'Velocidad de empuje (px/s)', 'Arranca despacio, como si pesara, y nunca pasa de esta velocidad.'),
]
RECENT_PRANK_S = 90
HAB_WINDOW_S = 6 * 3600
PENDING_GRACE_S = 30           # si el avatar no confirma el final en duración máx. + esto, la travesura caduca
RELATION = {'nueva': 0.7, 'conocida': 0.85, 'cercana': 1.0, 'íntima': 1.1, None: 0.9}


def max_level(intensity):
    return 1 if intensity < 34 else 2 if intensity < 67 else 3


def clean(cfg):
    out = dict(DEFAULTS, behaviors=dict(DEFAULTS['behaviors']), frequencies=dict(DEFAULTS['frequencies']),
               push_allow=[], push_allow_pending=[], window_exclude=[])
    for k, v in (cfg or {}).items():
        if k not in DEFAULTS:
            raise ValueError(f'opción desconocida: {k}')
        if k == 'push_allow':
            if not isinstance(v, list) or len(v) > 50:
                raise ValueError('push_allow: lista de hasta 50 permisos')
            lst = []
            for e in v:
                if not isinstance(e, dict) or not isinstance(e.get('app'), str) or not CLASS_RE.match(e['app']):
                    raise ValueError('push_allow: cada permiso necesita «app» (la clase de la aplicación)')
                if e.get('title'):
                    # W2: el permiso de UNA ventana es temporal y va ligado a su identidad (mischief.allow_window);
                    # un título nunca es una autorización
                    raise ValueError('push_allow: solo permisos de aplicación; para una sola ventana usa «Solo esta ventana»')
                if {'app': e['app']} not in lst:
                    lst.append({'app': e['app']})
            out['push_allow'] = lst
        elif k == 'push_allow_pending':
            if not isinstance(v, list) or len(v) > 50:
                raise ValueError('push_allow_pending: lista')
            out['push_allow_pending'] = [{'app': str(e.get('app'))[:120], 'title': str(e.get('title') or '')[:80]}
                                         for e in v if isinstance(e, dict) and isinstance(e.get('app'), str)]
        elif k == 'window_exclude':
            if not isinstance(v, list) or len(v) > 100 or not all(isinstance(x, str) and CLASS_RE.match(x) for x in v):
                raise ValueError('window_exclude: lista de clases de aplicación')
            out['window_exclude'] = sorted(set(v))
        elif k == 'frequencies':
            if not isinstance(v, dict):
                raise ValueError('frequencies: debe ser un objeto')
            out['frequencies'] = dict(DEFAULTS['frequencies'])
            for n, f in v.items():
                if n not in BY_NAME:
                    raise ValueError(f'travesura desconocida: {n}')
                if isinstance(f, bool) or not isinstance(f, (int, float)) or f != f:
                    raise ValueError(f'{n}: la frecuencia debe ser un número')
                out['frequencies'][n] = int(round(min(100, max(0, f))))
        elif k == 'behaviors':
            if not isinstance(v, dict):
                raise ValueError('behaviors: debe ser un objeto')
            for n, on in v.items():
                if n not in BY_NAME:
                    raise ValueError(f'travesura desconocida: {n}')
                if not isinstance(on, bool):
                    raise ValueError(f'{n}: debe ser verdadero o falso')
                out['behaviors'][n] = on
        elif isinstance(DEFAULTS[k], bool):
            if not isinstance(v, bool):
                raise ValueError(f'{k}: debe ser verdadero o falso')
            out[k] = v
        else:
            if isinstance(v, bool) or not isinstance(v, (int, float)) or v != v:
                raise ValueError(f'{k}: debe ser un número')
            lo, hi = LIMITS[k]
            out[k] = int(round(min(hi, max(lo, v))))
    return out


def merge(cur, ch):
    ch = dict(ch or {})
    for k in ('behaviors', 'frequencies'):
        if k in ch:
            ch[k] = {**cur[k], **(ch[k] or {})}
    return clean({**cur, **ch})


def migrate(cfg):
    """W2: las reglas antiguas «solo esta ventana» (clase + título) autorizaban por subcadena del título, y con título
    vacío a toda la aplicación. Sin ampliar nada: las de título vacío ya actuaban como permiso de aplicación y se
    conservan así; las de título NO autorizan nada y quedan en `push_allow_pending` para volver a confirmar."""
    if not isinstance(cfg, dict) or not isinstance(cfg.get('push_allow'), list):
        return cfg
    keep, pend = [], list(cfg.get('push_allow_pending') or [])
    for e in cfg['push_allow']:
        if isinstance(e, dict) and e.get('title'):
            pend.append({'app': e.get('app'), 'title': e['title']})
        elif isinstance(e, dict):
            keep.append({'app': e.get('app')})
    return dict(cfg, push_allow=keep, push_allow_pending=pend)


def load():
    try:
        return clean(migrate(json.loads((paths.CONFIG / FILE).read_text()).get('config')))
    except (OSError, ValueError, AttributeError, TypeError):
        return clean(None)


def save(cfg):
    c = clean(cfg)
    _write(paths.CONFIG / FILE, {'schema': 'rory-mischief/1', 'config': c, 'updated': time.time()})
    return c


def reset():
    try:
        (paths.CONFIG / FILE).unlink()
    except FileNotFoundError:
        pass
    return clean(None)


def _write(f, obj):
    tmp = f.with_suffix('.tmp')
    tmp.write_text(json.dumps(obj, ensure_ascii=False, indent=1))
    os.chmod(tmp, 0o600)
    os.replace(tmp, f)


def ago_text(s):
    return f'{int(s)} s' if s < 90 else f'{int(s // 60)} min' if s < 5400 else f'{s / 3600:.1f} h'.replace('.', ',')


# ── contexto ─────────────────────────────────────────────────────────────
def context_from(em, traits, *, autonomy_on=True, relation=None, generating=False, voice_active=False, life=None, connected=True):
    """Contexto de decisión con señales reales (o de una simulación). `life` es el estado de vida del avatar (`life`)."""
    st = em.outlook()
    now = em.clock()
    life = life or {}
    return {'state': st['predominant'], 'emo_intensity': float(st['intensity']), 'active': st['active'],
            't': {k: x / 100.0 for k, x in traits.items()}, 'phase': em.phase(now), 'paused': em.paused,
            'dnd': em.flags['dnd'], 'busy': em.flags['busy'], 'autonomy_on': autonomy_on, 'relation': relation,
            'generating': generating, 'voice_active': voice_active, 'connected': connected, 'life': life}


def avatar_facts(life):
    """Lo que el contexto del avatar permite comprobar (para requisitos y permisos)."""
    s = life.get('settings') or {}
    b = life.get('brain') or {}
    return {'available': bool(life.get('available') and life.get('running')), 'visible': life.get('visible', True),
            'life_on': bool(s.get('enabled')), 'grabbed': bool(life.get('grabbed')), 'posture': life.get('posture'),
            'support': (life.get('support') or {}).get('kind'), 'busy_plan': life.get('plan'),
            'engaged': bool(b.get('engaged')), 'settings': s, 'clips': set(life.get('clips') or ()),
            'pointer': life.get('pointer'), 'windows': life.get('windows')}


def pointer_block(name, ptr, cfg):
    """6.3-B: ¿el puntero real (posición leída por el avatar) permite esta travesura ahora? None = sí.
    `ptr` viene del avatar (`life` → `pointer`); si el avatar no lo informa, no se arriesga."""
    if not isinstance(ptr, dict) or not ptr.get('on'):
        return 'el puntero no está en su monitor'
    detect = cfg['detect_cm'] / 100.0
    if name == 'perseguir_puntero':
        if ptr.get('dist_m', 0) <= detect:
            return 'el puntero ya está a su lado'
        if ptr.get('dist_m', 99) > 6:
            return 'el puntero está demasiado lejos'
        if ptr.get('height_m', 0) > ptr.get('reach_top_m', 1.6) + 0.7:
            return 'el puntero está demasiado alto para alcanzarlo'
        return None
    if ptr.get('dist_m', 99) > detect:
        return 'el puntero no está cerca'
    if not ptr.get('reachable'):
        return 'el puntero está fuera del alcance de sus manos'
    if name == 'atrapar_puntero' and ptr.get('idle_s', 0) < 0.6:
        return 'el puntero se está moviendo'
    return None


def window_block(name, info, cfg):
    """6.3-C: ¿hay una ventana adecuada (según el avatar) y permitida (según tus ajustes)? None = sí."""
    if not isinstance(info, dict) or 'open' not in info:
        return 'el avatar no informa de las ventanas'
    if info.get('hyprland') is False:
        return 'sin conexión con Hyprland'
    ex = {x.lower() for x in cfg['window_exclude']}
    ok = lambda xs: [w for w in xs or () if (w.get('class') or '').lower() not in ex]  # noqa: E731
    if name == 'asomarse_ventana':
        return None if ok(info.get('peek')) else 'ninguna ventana deja asomarse ahora (hace falta escritorio libre junto al borde)'
    if name == 'sentarse_ventana':
        return None if ok(info.get('sit')) else 'ningún borde de ventana libre donde sentarse'
    if name == 'empujar_ventana':
        # W2: el avatar decide la autorización con la política vigente (aplicaciones) y los permisos de instancia
        if not cfg['push_allow'] and not info.get('grants'):
            return 'no has autorizado ninguna aplicación o ventana para empujar'
        return None if ok(info.get('push')) else 'ninguna ventana flotante autorizada al alcance (la activa nunca se empuja)'
    return None if c else 'ninguna ventana flotante autorizada al alcance (la activa nunca se empuja)'
    return None


def prank_params(cfg, state):
    """Parámetros que el avatar recibe con la travesura (sin datos personales)."""
    return {'state': state, 'detect_m': cfg['detect_cm'] / 100.0, 'chase_max_s': cfg['chase_max_s'],
            'chase_speed': cfg['chase_speed'], 'effects': cfg['effects'], 'effects_intensity': cfg['effects_intensity'],
            'window_max_s': cfg['window_max_s'], 'push_max_px': cfg['push_max_px'], 'push_speed': cfg['push_speed'],
            'exclude': cfg['window_exclude']}


# ── motor ────────────────────────────────────────────────────────────────
class Engine:
    def __init__(self, config=None, path=None, clock=time.time, rng=None, simulated=False):
        self.cfg = clean(config)
        self.path = path
        self.clock = clock
        self.rng = rng or random.Random()
        self.simulated = simulated
        self.last_done = {}                  # travesura → t (recuperación)
        self.log = deque(maxlen=200)         # (t, nombre) de las iniciadas: límites, habituación y variedad
        self.history = deque(maxlen=40)      # historial técnico con resultado
        self.decisions = deque(maxlen=30)
        self.current = None                  # travesura en curso: {'name','t','deadline','source','test'}
        self.last_ok = None                  # (t, nombre) de la última travesura terminada con éxito
        self.recovered = None                # aviso de recuperación tras un reinicio
        if path:
            self._load()

    # ── persistencia ─────────────────────────────────────────────────────
    def _load(self):
        """Carga validada (E1): tipos, números finitos y nombres conocidos; lo que no encaje se descarta (solo eso) y,
        si hubo que reparar algo, queda una copia `.defectuoso-<fecha>` para diagnóstico. Nunca impide arrancar."""
        try:
            raw = self.path.read_text()
        except OSError:
            return
        try:
            d = json.loads(raw)
        except ValueError:
            d = None
        bad = not isinstance(d, dict)
        d = d if isinstance(d, dict) else {}
        now = self.clock()

        def fnum(x):
            try:
                v = float(x)
            except (TypeError, ValueError, OverflowError):
                return None
            return v if math.isfinite(v) and 0 <= v <= now + 86400 else None
        ld = d.get('last_done') if isinstance(d.get('last_done'), dict) else {}
        bad |= 'last_done' in d and not isinstance(d.get('last_done'), dict)
        for k, v in ld.items():
            t = fnum(v)
            if k in BY_NAME and t is not None:
                self.last_done[k] = t
            else:
                bad = True
        lg = d.get('log') if isinstance(d.get('log'), list) else []
        bad |= 'log' in d and not isinstance(d.get('log'), list)
        for e in lg:
            t = fnum(e[0]) if isinstance(e, (list, tuple)) and len(e) == 2 else None
            if t is not None and e[1] in BY_NAME:
                if now - t < 86400:
                    self.log.append((t, e[1]))
            else:
                bad = True
        hs = d.get('history') if isinstance(d.get('history'), list) else []
        bad |= 'history' in d and not isinstance(d.get('history'), list)
        for h in hs:
            if isinstance(h, dict) and h.get('name') in BY_NAME and isinstance(h.get('result'), str):
                self.history.append(h)
            else:
                bad = True
        cur = d.get('current')
        if cur is not None and not (isinstance(cur, dict) and cur.get('name') in BY_NAME):
            bad, cur = True, None
        if bad:
            try:
                q = self.path.with_name(self.path.name + '.defectuoso-' + time.strftime('%Y%m%d-%H%M%S'))
                q.write_text(raw)
                os.chmod(q, 0o600)
            except OSError:
                pass
        if cur:                                     # quedó en curso al cerrarse el núcleo: no se reanuda nunca
            self.recovered = f'«{BY_NAME[cur["name"]].label}» quedó a medias al cerrarse el núcleo; no se reanuda'
            self.history.append({'t': round(now, 1), 'name': cur['name'], 'label': BY_NAME[cur['name']].label,
                                 'result': 'interrumpida', 'detail': 'reinicio del núcleo: no se reanuda; el avatar '
                                 'vuelve a su reposo al reconectar', 'source': 'real'})
        if cur or bad:
            self.save()

    def save(self):
        if not self.path or self.simulated:
            return
        try:
            _write(self.path, {'schema': 'rory-mischief-state/1', 'last_done': self.last_done, 'log': list(self.log),
                               'history': list(self.history), 'current': self.current})
        except OSError:
            pass

    def set_config(self, cfg):
        self.cfg = clean(cfg)

    # ── evaluación ───────────────────────────────────────────────────────
    def _count(self, window, name=None):
        now = self.clock()
        return sum(1 for t, n in self.log if now - t < window and (name is None or n == name))

    def global_blocks(self, c, test=False):
        """Protecciones que impiden cualquier travesura (lista vacía = puede plantearse alguna)."""
        cfg, now, out = self.cfg, self.clock(), []
        if not cfg['enabled']:
            return ['travesuras desactivadas']
        if c['paused']:
            out.append('sistema emocional en pausa')
        if not c['autonomy_on']:
            out.append('autonomía en pausa (iniciativa propia desactivada)')
        if c['dnd']:
            out.append('modo no molestar')
        if c['busy']:
            out.append('pantalla completa')
        if c['phase'] == 'conversando' or c['generating'] or c['voice_active']:
            out.append('conversación activa')
        a = avatar_facts(c['life'])
        if not c['connected'] or not a['available']:
            out.append('avatar no conectado o sin vida autónoma')
        else:
            if not a['visible']:
                out.append('avatar oculto')
            if not a['life_on']:
                out.append('vida autónoma del avatar desactivada')
            if a['grabbed'] or a['posture'] == 'air':
                out.append('la están arrastrando o está en el aire')
            if a['engaged']:
                out.append('Rory está atendiendo una conversación')
        if self.current:
            out.append(f'ya hay una travesura en curso ({BY_NAME[self.current["name"]].label})')
        return out

    def rate_blocks(self):
        """Tiempo mínimo y límite por hora (no se aplican a las continuaciones ni a las pruebas)."""
        cfg, now, out = self.cfg, self.clock(), []
        last = max((t for t, _ in self.log), default=-1e12)
        if now - last < cfg['min_interval_min'] * 60:
            out.append(f'tiempo mínimo entre travesuras ({ago_text(cfg["min_interval_min"] * 60 - (now - last))})')
        if self._count(3600) >= cfg['max_per_hour']:
            out.append('límite por hora alcanzado')
        return out

    def _blocks(self, p, c, assume_all=False, test=False):
        out, now = [], self.clock()
        if not p.follow_up and not test:
            out += self.rate_blocks()
        if not p.implemented and not assume_all:
            out.append(f'no implementado (fase {p.phase})')
        if not self.cfg['behaviors'].get(p.name, False):
            out.append('desactivada en los ajustes')
        if p.intensity > max_level(self.cfg['intensity']):
            out.append(f'intensidad {INTENSITY_LABEL[p.intensity]} por encima del ajuste')
        if c['state'] not in p.emotions and not test:      # la prueba manual no depende de su estado de ánimo
            out.append(f'no encaja con su estado ({c["state"]})')
        a = avatar_facts(c['life'])
        if not assume_all:
            for perm in p.permissions:
                if not a['settings'].get(perm, False):
                    out.append(f'permiso del avatar desactivado ({perm})')
            for r in p.requires:
                if r == 'stand' and a['posture'] not in (None, 'stand'):
                    out.append('requiere estar de pie')
                elif r == 'floor' and a['support'] not in (None, 'floor'):
                    out.append('requiere estar en el suelo')
                elif r == 'pointer':
                    why = pointer_block(p.name, a['pointer'], self.cfg)
                    if why:
                        out.append(why)
                elif r in ('window', 'floating'):
                    why = window_block(p.name, a['windows'], self.cfg)
                    if why and why not in out:
                        out.append(why)
            if p.life and a['clips'] and not set(p.animations) & a['clips']:
                out.append('sin animaciones disponibles')
        if 'recent_prank' in p.requires and not test and not (self.last_ok and now - self.last_ok[0] < RECENT_PRANK_S):
            out.append('no hay ninguna travesura reciente que celebrar')
        since = now - self.last_done.get(p.name, -1e12)
        if since < p.cooldown_s:
            out.append(f'en recuperación ({ago_text(p.cooldown_s - since)})')
        return out

    def score(self, p, c):
        """Ganas de hacer esta travesura ahora (0–1) y su explicación."""
        aff = p.emotions.get(c['state'], 0.0)
        t = c['t']
        trait = 0.45 + 0.75 * t.get('jugueton', 0.5) + 0.15 * t.get('sarcasmo', 0.5) - 0.15 * t.get('independencia', 0.5) * (p.category == 'puntero')
        emo = 0.45 + 0.55 * min(1.0, c['emo_intensity'] / 100.0)
        rel = RELATION.get(c.get('relation'), 0.9)
        n6 = self._count(HAB_WINDOW_S, p.name)
        hab = 0.72 ** n6                                                 # habituación: cada repetición en 6 h pesa menos
        last = self.log[-1][1] if self.log else None
        var = 0.6 if last and BY_NAME[last].category == p.category else 1.0   # variedad: otra categoría si puede
        boost = 0.6 + 0.8 * self.cfg['intensity'] / 100.0
        own = self.cfg['frequencies'].get(p.name, 50) / 50.0       # frecuencia propia: 0 → nunca · 50 → ×1 · 100 → ×2
        s = max(0.0, min(1.0, aff * trait * emo * rel * hab * var * boost * own))
        why = f'{c["state"]} (afinidad {aff:.1f}), juguetona {t.get("jugueton", 0.5):.2f}, confianza ×{rel}'
        if n6:
            why += f', habituación ×{hab:.2f} ({n6} en 6 h)'
        if var < 1:
            why += ', variedad ×0,6'
        return round(s, 3), why

    def threshold(self):
        return round(0.5 - 0.3 * (self.cfg['frequency'] - 50) / 50.0, 3)

    def evaluate(self, c, record=True, assume_all=False, only=None, test=False):
        """Puntúa el catálogo y elige una travesura o ninguna. No ejecuta nada. assume_all: solo para el simulador."""
        rng = self.rng if record else random.Random(0)
        now = self.clock()
        thr = self.threshold()
        glob = self.global_blocks(c, test)
        considered = []
        for p in CATALOG:
            if only and p.name != only:
                continue
            s, why = self.score(p, c)
            considered.append({'name': p.name, 'label': p.label, 'score': s, 'priority': round(s * p.priority, 3), 'why': why,
                               'blocked': self._blocks(p, c, assume_all, test), 'implemented': p.implemented})
        ok = [x for x in considered if not x['blocked'] and x['score'] >= thr] if not glob else []
        # siempre compite «no hacer nada»: más con independencia, poca frecuencia o poca intensidad emocional
        t = c['t']
        none_w = (0.35 + 0.3 * t.get('independencia', 0.5) + 0.4 * (1 - self.cfg['frequency'] / 100.0)
                  + 0.3 * (1 - min(1.0, c['emo_intensity'] / 100.0))) ** 2
        chosen = None
        if test:                                   # prueba manual: la travesura pedida, si nada la bloquea
            chosen = next((x for x in considered if not x['blocked']), None) if not glob else None
        elif ok:
            weights = [x['priority'] ** 2 * 4 * rng.uniform(0.8, 1.2) for x in ok]
            r = rng.uniform(0, sum(weights) + none_w)
            for w, x in zip(weights, ok):
                r -= w
                if r <= 0:
                    chosen = x
                    break
        ranked = sorted(considered, key=lambda x: -x['priority'])
        if glob:
            reason = f'no actúa: {glob[0]}'
        elif chosen:
            reason = f'elige «{chosen["label"]}»: {chosen["why"]}'
        elif test and considered and considered[0]['blocked']:      # prueba manual: el motivo concreto de la pedida
            reason = f'no actúa: «{considered[0]["label"]}» bloqueada ({considered[0]["blocked"][0]})'
        elif ok:
            reason = 'no actúa: ganas suficientes, pero esta vez decide no hacer nada'
        else:
            top = next((x for x in ranked if x['score'] >= thr and x['implemented']), None) or \
                next((x for x in ranked if x['score'] >= thr), None)          # el motivo de lo que sí existe, primero
            reason = (f'no actúa: «{top["label"]}» bloqueada ({top["blocked"][0]})' if top and top['blocked']
                      else 'no actúa: ninguna travesura supera el umbral')
        d = {'t': round(now, 1), 'threshold': thr, 'chosen': chosen and chosen['name'], 'reason': reason, 'blocked': glob,
             'state': c['state'], 'considered': ranked, 'source': 'simulado' if self.simulated else 'real'}
        if record:
            self.decisions.append({k: d[k] for k in ('t', 'chosen', 'reason', 'state', 'source')})
        return d

    # ── ciclo de vida ────────────────────────────────────────────────────
    def started(self, name, source='autónoma', test=False, run=None):
        """Reserva la travesura (T1: el núcleo la llama en la misma sección que evalúa, bajo candado). `run` es el
        identificador único de esta ejecución: orden, confirmación, cancelación y evento final lo llevan."""
        now = self.clock()
        p = BY_NAME[name]
        self.current = {'name': name, 't': now, 'deadline': now + p.duration[1] + PENDING_GRACE_S, 'source': source, 'test': test,
                        'run': run}
        if not test:
            self.last_done[name] = now
            if not p.follow_up:
                self.log.append((now, name))
        self.save()

    def finished(self, result, detail='', run=None):
        """result: hecha | sin éxito | cancelada | rechazada | error | caducada. Devuelve la travesura terminada (o None).
        «sin éxito»: se hizo pero no lo logró (se rindió, se escapó el puntero): cuenta en los límites y no se celebra.
        Con `run`, solo termina ESA ejecución: lo que llegue de una anterior se ignora (T1)."""
        if run is not None and (not self.current or self.current.get('run') != run):
            return None
        cur, self.current = self.current, None
        if not cur:
            return None
        now = self.clock()
        name = cur['name']
        if result == 'hecha' and not cur.get('test') and not BY_NAME[name].follow_up:
            self.last_ok = (now, name)
        if result == 'rechazada' and not cur.get('test'):      # el cerebro no la vio oportuna: no cuenta en los límites
            if self.log and self.log[-1] == (cur['t'], name):
                self.log.pop()
            self.last_done[name] = now - BY_NAME[name].cooldown_s + 120
        self.history.append({'t': round(now, 1), 'name': name, 'label': BY_NAME[name].label, 'result': result,
                             'detail': detail, 'source': 'prueba' if cur.get('test') else ('simulado' if self.simulated else 'real'),
                             'secs': round(now - cur['t'], 1)})
        self.save()
        return cur

    def expired(self):
        """Watchdog: una travesura sin confirmación pasa a «caducada» (nunca se acumulan pendientes)."""
        if self.current and self.clock() > self.current['deadline']:
            return self.finished('caducada', 'el avatar no confirmó el final: se da por terminada y se detiene')
        return None

    def catalog(self, c=None):
        out = []
        for p in CATALOG:
            d = p.describe()
            d['enabled'] = self.cfg['behaviors'].get(p.name, False)
            if c is not None:
                d['blocked'] = self._blocks(p, c)
                d['available'] = not d['blocked'] and not self.global_blocks(c)
                d['phase_note'] = None if p.implemented else f'se implementa en la fase {p.phase}'
            out.append(d)
        return out

    def state(self, c=None):
        now = self.clock()
        cds = {n: round(BY_NAME[n].cooldown_s - (now - t)) for n, t in self.last_done.items() if now - t < BY_NAME[n].cooldown_s}
        return {'config': self.cfg, 'current': self.current and dict(self.current, label=BY_NAME[self.current['name']].label),
                'history': list(self.history)[::-1], 'decisions': list(self.decisions)[::-1], 'cooldowns': cds,
                'last_hour': self._count(3600), 'today': self._count(86400), 'recovered': self.recovered,
                'global_blocks': self.global_blocks(c) if c is not None else None, 'rate_blocks': self.rate_blocks(), 'now': now, 'simulated': self.simulated}


# ── simulación aislada (sin avatar, sin red, sin IA y sin tocar el estado real) ─────────
def sim_context(state, intensity=70, traits=None, relation='cercana', **over):
    life = {'available': True, 'running': True, 'visible': True, 'settings': {'enabled': True, 'allow_walk': True,
            'allow_cursor_play': True, 'allow_perch': True, 'allow_halberd': True, 'allow_move_windows': True},
            'posture': 'stand', 'support': {'kind': 'floor'}, 'grabbed': False, 'brain': {'engaged': False}, 'clips': []}
    c = {'state': state, 'emo_intensity': float(intensity), 'active': [state],
         't': {k: v / 100.0 for k, v in (traits or {}).items()}, 'phase': 'reposo', 'paused': False, 'dnd': False,
         'busy': False, 'autonomy_on': True, 'relation': relation, 'generating': False, 'voice_active': False,
         'connected': True, 'life': life}
    c.update(over)
    return c


def sim_pointer(rng):
    """Puntero simulado: la mitad del tiempo en su monitor, a una distancia y quietud aleatorias."""
    if rng.random() < 0.5:
        return {'on': False}
    d = rng.uniform(0.2, 5.0)
    h = rng.uniform(0.0, 2.6)
    return {'on': True, 'dist_m': round(d, 2), 'height_m': round(h, 2), 'dx_m': round(d * 0.8, 2), 'reach_top_m': 1.7,
            'reachable': 0.25 <= h <= 1.7 and d * 0.8 <= 0.62, 'idle_s': round(rng.uniform(0, 8), 1), 'speed_mps': 0.0}


def sim_windows(rng):
    """Ventanas simuladas: a veces hay dónde asomarse o sentarse; una flotante «sim» que se puede autorizar."""
    pick = lambda p: [{'class': 'sim', 'title': 'simulada'}] if rng.random() < p else []  # noqa: E731
    return {'open': [{'class': 'sim', 'title': 'simulada', 'floating': True, 'active': False}], 'peek': pick(0.4),
            'sit': pick(0.5), 'push': pick(0.3), 'hyprland': True}


def simulate(state, traits, config, hours=4, step_s=60, seed=7, assume_all=False):
    """Evalúa cada `step_s` durante `hours` con reloj simulado sobre copias. Cada travesura elegida se da por hecha
    al instante (con su duración) y, si toca, se celebra. Devuelve recuentos y motivos."""
    if state != 'todos' and state not in STATES:
        raise ValueError(f'estado desconocido: {state}')
    from .emotion import SimClock
    states = STATES if state == 'todos' else (state,)
    out = []
    for st in states:
        clk = SimClock()
        eng = Engine(config, clock=clk, rng=random.Random(seed), simulated=True)
        counts, quiet, acted = {}, {}, []
        prng = random.Random(seed + 1)
        for i in range(int(hours * 3600 // step_s)):
            clk.advance(step_s)
            c = sim_context(st, 70, traits)
            c['life']['pointer'] = sim_pointer(prng)
            c['life']['windows'] = sim_windows(prng)
            d = eng.evaluate(c, assume_all=assume_all)
            if d['chosen']:
                p = BY_NAME[d['chosen']]
                eng.started(p.name, 'simulada')
                clk.advance(sum(p.duration) / 2)
                eng.finished('hecha', 'simulada')
                counts[p.name] = counts.get(p.name, 0) + 1
                if len(acted) < 30:
                    acted.append({'min': round(i * step_s / 60), 'name': p.name, 'label': p.label, 'reason': d['reason']})
            else:
                quiet[d['reason']] = quiet.get(d['reason'], 0) + 1
        out.append({'state': st, 'evaluations': int(hours * 3600 // step_s), 'pranks': sum(counts.values()),
                    'counts': counts, 'acted': acted,
                    'quiet': [{'reason': r, 'times': k} for r, k in sorted(quiet.items(), key=lambda x: -x[1])[:4]]})
    return {'hours': hours, 'assume_all': assume_all, 'results': out, 'simulated': True}
