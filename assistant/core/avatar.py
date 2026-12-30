"""Cliente asíncrono del protocolo IPC del avatar (avatar-desktop). Una conexión persistente para órdenes y eventos.

El avatar es opcional: si su host no está en marcha, las órdenes se descartan en silencio y se reintenta la
conexión cada pocos segundos (coste despreciable).
"""
import asyncio
import json
import time

from . import paths


class Avatar:
    RETRY = 4.0

    def __init__(self, log, on_event=None, on_state=None):
        self.log = log
        self.on_event = on_event
        self.on_state = on_state      # aviso sin argumentos al conectar, desconectar o cambiar la visibilidad
        self._wake = None
        self.reader = self.writer = None
        self.pending = {}
        self.next_id = 1
        self.gen = 0                  # 1.2: generación de la conexión (sube en cada conexión)
        self.caps, self.caps_gen = None, -1
        self.connected = False
        self.visible = None
        self._task = None
        self._lock = asyncio.Lock()
        self.sent = 0

    def start(self):
        self._wake = asyncio.Event()
        self._task = asyncio.ensure_future(self._loop())

    def kick(self):
        """Reintenta la conexión ya (tras arrancar el host a petición), sin esperar al siguiente ciclo."""
        if self._wake:
            self._wake.set()

    async def _pause(self):
        try:
            await asyncio.wait_for(self._wake.wait(), self.RETRY)
        except asyncio.TimeoutError:
            pass
        self._wake.clear()

    def _changed(self):
        if self.on_state:
            try:
                self.on_state()
            except Exception as e:  # noqa: BLE001
                self.log('error al avisar del estado del avatar:', e)

    async def _loop(self):
        while True:
            try:
                self.reader, self.writer = await asyncio.open_unix_connection(str(paths.AVATAR_SOCK), limit=1 << 20)
            except (OSError, ConnectionError):
                self.connected = False
                await self._pause()
                continue
            self.gen += 1                                 # 1.1: cada conexión es una sesión de control distinta
            self.caps, self.caps_gen = None, -1           # lo negociado con otra conexión no vale
            self.connected = True
            self.log('avatar conectado')
            sub = asyncio.ensure_future(self._subscribe())
            try:
                while True:
                    line = await self.reader.readline()
                    if not line:
                        break
                    try:
                        msg = json.loads(line)
                    except ValueError:
                        continue
                    if 'event' in msg:
                        if msg['event'] == 'visibility':
                            self.visible = msg.get('visible')
                            self._changed()
                        if self.on_event:
                            try:
                                self.on_event(msg)
                            except Exception as e:  # noqa: BLE001
                                self.log('error en evento del avatar:', e)
                    elif msg.get('id') in self.pending:
                        fut = self.pending.pop(msg['id'])
                        if not fut.done():
                            fut.set_result(msg)
            except (OSError, ConnectionError, asyncio.IncompleteReadError):
                pass
            finally:
                sub.cancel()
                self.connected = False
                self.caps, self.caps_gen = None, -1      # 1.1: al desconectar se invalidan las capacidades
                for f in self.pending.values():
                    if not f.done():
                        f.set_result({'ok': False, 'error': 'avatar desconectado'})
                self.pending.clear()
                try:
                    self.writer.close()
                except Exception:  # noqa: BLE001
                    pass
                self.visible = None
                self.log('avatar desconectado')
                self._changed()
            await self._pause()

    async def _subscribe(self):
        r = await self.command('subscribe')
        if r and r.get('ok'):
            self.visible = r['result'].get('visible')
        self._changed()

    async def command(self, cmd, timeout=3.0, gen=None, guard=None, **kw):
        """Envía una orden por la conexión VIGENTE AL LLAMAR (o por la generación `gen` indicada). 1.2: si mientras
        espera el candado de escritura la conexión cambió, la orden no se redirige a la nueva: devuelve `stale`.
        1.3: `guard` (síncrono) se evalúa dentro del candado, sin ninguna espera entre él y la escritura: si devuelve
        falso (p. ej. la reserva de la travesura se canceló), la orden no sale (`revoked`)."""
        if not self.connected or not self.writer:
            return None
        want = self.gen if gen is None else gen
        w0 = self.writer
        async with self._lock:
            if not self.connected or self.gen != want or self.writer is not w0:
                return {'ok': False, 'error': 'la conexión con el avatar cambió', 'stale': True}
            if guard is not None and not guard():
                return {'ok': False, 'error': 'la orden se revocó antes de enviarse', 'revoked': True}
            rid = self.next_id
            self.next_id += 1
            fut = asyncio.get_running_loop().create_future()
            self.pending[rid] = fut
            try:
                self.writer.write((json.dumps({'cmd': cmd, 'id': rid, **kw}, ensure_ascii=False) + '\n').encode())
                await self.writer.drain()
            except (OSError, ConnectionError):
                self.pending.pop(rid, None)
                return None
        self.sent += 1
        try:
            return await asyncio.wait_for(fut, timeout)
        except asyncio.TimeoutError:
            return {'ok': False, 'error': 'el avatar no respondió'}
        finally:
            self.pending.pop(rid, None)

    def status(self):
        return {'connected': self.connected, 'visible': self.visible, 'sent': self.sent, 'checked': time.time()}
