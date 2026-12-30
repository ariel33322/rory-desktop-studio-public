"""HTTP mínimo con streaming cancelable sobre TCP/TLS o socket Unix (solo biblioteca estándar).

Cancelar desde otro hilo: stream.cancel() cierra el socket y la lectura termina de inmediato.
Las cabeceras nunca se registran (pueden contener claves).
"""
import http.client
import ipaddress
import json
import socket
import ssl
import threading
import time
from urllib.parse import parse_qs, unquote, urlsplit  # noqa: F401  (reexportado)

from . import secrets


def loopback_url(value):
    """Local backends must use a numeric loopback IP; never resolve a name."""
    try:
        parts = urlsplit(value)
        ip = ipaddress.ip_address(parts.hostname or '')
        return (parts.scheme in ('http', 'https') and ip.is_loopback and
                not (parts.username is not None or parts.password is not None or parts.query or parts.fragment))
    except (ValueError, TypeError):
        return False


class NetError(Exception):
    def __init__(self, kind, message, status=None):
        super().__init__(message)
        self.kind = kind          # network | timeout | auth | rate | server | bad_request | cancelled
        self.status = status


class UnixHTTPConnection(http.client.HTTPConnection):
    def __init__(self, path, timeout):
        super().__init__('localhost', timeout=timeout)
        self.unix_path = path

    def connect(self):
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(self.timeout)
        s.connect(self.unix_path)
        self.sock = s


_ctx = None


def tls():
    global _ctx
    if _ctx is None:
        _ctx = ssl.create_default_context()
    return _ctx


def classify(status):
    if status in (401, 403):
        return 'auth'
    if status == 429:
        return 'rate'
    if status >= 500:
        return 'server'
    return 'bad_request'


class Stream:
    def __init__(self, method, url, headers=None, body=None, timeout=30, unix=None, error_detail=None):
        self.cancelled = False
        self.closed = threading.Event()
        self._lock = threading.Lock()
        u = urlsplit(url)
        decoded = unquote(url)
        sensitive = {'key', 'api_key', 'apikey', 'access_token', 'token', 'password'}
        query_names = {name.casefold() for name in parse_qs(u.query, keep_blank_values=True)}
        if (u.username is not None or u.password is not None or query_names & sensitive
                or secrets.redact(decoded) != decoded):
            raise NetError('bad_request', 'La URL no puede contener credenciales')
        path = (u.path or '/') + (('?' + u.query) if u.query else '')
        if unix:
            self.conn = UnixHTTPConnection(str(unix), timeout)
        elif u.scheme == 'https':
            self.conn = http.client.HTTPSConnection(u.hostname, u.port or 443, timeout=timeout, context=tls())
        else:
            self.conn = http.client.HTTPConnection(u.hostname, u.port or 80, timeout=timeout)
        data = json.dumps(body).encode() if body is not None else None
        h = {'Content-Type': 'application/json', 'Accept': 'text/event-stream, application/json', 'User-Agent': 'rory-assistant/1'}
        h.update(headers or {})
        self._sock = None
        try:
            self.conn.request(method, path, body=data, headers=h)
            self._sock = self.conn.sock          # http.client cede el socket a la respuesta (conn.sock → None)
            self.resp = self.conn.getresponse()
        except socket.timeout as e:
            self.close()
            raise NetError('timeout', 'tiempo de espera agotado al conectar') from e
        except (OSError, http.client.HTTPException) as e:
            self.close()
            if self.cancelled:
                raise NetError('cancelled', 'cancelado') from e
            raise NetError('network', f'sin conexión con el servicio ({type(e).__name__})') from e
        if self.resp.status >= 400:
            try:
                detail = self.resp.read(4000).decode('utf-8', 'replace')
            except OSError:
                detail = ''
            self.close()
            raise NetError(classify(self.resp.status), f'HTTP {self.resp.status}: {(error_detail or short_error)(secrets.redact(detail))}', self.resp.status)

    def lines(self):
        try:
            while True:
                line = self.resp.readline()
                if not line:
                    return
                yield line.decode('utf-8', 'replace').rstrip('\r\n')
        except socket.timeout as e:
            if self.cancelled:
                raise NetError('cancelled', 'cancelado') from e
            raise NetError('timeout', 'el servicio dejó de responder') from e
        except (OSError, http.client.HTTPException, ValueError, AttributeError) as e:
            if self.cancelled:
                raise NetError('cancelled', 'cancelado') from e
            raise NetError('network', f'conexión interrumpida ({type(e).__name__})') from e
        finally:
            self.close()

    def sse(self):
        """Eventos SSE: produce (event, data_str)."""
        event, data = None, []
        for line in self.lines():
            if line == '':
                if data:
                    yield event, '\n'.join(data)
                event, data = None, []
            elif line.startswith(':'):
                continue
            elif line.startswith('event:'):
                event = line[6:].strip()
            elif line.startswith('data:'):
                data.append(line[5:].lstrip())
        if data:
            yield event, '\n'.join(data)

    def json(self):
        try:
            return json.loads(self.resp.read().decode())
        finally:
            self.close()

    def cancel(self):
        self.cancelled = True
        self.close()

    def close(self):
        self.closed.set()
        with self._lock:
            try:
                sock = getattr(self, '_sock', None) or self.conn.sock
                if sock:
                    try:
                        sock.shutdown(socket.SHUT_RDWR)
                    except OSError:
                        pass
                self.conn.close()
            except Exception:  # noqa: BLE001
                pass


def short_error(text):
    try:
        d = json.loads(text)
        err = d.get('error', d)
        if isinstance(err, dict):
            return str(err.get('message') or err)[:300]
        return str(err)[:300]
    except ValueError:
        return text.strip()[:300]


_reach = {}


def reachable(host, port=443, timeout=1.5, ttl=30):
    """¿Hay ruta hasta host:port? Resultado en caché `ttl` segundos (evita latencia en cada mensaje)."""
    now = time.monotonic()
    hit = _reach.get((host, port))
    if hit and now - hit[1] < ttl:
        return hit[0]
    try:
        with socket.create_connection((host, port), timeout=timeout):
            ok = True
    except OSError:
        ok = False
    _reach[(host, port)] = (ok, now)
    return ok


def forget_reach():
    _reach.clear()
