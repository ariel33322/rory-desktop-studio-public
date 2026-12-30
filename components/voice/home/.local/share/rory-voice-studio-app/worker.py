"""Runs inside the existing isolated Kokoro runtime. One request at a time."""
import sys,json,subprocess,re
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from profiles import ROOT,VOICES,valid
import numpy as np
import onnxruntime as ort
from kokoro_onnx import Kokoro

def load(threads):
    opts=ort.SessionOptions()
    opts.intra_op_num_threads=threads
    opts.inter_op_num_threads=1
    opts.add_session_config_entry('session.intra_op.allow_spinning','0')
    session=ort.InferenceSession(str(ROOT/'models/kokoro-v1.0.cpu-u8.onnx'),sess_options=opts,providers=['CPUExecutionProvider'])
    return Kokoro.from_session(session,str(ROOT/'voices/voices-v1.0.bin'))

def render(tts,text,p,preview):
    valid(p)
    if not text.strip() or len(text)>4000: raise ValueError('Escribe entre 1 y 4000 caracteres.')
    # The engine only extends existing quiet gaps. For custom clause timing
    # render punctuation-delimited chunks and insert exact silence between them.
    chunks=[text] if p['clause']==100 else re.split(r'(?<=[,;:])\s+(?=\w|[¿¡])',text)
    parts=[]
    for chunk in chunks:
        if not any(c.isalnum() for c in chunk):continue
        x,sr=tts.create(chunk,voice=p['voice'],lang=VOICES[p['voice']],speed=p['speed'],
                        sentence_pause=p['sentence']/1000,clause_pause=p['clause']/1000)
        if parts:parts.append(np.zeros(round(sr*p['clause']/1000),dtype=np.float32))
        parts.append(x)
    if not parts:raise ValueError('Escribe alguna palabra.')
    x=np.concatenate(parts)
    if sr!=24000: raise ValueError('Frecuencia inesperada')
    if p['pitch']:
        cmd=['ffmpeg','-v','error','-nostdin','-filter_threads','1','-f','f32le','-ar','24000','-ac','1','-i','pipe:0',
             '-af',f"rubberband=pitch={2**(p['pitch']/12)}:formant=preserved",'-f','f32le','pipe:1']
        x=np.frombuffer(subprocess.run(cmd,input=x.astype('<f4').tobytes(),capture_output=True,timeout=25,check=True).stdout,dtype='<f4')
    if not x.size or not np.isfinite(x).all(): raise ValueError('No se obtuvo audio válido')
    if p['normalize']: x=x*(.89/max(.0001,np.max(np.abs(x))))
    if preview: x=x*(p['volume']/100)
    return (np.clip(x,-1,1)*32767).astype('<i2').tobytes()

if __name__=='__main__':
    preview=sys.argv[1]=='studio'
    tts=load(int(sys.argv[2]))
    out=sys.stdout.buffer
    for line in sys.stdin.buffer:
        try:
            req=json.loads(line)
            pcm=render(tts,req['text'],req['profile'],preview)
            hdr=dict(bytes=len(pcm),rate=24000,alignment=[])
        except Exception as exc:
            hdr=dict(bytes=0,error=str(exc)[:160]);pcm=b''
        out.write(json.dumps(hdr).encode()+b'\n'+pcm);out.flush()
