"""Rutas del asistente. RORY_HOME permite aislar pruebas en un directorio temporal."""
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent          # ~/rory-assistant/assistant
PROJECT = ROOT.parent                                  # ~/rory-assistant
_home = os.environ.get('RORY_HOME')

if _home:
    base = Path(_home)
    CONFIG = base / 'config'
    DATA = base / 'data'
    STATE = base / 'state'
    RUNTIME = base / 'run'
else:
    CONFIG = Path(os.environ.get('XDG_CONFIG_HOME', Path.home() / '.config')) / 'rory-assistant'
    DATA = Path(os.environ.get('XDG_DATA_HOME', Path.home() / '.local/share')) / 'rory-assistant'
    STATE = Path(os.environ.get('XDG_STATE_HOME', Path.home() / '.local/state')) / 'rory-assistant'
    RUNTIME = Path(os.environ.get('XDG_RUNTIME_DIR', f'/run/user/{os.getuid()}')) / 'rory-assistant'

if os.environ.get('RORY_RUNTIME'):        # sockets en una ruta corta (AF_UNIX admite ~108 bytes)
    RUNTIME = Path(os.environ['RORY_RUNTIME'])

CORE_SOCK = RUNTIME / 'core.sock'
LLAMA_SOCK = RUNTIME / 'llama.sock'
DB = DATA / 'rory.db'
SETTINGS = CONFIG / 'settings.json'
PERSONAS = CONFIG / 'personas'
LOG = STATE / 'core.log'

MODELS_DIR = PROJECT / 'models-llm'
RUNTIME_BIN = PROJECT / 'runtime'
AVATAR_SOCK = Path(os.environ.get('XDG_RUNTIME_DIR', f'/run/user/{os.getuid()}')) / 'rory-avatar' / 'control.sock'
if os.environ.get('RORY_AVATAR_SOCK'):
    AVATAR_SOCK = Path(os.environ['RORY_AVATAR_SOCK'])


def ensure():
    for d in (CONFIG, DATA, STATE, PERSONAS):
        d.mkdir(parents=True, exist_ok=True)
    RUNTIME.mkdir(mode=0o700, parents=True, exist_ok=True)
    if RUNTIME.is_symlink() or not RUNTIME.is_dir() or RUNTIME.stat().st_uid != os.getuid():
        raise PermissionError('El directorio IPC debe pertenecer al usuario y no puede ser un enlace')
    os.chmod(RUNTIME, 0o700)
    os.chmod(DATA, 0o700)
    os.chmod(CONFIG, 0o700)
    os.chmod(STATE, 0o700)
