"""Voice turn coordination in the core's asyncio event loop."""
import asyncio
import os
import re
import time
import traceback
import unicodedata
import sys
from pathlib import Path
from contextlib import asynccontextmanager, suppress

from core.behavior import NEUTRAL
from . import elevenlabs, engines, phonon, wake
from .audio import FRAME_BYTES, FRAME_MS, Endpoint, Phrases, mouth_frames, rms

DEMO = 'Hola, soy Rory. Puedo conversar contigo incluso sin conexión. ¿De qué hablamos hoy?'
DEMO_CLOUD = 'Hola, soy Rory. ¿Me estabas buscando? Qué casualidad… yo también a ti.'   # 71 caracteres
GREETINGS = {'oye', 'hola', 'hey', 'eh', 'ey', 'buenos', 'buenas', 'dias', 'tardes', 'noches', 'a', 'ver'}


def _plain(word):
    word = unicodedata.normalize('NFKD', word.lower())
    return ''.join(c for c in word if c.isalpha() and not unicodedata.combining(c))


def _sounds_like_rory(word):
    """El reconocedor escribe «Rory» de muchas formas (rory, rori, error, errory, glory, flori, rodi…, ver
    tests/results/fase5-wake.json). Se normaliza la fonética y se admite una edición respecto de «rori»."""
    w = _plain(word).replace('y', 'i')
    w = re.sub(r'^e(?=r)', '', w)                 # error → rror
    w = re.sub(r'^[fgptbc](?=[lr])', '', w)       # glory, flori, pruri, troy
    w = re.sub(r'(.)\1+', r'\1', w)               # rror → ror
    w = w.replace('l', 'r').replace('d', 'r')     # lori, rodi
    if not 2 <= len(w) <= 5:
        return False
    prev = list(range(5))
    for i, c in enumerate(w, 1):                  # distancia de edición con «rori»
        cur = [i]
        for j, t in enumerate('rori', 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (c != t)))
        prev = cur
    return prev[4] <= 1


def strip_name(text):
    """Texto tras el nombre (con saludo opcional delante); None si no se oyó el nombre al principio."""
    words = list(re.finditer(r'[^\W\d_]+', text))
    for i, m in enumerate(words[:4]):
        if _sounds_like_rory(m.group()):
            return text[m.end():].lstrip(' ,.;:!¡?…-').strip()
        if _plain(m.group()) not in GREETINGS:
            return None
    return None


class Voice:
    def __init__(self, core, log):
        self.core = core
        self.log = log
        self.state = 'reposo'
        self.task = self.job = self.idle = None
        self.end_capture = None
        self.ptt = False
        self.conv = None
        self.active_conv = None
        self.suspended = False
        self.thread_budget = None
        self.piper = engines.Piper()
        self.eleven = elevenlabs.Engine()
        self.error = None
        self.audio_pid = None
        self.hub = wake.Hub(self, log)
        self.wake_stats = {'accepted': 0, 'rejected': 0, 'name_only': 0}
        self.noise_floor = None     # ruido de fondo de la última toma (umbral adaptativo)
        self.early = False          # Rory apareció por un aviso temprano aún sin confirmar
        self.early_hidden = False

    def status(self):
        return {'state': self.state, 'mic': self.state == 'escucha', 'error': self.error,
                'suspended': self.suspended, 'thread_budget': self.thread_budget,
                'worker': self.piper.proc.pid if self.piper.proc else None,
                'asr_worker': engines.recognizer.proc.pid if engines.recognizer.proc else None,
                'conv': self.conv, 'audio_pid': self.audio_pid, 'wake_available': wake.available(),
                'tts': self.tts_status(),
                'wake': {**self.hub.status(), **self.wake_stats, 'allowed': self.wake_allowed(),
                         'gens': len(self.core.gens), 'task': self.task is not None}}

    def set_state(self, state, error=None):
        changed_mic = (state == 'escucha') != (self.state == 'escucha')
        self.state, self.error = state, error
        self.core.emit({'ev': 'voice.state', **self.status()})
        if changed_mic and self.core.avatar.visible:
            asyncio.create_task(self.mic_indicator())

    async def mic_indicator(self):
        seconds = self.settings()['max_listen_s'] + 1 if self.state == 'escucha' else 0
        await self.core.avatar.command('voice-mic', timeout=0.3, seconds=seconds)

    def settings(self):
        cfg = dict(self.core.settings['voice'])
        if self.thread_budget:
            cfg['threads'] = min(cfg['threads'], self.thread_budget)
            cfg['asr_threads'] = min(cfg['asr_threads'], self.thread_budget)
        return cfg

    async def cancel(self, *, interrupt=False, release=False):
        self.eleven.epoch += 1          # antes de nada: ninguna frase precargada abre ya su petición
        task, self.task = self.task, None
        self.job = None
        capturing = self.end_capture is not None
        if task and task is not asyncio.current_task():
            if interrupt:
                self.set_state('interrupción')
            task.cancel()
            with suppress(asyncio.CancelledError):
                await task
            self.end_capture = None
            if capturing and not self.core.gens:
                await self.core.director.finished(NEUTRAL, stopped=True)
            if self.state != 'reposo':
                self.set_state('reposo')
        if release:
            if self.idle:
                self.idle.cancel()
            await self.release()

    def start(self, operation, *args):
        self.task = asyncio.create_task(self.run(operation, args))

    async def run(self, operation, args):
        try:
            await operation(*args)
        except (OSError, ValueError, TimeoutError, asyncio.IncompleteReadError) as e:
            detail = str(e) if isinstance(e, ValueError) else 'El dispositivo o motor de audio dejó de responder'
            self.set_state('error', detail)
        except Exception as e:
            self.log('falló el trabajo de voz:', type(e).__name__,
                     ''.join(traceback.format_exception(e)) if os.environ.get('RORY_VOICE_DEBUG') else '')
            self.set_state('error', 'Falló la operación de voz')
        finally:
            if self.task is asyncio.current_task() or self.task is None:
                self.task = None
                if self.state != 'error':
                    self.set_state('reposo')
                self.schedule_unload()

    def schedule_unload(self):
        if self.idle:
            self.idle.cancel()
        if self.piper.proc or engines.recognizer.proc:
            delay = self.settings()['idle_s']
            loop = asyncio.get_running_loop()
            self.idle = loop.call_later(delay, lambda: asyncio.create_task(self.release()) if not self.task
                                        else None)

    async def release(self):
        await self.piper.close()
        await engines.recognizer.close()

    def listen(self, conv, automatic=True, test=False, ptt=False, wake=False, preroll=None, trusted=False):
        cfg = self.settings()
        if self.suspended or not cfg['mic_enabled']:
            raise ValueError('El micrófono de Rory está desactivado')
        self.conv = conv
        self.end_capture = asyncio.Event()
        self.ptt = ptt
        self.set_state('atención')
        self.start(self.capture, cfg, conv, automatic, test, self.end_capture, wake, preroll, trusted)

    @asynccontextmanager
    async def source(self, cfg, preroll=None):
        """Tramas de 30 ms: del micrófono compartido (escucha permanente) o de una captura propia temporal."""
        if self.hub.alive:
            queue = self.hub.attach(preroll)
            self.audio_pid = self.hub.mic_pid

            async def read():
                frame = await queue.get()
                if frame is None:
                    raise OSError('El micrófono dejó de entregar audio')
                return frame
            try:
                yield read
            finally:
                self.hub.detach()
        else:
            async with engines.child(*engines.capture_args(cfg)) as proc:
                self.audio_pid = proc.pid
                yield lambda: proc.stdout.readexactly(FRAME_BYTES)

    async def record(self, cfg, automatic, test, end_capture, preroll=None, limit=None):
        noise = (self.hub.noise() if self.hub.alive else None) or self.noise_floor
        endpoint = Endpoint(cfg['threshold'], cfg['silence_ms'], automatic, noise=noise)
        peak = 0.0
        async with self.source(cfg, preroll) as read_frame:
            self.set_state('escucha')
            limit = limit or (min(4, cfg['max_listen_s']) if test else cfg['max_listen_s'])
            try:
                async with asyncio.timeout(limit):
                    for _ in range(limit * 1000 // FRAME_MS + len(preroll or ())):
                        if end_capture.is_set():
                            break
                        read = asyncio.create_task(read_frame())
                        end = asyncio.create_task(end_capture.wait())
                        try:
                            done, _ = await asyncio.wait({read, end}, timeout=2,
                                                         return_when=asyncio.FIRST_COMPLETED)
                            if not done:
                                raise OSError('El micrófono dejó de entregar audio')
                            if end.done():
                                break
                            frame = read.result()
                        finally:
                            for task in (read, end):
                                if not task.done():
                                    task.cancel()
                            await asyncio.gather(read, end, return_exceptions=True)
                        if test:
                            peak = max(peak, rms(frame))
                        elif endpoint.feed(frame):
                            break
            except TimeoutError:
                pass
        if not test and endpoint.known:
            self.noise_floor = endpoint.noise
        self.audio_pid = None
        return endpoint, peak

    async def recognize(self, endpoint, cfg, conv):
        pcm = endpoint.result()
        if not pcm:
            raise ValueError('No se detectó voz')
        self.set_state('transcripción')
        started = time.monotonic()
        transcript = await engines.transcribe(pcm, cfg)
        info = {'ms': round((time.monotonic() - started) * 1000), 'audio_ms': len(pcm) // 32,
                'trailing_silence_ms': endpoint.quiet * FRAME_MS, 'noise': round(endpoint.noise),
                'gate': round(endpoint.gate()), 'false_starts': endpoint.false_starts}
        if not transcript or transcript.startswith(('[', '(')) and transcript.endswith((']', ')')):
            self.core.emit({'ev': 'voice.transcript', 'text': '', 'conv': conv, **info})
            raise ValueError('No se reconocieron palabras')
        self.core.emit({'ev': 'voice.transcript', 'text': transcript, 'conv': conv, **info})
        return transcript

    async def capture(self, cfg, conv, automatic, test, end_capture, wake=False, preroll=None, trusted=False):
        indicator = None
        rehide = False
        hidden = self.early_hidden if wake and self.early else self.core.avatar.visible is False
        self.early = False
        warm = None
        try:
            if not test:
                indicator = asyncio.create_task(self.attention())
                if engines.recognizer.available(cfg['asr_model']):
                    warm = asyncio.create_task(engines.recognizer.warm(cfg))   # carga mientras hablas
            endpoint, peak = await self.record(cfg, automatic, test, end_capture, preroll=preroll)
            if test:
                self.core.emit({'ev': 'voice.level', 'peak': round(peak), 'threshold': cfg['threshold']})
                return
            if not wake:
                transcript = await self.recognize(endpoint, cfg, conv)
            else:
                # Segunda etapa: salvo que el detector esté muy seguro (y entonces el audio empieza tras el nombre),
                # el reconocedor debe oír el nombre al principio. Si no, la activación se descarta en silencio
                # (nada llega a la IA) y el avatar vuelve a como estaba.
                try:
                    heard = await self.recognize(endpoint, cfg, conv)
                except ValueError:
                    heard = ''
                transcript = strip_name(heard)
                if trusted and transcript is None:
                    transcript = heard.lstrip(' ,.;:!¡?…-').strip()
                if transcript is None:
                    self.wake_stats['rejected'] += 1
                    self.core.emit({'ev': 'voice.wake', 'accepted': False})
                    rehide = hidden
                    return
                self.wake_stats['accepted'] += 1
                self.core.emit({'ev': 'voice.wake', 'accepted': True, 'name_only': not transcript})
                if not transcript:
                    # Solo el nombre: Rory aparece y espera la petición unos segundos.
                    self.wake_stats['name_only'] += 1
                    try:
                        endpoint, _ = await self.record(cfg, True, False, end_capture, limit=8)
                        heard = await self.recognize(endpoint, cfg, conv)
                    except ValueError:
                        return
                    transcript = strip_name(heard) or heard
            if indicator:
                await indicator
            previous = self.core.gens.get(conv)
            if previous and previous.cancel.is_set():
                await asyncio.wait({previous.task}, timeout=5)
            result = await self.core.send({'conv': conv, 'text': transcript}, from_voice=True)
            self.core.emit({'ev': 'voice.turn', 'conv': result['conv']})
        finally:
            self.audio_pid = None
            self.end_capture = None
            if warm:
                await asyncio.gather(warm, return_exceptions=True)
            if indicator and not indicator.done():
                indicator.cancel()
                with suppress(asyncio.CancelledError):
                    await indicator
            if self.task is asyncio.current_task() and not test and not self.core.gens and self.core.avatar.visible is not False:
                await self.core.director.finished(dict(NEUTRAL), stopped=True)
            if rehide and self.core.avatar.visible:
                await self.core.avatar.command('hide')

    # ── activación por nombre ────────────────────────────────────────
    def wake_allowed(self):
        cfg = self.core.settings['voice']
        return (cfg['wake'] and cfg['mic_enabled'] and not self.suspended and self.task is None
                and self.state in ('reposo', 'error') and not self.core.gens)

    def wake_changed(self):
        self.core.emit({'ev': 'voice.state', **self.status()})

    async def wake_early(self):
        """Aviso temprano del detector: Rory aparece y atiende mientras termina la frase."""
        async with self.core.voice_lock:
            if self.early or not self.wake_allowed():
                return
            self.early = True
            self.early_hidden = self.core.avatar.visible is False
        cfg = self.settings()
        if engines.recognizer.available(cfg['asr_model']):
            asyncio.create_task(self.prewarm(cfg))          # la carga coincide con el resto de la frase
        await self.attention()

    async def prewarm(self, cfg):
        with suppress(ValueError, OSError):
            await engines.recognizer.warm(cfg)
            self.schedule_unload()

    async def wake_missed(self):
        """La frase terminó sin confirmar el nombre: Rory vuelve a como estaba."""
        async with self.core.voice_lock:
            if not self.early or self.task:
                return
            self.early = False
            hidden = self.early_hidden
        if not self.core.gens:
            await self.core.director.finished(dict(NEUTRAL), stopped=True)
            if hidden and self.core.avatar.visible:
                await self.core.avatar.command('hide')

    def wake_cancelled(self):
        if self.early and not self.task:
            asyncio.create_task(self.wake_missed())

    async def on_wake(self, preroll=(), trusted=False):
        from .ipc import current_conv
        async with self.core.voice_lock:
            if not self.wake_allowed():
                return
            self.listen(current_conv(self.core, {}), automatic=True, wake=True, preroll=list(preroll),
                        trusted=trusted)

    async def apply_wake(self, restart=False):
        cfg = self.core.settings['voice']
        want = cfg['wake'] and cfg['mic_enabled'] and not self.suspended and wake.available()
        if self.hub.task and (restart or not want):
            await self.hub.stop()
        if want and not self.hub.task:
            self.hub.start()
        self.wake_changed()

    async def attention(self):
        if self.core.director.enabled() and self.core.avatar.visible is False:
            await self.core.avatar.command('show')
        await self.core.director.reading(think=False)

    def begin(self, gen):
        self.active_conv = gen.conv_id
        if (self.suspended or not self.core.settings['voice']['spoken']
                or self.core.settings['voice']['tts_mode'] == 'silent'):
            return
        cfg = self.settings()
        queue = asyncio.Queue(maxsize=12)
        job = (gen, Phrases(), queue)
        self.job = job
        self.conv = gen.conv_id
        self.set_state('pensamiento')
        self.start(self.respond, job, cfg)

    def owns(self, gen):
        return self.job is not None and self.job[0] is gen

    def feed(self, gen, text='', final=False):
        if not self.job or self.job[0] is not gen or gen.cancel.is_set():
            return
        _, phrases, queue = self.job
        for phrase in phrases.feed(text, final=final):
            # Reserve one slot for the end marker. Keep chat streaming under overload.
            if queue.qsize() >= queue.maxsize - 1:
                self.core.emit({'ev': 'voice.overload', 'conv': gen.conv_id})
                break
            queue.put_nowait(phrase)
        if final:
            queue.put_nowait(None)

    async def respond(self, job, cfg):
        """Frases en orden. La siguiente se sintetiza mientras suena la actual (sin huecos de síntesis)."""
        gen, _, queue = job
        ahead = following = speaking = None
        try:
            phrase = await queue.get()
            while phrase is not None and not gen.cancel.is_set():
                audio, ahead = ahead or asyncio.create_task(self.synthesize(phrase, cfg)), None
                speaking = asyncio.create_task(self.say(phrase, cfg, gen, audio=audio))
                following = asyncio.create_task(queue.get())
                done, _ = await asyncio.wait({speaking, following}, return_when=asyncio.FIRST_COMPLETED)
                if following in done:
                    nxt = following.result()
                    if nxt is not None:
                        ahead = asyncio.create_task(self.synthesize(nxt, cfg))
                    await speaking
                else:
                    await speaking
                    nxt = await following
                following = None
                phrase = nxt
        finally:
            for task in (speaking, ahead, following):
                if task and not task.done():
                    task.cancel()
                    with suppress(asyncio.CancelledError, Exception):
                        await task
                elif task is ahead and task and not task.cancelled() and not task.exception():
                    queued = task.result()[0]
                    if isinstance(queued, (elevenlabs.Job, phonon.Job)):
                        await queued.stop()
            if self.job is job:
                self.job = None

    def tts_status(self):
        cfg = self.core.settings['voice']
        mode = cfg['tts_mode']
        why = self.eleven.why_unavailable(cfg) if mode in ('auto', 'online') else None
        route = ('silent' if mode == 'silent' else 'local' if mode == 'offline'
                 else 'elevenlabs' if why is None else 'none' if mode == 'online' or not cfg['el_fallback'] else 'local')
        return {'mode': mode, 'route': route, 'unavailable': why, 'first_audio_ms': self.eleven.stats['first_audio_ms']}

    def provider_event(self, err=None, **extra):
        cfg = self.core.settings['voice']
        period, day = self.eleven.ledger.used(self.eleven.reset_unix())
        left = cfg['el_budget_period'] - period
        self.core.emit({'ev': 'voice.provider', 'provider': 'elevenlabs', 'error': str(err) if err else None,
                        'kind': err.kind if err else None, 'used_period': round(period, 1), 'used_day': round(day, 1),
                        'budget_left': round(left, 1),
                        'low': left <= cfg['el_budget_period'] * cfg['el_warn_pct'] / 100, **extra})

    def cache_key(self, phrase, cfg):
        return (phrase, cfg['el_voice_id'], self.eleven.model(cfg), cfg['el_stability'], cfg['el_similarity'],
                cfg['el_style'], cfg['el_speed'], cfg['el_speaker_boost'], cfg['el_tags'], cfg['el_tone'])

    async def synthesize(self, phrase, cfg, preview=False):
        """(pcm | Job, rate, alineación, s). ElevenLabs devuelve un Job en cuanto llega el primer audio."""
        t0 = time.monotonic()
        mode = cfg['tts_mode']
        if mode == 'silent':
            return b'', 22050, [], 0.0
        if mode in ('auto', 'online'):
            why = self.eleven.why_unavailable(cfg)
            attempted = why is None
            if attempted:
                key = self.cache_key(phrase, cfg) if preview else None
                if key in self.eleven.previews:            # «Probar voz» repetido: sin otra petición
                    self.eleven.stats['cache_hits'] += 1
                    pcm, phonemes = self.eleven.previews[key]
                    return pcm, elevenlabs.RATE, phonemes, 0.0
                job = elevenlabs.Job(self.eleven, phrase, cfg)
                job.cache_key = key
                try:
                    await job.started.wait()
                except asyncio.CancelledError:
                    await job.stop()
                    raise
                if job.got_audio:
                    self.provider_event(active=True)
                    return job, elevenlabs.RATE, None, time.monotonic() - t0
                err = job.error
                if err is None or err.kind == 'cancelled':
                    return b'', elevenlabs.RATE, [], 0.0
                self.eleven.failed(err)
                self.provider_event(err, fallback=mode == 'auto' and cfg['el_fallback'])
                self.log('ElevenLabs falló:', err.kind, str(err))
                why = str(err)
            configured = self.eleven.configured() and cfg['el_voice_id']
            if mode == 'online' or (configured and not cfg['el_fallback']):
                raise ValueError(why)
        if cfg['engine'] == 'piper' and cfg['voice'] == 'phonon-ximena':
            job = phonon.Job(phrase, cfg.get('threads', 1), cfg.get('phonon_gain_db', 0.0))
            try:
                await job.started.wait()
            except asyncio.CancelledError:
                await job.stop()
                raise
            if job.first_ms is not None:
                return job, phonon.RATE, None, time.monotonic() - t0
            await job.stop()
            self.log('Phonon sin audio. Respaldo Piper', str(job.error))
            cfg = dict(cfg, voice='es_MX-claude-high')
        synthesize = self.piper.synthesize if cfg['engine'] == 'piper' else engines.espeak
        pcm, rate, alignment = await synthesize(phrase, cfg)
        return pcm, rate, alignment, time.monotonic() - t0

    async def play_stream(self, job, cfg, gen, t0):
        """Reproduce mientras descarga: cada fragmento PCM va al reproductor y a los visemas del avatar."""
        local = isinstance(job, phonon.Job)
        provider = 'phonon' if local else 'elevenlabs'
        rate = phonon.RATE if local else elevenlabs.RATE
        aligner = elevenlabs.Aligner(rate) if local else job.aligner
        mouth = elevenlabs.Mouth(rate, cfg['volume'])
        frames = []
        collected = bytearray()
        pose = writer = None
        worker = str(Path(__file__).with_name('play_worker.py'))
        last = (-1, '', 0)
        reported = False
        aligned = False
        try:
            async with engines.child(sys.executable, worker, str(rate), cfg['sink'], str(cfg['volume']),
                                     stdin=asyncio.subprocess.PIPE) as proc:
                self.audio_pid = proc.pid

                async def feed():
                    nonlocal aligned
                    try:
                        while True:
                            item = await job.queue.get()
                            if item[0] == 'end':
                                break
                            _, pcm, alignment = item
                            aligned = aligned or bool(alignment)
                            aligner.add(alignment, len(pcm) // 2)
                            frames.extend(mouth.add(pcm, aligner.phonemes))
                            collected.extend(pcm)
                            if pcm:
                                proc.stdin.write(pcm)
                                await proc.stdin.drain()
                    finally:
                        with suppress(Exception):
                            proc.stdin.close()

                writer = asyncio.create_task(feed())
                index = 0
                while True:
                    # El reproductor espera audio en silencio si la red va lenta: margen amplio, no infinito.
                    line = await asyncio.wait_for(proc.stdout.readline(), 20)
                    if not line:
                        break
                    stamp, pos = map(float, line.split())
                    if not reported and pos > 0:
                        reported = True
                        self.set_state('reproducción')
                        if gen and self.core.avatar.visible and self.core.director.state != 'conversación':
                            pose = asyncio.create_task(self.core.director.speaking())
                        self.core.emit({'ev': 'voice.playback', 'ms': round((stamp - t0) * 1000),
                                        'provider': provider})
                    while index < len(frames) and frames[index][0] <= pos:
                        last, index = frames[index], index + 1
                    offset, name, weight = last
                    if (gen and self.core.settings['avatar']['enabled'] and self.core.avatar.visible
                            and pos > 0 and pos - offset < 0.1 and time.monotonic() - stamp < 0.1):
                        await self.core.avatar.command('voice-mouth', timeout=0.05, name=name, weight=weight)
                await writer
                if await proc.wait():
                    raise ValueError('PipeWire-Pulse no pudo reproducir la voz. Comprueba la salida seleccionada')
        finally:
            if writer and not writer.done():
                writer.cancel()
                with suppress(asyncio.CancelledError, Exception):
                    await writer
            if not job.future.done():
                await job.stop()
            self.audio_pid = None
            self.hub.mute()
            if pose and not pose.done():
                pose.cancel()
                with suppress(asyncio.CancelledError):
                    await pose
            if gen and self.core.avatar.visible:
                await self.core.avatar.command('voice-mouth', timeout=0.10, name='', weight=0)
        self.core.emit({'ev': 'voice.synthesis', 'provider': provider, 'ms': job.first_ms,
                        'wait_ms': round((time.monotonic() - t0) * 1000), 'audio_ms': round(len(collected) * 500 / rate),
                        'aligned': aligned, 'credits': job.credits})
        if local:
            if job.error:
                raise ValueError('Se interrumpió Phonon') from job.error
            return
        err = job.error
        if err and err.kind != 'cancelled':
            # Cortado a mitad: lo ya sonado no se repite; las frases siguientes usan el respaldo si procede.
            self.eleven.failed(err)
            self.log('ElevenLabs se interrumpió:', err.kind, str(err))
        elif job.cache_key and not err:
            self.eleven.previews[job.cache_key] = (bytes(collected), list(job.aligner.phonemes))
            while len(self.eleven.previews) > 8:
                self.eleven.previews.popitem(last=False)
        self.provider_event(err if err and err.kind != 'cancelled' else None, credits=job.credits)

    async def say(self, phrase, cfg, gen=None, audio=None):
        self.set_state('respuesta')
        t0 = time.monotonic()
        try:
            pcm, rate, alignment, synth_s = await (audio or self.synthesize(phrase, cfg, preview=gen is None))
        finally:
            if audio and not audio.done():
                audio.cancel()
        if isinstance(pcm, (elevenlabs.Job, phonon.Job)):
            if gen and gen.cancel.is_set():
                await pcm.stop()
                return
            return await self.play_stream(pcm, cfg, gen, t0)
        if not pcm or gen and gen.cancel.is_set():
            return
        self.core.emit({'ev': 'voice.synthesis', 'ms': round(synth_s * 1000), 'wait_ms': round((time.monotonic() - t0) * 1000),
                        'audio_ms': round(len(pcm) * 500 / rate), 'aligned': bool(alignment)})
        pose = None
        worker = str(Path(__file__).with_name('play_worker.py'))
        frames = iter(mouth_frames(pcm, rate, alignment, cfg['volume']))
        pending = next(frames, None)
        last = (-1, '', 0)
        reported = False
        try:
            async with engines.child(sys.executable, worker, str(rate), cfg['sink'], str(cfg['volume']),
                                     stdin=asyncio.subprocess.PIPE) as proc:
                proc.stdin.write(pcm)
                proc.stdin.close()
                async with asyncio.timeout(len(pcm) / (2 * rate) + 5):
                    self.audio_pid = proc.pid
                    while line := await proc.stdout.readline():
                        stamp, pos = map(float, line.split())
                        if not reported and pos > 0:
                            reported = True
                            self.set_state('reproducción')
                            if (gen and self.core.avatar.visible and
                                    self.core.director.state != 'conversación'):
                                pose = asyncio.create_task(self.core.director.speaking())
                            self.core.emit({'ev': 'voice.playback', 'ms': round((stamp - t0) * 1000)})
                        while pending and pending[0] <= pos:
                            last, pending = pending, next(frames, None)
                        offset, name, weight = last
                        if (gen and self.core.settings['avatar']['enabled'] and self.core.avatar.visible
                                and pos > 0 and pos - offset < 0.1 and time.monotonic() - stamp < 0.1):
                            await self.core.avatar.command('voice-mouth', timeout=0.05, name=name, weight=weight)
                    if await proc.wait():
                        raise ValueError('PipeWire-Pulse no pudo reproducir la voz. Comprueba la salida seleccionada')
        finally:
            self.audio_pid = None
            self.hub.mute()
            if pose and not pose.done():
                pose.cancel()
                with suppress(asyncio.CancelledError):
                    await pose
            if gen and self.core.avatar.visible:
                await self.core.avatar.command('voice-mouth', timeout=0.10, name='', weight=0)
