#!/usr/bin/env python3
"""Personalidad y temperamento (fase 6.2-B), con reloj simulado y sin IA.
Uso: python3 tests/test_temperament.py"""
import json, re, sys, tempfile, time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import os  # noqa: E402
TMP = Path(tempfile.mkdtemp(prefix='rory-temp-'))
os.environ['RORY_HOME'] = str(TMP)
from core import context, emotion as E, paths, persona, temperament as T  # noqa: E402

fails, n = [], 0


def check(c, msg, **d):
    global n
    n += 1
    print(('ok   ' if c else 'FAIL ') + msg + (f'  {d}' if d else ''))
    if not c:
        fails.append(msg)


RORY = T.DEFAULT
CALM = {**RORY, 'paciencia': 85, 'temperamento': 15, 'orgullo': 25, 'afectividad': 80, 'sensibilidad': 35}
FIERY = {**RORY, 'paciencia': 15, 'temperamento': 95, 'orgullo': 95, 'sensibilidad': 85}


def new(traits=RORY):
    clk = E.SimClock()
    return E.Emotions(params=T.params(traits), clock=clk), clk


def run(em, clk, seconds, step=10.0, each=None):
    t = 0.0
    while t < seconds:
        clk.advance(step); t += step; em.tick()
        if each:
            each(em)


def converse(em, clk, n=4, ask=True):
    em.event('chat_abierto')
    for i in range(n):
        em.event('mensaje'); clk.advance(20); em.tick()
        em.event('respuesta_enviada', asked=ask and i == n - 1); clk.advance(40); em.tick()


def peaks(em, clk, seconds):
    pk = {'enfado': 0, 'states': set(), 'order': []}
    def f(e):
        pk['enfado'] = max(pk['enfado'], e.v['enfado'])
        pk['states'] |= e.active
        if e.predominant not in pk['order']:
            pk['order'].append(e.predominant)
    run(em, clk, seconds, 10, f)
    return pk


def abandoned(traits, n=5, ask=True, minutes=70):
    em, clk = new(traits)
    converse(em, clk, n, ask)
    return em, clk, peaks(em, clk, minutes * 60)


# 1 · rasgos → parámetros
p = T.params(RORY)
check(T.params(T.DEFAULT) == p and T.clean({'orgullo': 140, 'paciencia': -5})['orgullo'] == 100, 'parámetros deterministas; rasgos acotados a 0–100')
pc, pf = T.params(CALM), T.params(FIERY)
check(pc['baseline']['paciencia'] > p['baseline']['paciencia'] > pf['baseline']['paciencia'] and pc['wait_drain'] < p['wait_drain'] < pf['wait_drain'],
      'la paciencia del perfil fija el equilibrio y la velocidad con que se pierde', tranquila=pc['wait_drain'], rory=p['wait_drain'], ardiente=pf['wait_drain'])
check(pf['grudge_max'] > p['grudge_max'] > pc['grudge_max'] and pf['half_life']['enfado'] > pc['half_life']['enfado'] and pf['grudge_hold_s'] > pc['grudge_hold_s'],
      'temperamento y orgullo: hasta dónde llega el enojo y cuánto dura')
check(T.params({**RORY, 'independencia': 10})['idle_attention'] > T.params({**RORY, 'independencia': 90})['idle_attention'], 'la independencia reduce la necesidad de atención')
check(T.params({**RORY, 'curiosidad': 90})['baseline']['curiosidad'] > T.params({**RORY, 'curiosidad': 10})['baseline']['curiosidad'], 'la curiosidad sube su equilibrio')
check(T.params({**RORY, 'sarcasmo': 0}) == T.params({**RORY, 'sarcasmo': 100}), 'el sarcasmo solo afecta al habla, no a las emociones')

# 2 · conversación normal: sin estados negativos
em, clk = new()
seen = set()
em.event('chat_abierto')
for i in range(12):
    em.event('mensaje'); clk.advance(15); em.tick(); seen |= em.active
    em.event('respuesta_enviada', asked=i % 3 == 0); clk.advance(45); em.tick(); seen |= em.active
em.event('mensaje'); em.event('despedida'); em.event('respuesta_enviada'); em.event('chat_cerrado')
run(em, clk, 2 * 3600, 30, lambda e: seen.update(e.active))
check(not seen & {'impaciente', 'irritada', 'enfadada'} and not em.grudge, 'conversación normal con despedida: nunca impaciente, irritada ni enfadada', estados=sorted(seen))

# 3 · conversación abandonada: progresión tranquila → impaciente → irritada → enfadada
em, clk, pk = abandoned(RORY)
order = [s for s in pk['order'] if s in ('tranquila', 'impaciente', 'irritada', 'enfadada')]
ab = [e for e in em.log if e['name'] == 'conversacion_abandonada']
check('enfadada' in order and 'impaciente' in order and order.index('enfadada') > order.index('impaciente'),
      'abandono implicado (5 mensajes y pregunta pendiente): progresa hasta enfadada, de forma gradual', orden=pk['order'])
check(len(ab) == 1 and 'sin despedida' in ab[0]['cause'], 'el abandono se anota una vez, con su causa')
ent = [e for e in em.log if e['kind'] == 'state' and e['name'] in ('irritada', 'enfadada') and e.get('change') == 'entra']
check(ent and all(e['cause'] in ('resentimiento', 'Conversación abandonada', 'esperando respuesta', 'frustración acumulada') for e in ent),
      'irritada y enfadada tienen causa identificable', causas=[e['cause'] for e in ent])
t_imp = next(e['t'] for e in em.log if e['kind'] == 'state' and e['name'] == 'impaciente' and e.get('change') == 'entra')
t_enf = next(e['t'] for e in em.log if e['kind'] == 'state' and e['name'] == 'enfadada' and e.get('change') == 'entra')
check(t_enf - t_imp > 15 * 60, 'no hay saltos: de impaciente a enfadada pasan más de 15 min', minutos=round((t_enf - t_imp) / 60))

# 4 · proporcionalidad
_, _, pk_small = abandoned(RORY, n=1, ask=False)
_, _, pk_mid = abandoned(RORY, n=2, ask=True)
_, _, pk_calm = abandoned(CALM)
_, _, pk_fiery = abandoned(FIERY)
check(pk_small['enfado'] < 10 and not pk_small['states'] & {'irritada', 'enfadada'}, 'un mensaje suelto respondido y sin pregunta: no es abandono', enfado=round(pk_small['enfado'], 1))
check(pk_small['enfado'] < pk_mid['enfado'] < pk['enfado'], 'cuanto más implicada la conversación, mayor el enojo', suelto=round(pk_small['enfado']), media=round(pk_mid['enfado']), implicada=round(pk['enfado']))
check(pk_calm['enfado'] < pk['enfado'] < pk_fiery['enfado'] and 'enfadada' not in pk_calm['states'],
      'mismo abandono, distinto temperamento: el perfil tranquilo no llega a enfadada', tranquila=round(pk_calm['enfado']), rory=round(pk['enfado']), ardiente=round(pk_fiery['enfado']))
check(pk['enfado'] <= 90 and pk_fiery['enfado'] <= 95, 'acotado incluso con el temperamento más alto')

# 5 · ausencia normal ≠ abandono
em, clk = new()
converse(em, clk, 5, True)
em.event('despedida'); em.event('chat_cerrado')
pk2 = peaks(em, clk, 8 * 3600)
check(pk2['enfado'] < 10 and not em.grudge, 'tras despedirse, 8 h de ausencia: sin enojo', enfado=round(pk2['enfado'], 1))
em, clk = new()
converse(em, clk, 1, False); em.event('chat_cerrado')
pk3 = peaks(em, clk, 8 * 3600)
check(pk3['enfado'] < 10 and not any(e['name'] in ('conversacion_abandonada', 'cierre_sin_despedida') for e in em.log), 'pregunta rápida y cerrar el chat: ausencia normal')
em, clk = new()
converse(em, clk, 5, True); em.event('chat_cerrado'); clk.advance(60); em.tick(); em.event('chat_abierto'); em.event('mensaje')
check(not any(e['name'] == 'cierre_sin_despedida' for e in em.log), 'cerrar y volver a abrir enseguida no cuenta')
em, clk = new()
converse(em, clk, 5, True); em.event('chat_cerrado')
pk4 = peaks(em, clk, 60 * 60)
check(any(e['name'] == 'cierre_sin_despedida' for e in em.log) and pk4['enfado'] < pk['enfado'] - 5, 'cerrar a media conversación sin despedirse: molestia menor que dejarla esperando', enfado=round(pk4['enfado']))

# 6 · regreso: no recupera el buen humor al instante; disculpa y conversación ayudan; también sola
def back(apology, talk):
    em, clk, _ = abandoned(RORY, minutes=50)
    before = em.v['enfado']
    em.event('mensaje')
    if apology:
        em.event('disculpa')
    clk.advance(60); em.tick()
    one = em.v['enfado']
    for _ in range(talk):
        em.event('respuesta_enviada'); clk.advance(60); em.tick(); em.event('mensaje'); clk.advance(30); em.tick()
    run(em, clk, max(0, 20 * 60 - talk * 90), 10)
    return before, one, em.v['enfado'], em
b0, b1, b20, em_b = back(False, 0)
a0, a1, a20, em_a = back(True, 0)
c0, c1, c20, em_c = back(False, 8)
check(b1 > b0 - 15 and b1 > 40, 'al volver no se le pasa de golpe', antes=round(b0), al_minuto=round(b1))
check(a20 < b20 - 8 and c20 < b20 - 3, 'una disculpa o una conversación agradable aceleran la recuperación', sin_nada=round(b20), disculpa=round(a20), charla=round(c20))
check(any(e['name'] == 'disculpa' for e in em_a.log) and em_a.grudge and em_a.grudge.get('apologized'), 'la disculpa queda anotada')
em, clk, _ = abandoned(RORY, minutes=50)
run(em, clk, 8 * 3600, 30)
check(not em.grudge and em.v['enfado'] < 12 and any(e['name'] == 'fin_resentimiento' and 'sola' in e['cause'] for e in em.log),
      'sin que vuelvas, también se le pasa sola', enfado=round(em.v['enfado'], 1))

# 7 · no molestar
em, clk = new()
em.event('no_molestar'); converse(em, clk, 5, True)
pk5 = peaks(em, clk, 3600)
check(pk5['enfado'] < 10 and not em.grudge, 'con no molestar no hay abandono ni enojo')
em, clk = new()
converse(em, clk, 5, True); run(em, clk, 11 * 60, 10)
g_at = em.grudge['g']; em.event('no_molestar')
run(em, clk, 30 * 60, 10)
check(em.grudge['g'] <= g_at + 0.01, 'si activas no molestar, el enojo deja de crecer', antes=round(g_at, 1), despues=round(em.grudge['g'], 1))

# 8 · cambio de perfil en caliente: gradual, sin saltos
em, clk = new()
run(em, clk, 600)
v0 = em.v['paciencia']
em.set_params(T.params(CALM))
em.tick()
check(abs(em.v['paciencia'] - v0) < 0.01 and em.equilibrium('paciencia') > v0 + 10, 'un perfil nuevo cambia el equilibrio, no los valores de golpe')
run(em, clk, 3600)
check(em.v['paciencia'] > v0 + 10 and any(e['name'] == 'temperamento' for e in em.log), '…y los valores llegan a él poco a poco; queda anotado')

# 9 · persistencia: rasgos y resentimiento
paths.ensure()
T.save({**RORY, 'orgullo': 33})
check(T.load()['orgullo'] == 33 and not T.is_default(T.load()), 'los rasgos se guardan')
(paths.CONFIG / T.FILE).write_text('{roto')
check(T.load() == T.DEFAULT, 'archivo dañado → perfil predeterminado')
T.save(FIERY); T.reset()
check(T.load() == T.DEFAULT and not (paths.CONFIG / T.FILE).exists(), 'restaurar vuelve al perfil protegido «Rory Armidel»')
f = TMP / 'emo.json'
clk = E.SimClock()
em = E.Emotions(params=p, clock=clk, path=f)
converse(em, clk, 5, True); run(em, clk, 20 * 60)
em.save(); g = em.grudge['g']
em2 = E.Emotions(params=p, clock=clk, path=f)
check(em2.grudge and abs(em2.grudge['g'] - g) < 2, 'el resentimiento sobrevive a un reinicio del núcleo')

# 10 · simulación aislada con resentimiento
em, clk, _ = abandoned(RORY, minutes=30)
real = json.dumps([em.v, em.grudge], default=str)
sclk = E.SimClock(9e6); sb = em.sandbox(sclk)
sb.event('mensaje', source='simulado'); sb.event('disculpa', source='simulado'); sclk.advance(7200); sb.tick()
check(json.dumps([em.v, em.grudge], default=str) == real and sb.grudge != em.grudge, 'una simulación (con disculpa) no toca el enojo real')

# 11 · contexto para el modelo
em, clk, _ = abandoned(RORY, minutes=45)
em.event('mensaje')
line = T.note(em)
check(re.match(r'Tu ánimo: (impaciente|irritada|enfadada)', line) is not None and 'sin despedirse' in line and 'acaba de volver' in line and not re.search(r'\d+(\.\d+)?\s*(puntos|%)|enfado\s*\d', line),
      'nota: ánimo, motivo real y regreso, sin números internos', nota=line[:150])
check('ayudando con la misma precisión' in line, 'la nota recuerda que el enojo no le impide ayudar bien')
em_t, _ = new()
check(T.note(em_t) == 'Tu ánimo: tranquila. Habla con naturalidad.', 'tranquila: nota mínima', nota=T.note(em_t))
check('Motivo' not in T.note(em_t) and 'Motivo real' not in T.note(new()[0]), 'sin motivo cuando no lo hay (nada inventado)')
sb = em.sandbox(E.SimClock(5e6))
for _ in range(5):
    sb.event('interrumpida', source='simulado')
check(T.note(em) == line, 'lo simulado no cambia la nota real')
prof = persona.DEFAULT
char = T.describe(RORY)
hist = [{'id': 1, 'role': 'user', 'content': 'hola', 'status': 'ok'}, {'id': 2, 'role': 'assistant', 'content': 'Vaya, vaya, mira quién llegó.', 'status': 'ok'},
        {'id': 3, 'role': 'user', 'content': '¿Cómo hago un bucle en Python?', 'status': 'ok'}]
class Store:
    def q(self, *a): return []
    def mem_relevant(self, *a, **k): return []
from core import config  # noqa: E402
settings = config.DEFAULTS
msgs, info = context.build(Store(), settings, prof, {'use_memory': True, 'window_start': None}, hist, 'cloud',
                           mood={'character': char, 'line': line, 'openings': T.openings(hist)})
sysmsg, last = msgs[0]['content'], msgs[-1]['content']
check('Carácter:' in sysmsg and 'Juguetona' in sysmsg and 'Orgullosa' in sysmsg and 'Impaciente' in sysmsg and 'Sarcástica' in sysmsg and 'Tu ánimo:' not in sysmsg, 'el carácter va en el sistema estable; el ánimo no (no rompe la caché)')
check(line.split('.')[0] in last and '«Vaya, vaya, mira quién…»' in last, 'el ánimo y las aperturas recientes van en la nota del último mensaje')
msgs2, _ = context.build(Store(), settings, prof, {'use_memory': True, 'window_start': None}, hist, 'cloud',
                         mood={'character': char, 'line': T.note(em_t), 'openings': []})
check(msgs2[0]['content'] == sysmsg, 'cambiar de ánimo no cambia el prefijo del sistema')
plain, _ = context.build(Store(), settings, prof, {'use_memory': True, 'window_start': None}, hist, 'cloud')
sys_extra = context.tokens(sysmsg) - context.tokens(plain[0]['content'])
note_tok = context.tokens(line)
check(sys_extra < 160 and note_tok < 110, 'coste en tokens: carácter < 160 (estable, en caché) y nota < 110 por mensaje', caracter=sys_extra, nota=note_tok, nota_tranquila=context.tokens(T.note(em_t)))
compact = T.note(em, compact=True)
check(len(compact) < len(line) and context.tokens(T.describe(RORY, compact=True)) < context.tokens(char), 'versión compacta para modelos locales', nota_compacta=context.tokens(compact))
check(context.system_only(Store(), settings, prof, 'local', T.describe(RORY, compact=True))[0]['content']
      == context.build(Store(), settings, prof, {'use_memory': True, 'window_start': None}, hist, 'local', mood={'character': T.describe(RORY, compact=True), 'line': line})[0][0]['content'],
      'la precarga del motor local usa el mismo prefijo (caché válida)')
check(T.apology('Perdón, tuve que salir un momento') and T.apology('lo siento, estaba en una reunión') and not T.apology('¿cómo hago un bucle?'), 'detecta disculpas y explicaciones')

# 12 · persona: textos nuevos, sin pisar lo editado
old = {**persona.DEFAULT, 'humor': persona.OLD_DEFAULTS['humor'], 'nombre_usuario': 'Alguien'}
persona.save({**old, 'id': 'rory'})
lp = persona.load('rory')
check(lp['humor'] == persona.HUMOR_RORY and lp['nombre_usuario'] == 'Alguien', 'un perfil con el texto predeterminado antiguo recibe el nuevo y conserva lo personal')
persona.save({**old, 'humor': 'Humor mío', 'id': 'rory'})
check(persona.load('rory')['humor'] == 'Humor mío', 'un texto editado por el usuario se respeta')

# 13 · coste
em, clk = new()
t0 = time.process_time()
for _ in range(2000):
    T.note(em)
ms = (time.process_time() - t0) / 2
check(ms < 0.5, 'construir la nota cuesta < 0,5 ms', ms=round(ms, 3))

print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
