#!/usr/bin/env python3
"""Ventilación anticipada con el perfil oficial de Dell. Sin root y sin escribir en los ventiladores.

   ventilacion_automatica.py            observa y dice lo que haría; no cambia nada
   ventilacion_automatica.py --actuar   retiene el perfil de rendimiento mientras el procesador esté caliente
   ventilacion_automatica.py --servir   lo usa la interfaz: órdenes y estado en JSON por tuberías (ver Servicio)

La retención es de power-profiles-daemon: si este programa termina, falla o muere, el servicio la suelta y la Dell vuelve a equilibrado.
Solo actúa partiendo de equilibrado y con cargador. Si cambias el perfil a mano, tu elección manda y no vuelve a actuar en 10 minutos."""
import argparse, collections, csv, fcntl, glob, json, os, re, select, signal, subprocess, sys, time
from pathlib import Path

PERFIL, AC = '/sys/firmware/acpi/platform_profile', '/sys/class/power_supply/AC/online'
MEDIA_S, PAUSA_S, PASO_S = 10, 600, 2
UMBRALES = dict(inicio=72, fin=58, minimo=90)
LIMITES = dict(inicio=(65, 85), fin=(50, 75), minimo=(30, 600), separacion=8)
NOMBRES = {'performance': 'Rendimiento', 'balanced': 'Equilibrado', 'power-saver': 'Ahorro'}


def lee(p):
    with open(p) as fh: return fh.read().strip()


def validar_umbrales(inicio, fin, minimo):
    v = dict(inicio=inicio, fin=fin, minimo=minimo)
    for k, que in (('inicio', 'activar'), ('fin', 'desactivar'), ('minimo', 'el tiempo mínimo')):
        a, b = LIMITES[k]
        if type(v[k]) not in (int, float) or not a <= v[k] <= b: raise ValueError(f'{que}: debe estar entre {a} y {b}')
    if inicio - fin < LIMITES['separacion']: raise ValueError(f"desactivar debe estar al menos {LIMITES['separacion']} °C por debajo de activar")
    return v


class Decision:
    """Con histéresis: empieza con la media de 10 s >= inicio; suelta con la media <= fin, pasado un mínimo."""
    def __init__(self, inicio=72, fin=58, minimo=90):
        self.inicio, self.fin, self.minimo, self.v, self.desde, self.media = inicio, fin, minimo, collections.deque(), None, None

    def paso(self, t, tctl):
        if self.v and t - self.v[-1][0] > MEDIA_S: self.v.clear()
        self.v.append((t, tctl))
        while self.v[0][0] < t - MEDIA_S: self.v.popleft()
        self.media = sum(x for _, x in self.v) / len(self.v)
        if self.desde is None:
            if t - self.v[0][0] >= MEDIA_S - 2 and self.media >= self.inicio: self.desde = t
        elif self.media <= self.fin and t - self.desde >= self.minimo: self.desde = None
        return self.desde is not None

    def rearma(self): self.desde = None; self.v.clear()       # hace falta una media nueva completa para volver a pedir
    def olvida(self): self.desde, self.media = None, None; self.v.clear()


class Retencion:
    p = None
    def pide(self, perfil='performance'):
        # «tail --pid» termina cuando muere este programa, y con él la retención
        self.p = subprocess.Popen(['powerprofilesctl', 'launch', '--profile', perfil, '--reason', 'Ventilación anticipada', '--appid', 'rory-thermal',
                                   'tail', f'--pid={os.getpid()}', '-f', '/dev/null'], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        self.t = time.monotonic()
    def suelta(self):
        if self.p:
            try: os.killpg(self.p.pid, signal.SIGTERM)
            except ProcessLookupError: pass
            try: self.p.wait(5)
            except subprocess.TimeoutExpired: os.killpg(self.p.pid, signal.SIGKILL); self.p.wait()
            self.p = None


class Sensores:
    def __init__(self):
        h = {lee(p + '/name'): p for p in glob.glob('/sys/class/hwmon/hwmon*')}
        self.f = h['k10temp'] + '/temp1_input', h['alienware_wmi'] + '/fan1_input', h['alienware_wmi'] + '/fan2_input'
    def lee(self):
        c, a, b = (int(lee(x)) for x in self.f)
        if not 0 < c < 125000: raise ValueError('temperatura fuera de rango')
        return dict(tctl=c / 1000, rpm=[a, b], perfil=lee(PERFIL), ac=lee(AC) == '1')


def servicio(*a):
    """power-profiles-daemon. None si no contesta."""
    try: r = subprocess.run(['powerprofilesctl', *a], capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError): return None
    return r.stdout.strip() if r.returncode == 0 else None


class Control:
    """Única lógica de actuación. `activo` es None, 'auto' o 'manual'; `evento(tipo, texto, **datos)` recibe el registro."""
    def __init__(self, sensores, evento, umbrales=UMBRALES):
        self.s, self.evento, self.D, self.R = sensores, evento, Decision(**umbrales), Retencion()
        self.auto, self.activo, self.pedido, self.motivo, self.espera = False, None, None, '', ''
        self.pausa, self.fallos, self.m, self.perf, self.verifica, self.t_serv = 0, 0, None, None, None, -1e9
        self.serv, self.maximo, self.t_act, self.ac = None, 0, 0, None
        self.disponibles = re.findall(r'^[* ]*([a-z-]+):$', servicio('list') or '', re.M)

    def umbrales(self, **u):
        u = validar_umbrales(**u); self.D.inicio, self.D.fin, self.D.minimo = u['inicio'], u['fin'], u['minimo']

    def automatico(self, v):
        if v is self.auto: return
        self.auto, self.pausa, self.espera = v, 0, ''; self.D.desde = None
        self.evento('ajuste', 'Ventilación automática ' + ('encendida' if v else 'apagada'))
        if self.activo and (v or self.activo == 'auto'): self.suelta('Encendiste la ventilación automática' if v else 'Apagaste la ventilación automática')

    def manual(self, perfil):
        if perfil not in self.disponibles: raise ValueError('el servicio de energía no ofrece ese perfil')
        self.automatico(False)
        if self.activo: self.suelta(f'Elegiste {NOMBRES.get(perfil, perfil)}')
        if perfil == 'balanced':
            if servicio('get') != 'balanced' and servicio('set', 'balanced') is None: raise ValueError('el servicio de energía no aceptó el cambio')
        else: self.toma('manual', perfil, 'Lo elegiste a mano')
        self.t_serv = -1e9

    def toma(self, quien, perfil, motivo):
        self.R.pide(perfil); self.activo, self.pedido, self.motivo, self.t_act, self.maximo, self.verifica = quien, perfil, motivo, time.monotonic(), self.m['tctl'] if self.m else 0, None
        self.evento('activacion', f'{NOMBRES.get(perfil, perfil)}: {motivo}', quien=quien, perfil=perfil)

    def suelta(self, motivo, tipo='recuperacion'):
        self.R.suelta(); dura = round(time.monotonic() - self.t_act)
        self.evento(tipo, motivo, quien=self.activo, perfil=self.pedido, duracion=dura, maximo=round(self.maximo, 1))
        if self.pedido == 'performance': self.verifica = time.monotonic() + 6
        self.activo = self.pedido = None; self.motivo = ''; self.D.desde = None; self.t_serv = -1e9

    def paso(self):
        t = time.monotonic()
        try: self.m = m = self.s.lee()
        except (OSError, ValueError) as e:
            self.fallos += 1; self.m = None
            if self.fallos == 3:
                self.D.olvida()
                if self.activo == 'auto': self.suelta('Sin lecturas fiables: la Dell queda al mando', 'aviso')
                else: self.evento('aviso', f'Sin lecturas fiables: {e}')
            self.espera = 'Sin lecturas fiables: la Dell está al mando'
            return
        if self.fallos >= 3: self.evento('ajuste', 'Las lecturas han vuelto')
        self.fallos = 0
        if t - self.t_serv > 60: self.serv, self.t_serv = servicio('get'), t
        self.perf = (self.perf or t) if m['perfil'] == 'performance' else None
        if self.verifica:
            if m['perfil'] != 'performance': self.verifica = None; self.evento('comprobacion', f"Perfil de Dell comprobado: {NOMBRES.get(m['perfil'], m['perfil'])}")
            elif t > self.verifica: self.verifica = None; self.evento('aviso', 'El perfil sigue en rendimiento: puede que otro programa lo mantenga')
        if m['ac'] and self.ac is False: self.D.rearma()                            # el calor medido con batería no cuenta al conectar el cargador
        self.ac = m['ac']
        if self.activo == 'auto' and self.perf == t: self.D.desde = t                # el mínimo cuenta desde que Dell confirma el rendimiento
        caliente = self.D.paso(t, m['tctl']); self.espera = ''
        if self.activo:
            self.maximo = max(self.maximo, m['tctl'])
            if self.R.p.poll() is not None or self.pedido == 'performance' and m['perfil'] != 'performance' and t - self.R.t > 5:
                if self.activo == 'auto': self.pausa = t + PAUSA_S
                self.suelta('El perfil cambió fuera de la aplicación o no se concedió', 'aviso')
            elif self.activo == 'auto' and not m['ac']: self.suelta('Se desconectó el cargador')
            elif self.activo == 'auto' and not caliente: self.suelta(f'El procesador bajó a {self.D.media:.0f} °C de media')
        elif self.auto:
            if not m['ac'] or t < self.pausa or m['perfil'] != 'balanced': self.D.desde = caliente = None        # lo que no se puede atender no queda pendiente
            if not m['ac']: self.espera = 'Sin cargador no actúa'
            elif t < self.pausa: self.espera = f'En pausa {(self.pausa - t) / 60:.0f} min: el perfil se cambió fuera de la aplicación'
            elif m['perfil'] != 'balanced': self.espera = f"El perfil ya es {NOMBRES.get(m['perfil'], m['perfil'])}, elegido fuera de aquí"
            elif caliente:
                self.serv, self.t_serv = servicio('get'), t
                if self.serv == 'balanced': self.D.desde = t; self.toma('auto', 'performance', f'el procesador promedió {self.D.media:.0f} °C durante {MEDIA_S} s (umbral {self.D.inicio:g} °C)')
                else: self.D.desde = None; self.espera = 'El servicio de energía no está en Equilibrado'; self.pausa = 0

    def estado(self):
        t, m = time.monotonic(), self.m or {}
        return dict(auto=self.auto, activo=self.activo, pedido=self.pedido, motivo=self.motivo, espera=self.espera, disponibles=self.disponibles, servicio=self.serv, media=self.D.media and round(self.D.media, 1),
                    tctl=m.get('tctl'), rpm=m.get('rpm'), perfil=m.get('perfil'), ac=m.get('ac'), rendimiento_s=round(t - self.perf) if self.perf else None,
                    umbrales=dict(inicio=self.D.inicio, fin=self.D.fin, minimo=self.D.minimo))

    def cerrar(self, motivo):
        """Suelta y comprueba, con el tiempo contado."""
        if self.activo: self.suelta(motivo)
        fin = time.monotonic() + 3
        while self.verifica and time.monotonic() < fin:
            try:
                if (p := lee(PERFIL)) != 'performance': self.verifica = None; self.evento('comprobacion', f'Perfil de Dell comprobado: {NOMBRES.get(p, p)}')
            except OSError: break
            time.sleep(.1)
        if self.verifica: self.evento('aviso', 'Al cerrar, el perfil seguía en rendimiento')


def exclusivo():
    c = open(Path(os.environ.get('XDG_RUNTIME_DIR') or '/tmp')/'rory-ventilacion.candado', 'a')
    try: fcntl.flock(c, fcntl.LOCK_EX | fcntl.LOCK_NB); return c
    except BlockingIOError: c.close()


class Registro:
    """~/.local/state/rory-thermal-control/: eventos.jsonl y muestras-AAAAMMDD.csv (30 días). Un fallo de disco nunca detiene el control."""
    CAMPOS = ('hora', 'tctl', 'media', 'perfil', 'rpm1', 'rpm2', 'cargador', 'auto', 'activo')
    def __init__(self, d):
        self.d, self.ultimos, self.n, self.fallo = d, [], 0, ''
        try:
            d.mkdir(parents=True, exist_ok=True)
            for p in sorted(d.glob('muestras-????????.csv'))[:-30]: p.unlink()
            for l in (d/'eventos.jsonl').read_text().splitlines()[-60:] if (d/'eventos.jsonl').exists() else []:
                try:
                    if isinstance(x := json.loads(l), dict): self.ultimos.append(x)
                except ValueError: pass
        except OSError as e: self.fallo = str(e)
    def _pon(self, nombre, texto, cabecera=''):
        try:
            p = self.d/nombre; texto = texto if p.exists() else cabecera + texto
            with open(p, 'a') as fh: fh.write(texto)
            self.fallo = ''
        except OSError as e: self.fallo = f'No se puede guardar el registro: {e.strerror}'
    def evento(self, x):
        self.ultimos = [*self.ultimos, x][-60:]; self._pon('eventos.jsonl', json.dumps(x, ensure_ascii=False) + '\n')
    def muestra(self, e):
        self.n += 1
        if e['tctl'] is None or not (e['activo'] or e['media'] >= 60 or self.n % 5 == 1): return            # cada 10 s en frío, cada 2 s en caliente
        self._pon(time.strftime('muestras-%Y%m%d.csv'), ','.join(map(str, (time.strftime('%F %T'), e['tctl'], e['media'], e['perfil'], *e['rpm'], int(e['ac']), int(e['auto']), e['activo'] or ''))) + '\n', ','.join(self.CAMPOS) + '\n')


def servir(carpeta):
    """Una orden JSON por línea de entrada; un estado JSON por línea de salida cada 2 s y tras cada orden. Fin de la entrada: suelta y termina.
    {"op":"auto","v":true}  {"op":"perfil","v":"performance"}  {"op":"umbrales","inicio":72,"fin":58,"minimo":90}"""
    candado = exclusivo()
    if not candado: print(json.dumps(dict(error='ya hay otra ventilación automática en marcha')), flush=True); return 2
    reg, C, fin = Registro(carpeta), None, []
    for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP): signal.signal(s, lambda *_: fin.append(1))
    def evento(tipo, texto, **k):
        m = (C.m if C else None) or {}
        reg.evento(dict(hora=time.strftime('%F %T'), tipo=tipo, texto=texto, tctl=m.get('tctl'), rpm=m.get('rpm'), **k))
    if reg.ultimos and next((x.get('tipo') for x in reversed(reg.ultimos) if x.get('tipo') in ('activacion', 'recuperacion', 'aviso')), '') == 'activacion':
        evento('aviso', 'La vez anterior se cerró de golpe con el perfil activado; el servicio de energía lo soltó')
    try: sensores = Sensores()
    except (KeyError, OSError):
        print(json.dumps(dict(error='este equipo no tiene los sensores que necesita (k10temp y alienware_wmi)')), flush=True); return 2
    C = Control(sensores, evento); buf, sig, motivo = b'', 0, 'Se cerró la aplicación'
    try:
        while not fin:
            error = ''
            if select.select([0], [], [], max(0, sig - time.monotonic()))[0]:
                x = os.read(0, 4096)
                if not x: break
                buf += x
                if len(buf) > 8192: break
                *L, buf = buf.split(b'\n')
                for l in L:
                    try:
                        o = json.loads(l); op = o.pop('op')
                        if op == 'auto' and type(o['v']) is bool: C.automatico(o['v'])
                        elif op == 'perfil': C.manual(o['v'])
                        elif op == 'umbrales': C.umbrales(**o)
                        else: raise ValueError('orden desconocida')
                    except (ValueError, KeyError, TypeError, AttributeError) as e: error = str(e)
                if not L: continue
            if time.monotonic() >= sig: sig = time.monotonic() + PASO_S; C.paso(); reg.muestra(C.estado())
            print(json.dumps(dict(C.estado(), aviso=error, registro=str(carpeta), fallo_registro=reg.fallo, eventos=reg.ultimos[::-1]), ensure_ascii=False), flush=True)
    except BrokenPipeError: pass
    except BaseException: motivo = 'El controlador falló'; raise
    finally: C.cerrar(motivo)
    os._exit(0)            # sin vaciar una salida que quizá ya no exista


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--actuar', action='store_true'); a.add_argument('--servir', action='store_true'); a.add_argument('--inicio', type=float, default=72); a.add_argument('--fin', type=float, default=58)
    a.add_argument('--minimo', type=float, default=90); a.add_argument('--registro', help='archivo CSV con una fila cada 2 s'); a = a.parse_args()
    if not os.geteuid(): sys.exit('No lo ejecutes con sudo: no hace falta')
    if a.servir: return servir(Path(os.environ.get('XDG_STATE_HOME') or Path.home()/'.local/state')/'rory-thermal-control')
    try: u = validar_umbrales(a.inicio, a.fin, a.minimo)
    except ValueError as e: sys.exit(str(e))
    candado = exclusivo() if a.actuar else True
    if not candado: sys.exit('Ya hay otra ventilación automática en marcha (¿la aplicación?)')
    def dice(x): print(time.strftime('%H:%M:%S'), x, flush=True)
    def salir(*_): raise SystemExit(0)
    signal.signal(signal.SIGTERM, salir); signal.signal(signal.SIGHUP, salir)
    C = Control(Sensores(), lambda tipo, texto, **k: dice(texto + (f" ({k['duracion']} s, máximo {k['maximo']} °C)" if 'duracion' in k else '')), u)
    dice(('Actuando' if a.actuar else 'Solo observando') + f': empieza a {a.inicio:g} °C de media, suelta a {a.fin:g} °C'); C.auto = a.actuar
    reg, antes = open(a.registro, 'a', newline='', buffering=1) if a.registro else None, False
    try:
        while True:
            t = time.monotonic(); C.paso(); e = C.estado(); caliente = C.D.desde is not None
            if not a.actuar and caliente != antes: dice(f"{'CALIENTE' if caliente else 'FRÍO'}: media {C.D.media or 0:.0f} °C (solo observo)")
            antes = caliente
            if reg and C.m: csv.writer(reg).writerow([time.strftime('%F %T'), e['tctl'], e['media'], e['perfil'], *e['rpm'], int(e['ac']), int(caliente), int(bool(e['activo']))])
            time.sleep(max(0, PASO_S - (time.monotonic() - t)))
    except KeyboardInterrupt: return 0
    finally: C.cerrar('Terminaste el programa')


if __name__ == '__main__':
    sys.exit(main())
