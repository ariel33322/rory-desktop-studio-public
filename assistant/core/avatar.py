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

    def __init__(self, log, on_event=None):
        self.log = log
        self.on_event = on_event
        self.reader = self.writer = None
        self.pending = {}
        self.next_id = 1
        self.connected = False
        self.visible = None
        self._task = None
        self._lock = asyncio.Lock()
        self.sent = 0

    def start(self):
        self._task = asyncio.ensure_future(self._loop())

    async def _loop(self):
        while True:
            try:
                self.reader, self.writer = await asyncio.open_unix_connection(str(paths.AVATAR_SOCK), limit=1 << 20)
            except (OSError, ConnectionError):
                self.connected = False
                await asyncio.sleep(self.RETRY)
                continue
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
                for f in self.pending.values():
                    if not f.done():
                        f.set_result({'ok': False, 'error': 'avatar desconectado'})
                self.pending.clear()
                try:
                    self.writer.close()
                except Exception:  # noqa: BLE001
                    pass
                self.log('avatar desconectado')
            await asyncio.sleep(self.RETRY)

    async def _subscribe(self):
        r = await self.command('subscribe')
        if r and r.get('ok'):
            self.visible = r['result'].get('visible')

    async def command(self, cmd, timeout=3.0, **kw):
        if not self.connected or not self.writer:
            return None
        async with self._lock:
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
