"""Release smoke checks. No network, GUI, or actual HOME modifications."""
import json
import struct
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / 'avatar-desktop/host'))
import install
import avatar_pack


def model_file(path, extension='VRMC_vrm', uri=None):
    data = {'asset': {'version': '2.0'}, 'extensions': {extension: {'meta': {'name': 'Test'}}}}
    if uri:
        data['images'] = [{'uri': uri}]
    payload = json.dumps(data).encode()
    payload += b' ' * (-len(payload) % 4)
    path.write_bytes(struct.pack('<4sIIII', b'glTF', 2, len(payload) + 20, len(payload), 0x4e4f534a) + payload)


class ReleaseTests(unittest.TestCase):
    def test_assistant_only_and_uninstall_keeps_assets(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            state = install.Installation(root)
            plan = state.plan(['assistant'], (False, False))
            self.assertFalse(any(name.startswith('rory-hyprland') for name in plan))
            state.transact(plan)
            self.assertTrue((root / '.local/bin/rory').is_file())
            self.assertFalse((root / '.config/hypr').exists())
            bundled_notices = sorted((install.ROOT / 'licenses').glob('three*-MIT.txt'))
            bundled_notices += sorted((install.ROOT / 'licenses').glob('types-vrm*-MIT.txt'))
            notices = [Path('assistant/LICENSE'), Path('avatar-desktop/LICENSE')]
            notices += [notice.relative_to(install.ROOT) for notice in bundled_notices]
            for notice in notices:
                self.assertEqual((root / install.APP / notice).read_bytes(),
                                 (install.ROOT / notice).read_bytes())
            personal = root / install.APP / 'runtime/user-resource'
            personal.write_bytes(b'user data')
            state.lock.close()
            state = install.Installation(root)
            state.transact(state.plan([], (False, False)))
            self.assertFalse((root / '.local/bin/rory').exists())
            self.assertEqual(personal.read_bytes(), b'user data')
            state.lock.close()

    def test_install_both_does_not_touch_existing_hyprland(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            config = root / install.MAIN
            config.parent.mkdir(parents=True)
            config.write_text('-- fixture')
            state = install.Installation(root)
            state.transact(state.plan(['rory', 'crimson-noir', 'assistant'], (False, False)))
            self.assertEqual(config.read_text(), '-- fixture')
            self.assertTrue((root / 'rory-hyprland/shell.qml').is_file())
            self.assertTrue((root / 'crimson-noir/shell.qml').is_file())
            state.lock.close()

    def test_import_pack_with_embedded_resources(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            model = root / 'original.vrm'
            motion = root / 'idle.vrma'
            model_file(model)
            model_file(motion, 'VRMC_vrm_animation')
            with patch.object(avatar_pack, 'PACKS', root / 'avatars'):
                target = avatar_pack.install(model, 'default', motion)
                pack = avatar_pack.AvatarPack('default')
                self.assertEqual(pack.resolve('model.vrm').read_bytes(), model.read_bytes())
                self.assertIsNone(pack.resolve('%2E%2E/%2E%2E/original.vrm'))
                (target / 'escape.vrm').symlink_to(model)
                self.assertIsNone(pack.resolve('escape.vrm'))
                with self.assertRaises(ValueError):
                    avatar_pack.install(model, 'default')

    def test_external_vrm_resources_and_invalid_ids_are_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            model = root / 'external.vrm'
            model_file(model, uri='https://example.invalid/texture.png')
            with patch.object(avatar_pack, 'PACKS', root / 'avatars'):
                with self.assertRaises(ValueError):
                    avatar_pack.install(model, 'bad')
                self.assertFalse((root / 'avatars/bad').exists())
                with self.assertRaises(ValueError):
                    avatar_pack.pack_dir('../escape')


if __name__ == '__main__':
    unittest.main()
