#!/usr/bin/env python3
"""Rory Thermal Control: interfaz gráfica. Los datos llegan de backend/ y los perfiles los pide el controlador aparte; aquí no se lee ni se escribe el equipo."""
import csv, json, os, signal, sys, time
from pathlib import Path
from PySide6.QtCore import Property, QObject, QProcess, QTimer, QUrl, Signal, Slot
from PySide6.QtGui import QFont, QGuiApplication, QIcon
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuickControls2 import QQuickStyle

AQUI = Path(__file__).resolve().parent
sys.path.insert(0, str(AQUI))
sys.path.append(str(AQUI.parent/'backend'))
import alertas, modelo

API = {'real': AQUI.parent/'backend'/'api_v2.py', 'simulacion': AQUI.parent/'backend'/'api.py'}
CONTROL = AQUI.parent/'validacion'/'ventilacion_automatica.py'
ESPERA_MS = 2000
CADUCA_S = 5
TEMPS = tuple(modelo.SENSORES)
TEMPS_V2 = (*TEMPS, 'dell_cpu', 'dell_gpu', 'acpitz')
CLAVES = (*TEMPS_V2, 'rpm_cpu', 'rpm_gpu', 'mhz_cpu', 'mhz_dgpu', 'uso_cpu', 'uso_dgpu', 'w_conjunto', 'w_cpu', 'w_soc', 'w_dgpu',
          *(f'limite_{q}_{t}' for q in ('apu', 'dgpu') for t in ('termico', 'electrico', 'potencia')))
LIMITACION = dict(thermal='termico', electrical='electrico', power='potencia')


def _num(v, a, b):
    """null es «no disponible». Un booleano, un NaN o un valor fuera de rango no son números válidos."""
    if v is not None and not (type(v) in (int, float) and a <= v <= b):
        raise ValueError('número fuera de lo esperado')
    return v


def _obj(v):
    if not isinstance(v, dict):
        raise ValueError('se esperaba un objeto')
    return v


def _energia(r):
    """Campos opcionales. La potencia conjunta ya incluye a la gráfica dedicada: las cuatro cifras no se suman ni se restan."""
    e, l = _obj(r.get('energy', {})), _obj(r.get('throttling', {}))
    w = {k: _num(e.get(k + '_w'), 0, 1000) for k in ('ppt', 'cpu', 'soc', 'dgpu')}
    lim = {q: {n: _obj(l.get(q, {})).get(k) for k, n in LIMITACION.items()} for q in ('apu', 'dgpu')}
    if any(v is not None and type(v) is not bool for x in lim.values() for v in x.values()):
        raise ValueError('indicador de limitación no válido')
    return w, lim


def _fans(r, campos):
    L = r.get('fans')
    if not isinstance(L, list) or len(L) != 2 or not all(isinstance(x, dict) for x in L) \
            or {x['role'] for x in L if x.get('role') in ('cpu', 'gpu')} != {'cpu', 'gpu'}:
        raise ValueError('ventiladores no válidos')
    return {x['role']: {k: _num(x[c], 0, t) for k, (c, t) in campos.items()} for x in L}


def _base(r, version, simulacion):
    r = _obj(r)
    if type(r.get('version')) is not int or r['version'] != version or r.get('simulation') is not simulacion or r.get('hardware_write') is not False:
        raise ValueError('versión o banderas inesperadas')
    if 'error' in r:
        raise ValueError(f"el backend respondió {str(r['error'])[:60]}")
    return r


def validar_v1(r):
    """Contrato shared/API.md: solo simulación."""
    r = _base(r, 1, True)
    t = _obj(r['temperatures_c'])
    if r['dgpu'] not in ('active', 'suspended') or not isinstance(r['profile'], str) or not isinstance(r['alert'], (str, type(None))):
        raise ValueError('estado no válido')
    return dict(temps={k: _num(t[k], -50, 200) for k in TEMPS}, fans=_fans(r, dict(rpm=('rpm', 20000), boost=('boost_raw', 255))),
                dgpu=r['dgpu'], perfil=r['profile'], alerta=r['alert'] or '', equipos={}, limites=False)


def validar_v2(r, ahora_ns=None):
    """Contrato shared/API_V2.md: telemetría real de solo lectura."""
    r = _base(r, 2, False)
    # Aquí no hay acciones que habilitar: si el backend anunciara permisos, sería un contrato que no conocemos
    if any(v is not False for v in _obj(r.get('capabilities', {})).values()):
        raise ValueError('el backend anuncia capacidades de escritura no acordadas')
    if type(r['monotonic_ns']) is not int:
        raise ValueError('sello de tiempo no válido')
    edad = ((ahora_ns or time.monotonic_ns()) - r['monotonic_ns'])/1e9 + _num(r['sample_span_ms'], 0, 1e5)/1e3
    if not 0 <= edad <= CADUCA_S:
        raise ValueError('la lectura está caducada')
    t, d, L = _obj(r['temperatures_c']), _obj(r['devices']), _obj(r['limits'])
    eq = {}
    for k in ('cpu', 'igpu', 'dgpu'):
        x = _obj(d[k])
        if not isinstance(x['power_source'], (str, type(None))):
            raise ValueError('origen de consumo no válido')
        eq[k] = dict(mhz=_num(x['frequency_mhz'], 0, 15000), uso=_num(x['utilization_pct'], 0, 100), w=_num(x['power_w'], 0, 1000),
                     origen=x['power_source'] or '', estado=x.get('state', ''))
    if r['dgpu'] not in ('active', 'suspended', 'unavailable') or not isinstance(r['profile'], (str, type(None))):
        raise ValueError('estado no válido')
    w, lim = _energia(r)
    temps = {k: _num(t[k], -50, 200) for k in TEMPS_V2}
    motivo = {k: _obj(r['missing_temperatures']).get(k) for k, v in temps.items() if v is None}
    if any(m == 'reposo' and not k.startswith('dgpu_') for k, m in motivo.items()):
        raise ValueError('pausa de lectura en un sensor que no la admite')
    # «reposo»: el backend deja de leer unos segundos la gráfica sin trabajo para que pueda dormirse. No es un fallo.
    faltan = [k for k, m in motivo.items() if m not in ('suspended', 'reposo')]
    return dict(temps=temps, fans=_fans(r, dict(rpm=('rpm', 20000), boost=('boost_raw', 255), maximo=('max_rpm', 20000))),
                dgpu=r['dgpu'], perfil=r['profile'] or '', alerta='missing_sensor' if faltan else '', equipos=eq, energia=w, limitacion=lim, reposo='reposo' in motivo.values(),
                limites=any(_obj(x).get('warning_c') is not None for x in L.values()))


VALIDAR = {'real': validar_v2, 'simulacion': validar_v1}


class Puente(QObject):
    """Habla con backend/api.py por tuberías, una petición a la vez."""
    cambio, historia, lectura = Signal(), Signal(), Signal()

    def __init__(self, intervalo=1000, api=API, origen='real', padre=None):
        super().__init__(padre)
        self.api, self._d, self._error, self._esc = api, {}, 'conectando con el backend', 'load'
        self._origen, self._hists, self.desfase = origen, {'real': [], 'simulacion': []}, self._dormido()
        self._previa = None
        self.a_la_vista = lambda: True      # montar() lo cambia: una ventana que no se ve no debe mantener despierta la gráfica
        self.t0, self.espera, self.buf, self.fallos = time.monotonic(), False, b'', 0
        self.p = QProcess(self)
        self.p.readyReadStandardOutput.connect(self._leer)
        self.p.finished.connect(lambda *_: self._cae('el backend se cerró'))
        self.p.errorOccurred.connect(lambda *_: self._cae('no se pudo usar el backend'))
        self.limite = QTimer(self, singleShot=True, interval=ESPERA_MS)
        self.limite.timeout.connect(lambda: self._cae('el backend no respondió en 2 s'))
        self.reloj = QTimer(self, interval=intervalo)
        self.reloj.timeout.connect(self._pedir)
        self.reloj.start()
        QTimer.singleShot(0, self._pedir)

    @property
    def _hist(self):
        return self._hists[self._origen]

    @staticmethod
    def _dormido():
        return time.clock_gettime(time.CLOCK_BOOTTIME) - time.clock_gettime(time.CLOCK_MONOTONIC)

    def _pedir(self):
        if self._dormido() - self.desfase > 1:      # el equipo se suspendió: lo anterior ya no vale
            self.desfase = self._dormido()
            self._parar()
            self._d, self._error = {}, 'el equipo acaba de reanudarse'
            self.cambio.emit()
        if self._origen == 'real' and not self.a_la_vista():
            if self._d or self.espera:
                self._parar()
                self._d, self._error = {}, 'en pausa mientras la ventana no se ve'
                self.cambio.emit()
            return
        if self.espera:
            return
        if self.p.state() == QProcess.ProcessState.NotRunning:
            if self.fallos and time.monotonic() < self.reintento:
                return
            self.buf = b''
            self.p.start(sys.executable, ['-I', str(self.api[self._origen]), *(['--idle-pause'] if self._origen == 'real' else [])])
        self.espera = True
        self.limite.start()
        self.p.write(json.dumps(dict(op='snapshot') | (dict(scenario=self._esc) if self._origen == 'simulacion' else {})).encode() + b'\n')

    def _leer(self):
        self.buf += bytes(self.p.readAllStandardOutput())
        if len(self.buf) > 65536:
            return self._cae('respuesta demasiado larga')
        while b'\n' in self.buf:
            linea, self.buf = self.buf.split(b'\n', 1)
            if not self.espera:
                continue
            self.espera = False
            self.limite.stop()
            try:
                self._d, self._error, self.fallos = VALIDAR[self._origen](json.loads(linea)), '', 0
                self.lectura.emit()
            except (ValueError, TypeError, KeyError, AttributeError, RecursionError) as e:
                self._d, self._error = {}, f'falta el dato {e}' if isinstance(e, KeyError) else str(e)
            self._anotar()

    def _cae(self, motivo):
        self._parar()
        self._d, self._error = {}, motivo
        self.fallos += 1
        self.reintento = time.monotonic() + min(30, 2**self.fallos)
        self._anotar()

    def _parar(self):
        self.limite.stop()
        self.espera, self.buf = False, b''
        if self.p.state() != QProcess.ProcessState.NotRunning:
            self.p.blockSignals(True)
            self.p.kill()
            self.p.waitForFinished(500)
            self.p.blockSignals(False)

    def _recordar(self):
        """Durante el reposo se enseña la última lectura de la gráfica, siempre con su antigüedad y nunca en el historial."""
        ahora = time.monotonic()
        if self._d.get('dgpu') == 'active' and not self._d.get('reposo'):
            self._previa = ahora, {k: v for k, v in self._d['temps'].items() if k.startswith('dgpu_')}, self._d['equipos'].get('dgpu', {})
        elif not self._d.get('reposo'):
            self._previa = None
        if self._d.get('reposo') and self._previa and ahora - self._previa[0] <= 15:
            self._d['previa'] = dict(hace=round(ahora - self._previa[0]), temps=self._previa[1], dgpu=self._previa[2])

    def _anotar(self):
        self._recordar()
        t, f, e = self._d.get('temps', {}), self._d.get('fans', {}), self._d.get('equipos', {})
        x = lambda k, c: e.get(k, {}).get(c)
        self._hist.append(dict(s=round(time.monotonic()-self.t0, 1), hora=time.strftime('%H:%M:%S'), escenario=self._esc if self._origen == 'simulacion' else '', reposo=self._d.get('reposo', False),
                               **{k: t.get(k) for k in TEMPS_V2}, rpm_cpu=f.get('cpu', {}).get('rpm'), rpm_gpu=f.get('gpu', {}).get('rpm'),
                               mhz_cpu=x('cpu', 'mhz'), mhz_dgpu=x('dgpu', 'mhz'), uso_cpu=x('cpu', 'uso'), uso_dgpu=x('dgpu', 'uso'),
                               **{'w_' + n: self._d.get('energia', {}).get(k) for k, n in dict(ppt='conjunto', cpu='cpu', soc='soc').items()}, w_dgpu=x('dgpu', 'w'),
                               **{f'limite_{q}_{n}': self._d.get('limitacion', {}).get(q, {}).get(n) for q in ('apu', 'dgpu') for n in LIMITACION.values()}))
        del self._hist[:-3600]
        self.cambio.emit()
        self.historia.emit()

    def cerrar(self):
        self.reloj.stop()
        self.limite.stop()
        self.p.blockSignals(True)
        self.p.closeWriteChannel()
        if self.p.state() != QProcess.ProcessState.NotRunning and not self.p.waitForFinished(800):
            self.p.kill()
            self.p.waitForFinished(500)

    datos = Property('QVariantMap', lambda s: s._d, notify=cambio)
    error = Property(str, lambda s: s._error, notify=cambio)
    escenario = Property(str, lambda s: s._esc, notify=cambio)
    origen = Property(str, lambda s: s._origen, notify=cambio)

    @Slot(str)
    def elegir(self, e):
        o = 'real' if e == 'real' else 'simulacion' if e in ('idle', 'load', 'hot', 'lost') else None
        if not o:
            return
        if o != self._origen:      # cada origen con su proceso, sus datos y su historial: nunca se mezclan
            self._parar()
            self._origen, self._d, self._error, self.fallos = o, {}, 'conectando con el backend', 0
        if o == 'simulacion':
            self._esc = e
        self.cambio.emit()
        self.historia.emit()
        self._pedir()

    @Slot(int, result='QVariantList')
    def tramo(self, segundos):
        ahora = time.monotonic()-self.t0
        L = [dict(x, hace=x['s']-ahora) for x in self._hist if x['s'] >= ahora-segundos]
        return L[::max(1, len(L)//600)]

    @Slot()
    def borrar(self):
        self._hist.clear()
        self.historia.emit()

    @Slot(QUrl, result=str)
    def exportar(self, url):
        try:
            with open(url.toLocalFile(), 'w', newline='') as fh:
                w = csv.writer(fh)
                w.writerow(['origen', 'hora', 'segundo', 'escenario', 'dedicada_sin_consultar', *CLAVES])
                w.writerows(['LECTURA REAL' if self._origen == 'real' else 'SIMULACION', x['hora'], x['s'], x['escenario'], int(x['reposo']), *(int(x[k]) if type(x[k]) is bool else x[k] for k in CLAVES)] for x in self._hist)
            return ''
        except OSError as e:
            return f'No se pudo exportar: {e.strerror}'


class Taller(QObject):
    """Expone los borradores a QML. Cada operación devuelve '' o el motivo del fallo por la señal aviso."""
    cambio = Signal()
    aviso = Signal(str, bool)

    def __init__(self, ruta=None, padre=None):
        super().__init__(padre)
        self.a = modelo.Almacen(ruta)

    def _haz(self, f, bien=''):
        try:
            r = f()
            if bien:
                self.aviso.emit(bien, True)
            return r
        except (ValueError, OSError, StopIteration, IndexError, TypeError) as e:
            self.aviso.emit(f'No se guardó: {e}', False)
        finally:
            self.cambio.emit()

    perfiles = Property('QVariantList', lambda s: s.a.d['perfiles'], notify=cambio)
    reglas = Property('QVariantList', lambda s: s.a.d['reglas'], notify=cambio)
    ajustes = Property('QVariantMap', lambda s: s.a.d['ajustes'], notify=cambio)
    activo = Property('QVariantMap', lambda s: s.a.perfil(s.a.d, s.a.d['activo']), notify=cambio)
    puedeDeshacer = Property(bool, lambda s: bool(s.a.pasado), notify=cambio)
    sensores = Property('QVariantList', lambda s: [dict(id=k, nombre=v) for k, v in modelo.SENSORES.items()], constant=True)
    ruta = Property(str, lambda s: str(s.a.ruta), constant=True)
    avisoInicial = Property(str, lambda s: s.a.aviso, constant=True)

    @Slot(str)
    def activar(self, i): self._haz(lambda: self.a.cambiar(lambda d: d.update(activo=i)))
    @Slot()
    def crear(self): self._haz(self.a.crear, 'Perfil creado')
    @Slot(str)
    def duplicar(self, i): self._haz(lambda: self.a.crear(i), 'Perfil duplicado')
    @Slot(str)
    def borrar(self, i): self._haz(lambda: self.a.borrar(i), 'Perfil eliminado. Puedes deshacerlo.')
    @Slot()
    def deshacer(self): self._haz(self.a.deshacer)
    @Slot(str, str, str)
    def describir(self, i, campo, v):
        if campo in ('nombre', 'descripcion'):
            self._haz(lambda: self.a.cambiar(lambda d: self.a.perfil(d, i).update({campo: v})))
    @Slot(str, str)
    def apps(self, i, v):
        L = list(dict.fromkeys(x.strip() for x in v.split(',') if x.strip()))
        self._haz(lambda: self.a.cambiar(lambda d: self.a.perfil(d, i).update(apps=L)))
    @Slot(str, str, str)
    def sensor(self, i, v, s): self._haz(lambda: self.a.cambiar(lambda d: self.a.perfil(d, i)['curvas'][v].update(sensor=s)))
    @Slot(str, str, int, float, float, bool)
    def mover(self, i, v, k, t, y, marcar): self._haz(lambda: self.a.mover(i, v, k, t, y, marcar))
    @Slot()
    def soltar(self): self._haz(self.a.guardar)
    @Slot(str, str, float, float, result=int)
    def agregar(self, i, v, t, y):
        r = self._haz(lambda: self.a.agregar(i, v, t, y))
        return -1 if r is None else r
    @Slot(str, str, int)
    def quitar(self, i, v, k): self._haz(lambda: self.a.quitar(i, v, k))
    @Slot(str, str)
    def copiarCurva(self, i, de):
        a = 'gpu' if de == 'cpu' else 'cpu'
        def f(d):
            c = self.a.perfil(d, i)['curvas']
            c[a]['puntos'] = [list(p) for p in c[de]['puntos']]
        self._haz(lambda: self.a.cambiar(f), 'Curva copiada al otro ventilador')
    @Slot('QVariantList', float, result=float)
    def evaluar(self, P, t): return modelo.evaluar(P, t)
    @Slot('QVariantMap', result='QVariantList')
    def avisos(self, c): return modelo.avisos(c)
    @Slot(str, str, str)
    def nuevaRegla(self, tipo, valor, perfil):
        try:
            v = int(valor) if tipo == 'temperatura' else valor
        except ValueError:
            v = None
        self._haz(lambda: self.a.cambiar(lambda d: d['reglas'].append(dict(tipo=tipo, valor=v, perfil=perfil, activa=True))))
    @Slot(int, bool)
    def activarRegla(self, k, v): self._haz(lambda: self.a.cambiar(lambda d: d['reglas'][k].update(activa=v)))
    @Slot(int)
    def quitarRegla(self, k): self._haz(lambda: self.a.cambiar(lambda d: d['reglas'].pop(k)))
    @Slot(int, int)
    def ordenarRegla(self, k, paso):
        def f(d):
            R = d['reglas']
            if 0 <= k+paso < len(R):
                R[k], R[k+paso] = R[k+paso], R[k]
        self._haz(lambda: self.a.cambiar(f))
    @Slot(str, 'QVariant')
    def ajustar(self, k, v): self._haz(lambda: self.a.cambiar(lambda d: d['ajustes'].update({k: int(v) if k == 'intervalo' or k.startswith(('auto_', 'alerta_')) else v}), False))
    @Slot(QUrl, str)
    def exportar(self, url, i): self._haz(lambda: self.a.exportar(url.toLocalFile(), i or None), 'Perfiles exportados')
    @Slot(QUrl)
    def importar(self, url):
        n = self._haz(lambda: self.a.importar(url.toLocalFile()))
        if n:
            self.aviso.emit(f'{n} perfil(es) importados', True)


class Ventilacion(QObject):
    """Lanza el controlador automático y habla con él por tuberías. Al cerrarse la tubería, él suelta el perfil y termina."""
    cambio = Signal()
    MUDO_S = 15

    def __init__(self, taller, programa=CONTROL, padre=None):
        super().__init__(padre)
        self.t, self.programa, self._d, self._error, self.buf, self.fallos, self.fin = taller, programa, {}, 'iniciando el controlador', b'', 0, False
        self.p = QProcess(self)
        self.p.setProcessChannelMode(QProcess.ProcessChannelMode.ForwardedErrorChannel)
        self.p.readyReadStandardOutput.connect(self._leer)
        self.p.finished.connect(lambda *_: self._cae())
        self.p.errorOccurred.connect(lambda e: e == QProcess.ProcessError.FailedToStart and self._cae())
        self.vigia = QTimer(self, interval=1000)
        self.vigia.timeout.connect(self._vigilar)
        self.vigia.start()
        self.reintento = 0
        self._abrir()

    def _abrir(self):
        self.buf, self.visto, self.reintento = b'', time.monotonic(), 0
        self.p.start(sys.executable, ['-IB', str(self.programa), '--servir'])
        self._umbrales()
        if self.t.a.d['ajustes']['auto']:
            self._di(op='auto', v=True)

    def _di(self, **o):
        self.p.write(json.dumps(o).encode() + b'\n')

    def _umbrales(self):
        a = self.t.a.d['ajustes']
        self._di(op='umbrales', **{k: a['auto_' + k] for k in ('inicio', 'fin', 'minimo')})

    def _leer(self):
        self.buf += bytes(self.p.readAllStandardOutput())
        *L, self.buf = self.buf.split(b'\n')
        for l in L:
            try:
                d = json.loads(l)
                if d.get('error'):
                    self._error, self._d = d['error'], {}
                    continue
                if d['activo'] not in (None, 'auto', 'manual') or not isinstance(d['eventos'], list):
                    raise ValueError
            except (ValueError, KeyError, AttributeError, TypeError):
                continue
            self._d, self._error, self.visto, self.fallos = d, '', time.monotonic(), 0
            if d.get('aviso'):
                self.t.aviso.emit(f"No se aplicó: {d['aviso']}", False)
        self.cambio.emit()

    def _cae(self):
        if self.fin:
            return
        if self._error == '' or self._error == 'iniciando el controlador':
            self._error = 'el controlador se cerró'
        self._d, self.fallos = {}, self.fallos + 1
        self.reintento = time.monotonic() + min(60, 3 * 2**self.fallos)
        self.cambio.emit()

    def _vigilar(self):
        parado = self.p.state() == QProcess.ProcessState.NotRunning
        if parado and self.reintento and time.monotonic() >= self.reintento:
            self._abrir()
        elif not parado and time.monotonic() - self.visto > self.MUDO_S:      # colgado: al matarlo, el servicio de energía suelta el perfil
            self._error = 'el controlador dejó de responder'
            self.p.kill()

    def cerrar(self):
        self.fin = True
        self.vigia.stop()
        if self.p.state() != QProcess.ProcessState.NotRunning:
            self.p.closeWriteChannel()
            if not self.p.waitForFinished(9000):
                self.p.kill()
                self.p.waitForFinished(1000)

    datos = Property('QVariantMap', lambda s: s._d, notify=cambio)
    error = Property(str, lambda s: s._error, notify=cambio)

    @Slot(bool)
    def automatico(self, v):
        self.t.ajustar('auto', v)
        self._di(op='auto', v=v)
        self.cambio.emit()

    @Slot(str)
    def perfil(self, x):
        self.t.ajustar('auto', False)
        self._di(op='perfil', v=x)

    @Slot(str, str)
    def umbral(self, k, texto):
        a = self.t.a.d['ajustes']
        u = {x: a['auto_' + x] for x in ('inicio', 'fin', 'minimo')}
        try:
            u[k] = int(texto)
        except ValueError:
            return self.t.aviso.emit('Escribe un número entero', False)
        L = modelo.AUTO
        if not L[k][0] <= u[k] <= L[k][1]:
            return self.t.aviso.emit(f'Debe estar entre {L[k][0]} y {L[k][1]}', False)
        if u['inicio'] - u['fin'] < L['separacion']:
            return self.t.aviso.emit(f"Desactivar debe quedar al menos {L['separacion']} °C por debajo de activar", False)
        self.t.ajustar('auto_' + k, u[k])
        self._umbrales()

    @Slot()
    def restablecer(self):
        self.t._haz(lambda: self.t.a.cambiar(lambda d: d['ajustes'].update({k: v for k, v in modelo.AJUSTES.items() if k.startswith('auto_')}), False), 'Umbrales provisionales restablecidos')
        self._umbrales()


class Alertas(QObject):
    """Pasa cada lectura real al motor de backend/alertas.py y enseña lo que devuelve. Solo informa: no cambia nada del equipo."""
    cambio = Signal()

    def __init__(self, puente, taller, padre=None):
        super().__init__(padre)
        self.p, self.t, self.motor, self._r, self.fallo, self.viva = puente, taller, alertas.Alertas(), {}, '', False
        self.n = QProcess(self)      # cada aviso es una notificación propia: todas quedan en el centro hasta descartarlas
        self.n.finished.connect(self._enviada)
        self.n.errorOccurred.connect(lambda *_: self._falla('no se encontró notify-send'))
        puente.lectura.connect(self._leer)
        puente.cambio.connect(self._revisar)
        taller.cambio.connect(self._revisar)

    def _umbrales(self):
        return {k: self.t.a.d['ajustes']['alerta_' + k] for k in alertas.LIMITES}

    def _leer(self):
        if self.p.origen != 'real' or not self.t.a.d['ajustes']['alertas']:
            return
        d = self.p.datos
        r = self.motor.paso({k: d['temps'].get(k) for k in alertas.LIMITES}, [d['fans'][k]['rpm'] for k in ('cpu', 'gpu')], self._umbrales())
        self._r, self.viva = r, True
        if r['aviso']:
            self.notificar('Temperatura en el límite del fabricante' if r['criticos'] else 'Temperatura elevada', r['aviso'], bool(r['criticos']))
        self.cambio.emit()

    def _revisar(self):
        """Sin lecturas reales no se vigila: se cierra lo que estuviera abierto en vez de darlo por enfriado."""
        if self.viva and (self.p.origen != 'real' or self.p.error or not self.t.a.d['ajustes']['alertas']):
            self.cerrar()
        self.cambio.emit()

    def notificar(self, titulo, texto, critica=False):
        if self.n.state() != QProcess.ProcessState.NotRunning:
            self.n.blockSignals(True); self.n.kill(); self.n.waitForFinished(300); self.n.blockSignals(False)
        self.n.start('notify-send', ['--app-name=Rory Thermal Control', f"--icon={AQUI/'qml'/'icono.svg'}", '--urgency=' + ('critical' if critica else 'normal'),
                                     '--', titulo, texto])

    def _enviada(self, codigo, _):
        if codigo:
            return self._falla('el escritorio no la aceptó')
        self.fallo = ''
        self.cambio.emit()

    def _falla(self, motivo):
        self.fallo = f'No se pudo mostrar la notificación: {motivo}'
        self.cambio.emit()

    def cerrar(self):
        if self.viva:
            self.motor.cerrar()
        self._r, self.viva = {}, False

    activos = Property('QVariantMap', lambda s: s._r.get('activos', {}), notify=cambio)
    criticos = Property('QVariantList', lambda s: s._r.get('criticos', []), notify=cambio)
    error = Property(str, lambda s: s._r.get('error') or s.fallo, notify=cambio)
    vigila = Property(bool, lambda s: s.viva, notify=cambio)
    recientes = Property('QVariantList', lambda s: list(s.motor.recientes), notify=cambio)
    limites = Property('QVariantMap', lambda s: dict(alertas.LIMITES), constant=True)

    @Slot()
    def probar(self):
        self.notificar('Prueba de aviso', 'Así se verán los avisos de temperatura. No ha pasado nada.')

    @Slot(str, str)
    def umbral(self, k, texto):
        a, b = modelo.ALERTA[k]
        try:
            v = int(texto)
        except ValueError:
            return self.t.aviso.emit('Escribe un número entero', False)
        if not a <= v <= b:
            return self.t.aviso.emit(f'Debe estar entre {a} y {b} °C', False)
        self.t.ajustar('alerta_' + k, v)

    @Slot()
    def restablecer(self):
        self.t._haz(lambda: self.t.a.cambiar(lambda d: d['ajustes'].update({k: v for k, v in modelo.AJUSTES.items() if k.startswith('alerta_')}), False), 'Avisos restablecidos')


def montar(app, ruta=None, api=API, origen='real', control=CONTROL):
    t = Taller(ruta)
    a = Ventilacion(t, control)
    p = Puente(t.a.d['ajustes']['intervalo'], api, origen)
    t.cambio.connect(lambda: p.reloj.interval() != t.a.d['ajustes']['intervalo'] and p.reloj.setInterval(t.a.d['ajustes']['intervalo']))
    al = Alertas(p, t)
    m = QQmlApplicationEngine()
    m.setInitialProperties({'puente': p, 'taller': t, 'auto': a, 'alertas': al})
    m.load(QUrl.fromLocalFile(str(AQUI/'qml'/'Main.qml')))
    if m.rootObjects():
        w = m.rootObjects()[0]
        p.a_la_vista = lambda: t.a.d['ajustes']['segundo_plano'] or t.a.d['ajustes']['alertas'] or w.isExposed()
    app.aboutToQuit.connect(al.cerrar)
    app.aboutToQuit.connect(p.cerrar)
    app.aboutToQuit.connect(a.cerrar)
    t.ventilacion, t.alertas = a, al
    return m, p, t


if __name__ == '__main__':
    if os.geteuid() == 0:
        sys.exit('Rory Thermal Control no debe ejecutarse como administrador. Ábrela con tu usuario normal, sin sudo.')
    QQuickStyle.setStyle('Basic')
    app = QGuiApplication(sys.argv)
    app.setApplicationName('Rory Thermal Control')
    app.setDesktopFileName('rory-thermal-control')
    app.setWindowIcon(QIcon(str(AQUI/'qml'/'icono.svg')))
    app.setFont(QFont('Noto Sans', 10))
    m, p, t = montar(app)
    for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(s, lambda *_: app.quit())      # el reloj de Qt deja que Python las atienda
    sys.exit(app.exec() if m.rootObjects() else 1)
