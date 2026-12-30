"""Phonon local. El modelo y sus iteradores viven en un único hilo del núcleo."""
import asyncio
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from contextlib import suppress
from importlib.util import find_spec

from core.paths import RUNTIME_BIN

ROOT = RUNTIME_BIN / 'voice/phonon'
MODEL = ROOT / 'es'
VOICE = ROOT / 'ximena.safetensors'
RATE = 24000
_executor = ThreadPoolExecutor(max_workers=1, thread_name_prefix='phonon')
_model = None


def installed():
    return (find_spec('numpy') is not None and any((ROOT / 'ptts').glob('_ptts*.so'))
            and all(p.is_file() for p in (VOICE, MODEL / 'model.q8.gguf', MODEL / 'config.json',
                                           MODEL / 'tokenizer.json', MODEL / 'default-voice.safetensors')))


def _pcm16(chunk, gain_db):
    """Ganancia en float, rodilla suave y una sola conversión a PCM S16LE."""
    import numpy as np
    gain_db = max(0.0, min(12.0, float(gain_db)))
    samples = np.clip(chunk, -1.0, 1.0)
    if gain_db:
        samples *= 10 ** (gain_db / 20)
        # Sin normalización por bloque. Se preservan las pausas y la continuidad.
        peak = np.abs(samples)
        mask = peak > 0.80
        if mask.any():
            limited = 0.80 + 0.15 * np.tanh((peak[mask] - 0.80) / 0.15)
            samples[mask] = np.copysign(limited, samples[mask])
    return np.rint(samples * 32767).astype('<i2').tobytes()


def _chunks(text, threads, gain_db):
    global _model
    if _model is None:
        if str(ROOT) not in sys.path:
            sys.path.insert(0, str(ROOT))
        import ptts
        ptts.set_num_threads(threads)
        model = ptts.TTS(model=str(MODEL), device='cpu', quant='q8', lang='es')
        model.add_voice('Ximena', VOICE)
        if model.sample_rate != RATE or model.device != 'cpu':
            raise ValueError('Formato o dispositivo de Phonon incorrecto')
        _model = model
    with _model.stream(text, voice='Ximena') as stream:
        for chunk in stream:
            if chunk.size:
                yield _pcm16(chunk, gain_db)


class Job:
    credits = 0
    first_ms = None
    error = None

    def __init__(self, text, threads=1, gain_db=0.0):
        self.queue = asyncio.Queue(maxsize=6)
        self.started = asyncio.Event()
        self.future = asyncio.create_task(self._produce(text, threads, gain_db))

    async def _produce(self, text, threads, gain_db):
        loop = asyncio.get_running_loop()
        start = time.monotonic()
        chunks = _chunks(text, threads, gain_db)
        try:
            while (pcm := await loop.run_in_executor(_executor, next, chunks, None)) is not None:
                if self.first_ms is None:
                    self.first_ms = round((time.monotonic() - start) * 1000)
                await self.queue.put(('pcm', pcm, None))
                self.started.set()
        except Exception as exc:
            self.error = exc
        finally:
            await loop.run_in_executor(_executor, chunks.close)
        self.started.set()
        await self.queue.put(('end',))

    async def stop(self):
        self.future.cancel()
        with suppress(asyncio.CancelledError):
            await self.future


async def render(text, threads=1, gain_db=0.0):
    """Compatibilidad con herramientas que necesitan un WAV completo."""
    job = Job(text, threads, gain_db)
    pcm = bytearray()
    try:
        while (item := await job.queue.get())[0] != 'end':
            pcm.extend(item[1])
        if job.error or not pcm:
            raise ValueError('Falló Phonon') from job.error
        return bytes(pcm), RATE, []
    finally:
        await job.stop()
