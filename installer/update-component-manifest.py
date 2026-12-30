#!/usr/bin/env python3
"""List tracked component files from the Git index. Run after `git add`."""
import json
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parents[1]
target = root / 'installer/component-files.json'
names = [p.name for p in sorted((root / 'components').iterdir()) if (p / 'home').is_dir()]
manifest = {}
for name in names:
    tree = f'components/{name}/home/'
    files = subprocess.check_output(['git', '-C', root, 'ls-files', '-z', '--', tree]).decode().split('\0')
    manifest[name] = sorted(f[len(tree):] for f in files if f and not f.endswith('/.gitignore'))
target.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + '\n')
