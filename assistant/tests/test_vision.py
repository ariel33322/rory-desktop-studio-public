#!/usr/bin/env python3
"""Fase 6.2-C.1 (imágenes en el chat), sin red real ni avatar (RORY_HOME temporal):
procesado y validación de imágenes, contexto (preguntas posteriores, tope, modelos sin visión), formato multimodal de
cada proveedor contra un servidor falso (incluido HTTP 503 de Gemini) y el núcleo real por IPC con el proveedor
simulado: importar, enviar una y varias, persistencia tras reiniciar, fallo con reintento, modelo sin visión,
borrado de la conversación y limpieza.
Uso: python3 tests/test_vision.py"""
import base64, hashlib, io, json, os, socket, subprocess, sys, tempfile, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TMP = Path(tempfile.mkdtemp(prefix='rory-vis-', dir=os.environ.get('RORY_TEST_TMP')))
os.environ['RORY_HOME'] = str(TMP / 'home')
os.environ['RORY_AVATAR_SOCK'] = str(TMP / 'sin-avatar.sock')
os.environ['RORY_RUNTIME'] = tempfile.mkdtemp(prefix='rt-', dir=os.environ.get('XDG_RUNTIME_DIR'))
os.environ['RORY_SECRETS_BACKEND'] = 'file'
sys.path.insert(0, str(ROOT))
(TMP / 'home/config').mkdir(parents=True)
(TMP / 'home/config/settings.json').write_text(json.dumps({'ai': {'simulate': True}, 'chat': {'shortcut': ''}}))
from PIL import Image, ImageDraw  # noqa: E402
from core import attachments as A, config, context, paths, providers as P, secrets  # noqa: E402

fails, n = [], 0


def check(c, msg, **d):
    global n
    n += 1
    print(('ok   ' if c else 'FAIL ') + msg + (f'  {d}' if d else ''), flush=True)
    if not c:
        fails.append(msg)


def img_bytes(fmt, size=(800, 500), text=True, mode='RGB', exif=None, **kw):
    im = Image.new(mode, size, (250, 250, 250) if mode == 'RGB' else (250, 250, 250, 0))
    d = ImageDraw.Draw(im)
    if text:
        for i in range(0, size[1], 24):
            d.text((10, i), f'Linea {i // 24}: texto de prueba 0123456789', fill=(10, 10, 10))
    else:                               # «foto»: ruido de color
        im = Image.frombytes('RGB', size, os.urandom(size[0] * size[1] * 3))
    buf = io.BytesIO()
    im.save(buf, fmt, **({'exif': exif} if exif else {}), **kw)
    return buf.getvalue()


CFG = dict(config.DEFAULTS['vision'])

# ── 1. procesado y validación ─────────────────────────────────────────────
png = img_bytes('PNG')
a = A.ingest(png, 'captura.png', CFG)
check(a['mime'] == 'image/png' and (a['w'], a['h']) == (800, 500) and not a['resized'], 'captura PNG pequeña: sin pérdida y sin reducir', mime=a['mime'])
check(A.path_of(a['sha'], a['mime']).is_file() and A.thumb_of(a['sha']).is_file(), 'archivo y miniatura guardados')
check(oct(A.path_of(a['sha'], a['mime']).stat().st_mode & 0o777) == '0o600' and oct(A.DIR.stat().st_mode & 0o777) == '0o700', 'permisos privados (0600/0700)')
a2 = A.ingest(png, 'otra-vez.png', CFG)
check(a2['sha'] == a['sha'] and len([f for f in A.DIR.iterdir() if f.name.startswith(a['sha'])]) == 2, 'la misma imagen no se duplica')
big = img_bytes('JPEG', (4000, 3000), text=False, quality=95)
b = A.ingest(big, 'foto.jpg', CFG)
check(b['resized'] and max(b['w'], b['h']) == 1600 and b['mime'] == 'image/jpeg' and b['src']['w'] == 4000, 'foto grande: reducida a 1600 px en JPEG', w=b['w'], h=b['h'])
check(b['bytes'] < len(big), 'la foto reducida pesa menos que el original', antes=len(big), despues=b['bytes'])
shot = img_bytes('PNG', (3200, 2000))
c = A.ingest(shot, 'pantalla.png', CFG)
check(c['resized'] and c['w'] == 1600 and c['mime'] in ('image/png', 'image/webp'), 'captura grande: reducida conservando formato sin pérdida o WebP ≥90', mime=c['mime'])
w = A.ingest(img_bytes('WEBP', quality=80), 'x.webp', CFG)
check(w['mime'] in ('image/jpeg', 'image/webp', 'image/png') and w['src']['format'] == 'WEBP', 'WebP admitido')
alpha = A.ingest(img_bytes('PNG', (300, 300), mode='RGBA'), 'alfa.png', CFG)
check(alpha['mime'] == 'image/png', 'PNG con transparencia: conserva el canal alfa')
for data, name, why in [(b'hola, no soy una imagen' * 10, 'falsa.png', 'texto con extensión .png'),
                        (png[:200], 'cortada.png', 'PNG truncado'),
                        (img_bytes('GIF', (50, 50)), 'anim.gif', 'GIF (no admitido)'),
                        (b'', 'vacia.png', 'archivo vacío')]:
    try:
        A.ingest(data, name, CFG)
        check(False, f'rechaza {why}')
    except A.AttachmentError as e:
        check(True, f'rechaza {why}: {e}')
bomb = io.BytesIO(); Image.new('1', (16000, 16000)).save(bomb, 'PNG')
try:
    A.ingest(bomb.getvalue(), 'bomba.png', CFG)
    check(False, 'rechaza imágenes de más de 50 Mpx')
except A.AttachmentError as e:
    check(True, f'rechaza imágenes de más de 50 Mpx: {e}')
try:
    A.ingest(b'\x89PNG\r\n\x1a\n' + b'0' * (2 << 20), 'g.png', dict(CFG, max_file_mb=1))
    check(False, 'límite de tamaño de archivo')
except A.AttachmentError as e:
    check('máximo es 1 MB' in str(e), 'límite de tamaño de archivo configurable', e=str(e))
ex = Image.Exif(); ex[0x0112] = 6; ex[0x010F] = 'CamaraSecreta'
rot = A.ingest(img_bytes('JPEG', (400, 200), exif=ex.tobytes()), 'rotada.jpg', CFG)
stored = A.path_of(rot['sha'], rot['mime']).read_bytes()
check((rot['w'], rot['h']) == (200, 400), 'orientación EXIF aplicada', size=(rot['w'], rot['h']))
check(b'CamaraSecreta' not in stored, 'metadatos EXIF eliminados con compresión automática')
raw = img_bytes('JPEG', (500, 300), quality=90)
keep = A.ingest(raw, 'tal-cual.jpg', dict(CFG, auto_compress=False))
check(A.path_of(keep['sha'], keep['mime']).read_bytes() == raw, 'sin compresión automática: se conserva el archivo tal cual si cabe')
q = A.ingest(img_bytes('JPEG', (900, 600), text=False, quality=95), 'q.jpg', dict(CFG, quality=60))
q2 = A.ingest(img_bytes('JPEG', (900, 600), text=False, quality=95), 'q.jpg', dict(CFG, quality=95))
check(q['bytes'] < q2['bytes'], 'la calidad configurada cambia el tamaño', q60=q['bytes'], q95=q2['bytes'])
small = A.ingest(img_bytes('PNG', (3000, 1000)), 'r.png', dict(CFG, max_side=1024))
check(small['w'] == 1024, 'resolución máxima configurable')
# original intacto y copia temporal borrada
orig = TMP / 'original.png'; orig.write_bytes(img_bytes('PNG', (640, 480)))
h0 = hashlib.sha256(orig.read_bytes()).hexdigest(); m0 = orig.stat().st_mtime_ns
A.INBOX.mkdir(parents=True, exist_ok=True)
stage = A.INBOX / 'x.bin'; stage.write_bytes(orig.read_bytes())
A.import_file(str(stage), 'original.png', CFG)
check(not stage.exists(), 'la copia temporal se borra tras importarla')
check(hashlib.sha256(orig.read_bytes()).hexdigest() == h0 and orig.stat().st_mtime_ns == m0, 'el archivo original no se modifica')
try:
    A.import_file(str(orig), 'x', CFG)
    check(False, 'solo importa desde la carpeta temporal privada')
except A.AttachmentError:
    check(orig.exists(), 'solo importa desde la carpeta temporal privada (y no borra otros archivos)')

# ── 2. contexto ──────────────────────────────────────────────────────────
from core import store as ST, persona  # noqa: E402
paths.ensure(); persona.ensure_default()
st = ST.Store(str(TMP / 'ctx.db'))
settings = config.Settings()
prof = persona.load('rory')
conv = st.conv_create()
m1 = st.msg_add(conv['id'], 'user', 'mira esto', meta={'attachments': [a]})
st.msg_add(conv['id'], 'assistant', 'Ya la vi.')
m3 = st.msg_add(conv['id'], 'user', '', meta={'attachments': [b, c]})
hist = st.messages(conv['id'])
conv = st.conv_get(conv['id'])
msgs, info = context.build(st, settings, prof, conv, hist, 'cloud', vision={'ok': True, 'cap': 6})
imgs = [x['sha'] for mm in msgs for x in mm.get('images') or []]
check(imgs == [a['sha'], b['sha'], c['sha']] and info['images'] == 3, 'pregunta posterior: las imágenes anteriores también viajan', imgs=len(imgs))
check(msgs[-1]['content'].startswith('(Hora') and msgs[-1]['images'], 'mensaje solo con imágenes: se envía (con la nota) y no se descarta')
msgs, info = context.build(st, settings, prof, conv, hist, 'cloud', vision={'ok': True, 'cap': 1})
check(info['images'] == 2 and info['images_omitted'] == 1 and 'ya no se reenvían' in msgs[1]['content'], 'tope de reenvío: las del último mensaje siempre van; las antiguas se marcan', info={k: info[k] for k in ('images', 'images_omitted')})
msgs, info = context.build(st, settings, prof, conv, hist, 'local', vision={'ok': False, 'cap': 6})
check(not any(mm.get('images') for mm in msgs) and info['images_omitted'] == 3 and 'no puede verlas' in msgs[1]['content'], 'modelo sin visión: sin imágenes y con un marcador honesto (no una descripción)')
st.msg_add(conv['id'], 'assistant', 'ok')
st.db.execute('DELETE FROM msg_attachments')       # el borrado no debe romper el historial
alone = A.ingest(img_bytes('PNG', (123, 45)), 'borrar.png', CFG)
A.path_of(alone['sha'], alone['mime']).unlink()
m4 = st.msg_add(conv['id'], 'user', '¿y esta?', meta={'attachments': [alone]})
msgs, info = context.build(st, settings, prof, st.conv_get(conv['id']), st.messages(conv['id']), 'cloud', vision={'ok': True, 'cap': 6})
check('eliminada' in msgs[-1]['content'] and not msgs[-1].get('images'), 'imagen borrada del disco: marcador «eliminada»')
sm = context.summary_request(None, st.messages(conv['id']))
check('compartió 1 imagen' in sm[1]['content'], 'el resumen menciona las imágenes sin describirlas')

# ── 3. formato de cada proveedor ─────────────────────────────────────────
mm = [{'role': 'system', 'content': 'sys'}, {'role': 'user', 'content': 'hola', 'images': [a]},
      {'role': 'user', 'content': '¿qué dice?', 'images': [b]}]
sysm, merged = P.split_system(mm)
check(len(merged) == 1 and [x['sha'] for x in merged[0]['images']] == [a['sha'], b['sha']], 'split_system une también las imágenes')
parts = P.Gemini.parts(merged[0])
check(parts[0]['inlineData']['mimeType'] == a['mime'] and base64.b64decode(parts[0]['inlineData']['data']) == A.path_of(a['sha'], a['mime']).read_bytes()
      and parts[-1]['text'].endswith('¿qué dice?'), 'Gemini: inlineData con los bytes reales + texto')
oa = P.openai_messages(mm)
check(oa[1]['content'][0]['type'] == 'image_url' and oa[1]['content'][0]['image_url']['url'].startswith('data:image/png;base64,')
      and oa[0]['content'] == 'sys', 'OpenAI: image_url con data URL')
an = P.Anthropic.blocks(merged)
check(an[0]['content'][0]['type'] == 'image' and an[0]['content'][0]['source']['media_type'] == a['mime'], 'Anthropic: bloques image base64')
S = {'ai': {'cloud': {'timeout_s': 10}, 'local': config.DEFAULTS['ai']['local']}}
check(P.Gemini(S).vision('gemini-3.5-flash-lite')[0] is True and P.Gemini(S).vision('text-embedding-004')[0] is None, 'visión: Gemini')
check(P.OpenAI(S).vision('gpt-4.1-mini')[0] is True and P.OpenAI(S).vision('gpt-3.5-turbo')[0] is False, 'visión: OpenAI')
check(P.Anthropic(S).vision('claude-haiku-4-5')[0] is True, 'visión: Anthropic')
check(P.LlamaCpp(S, None).vision('Qwen3.5-2B-Q4_K_M.gguf')[0] is False, 'visión: el modelo local (llama.cpp sin mmproj) no ve imágenes')
check(P.CompatibleURL(dict(S, ai={**S['ai'], 'local': {**S['ai']['local'], 'compatible_url': 'http://x'}})).vision('m')[0] is None, 'visión: servidor compatible no confirmado')

seen = {}


class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        seen.setdefault(self.path.split('?')[0], []).append(body)
        if self.server.mode == 503:
            self.send_response(503); self.send_header('Content-Type', 'application/json'); self.end_headers()
            self.wfile.write(b'{"error":{"code":503,"status":"UNAVAILABLE","message":"overloaded"}}'); return
        if '/api/show' in self.path:
            out = json.dumps({'capabilities': ['completion', 'vision'] if 'llava' in body['model'] else ['completion']}).encode()
            self.send_response(200); self.send_header('Content-Length', str(len(out))); self.end_headers(); self.wfile.write(out); return
        self.send_response(200); self.send_header('Content-Type', 'text/event-stream'); self.end_headers()
        if 'streamGenerateContent' in self.path:
            ev = {'candidates': [{'content': {'parts': [{'text': 'Veo una captura con texto.'}]}, 'finishReason': 'STOP'}]}
            self.wfile.write(f'data: {json.dumps(ev)}\n\n'.encode())
        else:
            self.wfile.write(b'data: {"choices":[{"delta":{"content":"ok"}}]}\n\ndata: [DONE]\n\n')


srv = ThreadingHTTPServer(('127.0.0.1', 0), H); srv.mode = 200
threading.Thread(target=srv.serve_forever, daemon=True).start()
url = f'http://127.0.0.1:{srv.server_address[1]}'
P.ENDPOINT_OVERRIDE.update(gemini=url, openai=url)
secrets.set('gemini', 'clave-de-prueba-falsa'); secrets.set('openai', 'clave-de-prueba-falsa')
cancel = threading.Event()
out = ''.join(t for k, t in P.Gemini(S).stream(mm, 'gemini-3.5-flash-lite', 0.7, 100, cancel) if k == 'text')
req = seen['/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent'][-1]
check(out and len([p for p in req['contents'][0]['parts'] if 'inlineData' in p]) == 2, 'Gemini (servidor falso): la petición lleva las 2 imágenes')
''.join(t for k, t in P.OpenAI(S).stream(mm, 'gpt-4.1-mini', 0.7, 100, cancel) if k == 'text')
check(seen['/v1/chat/completions'][-1]['messages'][1]['content'][0]['type'] == 'image_url', 'OpenAI (servidor falso): image_url en la petición')
o = P.Ollama(S, url=url)
check(o.vision('llava:7b')[0] is True and o.vision('qwen2.5:1.5b')[0] is False, 'Ollama: visión según /api/show')
srv.mode = 503
try:
    list(P.Gemini(S).stream(mm, 'gemini-3.5-flash-lite', 0.7, 100, cancel))
    check(False, 'Gemini 503 con imágenes → error del proveedor')
except P.ProviderError as e:
    check(e.kind == 'server' and not e.started, 'Gemini 503 con imágenes → ProviderError(server) sin texto', kind=e.kind)
srv.shutdown()

# ── 4. núcleo real por IPC (proveedor simulado) ──────────────────────────


class Cl:
    def __init__(self):
        self.s = socket.socket(socket.AF_UNIX); self.s.connect(str(paths.CORE_SOCK)); self.f = self.s.makefile('rb'); self.i = 0

    def call(self, cmd, **kw):
        self.i += 1
        self.s.sendall((json.dumps({'cmd': cmd, 'id': self.i, **kw}) + '\n').encode())
        while True:
            m = json.loads(self.f.readline())
            if m.get('id') == self.i:
                if not m.get('ok'):
                    raise RuntimeError(m.get('error'))
                return m['result']


def start():
    p = subprocess.Popen([sys.executable, '-m', 'core.service'], cwd=ROOT, stdout=open(TMP / 'core.out', 'a'), stderr=subprocess.STDOUT)
    for _ in range(80):
        try:
            return p, Cl()
        except OSError:
            time.sleep(0.1)
    raise RuntimeError('el núcleo no arrancó')


def stop(p):
    p.terminate(); p.wait(10)


def reply(cl, conv):
    for _ in range(150):
        g = cl.call('conv.get', conv=conv)
        last = g['messages'][-1]
        if last['role'] == 'assistant' and last['status'] != 'streaming' and not g['generating']:
            return last
        time.sleep(0.1)
    return None


def upload(cl, data, name):
    A.INBOX.mkdir(parents=True, exist_ok=True)
    p = A.INBOX / f'{hashlib.sha1(data).hexdigest()[:12]}-{time.time_ns()}.bin'
    p.write_bytes(data)
    return cl.call('attach.import', path=str(p), name=name)


proc, cl = start()
try:
    u1 = upload(cl, img_bytes('PNG', (640, 360)), 'uno.png')
    r = cl.call('chat.send', text='¿Qué ves?', attachments=[u1['sha']])
    last = reply(cl, r['conv'])
    check(last['status'] == 'ok' and 'Imágenes recibidas: 1 en total, 1 en este mensaje (640×360 png)' in last['content'], 'una imagen: llega al proveedor', txt=last['content'][-90:])
    u2, u3 = upload(cl, img_bytes('JPEG', (2400, 1600), text=False), 'a.jpg'), upload(cl, img_bytes('WEBP', (300, 200)), 'b.webp')
    cl.call('chat.send', conv=r['conv'], text='', attachments=[u2['sha'], u3['sha']])
    last = reply(cl, r['conv'])
    check('3 en total, 2 en este mensaje (1600×1067 jpeg' in last['content'], 'varias imágenes sin texto: llegan (y la grande reducida)', txt=last['content'][-90:])
    cl.call('chat.send', conv=r['conv'], text='¿Y la primera imagen?')
    last = reply(cl, r['conv'])
    check('3 en total, 0 en este mensaje' in last['content'], 'pregunta posterior: las imágenes anteriores siguen en el contexto')
    title = cl.call('conv.list')[0]['title']
    try:
        cl.call('chat.send', conv=r['conv'], text='x', attachments=['0' * 64]); check(False, 'rechaza un adjunto desconocido')
    except RuntimeError as e:
        check('vuelve a adjuntarla' in str(e), 'rechaza un adjunto desconocido o caducado')
    many = [upload(cl, img_bytes('PNG', (40 + i, 40)), f'{i}.png')['sha'] for i in range(7)]
    try:
        cl.call('chat.send', conv=r['conv'], text='x', attachments=many); check(False, 'límite de cantidad por mensaje')
    except RuntimeError as e:
        check('máximo por mensaje es 6' in str(e), 'límite de cantidad por mensaje (6)')
    # fallo del proveedor con imágenes → se conservan y se puede reintentar
    u4 = upload(cl, img_bytes('PNG', (320, 240)), 'fallo.png')
    cl.call('chat.send', conv=r['conv'], text='[[fallo-red]] mira', attachments=[u4['sha']])
    last = reply(cl, r['conv'])
    g = cl.call('conv.get', conv=r['conv'])
    um = [m for m in g['messages'] if m['role'] == 'user'][-1]
    check(last['status'] == 'error' and um['meta']['attachments'][0]['sha'] == u4['sha'], 'fallo del proveedor: el mensaje conserva sus imágenes')
    ev = [e['name'] for e in cl.call('emotion.state')['real']['log'] if e['kind'] == 'event'][:3]
    check('respuesta_fallida' in ev, 'fallo del proveedor → «respuesta_fallida» (nunca abandono)', ev=ev)
    # modelo sin visión: no se llama a la IA, error claro, adjuntos intactos, reintento tras cambiar de modelo
    cl.call('settings.set', changes={'ai': {'simulate': False, 'mode': 'local'}})
    u5 = upload(cl, img_bytes('PNG', (320, 240)), 'sin-vision.png')
    try:
        cl.call('chat.send', conv=r['conv'], text='mira esta', attachments=[u5['sha']])
    except RuntimeError as e:
        check(False, 'el envío se acepta aunque el modelo no vea', e=str(e))
    st_ = cl.call('provider.status')
    check(st_['active']['vision'] is False and 'sin proyector' in st_['active']['vision_reason'], 'estado: el modelo local se anuncia sin visión')
    last = reply(cl, r['conv'])
    check(last['status'] == 'error' and 'no puede ver imágenes' in last['meta'].get('error', '') and last['meta'].get('vision_unsupported')
          and 'via' not in last['meta'], 'modelo sin visión: error claro sin llamar a la IA', err=last['meta'].get('error', '')[:120])
    log = (paths.STATE / 'core.log').read_text()
    check('llama-server' not in log.split('sin visión:')[-1][:2000], 'no se arrancó el motor local para un mensaje con imágenes')
    cl.call('settings.set', changes={'ai': {'simulate': True, 'mode': 'auto'}})
    cl.call('chat.regenerate', conv=r['conv'])
    last = reply(cl, r['conv'])
    check(last['status'] == 'ok' and '1 en este mensaje (320×240' in last['content'], 'reintento tras cambiar a un modelo con visión: funciona')
    cid = r['conv']
    # persistencia
    stop(proc); proc, cl = start()
    g = cl.call('conv.get', conv=cid)
    shas = [x['sha'] for m in g['messages'] for x in (m['meta'].get('attachments') or [])]
    check(len(shas) == 5 and all(A.path_of(s, next(x['mime'] for m in g['messages'] for x in (m['meta'].get('attachments') or []) if x['sha'] == s)).is_file() for s in shas),
          'tras reiniciar: las imágenes siguen asociadas y en disco')
    # otra conversación que comparte una imagen
    again = upload(cl, img_bytes('PNG', (640, 360)), 'uno-otra-vez.png')
    check(again['sha'] == u1['sha'], 'subir la misma imagen otra vez reutiliza el archivo')
    r2 = cl.call('chat.send', text='repito', attachments=[again['sha']]); reply(cl, r2['conv'])
    usage0 = cl.call('attach.usage')
    d = cl.call('conv.delete', conv=cid)
    left = {f.name.split('.')[0] for f in A.DIR.iterdir()}
    check(u1['sha'] in left, 'borrar una conversación conserva las imágenes que usa otra')
    old = time.time() - 3600
    for f in A.DIR.iterdir():
        os.utime(f, (old, old))
    r = cl.call('attach.gc')
    left = {f.name.split('.')[0] for f in A.DIR.iterdir()}
    check(u2['sha'] not in left and u4['sha'] not in left and u5['sha'] not in left and u1['sha'] in left, 'limpieza: borra las que ya no tiene ninguna conversación', removed=r['removed'])
    cl.call('conv.delete', conv=r2['conv'])
    for f in A.DIR.iterdir():
        os.utime(f, (old, old))
    cl.call('attach.gc')
    u = cl.call('attach.usage')
    check(u['count'] == 0, 'sin conversaciones: no quedan imágenes', usage=u, antes=usage0['count'])
    mem = cl.call('memory.list')
    check('imagen' not in json.dumps(mem, ensure_ascii=False).lower() and 'sha' not in json.dumps(mem), 'las imágenes no pasan a la memoria permanente')
    t0 = time.time(); upload(cl, img_bytes('JPEG', (4000, 3000), text=False), 'grande.jpg'); t_big = time.time() - t0
    t0 = time.time(); cl.call('status'); t_status = time.time() - t0
    check(t_big < 5 and t_status < 0.5, 'procesar una foto de 12 Mpx no bloquea el núcleo', importar_s=round(t_big, 2))
finally:
    stop(proc)

print(f'\n{n - len(fails)}/{n} correctas')
sys.exit(1 if fails else 0)
