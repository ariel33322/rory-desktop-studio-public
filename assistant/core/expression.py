"""Expresión emocional del avatar (fase 6.2-D). Traduce el estado emocional REAL (core/emotion.py) en una descripción
compacta para el avatar: estado principal y secundario con su intensidad, más los ajustes de «Expresión del avatar».
Sin IA ni red. El avatar (engine/emotion.js y host/life/brain.py) hace las transiciones, la mirada y los gestos.
Solo se envía cuando algo cambia de forma apreciable (el sistema emocional ya tiene histéresis)."""
from . import emotion

STATES = ('tranquila', 'alegre', 'juguetona', 'curiosa', 'aburrida', 'impaciente', 'irritada', 'enfadada', 'cansada')
DEFAULTS = {
    'enabled': True,          # expresiones emocionales en el avatar
    'face': 1.0,              # intensidad facial (0–1,5)
    'body': 0.7,              # intensidad corporal (0 = sin gestos emocionales)
    'gestures': 0.5,          # frecuencia de gestos (0 = nunca … 1 = cada minuto como mucho)
    'speed': 1.0,             # velocidad de transición (0,25–3)
    'gaze': 'natural',        # natural | calmada | cursor
    'states': {s: True for s in STATES},
}
GAZE = ('natural', 'calmada', 'cursor')


def weight(state, score):
    """Puntuación del estado → intensidad 0,2–1 a partir de su umbral de salida (justo al entrar ≈ 0,3)."""
    if state == 'tranquila':
        return 0.5
    leave = emotion.STATES[state][2]
    return round(min(1.0, max(0.2, 0.25 + 0.85 * (score - leave) / max(1.0, 100 - leave))), 2)


def describe(snapshot, cfg, quiet=False):
    on = cfg['states']
    out = {'enabled': bool(cfg['enabled']), 'face': cfg['face'], 'body': cfg['body'], 'gestures': cfg['gestures'],
           'speed': cfg['speed'], 'gaze': cfg['gaze'], 'quiet': bool(quiet), 'primary': None, 'secondary': None}
    if not cfg['enabled'] or snapshot.get('paused'):
        return out
    scores = snapshot['scores']
    active = [snapshot['predominant']] + [x['state'] for x in snapshot['states'] if x['state'] != snapshot['predominant']]
    active = [s for s in active if s in STATES and on.get(s, True)]
    if not active and on.get('tranquila', True):
        active = ['tranquila']
    if active:
        out['primary'] = {'state': active[0], 'w': weight(active[0], scores.get(active[0], 0))}
    if len(active) > 1 and active[1] != 'tranquila':
        out['secondary'] = {'state': active[1], 'w': round(0.8 * weight(active[1], scores.get(active[1], 0)), 2)}
    return out


def changed(a, b):
    """¿Merece la pena reenviar? Cambia un estado, un ajuste o una intensidad en ≥ 0,08."""
    if a is None or b is None:
        return a != b
    for k in ('enabled', 'face', 'body', 'gestures', 'speed', 'gaze', 'quiet'):
        if a.get(k) != b.get(k):
            return True
    for k in ('primary', 'secondary'):
        x, y = a.get(k), b.get(k)
        if (x or {}).get('state') != (y or {}).get('state'):
            return True
        if x and y and abs(x['w'] - y['w']) >= 0.08:
            return True
    return False
