#!/usr/bin/env python3
"""Motor de travesuras (6.3-A), lógica pura: catálogo, nueve estados emocionales, probabilidades, límites, prioridades,
habituación, variedad, protecciones, cancelación, caducidad, persistencia y recuperación tras reinicio, rendimiento.
Sin núcleo, sin avatar, sin red y sin IA. Uso: python3 tests/test_mischief.py"""
import json, os, random, sys, tempfile, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
os.environ['RORY_HOME'] = tempfile.mkdtemp(prefix='rory-mis-', dir=os.environ.get('RORY_TEST_TMP'))
sys.path.insert(0, str(ROOT))
from core import mischief as M, temperament  # noqa: E402
from core.emotion import SimClock  # noqa: E402
M.paths.ensure()

fails, n = [], 0
TRAITS = dict(temperament.DEFAULT)


def check(c, msg, **d):
    global n
    n += 1
    print(('ok   ' if c else 'FAIL ') + msg + (f'  {d}' if d else ''), flush=True)
    if not c:
        fails.append(msg)


def eng(cfg=None, seed=1, clk=None):
    clk = clk or SimClock()
    return M.Engine(cfg, clock=clk, rng=random.Random(seed), simulated=True), clk


def ctx(state='juguetona', **kw):
    return M.sim_context(state, kw.pop('intensity', 70), TRAITS, **kw)


ALL_ON = {'behaviors': {p.name: True for p in M.CATALOG}, 'intensity': 100}

# ── catálogo ─────────────────────────────────────────────────────────────
check(len(M.CATALOG) == 11, 'catálogo con los 11 comportamientos pedidos', n=len(M.CATALOG))
fields = ('requires', 'emotions', 'duration', 'intensity', 'animations', 'priority', 'permissions', 'cancel', 'recovery')
check(all(all(getattr(p, f) is not None for f in fields) and p.cancel and p.recovery and p.emotions and p.animations
          for p in M.CATALOG), 'cada comportamiento declara requisitos, emociones, duración, intensidad, animaciones, '
      'prioridad, permisos, cancelación y recuperación')
impl = [p.name for p in M.CATALOG if p.implemented]
check(impl == ['perseguir_puntero', 'atrapar_puntero', 'golpear_puntero', 'asomarse_ventana', 'sentarse_ventana', 'empujar_ventana', 'celebrar'],
      'implementadas: celebrar (6.3-A), puntero (6.3-B) y ventanas (6.3-C)', impl=impl)
check(all(p.phase in ('6.3-D',) and p.status == 'no_implementado' for p in M.CATALOG if not p.implemented),
      'los no implementados están marcados con su fase (D)')
check(all(set(p.emotions) <= set(M.STATES) for p in M.CATALOG), 'las emociones compatibles son estados reales del sistema emocional')
check(not M.DEFAULTS['behaviors']['empujar_ventana'], 'empujar ventanas: apagado de fábrica')
check(M.BY_NAME['empujar_ventana'].reversible and M.DEFAULTS['push_allow'] == [],
      'empujar ventanas: reversible y sin ninguna aplicación autorizada de fábrica')
src = (ROOT / 'core/mischief.py').read_text()
check(not any(f'import {m}' in src or f'from . import {m}' in src for m in ('providers', 'net', 'router', 'subprocess', 'socket')),
      'el motor no importa proveedores de IA, red ni procesos')

# ── nueve estados emocionales: lo no implementado nunca se elige ─────────
bad, per_state = [], {}
for st in M.STATES:
    e, clk = eng(seed=3)
    chosen = {}
    for i in range(400):
        clk.advance(60)
        e.log.clear(); e.last_done.clear(); e.current = None
        e.last_ok = (clk() - 10, 'x')                    # hay una travesura reciente que celebrar
        d = e.evaluate(ctx(st))
        chosen[d['chosen']] = chosen.get(d['chosen'], 0) + 1
        if d['chosen'] and d['chosen'] != 'celebrar':
            bad.append((st, d['chosen']))
    per_state[st] = chosen
check(not bad, 'nueve estados × 400 evaluaciones: nunca elige una travesura no implementada', bad=bad[:3])
check(all(per_state[s].get('celebrar', 0) == 0 for s in ('irritada', 'enfadada', 'cansada')),
      'irritada, enfadada o cansada: no celebra', **{s: per_state[s] for s in ('irritada', 'enfadada', 'cansada')})
check(all(per_state[s].get('celebrar', 0) > 0 and per_state[s].get(None, 0) > 0 for s in ('alegre', 'juguetona')),
      'alegre y juguetona: celebra a veces y a veces no hace nada', alegre=per_state['alegre'], juguetona=per_state['juguetona'])
check(per_state['juguetona'].get('celebrar', 0) > per_state['tranquila'].get('celebrar', 0),
      'juguetona celebra más que tranquila', juguetona=per_state['juguetona'], tranquila=per_state['tranquila'])
e, clk = eng()
d = e.evaluate(ctx('alegre'))
check(d['chosen'] is None and 'celebrar' in [x['name'] for x in d['considered'] if 'no hay ninguna travesura reciente que celebrar' in x['blocked']],
      'sin travesura previa no hay nada que celebrar')

# ── simulador «como si todo estuviera implementado»: probabilidades, prioridades, límites ───────────
res = {r['state']: r for r in M.simulate('todos', TRAITS, ALL_ON, hours=6, assume_all=True)['results']}
check(len(res) == 9, 'simulador: los nueve estados')
check(res['enfadada']['pranks'] <= res['juguetona']['pranks'] and res['juguetona']['pranks'] > 0,
      'juguetona hace más travesuras que enfadada', juguetona=res['juguetona']['pranks'], enfadada=res['enfadada']['pranks'])
main = {k: sum(c for x, c in v['counts'].items() if not M.BY_NAME[x].follow_up) for k, v in res.items()}
check(all(x <= 7 * M.DEFAULTS['max_per_hour'] for x in main.values()), 'límite por hora respetado en 6 h (ventana deslizante, extremos incluidos; sin celebraciones)', **main)
check(all(v['counts'].get('celebrar', 0) <= main[k] for k, v in res.items()), 'nunca más celebraciones que travesuras')
check(all(r['pranks'] < r['evaluations'] for r in res.values()), 'siempre hay evaluaciones sin travesura (no actuar es posible)')
cj = res['juguetona']['counts']
check(len(cj) >= 3, 'variedad: varias travesuras distintas en 6 h (juguetona)', counts=cj)
check(max(cj.values()) <= sum(cj.values()) * 0.6, 'ninguna travesura acapara más del 60 %', counts=cj)
# separación mínima entre travesuras
e, clk = eng(ALL_ON, seed=5)
for i in range(600):
    clk.advance(30)
    d = e.evaluate(ctx('juguetona'), assume_all=True)
    if d['chosen']:
        e.started(d['chosen']); clk.advance(3); e.finished('hecha')
ts = [t for t, _ in e.log]
gaps = [b - a for a, b in zip(ts, ts[1:])]
check(ts and min(gaps or [1e9]) >= M.DEFAULTS['min_interval_min'] * 60, 'tiempo mínimo entre travesuras respetado',
      n=len(ts), min_gap_min=round(min(gaps or [0]) / 60, 1))
# prioridad: en igualdad de afinidad gana la de más prioridad
e, _ = eng(ALL_ON)
c = ctx('juguetona')
sc = {x['name']: x for x in e.evaluate(c, record=False, assume_all=True)['considered']}
check(sc['perseguir_puntero']['priority'] > sc['jugar_alabarda']['priority'] and sc['perseguir_puntero']['score'] == sc['jugar_alabarda']['score'],
      'prioridad: misma ganas, más prioridad → más peso', p1=sc['perseguir_puntero']['priority'], p2=sc['jugar_alabarda']['priority'])
# frecuencia
lo = M.simulate('juguetona', TRAITS, {**ALL_ON, 'frequency': 0}, hours=6, assume_all=True)['results'][0]['pranks']
hi = M.simulate('juguetona', TRAITS, {**ALL_ON, 'frequency': 100}, hours=6, assume_all=True)['results'][0]['pranks']
check(lo < hi, 'frecuencia baja → menos travesuras que frecuencia alta', baja=lo, alta=hi)
# intensidad
r0 = M.simulate('todos', TRAITS, {**ALL_ON, 'intensity': 0}, hours=4, assume_all=True)['results']
lv = {M.BY_NAME[k].intensity for r in r0 for k in r['counts']}
check(lv <= {1}, 'intensidad mínima → solo travesuras suaves', niveles=sorted(lv))
# interruptores individuales
off = {**ALL_ON, 'behaviors': {p.name: p.name != 'perseguir_puntero' for p in M.CATALOG}}
r1 = M.simulate('juguetona', TRAITS, off, hours=6, assume_all=True)['results'][0]['counts']
check('perseguir_puntero' not in r1, 'desactivada individualmente → nunca se elige', counts=r1)

# ── habituación y variedad ───────────────────────────────────────────────
e, clk = eng(ALL_ON)
s0 = e.score(M.BY_NAME['jugar_alabarda'], ctx())[0]
for _ in range(3):
    e.log.append((clk(), 'jugar_alabarda')); clk.advance(60)
s3 = e.score(M.BY_NAME['jugar_alabarda'], ctx())[0]
check(s3 < s0 * 0.45, 'habituación: tras 3 repeticiones pesa mucho menos', antes=s0, despues=s3)
clk.advance(M.HAB_WINDOW_S + 10)
e.log.append((clk(), 'perseguir_puntero'))
sv = e.score(M.BY_NAME['golpear_puntero'], ctx())[0]
so = e.score(M.BY_NAME['jugar_alabarda'], ctx())[0]
check(sv < e.score(M.BY_NAME['golpear_puntero'], ctx())[0] / 0.6 + 1e-9 and 'variedad' in e.score(M.BY_NAME['golpear_puntero'], ctx())[1],
      'variedad: la misma categoría que la anterior se penaliza', misma=sv, otra=so)

# ── protecciones ─────────────────────────────────────────────────────────
cases = {'modo no molestar': dict(dnd=True), 'pantalla completa': dict(busy=True),
         'conversación activa': dict(phase='conversando'), 'conversación activa (generando)': dict(generating=True),
         'conversación activa (voz)': dict(voice_active=True), 'sistema emocional en pausa': dict(paused=True),
         'autonomía en pausa': dict(autonomy_on=False), 'avatar no conectado': dict(connected=False)}
for label, over in cases.items():
    e, clk = eng(ALL_ON); e.last_ok = (clk(), 'x')
    d = e.evaluate(ctx('juguetona', **over), assume_all=True)
    check(d['chosen'] is None and d['blocked'], f'protección: {label} → no actúa', reason=d['reason'])
for label, life in {'arrastre': {'grabbed': True}, 'en el aire': {'posture': 'air'}, 'oculto': {'visible': False},
                    'vida desactivada': {'settings': {'enabled': False}}, 'atendiendo conversación': {'brain': {'engaged': True}}}.items():
    e, clk = eng(ALL_ON)
    c = ctx('juguetona'); c['life'] = dict(c['life'], **life)
    d = e.evaluate(c, assume_all=True)
    check(d['chosen'] is None and d['blocked'], f'protección del avatar: {label} → no actúa', reason=d['reason'])
e, _ = eng({'enabled': False})
check(e.evaluate(ctx(), assume_all=True)['reason'] == 'no actúa: travesuras desactivadas', 'interruptor general apagado → no actúa')
c = ctx('juguetona'); c['life']['settings'] = dict(c['life']['settings'], allow_cursor_play=False)
e, _ = eng(ALL_ON)
bl = {x['name']: x['blocked'] for x in e.evaluate(c)['considered']}
check(any('permiso del avatar desactivado (allow_cursor_play)' in b for b in bl['perseguir_puntero']), 'permisos individuales del avatar se comprueban')

# ── ciclo de vida: sin acumulación, cancelación, rechazo, caducidad ──────
e, clk = eng(ALL_ON); e.last_ok = (clk(), 'x')
e.started('celebrar')
d = e.evaluate(ctx('alegre'), assume_all=True)
check(d['chosen'] is None and any('ya hay una travesura en curso' in b for b in d['blocked']), 'una sola a la vez: nunca se acumulan pendientes')
cur = e.finished('cancelada', 'el usuario interactúa con Rory')
check(cur and e.current is None and e.history[-1]['result'] == 'cancelada', 'cancelación: queda en el historial y libera')
check(e.finished('hecha') is None, 'terminar sin nada en curso no hace nada')
e, clk = eng(ALL_ON)
e.started('celebrar'); e.finished('rechazada', 'no le parece oportuno')
check(not e.log and e.history[-1]['result'] == 'rechazada', 'rechazada por el cerebro de vida: no cuenta en los límites')
e, clk = eng(ALL_ON)
e.started('celebrar'); clk.advance(M.BY_NAME['celebrar'].duration[1] + M.PENDING_GRACE_S + 1)
x = e.expired()
check(x and e.current is None and e.history[-1]['result'] == 'caducada', 'caducidad: sin confirmación del avatar se da por terminada')
e, clk = eng(ALL_ON)
d = e.evaluate(ctx('alegre'), only='celebrar', test=True)
check(d['chosen'] == 'celebrar', 'prueba manual: no exige travesura previa', reason=d['reason'])
e.started('celebrar', test=True); e.finished('hecha')
check(not e.log and e.last_ok is None and e.history[-1]['source'] == 'prueba', 'prueba: no cuenta en límites, habituación ni celebraciones')
d = e.evaluate(ctx('alegre'), only='perseguir_puntero', test=True)
check(d['chosen'] is None, 'prueba manual de algo no implementado → bloqueada', reason=d['reason'])

e, clk = eng(ALL_ON, seed=2)
e.started('perseguir_puntero'); clk.advance(5); e.finished('hecha'); clk.advance(3)
seen = set()
for i in range(40):
    d = e.evaluate(ctx('juguetona'))
    seen.add(d['chosen'])
    bl = {x['name']: x['blocked'] for x in d['considered']}
check('celebrar' in seen and not any('tiempo mínimo' in b for b in bl['celebrar']) and any('tiempo mínimo' in b for b in bl['jugar_alabarda']),
      'celebrar justo después de una travesura: no le afecta el tiempo mínimo (sí a las demás)', seen=sorted(map(str, seen)))
e.started('celebrar'); e.finished('hecha')
check(len(e.log) == 1 and e.last_ok[1] == 'perseguir_puntero', 'la celebración no cuenta en los límites ni se celebra a sí misma')

# ── ajustes ──────────────────────────────────────────────────────────────
for bad_cfg in ({'frequency': 'x'}, {'enabled': 1}, {'behaviors': {'nada': True}}, {'behaviors': {'celebrar': 'si'}}, {'otra': 1}):
    try:
        M.clean(bad_cfg); ok = False
    except ValueError:
        ok = True
    check(ok, f'ajuste inválido rechazado: {bad_cfg}')
m2 = M.merge(M.clean(None), {'behaviors': {'celebrar': False}, 'frequency': 500})
check(m2['frequency'] == 100 and not m2['behaviors']['celebrar'] and m2['behaviors']['perseguir_puntero'], 'fusión parcial y límites')
saved = M.save(m2)
check(M.load() == saved and oct(os.stat(M.paths.CONFIG / M.FILE).st_mode & 0o777) == '0o600', 'ajustes persistentes (0600)')
check(M.reset() == M.clean(None) and M.load() == M.clean(None), 'restaurar valores predeterminados')

# ── persistencia y recuperación tras reinicio ────────────────────────────
f = Path(os.environ['RORY_HOME']) / 'travesuras-estado.json'
clk = SimClock()
e = M.Engine(ALL_ON, path=f, clock=clk)
e.started('jugar_alabarda'); e.finished('hecha'); clk.advance(30); e.started('golpear_puntero')     # cierre con una en curso
e2 = M.Engine(ALL_ON, path=f, clock=clk)
check(e2.current is None and e2.recovered and e2.history[-1]['result'] == 'interrumpida', 'tras reiniciar: la que quedaba en curso no se reanuda')
check(len(e2.log) == 2 and 'jugar_alabarda' in e2.last_done, 'tras reiniciar: límites y recuperación conservados')
d = e2.evaluate(ctx('alegre'))
check(any('tiempo mínimo' in b for x in d['considered'] if x['name'] == 'jugar_alabarda' for b in x['blocked']),
      'tras reiniciar: el tiempo mínimo sigue contando')
f.write_text('{roto')
check(M.Engine(ALL_ON, path=f, clock=clk).history == M.Engine(ALL_ON, clock=clk).history, 'estado dañado → arranca limpio sin fallar')

# ── 6.3-B: puntero ───────────────────────────────────────────────────────
PTR_NEAR = {'on': True, 'dist_m': 0.5, 'height_m': 1.1, 'dx_m': 0.3, 'reach_top_m': 1.7, 'reachable': True, 'idle_s': 2.0}
PTR_FAR = dict(PTR_NEAR, dist_m=2.5, dx_m=2.4, reachable=False)
def pctx(ptr, state='juguetona'):
    c = ctx(state); c['life']['pointer'] = ptr; return c
def blk(e, c, name, test=False):
    d = e.evaluate(c, record=False, only=name, test=test)
    return next(x['blocked'] for x in d['considered'] if x['name'] == name)
e, clk = eng(ALL_ON)
check(any('no está en su monitor' in b for b in blk(e, pctx(None), 'golpear_puntero')), 'sin datos del puntero → no se arriesga')
check(any('no está en su monitor' in b for b in blk(e, pctx({'on': False}), 'perseguir_puntero')), 'puntero en otro monitor → bloqueada')
check(not blk(e, pctx(PTR_NEAR), 'golpear_puntero'), 'golpear: puntero cerca y al alcance → permitida')
check(not blk(e, pctx(PTR_NEAR), 'atrapar_puntero'), 'atrapar: puntero cerca y quieto → permitida')
check(any('moviendo' in b for b in blk(e, pctx(dict(PTR_NEAR, idle_s=0.1)), 'atrapar_puntero')), 'atrapar: puntero en movimiento → espera')
check(any('ya está a su lado' in b for b in blk(e, pctx(PTR_NEAR), 'perseguir_puntero')), 'perseguir: no persigue lo que ya tiene al lado')
check(not blk(e, pctx(PTR_FAR), 'perseguir_puntero'), 'perseguir: puntero a 2,5 m → permitida')
check(any('demasiado alto' in b for b in blk(e, pctx(dict(PTR_FAR, height_m=3.0)), 'perseguir_puntero')), 'perseguir: demasiado alto → no lo intenta')
check(any('no está cerca' in b for b in blk(e, pctx(PTR_FAR), 'golpear_puntero')), 'golpear: lejos → bloqueada')
e2, _ = eng(dict(ALL_ON, detect_cm=300))
check(e2.cfg['detect_cm'] == 250, 'distancia de detección acotada (40–250 cm)')
e2, _ = eng(dict(ALL_ON, detect_cm=260 - 10, frequencies={'golpear_puntero': 0}))
check(e2.score(M.BY_NAME['golpear_puntero'], pctx(PTR_NEAR))[0] == 0, 'frecuencia propia 0 → nunca la elige')
e3, _ = eng(dict(ALL_ON, frequencies={'golpear_puntero': 100}))
check(e3.score(M.BY_NAME['golpear_puntero'], pctx(PTR_NEAR, 'aburrida'))[0] > e.score(M.BY_NAME['golpear_puntero'], pctx(PTR_NEAR, 'aburrida'))[0],
      'frecuencia propia alta → más ganas')
for bad in ({'frequencies': {'nada': 3}}, {'frequencies': {'celebrar': 'x'}}, {'effects': 1}, {'chase_speed': 'rápido'}):
    try:
        M.clean(bad); ok = False
    except ValueError:
        ok = True
    check(ok, f'ajuste inválido rechazado: {bad}')
m = M.merge(M.clean(None), {'frequencies': {'celebrar': 80}})
check(m['frequencies']['celebrar'] == 80 and m['frequencies']['golpear_puntero'] == 50, 'frecuencias: se fusionan sin perder las demás')
pp = M.prank_params(M.clean(None), 'irritada')
check(set(pp) == {'state', 'detect_m', 'chase_max_s', 'chase_speed', 'effects', 'effects_intensity', 'window_max_s', 'push_max_px',
                  'push_speed', 'exclude'} and pp['state'] == 'irritada',
      'parámetros enviados al avatar: solo ajustes y estado', pp=pp)
check(not any('no encaja' in b for b in blk(e, pctx(PTR_NEAR, 'tranquila'), 'golpear_puntero', test=True)),
      'la prueba manual no depende de su estado de ánimo')
check(any('no encaja' in b for b in blk(e, pctx(PTR_NEAR, 'tranquila'), 'golpear_puntero')), 'en autonomía sí: tranquila no golpea')
e4, clk4 = eng(ALL_ON)
e4.started('perseguir_puntero', 'autónoma'); e4.finished('sin éxito', 'se rinde')
check(e4.last_ok is None and e4.history[-1]['result'] == 'sin éxito', 'sin éxito: no se celebra')
check(any('recuperación' in b for b in blk(e4, pctx(PTR_FAR), 'perseguir_puntero')), 'sin éxito: cuenta su recuperación (no persigue en bucle)')
r = M.simulate('juguetona', TRAITS, ALL_ON, hours=8)
cn = r['results'][0]['counts']
check(cn.get('perseguir_puntero', 0) <= 8 * 3600 / 900 and sum(cn.values()) <= 8 * 3, 'simulación 8 h: persecuciones limitadas', counts=cn)

# ── 6.3-C: ventanas ──────────────────────────────────────────────────────
WIN = {'open': [{'class': 'kitty', 'title': 'a', 'floating': True, 'active': False}], 'peek': [{'class': 'kitty', 'title': 'a'}],
       'sit': [{'class': 'kitty', 'title': 'a'}], 'push': [{'class': 'kitty', 'title': 'notas'}], 'hyprland': True}
def wctx(win, state='curiosa'):
    c = ctx(state); c['life']['windows'] = win; return c
e, clk = eng(ALL_ON)
check(any('no informa' in b for b in blk(e, wctx(None), 'asomarse_ventana')), 'ventanas: sin datos del avatar → no se arriesga')
check(not blk(e, wctx(WIN), 'asomarse_ventana') and not blk(e, wctx(WIN, 'aburrida'), 'sentarse_ventana'), 'asomarse y sentarse: con candidata → permitidas')
check(any('Hyprland' in b for b in blk(e, wctx(dict(WIN, hyprland=False)), 'asomarse_ventana')), 'sin conexión con Hyprland → bloqueadas')
check(any('asomarse' in b for b in blk(e, wctx(dict(WIN, peek=[])), 'asomarse_ventana')), 'sin borde para asomarse → lo explica')
e2, _ = eng(dict(ALL_ON, window_exclude=['kitty']))
check(blk(e2, wctx(WIN), 'asomarse_ventana') and blk(e2, wctx(WIN, 'aburrida'), 'sentarse_ventana'), 'aplicación excluida → no la usa')
check(any('autorizado' in b for b in blk(e, wctx(WIN, 'juguetona'), 'empujar_ventana')), 'empujar: sin autorización → bloqueada')
# bloque de estabilización 1 (W2): «solo esta ventana» es un permiso de instancia que concede y verifica el avatar
check(not blk(e, wctx(dict(WIN, grants=[{'id': '18000100', 'class': 'kitty', 'title': 'notas'}]), 'juguetona'), 'empujar_ventana'),
      'empujar: permiso de instancia vigente (el avatar la da por autorizada) → permitida')
e4, _ = eng(dict(ALL_ON, push_allow=[{'app': 'kitty'}]))
check(any('autorizada' in b for b in blk(e4, wctx(dict(WIN, push=[]), 'juguetona'), 'empujar_ventana')),
      'empujar: el avatar no ve ninguna autorizada al alcance → bloqueada')
try:
    M.clean({'push_allow': [{'app': 'kitty', 'title': 'notas'}]}); ok = False
except ValueError:
    ok = True
check(ok, 'W2: una regla por título ya no se acepta como permiso')
mg = M.migrate({'push_allow': [{'app': 'kitty', 'title': 'notas'}, {'app': 'dolphin', 'title': ''}]})
check(mg['push_allow'] == [{'app': 'dolphin'}] and mg['push_allow_pending'] == [{'app': 'kitty', 'title': 'notas'}],
      'W2: migración conservadora (la de título queda pendiente, sin autorizar)', mg=mg)
e5, _ = eng(dict(ALL_ON, push_allow=[{'app': 'kitty'}]))
check(not blk(e5, wctx(WIN, 'juguetona'), 'empujar_ventana'), 'empujar: permiso para toda la aplicación')
for bad in ({'push_allow': [{'title': 'x'}]}, {'push_allow': 'kitty'}, {'window_exclude': ['ok', 3]}, {'window_exclude': ['a;rm -rf']},
            {'push_max_px': 'mucho'}):
    try:
        M.clean(bad); ok = False
    except ValueError:
        ok = True
    check(ok, f'ajuste de ventanas inválido rechazado: {list(bad)[0]}')
c = M.clean({'push_max_px': 9999, 'push_speed': 1, 'window_max_s': 5})
check((c['push_max_px'], c['push_speed'], c['window_max_s']) == (400, 20, 10), 'distancia, velocidad y duración acotadas')
check(not M.DEFAULTS['behaviors']['empujar_ventana'] and M.DEFAULTS['behaviors']['asomarse_ventana'], 'de fábrica: asomarse sí, empujar no')
pp = M.prank_params(M.clean({'push_allow': [{'app': 'kitty'}], 'window_exclude': ['brave']}), 'juguetona')
check('push_allow' not in pp and pp['exclude'] == ['brave'], 'la orden lleva exclusiones pero nunca concede permisos (van por la política)')

# ── rendimiento ──────────────────────────────────────────────────────────
e, clk = eng(ALL_ON)
c = ctx('juguetona')
t0 = time.perf_counter()
for _ in range(2000):
    e.evaluate(c, record=False, assume_all=True)
ms = (time.perf_counter() - t0) / 2000 * 1000
check(ms < 2.0, 'evaluación < 2 ms', ms=round(ms, 3))
t0 = time.perf_counter(); M.simulate('todos', TRAITS, ALL_ON, hours=4, assume_all=True); sim_s = time.perf_counter() - t0
check(sim_s < 5, 'simulador de 9 estados × 4 h < 5 s', s=round(sim_s, 2))

print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
