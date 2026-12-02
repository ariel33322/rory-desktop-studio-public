"""Detector de «Rory» en un proceso aislado (sin red, prioridad baja). Vosk con gramática restringida.

La gramática (wake_words.json) contiene el nombre y palabras de relleno que compiten con él: sin ellas, Vosk oye
«rory» en casi cualquier frase (tests/results/fase5-wake.json).

Protocolo privado por tuberías heredadas:
  stdin:  mensajes con un byte de tipo. b'A' + 960 bytes (30 ms, s16le, 16 kHz, mono) o b'R' (reiniciar).
  stdout: una línea JSON por evento:
    {"ready": true}                         modelo cargado
    {"early": true}                         el resultado parcial contiene el nombre (aviso temprano)
    {"wake": true, "conf": c, "start": s, "end": e}  confirmado al cerrar la frase; s, e = segundos desde el último reinicio
    {"miss": true}                          la frase terminó sin confirmar el nombre tras un aviso temprano
El audio no se guarda ni sale del proceso.   uso: wake_worker.py DIR_MODELO UMBRAL
"""
import json
import sys
from pathlib import Path

import vosk

FRAME = 960


def main():
    model_dir, threshold = Path(sys.argv[1]), float(sys.argv[2])
    vosk.SetLogLevel(-1)
    model = vosk.Model(str(model_dir))
    words = json.loads(Path(__file__).with_name('wake_words.json').read_text())
    grammar = json.dumps(words['grammar'], ensure_ascii=False)
    accept = set(words['accept'])
    out = sys.stdout

    def emit(ev):
        out.write(json.dumps(ev) + '\n')
        out.flush()

    def fresh():
        r = vosk.KaldiRecognizer(model, 16000, grammar)
        r.SetWords(True)
        return r

    rec = fresh()
    early = False
    emit({'ready': True})
    inp = sys.stdin.buffer
    while kind := inp.read(1):
        if kind == b'R':
            rec, early = fresh(), False
            continue
        pcm = inp.read(FRAME)
        if len(pcm) < FRAME:
            break
        if rec.AcceptWaveform(pcm):
            hits = [w for w in json.loads(rec.Result()).get('result', []) if w['word'] in accept]
            best = max(hits, key=lambda w: w['conf'], default=None)
            if best and best['conf'] >= threshold:
                emit({'wake': True, 'conf': round(best['conf'], 3), 'start': best['start'], 'end': best['end']})
            elif early:
                emit({'miss': True})
            early = False
        elif not early and accept & set(json.loads(rec.PartialResult())['partial'].split()):
            early = True
            emit({'early': True})


if __name__ == '__main__':
    main()
