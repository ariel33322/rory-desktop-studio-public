"""Reconocimiento de voz persistente (sherpa-onnx) en un proceso aislado.

Motores: kroko (zipformer en streaming, español, CC-BY-SA) o nemo (FastConformer CTC español, CC-BY-4.0).

Protocolo privado por tuberías heredadas:
  stdout al cargar: {"ready": true}
  stdin:  una línea JSON {"bytes": N} seguida de N bytes PCM s16le, 16 kHz, mono
  stdout: una línea JSON {"text": "..."}
El audio solo existe en memoria. uso: asr_worker.py MOTOR DIR_MODELO HILOS
"""
import json
import sys
from pathlib import Path

import numpy as np
import sherpa_onnx as so

engine, d, threads = sys.argv[1], Path(sys.argv[2]), int(sys.argv[3])
if engine == 'nemo':
    rec = so.OfflineRecognizer.from_nemo_ctc(model=str(d / 'model.int8.onnx'), tokens=str(d / 'tokens.txt'),
                                             num_threads=threads)

    def recognize(x):
        s = rec.create_stream()
        s.accept_waveform(16000, x)
        rec.decode_stream(s)
        return s.result.text
else:
    encoder = d / 'encoder.opt.onnx' if (d / 'encoder.opt.onnx').is_file() else d / 'encoder.onnx'
    rec = so.OnlineRecognizer.from_transducer(encoder=str(encoder), decoder=str(d / 'decoder.onnx'),
                                              joiner=str(d / 'joiner.onnx'), tokens=str(d / 'tokens.txt'),
                                              num_threads=threads, decoding_method='greedy_search')

    def recognize(x):
        s = rec.create_stream()
        for i in range(0, len(x), 1600):
            s.accept_waveform(16000, x[i:i + 1600])
            while rec.is_ready(s):
                rec.decode_stream(s)
        s.accept_waveform(16000, np.zeros(16000, np.float32))   # cola de silencio: vacía el contexto
        s.input_finished()
        while rec.is_ready(s):
            rec.decode_stream(s)
        return rec.get_result(s)
out = sys.stdout
out.write('{"ready": true}\n')
out.flush()
inp = sys.stdin.buffer
while line := inp.readline():
    try:
        size = int(json.loads(line)['bytes'])
    except (ValueError, KeyError, TypeError):
        break
    if not 0 <= size <= 16000 * 2 * 60:
        break
    pcm = inp.read(size)
    if len(pcm) < size:
        break
    text = recognize(np.frombuffer(pcm, '<i2').astype(np.float32) / 32768)
    out.write(json.dumps({'text': text.strip()}, ensure_ascii=False) + '\n')
    out.flush()
