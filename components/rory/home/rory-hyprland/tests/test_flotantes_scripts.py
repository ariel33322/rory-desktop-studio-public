import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent.parent / 'scripts'


class PortapapelesYCapturas(unittest.TestCase):
    def test_portapapeles_ciclo_texto_imagen_y_sensible(self):
        with tempfile.TemporaryDirectory(prefix='rory-clip-test-') as tmp:
            env = dict(os.environ, RORY_CLIP_DIR=tmp)
            spec_code = f"""
import sys, json, time
sys.path.insert(0, {str(SCRIPTS)!r})
import portapapeles as p
root = p.base_dir()
# Ignora contraseñas (x-kde-passwordManagerHint)
p.list_types = lambda: ['text/plain', 'x-kde-passwordManagerHint']
assert p.cmd_capture(root) is False
assert p.load_items(root) == []

# Captura texto y deduplica
p.list_types = lambda: ['text/plain;charset=utf-8']
p.read_clip = lambda m, lim: b'Hola Rory\\nsegunda linea'
assert p.cmd_capture(root) is True
assert p.cmd_capture(root) is False  # mismo texto en cabeza no duplica
items = p.load_items(root)
assert len(items) == 1 and items[0]['kind'] == 'text' and items[0]['lines'] == 2

# Captura imagen PNG
png = b'\\x89PNG\\r\\n\\x1a\\n' + b'0' * 32
p.list_types = lambda: ['image/png']
p.read_clip = lambda m, lim: png
assert p.cmd_capture(root) is True
items = p.load_items(root)
assert len(items) == 2 and items[0]['kind'] == 'image'
img_path = items[0]['path']
assert p.Path(img_path).is_file()

# Borrar imagen limpia el archivo
p.cmd_delete(root, items[0]['id'])
assert not p.Path(img_path).exists()
assert len(p.load_items(root)) == 1

# Vaciar limpia todo
p.cmd_clear(root)
assert p.load_items(root) == []
print('OK')
"""
            r = subprocess.run([sys.executable, '-c', spec_code], env=env, capture_output=True, text=True, check=True)
            self.assertEqual(r.stdout.strip(), 'OK')

    def test_capturas_vigia_evento_y_borrado_seguro(self):
        with tempfile.TemporaryDirectory(prefix='rory-cap-test-') as tmp:
            imgs = Path(tmp) / 'imgs'
            vids = Path(tmp) / 'vids'
            cache = Path(tmp) / 'cache'
            outside = Path(tmp) / 'ajeno.png'
            imgs.mkdir(); vids.mkdir()
            outside.write_bytes(b'no-tocar')
            shot = imgs / 'captura.png'
            shot.write_bytes(b'\x89PNG\r\n\x1a\n' + b'x' * 64)

            env = dict(os.environ, RORY_CAPTURE_DIRS=f'image={imgs}:video={vids}', RORY_CAPTURE_CACHE=str(cache))
            # Vigila en vivo y crea un archivo nuevo
            proc = subprocess.Popen([sys.executable, str(SCRIPTS / 'capturas-vigia.py'), 'watch'],
                                    stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env)
            try:
                import time
                time.sleep(0.25)
                nueva = imgs / 'nueva.png'
                nueva.write_bytes(b'\x89PNG\r\n\x1a\n' + b'y' * 128)
                line = proc.stdout.readline()
                ev = json.loads(line)
                self.assertEqual(ev['kind'], 'image')
                self.assertEqual(ev['path'], str(nueva))
                self.assertIn('Captura', ev['detail'])
            finally:
                proc.terminate()
                proc.wait(timeout=3)

            # prepare devuelve la ruta directa para imagen
            prep = subprocess.run([sys.executable, str(SCRIPTS / 'capturas-vigia.py'), 'prepare', str(shot)],
                                  env=env, capture_output=True, text=True, check=True)
            self.assertEqual(prep.stdout.strip(), str(shot))

            # delete rechaza archivos fuera de las carpetas vigiladas
            bad = subprocess.run([sys.executable, str(SCRIPTS / 'capturas-vigia.py'), 'delete', str(outside)],
                                 env=env, capture_output=True, text=True)
            self.assertNotEqual(bad.returncode, 0)
            self.assertTrue(outside.exists())


if __name__ == '__main__':
    unittest.main()
