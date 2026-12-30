#!/usr/bin/env python3
"""Pruebas automáticas del núcleo (sin red externa, sin consumo de API, sin tocar la configuración real).

1. Unidades: almacén SQLite, memoria, perfiles, contexto, filtro/etiqueta de comportamiento, configuración.
2. Adaptadores: Gemini, OpenAI, Anthropic, Ollama y llama.cpp contra servidores falsos locales que imitan sus
   formatos de streaming (incluidos errores 401/429/500 y cancelación).
3. Integración por IPC con un núcleo real (proveedor simulado): conversaciones, streaming, detener, regenerar,
   memoria, persistencia tras reinicio, recuperación tras cierre brusco, permisos del socket, sin puertos TCP.
4. Respaldo automático nube → local (en proceso, con el proveedor local sustituido por el simulado).
"""
import asyncio
import json
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TMP = Path(tempfile.mkdtemp(prefix='rory-test-', dir=os.environ.get('RORY_TEST_TMP')))
os.environ['RORY_HOME'] = str(TMP / 'home')
os.environ['RORY_AVATAR_SOCK'] = str(TMP / 'sin-avatar.sock')
os.environ['RORY_RUNTIME'] = tempfile.mkdtemp(prefix='rt-', dir=os.environ.get('XDG_RUNTIME_DIR'))
os.environ['RORY_SECRETS_BACKEND'] = 'file'
sys.path.insert(0, str(ROOT))
(TMP / 'home' / 'config').mkdir(parents=True)
(TMP / 'home' / 'config' / 'settings.json').write_text(json.dumps({'ai': {'simulate': True}, 'chat': {'shortcut': ''}}))

from core import behavior, config, context, net, paths, persona, providers, secrets, store  # noqa: E402

RESULTS = []


def check(name, cond, detail=''):
    RESULTS.append((name, bool(cond), detail))
    print(('  ok   ' if cond else '  FALLA ') + name + (f'  — {detail}' if detail and not cond else ''), flush=True)


# ── 1. unidades ─────────────────────────────────────────────────────────
def unit():
    print('· unidades')
    paths.ensure()
    st = store.Store(str(TMP / 'u.db'))
    c = st.conv_create()
    st.msg_add(c['id'], 'user', 'Me encanta el té negro con limón')
    a = st.msg_add(c['id'], 'assistant', 'Anotado.', meta={'via': 'local'})
    check('conversación con 2 mensajes', st.conv_get(c['id'])['n'] == 2)
    check('búsqueda FTS sin acentos', len(st.search('te negro')) == 1)
    check('meta JSON ida y vuelta', st.msg_get(a['id'])['meta']['via'] == 'local')
    st.conv_rename(c['id'], '  Té   y  limón ')
    check('renombrar normaliza espacios', st.conv_get(c['id'])['title'] == 'Té y limón')
    m1 = st.mem_add('preferencia', 'Le gusta el té negro por la tarde')
    m2 = st.mem_add('preferencia', 'le gusta el té negro por la tarde')
    check('memoria sin duplicados', m1['id'] == m2['id'])
    st.mem_add('proyecto', 'Desarrolla Rory Assistant en Python')
    st.mem_add('recuerdo', 'Tiene un gato llamado Azufre', enabled=False)
    rel = [m['content'] for m in st.mem_relevant('¿qué tal va el proyecto en python?')]
    check('recuerdo relevante por FTS', any('Python' in r for r in rel), rel)
    check('recuerdo desactivado excluido', not any('Azufre' in r for r in st.mem_relevant('mi gato Azufre')))
    try:
        st.mem_add('secreto', 'x' * 10)
        check('tipo de memoria inválido rechazado', False)
    except ValueError:
        check('tipo de memoria inválido rechazado', True)
    check('consulta FTS segura con comillas', store.fts_query('hola "; DROP TABLE') == '"drop"* OR "table"*')
    st.db.execute("UPDATE messages SET status='streaming' WHERE id=?", (a['id'],))
    st2 = store.Store(str(TMP / 'u.db'))
    check('recuperación: streaming → interrupted', st2.recovered == 1 and st2.msg_get(a['id'])['status'] == 'interrupted')
    check('base de datos con permisos 0600', (TMP / 'u.db').stat().st_mode & 0o777 == 0o600)

    # filtro de streaming: etiqueta partida en fragmentos, <think>, etiqueta en medio
    f = behavior.StreamFilter()
    out = ''.join(f.feed(x) for x in ['<think>razono</th', 'ink>Hola', ' mundo <', 'ro', 'ry>{"emocion":"sorpresa","intensidad":0.9,"gesto":"ninguno"}</rory>'])
    text, beh = f.final()
    check('filtro oculta <think> y etiqueta partida', out == 'Hola mundo ' and text == 'Hola mundo', repr(out))
    check('etiqueta válida', beh['valid'] and beh['emocion'] == 'sorpresa' and beh['intensidad'] == 0.9)
    check('animación inexistente → ninguno', behavior.parse_tag('<rory>{"emocion":"alegria","gesto":"bailar_tango"}</rory>')['gesto'] == 'ninguno')
    r = behavior.resolve('Hola <rory>{"emocion": "furia_cosmica", "gesto": "volar"}</rory>', 'hola', 'Hola')
    check('etiqueta inválida → neutral', r['emocion'] == 'neutral' and r['gesto'] == 'ninguno' and r['source'] == 'etiqueta-invalida')
    check('JSON roto → neutral', behavior.resolve('x <rory>{{{</rory>', 'x', 'x')['emocion'] == 'neutral')
    check('sin etiqueta: despedida evidente', behavior.resolve('¡Hasta mañana!', 'Me voy, hasta mañana', '¡Hasta mañana!')['gesto'] == 'despedirse')
    check('sin etiqueta: caso dudoso → neutral', behavior.resolve('Claro, aquí tienes.', 'Dame una lista', 'Claro, aquí tienes.')['emocion'] == 'neutral')
    big = behavior.parse_tag('<rory>{"emocion":"alegria","intensidad":7,"recordar":["corto","Le encanta la música gótica"]}</rory>')
    check('intensidad acotada y recuerdos filtrados', big['intensidad'] == 1.0 and big['recordar'] == ['Le encanta la música gótica'])

    # configuración
    cfg = config.merge(config.DEFAULTS, {'ai': {'mode': 'hackear', 'temperature': 9}, 'chat': {'opacity': 0.1}})
    w = config.validate(cfg)
    check('configuración inválida corregida', cfg['ai']['mode'] == 'local' and cfg['ai']['temperature'] == 1.5 and cfg['chat']['opacity'] == 0.55 and len(w) == 1)
    s = config.Settings()
    try:
        s.patch({'ai': {'comando_shell': 'rm -rf'}})
        check('opción desconocida rechazada', False)
    except ValueError:
        check('opción desconocida rechazada', True)

    # perfiles
    p = persona.load('rory')
    check('perfil inicial definido (6.2-B, ya no provisional)', not p['provisional'] and p['nombre'] == 'Rory Armidel' and 'Juguetona' in p['humor'])
    try:
        persona.save({**p, 'nombre': ''})
        check('perfil sin nombre rechazado', False)
    except ValueError:
        check('perfil sin nombre rechazado', True)
    persona.save({**p, 'humor': 'Seco como el desierto.'})
    persona.reset('rory')
    check('restablecer guarda copia del anterior', any('.antes-' in f.name for f in paths.PERSONAS.glob('*.json')))
    try:
        persona.load('../../etc/passwd')
        check('identificador de perfil con ruta rechazado', False)
    except ValueError:
        check('identificador de perfil con ruta rechazado', True)

    b = behavior.resolve('Sí. <rory>{"emocion":"alegria", "intensidad":0.8, "gesto":"tocar_la_alabarda"}</rory>', 'x', 'Sí.')
    check('gesto inventado → ninguno, conserva la emoción', b['gesto'] == 'ninguno' and b['emocion'] == 'alegria' and b['source'] == 'etiqueta', b)
    b = behavior.resolve('Sí. <rory>{"emocion":"alegria","gesto":"asentir_con_la_alabarda"}</rory>', 'x', 'Sí.')
    check('gesto compuesto → gesto base de la lista', b['gesto'] == 'asentir', b)
    b = behavior.resolve('Claro. <rory>{"emocion":"alegria","intensidad":0.5,"gesto":"saludar"}</rory>', '¿Qué hora es?', 'Claro.')
    check('saludar fuera de un saludo se descarta', b['gesto'] == 'ninguno' and b['emocion'] == 'alegria', b)
    b = behavior.resolve('Hola. <rory>{"emocion":"alegria","intensidad":0.5,"gesto":"saludar"}</rory>', 'Hola, Rory', 'Hola.')
    check('saludar ante un saludo se mantiene', b['gesto'] == 'saludar', b)

    f = behavior.extract_facts('Hola, Rory. Puedes llamarme Sam. Estoy construyendo un asistente de escritorio en Python.')
    check('datos explícitos: nombre y proyecto', [x['kind'] for x in f] == ['preferencia', 'proyecto'] and 'Sam' in f[0]['content'] and 'asistente de escritorio en Python' in f[1]['content'], f)
    check('las preguntas no generan recuerdos', behavior.extract_facts('¿Me llamo Sam? ¿Te gusta el té?') == [])

    # contexto: presupuesto, ventana estable, memoria, resumen
    c2 = st.conv_create()
    for i in range(41):
        st.msg_add(c2['id'], 'user' if i % 2 == 0 else 'assistant', f'Mensaje número {i} ' + 'palabra ' * 60)
    conv = st.conv_get(c2['id'])
    conv['summary'] = 'El usuario habló de muchas cosas.'
    hist = st.messages(c2['id'])
    msgs, info = context.build(st, s, p, conv, hist, 'local')
    check('contexto local dentro del presupuesto', info['history_tokens'] <= s['ai']['context']['local_history_tokens'] and info['dropped'] > 0, info)
    check('contexto incluye el último mensaje (con nota de hora)', msgs[-1]['content'].startswith('Mensaje número') and '(Hora:' in msgs[-1]['content'])
    check('contexto incluye resumen de lo antiguo', 'Resumen de la parte anterior' in msgs[0]['content'])
    check('la ventana empieza por un mensaje del usuario', msgs[1]['role'] == 'user')
    conv['window_start'] = info['window_start']
    prefix = [m['content'] for m in msgs[:-1]]
    st.msg_add(c2['id'], 'assistant', 'Respuesta corta.')
    st.msg_add(c2['id'], 'user', 'Otra pregunta breve')
    msgs2, info2 = context.build(st, s, p, conv, st.messages(c2['id']), 'local')
    check('prefijo estable entre turnos (caché reutilizable)', not info2['window_moved'] and [m['content'] for m in msgs2[:len(prefix)]][:-1] == prefix[:-1] and msgs2[0] == msgs[0])
    conv['snapshot'] = info2['snapshot']
    st.mem_add('preferencia', 'Le gusta el café de olla')
    msgs3, info3 = context.build(st, s, p, conv, st.messages(c2['id']), 'local')
    check('recuerdo nuevo: sistema intacto y dato en la nota', msgs3[0] == msgs2[0] and 'café de olla' in msgs3[-1]['content'], msgs3[-1]['content'][-200:])
    before = s.data['ai']['context']['cloud_history_tokens']
    _, info_d = context.build(st, s, p, {**conv, 'window_start': None}, hist, 'cloud')
    check('nube dentro de su presupuesto', info_d['history_tokens'] <= before, info_d)
    s.data['ai']['context']['cloud_history_tokens'] = 6000
    msgs_c, info_c = context.build(st, s, p, {**conv, 'window_start': None}, hist, 'cloud')
    s.data['ai']['context']['cloud_history_tokens'] = before
    check('la nube admite más historial que local', info_c['history_messages'] > info['history_messages'])
    check('el sistema no cambia con la hora (sin minutos)', '(Hora:' not in msgs[0]['content'])
    s.data['memory']['enabled'] = False
    msgs_n, info_n = context.build(st, s, p, conv, hist, 'local')
    check('memoria desactivada: sin recuerdos en el contexto', not info_n['memories'] and 'Lo que sabes del usuario' not in msgs_n[0]['content'] and 'Recuerdos relacionados' not in msgs_n[-1]['content'])
    s.data['memory']['enabled'] = True

    # secretos (archivo 0600, nunca en claro por IPC)
    secrets.set('gemini', 'AIza-prueba-1234567890')
    f = paths.CONFIG / 'secrets.json'
    check('clave en archivo 0600', f.stat().st_mode & 0o777 == 0o600)
    d = secrets.describe('gemini')
    check('describe no revela la clave', d['configured'] and '1234567890' not in json.dumps(d) and d['hint'] == '••••')
    check('redacción de claves en registros', 'AIza' not in secrets.redact('error con AIza-prueba-1234567890'))
    secrets.delete('gemini')
    check('borrar clave', not secrets.get('gemini'))


# ── 2. adaptadores contra servidores falsos ─────────────────────────────
class Fake(BaseHTTPRequestHandler):
    mode = {'status': 200}
    seen = []

    def log_message(self, *a):
        pass

    def do_GET(self):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'{"version":"0.0"}')

    def do_POST(self):
        n = int(self.headers.get('Content-Length', 0))
        body = json.loads(self.rfile.read(n) or b'{}')
        Fake.seen.append((self.path, dict(self.headers), body))
        st = Fake.mode['status']
        if st != 200:
            self.send_response(st)
            self.end_headers()
            self.wfile.write(json.dumps({'error': {'message': f'falso {st}'}}).encode())
            return
        self.send_response(200)
        self.send_header('Content-Type', 'text/event-stream')
        self.end_headers()
        words = ['Hola', ', soy', ' Rory', '.', ' <rory>{"emocion":"alegria"}</rory>']
        slow = Fake.mode.get('slow')
        try:
            if '/v1beta/' in self.path:            # Gemini
                for w in words:
                    self.wfile.write(b'data: ' + json.dumps({'candidates': [{'content': {'parts': [{'text': w}]}}]}).encode() + b'\n\n')
                    self.wfile.flush(); time.sleep(slow or 0)
                self.wfile.write(b'data: ' + json.dumps({'usageMetadata': {'promptTokenCount': 10, 'candidatesTokenCount': 5}}).encode() + b'\n\n')
            elif self.path.endswith('/messages'):  # Anthropic
                self.wfile.write(b'event: message_start\ndata: {"type":"message_start","message":{"usage":{"input_tokens":12}}}\n\n')
                for w in words:
                    self.wfile.write(b'event: content_block_delta\ndata: ' + json.dumps({'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': w}}).encode() + b'\n\n')
                    self.wfile.flush(); time.sleep(slow or 0)
                self.wfile.write(b'event: message_delta\ndata: {"type":"message_delta","usage":{"output_tokens":5}}\n\n')
            elif self.path.endswith('/api/chat'):  # Ollama
                for w in words:
                    self.wfile.write(json.dumps({'message': {'content': w}, 'done': False}).encode() + b'\n')
                    self.wfile.flush(); time.sleep(slow or 0)
                self.wfile.write(json.dumps({'done': True, 'eval_count': 5, 'eval_duration': 250_000_000, 'prompt_eval_count': 9}).encode() + b'\n')
            else:                                   # OpenAI / llama.cpp
                for w in words:
                    self.wfile.write(b'data: ' + json.dumps({'choices': [{'delta': {'content': w}}]}).encode() + b'\n\n')
                    self.wfile.flush(); time.sleep(slow or 0)
                self.wfile.write(b'data: ' + json.dumps({'choices': [], 'usage': {'prompt_tokens': 9, 'completion_tokens': 5}, 'timings': {'predicted_per_second': 20.0}}).encode() + b'\n\n')
                self.wfile.write(b'data: [DONE]\n\n')
        except (BrokenPipeError, ConnectionResetError):
            pass


def adapters():
    print('· adaptadores (servidores falsos)')
    srv = ThreadingHTTPServer(('127.0.0.1', 0), Fake)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = f'http://127.0.0.1:{srv.server_port}'
    s = config.Settings()
    os.environ['RORY_GEMINI_API_KEY'] = 'clave-falsa-gemini'
    os.environ['RORY_OPENAI_API_KEY'] = 'clave-falsa-openai'
    os.environ['RORY_ANTHROPIC_API_KEY'] = 'clave-falsa-anthropic'
    msgs = [{'role': 'system', 'content': 'Eres Rory.'}, {'role': 'assistant', 'content': 'Saludo previo'},
            {'role': 'user', 'content': 'Hola'}]
    for name, cls in providers.CLOUD.items():
        providers.ENDPOINT_OVERRIDE[name] = base
        p = cls(s)
        Fake.mode = {'status': 200}
        Fake.seen.clear()
        out = list(p.stream(msgs, model='m', temperature=0.5, max_tokens=50, cancel=threading.Event()))
        text = ''.join(v for k, v in out if k == 'text')
        usage = [v for k, v in out if k == 'usage']
        check(f'{name}: streaming y uso', text.startswith('Hola, soy Rory.') and usage, (text, usage))
        path, headers, body = Fake.seen[-1]
        hdr = {k.lower(): v for k, v in headers.items()}
        key_ok = {'gemini': hdr.get('x-goog-api-key') == 'clave-falsa-gemini', 'openai': hdr.get('authorization') == 'Bearer clave-falsa-openai',
                  'anthropic': hdr.get('x-api-key') == 'clave-falsa-anthropic'}[name]
        check(f'{name}: clave en cabecera, nunca en la URL', key_ok and 'clave' not in path)
        if name == 'anthropic':
            check('anthropic: system separado y primer turno de usuario', body.get('system') == 'Eres Rory.' and body['messages'][0]['role'] == 'user')
        if name == 'gemini':
            check('gemini: systemInstruction y roles model/user', body['systemInstruction']['parts'][0]['text'] == 'Eres Rory.' and body['contents'][0]['role'] == 'user')
        for code, kind in ((401, 'auth'), (429, 'rate'), (500, 'server')):
            Fake.mode = {'status': code}
            try:
                list(p.stream(msgs, model='m', temperature=0.5, max_tokens=50, cancel=threading.Event()))
                check(f'{name}: HTTP {code} → {kind}', False)
            except providers.ProviderError as e:
                check(f'{name}: HTTP {code} → {kind}', e.kind == kind and not e.started, (e.kind, str(e)))
        Fake.mode = {'status': 200, 'slow': 0.4}
        cancel = threading.Event()
        t0 = time.monotonic()
        got = []
        try:
            for k, v in p.stream(msgs, model='m', temperature=0.5, max_tokens=50, cancel=cancel):
                got.append(v)
                cancel.set()
        except providers.ProviderError as e:
            got.append(e.kind)
        check(f'{name}: cancelación inmediata', time.monotonic() - t0 < 1.5, time.monotonic() - t0)
    providers.ENDPOINT_OVERRIDE.clear()
    # Ollama (remoto configurado) y OpenAI-compatible
    Fake.mode = {'status': 200}
    o = providers.Ollama(s, url=base)
    out = list(o.stream(msgs, model='qwen', temperature=0.5, max_tokens=50, cancel=threading.Event()))
    check('ollama: NDJSON y métricas', ''.join(v for k, v in out if k == 'text').startswith('Hola') and any(k == 'usage' and v['tok_s'] for k, v in out))
    check('ollama: think desactivado y keep_alive', Fake.seen[-1][2]['think'] is False and 'keep_alive' in Fake.seen[-1][2])
    s.data['ai']['local']['compatible_url'] = base + '/v1'
    cp = providers.CompatibleURL(s)
    out = list(cp.stream(msgs, model='x', temperature=0.5, max_tokens=50, cancel=threading.Event()))
    check('compatible OpenAI (LM Studio, vLLM…)', ''.join(v for k, v in out if k == 'text').startswith('Hola'))
    # sin clave
    del os.environ['RORY_GEMINI_API_KEY']
    ok, why = providers.Gemini(s).check()
    check('nube sin clave: no disponible', not ok and 'clave' in why)
    srv.shutdown()


# ── 3. integración IPC con un núcleo real ───────────────────────────────
class Client:
    def __init__(self):
        self.s = socket.socket(socket.AF_UNIX)
        self.s.connect(str(paths.CORE_SOCK))
        self.s.settimeout(20)
        self.buf = b''
        self.events = []
        self.n = 0

    def _read(self):
        while b'\n' not in self.buf:
            c = self.s.recv(65536)
            if not c:
                raise ConnectionError('cerrado')
            self.buf += c
        line, self.buf = self.buf.split(b'\n', 1)
        return json.loads(line)

    def call(self, cmd, **kw):
        self.n += 1
        rid = self.n
        self.s.sendall((json.dumps({'cmd': cmd, 'id': rid, **kw}, ensure_ascii=False) + '\n').encode())
        while True:
            m = self._read()
            if 'ev' in m:
                self.events.append(m)
            elif m.get('id') == rid:
                return m

    def wait(self, pred, timeout=20):
        for e in self.events:
            if pred(e):
                return e
        t0 = time.monotonic()
        while time.monotonic() - t0 < timeout:
            m = self._read()
            if 'ev' in m:
                self.events.append(m)
                if pred(m):
                    return m
        raise TimeoutError('evento no recibido')


def start_core():
    p = subprocess.Popen([sys.executable, '-m', 'core.service'], cwd=ROOT, stdout=open(TMP / 'core.out', 'a'),
                         stderr=subprocess.STDOUT, env=dict(os.environ))
    for _ in range(60):
        if paths.CORE_SOCK.exists():
            try:
                Client()
                return p
            except OSError:
                pass
        time.sleep(0.1)
    raise RuntimeError('el núcleo no arrancó')


def integration():
    print('· integración IPC (núcleo real, proveedor simulado)')
    core = start_core()
    try:
        mode = paths.CORE_SOCK.stat().st_mode & 0o777
        check('socket del núcleo 0600 en directorio 0700', mode == 0o600 and paths.RUNTIME.stat().st_mode & 0o777 == 0o700)
        inodes = set()
        for fd in os.listdir(f'/proc/{core.pid}/fd'):
            try:
                t = os.readlink(f'/proc/{core.pid}/fd/{fd}')
            except OSError:
                continue
            if t.startswith('socket:['):
                inodes.add(t[8:-1])
        tcp = [l.split()[9] for f in ('/proc/net/tcp', '/proc/net/tcp6') for l in open(f).readlines()[1:]]
        check('el núcleo no abre sockets TCP', not (inodes & set(tcp)))
        c = Client()
        check('orden desconocida', not c.call('ejecutar', comando='ls')['ok'])
        c.s.sendall(b'esto no es json\n')
        check('JSON inválido no tumba el núcleo', 'JSON' in c._read().get('error', ''))
        check('suscripción', c.call('subscribe')['ok'])
        r = c.call('chat.send', text='Hola Rory, ¿cómo estás?')
        check('enviar crea conversación', r['ok'] and r['result']['conv'])
        cid, mid = r['result']['conv'], r['result']['msg']
        done = c.wait(lambda e: e['ev'] == 'msg.done' and e['msg']['id'] == mid)
        deltas = [e for e in c.events if e['ev'] == 'msg.delta' and e['id'] == mid]
        check('respuesta en streaming (varios fragmentos)', len(deltas) > 3 and done['msg']['status'] == 'ok')
        check('texto sin etiqueta y comportamiento separado', '<rory' not in done['msg']['content'] and done['msg']['meta']['behavior']['emocion'] == 'curiosidad')
        check('indicador de vía en meta', done['msg']['meta']['via'] == 'simulado')
        check('título automático', c.call('conv.get', conv=cid)['result']['conv']['title'].startswith('Hola Rory'))
        # detener
        r = c.call('chat.send', conv=cid, text='Cuenta despacio [[lento]] [[larga]]')
        mid2 = r['result']['msg']
        c.wait(lambda e: e['ev'] == 'msg.delta' and e['id'] == mid2)
        check('rechaza un segundo envío simultáneo', not c.call('chat.send', conv=cid, text='otra')['ok'])
        t0 = time.monotonic()
        c.call('chat.stop', conv=cid)
        d = c.wait(lambda e: e['ev'] == 'msg.done' and e['msg']['id'] == mid2)
        check('detener generación (<1 s)', d['msg']['status'] == 'stopped' and time.monotonic() - t0 < 1.0 and d['msg']['content'])
        # regenerar (sobre un mensaje rápido)
        r = c.call('chat.send', conv=cid, text='Dime algo breve')
        old = r['result']['msg']
        c.wait(lambda e: e['ev'] == 'msg.done' and e['msg']['id'] == old)
        r = c.call('chat.regenerate', conv=cid)
        mid3 = r['result']['msg']
        c.wait(lambda e: e['ev'] == 'msg.done' and e['msg']['id'] == mid3)
        msgs = c.call('conv.get', conv=cid)['result']['messages']
        check('regenerar sustituye la última respuesta', msgs[-1]['id'] == mid3 and old not in [m['id'] for m in msgs])
        check('la respuesta detenida se conserva en el historial', any(m['id'] == mid2 and m['status'] == 'stopped' for m in msgs))
        # fallo del proveedor a mitad
        r = c.call('chat.send', conv=cid, text='[[fallo-medio]] una frase bastante larga para fallar a mitad')
        d = c.wait(lambda e: e['ev'] == 'msg.done' and e['msg']['id'] == r['result']['msg'])
        check('error a mitad: conserva el texto parcial', d['msg']['status'] == 'error' and d['msg']['content'] and d['msg']['meta'].get('error'))
        # memoria propuesta → confirmar
        r = c.call('chat.send', conv=cid, text='Te cuento algo [[recuerda]]')
        prop = c.wait(lambda e: e['ev'] == 'memory.proposed')
        check('memoria propuesta (modo preguntar)', prop['items'][0]['kind'] == 'preferencia')
        c.call('memory.add', kind=prop['items'][0]['kind'], content=prop['items'][0]['content'], source='rory', conv=cid)
        lst = c.call('memory.list')['result']['items']
        check('memoria guardada y listada', any('té negro' in m['content'] for m in lst))
        m = lst[0]
        check('persona.get con id de petición numérico', c.call('persona.get')['ok'])
        check('editar recuerdo', c.call('memory.update', mid=m['id'], content='Le gusta el té negro con miel')['result']['content'].endswith('miel'))
        check('desactivar recuerdo', c.call('memory.update', mid=m['id'], enabled=False)['result']['enabled'] is False)
        check('borrar recuerdo', c.call('memory.delete', mid=m['id'])['result']['deleted'])
        # conversaciones
        n = c.call('conv.create', title='Prueba')['result']
        check('crear conversación', n['title'] == 'Prueba')
        check('renombrar conversación', c.call('conv.rename', conv=n['id'], title='Renombrada')['result']['title'] == 'Renombrada')
        check('eliminar conversación', c.call('conv.delete', conv=n['id'])['result']['deleted'])
        check('buscar en el historial', any(x['conv_id'] == cid for x in c.call('search', q='despacio')['result']))
        check('ajuste inválido rechazado', not c.call('settings.set', changes={'ai': {'shell': True}})['ok'])
        check('herramientas: ninguna habilitada', all(not t['enabled'] for t in c.call('tools.list')['result']))
        check('avatar: orden fuera de lista blanca', not c.call('avatar', action='quit')['ok'])
        # cierre brusco a mitad de una respuesta → recuperación
        r = c.call('chat.send', conv=cid, text='[[lento]] [[larga]] respuesta que será interrumpida')
        midk = r['result']['msg']
        c.wait(lambda e: e['ev'] == 'msg.delta' and e['id'] == midk)
        time.sleep(2.3)                            # deja que se guarde un parcial
        core.send_signal(signal.SIGKILL)
        core.wait()
        core = start_core()
        c = Client()
        msgs = c.call('conv.get', conv=cid)['result']['messages']
        k = next(m for m in msgs if m['id'] == midk)
        check('tras reinicio: historial intacto', len(msgs) >= 8)
        check('tras cierre brusco: respuesta marcada como interrumpida con su parcial', k['status'] == 'interrupted' and k['content'], (k['status'], len(k['content'])))
        st = c.call('status')['result']
        check('estado del núcleo', st['ai']['active']['via'] == 'simulado' and st['process']['pss_mb'] < 80, st['process'])
        c.call('quit')
        core.wait(5)
        check('cierre ordenado elimina el socket', not paths.CORE_SOCK.exists())
    finally:
        if core.poll() is None:
            core.kill()


# ── 4. respaldo automático nube → local ────────────────────────────────
def fallback():
    print('· respaldo automático nube → local (en proceso)')
    from core import service

    class LocalMock(providers.Mock):
        id, label, kind = 'llamacpp', 'llama.cpp (sustituto de prueba)', 'local'

    async def run():
        core = service.Core()
        core.settings.data['ai'].update(simulate=False, mode='auto')
        core.settings.data['ai']['cloud'].update(provider='gemini', external_consent='gemini')
        os.environ['RORY_GEMINI_API_KEY'] = 'clave-falsa'
        providers.ENDPOINT_OVERRIDE['gemini'] = 'http://127.0.0.1:9'      # puerto cerrado → sin conexión
        net.forget_reach()
        core.router.local = lambda: (LocalMock(core.settings), 'modelo-local')
        server_task = asyncio.ensure_future(core.serve())
        await asyncio.sleep(0.5)
        r, w = await asyncio.open_unix_connection(str(paths.CORE_SOCK))

        async def call(cmd, **kw):
            w.write((json.dumps({'cmd': cmd, 'id': 1, **kw}) + '\n').encode())
            await w.drain()
            while True:
                m = json.loads(await r.readline())
                if 'ev' not in m:
                    return m
        st = (await call('provider.status'))['result']
        check('auto sin conexión a la nube → indica local', st['active']['via'] == 'local' and not st['cloud']['ok'])
        res = (await call('chat.send', text='Hola sin internet'))['result']
        for _ in range(100):
            await asyncio.sleep(0.1)
            m = core.store.msg_get(res['msg'])
            if m['status'] != 'streaming':
                break
        check('respuesta local con aviso de respaldo', m['status'] == 'ok' and m['meta']['via'] == 'local' and 'nube no disponible' in m['meta'].get('fallback', ''), m['meta'])
        # nube «disponible» pero falla antes del primer token → local
        srv = ThreadingHTTPServer(('127.0.0.1', 0), Fake)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        Fake.mode = {'status': 500}
        providers.ENDPOINT_OVERRIDE['gemini'] = f'http://127.0.0.1:{srv.server_port}'
        net.forget_reach()
        res = (await call('chat.send', conv=res['conv'], text='¿Sigues ahí?'))['result']
        for _ in range(100):
            await asyncio.sleep(0.1)
            m = core.store.msg_get(res['msg'])
            if m['status'] != 'streaming':
                break
        check('fallo de la nube antes del primer token → local', m['status'] == 'ok' and m['meta']['via'] == 'local' and m['meta']['attempts'][0]['kind'] == 'server', m['meta'])
        core.settings.data['ai']['mode'] = 'cloud'
        res = (await call('chat.send', conv=res['conv'], text='Solo nube'))['result']
        for _ in range(100):
            await asyncio.sleep(0.1)
            m = core.store.msg_get(res['msg'])
            if m['status'] != 'streaming':
                break
        check('modo solo nube: sin respaldo, error explicado', m['status'] == 'error' and 'error del servicio' in m['meta'].get('error', ''), m['meta'])
        srv.shutdown()
        core.stop_event.set()
        await server_task
    asyncio.run(run())
    providers.ENDPOINT_OVERRIDE.clear()


if __name__ == '__main__':
    try:
        unit()
        adapters()
        integration()
        fallback()
    finally:
        if not os.environ.get('RORY_KEEP_TMP'):
            shutil.rmtree(TMP, ignore_errors=True)
        shutil.rmtree(os.environ['RORY_RUNTIME'], ignore_errors=True)
    bad = [r for r in RESULTS if not r[1]]
    print(f'\n{len(RESULTS) - len(bad)}/{len(RESULTS)} comprobaciones superadas')
    out = ROOT / 'tests' / 'results' / 'test-core.json'
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps({'time': time.time(), 'passed': len(RESULTS) - len(bad), 'total': len(RESULTS),
                               'results': [{'name': n, 'ok': ok, 'detail': str(d)[:300]} for n, ok, d in RESULTS]}, indent=1, ensure_ascii=False))
    print('PASA' if not bad else 'FALLA')
    sys.exit(1 if bad else 0)
