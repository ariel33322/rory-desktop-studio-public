#!/usr/bin/env python3
"""Record tracked, reviewed Assistant payload files from the Git index."""
import hashlib
import json
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parents[1]
trees = ('assistant/bin', 'assistant/core', 'assistant/voice', 'assistant/chat', 'avatar-desktop/bin',
         'avatar-desktop/engine', 'avatar-desktop/host', 'avatar-desktop/panel',
         'assistant/LICENSE', 'avatar-desktop/LICENSE', 'licenses/three*-MIT.txt',
         'licenses/types-vrm*-MIT.txt', 'runtime/voice-requirements.txt',
         'runtime/dora-requirements.txt', 'models-llm/manifest.json')
files = subprocess.check_output(['git', '-C', root, 'ls-files', '-z', '--', *trees]).decode().split('\0')
manifest = {}
for name in sorted(filter(None, files)):
    path = root / name
    if not path.is_file() or path.is_symlink() or '__pycache__' in path.parts:
        raise SystemExit(f'Unexpected payload: {name}')
    manifest[name] = hashlib.sha256(path.read_bytes()).hexdigest()
(root / 'installer/assistant-files.json').write_text(json.dumps(manifest, indent=2) + '\n')
