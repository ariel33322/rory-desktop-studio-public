"""Las manos y los ojos de Rory: encargos sencillos del escritorio, resueltos en esta computadora sin gastar tokens.

Su cerebro (nube o local, lo que elija el usuario en Ajustes → IA) no cambia ni recibe herramientas. Antes de llamarlo se mira
si el mensaje es un encargo de la lista cerrada ACTIONS:
  1. reglas: al instante, sin modelo;
  2. si empieza como un encargo y las reglas no lo entienden, el modelo local lo traduce a esa misma lista;
  3. si no es un encargo, contesta su cerebro como siempre.
Lo ejecuta la orden `escritorio`, incluida en bin/, sin intérprete de órdenes de por medio. Nada borra, instala ni cambia archivos. Cerrar
la terminal, Armidel o una IA se confirma. Lo hecho queda en la conversación, así que su cerebro lo sabe después.
"""
import json
import random
import re
import subprocess
import time
import unicodedata
import uuid
from pathlib import Path

from .providers import Provider, ProviderError

DESK = Path(__file__).resolve().parents[1] / 'bin/escritorio'
TIMEOUT = 45
RISKY = re.compile(r'ghostty|kitty|konsole|alacritty|\bfoot\b|term|claude|codex|antigravity|armidel|hypr|rory')

SITES = {'youtube': 'https://www.youtube.com', 'youtube music': 'https://music.youtube.com', 'gmail': 'https://mail.google.com',
         'correo': 'https://mail.google.com', 'google': 'https://www.google.com', 'google drive': 'https://drive.google.com',
         'netflix': 'https://www.netflix.com', 'twitch': 'https://www.twitch.tv', 'wikipedia': 'https://es.wikipedia.org',
         'github': 'https://github.com', 'google maps': 'https://www.google.com/maps', 'mapas': 'https://www.google.com/maps',
         'spotify': 'https://open.spotify.com', 'chatgpt': 'https://chatgpt.com', 'reddit': 'https://www.reddit.com',
         'whatsapp': 'https://web.whatsapp.com', 'facebook': 'https://www.facebook.com', 'instagram': 'https://www.instagram.com'}
APPS = {'archivos': 'dolphin', 'mis archivos': 'dolphin', 'explorador de archivos': 'dolphin', 'terminal': 'ghostty', 'consola': 'ghostty',
        'reproductor de musica': 'elisa'}
WHERE = {'youtube': 'youtube', 'google': 'web', 'internet': 'web', 'la web': 'web', 'wikipedia': 'wikipedia', 'google maps': 'mapas',
         'maps': 'mapas', 'el mapa': 'mapas', 'mapas': 'mapas', 'imagenes': 'imagenes', 'google imagenes': 'imagenes'}


def flat(text):
    """Minúsculas sin acentos, con la misma longitud: lo hallado aquí se recorta del texto original."""
    return ''.join((unicodedata.normalize('NFD', c)[0].lower() or c)[0] for c in text)


def desk(*args):
    """(salió bien, lo que dijo)."""
    try:
        r = subprocess.run([str(DESK), *args], capture_output=True, text=True, timeout=TIMEOUT, stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired) as e:
        return False, 'No encuentro la orden del escritorio' if isinstance(e, OSError) else 'Tardó demasiado'
    return r.returncode == 0, (r.stdout or r.stderr).strip()[:400]


# ── entender ──────────────────────────────────────────────────────────────
HEAD = re.compile(r'^(?:(?:oye|hey|hola|ok|okey|rory|por favor|porfa|porfavor|(?:me )?(?:puedes|podrias)|quiero que|necesito que|ahora|ya|y|a ver)\b[\s,.!¡¿]*)+')
TAIL = re.compile(r'[\s,]*(?:\b(?:por favor|por fa|porfa|porfavor|gracias|rory)\b[\s,.!?]*)*$')
VERB = (r'(?:abre|abreme|abrir|inicia|iniciar|lanza|lanzar|cierra|cierrame|cerrar|quita|quitale|quitar|busca|buscame|buscar|googlea|googlear|'
        r'pon|ponme|ponle|poner|ponerme|ponerle|reproduce|reproducir|toca|tocar|'
        r'pausa|pausar|deten|detener|parar|sigue|seguir|continua|continuar|reanuda|reanudar|siguiente|anterior|'
        r'cambia|cambiale|cambiame|cambiar|pasa|pasale|pasar|salta|saltar|regresa|regresar|vuelve|volver|'
        r'sube|subele|subir|subirle|baja|bajale|bajar|bajarle|silencia|silenciar|mutea|mutear|desmutea|desmutear|'
        r'(?:abre|abrir|cierra|cerrar|quita|quitar|pon|poner|sube|subir|baja|bajar|para|parar|deten|detener|apaga|apagar|busca|buscar|reproduce|reproducir|aumenta|aumentar|pausa|pausar|cambia|cambiar|salta|saltar|pasa|pasar)(?:lo|la|le|melo|mela)|'
        r'apaga|apagar|aumenta|aumentar|activa|activar|muestrame|mostrarme|ensename|ensenarme|enfoca|enfocar|ve a|ir a|echa|echame|echar|escuchar)')
SPLIT = re.compile(r'\s*(?:,|\by\b|\bluego\b|\bdespues\b)\s+(?:luego\s+|despues\s+)?(?=' + VERB + r'\b)')
START = re.compile(r'^' + VERB + r'\b')
ART = r'(?:el |la |los |las |un |una |mi |mis |a )?'
MUS = r'(?:musica|cancion(?:es)?|rola|videos?|disco|album|playlist)'

UP, DOWN = r'(?:sube|subele|subelo|subela|subirle|subirlo|subirla|aumenta|aumentalo|aumentale|aumentarlo|aumentarle)', r'(?:baja|bajale|bajalo|bajala|bajarle|bajarlo|bajarla)'
SET = rf'(?:{UP}|{DOWN}|subir|bajar|aumentar|pon|ponlo|ponla|ponle|ponme|poner|ponerlo|ponerla|ponerle|ponerme|cambia|cambialo|cambiar|cambiarlo|deja|dejalo|dejar|dejarlo)'
WHAT = r'(?: ?(?:a |de )?(?:el |al |la |del )?(?P<w>volumen|brillo|musica|sonido|audio|pantalla))?'
TOP = r'(?:maximo|tope|todo|todo volumen|full|cien)'


def level(m):
    """«súbelo al 100 %», «sube el volumen al máximo». Sin decir qué, el que se ajustó por última vez (o el volumen)."""
    if m['w2']:
        return (m['w2'], m['n'] or ('100' if m['top'] else '0'))
    what = {None: 'eso', 'brillo': 'brillo', 'pantalla': 'brillo'}.get(m['w'], 'volumen')
    return (what, m['n'] or ('100' if m['top'] else '0'))


RULES = [(re.compile(p), f) for p, f in [
    (rf'(?:{SET}{WHAT} ?|(?P<w2>volumen|brillo) )(?:al |a |en |hasta (?:el )?)?(?:(?P<n>\d{{1,3}})(?: ?%| por ciento)?|(?P<top>{TOP})|(?P<low>minimo|cero))(?: volumen)?', level),
    (rf'(?P<u>{UP})|{DOWN}|(?P<m>mas (?:fuerte|alto))|mas (?:bajo|bajito|quedito)', lambda m: ('eso', '+10' if m['u'] or m['m'] else '-10')),
    (r'(?:(?:sube|subele|subirle|aumenta|aumentale)(?: (?:el |al )?volumen| (?:la |a la )?musica)?|(?:subir|aumentar) (?:(?:el |al )?volumen|(?:la |a la )?musica))(?: (?:un poco|tantito|mas))?', lambda m: ('volumen', '+10')),
    (r'(?:(?:baja|bajale|bajarle)(?: (?:el |al )?volumen| (?:la |a la )?musica)?|bajar (?:(?:el |al )?volumen|(?:la |a la )?musica))(?: (?:un poco|tantito|mas))?', lambda m: ('volumen', '-10')),
    (r'(sube|subele|subir|subirle|baja|bajale|bajar|bajarle) (?:el |al )?(volumen|brillo) (?:un |en )?(\d{1,3})(?: ?%| por ciento)?', lambda m: (m[2], ('+' if m[1][0] == 's' else '-') + m[3])),
    (r'(?:(?:pon|poner|sube|subir|baja|bajar|cambia|cambiar)(?:me|le)? )?(?:el )?(volumen|brillo) (?:al |a |en )(\d{1,3})(?: ?%| por ciento)?', lambda m: (m[1], m[2])),
    (r'(sube|subir|baja|bajar)(?:le)? (?:el |al )brillo(?: (?:un poco|tantito|mas))?', lambda m: ('brillo', '+15' if m[1][0] == 's' else '-15')),
    (r'(?:silencia|silenciar|mutea|mutear)(?: (?:el volumen|el sonido|la computadora|todo))?|(?:quita|quitar) el (?:sonido|volumen)', lambda m: ('volumen', 'mudo')),
    (r'(?:(?:activa|activar) el sonido|(?:quita|quitar) el silencio|desmutea|desmutear)', lambda m: ('volumen', 'sonido')),
    (rf'(?:pausa|pausala|pausalo|pausar|pausarla|pausarlo|(?:pon|ponle|poner|ponerle) pausa)(?: (?:a )?(?:la |el |esta |este )?(?:{MUS}|video))?', lambda m: ('musica', 'pausa')),
    (rf'(?:para|parar|deten|detener|quita|quitar|apaga|apagar) (?:la |el |esta |este |esa |ese )?(?:{MUS})', lambda m: ('musica', 'para')),
    (rf'(?:sigue|seguir|continua|continuar|reanuda|reanudar|(?:dale|darle|pon|ponle|poner|ponerle) play)(?: (?:con )?(?:la |el |esta |este )?(?:{MUS}|video))?', lambda m: ('musica', 'play')),
    (r'(?:(?:el |la )?siguiente(?: cancion)?|(?:pon|ponme|poner|ponerme|pasa a|pasar a|pasa al|pasar al) (?:(?:el |la )?(?:siguiente|que sigue)|que sigue)(?: (?:cancion|video))?|(?:cambia|cambiale|cambiar|cambiarle|pasa|pasale|pasar|pasarle|salta|saltar)(?: de| la| el| esta| este| a la| al)? (?:cancion|video|rola|musica|tema)|pasale)(?: en youtube)?', lambda m: ('musica', 'siguiente')),
    (r'(?:(?:pon|ponme|poner|ponerme|pasa a|pasar a|pasa al|pasar al) )?(?:el |la )?(?:siguiente|que sigue) (?:video|cancion|rola|musica|tema)(?: en youtube)?', lambda m: ('musica', 'siguiente')),
    (r'(?:(?:pon|ponme|poner|ponerme|reproduce|reproducir) )?otr[oa] (?:video|cancion|rola|musica|tema)(?: en youtube)?|(?:pon|ponme|poner|ponerme) algo (?:diferente|distinto|mas)(?: en youtube)?', lambda m: ('musica', 'siguiente')),
    (r'(?:(?:pon|ponme|poner|ponerme|regresa|regresar|vuelve|volver)(?: a| al)? )?(?:(?:el |la )?(?:(?:cancion|video|rola) )?anterior|(?:el |la )?anterior (?:cancion|video|rola))(?: en youtube)?', lambda m: ('musica', 'anterior')),
    (r'(?:cierra|cierrame|cerrar|quita|quitame|quitar) (?:(?:la |esa |esta |tu )?pestana(?: de(?:l)? (?:youtube|video))?(?: que abriste)?|youtube)|(?:cierra|cierrame|cerrar) (?:el|ese|este) video', lambda m: ('soltar', 'youtube')),
    (r'(?:que (?:ventanas|programas|aplicaciones|apps) (?:hay|tengo|estan|tienes)(?: \w+)*|que (?:tengo|hay) abierto(?: \w+)*)', lambda m: ('ventanas', '')),
    (r'(?:que (?:cancion|musica|rola) (?:es (?:esta|esa)|suena|esta sonando|estoy (?:oyendo|escuchando))|que (?:esta sonando|suena)|como se llama (?:esta|esa) (?:cancion|rola))', lambda m: ('sonando', '')),
    (r'(?:cierra|cierrame|cerrar|quita|quitar) (?:la ventana(?: activa| actual)?|esta ventana|esa ventana|esto)', lambda m: ('cerrar-activa', '')),
]]
OPEN = re.compile(r'(?:abre|abreme|abrir|inicia|iniciar|lanza|lanzar)(?: (?:el|la) (?:programa|aplicacion|app)| la pagina(?: web)?)?(?: de)? ' + ART + r'(?P<q>.+)')
CLOSE = re.compile(r'(?:cierra|cierrame|cerrar) ' + ART + r'(?:(?:programa|ventanas?|aplicacion|app) (?:de |del )?)?(?P<q>.+)')
GO = re.compile(r'(?:ve a|ir a|cambia a|cambiar a|enfoca|enfocar|muestrame|mostrarme|ensename|ensenarme) ' + ART + r'(?:ventana (?:de |del )?)?(?P<q>.+)')
FIND = re.compile(r'(?:busca|buscame|buscar|googlea|googlear)(?: en (?P<a>' + '|'.join(sorted(WHERE, key=len, reverse=True)) + r'))? (?P<q>.+?)(?: en (?P<b>' + '|'.join(sorted(WHERE, key=len, reverse=True)) + r'))?')
PLAY = re.compile(rf'(?:pon|ponme|poner|ponerme|reproduce|reproducir|toca|tocar|echa|echame|echar|escuchar) (?:(?:algo de |un poco de )?(?:la |una |un |el |otra |otro )?{MUS}(?: de| del)?|algo de|otr[oa] de) (?P<q>.+)'
                  rf'|(?:reproduce|reproducir|toca|tocar) (?P<r>.+)'
                  rf'|(?:quiero|quisiera) (?:ver|escuchar|oir) (?:una |un |el |la |otra |otro )?{MUS} (?:de|del) (?P<s>.+)')
SWAP = re.compile(r'(?:cambia|cambiale|cambiame|cambiar|cambiarle|cambiarme) (?:de |a |el |la |este |esta |ese |esa )*(?P<w>video|cancion|rola|musica) (?:por|a) (?P<q>.+)')
TUBE = re.compile(r'(?:(?:pon|ponme|poner|ponerme|reproduce|reproducir|toca|tocar)|(?:quiero|quisiera) (?:ver|escuchar|oir)) (?P<q>.+) en youtube')
KIND = re.compile(rf'(?:(?:algo|un[oa]?|el|la|los|las) )?(?:{MUS} )?(?:de|del) |(?:un[oa]?|el|la) {MUS} ')
OTHER = re.compile(r'(?:cambia|cambiame|cambiar|salta|saltate|saltar|pasa|pasame|pasar|quita|quitar)l[oa]|(?:cambia|cambiar|salta|saltar|pasa|pasar)(?:me|te)l[oa]|(?:y )?otr[oa]|(?:el|la) (?:siguiente|que sigue)')
DISLIKE = re.compile(r'(?:ya )?(?:(?:est[ea]|es[ea])(?: (?:cancion|video|rola|musica))? )?(?:no me gust[ao]|me aburrio)(?: (?:est[ea]|es[ea]))?(?: (?:cancion|video|rola|musica))?[\s,.;]+(?:y |mejor )*(?=' + VERB + r'\b)')
SAME_TAB = re.compile(r'[\s,]*(?:pero )?(?:en (?:la misma|una sola|esa misma|esta misma|la) pestana(?: de youtube)?|sin abrir (?:otra|mas|nuevas?) pestanas?)$')
YOUTUBE_TAB = re.compile(r'(?:la |esa |esta |tu )?(?:pestana(?: de(?:l)? (?:youtube|video))?|youtube|(?:el |ese |este )?video)')
SOMETHING = re.compile(rf'(?:pon|ponme|poner|ponerme|reproduce|reproducir|toca|tocar|echa|echame|echar) (?:algo de |un poco de |una |la )?{MUS}')
# «…en youtube usando brave» dice dónde, no qué. Con sitio, se abre a la vista; sin sitio, suena sin ventana.
PLACE = re.compile(r'[\s,]*\b(?:(?:en|usando|con|desde|por) (?:el |mi )?(?:youtube|brave|firefox|navegador|internet))$')
CHOOSE = re.compile(r'(?:(?:algo|una|la|lo|el) )?(?:de |a |que )*(?:(?:tu|tus) (?:preferencia|preferidas?|favoritas?|gusto|gustos|eleccion|agrado)|(?:tu|te) (?:quieras|gustes?|gusta|gusten|prefieras|elijas|escojas)|quieras|gustes|sea|cualquiera)(?: cancion)?')
# Lo que elige cuando le dejan elegir: noche, historias antiguas y música intensa, como dice su perfil.
FAVOURITES = ('Caifanes La célula que explota', 'Nightwish Ghost Love Score', 'Evanescence Bring Me to Life', 'Within Temptation Ice Queen',
              'Santa Sabina Azul casi morado', 'The Cure Lullaby', 'Lacuna Coil Heavens a Lie', 'Epica Cry for the Moon', 'Héroes del Silencio Entre dos tierras')
IT = re.compile(r'(?:cierra|cerrar|quita|quitar|para|parar|apaga|apagar|deten|detener|pausa|pausar)(?:me)?(?:lo|la)(?: ya)?|detenlo|detenla')
NOT_WEB = re.compile(r'\b(archivos?|carpetas?|documentos?|mi (?:pc|computadora|disco)|razon|motivo|manera|forma)\b|~/|/home/|\b[\w-]+\.(?:py|js|qml|json|txt|md|sh|lua|csv|log|conf)\b')
YES = re.compile(r'(?:si|claro|dale|hazlo|adelante|confirmo|ciérrala|cierrala|cierralo|si,? (?:cierrala|cierralo|hazlo|dale|por favor|claro))')


def touchy(msgs):
    """¿Podría el cerebro creer que hizo algo? El mensaje suena a encargo, o sus manos actuaron hace poco."""
    return bool(msgs) and (bool(START.match(flat(Hands.trim(msgs[-1]['content'] or ''))))
                           or any((m.get('meta') or {}).get('provider_id') == 'manos' for m in msgs[-7:]))


CLAIM = re.compile(r'(?m)^\W*(?:abierto en el navegador|suena:|en pausa[.:]|cerrad[oa]\b[.:]|volumen al|brillo al)', re.I)
CORRECTION = '(Corrección de mis manos: en realidad no hice nada en la computadora. Pídemelo otra vez.)'


class Hands:
    def __init__(self, settings, engine, log, run=desk):
        self.settings, self.engine, self.log, self.run = settings, engine, log, run
        self.waiting = {}              # conv → (hasta cuándo, acciones por confirmar)
        self.dial = {}                 # conv → volumen o brillo, el último que ajustó: para «súbelo»
        self.last = {}                 # conv → (cuándo, cómo se quita lo último que hizo): para «ciérralo»
        self.tickets = {}              # planes ya enseñados a otra aplicación (Armidel, nivel 1)

    def on(self):
        return self.settings['hands']['enabled'] and DESK.is_file()

    def plan(self, text, conv=None, cancel=None, model=True):
        """Acciones [(verbo, valor)] si el mensaje es un encargo; [] si es conversación."""
        if not self.on() or not text or len(text) > 240 or '\n' in text.strip():
            return []
        until, pending = self.waiting.pop(conv, (0, []))
        said = self.trim(text)
        if pending and until > time.monotonic() and YES.fullmatch(flat(said)):
            return [(*pending[0][:2], 'sí'), *pending[1:]]
        if not said:
            return []
        skip = DISLIKE.match(flat(said))
        said = said[skip.end():] if skip else said
        both = re.fullmatch(r'(?:abre|abreme|abrir) youtube y (?:pon|ponme|poner|ponerme|reproduce|reproducir) (.+?)(?: en youtube)?', flat(said))
        if both:
            said = f'pon {said[both.start(1):both.end(1)]} en youtube'
        when, undo = self.last.get(conv, (0, None))
        recent = bool(undo and time.monotonic() - when < 1800)
        if recent and IT.fullmatch(flat(said)):
            return [undo]
        if recent and undo in (('musica', 'para'), ('soltar', 'youtube')) and OTHER.fullmatch(flat(said)):
            return [('musica', 'siguiente')]
        parts, low, at = [], flat(said), 0
        for m in SPLIT.finditer(low):
            parts.append(said[at:m.start()])
            at = m.end()
        parts.append(said[at:])
        found = [self.rule(p.strip(' ,.!¡¿?'), in_youtube=(recent and undo == ('soltar', 'youtube'))) for p in parts] if len(parts) <= 3 else [None]
        if all(found):
            return [(self.dial.get(conv, 'volumen') if a[0] == 'eso' else a[0], *a[1:]) for a in found]
        if model and self.settings['hands']['model'] and START.match(low):
            try:
                return self.ask(said, cancel)
            except Exception as e:  # noqa: BLE001  (sin modelo local, contesta su cerebro)
                self.log('manos: el modelo local no pudo ayudar:', e)
        return []

    @staticmethod
    def trim(text):
        text = text.strip(' \t"¡!¿?.')
        head = HEAD.match(flat(text))
        text = text[head.end():] if head else text
        return text[:TAIL.search(flat(text)).start()].strip(' ,.!¡¿?')

    def rule(self, text, in_youtube=False):
        text = re.sub(r'^mejor |(?<=^pon) mejor(?= )|(?<=^poner) mejor(?= )', '', text, flags=re.I)
        low = flat(text)
        same_tab = SAME_TAB.search(low)
        if same_tab:
            text = text[:same_tab.start()].strip(' ,')
            low = flat(text)
            if not PLACE.search(low) and re.match(r'(?:pon|ponme|poner|ponerme|reproduce|reproducir|toca|tocar) ', low) and not re.match(r'(?:pon|ponme|poner|ponerme|reproduce|reproducir) otr[oa]$', low):
                text += ' en YouTube'
                low = flat(text)
        if re.fullmatch(r'(?:pon|ponme|poner|ponerme|reproduce|reproducir) otr[oa](?: en youtube)?', low):
            return ('musica', 'siguiente')
        for pattern, make in RULES:
            m = pattern.fullmatch(low)
            if m:
                return make(m)
        m = FIND.fullmatch(low)
        if m and not NOT_WEB.search(low):
            return ('buscar', WHERE.get(m['a'] or m['b'] or '', 'web') + ' ' + text[m.start('q'):m.end('q')])
        if SOMETHING.fullmatch(low):
            return ('musica', 'play')
        where = PLACE.search(low)
        if where and SOMETHING.fullmatch(low[:where.start()]):
            return self.song(self.pick(), True)
        m = SWAP.fullmatch(low) or TUBE.fullmatch(low)
        if m:
            q = text[m.start('q'):m.end('q')]
            kind = KIND.match(flat(q))
            return self.song(q[kind.end():] if kind else q, bool(same_tab) or m.re is TUBE or m['w'] == 'video' or in_youtube)
        m = PLAY.fullmatch(low)
        if m:
            k = next(k for k in 'qrs' if m[k])
            seen = bool(same_tab) or bool(re.search(r'\bvideos?\b', low[:m.start(k)])) or (in_youtube and bool(re.match(r'(?:pon|ponme|poner|ponerme) otr[oa] de ', low)))
            return self.song(text[m.start(k):m.end(k)], seen)       # un video es para verlo
        for pattern, verb in ((OPEN, 'abrir'), (CLOSE, 'cerrar'), (GO, 'ir')):
            m = pattern.fullmatch(low)
            if m:
                return self.target(verb, text[m.start('q'):m.end('q')])
        return None

    @staticmethod
    def pick():
        return random.choice(FAVOURITES)

    def song(self, text, seen=False):
        while m := PLACE.search(flat(text)):
            text, seen = text[:m.start()], True
        if not text or CHOOSE.fullmatch(flat(text)):
            text = self.pick()
        return ('ver' if seen else 'poner', text)

    def target(self, verb, name):
        """Solo programas instalados, ventanas abiertas o páginas conocidas: «abre tu corazón» no es un encargo."""
        low = flat(name).strip(' .,')
        if low in ('navegador', 'internet', 'navegador web'):
            low = subprocess.run(['xdg-settings', 'get', 'default-web-browser'], capture_output=True, text=True, timeout=5).stdout.strip().removesuffix('.desktop') or low
        low = APPS.get(low, low)
        if verb == 'abrir' and re.fullmatch(r'(?:https?://)?(?:[a-z0-9-]+\.)+[a-z]{2,}(?:/[\w./?=&%+-]*)?', low):
            return (verb, low if low.startswith('http') else 'https://' + low)
        if len(low) > 40 or not re.fullmatch(r'[\w .+-]+', low) or low.startswith('-'):
            return None
        if self.run('existe', low)[0]:
            return (verb, low)
        if verb == 'abrir' and low in SITES:
            return (verb, SITES[low])
        if verb != 'abrir' and low in {flat(x) for x in self.run('ventanas')[1].split('\n')}:
            return (verb, low)
        return None

    # ── modelo local: solo traduce a la lista; no ve la conversación ni la memoria ──
    NAMES = {'abrir': None, 'cerrar': None, 'ir': None, 'buscar': None, 'buscar_youtube': None, 'poner_musica': None,
             'pausar': ('musica', 'pausa'), 'continuar': ('musica', 'play'), 'siguiente': ('musica', 'siguiente'), 'anterior': ('musica', 'anterior'),
             'subir_volumen': ('volumen', '+10'), 'bajar_volumen': ('volumen', '-10'), 'silenciar': ('volumen', 'mudo'),
             'subir_brillo': ('brillo', '+15'), 'bajar_brillo': ('brillo', '-15'), 'ventanas': ('ventanas', ''), 'sonando': ('sonando', '')}
    PROMPT = '''Conviertes lo que pide una persona en acciones de su computadora. Devuelve solo JSON.
Acciones: abrir (programa o página), cerrar (programa), ir (cambiar a una ventana), buscar (texto en internet), buscar_youtube, poner_musica (canción, artista o género), pausar, continuar, siguiente, anterior, subir_volumen, bajar_volumen, silenciar, subir_brillo, bajar_brillo, ventanas (qué hay abierto), sonando (qué suena).
"valor" copia palabras de la persona, o queda vacío. Si solo conversa, pregunta u ordena otra cosa: {"acciones":[]}
"échame un rock de los ochenta" → {"acciones":[{"accion":"poner_musica","valor":"rock de los ochenta"}]}
"está muy fuerte eso" → {"acciones":[{"accion":"bajar_volumen","valor":""}]}
"pon atención a lo que digo" → {"acciones":[]}
"quita esa ventana de elisa" → {"acciones":[{"accion":"cerrar","valor":"elisa"}]}
"cierra elisa y ábreme el correo" → {"acciones":[{"accion":"cerrar","valor":"elisa"},{"accion":"abrir","valor":"correo"}]}'''
    SCHEMA = {'type': 'object', 'additionalProperties': False, 'required': ['acciones'], 'properties': {'acciones': {
        'type': 'array', 'maxItems': 3, 'items': {'type': 'object', 'additionalProperties': False, 'required': ['accion', 'valor'],
                                                  'properties': {'accion': {'enum': list(NAMES)}, 'valor': {'type': 'string', 'maxLength': 80}}}}}}

    def ask(self, text, cancel=None):
        t0 = time.monotonic()
        self.engine.ensure(cancel)
        self.engine.busy(True)
        try:
            r = self.engine._post('/v1/chat/completions', {
                'messages': [{'role': 'system', 'content': self.PROMPT}, {'role': 'user', 'content': f'"{text}" →'}],
                'temperature': 0, 'max_tokens': 140, 'cache_prompt': True, 'chat_template_kwargs': {'enable_thinking': False},
                'response_format': {'type': 'json_schema', 'json_schema': {'name': 'acciones', 'schema': self.SCHEMA}}}, 30)
        finally:
            self.engine.busy(False)
            self.engine.primed = False          # el motor es de una sola conversación: su cerebro local restaura la suya
        out = self.check(json.loads(r['choices'][0]['message']['content'])['acciones'], text)
        self.log(f'manos: el modelo local entendió {[a for a, _ in out]} en {round((time.monotonic() - t0) * 1000)} ms')
        return out

    def check(self, actions, text):
        """Lo que dice el modelo no se cree sin más: el valor tiene que salir de lo que escribió la persona. Si algo falla, no se hace nada."""
        said, out = set(re.findall(r'\w+', flat(text))), []
        for a in actions:
            name, value = a['accion'], a['valor'].strip()
            fixed = self.NAMES[name]
            if fixed:
                if name.startswith(('subir_', 'bajar_')):      # el modelo no da cifras: se toman de lo escrito
                    low = flat(text)
                    n = re.search(r'\b(?:al?|en|hasta) (\d{1,3})\b', low)
                    top = re.search(rf'\b(?:al?|hasta el) (?:{TOP}|(minimo|cero))\b', low)
                    fixed = (fixed[0], n[1] if n else ('0' if top[1] else '100') if top else fixed[1])
                out.append(fixed)
                continue
            words = re.findall(r'\w+', flat(value))
            if not words or not set(words) <= said:
                return []
            if name in ('abrir', 'cerrar', 'ir'):
                if name == 'cerrar' and YOUTUBE_TAB.fullmatch(flat(value)):
                    out.append(('soltar', 'youtube'))
                    continue
                got = self.target(name, re.sub(r'^(?:el|la|los|las|un|una|mi) ', '', value, flags=re.I))
                if not got:
                    return []
                out.append(got)
            elif name == 'poner_musica':
                out.append(self.song(value, bool(PLACE.search(flat(text)) or re.search(r'\bvideos?\b', flat(text)))))
            else:
                if NOT_WEB.search(flat(text)):
                    return []
                out.append(('buscar', ('youtube ' if name == 'buscar_youtube' else 'web ') + value))
        return out

    # ── lo que pide su cerebro ────────────────────────────────────────────
    PLAIN = {'pausa': ('musica', 'pausa'), 'seguir': ('musica', 'play'), 'siguiente': ('musica', 'siguiente'), 'anterior': ('musica', 'anterior'),
             'callar': ('musica', 'para'), 'cerrar_youtube': ('soltar', 'youtube'), 'ventanas': ('ventanas', ''), 'sonando': ('sonando', '')}

    def wish(self, order):
        """«youtube: Caifanes Afuera» → acción de la lista, o None. Mismas comprobaciones que un encargo directo, y ninguna dirección web suelta."""
        verb, _, value = order.partition(':')
        verb, value = flat(verb).strip(), value.strip(' "«»')
        if verb in self.PLAIN:
            return self.PLAIN[verb]
        if verb in ('volumen', 'brillo'):
            m = re.fullmatch(r'([+-]?\d{1,3}) ?%?', value)
            return (verb, m[1]) if m else None
        if verb in ('abrir', 'cerrar', 'ir'):
            if verb == 'cerrar' and YOUTUBE_TAB.fullmatch(flat(value)):
                return ('soltar', 'youtube')
            return None if re.search(r'[/.]', value) else self.target(verb, value)
        if verb in ('buscar', 'imagenes') and value:
            return ('buscar', ('imagenes ' if verb == 'imagenes' else 'web ') + value)
        if verb in ('youtube', 'musica'):
            return ('ver' if verb == 'youtube' else 'poner', value or self.pick())
        return None

    def grant(self, orders, said, conv, ask=False):
        """Hace lo que pidió su cerebro y cuenta el resultado real. ask: enseñarlo y esperar un «sí» (nivel 1 de Armidel)."""
        out, actions = [], []
        for order in orders:
            action = self.wish(order)
            if action:
                actions.append(action)
            else:
                out.append(f'No supe hacer «{order}».')
        if ask and actions:
            self.waiting[conv] = (time.monotonic() + 300, actions)
            return ' '.join([*out, '¿Lo hago? (' + ', '.join(' '.join(self.order(a)) for a in actions) + ') Dime «sí».'])
        self.log('manos: su cerebro pidió', [a for a, *_ in actions])
        return ' '.join([*out, *self.do(actions, conv, said=said)])

    # ── hacer ─────────────────────────────────────────────────────────────
    @staticmethod
    def order(action):
        """Los argumentos exactos de `escritorio`."""
        verb, value = action[:2]
        if verb == 'buscar':
            return ['buscar', *value.split(' ', 1)]
        return {'poner': ['musica', 'poner', value], 'ver': ['musica', 'ver', value], 'soltar': ['musica', 'cerrar' if value == 'youtube' else 'pausa'], 'sonando': ['musica', 'que'], 'ventanas': ['ventanas'],
                'cerrar-activa': ['cerrar-activa', *([value] if value else [])]}.get(verb, [verb, value])

    def do(self, actions, conv=None, cancel=None, said=None):
        """Ejecuta en orden y va contando lo que pasó, con su voz. Se detiene en el primer fallo."""
        for i, action in enumerate(actions):
            if cancel is not None and cancel.is_set():
                return
            verb, value = action[:2]
            if verb == 'cerrar-activa' and not value:
                value = self.run('activa')[1]
                action = (verb, value, *action[2:])
            if verb.startswith('cerrar') and len(action) < 3 and (RISKY.search(flat(value)) or said is not None and flat(value) not in flat(said)):
                self.waiting[conv] = (time.monotonic() + 60, [action, *actions[i + 1:]])
                yield f'Ahí puede haber trabajo en marcha: «{value}». ¿La cierro de todos modos? Dime «sí» y lo hago.'
                return
            ok, out = self.run(*self.order(action))
            self.log('manos:', verb, 'bien' if ok else 'falló')
            yield self.tell(verb, value, ok, out)
            if not ok:
                return
            if verb in ('volumen', 'brillo'):
                self.dial[conv] = verb
            undo = {'poner': ('musica', 'para'), 'ver': ('soltar', 'youtube'), 'abrir': ('soltar', '') if '://' in value else ('cerrar', value)}.get(verb)
            if undo or verb in ('soltar', 'cerrar', 'cerrar-activa') or action[:2] == ('musica', 'para'):
                self.last[conv] = (time.monotonic(), undo)
            elif verb == 'musica' and value in ('siguiente', 'anterior', 'play') and conv in self.last and self.last[conv][1] in (('musica', 'para'), ('soltar', 'youtube')):
                self.last[conv] = (time.monotonic(), self.last[conv][1])

    @staticmethod
    def tell(verb, value, ok, out):
        first = out.split('\n')[0].rstrip('.')
        name = re.sub(r'^https?://(?:www\.)?', '', value).split('/')[0] if verb == 'abrir' else value
        if not ok:
            if verb == 'musica' and value == 'play':
                return 'No hay nada en pausa. Dime qué te pongo: un artista, una canción o un género.'
            return random.choice(['No se dejó: {}.', 'Esta vez no pude: {}.', 'Hasta una gata tropieza: {}.']).format(first[:1].lower() + first[1:])
        if verb == 'ventanas':
            names = [x for x in out.split('\n') if x]
            return f'Veo {len(names)} programas abiertos: ' + ', '.join(names) + '.' if len(names) > 1 else f'Solo veo {names[0]}.' if names else 'No veo nada abierto. Qué calma.'
        if verb == 'sonando':
            return first + '.'
        if verb == 'poner':
            return first + '. Suena sin ventana; dime «quita la música» y se calla.'
        if verb == 'ver':
            return first + '.'
        if verb == 'soltar' and value == 'youtube':
            return first + '.'
        if verb == 'soltar':
            return 'Lo puse en pausa. La pestaña no puedo cerrarla sin cerrar todo el navegador; esa te toca a ti.'
        if verb == 'buscar':
            return random.choice(['Ahí lo tienes, en el navegador: «{}».', 'Ya busqué «{}». Está en tu navegador.']).format(value.split(' ', 1)[1])
        if verb.startswith('cerrar'):
            return first + '.' if first.startswith('No hay') else random.choice(['Cerré {}.', '{}: fuera de mi vista.', 'Listo, adiós a {}.']).format(name)
        if verb == 'abrir':
            return first + '.' if 'todavía no' in first else random.choice(['Listo, ahí tienes {}.', 'Abrí {}. De nada.', '{} a tus órdenes. Por hoy.']).format(name)
        if verb in ('volumen', 'brillo'):
            return first + '.'
        if verb == 'musica' and first.startswith(('Ahora: ', 'Volví')):
            return first + '.'
        if verb == 'musica':
            return {'pausa': 'En pausa.', 'para': 'Silencio, por fin.', 'play': 'Sigue sonando.', 'siguiente': 'La siguiente.', 'anterior': 'La anterior, otra vez.'}[value]
        return random.choice(['Hecho.', 'Listo.'])

    # ── para otras aplicaciones ───────────────────────────────────────────
    def preview(self, text, conv=None):
        """Lo que haría con ese texto, sin hacerlo. El vale garantiza que después se hace exactamente eso."""
        actions = self.plan(text, conv)
        self.tickets = {k: v for k, v in self.tickets.items() if v[0] > time.monotonic()}
        key = uuid.uuid4().hex
        if actions:
            self.tickets[key] = (time.monotonic() + 900, text.strip(), actions)
        return {'orders': [['escritorio', *self.order(a)] for a in actions], 'ticket': key if actions else ''}

    def redeem(self, key, text):
        until, said, actions = self.tickets.pop(key, (0, '', []))
        if until < time.monotonic() or said != text.strip():
            raise ValueError('ese permiso ya no vale; vuelve a pedirlo')
        return actions


class HandsProvider(Provider):
    """Hace el encargo y lo cuenta, en lugar de una respuesta del cerebro. Así la voz, el avatar y el historial funcionan igual."""
    id, label = 'manos', 'Rory'

    def __init__(self, hands, actions, conv, kind):
        super().__init__(hands.settings)
        self.hands, self.actions, self.conv, self.kind = hands, actions, conv, kind

    def stream(self, messages, model, temperature, max_tokens, cancel):
        for i, said in enumerate(self.hands.do(self.actions, self.conv, cancel)):
            yield 'text', (' ' if i else '') + said
        if cancel.is_set():
            raise ProviderError('cancelled', 'cancelado')
