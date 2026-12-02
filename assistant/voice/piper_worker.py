"""Private pipe protocol. stdout contains one JSON header followed by PCM per request."""
import json
import sys
from pathlib import Path

import onnxruntime as ort
from piper import PiperVoice, SynthesisConfig
from piper.config import PiperConfig

model, threads = sys.argv[1:]
options = ort.SessionOptions()
options.intra_op_num_threads = int(threads)
options.inter_op_num_threads = 1
options.add_session_config_entry('session.intra_op.allow_spinning', '0')
options.add_session_config_entry('session.inter_op.allow_spinning', '0')
config_path = Path(model + '.json')
with config_path.open() as f:
    config = PiperConfig.from_dict(json.load(f))
patched = Path(model).with_suffix('.aligned.onnx')
session = ort.InferenceSession(str(patched) if patched.is_file() else model, sess_options=options,
                               providers=['CPUExecutionProvider'])
voice = PiperVoice(session=session, config=config)
speaker = next((speaker_id for name, speaker_id in (config.speaker_id_map or {}).items()
                if name.casefold() in ('f', 'female')), None)
out = sys.stdout.buffer
for line in sys.stdin:
    req = json.loads(line)
    chunks = list(voice.synthesize(req['text'], SynthesisConfig(length_scale=1 / req['speed'], speaker_id=speaker),
                                  include_alignments=True))
    pcm = b''.join(c.audio_int16_bytes for c in chunks)
    alignments = []
    for chunk in chunks:
        aligned = getattr(chunk, 'phoneme_alignments', None)
        if not aligned:
            alignments = []
            break
        alignments.extend((a.phoneme, int(a.num_samples)) for a in aligned)
    out.write((json.dumps({'bytes': len(pcm), 'rate': voice.config.sample_rate,
                           'alignment': alignments}) + '\n').encode())
    out.write(pcm)
    out.flush()
