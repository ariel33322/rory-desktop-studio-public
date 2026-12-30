import asyncio
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from voice import phonon
from voice.controller import Voice


class PhononTests(unittest.IsolatedAsyncioTestCase):
    async def test_bounded_and_interruptible(self):
        closed = []
        def chunks(text, threads, gain_db):
            try:
                while True:
                    yield b'\x01\x00'
            finally:
                closed.append(True)
        with patch.object(phonon, '_chunks', chunks):
            job = phonon.Job('prueba')
            await asyncio.wait_for(job.started.wait(), 2)
            self.assertEqual((await job.queue.get())[1], b'\x01\x00')
            await asyncio.wait_for(job.stop(), 2)
            self.assertEqual(closed, [True])

    async def test_fallback_before_audio(self):
        cfg = dict(voice='phonon-ximena', engine='piper', tts_mode='offline')
        voice = Voice(SimpleNamespace(), lambda *args: None)
        voice.piper.synthesize = AsyncMock(return_value=(b'aa', 22050, []))
        def broken(text, threads, gain_db):
            raise OSError('modelo ausente')
            yield
        with patch.object(phonon, '_chunks', broken):
            result = await voice.synthesize('prueba', cfg)
        self.assertEqual(result[1], 22050)
        self.assertEqual(voice.piper.synthesize.await_args.args[1]['voice'], 'es_MX-claude-high')
        self.assertEqual(cfg['voice'], 'phonon-ximena')

    def test_gain_and_limit(self):
        import numpy as np
        data = np.array([-1, -.25, 0, .25, 1], dtype=np.float32)
        def pcm(db):
            return np.frombuffer(phonon._pcm16(data, db), dtype='<i2')
        self.assertEqual(pcm(0).tolist(), [-32767, -8192, 0, 8192, 32767])
        self.assertEqual(pcm(6)[3], round(.25 * 32767 * 10 ** .3))
        self.assertLessEqual(max(abs(pcm(12))), round(.95 * 32767))
        self.assertEqual(pcm(12).tolist(), pcm(40).tolist())
        self.assertEqual(phonon._pcm16(data, 6), phonon._pcm16(data[:2], 6) +
                         phonon._pcm16(data[2:], 6))
