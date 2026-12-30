#!/usr/bin/env python3
"""Manos y ojos de Rory: qué es un encargo y qué es conversación, qué se ejecuta y que su cerebro no interviene. No toca el escritorio.
Con --modelo comprueba además las frases que necesitan el modelo local real."""
import json
import os
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TMP = Path(tempfile.mkdtemp(prefix='rory-manos-'))
os.environ.update(RORY_HOME=str(TMP / 'home'), RORY_AVATAR_SOCK=str(TMP / 'no.sock'), RORY_SECRETS_BACKEND='file',
                  RORY_RUNTIME=tempfile.mkdtemp(prefix='rm-', dir=os.environ.get('XDG_RUNTIME_DIR')))
sys.path.insert(0, str(ROOT))
(TMP / 'home/config').mkdir(parents=True)
(TMP / 'home/config/settings.json').write_text(json.dumps({'ai': {'simulate': True, 'local': {'threads': 4}}, 'chat': {'shortcut': ''}}))
from core import config, engine, hands, paths  # noqa: E402

bad = []


def check(name, cond, detail=''):
    print(('  ok   ' if cond else '  FALLA ') + name + ('' if cond else f' — {detail}'), flush=True)
    if not cond:
        bad.append(name)


APPS = {'dolphin', 'firefox', 'elisa', 'brave', 'ghostty', 'vlc'}
did = []


def fake(*a):
    did.append(a)
    if a[0] == 'existe':
        return a[1] in APPS, a[1]
    if a[0] == 'ventanas':
        return True, 'brave-browser\ncom.mitchellh.ghostty'
    if a[0] == 'activa':
        return True, 'com.mitchellh.ghostty'
    if a[:2] == ('musica', 'poner'):
        return True, 'Suena: ' + a[2]
    return True, 'Hecho'


paths.ensure()
cfg = config.Settings()
h = hands.Hands(cfg, None, lambda *a: None, fake)
ORDERS = {
    'abre dolphin': [('abrir', 'dolphin')], 'Rory, ¿puedes abrir Firefox, por favor?': [('abrir', 'firefox')], 'abre youtube': [('abrir', 'https://www.youtube.com')],
    'abre la página de github.com': [('abrir', 'https://github.com')], 'ábreme los archivos': [('abrir', 'dolphin')],
    'cierra dolphin y pon música de Caifanes': [('cerrar', 'dolphin'), ('poner', 'Caifanes')], 'cierra esta ventana': [('cerrar-activa', '')],
    'busca cuánto mide la Torre Eiffel': [('buscar', 'web cuánto mide la Torre Eiffel')], 'busca en youtube gatitos': [('buscar', 'youtube gatitos')],
    'búscame recetas de mole en YouTube': [('buscar', 'youtube recetas de mole')], 'pon música': [('musica', 'play')], 'pausa la música': [('musica', 'pausa')],
    'quita la música': [('musica', 'para')], 'siguiente canción': [('musica', 'siguiente')], 'pon la que sigue': [('musica', 'siguiente')],
    **{s: [('musica', 'siguiente')] for s in ('siguiente vídeo', 'cambia el video', 'cambia la música', 'pon otra canción', 'pon otro video en YouTube', 'el siguiente', 'pasa al siguiente',
                                              '¿puedes cambiar de video?', '¿podrías poner otra canción?', '¿puedes pasar a la siguiente?')},
    **{s: [('ver', 'Caifanes')] for s in ('pon Caifanes en youtube', 'ponme un video de Caifanes', 'abre youtube y pon Caifanes', 'quiero ver un video de Caifanes', 'cambia el video por uno de Caifanes',
                                          'mejor pon videos de Caifanes en youtube', 'pon un video de Caifanes en la misma pestaña', '¿me puedes poner Caifanes en YouTube?',
                                          'pon otro video de Caifanes', 'cambia el video por uno de Caifanes en la misma pestaña', 'pon Caifanes sin abrir otra pestaña', 'quiero ver Caifanes en YouTube')},
    **{s: [('musica', 'siguiente')] for s in ('otra canción', 'pon algo diferente', 'no me gusta, pon otra', 'no me gusta esta canción, cambia de canción', 'esta canción no me gusta, pon otra')},
    'cambia esta canción por Afuera de Caifanes': [('poner', 'Afuera de Caifanes')], 'cierra la pestaña de youtube': [('soltar', 'youtube')], 'cierra youtube': [('soltar', 'youtube')],
    '¿puedes cerrar la pestaña que abriste?': [('soltar', 'youtube')], 'regresa al video anterior': [('musica', 'anterior')], 'vuelve al video anterior': [('musica', 'anterior')],
    '¿puedes regresar al video anterior?': [('musica', 'anterior')], 'el anterior': [('musica', 'anterior')], '¿podrías pausar la música?': [('musica', 'pausa')],
    '¿puedes subir el volumen?': [('volumen', '+10')], '¿puedes bajar el brillo?': [('brillo', '-15')], '¿puedes silenciar?': [('volumen', 'mudo')],
    'busca gatitos en youtube sin abrir otra pestaña': [('buscar', 'youtube gatitos')],
    'pon la canción Afuera de Caifanes': [('poner', 'Afuera de Caifanes')], 'reproduce Soda Stereo': [('poner', 'Soda Stereo')], '¿puedes reproducir Soda Stereo?': [('poner', 'Soda Stereo')],
    'sube el volumen': [('volumen', '+10')], 'bájale': [('volumen', '-10')], 'volumen al 30': [('volumen', '30')], 'pon el volumen al 45%': [('volumen', '45')],
    'baja el volumen un 20': [('volumen', '-20')], 'pon el brillo a 70': [('brillo', '70')], 'sube el brillo': [('brillo', '+15')], 'silencia': [('volumen', 'mudo')],
    '¿qué tengo abierto?': [('ventanas', '')], '¿Qué canción es esta?': [('sonando', '')], 've a firefox': [('ir', 'firefox')]}
for q, want in ORDERS.items():
    check('encargo: ' + q, (got := h.plan(q, model=False)) == want, got)
for q in ('hola Rory', '¿cómo estás?', 'abre tu corazón conmigo', 'cierra los ojos', 'busca mis archivos de la tesis', 'busca una razón para vivir', 'pon atención', 'para mañana necesito un plan',
          '¿cómo abro un archivo en python?', 'borra mis archivos', 'instala firefox', 'abre dolphin; rm -rf ~', 'abre $(reboot)', 'sí', '', 'abre dolphin y borra todo', 'abre --help', 'x' * 300):
    check('conversación: ' + q[:40], (got := h.plan(q, model=False)) == [], got)

for q, want in {'sube el volumen al maximo por fa': ('volumen', '100'), 'subelo al 100%': ('volumen', '100'), 'ponlo al 40': ('volumen', '40'), 'baja el volumen al mínimo': ('volumen', '0'), 'súbele a 80': ('volumen', '80'),
                'volumen al máximo': ('volumen', '100'), 'brillo al máximo': ('brillo', '100'), 'súbelo': ('volumen', '+10'), 'más fuerte': ('volumen', '+10'), 'más bajo': ('volumen', '-10'), 'sube la música a 70': ('volumen', '70'), 'pon el volumen a todo': ('volumen', '100')}.items():
    check('ajuste: ' + q, (got := h.plan(q, 11, model=False)) == [want], got)
' '.join(h.do(h.plan('sube el brillo', 11), 11))
check('«súbelo» sigue con el brillo', h.plan('súbelo al 90', 11, model=False) == [('brillo', '90')] and h.plan('bájalo', 11, model=False) == [('brillo', '-10')])
check('cifra que el modelo no da', h.check([{'accion': 'subir_volumen', 'valor': ''}], 'quiero que suene al 85') == [('volumen', '85')] and h.check([{'accion': 'subir_volumen', 'valor': ''}], 'que retumbe al máximo') == [('volumen', '100')])
check('aviso al cerebro', hands.touchy([{'content': 'ciérralo ya'}]) and hands.touchy([{'content': 'Listo', 'meta': {'provider_id': 'manos'}}, {'content': 'no lo veo'}]) and not hands.touchy([{'content': 'hola, ¿cómo estás?'}]))
check('afirmación falsa se corrige', hands.CLAIM.search('Abierto en el navegador: meme de gato.') and hands.CLAIM.search('Volumen al 40 %.') and not hands.CLAIM.search('He abierto mi corazón, y suena raro.'))
check('órdenes de su cerebro', [h.wish(x) for x in ('imagenes: meme de gato', 'abrir: dolphin', 'abrir: spotify', 'abrir: evil.com/x', 'borrar: todo', 'volumen: 200x', 'callar', 'abrir: --help')] ==
      [('buscar', 'imagenes meme de gato'), ('abrir', 'dolphin'), ('abrir', 'https://open.spotify.com'), None, None, None, ('musica', 'para'), None])
did.clear()
check('cerrar algo que no se nombró se confirma', '¿La cierro' in h.grant(['cerrar: dolphin'], 'quita eso', 12) and not [a for a in did if a[0] == 'cerrar'])
got = h.plan('hola puedes poner una cancion de tu preferencia en youtube usando brave', 7, model=False)
check('elige ella y a la vista', got[0][0] == 'ver' and got[0][1] in hands.FAVOURITES, got)
check('sin sitio, sin ventana', h.plan('pon una canción que te guste', model=False)[0][0] == 'poner' and h.plan('pon la que quieras', model=False) == [])
check('el sitio no es parte del título', (got := h.plan('pon la canción Afuera de Caifanes en YouTube', model=False)) == [('ver', 'Afuera de Caifanes')], got)
check('«ciérralo» sin nada antes es conversación', h.plan('ok, ciérralo por fa', 7, model=False) == [])
for first, undo in (('pon música de Caifanes', ('musica', 'para')), ('abre dolphin', ('cerrar', 'dolphin')), ('reproduce Afuera en youtube', ('soltar', 'youtube'))):
    ' '.join(h.do(h.plan(first, 7, model=False), 7))
    check('«ciérralo» tras: ' + first, h.plan('ok, cierralo por fa', 7, model=False) == [undo] and h.plan('ciérralo', 8, model=False) == [])
' '.join(h.do([('ver', 'x')], 9))
check('«cámbiala» solo tras poner algo', h.plan('cámbiala', 9, model=False) == [('musica', 'siguiente')] and h.plan('cámbiala', 10, model=False) == [] and h.plan('no me gusta', 9, model=False) == [])
check('«no me gusta, cámbialo» tras poner algo', h.plan('no me gusta, cámbialo', 9, model=False) == [('musica', 'siguiente')] and h.plan('este video no me gustó, cámbialo', 9, model=False) == [('musica', 'siguiente')])
check('continuidad en la misma pestaña de YouTube', h.plan('cambia esta canción por Soda Stereo', 9, model=False) == [('ver', 'Soda Stereo')] and h.plan('pon otra de Soda Stereo', 9, model=False) == [('ver', 'Soda Stereo')])
check('cerrar YouTube desde cerebro o modelo', h.wish('cerrar: youtube') == ('soltar', 'youtube') and h.wish('cerrar_youtube') == ('soltar', 'youtube') and h.check([{'accion': 'cerrar', 'valor': 'pestaña de youtube'}], 'cierra esa pestaña de youtube') == [('soltar', 'youtube')])
check('modelo respeta video sin decir youtube', h.check([{'accion': 'poner_musica', 'valor': 'gatitos'}], 'ponme un video de gatitos') == [('ver', 'gatitos')])
' '.join(h.do(h.plan('ciérralo', 7), 7))
check('no se cierra dos veces', h.plan('ciérralo', 7, model=False) == [])
did.clear()

out = ' '.join(h.do(h.plan('cierra esta ventana', 1), 1))
check('cerrar la terminal se confirma', '¿La cierro' in out and not any(a[0].startswith('cerrar') for a in did), out)
check('«sí» en otra conversación no vale', h.plan('sí', 2, model=False) == [])
did.clear()
' '.join(h.do(h.plan('sí', 1), 1))
check('«sí» cierra justo la que se vio', did == [('cerrar-activa', 'com.mitchellh.ghostty')], did)
check('«sí» no vale dos veces', h.plan('sí', 1, model=False) == [])
' '.join(h.do(h.plan('cierra ghostty', 1), 1))
check('otra cosa cancela la confirmación', h.plan('no, déjala', 1, model=False) == [] and h.plan('sí', 1, model=False) == [])

for acts, text, want in (([('abrir', 'firefox')], 'quiero ver firefox', [('abrir', 'firefox')]), ([('abrir', 'vlc')], 'abre algo', []), ([('poner_musica', 'rock')], 'sube mi ánimo', []),
                         ([('abrir', 'corazon')], 'abre tu corazon', []), ([('subir_volumen', '')], 'más fuerte', [('volumen', '+10')]), ([('buscar', 'mis archivos')], 'busca mis archivos', [])):
    check(f'lo que dice el modelo se comprueba: {text}', h.check([{'accion': a, 'valor': v} for a, v in acts], text) == want)
p = h.preview('abre dolphin')
check('vista previa', p['orders'] == [['escritorio', 'abrir', 'dolphin']] and p['ticket'])
for key, text, name in ((p['ticket'], 'abre firefox', 'el vale no sirve para otro texto'), (p['ticket'], 'abre dolphin', 'el vale se gasta')):
    try:
        h.redeem(key, text)
        check(name, False)
    except ValueError:
        check(name, True)
cfg.patch({'hands': {'enabled': False}})
check('se pueden apagar', h.plan('abre dolphin') == [])
cfg.patch({'hands': {'enabled': True}})

if '--modelo' in sys.argv:
    eng = engine.LlamaEngine(cfg, print)
    real = hands.Hands(cfg, eng, print, fake)
    try:
        for q, want in {'pon algo tranquilo para estudiar': 'poner', 'bájale tantito a eso': 'volumen', 'ponme un video de gatitos en youtube': 'ver', 'quita esa ventana de firefox': 'cerrar', 'abre tu corazón conmigo': '',
                        'pon tu mejor cara': '', 'cierra los ojos y descansa': '', 'sube mi ánimo': ''}.items():
            t = time.monotonic()
            got = real.plan(q)
            check(f'modelo: {q} ({time.monotonic() - t:.1f} s)', [a for a, _ in got] == ([want] if want else []), got)
    finally:
        eng.shutdown()

# núcleo entero, con cerebro simulado y un `escritorio` falso
desk = TMP / 'escritorio'
desk.write_text(f'#!/bin/sh\necho "$*" >> {TMP}/hecho\n[ "$1" = existe ] && [ "$2" != dolphin ] && exit 1\necho Hecho\n')
desk.chmod(0o755)
core = subprocess.Popen([sys.executable, '-c', f'from pathlib import Path\nfrom core import hands, service\nhands.DESK = Path({str(desk)!r})\nservice.main()'], cwd=ROOT, stdout=open(TMP / 'log', 'w'), stderr=subprocess.STDOUT)
try:
    for _ in range(100):
        if paths.CORE_SOCK.exists():
            break
        time.sleep(.1)
    s = socket.socket(socket.AF_UNIX)
    s.settimeout(30)
    s.connect(str(paths.CORE_SOCK))
    f = s.makefile()

    def send(d):
        s.sendall((json.dumps(d) + '\n').encode())

    def talk(text, **k):
        send(dict(cmd='chat.send', id=9, text=text, **k))
        want = None
        while True:
            m = json.loads(f.readline())
            if m.get('id') == 9 and 'ok' in m:
                if not m['ok']:
                    return m
                want = m['result']['msg']
            if m.get('ev') == 'msg.done' and m['msg']['id'] == want:
                return m['msg']

    def done():
        t = (TMP / 'hecho').read_text().split('\n') if (TMP / 'hecho').exists() else []
        return [x for x in t if x and not x.startswith('existe')]
    send(dict(cmd='subscribe', id=1))
    m = talk('abre dolphin')
    cid = m['conv_id']
    check('núcleo: lo hacen las manos', m['status'] == 'ok' and m['meta']['provider_id'] == 'manos' and m['meta']['via'] == 'local' and done() == ['abrir dolphin'], (m, done()))
    m = talk('hola, ¿cómo estás?', conv=cid)
    check('núcleo: la conversación sigue siendo de su cerebro', m['meta']['provider_id'] == 'mock' and len(done()) == 1, m)
    m = talk('abre dolphin', conv=cid, hands=False)
    check('núcleo: sin manos si no se permiten', m['meta']['provider_id'] == 'mock' and len(done()) == 1, m)
    send(dict(cmd='hands.plan', id=5, text='sube el volumen'))
    while (r := json.loads(f.readline())).get('id') != 5:
        pass
    check('núcleo: planear no hace nada', r['result']['orders'] == [['escritorio', 'volumen', '+10']] and len(done()) == 1, r)
    m = talk('mira [[hacer:volumen: 35|youtube: Caifanes Afuera|abrir: https://malo.example/x]]', conv=cid)
    check('núcleo: su cerebro lo pide y las manos lo hacen', done()[1:] == ['volumen 35', 'musica ver Caifanes Afuera'] and 'No supe hacer «abrir: https' in m['content'] and '<rory>' not in m['content'], (done(), m['content']))
    m = talk('mira [[hacer:volumen: 35]]', conv=cid, hands=False)
    check('núcleo: ni su cerebro, si no se permiten', len(done()) == 3, done())
    (TMP / 'hecho').write_text('abrir dolphin\n')
    m = talk('sube el volumen', conv=cid, hands_ticket=r['result']['ticket'])
    check('núcleo: el vale hace lo enseñado', done()[1:] == ['volumen +10'], done())
    check('núcleo: vale usado, rechazado', talk('sube el volumen', conv=cid, hands_ticket=r['result']['ticket']).get('ok') is False)
finally:
    core.terminate()
    core.wait(10)
print('PASA' if not bad else f'FALLAN {len(bad)}: {bad}')
sys.exit(bool(bad))
