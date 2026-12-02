"""User-owned, self-contained VRM packages for the desktop renderer."""
import json
import os
import re
import shutil
import struct
import tempfile
from pathlib import Path
from urllib.parse import unquote

PACKS = Path(os.environ.get('XDG_DATA_HOME', Path.home() / '.local/share')) / 'rory-avatar' / 'avatars'
ID = re.compile(r'[a-z][a-z0-9-]{0,47}')


def pack_dir(avatar_id):
    if not isinstance(avatar_id, str) or not ID.fullmatch(avatar_id):
        raise ValueError('ID inválido: usa letras minúsculas, dígitos y guiones')
    return PACKS / avatar_id


def validate_glb(path, extension):
    if not path.is_file() or path.stat().st_size > 256 * 1024 * 1024:
        raise ValueError('Se requiere un archivo GLB local de hasta 256 MiB')
    with path.open('rb') as f:
        header = f.read(20)
        if len(header) != 20:
            raise ValueError('El archivo GLB está incompleto')
        magic, version, total, size, chunk = struct.unpack('<4sIIII', header)
        if (magic != b'glTF' or version != 2 or total != path.stat().st_size or
                size > min(total - 20, 32 * 1024 * 1024) or chunk != 0x4e4f534a):
            raise ValueError('La cabecera GLB es inválida')
        data = json.loads(f.read(size))
    if extension not in data.get('extensions', {}):
        raise ValueError(f'Falta la extensión {extension}. Se requiere VRM 1.0 o VRMA.')
    for resource in data.get('images', []) + data.get('buffers', []):
        uri = resource.get('uri')
        if uri is not None and (not isinstance(uri, str) or not uri.startswith('data:')):
            raise ValueError('El archivo debe contener sus recursos localmente')
    return data


def install(model, avatar_id, idle=None):
    target = pack_dir(avatar_id)
    PACKS.mkdir(mode=0o700, parents=True, exist_ok=True)
    if target.exists() or target.is_symlink():
        raise ValueError('Ese ID ya existe. Elige uno nuevo.')
    validate_glb(model, 'VRMC_vrm')
    if idle:
        validate_glb(idle, 'VRMC_vrm_animation')
    with tempfile.TemporaryDirectory(prefix='.import-', dir=PACKS) as temp:
        source = Path(temp) / 'pack'
        source.mkdir()
        shutil.copyfile(model, source / 'model.vrm')
        data = validate_glb(source / 'model.vrm', 'VRMC_vrm')
        name = data['extensions']['VRMC_vrm'].get('meta', {}).get('name')
        name = name if isinstance(name, str) and name.strip() else avatar_id
        actions = {'idle': {}, 'listen': {}, 'think': {}, 'talk': {}, 'greet': {}, 'goodbye': {}}
        manifest = {'schema': 'rory-avatar-pack/1', 'id': avatar_id, 'name': name, 'model': 'model.vrm',
                    'actions': actions}
        if idle:
            shutil.copyfile(idle, source / 'idle.vrma')
            validate_glb(source / 'idle.vrma', 'VRMC_vrm_animation')
            (source / 'motions.json').write_text(json.dumps({'idle': {'file': 'idle.vrma', 'loop': True}}))
            manifest['animations'] = {'manifest': 'motions.json'}
            for action in actions.values():
                action['clip'] = 'idle'
        (source / 'avatar.json').write_text(json.dumps(manifest, ensure_ascii=False))
        source.rename(target)
    return target


class AvatarPack:
    def __init__(self, avatar_id):
        self.dir = pack_dir(avatar_id).resolve(strict=True)
        if not self.dir.is_relative_to(PACKS.resolve()):
            raise ValueError('El paquete está fuera del directorio de avatares')
        manifest = self.resolve('avatar.json')
        if manifest is None:
            raise ValueError('Falta avatar.json')
        self.manifest = json.loads(manifest.read_text())
        self.id = avatar_id
        if self.manifest.get('id') != avatar_id:
            raise ValueError('El ID del avatar y su directorio no coinciden')
        stage = self.manifest.get('stage', {})
        self.aspect = stage.get('aspect', 0.58)
        self.base_h = stage.get('basePixelHeight', 560)
        self.actions = list(self.manifest.get('actions', {}))

    def resolve(self, rel):
        relative = Path(unquote(rel))
        if relative.is_absolute() or any(part in {'..', '.git'} for part in relative.parts):
            return None
        path = (self.dir / relative).resolve()
        return path if path.is_relative_to(self.dir) and path.is_file() else None
