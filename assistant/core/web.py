"""Internet de solo lectura para Rory: buscar, leer páginas, traer imágenes, clima y divisas. Sin navegador ni cuentas.

Fuentes abiertas, que admiten este uso sin clave: Wikipedia, DuckDuckGo Instant Answer, los canales RSS de BBC Mundo, DW y NASA,
Openverse y Wikimedia Commons (imágenes con licencia y autor), Open-Meteo y Frankfurter. Con una clave de Tavily (Ajustes → IA) la
búsqueda abarca toda la web; sin ella, no.
Seguridad:
  - Solo http(s) a direcciones públicas, comprobadas DESPUÉS de resolver el nombre y fijadas al conectar: una página no puede
    llevarla a la red de casa. Cada redirección se vuelve a comprobar. Tamaño y tiempo limitados.
  - `leer_pagina` solo abre direcciones que escribió la persona o que salieron en una búsqueda de este mismo mensaje: un texto
    malintencionado no puede sacar datos dentro de una dirección inventada.
  - Las imágenes pasan por attachments.ingest: se decodifican y se vuelven a guardar en esta computadora, sin metadatos.
"""
import http.client
import html
import ipaddress
import json
import re
import socket
import ssl
import time
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from urllib.parse import quote, urlencode, urljoin, urlsplit

from . import attachments, net, secrets
from .hands import flat

AGENT = 'RoryArmidel/1.0 (asistente personal de escritorio)'
PAGE, PICTURE = 2_000_000, 12_000_000
SECONDS = 20                   # por descarga, con sus redirecciones
IMAGES = 4                     # por mensaje
FEEDS = (('BBC Mundo', 'https://feeds.bbci.co.uk/mundo/rss.xml'), ('DW', 'https://rss.dw.com/xml/rss-sp-all'), ('NASA Ciencia', 'https://ciencia.nasa.gov/feed/'))
LINK = re.compile(r'https?://[^\s<>"\'«»]+')


class WebError(Exception):
    pass


def public(host, port):
    """Direcciones públicas de ese nombre. Una sola que no lo sea basta para negarse."""
    try:
        found = list(dict.fromkeys(x[4][0] for x in socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)))
    except (OSError, UnicodeError):
        raise WebError('no encuentro ese sitio, o no hay conexión a internet') from None
    for a in found:
        ip = ipaddress.ip_address(a.split('%')[0])
        ip = getattr(ip, 'ipv4_mapped', None) or ip
        if not ip.is_global or ip.is_multicast:
            raise WebError('esa dirección no es de internet')
    return found


class _Pinned(http.client.HTTPConnection):
    """Conecta con la dirección ya comprobada, sin volver a preguntar por el nombre."""

    def __init__(self, host, port, addresses, secure, timeout):
        super().__init__(host, port, timeout=timeout)
        self.addresses, self.secure = addresses, secure

    def connect(self):
        error = OSError('sin direcciones')
        for a in self.addresses[:3]:
            try:
                s = socket.create_connection((a, self.port), timeout=self.timeout)
            except OSError as e:
                error = e
                continue
            try:
                self.sock = net.tls().wrap_socket(s, server_hostname=self.host) if self.secure else s
                return
            except (OSError, ssl.SSLError):
                s.close()
                raise
        raise error


def fetch(url, cap=PAGE, headers=None, body=None, cancel=None):
    """(datos, tipo, dirección final)."""
    end = time.monotonic() + SECONDS
    for _ in range(5):
        try:
            u = urlsplit(url)
            port = u.port or (443 if u.scheme == 'https' else 80)
        except ValueError:
            raise WebError('dirección no válida') from None
        if u.scheme not in ('http', 'https') or not u.hostname or u.username or port not in (80, 443):
            raise WebError('dirección no válida')
        host = u.hostname.encode('idna').decode() if not u.hostname.isascii() else u.hostname
        c = _Pinned(host, port, public(host, port), u.scheme == 'https', 8)
        path = quote(u.path or '/', safe="/%:@!$&'()*+,;=~-._") + ('?' + quote(u.query, safe="%:@!$&'()*+,;=~-._/?") if u.query else '')
        try:
            c.request('POST' if body is not None else 'GET', path, body=json.dumps(body).encode() if body is not None else None,
                      headers={'User-Agent': AGENT, 'Accept-Language': 'es,en;q=0.6', 'Accept-Encoding': 'identity',
                               **({'Content-Type': 'application/json'} if body is not None else {}), **(headers or {})})
            r = c.getresponse()
            if r.status in (301, 302, 303, 307, 308) and r.getheader('Location'):
                if body is not None or headers:              # una clave no viaja a otro sitio
                    raise WebError('el servicio respondió de forma inesperada')
                url = urljoin(url, r.getheader('Location'))
                continue
            if r.status != 200:
                raise WebError({403: 'ese sitio no permite leerlo así', 404: 'esa página no existe', 429: 'ese sitio pide esperar un rato'}.get(r.status, f'el sitio respondió con el error {r.status}'))
            data = bytearray()
            while block := r.read1(65536):
                data += block
                if len(data) > cap:
                    if cap == PAGE:                          # una página larga: basta con su principio
                        break
                    raise WebError('el archivo es demasiado grande')
                if time.monotonic() > end or cancel is not None and cancel.is_set():
                    raise WebError('tardó demasiado')
            return bytes(data), (r.getheader('Content-Type') or '').lower(), url
        except (OSError, http.client.HTTPException):
            raise WebError('no se pudo conectar con ese sitio') from None
        finally:
            c.close()
    raise WebError('demasiadas redirecciones')


def ask(url, cancel=None, **query):
    try:
        return json.loads(fetch(url + ('?' + urlencode(query) if query else ''), cancel=cancel)[0])
    except ValueError:
        raise WebError('el servicio respondió algo ilegible') from None


class _Text(HTMLParser):
    SKIP = {'script', 'style', 'noscript', 'nav', 'header', 'footer', 'aside', 'form', 'svg', 'template', 'button', 'iframe', 'select'}
    LINE = {'p', 'br', 'div', 'li', 'tr', 'h1', 'h2', 'h3', 'h4', 'h5', 'section', 'article', 'blockquote', 'pre', 'td', 'th'}

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.out, self.title, self.skip, self.in_title = [], '', [], False

    def handle_starttag(self, tag, attrs):
        if tag in self.SKIP:
            self.skip.append(tag)
        elif tag == 'title':
            self.in_title = True
        elif tag in self.LINE:
            self.out.append(' · ' if tag in ('td', 'th') else '\n')

    def handle_endtag(self, tag):
        if tag in self.skip:                                 # etiquetas mal cerradas: se sale hasta esa
            while self.skip.pop() != tag:
                pass
        elif tag == 'title':
            self.in_title = False
        elif tag in self.LINE:
            self.out.append('\n')

    def handle_data(self, data):
        if self.in_title and not self.title:
            self.title = ' '.join(data.split())
        elif not self.skip:
            self.out.append(data)


def plain(markup):
    p = _Text()
    p.feed(markup)
    lines = (' '.join(x.split()).strip(' ·') for x in ''.join(p.out).split('\n'))
    return p.title, '\n'.join(x for x in lines if x)


def bare(s, n=400):
    """Texto suelto de un resumen que puede traer etiquetas."""
    s = ' '.join(html.unescape(re.sub(r'<[^>]+>', ' ', html.unescape(s or ''))).split())
    return s[:n] + ('…' if len(s) > n else '')


def feed(name, url, cancel=None):
    data = fetch(url, cancel=cancel)[0]
    if b'<!DOCTYPE' in data[:2000] or b'<!ENTITY' in data:
        raise WebError('canal no válido')
    try:
        root = ET.fromstring(data)
    except ET.ParseError:
        raise WebError('canal ilegible') from None
    out = []
    for i in root.iter('item'):
        pic = next((e.get('url') for e in i.iter() if e.tag.endswith(('}thumbnail', '}content')) and e.get('url') and e.get('medium') != 'video'), None)
        out.append({'title': bare(i.findtext('title'), 160), 'url': (i.findtext('link') or '').strip(), 'text': bare(i.findtext('description')),
                    'date': ' '.join((i.findtext('pubDate') or '').split()[1:4]), 'from': name, 'image': html.unescape(pic) if pic else None})
    return [x for x in out if x['title'] and x['url'].startswith('http')]


def words(q):
    return [w for w in re.findall(r'\w+', flat(q)) if len(w) > 3 and w not in ('noticias', 'sobre', 'ultimas', 'para', 'esta', 'este', 'como', 'cual', 'mundo', 'internet', 'hoy', 'noticia', 'recientes', 'actualidad', 'actuales', 'titulares', 'importantes', 'principales', 'destacadas', 'internacionales', 'fecha',
                                                                        'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre') and not w.isdigit()]


def news(q, cancel=None):
    rows = []
    for name, url in FEEDS:
        try:
            got = feed(name, url, cancel)[:40]
            if got:
                rows.append(got)
        except WebError:
            pass
    if not rows:
        raise WebError('no se pudieron leer las noticias')
    want = words(q)
    if not want:                                 # las de hoy, de los diarios
        rows = [r for r in rows if r[0]['from'] != 'NASA Ciencia'] or rows
    mixed = [x for i in range(40) for r in rows for x in r[i:i + 1]]
    if want:
        mixed = sorted((x for x in mixed if any(w in flat(x['title'] + ' ' + x['text']) for w in want)),
                       key=lambda x: -sum(w in flat(x['title'] + ' ' + x['text']) for w in want))
    return mixed[:8]


FILLER = re.compile(r'\b(?:qu[ié]n(?:es)?|qui[eé]n(?:es)?|qu[eé]|cu[aá]l(?:es)?|c[oó]mo|cu[aá]ndo|d[oó]nde|por|es|son|fue|era|el|la|los|las|un|una|de|del|en|y|sobre|se)\b', re.I)


def wikipedia(q, lang='es', n=4, cancel=None):
    q = ' '.join(FILLER.sub(' ', q).replace('¿', ' ').replace('?', ' ').split()) or q
    d = ask(f'https://{lang}.wikipedia.org/w/api.php', cancel, action='query', generator='search', gsrsearch=q, gsrlimit=n, prop='extracts|info',
            exintro=1, explaintext=1, exlimit='max', exchars=600, inprop='url', format='json')
    pages = sorted(((d.get('query') or {}).get('pages') or {}).values(), key=lambda p: p.get('index', 99))
    return [{'title': p['title'], 'url': p.get('fullurl') or f"https://{lang}.wikipedia.org/?curid={p['pageid']}", 'text': bare(p.get('extract'), 600), 'from': 'Wikipedia'} for p in pages]


def instant(q, cancel=None):
    d = ask('https://api.duckduckgo.com/', cancel, q=q, format='json', no_html=1, skip_disambig=1)
    text = d.get('Answer') if isinstance(d.get('Answer'), str) else ''
    text = text or d.get('AbstractText') or ''
    return [{'title': d.get('Heading') or q, 'url': d.get('AbstractURL') or 'https://duckduckgo.com/?' + urlencode({'q': q}), 'text': bare(text, 700), 'from': d.get('AbstractSource') or 'DuckDuckGo'}] if text else []


def tavily(q, recent, key, cancel=None):
    try:
        d = json.loads(fetch('https://api.tavily.com/search', headers={'Authorization': 'Bearer ' + key}, cancel=cancel,
                             body={'query': q, 'max_results': 6, 'search_depth': 'basic', 'topic': 'news' if recent else 'general'})[0])
    except ValueError:
        raise WebError('el buscador respondió algo ilegible') from None
    return [{'title': bare(x.get('title'), 160), 'url': x['url'], 'text': bare(x.get('content'), 700), 'date': str(x.get('published_date') or '')[:16], 'from': urlsplit(x['url']).hostname}
            for x in d.get('results') or [] if str(x.get('url', '')).startswith('http')]


SKY = {0: 'despejado', 1: 'casi despejado', 2: 'parcialmente nublado', 3: 'nublado', 45: 'niebla', 48: 'niebla con escarcha', 51: 'llovizna ligera', 53: 'llovizna', 55: 'llovizna intensa',
       61: 'lluvia ligera', 63: 'lluvia', 65: 'lluvia fuerte', 71: 'nevada ligera', 73: 'nevada', 75: 'nevada fuerte', 80: 'chubascos ligeros', 81: 'chubascos', 82: 'chubascos fuertes',
       95: 'tormenta', 96: 'tormenta con granizo', 99: 'tormenta fuerte con granizo'}


class Web:
    """Lo que se consulta durante UN mensaje. `shared` son las imágenes para la persona; `sources`, de dónde salió lo dicho."""

    def __init__(self, cfg, said='', cancel=None):
        self.cfg, self.cancel = cfg, cancel
        self.known = {x.rstrip('.,;:!?)»') for x in LINK.findall(said)}
        self.shared, self.found, self.read, self.tries = [], [], [], 0

    @property
    def sources(self):
        return self.read or self.found[:3]          # si leyó páginas, esas; si no, los primeros resultados

    def source(self, title, url, read=True):
        rows = self.read if read else self.found
        if len(rows) < 6 and all(s['url'] != url for s in rows):
            rows.append({'title': (title or url)[:120], 'url': url[:1000]})

    def buscar_web(self, consulta, tipo='web'):
        q = ' '.join(str(consulta or '').split())[:200]
        if not q:
            raise WebError('indica qué buscar')
        recent = tipo == 'noticias'
        self.tries += 1
        key, found, why = secrets.get('tavily'), [], None
        if key:
            try:
                found = tavily(q, recent, key, self.cancel)
            except WebError as e:
                why = e
        if not found:
            tries = [lambda: news(q, self.cancel)] if recent else [lambda: instant(q, self.cancel), lambda: wikipedia(q, cancel=self.cancel), lambda: news(q, self.cancel)[:3] if words(q) else []]
            for t in tries:
                try:
                    found += t()
                except WebError as e:
                    why = e
            if not found and not recent:
                try:
                    found = wikipedia(q, 'en', cancel=self.cancel)
                except WebError as e:
                    why = e
        if not found:
            if why:
                raise why
            return 'Sin resultados. Prueba con menos palabras.' + ('' if key else ' Solo se consultan Wikipedia, DuckDuckGo y las noticias de BBC Mundo, DW y NASA.')
        self.known |= {x['url'] for x in found}
        for x in found[:3]:
            self.source(x['title'], x['url'], False)
        return '\n\n'.join(f"{i}. {x['title']} ({' · '.join(filter(None, (x['from'], x.get('date'))))})\n{x['url']}\n{x['text']}" for i, x in enumerate(found, 1)) + (
            '\n\nSi la respuesta no está en estos resúmenes, abre con leer_pagina el resultado más prometedor en vez de repetir la búsqueda.' if self.tries > 1 or not key else '')

    def leer_pagina(self, url):
        url = str(url or '').strip()
        if url not in self.known:
            raise WebError('solo puedes abrir direcciones que dio la persona o que salieron en tu búsqueda, copiadas tal cual')
        data, kind, final = fetch(url, cancel=self.cancel)
        if not kind.startswith(('text/', 'application/xhtml', 'application/json', 'application/xml')):
            raise WebError('eso no es una página de texto')
        m = re.search(r'charset=["\']?([\w-]+)', kind) or re.search(rb'charset=["\']?([\w-]+)', data[:3000])
        code = m[1] if m else 'utf-8'
        try:
            text = data.decode(code if isinstance(code, str) else code.decode(), 'replace')
        except LookupError:
            text = data.decode('utf-8', 'replace')
        title, body = plain(text) if 'html' in kind else ('', text)
        if len(body) < 80:
            raise WebError('la página no deja leer su texto')
        self.source(title, final)
        return f'{title}\n{final}\n\n{body}'

    def picture(self, url, name, page='', credit=''):
        data = fetch(url, PICTURE, cancel=self.cancel)[0]
        try:
            item = attachments.ingest(data, name, self.cfg)
        except attachments.AttachmentError as e:
            raise WebError(str(e)) from None
        item.update(page=page[:1000], credit=credit[:160])
        if all(x['sha'] != item['sha'] for x in self.shared):
            self.shared.append(item)
        return item

    def buscar_imagenes(self, consulta, cantidad=2):
        q = ' '.join(str(consulta or '').split())[:120]
        room = IMAGES - len(self.shared)
        if not q:
            raise WebError('indica qué imagen buscar')
        if room <= 0:
            raise WebError('ya hay suficientes imágenes en este mensaje')
        try:
            n = max(1, min(room, int(cantidad or 2)))
        except (TypeError, ValueError):
            n = min(room, 2)
        found, why = [], None
        for look in (self._openverse, self._commons):
            if len(found) < n:
                try:
                    found += look(q)
                except WebError as e:
                    why = e
        got = []
        for x in found[:n + 4]:
            if len(got) == n:
                break
            try:
                item = self.picture(x['image'], x['title'] or q, x['url'], x['credit'])
                got.append(f"- {x['title'] or q} ({x['credit']}, {item['w']}×{item['h']})")
            except WebError as e:
                why = e
        if not got:
            if why and not found:
                raise why
            return 'No encontré imágenes libres de eso. Prueba con el nombre en inglés o más general.'
        return 'Estas imágenes ya se le muestran a la persona junto a tu respuesta (conoces su título, no su contenido):\n' + '\n'.join(got) + '\nNo escribas enlaces ni ![imágenes]. Si vas a contar datos, búscalos antes con buscar_web.'

    def _openverse(self, q):
        d = ask('https://api.openverse.org/v1/images/', self.cancel, q=q, page_size=8, mature='false')
        return [{'title': bare(x.get('title'), 70), 'image': x['url'], 'url': x.get('foreign_landing_url') or x['url'],
                 'credit': f"{bare(x.get('creator'), 60) or 'autor desconocido'}, {str(x.get('license') or '').upper()} {x.get('license_version') or ''}".strip()}
                for x in d.get('results') or [] if x.get('url') and not x.get('unstable__sensitivity')]

    def _commons(self, q):
        d = ask('https://commons.wikimedia.org/w/api.php', self.cancel, action='query', generator='search', gsrsearch=q + ' filetype:bitmap', gsrnamespace=6, gsrlimit=6,
                prop='imageinfo', iiprop='url|mime|extmetadata', iiurlwidth=1280, format='json')
        out = []
        for p in sorted(((d.get('query') or {}).get('pages') or {}).values(), key=lambda p: p.get('index', 99)):
            i = (p.get('imageinfo') or [{}])[0]
            m = i.get('extmetadata') or {}
            if i.get('mime') in ('image/jpeg', 'image/png', 'image/webp'):
                out.append({'title': bare(re.sub(r'^\w+:|\.\w+$', '', p['title']), 70), 'image': i.get('thumburl') or i['url'], 'url': i.get('descriptionurl') or '',
                            'credit': f"{bare((m.get('Artist') or {}).get('value'), 60) or 'autor desconocido'}, {bare((m.get('LicenseShortName') or {}).get('value'), 30)}"})
        return out

    def clima(self, lugar):
        q = str(lugar or '').strip()[:80]
        if not q:
            raise WebError('pregunta de qué ciudad')
        g = (ask('https://geocoding-api.open-meteo.com/v1/search', self.cancel, name=q.split(',')[0], count=1, language='es').get('results') or [None])[0]
        if not g:
            raise WebError('no encuentro ese lugar')
        d = ask('https://api.open-meteo.com/v1/forecast', self.cancel, latitude=g['latitude'], longitude=g['longitude'], timezone='auto', forecast_days=4,
                current='temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m', daily='temperature_2m_max,temperature_2m_min,precipitation_probability_max,weather_code')
        self.source('Open-Meteo', 'https://open-meteo.com/')
        n, y = d['current'], d['daily']
        return (f"{g['name']}, {g.get('admin1', '')}, {g.get('country', '')}. Ahora ({n['time'].replace('T', ' ')}): {n['temperature_2m']} °C, {SKY.get(n['weather_code'], 'cielo variable')}, "
                f"humedad {n['relative_humidity_2m']} %, viento {n['wind_speed_10m']} km/h\n" +
                '\n'.join(f"{t}: de {lo} a {hi} °C, {SKY.get(c, 'cielo variable')}, lluvia {r} %" for t, lo, hi, c, r in
                          zip(y['time'], y['temperature_2m_min'], y['temperature_2m_max'], y['weather_code'], y['precipitation_probability_max'])))

    def divisas(self, de='USD', a='MXN'):
        x, y = (str(v or '').strip().upper() for v in (de, a))
        if not re.fullmatch('[A-Z]{3}', x) or not re.fullmatch('[A-Z]{3}', y) or x == y:
            raise WebError('usa dos códigos de tres letras, como USD y MXN')
        try:
            d = ask('https://api.frankfurter.dev/v1/latest', self.cancel, base=x, symbols=y)
        except WebError:
            raise WebError('no hay dato de esas monedas') from None
        self.source('Frankfurter, con datos del Banco Central Europeo', 'https://frankfurter.dev/')
        return f"1 {x} = {d['rates'][y]} {y}, referencia del Banco Central Europeo del {d['date']} (no es el precio de un banco)"


def finds(seen=(), cancel=None):
    """Curiosidades de hoy con imagen, para que Rory elija una: efemérides e imagen del día de Wikipedia, y ciencia de la NASA."""
    out = []
    try:
        d = ask(time.strftime('https://es.wikipedia.org/api/rest_v1/feed/featured/%Y/%m/%d'), cancel)
        i = d.get('image') or {}
        if (i.get('thumbnail') or {}).get('source'):
            out.append({'title': bare(re.sub(r'^\w+:|\.\w+$', '', i.get('title', '')), 90), 'text': bare((i.get('description') or {}).get('text'), 500), 'url': i.get('file_page', ''),
                        'image': i['thumbnail']['source'], 'credit': f"{bare((i.get('artist') or {}).get('text'), 60)}, {(i.get('license') or {}).get('type', '')}"})
        for x in d.get('onthisday') or []:
            p = next((p for p in x.get('pages') or [] if p.get('thumbnail') and flat(p['titles']['normalized']) in flat(x.get('text') or '')), None)      # la imagen, de quien trata
            if p:
                out.append({'title': f"Un día como hoy{', en ' + str(x['year']) if x.get('year') else ''}: {bare(x.get('text'), 160)}", 'text': bare(p.get('extract'), 500),
                            'url': p['content_urls']['desktop']['page'], 'image': p['thumbnail']['source'], 'credit': 'Wikipedia'})
    except (WebError, KeyError, TypeError, AttributeError):
        pass
    try:
        out += [dict(x, credit='NASA') for x in feed(*FEEDS[2], cancel)[:6]]
    except WebError:
        pass
    return [x for x in out if x['url'] and x['url'] not in seen]
