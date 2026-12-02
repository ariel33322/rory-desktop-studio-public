"""Supertonic 3 (sherpa-onnx) con el mismo protocolo privado que piper_worker.py.

stdin: una línea JSON por petición {"text", "speed", "sid", "steps"}. stdout: cabecera JSON + PCM s16le.
Supertonic no da duraciones por fonema: la boca del avatar sigue la envolvente de energía.
uso: supertonic_worker.py DIR_MODELO HILOS
"""
import json
import sys
from pathlib import Path

import numpy as np
import sherpa_onnx as so

d, threads = Path(sys.argv[1]), int(sys.argv[2])
files = {'duration_predictor': 'duration_predictor.int8.onnx', 'text_encoder': 'text_encoder.int8.onnx',
         'vector_estimator': 'vector_estimator.int8.onnx', 'vocoder': 'vocoder.int8.onnx',
         'tts_json': 'tts.json', 'unicode_indexer': 'unicode_indexer.bin', 'voice_style': 'voice.bin'}
tts = so.OfflineTts(so.OfflineTtsConfig(model=so.OfflineTtsModelConfig(
    supertonic=so.OfflineTtsSupertonicModelConfig(**{k: str(d / v) for k, v in files.items()}),
    num_threads=threads, provider='cpu'), max_num_sentences=1))
out = sys.stdout.buffer
for line in sys.stdin:
    req = json.loads(line)
    gc = so.GenerationConfig()
    gc.sid = int(req.get('sid', 0))
    gc.speed = float(req.get('speed', 1.0))
    gc.num_steps = int(req.get('steps', 5))
    gc.extra = {'lang': 'es'}
    r = tts.generate(req['text'], gc)
    pcm = (np.clip(np.asarray(r.samples), -1, 1) * 32767).astype('<i2').tobytes()
    out.write((json.dumps({'bytes': len(pcm), 'rate': r.sample_rate, 'alignment': []}) + '\n').encode())
    out.write(pcm)
    out.flush()
