"""Release checks for ElevenLabs budget handling. No sockets or credentials."""
import sys
import tempfile
import threading
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from core import config, paths
from voice import elevenlabs as el


class BudgetTests(unittest.TestCase):
    def test_expired_server_period_does_not_reset_budget_each_request(self):
        with tempfile.TemporaryDirectory() as directory:
            ledger = el.Ledger(Path(directory) / 'usage.json')
            expired = int(time.time()) - 60
            ledger.charge(12, 12, 'test', expired)
            ledger.charge(5, 5, 'test', expired)
            self.assertEqual(ledger.used(expired), (17, 17))

    def test_accepted_charges_are_serialized_with_budget_checks(self):
        cfg = dict(config.DEFAULTS['voice'], el_voice_id='fixture', el_model='eleven_v4',
                   el_budget_period=6, el_budget_day=6, el_external_consent=True)
        with tempfile.TemporaryDirectory() as directory, patch.object(paths, 'STATE', Path(directory)):
            engine = el.Engine()
            response = Mock()
            response.resp.read1.return_value = b''
            entered = threading.Event()
            finish = threading.Event()

            def connect(*args, **kwargs):
                entered.set()
                if not finish.wait(2):
                    raise AssertionError('unreleased fixture')
                return response

            def send():
                return engine.stream('Prueba', cfg, lambda *_: None, el.Cancel(engine))

            with patch.object(el, '_open', side_effect=connect) as request, ThreadPoolExecutor(max_workers=2) as workers:
                first = workers.submit(send)
                try:
                    self.assertTrue(entered.wait(1))
                    second = workers.submit(send)
                finally:
                    finish.set()
                self.assertEqual(first.result(timeout=3), 6)
                with self.assertRaisesRegex(el.ElError, 'Límite'):
                    second.result(timeout=3)
                self.assertEqual(request.call_count, 1)
                response.close.assert_called_once()


if __name__ == '__main__':
    unittest.main(verbosity=2)
