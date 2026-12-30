import importlib.util
import json
import os
import tempfile
import unittest
from pathlib import Path

os.environ['XDG_RUNTIME_DIR'] = tempfile.mkdtemp(prefix='rory-modo-')
RUTA = Path(__file__).resolve().parent.parent / 'scripts/modo-escritorio.py'
spec = importlib.util.spec_from_file_location('modo', RUTA)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)


class Modos(unittest.TestCase):
    def setUp(self):
        self.hypr = dict(self.inicial())
        self.juegos = []
        self.manual = False
        m.leer = lambda op: self.hypr[op]
        m.poner = self.hypr.update
        m.juego = lambda a: self.juegos.append(a) or True
        m.juego_manual = lambda: self.manual
        m.ESTADO.unlink(missing_ok=True)

    @staticmethod
    def inicial():
        return {'dim_inactive': True, 'dim_strength': 0.3, 'screen_shader': '/mio.frag'}

    def test_vuelve_a_lo_que_habia(self):
        for modo in ('cine', 'noche', 'juego', 'estudio', 'cine', 'normal'):
            m.aplicar(modo)
        self.assertEqual(self.hypr, self.inicial())
        self.assertEqual(m.cargar(), {'modo': 'normal'})
        self.assertEqual(self.juegos, ['--activar', '--desactivar'])

    def test_no_apaga_un_modo_juego_ajeno(self):
        self.manual = True
        m.aplicar('juego')
        m.aplicar('normal')
        self.assertEqual(self.juegos, [])

    def test_estado_danado(self):
        for texto in ('', '[]', '{"modo":"otro"}'):
            m.ESTADO.write_text(texto)
            self.assertEqual(m.cargar(), {'modo': 'normal'})

    def test_reaplicar_sin_base(self):
        m.ESTADO.write_text('{"modo":"cine"}')
        e = m.cargar()
        base = e.get('base') if isinstance(e.get('base'), dict) else {}
        m.poner({**base, **m.MODOS[e['modo']]})
        self.assertEqual(self.hypr['dim_strength'], 0.55)


if __name__ == '__main__':
    unittest.main()
