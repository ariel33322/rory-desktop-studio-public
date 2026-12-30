#!/usr/bin/env python3
"""Sistema emocional (fase 6.2-A) con reloj simulado: días enteros en milisegundos, sin esperar ni azar.
Uso: python3 tests/test_emotion.py"""
import json, math, sys, tempfile, time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from core import emotion as E  # noqa: E402

fails, n = [], 0


def check(c, msg, **d):
    global n
    n += 1
    print(('ok   ' if c else 'FAIL ') + msg + (f'  {d}' if d else ''))
    if not c:
        fails.append(msg)


def new(**kw):
    clk = E.SimClock()
    return E.Emotions(clock=clk, **kw), clk


def run(em, clk, seconds, step=5.0, each=None):
    t = 0.0
    while t < seconds:
        clk.advance(step)
        t += step
        em.tick()
        if each:
            each(em, t)


B = E.PARAMS['baseline']

# 1 · estado inicial
em, clk = new()
check(em.v == B and em.predominant == 'tranquila', 'valores iniciales = equilibrio; tranquila')

# 2 · cambios graduales (impulsos)
em.event('regreso')
a0 = em.v['alegria']
clk.advance(0.5); em.tick(); a1 = em.v['alegria']
clk.advance(5); em.tick(); a2 = em.v['alegria']
check(a0 == B['alegria'] and B['alegria'] < a1 < a2 and abs(a2 - (B['alegria'] + 10)) < 0.5, 'un acontecimiento entra poco a poco (no de golpe)', t0=a0, medio=round(a1, 1), fin=round(a2, 1))

# 3 · recuperación natural, sin rebotar
vals = []
run(em, clk, 3 * 3600, 10, lambda e, t: vals.append(e.v['alegria']))
mono = all(b <= a + 1e-6 for a, b in zip(vals, vals[1:])) and min(vals) >= em.equilibrium('alegria') - 0.5
half = vals[int(40 * 60 / 10) - 1] - B['alegria']
check(mono and 3.5 < half < 7.0 and abs(vals[-1] - em.equilibrium('alegria')) < 1.0 and em.equilibrium('alegria') - B['alegria'] < 3, 'recuperación gradual hacia el equilibrio, sin rebote',
      a_40min=round(half, 2), final=round(vals[-1], 2))

# 4 · inactividad larga (chat cerrado): aburrimiento y atención acotados, nunca enfado
em, clk = new()
em.event('chat_abierto'); em.event('mensaje'); clk.advance(5); em.event('respuesta_enviada'); em.event('chat_cerrado')
peak = {}
run(em, clk, 8 * 3600, 30, lambda e, t: [peak.__setitem__(k, max(peak.get(k, 0), e.v[k])) for k in E.VARS])
check(peak['aburrimiento'] <= 70.5 and peak['atencion'] <= 75.5 and peak['enfado'] < 10 and peak['frustracion'] < 10 and peak['paciencia'] >= B['paciencia'] - 15,
      'inactividad de 8 h: aburrida y con ganas de atención, acotado; sin enfado ni frustración', **{k: round(peak[k], 1) for k in ('aburrimiento', 'atencion', 'enfado', 'frustracion')})
check(em.phase() == 'descanso' and em.v['aburrimiento'] < peak['aburrimiento'] - 10, 'tras 3 h sin nadie descansa: el aburrimiento deja de crecer y baja', ahora=round(em.v['aburrimiento'], 1))
causes = [e['cause'] for e in em.log if e['kind'] == 'state' and e['name'] == 'aburrida' and e.get('change') == 'entra']
check(causes and causes[0] == 'inactividad', 'el estado «aburrida» tiene causa identificable', causa=causes[:1])
check(any(e['name'] == 'inactividad' and 'no rechazo' in e['cause'] for e in em.log), 'la inactividad se anota como tal, no como rechazo')

# 5 · conversación abandonada (chat abierto, Rory esperando) frente a ausencia (chat cerrado)
def scenario(chat_open):
    em, clk = new()
    em.event('chat_abierto'); em.event('mensaje'); clk.advance(3); em.event('respuesta_enviada')
    if not chat_open:
        em.event('chat_cerrado')
    lo = {'paciencia': 100, 'frustracion': 0, 'enfado': 0}
    def f(e, t):
        lo['paciencia'] = min(lo['paciencia'], e.v['paciencia']); lo['frustracion'] = max(lo['frustracion'], e.v['frustracion']); lo['enfado'] = max(lo['enfado'], e.v['enfado'])
    run(em, clk, 45 * 60, 5, f)
    return em, lo
ab, lo_ab = scenario(True)
aus, lo_aus = scenario(False)
n_ab = sum(1 for e in ab.log if e['name'] == 'conversacion_abandonada')
check(lo_ab['paciencia'] < lo_aus['paciencia'] - 8 and lo_ab['frustracion'] >= lo_aus['frustracion'],
      'abandono ≠ ausencia: esperar con el chat abierto gasta paciencia; con el chat cerrado no', abandono=lo_ab, ausencia=lo_aus)
n_fin = sum(1 for e in ab.log if e['name'] == 'fin_conversacion')
check(lo_ab['paciencia'] >= 37 and lo_ab['enfado'] < 15 and n_ab == 0 and n_fin == 1 and not ab.grudge and not any(e['name'] == 'conversacion_abandonada' for e in aus.log),
      'un mensaje suelto ya respondido: espera acotada y luego «conversación terminada» (6.2-B), sin enfado ni resentimiento', fin=n_fin)
check(ab.phase() in ('inactiva', 'descanso'), 'pasados 10 min, la espera pasa a ser inactividad (deja de gastar paciencia)', fase=ab.phase())
mx = max(e['score'] for e in ab.log if e['kind'] == 'state' and e['name'] == 'impaciente') if any(e['name'] == 'impaciente' for e in ab.log) else None
imp = [e for e in ab.log if e['kind'] == 'state' and e['name'] == 'impaciente' and e.get('change') == 'entra']
check(imp and imp[0]['cause'] == 'esperando respuesta', 'si se impacienta, la causa es la espera', causa=imp[0]['cause'] if imp else None)

# 6 · no molestar y ocupado
em, clk = new()
em.event('no_molestar'); em.event('chat_abierto'); em.event('mensaje'); clk.advance(3); em.event('respuesta_enviada')
peak = {}
run(em, clk, 8 * 3600, 30, lambda e, t: [peak.__setitem__(k, max(peak.get(k, 0), e.v[k])) for k in E.VARS])
check(peak['atencion'] <= B['atencion'] + 0.5 and peak['aburrimiento'] <= B['aburrimiento'] + 0.5 and not any(e['name'] == 'conversacion_abandonada' for e in em.log)
      and peak['paciencia'] >= B['paciencia'] - 0.5, 'no molestar (8 h): ni deseo de atención, ni aburrimiento, ni impaciencia',
      **{k: round(peak[k], 1) for k in ('atencion', 'aburrimiento', 'paciencia')})
em, clk = new()
em.event('mensaje'); em.event('ocupado')
peak = {}
run(em, clk, 6 * 3600, 30, lambda e, t: [peak.__setitem__(k, max(peak.get(k, 0), e.v[k])) for k in E.VARS])
check(peak['aburrimiento'] <= 40.5 and peak['atencion'] <= 45.5, 'usuario ocupado: ganas de atención frenadas (techo 45)', **{k: round(peak[k], 1) for k in ('aburrimiento', 'atencion')})

# 7 · influencia entre variables (con control)
def influence(set_vars, minutes=10):
    em, clk = new()
    em.last_interaction = clk()
    em.v.update(set_vars)
    run(em, clk, minutes * 60, 5)
    return em
hi, ctl = influence({'frustracion': 70}), influence({'frustracion': 5})
check(hi.v['enfado'] > ctl.v['enfado'] + 3, 'la frustración alimenta el enfado', con=round(hi.v['enfado'], 1), control=round(ctl.v['enfado'], 1))
hi, ctl = influence({'enfado': 60, 'alegria': 95}), influence({'enfado': 60, 'alegria': 55})
check(hi.v['enfado'] < ctl.v['enfado'] - 3, 'la alegría calma el enfado', con=round(hi.v['enfado'], 1), control=round(ctl.v['enfado'], 1))
hi, ctl = influence({'energia': 10}), influence({'energia': 75})
check(hi.v['curiosidad'] < ctl.v['curiosidad'] - 2, 'el cansancio apaga la curiosidad', con=round(hi.v['curiosidad'], 1), control=round(ctl.v['curiosidad'], 1))
hi, ctl = influence({'enfado': 60, 'confianza': 95}), influence({'enfado': 60, 'confianza': 20})
check(hi.v['enfado'] < ctl.v['enfado'] - 3, 'la confianza acelera la recuperación del enfado', con=round(hi.v['enfado'], 1), control=round(ctl.v['enfado'], 1))

# 8 · histéresis: una puntuación que oscila alrededor del umbral no hace parpadear el estado (con control)
def flicker(enter, leave):
    em, clk = new()
    saved = E.STATES['aburrida']
    E.STATES['aburrida'] = (saved[0], enter, leave, saved[3])
    tog, prev = 0, False
    for i in range(720):
        em.v['aburrimiento'] = 60 + 6 * math.sin(i / 3.0)
        em._states(clk())
        on = 'aburrida' in em.active
        tog += on != prev
        prev = on
    E.STATES['aburrida'] = saved
    return tog
f_h, f_c = flicker(60, 48), flicker(60, 60)
check(f_h <= 1 and f_c > 50, 'histéresis: oscilar ±6 en el umbral no hace parpadear el estado (sin ella, parpadea)', con=f_h, sin=f_c)

# 9 · acumulación limitada
em, clk = new()
for _ in range(10):
    em.event('interrumpida'); clk.advance(5); em.tick()
run(em, clk, 60, 5)
rise = em.v['frustracion'] - B['frustracion']
check(rise < 10 * 8 * 0.5 and em.v['enfado'] < 50, '10 interrupciones seguidas: rendimiento decreciente, sin explosión', frustracion=round(em.v['frustracion'], 1), enfado=round(em.v['enfado'], 1))
em, clk = new()
for _ in range(5):
    em.event('interaccion'); clk.advance(3)
check(any(e['name'] == 'insistencia' for e in em.log), '5 clics en 30 s → «clics insistentes»')
em, clk = new()
for _ in range(5):
    em.event('interaccion'); clk.advance(60)
check(not any(e['name'] == 'insistencia' for e in em.log), '5 clics espaciados no son insistencia')

# 10 · regreso
em, clk = new()
em.event('mensaje'); clk.advance(30 * 60); em.event('mensaje')
em2, clk2 = new()
em2.event('mensaje'); clk2.advance(60); em2.event('mensaje')
check(any(e['name'] == 'regreso' for e in em.log) and not any(e['name'] == 'regreso' for e in em2.log), 'regreso solo tras 20 min sin contacto')

# 11 · estabilidad: una semana con tres conversaciones al día
em, clk = new()
worst, bad = 0.0, False
prev = dict(em.v)
for day in range(7):
    for hour in range(24):
        if hour in (9, 15, 21):
            em.event('chat_abierto')
            for m in range(10):
                em.event('mensaje'); clk.advance(20); em.tick(); em.event('respuesta_enviada'); clk.advance(40); em.tick()
            em.event('despedida'); em.event('chat_cerrado')
            prev = dict(em.v)
        for _ in range(60):
            clk.advance(60); em.tick()
            for k in E.VARS:
                bad |= not (0 <= em.v[k] <= 100) or em.v[k] != em.v[k]
                worst = max(worst, abs(em.v[k] - prev[k]))
            prev = dict(em.v)
check(not bad and all(abs(m) <= 15.01 for m in em.mood.values()), 'una semana: valores siempre en 0–100, sin NaN; ánimo acotado (±15)')
check(worst <= E.PARAMS['max_rate'] + E.PARAMS['impulse_rate'] * 60 + 0.01, 'sin cambios bruscos fuera de los acontecimientos (tope por minuto)', peor=round(worst, 2))
trans = sum(1 for e in em.log if e['kind'] == 'state' and e.get('change') == 'predomina')
check(trans <= 7 * 3 * 6, 'sin oscilaciones excesivas del estado predominante en una semana', cambios=trans)

# 12 · simulación aislada
em, clk = new()
em.event('mensaje'); run(em, clk, 60)
real_before = json.dumps([em.v, em.mood, list(em.log)], default=str)
sclk = E.SimClock(5e6)
sb = em.sandbox(sclk)
for _ in range(6):
    sb.event('interrumpida', source='simulado')
sclk.advance(3600); sb.tick()
check(json.dumps([em.v, em.mood, list(em.log)], default=str) == real_before, 'una simulación no altera el estado real (valores, ánimo ni registro)')
check(sb.simulated and all(e['source'] == 'simulado' for e in sb.log if not e.get('copia')) and sb.path is None, 'lo simulado va marcado y no se guarda en disco')

# 13 · pausa
em, clk = new()
em.pause(True)
em.event('regreso'); run(em, clk, 3600)
check(em.v == B and any(e.get('paused') for e in em.log if e['kind'] == 'event'), 'en pausa: los acontecimientos se anotan sin efecto y el tiempo no cuenta')
em.pause(False); em.event('regreso'); run(em, clk, 10)
check(em.v['alegria'] > B['alegria'] + 5, 'al reanudar vuelve a reaccionar')

# 14 · persistencia: el núcleo apagado cuenta como ausencia (recupera)
with tempfile.TemporaryDirectory() as td:
    p = Path(td) / 'emocion.json'
    clk = E.SimClock()
    em = E.Emotions(clock=clk, path=p)
    em.event('no_molestar'); em.event('interrumpida'); em.event('interrumpida'); run(em, clk, 60)
    fr = em.v['frustracion']
    em.save()
    clk.advance(5 * 3600)
    em2 = E.Emotions(clock=clk, path=p)
    check(em2.flags['dnd'] and em2.v['frustracion'] < fr - 5 and abs(em2.v['frustracion'] - em2.equilibrium('frustracion')) < 2,
          'al reiniciar: conserva «no molestar» y el tiempo apagado se recupera', antes=round(fr, 1), despues=round(em2.v['frustracion'], 1))
    p.write_text('{roto')
    em3 = E.Emotions(clock=clk, path=p)
    check(em3.v == B, 'archivo de estado dañado → valores de equilibrio, sin error')

# 15 · reset
em, clk = new()
em.event('interrumpida'); run(em, clk, 30)
em.reset()
check(em.v == B and em.log[-1]['name'] == 'reset', 'restablecer vuelve al equilibrio y se anota')

# 16 · coste
em, clk = new()
t0 = time.process_time()
run(em, clk, 24 * 3600, 5)
ms = (time.process_time() - t0) * 1000
check(ms < 1500, '24 h simuladas con pasos de 5 s (17.280 ticks) cuestan poco CPU', ms=round(ms))
t0 = time.process_time()
for _ in range(1000):
    clk.advance(5); em.tick()
per = (time.process_time() - t0) * 1000
check(per / 1000 < 0.2, 'un tick real (cada 5 s) cuesta menos de 0,2 ms', ms_por_tick=round(per / 1000, 4))

print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
