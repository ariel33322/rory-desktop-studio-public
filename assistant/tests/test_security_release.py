"""Release security regressions with no real credentials, services or network."""
import copy
import json
import os
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from core import config, diagnostics, engine, net, paths, providers, router, secrets, tools
from core.repetition import RepetitionGuard
from voice import elevenlabs


class ReleaseSecurityTests(unittest.TestCase):
    def test_repeat_and_ordinary_text(self):
        guard = RepetitionGuard()
        for chunk in ('Uno, dos, tres. ', 'Uno, dos, tres. ', 'Aquí termina la enumeración.'):
            self.assertFalse(guard.feed(chunk))
        for _ in range(5):
            self.assertFalse(guard.feed('otra vez lo mismo '))
        self.assertTrue(guard.feed('otra vez lo mismo '))
        self.assertTrue(RepetitionGuard().feed('a' * 100))

    def test_explicit_provider_and_offline_routing(self):
        cfg = copy.deepcopy(config.DEFAULTS)
        r = object.__new__(router.Router)
        r.settings = cfg
        r.local = Mock(return_value=(Mock(), 'local-model'))
        r.cloud = Mock(side_effect=AssertionError('external route touched'))
        for mode, permit in [('local', 'gemini'), ('auto', ''), ('auto', 'anthropic')]:
            cfg['ai']['mode'] = mode
            cfg['ai']['cloud']['external_consent'] = permit
            self.assertEqual(r.plan()[0][0][2], 'local')
        self.assertFalse(elevenlabs.Engine().available(cfg['voice']))
        self.assertFalse(cfg['voice']['wake'])

    def test_local_addresses_and_namespace(self):
        cfg = copy.deepcopy(config.DEFAULTS)
        for value in ('http://example.invalid:1234', 'http://user:pass@127.0.0.1:5000', 'http://localhost:1234'):
            cfg['ai']['local']['compatible_url'] = value
            self.assertFalse(providers.CompatibleURL(cfg).check()[0])
        cfg['ai']['local']['compatible_url'] = 'http://127.0.0.1:1234/v1'
        self.assertTrue(providers.CompatibleURL(cfg).check()[0])
        llm = object.__new__(engine.LlamaEngine)
        llm.settings = cfg
        llm.sock = paths.LLAMA_SOCK
        llm.cache_dir = Mock(return_value=Path('/tmp/test-cache'))
        with patch.object(engine.shutil, 'which', return_value=None):
            with self.assertRaisesRegex(engine.EngineError, 'unshare'):
                llm.command()
        with patch.object(engine.shutil, 'which', return_value='/usr/bin/unshare'):
            cmd = llm.command()
        self.assertEqual(cmd[:3], ['unshare', '-rn', '--'])
        self.assertEqual(cmd[cmd.index('--host') + 1], str(paths.LLAMA_SOCK))

    def test_private_diagnostics_and_redaction(self):
        marker = 'do-not-copy-fixture'
        with patch.dict(os.environ, {'RORY_GEMINI_API_KEY': marker}):
            self.assertNotIn(marker, secrets.redact('error ' + marker))
            with self.assertRaisesRegex(net.NetError, 'URL no puede contener credenciales'):
                net.Stream('GET', 'https://example.invalid/?key=' + marker)
            self.assertNotIn(marker, json.dumps(diagnostics.report()))
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp) / 'ipc'
            d.mkdir(mode=0o700)
            self.assertEqual(diagnostics.permissions(d, stat.S_IFDIR, 0o700), 'ok')
            link = Path(tmp) / 'other'
            link.symlink_to(d)
            self.assertEqual(diagnostics.permissions(link, stat.S_IFDIR, 0o700), 'unexpected_type')

    def test_no_model_tools(self):
        registry = tools.ToolRegistry()
        self.assertEqual(registry.for_model(), [])
        with self.assertRaises(PermissionError):
            registry.invoke('abrir_aplicacion', {})

    def test_remote_errors_without_socket(self):
        p = providers.Gemini(config.DEFAULTS)
        for code, kind in [(401, 'auth'), (429, 'rate'), (404, 'model_unavailable'), (None, 'network')]:
            error = net.NetError(net.classify(code) if code else 'network', 'fixture', code)
            self.assertEqual(p.api_error(error).kind, kind)
            self.assertFalse(p.api_error(error).started)
        for code, kind in [(401, 'auth'), (402, 'credits'), (404, 'voice'), (429, 'rate'), (None, 'network')]:
            error = net.NetError(net.classify(code) if code else 'network', 'fixture', code)
            self.assertEqual(elevenlabs._wrap(error).kind, kind)


if __name__ == '__main__':
    unittest.main(verbosity=2)
