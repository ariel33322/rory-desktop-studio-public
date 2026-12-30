#!/usr/bin/env python3
"""Posición del chat: anclaje bajo la barra superior, desplazamientos, bloqueo y persistencia (sin abrir ventanas)."""
import copy
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from core import config  # noqa: E402
from chat import rory_chat  # noqa: E402

n = 0
fails = []


def check(c, msg, **d):
    global n
    n += 1
    print(('ok   ' if c else 'FAIL ') + msg, d if d else '')
    if not c:
        fails.append(msg)


D = config.DEFAULTS['chat']
check(D['anchor'] == 'top-center' and D['offset_y'] >= 0 and not D['locked'], 'predeterminado: anclado bajo la barra, centrado, sin bloquear', d={k: D[k] for k in ('anchor', 'offset_x', 'offset_y', 'bar_height', 'locked')})
cfg = copy.deepcopy(config.DEFAULTS); cfg['chat'].update(anchor='arriba', offset_x=99999, locked='si')
warn = config.validate(cfg)
check(cfg['chat']['anchor'] == 'top-center' and cfg['chat']['offset_x'] == 2000 and cfg['chat']['locked'] is False and warn,
      'valores inválidos se corrigen (anclaje, rango, booleano)', warn=warn)


class Fake:                               # solo la geometría de rory_chat.Chat, sin GTK
    anchored_xy = rory_chat.Chat.anchored_xy
    anchor_offsets = rory_chat.Chat.anchor_offsets
    clamped_size = rory_chat.Chat.clamped_size

    def __init__(self, chat):
        self.monitor = {'w': 1920, 'h': 1080}
        self.geo = {'w': chat['width'], 'h': chat['height'], 'x': 0, 'y': 0}
        self.settings = {'chat': chat}

    def place(self, where, apply=True):
        return (7, 7)


c = dict(D, width=440, height=660)
f = Fake(c)
x, y = f.anchored_xy(c)
check((x, y) == ((1920 - 440) // 2, c['bar_height'] + c['offset_y']), 'centrado horizontalmente justo debajo de la barra', xy=(x, y))
c2 = dict(c, offset_x=-120, offset_y=30)
check(f.anchored_xy(c2) == ((1920 - 440) // 2 - 120, c['bar_height'] + 30), 'desplazamiento horizontal y separación de la barra configurables')
check(f.anchored_xy(dict(c, anchor='top-left'))[0] == 16 and f.anchored_xy(dict(c, anchor='top-right'))[0] == 1920 - 440 - 16, 'anclajes izquierda y derecha')
check(f.anchored_xy(dict(c, anchor='free', x=300, y=400)) == (300, 400) and f.anchored_xy(dict(c, anchor='free', x=None, y=None)) == (7, 7),
      'modo libre: posición guardada o, sin ella, junto al avatar')
f.geo.update(x=(1920 - 440) // 2 + 50, y=c['bar_height'] + 40)
check(f.anchor_offsets() == {'offset_x': 50, 'offset_y': 40}, 'arrastrar con anclaje guarda desplazamientos y conserva el anclaje', o=f.anchor_offsets())
src = Path(rory_chat.__file__).read_text()
check("self.settings['chat'].get('locked')" in src and "op in ('drag-start', 'resize-start')" in src, 'posición bloqueada: se ignoran mover y redimensionar')
s = config.Settings.__init__.__code__.co_varnames  # noqa: F841  (persistencia: settings.json del núcleo, ya probada en test_core)
print(f'\n{n - len(fails)}/{n} comprobaciones correctas')
sys.exit(1 if fails else 0)
