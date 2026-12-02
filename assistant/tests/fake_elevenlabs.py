"""Servidor ElevenLabs falso (127.0.0.1) para pruebas: misma forma de respuestas que la API documentada.

Modos de síntesis (atributo `mode`): ok | ok_relative (marcas relativas a cada fragmento) | sse | 401 | 402 | 403 |
404 | 422 | 429 | 500 | drop (corta tras el primer fragmento) | slow (fragmentos cada 0,4 s).
"""
import base64
import json
import math
import struct
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

KEY = 'sk_test_fake_0123456789abcdef'
RATE = 24000


def tone(seconds, freq=220, amp=6000):
    n = int(RATE * seconds)
    return b''.join(struct.pack('<h', int(amp * math.sin(2 * math.pi * freq * i / RATE))) for i in range(n))


class Handler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *a):
        pass

    def _json(self, status, obj):
        data = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _error(self, status, code, message='error'):
        self._json(status, {'detail': {'type': 'error', 'code': code, 'message': message, 'status': code,
                                       'request_id': 'req_fake'}})

    def _auth(self):
        srv = self.server
        srv.headers_seen.append(dict(self.headers))
        if self.headers.get('xi-api-key') != KEY:
            self._error(401, 'invalid_api_key', 'Invalid API key')
            return False
        return True

    def do_GET(self):
        srv = self.server
        srv.requests.append(('GET', self.path, None))
        if not self._auth():
            return
        if self.path.startswith('/v1/user/subscription'):
            self._json(200, {'tier': 'free', 'status': 'active', 'character_count': 1200, 'character_limit': 10000,
                             'next_character_count_reset_unix': int(time.time()) + 20 * 86400,
                             'character_refresh_period': 'monthly_period'})
        elif self.path.startswith('/v1/models'):
            es = [{'language_id': 'es', 'name': 'Spanish'}]
            self._json(200, [
                {'model_id': 'eleven_v4_turbo', 'name': 'Eleven v4 Turbo', 'can_do_text_to_speech': True,
                 'can_use_style': False, 'can_use_speaker_boost': True, 'maximum_text_length_per_request': 10000,
                 'languages': es, 'model_rates': {'character_cost_multiplier': 1.0}},
                {'model_id': 'eleven_multilingual_v2', 'name': 'Multilingual v2', 'can_do_text_to_speech': True,
                 'can_use_style': True, 'can_use_speaker_boost': True, 'maximum_text_length_per_request': 10000,
                 'languages': es, 'model_rates': {'character_cost_multiplier': 1.0}},
                {'model_id': 'eleven_english_sts_v2', 'name': 'STS', 'can_do_text_to_speech': False, 'languages': []},
            ])
        elif self.path.startswith('/v2/voices'):
            self._json(200, {'voices': [{'voice_id': 'voz123', 'name': 'Rory Mercury Español Latino',
                                         'category': 'generated'}], 'has_more': False, 'next_page_token': None})
        else:
            self._error(404, 'not_found')

    def do_POST(self):
        srv = self.server
        body = json.loads(self.rfile.read(int(self.headers.get('Content-Length', 0))) or b'{}')
        srv.requests.append(('POST', self.path, body))
        if not self._auth():
            return
        mode = srv.mode
        codes = {'401': (401, 'invalid_api_key'), '402': (402, 'insufficient_credits'),
                 '403': (403, 'insufficient_permissions'), '404': (404, 'voice_not_found'),
                 '429': (429, 'concurrent_limit_exceeded'), '500': (500, 'internal_error')}
        if mode in codes:
            return self._error(*codes[mode])
        if mode == '422':
            return self._json(422, {'detail': [{'loc': ['body', 'text'], 'msg': 'field required'}]})
        text = body.get('text', '')
        pcm = tone(max(0.3, len(text) * 0.06))
        parts = 4
        size = len(pcm) // parts // 2 * 2
        self.send_response(200)
        self.send_header('Content-Type', 'application/json' if mode != 'sse' else 'text/event-stream')
        self.send_header('Transfer-Encoding', 'chunked')
        self.end_headers()
        per = len(text) // parts or 1
        t = 0.0
        try:
            for k in range(parts):
                audio = pcm[k * size:(k + 1) * size if k < parts - 1 else len(pcm)]
                chars = list(text[k * per:(k + 1) * per if k < parts - 1 else len(text)])
                dur = len(audio) / 2 / RATE
                step = dur / max(1, len(chars))
                base = 0.0 if mode == 'ok_relative' else t
                al = {'characters': chars,
                      'character_start_times_seconds': [round(base + i * step, 3) for i in range(len(chars))],
                      'character_end_times_seconds': [round(base + (i + 1) * step, 3) for i in range(len(chars))]}
                obj = {'audio_base64': base64.b64encode(audio).decode(), 'alignment': al, 'normalized_alignment': al}
                line = json.dumps(obj)
                data = (f'data: {line}\n\n' if mode == 'sse' else line + '\n').encode()
                self.wfile.write(b'%x\r\n%s\r\n' % (len(data), data))
                self.wfile.flush()
                srv.sent_audio += len(audio)
                t += dur
                if mode == 'drop':
                    self.connection.shutdown(2)
                    return
                time.sleep(0.4 if mode == 'slow' else srv.delay)
            self.wfile.write(b'0\r\n\r\n')
            srv.completed += 1
        except (BrokenPipeError, ConnectionResetError, OSError):
            srv.aborted += 1


class Fake:
    def __init__(self):
        self.httpd = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
        self.httpd.daemon_threads = True
        self.httpd.mode = 'ok'
        self.httpd.delay = 0.05
        self.httpd.requests = []
        self.httpd.headers_seen = []
        self.httpd.sent_audio = 0
        self.httpd.completed = 0
        self.httpd.aborted = 0
        self.url = f'http://127.0.0.1:{self.httpd.server_address[1]}'
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()

    def __getattr__(self, k):
        return getattr(self.httpd, k)

    def set(self, **kw):
        for k, v in kw.items():
            setattr(self.httpd, k, v)

    def tts_requests(self):
        return [r for r in self.httpd.requests if r[0] == 'POST']

    def close(self):
        self.httpd.shutdown()
        self.httpd.server_close()
