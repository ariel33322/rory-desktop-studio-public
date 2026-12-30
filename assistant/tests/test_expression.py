#!/usr/bin/env python3
"""Fase 6.2-D: estado emocional real → descripción para el avatar (núcleo en proceso, avatar falso; sin red ni IA).
Comprueba los nueve estados, intensidades, combinación principal/secundaria, estados desactivados, pausa, «no
molestar», envío solo cuando cambia, reenvío al reconectar y tras cambiar ajustes, persistencia y validación de los
ajustes, y que el simulador no toca el estado emocional real. Uso: python3 tests/test_expression.py"""
import asyncio
import copy
import os
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
WORK = tempfile.TemporaryDirectory(prefix='rory-expr-', dir=os.environ.get('RORY_TEST_TMP'))
ROOT = Path(WORK.name)
os.environ.update(RORY_HOME=str(ROOT / 'home'), RORY_AVATAR_SOCK=str(ROOT / 'sin-avatar'),
                  RORY_RUNTIME=str(ROOT / 'run'), RORY_SECRETS_BACKEND='file')
from core import config, emotion, expression, service  # noqa: E402

fails, n = [], 0


def check(c, msg, **d):
    global n
    n += 1
    print(('ok   ' if c else 'FAIL ') + msg + (f'  {d}' if d else ''))
    if not c:
        fails.append(msg)


CFG = copy.deepcopy(expression.DEFAULTS)


def snap(**vals):
    e = emotion.Emotions(clock=emotion.SimClock(), simulated=True)
    e.v.update(vals)
    e._states(e.clock())             # estados con sus umbrales e histéresis reales (sin esperar la evolución)
    return e.snapshot(0)


# 1. los nueve estados llegan como principal con intensidad coherente
cases = {'tranquila': {}, 'alegre': {'alegria': 85}, 'juguetona': {'alegria': 80, 'energia': 95, 'atencion': 80},
         'curiosa': {'curiosidad': 90}, 'aburrida': {'aburrimiento': 85, 'alegria': 40}, 'impaciente': {'paciencia': 15},
         'irritada': {'enfado': 55, 'frustracion': 60}, 'enfadada': {'enfado': 92, 'frustracion': 60}, 'cansada': {'energia': 15}}
for st, vals in cases.items():
    s = snap(**vals)
    d = expression.describe(s, CFG)
    check(d['primary'] and d['primary']['state'] == s['predominant'] and 0.2 <= d['primary']['w'] <= 1,
          f'{st}: principal = predominante real', pred=s['predominant'], d=d['primary'])
seen = {expression.describe(snap(**v), CFG)['primary']['state'] for v in cases.values()}
check(seen == set(expression.STATES), 'los nueve estados son alcanzables', vistos=sorted(seen))
# 2. intensidad: más puntuación, más peso
lo, hi = (expression.describe(snap(enfado=x, frustracion=60), CFG)['primary'] for x in (72, 98))
check(hi['w'] > lo['w'], 'enfado mayor → expresión más intensa', lo=lo, hi=hi)
# 3. combinación principal + secundaria
d = expression.describe(snap(curiosidad=92, alegria=80), CFG)
check(d['secondary'] and {d['primary']['state'], d['secondary']['state']} == {'curiosa', 'alegre'} and d['secondary']['w'] < 1,
      'curiosa + alegre: principal y secundaria', d=d)
# 4. un estado desactivado no se muestra: pasa a la siguiente emoción
cfg = copy.deepcopy(CFG); cfg['states']['curiosa'] = False
d2 = expression.describe(snap(curiosidad=92, alegria=80), cfg)
check(d2['primary']['state'] == 'alegre' and (d2['secondary'] or {}).get('state') != 'curiosa', 'curiosa desactivada → expresa alegre', d=d2)
cfg['enabled'] = False
check(expression.describe(snap(alegria=90), cfg)['primary'] is None, 'expresiones desactivadas → sin emoción')
s = snap(alegria=90); s['paused'] = True
check(expression.describe(s, CFG)['primary'] is None, 'sistema emocional en pausa → cara neutra')
check(expression.describe(snap(alegria=90), CFG, quiet=True)['quiet'], 'no molestar / autonomía en pausa → quiet')
# 5. histéresis del envío
a = expression.describe(snap(alegria=80), CFG)
b = copy.deepcopy(a); b['primary']['w'] = round(a['primary']['w'] + 0.03, 2)
check(not expression.changed(a, b), 'variación pequeña de intensidad: no se reenvía')
b['primary']['w'] += 0.1
check(expression.changed(a, b), 'variación apreciable: se reenvía')
# 6. ajustes: validación y persistencia
c = config.merge(config.DEFAULTS, {'avatar': {'expression': {'face': 7, 'speed': 0, 'gaze': 'loco', 'enabled': 'sí',
                                                             'states': {'alegre': 1}}}})
w = config.validate(c)
x = c['avatar']['expression']
check((x['face'], x['speed'], x['gaze'], x['enabled'], x['states']['alegre']) == (1.5, 0.25, 'natural', True, True),
      'valores inválidos corregidos', avisos=w)


class FakeAvatar:
    connected, visible = True, True

    def __init__(self):
        self.sent = []

    async def command(self, cmd, timeout=3.0, **kw):
        self.sent.append((cmd, kw))
        return {'ok': True, 'result': {'face': True, 'body': 'laugh'}}


async def core_flow():
    core = service.Core()
    core.emit = lambda e: None
    fake = FakeAvatar()
    core.avatar = fake
    await core.expression_push()
    check(fake.sent and fake.sent[-1][0] == 'emotion', 'al conectar se envía el estado real')
    k = len(fake.sent)
    await core.expression_push(); await core.expression_push()
    check(len(fake.sent) == k, 'sin cambios no se reenvía (sin tráfico ni trabajo extra)')
    r = await service.h_settings_set(core, {'changes': {'avatar': {'expression': {'face': 0.6, 'gaze': 'calmada', 'states': {'aburrida': False}}}}})
    check(fake.sent[-1][1]['face'] == 0.6 and fake.sent[-1][1]['gaze'] == 'calmada', 'cambiar un ajuste se aplica al momento')
    before = core.emotions.snapshot(0)['values']
    log0 = len(core.emotions.log)
    t = await service.h_expression_test(core, {'primary': {'state': 'enfadada', 'w': 1}, 'secondary': {'state': 'cansada', 'w': 0.5}, 'body': True})
    cmd, kw = fake.sent[-1]
    check(cmd == 'emotion-test' and kw['primary']['state'] == 'enfadada' and kw['body'] and t['body'] == 'laugh', 'el simulador manda una prueba temporal')
    check(core.emotions.snapshot(0)['values'] == before and len(core.emotions.log) == log0, 'el simulador no altera el estado emocional real')
    try:
        await service.h_expression_test(core, {'primary': {'state': 'xx'}})
        check(False, 'estado desconocido rechazado')
    except ValueError:
        check(True, 'estado desconocido rechazado')
    fake.connected = False
    await core.expression_push()
    fake.connected = True
    k = len(fake.sent)
    await core.expression_push()
    check(len(fake.sent) == k + 1, 'al reconectar el avatar se reenvía el estado')
    st = await service.h_expression_state(core, {})
    check(st['connected'] and st['now']['gaze'] == 'calmada', 'expression.state refleja los ajustes')
    core.router.shutdown(); core.store.db.close()
    again = config.Settings()
    check(again['avatar']['expression']['face'] == 0.6 and again['avatar']['expression']['states']['aburrida'] is False,
          'ajustes persistentes tras reiniciar')
    check(set(service.HANDLERS) >= {'expression.state', 'expression.test'}, 'órdenes IPC registradas')

asyncio.run(core_flow())
print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
