"""Local audio adapters. Workers receive audio/text by inherited pipes and memfd."""
import asyncio
import json
import os
import re
import shutil
from contextlib import asynccontextmanager
from pathlib import Path

from core.paths import RUNTIME_BIN
from . import phonon
from .audio import RATE, VOICES, read_wav, wav_bytes

ROOT = RUNTIME_BIN / 'voice'
KOKORO = ROOT / 'kokoro'
DORA_PYTHON = KOKORO / 'venv/bin/python'
PIPER = ROOT / 'venv/bin/python'
WHISPER = ROOT / 'whisper/build/bin/whisper-cli'
WAKE_MODEL = ROOT / 'wake'
SUPERTONIC = ROOT / 'supertonic'
ASR_DIRS = {'kroko-es': ('kroko', ROOT / 'asr-kroko', 'encoder.onnx'),
            'nemo-es': ('nemo', ROOT / 'asr-nemo', 'model.int8.onnx')}
WORKERS = {'kokoro': Path(__file__).with_name('dora_worker.py'),
           'piper': Path(__file__).with_name('piper_worker.py'),
           'supertonic': Path(__file__).with_name('supertonic_worker.py')}


def voice_model(name):
    engine, _, _ = VOICES[name]
    if engine == 'phonon':
        return phonon.MODEL / 'model.q8.gguf'
    if engine == 'kokoro':
        return KOKORO / 'models/kokoro-v1.0.cpu-u8.onnx'
    return ROOT / 'voices' / (name + '.onnx') if engine == 'piper' else SUPERTONIC / 'tts.json'


def voice_installed(name):
    if VOICES[name][0] == 'phonon':
        return phonon.installed()
    if VOICES[name][0] == 'kokoro':
        return all(p.is_file() for p in (DORA_PYTHON, WORKERS['kokoro'], voice_model(name),
                                         KOKORO / 'voices/voices-v1.0.bin'))
    return PIPER.is_file() and voice_model(name).is_file()
ISOLATE = ('unshare', '-rn', '--', 'nice', '-n', '10')


async def spawn(*args, stdin=None, pass_fds=()):
    # Shield process creation so cancellation cannot lose the PID.
    task = asyncio.create_task(asyncio.create_subprocess_exec(
        *args, stdin=stdin if stdin is not None else asyncio.subprocess.DEVNULL,
        stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL, pass_fds=pass_fds))
    try:
        return await asyncio.shield(task)
    except asyncio.CancelledError:
        proc = await task
        await terminate(proc)
        raise


async def terminate(proc):
    if proc.returncode is None:
        try:
            proc.kill()
        except ProcessLookupError:
            pass
    # A full StreamReader transport can otherwise hang wait().
    if proc.stdout:
        await proc.stdout.read()
    await proc.wait()


@asynccontextmanager
async def child(*args, **kw):
    proc = await spawn(*args, **kw)
    try:
        yield proc
    finally:
        await terminate(proc)


def capture_args(settings):
    target = settings['source'] or 'auto'
    return ['pw-cat', '--record', '--raw', '--rate', str(RATE),
            '--channels', '1', '--format', 's16', '--target', target, '--latency', '40ms',
            '--properties', 'node.dont-reconnect=true', '-']


def audio_ctx(seconds):
    """Ventana del codificador de Whisper ajustada al audio (1500 = 30 s), en múltiplos de 64.

    Con la ventana completa, una frase de 4 s tardaba ~7 s en este equipo (tiny, un hilo). Por debajo de 768
    (~15 s) Whisper entra en bucle y repite la frase: ese es el mínimo (tests/results/fase5-asr.json)."""
    return min(1500, max(768, -(-int(seconds * 50 + 64) // 64) * 64))


def dedupe(text):
    """Quita las frases repetidas seguidas (bucle de Whisper) y una repetición final truncada."""
    parts = re.split(r'(?<=[.!?…])\s+', text.strip())
    out = []
    for part in parts:
        key = re.sub(r'\W+', ' ', part.lower()).strip()
        if out and key and key == re.sub(r'\W+', ' ', out[-1].lower()).strip():
            continue
        out.append(part)
    if len(out) > 1:
        first = re.sub(r'\W+', ' ', out[0].lower()).strip()
        last = re.sub(r'\W+', ' ', out[-1].lower()).strip()
        if last and first.startswith(last):
            out.pop()
    return ' '.join(out)


class Recognizer:
    """Kroko o NeMo en un proceso aislado y persistente. Se precarga al empezar a escuchar (la carga, ~2 s, coincide con
    el habla) y se libera tras `idle_s` sin uso, igual que la síntesis."""
    def __init__(self):
        self.proc = None
        self.key = None
        self.lock = asyncio.Lock()

    @staticmethod
    def available(model='kroko-es'):
        if model not in ASR_DIRS:
            return False
        _, d, probe = ASR_DIRS[model]
        return PIPER.is_file() and (d / probe).is_file()

    async def warm(self, settings):
        async with self.lock:
            engine, d, _ = ASR_DIRS[settings['asr_model']]
            key = (engine, settings['asr_threads'])
            if self.proc and self.proc.returncode is None and self.key == key:
                return
            await self._close()
            proc = await spawn(*ISOLATE, str(PIPER), str(Path(__file__).with_name('asr_worker.py')), engine,
                               str(d), str(settings['asr_threads']), stdin=asyncio.subprocess.PIPE)
            try:
                ready = json.loads(await asyncio.wait_for(proc.stdout.readline(), 30) or b'{}')
            except (ValueError, TimeoutError):
                ready = {}
            if not ready.get('ready'):
                await terminate(proc)
                raise ValueError('El reconocimiento de voz no arrancó. Comprueba la instalación')
            self.proc, self.key = proc, key

    async def transcribe(self, pcm, settings):
        if not self.available(settings['asr_model']):
            raise ValueError('Instala el modelo de reconocimiento con bin/setup-voice')
        await self.warm(settings)
        async with self.lock:
            proc = self.proc
            try:
                async with asyncio.timeout(30):
                    proc.stdin.write(json.dumps({'bytes': len(pcm)}).encode() + b'\n' + pcm)
                    await proc.stdin.drain()
                    return json.loads(await proc.stdout.readline())['text']
            except asyncio.CancelledError:
                await self._close()
                raise
            except (OSError, ValueError, KeyError, TimeoutError):
                await self._close()
                raise ValueError('El reconocimiento de voz no respondió') from None

    async def _close(self):
        if self.proc:
            proc, self.proc = self.proc, None
            await terminate(proc)

    async def close(self):
        async with self.lock:
            await self._close()


recognizer = Recognizer()


async def transcribe(pcm, settings):
    if settings['asr_model'] in ASR_DIRS:
        return await recognizer.transcribe(pcm, settings)
    model = ROOT / 'models' / f'ggml-{settings["asr_model"]}.bin'
    if not WHISPER.is_file() or not model.is_file():
        raise ValueError('Instala whisper.cpp y el modelo indicado en la guía de voz')
    with os.fdopen(os.memfd_create('rory-mic'), 'w+b') as audio:
        audio.write(wav_bytes(pcm))
        audio.flush()
        audio.seek(0)
        async with child(*ISOLATE, str(WHISPER), '-m', str(model), '-f', f'/proc/self/fd/{audio.fileno()}',
                         '-ng', '-nt', '-t', str(settings['asr_threads']), '-l', settings['language'],
                         '-ac', str(audio_ctx(len(pcm) / 32000)),
                         pass_fds=(audio.fileno(),)) as proc:
            output, _ = await asyncio.wait_for(proc.communicate(), 90)
            if proc.returncode:
                raise ValueError('Whisper no pudo transcribir. Comprueba el modelo y unshare -rn true')
    return dedupe(output.decode(errors='replace'))


STUDIO_DIR = Path.home() / '.local/share/rory-voice-studio'
STUDIO_WORKER = Path.home() / '.local/share/rory-voice-studio-app/worker.py'


def _studio_json(path):
    with path.open('rb') as f:
        value = json.loads(f.read(16385))
    if not isinstance(value, dict):
        raise ValueError('Perfil de voz no válido')
    return value


def _previous_voice():
    # Studio snapshots only synthesis fields. Never restore a provider or credentials.
    backups = STUDIO_DIR / 'backups'
    for path in sorted(backups.glob('*.json'), reverse=True)[:5]:
        try:
            record = _studio_json(path)
            v = record['voice']
            profile = record.get('studio')
            if (v['voice'] in VOICES and v['engine'] == 'piper'
                    and 0.65 <= v['speed'] <= 1.6 and 0 <= v['volume'] <= 1
                    and (profile is None or isinstance(profile, dict))):
                return v['voice'], v['speed'], v['volume'], profile
        except (ValueError, TypeError, KeyError, OSError):
            continue


class Piper:
    """A single warm model. The controller owns its idle timer and cancellation.

    One request at a time: the controller synthesises the next phrase while the current one plays, and that
    request may arrive before the current synthesis finishes (two readers on one pipe would fail)."""
    def __init__(self):
        self.proc = None
        self.key = None
        self.last_voice = None
        self.lock = asyncio.Lock()

    async def close(self):
        if self.proc:
            proc, self.proc = self.proc, None
            await terminate(proc)

    async def synthesize(self, text, settings):
        async with self.lock:
            if settings['voice'] == 'phonon-ximena':
                return await phonon.render(text, settings.get('threads', 1),
                                           settings.get('phonon_gain_db', 0.0))
            if settings['voice'] != 'ef_dora':
                return await self._synthesize(text, settings)
            try:
                profile = await asyncio.to_thread(_studio_json, STUDIO_DIR / 'active.json')
            except FileNotFoundError:
                self.last_voice = None
                return await self._synthesize(text, settings)
            except (ValueError, OSError):
                profile = None

            # Validate and render in Studio's isolated worker, outside the event loop.
            # The controller applies volume at playback, including mouth animation.
            speed, volume = settings['speed'], settings['volume']
            if profile is not None:
                try:
                    result = await self._synthesize(text, settings, profile)
                    self.last_voice = ('ef_dora', speed, volume, profile)
                    return result
                except (OSError, ValueError):
                    await self.close()

            previous = self.last_voice or await asyncio.to_thread(_previous_voice)
            if previous:
                voice, old_speed, old_volume, old_profile = previous
                if old_profile != profile or profile is None:
                    try:
                        fallback = dict(settings, voice=voice, speed=old_speed)
                        result = await self._synthesize(text, fallback, old_profile)
                        settings['volume'] = old_volume  # per-turn copy, never saved
                        return result
                    except (OSError, ValueError):
                        await self.close()
            return await self._synthesize(text, settings)

    async def _synthesize(self, text, settings, profile=None):
        engine, sid, _ = VOICES[settings['voice']]
        model = voice_model(settings['voice'])
        if not voice_installed(settings['voice']):
            raise ValueError('Instala la voz indicada en la guía de voz')
        target = model if engine == 'piper' else model.parent
        interpreter = (str(PIPER),)
        if engine == 'kokoro':
            target = KOKORO
            interpreter = (str(DORA_PYTHON), '-IB')
        worker = STUDIO_WORKER if profile is not None else WORKERS[engine]
        key = (engine, target, settings['threads'], worker)
        if not self.proc or self.proc.returncode is not None or self.key != key:
            await self.close()
            self.proc = await spawn(*ISOLATE, *interpreter, str(worker), str(target),
                                    str(settings['threads']), stdin=asyncio.subprocess.PIPE)
            self.key = key
        request = {'text': text, 'speed': settings['speed']}
        if profile is not None:
            request['profile'] = dict(profile, speed=settings['speed'])
        if engine == 'supertonic':
            request.update(sid=sid, steps=settings.get('steps', 5))
        proc = self.proc
        try:
            async with asyncio.timeout(90 if profile is not None else 25):
                proc.stdin.write((json.dumps(request) + '\n').encode())
                await proc.stdin.drain()
                header = json.loads(await proc.stdout.readline())
                if header.get('error'):
                    raise ValueError('El perfil de Studio no produjo audio')
                size, rate = header['bytes'], header['rate']
                if not 0 <= size <= 4_000_000 or size % 2 or not 8000 <= rate <= 48000:
                    raise ValueError('Formato de audio inesperado')
                return await proc.stdout.readexactly(size), rate, header['alignment']
        except asyncio.CancelledError:
            await self.close()
            raise
        except (OSError, ValueError, TimeoutError, asyncio.IncompleteReadError):
            await self.close()
            raise ValueError('La voz no respondió. Comprueba la instalación y unshare -rn true') from None


async def espeak(text, settings):
    if not shutil.which('espeak-ng'):
        raise ValueError('eSpeak NG no está disponible')
    pitch = str(settings['pitch'])
    speed = str(round(175 * settings['speed']))
    async with child(*ISOLATE, 'espeak-ng', '--stdin', '--stdout', '-v', 'es+f3', '-s', speed,
                     '-p', pitch, stdin=asyncio.subprocess.PIPE) as proc:
        data, _ = await asyncio.wait_for(proc.communicate(text.encode()), 20)
        if proc.returncode:
            raise ValueError('eSpeak NG no pudo sintetizar')
    pcm, rate = read_wav(data)
    return pcm, rate, []


async def devices():
    async with child('pw-dump') as proc:
        raw, _ = await asyncio.wait_for(proc.communicate(), 5)
        if proc.returncode:
            raise ValueError('PipeWire no está disponible')
    result = {'source': [], 'sink': []}
    for obj in json.loads(raw):
        props = obj.get('info', {}).get('props', {})
        kind = {'Audio/Source': 'source', 'Audio/Sink': 'sink'}.get(props.get('media.class'))
        name = props.get('node.name')
        if kind and name:
            result[kind].append([name, props.get('node.description', name)])
    return result
