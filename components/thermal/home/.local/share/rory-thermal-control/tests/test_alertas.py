"""Motor térmico con reloj controlado, sin Qt, hardware ni escritorio."""
from pathlib import Path
import json
import runpy
import tempfile
import unittest

mod = runpy.run_path(str(Path(__file__).resolve().parents[1]/'backend/alertas.py'))
Alertas, LIMITES = mod['Alertas'], mod['LIMITES']


class Pruebas(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.a = Alertas(self.dir, lambda: self.t)

    def ver(self, t, cpu=60, rpm=(0,0), ajustes=None, **gpu):
        self.t = t
        return self.a.paso(dict(tctl=cpu, **gpu), rpm, ajustes)

    def test_pico_y_referencia(self):
        self.assertFalse(self.ver(0, 91)['aviso'])
        self.assertFalse(self.ver(2, 88)['activos'])
        for t in range(4,14,2):
            self.assertFalse(self.ver(t, 91)['aviso'])
        self.assertIn('tctl', self.ver(14, 91)['activos'])
        r = self.ver(15, 105)
        self.assertTrue(r['aviso'])
        self.assertEqual(r['criticos'], ['tctl'])
        self.assertFalse(self.ver(16,106)['aviso'])
        self.assertIn('tctl', self.ver(18,88)['activos'])
        for t in (20,25,30):
            r = self.ver(t,87)
        self.assertFalse(r['activos'])
        self.assertEqual(self.a.recientes[0]['duracion'], 16)
        self.assertEqual(self.a.recientes[0]['maximo'], 106)
        self.assertEqual(Alertas(self.dir).recientes, self.a.recientes)
        self.assertEqual([json.loads(x)['tipo'] for x in self.a.ruta.read_text().splitlines()],
                         ['inicio','referencia','fin'])
        self.assertFalse(self.ver(31,105)['aviso'])
        self.assertTrue(self.ver(400,105)['aviso'])

    def test_agrupa_y_configura(self):
        r = self.ver(0,105,dgpu_edge=100,dgpu_junction=100,dgpu_mem=105)
        self.assertEqual(set(r['criticos']),set(LIMITES))
        self.assertEqual(len(r['aviso'].splitlines()),4)
        self.a.cerrar()
        for t in (10,15.1,20.2):
            r = self.ver(t,81,ajustes={'tctl':80,'dgpu_edge':100},dgpu_edge=85)
        self.assertEqual(set(r['activos']),{'tctl','dgpu_edge'})

    def test_pausa_no_equivale_a_enfriamiento(self):
        self.ver(0,dgpu_mem=98)
        self.ver(4)
        self.ver(8,dgpu_mem=97)
        self.assertIn('dgpu_mem',self.ver(16,dgpu_mem=97)['activos'])
        self.assertNotIn('dgpu_mem',self.ver(20)['activos'])
        self.assertFalse(self.ver(26,dgpu_mem=98)['aviso'])
        self.assertIsNone(self.a.recientes[0]['duracion'])
        self.ver(47)
        self.assertEqual(self.a.recientes[0]['duracion'],10)
        self.assertEqual(self.a.recientes[0]['motivo'],'lectura interrumpida')

    def test_tendencia(self):
        for rpm in [(4800,5400),(5400,None),(5300,5390)]:
            self.a.cerrar()
            for t in range(0,31,2):
                r = self.ver(t,78+t/3,rpm)
            self.assertEqual('subida' in r['activos'],rpm==(5300,5390))
        self.assertTrue(r['aviso'])
        self.assertFalse(self.ver(32,89,(5350,5370))['aviso'])

    def test_sin_picos_ni_saltos(self):
        for t in range(0,121,2):
            r = self.ver(t,87 if t==28 else 78,(5360,5350))
            self.assertFalse(r['aviso'])
        self.assertFalse(self.ver(150,89,(5370,5355))['activos'])

    def test_historial_acotado(self):
        for t in range(15):
            self.ver(t,105)
            self.a.cerrar()
        with self.a.ruta.open('a') as log:
            log.write('registro incompleto')
        self.assertEqual(len(Alertas(self.dir).recientes),12)

    def test_fallo_de_registro(self):
        self.a.ruta.mkdir()
        r = self.ver(0,105)
        self.assertTrue(r['error'] and r['aviso'])
