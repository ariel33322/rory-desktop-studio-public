"""Technical export. Only fixed names and scalar results, without reading settings, logs or credentials."""
import os
import platform
import re
import shutil
import stat
import sys

from . import paths


def permissions(path, expected_type, expected_mode):
    try:
        info = path.lstat()
    except OSError:
        return 'missing_or_inaccessible'
    if stat.S_IFMT(info.st_mode) != expected_type:
        return 'unexpected_type'
    return 'ok' if info.st_uid == os.getuid() and stat.S_IMODE(info.st_mode) == expected_mode else 'unexpected_permissions'


def report():
    return {
        'schema': 1,
        'platform': 'Linux' if sys.platform == 'linux' else 'other',
        'kernel_version_numeric': re.match(r'^[0-9]+(?:\.[0-9]+){0,2}', platform.release()).group()
        if re.match(r'^[0-9]', platform.release()) else None,
        'architecture': platform.machine() if platform.machine() in ('x86_64', 'aarch64') else 'other',
        'python': list(sys.version_info[:3]),
        'session': 'wayland' if os.environ.get('XDG_SESSION_TYPE') == 'wayland' else 'other',
        'tools': {name: bool(shutil.which(name)) for name in ('hyprctl', 'qs', 'unshare', 'pw-cat', 'wpctl')},
        'ipc': {'directory_0700': permissions(paths.RUNTIME, stat.S_IFDIR, 0o700),
                'core_socket_0600': permissions(paths.CORE_SOCK, stat.S_IFSOCK, 0o600),
                'avatar_socket_0600': permissions(paths.AVATAR_SOCK, stat.S_IFSOCK, 0o600),
                'llama_socket_0600': permissions(paths.LLAMA_SOCK, stat.S_IFSOCK, 0o600)},
        'local': {'llama_cpu': (paths.RUNTIME_BIN / 'llama-cpu/llama-server').is_file(),
                  'llama_vulkan': (paths.RUNTIME_BIN / 'llama-vulkan/llama-server').is_file(),
                  'voice_runtime': (paths.RUNTIME_BIN / 'voice/venv/bin/python').is_file()},
    }
