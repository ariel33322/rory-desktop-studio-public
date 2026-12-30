"""Almacén de claves de API.

Orden: 1) variable de entorno RORY_<PROVEEDOR>_API_KEY  2) Secret Service (libsecret: GNOME Keyring/KWallet)
3) archivo ~/.config/rory-assistant/secrets.json con permisos 0600 dentro de un directorio 0700.
Las claves nunca se registran, nunca se devuelven por IPC (solo «configurada ••••1234») y no se guardan en el
proyecto.
"""
import json
import os
import threading

from . import paths

PROVIDERS = ('gemini', 'openai', 'anthropic', 'ollama-remote', 'openai-compatible', 'elevenlabs', 'tavily')
_lock = threading.Lock()
_cache = {}
_backend = None


def _schema():
    import gi
    gi.require_version('Secret', '1')
    from gi.repository import Secret
    return Secret, Secret.Schema.new('org.rory.assistant.ApiKey', Secret.SchemaFlags.NONE,
                                     {'provider': Secret.SchemaAttributeType.STRING})


def backend():
    """'secret-service' si hay un llavero accesible; si no, 'archivo'."""
    global _backend
    if _backend is None:
        if os.environ.get('RORY_SECRETS_BACKEND') == 'file':
            _backend = 'archivo'
            return _backend
        try:
            Secret, S = _schema()
            Secret.password_lookup_sync(S, {'provider': '__sonda__'}, None)
            _backend = 'secret-service'
        except Exception:  # noqa: BLE001
            _backend = 'archivo'
    return _backend


def _file():
    return paths.CONFIG / 'secrets.json'


def _read_file():
    f = _file()
    if not f.exists():
        return {}
    if f.stat().st_mode & 0o077:
        os.chmod(f, 0o600)
    try:
        return json.loads(f.read_text())
    except ValueError:
        return {}


def _write_file(d):
    f = _file()
    tmp = f.with_suffix('.tmp')
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, 'w') as fh:
        json.dump(d, fh)
    tmp.replace(f)


def _check(provider):
    if provider not in PROVIDERS:
        raise ValueError(f'proveedor desconocido: {provider}')


def get(provider):
    _check(provider)
    env = os.environ.get(f"RORY_{provider.upper().replace('-', '_')}_API_KEY")
    if env:
        return env
    with _lock:
        if provider in _cache:
            return _cache[provider]
        if backend() == 'secret-service':
            Secret, S = _schema()
            v = Secret.password_lookup_sync(S, {'provider': provider}, None)
        else:
            v = _read_file().get(provider)
        _cache[provider] = v
        return v


def set(provider, value):  # noqa: A001
    _check(provider)
    value = (value or '').strip()
    if not value or len(value) > 400 or any(c.isspace() for c in value):
        raise ValueError('clave vacía o con formato inválido')
    with _lock:
        if backend() == 'secret-service':
            Secret, S = _schema()
            Secret.password_store_sync(S, {'provider': provider}, Secret.COLLECTION_DEFAULT,
                                       f'Rory Assistant · {provider}', value, None)
        else:
            d = _read_file()
            d[provider] = value
            _write_file(d)
        _cache[provider] = value


def delete(provider):
    _check(provider)
    with _lock:
        if backend() == 'secret-service':
            Secret, S = _schema()
            Secret.password_clear_sync(S, {'provider': provider}, None)
        else:
            d = _read_file()
            d.pop(provider, None)
            _write_file(d)
        _cache.pop(provider, None)


def describe(provider):
    """Información segura para la interfaz (nunca la clave)."""
    v = get(provider)
    src = 'entorno' if os.environ.get(f"RORY_{provider.upper().replace('-', '_')}_API_KEY") else backend()
    return {'configured': bool(v), 'hint': ('••••' + v[-4:]) if provider not in {'gemini', 'elevenlabs'} and v and len(v) > 8 else ('••••' if v else ''), 'store': src}


def redact(text):
    """Elimina cualquier clave conocida de un texto (registros, errores)."""
    values = list(_cache.values()) + [
        os.environ.get(f"RORY_{p.upper().replace('-', '_')}_API_KEY") for p in PROVIDERS
    ]
    for v in sorted(filter(None, values), key=len, reverse=True):
        if v:
            text = text.replace(v, '••••')
    return text
