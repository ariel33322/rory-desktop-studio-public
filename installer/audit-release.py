#!/usr/bin/env python3
"""Scan staged files and public commit trees, printing paths and rule names only."""
import re
import subprocess
import sys
from pathlib import Path, PurePosixPath

rules = {
    'Google key': rb'AIza[0-9A-Za-z_-]{35}',
    'GitHub credential': rb'(?:gh[pousr]_|github_pat_)[A-Za-z0-9_]{20,}',
    'Service key': rb'(?:sk_(?:live_)?|sk-)[A-Za-z0-9]{32,}',
    'AWS access identifier': rb'(?:AKIA|ASIA)[A-Z0-9]{16}',
    'Package registry token': rb'(?:npm_|pypi-)[A-Za-z0-9_-]{25,}',
    'Slack token': rb'xox[baprs]-[A-Za-z0-9-]{15,}',
    'Generic assigned credential': rb'(?i)(?:api[_-]?key|client[_-]?secret|access[_-]?token)\s*["\']?\s*[:=]\s*["\'][a-z0-9_./+-]{32,}["\']',
    'Assigned ElevenLabs voice ID': rb'(?i)(?:el_)?voice[_-]?id\s*["\']?\s*[:=]\s*["\'][a-z0-9]{20}["\']',
    'Private key': rb'-----BEGIN (?:[A-Z]+ )*PRIVATE KEY-----',
    'Machine path': rb'(?:' + re.escape(bytes(Path.home())) + rb'(?:/|\b)|/run/user/1000(?:/|\b))',
}
binary = {b'.ttf'}
forbidden = {'.env', 'secrets.json', 'rory.db', 'elevenlabs-catalog.json', 'elevenlabs-usage.json'}
restricted = {'.webp', '.gif', '.mp4', '.mkv', '.webm', '.sqlite-wal', '.db-wal', '.db-shm', '.pem', '.key','.onnx', '.gguf', '.vrm', '.vrma', '.glb', '.blend', '.png', '.jpg', '.jpeg',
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
refs = git('for-each-ref', '--format=%(refname)', 'refs/heads', 'refs/remotes', 'refs/tags').decode().splitlines()
for ref in refs:
    if git('cat-file', '-t', ref + '^{}').strip() != b'commit':
        raise SystemExit(f'Non-commit ref needs a separate audit: {ref}')
commits = git('rev-list', 'HEAD', *refs).decode().split()
for commit in commits:
    metadata = git('show', '-s', '--format=%B', commit)
    for rule, pattern in rules.items():
        if re.search(pattern, metadata):
            findings.add((f'commit {commit[:12]}', rule))
for rows in [index(), *(tree(commit) for commit in commits)]:
    for path, oid, mode in rows:
        if (path, oid) in seen:
            continue
        seen.add((path, oid))
        name = path.decode()
        parts = PurePosixPath(name).parts
        suffix = PurePosixPath(name).suffix.lower()
        if (parts[-1] in forbidden or suffix in restricted or
                parts[-1].startswith(('.env.', 'id_rsa', 'id_ed25519')) or
                parts[-1].endswith(('.db-wal', '.db-shm', '.sqlite-wal', '.sqlite-shm')) or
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
print(f'{len(seen)} path/blob pairs, {len(commits)} commits across {len(refs)} refs, {len(findings)} findings')
sys.exit(bool(findings))
