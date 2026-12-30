"""Adaptador local del protocolo PCM de Rory para ef_dora."""
import json
import sys
from pathlib import Path
import numpy as np
import onnxruntime as ort
from kokoro_onnx import Kokoro

root = Path(sys.argv[1])
opts = ort.SessionOptions()
opts.intra_op_num_threads = int(sys.argv[2])
opts.inter_op_num_threads = 1
session = ort.InferenceSession(str(root / 'models/kokoro-v1.0.cpu-u8.onnx'),
                               sess_options=opts, providers=['CPUExecutionProvider'])
tts = Kokoro.from_session(session, str(root / 'voices/voices-v1.0.bin'))
out = sys.stdout.buffer
for line in sys.stdin.buffer:
    req = json.loads(line)
    x, rate = tts.create(req['text'], voice='ef_dora', lang='es', speed=float(req['speed']))
    if rate != 24000 or x.ndim != 1 or not x.size or not np.isfinite(x).all():
        raise ValueError('Audio de Dora inválido')
    pcm = (np.clip(x, -1, 1) * 32767).astype('<i2').tobytes()
    out.write((json.dumps({'bytes': len(pcm), 'rate': rate, 'alignment': []}) + '\n').encode())
    out.write(pcm)
    out.flush()
