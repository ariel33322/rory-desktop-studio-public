#!/usr/bin/env python3
"""Ventana de chat de Rory: superficie de capa GTK3 (Wayland) con WebKit2GTK transparente.

- Cliente fino del núcleo (socket Unix); no habla con ninguna red.
- La página se sirve con el esquema propio `rory-chat://` (lista blanca de archivos de chat/ui).
- Navegación bloqueada; los enlaces se abren en el navegador solo con un clic del usuario (http/https/mailto).
- Al cerrarse se oculta; tras `chat.close_after_s` oculta, el proceso termina y libera su memoria.
"""
import json
import mimetypes
import os
import signal
import socket
import sys
import time
from pathlib import Path

import gi
gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
gi.require_version('WebKit2', '4.1')
gi.require_version('GtkLayerShell', '0.1')
from gi.repository import Gdk, Gio, GLib, Gtk, GtkLayerShell, WebKit2  # noqa: E402

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from core import paths  # noqa: E402

UI = HERE / 'ui'
AVATAR_STATE = Path(os.environ.get('XDG_STATE_HOME', Path.home() / '.local/state')) / 'rory-avatar/default.json'


def log(*a):
    print(time.strftime('%H:%M:%S'), 'chat:', *a, file=sys.stderr, flush=True)


def hypr(query):
    sig = os.environ.get('HYPRLAND_INSTANCE_SIGNATURE')
    if not sig:
        return None
    try:
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(0.5)
            s.connect(f"{os.environ['XDG_RUNTIME_DIR']}/hypr/{sig}/.socket.sock")
            s.sendall(query.encode())
            buf = b''
            while True:
                c = s.recv(65536)
                if not c:
                    break
                buf += c
        return json.loads(buf)
    except (OSError, ValueError):
        return None


class Chat:
    def __init__(self, devtools=False):
        self.devtools = devtools
        self.debug_queue = [t for t in os.environ.get('RORY_CHAT_DEBUG_SEND', '').split('||') if t] if os.environ.get('RORY_CHAT_DEBUG') else []
        self.settings = None
        self.visible = False
        self.page_ready = False
        self.core_ok = False
        self.out = None
        self.pending_js = []
        self.hide_timer = None
        self.drag = None
        self.resize = None
        self.save_timer = None
        self.geo = {'x': 0, 'y': 0, 'w': 440, 'h': 660}
        self.monitor = self.pick_monitor()
        self.build_window()
        self.connect_core()

    # ── ventana ────────────────────────────────────────────────────────
    def pick_monitor(self):
        mons = hypr('j/monitors') or []
        m = next((m for m in mons if m.get('focused')), mons[0] if mons else None)
        if m:
            return {'name': m['name'], 'x': m['x'], 'y': m['y'], 'w': int(m['width'] / m['scale']), 'h': int(m['height'] / m['scale'])}
        g = Gdk.Display.get_default().get_monitor(0).get_geometry()
        return {'name': '', 'x': g.x, 'y': g.y, 'w': g.width, 'h': g.height}

    def build_window(self):
        w = Gtk.Window()
        w.set_title('Rory · chat')
        GtkLayerShell.init_for_window(w)
        GtkLayerShell.set_namespace(w, 'rory-chat')
        GtkLayerShell.set_layer(w, GtkLayerShell.Layer.TOP)
        GtkLayerShell.set_exclusive_zone(w, -1)
        GtkLayerShell.set_keyboard_mode(w, GtkLayerShell.KeyboardMode.ON_DEMAND)
        for e in (GtkLayerShell.Edge.TOP, GtkLayerShell.Edge.LEFT):
            GtkLayerShell.set_anchor(w, e, True)
        screen = w.get_screen()
        vis = screen.get_rgba_visual()
        if vis:
            w.set_visual(vis)
        w.set_app_paintable(True)
        w.connect('draw', self.on_draw)
        w.connect('destroy', lambda *_: Gtk.main_quit())
        self.win = w

        ctx = WebKit2.WebContext.new_ephemeral()
        ctx.set_cache_model(WebKit2.CacheModel.DOCUMENT_VIEWER)
        ctx.register_uri_scheme('rory-chat', self.on_scheme)
        sec = ctx.get_security_manager()
        sec.register_uri_scheme_as_secure('rory-chat')
        ucm = WebKit2.UserContentManager()
        ucm.register_script_message_handler('chat')
        ucm.connect('script-message-received::chat', self.on_page_message)
        # WebView con contexto propio y efímero (sin caché persistente ni almacenamiento en disco)
        view = WebKit2.WebView(web_context=ctx, user_content_manager=ucm)
        s = view.get_settings()
        s.set_enable_developer_extras(self.devtools)
        s.set_javascript_can_open_windows_automatically(False)
        s.set_enable_page_cache(False)
        # WebKitGTK 2.54: con NEVER una superficie layer-shell transparente queda en blanco (solo se ve el cursor de
        # texto); ON_DEMAND está obsoleto y equivale a ALWAYS. Mismo modo que el avatar (Intel HD 620).
        s.set_hardware_acceleration_policy(WebKit2.HardwareAccelerationPolicy.ALWAYS)
        s.set_enable_webgl(False)
        s.set_enable_media(False)
        s.set_enable_back_forward_navigation_gestures(False)
        view.set_background_color(Gdk.RGBA(0, 0, 0, 0))
        view.connect('decide-policy', self.on_policy)
        view.connect('context-menu', lambda *_: not self.devtools)
        view.connect('web-process-terminated', lambda *_: (log('proceso web terminado; cerrando'), Gtk.main_quit()))
        view.connect('load-failed', lambda _v, _e, uri, err: log('carga fallida:', uri, err.message))
        if os.environ.get('RORY_CHAT_DEBUG'):
            view.connect('load-changed', lambda _v, ev: log('carga:', ev.value_nick))
        view.load_uri('rory-chat://app/index.html' + ('#debug' if os.environ.get('RORY_CHAT_DEBUG') else ''))
        w.add(view)
        self.view = view

    @staticmethod
    def on_draw(_w, cr):
        cr.set_source_rgba(0, 0, 0, 0)
        cr.set_operator(0)   # CLEAR
        cr.paint()
        return False

    def on_scheme(self, req):
        path = req.get_path().lstrip('/') or 'index.html'
        if os.environ.get('RORY_CHAT_DEBUG'):
            log('esquema:', path)
        f = (UI / path).resolve()
        if UI.resolve() not in f.parents or not f.is_file():
            req.finish_error(GLib.Error.new_literal(GLib.quark_from_string('rory-chat'), 'no encontrado', 404))
            return
        data = f.read_bytes()
        mime = mimetypes.guess_type(f.name)[0] or 'application/octet-stream'
        if f.suffix == '.ttf':
            mime = 'font/ttf'
        stream = Gio.MemoryInputStream.new_from_bytes(GLib.Bytes.new(data))
        req.finish(stream, len(data), mime)

    def on_policy(self, view, decision, kind):
        if kind in (WebKit2.PolicyDecisionType.NAVIGATION_ACTION, WebKit2.PolicyDecisionType.NEW_WINDOW_ACTION):
            uri = decision.get_navigation_action().get_request().get_uri()
            if uri.startswith('rory-chat://app/') and kind == WebKit2.PolicyDecisionType.NAVIGATION_ACTION:
                decision.use()
            else:
                decision.ignore()
            return True
        return False

    # ── geometría ──────────────────────────────────────────────────────
    def apply_settings(self, s):
        self.settings = s
        c = s['chat']
        self.geo['w'], self.geo['h'] = int(c['width']), int(c['height'])
        if c['x'] is None or c['y'] is None:
            self.geo['x'], self.geo['y'] = self.place('avatar', apply=False)
        else:
            self.geo['x'], self.geo['y'] = int(c['x']), int(c['y'])
        GtkLayerShell.set_layer(self.win, GtkLayerShell.Layer.OVERLAY if c['layer'] == 'overlay' else GtkLayerShell.Layer.TOP)
        self.apply_geometry()

    def clamp(self):
        m = self.monitor
        self.geo['w'] = max(320, min(self.geo['w'], m['w'] - 16))
        self.geo['h'] = max(360, min(self.geo['h'], m['h'] - 16))
        self.geo['x'] = max(0, min(self.geo['x'], m['w'] - self.geo['w']))
        self.geo['y'] = max(0, min(self.geo['y'], m['h'] - self.geo['h']))

    def apply_geometry(self):
        self.clamp()
        self.win.set_size_request(self.geo['w'], self.geo['h'])
        self.win.resize(self.geo['w'], self.geo['h'])
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.LEFT, self.geo['x'])
        GtkLayerShell.set_margin(self.win, GtkLayerShell.Edge.TOP, self.geo['y'])

    def place(self, where, apply=True):
        m, w, h = self.monitor, self.geo['w'], self.geo['h']
        if where == 'avatar':
            try:
                a = json.loads(AVATAR_STATE.read_text())
                x, y = a['x'] - w - 10, m['h'] - h - 40
                if x < 0:
                    x = min(m['w'] - w, a['x'] + 340)
            except (OSError, ValueError, KeyError):
                x, y = m['w'] - w - 360, m['h'] - h - 40
        elif where == 'bottom-left':
            x, y = 16, m['h'] - h - 40
        elif where == 'center':
            x, y = (m['w'] - w) // 2, (m['h'] - h) // 2
        else:
            x, y = m['w'] - w - 16, m['h'] - h - 40
        if apply:
            self.geo['x'], self.geo['y'] = x, y
            self.apply_geometry()
            self.save_geometry()
        return x, y

    def save_geometry(self):
        if self.save_timer:
            GLib.source_remove(self.save_timer)

        def go():
            self.save_timer = None
            self.core({'cmd': 'settings.set', 'changes': {'chat': {'x': self.geo['x'], 'y': self.geo['y'],
                                                                      'width': self.geo['w'], 'height': self.geo['h']}}})
            return False
        self.save_timer = GLib.timeout_add(400, go)

    def cursor(self):
        c = hypr('j/cursorpos')
        return (c['x'] - self.monitor['x'], c['y'] - self.monitor['y']) if c else None

    def tick_drag(self):
        if not self.drag and not self.resize:
            return False
        c = self.cursor()
        if not c:
            return True
        if self.drag:
            ox, oy = self.drag
            self.geo['x'], self.geo['y'] = c[0] - ox, c[1] - oy
        else:
            edge, cx0, cy0, g0 = self.resize
            dx, dy = c[0] - cx0, c[1] - cy0
            if 'r' in edge:
                self.geo['w'] = g0['w'] + dx
            if 'l' in edge:
                nw = max(320, g0['w'] - dx)
                self.geo['x'] = g0['x'] + (g0['w'] - nw)
                self.geo['w'] = nw
            if 'b' in edge:
                self.geo['h'] = g0['h'] + dy
            if 't' in edge:
                nh = max(360, g0['h'] - dy)
                self.geo['y'] = g0['y'] + (g0['h'] - nh)
                self.geo['h'] = nh
        self.apply_geometry()
        return True

    # ── visibilidad ────────────────────────────────────────────────────
    def show(self):
        if self.hide_timer:
            GLib.source_remove(self.hide_timer)
            self.hide_timer = None
        self.monitor = self.pick_monitor()
        if not self.visible:
            self.visible = True
            self.apply_geometry()
            # foco de teclado inmediato al abrir; después, bajo demanda (no retiene el teclado)
            GtkLayerShell.set_keyboard_mode(self.win, GtkLayerShell.KeyboardMode.EXCLUSIVE)
            self.win.show_all()
            GLib.timeout_add(450, lambda: GtkLayerShell.set_keyboard_mode(self.win, GtkLayerShell.KeyboardMode.ON_DEMAND) and False)
            self.js('window.rory.show()')
            self.core({'cmd': 'ui.state', 'visible': True})

    def hide(self):
        if not self.visible:
            return
        self.visible = False
        self.js('window.rory.hide()')
        GLib.timeout_add(230, lambda: (self.win.hide(), False)[1])
        self.core({'cmd': 'ui.state', 'visible': False})
        after = (self.settings or {}).get('chat', {}).get('close_after_s', 60)
        if after:
            self.hide_timer = GLib.timeout_add_seconds(int(after), self.expire)

    def expire(self):
        log('cerrado durante el tiempo configurado: se libera el proceso')
        Gtk.main_quit()
        return False

    # ── página ─────────────────────────────────────────────────────────
    def js(self, code):
        if not self.page_ready:
            self.pending_js.append(code)
            return
        self.view.evaluate_javascript(code, -1, None, None, None, None, None)

    def on_page_message(self, _ucm, res):
        try:
            msg = json.loads(res.get_js_value().to_string())
        except Exception:  # noqa: BLE001
            return
        t = msg.get('t')
        if os.environ.get('RORY_CHAT_DEBUG'):
            log('página →', json.dumps(msg, ensure_ascii=False)[:160])
        if t == 'core':
            req = msg['req']
            req['id'] = msg['id']
            if not self.core(req):
                self.js(f"window.rory.reply({int(msg['id'])}, {json.dumps({'ok': False, 'error': 'núcleo no disponible'})})")
            return
        op = msg.get('op')
        if op == 'ready':
            self.page_ready = True
            for c in self.pending_js:
                self.view.evaluate_javascript(c, -1, None, None, None, None, None)
            self.pending_js = []
            self.js(f'window.rory.core({json.dumps(self.core_ok)})')
            if self.visible:
                self.js('window.rory.show()')
            if self.debug_queue:
                GLib.timeout_add(3000, self.debug_next)
        elif op == 'log':
            log('página:', str(msg.get('text', ''))[:400])
        elif op == 'hide':
            self.hide()
        elif op == 'show':
            self.show()
        elif op == 'drag-start':
            c = self.cursor()
            if c:
                self.drag = (c[0] - self.geo['x'], c[1] - self.geo['y'])
                GLib.timeout_add(16, self.tick_drag)
        elif op == 'drag-end':
            if self.drag:
                self.drag = None
                self.save_geometry()
        elif op == 'resize-start':
            c = self.cursor()
            if c:
                self.resize = (msg.get('edge', 'br'), c[0], c[1], dict(self.geo))
                GLib.timeout_add(16, self.tick_drag)
        elif op == 'resize-end':
            if self.resize:
                self.resize = None
                self.save_geometry()
        elif op == 'place':
            self.place(msg.get('where', 'avatar'))
        elif op == 'copy':
            Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD).set_text(str(msg.get('text', '')), -1)
        elif op == 'open-url':
            url = str(msg.get('url', ''))
            if url.startswith(('https://', 'http://', 'mailto:')) and len(url) < 2000:
                try:
                    Gio.AppInfo.launch_default_for_uri(url, None)
                except GLib.Error as e:
                    log('no se pudo abrir el enlace')

    # ── núcleo ─────────────────────────────────────────────────────────
    def connect_core(self):
        try:
            client = Gio.SocketClient()
            conn = client.connect(Gio.UnixSocketAddress.new(str(paths.CORE_SOCK)), None)
        except GLib.Error as e:
            log('núcleo no disponible:', e.message)
            self.core_ok = False
            GLib.timeout_add_seconds(2, self.retry_core)
            return
        self.conn = conn
        self.out = conn.get_output_stream()
        self.inp = Gio.DataInputStream.new(conn.get_input_stream())
        self.core_ok = True
        self.core({'cmd': 'subscribe', 'role': 'ui', 'id': -1})
        self.core({'cmd': 'settings.get', 'id': -2})
        self.read()
        if self.page_ready:
            self.js('window.rory.core(true)')

    def retry_core(self):
        self.connect_core()
        return False

    def core(self, req):
        if not self.out:
            return False
        try:
            self.out.write_all((json.dumps(req, ensure_ascii=False) + '\n').encode(), None)
            return True
        except GLib.Error:
            return False

    def read(self):
        def got(stream, res):
            try:
                line, _ = stream.read_line_finish_utf8(res)
            except GLib.Error:
                line = None
            if line is None:
                log('conexión con el núcleo cerrada')
                self.out = None
                self.core_ok = False
                self.js('window.rory.core(false)')
                GLib.timeout_add_seconds(2, self.retry_core)
                return
            self.on_core(line)
            self.read()
        self.inp.read_line_async(GLib.PRIORITY_DEFAULT, None, got)

    def on_core(self, line):
        if os.environ.get('RORY_CHAT_DEBUG'):
            log('núcleo →', line[:160])
        try:
            msg = json.loads(line)
        except ValueError:
            return
        if 'ev' in msg:
            ev = msg['ev']
            if ev == 'ui.show':
                self.show()
            elif ev == 'ui.hide':
                self.hide()
            elif ev == 'msg.done' and self.debug_queue:
                GLib.timeout_add(2500, self.debug_next)
            elif ev == 'settings.updated':
                old = self.settings
                self.apply_settings(msg['settings']) if not (self.drag or self.resize) else None
                if old and old['chat'].get('close_after_s') != msg['settings']['chat'].get('close_after_s') and self.hide_timer:
                    pass
            self.js(f'window.rory.rx({json.dumps(msg, ensure_ascii=False)})')
            return
        rid = msg.get('id')
        if rid == -2 and msg.get('ok'):
            self.apply_settings(msg['result']['settings'])
            self.show()
            return
        if isinstance(rid, int) and rid > 0:
            self.js(f'window.rory.reply({rid}, {json.dumps(msg, ensure_ascii=False)})')


def _debug_next(self):
    """Solo diagnóstico: envía el siguiente texto de RORY_CHAT_DEBUG_SEND desde la propia interfaz."""
    if self.debug_queue:
        t = self.debug_queue.pop(0)
        log('prueba: enviando', repr(t[:60]))
        self.js(f'window.roryDebugSend({json.dumps(t, ensure_ascii=False)})')
        if t.startswith('!'):                 # acciones de interfaz: sin respuesta que esperar
            GLib.timeout_add(3000, self.debug_next)
    return False


Chat.debug_next = _debug_next


def main():
    signal.signal(signal.SIGTERM, lambda *_: GLib.idle_add(Gtk.main_quit))
    Chat(devtools='--devtools' in sys.argv)
    Gtk.main()


if __name__ == '__main__':
    main()
