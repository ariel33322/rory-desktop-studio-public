#!/usr/bin/env python3
"""Internet de Rory (core/web.py): direcciones, privacidad, imágenes compartidas, hallazgos y sonido de los vídeos. Sin red ni modelo."""
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

TMP = tempfile.TemporaryDirectory(prefix='rory-web-')
os.environ.update(RORY_HOME=TMP.name, RORY_RUNTIME=TMP.name + '/r', RORY_SECRETS_BACKEND='file')
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from core import agent, attachments, config, context, paths, store, video, web  # noqa: E402

paths.ensure()
CFG = config.DEFAULTS['vision']


def png():
    from PIL import Image
    out = io.BytesIO()
    Image.new('RGB', (64, 48), 'red').save(out, 'PNG')
    return out.getvalue()


class Address(unittest.TestCase):
    def test_only_the_internet(self):
        for u in ('http://127.0.0.1/', 'http://[::1]/', 'http://[::ffff:10.0.0.1]/', 'http://192.168.1.1/', 'http://169.254.169.254/', 'http://0.0.0.0/',
                  'file:///etc/passwd', 'ftp://example.com/', 'http://example.com:8743/', 'https://a:b@example.com/', 'http://'):
            with self.assertRaises(web.WebError, msg=u):
                web.fetch(u)

    def test_one_private_address_is_enough(self):
        with mock.patch('socket.getaddrinfo', lambda *a, **k: [(0, 0, 0, '', ('93.184.216.34', 80)), (0, 0, 0, '', ('10.0.0.1', 80))]), self.assertRaises(web.WebError):
            web.public('engaño.example', 80)

    def test_only_known_pages(self):
        w = web.Web(CFG, 'lee https://ejemplo.org/nota.')
        page = b'<html><head><title>Nota</title><script>malo()</script></head><body><nav>menu</nav><p>' + b'Texto de la nota. ' * 10 + b'</p></body></html>'
        with mock.patch.object(web, 'fetch', lambda u, *a, **k: (page, 'text/html; charset=utf-8', u)):
            out = w.leer_pagina('https://ejemplo.org/nota')
            self.assertIn('Texto de la nota', out)
            self.assertNotIn('malo', out)
            self.assertNotIn('menu', out)
            with self.assertRaises(web.WebError):
                w.leer_pagina('https://ejemplo.org/?secreto=1')
        self.assertEqual(w.sources, [{'title': 'Nota', 'url': 'https://ejemplo.org/nota'}])


class Chat(unittest.TestCase):
    def test_which(self):
        for t in ('busca el precio de la RTX 5070', 'Mándame una foto de un ajolote', '¿cómo está el clima en Monterrey?', 'dime las noticias de hoy', 'https://ejemplo.org ¿qué dice?'):
            self.assertTrue(agent.online(t), t)
        for t in ('muéstrame mis fotos', 'busca el archivo tarea', 'Hola, ¿cómo estás?', 'me gusta tu foto', '¿qué opinas de la vida?'):
            self.assertFalse(agent.online(t), t)
        self.assertTrue(agent.hers([('buscar', 'web gatos')], 'busca gatos'))
        for orders, t in (([('buscar', 'web gatos')], 'busca gatos en google'), ([('buscar', 'youtube gatos')], 'busca gatos en youtube'), ([], 'hola')):
            self.assertFalse(agent.hers(orders, t), t)

    def test_private_closes_the_web(self):
        """Después de leer un archivo, ni se ofrece ni se ejecuta una búsqueda."""
        import threading
        import types
        sent, asked = [], []
        step = lambda name, args: [{'tool_calls': [{'index': 0, 'id': 'a', 'function': {'name': name, 'arguments': json.dumps(args)}}]}]  # noqa: E731
        replies = [step('buscar_web', {'consulta': 'uno'}), step('buscar_archivos', {'nombre': 'nada-de-nada'}), step('buscar_web', {'consulta': 'secreto'}), [{'content': 'Listo, ya está.'}]]

        class Stream:
            def __init__(self, events):
                self.events = events

            def sse(self):
                for d in self.events:
                    yield None, json.dumps({'choices': [{'delta': d}]})
        eng = types.SimpleNamespace(sock='x', ensure=lambda c: None, busy=lambda on: None, park=lambda: True, unpark=lambda k: None)
        prov = types.SimpleNamespace(engine=eng, settings=config.Settings(), timeout=lambda: 5)
        prov.settings.data['ai']['local']['ctx'] = 16384
        prov._open = lambda c, m, u, h, body, **k: (sent.append([t['function']['name'] for t in body.get('tools', [])]), Stream(replies[len(sent) - 1]))[1]
        w = web.Web(CFG)
        with mock.patch.object(web.Web, 'buscar_web', lambda s, consulta, tipo='web': asked.append(consulta) or 'algo'):
            out = list(agent.Worker(prov, net_=w).stream([{'role': 'user', 'content': 'U'}], 'm', 0.7, 700, threading.Event()))
        self.assertEqual(asked, ['uno'])
        self.assertIn('buscar_web', sent[0])
        self.assertNotIn('buscar_web', sent[2])
        self.assertEqual([v for k, v in out if k == 'text'], ['Listo, ya está.'])

    def test_shared_pictures_survive(self):
        s = store.Store(Path(TMP.name) / 'w.db')
        w = web.Web(CFG)
        with mock.patch.object(web, 'fetch', lambda *a, **k: (png(), 'image/png', '')):
            item = w.picture('https://x/y.png', 'Rojo', 'https://x', 'Alguien, CC0')
        self.assertTrue(attachments.exists(item))
        with mock.patch.object(web, 'fetch', lambda *a, **k: (b'<html>', 'image/png', '')), self.assertRaises(web.WebError):
            w.picture('https://x/z.png', 'Falsa')
        m = s.msg_add(s.conv_create('x')['id'], 'assistant', 'Mira')
        s.refer(m['id'], w.shared)
        s.refer(m['id'], w.shared)
        self.assertEqual(s.attachment_refs(), {item['sha']})
        s.refer(m['id'], [])
        self.assertEqual(s.attachment_refs(), set())


class Clip(unittest.TestCase):
    def clip(self, *sound):
        f = Path(TMP.name) / 'v.mp4'
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc=s=320x240:d=2', *sound, '-pix_fmt', 'yuv420p', str(f)], check=True, stdin=subprocess.DEVNULL, timeout=30)
        return f.read_bytes()

    def test_sound(self):
        data = self.clip('-f', 'lavfi', '-i', 'sine=d=2', '-shortest')
        self.assertAlmostEqual(len(video.sound(data)) / 32000, 2, delta=0.2)
        self.assertEqual(video.storyboard(data)[1], 2)
        self.assertEqual(video.sound(self.clip()), b'')

    def test_what_the_model_reads(self):
        a = attachments.ingest(png(), 'v', CFG)
        for extra, want in (({'video_text': 'hola a todos'}, 'hola a todos'), ({}, 'No hay voz')):
            marks = context.images_for([{'id': 1, 'role': 'user', 'content': '', 'meta': {'attachments': [{**a, 'video_seconds': 2, **extra}]}}], {'ok': True, 'cap': 2})[1]
            self.assertIn(want, marks[1])


if __name__ == '__main__':
    unittest.main()
