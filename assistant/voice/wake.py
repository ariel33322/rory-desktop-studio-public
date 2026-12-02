"""Escucha permanente opcional: un único lector del micrófono que reparte el audio.

Mientras Rory está en reposo, cada trama de 30 ms va al detector de «Rory» (Vosk, proceso aislado, sin red).
Cuando hay una captura en curso (activación por nombre, botón o atajo), las tramas van a esa captura. Mientras
Rory sintetiza, habla o piensa, el detector no recibe audio, para que no se active con su propia voz.
Nada se guarda en disco: el búfer de 8 s vive en memoria y se sobrescribe.

Dos etapas: el detector avisa pronto (Rory aparece) y confirma al cerrar la frase; después Kroko transcribe
desde el nombre y `strip_name` exige oírlo al principio. Si no se confirma, Rory vuelve a como estaba.
"""
import asyncio
import json
import time
from collections import deque
from contextlib import suppress
from pathlib import Path

from . import engines
from .audio import FRAME_BYTES, FRAME_MS, noise_floor

WORKER = Path(__file__).with_name('wake_worker.py')
BUFFER = 8000 // FRAME_MS   # 8 s
LEAD = 10                   # 300 ms antes del nombre
TRUST = 0.9                 # confianza de Vosk con la que basta (sin que Kroko oiga el nombre); fase5-wake.json
ECHO_TAIL = 0.45            # segundos sin detector tras terminar de hablar (reverberación de la sala)


def available():
    return engines.PIPER.is_file() and (engines.WAKE_MODEL / 'am/final.mdl').is_file()


class Hub:
    def __init__(self, voice, log):
        self.voice = voice
        self.log = log
        self.task = None
        self.alive = False
        self.ring = deque(maxlen=BUFFER)    # (índice, trama)
        self.index = 0                      # tramas leídas del micrófono
        self.base = 0                       # índice de la primera trama tras el último reinicio del detector
        self.queue = None
        self.mic_pid = None
        self.worker_pid = None
        self.stats = {'early': 0, 'confirmed': 0, 'missed': 0}
        self.last_error = None
        self.quiet_until = 0.0
        self.fed = False
        self.t_mic = None           # (instante, índice) al abrir el micrófono: para medir el retraso
        self.dropped = 0            # tramas que no llegaron al detector por ir retrasado

    def lag(self):
        if not self.t_mic or not self.alive:
            return None
        t, i = self.t_mic
        return round((time.monotonic() - t) - (self.index - i) * FRAME_MS / 1000, 2)

    # ── ciclo de vida ────────────────────────────────────────────────
    def start(self):
        if not self.task or self.task.done():
            self.task = asyncio.create_task(self.run())

    async def stop(self):
        task, self.task = self.task, None
        if task:
            task.cancel()
            with suppress(asyncio.CancelledError):
                await task
        self.alive = False

    def status(self):
        return {'running': bool(self.task and not self.task.done()), 'alive': self.alive, 'frames': self.index,
                'fed': self.fed, 'attached': self.queue is not None,
                'lag_s': self.lag(), 'dropped': self.dropped, 'mic_pid': self.mic_pid, 'worker_pid': self.worker_pid, **self.stats, 'error': self.last_error}

    # ── capturas que comparten el micrófono ──────────────────────────
    def attach(self, preroll=None):
        """Las tramas siguientes van a la captura. `preroll`: tramas ya leídas que la encabezan."""
        self.queue = asyncio.Queue(maxsize=2000)
        for frame in preroll or ():
            self.queue.put_nowait(frame)
        return self.queue

    def detach(self):
        self.queue = None

    def since(self, index):
        return [f for i, f in self.ring if i >= index]

    def noise(self):
        """Ruido de fondo de los últimos 8 s (para el umbral adaptativo de la captura)."""
        return noise_floor([f for _, f in self.ring])

    def mute(self, seconds=ECHO_TAIL):
        self.quiet_until = max(self.quiet_until, time.monotonic() + seconds)

    # ── bucle principal ──────────────────────────────────────────────
    async def run(self):
        backoff = 1
        while True:
            cfg = self.voice.settings()
            events = asyncio.Queue()
            try:
                async with engines.child(*engines.capture_args(cfg)) as mic, \
                        engines.child(*engines.ISOLATE, str(engines.PIPER), str(WORKER), str(engines.WAKE_MODEL),
                                      str(cfg['wake_threshold']), stdin=asyncio.subprocess.PIPE) as worker:
                    self.mic_pid, self.worker_pid = mic.pid, worker.pid
                    ready = json.loads(await asyncio.wait_for(worker.stdout.readline(), 60) or b'{}')
                    if not ready.get('ready'):
                        raise OSError('el detector no arrancó')
                    reader = asyncio.create_task(self.read_events(worker, events))
                    try:
                        self.alive, self.last_error, backoff = True, None, 1
                        self.fed = False
                        self.base = self.index
                        self.t_mic = (time.monotonic(), self.index)
                        self.voice.wake_changed()
                        await self.pump(mic, worker, events)
                    finally:
                        reader.cancel()
                        with suppress(asyncio.CancelledError):
                            await reader
            except asyncio.CancelledError:
                raise
            except (OSError, ValueError, TimeoutError, asyncio.IncompleteReadError) as e:
                self.last_error = 'El micrófono no está disponible' if not isinstance(e, ValueError) else str(e)
                self.log('escucha permanente interrumpida:', type(e).__name__)
            finally:
                self.alive = False
                self.mic_pid = self.worker_pid = None
                if self.queue:
                    self.queue.put_nowait(None)     # la captura en curso termina con «micrófono perdido»
                self.voice.wake_changed()
            await asyncio.sleep(backoff)
            backoff = min(30, backoff * 2)

    async def read_events(self, worker, events):
        while line := await worker.stdout.readline():
            with suppress(ValueError):
                events.put_nowait(json.loads(line))
        raise OSError('el detector terminó')

    def reset(self, worker):
        worker.stdin.write(b'R')
        self.fed = False
        self.base = self.index

    async def pump(self, mic, worker, events):
        while True:
            frame = await asyncio.wait_for(mic.stdout.readexactly(FRAME_BYTES), 2)
            if worker.returncode is not None:
                raise OSError('el detector terminó')
            self.index += 1
            self.ring.append((self.index, frame))
            if self.queue is not None:
                if not self.queue.full():
                    self.queue.put_nowait(frame)
                if self.fed:
                    self.reset(worker)
                continue
            if not self.voice.wake_allowed() or time.monotonic() < self.quiet_until:
                if self.fed:                         # estado limpio al volver: nada de audio a medias
                    self.reset(worker)
                    self.voice.wake_cancelled()
                else:
                    self.base = self.index
                while not events.empty():
                    events.get_nowait()
                continue
            worker.stdin.write(b'A' + frame)
            self.fed = True
            await worker.stdin.drain()
            while not events.empty():
                ev = events.get_nowait()
                if ev.get('early'):
                    self.stats['early'] += 1
                    asyncio.create_task(self.voice.wake_early())
                elif ev.get('miss'):
                    self.stats['missed'] += 1
                    asyncio.create_task(self.voice.wake_missed())
                elif ev.get('wake'):
                    self.stats['confirmed'] += 1
                    # Con confianza alta, la captura empieza tras el nombre y lo transcrito es la petición; si no,
                    # empieza justo antes del nombre y Kroko tiene que oírlo (segunda etapa).
                    trusted = ev.get('conf', 0) >= TRUST and 'end' in ev
                    at = ev['end'] if trusted else ev['start']
                    first = self.base + 1 + int(at * 1000 / FRAME_MS) - (0 if trusted else LEAD)
                    preroll = self.since(first)
                    self.reset(worker)
                    asyncio.create_task(self.voice.on_wake(preroll, trusted))
