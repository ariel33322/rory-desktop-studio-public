#!/usr/bin/env python3
"""Scan staged files and public commit trees, printing paths and rule names only."""
import re
import subprocess
import sys
from pathlib import PurePosixPath

rules = {
    'Google key': rb'AIza[0-9A-Za-z_-]{35}',
    'GitHub credential': rb'(?:gh[pousr]_|github_pat_)[A-Za-z0-9_]{20,}',
    'Service key': rb'(?:sk_(?:live_)?|sk-)[A-Za-z0-9]{32,}',
    'Private key': rb'-----BEGIN (?:[A-Z]+ )*PRIVATE KEY-----',
    'Machine path': rb'(?:/home/ariel(?:/|\b)|/run/user/1000(?:/|\b))',
}
binary = {b'.ttf'}
forbidden = {'.env', 'secrets.json', 'rory.db', 'elevenlabs-catalog.json', 'elevenlabs-usage.json'}
restricted = {'.onnx', '.gguf', '.vrm', '.vrma', '.glb', '.blend', '.png', '.jpg', '.jpeg',
              '.mp3', '.wav', '.log', '.db', '.sqlite', '.sqlite3', '.zip'}


def git(*args):
    return subprocess.check_output(['git', *args])


def tree(ref):
    for row in git('ls-tree', '-rz', ref).split(b'\0'):
        if row:
            meta, path = row.split(b'\t', 1)
            mode, kind, oid = meta.split()
            yield path, oid, mode


def index():
    for row in git('ls-files', '-sz').split(b'\0'):
        if row:
            meta, path = row.split(b'\t', 1)
            mode, oid, stage = meta.split()
            if stage != b'0':
                raise SystemExit('Resolve index conflicts before auditing')
            yield path, oid, mode


seen = set()
findings = set()
commits = git('rev-list', 'HEAD').decode().split()
for rows in [index(), *(tree(commit) for commit in commits)]:
    for path, oid, mode in rows:
        if (path, oid) in seen:
            continue
        seen.add((path, oid))
        name = path.decode()
        parts = PurePosixPath(name).parts
        suffix = PurePosixPath(name).suffix.lower()
        if (parts[-1] in forbidden or suffix in restricted or
                any(p in {'backups-claude', '.backups', 'captures', 'results', '__pycache__'} for p in parts)):
            findings.add((name, 'excluded file type or location'))
        data = git('cat-file', 'blob', oid.decode())
        if mode == b'120000':
            target = PurePosixPath(data.decode())
            if target.is_absolute() or '..' in target.parts:
                findings.add((name, 'external symbolic link'))
        if b'\0' in data and not (suffix.encode() in binary and name.startswith('assistant/chat/ui/fonts/')):
            findings.add((name, 'unapproved binary'))
        for rule, pattern in rules.items():
            if re.search(pattern, data) and name != 'installer/audit-release.py':
                findings.add((name, rule))

for path, rule in sorted(findings):
    print(f'{rule}: {path}')
print(f'{len(seen)} path/blob pairs, {len(commits)} ancestor commits, {len(findings)} findings')
sys.exit(bool(findings))
