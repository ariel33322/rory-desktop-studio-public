"""Regression tests for Gemini's REST wire contract, without network or real credentials."""
import json
import sys
import threading
import unittest
from pathlib import Path
from unittest.mock import Mock, patch
from urllib.parse import parse_qs, urlsplit

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from core import config, net, providers


class GeminiTests(unittest.TestCase):
    key = 'test-google-secret'
    messages = [{'role': 'system', 'content': 'Personalidad y memoria'},
                {'role': 'user', 'content': 'Hola'}, {'role': 'assistant', 'content': 'Hola, soy Rory'},
                {'role': 'user', 'content': '¿Me recuerdas?'}]

    def setUp(self):
        self.gemini = providers.Gemini(config.DEFAULTS)
        self.gemini.key = Mock(return_value=self.key)
        self.stream = Mock()
        self.gemini._open = Mock(return_value=self.stream)

    def generate(self, model='gemini-3.5-flash-lite'):
        return self.gemini.stream(self.messages, model, 0.7, 700, threading.Event())

    def events(self, *events):
        self.stream.sse.return_value = iter((None, json.dumps(event)) for event in events)

    def test_payload_preserves_system_and_history_and_uses_minimal(self):
        self.events({'candidates': [{'content': {'parts': [{'text': 'oculto', 'thought': True}, {'text': 'Hola'}]}}]},
                    {'candidates': [{'content': {'parts': [{'text': ', claro'}]}}], 'usageMetadata': {'promptTokenCount': 12}})
        self.assertEqual(list(self.generate('models/gemini-3.5-flash-lite')),
                         [('text', 'Hola'), ('text', ', claro'), ('usage', {'prompt': 12, 'completion': None})])
        _, method, url, headers, body = self.gemini._open.call_args.args
        self.assertEqual(method, 'POST')
        self.assertTrue(url.endswith('/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse'))
        self.assertNotIn(self.key, url)
        self.assertEqual(headers['x-goog-api-key'], self.key)
        self.assertEqual(body['systemInstruction']['parts'][0]['text'], 'Personalidad y memoria')
        self.assertEqual([m['role'] for m in body['contents']], ['user', 'model', 'user'])
        self.assertEqual(body['generationConfig'],
                         {'maxOutputTokens': 700, 'thinkingConfig': {'thinkingLevel': 'MINIMAL'}})

    def test_budget_is_limited_to_known_legacy_models(self):
        for model, expected in [('gemini-2.5-flash', {'thinkingBudget': 0}), ('gemini-3.8-flash', None)]:
            with self.subTest(model=model):
                self.events({'candidates': [{'content': {'parts': [{'text': 'Hola'}]}}]})
                list(self.generate(model))
                self.assertEqual(self.gemini._open.call_args.args[-1]['generationConfig'].get('thinkingConfig'), expected)

    def test_paginated_model_discovery_filters_methods_and_deduplicates(self):
        one = {'name': 'models/gemini-3.5-flash-lite', 'supportedGenerationMethods': ['generateContent']}
        two = {'name': 'models/gemini-3.1-flash-lite', 'supportedGenerationMethods': ['generateContent']}
        excluded = {'name': 'models/embedding', 'supportedGenerationMethods': ['embedContent']}
        with patch.object(net, 'Stream', side_effect=[
                Mock(**{'json.return_value': {'models': [one, excluded], 'nextPageToken': 'a+/='}}),
                Mock(**{'json.return_value': {'models': [one, two]}})]) as requests:
            self.assertEqual(self.gemini.discover(), ['gemini-3.1-flash-lite', 'gemini-3.5-flash-lite'])
        method, url, headers = requests.call_args.args
        self.assertEqual(method, 'GET')
        self.assertEqual(parse_qs(urlsplit(url).query)['pageToken'], ['a+/='])
        self.assertNotIn(self.key, url)
        self.assertEqual(headers, {'x-goog-api-key': self.key})

    def test_invalid_model_id_is_rejected_before_transport(self):
        with self.assertRaises(providers.ProviderError):
            next(self.generate('../../secret?key=bad'))
        self.gemini._open.assert_not_called()

    def test_google_error_preserves_field_without_credential(self):
        detail = {'error': {'code': 400, 'status': 'INVALID_ARGUMENT', 'message': f'bad {self.key}',
                            'details': [{'fieldViolations': [{'field': 'generationConfig.thinkingConfig'}]}]}}
        self.events(detail)
        with self.assertRaises(providers.ProviderError) as caught:
            next(self.generate())
        self.assertIn('generationConfig.thinkingConfig', str(caught.exception))
        self.assertNotIn(self.key, str(caught.exception))
        self.assertFalse(caught.exception.started)

    def test_unavailable_model_explains_catalog(self):
        self.gemini._open.side_effect = net.NetError('bad_request', 'HTTP 404: NOT_FOUND', 404)
        with self.assertRaises(providers.ProviderError) as caught:
            next(self.generate())
        self.assertEqual(caught.exception.kind, 'model_unavailable')
        self.assertIn('proyecto', str(caught.exception))

    def test_error_after_text_keeps_stream_started(self):
        self.events({'candidates': [{'content': {'parts': [{'text': 'Hola'}]}}]},
                    {'error': {'code': 503, 'message': 'Unavailable'}})
        stream = self.generate()
        self.assertEqual(next(stream), ('text', 'Hola'))
        with self.assertRaises(providers.ProviderError) as caught:
            next(stream)
        self.assertTrue(caught.exception.started)

    def test_thought_only_max_tokens_has_actionable_failure(self):
        self.events({'candidates': [{'finishReason': 'MAX_TOKENS', 'content': {'parts': [{'thought': True, 'text': 'oculto'}]}}]})
        with self.assertRaisesRegex(providers.ProviderError, 'límite de salida'):
            list(self.generate())


if __name__ == '__main__':
    unittest.main(verbosity=2)
