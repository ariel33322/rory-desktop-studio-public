#!/usr/bin/env python3
"""Host del avatar de escritorio (Wayland, wlr-layer-shell).

Una superficie de capa transparente (gtk-layer-shell) contiene un WebKitWebView que ejecuta engine/stage.html
(three.js + three-vrm). Los archivos se sirven con el esquema propio rory:// (sin servidor HTTP ni puertos), y el
control se hace por un socket Unix: $XDG_RUNTIME_DIR/rory-avatar/control.sock (JSON por líneas, ver docs/IPC.md).

Uso: rory_avatar_host.py [--avatar ID] [--hidden] [--layer top|bottom|overlay] [--devtools]
"""
import argparse, json, os, signal, socket, sys, time, mimetypes
from pathlib import Path
from urllib.parse import urlsplit, unquote

import gi
gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
gi.require_version('GtkLayerShell', '0.1')
gi.require_version('WebKit2', '4.1')
gi.require_version('Soup', '3.0')
from gi.repository import Gtk, Gdk, GLib, Gio, GtkLayerShell, WebKit2, Soup  # noqa: E402
import cairo  # noqa: E402
from avatar_pack import AvatarPack

ROOT = Path(__file__).resolve().parents[1]
ENGINE = ROOT / 'engine'
RUNTIME = Path(os.environ.get('XDG_RUNTIME_DIR', f'/run/user/{os.getuid()}')) / 'rory-avatar'
SOCK = Path(os.environ['RORY_AVATAR_SOCK']) if os.environ.get('RORY_AVATAR_SOCK') else RUNTIME / 'control.sock'
RUNTIME = SOCK.parent
STATE_DIR = Path(os.environ.get('XDG_STATE_HOME', Path.home() / '.local/state')) / 'rory-avatar'
ENGINE_FILES = {'stage.html', 'stage.bundle.js'}
MIME = {'.vrm': 'model/gltf-binary', '.vrma': 'model/gltf-binary', '.glb': 'model/gltf-binary', '.json': 'application/json',
        '.js': 'text/javascript', '.html': 'text/html', '.png': 'image/png', '.jpg': 'image/jpeg'}
# acciones semánticas del protocolo; cada paquete decide cuáles ofrece
SEMANTIC_ACTIONS = {'idle', 'greet', 'listen', 'think', 'talk', 'annoyed', 'goodbye', 'nod', 'shake', 'laugh', 'curious', 'surprise', 'crossed', 'breathe'}


def log(*a):
    print(time.strftime('%H:%M:%S'), *a, file=sys.stderr, flush=True)


# ── Hyprland (solo lectura: posición del cursor y geometría del monitor) ─────
def hypr(query):
    sig = os.environ.get('HYPRLAND_INSTANCE_SIGNATURE')
    if not sig:
        return None
    path = Path(os.environ.get('XDG_RUNTIME_DIR', '')) / 'hypr' / sig / '.socket.sock'
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(0.3)
            s.connect(str(path))
            s.sendall(f'j/{query}'.encode())
            chunks = []
            while True:
                b = s.recv(65536)
                if not b:
                    break
                chunks.append(b)
        return json.loads(b''.join(chunks) or b'null')
    except (OSError, ValueError):
        return None


class Host:
    def __init__(self, args):
        self.args = args
        self.pack = AvatarPack(args.avatar)
        self.state = {'x': None, 'y': None, 'scale': 1.0, 'mode': 'interactive', 'physics': True, 'followCursor': True,
                      'fps': 30, 'layer': args.layer}
        self.load_state()
        self.visible = False
        self.ready = False
        self.sleeping = False
        self.metrics = {}
        self.page_events = []
        self.pending = []           # órdenes que esperan a que la página esté lista
        self.regions = []
        self.subscribers = []       # conexiones IPC suscritas a eventos (subscribe)
        self.hidden_since = None
        self.drag = None
        self.last_cursor = None
        self.monitor = self.pick_monitor()
        self.build_window()
        self.build_view()
        self.start_ipc()
        GLib.timeout_add(100, self.tick_cursor)
        GLib.timeout_add_seconds(5, self.tick_sleep)
        for sig in (signal.SIGINT, signal.SIGTERM):
            (getattr(GLib, 'unix_signal_add'))(GLib.PRIORITY_DEFAULT, sig, self.quit)

    # ── estado persistente ───────────────────────────────────────────────
    def state_file(self):
        return STATE_DIR / f'{self.pack.id}.json'

    def load_state(self):
        try:
            self.state.update(json.loads(self.state_file().read_text()))
        except (OSError, ValueError):
            pass
        if self.args.layer:
            self.state['layer'] = self.args.layer
        self.state['layer'] = self.state.get('layer') or 'top'

    def save_state(self):
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        self.state_file().write_text(json.dumps(self.state, indent=1))

    # ── monitor y geometría ──────────────────────────────────────────────
    def pick_monitor(self):
        mons = hypr('monitors') or []
        m = next((m for m in mons if m.get('focused')), mons[0] if mons else None)
        if not m:
            g = Gdk.Display.get_default().get_monitor(0).get_geometry()
            return {'name': '?', 'x': g.x, 'y': g.y, 'w': g.width, 'h': g.height, 'reserved': [0, 0, 0, 0], 'gdk': 0}
        scale = m.get('scale', 1) or 1
        info = {'name': m['name'], 'x': m['x'], 'y': m['y'], 'w': round(m['width'] / scale), 'h': round(m['height'] / scale),
                'reserved': m.get('reserved', [0, 0, 0, 0])}
        disp = Gdk.Display.get_default()
        info['gdk'] = next((i for i in range(disp.get_n_monitors())
                            if disp.get_monitor(i).get_geometry().x == info['x'] and disp.get_monitor(i).get_geometry().y == info['y']), 0)
        return info

    def size(self):
        h = round(self.pack.base_h * self.state['scale'])
        return round(h * self.pack.aspect), h

    def default_position(self, corner='bottom-right', mx=16, my=0):
        w, h = self.size()
        M = self.monitor
        left, top, right, bottom = M['reserved']
        x = M['w'] - right - w - mx if 'right' in corner else left + mx
        y = M['h'] - bottom - h - my if 'bottom' in corner else top + my
        return x, y

    def clamp_position(self):
        w, h = self.size()
        M = self.monitor
        if self.state['x'] is None or self.state['y'] is None:
            self.state['x'], self.state['y'] = self.default_position()
        self.state['x'] = int(max(-w * 0.5, min(M['w'] - w * 0.5, self.state['x'])))
        self.state['y'] = int(max(-h * 0.3, min(M['h'] - h * 0.5, self.state['y'])))

    def apply_geometry(self):
        self.clamp_position()
        w, h = self.size()
        self.win.set_size_request(w, h)
        self.win.resize(w, h)
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.LEFT, self.state['x'])
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.TOP, self.state['y'])
        side = 'right' if self.state['x'] + w / 2 > self.monitor['w'] / 2 else 'left'
        if self.ready and side != getattr(self, 'side', None):
            self.side = side
            self.page('set-side', side=side)

    # ── ventana ──────────────────────────────────────────────────────────
    def build_window(self):
        win = Gtk.Window()
        win.set_title('rory-avatar')
        win.set_app_paintable(True)
        visual = win.get_screen().get_rgba_visual()
        if visual is None:
            log('AVISO: el compositor no ofrece visual RGBA; no habrá transparencia')
        else:
            win.set_visual(visual)
        win.connect('draw', self.on_draw)
        GtkLayerShell.init_for_window(win)
        GtkLayerShell.set_namespace(win, 'rory-avatar')
        GtkLayerShell.set_layer(win, {'top': GtkLayerShell.Layer.TOP, 'bottom': GtkLayerShell.Layer.BOTTOM,
                                      'overlay': GtkLayerShell.Layer.OVERLAY}.get(self.state['layer'], GtkLayerShell.Layer.TOP))
        GtkLayerShell.set_keyboard_mode(win, GtkLayerShell.KeyboardMode.NONE)
        GtkLayerShell.set_exclusive_zone(win, -1)
        GtkLayerShell.set_anchor(win, GtkLayerShell.Edge.LEFT, True)
        GtkLayerShell.set_anchor(win, GtkLayerShell.Edge.TOP, True)
        disp = Gdk.Display.get_default()
        GtkLayerShell.set_monitor(win, disp.get_monitor(self.monitor['gdk']))
        win.connect('realize', lambda *_: self.apply_input_region())
        self.win = win
        self.apply_geometry()

    @staticmethod
    def on_draw(_w, cr):
        cr.set_source_rgba(0, 0, 0, 0)
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.paint()
        return False

    def apply_input_region(self):
        gw = self.win.get_window()
        if not gw:
            return
        region = cairo.Region()
        if self.state['mode'] == 'interactive' and self.visible:
            for x, y, w, h in self.regions:
                region.union(cairo.RectangleInt(int(x), int(y), int(w), int(h)))
        gw.input_shape_combine_region(region, 0, 0)

    # ── WebKit ───────────────────────────────────────────────────────────
    def build_view(self):
        ctx = WebKit2.WebContext.get_default() if not hasattr(self, 'ctx') else self.ctx
        if not hasattr(self, 'ctx'):
            self.ctx = ctx
            ctx.set_cache_model(WebKit2.CacheModel.DOCUMENT_VIEWER)
            ctx.register_uri_scheme('rory', self.on_scheme)
            sm = ctx.get_security_manager()
            sm.register_uri_scheme_as_secure('rory')
            sm.register_uri_scheme_as_cors_enabled('rory')
        ucm = WebKit2.UserContentManager()
        ucm.register_script_message_handler('stage')
        ucm.connect('script-message-received::stage', self.on_page_message)
        view = WebKit2.WebView.new_with_user_content_manager(ucm)
        s = view.get_settings()
        s.set_enable_webgl(True)
        s.set_hardware_acceleration_policy(WebKit2.HardwareAccelerationPolicy.ALWAYS)
        s.set_enable_developer_extras(self.args.devtools)
        s.set_enable_write_console_messages_to_stdout(True)
        s.set_enable_page_cache(False)
        s.set_enable_media(False)
        s.set_enable_webaudio(False)
        s.set_enable_back_forward_navigation_gestures(False)
        view.set_background_color(Gdk.RGBA(0, 0, 0, 0))
        view.connect('decide-policy', self.on_policy)
        view.connect('web-process-terminated', lambda _v, reason: log('proceso web terminado:', reason))
        view.connect('context-menu', lambda *_: True)
        self.view = view
        self.ready = False
        self.win.add(view)
        url = f'rory://app/stage.html?avatar=rory://avatar/{self.pack.id}/avatar.json'
        view.load_uri(url)
        view.show()

    def destroy_view(self):
        if not getattr(self, 'view', None):
            return
        try:
            self.view.terminate_web_process()
        except Exception:
            pass
        self.win.remove(self.view)
        self.view.destroy()
        self.view = None
        self.ready = False

    def on_policy(self, _view, decision, kind):
        if kind == WebKit2.PolicyDecisionType.NAVIGATION_ACTION:
            uri = decision.get_navigation_action().get_request().get_uri()
            if not uri.startswith('rory://'):
                decision.ignore()
                return True
        elif kind == WebKit2.PolicyDecisionType.NEW_WINDOW_ACTION:
            decision.ignore()
            return True
        return False

    def on_scheme(self, request):
        u = urlsplit(request.get_uri())
        path = None
        if u.netloc == 'app':
            name = u.path.lstrip('/')
            if name in ENGINE_FILES:
                path = ENGINE / name
        elif u.netloc == 'avatar':
            avatar_id, _, rel = u.path.lstrip('/').partition('/')
            if avatar_id in (self.pack.id, 'default'):
                path = self.pack.resolve(rel)
        if not path:
            request.finish_error(GLib.Error.new_literal(Gio.io_error_quark(), f'no permitido: {u.path}', Gio.IOErrorEnum.NOT_FOUND))
            return
        data = path.read_bytes()
        stream = Gio.MemoryInputStream.new_from_bytes(GLib.Bytes.new(data))
        mime = MIME.get(path.suffix, mimetypes.guess_type(path.name)[0] or 'application/octet-stream')
        resp = WebKit2.URISchemeResponse.new(stream, len(data))
        resp.set_content_type(mime)
        headers = Soup.MessageHeaders.new(Soup.MessageHeadersType.RESPONSE)
        headers.append('Access-Control-Allow-Origin', '*')
        headers.append('Cache-Control', 'no-cache')
        resp.set_http_headers(headers)
        request.finish_with_response(resp)

    # ── página ───────────────────────────────────────────────────────────
    def on_page_message(self, _ucm, js_result):
        try:
            msg = json.loads(js_result.get_js_value().to_string())
        except Exception as e:  # noqa: BLE001
            log('mensaje ilegible', e)
            return
        t = msg.get('type')
        if t == 'ready':
            self.ready = True
            self.catalog = {k: msg.get(k) for k in ('actions', 'animations', 'expressions')}
            log('escenario listo:', msg.get('name'), len(msg.get('animations', [])), 'animaciones')
            self.side = None
            self.page('set-mode', mode=self.state['mode'])
            self.page('set-physics', enabled=self.state['physics'])
            self.page('set-fps', fps=self.state['fps'])
            self.page('set-follow-cursor', enabled=self.state['followCursor'])
            self.apply_geometry()
            pend, self.pending = self.pending, []
            for fn in pend:
                fn()
        elif t == 'regions':
            self.regions = msg['rects']
            self.apply_input_region()
        elif t == 'metrics':
            msg.pop('type')
            self.metrics = msg
        elif t == 'hidden':
            self.unmap()
        elif t == 'drag':
            self.on_drag(msg)
        elif t == 'wheel':
            self.set_scale(self.state['scale'] * (0.93 if msg['dy'] > 0 else 1 / 0.93))
        elif t == 'error':
            log('ERROR página:', msg.get('message'), msg.get('where', ''))
            self.page_events.append(msg)
        elif t == 'event':
            self.page_events = (self.page_events + [msg])[-20:]
            self.broadcast({k: v for k, v in msg.items() if k != 'type'})

    def page(self, cmd, cb=None, **kw):
        """Ejecuta una orden en la página. cb(ok, result_or_error)."""
        if not self.ready or not self.view:
            if cb:
                self.pending.append(lambda: self.page(cmd, cb, **kw))
            return
        body = 'return JSON.stringify(await window.__stage.command(JSON.parse(msg)));'
        arg = GLib.Variant('a{sv}', {'msg': GLib.Variant('s', json.dumps({'cmd': cmd, **kw}))})

        def done(view, res):
            try:
                v = view.call_async_javascript_function_finish(res)
                out = json.loads(v.to_string()) if v and not v.is_undefined() else {}
                if cb:
                    cb(True, out)
            except GLib.Error as e:
                msg = e.message.split('\n')[0]
                if cb:
                    cb(False, msg)
                else:
                    log('orden', cmd, 'falló:', msg)
        self.view.call_async_javascript_function(body, -1, arg, None, None, None, done)

    # ── mostrar / ocultar / dormir ───────────────────────────────────────
    def map(self):
        if not self.visible:
            self.visible = True
            self.hidden_since = None
            self.win.show_all()
            self.apply_input_region()
            self.broadcast({'event': 'visibility', 'visible': True})

    def unmap(self):
        if self.visible:
            self.visible = False
            self.hidden_since = time.monotonic()
            self.win.hide()
            self.broadcast({'event': 'visibility', 'visible': False})

    def wake(self):
        if self.sleeping:
            log('despertando: se recrea el escenario')
            self.sleeping = False
            self.build_view()

    def sleep(self):
        if self.visible or self.sleeping:
            return False
        log('liberando recursos (sin actividad)')
        self.destroy_view()
        self.sleeping = True
        return True

    def tick_sleep(self):
        limit = self.args.sleep_after
        if limit > 0 and not self.visible and not self.sleeping and self.hidden_since and time.monotonic() - self.hidden_since > limit:
            self.sleep()
        return True

    # ── cursor (mirada) y arrastre ───────────────────────────────────────
    def window_origin(self):
        return self.monitor['x'] + self.state['x'], self.monitor['y'] + self.state['y']

    def tick_cursor(self):
        if self.drag:
            return True
        if not (self.visible and self.ready and self.state['followCursor']):
            return True
        c = hypr('cursorpos')
        if not c:
            return True
        ox, oy = self.window_origin()
        pos = (c['x'] - ox, c['y'] - oy)
        if pos != self.last_cursor:
            self.last_cursor = pos
            self.page('cursor', x=pos[0], y=pos[1])
        return True

    def on_drag(self, msg):
        if msg['phase'] == 'start':
            self.drag = (msg['x'], msg['y'])
            GLib.timeout_add(16, self.tick_drag)
        else:
            self.drag = None
            self.save_state()

    def tick_drag(self):
        if not self.drag:
            return False
        c = hypr('cursorpos')
        if c:
            self.state['x'] = int(c['x'] - self.monitor['x'] - self.drag[0])
            self.state['y'] = int(c['y'] - self.monitor['y'] - self.drag[1])
            self.apply_geometry()
        return True

    # ── órdenes de alto nivel ────────────────────────────────────────────
    def set_scale(self, s):
        s = max(0.35, min(2.5, float(s)))
        w0, h0 = self.size()
        self.state['scale'] = s
        w1, h1 = self.size()
        if self.state['x'] is not None:   # los pies se quedan donde estaban
            self.state['x'] += round((w0 - w1) / 2)
            self.state['y'] += h0 - h1
        self.apply_geometry()
        self.save_state()
        return s

    def proc_stats(self):
        """CPU acumulada y memoria del host y de sus procesos WebKit (de /proc)."""
        out = []
        me = os.getpid()
        tick = os.sysconf('SC_CLK_TCK')
        for d in Path('/proc').iterdir():
            if not d.name.isdigit():
                continue
            try:
                stat = (d / 'stat').read_text()
                ppid = int(stat.rsplit(')', 1)[1].split()[1])
                pid = int(d.name)
                if pid != me and ppid != me:
                    continue
                f = stat.rsplit(')', 1)[1].split()
                rss = int((d / 'statm').read_text().split()[1]) * os.sysconf('SC_PAGE_SIZE')
                out.append({'pid': pid, 'name': (d / 'comm').read_text().strip(), 'cpu_s': (int(f[11]) + int(f[12])) / tick,
                            'rss_mb': round(rss / 2**20, 1)})
            except (OSError, ValueError, IndexError):
                continue
        return out

    def handle(self, req, reply):
        cmd = req.get('cmd')
        acts = self.pack.actions

        def page_reply(ok, res):
            reply({'ok': ok, 'result': res} if ok else {'ok': False, 'error': res})

        def after_ready(fn):
            if self.ready:
                fn()
            else:
                self.pending.append(fn)
                self.wake()

        if cmd == 'status':
            w, h = self.size()
            base = {'host_pid': os.getpid(), 'avatar': self.pack.id, 'visible': self.visible, 'sleeping': self.sleeping,
                    'ready': self.ready, 'mode': self.state['mode'], 'layer': self.state['layer'], 'scale': self.state['scale'],
                    'position': {'x': self.state['x'], 'y': self.state['y'], 'width': w, 'height': h, 'monitor': self.monitor['name']},
                    'metrics': self.metrics if self.visible else {}, 'processes': self.proc_stats(),
                    'inputRects': len(self.regions) if (self.state['mode'] == 'interactive' and self.visible) else 0}
            if not self.ready:
                return reply({'ok': True, 'result': base})
            return self.page('status', lambda ok, res: reply({'ok': True, 'result': {**(res if ok else {}), **base}}))
        if cmd == 'show':
            def go():
                self.map()
                self.page('show', page_reply, action=req.get('action'))
            self.wake()
            return after_ready(go)
        if cmd == 'hide':
            if not self.visible:
                return reply({'ok': True, 'result': {'visible': False}})
            return self.page('hide', page_reply)
        if cmd == 'toggle':
            return self.handle({'cmd': 'hide' if self.visible else 'show'}, reply)
        if cmd in acts or cmd == 'action':
            name = req.get('name') if cmd == 'action' else cmd
            if name not in acts:
                return reply({'ok': False, 'error': f'acción desconocida: {name}'})
            if name == 'goodbye' and not self.visible:
                return reply({'ok': True, 'result': {'visible': False}})

            def go():
                if not self.visible:
                    self.map()
                    self.page('show')
                self.page('action', page_reply, name=name)
            self.wake()
            return after_ready(go)
        if cmd == 'play-animation':
            def go():
                if not self.visible:
                    self.map()
                    self.page('show')
                self.page('play-animation', page_reply, name=req.get('name'), loop=req.get('loop'))
            self.wake()
            return after_ready(go)
        if cmd == 'set-position':
            if 'corner' in req:
                m = req.get('margin', [16, 0])
                self.state['x'], self.state['y'] = self.default_position(req['corner'], *m)
            else:
                self.state['x'] = int(req.get('x', self.state['x']))
                self.state['y'] = int(req.get('y', self.state['y']))
            self.apply_geometry()
            self.save_state()
            return reply({'ok': True, 'result': {'x': self.state['x'], 'y': self.state['y']}})
        if cmd == 'set-scale':
            return reply({'ok': True, 'result': {'scale': self.set_scale(req.get('scale', 1))}})
        if cmd == 'set-mode':
            mode = req.get('mode')
            if mode == 'toggle':
                mode = 'passthrough' if self.state['mode'] == 'interactive' else 'interactive'
            if mode not in ('interactive', 'passthrough'):
                return reply({'ok': False, 'error': 'modo: interactive | passthrough | toggle'})
            self.state['mode'] = mode
            self.apply_input_region()
            self.save_state()
            self.page('set-mode', mode=mode)
            return reply({'ok': True, 'result': {'mode': mode}})
        if cmd == 'set-layer':
            layer = req.get('layer')
            L = {'top': GtkLayerShell.Layer.TOP, 'bottom': GtkLayerShell.Layer.BOTTOM, 'overlay': GtkLayerShell.Layer.OVERLAY}
            if layer not in L:
                return reply({'ok': False, 'error': 'capa: top | bottom | overlay'})
            self.state['layer'] = layer
            GtkLayerShell.set_layer(self.win, L[layer])
            self.save_state()
            return reply({'ok': True, 'result': {'layer': layer}})
        if cmd in ('voice-mouth', 'voice-mic'):
            if not self.ready or not self.visible:
                return reply({'ok': True, 'result': {'visible': False}})
            if cmd == 'voice-mic':
                return self.page(cmd, page_reply, seconds=req.get('seconds'))
            return self.page(cmd, page_reply, name=req.get('name'), weight=req.get('weight'))
        if cmd in ('set-expression', 'set-physics', 'set-fps', 'set-follow-cursor', 'reset-physics', 'catalog'):
            key = {'set-physics': 'physics', 'set-fps': 'fps', 'set-follow-cursor': 'followCursor'}.get(cmd)
            if key:
                self.state[key] = req.get('enabled', req.get('fps'))
                self.save_state()
            if cmd == 'catalog' and not self.ready:
                return reply({'ok': True, 'result': {'actions': acts}})
            kw = {k: v for k, v in req.items() if k not in ('cmd', 'id')}
            return after_ready(lambda: self.page(cmd, page_reply, **kw))
        if cmd == 'sleep':
            return reply({'ok': True, 'result': {'released': self.sleep()}})
        if cmd == 'quit':
            reply({'ok': True, 'result': {}})
            GLib.timeout_add(50, self.quit)
            return
        if cmd == 'debug-full-region':      # solo diagnóstico: toda la ventana recibe el puntero
            w, h = self.size()
            self.regions = [[0, 0, w, h]]
            self.apply_input_region()
            return reply({'ok': True, 'result': self.regions})
        if cmd == 'subscribe':                # la conexión recibirá eventos {"event": …} además de respuestas
            out = getattr(reply, 'out', None)
            if out is not None and out not in self.subscribers:
                self.subscribers.append(out)
            return reply({'ok': True, 'result': {'subscribed': True, 'visible': self.visible}})
        if cmd == 'ping':
            return reply({'ok': True, 'result': 'pong'})
        if cmd in SEMANTIC_ACTIONS:
            return reply({'ok': False, 'error': f'acción no disponible en el avatar «{self.pack.id}»: {cmd}'})
        reply({'ok': False, 'error': f'orden desconocida: {cmd}'})

    # ── IPC: socket Unix, JSON por líneas ────────────────────────────────
    def start_ipc(self):
        RUNTIME.mkdir(mode=0o700, parents=True, exist_ok=True)
        if RUNTIME.is_symlink() or RUNTIME.stat().st_uid != os.getuid():
            raise PermissionError('El directorio IPC debe pertenecer al usuario y no puede ser un enlace')
        os.chmod(RUNTIME, 0o700)
        if SOCK.exists():
            try:
                with socket.socket(socket.AF_UNIX) as s:
                    s.connect(str(SOCK))
                raise SystemExit('ya hay un host en marcha (' + str(SOCK) + ')')
            except ConnectionRefusedError:
                SOCK.unlink()
        self.service = Gio.SocketService()
        self.service.add_address(Gio.UnixSocketAddress.new(str(SOCK)), Gio.SocketType.STREAM, Gio.SocketProtocol.DEFAULT, None)
        os.chmod(SOCK, 0o600)
        self.service.connect('incoming', self.on_incoming)
        self.service.start()
        log('IPC en', SOCK)

    def on_incoming(self, _service, conn, _src):
        inp = Gio.DataInputStream.new(conn.get_input_stream())
        out = conn.get_output_stream()
        self.read_line(conn, inp, out)
        return False

    def read_line(self, conn, inp, out):
        def got(stream, res):
            try:
                line, _ = stream.read_line_finish_utf8(res)
            except GLib.Error:
                line = None
            if line is None:
                if out in self.subscribers:
                    self.subscribers.remove(out)
                conn.close(None)
                return
            line = line.strip()
            if line:
                try:
                    req = json.loads(line)
                    if not isinstance(req, dict):
                        raise ValueError('se esperaba un objeto JSON')
                except ValueError as e:
                    self.write(out, {'ok': False, 'error': f'JSON inválido: {e}'})
                else:
                    rid = req.get('id')

                    def reply(obj):
                        if rid is not None:
                            obj['id'] = rid
                        self.write(out, obj)
                    reply.out = out
                    try:
                        self.handle(req, reply)
                    except Exception as e:  # noqa: BLE001
                        log('error en orden', req, e)
                        reply({'ok': False, 'error': str(e)})
            self.read_line(conn, inp, out)
        inp.read_line_async(GLib.PRIORITY_DEFAULT, None, got)

    @staticmethod
    def write(out, obj):
        try:
            out.write_all((json.dumps(obj, ensure_ascii=False) + '\n').encode(), None)
            return True
        except GLib.Error:
            return False

    def broadcast(self, ev):
        for out in list(self.subscribers):
            if not self.write(out, ev):
                self.subscribers.remove(out)

    def quit(self, *_):
        log('cerrando')
        try:
            self.service.stop()
            SOCK.unlink(missing_ok=True)
        finally:
            Gtk.main_quit()
        return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--avatar', default='default')
    ap.add_argument('--hidden', action='store_true', help='arrancar oculta (no aparece hasta «show»)')
    ap.add_argument('--layer', choices=['top', 'bottom', 'overlay'])
    ap.add_argument('--sleep-after', type=float, default=300, help='segundos oculta antes de liberar el escenario (0 = nunca)')
    ap.add_argument('--devtools', action='store_true')
    args = ap.parse_args()
    if os.environ.get('XDG_SESSION_TYPE') != 'wayland' or not GtkLayerShell.is_supported():
        raise SystemExit('Se necesita una sesión Wayland con wlr-layer-shell (Hyprland).')
    try:
        host = Host(args)
    except (OSError, ValueError) as error:
        raise SystemExit(f'Avatar: {error}. Importa un VRM 1.0 con rory-avatar import.') from None
    if not args.hidden:
        host.handle({'cmd': 'show'}, lambda r: log('show', r))
    Gtk.main()


if __name__ == '__main__':
    main()
