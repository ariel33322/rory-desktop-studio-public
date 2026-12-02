"""Adaptadores de proveedores de IA. Todos exponen la misma interfaz:

    p.stream(messages, model=..., temperature=..., max_tokens=..., cancel=threading.Event()) -> iterador de
        ('text', str) | ('usage', dict)
    p.check() -> (disponible: bool, motivo: str)

`messages` usa siempre el formato interno [{'role': 'system'|'user'|'assistant', 'content': str}].
Ningún adaptador ejecuta herramientas ni comandos: solo intercambia texto.
"""
import json
import random
import re
import threading
import time
from urllib.parse import urlencode

from . import net, secrets


# Solo para pruebas automáticas en el mismo proceso (no accesible por IPC ni por configuración):
# {'gemini': 'http://127.0.0.1:PUERTO', ...}
ENDPOINT_OVERRIDE = {}


class ProviderError(Exception):
    def __init__(self, kind, message, started=False):
        super().__init__(message)
        self.kind = kind          # no_key | network | timeout | auth | rate | server | bad_request | cancelled | engine
        self.started = started    # ¿ya se había emitido texto?


def _wrap(gen_fn):
    """Convierte NetError en ProviderError recordando si ya hubo texto."""
    def run(self, *a, **kw):
        started = False
        try:
            for item in gen_fn(self, *a, **kw):
                if item[0] == 'text' and item[1]:
                    started = True
                yield item
        except net.NetError as e:
            raise ProviderError(e.kind, str(e), started) from e
    return run


def split_system(messages):
    system = '\n\n'.join(m['content'] for m in messages if m['role'] == 'system')
    rest = [m for m in messages if m['role'] != 'system']
    merged = []
    for m in rest:                      # alterna roles (requisito de Anthropic y Gemini)
        if merged and merged[-1]['role'] == m['role']:
            merged[-1] = {'role': m['role'], 'content': merged[-1]['content'] + '\n\n' + m['content']}
        else:
            merged.append(dict(m))
    while merged and merged[0]['role'] != 'user':
        merged.pop(0)
    return system, merged


class Provider:
    id = 'base'
    label = 'Base'
    kind = 'cloud'           # cloud | local | mock
    needs_key = False

    def __init__(self, settings):
        self.settings = settings

    def key(self):
        return secrets.get(self.id) if self.needs_key else None

    def check(self):
        return True, 'disponible'

    def models(self):
        return []

    def stream(self, messages, model, temperature, max_tokens, cancel):
        raise NotImplementedError

    def _open(self, cancel, *a, **kw):
        if cancel.is_set():
            raise net.NetError('cancelled', 'cancelado')
        s = net.Stream(*a, **kw)
        watcher = threading.Thread(target=lambda: (cancel.wait(), s.cancel()), daemon=True)
        watcher.start()
        return s


# ── nube ────────────────────────────────────────────────────────────────
class CloudProvider(Provider):
    host = ''

    def root(self):
        return ENDPOINT_OVERRIDE.get(self.id) or f'https://{self.host}'

    def check(self):
        if self.needs_key and not self.key():
            return False, 'sin clave configurada'
        u = net.urlsplit(self.root())
        if not net.reachable(u.hostname, u.port or (443 if u.scheme == 'https' else 80)):
            return False, f'sin conexión con {self.host}'
        return True, 'disponible'


class Gemini(CloudProvider):
    id, label, needs_key, host = 'gemini', 'Gemini', True, 'generativelanguage.googleapis.com'

    MODEL_ID = re.compile(r'[A-Za-z0-9][A-Za-z0-9._-]{0,127}')

    def models(self):
        return ['gemini-3.5-flash-lite', 'gemini-3.1-flash-lite']

    @classmethod
    def model_id(cls, model):
        name = (model or '').strip().removeprefix('models/')
        if not cls.MODEL_ID.fullmatch(name):
            raise ProviderError('bad_request', 'Identificador Gemini inválido. Usa el nombre del catálogo o introdúcelo manualmente.')
        return name

    def credentials(self):
        key = self.key()
        if not key:
            raise ProviderError('no_key', 'Configura la clave de Gemini en Ajustes → IA.')
        return key

    @staticmethod
    def error_detail(raw, key):
        # Redact before parsing or truncating any server-controlled string.
        raw = raw.replace(key, '[clave oculta]')
        try:
            err = json.loads(raw)['error']
            status = err.get('status', '')
            fields = [item.get('field') for detail in err.get('details', []) if isinstance(detail, dict)
                      for item in detail.get('fieldViolations', []) if isinstance(item, dict)
                      and isinstance(item.get('field'), str)]
            parts = [status, ', '.join(fields), err.get('message', '')]
            return ' · '.join(str(x)[:200] for x in parts if x) or 'Gemini rechazó la operación'
        except (ValueError, KeyError, TypeError, AttributeError):
            return 'Gemini rechazó la operación'

    @staticmethod
    def api_error(error, started=False):
        status = error.status
        hint = {
            400: 'Petición inválida o requisito del proyecto incumplido.',
            403: 'Comprueba los permisos de la clave y del proyecto.',
            404: 'Modelo no disponible para este proyecto o método. Actualiza el catálogo o elige otro modelo.',
            429: 'Cuota o límite de frecuencia de Gemini alcanzado.',
        }.get(status)
        kind = 'model_unavailable' if status == 404 else error.kind
        return ProviderError(kind, f'{hint} {error}' if hint else str(error), started)

    def discover(self):
        key = self.credentials()
        timeout = self.settings['ai']['cloud']['timeout_s']
        params = {'pageSize': 1000}
        seen, models = set(), set()
        try:
            while True:
                url = f'{self.root()}/v1beta/models?{urlencode(params)}'
                page = net.Stream('GET', url, {'x-goog-api-key': key}, timeout=timeout,
                                  error_detail=lambda raw: self.error_detail(raw, key)).json()
                for entry in page.get('models', []):
                    methods = entry.get('supportedGenerationMethods', [])
                    name = entry.get('name', '')
                    if (isinstance(name, str) and name.startswith('models/') and
                            self.MODEL_ID.fullmatch(name[7:]) and name[7:] != key and 'generateContent' in methods):
                        models.add(name[7:])
                token = page.get('nextPageToken')
                if not token:
                    return sorted(models)
                if token in seen or len(seen) >= 10:
                    raise ProviderError('server', 'El catálogo de Gemini devolvió una paginación inválida.')
                seen.add(token)
                params['pageToken'] = token
        except net.NetError as e:
            raise self.api_error(e) from None
        except (ValueError, TypeError, AttributeError, OSError):
            raise ProviderError('server', 'No se pudo leer el catálogo de Gemini.') from None

    def stream(self, messages, model, temperature, max_tokens, cancel):
        model = self.model_id(model)
        key = self.credentials()
        system, msgs = split_system(messages)
        gen = {'maxOutputTokens': max_tokens}
        if not re.match(r'^gemini-[3-9](?:[.-])', model):
            gen['temperature'] = temperature
        if model in {'gemini-3.5-flash-lite', 'gemini-3.1-flash-lite'}:
            gen['thinkingConfig'] = {'thinkingLevel': 'MINIMAL'}
        elif model in {'gemini-2.5-flash', 'gemini-2.5-flash-lite'}:
            gen['thinkingConfig'] = {'thinkingBudget': 0}
        body = {'contents': [{'role': 'model' if m['role'] == 'assistant' else 'user', 'parts': [{'text': m['content']}]} for m in msgs],
                'generationConfig': gen}
        if system:
            body['systemInstruction'] = {'parts': [{'text': system}]}
        url = f'{self.root()}/v1beta/models/{model}:streamGenerateContent?alt=sse'
        started = False
        finish = s = None
        try:
            s = self._open(cancel, 'POST', url, {'x-goog-api-key': key}, body,
                           timeout=self.settings['ai']['cloud']['timeout_s'],
                           error_detail=lambda raw: self.error_detail(raw, key))
            for _ev, data in s.sse():
                d = json.loads(data)
                if 'error' in d:
                    code = d['error'].get('code', 500)
                    code = code if isinstance(code, int) else 500
                    raise self.api_error(net.NetError(net.classify(code),
                                         f'HTTP {code}: {self.error_detail(data, key)}', code), started)
                if d.get('promptFeedback', {}).get('blockReason'):
                    finish = 'SAFETY'
                for c in d.get('candidates', [])[:1]:
                    finish = c.get('finishReason') or finish
                    for part in c.get('content', {}).get('parts', []):
                        if part.get('text') and not part.get('thought'):
                            started = True
                            yield 'text', part['text']
                if 'usageMetadata' in d:
                    u = d['usageMetadata']
                    yield 'usage', {'prompt': u.get('promptTokenCount'), 'completion': u.get('candidatesTokenCount')}
        except net.NetError as e:
            raise self.api_error(e, started) from None
        except (ValueError, TypeError, AttributeError):
            raise ProviderError('server', 'Gemini devolvió un evento de streaming inválido.', started) from None
        finally:
            if s is not None:
                s.close()
        if not started and not cancel.is_set():
            detail = {'MAX_TOKENS': 'Se agotó el límite de salida antes de recibir texto.',
                      'SAFETY': 'Gemini bloqueó la petición por sus filtros.'}.get(finish, 'Gemini terminó sin devolver texto.')
            raise ProviderError('server', detail)


class OpenAICompatible(Provider):
    """Chat Completions con streaming: OpenAI, llama.cpp (llama-server), LM Studio, vLLM…"""
    id, label = 'openai', 'OpenAI'
    base = 'https://api.openai.com/v1'
    unix = None
    extra = {}

    def headers(self):
        k = self.key()
        return {'Authorization': f'Bearer {k}'} if k else {}

    @_wrap
    def stream(self, messages, model, temperature, max_tokens, cancel):
        body = {'model': model, 'messages': messages, 'stream': True, 'stream_options': {'include_usage': True},
                'max_completion_tokens' if self.id == 'openai' else 'max_tokens': max_tokens}
        if not (self.id == 'openai' and re.match(r'^(o\d|gpt-5)', model or '')):
            body['temperature'] = temperature
        body.update(self.extra)
        base = ENDPOINT_OVERRIDE.get(self.id, '') + '/v1' if self.id in ENDPOINT_OVERRIDE else self.base
        s = self._open(cancel, 'POST', base + '/chat/completions', self.headers(), body,
                       timeout=self.timeout(), unix=self.unix)
        for _ev, data in s.sse():
            if data.strip() == '[DONE]':
                break
            d = json.loads(data)
            if d.get('error'):
                raise ProviderError('server', net.short_error(data))
            for ch in d.get('choices', [])[:1]:
                t = (ch.get('delta') or {}).get('content')
                if t:
                    yield 'text', t
            if d.get('usage'):
                u = d['usage']
                info = {'prompt': u.get('prompt_tokens'), 'completion': u.get('completion_tokens')}
                if d.get('timings'):     # llama.cpp
                    tm = d['timings']
                    info.update(prompt_ms=tm.get('prompt_ms'), gen_ms=tm.get('predicted_ms'),
                                tok_s=tm.get('predicted_per_second'), prompt_tok_s=tm.get('prompt_per_second'))
                yield 'usage', info

    def timeout(self):
        return self.settings['ai']['cloud']['timeout_s']


class OpenAI(OpenAICompatible, CloudProvider):
    id, label, needs_key, host = 'openai', 'OpenAI', True, 'api.openai.com'

    def models(self):
        return ['gpt-4.1-mini', 'gpt-4.1-nano', 'gpt-4o-mini', 'gpt-5-mini']

    check = CloudProvider.check


class Anthropic(CloudProvider):
    id, label, needs_key, host = 'anthropic', 'Anthropic', True, 'api.anthropic.com'

    def models(self):
        return ['claude-haiku-4-5', 'claude-sonnet-4-5']

    @_wrap
    def stream(self, messages, model, temperature, max_tokens, cancel):
        system, msgs = split_system(messages)
        body = {'model': model, 'messages': msgs, 'max_tokens': max_tokens, 'temperature': min(temperature, 1.0), 'stream': True}
        if system:
            body['system'] = system
        s = self._open(cancel, 'POST', f'{self.root()}/v1/messages',
                       {'x-api-key': self.key() or '', 'anthropic-version': '2023-06-01'}, body,
                       timeout=self.settings['ai']['cloud']['timeout_s'])
        usage = {}
        for ev, data in s.sse():
            d = json.loads(data)
            t = d.get('type') or ev
            if t == 'content_block_delta' and d['delta'].get('type') == 'text_delta':
                yield 'text', d['delta']['text']
            elif t == 'message_start':
                usage['prompt'] = d['message'].get('usage', {}).get('input_tokens')
            elif t == 'message_delta':
                usage['completion'] = d.get('usage', {}).get('output_tokens')
            elif t == 'error':
                raise ProviderError('server', net.short_error(data))
        if usage:
            yield 'usage', usage


class Ollama(Provider):
    """API nativa de Ollama (/api/chat, NDJSON). Local gestionado o remoto configurado por el usuario."""
    id, label, kind = 'ollama', 'Ollama', 'local'

    def __init__(self, settings, url=None, managed=None):
        super().__init__(settings)
        self.url = url
        self.managed = managed          # engine.OllamaEngine o None

    def base(self):
        base = self.url or self.settings['ai']['local']['ollama_url']
        if self.managed and not net.loopback_url(base):
            raise ProviderError('bad_request', 'Ollama gestionado requiere una IP loopback')
        return base

    def check(self):
        if self.managed:
            return self.managed.check()
        if not self.base():
            return False, 'sin URL configurada'
        try:
            net.Stream('GET', self.base() + '/api/version', timeout=2).json()
            return True, 'disponible'
        except Exception as e:  # noqa: BLE001
            return False, f'Ollama no responde ({e})'

    def models(self):
        try:
            d = net.Stream('GET', self.base() + '/api/tags', timeout=3).json()
            return [m['name'] for m in d.get('models', [])]
        except Exception:  # noqa: BLE001
            return []

    @_wrap
    def stream(self, messages, model, temperature, max_tokens, cancel):
        loc = self.settings['ai']['local']
        base = self.base()
        if self.managed:
            self.managed.ensure()
        body = {'model': model, 'messages': messages, 'stream': True, 'think': False,
                'keep_alive': f"{loc['idle_unload_s']}s",
                'options': {'temperature': temperature, 'num_predict': max_tokens, 'num_ctx': loc['ctx'],
                            'num_thread': loc['threads']}}
        s = self._open(cancel, 'POST', base + '/api/chat', {}, body, timeout=120)
        for line in s.lines():
            if not line.strip():
                continue
            d = json.loads(line)
            if d.get('error'):
                raise ProviderError('engine', d['error'])
            t = (d.get('message') or {}).get('content')
            if t:
                yield 'text', t
            if d.get('done'):
                ev, ed = d.get('eval_count') or 0, d.get('eval_duration') or 0
                yield 'usage', {'prompt': d.get('prompt_eval_count'), 'completion': ev,
                                'prompt_ms': (d.get('prompt_eval_duration') or 0) / 1e6, 'gen_ms': ed / 1e6,
                                'tok_s': ev / (ed / 1e9) if ed else None,
                                'load_ms': (d.get('load_duration') or 0) / 1e6}
        if self.managed:
            self.managed.touch()


class LlamaCpp(OpenAICompatible):
    """llama-server gestionado por el núcleo, accesible solo por socket Unix (sin puertos)."""
    id, label, kind = 'llamacpp', 'llama.cpp', 'local'
    base = 'http://localhost/v1'
    extra = {'chat_template_kwargs': {'enable_thinking': False}, 'cache_prompt': True}

    def __init__(self, settings, engine):
        super().__init__(settings)
        self.engine = engine

    def key(self):
        return None

    def check(self):
        return self.engine.check()

    def models(self):
        return self.engine.available_models()

    def timeout(self):
        return 180

    EMPTY_THINK = '<think>\n\n</think>\n\n'

    def render(self, messages):
        """Prompt con la plantilla del propio modelo (/apply-template, sin inferencia).

        Plantillas tipo Qwen 3 añaden un bloque <think> vacío al generar, pero lo quitan de las respuestas anteriores
        del historial, de modo que el prefijo deja de coincidir justo donde empezó la respuesta previa y el motor
        tiene que reprocesarla. Se restaura ese bloque en cada respuesta anterior: el prompt queda idéntico, token a
        token, a lo que el modelo ya procesó y generó."""
        p = net.Stream('POST', 'http://localhost/apply-template', {},
                       {'messages': messages, **self.extra}, timeout=15, unix=self.unix).json()['prompt']
        head = '<|im_start|>assistant\n'
        if p.endswith(head + self.EMPTY_THINK):
            body = p[:-len(head + self.EMPTY_THINK)]
            body = body.replace(head, head + self.EMPTY_THINK)
            # la plantilla recorta los espacios de cada respuesta; el modelo los generó (p. ej. «</rory>\n»)
            for m in messages:
                c = m['content']
                if m['role'] == 'assistant' and c != c.strip():
                    body = body.replace(self.EMPTY_THINK + c.strip() + '<|im_end|>', self.EMPTY_THINK + c + '<|im_end|>', 1)
            p = body + head + self.EMPTY_THINK
        return p

    @_wrap
    def _complete(self, prompt, temperature, max_tokens, cancel):
        body = {'prompt': prompt, 'stream': True, 'n_predict': max_tokens, 'temperature': temperature,
                'cache_prompt': True, 'return_tokens': False}
        s = self._open(cancel, 'POST', 'http://localhost/completion', {}, body, timeout=self.timeout(), unix=self.unix)
        for _ev, data in s.sse():
            if data.strip() == '[DONE]':
                break
            d = json.loads(data)
            if d.get('error'):
                raise ProviderError('server', net.short_error(data))
            if d.get('content'):
                yield 'text', d['content']
            if d.get('stop'):
                tm = d.get('timings') or {}
                yield 'usage', {'prompt': tm.get('prompt_n'), 'completion': tm.get('predicted_n'),
                                'cached': tm.get('cache_n'), 'prompt_ms': tm.get('prompt_ms'),
                                'gen_ms': tm.get('predicted_ms'), 'tok_s': tm.get('predicted_per_second'),
                                'prompt_tok_s': tm.get('prompt_per_second')}
                break

    def stream(self, messages, model, temperature, max_tokens, cancel):
        self.engine.ensure(cancel)
        self.unix = self.engine.sock
        if not getattr(self.engine, 'primed', True) and messages and messages[0]['role'] == 'system':
            try:                           # motor recién arrancado sin precarga: restaurar el prefijo de disco
                self.engine.prime_prefix(messages[:1])
            except Exception:  # noqa: BLE001
                pass
        self.engine.busy(True)
        try:
            try:
                prompt = self.render(messages)
            except net.NetError:
                prompt = None
            if prompt is None:             # servidor sin /apply-template: API de chat estándar
                yield from OpenAICompatible.stream(self, messages, model, temperature, max_tokens, cancel)
            else:
                yield from self._complete(prompt, temperature, max_tokens, cancel)
        finally:
            self.engine.busy(False)


class CompatibleURL(OpenAICompatible):
    """Servidor local compatible con OpenAI configurado por el usuario (LM Studio, vLLM…)."""
    id, label, kind = 'openai-compatible', 'Compatible OpenAI', 'local'

    def __init__(self, settings):
        super().__init__(settings)
        base = settings['ai']['local']['compatible_url'].rstrip('/')
        self.base = base if net.loopback_url(base) else ''

    def key(self):
        return secrets.get('openai-compatible')

    def check(self):
        return (bool(self.base), 'configurado' if self.base else 'usa una URL HTTP local con IP loopback')

    def stream(self, messages, model, temperature, max_tokens, cancel):
        if not self.base:
            raise ProviderError('bad_request', 'El servidor compatible debe usar una IP loopback')
        yield from super().stream(messages, model, temperature, max_tokens, cancel)


# ── simulado ────────────────────────────────────────────────────────────
class Mock(Provider):
    """Proveedor simulado: sin red, sin consumo. Frases de control para pruebas:
    [[fallo-red]] [[fallo-medio]] [[lento]] [[sin-etiqueta]] [[etiqueta-mala]] [[recuerda]] [[larga]]"""
    id, label, kind = 'mock', 'Simulado', 'mock'

    def models(self):
        return ['rory-simulada']

    def stream(self, messages, model, temperature, max_tokens, cancel):
        user = next((m['content'] for m in reversed(messages) if m['role'] == 'user'), '')
        if '[[fallo-red]]' in user:
            raise ProviderError('network', 'fallo de red simulado')
        delay = 0.25 if '[[lento]]' in user else 0.012
        low = user.lower()
        if any(w in low for w in ('adiós', 'adios', 'hasta luego', 'buenas noches')):
            emo, gesture, text = 'neutral', 'despedirse', 'Hasta pronto. Te estaré esperando.'
        elif any(w in low for w in ('jaja', 'chiste', 'gracioso')):
            emo, gesture, text = 'alegria', 'reir', 'Jajaja… tienes un sentido del humor peculiar. Me agrada.'
        elif '?' in user:
            emo, gesture, text = 'curiosidad', 'ninguno', 'Interesante pregunta. Déjame pensarlo con calma.'
        else:
            emo, gesture, text = 'alegria', 'asentir', 'Entendido. Aquí estoy, como siempre.'
        echo = user.replace('[[', '').replace(']]', '')[:160]
        text += f'\n\nRecibí: «{echo}».'
        if '[[larga]]' in user:
            text += '\n\n' + '\n'.join(f'- Punto {i}: una frase de relleno para probar el desplazamiento.' for i in range(1, 25))
            text += '\n\n```python\nprint("hola desde Rory")\n```'
        tag = {'emocion': emo, 'intensidad': 0.6, 'gesto': gesture}
        if '[[recuerda]]' in user:
            tag['recordar'] = [{'tipo': 'preferencia', 'texto': 'Al usuario le gusta el té negro por la tarde'}]
        if '[[etiqueta-mala]]' in user:
            tag_txt = '<rory>{"emocion": "furia_cosmica", "gesto": "volar", intensidad: }</rory>'
        elif '[[sin-etiqueta]]' in user:
            tag_txt = ''
        else:
            tag_txt = '\n<rory>' + json.dumps(tag, ensure_ascii=False) + '</rory>'
        full = text + tag_txt
        n = 0
        for i in range(0, len(full), 3):
            if cancel.is_set():
                return
            if '[[fallo-medio]]' in user and i > 30:
                raise ProviderError('network', 'conexión interrumpida (simulado)', started=True)
            yield 'text', full[i:i + 3]
            n += 1
            time.sleep(delay * (0.6 + random.random() * 0.8))
        yield 'usage', {'prompt': sum(len(m['content']) for m in messages) // 4, 'completion': n}


CLOUD = {'gemini': Gemini, 'openai': OpenAI, 'anthropic': Anthropic}
