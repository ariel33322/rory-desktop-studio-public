"""ElevenLabs como proveedor de síntesis opcional (fase 6). Solo HTTP de la biblioteca estándar (core.net).

- Streaming con marcas de tiempo: POST /v1/text-to-speech/{voice_id}/stream/with-timestamps, PCM 24 kHz. El audio
  empieza a sonar con el primer fragmento y las marcas por carácter alimentan los visemas del avatar.
- Sin reintentos automáticos: un fallo de red o de cuota pasa al respaldo local (modo automático) o se informa
  (modo online). Tras un fallo de red hay una pausa antes de volver a intentarlo.
- Una petición a la vez (el plan gratuito limita la concurrencia). La frase siguiente se descarga mientras suena la
  actual, porque la descarga es más rápida que la reproducción.
- Presupuesto local de créditos por período y por día, comprobado ANTES de cada petición. Coste por carácter según
  el modelo; si la API informa `model_rates.character_cost_multiplier`, se usa ese.
- La clave sale del almacén de Rory (core.secrets, proveedor «elevenlabs»): nunca se registra ni se devuelve.

Documentación consultada el 2026-12-02: elevenlabs.io/docs (api-reference/text-to-speech/stream-with-timestamps,
models, models/list, voices/search, user/subscription/get, eleven-api/resources/errors) y elevenlabs.io/pricing/api.
"""
import asyncio
import base64
import bisect
import hashlib
import http.client
import json
import re
import threading
import time
import unicodedata
from collections import OrderedDict
from urllib.parse import quote, urlencode

from core import net, paths, secrets
from .audio import rms, visemes

BASE = 'https://api.elevenlabs.io'
RATE = 24000
FORMAT = 'pcm_24000'          # PCM a 44,1 kHz exige plan Pro; 24 kHz no figura como restringido
# Créditos por carácter. Precio público: 0,08 USD/1000 car. (v4, v3, Multilingual v2) y 0,04 (v4 Turbo,
# v3 Conversational, Flash/Turbo v2.5). El plan gratuito da 10 000 caracteres de los primeros o 20 000 de los
# segundos con 10 000 créditos: 1 y 0,5 créditos por carácter.
COST = {'eleven_v4': 1.0, 'eleven_v3': 1.0, 'eleven_multilingual_v2': 1.0,
        'eleven_v4_turbo': 0.5, 'eleven_v3_conversational': 0.5, 'eleven_flash_v2_5': 0.5, 'eleven_turbo_v2_5': 0.5}
TAGS = {'eleven_v4', 'eleven_v4_turbo', 'eleven_v3', 'eleven_v3_conversational'}   # admiten etiquetas [laughs]…
NO_LANGUAGE_CODE = {'eleven_multilingual_v2'}      # language_code «no admitido en multilingual_v2»
PREFERRED = ('eleven_v4_turbo', 'eleven_v4', 'eleven_v3', 'eleven_flash_v2_5', 'eleven_multilingual_v2')
LABELS = {
    'eleven_v4_turbo': 'Eleven v4 Turbo · muy expresiva, tiempo real · 0,5 créd./car.',
    'eleven_v4': 'Eleven v4 · la más expresiva · 1 créd./car.',
    'eleven_v3': 'Eleven v3 · expresiva (generación anterior) · 1 créd./car.',
    'eleven_v3_conversational': 'Eleven v3 Conversational · 0,5 créd./car.',
    'eleven_multilingual_v2': 'Multilingual v2 · estable · 1 créd./car.',
    'eleven_flash_v2_5': 'Flash v2.5 · la más rápida, menos expresiva · 0,5 créd./car.',
}
COOLDOWN = 90                 # s sin intentar ElevenLabs tras un fallo de red (modo automático)


class ElError(Exception):
    """kind: no_key | budget | auth | permission | credits | voice | rate | network | timeout | server |
    bad_request | cancelled"""
    def __init__(self, kind, message):
        super().__init__(message)
        self.kind = kind


def key():
    return secrets.get('elevenlabs')


def _detail(text):
    """Mensaje breve de un error de ElevenLabs: {"detail": {"code", "message"}} o lista de validación."""
    try:
        d = json.loads(text).get('detail')
    except (ValueError, AttributeError):
        return text[:160]
    if isinstance(d, dict):
        code = d.get('code') or d.get('status') or ''
        return f"{code}: {d.get('message', '')}"[:200]
    if isinstance(d, list) and d:
        return '; '.join(str(x.get('msg', x)) for x in d[:2])[:200]
    return str(d)[:160]


FRIENDLY = {
    'auth': 'La clave de ElevenLabs no es válida o ha caducado',
    'permission': 'La clave de ElevenLabs no tiene permiso para esta operación',
    'credits': 'No quedan créditos de ElevenLabs',
    'voice': 'ElevenLabs no encuentra esa voz o no permite usarla con esta clave',
    'rate': 'ElevenLabs está limitando las peticiones (demasiadas a la vez)',
    'network': 'Sin conexión con ElevenLabs',
    'timeout': 'ElevenLabs no respondió a tiempo',
    'server': 'ElevenLabs tiene un problema temporal',
    'bad_request': 'ElevenLabs rechazó la petición',
}


def _wrap(e):
    """NetError → ElError con un motivo claro (sin la clave: net nunca registra cabeceras)."""
    msg = secrets.redact(str(e))
    status = getattr(e, 'status', None)
    kind = {401: 'auth', 402: 'credits', 404: 'voice', 429: 'rate'}.get(status)
    if status == 403:
        kind = 'voice' if 'voice_access' in msg else 'permission'
    if 'insufficient_credits' in msg or 'quota_exceeded' in msg:
        kind = 'credits'
    if kind is None:
        kind = {'network': 'network', 'timeout': 'timeout', 'server': 'server', 'cancelled': 'cancelled'}.get(
            getattr(e, 'kind', ''), 'bad_request')
    return ElError(kind, f"{FRIENDLY.get(kind, 'Error de ElevenLabs')} ({msg})" if kind != 'cancelled' else 'cancelado')


def _open(method, path, body=None, timeout=15, query=None):
    k = key()
    if not k:
        raise ElError('no_key', 'Falta la clave de ElevenLabs (Ajustes → Voz)')
    url = BASE + path + ('?' + urlencode(query) if query else '')
    try:
        return net.Stream(method, url, headers={'xi-api-key': k, 'Accept': '*/*'}, body=body, timeout=timeout,
                          error_detail=lambda text: _detail(text.replace(k, '[clave oculta]')))
    except net.NetError as e:
        raise _wrap(e) from None


def _get(path, query=None):
    s = _open('GET', path, query=query)
    try:
        return s.json()
    except (ValueError, OSError) as e:
        raise ElError('network', f'Respuesta incompleta de ElevenLabs ({type(e).__name__})') from None


# ── consultas (sin coste de créditos) ────────────────────────────────────────
def subscription():
    d = _get('/v1/user/subscription')
    keep = ('tier', 'status', 'character_count', 'character_limit', 'next_character_count_reset_unix',
            'character_refresh_period')
    return {k: d.get(k) for k in keep}


def models():
    out = []
    for m in _get('/v1/models'):
        if not m.get('can_do_text_to_speech'):
            continue
        langs = {x.get('language_id') for x in m.get('languages') or []}
        rates = m.get('model_rates') or {}
        out.append({'id': m.get('model_id'), 'name': m.get('name'), 'spanish': 'es' in langs or not langs,
                    'style': bool(m.get('can_use_style')), 'speaker_boost': bool(m.get('can_use_speaker_boost')),
                    'max_chars': m.get('maximum_text_length_per_request'),
                    'multiplier': rates.get('character_cost_multiplier'), 'alpha': bool(m.get('requires_alpha_access'))})
    return out


def voices(limit_pages=5):
    out, token = [], None
    for _ in range(limit_pages):
        q = {'page_size': 100, 'include_total_count': 'false'}
        if token:
            q['next_page_token'] = token
        d = _get('/v2/voices', q)
        for v in d.get('voices') or []:
            out.append({'id': v.get('voice_id'), 'name': v.get('name'), 'category': v.get('category')})
        token = d.get('next_page_token')
        if not d.get('has_more') or not token:
            break
    return out


# ── coste y presupuesto ──────────────────────────────────────────────────────
def rate(model, catalog=None):
    for m in catalog or ():
        if m.get('id') == model and m.get('multiplier'):
            return COST.get(model, 1.0) * float(m['multiplier']) if model in COST else float(m['multiplier'])
    return COST.get(model, 1.0)


def estimate(text, model, catalog=None):
    return round(len(text) * rate(model, catalog), 1)


class Ledger:
    """Consumo estimado, guardado en ~/.local/state/rory-assistant/elevenlabs-usage.json (sin texto ni audio)."""
    def __init__(self, path=None):
        self.path = path or (paths.STATE / 'elevenlabs-usage.json')
        self.lock = threading.Lock()
        self.data = self._load()

    def _load(self):
        try:
            return json.loads(self.path.read_text())
        except (OSError, ValueError):
            return {}

    def _save(self):
        tmp = self.path.with_suffix('.tmp')
        tmp.write_text(json.dumps(self.data))
        tmp.replace(self.path)

    def _roll(self, reset_unix=None):
        """Período = fecha de renovación que informa ElevenLabs (o el mes, si aún no se consultó)."""
        now, month, cur = time.time(), time.strftime('%Y-%m'), self.data.get('period')
        if reset_unix and reset_unix <= now:
            reset_unix = None
        fresh = (not cur or (cur.isdigit() and int(cur) <= now)
                 or (not cur.isdigit() and not reset_unix and cur != month))
        if fresh:
            self.data = {'period': str(reset_unix) if reset_unix else month, 'credits': 0.0, 'chars': 0,
                         'requests': 0, 'days': self.data.get('days', {}), 'models': {}}
        elif reset_unix and cur != str(reset_unix):
            self.data['period'] = str(reset_unix)
        for k, v in (('credits', 0.0), ('chars', 0), ('requests', 0), ('days', {}), ('models', {})):
            self.data.setdefault(k, v)
        week = time.strftime('%Y-%m-%d', time.localtime(now - 7 * 86400))
        self.data['days'] = {d: v for d, v in self.data['days'].items() if d >= week}
        return time.strftime('%Y-%m-%d')

    def used(self, reset_unix=None):
        with self.lock:
            today = self._roll(reset_unix)
            return self.data.get('credits', 0.0), self.data['days'].get(today, 0.0)

    def check(self, credits, cfg, reset_unix=None):
        period, day = self.used(reset_unix)
        if period + credits > cfg['el_budget_period']:
            raise ElError('budget', f"Límite de créditos del período alcanzado ({period:.0f} de "
                                    f"{cfg['el_budget_period']}; Ajustes → Voz)")
        if day + credits > cfg['el_budget_day']:
            raise ElError('budget', f"Límite diario de créditos alcanzado ({day:.0f} de {cfg['el_budget_day']})")

    def charge(self, chars, credits, model, reset_unix=None):
        with self.lock:
            today = self._roll(reset_unix)
            d = self.data
            d['credits'] = round(d.get('credits', 0.0) + credits, 1)
            d['chars'] = d.get('chars', 0) + chars
            d['requests'] = d.get('requests', 0) + 1
            d['days'][today] = round(d['days'].get(today, 0.0) + credits, 1)
            d['models'][model] = d['models'].get(model, 0) + chars
            self._save()


# ── texto que se envía ───────────────────────────────────────────────────────
LAUGH = re.compile(r'\b(?:ja|je|ji){2,}\b[!.]*', re.I)


def prepare(text, model, tags=True, tone=''):
    """Texto hablado: sin acotaciones del modelo de lenguaje; con etiquetas de interpretación solo si el modelo las
    admite y el usuario las quiere. Las etiquetas válidas las pone Rory (lista cerrada), nunca el LLM."""
    text = re.sub(r'\[[^\]\n]{0,60}\]', ' ', text)            # cualquier [acotación] del LLM
    text = re.sub(r'\*[^*\n]{1,60}\*', ' ', text)              # *se ríe* y similares
    text = re.sub(r'\{[^{}\n]{0,200}\}', ' ', text)            # restos de JSON
    text = ' '.join(text.split()).strip()
    if not re.search(r'\w', text):
        return ''
    if tags and model in TAGS:
        text = LAUGH.sub('[laughs]', text)
        if tone:
            text = f'[{tone}] {text}'
    return text


# ── streaming con marcas de tiempo ───────────────────────────────────────────
class Parser:
    """Objetos JSON consecutivos del flujo, admita la API líneas JSON, SSE («data: …») o un arreglo JSON."""
    def __init__(self):
        self.buf = ''
        self.dec = json.JSONDecoder()

    def feed(self, data):
        self.buf += data.decode('utf-8', 'replace') if isinstance(data, bytes) else data
        out = []
        while True:
            s = self.buf.lstrip(' \t\r\n,[]')
            if s.startswith('data:'):
                s = s[5:].lstrip()
            if s.startswith(('event:', ':')):
                nl = s.find('\n')
                if nl < 0:
                    self.buf = s
                    return out
                self.buf = s[nl + 1:]
                continue
            try:
                obj, end = self.dec.raw_decode(s)
            except ValueError:
                self.buf = s
                return out
            self.buf = s[end:]
            if isinstance(obj, dict):
                out.append(obj)


def _plain(ch):
    c = unicodedata.normalize('NFKD', ch.lower())
    c = ''.join(x for x in c if not unicodedata.combining(x))
    if c == 'y':
        return 'i'
    if c == 'v':
        return 'b'
    if c == 'j':                     # jota española: no es la semivocal /j/ de los fonemas de Piper
        return 'x'
    if c.isalpha():
        return c
    return ' '


class Aligner:
    """Marcas por carácter → [(fonema aproximado, muestras)] en el formato de los visemas de Piper.

    La documentación no dice si las marcas de cada fragmento son relativas al fragmento o al inicio: si un
    fragmento empieza antes de donde acabó el anterior, se toma como relativo y se desplaza por el audio recibido."""
    def __init__(self, rate=RATE):
        self.rate = rate
        self.audio_s = 0.0
        self.last_end = 0.0
        self.phonemes = []
        self.cursor = 0.0            # fin (s) del último fonema añadido

    def add(self, alignment, chunk_samples):
        if alignment:
            chars = alignment.get('characters') or []
            starts = alignment.get('character_start_times_seconds') or []
            ends = alignment.get('character_end_times_seconds') or []
            offset = self.audio_s if starts and starts[0] + 0.02 < self.last_end and self.audio_s > 0 else 0.0
            r = self.rate
            for ch, a, b in zip(chars, starts, ends):
                a, b = a + offset, b + offset
                if a > self.cursor + 0.005:
                    self.phonemes.append((' ', int(a * r) - int(self.cursor * r)))
                    self.cursor = a
                if b > self.cursor:
                    self.phonemes.append((_plain(ch), int(b * r) - int(self.cursor * r)))
                    self.cursor = b
                self.last_end = max(self.last_end, b)
        self.audio_s += chunk_samples / self.rate


class Engine:
    """Estado compartido del proveedor: catálogos, saldo, presupuesto, pausa tras fallos y caché de pruebas."""
    def __init__(self):
        self.ledger = Ledger()
        self.lock = threading.Lock()          # una petición de síntesis a la vez
        self.catalog = []                     # modelos de la cuenta (tras «Actualizar»)
        self.voice_list = []
        self.account = None                   # última suscripción leída
        self.checked = 0.0
        self.cooldown_until = 0.0
        self.blocked = None                   # motivo que exige actuar al usuario (clave, créditos, voz…)
        self.blocked_sig = None
        self.calib = {}
        self._load_catalog()
        self.last_error = None
        self.previews = OrderedDict()         # (texto, voz, modelo, ajustes) → (pcm, fonemas)
        self.cfg_hint = None
        self.epoch = 0                        # se incrementa en cada interrupción
        self.stats = {'requests': 0, 'fallbacks': 0, 'cache_hits': 0, 'first_audio_ms': None}

    def configured(self):
        return bool(key())

    def available(self, cfg):
        return self.why_unavailable(cfg) is None

    def signature(self, cfg):
        """Huella de la clave y la voz: si cambian tras un bloqueo, se vuelve a intentar (la clave no se guarda)."""
        raw = f"{key() or ''}|{cfg.get('el_voice_id')}|{cfg.get('el_model')}"
        return hashlib.sha256(raw.encode()).hexdigest()

    def _catalog_file(self):
        return paths.STATE / 'elevenlabs-catalog.json'

    def _load_catalog(self):
        try:
            d = json.loads(self._catalog_file().read_text())
            self.catalog, self.voice_list = d.get('models') or [], d.get('voices') or []
            self.account, self.checked = d.get('account'), d.get('checked', 0.0)
            self.calib = d.get('calib') or {}
        except (OSError, ValueError, AttributeError):
            pass

    def _save_catalog(self):
        try:
            f = self._catalog_file()
            tmp = f.with_suffix('.tmp')
            tmp.write_text(json.dumps({'models': self.catalog, 'voices': self.voice_list, 'account': self.account,
                                       'checked': self.checked, 'calib': self.calib}))
            tmp.replace(f)
        except OSError:
            pass

    def why_unavailable(self, cfg):
        if cfg.get('el_external_consent') is not True:
            return 'Autoriza el envío de texto a ElevenLabs en Ajustes → Voz'
        if self.blocked and self.blocked_sig != self.signature(cfg):
            self.unblock()
        if not self.configured():
            return 'Falta la clave de ElevenLabs (Ajustes → Voz)'
        if not cfg.get('el_voice_id'):
            return 'Falta el ID de voz de ElevenLabs (Ajustes → Voz)'
        if self.blocked:
            return self.last_error or 'ElevenLabs desactivado tras un error'
        if time.monotonic() < self.cooldown_until:
            return f'ElevenLabs en pausa tras un fallo de conexión ({round(self.cooldown_until - time.monotonic())} s)'
        return None

    def unblock(self):
        """Tras cambiar la clave o los ajustes: se vuelve a intentar."""
        self.blocked = None
        self.cooldown_until = 0.0
        self.last_error = None

    def model(self, cfg):
        want = cfg.get('el_model') or ''
        ids = [m['id'] for m in self.catalog]
        if want and (not ids or want in ids):
            return want
        return next((m for m in PREFERRED if m in ids), want or PREFERRED[0])

    def reset_unix(self):
        return (self.account or {}).get('next_character_count_reset_unix')

    def refresh(self, what=('subscription', 'models', 'voices')):
        """Consultas de catálogo y saldo (no generan audio ni gastan créditos). Cada parte informa su error."""
        errors = {}
        for part in what:
            try:
                if part == 'subscription':
                    prev, prev_local = (self.account or {}).get('character_count'), self.calib.get('local')
                    self.account = subscription()
                    self.checked = time.time()
                    local = self.ledger.used(self.reset_unix())[0]
                    now = self.account.get('character_count')
                    # Consumo real (cuenta) frente al estimado por Rory desde la consulta anterior: comprueba la
                    # tarifa de créditos por carácter, que la documentación no publica por plan.
                    if prev is not None and now is not None and prev_local is not None and now >= prev:
                        self.calib = {'account_delta': now - prev, 'local_delta': round(local - prev_local, 1),
                                      'local': local}
                    else:
                        self.calib = {'local': local}
                elif part == 'models':
                    self.catalog = models()
                elif part == 'voices':
                    self.voice_list = voices()
            except ElError as e:
                errors[part] = str(e)
                if e.kind in ('auth',):
                    break
        if not errors:
            self.unblock()
        self._save_catalog()
        return errors

    def status(self, cfg):
        period, day = self.ledger.used(self.reset_unix())
        acc = self.account or {}
        remaining = None
        if acc.get('character_limit') is not None and acc.get('character_count') is not None:
            remaining = acc['character_limit'] - acc['character_count']
        budget_left = cfg['el_budget_period'] - period
        low = min(x for x in (budget_left, remaining if remaining is not None else budget_left))
        return {'configured': self.configured(), 'key': secrets.describe('elevenlabs'),
                'model': self.model(cfg), 'models': [dict(m, label=LABELS.get(m['id'], m['name'])) for m in self.catalog],
                'voices': self.voice_list, 'account': acc, 'checked': self.checked,
                'used_period': period, 'used_day': day, 'budget_left': round(budget_left, 1),
                'remaining_account': remaining,
                'low': low <= cfg['el_budget_period'] * cfg['el_warn_pct'] / 100,
                'cooldown_s': max(0, round(self.cooldown_until - time.monotonic())), 'blocked': self.blocked,
                'unavailable': self.why_unavailable(cfg),
                'last_error': self.last_error, 'stats': dict(self.stats), 'calibration': self.calib,
                'tags': self.model(cfg) in TAGS, 'labels': LABELS}

    def body(self, text, cfg, model):
        settings = {'stability': cfg['el_stability'], 'similarity_boost': cfg['el_similarity'],
                    'style': cfg['el_style'], 'use_speaker_boost': cfg['el_speaker_boost'], 'speed': cfg['el_speed']}
        info = next((m for m in self.catalog if m['id'] == model), None)
        if info and not info['style']:
            settings.pop('style')
        if info and not info['speaker_boost']:
            settings.pop('use_speaker_boost')
        body = {'text': text, 'model_id': model, 'voice_settings': settings}
        if model not in NO_LANGUAGE_CODE:
            body['language_code'] = 'es'
        return body

    def stream(self, text, cfg, on_chunk, cancelled):
        """Bloqueante (hilo aparte). on_chunk(pcm_bytes, alignment|None). Devuelve los créditos estimados."""
        if cfg.get('el_external_consent') is not True:
            raise ElError('permission', 'ElevenLabs requiere autorización explícita')
        self.cfg_hint = {k: cfg.get(k) for k in ('el_voice_id', 'el_model')}
        model = self.model(cfg)
        spoken = prepare(text, model, cfg.get('el_tags', True), cfg.get('el_tone', ''))
        if not spoken:
            return 0.0
        credits = estimate(spoken, model, self.catalog)
        voice = quote(cfg['el_voice_id'], safe='')
        with self.lock:
            if cancelled():
                raise ElError('cancelled', 'cancelado')
            self.ledger.check(credits, cfg, self.reset_unix())
            s = _open('POST', f'/v1/text-to-speech/{voice}/stream/with-timestamps', self.body(spoken, cfg, model),
                      timeout=20, query={'output_format': FORMAT})
            cancelled.stream = s
            try:
                # Se cuenta al aceptar la petición, incluso si se cancela después.
                self.ledger.charge(len(spoken), credits, model, self.reset_unix())
                if cancelled():
                    raise ElError('cancelled', 'cancelado')
                self.stats['requests'] += 1
                parser = Parser()
                odd = b''
                while not cancelled():
                    try:
                        data = s.resp.read1(16384)
                    except (OSError, ValueError, AttributeError, http.client.HTTPException) as e:
                        if cancelled():
                            raise ElError('cancelled', 'cancelado') from None
                        raise ElError('network', f'Conexión con ElevenLabs interrumpida ({type(e).__name__})') from None
                    if not data:
                        break
                    for obj in parser.feed(data):
                        pcm = odd + base64.b64decode(obj.get('audio_base64') or '')
                        cut = len(pcm) - len(pcm) % 2
                        pcm, odd = pcm[:cut], pcm[cut:]
                        on_chunk(pcm, obj.get('normalized_alignment') or obj.get('alignment'))
            finally:
                s.close()
        if cancelled():
            raise ElError('cancelled', 'cancelado')
        self.last_error = None
        return credits

    def failed(self, err):
        self.last_error = str(err)
        if err.kind in ('network', 'timeout', 'server', 'rate'):
            self.cooldown_until = time.monotonic() + COOLDOWN
        elif err.kind in ('auth', 'permission', 'credits', 'voice', 'no_key'):
            self.blocked = err.kind
            self.blocked_sig = self.signature(self.cfg_hint or {})
        if err.kind != 'cancelled':
            self.stats['fallbacks'] += 1


class Cancel:
    """Bandera de cancelación que además cierra la conexión en curso (lectura bloqueada en otro hilo).

    También queda cancelada si cambia la época del motor (Voice.cancel la incrementa antes de detener nada), para
    que una frase precargada que esperaba turno no abra su petición justo cuando se libera la anterior."""
    def __init__(self, engine=None):
        self.flag = False
        self.stream = None
        self.engine = engine
        self.epoch = engine.epoch if engine else 0

    def __call__(self):
        return self.flag or (self.engine is not None and self.engine.epoch != self.epoch)

    def set(self):
        self.flag = True
        if self.stream:
            self.stream.cancel()


class Mouth:
    """Visemas incrementales (25 por segundo) a partir del audio y las marcas que van llegando."""
    def __init__(self, rate, volume):
        self.rate, self.volume = rate, volume
        self.step = max(1, rate // 25)
        self.pcm = bytearray()
        self.done = 0

    def add(self, pcm, phonemes):
        self.pcm += pcm
        marks = visemes(phonemes)
        ends = [m[0] for m in marks]
        out = []
        while (self.done + self.step) * 2 <= len(self.pcm):
            offset = self.done
            center = offset + self.step // 2
            i = bisect.bisect_right(ends, center)
            if i < len(marks):
                _, name, factor = marks[i]
            else:
                name, factor = ('aa', 0.6)       # audio sin marca aún: apertura por energía
            strength = min(0.55, max(0, rms(self.pcm[2 * offset:2 * (offset + self.step)]) * self.volume - 180) / 5300)
            weight = round(strength * factor, 3) if name else 0
            out.append((offset / self.rate, name if weight else '', weight))
            self.done += self.step
        return out


class Job:
    """Una frase en curso: descarga en un hilo y entrega fragmentos al bucle asyncio en cuanto llegan."""
    def __init__(self, engine, text, cfg):
        self.loop = asyncio.get_running_loop()
        self.engine = engine
        self.cancel = Cancel(engine)
        self.queue = asyncio.Queue()
        self.started = asyncio.Event()       # primer audio o final
        self.got_audio = False
        self.error = None
        self.credits = 0.0
        self.t0 = time.monotonic()
        self.first_ms = None
        self.aligner = Aligner()
        self.future = self.loop.run_in_executor(None, self._run, text, dict(cfg))

    def _run(self, text, cfg):
        err = None
        try:
            self.credits = self.engine.stream(text, cfg, self._chunk, self.cancel)
        except ElError as e:
            err = e
        except Exception as e:  # noqa: BLE001
            err = ElError('network', f'Fallo inesperado con ElevenLabs ({type(e).__name__})')
        self.loop.call_soon_threadsafe(self._push, ('end', err))

    def _chunk(self, pcm, alignment):
        if pcm or alignment:
            self.loop.call_soon_threadsafe(self._push, ('pcm', pcm, alignment))

    def _push(self, item):
        if item[0] == 'pcm' and item[1] and not self.got_audio:
            self.got_audio = True
            self.first_ms = round((time.monotonic() - self.t0) * 1000)
            self.engine.stats['first_audio_ms'] = self.first_ms
        if item[0] == 'end':
            self.error = item[1]
        if item[0] == 'end' or self.got_audio:
            self.started.set()
        self.queue.put_nowait(item)

    async def stop(self):
        self.cancel.set()
        try:
            await asyncio.wait_for(asyncio.shield(self.future), 2)
        except (asyncio.TimeoutError, asyncio.CancelledError):
            pass
