"""Avisos de la G5 5505. Solo usa muestras adquiridas por la interfaz."""
from collections import deque
from datetime import datetime
import json
import os
from pathlib import Path
from statistics import median
import time

# Tjmax del Ryzen 4800H y temp*_crit de esta RX 5600M. Ninguno es una orden.
LIMITES = dict(tctl=105, dgpu_edge=100, dgpu_junction=100, dgpu_mem=105)
UMBRALES = dict(tctl=90, dgpu_edge=85, dgpu_junction=90, dgpu_mem=95)
NOMBRES = dict(tctl='CPU (Tctl)', dgpu_edge='GPU', dgpu_junction='Punto caliente',
               dgpu_mem='Memoria gráfica')
RPM_ALTAS = 5100  # ~95 % de las 5400 observadas. WMI declara 4800.
TOLERANCIA = 20  # La RX puede estar en pausa 8 s entre consultas.


def umbral(k, ajustes):
    valor = (ajustes or {}).get(k)
    return valor if type(valor) is int and 50 <= valor < LIMITES[k] else UMBRALES[k]


class Alertas:
    def __init__(self, carpeta=None, reloj=time.monotonic):
        raiz = Path(os.environ.get('XDG_STATE_HOME') or Path.home()/'.local/state')
        self.ruta = Path(carpeta or raiz/'rory-thermal-control')/'alertas.jsonl'
        self.reloj = reloj
        self.eventos = {}
        self.pendientes = {}
        self.ventana = deque()
        self.avisado = {}
        self.error = ''
        self.recientes = []
        self._cargar()

    def _actualizar(self, fila):
        self.recientes = [fila] + [x for x in self.recientes if x['id'] != fila['id']][:11]

    def _cargar(self):
        for ruta in (self.ruta.with_suffix('.jsonl.1'), self.ruta):
            try:
                with ruta.open('rb') as f:
                    f.seek(max(0, os.fstat(f.fileno()).st_size - 32768))
                    for linea in f:
                        try:
                            fila = json.loads(linea)
                            if isinstance(fila, dict) and all(k in fila for k in
                                    ('id','hora','sensor','texto','maximo','duracion')):
                                self._actualizar(fila)
                        except (ValueError, RecursionError):
                            continue
            except FileNotFoundError:
                pass
            except OSError as exc:
                self.error = f'No se pudo leer el historial térmico ({exc.strerror})'
        for fila in self.recientes:
            if fila['duracion'] is None:
                fila['texto'] = f"{fila['texto']} · fin sin registrar"
                fila['duracion'] = fila.get('observado_s', 0)

    def _registro(self, tipo, k, motivo=''):
        e = self.eventos[k]
        observado = round(e['ultimo']-e['t'], 1)
        fila = dict(id=e['id'], hora=e['hora'], sensor=k, tipo=tipo, texto=e['texto'],
                    duracion=observado if tipo == 'fin' else None, observado_s=observado,
                    maximo=e['maximo'], umbral_c=e['umbral'], referencia_c=LIMITES.get(k),
                    critico=e['critico'], motivo=motivo, registrado=datetime.now().astimezone().isoformat())
        self._actualizar(fila)
        try:
            self.ruta.parent.mkdir(parents=True, exist_ok=True)
            if self.ruta.exists() and self.ruta.stat().st_size >= 2**21:
                self.ruta.replace(self.ruta.with_suffix('.jsonl.1'))
            with self.ruta.open('a', encoding='utf-8') as f:
                f.write(json.dumps(fila, ensure_ascii=False) + '\n')
        except OSError as exc:
            self.error = f'No se pudo registrar la alerta térmica ({exc.strerror})'

    def _fin(self, k, motivo):
        self._registro('fin', k, motivo)
        del self.eventos[k]

    def cerrar(self):
        for k in list(self.eventos):
            self._fin(k, 'fin de observación')
        self.ventana.clear()
        self.pendientes.clear()

    def _subida(self, t, datos, rpm):
        v = self.ventana
        if len(rpm) != 2 or not all(type(x) in (float, int) and RPM_ALTAS <= x <= 6000 for x in rpm):
            v.clear()
            return {}
        if v and t-v[-1][0] > 8:
            v.clear()
        v.append((t, datos))
        while len(v) > 1 and t-v[1][0] >= 120:
            v.popleft()
        suben = {}
        for k in datos:
            for lapso in (30, 120):
                # Tres medianas para descartar picos aislados. Exigir datos continuos.
                if t-v[0][0] < lapso:
                    continue
                franjas = [[], [], []]
                for ts, d in reversed(v):
                    if t-ts > lapso:
                        break
                    if k not in d:
                        franjas = None
                        break
                    franjas[min(2, int(3*(t-ts)/lapso))].append(d[k])
                if not franjas or not all(franjas):
                    continue
                actual, medio, inicial = map(median, franjas)
                if actual-inicial >= 4 and inicial < medio < actual:
                    suben[k] = f'{NOMBRES[k]} +{actual-inicial:.1f} °C en {lapso} s'
                    break
        return suben

    def paso(self, temps, rpm, umbrales=None):
        t = self.reloj()
        datos = {k: temps[k] for k in LIMITES
                 if type(temps.get(k)) in (float, int) and -50 <= temps[k] <= 200}
        subida = self._subida(t, datos, rpm)
        activos, criticos, nuevos = {}, [], []
        for k in (*LIMITES, 'subida'):
            tendencia = k == 'subida'
            valor = datos.get(k)
            e = self.eventos.get(k)
            if e and t-e['ultimo'] > TOLERANCIA:
                self._fin(k, 'lectura interrumpida')
                e = None
            if tendencia:
                nivel, critico = None, False
                supera, bajo = bool(subida), not subida
                texto = 'Temperatura en aumento con ambos ventiladores cerca del máximo. ' + ', '.join(subida.values())
            else:
                if valor is None:
                    # Una pausa breve de la RX no implica enfriamiento.
                    continue
                nivel = umbral(k, umbrales)
                supera, bajo = valor >= nivel, valor <= nivel-3
                critico = valor >= LIMITES[k]
                texto = f'{NOMBRES[k]} {valor:.1f} °C · aviso desde {nivel} °C'
                if critico:
                    texto += f' · alcanzada la referencia de {LIMITES[k]} °C'
                    criticos.append(k)
            inicio = e is None
            if inicio:
                if not supera:
                    self.pendientes.pop(k, None)
                    continue
                if not (critico or tendencia):
                    primero, anterior, previo = self.pendientes.get(k, (t, t, nivel))
                    if t-anterior > TOLERANCIA or previo != nivel:
                        primero = t
                    self.pendientes[k] = (primero, t, nivel)
                    if t-primero < 10:
                        continue
                self.pendientes.pop(k, None)
                ahora = datetime.now().astimezone()
                e = self.eventos[k] = dict(t=t, id=f'{k}-{ahora.isoformat()}', hora=ahora.strftime('%F %T'),
                                           umbral=nivel, maximo=valor, critico=False, bajo=None, cerca=False)
            e['ultimo'] = t
            if valor is not None:
                e['maximo'] = max(valor, e['maximo'])
                for fila in self.recientes:
                    if fila['id'] == e['id']:
                        fila['maximo'] = e['maximo']
                        break
            if bajo:
                if e['bajo'] is None:
                    e['bajo'] = t
                if t-e['bajo'] >= 10:
                    self._fin(k, 'tendencia terminada' if tendencia else 'por debajo del umbral')
                    continue
            else:
                e['bajo'] = None
            activos[k] = 'Comprobando si cesó la subida' if tendencia and bajo else texto
            escalada = critico and not e['critico']
            if inicio or escalada:
                e.update(critico=critico, texto=texto)
                self._registro('inicio' if inicio else 'referencia', k)
            # Una subida lejana queda en pantalla e historial. No interrumpir
            # el escritorio hasta estar a 5 °C del aviso o superarlo.
            cerca = tendencia and any(datos[s] >= umbral(s, umbrales)-5 for s in subida)
            if (cerca and not e['cerca']) if tendencia else (inicio or escalada):
                e['cerca'] = cerca
                # La referencia crítica tiene su propio periodo de silencio.
                canal = (k, critico)
                if t-self.avisado.get(canal, -1e9) >= 300:
                    nuevos.append(texto)
                    self.avisado[canal] = t
                    if critico:
                        self.avisado[k, False] = t
        return dict(activos=activos, criticos=criticos, aviso='\n'.join(nuevos), error=self.error)
