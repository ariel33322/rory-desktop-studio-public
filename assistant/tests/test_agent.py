#!/usr/bin/env python3
"""Trabajo a fondo local (core/agent.py), modo «local primero» y privacidad de lo leído. Sin modelo ni red."""
import json
import os
import sys
import tempfile
import threading
import types
import unittest
from pathlib import Path
from unittest import mock

TMP = tempfile.TemporaryDirectory(prefix='rory-agent-')
os.environ.update(RORY_HOME=TMP.name, RORY_RUNTIME=TMP.name + '/r')
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from core import agent, config, context, paths, providers, router, screen, service  # noqa: E402

paths.ensure()


class Files(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.TemporaryDirectory()
        self.home = Path(self.t.name) / 'casa'
        (self.home / 'Documentos').mkdir(parents=True)
        (self.home / '.ssh').mkdir()
        (self.home / 'Documentos/nota.txt').write_text('uno\ndos\ntres\n')
        (self.home / 'Documentos/mis claves.txt').write_text('no')
        (self.home / '.ssh/config').write_text('no')
        (Path(self.t.name) / 'fuera.txt').write_text('no')
        (self.home / 'enlace.txt').symlink_to(Path(self.t.name) / 'fuera.txt')
        (self.home / 'atajo').symlink_to(self.home / '.ssh')
        self.p = [mock.patch.object(agent, 'HOME', self.home), mock.patch.dict(os.environ, HOME=str(self.home))]
        for p in self.p:
            p.start()

    def tearDown(self):
        for p in self.p:
            p.stop()
        self.t.cleanup()

    def test_reads_allowed(self):
        self.assertIn('2\tdos', agent.call('leer_archivo', '{"ruta":"~/Documentos/nota.txt"}'))
        self.assertIn('nota.txt', agent.call('buscar_archivos', '{"nombre":"NOTA"}'))
        self.assertIn('línea 2:dos', agent.call('buscar_archivos', '{"contenido":"DOS"}'))
        self.assertIn('nota.txt', agent.call('listar_carpeta', '{"ruta":"Documentos","orden":"tamano"}'))

    def test_blocks_the_rest(self):
        for r in ('~/.ssh/config', '~/atajo/config', '~/enlace.txt', '~/../fuera.txt', '/etc/passwd', '~/Documentos/mis claves.txt'):
            self.assertTrue(agent.call('leer_archivo', json.dumps({'ruta': r})).startswith('Error'), r)
        self.assertNotIn('claves', agent.call('listar_carpeta', '{"ruta":"~/Documentos"}'))
        self.assertEqual(agent.call('buscar_archivos', '{"nombre":"claves"}'), 'Sin resultados.')

    def test_bad_calls(self):
        for name, raw in (('borrar', '{}'), ('leer_archivo', '{'), ('leer_archivo', '{}'), ('leer_archivo', '[1]'), ('leer_archivo', '{"ruta":"\\u0000"}'),
                          ('buscar_archivos', '{"nombre":null,"contenido":null}'), ('calcular', '{"expresion":null}')):
            self.assertTrue(agent.call(name, raw).startswith('Error'), (name, raw))
        self.assertIn('nota.txt', agent.call('buscar_archivos', '{"nombre":"nota","contenido":null,"carpeta":null}'))
        self.assertIn('1\tuno', agent.call('leer_archivo', '{"ruta":"~/Documentos/nota.txt","desde_linea":null}'))


class Sums(unittest.TestCase):
    def test_calcular(self):
        for e, r in (('sum([1250.50, 899, 3420])', '5569.5'), ('2^10', '1024'), ('fecha(2027,4,15) - fecha(2026,12,27)', '109 días'), ('0.1+0.2', '0.3')):
            self.assertTrue(agent.calcular(e).endswith('= ' + r), agent.calcular(e))

    def test_closed(self):
        for e in ('__import__("os")', 'open("/etc/passwd")', '(1).__class__', '9**9**9', '[0]*999999999', '1/0', 'x'):
            self.assertTrue(agent.call('calcular', json.dumps({'expresion': e})).startswith('Error'), e)


class Needs(unittest.TestCase):
    def test_which(self):
        for t in ('Analiza estas dos opciones', '¿Cuánto es 15% de 300?', 'lee ~/notas.md', '¿cuánta memoria RAM hay?', 'Hazme un script', 'a' * 500):
            self.assertTrue(agent.needs(t), t)
        for t in ('Hola, Rory', '¿Cómo estás?', 'Me gusta la noche', 'Gracias', '¿Qué opinas de los videojuegos?'):
            self.assertFalse(agent.needs(t), t)
        self.assertFalse(agent.needs('Analiza esto', 'off'))
        self.assertTrue(agent.needs('Hola', 'always'))


class Work(unittest.TestCase):
    def run_worker(self, replies):
        sent, kept = [], []

        class Stream:
            def __init__(self, events):
                self.events = events

            def sse(self):
                for d in self.events:
                    yield None, json.dumps({'choices': [{'delta': d}]})
                yield None, '[DONE]'
        eng = types.SimpleNamespace(sock='x', ensure=lambda c: None, busy=lambda on: None, park=lambda: True, unpark=kept.append)
        prov = types.SimpleNamespace(engine=eng, settings=config.Settings(), timeout=lambda: 5)
        prov.settings.data['ai']['local']['ctx'] = 16384

        def opened(cancel, method, url, headers, body, **kw):
            sent.append(json.loads(json.dumps(body)))
            return Stream(replies[min(len(sent), len(replies)) - 1])
        prov._open = opened
        out = list(agent.Worker(prov).stream([{'role': 'system', 'content': 'S'}, {'role': 'user', 'content': 'U'}], 'm', 0.7, 700, threading.Event()))
        self.assertEqual(kept, [True])
        return ''.join(v for k, v in out if k == 'text'), [v for k, v in out if k == 'tool'], sent

    CALL = [{'content': 'Déjame ver…'}, {'tool_calls': [{'index': 0, 'id': 'a', 'function': {'name': 'calcular', 'arguments': '{"expre'}}]},
            {'tool_calls': [{'index': 0, 'function': {'arguments': 'sion":"2+2"}'}}]}]

    def test_tool_round(self):
        text, tools, sent = self.run_worker([self.CALL, [{'reasoning_content': 'mmm'}, {'content': 'Son 4.'}]])
        self.assertEqual((text, tools), ('Son 4.', ['calcular']))              # sin el «déjame ver»
        self.assertEqual(sent[1]['messages'][-1]['content'], '2+2 = 4')

    def test_long_preamble_is_withdrawn(self):
        text, tools, sent = self.run_worker([[{'content': 'Voy a buscarlo. ' * 30}, *self.CALL[1:]], [{'content': 'La respuesta son cuatro.'}]])
        self.assertTrue(text.endswith('La respuesta son cuatro.'))
        self.assertEqual(sent[1]['messages'][-2]['content'], '')

    def test_leaked_call_is_not_an_answer(self):
        with self.assertRaises(providers.ProviderError):
            self.run_worker([[{'content': '<tool_call>\n<function=leer_archivo>'}]])

    def test_never_loops(self):
        with self.assertRaises(providers.ProviderError) as e:
            self.run_worker([self.CALL[1:]])
        self.assertFalse(e.exception.started)


class Look(unittest.TestCase):
    """Permiso de pantalla (core/screen.py) y su herramienta. Nunca captura la pantalla real."""

    def test_which(self):
        for t in ('¿Qué ves en mi pantalla?', 'resume lo que dice esta ventana', '¿qué estoy viendo?', '¿puedes ver mi escritorio?', 'mira mi pantalla'):
            self.assertTrue(agent.looks(t, False) and agent.needs(t), t)
        for t in ('explícame esto', '¿qué dice ahí?', '¿qué es eso?', '¿qué significa ese error?'):
            self.assertTrue(agent.looks(t, True), t)
            self.assertFalse(agent.looks(t, False), t)
        for t in ('Hola, ¿cómo estás?', 'Gracias por todo', 'Cuéntame un chiste'):
            self.assertFalse(agent.looks(t, True), t)

    def test_permission(self):
        s = screen.Screen(lambda: 'texto')
        self.assertIn('Ver escritorio', agent.call(agent.LOOK, '{}', s))
        self.assertIn('no existe', agent.call(agent.LOOK, '{}'))
        s.grant(5)
        self.assertEqual(agent.call(agent.LOOK, '{}', s), 'texto')
        s.until = 0
        self.assertTrue(agent.call(agent.LOOK, '{}', s).startswith('Error'))
        for bad in (0, 600, '5', None):
            self.assertRaises(ValueError, s.grant, bad)

    def test_revoked_halfway(self):
        s = screen.Screen()
        for again in (False, True):                     # tampoco vale si se vuelve a conceder mientras leía
            s.looker = lambda: (s.stop(), again and s.grant(5), 'secreto')[2]
            s.grant(5)
            self.assertNotIn('secreto', agent.call(agent.LOOK, '{}', s))

    def test_offered_only_with_permission(self):
        self.assertNotIn(agent.LOOK, json.dumps(agent.Worker(None).specs))
        self.assertIn(agent.LOOK, json.dumps(agent.Worker(None, False, screen.Screen()).specs))

    def test_masks(self):
        from PIL import Image
        import io
        win = lambda cls, title, x, n, ws=1: {'class': cls, 'title': title, 'at': [x, 0], 'size': [200, 100], 'mapped': True, 'hidden': False, 'floating': False,  # noqa: E731
                                              'workspace': {'id': ws}, 'focusHistoryID': n}
        data = {'monitors': [{'x': 0, 'y': 0, 'width': 600, 'height': 100, 'scale': 1, 'transform': 0, 'activeWorkspace': {'id': 1}, 'specialWorkspace': {'address': '', 'name': ''}}],
                'clients': [win('editor', 'nota', 0, 1), win('KeePassXC', 'mi banco', 200, 0), win('web', 'otra', 400, 2), win('juego', 'lejos', 0, 3, 2)],
                'layers': {'e': {'levels': {'2': [{'namespace': 'rory-chat', 'x': 400, 'y': 0, 'w': 200, 'h': 100}]}}}}
        buf = io.BytesIO()
        Image.new('RGB', (600, 100), 'white').save(buf, 'PPM')
        seen = []
        with mock.patch.object(screen, 'query', data.get), mock.patch.object(screen, 'run', lambda *a: buf.getvalue()), \
                mock.patch.object(screen, 'read', lambda i: seen.append(i.getextrema()[0]) or 'leído'):
            out = screen.look()
        self.assertEqual(sorted(seen), [(0, 0), (255, 255)])        # el gestor de claves no se lee; lo que tapa el chat, en negro
        self.assertNotIn('banco', out)
        self.assertIn('«nota»', out)
        self.assertIn('otros escritorios: juego', out)

    def test_never_the_cloud(self):
        """Con permiso, preguntar por la pantalla no llega a la nube ni aunque el modelo local falle o se pida Gemini."""
        import asyncio

        async def go(c, text):
            c.loop = asyncio.get_running_loop()
            c.ui_visible = True
            c.screen_grant(5)
            conv = c.store.conv_create('Pantalla')
            um = c.store.msg_add(conv['id'], 'user', text)
            g = c.start_generation(conv['id'], um, voice=False)
            await g.task
            for t in c.summ_tasks.values():
                t.cancel()
            await service.h_ui_state(c, {'visible': False})
            self.assertFalse(c.screen_state()['active'])
            return c.store.msg_get(g.msg_id)
        for works in (True, False):
            def stream(worker, *a, **k):
                self.assertIsNotNone(worker.screen)
                if not works:
                    raise providers.ProviderError('engine', 'roto', False)
                yield 'tool', agent.LOOK
                yield 'text', 'Veo tu editor.'
            c = service.Core()
            c.settings.data['ai'].update(mode='hybrid', simulate=False)
            c.settings.data['ai']['cloud'].update(provider='gemini', external_consent='gemini')
            try:
                with mock.patch.dict(os.environ, RORY_GEMINI_API_KEY='x'), mock.patch.object(agent.Worker, 'stream', stream), \
                        mock.patch.object(providers.LlamaCpp, 'check', lambda s: (True, '')), mock.patch.object(screen, 'missing', lambda: ''), \
                        mock.patch.object(c.hands, 'plan', lambda *a, **k: []), \
                        mock.patch.object(providers.Gemini, 'stream', side_effect=AssertionError('nube')) as cloud:
                    m = asyncio.run(go(c, 'pregúntale a Gemini qué ves en mi pantalla'))
                self.assertFalse(cloud.called)
                self.assertEqual(m['meta']['via'], 'local')
                self.assertEqual((m['status'], bool(m['meta'].get('local_only'))), ('ok', True) if works else ('error', False))
            finally:
                c.router.shutdown()
                c.store.db.close()

    def test_needs_the_chat_open(self):
        c = service.Core()
        try:
            self.assertRaises(ValueError, c.screen_grant, 5)
        finally:
            c.router.shutdown()
            c.store.db.close()

    def test_chat_over_light_window_and_focus_order(self):
        """El chat tapando >50 % de una ventana clara no invierte el OCR; focusHistoryID -1 no va antes que 0."""
        from PIL import Image, ImageDraw
        import io
        # Ventana clara (fondo blanco) con texto a la derecha; el chat tapa el 70 % izquierdo.
        img = Image.new('RGB', (1000, 500), 'white')
        d = ImageDraw.Draw(img)
        d.text((760, 120), 'ERROR 404 NOT FOUND', fill='black')
        buf = io.BytesIO()
        img.save(buf, 'PPM')
        win = lambda cls, title, x, w, n: {'class': cls, 'title': title, 'at': [x, 0], 'size': [w, 500], 'mapped': True, 'hidden': False, 'floating': False,  # noqa: E731
                                           'workspace': {'id': 1}, 'focusHistoryID': n}
        data = {'monitors': [{'name': 'eDP-1', 'x': 0, 'y': 0, 'width': 1000, 'height': 500, 'scale': 1, 'transform': 0, 'activeWorkspace': {'id': 1}, 'specialWorkspace': {'address': '', 'name': ''}}],
                'clients': [win('bg', 'fondo', 0, 100, -1), win('code', 'editor', 0, 1000, 0)],
                'layers': {'eDP-1': {'levels': {'2': [{'namespace': 'rory-chat', 'x': 0, 'y': 0, 'w': 700, 'h': 500}]}}}}
        seen_bg, tess_calls = [], 0

        def fake_run(args, stdin=None):
            nonlocal tess_calls
            if args[0] == 'grim':
                return buf.getvalue()
            if args[0] == 'tesseract' and '--list-langs' not in args:
                tess_calls += 1
                im = Image.open(io.BytesIO(stdin))
                seen_bg.append(im.getpixel((10, 10)))
                return b'ERROR 404 NOT FOUND\n'
            return b'eng\n'

        with mock.patch.object(screen, 'query', data.get), mock.patch.object(screen, 'run', fake_run):
            out = screen.look()
        self.assertIn('[En uso] code · «editor»', out)
        self.assertEqual(tess_calls, 1)               # la ventana 'bg' queda 100 % tapada por el chat → no corre tesseract
        self.assertEqual(seen_bg, [255])              # fondo claro sin invertir, zona del chat en blanco limpio

    def test_expiry_race_and_mid_response_stop(self):
        """Caducar tras llamar a current() sigue emitiendo screen.state; revocar a medias no marca tool ni deja ver_pantalla."""
        import asyncio
        events = []

        async def go():
            c = service.Core()
            c.settings.data['ai'].update(mode='hybrid', simulate=False)
            c.settings.data['ai']['cloud'].update(provider='gemini', external_consent='gemini')
            c.loop = asyncio.get_running_loop()
            c.ui_visible = True
            c.emit = events.append
            try:
                with mock.patch.object(providers.LlamaCpp, 'check', lambda s: (True, '')), mock.patch.object(screen, 'missing', lambda: ''):
                    c.screen_grant(5)
                    c.screen.until = 0                # caducó y current() limpió session antes de que dispare el timer
                    self.assertIsNone(c.screen.current())
                    c.screen_stop('terminó el tiempo')
                self.assertTrue(any(e.get('ev') == 'screen.state' and not e['active'] and e.get('why') == 'terminó el tiempo' for e in events))
                # Con permiso activo, «qué tengo abierto en mi pantalla» no se desvía a hands ('ventanas')
                with mock.patch.object(providers.LlamaCpp, 'check', lambda s: (True, '')), mock.patch.object(screen, 'missing', lambda: ''), \
                        mock.patch.object(c.hands, 'plan', return_value=[('ventanas', '')]), \
                        mock.patch.object(agent.Worker, 'stream', lambda w, *a, **k: (yield ('text', 'Pantalla vista.'))):
                    c.screen_grant(5)
                    conv = c.store.conv_create('Ventanas')
                    um = c.store.msg_add(conv['id'], 'user', '¿qué tengo abierto en mi pantalla?')
                    g = c.start_generation(conv['id'], um, voice=False)
                    await g.task
                    for t in c.summ_tasks.values():
                        t.cancel()
                    m = c.store.msg_get(g.msg_id)
                self.assertEqual(m['content'], 'Pantalla vista.')
            finally:
                c.screen_stop('fin')
                c.router.shutdown()
                c.store.db.close()

        asyncio.run(go())

        # Revocar permiso durante ver_pantalla no emite ('tool', 'ver_pantalla') y retira LOOK_SPEC en el siguiente paso
        s = screen.Screen()
        s.looker = lambda: (s.stop(), 'secreto')[1]
        s.grant(5)
        sent = []

        class Stream:
            def __init__(self, evs):
                self.evs = evs

            def sse(self):
                for d in self.evs:
                    yield None, json.dumps({'choices': [{'delta': d}]})
                yield None, '[DONE]'

        eng = types.SimpleNamespace(sock='x', ensure=lambda c: None, busy=lambda on: None, park=lambda: True, unpark=lambda k: None)
        prov = types.SimpleNamespace(engine=eng, settings=config.Settings(), timeout=lambda: 5)
        prov.settings.data['ai']['local']['ctx'] = 16384
        replies = [[{'tool_calls': [{'index': 0, 'id': 'a', 'function': {'name': agent.LOOK, 'arguments': '{}'}}]}],
                   [{'content': 'Retiraste el permiso, así que no la miré.'}]]
        prov._open = lambda cancel, method, url, headers, body, **kw: (sent.append(json.loads(json.dumps(body))), Stream(replies[len(sent) - 1]))[1]
        out = list(agent.Worker(prov, False, s).stream([{'role': 'system', 'content': 'S'}, {'role': 'user', 'content': 'U'}], 'm', 0.7, 700, threading.Event()))
        self.assertNotIn(('tool', agent.LOOK), out)
        self.assertNotIn('tools', sent[1])


class Route(unittest.TestCase):
    def setUp(self):
        self.s = config.Settings()
        self.s.data['ai'].update(mode='hybrid', simulate=False)
        self.s.data['ai']['cloud'].update(provider='gemini', external_consent='gemini')
        self.r = router.Router(self.s, lambda *a: None)

    def test_local_first(self):
        with mock.patch.dict(os.environ, RORY_GEMINI_API_KEY='x'):
            self.assertEqual([v for _, _, v in self.r.plan()[0]], ['local', 'nube'])
        with mock.patch.object(providers.Provider, 'key', lambda self: None):
            self.assertEqual([v for _, _, v in self.r.plan()[0]], ['local'])

    def test_asks_cloud(self):
        for t in ('pregúntale a Gemini qué opina', 'Usa la nube para esto', 'resuélvelo con gemini'):
            self.assertTrue(service.ASKS_CLOUD.search(t), t)
        for t in ('¿qué pasa con la nube gris?', 'mi signo es géminis'):
            self.assertFalse(service.ASKS_CLOUD.search(t), t)

    def test_read_files_stay_here(self):
        m = {'role': 'assistant', 'status': 'ok', 'content': 'saldo 123', 'meta': {'local_only': True, 'raw': 'saldo 123'}}
        self.assertNotIn('123', context._content(m, True))
        self.assertIn('123', context._content(m, False))

    def test_hybrid_status_exposes_cloud_vision_and_skips_text_history_prompt(self):
        import asyncio
        with mock.patch.dict(os.environ, RORY_GEMINI_API_KEY='x'), mock.patch.object(providers.CloudProvider, 'check', return_value=(True, 'disponible')), \
                mock.patch.object(type(self.r.local()[0]), 'check', return_value=(True, 'disponible')):
            st = self.r.status()
            self.assertEqual(st['active']['via'], 'local')
            self.assertFalse(st['active']['vision'])
            self.assertTrue(st['cloud']['vision'])
            self.assertTrue(st['cloud']['image_destination']['external'])
            c = service.Core()
            try:
                c.settings.data['ai'].update(mode='hybrid', simulate=False)
                c.settings.data['ai']['cloud'].update(provider='gemini', external_consent='gemini')
                conv = c.store.conv_create('Prueba')
                c.store.msg_add(conv['id'], 'user', 'foto', meta={'attachments': [{'sha': 'a' * 64, 'mime': 'image/png', 'w': 10, 'h': 10, 'name': 'x.png'}]})
                with mock.patch('core.attachments.exists', return_value=True):
                    self.assertEqual(asyncio.run(service.h_image_destinations(c, {'conv': conv['id'], 'text': 'hola'})), [])
                    self.assertTrue(asyncio.run(service.h_image_destinations(c, {'conv': conv['id'], 'text': 'pregúntale a Gemini sobre la foto'})))
                    self.assertTrue(asyncio.run(service.h_image_destinations(c, {'conv': conv['id'], 'attached': True})))
            finally:
                c.router.shutdown()
                c.store.db.close()


if __name__ == '__main__':
    unittest.main()
