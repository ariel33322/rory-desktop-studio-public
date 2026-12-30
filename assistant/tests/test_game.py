#!/usr/bin/env python3
"""Compañera de juego (core/game.py): qué se captura, permiso, ritmo, encargos, fallos y parada. Sin red, pantalla ni sonido."""
import asyncio
import io
import json
import os
import sys
import tempfile
import threading
import types
import unittest
from pathlib import Path
from unittest import mock

TMP = tempfile.TemporaryDirectory(prefix='rory-juego-')
os.environ.update(RORY_HOME=TMP.name, RORY_RUNTIME=TMP.name + '/r', RORY_SECRETS_BACKEND='file')
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from core import config, game, paths, providers  # noqa: E402

paths.ensure()
WIN = {'address': '0x1', 'pid': 7, 'initialClass': 'steam_app_1', 'class': 'steam_app_1', 'title': 'Juego', 'mapped': True, 'hidden': False,
       'monitor': 0, 'at': [0, 0], 'size': [1920, 1080], 'fullscreen': 2, 'focusHistoryID': 0, 'workspace': {'id': 1}, 'floating': False}
MON = {'id': 0, 'x': 0, 'y': 0, 'width': 1920, 'height': 1080, 'scale': 1, 'transform': 0,
       'activeWorkspace': {'id': 1}, 'specialWorkspace': {'name': ''}}
TARGET = game.identity(WIN)


def solid_jpeg(color):
    from PIL import Image
    buf = io.BytesIO()
    Image.new('RGB', (320, 180), color).save(buf, format='JPEG', quality=80)
    return buf.getvalue()


def desk(active=WIN, clients=(WIN,), layer='rory-bar', **mon):
    data = {'activewindow': active, 'clients': list(clients), 'monitors': [{**MON, **mon}],
            'layers': {'eDP-1': {'levels': {'3': [{'namespace': layer}]}}}}
    return mock.patch.object(game, 'query', data.__getitem__)


class Place(unittest.TestCase):
    def test_only_the_game_in_use(self):
        with desk():
            self.assertEqual(game.place(TARGET), (0, 0, 1920, 1080))
        with desk({**WIN, 'at': [1500, 100], 'size': [800, 600], 'fullscreen': 0}):
            self.assertEqual(game.place(TARGET), (1500, 100, 420, 600))      # lo que sale del monitor no se pide
        other = {**WIN, 'address': '0x2', 'title': 'Banco'}
        for d in (desk(other, (WIN, other)), desk(layer='rory-chat'), desk(layer='rory-assistant-notice'),
                  desk(layer='rory-crimson-control'), desk(layer='hyprlock'), desk(layer='pinentry-qt'),
                  desk(specialWorkspace={'name': 'special:x'}), desk(activeWorkspace={'id': 2}),
                  desk({**WIN, 'title': 'Contraseña'})):
            with d:
                self.assertIsNone(game.place(TARGET))
        with desk(clients=()), self.assertRaises(game.Gone):
            game.place(TARGET)

    def test_floating_or_pinned_cover_pauses_capture(self):
        windowed = {**WIN, 'fullscreen': 0, 'at': [0, 0], 'size': [1280, 720]}
        overlay_float = {'address': '0x9', 'pid': 9, 'initialClass': 'brave', 'class': 'brave', 'title': 'Chat',
                         'mapped': True, 'hidden': False, 'floating': True, 'pinned': False,
                         'workspace': {'id': 1}, 'at': [200, 200], 'size': [400, 300], 'focusHistoryID': 1}
        far_float = {**overlay_float, 'at': [1300, 0]}
        pinned = {**overlay_float, 'pinned': True, 'workspace': {'id': 2}}
        with desk(windowed, (windowed, overlay_float)):
            self.assertIsNone(game.place(TARGET))                           # flotante encima del juego en ventana
        with desk(windowed, (windowed, far_float)):
            self.assertEqual(game.place(TARGET), (0, 0, 1280, 720))         # flotante al lado sin solapar
        with desk(WIN, (WIN, overlay_float)):
            self.assertEqual(game.place(TARGET), (0, 0, 1920, 1080))        # fullscreen exclusivo tapa flotantes normales
        with desk(WIN, (WIN, pinned)):
            self.assertIsNone(game.place(TARGET))                           # ventana fijada (pinned) sí tapa fullscreen

    def test_list_hides_secrets_and_puts_games_first(self):
        a = {**WIN, 'address': '0x3', 'initialClass': 'brave', 'class': 'brave', 'fullscreen': 0}
        k = {**WIN, 'address': '0x4', 'class': 'org.keepassxc.KeePassXC'}
        with desk(clients=(a, k, {**WIN, 'fullscreen': 0, 'focusHistoryID': 9})):
            self.assertEqual([w['address'] for w in game.listing()], ['0x1', '0x3'])


class Voice:
    task, suspended = None, False

    def __init__(self):
        self.said = []

    def log(self, *a): pass
    def settings(self): return {'tts_mode': 'auto'}
    def say(self): pass
    def start(self, op, text, cfg): self.said.append((text, cfg['tts_mode']))


class Base(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.events, self.unloaded = [], []
        settings = config.Settings()
        settings.data['ai'].update(mode='auto')
        settings.data['ai']['cloud'].update(provider='gemini', external_consent='gemini')
        self.core = types.SimpleNamespace(settings=settings, desk_writers={1}, ui_visible=True, gens={}, voice=Voice(), emit=self.events.append,
                                          router=types.SimpleNamespace(llama=types.SimpleNamespace(unload=self.unloaded.append)))
        self.core.game = self.s = game.Session(self.core)

    def comments(self):
        return [e['text'] for e in self.events if e['ev'] == 'desk.game.comment']


class Run(Base):
    async def go(self, every, comment, wait=0.3, frame=lambda t: b'\xff\xd8', nudge=False):
        with desk(), mock.patch.object(game, 'frame', frame), mock.patch.object(self.s, 'comment', comment):
            self.s.begin(TARGET, 'gemini-x', 'Juego', every, 30)
            if nudge:
                self.s.nudge.set()
            await asyncio.sleep(wait)

    async def test_permission(self):
        req = {'address': '0x1', 'pid': 7, 'initialClass': 'steam_app_1', 'every_s': 60, 'minutes': 60}
        with desk(), mock.patch.object(providers.Gemini, 'credentials', lambda s: 'k'):
            for bad in ({}, {'consent': 'si'}, {'consent': True, 'every_s': 1}, {'consent': True, 'minutes': 9999}, {'consent': True, 'pid': 8}):
                with self.assertRaises(ValueError):
                    await game.start(self.core, {**req, **bad})
            self.assertFalse(self.s.state()['active'])
            cloud = self.core.settings.data['ai']['cloud']
            cloud['external_consent'] = ''
            with self.assertRaises(ValueError):
                await game.start(self.core, {**req, 'consent': True})
            cloud['external_consent'] = 'gemini'
            st = await game.start(self.core, {**req, 'consent': True})
            self.assertTrue(st['active'])
            self.assertEqual(len(self.unloaded), 1)                         # la VRAM queda para el juego
            self.core.ui_visible = False                                    # ocultar el chat no la detiene
            await asyncio.sleep(0.05)
            self.assertTrue(self.s.state()['active'])
            self.s.stop()
            self.assertEqual(self.events[-1]['active'], False)

    async def test_on_request_and_voice(self):
        seen = []
        await self.go(0, lambda *a: seen.append(a[-1]) or '¡Cuidado con esa vida!', nudge=True)
        self.assertEqual((seen, self.comments()), ([True], ['¡Cuidado con esa vida!']))
        self.assertEqual(self.core.voice.said, [('¡Cuidado con esa vida!', 'offline')])
        self.s.stop()

    async def test_silent_until_asked(self):
        await self.go(0, lambda *a: 'no')
        self.assertEqual(self.comments(), [])
        self.s.stop()

    async def test_paused_sends_nothing(self):
        sent = []
        await self.go(0, lambda *a: sent.append(1), frame=lambda t: None, nudge=True)
        self.assertEqual((sent, self.s.state()['paused']), ([], True))
        self.s.stop()

    async def test_paused_updates_while_waiting_in_manual_mode(self):
        other = {**WIN, 'address': '0x2', 'title': 'Banco'}
        with desk(other, (WIN, other)), mock.patch.object(game, 'WATCH_POLL_S', 0.05):
            self.s.begin(TARGET, 'gemini-x', 'Juego', 0, 30)
            await asyncio.sleep(0.15)
            self.assertTrue(self.s.state()['paused'])
        with desk(WIN, (WIN,)), mock.patch.object(game, 'WATCH_POLL_S', 0.05):
            await asyncio.sleep(0.15)
            self.assertFalse(self.s.state()['paused'])
        self.s.stop()

    async def test_stops_without_indicator_even_in_manual_mode(self):
        self.core.desk_writers = set()
        self.core.ui_visible = False
        with desk(), mock.patch.object(game, 'WATCH_POLL_S', 0.03), mock.patch.object(game, 'NO_INDICATOR_S', 0.08):
            self.s.begin(TARGET, 'gemini-x', 'Juego', 0, 30)
            await asyncio.sleep(0.2)
            self.assertFalse(self.s.state()['active'])
            self.assertIn('indicador', self.events[-1]['why'])

    async def test_static_frame_skips_auto_gemini_quota_but_allows_manual(self):
        img_a = solid_jpeg((40, 80, 120))
        img_b = solid_jpeg((220, 40, 40))
        cur = [img_a]
        calls = []
        with desk(), mock.patch.object(game, 'frame', lambda t: cur[0]), \
                mock.patch.object(game, 'WATCH_POLL_S', 0.03), \
                mock.patch.object(self.s, 'comment', lambda *a: calls.append(a[-1]) or f'c{len(calls)}'):
            self.s.begin(TARGET, 'gemini-x', 'Juego', 0.06, 30)
            # Fuerza primer turno inmediato (en producción due empieza en +5s).
            self.s.nudge.set()
            await asyncio.sleep(0.12)
            self.assertEqual(calls, [True])                                 # 1ª captura (manual)
            await asyncio.sleep(0.2)
            self.assertEqual(calls, [True])                                 # misma imagen: automático ahorra cuota
            cur[0] = img_b
            await asyncio.sleep(0.15)
            self.assertEqual(calls, [True, False])                          # imagen distinta: automático comenta
            self.s.nudge.set()
            await asyncio.sleep(0.1)
            self.assertEqual(calls, [True, False, True])                    # manual comenta aunque no haya cambiado
            self.s.stop()

    async def test_look_cooldown_and_rate_limit(self):
        calls = []

        def rate_err(*a):
            calls.append(1)
            raise providers.ProviderError('rate', '429')

        with desk(), mock.patch.object(game, 'frame', lambda t: b'\xff\xd8'), \
                mock.patch.object(game, 'MANUAL_COOLDOWN_S', 0.5), \
                mock.patch.object(self.s, 'comment', rate_err):
            self.s.begin(TARGET, 'gemini-x', 'Juego', 0, 30)
            await game.look(self.core, {})
            await game.look(self.core, {})                                  # doble pulsación ignorada por cooldown
            await asyncio.sleep(0.12)
            self.assertEqual(len(calls), 1)
            self.assertIn('cuota', self.comments()[-1])
            self.s.last_manual = -10.0
            await game.look(self.core, {})                                  # en cooldown por 429: no vuelve a llamar a Gemini
            await asyncio.sleep(0.1)
            self.assertEqual(len(calls), 1)
            self.s.stop()

    async def test_transient_capture_error_does_not_kill_session(self):
        n = [0]

        def flaky(t):
            n[0] += 1
            if n[0] == 1:
                raise OSError('grim ocupado')
            return b'\xff\xd8'

        with desk(), mock.patch.object(game, 'frame', flaky), \
                mock.patch.object(self.s, 'comment', lambda *a: '¡Buena!'):
            self.s.begin(TARGET, 'gemini-x', 'Juego', 0, 30)
            self.s.nudge.set()
            await asyncio.sleep(0.1)
            self.assertTrue(self.s.state()['active'])                       # 1 fallo puntual no detiene
            self.s.nudge.set()
            await asyncio.sleep(0.15)
            self.assertEqual(self.comments(), ['¡Buena!'])
            self.s.stop()

    async def test_stop_discards_late_answer(self):
        gate = threading.Event()
        await self.go(0, lambda *a: gate.wait(2) and 'tarde', wait=0.1, nudge=True)
        self.s.stop()
        gate.set()
        await asyncio.sleep(0.1)
        self.assertEqual(self.comments(), [])

    async def test_fatal_and_closed(self):
        def no_key(*a): raise providers.ProviderError('no_key', 'x')
        def gone(t): raise game.Gone
        await self.go(0, no_key, nudge=True)
        self.assertIn('clave', self.events[-1]['why'])
        await self.go(0, None, frame=gone, nudge=True)
        self.assertIn('Cerraste', self.events[-1]['why'])

    async def test_text(self):
        for raw, out in (('PASO.', ''), ('«Ya dicho»', ''), ('*Bien*  hecho', 'Bien hecho')):
            with mock.patch.object(game.GameGemini, 'stream', lambda s, m, **k: iter([('text', raw), ('usage', {})])):
                self.assertEqual(self.s.comment(b'x', 'm', 't', None, ['Ya dicho'], False), out)



class Live(Base):
    """En directo, contra un servidor WebSocket falso en este equipo."""

    async def asyncSetUp(self):
        from websockets.asyncio.server import serve
        self.setups, self.asks, self.frames, self.refuse, self.reply, self.drop = [], [], 0, {}, '¡Buen golpe!', False
        self.tail, self.go_away, self.visible, self.drop_idle = '', False, True, False
        self.sockets = []

        async def handler(ws):
            self.sockets.append(ws)
            setup = json.loads(await ws.recv())['setup']
            self.setups.append(setup)
            if bad := self.refuse.get(setup['model'][7:]) or self.refuse.get('*'):
                return await ws.close(*bad)
            await ws.send(json.dumps({'setupComplete': {}}).encode())
            await ws.send(json.dumps({'sessionResumptionUpdate': {'resumable': True, 'newHandle': 'h1'}}))
            async for raw in ws:
                data = json.loads(raw)['realtimeInput']
                if 'video' in data:
                    self.frames += 1
                    continue
                self.asks.append(data['text'])
                if self.drop:
                    self.drop = False
                    return await ws.close(1011, 'internal')
                if self.reply:
                    for part in (self.reply[:4], self.reply[4:]):
                        await ws.send(json.dumps({'serverContent': {'outputTranscription': {'text': part}}}))
                await ws.send(json.dumps({'serverContent': {'generationComplete': True}}))
                if self.tail:
                    await ws.send(json.dumps({'serverContent': {'outputTranscription': {'text': self.tail}}}))
                await ws.send(json.dumps({'serverContent': {'turnComplete': True}, 'usageMetadata': {'totalTokenCount': 9}}))
                if self.go_away:
                    self.go_away = False
                    await ws.send(json.dumps({'goAway': {'timeLeft': '5s'}}))

        self.server = await serve(handler, '127.0.0.1', 0)
        port = self.server.sockets[0].getsockname()[1]
        n = [0]

        def frame(target):
            if not self.visible:
                return None
            n[0] += 1
            return solid_jpeg((n[0] * 40 % 255, 60, 60)) if self.moving else solid_jpeg((9, 9, 9))
        self.moving = True
        for p in (mock.patch.dict(providers.ENDPOINT_OVERRIDE, gemini=f'http://127.0.0.1:{port}'), desk(),
                  mock.patch.object(providers.Gemini, 'credentials', lambda s: 'k'), mock.patch.object(game, 'frame', frame),
                  mock.patch.multiple(game, FRAME_S=0.03, ASK_S=0.05, COMMENT_GAP_S=0.05, EVENT_GAP_S=0.05, STILL_FRAME_S=0.2, FIRST_S=0.0)):
            p.start()
            self.addCleanup(p.stop)

    async def asyncTearDown(self):
        self.s.stop()
        self.server.close()

    async def live(self, wait=0.6):
        self.s.begin(TARGET, 'gemini-x', 'Juego', game.LIVE, 30)
        await asyncio.sleep(wait)

    async def test_live_watches_and_comments(self):
        await self.live()
        self.assertTrue(self.s.state()['live'])
        self.assertGreater(self.frames, 5)
        self.assertEqual(self.comments(), ['¡Buen golpe!'])                  # lo repetido no se dice otra vez
        self.assertGreater(len(self.asks), 1)
        self.assertEqual(len(self.setups), 1)                               # una sola conexión

    async def test_live_silence_and_manual(self):
        self.reply = 'Paso.'
        await self.live(0.4)
        self.assertEqual(self.comments(), [])
        self.reply = 'Te queda poca vida'
        self.s.nudge.set()
        await asyncio.sleep(0.3)
        self.assertTrue(any(a.startswith('COMENTA') for a in self.asks))
        self.assertIn('Te queda poca vida', self.comments())

    async def test_live_still_screen_saves_quota(self):
        self.moving = False
        await self.live(0.6)
        self.assertLessEqual(len(self.asks), 1)
        self.assertLess(self.frames, 6)

    async def test_live_paused_sends_nothing(self):
        with mock.patch.object(game, 'frame', lambda t: None):
            await self.live(0.3)
            self.assertEqual((self.setups, self.frames, self.s.state()['paused']), ([], 0, True))

    async def test_live_next_model_and_reconnect(self):
        self.refuse = {game.live.MODELS[0]: (1008, 'model not found')}
        self.drop = True
        with mock.patch.object(game, 'MAX_FAILS', 3):
            await self.live(2.8)
        self.assertEqual([s['model'][7:] for s in self.setups[:3]], [game.live.MODELS[0], game.live.MODELS[1], game.live.MODELS[1]])
        self.assertEqual(self.setups[2]['sessionResumption'], {'handle': 'h1'})
        self.assertIn('¡Buen golpe!', self.comments())

    async def test_live_without_quota_falls_back(self):
        self.refuse = {'*': (1011, 'You exceeded your current quota')}
        await self.live(0.4)
        st = self.s.state()
        self.assertEqual((st['active'], st['live'], st['every_s']), (True, False, 30))
        self.assertIn('30 segundos', self.comments()[-1])

    async def test_live_stop_closes(self):
        await self.live(0.2)
        self.s.stop()
        await asyncio.sleep(0.1)
        n = self.frames
        await asyncio.sleep(0.2)
        self.assertEqual((self.frames, self.s.state()['active']), (n, False))

    async def test_live_empty_turn_and_trailing_chunk(self):
        self.reply = ''
        with mock.patch.object(game, 'ANSWER_S', 0.25):
            await self.live(0.45)
        self.assertEqual(len(self.setups), 1)                               # turno vacío no provoca timeout ni reconexión
        self.assertGreater(len(self.asks), 1)
        self.reply, self.tail = '¡Esquiva!', 'sobrante'
        await asyncio.sleep(0.25)
        self.assertEqual(self.comments(), ['¡Esquiva!'])                    # no parte un turno en dos comentarios

    async def test_live_idle_pause_closes_and_resumes_cleanly(self):
        with mock.patch.object(game, 'IDLE_CLOSE_S', 0.1):
            await self.live(0.2)
            self.assertEqual(len(self.setups), 1)
            self.visible = False
            await self.sockets[-1].close(1000, 'idle')                      # incluso si el servidor cierra durante la pausa
            await asyncio.sleep(0.25)
            self.assertTrue(self.s.state()['paused'])
            self.reply = 'De vuelta al combate'
            self.visible = True
            await asyncio.sleep(0.35)
        self.assertEqual(len(self.setups), 2)
        self.assertEqual(self.setups[1]['sessionResumption'], {'handle': 'h1'})
        self.assertIn('De vuelta al combate', self.comments())
        self.assertFalse(any('cortó' in c for c in self.comments()))

    async def test_live_go_away_reconnects_with_handle(self):
        self.go_away = True
        await self.live(0.45)
        self.assertEqual(len(self.setups), 2)
        self.assertEqual(self.setups[1]['sessionResumption'], {'handle': 'h1'})

    async def test_live_window_switch_suppresses_in_flight_reply(self):
        self.reply = ''
        await self.live(0.15)
        self.assertFalse(self.s.state()['paused'])
        self.visible = False
        await self.sockets[-1].send(json.dumps({'serverContent': {'outputTranscription': {'text': 'No debería sonar'}, 'generationComplete': True, 'turnComplete': True}}))
        await asyncio.sleep(0.2)
        self.assertTrue(self.s.state()['paused'])
        self.assertNotIn('No debería sonar', self.comments())

    async def test_live_fallback_clears_nudge_and_no_spurious_disconnect_msg(self):
        self.refuse = {'*': (1011, 'You exceeded your current quota')}
        calls = []
        with mock.patch.object(self.s, 'comment', lambda *a: calls.append(a[-1]) or '30s'):
            self.s.begin(TARGET, 'gemini-x', 'Juego', game.LIVE, 30)
            self.s.nudge.set()
            await asyncio.sleep(0.4)
        self.assertEqual(calls, [])                                         # no hereda el nudge previo como encargo en 30 s
        self.assertEqual(len(self.comments()), 1)
        self.assertIn('30 segundos', self.comments()[0])

    def test_failure_http_400_body_and_redaction(self):
        err = types.SimpleNamespace(response=types.SimpleNamespace(status_code=400, body=b'API_KEY_INVALID secreto123'))
        out = game.live.failure(err, 'secreto123')
        self.assertEqual(out.kind, 'auth')
        self.assertNotIn('secreto123', str(out))


if __name__ == '__main__':
    unittest.main()
