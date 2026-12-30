"""Framing and signal processing shared by the voice controller and diagnostics."""
import io
import math
import re
import struct
import wave
from collections import deque

RATE = 16000
FRAME_MS = 30
FRAME_BYTES = RATE * FRAME_MS // 1000 * 2
# id → (motor, locutor, etiqueta). Orden: primero las femeninas que funcionan en tiempo real en este equipo
# (tests/results/fase5-tts.json). La voz definitiva la elige el usuario escuchándolas.
VOICES = {
    'phonon-ximena': ('phonon', None, 'Ximena · México · Gradium Phonon 40M'),
    'ef_dora': ('kokoro', None, 'Dora · español (Kokoro)'),
    'es_MX-claude-high': ('piper', None, 'Claude · México · femenina (Piper)'),
    'es_ES-sharvard-medium': ('piper', None, 'Sharvard F · España · femenina (Piper)'),
    'supertonic-f1': ('supertonic', 0, 'Supertonic 3 · femenina 1'),
    'supertonic-f2': ('supertonic', 1, 'Supertonic 3 · femenina 2'),
    'supertonic-f3': ('supertonic', 2, 'Supertonic 3 · femenina 3'),
    'supertonic-f4': ('supertonic', 3, 'Supertonic 3 · femenina 4'),
    'supertonic-f5': ('supertonic', 4, 'Supertonic 3 · femenina 5'),
    'es_MX-ald-medium': ('piper', None, 'Ald · México · masculina (Piper)'),
    'es_MX-ald-x_low': ('piper', None, 'Ald x_low · masculina, ligera (Piper)'),
}
DEFAULT_VOICE = 'es_MX-claude-high'
# Voz humana real (tests/results/fase5-asr.json): Kroko (zipformer en streaming) WER 3,3 % limpia y con ruido,
# 26 % con conversación de fondo, ~0,14 s tras la voz; NeMo 5 % / 6 % / 71 %, ~0,3 s; Whisper tiny con la
# configuración original 18,7 % y ~7 s. Whisper queda como alternativa.
ASR_MODELS = ('kroko-es', 'nemo-es', 'tiny-q5_1', 'base-q5_1', 'tiny', 'base')


def rms(pcm):
    samples = memoryview(pcm).cast('h')
    return math.sqrt(sum(x * x for x in samples) / len(samples)) if samples else 0


NOISE_K = 2.2        # la voz debe superar este múltiplo del ruido de fondo
WARMUP = 8           # tramas (240 ms) para estimar el ruido cuando no se conoce de antemano
TAIL = 10            # tramas de silencio final que se conservan (300 ms): finales de palabra débiles
MIN_VOICED = 8       # tramas con voz (240 ms) para que el silencio cierre la toma; menos es un arranque falso


class Endpoint:
    """Energy gate with onset hysteresis, pre-roll and trailing silence.

    The effective threshold adapts to the room: max(threshold, NOISE_K × noise floor), where the floor is the
    median level of recent non-speech frames. With a high microphone gain the fixed threshold alone sits below
    the noise and the take never ends (measured in the real session: floor ≈ 2800 RMS vs threshold 350)."""
    def __init__(self, threshold, silence_ms, automatic=True, noise=None):
        self.threshold = threshold
        self.silence = math.ceil(silence_ms / FRAME_MS)
        self.auto = automatic
        self.before = deque(maxlen=10)
        self.blevels = deque(maxlen=10)     # niveles de las tramas de `before`
        self.frames = []
        self.onset = self.quiet = 0
        self.levels = deque(maxlen=66)
        self.noise = noise or 0
        self.known = noise is not None
        self.warm = []
        self.voiced = 0
        self.false_starts = 0

    def gate(self):
        return max(self.threshold, NOISE_K * self.noise)

    def learn(self, level):
        self.levels.append(level)
        self.noise = sorted(self.levels)[len(self.levels) // 2]

    def feed(self, frame):
        level = rms(frame)
        if self.frames:
            voiced = level >= self.gate()     # durante la toma el ruido no se reestima (no deriva con la voz)
            self.frames.append(frame)
            self.voiced += voiced
            self.quiet = 0 if voiced else self.quiet + 1
            if self.auto and self.quiet >= self.silence and self.voiced < MIN_VOICED:
                # Un golpe o un pico de ruido abrió la toma: se descarta y se sigue esperando la voz.
                self.before.extend(self.frames[-self.before.maxlen:])
                self.blevels.extend(rms(f) for f in self.frames[-self.blevels.maxlen:])
                self.frames, self.quiet, self.onset, self.voiced = [], 0, 0, 0
                self.false_starts += 1
                return False
            return self.auto and self.quiet >= self.silence
        self.before.append(frame)
        self.blevels.append(level)
        if not self.known:
            # Sin ruido conocido: 240 ms para estimarlo (percentil 30, que tolera voz temprana) y después se
            # revisan las tramas guardadas, para no perder una frase que empezó enseguida.
            self.warm.append(level)
            if len(self.warm) < WARMUP:
                return False
            self.known = True
            self.noise = sorted(self.warm)[len(self.warm) * 3 // 10]
            gate, run = self.gate(), 0
            for i, lv in enumerate(self.blevels):
                if lv < gate:
                    self.learn(lv)
                run = run + 1 if lv >= gate else 0
                if run >= 3:
                    self.frames.extend(self.before)
                    self.voiced = sum(x >= gate for x in self.blevels)
                    tail = list(self.blevels)[i + 1:]
                    self.quiet = next((k for k, x in enumerate(reversed(tail)) if x >= gate), len(tail))
                    return self.auto and self.quiet >= self.silence
            self.onset = run
            return False
        voiced = level >= self.gate()
        if not voiced:
            self.learn(level)
        self.onset = self.onset + 1 if voiced else 0
        if self.onset >= 3:
            self.frames.extend(self.before)
            self.voiced = self.onset
        return False

    def result(self):
        end = len(self.frames) - max(0, self.quiet - TAIL)
        return b''.join(self.frames[:end])


def noise_floor(frames):
    """Ruido de fondo de un tramo reciente: percentil 30 del nivel por trama (ignora la voz)."""
    levels = sorted(rms(f) for f in frames)
    return levels[len(levels) * 3 // 10] if len(levels) >= WARMUP else None


def wav_bytes(pcm, rate=RATE):
    out = io.BytesIO()
    with wave.open(out, 'wb') as f:
        f.setparams((1, 2, rate, 0, 'NONE', 'not compressed'))
        f.writeframes(pcm)
    return out.getvalue()


def read_wav(data):
    with wave.open(io.BytesIO(data), 'rb') as f:
        if f.getsampwidth() != 2 or f.getnchannels() != 1:
            raise ValueError('se esperaba WAV mono PCM de 16 bits')
        return f.readframes(f.getnframes()), f.getframerate()


def clean(text):
    text = re.sub(r'!?\[([^\]\n]*)\]\([^\n)]*\)', r'\1', text)
    text = re.sub(r'(?:https?://|www\.)[^\s<>]+|<[^>]*>|\x60[^\x60\n]*\x60', ' ', text)
    text = re.sub(r'(?m)^\s*(?:[-+*>]+|\d+[.)])\s+', '', text)
    text = re.sub(r'[#*_~|\x60]', '', text)
    for word, pron in {'p. ej.': 'por ejemplo', 'etc.': 'etcétera', 'CPU': 'ce pe u',
                       'GPU': 'ge pe u', 'IPC': 'i pe ce', 'VRAM': 've ram'}.items():
        text = re.sub(r'(?<!\w)' + re.escape(word) + r'(?!\w)', pron, text)
    return ' '.join(text.split())


class Phrases:
    """Incremental sentence boundary detection with fenced code suppression."""
    boundary = re.compile(r'[!?…]+(?=\s)|\.(?=\s)|\n')
    abbreviation = re.compile(r'(?:\b(?:p|ej|sr|sra|dr|dra|etc|núm|aprox)\.|\b[A-Z]\.)$', re.I)

    def __init__(self):
        self.pending = ''
        self.fence = None
        self.skip_token = False

    def feed(self, text='', final=False):
        self.pending += text
        while self.pending:
            if self.skip_token:
                end = re.search(r'\s', self.pending)
                if not end:
                    self.pending = ''
                    return
                self.pending = self.pending[end.end():]
                self.skip_token = False
                continue
            if self.fence:
                end = self.pending.find(self.fence)
                if end < 0:
                    self.pending = self.pending[-2:] if not final else ''
                    return
                self.pending = self.pending[end + 3:]
                self.fence = None
                continue
            fences = [(self.pending.find(marker), marker) for marker in ('\x60\x60\x60', '~~~')]
            pos, marker = min((x for x in fences if x[0] >= 0), default=(len(self.pending), None))
            prefix = self.pending[:pos]
            idx = self.split_at(prefix) if not marker else len(prefix)
            if not marker and len(prefix) > 360 and (not idx or idx > 360):
                idx = prefix.rfind(' ', 0, 360)
                if idx <= 0:
                    self.skip_token = True
                    continue
            if not idx and final:
                idx = len(prefix)
            if marker and idx == len(prefix):
                self.pending = self.pending[pos + 3:]
                self.fence = marker
            elif idx:
                self.pending = self.pending[idx:]
            else:
                return
            spoken = clean(prefix[:idx])
            if spoken:
                yield spoken

    def split_at(self, prefix):
        for match in self.boundary.finditer(prefix):
            if match.group() == '.' and self.abbreviation.search(prefix[:match.end()]):
                continue
            # A link/code span can contain punctuation followed by whitespace.
            partial = prefix[:match.start()]
            if partial.count('`') % 2 or partial.rfind('[') > partial.rfind(']'):
                continue
            return match.end()
        return 0


VOWELS = dict(zip('aeiouəɛɔɐɪʊjwy', ('aa', 'ee', 'ih', 'oh', 'ou', 'aa', 'ee', 'oh', 'aa', 'ih', 'ou', 'ih', 'ou', 'ih')))
CLOSED = set('pbmβ')            # labios juntos
MARKS = set('ˈˌːˑ')              # acento y duración: pertenecen a la vocal siguiente
PAUSE = set('^$_ ,.;:!?¡¿…—-')   # silencio o pausa: boca según la energía (casi cerrada)


def visemes(alignment):
    """(fin_en_muestras, vísema, factor) por fonema de Piper.

    Vocales → su vísema. Bilabiales → boca cerrada. Otras consonantes → la vocal vecina con menos apertura
    (coarticulación). Las marcas de acento toman la vocal siguiente, en lugar de cerrar la boca un instante.
    """
    items = [(p, int(n)) for p, n in alignment]
    out = []
    end = 0
    last = 'aa'
    for i, (p, n) in enumerate(items):
        end += n
        if p in VOWELS:
            last = VOWELS[p]
            out.append((end, last, 1.0))
        elif p in MARKS:
            nxt = next((VOWELS[q] for q, _ in items[i + 1:] if q in VOWELS), last)
            out.append((end, nxt, 0.8))
        elif p in CLOSED:
            out.append((end, '', 0.0))
        elif p in PAUSE:
            out.append((end, last, 0.25))
        else:
            nxt = next((VOWELS[q] for q, _ in items[i + 1:i + 3] if q in VOWELS), last)
            out.append((end, nxt, 0.45))
    return out


def mouth_frames(pcm, rate, alignment=(), volume=1):
    """Vísemas por fonema cuando Piper da duraciones; si no, apertura por la envolvente de energía."""
    step = max(1, rate // 25)
    queue = deque(visemes(alignment))
    for offset in range(0, len(pcm) // 2, step):
        center = offset + step // 2
        while queue and center >= queue[0][0]:
            queue.popleft()
        strength = min(0.55, max(0, rms(pcm[2*offset:2*(offset+step)]) * volume - 180) / 5300)
        if queue:
            _, name, factor = queue[0]
        else:
            name, factor = ('', 0) if alignment else ('aa', 1)
        weight = round(strength * factor, 3) if name else 0
        yield offset / rate, name if weight else '', weight
