#!/usr/bin/env python3
"""ElevenLabs (fase 6) contra un servidor falso local. Sin clave real, sin créditos, sin altavoces."""
import asyncio
import json
import sys
import tempfile
import time
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from core import paths, secrets, service  # noqa: E402
from voice import elevenlabs as el, engines, ipc  # noqa: E402
from voice.controller import DEMO_CLOUD  # noqa: E402
import fake_elevenlabs as fake  # noqa: E402

CFG = {'el_voice_id': 'voz123', 'el_model': 'eleven_v4_turbo', 'el_stability': 0.5, 'el_similarity': 0.75,
       'el_style': 0.2, 'el_speed': 1.0, 'el_speaker_boost': True, 'el_tags': True, 'el_tone': '',
       'el_budget_period': 7000, 'el_budget_day': 300, 'el_warn_pct': 20}


CFG.update(el_external_consent=True, tts_mode='auto')


class TextTests(unittest.TestCase):
    def test_llm_directions_never_spoken(self):
        raw = 'Hola [susurra] cariño *se ríe* {"emocion":"alegria"} ¿qué tal?'
        self.assertEqual(el.prepare(raw, 'eleven_multilingual_v2'), 'Hola cariño ¿qué tal?')
        self.assertEqual(el.prepare('[laughs]', 'eleven_v4'), '')

    def test_tags_only_from_rory_and_only_for_tag_models(self):
        self.assertEqual(el.prepare('Jajaja, qué tierno.', 'eleven_v4_turbo'), '[laughs], qué tierno.')
        self.assertEqual(el.prepare('Jajaja, qué tierno.', 'eleven_flash_v2_5'), 'Jajaja, qué tierno.')
        self.assertEqual(el.prepare('Jajaja.', 'eleven_v4', tags=False), 'Jajaja.')
        self.assertEqual(el.prepare('Hola.', 'eleven_v4', tone='mischievously'), '[mischievously] Hola.')
        self.assertEqual(el.prepare('Hola.', 'eleven_multilingual_v2', tone='mischievously'), 'Hola.')

    def test_cost_estimate(self):
        self.assertEqual(el.estimate('a' * 100, 'eleven_v4_turbo'), 50)
        self.assertEqual(el.estimate('a' * 100, 'eleven_v4'), 100)
        self.assertLessEqual(el.estimate(el.prepare(DEMO_CLOUD, 'eleven_v4'), 'eleven_v4'), 80)

    def test_parser_framings_split_anywhere(self):
        objs = [{'audio_base64': 'AAA=', 'n': i} for i in range(3)]
        for framing in ('\n'.join(json.dumps(o) for o in objs),
                        ''.join(f'data: {json.dumps(o)}\n\n' for o in objs),
                        json.dumps(objs)):
            p = el.Parser()
            got = []
            for i in range(0, len(framing), 7):
                got += p.feed(framing[i:i + 7].encode())
            self.assertEqual([o['n'] for o in got], [0, 1, 2], framing[:20])

    def test_aligner_cumulative_and_relative(self):
        for relative in (False, True):
            a = el.Aligner(1000)
            a.add({'characters': list('ma'), 'character_start_times_seconds': [0, 0.1],
                   'character_end_times_seconds': [0.1, 0.2]}, 200)
            base = 0 if relative else 0.2
            a.add({'characters': list('jo'), 'character_start_times_seconds': [base, base + 0.1],
                   'character_end_times_seconds': [base + 0.1, base + 0.2]}, 200)
            self.assertEqual([p for p, _ in a.phonemes], ['m', 'a', 'x', 'o'])
            self.assertEqual(sum(n for _, n in a.phonemes), 400)

    def test_mouth_incremental_closes_on_bilabial(self):
        m = el.Mouth(1000, 1)
        pcm = fake.tone(0.4)[:800]                     # 400 muestras a «1000 Hz»
        out = m.add(pcm, [('m', 120), ('a', 280)])
        self.assertEqual(len(out), 10)
        self.assertEqual(out[0][1:], ('', 0))
        self.assertEqual(out[-1][1], 'aa')


class Base(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        tmp = Path(self.enterContext(tempfile.TemporaryDirectory(prefix='rory-el-test-')))
        self.enterContext(patch.multiple(paths, CONFIG=tmp / 'config', DATA=tmp / 'data', STATE=tmp / 'state',
                                         RUNTIME=tmp / 'run', LOG=tmp / 'state/log', LLAMA_SOCK=tmp / 'run/llama.sock',
                                         PERSONAS=tmp / 'config/personas', DB=tmp / 'data/db',
                                         SETTINGS=tmp / 'config/settings.json'))
        for d in ('config', 'data', 'state', 'run'):
            (tmp / d).mkdir(parents=True, exist_ok=True)
        self.server = fake.Fake()
        self.addCleanup(self.server.close)
        self.enterContext(patch.object(el, 'BASE', self.server.url))
        self.enterContext(patch.dict('os.environ', {'RORY_ELEVENLABS_API_KEY': fake.KEY}))
        secrets._cache.clear()
        self.engine = el.Engine()


class EngineTests(Base):
    def collect(self, text='Hola, soy Rory y hoy me siento muy juguetona.', cfg=None):
        chunks = []
        credits = self.engine.stream(text, dict(CFG, **(cfg or {})), lambda p, a: chunks.append((p, a)), el.Cancel())
        return chunks, credits

    async def test_stream_audio_alignment_and_request(self):
        self.engine.refresh(('models',))
        chunks, credits = await asyncio.to_thread(self.collect)
        pcm = b''.join(p for p, _ in chunks)
        self.assertEqual(len(pcm), self.server.sent_audio)
        self.assertTrue(all(a for _, a in chunks))
        method, path, body = self.server.tts_requests()[0]
        self.assertTrue(path.startswith('/v1/text-to-speech/voz123/stream/with-timestamps?output_format=pcm_24000'))
        self.assertEqual(body['model_id'], 'eleven_v4_turbo')
        self.assertEqual(body['language_code'], 'es')
        self.assertNotIn('style', body['voice_settings'])           # el modelo no admite style
        self.assertEqual(credits, round(len(body['text']) * 0.5, 1))
        period, day = self.engine.ledger.used()
        self.assertEqual((period, day), (credits, credits))

    async def test_relative_and_sse_framings(self):
        for mode in ('ok_relative', 'sse'):
            self.server.set(mode=mode)
            chunks, _ = await asyncio.to_thread(self.collect)
            a = el.Aligner()
            for p, al in chunks:
                a.add(al, len(p) // 2)
            total = sum(n for _, n in a.phonemes)
            self.assertAlmostEqual(total / el.RATE, a.audio_s, delta=0.05, msg=mode)

    async def test_errors_are_classified_without_leaking_key(self):
        expect = {'401': 'auth', '402': 'credits', '403': 'permission', '404': 'voice', '422': 'bad_request',
                  '429': 'rate', '500': 'server'}
        for mode, kind in expect.items():
            self.server.set(mode=mode)
            with self.assertRaises(el.ElError) as cm:
                await asyncio.to_thread(self.collect)
            self.assertEqual(cm.exception.kind, kind, mode)
            self.assertNotIn(fake.KEY, str(cm.exception))
        self.assertEqual(self.engine.ledger.used()[0], 0)            # rechazadas: no se cuentan

    async def test_no_key_and_network_down(self):
        with patch.dict('os.environ', {'RORY_ELEVENLABS_API_KEY': ''}), patch.object(secrets, 'get', lambda p: None):
            with self.assertRaises(el.ElError) as cm:
                await asyncio.to_thread(self.collect)
            self.assertEqual(cm.exception.kind, 'no_key')
        with patch.object(el, 'BASE', 'http://127.0.0.1:9'):
            with self.assertRaises(el.ElError) as cm:
                await asyncio.to_thread(self.collect)
            self.assertEqual(cm.exception.kind, 'network')
        self.engine.failed(cm.exception)
        self.assertIn('pausa', self.engine.why_unavailable(CFG))

    async def test_budget_blocks_before_any_request(self):
        with self.assertRaises(el.ElError) as cm:
            await asyncio.to_thread(self.collect, 'a' * 700)            # 350 créditos > 300 diarios
        self.assertEqual(cm.exception.kind, 'budget')
        self.assertEqual(self.server.tts_requests(), [])

    async def test_cancel_closes_connection_quickly(self):
        self.server.set(mode='slow')
        cancel = el.Cancel()
        got = []
        fut = asyncio.get_running_loop().run_in_executor(
            None, self.engine.stream, 'Una frase bastante larga para tardar.', dict(CFG), lambda p, a: got.append(p), cancel)
        while not got:
            await asyncio.sleep(0.01)
        t0 = time.monotonic()
        cancel.set()
        with self.assertRaises(el.ElError) as cm:
            await fut
        self.assertEqual(cm.exception.kind, 'cancelled')
        self.assertLess(time.monotonic() - t0, 0.3)

    async def test_auth_failure_blocks_until_key_changes(self):
        self.server.set(mode='401')
        with self.assertRaises(el.ElError) as cm:
            await asyncio.to_thread(self.collect)
        self.engine.failed(cm.exception)
        self.assertFalse(self.engine.available(CFG))
        with patch.dict('os.environ', {'RORY_ELEVENLABS_API_KEY': fake.KEY + 'x'}):
            self.assertTrue(self.engine.available(CFG))

    async def test_refresh_catalog_persists_and_filters(self):
        errors = await asyncio.to_thread(self.engine.refresh)
        self.assertEqual(errors, {})
        self.assertEqual([m['id'] for m in self.engine.catalog], ['eleven_v4_turbo', 'eleven_multilingual_v2'])
        self.assertEqual(self.engine.voice_list[0]['name'], 'Rory Mercury Español Latino')
        self.assertEqual(self.engine.account['character_limit'], 10000)
        again = el.Engine()
        self.assertEqual(len(again.catalog), 2)
        self.assertFalse(any(r[0] == 'POST' for r in self.server.requests))   # consultas: nunca síntesis
        stored = ''.join(f.read_text() for f in paths.STATE.glob('elevenlabs-*.json'))
        self.assertNotIn(fake.KEY, stored)

    async def test_calibration_compares_account_and_estimate(self):
        await asyncio.to_thread(self.engine.refresh, ('subscription',))
        await asyncio.to_thread(self.collect)                          # ~23 créditos estimados
        self.server.set()
        import fake_elevenlabs as f
        orig = f.Handler.do_GET

        def more(h):
            if h.path.startswith('/v1/user/subscription'):
                h.server.requests.append(('GET', h.path, None))
                return h._json(200, {'character_count': 1250, 'character_limit': 10000,
                                     'next_character_count_reset_unix': int(time.time()) + 86400})
            return orig(h)
        with patch.object(f.Handler, 'do_GET', more):
            await asyncio.to_thread(self.engine.refresh, ('subscription',))
        c = self.engine.calib
        self.assertEqual(c['account_delta'], 50)
        self.assertGreater(c['local_delta'], 0)

    def test_secret_provider_registered(self):
        self.assertIn('elevenlabs', secrets.PROVIDERS)
        d = secrets.describe('elevenlabs')
        self.assertTrue(d['configured'])
        self.assertNotIn(fake.KEY, json.dumps(d))


class FakeProc:
    """Reproductor simulado: recibe PCM por stdin y emite «stamp pos» como play_worker."""
    def __init__(self, rate):
        self.rate = rate
        self.received = bytearray()
        self.first_write = None
        self.stdout = asyncio.StreamReader()
        self.pid = 4242
        outer = self

        class Stdin:
            def write(self, data):
                if outer.first_write is None:
                    outer.first_write = time.monotonic()
                outer.received.extend(data)
                outer.stdout.feed_data(f'{time.monotonic()} {len(outer.received) / 2 / rate * 0.5}\n'.encode())

            async def drain(self):
                await asyncio.sleep(0)

            def close(self):
                if not outer.stdout.at_eof():
                    outer.stdout.feed_data(f'{time.monotonic()} {len(outer.received) / 2 / rate}\n'.encode())
                    outer.stdout.feed_eof()
        self.stdin = Stdin()

    async def wait(self):
        return 0


class ControllerTests(Base):
    async def asyncSetUp(self):
        await super().asyncSetUp()
        self.enterContext(patch.object(engines.Recognizer, 'available', staticmethod(lambda model='kroko-es': False)))
        self.core = service.Core()
        self.core.settings.patch({'ai': {'simulate': True}, 'avatar': {'enabled': False},
                                  'voice': {'spoken': True, 'tts_mode': 'auto', 'el_external_consent': True, 'el_voice_id': 'voz123'}})
        self.core.avatar.visible = False
        self.events = []
        self.core.emit = self.events.append
        self.voice = self.core.voice
        self.voice.eleven.ledger = el.Ledger(paths.STATE / 'usage.json')
        self.local = []

        async def local(text, cfg):
            self.local.append(text)
            return b'\x01\x00' * 1600, 16000, []
        self.voice.piper.synthesize = local
        self.procs = []
        from contextlib import asynccontextmanager

        @asynccontextmanager
        async def child(*args, **kw):
            proc = FakeProc(int(args[2]))
            self.procs.append(proc)
            yield proc
        self.enterContext(patch.object(engines, 'child', child))

    async def asyncTearDown(self):
        await self.voice.cancel(release=True)
        self.core.router.shutdown()
        self.core.store.db.close()

    def cfg(self, **kw):
        c = self.voice.settings()
        c.update(el_external_consent=True, tts_mode='auto')
        c.update(kw)
        return c

    async def test_streaming_starts_before_download_ends(self):
        self.server.set(delay=0.25)
        t0 = time.monotonic()
        await self.voice.say('Hola, soy Rory. Hoy estoy de muy buen humor contigo.', self.cfg())
        proc = self.procs[0]
        self.assertEqual(proc.rate, el.RATE)
        self.assertEqual(len(proc.received), self.server.sent_audio)
        self.assertLess(proc.first_write - t0, 0.5)                    # el resto tarda ≥0,75 s en llegar
        syn = [e for e in self.events if e['ev'] == 'voice.synthesis'][-1]
        self.assertEqual(syn['provider'], 'elevenlabs')
        self.assertTrue(syn['aligned'])
        self.assertEqual(self.local, [])

    async def test_auto_falls_back_to_local_and_online_reports(self):
        self.server.set(mode='402')
        await self.voice.say('Hola.', self.cfg(tts_mode='auto'))
        self.assertEqual(self.local, ['Hola.'])
        ev = [e for e in self.events if e['ev'] == 'voice.provider'][-1]
        self.assertEqual(ev['kind'], 'credits')
        self.assertTrue(ev['fallback'])
        await self.voice.say('Otra.', self.cfg(tts_mode='auto'))       # bloqueado: ya no lo intenta
        self.assertEqual(len(self.server.tts_requests()), 1)
        with self.assertRaises(ValueError):
            await self.voice.say('Hola.', self.cfg(tts_mode='online'))
        with self.assertRaises(ValueError):
            await self.voice.say('Sin respaldo.', self.cfg(tts_mode='auto', el_fallback=False))

    async def test_offline_and_silent_never_touch_network(self):
        await self.voice.say('Hola.', self.cfg(tts_mode='offline'))
        self.assertEqual(self.local, ['Hola.'])
        self.core.settings.patch({'voice': {'tts_mode': 'silent'}})
        gen = SimpleNamespace(conv_id=1, cancel=asyncio.Event())
        self.voice.begin(gen)
        self.assertIsNone(self.voice.job)
        with self.assertRaises(ValueError):
            await ipc.preview(self.core, {})
        self.assertEqual(self.server.requests, [])

    async def test_mid_stream_drop_keeps_audio_and_pauses_provider(self):
        self.server.set(mode='drop')
        await self.voice.say('Una frase que se corta a la mitad por la red.', self.cfg())
        self.assertGreater(len(self.procs[0].received), 0)
        self.assertIn('pausa', self.voice.eleven.why_unavailable(self.cfg()))
        await self.voice.say('Siguiente.', self.cfg())
        self.assertEqual(self.local, ['Siguiente.'])

    async def test_preview_cached_and_settings_status_offline(self):
        st = await ipc.el_status(self.core, {})
        self.assertEqual(self.server.requests, [])                      # abrir ajustes: sin red ni audio
        self.assertLessEqual(st['test_cost'], 40)
        for _ in range(2):
            await ipc.preview(self.core, {})
            await asyncio.wait_for(self.voice.task, 5)
        self.assertEqual(len(self.server.tts_requests()), 1)
        self.assertEqual(self.voice.eleven.stats['cache_hits'], 1)
        self.assertEqual(self.server.tts_requests()[0][2]['text'], DEMO_CLOUD)

    async def test_interrupt_cancels_stream(self):
        self.server.set(mode='slow')
        gen = SimpleNamespace(conv_id=1, cancel=asyncio.Event())
        self.voice.begin(gen)
        self.voice.feed(gen, 'Primera frase larga que se va a interrumpir. Segunda frase. ', final=True)
        while not self.procs or not self.procs[0].received:
            await asyncio.sleep(0.02)
        t0 = time.monotonic()
        await self.voice.cancel(interrupt=True)
        self.assertLess(time.monotonic() - t0, 0.5)
        await asyncio.sleep(1.8)
        self.assertEqual(self.server.completed, 0)                     # el servidor no llegó a terminar
        self.assertEqual(len(self.server.tts_requests()), 1)           # la segunda frase no se pidió

    async def test_full_response_pipelined(self):
        gen = SimpleNamespace(conv_id=1, cancel=asyncio.Event())
        self.voice.begin(gen)
        self.voice.feed(gen, 'Primera frase. Segunda frase. Tercera frase.', final=True)
        await asyncio.wait_for(self.voice.task, 10)
        self.assertEqual([r[2]['text'] for r in self.server.tts_requests()],
                         ['Primera frase.', 'Segunda frase.', 'Tercera frase.'])
        self.assertEqual(len(self.procs), 3)
        self.assertEqual(self.server.aborted, 0)


if __name__ == '__main__':
    unittest.main(verbosity=2)
