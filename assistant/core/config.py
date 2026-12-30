"""Configuración persistente (JSON) con valores por defecto, mezcla profunda y validación."""
import copy
import json
import os

from . import paths
from voice.audio import ASR_MODELS, DEFAULT_VOICE, VOICES

DEFAULTS = {
    'ai': {
        'mode': 'local',                # auto | hybrid (local primero) | local | cloud
        'simulate': False,              # proveedor simulado (pruebas, sin red ni consumo)
        'cloud': {
            'external_consent': '',      # recorded separately for the selected provider
            'provider': 'gemini',       # gemini | openai | anthropic | ollama-remote
            'models': {
                'gemini': 'gemini-3.5-flash-lite',
                'openai': 'gpt-4.1-mini',
                'anthropic': 'claude-haiku-4-5',
                'ollama-remote': '',
            },
            'urls': {'ollama-remote': ''},
            'timeout_s': 30,
        },
        'local': {
            'engine': 'llamacpp',       # llamacpp | ollama | openai-compatible
            'model': 'Qwen3.5-2B-Q4_K_M.gguf',  # elegido por pruebas (docs/INFORME-FASE4.md)
            'device': 'cpu',
            'gpu_layers': -1,           # -1 = automático: las capas que quepan en la VRAM libre
            'threads': 2,
            'ctx': 4096,
            'idle_unload_s': 180,       # libera el modelo tras este tiempo sin uso
            'preload_on_chat_open': True,
            'nice': 10,
            'ollama_model': 'rory-qwen35-2b',  # importado del mismo GGUF (models-llm/ollama)
            'ollama_url': 'http://127.0.0.1:11435',
            'compatible_url': '',
            'deep': 'auto',             # trabajo a fondo (core/agent.py): auto | always | off
            'tools': True,              # …con herramientas de solo lectura en esta computadora
            'actions': False,           # el cerebro local también puede pedir acciones a sus manos (con un modelo de 4B o más)
        },
        'temperature': 0.7,
        'max_tokens': 700,
        'context': {
            'local_history_tokens': 1400,
            'cloud_history_tokens': 1400,
            'max_messages': 24,
            'memories_k': 6,
            'summaries': True,
        },
    },
    # internet de solo lectura (core/web.py): lo usa el modelo local; lo leído en tus archivos no sale por aquí
    # apagado de fábrica: las búsquedas salen del equipo; se enciende en Ajustes → IA
    'web': {'enabled': False},
    'memory': {
        'enabled': True,
        'capture': 'confirm',           # off | confirm | auto
    },
    'chat': {
        'x': None, 'y': None,
        'width': 440, 'height': 660,
        'opacity': 0.94,
        'shortcut': 'SUPER + C',
        'close_after_s': 60,            # proceso del chat liberado tras este tiempo cerrado
        'open_on_avatar': 'rightClick', # rightClick | off
        'layer': 'top',
        'emotion_indicator': True,      # indicador emocional bajo el nombre (Ajustes → Personalidad)
        # posición: anclada bajo la barra superior (top-center/top-left/top-right) o libre (x, y)
        'anchor': 'top-center',
        'offset_x': 0,                  # desplazamiento horizontal respecto al anclaje (px)
        'offset_y': 8,                  # separación respecto a la barra (px)
        'bar_height': 52,               # borde inferior de la barra superior (px desde arriba)
        'locked': False,                # bloquea mover y redimensionar
    },
    # tono de los avisos de Rory (lo reproduce el escritorio al llegar un aviso; nunca por cambios de estado)
    'notify': {
        'sound': True,
        'volume': 0.7,
        'tone': 'default',             # 'default' o el id de un tono importado (core/tones.py)
        'by_emotion': {e: '' for e in ('tranquila', 'alegre', 'juguetona', 'curiosa', 'aburrida', 'impaciente',
                                        'irritada', 'enfadada', 'cansada')},   # futuro: tono por emoción ('' = el general)
    },
    # imágenes adjuntas en el chat (6.2-C.1): se procesan en local; solo salen del equipo si el modelo es de la nube
    'vision': {
        'quality': 85,                  # calidad JPEG/WebP de las imágenes enviadas (60–95)
        'max_side': 1600,               # lado mayor en píxeles; las más grandes se reducen
        'max_count': 6,                 # adjuntos por mensaje
        'max_file_mb': 20,              # tamaño máximo del archivo de entrada
        'auto_compress': True,          # recodificar siempre (sin metadatos); si no, se envía el original si cabe
        'context_images': 6,            # imágenes recientes que se reenvían para preguntas posteriores
    },
    'documents': {
        'max_file_mb': 20, 'max_count': 6, 'storage_mb': 150, 'context_tokens': 1600,
        'keep_original': False, 'keep_extracted': True,
    },
    'avatar': {
        'enabled': True,
        'expressive': True,
        'goodbye_hides': False,
        # fase 6.2-D: expresión emocional del avatar (core/expression.py)
        'expression': {'enabled': True, 'face': 1.0, 'body': 0.7, 'gestures': 0.5, 'speed': 1.0, 'gaze': 'natural',
                       'states': {s: True for s in ('tranquila', 'alegre', 'juguetona', 'curiosa', 'aburrida',
                                                    'impaciente', 'irritada', 'enfadada', 'cansada')}},
    },
    # fase 6.2-E: memoria emocional (core/emomemory.py)
    'emotion_memory': {'enabled': True, 'recovery': 1.0, 'positive': 1.0, 'negative': 1.0, 'duration_days': 30,
                       'trust_rate': 1.0},
    'voice': {
        'mic_enabled': False, 'spoken': False, 'automatic': True,
        'phonon_gain_db': 0.0,
        'engine': 'piper', 'voice': DEFAULT_VOICE, 'speed': 1.0, 'volume': 0.8, 'pitch': 50,
        'source': '', 'sink': '', 'language': 'es', 'asr_model': ASR_MODELS[0],
        'max_listen_s': 20, 'silence_ms': 750, 'threshold': 350, 'threads': 1, 'idle_s': 30,
        'shortcut': 'SUPER + SHIFT + V',
        'wake': False, 'wake_threshold': 0.3, 'asr_threads': 2,
        # Proveedor de síntesis (fase 6). auto: ElevenLabs si hay clave y voz, con respaldo local;
        # online: solo ElevenLabs; offline: solo local (Piper/Supertonic/eSpeak); silent: sin síntesis.
        'tts_mode': 'offline', 'el_fallback': True, 'el_external_consent': False,
        'el_voice_id': '', 'el_voice_name': '', 'el_model': 'eleven_v4_turbo',
        'el_stability': 0.5, 'el_similarity': 0.75, 'el_style': 0.0, 'el_speed': 1.0, 'el_speaker_boost': True,
        'el_tags': True, 'el_tone': '',
        # Presupuesto local en créditos. El diario empieza en 300 (pruebas iniciales); súbelo en Ajustes → Voz.
        'el_budget_period': 7000, 'el_budget_day': 300, 'el_warn_pct': 20,
    },
    # manos y ojos (core/hands.py): encargos sencillos del escritorio, siempre en local
    'hands': {'enabled': True, 'model': True},
    # compañera de juego (core/game.py): el permiso no se guarda; aquí solo cómo comenta y sus atajos
    'game': {'voice': True, 'bubble': True, 'shortcut': 'SUPER + G', 'look_shortcut': 'SUPER + SHIFT + G'},
    'persona': 'rory',
}

ENUMS = {
    ('voice', 'engine'): {'piper', 'espeak'},
    ('voice', 'voice'): set(VOICES),
    ('voice', 'asr_model'): set(ASR_MODELS),
    ('voice', 'language'): {'es', 'en', 'auto'},
    ('voice', 'tts_mode'): {'auto', 'online', 'offline', 'silent'},
    ('voice', 'el_tone'): {'', 'playfully', 'mischievously', 'flirtatiously', 'softly', 'mysteriously'},
    ('ai', 'mode'): {'auto', 'hybrid', 'local', 'cloud'},
    ('ai', 'local', 'deep'): {'auto', 'always', 'off'},
    ('ai', 'cloud', 'provider'): {'gemini', 'openai', 'anthropic', 'ollama-remote'},
    ('ai', 'local', 'engine'): {'llamacpp', 'ollama', 'openai-compatible'},
    ('memory', 'capture'): {'off', 'confirm', 'auto'},
    ('chat', 'open_on_avatar'): {'rightClick', 'off'},
    ('chat', 'layer'): {'top', 'overlay'},
    ('chat', 'anchor'): {'top-center', 'top-left', 'top-right', 'free'},
    ('avatar', 'expression', 'gaze'): {'natural', 'calmada', 'cursor'},
}
RANGES = {
    ('emotion_memory', 'recovery'): (0.5, 2.0), ('emotion_memory', 'positive'): (0.0, 2.0),
    ('emotion_memory', 'negative'): (0.0, 2.0), ('emotion_memory', 'duration_days'): (3, 180),
    ('emotion_memory', 'trust_rate'): (0.0, 2.0),
    ('avatar', 'expression', 'face'): (0.0, 1.5), ('avatar', 'expression', 'body'): (0.0, 1.0),
    ('avatar', 'expression', 'gestures'): (0.0, 1.0), ('avatar', 'expression', 'speed'): (0.25, 3.0),
        ('voice', 'phonon_gain_db'): (0.0, 12.0),
        ('voice', 'speed'): (0.65, 1.6), ('voice', 'volume'): (0, 1), ('voice', 'pitch'): (0, 99),
    ('voice', 'threads'): (1, 2), ('voice', 'idle_s'): (0, 180), ('voice', 'threshold'): (50, 4000),
    ('voice', 'silence_ms'): (250, 2500), ('voice', 'max_listen_s'): (2, 45),
    ('voice', 'wake_threshold'): (0.05, 0.6), ('voice', 'asr_threads'): (1, 4),
    ('voice', 'el_stability'): (0.0, 1.0), ('voice', 'el_similarity'): (0.0, 1.0), ('voice', 'el_style'): (0.0, 1.0),
    ('voice', 'el_speed'): (0.7, 1.2), ('voice', 'el_budget_period'): (0, 100000),
    ('voice', 'el_budget_day'): (0, 100000), ('voice', 'el_warn_pct'): (0, 90),
    ('ai', 'temperature'): (0.0, 1.5), ('ai', 'max_tokens'): (64, 4096),
    ('ai', 'local', 'threads'): (1, 4), ('ai', 'local', 'ctx'): (1024, 16384),
    ('ai', 'local', 'idle_unload_s'): (0, 3600), ('ai', 'local', 'nice'): (0, 19),
    ('ai', 'local', 'gpu_layers'): (-1, 999),
    ('chat', 'width'): (320, 1400), ('chat', 'height'): (360, 1400), ('chat', 'opacity'): (0.55, 1.0),
    ('notify', 'volume'): (0.0, 1.0),
    ('chat', 'offset_x'): (-2000, 2000), ('chat', 'offset_y'): (-40, 1200), ('chat', 'bar_height'): (0, 200),
    ('chat', 'close_after_s'): (0, 3600),
    ('documents', 'max_file_mb'): (1, 50), ('documents', 'max_count'): (1, 10),
    ('documents', 'storage_mb'): (8, 500), ('documents', 'context_tokens'): (384, 12000),
    ('vision', 'quality'): (60, 95), ('vision', 'max_side'): (512, 4096), ('vision', 'max_count'): (1, 10),
    ('vision', 'max_file_mb'): (1, 50), ('vision', 'context_images'): (0, 20),
}


def merge(base, over):
    out = copy.deepcopy(base)
    for k, v in (over or {}).items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = merge(out[k], v)
        else:
            out[k] = v
    return out


def _get(d, keys):
    for k in keys:
        d = d[k]
    return d


def _set(d, keys, v):
    for k in keys[:-1]:
        d = d[k]
    d[keys[-1]] = v


def validate(cfg):
    """Corrige valores inválidos con los predeterminados; devuelve la lista de avisos."""
    warn = []
    if not isinstance(cfg['voice'], dict):
        cfg['voice'] = copy.deepcopy(DEFAULTS['voice'])
    voice = cfg['voice']
    for key, default in DEFAULTS['voice'].items():
        value = voice.get(key)
        if isinstance(default, bool) and type(value) is not bool or isinstance(default, str) and (
                not isinstance(value, str) or len(value) > 256 or any(ord(c) < 32 for c in value)
                or key in ('source', 'sink') and value == '0'):
            warn.append(f'voice.{key} inválido')
            voice[key] = default
    for key, default in DEFAULTS['chat'].items():          # interruptores de la ventana del chat (p. ej. locked)
        if isinstance(default, bool) and type(cfg['chat'].get(key)) is not bool:
            warn.append(f'chat.{key} inválido')
            cfg['chat'][key] = default
    if type(cfg['emotion_memory'].get('enabled')) is not bool:
        warn.append('emotion_memory.enabled inválido')
        cfg['emotion_memory']['enabled'] = True
    ex = cfg['avatar']['expression']
    if not isinstance(ex.get('states'), dict):
        ex['states'] = copy.deepcopy(DEFAULTS['avatar']['expression']['states'])
    for k, default in [('enabled', True)] + [(f'states.{x}', True) for x in DEFAULTS['avatar']['expression']['states']]:
        d, key = (ex['states'], k[7:]) if k.startswith('states.') else (ex, k)
        if type(d.get(key)) is not bool:
            warn.append(f'avatar.expression.{k} inválido')
            d[key] = default
    if type(cfg['vision'].get('auto_compress')) is not bool:
        warn.append('vision.auto_compress inválido')
        cfg['vision']['auto_compress'] = True
    if not isinstance(cfg['hands'], dict):
        cfg['hands'] = copy.deepcopy(DEFAULTS['hands'])
    for key, default in DEFAULTS['hands'].items():
        if type(cfg['hands'].get(key)) is not bool:
            warn.append(f'hands.{key} inválido')
            cfg['hands'][key] = default
    if not isinstance(cfg['game'], dict):
        cfg['game'] = copy.deepcopy(DEFAULTS['game'])
    for key, default in DEFAULTS['game'].items():
        if type(cfg['game'].get(key)) is not type(default):
            warn.append(f'game.{key} inválido')
            cfg['game'][key] = default
    if not isinstance(cfg['web'], dict) or type(cfg['web'].get('enabled')) is not bool:
        warn.append('web.enabled inválido')
        cfg['web'] = copy.deepcopy(DEFAULTS['web'])
    for key in ('tools', 'actions'):
        if type(cfg['ai']['local'].get(key)) is not bool:
            warn.append(f'ai.local.{key} inválido')
            cfg['ai']['local'][key] = DEFAULTS['ai']['local'][key]
    if not isinstance(cfg['documents'], dict):
        cfg['documents'] = copy.deepcopy(DEFAULTS['documents'])
    for key in ('keep_original', 'keep_extracted'):
        if type(cfg['documents'].get(key)) is not bool:
            warn.append(f'documents.{key} inválido')
            cfg['documents'][key] = DEFAULTS['documents'][key]
    for keys, allowed in ENUMS.items():
        if not isinstance(_get(cfg, keys), str) or _get(cfg, keys) not in allowed:
            warn.append(f'{".".join(keys)} inválido; se usa el valor por defecto')
            _set(cfg, keys, _get(DEFAULTS, keys))
    for keys, (lo, hi) in RANGES.items():
        v = _get(cfg, keys)
        if not isinstance(v, (int, float)) or isinstance(v, bool):
            warn.append(f'{".".join(keys)} no numérico')
            _set(cfg, keys, _get(DEFAULTS, keys))
        else:
            _set(cfg, keys, type(_get(DEFAULTS, keys))(min(hi, max(lo, v))))
    dev = cfg['ai']['local']['device']
    if not (dev == 'cpu' or (isinstance(dev, str) and dev.startswith('vulkan:') and dev[7:].isdigit())):
        warn.append('ai.local.device inválido')
        cfg['ai']['local']['device'] = 'cpu'
    return warn


class Settings:
    def __init__(self):
        self.data = copy.deepcopy(DEFAULTS)
        self.warnings = []
        self.load()

    def load(self):
        if paths.SETTINGS.exists():
            try:
                self.data = merge(DEFAULTS, json.loads(paths.SETTINGS.read_text()))
            except (ValueError, OSError) as e:
                self.warnings.append(f'settings.json ilegible ({e}); se usan valores por defecto')
                self.data = copy.deepcopy(DEFAULTS)
        self.warnings += validate(self.data)

    def save(self):
        tmp = paths.SETTINGS.with_suffix('.tmp')
        tmp.write_text(json.dumps(self.data, indent=1, ensure_ascii=False))
        os.chmod(tmp, 0o600)
        tmp.replace(paths.SETTINGS)

    def patch(self, changes):
        """Aplica cambios parciales (dict anidado). Rechaza claves desconocidas."""
        def check(base, ch, prefix):
            for k, v in ch.items():
                if k not in base:
                    raise ValueError(f'opción desconocida: {prefix}{k}')
                if isinstance(base[k], dict):
                    if not isinstance(v, dict):
                        raise ValueError(f'se esperaba un objeto: {prefix}{k}')
                    check(base[k], v, f'{prefix}{k}.')
        check(DEFAULTS, changes, '')
        new = merge(self.data, changes)
        warn = validate(new)
        self.data = new
        self.save()
        return warn

    def __getitem__(self, k):
        return self.data[k]
