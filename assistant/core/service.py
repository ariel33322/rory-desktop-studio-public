"""Núcleo de Rory Assistant: conversación, personalidad, memoria, proveedores y control del avatar.

Proceso independiente del avatar y del chat. IPC: socket Unix $XDG_RUNTIME_DIR/rory-assistant/core.sock (0600),
JSON por líneas. Petición {"id", "cmd", ...} → respuesta {"id", "ok", "result"|"error"}.
Los clientes que envían {"cmd": "subscribe"} reciben además eventos {"ev": ...} (streaming, estado, etc.).
"""
import asyncio
import json
import os
import re
import signal
import subprocess
import sys
import threading
import time
import traceback

from .repetition import RepetitionGuard
from . import behavior, config, context, future, net, paths, persona, providers, secrets, store, tools
from .avatar import Avatar
from .router import Router
from .shortcut import Shortcut
from voice.controller import Voice
from voice.ipc import HANDLERS as VOICE_HANDLERS

MAX_INPUT = 20000


def log(*a):
    line = time.strftime('%H:%M:%S ') + ' '.join(str(x) for x in a)
    line = secrets.redact(line)
    print(line, file=sys.stderr, flush=True)
    try:
        with open(paths.LOG, 'a') as f:
            f.write(line + '\n')
    except OSError:
        pass


class Generation:
    def __init__(self, conv_id, msg_id):
        self.conv_id = conv_id
        self.msg_id = msg_id
        self.cancel = threading.Event()
        self.task = None


class Core:
    def __init__(self):
        paths.ensure()
        if paths.LOG.exists() and paths.LOG.stat().st_size > 2_000_000:
            paths.LOG.replace(paths.LOG.with_suffix('.log.1'))
        self.settings = config.Settings()
        for w in self.settings.warnings:
            log('configuración:', w)
        self.store = store.Store(str(paths.DB))
        if self.store.recovered:
            log(f'recuperadas {self.store.recovered} respuestas interrumpidas por un cierre anterior')
        persona.ensure_default()
        self.router = Router(self.settings, log)
        self.router.llama.listeners.append(lambda st: self.emit_threadsafe({'ev': 'engine', 'engine': st}))
        self.tools = tools.ToolRegistry()
        self.clients = set()            # writers suscritos a eventos
        self.ui_writers = set()         # conexiones de la ventana de chat
        self.gens = {}                  # conv_id → Generation
        self.ui_proc = None
        self.ui_visible = False
        self.started = time.time()
        self.loop = None
        self.avatar = Avatar(log, self.on_avatar_event)
        self.director = behavior.Director(self.avatar, self.settings, log)
        self.shortcut = Shortcut(log, os.path.join(paths.ROOT, 'bin', 'rory'))
        self.voice_lock = asyncio.Lock()
        self.voice = Voice(self, log)
        self.ptt = Shortcut(log, os.path.join(paths.ROOT, 'bin', 'rory'), 'voice.ptt.down', 'voice.ptt.up')
        self.foreground = None
        self.summ_tasks = {}
        self.last_send = 0.0

    # ── eventos ─────────────────────────────────────────────────────────
    def emit(self, ev):
        data = (json.dumps(ev, ensure_ascii=False) + '\n').encode()
        for w in list(self.clients):
            try:
                w.write(data)
            except Exception:  # noqa: BLE001
                self.clients.discard(w)

    def emit_threadsafe(self, ev):
        if self.loop:
            self.loop.call_soon_threadsafe(self.emit, ev)

    def on_avatar_event(self, ev):
        name = ev.get('event')
        if name == 'contextClick' and self.settings['chat']['open_on_avatar'] == 'rightClick':
            asyncio.ensure_future(self.ui_toggle())
        if name == 'visibility' and ev.get('visible') and self.voice.state == 'escucha':
            asyncio.create_task(self.voice.mic_indicator())
        self.emit({'ev': 'avatar', 'event': ev})

    # ── servidor ────────────────────────────────────────────────────────
    async def serve(self):
        self.loop = asyncio.get_running_loop()
        if paths.CORE_SOCK.exists():
            try:
                r, w = await asyncio.open_unix_connection(str(paths.CORE_SOCK))
                w.close()
                raise SystemExit('ya hay un núcleo en marcha')
            except (ConnectionRefusedError, FileNotFoundError):
                paths.CORE_SOCK.unlink(missing_ok=True)
        old = os.umask(0o177)
        try:
            self.server = await asyncio.start_unix_server(self.on_client, path=str(paths.CORE_SOCK), limit=1 << 22)
        finally:
            os.umask(old)
        os.chmod(paths.CORE_SOCK, 0o600)
        self.avatar.start()
        if self.settings['chat']['shortcut']:
            await asyncio.to_thread(self.shortcut.apply, self.settings['chat']['shortcut'])
        self.shortcut.watch(self.loop)
        if self.settings['voice']['mic_enabled']:
            await asyncio.to_thread(self.ptt.apply, self.settings['voice']['shortcut'])
        self.ptt.watch(self.loop)
        await self.voice.apply_wake()
        log(f'núcleo en marcha (pid {os.getpid()}) · {paths.CORE_SOCK} · modo {self.settings["ai"]["mode"]}')
        stop = asyncio.Event()
        for s in (signal.SIGINT, signal.SIGTERM):
            self.loop.add_signal_handler(s, stop.set)
        self.stop_event = stop
        await stop.wait()
        await self.shutdown()

    async def shutdown(self):
        log('cerrando núcleo')
        async with self.voice_lock:
            await self.voice.cancel(release=True)
            await self.voice.hub.stop()
        for g in list(self.gens.values()):
            g.cancel.set()
        await asyncio.sleep(0.2)
        self.ui_close_process()
        await asyncio.to_thread(self.router.shutdown)
        await asyncio.to_thread(self.shortcut.remove)
        await asyncio.to_thread(self.ptt.remove)
        self.server.close()
        paths.CORE_SOCK.unlink(missing_ok=True)

    async def on_client(self, reader, writer):
        try:
            while True:
                line = await reader.readline()
                if not line:
                    break
                try:
                    req = json.loads(line)
                    if not isinstance(req, dict):
                        raise ValueError('se esperaba un objeto')
                except ValueError as e:
                    writer.write((json.dumps({'ok': False, 'error': f'JSON inválido: {e}'}) + '\n').encode())
                    continue
                asyncio.ensure_future(self.dispatch(req, writer))
        except (ConnectionError, asyncio.IncompleteReadError, ValueError):
            pass
        finally:
            self.clients.discard(writer)
            if writer in self.ui_writers:
                self.ui_writers.discard(writer)
                self.ui_visible = False
            try:
                writer.close()
            except Exception:  # noqa: BLE001
                pass

    async def dispatch(self, req, writer):
        rid = req.get('id')
        cmd = req.get('cmd', '')
        try:
            fn = HANDLERS.get(cmd)
            if not fn:
                raise ValueError(f'orden desconocida: {cmd}')
            if cmd == 'subscribe':
                res = await fn(self, req, writer)
            else:
                res = await fn(self, req)
            out = {'ok': True, 'result': res}
        except (ValueError, KeyError, PermissionError, providers.ProviderError) as e:
            out = {'ok': False, 'error': str(e) if not isinstance(e, KeyError) else f'no existe: {e}'}
        except Exception as e:  # noqa: BLE001
            log('error en', cmd, traceback.format_exc())
            out = {'ok': False, 'error': f'error interno: {e}'}
        if 'error' in out:
            out['error'] = secrets.redact(out['error'])
        if rid is not None:
            out['id'] = rid
        try:
            writer.write((json.dumps(out, ensure_ascii=False) + '\n').encode())
            await writer.drain()
        except Exception:  # noqa: BLE001
            pass

    # ── conversación ────────────────────────────────────────────────────
    def conv_or_new(self, cid):
        if cid:
            c = self.store.conv_get(int(cid))
            if not c:
                raise KeyError(cid)
            return c
        c = self.store.conv_create()
        self.emit({'ev': 'conv.new', 'conv': c})
        return c

    async def send(self, req, *, from_voice=False):
        async with self.voice_lock:
            return await self._send(req, from_voice)

    async def _send(self, req, from_voice):
        text = str(req.get('text', '')).strip()
        if not text:
            raise ValueError('mensaje vacío')
        if len(text) > MAX_INPUT:
            raise ValueError(f'mensaje demasiado largo (máximo {MAX_INPUT} caracteres)')
        conv = self.conv_or_new(req.get('conv'))
        if conv['id'] in self.gens:
            raise ValueError('Rory todavía está respondiendo en esta conversación')
        if not from_voice:
            await self.voice.cancel(interrupt=True)
        self.cancel_summary(conv['id'])
        um = self.store.msg_add(conv['id'], 'user', text)
        self.emit({'ev': 'msg.new', 'msg': um})
        if conv.get('title_auto', True) and conv['n'] == 0:
            title = auto_title(text)
            conv = self.store.conv_rename(conv['id'], title, auto=True)
            self.emit({'ev': 'conv.updated', 'conv': conv})
        g = self.start_generation(conv['id'], um)
        return {'conv': conv['id'], 'user_msg': um['id'], 'msg': g.msg_id}

    async def regenerate(self, req):
        async with self.voice_lock:
            return await self._regenerate(req)

    async def _regenerate(self, req):
        cid = int(req['conv'])
        if cid in self.gens:
            raise ValueError('Rory todavía está respondiendo')
        msgs = self.store.messages(cid)
        if not msgs:
            raise ValueError('conversación vacía')
        last = msgs[-1]
        if last['role'] == 'assistant':
            self.store.deactivate(last['id'])
            self.emit({'ev': 'msg.removed', 'conv': cid, 'id': last['id']})
            user = next(m for m in reversed(msgs[:-1]) if m['role'] == 'user')
        else:
            user = last
        await self.voice.cancel(interrupt=True)
        g = self.start_generation(cid, user)
        return {'conv': cid, 'msg': g.msg_id}

    def start_generation(self, cid, user_msg):
        am = self.store.msg_add(cid, 'assistant', '', status='streaming', reply_to=user_msg['id'])
        self.emit({'ev': 'msg.new', 'msg': am})
        g = Generation(cid, am['id'])
        self.gens[cid] = g
        self.foreground = g
        self.voice.begin(g)
        self.last_send = time.monotonic()
        g.task = asyncio.ensure_future(self.generate(g, user_msg))
        return g

    async def stop(self, req):
        cid = int(req['conv'])
        async with self.voice_lock:
            g = self.gens.get(cid)
            if g:
                g.cancel.set()
            active_voice = self.voice.task is not None and self.voice.conv == cid
            if active_voice:
                await self.voice.cancel(interrupt=True)
        return {'stopped': bool(g or active_voice)}

    async def generate(self, g, user_msg):
        ai = self.settings['ai']
        loop = asyncio.get_running_loop()
        asyncio.ensure_future(self.director.reading())
        t0 = time.monotonic()
        meta = {'attempts': []}
        filt = behavior.StreamFilter()
        status, err = 'ok', None
        try:
            candidates, skipped = await asyncio.to_thread(self.router.plan)
            if skipped:
                meta['fallback'] = f'nube no disponible: {skipped}'
            conv = self.store.conv_get(g.conv_id)
            prof = persona.load(self.settings['persona'])
            history = [m for m in self.store.messages(g.conv_id) if m['id'] < g.msg_id]
            conv['snapshot'] = self.store.kv_get(f'ctx:{g.conv_id}')
            for i, (prov, model, via) in enumerate(candidates):
                msgs, cinfo = context.build(self.store, self.settings, prof, conv, history, prov.kind if via != 'nube' else 'cloud')
                if cinfo['window_moved']:
                    self.store.conv_set(g.conv_id, window_start=cinfo['window_start'])
                    conv['window_start'] = cinfo['window_start']
                note = cinfo.pop('note')
                snap = cinfo.pop('snapshot')
                if snap != conv.get('snapshot'):
                    self.store.kv_set(f'ctx:{g.conv_id}', snap)
                    conv['snapshot'] = snap
                if i == 0 and (user_msg.get('meta') or {}).get('note') != note:
                    user_msg['meta'] = {**(user_msg.get('meta') or {}), 'note': note}
                    self.store.msg_update(user_msg['id'], meta=user_msg['meta'])
                meta.update(via=via, provider=prov.label, provider_id=prov.id, model=model, context=cinfo)
                self.emit({'ev': 'msg.meta', 'id': g.msg_id, 'conv': g.conv_id, 'meta': meta})
                q = asyncio.Queue()

                def pump(prov=prov, model=model, msgs=msgs):
                    try:
                        for item in prov.stream(msgs, model=model, temperature=ai['temperature'],
                                                max_tokens=ai['max_tokens'], cancel=g.cancel):
                            loop.call_soon_threadsafe(q.put_nowait, item)
                            if g.cancel.is_set():
                                break
                        loop.call_soon_threadsafe(q.put_nowait, ('end', None))
                    except Exception as e:  # noqa: BLE001
                        loop.call_soon_threadsafe(q.put_nowait, ('error', e))
                fut = loop.run_in_executor(None, pump)
                first = None
                buf, last_flush, last_save = '', time.monotonic(), time.monotonic()
                failure = None
                guard = RepetitionGuard() if via == "local" else None
                while True:
                    try:
                        kind, val = await asyncio.wait_for(q.get(), timeout=0.05 if buf else None)
                    except asyncio.TimeoutError:
                        kind, val = 'flush', None
                    if kind == 'text':
                        if guard and guard.feed(val):
                            meta['stop_reason'] = 'Repetición detectada en el modelo local'
                            g.cancel.set()
                            break
                        d = filt.feed(val)
                        if d:
                            if first is None:
                                first = time.monotonic() - t0
                                meta['ttft_ms'] = round(first * 1000)
                                if self.foreground is g and not self.voice.owns(g):
                                    asyncio.ensure_future(self.director.speaking())
                            if self.foreground is g:
                                self.voice.feed(g, d)
                            buf += d
                    elif kind == 'usage':
                        meta['usage'] = val
                    elif kind == 'error':
                        failure = val
                        break
                    elif kind == 'end':
                        break
                    now = time.monotonic()
                    if buf and (now - last_flush > 0.04 or kind == 'flush'):
                        self.emit({'ev': 'msg.delta', 'id': g.msg_id, 'conv': g.conv_id, 'text': buf})
                        buf, last_flush = '', now
                    if now - last_save > 2.0:
                        self.store.msg_update(g.msg_id, content=filt.clean(filt.raw, True))
                        last_save = now
                if buf:
                    self.emit({'ev': 'msg.delta', 'id': g.msg_id, 'conv': g.conv_id, 'text': buf})
                await fut
                if failure is None:
                    break
                kind = getattr(failure, 'kind', 'engine')
                meta['attempts'].append({'provider': prov.label, 'error': secrets.redact(str(failure)), 'kind': kind})
                log(f'proveedor {prov.label} falló ({kind}):', secrets.redact(str(failure)))
                started = getattr(failure, 'started', False) or bool(filt.raw)
                if g.cancel.is_set() or kind == 'cancelled':
                    break
                if started or i == len(candidates) - 1:
                    status, err = 'error', friendly_error(failure, via)
                    break
                meta['fallback'] = f'{prov.label} · {model}: {friendly_error(failure, via)}. Se intentó el modelo local.'
            if g.cancel.is_set():
                status = 'stopped'
        except Exception as e:  # noqa: BLE001
            log('error de generación:', traceback.format_exc())
            status, err = 'error', friendly_error(e, meta.get('via', ''))
        text = filt.clean(filt.raw, True).strip()
        beh = behavior.resolve(filt.raw, user_msg['content'], text) if status == 'ok' else dict(behavior.NEUTRAL)
        meta['behavior'] = {k: beh[k] for k in ('emocion', 'intensidad', 'gesto', 'source') if k in beh}
        meta['ms'] = round((time.monotonic() - t0) * 1000)
        if err:
            meta['error'] = err
        if status == 'ok' and filt.raw.strip() != text and len(filt.raw) < 12000:
            meta['raw'] = filt.raw                  # texto exacto (con espacios finales): prefijo idéntico en el siguiente turno
            if beh.get('gesto_descartado') or beh.get('source') == 'etiqueta-invalida':
                # no realimentar un formato incorrecto (los modelos pequeños lo copiarían): etiqueta canónica
                tag = {'emocion': beh['emocion'], 'intensidad': round(beh['intensidad'], 1), 'gesto': beh['gesto']}
                meta['raw'] = text + '\n\n<rory>' + json.dumps(tag, ensure_ascii=False, separators=(',', ':')) + '</rory>'
        msg = self.store.msg_update(g.msg_id, content=text, status=status, meta=meta)
        if 'raw' in meta:
            msg = dict(msg, meta={k: v for k, v in msg['meta'].items() if k != 'raw'})
        self.gens.pop(g.conv_id, None)
        self.emit({'ev': 'msg.done', 'msg': msg})
        if self.foreground is g:
            speech = self.voice.task if self.voice.owns(g) else None
            if speech and status == 'ok':
                self.voice.feed(g, final=True)
            if speech and status != 'ok':
                async with self.voice_lock:
                    if self.voice.owns(g):
                        await self.voice.cancel(interrupt=True)
            asyncio.create_task(self.finish_avatar(g, speech, beh, status))
        if status == 'ok':
            facts = behavior.extract_facts(user_msg['content'])
            if beh.get('recordar') or facts:
                self.capture_memories(list(beh.get('recordar') or []) + facts, g.conv_id, g.msg_id)
        if status == 'ok':
            self.schedule_summary(g.conv_id)
        log(f"respuesta {g.msg_id}: {status} vía {meta.get('via')} {meta.get('model')} "
            f"ttft {meta.get('ttft_ms')} ms total {meta['ms']} ms · {meta['behavior']}")

    async def finish_avatar(self, generation, speech, beh, status):
        if speech:
            await asyncio.gather(speech, return_exceptions=True)
        def is_current():
            return self.foreground is generation and self.voice.end_capture is None
        if is_current():
            await self.director.finished(beh, stopped=status == 'stopped' or generation.cancel.is_set(),
                                         error=status == 'error', is_current=is_current)

    # ── memoria ─────────────────────────────────────────────────────────
    def capture_memories(self, items, cid, mid):
        mode = self.settings['memory']['capture']
        if mode == 'off' or not self.settings['memory']['enabled']:
            return
        conv = self.store.conv_get(cid)
        if not conv or not conv['use_memory']:
            return
        props, seen = [], set()
        for t in items:
            p = t if isinstance(t, dict) else {'kind': guess_kind(t), 'content': t}
            key = p['content'].lower()
            if key in seen or self.store.one('SELECT id FROM memories WHERE lower(content)=?', key):
                continue                      # ya se sabe: no volver a proponerlo
            seen.add(key)
            props.append(p)
        if not props:
            return
        if mode == 'auto':
            saved = []
            for p in props:
                try:
                    saved.append(self.store.mem_add(p['kind'], p['content'], source='rory', conv_id=cid))
                except ValueError:
                    pass
            self.emit({'ev': 'memory.saved', 'conv': cid, 'msg': mid, 'items': saved})
        else:
            self.emit({'ev': 'memory.proposed', 'conv': cid, 'msg': mid, 'items': props})

    # ── resúmenes (contexto antiguo) ────────────────────────────────────
    def cancel_summary(self, cid):
        t = self.summ_tasks.pop(cid, None)
        if t and not t.done():
            t.cancel()

    def schedule_summary(self, cid):
        if not self.settings['ai']['context']['summaries']:
            return
        self.cancel_summary(cid)
        self.summ_tasks[cid] = asyncio.ensure_future(self.summarize(cid))

    async def summarize(self, cid, delay=20):
        await asyncio.sleep(delay)               # solo con la conversación en reposo
        if self.gens or self.voice.task:
            return
        conv = self.store.conv_get(cid)
        msgs = self.store.messages(cid)
        if not conv:
            return
        prof = persona.load(self.settings['persona'])
        candidates, _ = await asyncio.to_thread(self.router.plan)
        prov, model, via = candidates[0]
        _, info = context.build(self.store, self.settings, prof, conv, msgs, prov.kind if via != 'nube' else 'cloud', capture=False)
        dropped = msgs[:info['dropped']]
        upto = conv.get('summary_upto') or 0
        new = [m for m in dropped if m['id'] > upto and m['status'] in ('ok', 'stopped')]
        if len(new) < 6:
            return
        if via == 'local' and prov.id == 'llamacpp' and self.router.llama.state != 'listo':
            return                               # no se carga el modelo solo para resumir
        req = context.summary_request(conv.get('summary') or '', new)
        cancel = threading.Event()
        try:
            out = await asyncio.to_thread(lambda: ''.join(t for k, t in prov.stream(req, model=model, temperature=0.2,
                                                                                    max_tokens=350, cancel=cancel) if k == 'text'))
        except asyncio.CancelledError:
            cancel.set()
            raise
        except Exception as e:  # noqa: BLE001
            log('resumen fallido:', e)
            return
        out = behavior.StreamFilter.clean(out, True).strip()
        if out:
            self.store.conv_set(cid, summary=out[:3000], summary_upto=new[-1]['id'])
            log(f'resumen de la conversación {cid} actualizado ({len(new)} mensajes)')

    # ── ventana de chat ─────────────────────────────────────────────────
    def ui_running(self):
        return self.ui_proc is not None and self.ui_proc.poll() is None

    async def ui_open(self):
        if self.ui_running() and self.ui_writers:
            self.emit_ui({'ev': 'ui.show'})
        elif not self.ui_running():
            env = dict(os.environ)
            self.ui_proc = subprocess.Popen([sys.executable, str(paths.ROOT / 'chat' / 'rory_chat.py')], env=env,
                                            stdin=subprocess.DEVNULL, stdout=open(paths.STATE / 'chat.log', 'a'),
                                            stderr=subprocess.STDOUT, start_new_session=True)
            log('ventana de chat: proceso', self.ui_proc.pid)
        self.ui_visible = True
        await self.on_ui_open()
        return {'visible': True}

    async def on_ui_open(self):
        asyncio.ensure_future(self.director.attention())
        await self.preload_local()

    async def preload_local(self):
        """Carga el modelo local y restaura el prefijo mientras el usuario escribe (si es la vía activa)."""
        if self.router.llama.state in ('listo', 'cargando') and self.router.llama.primed:
            return
        ai = self.settings['ai']
        if ai['local']['preload_on_chat_open'] and not ai['simulate'] and ai['local']['engine'] == 'llamacpp':
            st = await asyncio.to_thread(self.router.status)
            if st['active']['via'] == 'local':
                prof = persona.load(self.settings['persona'])
                self.router.llama.preload(context.system_only(self.store, self.settings, prof, 'local'))

    async def ui_close(self):
        self.emit_ui({'ev': 'ui.hide'})
        self.ui_visible = False
        asyncio.ensure_future(self.director.closed())
        return {'visible': False}

    async def ui_toggle(self):
        if self.ui_visible and self.ui_running():
            return await self.ui_close()
        return await self.ui_open()

    def emit_ui(self, ev):
        data = (json.dumps(ev) + '\n').encode()
        for w in list(self.ui_writers):
            try:
                w.write(data)
            except Exception:  # noqa: BLE001
                self.ui_writers.discard(w)

    def ui_close_process(self):
        if self.ui_running():
            try:
                os.killpg(self.ui_proc.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass

    def status(self):
        rs = self.router.status()
        return {'pid': os.getpid(), 'uptime_s': round(time.time() - self.started), 'ai': rs,
                'memory': {'enabled': self.settings['memory']['enabled'], 'capture': self.settings['memory']['capture']},
                'avatar': self.avatar.status(), 'director': self.director.state,
                'chat': {'running': self.ui_running(), 'visible': self.ui_visible,
                         'pid': self.ui_proc.pid if self.ui_running() else None},
                'generating': list(self.gens), 'store': self.store.stats(),
                'secrets_store': secrets.backend(), 'shortcut': self.shortcut.status(),
                'process': proc_self(), 'voice': self.voice.status(), 'future': future.STATUS}


def proc_self():
    out = {}
    try:
        for line in open('/proc/self/smaps_rollup'):
            if line.startswith(('Rss:', 'Pss:')):
                k, v = line.split(':')
                out[k.lower() + '_mb'] = round(int(v.split()[0]) / 1024, 1)
        t = os.times()
        out['cpu_s'] = round(t.user + t.system, 2)
    except OSError:
        pass
    return out


def auto_title(text):
    t = re.sub(r'\s+', ' ', re.sub(r'[`*#>\[\]_]', '', text)).strip()
    words = t.split(' ')
    title = ' '.join(words[:7])
    if len(words) > 7:
        title += '…'
    return (title[:1].upper() + title[1:])[:70] or 'Conversación'


def guess_kind(t):
    low = t.lower()
    if re.search(r'gust|prefier|favorit|odia|no le agrada|le encanta|llam(a|en)', low):
        return 'preferencia'
    if re.search(r'proyecto|desarroll|trabaja en|program|construy', low):
        return 'proyecto'
    return 'recuerdo'


def friendly_error(e, via):
    kind = getattr(e, 'kind', None)
    msg = {'no_key': 'falta la clave de API', 'auth': 'la clave fue rechazada', 'rate': 'límite de uso alcanzado',
           'network': 'sin conexión', 'timeout': 'el servicio no respondió a tiempo', 'server': 'error del servicio',
           'bad_request': 'petición rechazada', 'model_unavailable': 'modelo no disponible', 'engine': 'el motor local falló'}.get(kind)
    detail = secrets.redact(str(e))[:240]
    return f"{msg or 'error'} ({via}): {detail}" if msg else f'{detail}'


# ── órdenes IPC ─────────────────────────────────────────────────────────
async def h_subscribe(c, req, writer):
    c.clients.add(writer)
    if req.get('role') == 'ui':
        c.ui_writers.add(writer)
        c.ui_visible = True
    return {'subscribed': True}


async def h_status(c, req):
    return await asyncio.to_thread(c.status)


async def h_conv_list(c, req):
    return c.store.conv_list()


async def h_conv_get(c, req):
    cid = int(req['conv'])
    conv = c.store.conv_get(cid)
    if not conv:
        raise KeyError(cid)
    return {'conv': conv, 'messages': c.store.messages(cid), 'generating': cid in c.gens}


async def h_conv_create(c, req):
    conv = c.store.conv_create(str(req.get('title') or 'Nueva conversación')[:120])
    c.emit({'ev': 'conv.new', 'conv': conv})
    return conv


async def h_conv_rename(c, req):
    conv = c.store.conv_rename(int(req['conv']), req.get('title', ''))
    c.emit({'ev': 'conv.updated', 'conv': conv})
    return conv


async def h_conv_delete(c, req):
    cid = int(req['conv'])
    g = c.gens.get(cid)
    if g:
        g.cancel.set()
        await asyncio.sleep(0.1)
    async with c.voice_lock:
        if c.voice.conv == cid:
            await c.voice.cancel(interrupt=True)
        ok = c.store.conv_delete(cid)
    c.emit({'ev': 'conv.deleted', 'conv': cid})
    return {'deleted': ok}


async def h_conv_memory(c, req):
    cid = int(req['conv'])
    c.store.conv_set(cid, use_memory=int(bool(req.get('enabled', True))))
    conv = c.store.conv_get(cid)
    c.emit({'ev': 'conv.updated', 'conv': conv})
    return conv


async def h_search(c, req):
    return c.store.search(str(req.get('q', '')))


async def h_send(c, req):
    return await c.send(req)


async def h_stop(c, req):
    return await c.stop(req)


async def h_regen(c, req):
    return await c.regenerate(req)


async def h_typing(c, req):
    asyncio.ensure_future(c.director.attention())
    asyncio.ensure_future(c.preload_local())
    return {}


async def h_persona_get(c, req):
    p = persona.load(req.get('persona') or c.settings['persona'])
    return {'profile': p, 'fields': [{'key': k, 'label': lab, 'max': mx} for k, lab, mx in persona.FIELDS],
            'list': persona.list_ids(), 'preview': persona.compose(p)}


async def h_persona_set(c, req):
    prof = dict(req['profile'])
    prof['id'] = prof.get('id') or c.settings['persona']
    p = persona.save(prof)
    c.emit({'ev': 'persona.updated', 'profile': p})
    return p


async def h_persona_reset(c, req):
    p = persona.reset(req.get('persona') or c.settings['persona'])
    c.emit({'ev': 'persona.updated', 'profile': p})
    return p


async def h_mem_list(c, req):
    return {'items': c.store.mem_list(req.get('kind'), req.get('q')), 'enabled': c.settings['memory']['enabled'],
            'capture': c.settings['memory']['capture'], 'kinds': list(store.KINDS)}


async def h_mem_add(c, req):
    m = c.store.mem_add(req.get('kind', 'recuerdo'), req.get('content', ''), source=req.get('source', 'usuario'),
                        conv_id=req.get('conv'), pinned=bool(req.get('pinned')))
    c.emit({'ev': 'memory.changed'})
    return m


async def h_mem_update(c, req):
    fields = {k: req[k] for k in ('content', 'kind', 'enabled', 'pinned') if k in req}
    m = c.store.mem_update(int(req['mid']), **fields)
    c.emit({'ev': 'memory.changed'})
    return m


async def h_mem_delete(c, req):
    ok = c.store.mem_delete(int(req['mid']))
    c.emit({'ev': 'memory.changed'})
    return {'deleted': ok}


async def h_settings_get(c, req):
    return {'settings': c.settings.data, 'catalog': c.router.catalog(),
            'secrets': {p: secrets.describe(p) for p in secrets.PROVIDERS}, 'secrets_store': secrets.backend()}


async def h_settings_set(c, req):
    changes = req.get('changes') or {}
    old_sc = c.settings['chat']['shortcut']
    old_local = c.router.llama.config()
    async with c.voice_lock:
        old_voice = c.settings['voice']
        warn = c.settings.patch(changes)
        voice = c.settings['voice']
        if voice != old_voice:
            await c.voice.cancel(release=True)
        if c.settings['chat']['shortcut'] != old_sc:
            await asyncio.to_thread(c.shortcut.apply, c.settings['chat']['shortcut'])
        if any(voice[k] != old_voice[k] for k in ('mic_enabled', 'shortcut')):
            await asyncio.to_thread(c.ptt.apply, voice['shortcut'] if voice['mic_enabled'] else '')
        if voice != old_voice:
            await c.voice.apply_wake(restart=any(voice[k] != old_voice[k] for k in ('source', 'wake_threshold')))
    if c.router.llama.config() != old_local:
        c.router.llama.reset_error()
        await asyncio.to_thread(c.router.llama.unload, 'cambio de configuración')
    net.forget_reach()
    c.emit({'ev': 'settings.updated', 'settings': c.settings.data})
    c.emit({'ev': 'provider', 'status': await asyncio.to_thread(c.router.status)})
    return {'settings': c.settings.data, 'warnings': warn}


async def h_secret_set(c, req):
    await asyncio.to_thread(secrets.set, req['provider'], req.get('value', ''))
    net.forget_reach()
    return secrets.describe(req['provider'])


async def h_secret_delete(c, req):
    await asyncio.to_thread(secrets.delete, req['provider'])
    return secrets.describe(req['provider'])


async def h_provider_status(c, req):
    return await asyncio.to_thread(c.router.status)


async def h_provider_models(c, req):
    if not c.router.external_allowed() or c.settings['ai']['cloud']['provider'] != 'gemini':
        raise PermissionError('Activa y autoriza Gemini en Ajustes → IA')
    if req.get('provider') != 'gemini':
        raise ValueError('El catálogo en línea está disponible para Gemini')
    models = await asyncio.to_thread(providers.Gemini(c.settings).discover)
    return {'provider': 'gemini', 'models': models}


async def h_provider_test(c, req):
    """Prueba breve del proveedor activo (consume unos pocos tokens si es de pago)."""
    cands, skipped = await asyncio.to_thread(c.router.plan)
    prov, model, via = cands[0]
    cancel = threading.Event()
    t0 = time.monotonic()
    msgs = [{'role': 'system', 'content': 'Responde solo con la palabra: listo'}, {'role': 'user', 'content': 'Prueba'}]
    try:
        out = await asyncio.wait_for(asyncio.to_thread(lambda: ''.join(t for k, t in prov.stream(
            msgs, model=model, temperature=0, max_tokens=128 if prov.id == 'gemini' else 8, cancel=cancel) if k == 'text')), 120)
    except Exception as e:  # noqa: BLE001
        cancel.set()
        return {'ok': False, 'via': via, 'provider': prov.label, 'model': model, 'error': friendly_error(e, via)}
    return {'ok': True, 'via': via, 'provider': prov.label, 'model': model, 'reply': out[:60],
            'ms': round((time.monotonic() - t0) * 1000), 'skipped': skipped}


async def h_engine_unload(c, req):
    await asyncio.to_thread(c.router.llama.unload, 'petición')
    return c.router.llama.status()


async def h_engine_load(c, req):
    prime = None
    if req.get('prime'):
        prime = context.system_only(c.store, c.settings, persona.load(c.settings['persona']), 'local')
    c.router.llama.preload(prime)
    return c.router.llama.status()


async def h_ui_open(c, req):
    return await c.ui_open()


async def h_ui_close(c, req):
    return await c.ui_close()


async def h_ui_toggle(c, req):
    return await c.ui_toggle()


async def h_ui_state(c, req):
    vis = bool(req.get('visible'))
    if vis and not c.ui_visible:
        await c.on_ui_open()
    if not vis and c.ui_visible:
        asyncio.ensure_future(c.director.closed())
    c.ui_visible = vis
    return {}


async def h_tools(c, req):
    return c.tools.describe()


async def h_director(c, req):
    return {'state': c.director.state, 'history': c.director.history}


async def h_avatar(c, req):
    """Paso directo de órdenes del panel del chat al avatar (lista blanca)."""
    allowed = {'show', 'hide', 'toggle', 'status'}
    if req.get('action') not in allowed:
        raise PermissionError('orden de avatar no permitida')
    return await c.avatar.command(req['action'])


async def h_ping(c, req):
    return 'pong'


async def h_quit(c, req):
    asyncio.get_running_loop().call_later(0.1, c.stop_event.set)
    return 'cerrando'


HANDLERS = {
    'subscribe': h_subscribe, 'status': h_status, 'ping': h_ping, 'quit': h_quit,
    'conv.list': h_conv_list, 'conv.get': h_conv_get, 'conv.create': h_conv_create, 'conv.rename': h_conv_rename,
    'conv.delete': h_conv_delete, 'conv.memory': h_conv_memory, 'search': h_search,
    'chat.send': h_send, 'chat.stop': h_stop, 'chat.regenerate': h_regen, 'chat.typing': h_typing,
    'persona.get': h_persona_get, 'persona.set': h_persona_set, 'persona.reset': h_persona_reset,
    'memory.list': h_mem_list, 'memory.add': h_mem_add, 'memory.update': h_mem_update, 'memory.delete': h_mem_delete,
    'settings.get': h_settings_get, 'settings.set': h_settings_set,
    'secret.set': h_secret_set, 'secret.delete': h_secret_delete,
    'provider.status': h_provider_status, 'provider.test': h_provider_test, 'provider.models': h_provider_models,
    'engine.unload': h_engine_unload, 'engine.load': h_engine_load,
    'ui.open': h_ui_open, 'ui.close': h_ui_close, 'ui.toggle': h_ui_toggle, 'ui.state': h_ui_state,
    'tools.list': h_tools, 'director': h_director, 'avatar': h_avatar,
    **VOICE_HANDLERS,
}


def main():
    core = Core()
    try:
        asyncio.run(core.serve())
    except SystemExit as e:
        log(str(e))
        raise


if __name__ == '__main__':
    main()
