#!/usr/bin/env python3
"""Fase 6.2-E: memoria emocional y equilibrio, con reloj simulado (minutos, horas, días y semanas sin esperar).
Sin red ni IA. Uso: python3 tests/test_emomemory.py"""
import asyncio
import copy
import os
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
WORK = tempfile.TemporaryDirectory(prefix='rory-emomem-', dir=os.environ.get('RORY_TEST_TMP'))
ROOT = Path(WORK.name)
os.environ.update(RORY_HOME=str(ROOT / 'home'), RORY_AVATAR_SOCK=str(ROOT / 'sin-avatar'),
                  RORY_RUNTIME=str(ROOT / 'run'), RORY_SECRETS_BACKEND='file')
from core import config, emomemory, emotion, expression, service, temperament  # noqa: E402

fails, n = [], 0
H, D = 3600.0, 86400.0
SET = copy.deepcopy(config.DEFAULTS)
PARAMS = service.emo_params(temperament.DEFAULT, SET)


def check(c, msg, **d):
    global n
    n += 1
    print(('ok   ' if c else 'FAIL ') + msg + (f'  {d}' if d else ''))
    if not c:
        fails.append(msg)


def world(cfg=None, params=None, path=None):
    clk = emotion.SimClock(1_800_000_000.0)
    em = emotion.Emotions(params=params or PARAMS, clock=clk, simulated=True)
    mem = emomemory.EmotionalMemory(path=path, cfg=cfg, clock=clk)
    return em, clk, mem


def run(em, clk, mem, steps):
    for st in steps:
        if isinstance(st, tuple):
            if st[0] == 'gap':
                em.system_pause(st[1], 'suspensión', source='simulado')
            service.sim_advance(em, clk, mem, st[1])
        else:
            em.event(st, 'prueba', source='simulado')
            mem.update(em)


def chat(k=10, gap=45):
    return [x for _ in range(k) for x in ('mensaje', ('wait', gap), 'respuesta_enviada', ('wait', gap))]


def kinds(mem):
    return [it['kind'] for it in mem.items]


V = lambda em, k: round(em.v[k], 1)  # noqa: E731

# 1 · conversación prolongada: no se penaliza por duración ni por número de mensajes
em, clk, mem = world()
run(em, clk, mem, ['chat_abierto', 'inicio_conversacion'] + chat(90) + ['despedida', 'chat_cerrado'])
check(em.v['enfado'] < 12 and em.v['frustracion'] < 15, '2 h y 90 mensajes: sin enfado ni frustración', enfado=V(em, 'enfado'), frus=V(em, 'frustracion'))
check(not em.active & {'cansada', 'impaciente', 'irritada', 'enfadada'}, 'conversación larga: ni cansada, ni saturada, ni enfadada', estados=sorted(em.active))
check('conversacion_agradable' in kinds(mem), 'se recuerda como buena conversación (con despedida)')
check(mem.contact_days == 1, 'familiaridad por días de trato, no por mensajes', dias=mem.contact_days)

# 2 · ausencia breve y prolongada (el núcleo sigue en marcha): nunca rechazo, cambios moderados
em, clk, mem = world()
run(em, clk, mem, chat(3) + ['despedida', ('wait', 2 * H)])
check(em.v['enfado'] < 8 and not any(it['valence'] < 0 for it in mem.items), 'ausencia de 2 h tras despedirse: nada negativo')
run(em, clk, mem, [('wait', 7 * D)])
check(em.v['enfado'] < 10 and em.v['aburrimiento'] < 75 and em.v['atencion'] <= 76 and 'enfadada' not in em.active,
      'una semana sin nadie: sin enfado ni acumulación extrema', enfado=V(em, 'enfado'), aburr=V(em, 'aburrimiento'), aten=V(em, 'atencion'))
alegria0 = em.v['alegria']
run(em, clk, mem, ['mensaje', ('wait', 120)])
check({'ausencia', 'regreso'} <= set(kinds(mem)) and [it for it in mem.items if it['kind'] == 'ausencia'][0]['valence'] == 0,
      'al volver: la ausencia es neutral y el regreso positivo')
check(em.v['alegria'] > alegria0, 'le alegra el regreso', antes=round(alegria0, 1), despues=V(em, 'alegria'))

# 3 · discusión (conversación abandonada) y recuperación, con y sin disculpa
def argument(apology):
    em, clk, mem = world()
    run(em, clk, mem, ['chat_abierto'] + chat(6) + [('wait', 15 * 60), ('wait', 40 * 60)])
    peak = em.v['enfado']
    run(em, clk, mem, ['mensaje'] + (['disculpa'] if apology else []) + ['respuesta_enviada'] + chat(4) + ['despedida', ('wait', 2 * H)])
    return em, mem, peak

e1, m1, peak = argument(False)
e2, m2, _ = argument(True)
check(15 < peak <= PARAMS['anger_ceiling'] + 1, 'abandonar a media conversación molesta, con techo', pico=round(peak, 1))
check(e2.v['enfado'] <= e1.v['enfado'], 'la disculpa ayuda', con=V(e2, 'enfado'), sin=V(e1, 'enfado'))
service.sim_advance(e1, e1.clock, m1, 1 * D)
check(e1.v['enfado'] < 15 and not e1.active & {'irritada', 'enfadada'}, 'sin disculpa también se calma (no la exige)', enfado=V(e1, 'enfado'))
check(any(it['kind'] == 'conversacion_abandonada' for it in m1.items), 'el desplante queda como recuerdo negativo')

# 4 · interacciones agradables repetidas durante días: confianza gradual y acotada
em, clk, mem = world()
traj = []
for day in range(21):
    run(em, clk, mem, chat(4) + ['juego', ('wait', 300), 'interaccion', 'despedida', ('wait', D - 1200)])
    traj.append(round(mem.bias, 1))
check(traj[0] < traj[6] < traj[-1] <= 20, 'la confianza sube poco a poco con el trato y se queda acotada', dias_1_7_21=(traj[0], traj[6], traj[-1]))
check(max(b - a for a, b in zip(traj, traj[1:])) < 4, 'sin saltos de un día para otro')
check(mem.familiarity > 30 and mem.level() in ('conocida', 'cercana'), 'familiaridad tras tres semanas', fam=round(mem.familiarity, 1))
trusting = em
# más confianza → el enojo se pasa antes (regla existente del sistema emocional)
def anger_after(e, c, m):
    e.v['enfado'] = 60.0
    service.sim_advance(e, c, m, 30 * 60)
    return e.v['enfado']
fresh, fc, fm = world()
check(anger_after(trusting, clk, mem) < anger_after(fresh, fc, fm), 'con más confianza el enfado se recupera antes')

# 5 · demasiada atención (clics insistentes): saturación, no enfado
em, clk, mem = world()
run(em, clk, mem, ['interaccion'] * 25 + [('wait', 120)])
check(em.v['enfado'] < 20 and 'enfadada' not in em.active, 'clics insistentes: se satura (paciencia) sin enfadarse', enfado=V(em, 'enfado'), paciencia=V(em, 'paciencia'))
run(em, clk, mem, [('wait', 2 * H)])
check(em.v['paciencia'] > 50, 'la saturación se pasa sola', paciencia=V(em, 'paciencia'))

# 6 · suspensión con el chat abierto esperando respuesta: ausencia neutral
em, clk, mem = world()
run(em, clk, mem, ['chat_abierto'] + chat(6) + [('gap', 8 * H), 'mensaje'])
check(not any(e['name'] in ('conversacion_abandonada', 'cierre_sin_despedida') for e in em.log) and em.grudge is None,
      'suspensión de 8 h: ni abandono ni resentimiento')
check(any(e['name'] == 'pausa_sistema' for e in em.log), 'queda anotada como pausa del sistema')

# 7 · apagado y reinicio: continuidad, sin abandono, sin cambios extremos
path = ROOT / 'emocion.json'
clk = emotion.SimClock(1_800_000_000.0)
em = emotion.Emotions(params=PARAMS, clock=clk, path=path)
for x in ['chat_abierto', 'mensaje', 'respuesta_enviada']:
    em.event(x)
em.v['alegria'] = 80.0
em.save()
clk.advance(3 * D)
em2 = emotion.Emotions(params=PARAMS, clock=clk, path=path)
check(any(e['name'] == 'pausa_sistema' for e in em2.log) and em2.grudge is None and
      not any(e['name'] == 'conversacion_abandonada' for e in em2.log), 'apagado 3 días: ausencia neutral, sin abandono')
check(abs(em2.v['alegria'] - PARAMS['baseline']['alegria']) < 15 and em2.v['enfado'] < 10, 'tras el reinicio vuelve cerca de su equilibrio', alegria=V(em2, 'alegria'))

# 8 · error del proveedor (503): nunca abandono; recuerdo neutral
em, clk, mem = world()
run(em, clk, mem, ['chat_abierto', 'mensaje', 'respuesta_fallida', ('wait', 1800), 'chat_cerrado', ('wait', 900)])
check(em.grudge is None and not any(it['valence'] < 0 for it in mem.items), 'fallo del proveedor: sin abandono ni recuerdo negativo')
check(any(it['kind'] == 'respuesta_fallida' and it['valence'] == 0 for it in mem.items), 'el fallo queda como experiencia neutral')

# 9 · persistencia, duplicados, borrado, límite y olvido
mp = ROOT / 'memoria.json'
em, clk, mem = world(path=mp)
run(em, clk, mem, ['chat_abierto'] + chat(3) + ['juego', ('wait', 60), 'juego', ('wait', 60)])
jg = [it for it in mem.items if it['kind'] == 'juego']
check(len(jg) == 1 and jg[0]['count'] == 2, 'el mismo tipo el mismo día se fusiona (sin duplicados)')
mem.save()
check(oct(mp.stat().st_mode & 0o777) == '0o600', 'archivo privado (0600)')
m2 = emomemory.EmotionalMemory(path=mp, clock=clk)
check(kinds(m2) == kinds(mem) and m2.familiarity == mem.familiarity, 'persiste tras reiniciar')
check(m2.delete(jg[0]['id']) == 1 and 'juego' not in kinds(m2), 'eliminar un recuerdo concreto')
allowed = {'id', 't', 'last', 'kind', 'label', 'valence', 'intensity', 'count', 'cause'}
check(all(set(it) <= allowed for it in mem.items), 'solo datos estructurados (sin mensajes ni imágenes)')
for i in range(400):
    mem.remember(f'x{i}', 1, 0.5, 'prueba', clk() + i * D)
check(len(mem.items) <= emomemory.MAX_ITEMS, 'límite de almacenamiento', recuerdos=len(mem.items))
mem2 = emomemory.EmotionalMemory(clock=clk)
mem2.remember('juego', 1, 0.3, 'Jugó con ella', clk())
r0 = mem2.relevance(mem2.items[0])
clk.advance(30 * D)
r1 = mem2.relevance(mem2.items[0])
clk.advance(150 * D)
mem2.prune()
check(abs(r1 - r0 / 2) < 0.01 and not mem2.items, 'la relevancia se reduce a la mitad en 30 días y lo antiguo se olvida', r0=round(r0, 3), r30=round(r1, 3))

# 10 · desactivada: no recuerda nada y no desplaza la confianza
em, clk, mem = world(cfg={'enabled': False})
run(em, clk, mem, ['chat_abierto'] + chat(5) + ['juego', 'despedida', ('wait', 3 * D)])
check(not mem.items and abs(mem.bias) < 0.01 and mem.context_line() is None, 'memoria desactivada: sin recuerdos ni efecto')

# 11 · sin acumulación extrema: cuatro semanas de desplantes diarios y luego trato normal
em, clk, mem = world()
mx = 0
for day in range(28):
    run(em, clk, mem, ['chat_abierto'] + chat(6) + [('wait', 50 * 60), 'chat_cerrado', ('wait', D - 4500)])
    mx = max(mx, em.v['enfado'])
check(mx <= PARAMS['anger_ceiling'] + 1 and mem.bias >= -12, '28 días de desplantes: enfado y desconfianza con techo', enfado_max=round(mx, 1), confianza=round(mem.bias, 1))
check(em.v['frustracion'] < 60 and em.v['aburrimiento'] < 75, 'sin acumulación indefinida de frustración ni aburrimiento', frus=V(em, 'frustracion'), aburr=V(em, 'aburrimiento'))
for day in range(10):
    run(em, clk, mem, chat(4) + ['despedida', ('wait', D - 600)])
check(em.v['enfado'] < 15 and not em.active & {'irritada', 'enfadada'}, 'tras días de trato normal se recupera', enfado=V(em, 'enfado'))
check(mem.bias > -12, 'la confianza se recupera poco a poco', confianza=round(mem.bias, 1))

# 12 · velocidad de recuperación
fast = dict(PARAMS, recovery=2.0)
a, ac, am = world()
b, bc, bm = world(params=fast)
check(anger_after(b, bc, bm) < anger_after(a, ac, am), 'velocidad de recuperación ×2: el enfado se pasa antes')

# 13 · contexto para el modelo: corto y sin reproches repetidos
em, clk, mem = world()
mem.familiarity = 50
line = mem.context_line()
check(line and len(line.split()) <= 12, 'línea de relación breve', linea=line)
run(em, clk, mem, ['chat_abierto'] + chat(6) + [('wait', 50 * 60)])
first = temperament.note(em)
run(em, clk, mem, chat(4))
later = temperament.note(em)
check('Motivo real' in first and 'Motivo real' not in later and 'reprochárselo' in later, 'al volver lo menciona; después, sin reproches', primero=first[:90], despues=later[:120])

# 14 · coherencia: estado ↔ expresión del avatar ↔ indicador ↔ nota del modelo
em, clk, mem = world()
run(em, clk, mem, ['chat_abierto'] + chat(6) + [('wait', 50 * 60)])
s = em.snapshot(0)
d = expression.describe(s, expression.DEFAULTS)
check(d['primary']['state'] == s['predominant'] and s['predominant'] in temperament.note(em).lower().replace('ó', 'o') or
      emotion.STATE_LABELS[s['predominant']].lower() in temperament.note(em).lower(), 'avatar y nota expresan el mismo estado', estado=s['predominant'])


# 15 · núcleo: reinicios separados, simulador aislado, privacidad, ajustes y recursos
async def core_flow():
    c = service.Core()
    c.emit = lambda e: None
    mems0 = len(c.store.q('SELECT * FROM memories'))
    c.emo('mensaje'); c.emo('juego'); c.emo('disculpa', 'el usuario se disculpó o se explicó')
    c.emomem.update(c.emotions)
    check(len(c.emomem.items) >= 2, 'el núcleo registra experiencias reales')
    vals = dict(c.emotions.v)
    await service.h_emomem_reset(c, {})
    check(not c.emomem.items and c.emotions.v == vals, 'restablecer la memoria emocional no toca el estado emocional')
    c.emo('juego'); c.emomem.update(c.emotions)
    await service.h_emotion_reset(c, {})
    check(c.emomem.items and len(c.store.q('SELECT * FROM memories')) == mems0, 'restablecer el estado no toca la memoria emocional ni la general')
    s0 = await service.h_settings_set(c, {'changes': {'emotion_memory': {'recovery': 1.5, 'duration_days': 60}}})
    check(c.emotions.p['recovery'] == 1.5 and c.emomem.cfg['duration_days'] == 60, 'los ajustes se aplican en caliente')
    real_items, real_v = copy.deepcopy(c.emomem.items), dict(c.emotions.v)
    await service.h_emotion_sim(c, {'op': 'start'})
    for sc in service.SCENARIOS:
        r = await service.h_emotion_sim(c, {'op': 'scenario', 'name': sc})
    r = await service.h_emotion_sim(c, {'op': 'advance', 'seconds': 21 * D})
    check(r['memory']['count'] >= 1 and c.emomem.items == real_items and c.emotions.v == real_v,
          'simulador: escenarios y 3 semanas sin tocar el estado ni la memoria reales', recuerdos_sim=r['memory']['count'])
    await service.h_emotion_sim(c, {'op': 'stop'})
    g = await service.h_emomem_get(c, {})
    check({'items', 'familiarity', 'trust_bias', 'defaults', 'scenarios'} <= set(g), 'emomem.get completo')
    # recursos
    for i in range(300):
        c.emomem.remember(f'k{i}', 1 if i % 2 else -1, 0.4, 'prueba', time.time() - i * 3600)
    t0 = time.perf_counter()
    for _ in range(100):
        c.emomem.update(c.emotions)
    ms = (time.perf_counter() - t0) * 10
    c.emomem.save()
    size = c.emomem.path.stat().st_size
    line = c.mood_ctx([], local=False)['line']
    check(ms < 5 and size < 120_000, 'coste: actualización y almacenamiento pequeños', ms_por_paso=round(ms, 2), bytes=size)
    check(len(line) < 900, 'contexto emocional reducido', caracteres=len(line), tokens_aprox=len(line) // 4)
    print('     contexto:', line)
    c.router.shutdown(); c.store.db.close()
    st = config.Settings()
    check(st['emotion_memory']['recovery'] == 1.5, 'ajustes persistentes')

asyncio.run(core_flow())
print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
