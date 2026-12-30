#!/usr/bin/env python3
"""Autorizaciones persistentes de imágenes (proveedor + endpoint + modelo). Núcleo en proceso, proveedor Gemini
falso (sin red): texto sin imágenes no pregunta, reenvío histórico, «permitir siempre», persistencia tras reiniciar,
revocación, cambio de modelo y de endpoint, «solo texto» y memoria visual independiente.
Uso: python3 tests/test_vision_auth.py"""
import asyncio
import io
import json
import os
import tempfile
import unittest
from pathlib import Path

from PIL import Image
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

WORK = tempfile.TemporaryDirectory(prefix='rory-vauth-', dir=os.environ.get('RORY_TEST_TMP'))
ROOT = Path(WORK.name)
os.environ.update(RORY_HOME=str(ROOT / 'home'), RORY_AVATAR_SOCK=str(ROOT / 'sin-avatar'),
                  RORY_RUNTIME=str(ROOT / 'run'), RORY_SECRETS_BACKEND='file')
from core import attachments, providers, service, vision_auth  # noqa: E402

CALLS = []


class GeminiFake(providers.Gemini):
    def stream(self, messages, **kw):
        CALLS.append(messages)
        yield 'text', 'Listo.\n<rory>' + json.dumps({'emocion': 'neutral', 'intensidad': 0.3, 'gesto': 'ninguno',
                                                    'recordar': 'La imagen mostraba AZUL_77'}) + '</rory>'


class Auth(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        CALLS.clear()
        self.core = service.Core()
        s = self.core.settings.data
        s['ai'].update(simulate=False, mode='cloud')
        s['ai']['cloud'].update(provider='gemini', external_consent='gemini')
        s['ai']['cloud']['models']['gemini'] = 'gemini-3.5-flash-lite'
        s['memory']['capture'] = 'auto'
        s['ai']['context']['summaries'] = False
        self.events = []
        self.core.emit = self.events.append
        self.core.voice.begin = lambda _: None
        self.core.loop = asyncio.get_running_loop()
        self.core.router.cloud = lambda: (GeminiFake(self.core.settings), s['ai']['cloud']['models']['gemini'])
        self.core.router.plan = lambda: ([(*self.core.router.cloud(), 'nube')], None)

    async def asyncTearDown(self):
        providers.ENDPOINT_OVERRIDE.pop('gemini', None)
        self.core.router.shutdown()
        self.core.store.db.close()

    async def upload(self, color):
        attachments.INBOX.mkdir(parents=True, exist_ok=True)
        p = attachments.INBOX / f'{color}.bin'
        b = io.BytesIO(); Image.new('RGB', (19, 11), color).save(b, 'PNG'); p.write_bytes(b.getvalue())
        return await service.h_attach_import(self.core, {'path': str(p), 'name': f'{color}.png'})

    async def turn(self, **req):
        r = await (self.core.regenerate(req) if req.pop('regen', False) else self.core.send(req, from_voice=True))
        await asyncio.wait_for(self.core.gens[r['conv']].task, 5)
        return r, self.core.store.msg_get(r['msg'])

    async def dests(self, **req):
        return await service.h_image_destinations(self.core, req)

    async def test_flow(self):
        vision_auth.revoke()
        # 1. texto en una conversación sin imágenes: nunca pregunta ni bloquea
        r, m = await self.turn(text='hola')
        self.assertEqual(await self.dests(conv=r['conv']), [])
        self.assertEqual(m['status'], 'ok')
        conv = r['conv']
        mem0 = len(self.core.store.q('SELECT * FROM memories'))     # el «hola» (sin imágenes) sí puede guardar
        # 2. con imagen y sin autorización: se pregunta; el núcleo no llama al proveedor
        d = await self.dests(conv=conv, attached=True)
        self.assertEqual([x['reason'] for x in d], ['attached'])
        att = await self.upload('blue')
        _, m = await self.turn(conv=conv, text='mira', attachments=[att['lease']])
        self.assertEqual(len(CALLS), 1)          # solo el «hola»
        self.assertIn('Autoriza', m['meta']['error'])
        # 3. texto que reenviaría la imagen anterior a un destino no autorizado: se informa (reason=history)
        d = await self.dests(conv=conv)
        self.assertEqual((d[0]['reason'], d[0]['history']), ('history', 1))
        # 4. «solo texto»: se envía sin imágenes y se avisa
        _, m = await self.turn(conv=conv, text='¿sigues ahí?')
        self.assertFalse(any(x.get('images') for x in CALLS[-1]))
        self.assertIn('no recibió imágenes', m['meta'].get('vision_note', ''))
        # 5. «permitir una vez»: no se guarda
        _, m = await self.turn(conv=conv, text='otra', image_approvals=[d[0]['id']])
        self.assertTrue(any(x.get('images') for x in CALLS[-1]))
        self.assertEqual(vision_auth.listing(), [])
        # 6. «permitir siempre»: se guarda y deja de preguntar (texto e imágenes)
        att2 = await self.upload('green')
        _, m = await self.turn(conv=conv, text='y esta', attachments=[att2['lease']],
                               image_approvals=[d[0]['id']], image_remember=True)
        self.assertEqual(m['status'], 'ok')
        self.assertEqual([a['id'] for a in vision_auth.listing()], [d[0]['id']])
        self.assertEqual(await self.dests(conv=conv), [])
        self.assertEqual(await self.dests(conv=conv, attached=True), [])
        n = len(CALLS)
        _, m = await self.turn(conv=conv, text='¿qué color era?')          # sin aprobación en la petición
        self.assertEqual(len(CALLS), n + 1)
        self.assertTrue(any(x.get('images') for x in CALLS[-1]))
        # 7. la memoria visual sigue necesitando su propia confirmación
        self.assertEqual(len(self.core.store.q('SELECT * FROM memories')), mem0)
        # 8. persistencia tras reiniciar (archivo privado)
        self.assertEqual(oct(vision_auth.PATH.stat().st_mode & 0o777), '0o600')
        self.assertTrue(vision_auth.allowed(d[0]['id']))
        # 9. cambio de modelo o de endpoint: otro destino, se vuelve a preguntar
        self.core.settings.data['ai']['cloud']['models']['gemini'] = 'gemini-3.1-flash-lite'
        self.assertEqual(len(await self.dests(conv=conv)), 1)
        self.core.settings.data['ai']['cloud']['models']['gemini'] = 'gemini-3.5-flash-lite'
        providers.ENDPOINT_OVERRIDE['gemini'] = 'https://otro.example.invalid'
        self.assertEqual(len(await self.dests(conv=conv)), 1)
        providers.ENDPOINT_OVERRIDE.pop('gemini')
        self.assertEqual(await self.dests(conv=conv), [])
        # 10. «permitir siempre» no guarda ids ajenos a la configuración vigente
        service.remember_approvals(self.core, {'image_remember': True}, frozenset({'0' * 64}))
        self.assertEqual(len(vision_auth.listing()), 1)
        # 11. tope de reenvío 0: un texto no reenvía nada y no pregunta
        await service.h_vision_auth_revoke(self.core, {'dest': d[0]['id']})
        self.assertEqual(vision_auth.listing(), [])
        self.core.settings.data['vision']['context_images'] = 0
        self.assertEqual(await self.dests(conv=conv), [])
        self.core.settings.data['vision']['context_images'] = 6
        # 12. revocada: el núcleo vuelve a bloquear las imágenes (sin llamada) y la regeneración pregunta
        self.assertEqual((await self.dests(conv=conv))[0]['reason'], 'history')
        self.assertEqual((await self.dests(conv=conv, regenerate=True))[0]['reason'], 'history')
        n = len(CALLS)
        _, m = await self.turn(conv=conv, text='sin imágenes')
        self.assertFalse(any(x.get('images') for x in CALLS[n]))
        with self.assertRaises(ValueError):
            await service.h_vision_auth_revoke(self.core, {'dest': '../x'})


if __name__ == '__main__':
    unittest.main(verbosity=2)
