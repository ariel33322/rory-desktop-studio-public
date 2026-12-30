"""Conexión con Gemini Live: recibe fotogramas seguidos y contesta cuando se le pregunta (la usa core/game.py).

Los modelos Live solo contestan con audio. Aquí se usa su transcripción, que llega completa en 1 o 2 segundos,
y el audio se descarta: Rory habla con su propia voz. No se guarda ni se registra nada de lo enviado o recibido.
"""
import asyncio
import base64
import json
import re

from . import providers

MODELS = ('gemini-3.1-flash-live-preview', 'gemini-3.8-live', 'gemini-4-live')      # el primero que admita la clave
PATH = '/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent'
OPEN_S = 12
SILENT = re.compile(r'\W*paso\W*', re.I)


def clean(text):
    text = ' '.join(text.replace('*', '').split()).strip('"«» ')
    if SILENT.fullmatch(text):
        return ''
    return text if len(text) <= 320 else text[:320].rsplit(' ', 1)[0] + '…'


def failure(e, key=''):
    """ProviderError equivalente a un fallo de la conexión, sin la clave en el texto."""
    if isinstance(e, providers.ProviderError):
        return e
    response, received = getattr(e, 'response', None), getattr(e, 'rcvd', None)
    status, code = getattr(response, 'status_code', None), getattr(received, 'code', None)
    body = getattr(response, 'body', b'')
    if isinstance(body, (bytes, bytearray)):
        body = body.decode('utf-8', 'ignore')
    detail = str(getattr(received, 'reason', '') or body or '')
    low = detail.lower()
    if status == 429 or 'quota' in low or 'exhausted' in low or 'billing' in low:
        kind = 'rate'
    elif status in (401, 403) or 'api key' in low or 'api_key' in low or 'permission' in low:
        kind = 'auth'
    elif status == 404 or 'not found' in low or 'not supported' in low:
        kind = 'model_unavailable'
    elif status == 400 or code in (1007, 1008):
        kind = 'bad_request'
    elif isinstance(e, TimeoutError):
        kind = 'timeout'
    else:
        kind = 'network'
    if key:
        detail = detail.replace(key, '[clave oculta]')
    return providers.ProviderError(kind, detail[:200] or type(e).__name__)


class Link:
    """Una sesión. `on_text(texto)` se llama al terminar cada respuesta ('' si no tenía nada que decir)."""

    def __init__(self, settings, system, on_text):
        self.provider, self.system, self.on_text = providers.Gemini(settings), system, on_text
        self.ws = self.reader = self.error = None
        self.model = 0
        self.handle = None              # permite seguir con la misma memoria al reconectar
        self.expiring = False           # Google avisa antes de cortar (unos 10 min por conexión)
        self.usage = 0

    @property
    def up(self):
        return self.ws is not None and self.error is None

    async def open(self):
        """Conecta, probando el siguiente modelo si el actual no está disponible."""
        await self.close()
        while True:
            try:
                return await self._open(MODELS[self.model])
            except providers.ProviderError as e:
                await self.close()
                if self.handle:                                         # memoria caducada: se empieza de cero
                    self.handle = None
                    if e.kind in ('model_unavailable', 'bad_request'):
                        continue
                if e.kind not in ('model_unavailable', 'bad_request') or self.model + 1 >= len(MODELS):
                    raise
                self.model += 1

    async def _open(self, model):
        try:
            from websockets.asyncio.client import connect
        except ImportError:
            raise providers.ProviderError('engine', 'Falta python-websockets') from None
        key = self.provider.credentials()
        setup = {
            'model': 'models/' + model,
            'generationConfig': {'responseModalities': ['AUDIO'], 'mediaResolution': 'MEDIA_RESOLUTION_LOW'},
            'systemInstruction': {'parts': [{'text': self.system}]},
            'outputAudioTranscription': {},
            # Olvida lo más viejo: sin esto la sesión con vídeo se corta a los dos minutos y cada respuesta gasta más.
            'contextWindowCompression': {'triggerTokens': '4000', 'slidingWindow': {'targetTokens': '2000'}},
            'sessionResumption': {'handle': self.handle} if self.handle else {},
        }
        self.error, self.expiring = None, False
        try:
            async with asyncio.timeout(OPEN_S):
                self.ws = await connect(self.provider.root().replace('http', 'ws', 1) + PATH, max_size=None, close_timeout=2,
                                        additional_headers={'x-goog-api-key': key})
                await self.ws.send(json.dumps({'setup': setup}))
                while 'setupComplete' not in json.loads(await self.ws.recv()):
                    pass
        except Exception as e:  # noqa: BLE001
            raise failure(e, key) from None
        self.reader = asyncio.create_task(self._read(self.ws, key))

    async def _read(self, ws, key):
        text, emitted = '', False
        try:
            async for raw in ws:
                if self.ws is not ws:
                    return
                m = json.loads(raw)
                update = m.get('sessionResumptionUpdate') or {}
                if update.get('resumable') and update.get('newHandle'):
                    self.handle = update['newHandle']
                if 'goAway' in m:
                    self.expiring = True
                self.usage += (m.get('usageMetadata') or {}).get('totalTokenCount') or 0
                c = m.get('serverContent') or {}
                if not emitted:
                    text += (c.get('outputTranscription') or {}).get('text') or ''
                # generationComplete llega varios segundos antes que turnComplete, que espera a que «suene» el audio.
                if c.get('generationComplete') and not emitted and text.strip():
                    self.on_text(clean(text))
                    text, emitted = '', True
                if c.get('interrupted') or c.get('turnComplete'):
                    if not emitted:
                        self.on_text('' if c.get('interrupted') or not text.strip() else clean(text))
                    text, emitted = '', False
            if self.ws is ws:
                self.error = providers.ProviderError('network', 'Gemini cerró la conexión')
        except Exception as e:  # noqa: BLE001
            if self.ws is ws:
                self.error = failure(e, key)

    async def _send(self, data):
        if self.error:
            raise self.error
        if not self.ws:
            raise providers.ProviderError('network', 'Sesión sin conexión')
        try:
            async with asyncio.timeout(8):
                await self.ws.send(json.dumps({'realtimeInput': data}))
        except Exception as e:  # noqa: BLE001
            raise failure(e) from None

    async def frame(self, jpeg):
        await self._send({'video': {'mimeType': 'image/jpeg', 'data': base64.b64encode(jpeg).decode()}})

    async def ask(self, text):
        await self._send({'text': text})

    async def close(self):
        reader, ws, self.reader, self.ws = self.reader, self.ws, None, None
        self.error, self.expiring = None, False
        if reader:
            reader.cancel()
        if ws:
            try:
                await ws.close()
            except Exception:  # noqa: BLE001
                pass
