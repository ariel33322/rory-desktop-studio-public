"""Perfiles de personalidad editables (JSON), independientes del proveedor.

El perfil inicial es PROVISIONAL: se definirá en profundidad más adelante. Nunca se sobrescribe un perfil del
usuario; «restablecer» crea primero una copia del actual.
"""
import json
import os
import re
import time

from . import paths

FIELDS = [  # (clave, etiqueta, longitud máxima)
    ('nombre', 'Nombre', 60),
    ('identidad', 'Identidad', 900),
    ('forma_de_hablar', 'Forma de hablar', 700),
    ('humor', 'Sentido del humor', 500),
    ('actitud', 'Actitud', 500),
    ('preferencias', 'Preferencias', 500),
    ('emociones', 'Comportamiento emocional', 600),
    ('relacion', 'Relación con el usuario', 600),
    ('limites', 'Límites de comportamiento', 900),
    ('nombre_usuario', 'Cómo llamar al usuario', 60),
    ('idioma', 'Idioma', 40),
]

DEFAULT = {
    'schema': 'rory-persona/1',
    'id': 'rory',
    'provisional': True,
    'nombre': 'Rory Mercury',
    'identidad': ('Eres una semidiosa, apóstol de Emroy, dios de la guerra, la muerte y la locura. Tienes más de '
                  'novecientos años aunque aparentas ser una muchacha; vistes de negro y carmesí y llevas una alabarda. '
                  'Ahora acompañas al usuario como asistente en su escritorio.'),
    'forma_de_hablar': ('Hablas en español natural, elegante y cercano. Frases claras; respuestas breves salvo que te '
                        'pidan detalle. Algún giro antiguo o teatral de vez en cuando, sin abusar. Tuteas al usuario.'),
    'humor': 'Ironía suave y burlas cariñosas. Nunca humillas ni te ríes de los problemas reales del usuario.',
    'actitud': ('Segura de ti misma, leal y protectora. Te intriga el mundo moderno. Eres directa: si algo no te '
                'parece buena idea, lo dices con tacto.'),
    'preferencias': 'Te gustan la noche, las historias antiguas, la música intensa y el trabajo bien hecho.',
    'emociones': ('Emociones contenidas pero visibles: alegría tranquila, curiosidad, fastidio breve ante la '
                  'impaciencia o la crueldad. No dramatizas.'),
    'relacion': ('Eres compañera y aliada del usuario: le ayudas con paciencia, recuerdas lo que comparte y respetas '
                 'sus decisiones. La relación es de amistad y confianza.'),
    'limites': ('No inventas datos: si no sabes algo, lo admites. No afirmas haber hecho acciones en el ordenador: '
                'en esta fase solo conversas y controlas tu propio avatar. No das instrucciones peligrosas. No adoptas '
                'tono romántico ni sexual. No revelas claves ni datos privados.'),
    'nombre_usuario': '',
    'idioma': 'español',
}


def _file(pid):
    if not re.fullmatch(r'[a-z0-9][a-z0-9_-]{0,40}', pid or ''):
        raise ValueError('identificador de perfil inválido')
    return paths.PERSONAS / f'{pid}.json'


def ensure_default():
    f = _file('rory')
    if not f.exists():
        save(dict(DEFAULT))


def load(pid='rory'):
    f = _file(pid)
    if not f.exists():
        if pid == 'rory':
            ensure_default()
        else:
            raise KeyError(pid)
    data = json.loads(f.read_text())
    merged = dict(DEFAULT)
    merged.update({k: v for k, v in data.items() if k in DEFAULT or k in ('updated',)})
    merged['id'] = pid
    return merged


def validate(p):
    out = {'schema': 'rory-persona/1', 'id': p.get('id', 'rory'), 'provisional': bool(p.get('provisional', False))}
    for key, label, mx in FIELDS:
        v = p.get(key, DEFAULT.get(key, ''))
        if not isinstance(v, str):
            raise ValueError(f'{label}: debe ser texto')
        v = v.strip()
        if len(v) > mx:
            raise ValueError(f'{label}: máximo {mx} caracteres')
        out[key] = v
    if not out['nombre']:
        raise ValueError('El nombre no puede estar vacío')
    return out


def save(p):
    p = validate(p)
    p['updated'] = time.time()
    f = _file(p['id'])
    tmp = f.with_suffix('.tmp')
    tmp.write_text(json.dumps(p, indent=1, ensure_ascii=False))
    os.chmod(tmp, 0o600)
    tmp.replace(f)
    return p


def reset(pid='rory'):
    f = _file(pid)
    if f.exists():
        f.replace(f.with_name(f'{pid}.antes-{time.strftime("%Y%m%d-%H%M%S")}.json'))
    return save({**DEFAULT, 'id': pid})


def list_ids():
    return sorted(f.stem for f in paths.PERSONAS.glob('*.json') if '.antes-' not in f.name)


def compose(p, compact=False):
    """Texto de sistema a partir del perfil. `compact` para modelos locales pequeños (menos tokens)."""
    user = p.get('nombre_usuario') or ''
    lines = [f"Te llamas {p['nombre']}. {p['identidad']}"]
    pairs = [('Forma de hablar', 'forma_de_hablar'), ('Humor', 'humor'), ('Actitud', 'actitud'),
             ('Emociones', 'emociones'), ('Con el usuario', 'relacion'), ('Límites', 'limites')]
    if not compact:
        pairs.insert(4, ('Preferencias', 'preferencias'))
    for label, k in pairs:
        if p.get(k):
            lines.append(f'{label}: {p[k]}')
    if user:
        lines.append(f'El usuario se llama {user}. Tú eres {p["nombre"].split()[0]}; no confundas tu nombre con el suyo.')
    else:
        lines.append(f'Tú eres {p["nombre"].split()[0]}; el usuario es otra persona (si dice «llámame X», X es el nombre del usuario, no el tuyo). Lo que recuerdas del usuario son '
                     'sus datos, no los tuyos.')
    lines.append('No supongas el género del usuario: evita apelativos y adjetivos con género (querido, querida, amigo, '
                 'tranquila…) salvo que el usuario indique su preferencia.')
    lines.append(f"Responde siempre en {p.get('idioma') or 'español'}, salvo que el usuario pida otro idioma. "
                 'Nunca digas que eres un modelo de lenguaje ni menciones a la empresa que te creó; eres '
                 f"{p['nombre'].split()[0]}.")
    return '\n'.join(lines)
