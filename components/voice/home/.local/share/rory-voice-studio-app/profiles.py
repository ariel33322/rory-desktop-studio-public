"""Shared, dependency-free profile format."""
import json, math, os, tempfile, zipfile
from pathlib import Path

HOME = Path.home()
ROOT = HOME/'.local/share/rory-assistant-app/runtime/voice/kokoro'
DATA = HOME/'.local/share/rory-voice-studio'
ACTIVE = DATA/'active.json'
LANGS = {'Español':('e','es'),'Inglés · EE. UU.':('a','en-us'),'Inglés · Reino Unido':('b','en-gb'),
         'Francés':('f','fr-fr'),'Italiano':('i','it'),'Portugués · Brasil':('p','pt-br'),'Hindi':('h','hi')}
if not (ROOT/'voices/voices-v1.0.bin').is_file():
    raise SystemExit('Falta la voz Kokoro. Instala Rory Assistant y ejecuta: rory-setup-dora')
with zipfile.ZipFile(ROOT/'voices/voices-v1.0.bin') as z:
    VOICES = {n[:-4]:lang for n in z.namelist() for prefix,lang in LANGS.values()
              if n.endswith('.npy') and n.startswith(prefix)}
STYLES = {'Neutral':(1,0,80,250,100),'Alegre':(1.09,1.3,85,200,75),
          'Seria':(.94,-1.5,82,370,130),'Tranquila':(.85,-.6,70,480,180),
          'Curiosa':(1.02,1,78,340,135),'Molesta':(1.12,-.8,90,130,65),
          'Emocionada':(1.18,1.8,88,170,60),'Susurro':(.88,-.4,30,390,140)}
RANGES = dict(speed=(.65,1.6), pitch=(-6,6), volume=(0,100), sentence=(0,1200), clause=(0,600))
ORIGINAL = 'Dora · Original'
def preset(style):
    return dict(zip(RANGES,STYLES[style]))
DORA = dict(version=1,voice='ef_dora',normalize=False,style='Neutral',**preset('Neutral'))

def valid(p):
    if not isinstance(p,dict) or set(p)!=set(DORA) or p['version']!=1 or p['voice'] not in VOICES or p['style'] not in (*STYLES,'Personalizado') or type(p['normalize'])!=bool:
        raise ValueError('Perfil incompatible con Studio 1 o voz no disponible.')
    for k,(lo,hi) in RANGES.items():
        if type(p[k]) not in (int,float) or not lo<=p[k]<=hi or not math.isfinite(p[k]):
            raise ValueError('Valor fuera de rango: '+k)
        if round(p[k],dict(speed=2,pitch=1).get(k,0))!=p[k]:
            raise ValueError('Precisión no válida: '+k)
    return p

def write(path,obj):
    path=Path(path)
    path.parent.mkdir(parents=True,mode=0o700,exist_ok=True)
    with tempfile.NamedTemporaryFile(mode='w',dir=path.parent,delete=False) as f:
        json.dump(obj,f,ensure_ascii=False,indent=2,allow_nan=False)
        f.flush();os.fsync(f.fileno())
    os.replace(f.name,path)

def read(path):
    if path.stat().st_size>1048576: raise ValueError('Archivo demasiado grande')
    return json.loads(path.read_text())

class Library:
    def __init__(self,folder=DATA):
        self.path=folder/'profiles.json'
        self.entries=read(self.path) if self.path.exists() else {}
        for p in self.entries.values(): valid(p)
    def save(self,name,p,replace=None):
        name=name.strip()
        if not name or len(name)>54 or not name.isprintable() or name==ORIGINAL:
            raise ValueError('Elige otro nombre de hasta 54 caracteres.')
        data=self.entries.copy()
        if replace: del data[replace]
        if name in data: raise ValueError('Ya hay un perfil con ese nombre.')
        data[name]=valid(p).copy()
        write(self.path,data);self.entries=data
    def delete(self,name):
        data=self.entries.copy();del data[name]
        write(self.path,data);self.entries=data
