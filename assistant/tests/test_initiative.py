#!/usr/bin/env python3
"""Iniciativa propia (fase 6.2-C): motor de decisiones con reloj simulado, sin IA ni E/S.
Uso: python3 tests/test_initiative.py"""
import json, os, random, sys, tempfile, time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
os.environ['RORY_HOME'] = tempfile.mkdtemp(prefix='rory-init-')
from core import emotion as E, initiative as I, paths, temperament as T  # noqa: E402

fails, n = [], 0


def check(c, msg, **d):
    global n
    n += 1
    print(('ok   ' if c else 'FAIL ') + msg + (f'  {d}' if d else ''))
    if not c:
        fails.append(msg)


RORY = T.DEFAULT
INDEP = {**RORY, 'independencia': 95, 'afectividad': 30}
NEEDY = {**RORY, 'independencia': 5, 'afectividad': 90, 'jugueton': 90}


def world(traits=RORY, cfg=None, seed=1):
    clk = E.SimClock()
    em = E.Emotions(params=T.params(traits), clock=clk)
    eng = I.Engine(cfg, clock=clk, rng=random.Random(seed))
    return clk, em, eng


def ctx(em, traits=RORY, **kw):
    return I.context_from(em, traits, **kw)


def sim(sc, traits=RORY, cfg=None, seed=7):
    return I.simulate(sc, traits, cfg or I.DEFAULTS, T.params(traits), seed)


# 1 · causas identificables y quedarse tranquila
r = sim('jornada')
check(all(x['reason'] for x in r['acted']) and r['quiet_reasons'] and all(q['reason'] for q in r['quiet_reasons']), 'cada decisión, actúe o no, tiene su causa', ejemplo=r['acted'][0]['reason'] if r['acted'] else None)
clk, em, eng = world()
em.event('chat_abierto'); em.event('mensaje'); clk.advance(900); em.tick()
d = eng.evaluate(ctx(em))
check(all({'name', 'score', 'priority', 'why', 'blocked'} <= set(x) for x in d['considered']) and d['reason'], 'cada acción considerada lleva motivación, prioridad y bloqueos')
quiet = sum(1 for _ in range(60) if (clk.advance(60), em.tick(), eng.evaluate(ctx(em)))[2]['kind'] in (None, 'none'))
check(quiet >= 50, 'la mayor parte del tiempo decide quedarse tranquila', tranquila=f'{quiet}/60')
check(all(a.cooldown_s >= 0 and a.duration_s >= 0 and a.priority > 0 for a in I.ACTIONS) and any(a.kind == 'none' for a in I.ACTIONS),
      'todas las acciones tienen prioridad, duración y recuperación; existe «no actuar»')

# 2 · la personalidad influye
def present_day(traits, seed=3):
    """8 h con el chat abierto y el usuario escribiendo un mensaje suelto cada 50 min (presente, pero ocupado)."""
    clk, em, eng = world(traits, seed=seed)
    em.event('chat_abierto'); v = 0
    for m in range(8 * 60):
        if m % 50 == 0:
            em.event('mensaje'); eng.user_interacted(); clk.advance(10); em.event('respuesta_enviada'); em.event('despedida')
        clk.advance(60); em.tick()
        d = eng.evaluate(ctx(em, traits))
        if d['kind'] == 'verbal':
            eng.started(d['chosen'], 'verbal'); eng.finished(d['chosen'], 'verbal', 'hecho'); v += 1
    return v
ind = {'verbal': sum(present_day(INDEP, s) for s in range(3))}
ned = {'verbal': sum(present_day(NEEDY, s) for s in range(3))}
check(ind['verbal'] <= 3 and ned['verbal'] >= 5 * max(1, ind['verbal']), 'en 3 jornadas con el usuario presente: la independiente interviene como mucho una vez al día; la dependiente, muchas más', independiente=ind['verbal'], dependiente=ned['verbal'])
from collections import Counter  # noqa: E402
def abandon_mix(traits):
    c = Counter()
    for s in range(30):
        x = sim('abandono', traits, seed=s)
        c[next((a['chosen'] for a in x['acted'] if a['trigger'] == 'abandono'), 'esperar')] += 1
    return c
calm, fiery = abandon_mix({**RORY, 'paciencia': 90, 'temperamento': 10}), abandon_mix({**RORY, 'paciencia': 10, 'temperamento': 95, 'independencia': 20, 'orgullo': 30})
check(fiery['impaciencia'] > 15 and calm['impaciencia'] == 0, 'ante un abandono, el temperamento decide: la impaciente comenta, la paciente espera o se va', paciente=dict(calm), impaciente=dict(fiery))
check(all(sum(1 for a in sim('abandono', RORY, seed=s)['acted'] if a['kind'] == 'verbal') <= 1 for s in range(15)), 'tras un abandono, como mucho una intervención: no persigue al usuario')
ang = sim('enfado')
check(ang['final_state'] in ('enfadada', 'irritada') and not any(a['chosen'] in ('bromear', 'comentario', 'pregunta_curiosa', 'iniciar_conversacion', 'buscar_atencion') for a in ang['acted']),
      'enfadada no busca charla (como mucho se entretiene sola)', acciones=[a['chosen'] for a in ang['acted']])
check(any(a['chosen'] == 'bromear' for a in sim('alegre')['acted']), 'de buen humor, bromea')
reg = sim('regreso')
check(any(a['chosen'] == 'sigue_molesta' for a in reg['acted']), 'al volver tras un abandono, muestra que sigue molesta')

# 3 · límites y no insistir
clk, em, eng = world(cfg={**I.DEFAULTS, 'frequency': 100, 'intensity': 100, 'min_interval_min': 2, 'max_per_hour': 2})
em.event('chat_abierto'); clk.advance(400); em.tick()
done = []
for i in range(240):
    clk.advance(30); em.tick()
    d = eng.evaluate(ctx(em))
    if d['kind'] == 'verbal':
        eng.started(d['chosen'], 'verbal'); eng.finished(d['chosen'], 'verbal', 'hecho', text='hola qué tal')
        done.append(clk())
        eng.user_interacted()             # el usuario responde cada vez (si no, no insiste)
per_hour = max(sum(1 for t in done if s <= t < s + 3600) for s in done) if done else 0
gaps = min((b - a for a, b in zip(done, done[1:])), default=1e9)
check(done and per_hour <= 2 and gaps >= 120, 'respeta el límite por hora y el tiempo mínimo', intervenciones=len(done), max_hora=per_hour, hueco_min_s=gaps)
clk, em, eng = world(cfg={**I.DEFAULTS, 'frequency': 100, 'intensity': 100, 'min_interval_min': 2, 'max_per_hour': 12, 'verbal_per_day': 3})
em.event('chat_abierto'); clk.advance(400)
cnt = 0
for i in range(24 * 60):
    clk.advance(60); em.tick()
    d = eng.evaluate(ctx(em))
    if d['kind'] == 'verbal':
        eng.started(d['chosen'], 'verbal'); eng.finished(d['chosen'], 'verbal', 'hecho'); eng.user_interacted(); cnt += 1
        em.event('mensaje'); clk.advance(30); em.event('respuesta_enviada'); em.event('despedida')
check(cnt <= 3, 'respeta el presupuesto diario', intervenciones=cnt)
clk, em, eng = world(cfg={**I.DEFAULTS, 'frequency': 100, 'intensity': 100, 'min_interval_min': 2})
em.event('chat_abierto'); clk.advance(400); em.tick()
first = None
for i in range(180):
    clk.advance(60); em.tick()
    d = eng.evaluate(ctx(em))
    if d['kind'] == 'verbal':
        if first is not None:
            break
        eng.started(d['chosen'], 'verbal'); eng.finished(d['chosen'], 'verbal', 'hecho'); first = clk()
check(first is not None and d['kind'] != 'verbal' and any('no insiste' in b for x in d['considered'] for b in x['blocked']),
      'sin respuesta a su mensaje, no vuelve a escribir (3 h)')

# 3b · sin límites: ni por hora, ni al día, ni espera mínima, ni ausencia; siguen no molestar, pantalla completa y el proveedor
clk, em, eng = world(cfg={**I.DEFAULTS, 'free': True, 'frequency': 100, 'intensity': 100, 'max_per_hour': 0, 'verbal_per_day': 0, 'min_interval_min': 240})
cnt = 0
for i in range(16 * 60):
    clk.advance(60); em.tick()
    d = eng.evaluate(ctx(em))
    if d['kind'] == 'verbal':
        eng.started(d['chosen'], 'verbal'); eng.finished(d['chosen'], 'verbal', 'hecho'); cnt += 1
        em.event('mensaje'); eng.user_interacted(); em.event('respuesta_enviada')
check(cnt > 12, 'sin límites: pasa de 12 al día', intervenciones=cnt)
eng.finished('comentario', 'verbal', 'hecho'); r1 = eng._reluctance(); eng.finished('bromear', 'verbal', 'hecho'); r2 = eng._reluctance(); clk.advance(6 * 3600); r3 = eng._reluctance(); eng.user_interacted()
check(0.6 < r1 < 0.7 and 0.29 < r2 < 0.31 and r3 > 0.9 and eng._reluctance() == 1.0, 'sin respuesta pierde ganas, se le pasa con las horas y contestarle lo borra', r=[round(x, 2) for x in (r1, r2, r3)])
base = ctx(em); a = I.BY_NAME['comentario']; clk.advance(86400)
for k, v in (('dnd', True), ('busy', True), ('provider_ok', False), ('generating', True)):
    check(eng._requirements(a, {**base, 'phase': 'reposo', k: v}), f'sin límites también respeta: {k}')
check(I.DEFAULTS['free'] is False and I.clean({'enabled': True})['free'] is False, 'sin límites viene apagado de fábrica')

# 4 · contexto: no molestar, ocupado, conversación, ausencia, autonomía desactivada
def blocked_all_verbal(em, eng, **kw):
    d = eng.evaluate(ctx(em, **kw))
    v = [x for x in d['considered'] if x['kind'] == 'verbal']
    return d['kind'] != 'verbal' and all(x['blocked'] for x in v), d
for scen, label in (('no_molestar', 'no molestar'), ('ocupado', 'usuario ocupado'), ('sin_proveedor', 'proveedor no disponible')):
    x = sim(scen, NEEDY, {**I.DEFAULTS, 'frequency': 100, 'intensity': 100})
    check(x['verbal'] == 0, f'{label}: ninguna intervención verbal en una hora (incluso con frecuencia máxima)', motivos=[q['reason'][-60:] for q in x['quiet_reasons'][:1]])
check(sim('ocupado', NEEDY)['moves'] == 0, 'ocupado (pantalla completa): tampoco se mueve')
clk, em, eng = world()
em.event('chat_abierto'); em.event('mensaje'); clk.advance(30); em.tick()
ok_, d = blocked_all_verbal(em, eng)
check(ok_ and any('conversación activa' in b for x in d['considered'] for b in x['blocked']), 'durante una conversación activa no interrumpe')
ok_, d = blocked_all_verbal(em, eng, generating=True)
check(ok_, 'mientras responde o habla, nada')
clk, em, eng = world(cfg={**I.DEFAULTS, 'frequency': 100})
em.event('mensaje'); clk.advance(3 * 3600); em.tick()
ok_, d = blocked_all_verbal(em, eng)
check(ok_ and any('no parece estar' in b for x in d['considered'] for b in x['blocked']), 'sin contacto reciente y con el chat cerrado no habla sola (ausencia)')
clk, em, eng = world(cfg={**I.DEFAULTS, 'enabled': False})
d = eng.evaluate(ctx(em))
check(d['kind'] in (None, 'none') and all(x['blocked'] == ['iniciativa propia desactivada'] for x in d['considered'] if x['kind'] != 'none'), 'autonomía desactivada: no hace nada')
clk, em, eng = world(cfg={**I.DEFAULTS, 'allow_movement': False})
d = eng.evaluate(ctx(em))
check(all('movimientos autónomos desactivados' in x['blocked'] for x in d['considered'] if x['kind'] == 'move'), 'movimientos desactivados por ajuste')
d = eng.evaluate(ctx(em, avatar={'connected': False, 'visible': False}))
check(all(any('avatar' in b for b in x['blocked']) for x in d['considered'] if x['kind'] == 'move'), 'sin avatar no pide movimientos')

# 5 · regreso
clk, em, eng = world()
em.event('chat_abierto'); em.event('mensaje'); clk.advance(3600); em.tick()
check(I.return_trigger(em, 3600, False) == 'regreso' and I.return_trigger(em, 60, False) is None and I.return_trigger(em, 3600, True) == 'regreso_pendiente',
      'saluda solo tras una ausencia real (≥ 20 min); retoma si quedó algo pendiente')
d = eng.evaluate(ctx(em), 'regreso')
check(d['chosen'] == 'saludo_regreso' and 'abrió el chat' in d['reason'], 'el saludo explica su causa', motivo=d['reason'])
eng2 = I.Engine({**I.DEFAULTS, 'allow_greetings': False}, clock=clk)
check(eng2.evaluate(ctx(em), 'regreso')['kind'] != 'verbal', 'saludos desactivados por ajuste')

# 6 · errores del proveedor: sin bucles
clk, em, eng = world(cfg={**I.DEFAULTS, 'frequency': 100, 'intensity': 100, 'min_interval_min': 2})
em.event('chat_abierto'); clk.advance(400)
attempts = []
for i in range(12 * 60):
    clk.advance(60); em.tick()
    d = eng.evaluate(ctx(em))
    if d['kind'] == 'verbal':
        eng.started(d['chosen'], 'verbal'); attempts.append(clk()); eng.provider_failed(); eng.finished(d['chosen'], 'verbal', 'error')
gaps = [b - a for a, b in zip(attempts, attempts[1:])]
check(len(attempts) <= 6 and all(g >= 1800 for g in gaps) and all(b2 >= a2 - 300 for a2, b2 in zip(gaps, gaps[1:])), 'con el proveedor caído, los intentos se espacian cada vez más (30 min, 1 h, 2 h…): sin bucles',
      intentos=len(attempts), huecos_min=[round(g / 60) for g in gaps])
check(eng.verbal_log.__len__() == 0, 'los intentos fallidos no gastan el presupuesto')

# 7 · simulación aislada y configuración
clk, em, eng = world()
em.event('mensaje')
before = json.dumps([em.v, list(em.log), list(eng.decisions)], default=str)
for sc in I.SCENARIOS:
    sim(sc)
check(json.dumps([em.v, list(em.log), list(eng.decisions)], default=str) == before, 'las simulaciones no tocan el estado real (emociones ni decisiones)')
check(all(sim(sc)['simulated'] for sc in ('abandono', 'jornada')), 'el resultado va marcado como simulado')
paths.ensure()
I.save({'max_per_hour': 5, 'allow_voice': True})
check(I.load()['max_per_hour'] == 5 and I.load()['allow_voice'] is True, 'la configuración se guarda')
for bad in ({'max_per_hour': 'muchas'}, {'enabled': 1}, {'inventada': True}):
    try:
        I.clean(bad); check(False, f'rechaza {bad}')
    except ValueError:
        check(True, f'rechaza {bad}')
check(I.clean({'max_per_hour': 999})['max_per_hour'] == 12, 'valores acotados')
(paths.CONFIG / I.FILE).write_text('{roto')
check(I.load() == I.DEFAULTS, 'archivo dañado → valores predeterminados')
I.save({'frequency': 90}); I.reset()
check(I.load() == I.DEFAULTS, 'restaurar valores predeterminados')

# 8 · coste
clk, em, eng = world()
t0 = time.process_time()
for _ in range(1000):
    clk.advance(60); em.tick(); eng.evaluate(ctx(em))
ms = (time.process_time() - t0)
check(ms < 1.5, '1000 evaluaciones (≈ 17 h de reloj) en poco tiempo de CPU', s=round(ms, 3))
t0 = time.process_time()
sim('jornada')
check(time.process_time() - t0 < 2.0, 'una jornada simulada completa tarda poco', s=round(time.process_time() - t0, 2))

print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
