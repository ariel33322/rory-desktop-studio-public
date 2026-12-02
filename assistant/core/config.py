"""Configuración persistente (JSON) con valores por defecto, mezcla profunda y validación."""
import copy
import json
import os

from . import paths
from voice.audio import ASR_MODELS, DEFAULT_VOICE, VOICES

DEFAULTS = {
    'ai': {
        'mode': 'local',                 # auto | local | cloud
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
            'device': 'cpu',       # cpu | vulkan:<n>  (p. ej. vulkan:1 = NVIDIA 940MX)
            'gpu_layers': -1,           # -1 = automático: las capas que quepan en la VRAM libre
            'threads': 2,
            'ctx': 4096,
            'idle_unload_s': 180,       # libera el modelo tras este tiempo sin uso
            'preload_on_chat_open': True,
            'nice': 10,
            'ollama_model': 'rory-qwen35-2b',  # importado del mismo GGUF (models-llm/ollama)
            'ollama_url': 'http://127.0.0.1:11435',
            'compatible_url': '',
        },
        'temperature': 0.7,
        'max_tokens': 700,
        'context': {
            'local_history_tokens': 1400,
            'cloud_history_tokens': 6000,
            'max_messages': 24,
            'memories_k': 6,
            'summaries': True,
        },
    },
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
    },
    'avatar': {
        'enabled': True,
        'expressive': True,
        'goodbye_hides': False,
    },
    'voice': {
        'mic_enabled': False, 'spoken': False, 'automatic': True,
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
    'persona': 'rory',
}

ENUMS = {
    ('voice', 'engine'): {'piper', 'espeak'},
    ('voice', 'voice'): set(VOICES),
    ('voice', 'asr_model'): set(ASR_MODELS),
    ('voice', 'language'): {'es', 'en', 'auto'},
    ('voice', 'tts_mode'): {'auto', 'online', 'offline', 'silent'},
    ('voice', 'el_tone'): {'', 'playfully', 'mischievously', 'flirtatiously', 'softly', 'mysteriously'},
    ('ai', 'mode'): {'auto', 'local', 'cloud'},
    ('ai', 'cloud', 'provider'): {'gemini', 'openai', 'anthropic', 'ollama-remote'},
    ('ai', 'local', 'engine'): {'llamacpp', 'ollama', 'openai-compatible'},
    ('memory', 'capture'): {'off', 'confirm', 'auto'},
    ('chat', 'open_on_avatar'): {'rightClick', 'off'},
    ('chat', 'layer'): {'top', 'overlay'},
}
RANGES = {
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
    ('chat', 'close_after_s'): (0, 3600),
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
