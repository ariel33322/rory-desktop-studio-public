#!/usr/bin/env python3
"""Regression tests with offline fixtures. No microphone, speakers or sockets required."""
import asyncio
import json
import copy
import struct
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from contextlib import asynccontextmanager
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from core import config, paths, service
from voice import engines, ipc, wake
from voice.controller import strip_name
from voice.audio import FRAME_BYTES, Endpoint, Phrases, mouth_frames, read_wav, wav_bytes

VOICE = struct.pack('<h', 3000) * (FRAME_BYTES // 2)
QUIET = bytes(FRAME_BYTES)


class SignalTests(unittest.TestCase):
    def test_bounded_preroll_and_endpoint(self):
        endpoint = Endpoint(300, 300)
        for _ in range(100):
            self.assertFalse(endpoint.feed(QUIET))
        self.assertEqual(len(endpoint.before), 10)
        for _ in range(8):      # MIN_VOICED: 240 ms de voz
            self.assertFalse(endpoint.feed(VOICE))
        for _ in range(9):
            self.assertFalse(endpoint.feed(QUIET))
        self.assertTrue(endpoint.feed(QUIET))
        self.assertEqual(len(endpoint.result()), 25 * FRAME_BYTES)

    def test_manual_ignores_trailing_silence(self):
        endpoint = Endpoint(300, 300, False)
        for frame in [VOICE] * 3 + [QUIET] * 40:
            self.assertFalse(endpoint.feed(frame))
        self.assertEqual(endpoint.result(), VOICE * 3 + QUIET * 10)

    def test_threshold_adapts_to_loud_room(self):
        # Ganancia alta: ruido ≈ 2800 RMS frente a un umbral fijo de 350 (sesión real). La toma debe cerrarse.
        noise = [struct.pack('<h', v) * (FRAME_BYTES // 2) for v in (2400, 3200, 2800, 2600, 3000)]
        loud = struct.pack('<h', 12000) * (FRAME_BYTES // 2)
        endpoint = Endpoint(350, 300)
        frames = noise * 4 + [loud] * 20 + noise * 4
        ended = [endpoint.feed(f) for f in frames]
        self.assertTrue(any(ended))
        self.assertGreater(endpoint.noise, 2000)
        self.assertIn(loud * 20, endpoint.result())

    def test_short_noise_burst_is_a_false_start(self):
        endpoint = Endpoint(300, 300, noise=50)
        for f in [VOICE] * 3 + [QUIET] * 30:
            self.assertFalse(endpoint.feed(f))
        self.assertEqual(endpoint.false_starts, 1)
        self.assertEqual(endpoint.frames, [])
        ended = [endpoint.feed(f) for f in [VOICE] * 12 + [QUIET] * 12]
        self.assertTrue(ended[-1])
        self.assertIn(VOICE * 12, endpoint.result())

    def test_known_noise_skips_warmup(self):
        endpoint = Endpoint(300, 300, noise=100)
        for f in [VOICE] * 3:
            endpoint.feed(f)
        self.assertTrue(endpoint.frames)

    def test_noise_does_not_start_transcription(self):
        endpoint = Endpoint(300, 300)
        for frame in [VOICE, QUIET] * 24:
            endpoint.feed(frame)
        self.assertEqual(endpoint.result(), b'')

    def test_wav_roundtrip(self):
        self.assertEqual(read_wav(wav_bytes(VOICE)), (VOICE, 16000))

    def test_incremental_markdown(self):
        phrases = Phrases()
        self.assertEqual(list(phrases.feed('Hola. Siguiente p. ej. CPU. ')), ['Hola.', 'Siguiente por ejemplo ce pe u.'])
        self.assertEqual(list(phrases.feed('``')), [])
        self.assertEqual(list(phrases.feed('`bash\nrm datos\n`')), [])
        self.assertEqual(list(phrases.feed('``\nLee [el manual](https://rory.test). ', final=True)), ['Lee el manual.'])

    def test_long_url_does_not_leak_into_speech(self):
        phrases = Phrases()
        self.assertEqual(list(phrases.feed('https://rory.test/' + 'x' * 720)), [])
        self.assertEqual(list(phrases.feed('y' * 200 + ' Fin.', final=True)), ['Fin.'])

    def test_pcm_alignment_and_mute(self):
        pcm = VOICE * 4
        aligned = list(mouth_frames(pcm, 16000, [('e', 1280), ('u', 640)]))
        self.assertEqual([name for _, name, _ in aligned], ['ee', 'ee', 'ou'])
        self.assertTrue(all(weight == 0 for _, _, weight in mouth_frames(pcm, 16000, volume=0)))
        self.assertTrue(all(name == 'aa' for _, name, _ in mouth_frames(pcm, 16000)))

    def test_wake_name_variants(self):
        self.assertEqual(strip_name('Rory, ¿qué hora es?'), '¿qué hora es?')
        self.assertEqual(strip_name('Oye Rory, ¿me ayudas?'), '¿me ayudas?')
        self.assertEqual(strip_name('Hola, Rodi.'), '')
        self.assertEqual(strip_name('Buenos días, Rori. ¿Qué tal?'), '¿Qué tal?')
        self.assertIsNone(strip_name('Ahora no puedo.'))
        self.assertIsNone(strip_name('La historia de Rory.'))   # el nombre debe ir al principio

    def test_visemes_stress_and_bilabials(self):
        frames = list(mouth_frames(struct.pack('<h', 3000) * 2560, 16000, [('ˈ', 640), ('o', 640), ('m', 640), ('a', 640)]))
        self.assertEqual([name for _, name, _ in frames], ['oh', 'oh', '', 'aa'])
        self.assertLess(frames[0][2], frames[1][2])      # la marca de acento abre algo menos que la vocal
        self.assertEqual(frames[2][2], 0)                 # labios juntos en /m/

    def test_whisper_window_and_loop_trimming(self):
        self.assertEqual(engines.audio_ctx(3), 768)          # por debajo de 768 Whisper repite la frase
        self.assertEqual(engines.audio_ctx(40), 1500)
        loop = 'La vigencia es de 8 meses. La vigencia es de 8 meses. La vigencia es'
        self.assertEqual(engines.dedupe(loop), 'La vigencia es de 8 meses.')
        self.assertEqual(engines.dedupe('Hola. ¿Qué tal? Bien.'), 'Hola. ¿Qué tal? Bien.')

    def test_voice_config_safe_defaults(self):
        settings = copy.deepcopy(config.DEFAULTS)
        settings['voice'].update(mic_enabled='yes', spoken=1, sink='0', engine=[], volume=3)
        config.validate(settings)
        self.assertEqual([settings['voice'][k] for k in ('mic_enabled', 'spoken', 'sink', 'engine', 'volume')],
                         [False, False, '', 'piper', 1.0])


class TurnTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        tmp = self.enterContext(tempfile.TemporaryDirectory(prefix='rory-voice-test-'))
        root = Path(tmp)
        self.enterContext(patch.multiple(paths, CONFIG=root / 'config', DATA=root / 'data',
                                         STATE=root / 'state', RUNTIME=root / 'run', LOG=root / 'state/log',
                                         LLAMA_SOCK=root / 'run/llama.sock',
                                         PERSONAS=root / 'config/personas', DB=root / 'data/db',
                                         SETTINGS=root / 'config/settings.json'))
        self.enterContext(patch.object(engines.Recognizer, 'available', staticmethod(lambda model='kroko-es': False)))
        self.core = service.Core()
        self.core.settings.patch({'ai': {'simulate': True, 'context': {'summaries': False}},
                                  'voice': {'mic_enabled': True, 'spoken': True},
                                  'avatar': {'enabled': False}})
        self.core.avatar.visible = False
        self.events = []
        self.core.emit = self.events.append
        self.phrases = []
        # Some test sandboxes prohibit the loop's cross-thread socket wakeup.
        # A test-only clock lets the real simulated-provider thread deliver data.
        async def wake_loop():
            while True:
                await asyncio.sleep(0.025)
        self.wakeup = asyncio.create_task(wake_loop())
        loop = asyncio.get_running_loop()
        submit = loop.run_in_executor
        pool = self.enterContext(ThreadPoolExecutor(max_workers=2))
        self.enterContext(patch.object(loop, 'run_in_executor',
                                       side_effect=lambda executor, fn, *args: submit(executor or pool, fn, *args)))

        async def say(text, cfg, gen=None, audio=None):
            if audio:
                await audio
            self.phrases.append((text, gen))
        async def synthesize(text, cfg):
            return b'', 16000, [], 0
        self.core.voice.say = say
        self.core.voice.synthesize = synthesize

    async def asyncTearDown(self):
        await self.core.voice.cancel(release=True)
        for job in self.core.gens.values():
            job.cancel.set()
        await asyncio.gather(*(job.task for job in self.core.gens.values()), return_exceptions=True)
        self.core.router.shutdown()
        self.core.store.db.close()
        self.wakeup.cancel()
        await asyncio.gather(self.wakeup, return_exceptions=True)

    async def complete(self, gen):
        await asyncio.wait_for(gen.task, 8)
        if self.core.voice.task:
            await asyncio.wait_for(self.core.voice.task, 3)

    async def test_text_and_voice_share_conversation(self):
        conv = self.core.store.conv_create()['id']
        transcript = 'Explícame cómo funciona Linux.'
        async def transcribe(pcm, cfg):
            self.assertIn(VOICE, pcm)
            return transcript

        @asynccontextmanager
        async def capture(*_):
            reader = asyncio.StreamReader()
            reader.feed_data(QUIET * 10 + VOICE * 12 + QUIET * 40)
            reader.feed_eof()
            yield SimpleNamespace(stdout=reader, pid=99)

        with patch.object(engines, 'child', capture), patch.object(engines, 'transcribe', transcribe):
            await ipc.listen(self.core, {'cmd': 'voice.listen', 'conv': conv})
            await asyncio.wait_for(self.core.voice.task, 3)
            gen = self.core.foreground
            await self.complete(gen)
        self.assertEqual(self.core.store.messages(conv)[0]['content'], transcript)
        self.assertTrue(self.phrases)
        self.assertTrue(all(owner is gen for _, owner in self.phrases))
        states = [e['state'] for e in self.events if e['ev'] == 'voice.state']
        self.assertIn('escucha', states)
        self.assertIn('transcripción', states)
        self.assertEqual(self.core.avatar.visible, False)
        self.core.settings['voice']['spoken'] = False
        count = len(self.phrases)
        await self.core.send({'conv': conv, 'text': 'Gracias'})
        await self.complete(self.core.foreground)
        self.assertEqual(len(self.phrases), count)
        self.assertEqual(len(self.core.store.messages(conv)), 4)

    async def test_cancellation_discards_queued_phrases(self):
        started = asyncio.Event()
        async def blocked(text, cfg, gen=None, audio=None):
            self.phrases.append((text, gen))
            started.set()
            await asyncio.Future()
        self.core.voice.say = blocked
        gen = SimpleNamespace(conv_id=1, cancel=asyncio.Event())
        self.core.voice.begin(gen)
        self.core.voice.feed(gen, 'Primera frase. Segunda frase. ', final=True)
        await asyncio.wait_for(started.wait(), 2)
        await self.core.voice.cancel(interrupt=True)
        self.assertEqual([text for text, _ in self.phrases], ['Primera frase.'])
        self.assertEqual(self.core.voice.state, 'reposo')
        self.assertIsNone(self.core.voice.job)

    async def test_next_phrase_synthesized_during_playback(self):
        log = []
        async def synthesize(text, cfg):
            log.append(('síntesis', text))
            await asyncio.sleep(0.05)
            return b'x', 16000, [], 0.05
        async def say(text, cfg, gen=None, audio=None):
            await audio
            log.append(('suena', text))
            await asyncio.sleep(0.2)
            log.append(('fin', text))
        self.core.voice.synthesize = synthesize
        self.core.voice.say = say
        gen = SimpleNamespace(conv_id=1, cancel=asyncio.Event())
        self.core.voice.begin(gen)
        self.core.voice.feed(gen, 'Primera frase. Segunda frase. ', final=True)
        await asyncio.wait_for(self.core.voice.task, 3)
        self.assertLess(log.index(('síntesis', 'Segunda frase.')), log.index(('fin', 'Primera frase.')))
        self.assertEqual([t for k, t in log if k == 'suena'], ['Primera frase.', 'Segunda frase.'])

    async def test_capture_stopped_before_start(self):
        await ipc.listen(self.core, {'cmd': 'voice.ptt.down'})
        self.assertIsNotNone(self.core.voice.end_capture)
        await self.core.voice.cancel(interrupt=True)
        self.assertIsNone(self.core.voice.end_capture)
        self.assertEqual(self.core.voice.state, 'reposo')

    async def test_suspension_and_resume(self):
        await ipc.profile(self.core, {'mode': 'suspended'})
        with self.assertRaises(ValueError):
            await ipc.listen(self.core, {'cmd': 'voice.listen'})
        await ipc.profile(self.core, {'mode': 'reduced'})
        self.assertEqual(self.core.voice.settings()['threads'], 1)

    async def test_missing_audio_device_recovers(self):
        @asynccontextmanager
        async def failure(*_):
            raise FileNotFoundError()
            yield
        with patch.object(engines, 'child', failure):
            await ipc.listen(self.core, {'cmd': 'voice.listen'})
            await self.core.voice.task
        self.assertEqual(self.core.voice.state, 'error')
        self.assertFalse(self.core.voice.status()['mic'])
        self.assertIsNone(self.core.voice.task)

    def shared_mic(self, frames):
        hub = self.core.voice.hub
        hub.alive = True
        hub.mic_pid = 77
        def attach(preroll=False):
            queue = asyncio.Queue()
            for frame in frames:
                queue.put_nowait(frame)
            hub.queue = queue
            return queue
        hub.attach = attach

    async def wake_turn(self, heard, trusted=False):
        conv = self.core.store.conv_create()['id']
        self.core.voice.active_conv = conv
        self.core.settings['voice']['wake'] = True
        heard = list(heard)
        async def transcribe(pcm, cfg):
            return heard.pop(0)
        self.shared_mic(([QUIET] * 10 + [VOICE] * 12 + [QUIET] * 40) * 3)
        with patch.object(engines, 'transcribe', transcribe):
            await self.core.voice.on_wake(trusted=trusted)
            await asyncio.wait_for(self.core.voice.task, 3)
            if self.core.foreground:
                await self.complete(self.core.foreground)
        return conv

    async def test_wake_false_activation_is_discarded(self):
        conv = await self.wake_turn(['Ahora no puedo, luego te llamo.'])
        self.assertEqual(self.core.store.messages(conv), [])
        self.assertEqual(self.core.voice.wake_stats['rejected'], 1)
        self.assertEqual(self.core.voice.state, 'reposo')
        self.assertIn({'ev': 'voice.wake', 'accepted': False}, self.events)

    async def test_wake_with_request(self):
        conv = await self.wake_turn(['Rory, ¿qué hora es?'])
        self.assertEqual(self.core.store.messages(conv)[0]['content'], '¿qué hora es?')
        self.assertEqual(self.core.voice.wake_stats['accepted'], 1)

    async def test_wake_trusted_detector_sends_request_without_name(self):
        # Con confianza alta, el audio empieza tras el nombre: lo transcrito es la petición.
        conv = await self.wake_turn(['¿Qué hora es?'], trusted=True)
        self.assertEqual(self.core.store.messages(conv)[0]['content'], '¿Qué hora es?')
        self.assertEqual(self.core.voice.wake_stats['accepted'], 1)

    async def test_wake_name_then_request(self):
        conv = await self.wake_turn(['Rory.', 'Pon algo de música.'])
        self.assertEqual(self.core.store.messages(conv)[0]['content'], 'Pon algo de música.')
        self.assertEqual(self.core.voice.wake_stats['name_only'], 1)

    async def test_wake_detector_muted_while_speaking(self):
        voice = self.core.voice
        self.core.settings['voice']['wake'] = True
        self.assertTrue(voice.wake_allowed())
        voice.state = 'reproducción'
        self.assertFalse(voice.wake_allowed())
        voice.state = 'reposo'
        hub = voice.hub
        written = []
        async def drain():
            pass
        worker = SimpleNamespace(returncode=None, stdin=SimpleNamespace(write=written.append, drain=drain))

        def mic(n):
            frames = asyncio.StreamReader()
            frames.feed_data(VOICE * n)
            frames.feed_eof()
            return SimpleNamespace(stdout=frames)
        hub.mute(10)
        with self.assertRaises(asyncio.IncompleteReadError):
            await hub.pump(mic(6), worker, asyncio.Queue())
        self.assertFalse(any(w.startswith(b'A') for w in written))   # en silencio forzado no se alimenta
        hub.quiet_until = 0
        calls = []
        async def on_wake(preroll=(), trusted=False):
            calls.append(len(preroll))
        voice.on_wake = on_wake
        events = asyncio.Queue()
        events.put_nowait({'wake': True, 'conf': 0.9, 'start': 0.03})
        with self.assertRaises(asyncio.IncompleteReadError):
            await hub.pump(mic(3), worker, events)
        await asyncio.sleep(0)
        self.assertEqual(len(calls), 1)
        self.assertGreaterEqual(calls[0], 1)                       # el audio desde el nombre encabeza la captura
        self.assertEqual(hub.stats['confirmed'], 1)
        self.assertIn(b'R', written)

    async def test_wake_early_then_missed_restores_hidden_avatar(self):
        voice = self.core.voice
        self.core.settings['voice']['wake'] = True
        self.core.settings['avatar']['enabled'] = True
        sent = []
        async def command(cmd, **kw):
            sent.append(cmd)
            if cmd == 'show':
                self.core.avatar.visible = True
            if cmd == 'hide':
                self.core.avatar.visible = False
            return {'ok': True, 'result': {}}
        self.core.avatar.command = command
        self.core.avatar.visible = False
        await voice.wake_early()
        self.assertEqual(sent[0], 'show')
        self.assertTrue(voice.early)
        await voice.wake_missed()
        self.assertFalse(voice.early)
        self.assertEqual(sent[-1], 'hide')
        self.assertFalse(self.core.avatar.visible)

    async def test_piper_serializes_overlapping_requests(self):
        # La siguiente frase puede pedirse antes de que termine la síntesis actual (ver respond()).
        out = asyncio.StreamReader()
        loop = asyncio.get_running_loop()

        def write(data):
            n = len(json.loads(data)['text']) * 2
            loop.call_later(0.02, out.feed_data, json.dumps({'bytes': n, 'rate': 22050, 'alignment': []}).encode()
                            + b'\n' + bytes(n))
        async def drain():
            pass
        proc = SimpleNamespace(returncode=None, stdout=out, stdin=SimpleNamespace(write=write, drain=drain))
        async def spawn(*a, **kw):
            return proc
        piper = engines.Piper()
        cfg = {'voice': 'es_MX-claude-high', 'threads': 1, 'speed': 1.0}
        with patch.object(engines, 'spawn', spawn), patch.object(engines, 'voice_installed', lambda v: True):
            a, b = await asyncio.gather(piper.synthesize('uno', cfg), piper.synthesize('cuatro', cfg))
        self.assertEqual((len(a[0]), len(b[0])), (6, 12))

    async def test_child_reaped_on_cancel(self):
        ready = asyncio.Future()
        async def run():
            async with engines.child(sys.executable, '-c', 'import time; time.sleep(30)') as proc:
                ready.set_result(proc.pid)
                await proc.wait()
        task = asyncio.create_task(run())
        pid = await asyncio.wait_for(ready, 2)
        task.cancel()
        with self.assertRaises(asyncio.CancelledError):
            await task
        self.assertFalse(Path(f'/proc/{pid}').exists())


if __name__ == '__main__':
    unittest.main(verbosity=2)
