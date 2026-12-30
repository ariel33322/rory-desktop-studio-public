#!/usr/bin/env python3
"""Ensayos del controlador automático con sensores y servicio de energía falsos. No cambia el perfil del equipo."""
import json, os, signal, subprocess, sys, tempfile, time, unittest
from unittest.mock import patch
from pathlib import Path
AQUI = Path(__file__).resolve().parent; sys.path.insert(0, str(AQUI)); import ventilacion_automatica as V

PPC = '''#!/usr/bin/env python3
import os, signal, subprocess, sys
D = os.environ['FALSO']; a = sys.argv[1:]; r = lambda f: open(f'{D}/{f}').read().strip()
def w(f, v): open(f'{D}/.{f}{os.getpid()}', 'w').write(v); os.replace(f'{D}/.{f}{os.getpid()}', f'{D}/{f}')
if a[0] == 'list': print('  performance:\\n    PlatformDriver:\\tplatform_profile\\n\\n* balanced:\\n    x: y\\n\\n  power-saver:\\n    x: y')
elif a[0] == 'get': print(r('servicio'))
elif a[0] == 'set': w('servicio', a[1]); w('perfil', 'balanced' if a[1] == 'power-saver' else a[1])
elif a[0] == 'launch':
    p = a[a.index('--profile')+1]; w('servicio', p); w('perfil', 'balanced' if p == 'power-saver' else p)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    try: subprocess.run(a[a.index('tail'):])
    finally: w('servicio', 'balanced'); w('perfil', 'balanced')
'''
ENVOLTURA = f'''import os, sys; sys.path.insert(0, {str(AQUI)!r}); import ventilacion_automatica as V
D = os.environ['FALSO']; V.PERFIL, V.AC = D + '/perfil', D + '/ac'; V.PASO_S, V.MEDIA_S = .2, 3
V.Sensores.__init__ = lambda s: setattr(s, 'f', [f'{{D}}/{{x}}' for x in ('tctl', 'r1', 'r2')]); V.LIMITES['minimo'] = 1, 600
sys.exit(V.main())'''


class Caso:
    def __init__(self, d=None):
        self.d = Path(d or tempfile.mkdtemp(prefix='va-')); (self.d/'bin').mkdir(exist_ok=True); b = self.d/'bin/powerprofilesctl'; b.write_text(PPC); b.chmod(0o755); (self.d/'v.py').write_text(ENVOLTURA)
        for k, v in dict(tctl=50000, r1=0, r2=0, ac=1, perfil='balanced', servicio='balanced').items(): self.pon(k, v)
        self.env = {**os.environ, 'FALSO': str(self.d), 'PATH': f"{self.d/'bin'}:{os.environ['PATH']}", 'XDG_STATE_HOME': str(self.d/'estado'), 'XDG_RUNTIME_DIR': str(self.d)}; self.abre()
    def abre(self): self.p = subprocess.Popen([sys.executable, '-B', str(self.d/'v.py'), '--servir'], stdin=subprocess.PIPE, stdout=open(self.d/'salida', 'w'), env=self.env, text=True)
    def pon(self, k, v): (self.d/f'.{k}').write_text(f'{v}\n'); os.replace(self.d/f'.{k}', self.d/k)
    def di(self, **o): self.p.stdin.write(json.dumps(o) + '\n'); self.p.stdin.flush()
    @property
    def e(self):
        L = (self.d/'salida').read_text().split('\n')[:-1]; return json.loads(L[-1]) if L else {}
    def perfil(self): return (self.d/'perfil').read_text().strip()
    def espera(self, f, s=8):
        fin = time.time() + s
        while time.time() < fin:
            if f(): return True
            time.sleep(.05)
        return False
    def eventos(self): return [json.loads(l) for l in (self.d/'estado/rory-thermal-control/eventos.jsonl').read_text().splitlines()]
    def tipos(self): return [x['tipo'] for x in self.eventos()]


class Pruebas(unittest.TestCase):
    def caso(self, auto=True, **k):
        c = Caso(); self.addCleanup(lambda: (c.p.poll() is None and c.p.kill(), c.p.wait())); assert c.espera(lambda: c.e.get('media'))
        c.di(op='umbrales', inicio=72, fin=58, minimo=1)
        if auto: c.di(op='auto', v=True)
        return c
    def activo(self, c): c.pon('tctl', 85000); self.assertTrue(c.espera(lambda: c.e['activo'] == 'auto' and c.perfil() == 'performance'))

    def test_ciclo(self):
        c = self.caso(); self.activo(c); self.assertIn('umbral 72', c.e['motivo']); self.assertTrue(c.espera(lambda: (c.e['rendimiento_s'] or 0) >= 1))
        c.pon('tctl', 65000); time.sleep(4); self.assertEqual(c.perfil(), 'performance')                     # entre los dos umbrales no cambia
        c.pon('tctl', 50000); self.assertTrue(c.espera(lambda: c.perfil() == 'balanced' and 'comprobacion' in c.tipos())); r = [x for x in c.eventos() if x['tipo'] == 'recuperacion'][0]; self.assertEqual(r['maximo'], 85)
    def test_apagado_no_actua(self): c = self.caso(False); c.pon('tctl', 95000); time.sleep(5); self.assertEqual((c.perfil(), c.e['activo']), ('balanced', None))
    def test_apagar_suelta(self): c = self.caso(); self.activo(c); c.di(op='auto', v=False); self.assertTrue(c.espera(lambda: c.perfil() == 'balanced', 3)); time.sleep(4); self.assertEqual(c.perfil(), 'balanced')
    def test_cierre(self): c = self.caso(); self.activo(c); c.p.stdin.close(); self.assertEqual(c.p.wait(5), 0); self.assertEqual(c.perfil(), 'balanced'); self.assertEqual(c.tipos()[-2:], ['recuperacion', 'comprobacion'])
    def test_senal(self): c = self.caso(); self.activo(c); c.p.send_signal(signal.SIGTERM); c.p.wait(5); self.assertEqual(c.perfil(), 'balanced')
    def test_muerte_y_reapertura(self):
        c = self.caso(); self.activo(c); c.p.kill(); c.p.wait(); self.assertTrue(c.espera(lambda: c.perfil() == 'balanced', 4)); c.abre(); self.assertTrue(c.espera(lambda: c.e.get('media'))); self.assertIn('de golpe', c.eventos()[-1]['texto']); self.assertFalse(c.e['auto'])
    def test_cambio_externo(self): c = self.caso(); self.activo(c); time.sleep(5.2); c.pon('perfil', 'balanced'); self.assertTrue(c.espera(lambda: c.e['espera'].startswith('En pausa'))); time.sleep(4); self.assertIsNone(c.e['activo'])
    def test_cargador(self): c = self.caso(); self.activo(c); c.pon('ac', 0); self.assertTrue(c.espera(lambda: c.perfil() == 'balanced')); time.sleep(4); self.assertIn('cargador', c.e['espera'])
    def test_cargador_tarde(self):
        """Caso límite: caliente con batería hasta t=98 y cargador en t=100 con 58 °C. Y los registros reales del día, por la misma lógica."""
        class S:
            def lee(s): return dict(tctl=s.c, rpm=[0, 0], perfil=s.p, ac=s.ac)
        class R:
            t = 0
            def __init__(s): s.p = s
            def poll(s): return None
            def pide(s, perfil): S.p = perfil; s.t = reloj[0]
            def suelta(s): S.p = 'balanced'
        reloj = [0]
        def corre(filas):
            L, s = [], S(); S.p = 'balanced'; reloj[0] = 0
            with patch.object(V, 'servicio', lambda *a: S.p if a[0] == 'get' else 'performance:'), patch.object(V.time, 'monotonic', lambda: reloj[0]):
                C = V.Control(s, lambda tipo, texto, **k: L.append((reloj[0], tipo, k.get('duracion')))); C.R = R(); C.auto = True
                for reloj[0], s.c, s.ac in filas: C.paso()
            return [x for x in L if x[1] in ('activacion', 'recuperacion')]
        T = range(0, 400, 2)
        self.assertEqual(corre([(t, 72 if t < 100 else 58, t >= 100) for t in T]), [])                          # antes: pedía en 100 y soltaba en 110
        self.assertEqual(corre([(t, 80 if t < 120 else 50, t >= 100) for t in T]), [(108, 'activacion', None), (200, 'recuperacion', 92)])      # caliente de verdad: media nueva y mínimo completo desde que se confirma (110)
    def test_sensor(self):
        c = self.caso(); self.activo(c); c.pon('tctl', 'roto'); self.assertTrue(c.espera(lambda: c.perfil() == 'balanced')); self.assertIsNone(c.e['tctl']); c.pon('tctl', 85000); self.assertTrue(c.espera(lambda: c.e['activo'] == 'auto'))
    def test_manual(self):
        c = self.caso(); self.activo(c); c.di(op='perfil', v='performance'); self.assertTrue(c.espera(lambda: c.e['activo'] == 'manual' and not c.e['auto'])); self.assertTrue(c.espera(lambda: c.perfil() == 'performance'))
        c.pon('tctl', 40000); time.sleep(4); self.assertEqual(c.perfil(), 'performance'); c.di(op='perfil', v='power-saver'); self.assertTrue(c.espera(lambda: c.e['pedido'] == 'power-saver' and c.perfil() == 'balanced'))
        c.di(op='perfil', v='balanced'); self.assertTrue(c.espera(lambda: c.e['activo'] is None)); c.di(op='perfil', v='balanced-performance'); time.sleep(1); self.assertIsNone(c.e['activo']); self.assertTrue(any('no ofrece' in json.loads(l)['aviso'] for l in (c.d/'salida').read_text().split('\n')[:-1]))
    def test_perfil_ajeno_se_respeta(self): c = self.caso(); c.pon('perfil', 'performance'); c.pon('servicio', 'performance'); c.pon('tctl', 90000); time.sleep(5); self.assertIsNone(c.e['activo']); self.assertIn('ya es', c.e['espera'])
    def test_uno_solo(self): c = self.caso(); r = subprocess.run([sys.executable, '-B', str(c.d/'v.py'), '--servir'], stdin=subprocess.DEVNULL, capture_output=True, env=c.env, text=True); self.assertEqual(r.returncode, 2); self.assertIn('otra', r.stdout)
    def test_basura(self):
        c = self.caso(); c.p.stdin.write('{\n[]\n{"op":"x"}\n{"op":"umbrales","inicio":99,"fin":58,"minimo":90}\n'); c.p.stdin.flush(); time.sleep(1); self.assertIsNone(c.p.poll()); self.assertEqual(c.e['umbrales']['inicio'], 72)
    def test_umbrales(self):
        V.validar_umbrales(72, 58, 90)
        for x in ((64, 50, 90), (86, 58, 90), (72, 49, 90), (72, 65, 90), (72, 58, 29), (72, 58, 601), ('72', 58, 90), (float('nan'), 58, 90), (True, 58, 90)):
            with self.assertRaises(ValueError): V.validar_umbrales(*x)


if __name__ == '__main__':
    from concurrent.futures import ThreadPoolExecutor
    def corre(t): r = unittest.TestResult(); t.run(r); return t.id().split('.')[-1], [x[1] for x in r.failures + r.errors]
    with ThreadPoolExecutor(8) as ex: R = list(ex.map(corre, unittest.defaultTestLoader.loadTestsFromTestCase(Pruebas)))
    for n, f in R: print('FALLO' if f else 'BIEN ', n, *f)
    print(sum(not f for _, f in R), 'de', len(R)); sys.exit(any(f for _, f in R))
