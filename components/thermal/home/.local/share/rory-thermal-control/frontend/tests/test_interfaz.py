"""python3 frontend/tests/test_interfaz.py : modelo, contrato con el backend e interacción real con la ventana."""
import json, os, sys, tempfile, unittest
from pathlib import Path
os.environ['QT_QPA_PLATFORM'] = 'offscreen'
F = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(F))
import modelo as M, rory_thermal as rt
sys.path.insert(0, str(Path(__file__).resolve().parents[2]/'validacion'))
import ensayos_automatica as EA
FALSO = EA.Caso(); FALSO.p.stdin.close(); FALSO.p.wait(); os.environ.update({k: v for k, v in FALSO.env.items() if os.environ.get(k) != v}); CONTROL = FALSO.d/'v.py'      # controlador de verdad, equipo falso
AVISOS = FALSO.d/'avisos.txt'; N_ = FALSO.d/'bin/notify-send'; N_.write_text(f'#!/bin/sh\nfor a; do printf "%s|" "$a"; done >> {AVISOS}; echo >> {AVISOS}; echo 41\n'); N_.chmod(0o755)      # nunca avisa en el escritorio de verdad
from PySide6.QtCore import QPoint, QPointF, Qt, QUrl
from PySide6.QtQuick import QQuickItem
from PySide6.QtTest import QTest
rt.QQuickStyle.setStyle('Basic')
app = rt.QGuiApplication([])


def tmp(): return Path(tempfile.mkdtemp())


class Modelo(unittest.TestCase):
    def test_curva(self):
        P = [[30, 0], [60, 0], [80, 100]]
        self.assertEqual([M.evaluar(P, t) for t in (10, 60, 70, 99)], [0, 0, 50, 100])
        for malo in ([[30, 0]], [[50, 0], [50, 9]], [[60, 0], [40, 9]], [[30, 0], [40, 101]], [[30, 0], [40, float('nan')]], [[30, True], [40, 9]], 'x'):
            with self.assertRaises(ValueError): M.validar_curva(dict(sensor='tctl', puntos=malo))

    def test_mover_no_cruza_y_deshacer(self):
        a = M.Almacen(tmp()/'b.json'); P = lambda: a.perfil(a.d, 'equilibrado')['curvas']['cpu']['puntos']
        antes = [list(p) for p in P()]
        a.mover('equilibrado', 'cpu', 2, 500, 500)
        self.assertEqual(P()[2], [74, 100])
        a.mover('equilibrado', 'cpu', 2, -500, -5, False)
        self.assertEqual(P()[2], [56, 0])
        a.deshacer(); self.assertEqual(P(), antes)

    def test_archivos(self):
        d = tmp(); a = M.Almacen(d/'b.json'); i = a.crear('render'); a.exportar(d/'p.json', i)
        self.assertEqual(M.Almacen(d/'b.json').d, a.d)
        self.assertEqual(a.importar(d/'p.json'), 1); self.assertEqual(len({p['nombre'] for p in a.d['perfiles']}), 5)
        antes = json.dumps(a.d)
        for malo in ('{', '[]', '{"formato":"rory-thermal-perfiles","version":1,"perfiles":[{"nombre":"x","curvas":{}}]}'):
            (d/'m.json').write_text(malo)
            with self.assertRaises(ValueError): a.importar(d/'m.json')
        self.assertEqual(json.dumps(a.d), antes)
        (d/'b.json').write_text('{roto'); b = M.Almacen(d/'b.json')
        self.assertTrue(b.aviso); self.assertEqual(len(list(d.glob('*dañado*'))), 1)

    def test_borrar(self):
        a = M.Almacen(tmp()/'b.json')
        a.cambiar(lambda d: d['reglas'].append(dict(tipo='bateria', perfil='silencio', activa=True)))
        a.borrar('silencio'); self.assertEqual(a.d['reglas'], []); a.borrar('render')
        with self.assertRaises(ValueError): a.borrar('equilibrado')


class Contrato(unittest.TestCase):
    def test_ejemplos_y_rechazos(self):
        L = [json.loads(x) for x in (F.parent/'shared/simulaciones.jsonl').read_text().splitlines()]
        for r in L: rt.validar_v1(r)
        for c in (dict(version=2), dict(simulation=False), dict(hardware_write=True), dict(error='x'), dict(fans=[]), dict(temperatures_c={}), dict(fans=L[1]['fans']+[7]), dict(fans=[7, 8]), dict(version=True)):
            with self.assertRaises((ValueError, KeyError)): rt.validar_v1({**L[1], **c})
        with self.assertRaises(ValueError): rt.validar_v2(L[1])

    V2 = dict(version=2, simulation=False, hardware_write=False, capabilities=dict(boost_write=False), monotonic_ns=10**10, sample_span_ms=10,
              temperatures_c={k: 50 for k in rt.TEMPS_V2}, missing_temperatures={}, limits={}, profile='balanced', dgpu='active',
              fans=[dict(role=r, rpm=0, max_rpm=4800, boost_raw=0) for r in ('cpu', 'gpu')],
              devices={k: dict(frequency_mhz=1, utilization_pct=None, power_w=20, power_source='platform_ppt.power1_input' if k == 'igpu' else None) for k in ('cpu', 'igpu', 'dgpu')},
              energy=dict(ppt_w=116, cpu_w=3.41, soc_w=1.46, dgpu_w=112), throttling={k: dict(thermal=False, electrical=k == 'dgpu', power=k == 'apu') for k in ('apu', 'dgpu')})

    def test_v2(self):
        val = lambda **c: rt.validar_v2({**self.V2, **c}, 10**10+10**9)
        self.assertEqual(val()['energia'], dict(ppt=116, cpu=3.41, soc=1.46, dgpu=112)); self.assertTrue(val()['limitacion']['dgpu']['electrico']); self.assertEqual(val()['fans']['cpu']['rpm'], 0); self.assertEqual(val()['alerta'], '')
        T = {**self.V2['temperatures_c'], 'dgpu_edge': None}
        self.assertEqual(val(temperatures_c=T, missing_temperatures=dict(dgpu_edge='suspended'))['alerta'], '')
        r = val(temperatures_c=T, missing_temperatures=dict(dgpu_edge='unavailable')); self.assertEqual(r['alerta'], 'missing_sensor'); self.assertIsNone(r['temps']['dgpu_edge'])
        viejo = {k: v for k, v in self.V2.items() if k not in ('energy', 'throttling')}; r = rt.validar_v2(viejo, 10**10)      # sin los campos nuevos: ausentes, nunca cero
        self.assertEqual({*r['energia'].values(), *r['limitacion']['apu'].values(), *r['limitacion']['dgpu'].values()}, {None})
        self.assertIsNone(val(energy=dict(ppt_w=30, cpu_w=None))['energia']['cpu'])
        for c in (dict(simulation=True), dict(hardware_write=True), dict(capabilities=dict(boost_write=True)), dict(monotonic_ns=10**9), dict(monotonic_ns=2*10**10),
                  dict(fans=[1, 2]), dict(devices={}), dict(error='x'), dict(energy=dict(ppt_w=-1)), dict(energy=[]), dict(throttling=dict(apu=dict(power=1))), dict(temperatures_c={**T, 'tctl': float('nan')}), dict(temperatures_c={**T, 'tctl': True})):
            with self.assertRaises((ValueError, KeyError)): val(**c)

    def test_reposo(self):
        T = {k: None if k.startswith('dgpu') else 50 for k in rt.TEMPS_V2}; motivo = {k: 'reposo' for k in T if T[k] is None}
        eq = {**self.V2['devices'], 'dgpu': dict(frequency_mhz=None, utilization_pct=None, power_w=None, power_source=None)}
        pausa = {**self.V2, 'temperatures_c': T, 'missing_temperatures': motivo, 'devices': eq}
        r = rt.validar_v2(pausa, 10**10); self.assertTrue(r['reposo']); self.assertEqual(r['alerta'], '')
        with self.assertRaises(ValueError): rt.validar_v2({**pausa, 'temperatures_c': {**T, 'tctl': None}, 'missing_temperatures': {**motivo, 'tctl': 'reposo'}}, 10**10)
        p = rt.Puente(10**6, origen='real'); p.reloj.stop()
        pon = lambda x: (setattr(p, '_d', rt.validar_v2(x, 10**10)), p._anotar())
        pon(self.V2); self.assertNotIn('previa', p.datos)
        pon(pausa); self.assertEqual(p.datos['previa']['temps']['dgpu_junction'], 50); self.assertIsNone(p._hist[-1]['dgpu_junction']); self.assertTrue(p._hist[-1]['reposo'])
        f = tmp()/'e.csv'; self.assertEqual(p.exportar(QUrl.fromLocalFile(str(f))), ''); a, b = rt.csv.DictReader(f.read_text().splitlines())
        self.assertEqual((a['w_conjunto'], a['w_cpu'], a['w_soc'], a['w_dgpu'], a['limite_apu_potencia'], a['limite_apu_termico'], a['dedicada_sin_consultar']), ('116', '3.41', '1.46', '20', '1', '0', '0'))
        self.assertEqual((b['w_dgpu'], b['uso_dgpu'], b['dedicada_sin_consultar']), ('', '', '1'))
        p._previa = (p._previa[0]-20, *p._previa[1:]); pon(pausa); self.assertNotIn('previa', p.datos)
        pon(self.V2); pon({**pausa, 'dgpu': 'suspended', 'missing_temperatures': {k: 'suspended' for k in motivo}}); self.assertNotIn('previa', p.datos)
        pon(pausa); self.assertNotIn('previa', p.datos); p.cerrar()

    def test_alertas(self):
        self.assertEqual({k: M.AJUSTES['alerta_' + k] for k in M.ALERTA}, rt.alertas.UMBRALES); self.assertTrue(all(M.ALERTA[k][1] < x for k, x in rt.alertas.LIMITES.items()))
        self.assertEqual(M.validar_ajustes(dict(alerta_tctl=105, alerta_dgpu_mem='x', alerta_dgpu_edge=70)) | dict(alerta_dgpu_edge=70), M.validar_ajustes({}) | dict(alerta_dgpu_edge=70))
        p = rt.Puente(10**6, origen='real'); p.reloj.stop(); t = rt.Taller(tmp()/'b.json'); al = rt.Alertas(p, t); reloj = [0]; al.motor = rt.alertas.Alertas(tmp(), lambda: reloj[0])
        def pon(tctl, veces=1, paso=2, rpm=5380, **k):
            for _ in range(veces):
                reloj[0] += paso; p._d, p._error = rt.validar_v2({**self.V2, 'temperatures_c': {**self.V2['temperatures_c'], 'tctl': tctl, **k}, 'fans': [{**f, 'rpm': rpm} for f in self.V2['fans']]}, 10**10), ''; p.lectura.emit(); p.cambio.emit()
            QTest.qWait(80)
        lineas = lambda: AVISOS.read_text().splitlines() if AVISOS.exists() else []
        AVISOS.unlink(missing_ok=True)
        pon(88, 20); self.assertEqual((al.activos, lineas()), ({}, [])); pon(92, 1); self.assertEqual(lineas(), [])                      # por debajo, o un pico suelto: nada
        pon(92, 60); self.assertIn('tctl', al.activos); self.assertEqual(len(lineas()), 1); self.assertIn('--urgency=normal', lineas()[0])      # sostenido: un solo aviso
        pon(106, 3); self.assertEqual(al.criticos, ['tctl']); self.assertEqual(len(lineas()), 2); self.assertIn('--urgency=critical', lineas()[1]); self.assertNotIn('--replace-id', lineas()[1])
        pon(70, 20); self.assertEqual(al.activos, {}); self.assertEqual(al.recientes[0]['sensor'], 'tctl'); self.assertEqual(al.recientes[0]['maximo'], 106); self.assertGreater(al.recientes[0]['duracion'], 100)
        pon(92, 10); self.assertEqual(len(lineas()), 2)                                                                              # vuelve enseguida: se enseña, pero no repite la notificación
        t.ajustar('alertas', False); self.assertEqual((al.activos, al.vigila), ({}, False)); pon(106, 5); self.assertEqual(len(lineas()), 2)
        t.ajustar('alertas', True); al.umbral('tctl', '105'); self.assertEqual(t.ajustes['alerta_tctl'], 90); al.umbral('tctl', '80'); reloj[0] += 9000; pon(82, 10); self.assertIn('tctl', al.activos)
        p._error = 'caído'; p.cambio.emit(); self.assertFalse(al.vigila); p.cerrar()

    def test_origenes_separados(self):
        p = rt.Puente(100, origen='real'); QTest.qWait(1200)
        self.assertEqual(p.error, ''); self.assertIn('dell_cpu', p.datos['temps']); n = len(p._hist); self.assertGreater(n, 2)
        p.elegir('load'); self.assertEqual(p.datos, {}); QTest.qWait(800)
        self.assertEqual(p.datos['temps']['tctl'], 76); self.assertTrue(all(x['escenario'] == 'load' for x in p._hist)); self.assertEqual(len(p._hists['real']), n)
        f = tmp()/'x.csv'; p.exportar(QUrl.fromLocalFile(str(f))); self.assertNotIn('REAL', f.read_text())
        p.elegir('real'); p.desfase -= 5; p._pedir(); QTest.qWait(500); self.assertEqual(p.error, ''); p.cerrar()

    def test_ventana_oculta_no_lee(self):
        p = rt.Puente(100, origen='real'); QTest.qWait(700); self.assertEqual(p.error, ''); n = len(p._hist)
        p.a_la_vista = lambda: False; QTest.qWait(600)
        self.assertIn('en pausa', p.error); self.assertEqual(p.datos, {}); self.assertEqual(p.p.state(), rt.QProcess.ProcessState.NotRunning); self.assertLessEqual(len(p._hist), n+1)
        p.a_la_vista = lambda: True; QTest.qWait(700); self.assertEqual(p.error, ''); self.assertEqual(p.fallos, 0); p.cerrar()

    def fallo(self, codigo, ms):
        s = tmp()/'api.py'; s.write_text(codigo); p = rt.Puente(100, dict(real=s, simulacion=s)); QTest.qWait(ms); r = p.error, p.datos; p.cerrar(); return r

    def test_backend_mudo_roto_y_muerto(self):
        self.assertIn('2 s', self.fallo('import time;time.sleep(9)', 2300)[0])
        e, d = self.fallo('import sys\nfor l in sys.stdin: print("{", flush=True)', 600); self.assertTrue(e); self.assertEqual(d, {})
        self.assertIn('cerró', self.fallo('', 600)[0])


class Ventana(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.malos = []
        cls.m, cls.p, cls.t = rt.montar(app, tmp()/'b.json', origen='simulacion', control=CONTROL)
        cls.m.warnings.connect(lambda L: cls.malos.extend(x.toString() for x in L))
        cls.w = cls.m.rootObjects()[0]; cls.p.reloj.setInterval(150)
    @classmethod
    def tearDownClass(cls): cls.t.ventilacion.cerrar(); cls.p.cerrar()

    def buscar(self, prefijo):
        def baja(i):
            yield i
            for h in i.childItems(): yield from baja(h)
        return [i for i in baja(self.w.contentItem()) if i.metaObject().className().startswith(prefijo)]

    def test_paginas_en_varios_tamanos_y_escenarios(self):
        for tam in ((720, 520), (1920, 1080)):
            self.w.setProperty('width', tam[0]); self.w.setProperty('height', tam[1])
            for e in ('idle', 'hot', 'lost', 'real'):
                self.p.elegir(e)
                for i in range(10): self.w.setProperty('pagina', i); QTest.qWait(60)
        self.assertEqual(self.malos, [])

    def test_estados_de_la_grafica(self):
        B, T, N = Contrato.V2, Contrato.V2['temperatures_c'], [k for k in rt.TEMPS_V2 if k.startswith('dgpu')]
        nada = dict(frequency_mhz=None, utilization_pct=None, power_w=None, power_source=None)
        def r(estado, motivo=None, uso=50, faltan=N):
            f = faltan if motivo else []
            eq = {**B['devices'], 'dgpu': nada if faltan is N and motivo else dict(frequency_mhz=900, utilization_pct=uso, power_w=30, power_source='x')}
            return rt.validar_v2({**B, 'dgpu': estado, 'devices': eq, 'temperatures_c': {**T, **{k: None for k in f}}, 'missing_temperatures': {k: motivo for k in f}}, 10**10)
        p = self.p; p.reloj.stop(); p.elegir('real'); p._parar()
        def pon(*L):
            p._previa = None
            for d in L: p._d, p._error = d, ''; p._anotar()
        def textos():
            def baja(i):
                if not i.isVisible(): return
                if i.metaObject().className().startswith('QQuickText'): yield i.property('text')
                for h in i.childItems(): yield from baja(h)
            return list(baja(self.w.contentItem()))
        casos = dict(Activa=[r('active')], Suspendida=[r('active'), r('suspended', 'suspended')])
        casos['En reposo'] = [r('active', uso=0), r('active', 'reposo')]
        casos['Sensor no disponible'] = [r('active'), r('unavailable', 'unavailable')]
        for nombre, L in [*casos.items(), ('En reposo', [r('active', uso=0)]), ('En reposo', [r('active', 'reposo')]), ('Sensor no disponible', [r('active', 'unavailable', faltan=N[:1])])]:
            pon(*L); vacia = L[-1]['temps']['dgpu_junction'] is None and 'previa' not in p.datos
            for pag in (0, 2):
                self.w.setProperty('pagina', pag); QTest.qWait(250); X = textos()
                self.assertIn(nombre, X); self.assertFalse(({'Activa', 'Suspendida', 'En reposo', 'Sensor no disponible'} - {nombre}) & set(X), (nombre, X))
                if vacia: self.assertIn('Sin temperatura', X)
                for malo in ('0°', '0 W', '0 MHz', '0 %' if vacia and pag == 2 else '0°'): self.assertNotIn(malo, X, (nombre, pag))
        # ventiladores sin dato: ni 0 RPM ni «Parado»
        d = r('active'); d['fans'] = {k: dict(rpm=None, boost=None, maximo=None) for k in d['fans']}; pon(d)
        for pag in (0, 3): self.w.setProperty('pagina', pag); QTest.qWait(250); X = textos(); self.assertFalse({'0', '0 RPM', 'Parado', '0 de 255'} & set(X), X)
        self.assertEqual(self.malos, []); p.reloj.start()

    def test_alertas_en_pantalla(self):
        QTest.qWait(400); p, al = self.p, self.t.alertas; p.reloj.stop(); p.elegir('real'); p._parar(); p._d, p._error = rt.validar_v2(Contrato.V2, 10**10), ''
        ver = lambda: [x.property('text') for x in self.buscar('QQuickText') if x.isVisible()]
        for criticos, titulo in (([], 'Temperatura elevada'), (['tctl'], 'En el límite')):
            al._r, al.viva = dict(activos=dict(tctl='CPU (Tctl) 92 °C'), criticos=criticos), True; al.cambio.emit(); p.cambio.emit()
            for pag in (0, 1, 8): self.w.setProperty('pagina', pag); QTest.qWait(250); X = ver(); self.assertIn(titulo, X); self.assertIn('CPU (Tctl) 92 °C', X); self.assertEqual('⚠ Elevada' in X, pag < 2)
        p.elegir('idle'); QTest.qWait(300); self.assertEqual(al.activos, {}); self.assertNotIn('Temperatura elevada', ver()); self.assertEqual(self.malos, []); p.reloj.start()

    def test_arrastrar_teclado_y_doble_clic(self):
        self.w.setProperty('width', 1360); self.w.setProperty('height', 860); self.w.setProperty('pagina', 4); QTest.qWait(500)
        ed = self.buscar('EditorCurva')[0]
        P = lambda: self.t.activo['curvas']['cpu']['puntos']
        W, H = ed.width(), ed.height()
        pos = lambda t, y: ed.mapToScene(QPointF(46+(t-30)/70*(W-66), 14+(1-y/100)*(H-48))).toPoint()
        a = P()[2]
        QTest.mousePress(self.w, Qt.LeftButton, Qt.NoModifier, pos(*a)); QTest.mouseMove(self.w, pos(66, 35)); QTest.mouseMove(self.w, pos(68, 40))
        QTest.mouseRelease(self.w, Qt.LeftButton, Qt.NoModifier, pos(68, 40)); QTest.qWait(50)
        self.assertEqual(P()[2], [68, 40])
        self.assertEqual(M.Almacen(self.t.a.ruta).perfil(self.t.a.d, 'equilibrado')['curvas']['cpu']['puntos'][2], [68, 40])
        QTest.keyClick(self.w, Qt.Key_Up); self.assertEqual(P()[2], [68, 41])
        n = len(P()); QTest.mouseDClick(self.w, Qt.LeftButton, Qt.NoModifier, pos(45, 60)); QTest.qWait(50)
        self.assertEqual(len(P()), n+1)
        guardado = json.loads(self.t.a.ruta.read_text())
        self.assertEqual(guardado['perfiles'][1]['curvas']['cpu']['puntos'], P())
        self.t.deshacer(); self.t.deshacer(); self.t.deshacer(); self.assertEqual(P()[2], a)

    def test_ventilacion_automatica(self):
        a, F_ = self.t.ventilacion, FALSO; 
        def ver(f, ms=9000):
            for _ in range(ms // 50):
                if f(): return True
                QTest.qWait(50)
            return False
        self.w.setProperty('width', 1360); self.w.setProperty('height', 860)
        def pulsa(tipo, nombre):
            b = next(x for x in self.buscar(tipo) if x.isVisible() and nombre in (x.property('text'), x.property('ayuda')) or tipo == 'Interruptor' and x.isVisible()); QTest.mouseClick(self.w, Qt.LeftButton, Qt.NoModifier, b.mapToScene(QPointF(b.width()/2, b.height()/2)).toPoint())
        F_.pon('tctl', 50000); self.assertTrue(ver(lambda: a.datos.get('perfil') == 'balanced')); self.w.setProperty('pagina', 3); QTest.qWait(500)
        pulsa('Interruptor', ''); self.assertTrue(ver(lambda: a.datos['auto'])); self.assertTrue(M.Almacen(self.t.a.ruta).d['ajustes']['auto'])
        F_.pon('tctl', 80000); self.assertTrue(ver(lambda: a.datos['activo'] == 'auto' and a.datos['perfil'] == 'performance')); QTest.qWait(300)
        self.assertTrue(any('umbral 72' in str(x.property('text')) for x in self.buscar('QQuickText') if x.isVisible()))
        pulsa('Interruptor', ''); self.assertTrue(ver(lambda: F_.perfil() == 'balanced', 3000)); self.assertFalse(self.t.ajustes['auto'])
        self.assertTrue(ver(lambda: a.datos['perfil'] == 'balanced')); pulsa('Boton', 'Rendimiento'); self.assertTrue(ver(lambda: a.datos['activo'] == 'manual')); pulsa('Boton', 'Equilibrado'); self.assertTrue(ver(lambda: a.datos['activo'] is None and F_.perfil() == 'balanced'))
        # umbrales: fuera de límites no cambian; dentro llegan al controlador
        for k, x in (('inicio', '95'), ('inicio', 'x'), ('fin', '70')): a.umbral(k, x)
        self.assertEqual([self.t.ajustes['auto_' + k] for k in ('inicio', 'fin', 'minimo')], [72, 58, 90])
        a.umbral('inicio', '75'); self.assertTrue(ver(lambda: a.datos['umbrales']['inicio'] == 75)); a.restablecer(); self.assertTrue(ver(lambda: a.datos['umbrales']['inicio'] == 72))
        # el controlador muere con el perfil puesto: se avisa, el perfil se suelta y se vuelve a abrir
        a.automatico(True); self.assertTrue(ver(lambda: a.datos.get('activo') == 'auto')); a.p.kill(); self.assertTrue(ver(lambda: a.error != '', 2000)); self.assertTrue(ver(lambda: F_.perfil() == 'balanced', 4000))
        self.assertTrue(ver(lambda: a.error == '' and a.datos.get('activo') == 'auto', 14000)); a.cerrar(); self.assertEqual(F_.perfil(), 'balanced'); self.assertEqual(self.malos, [])
        a.automatico(False); a.fin = False; a.vigia.start(); a._abrir(); F_.pon('tctl', 50000)

    def test_aplicar_siempre_bloqueado(self):
        self.w.setProperty('pagina', 3); QTest.qWait(300)
        B = [b for b in self.buscar('Boton') if b.property('text') == 'Aplicar al equipo']
        self.assertEqual(len(B), 2); self.assertFalse(any(b.isEnabled() for b in B))

    def test_sin_rutas_de_hardware(self):
        for f in [*F.glob('*.py'), *(F/'qml').glob('*.qml')]:
            for x in ('/sys/', '/dev/', 'pwm', 'sudo -', 'pkexec'): self.assertNotIn(x, f.read_text(), f.name)


if __name__ == '__main__':
    unittest.main()
