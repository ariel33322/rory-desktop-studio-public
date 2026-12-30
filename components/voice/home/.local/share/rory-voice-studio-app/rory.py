"""Narrow IPC client. Only the settings we change are retained in backups."""
import socket,datetime,json,os
from profiles import HOME,DATA,ACTIVE,valid,write,read
SOCK=__import__('pathlib').Path(os.environ.get('XDG_RUNTIME_DIR',f'/run/user/{os.getuid()}'))/'rory-assistant/core.sock'
BACKUPS=DATA/'backups'
FIELDS=('voice','engine','speed','volume','tts_mode')
def call(cmd,**args):
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(8);s.connect(str(SOCK))
        s.sendall(json.dumps(dict(cmd=cmd,id=1,**args)).encode()+b'\n')
        with s.makefile('rb') as f:
            for line in f:
                m=json.loads(line)
                if m.get('id')==1 and 'ev' not in m:
                    if not m.get('ok'): raise RuntimeError(m.get('error','Error de Rory'))
                    return m['result']
    raise RuntimeError('Rory no respondió')
def snapshot():
    voice=call('settings.get')['settings']['voice']
    return dict(voice={k:voice[k] for k in FIELDS},studio=read(ACTIVE) if ACTIVE.exists() else None)
def set_voice(target):
    if target['studio'] is not None: write(ACTIVE,valid(target['studio']))
    else: ACTIVE.unlink(missing_ok=True)
    call('settings.set',changes=dict(voice=target['voice']))
    if snapshot()!=target: raise RuntimeError('No se pudo verificar el cambio.')
def change(p=None,restore=None,full=False):
    if call('voice.status')['state']!='reposo' or call('status')['generating']:
        raise RuntimeError('Espera a que Rory termine de hablar o generar.')
    old=snapshot()
    if restore:
        target=read(restore)
        if set(target['voice'])!=set(FIELDS): raise ValueError('Respaldo no válido')
    else:
        valid(p)
        if not full and (p['voice']!='ef_dora' or p['pitch'] or p['normalize'] or p['sentence']!=250 or p['clause']!=100):
            raise ValueError('El adaptador actual de Rory solo admite Dora con velocidad y volumen.')
        target=dict(voice=dict(voice='ef_dora',engine='piper',speed=p['speed'],volume=p['volume']/100,tts_mode='offline'),studio=p if full else None)
    if old==target:return
    stamp=datetime.datetime.now().strftime('%Y-%m-%d_%H-%M-%S_%f')
    write(BACKUPS/(stamp+'.json'),old)
    try: set_voice(target)
    except Exception:
        set_voice(old)
        raise
