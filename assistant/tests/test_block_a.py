#!/usr/bin/env python3
"""Regresiones del Bloque A. Datos sintéticos, sin sockets ni proveedores reales."""
import asyncio
import io
import json
import os
import runpy
import sqlite3
import tempfile
import threading
import time
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

from PIL import Image

WORK = tempfile.TemporaryDirectory(prefix='rory-block-a-')
ROOT = Path(WORK.name)
os.environ.update(RORY_HOME=str(ROOT / 'home'), RORY_AVATAR_SOCK=str(ROOT / 'avatar-inexistente'),
                  RORY_RUNTIME=str(ROOT / 'run'), RORY_SECRETS_BACKEND='file')
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from core import attachments, providers, service, store  # noqa: E402

class ImageFiles(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        script = Path(__file__).resolve().parents[1] / 'chat' / 'rory_chat.py'
        cls.chat = runpy.run_path(str(script))['Chat']


    def test_local_uri_authority_and_encoding(self):
        self.assertEqual(self.chat.local_path('file:///tmp/prueba%20%C3%A1%23%25.png'), '/tmp/prueba á#%.png')
        self.assertEqual(self.chat.local_path('file://localhost/tmp/prueba.png'), '/tmp/prueba.png')
        for uri in ('file://ejemplo.invalid/tmp/prueba.png', 'smb://ejemplo.invalid/test.png'):
            with self.assertRaises(ValueError):
                self.chat.local_path(uri)

    def test_text_drag_passes_to_webkit(self):
        chat = object.__new__(self.chat)
        context = Mock()
        context.list_targets.return_value = [SimpleNamespace(name=lambda: 'text/plain;charset=utf-8')]
        chat.js = Mock()
        gtk = self.chat.file_drag_motion.__globals__['Gtk']
        with patch.object(gtk, 'drag_get_source_widget', return_value=None):
            self.assertFalse(chat.file_drag_motion(None, context, 0, 0, 1))
            self.assertFalse(chat.file_drag_drop(None, context, 0, 0, 1))
        chat.js.assert_not_called()

    def test_empty_or_linked_file_is_not_copied(self):
        payload = ROOT / 'archivo.png'
        payload.write_bytes(b'')
        link = ROOT / 'enlace.png'
        link.symlink_to(payload)
        out = io.BytesIO()
        for bad in (payload, link):
            with self.assertRaises((ValueError, OSError)):
                self.chat.copy_local_file(str(bad), out, 1024, threading.Event(), time.monotonic() + 1)
        self.assertEqual(out.getvalue(), b'')
        Image.new('RGB', (4, 3), 'green').save(payload)
        size = self.chat.copy_local_file(str(payload), out, 1024, threading.Event(), time.monotonic() + 1)
        self.assertEqual((size, out.getvalue()), (payload.stat().st_size, payload.read_bytes()))

    def test_copy_limits_and_cancellation(self):
        cancel = threading.Event()
        with tempfile.TemporaryFile() as source:
            source.write(b'123456789')
            source.seek(0)
            with self.assertRaises(ValueError):
                self.chat.copy_limited(source, io.BytesIO(), 8, cancel, time.monotonic() + 1)
            cancel.set()
            with self.assertRaisesRegex(ValueError, 'cancelada'):
                self.chat.copy_limited(source, io.BytesIO(), 20, cancel, time.monotonic() + 1)

    def test_sqlite_rolls_back_message_and_references(self):
        db = store.Store(str(ROOT / 'atomic.db'))
        conv = db.conv_create()['id']
        db.db.execute("""CREATE TRIGGER fail_second_ref BEFORE INSERT ON msg_attachments
                         WHEN new.pos=1 BEGIN SELECT RAISE(ABORT, 'fallo inyectado'); END""")
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'fallo inyectado'):
            db.msg_add(conv, 'user', 'sintético', meta={'attachments': [{'sha': 'a'}, {'sha': 'b'}]})
        self.assertEqual(db.messages(conv), [])
        self.assertEqual(db.attachment_refs(), set())
        db.db.execute('DROP TRIGGER fail_second_ref')
        saved = db.msg_add(conv, 'user', '', meta={'attachments': [{'sha': 'a' * 64}, {'sha': 'b' * 64}]})
        db.db.execute('DELETE FROM msg_attachments WHERE msg_id=? AND pos=1', (saved['id'],))
        db.db.execute("DELETE FROM kv WHERE key='attachment_ref_repair_v1'")
        db.db.close()
        db = store.Store(str(ROOT / 'atomic.db'))
        self.assertEqual(db.attachment_refs(), {'a' * 64, 'b' * 64})
        db.db.close()



class BlockA(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.core = service.Core()
        self.core.settings.data['memory']['capture'] = 'auto'
        self.core.settings.data['ai']['context']['summaries'] = False
        self.events = []
        self.core.emit = self.events.append
        self.core.voice.begin = lambda _: None
        self.core.loop = asyncio.get_running_loop()

    async def asyncTearDown(self):
        self.core.router.shutdown()
        self.core.store.db.close()

    async def upload(self, name, color):
        attachments.INBOX.mkdir(exist_ok=True)
        path = attachments.INBOX / f'{name}.bin'
        payload = io.BytesIO()
        Image.new('RGB', (17, 9), color).save(payload, 'PNG')
        path.write_bytes(payload.getvalue())
        return await service.h_attach_import(self.core, {'path': str(path), 'name': f'{name}.png'})

    async def test_parallel_identical_imports_and_gc_reservations(self):
        one, two = await asyncio.gather(self.upload('uno', 'red'), self.upload('dos', 'red'))
        self.assertEqual(one['sha'], two['sha'])
        self.assertNotEqual(one['lease'], two['lease'])
        path = attachments.path_of(one['sha'], one['mime'])
        await service.h_attach_release(self.core, {'lease': one['lease']})
        self.assertEqual((await self.core.attachments_gc(everything=True))['protected'], 1)
        self.assertTrue(path.exists())
        self.core.att_pins[100] = {two['sha']}
        await service.h_attach_release(self.core, {'lease': two['lease']})
        await self.core.attachments_gc(everything=True)
        self.assertTrue(path.exists())
        self.core.att_pins.pop(100)
        await self.core.attachments_gc(everything=True)
        self.assertFalse(path.exists())

    async def test_inbox_rejects_link_to_original(self):
        attachments.INBOX.mkdir(exist_ok=True)
        original = ROOT / 'original.png'
        original.write_bytes(b'prueba')
        link = attachments.INBOX / 'link.bin'
        link.symlink_to(original)
        with self.assertRaises(ValueError):
            await service.h_attach_import(self.core, {'path': str(link)})
        self.assertFalse(link.is_symlink())
        self.assertEqual(original.read_bytes(), b'prueba')

    async def test_destinations_and_visual_memory_require_confirmation(self):
        calls = []
        reading, finish = threading.Event(), threading.Event()

        class GeminiFixture(providers.Gemini):
            def stream(self, messages, **kwargs):
                calls.append(messages)
                reading.set()
                if not finish.wait(5):
                    raise RuntimeError('el banco no liberó la petición')
                yield 'text', 'Veo un marcador sintético.\n<rory>' + json.dumps({
                    'emocion': 'neutral', 'intensidad': 0.3, 'gesto': 'ninguno',
                    'recordar': 'El marcador visual dice MORADO_314'}) + '</rory>'

        provider = GeminiFixture(self.core.settings)
        model = 'gemini-3.5-flash-lite'
        destination = providers.image_destination(provider, model, 'nube')
        self.core.router.plan = lambda: ([(provider, model, 'nube')], None)
        self.assertTrue(destination['external'])
        local_alias = providers.Ollama(self.core.settings, url='http://ollama.example.invalid:11434')
        self.assertFalse(providers.image_destination(local_alias, 'test', 'local')['allowed'])
        att = await self.upload('vision', 'blue')
        first = await self.core.send({'text': 'Describe la imagen', 'attachments': [att['lease']]}, from_voice=True)
        await asyncio.wait_for(self.core.gens[first['conv']].task, 5)
        self.assertEqual(calls, [])
        self.assertIn('Autoriza', self.core.store.msg_get(first['msg'])['meta']['error'])
        retry = await self.core.regenerate({'conv': first['conv'], 'image_approvals': [destination['id']]})
        task = self.core.gens[first['conv']].task
        try:
            self.assertTrue(await asyncio.to_thread(reading.wait, 4))
            self.assertEqual((await self.core.attachments_gc(everything=True))['protected'], 1)
            self.assertTrue(attachments.exists(att))
        finally:
            finish.set()
        await asyncio.wait_for(task, 5)
        self.assertTrue(any(m.get('images') for m in calls[0]))
        self.assertEqual(self.core.store.msg_get(retry['msg'])['status'], 'ok')
        self.assertEqual(self.core.store.q('SELECT * FROM memories'), [])
        proposal = next(e for e in self.events if e['ev'] == 'memory.proposed')['items'][0]
        await service.h_mem_add(self.core, proposal)
        self.assertIn('MORADO_314', self.core.store.q('SELECT * FROM memories')[0]['content'])
        text_only = await self.core.send({'conv': first['conv'], 'text': 'Continúa por voz'}, from_voice=True)
        await asyncio.wait_for(self.core.gens[first['conv']].task, 5)
        self.assertEqual(self.core.store.msg_get(text_only['msg'])['status'], 'ok')
        self.assertFalse(any(m.get('images') for m in calls[-1]))


if __name__ == '__main__':
    unittest.main(verbosity=2)
