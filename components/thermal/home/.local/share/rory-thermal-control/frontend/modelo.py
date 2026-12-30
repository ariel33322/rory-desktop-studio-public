"""Datos de la interfaz: borradores de perfiles, curvas y reglas. Sin Qt y sin acceso al equipo."""
import copy, json, os, time, uuid
from pathlib import Path

T_MIN, T_MAX, MAX_PUNTOS = 30, 100, 12
VENTILADORES = ('cpu', 'gpu')
SENSORES = {'tctl': 'Procesador (Tctl)', 'igpu_edge': 'Gráfica integrada', 'dgpu_edge': 'Gráfica dedicada',
            'dgpu_junction': 'Gráfica, punto más caliente', 'dgpu_mem': 'Memoria de la gráfica'}
TIPOS_REGLA = ('aplicacion', 'cargador', 'bateria', 'temperatura')
AJUSTES = dict(unidad='C', acento='carmesi', tema=2, animaciones=True, intervalo=1000, compacto=False, segundo_plano=False,
               auto=False, auto_inicio=72, auto_fin=58, auto_minimo=90,
               alertas=True, alerta_tctl=90, alerta_dgpu_edge=85, alerta_dgpu_junction=90, alerta_dgpu_mem=95)
ALERTA = dict(tctl=(50, 104), dgpu_edge=(50, 99), dgpu_junction=(50, 99), dgpu_mem=(50, 104))      # siempre por debajo del límite del fabricante
AUTO = dict(inicio=(65, 85), fin=(50, 75), minimo=(30, 600), separacion=8)      # los mismos límites que comprueba el controlador


def _curva(sensor, *puntos):
    return dict(sensor=sensor, puntos=[list(p) for p in puntos])


def iniciales():
    def p(i, nombre, desc, cpu, gpu):
        return dict(id=i, nombre=nombre, descripcion=desc, apps=[],
                    curvas=dict(cpu=_curva('tctl', *cpu), gpu=_curva('dgpu_junction', *gpu)))
    return dict(version=1, activo='equilibrado', reglas=[], ajustes=dict(AJUSTES), perfiles=[
        p('silencio', 'Silencio', 'Ventilación tardía para trabajo ligero.',
          [(30, 0), (60, 0), (72, 25), (82, 55), (90, 100)], [(30, 0), (62, 0), (74, 25), (84, 55), (92, 100)]),
        p('equilibrado', 'Equilibrado', 'Empieza suave desde 55 °C y sube antes de que se acumule el calor.',
          [(30, 0), (55, 0), (65, 25), (75, 50), (85, 85), (90, 100)], [(30, 0), (55, 0), (68, 30), (78, 55), (88, 100)]),
        p('render', 'Render y juegos', 'Ventilación temprana para cargas largas.',
          [(30, 15), (50, 30), (65, 60), (75, 85), (82, 100)], [(30, 15), (50, 30), (65, 60), (75, 85), (85, 100)])])


def _entero(v, a, b, que):
    if isinstance(v, bool) or not isinstance(v, (int, float)) or v != v or not a <= v <= b:
        raise ValueError(f'{que} debe estar entre {a} y {b}')
    return round(v)


def _texto(v, n, que, vacio=True):
    if not isinstance(v, str) or len(v.strip()) > n or not (vacio or v.strip()):
        raise ValueError(f'{que} no válido')
    return v.strip()


def validar_curva(c):
    if not isinstance(c, dict) or c.get('sensor') not in SENSORES or not isinstance(c.get('puntos'), list):
        raise ValueError('curva no válida')
    if not 2 <= len(c['puntos']) <= MAX_PUNTOS:
        raise ValueError(f'una curva necesita de 2 a {MAX_PUNTOS} puntos')
    P = []
    for q in c['puntos']:
        if not isinstance(q, (list, tuple)) or len(q) != 2:
            raise ValueError('punto no válido')
        P.append([_entero(q[0], T_MIN, T_MAX, 'La temperatura'), _entero(q[1], 0, 100, 'El refuerzo')])
    if any(a[0] >= b[0] for a, b in zip(P, P[1:])):
        raise ValueError('las temperaturas deben ir en aumento')
    return dict(sensor=c['sensor'], puntos=P)


def validar_perfil(p):
    """Devuelve solo los campos conocidos; todo lo demás de un archivo importado se descarta."""
    if not isinstance(p, dict) or not isinstance(p.get('curvas'), dict):
        raise ValueError('perfil no válido')
    apps = p.get('apps', [])
    if not isinstance(apps, list) or len(apps) > 30:
        raise ValueError('lista de aplicaciones no válida')
    return dict(id=_texto(p.get('id', ''), 64, 'Identificador') or uuid.uuid4().hex,
                nombre=_texto(p.get('nombre'), 40, 'Nombre', False), descripcion=_texto(p.get('descripcion', ''), 160, 'Descripción'),
                apps=[_texto(a, 80, 'Aplicación', False) for a in apps],
                curvas={v: validar_curva(p['curvas'].get(v)) for v in VENTILADORES})


def validar_regla(r, ids):
    if not isinstance(r, dict) or r.get('tipo') not in TIPOS_REGLA or r.get('perfil') not in ids:
        raise ValueError('regla no válida')
    v = r.get('valor', '')
    if r['tipo'] == 'temperatura':
        v = _entero(v, T_MIN, T_MAX, 'La temperatura')
    elif r['tipo'] == 'aplicacion':
        v = _texto(v, 80, 'Aplicación', False)
    else:
        v = ''
    return dict(tipo=r['tipo'], valor=v, perfil=r['perfil'], activa=r.get('activa') is True)


def validar_ajustes(a):
    a = a if isinstance(a, dict) else {}
    if 'tema' not in a and a.get('acento') == 'rosa':      # guardado cuando el rosa era el predeterminado: pasa una sola vez al carmesí
        a = {**a, 'acento': 'carmesi'}
    a = {**AJUSTES, **a}
    u = {k: a['auto_' + k] for k in ('inicio', 'fin', 'minimo')}
    if any(type(x) is not int or not AUTO[k][0] <= x <= AUTO[k][1] for k, x in u.items()) or u['inicio'] - u['fin'] < AUTO['separacion']:
        u = {k: AJUSTES['auto_' + k] for k in u}
    al = {'alerta_' + k: a['alerta_' + k] if type(a['alerta_' + k]) is int and x <= a['alerta_' + k] <= y else AJUSTES['alerta_' + k] for k, (x, y) in ALERTA.items()}
    return dict(unidad=a['unidad'] if a['unidad'] in ('C', 'F') else 'C',
                acento=a['acento'] if a['acento'] in ('rosa', 'carmesi', 'sakura') else 'carmesi', tema=2,
                animaciones=a['animaciones'] is not False, segundo_plano=a['segundo_plano'] is True, compacto=a['compacto'] is True,
                alertas=a['alertas'] is not False, **al, auto=a['auto'] is True, **{'auto_' + k: x for k, x in u.items()},
                intervalo=a['intervalo'] if a['intervalo'] in (1000, 2000, 5000) else 1000)


def validar_todo(d):
    if not isinstance(d, dict) or d.get('version') != 1 or not isinstance(d.get('perfiles'), list) or not d['perfiles']:
        raise ValueError('archivo de configuración no válido')
    P = [validar_perfil(p) for p in d['perfiles'][:100]]
    ids = [p['id'] for p in P]
    if len(set(ids)) != len(ids):
        raise ValueError('perfiles repetidos')
    return dict(version=1, perfiles=P, activo=d.get('activo') if d.get('activo') in ids else ids[0],
                reglas=[validar_regla(r, ids) for r in d.get('reglas', [])[:100]], ajustes=validar_ajustes(d.get('ajustes')))


def evaluar(puntos, t):
    """Refuerzo en % para una temperatura, interpolando en línea recta."""
    if t <= puntos[0][0]:
        return float(puntos[0][1])
    for (a, x), (b, y) in zip(puntos, puntos[1:]):
        if t <= b:
            return x + (y-x)*(t-a)/(b-a)
    return float(puntos[-1][1])


def avisos(c):
    """Consejos sobre un borrador. No son límites del equipo: esos los fijará el backend."""
    P, L = c['puntos'], []
    if any(a[1] > b[1] for a, b in zip(P, P[1:])):
        L.append('La ventilación baja al subir la temperatura en algún tramo.')
    if evaluar(P, 90) < 80:
        L.append(f'A 90 °C solo pide un {evaluar(P, 90):.0f} % de refuerzo.')
    if any(b[0]-a[0] <= 3 and abs(b[1]-a[1]) >= 40 for a, b in zip(P, P[1:])):
        L.append('Hay un salto brusco: el ventilador podría acelerar y frenar sin parar.')
    return L


class Almacen:
    def __init__(self, ruta=None):
        base = os.environ.get('XDG_CONFIG_HOME') or Path.home()/'.config'
        self.ruta = Path(ruta or Path(base)/'rory-thermal-control'/'borradores.json')
        self.pasado, self.aviso = [], ''
        try:
            self.d = validar_todo(json.loads(self.ruta.read_text()))
        except FileNotFoundError:
            self.d = iniciales()
        except (OSError, ValueError, TypeError, AttributeError, KeyError) as e:
            self.d = iniciales()
            try:
                copia = self.ruta.with_suffix(f'.dañado-{time.time_ns()}.json')
                os.replace(self.ruta, copia)
                self.aviso = f'La configuración no se pudo leer ({e}). Se guardó aparte en {copia.name}.'
            except OSError:
                self.aviso = f'La configuración no se pudo leer: {e}'

    def guardar(self):
        self.ruta.parent.mkdir(parents=True, exist_ok=True)
        t = self.ruta.with_suffix('.tmp')
        t.write_text(json.dumps(self.d, ensure_ascii=False, indent=1))
        os.replace(t, self.ruta)

    def cambiar(self, f, marcar=True, guardar=True):
        """Aplica f sobre una copia, la valida entera y solo entonces la adopta y guarda."""
        n = copy.deepcopy(self.d)
        r = f(n)
        n = validar_todo(n)
        if n != self.d:
            if marcar:
                self.pasado = (self.pasado + [self.d])[-60:]
            self.d = n
            if guardar:
                self.guardar()
        return r

    def deshacer(self):
        if self.pasado:
            self.d = {**self.pasado.pop(), 'ajustes': self.d['ajustes']}
            self.guardar()

    def perfil(self, d, i):
        return next(p for p in d['perfiles'] if p['id'] == i)

    def nombre_libre(self, d, n):
        usados, base, k = {p['nombre'] for p in d['perfiles']}, n[:34], 2
        while n in usados:
            n, k = f'{base} {k}', k+1
        return n

    def crear(self, origen=None):
        def f(d):
            p = copy.deepcopy(self.perfil(d, origen or d['activo']) if origen else iniciales()['perfiles'][1])
            p.update(id=uuid.uuid4().hex, nombre=self.nombre_libre(d, f"{p['nombre'][:30]} copia" if origen else 'Perfil nuevo'))
            if not origen:
                p.update(descripcion='', apps=[])
            d['perfiles'].append(p)
            d['activo'] = p['id']
            return p['id']
        return self.cambiar(f)

    def borrar(self, i):
        def f(d):
            if len(d['perfiles']) == 1:
                raise ValueError('tiene que quedar al menos un perfil')
            d['perfiles'].remove(self.perfil(d, i))
            d['reglas'] = [r for r in d['reglas'] if r['perfil'] != i]
        self.cambiar(f)

    def mover(self, i, v, k, t, y, marcar=True):
        """Mueve un punto sin dejar que cruce a sus vecinos."""
        def f(d):
            P = self.perfil(d, i)['curvas'][v]['puntos']
            a = P[k-1][0]+1 if k else T_MIN
            b = P[k+1][0]-1 if k+1 < len(P) else T_MAX
            P[k] = [max(a, min(b, round(t))), max(0, min(100, round(y)))]
        self.cambiar(f, marcar, marcar)      # durante el arrastre no se escribe en disco; se guarda al soltar

    def agregar(self, i, v, t, y):
        def f(d):
            P = self.perfil(d, i)['curvas'][v]['puntos']
            t2 = max(T_MIN, min(T_MAX, round(t)))
            if len(P) >= MAX_PUNTOS:
                raise ValueError(f'máximo {MAX_PUNTOS} puntos')
            if any(p[0] == t2 for p in P):
                raise ValueError(f'ya hay un punto en {t2} °C')
            P.append([t2, max(0, min(100, round(y)))])
            P.sort()
            return [p[0] for p in P].index(t2)
        return self.cambiar(f)

    def quitar(self, i, v, k):
        self.cambiar(lambda d: self.perfil(d, i)['curvas'][v]['puntos'].pop(k))

    def exportar(self, ruta, i=None):
        P = [self.perfil(self.d, i)] if i else self.d['perfiles']
        Path(ruta).write_text(json.dumps(dict(formato='rory-thermal-perfiles', version=1, perfiles=P), ensure_ascii=False, indent=1))

    def importar(self, ruta):
        if Path(ruta).stat().st_size > 512*1024:
            raise ValueError('el archivo es demasiado grande')
        n = json.loads(Path(ruta).read_text())
        if not isinstance(n, dict) or n.get('formato') != 'rory-thermal-perfiles' or n.get('version') != 1 or not isinstance(n.get('perfiles'), list):
            raise ValueError('no es un archivo de perfiles de Rory Thermal Control')
        P = [validar_perfil(p) for p in n['perfiles'][:50]]
        if not P:
            raise ValueError('el archivo no contiene perfiles')

        def f(d):
            for p in P:
                p.update(id=uuid.uuid4().hex, nombre=self.nombre_libre(d, p['nombre']))
                d['perfiles'].append(p)
        self.cambiar(f)
        return len(P)
