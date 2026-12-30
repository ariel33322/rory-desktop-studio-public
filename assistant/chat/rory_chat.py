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
import re
import signal
import socket
import stat
import subprocess
import threading
import tempfile
import select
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
from core import attachments, paths  # noqa: E402

UI = HERE / 'ui'
ATT_DIR = paths.DATA / 'adjuntos'
INBOX = paths.RUNTIME / 'entrada'
ATT_PATH = re.compile(r'att/([0-9a-f]{64}(?:\.t)?\.(?:png|jpg|webp))')
ATT_MIME = {'png': 'image/png', 'jpg': 'image/jpeg', 'webp': 'image/webp'}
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
        self.above = False              # sobre un juego a pantalla completa, solo mientras se elige
        self.page_ready = False
        self.core_ok = False
        self.out = None
        self.pending_js = []
        self.import_id = -10
        self.import_wait = {}
        self.send_checks = {}
        self.text_only = set()          # (conv, destino): «Enviar solo el texto» ya elegido en esta sesión
        self.send_dialog = None
        self.drop_request = None
        self.import_cancel = None
        self.draft_size = 0
        self.draft_docs = 0
        self.file_drop = None
        self.chooser = None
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
        view.connect('drag-motion', self.file_drag_motion)
        view.connect('drag-leave', self.file_drag_leave)
        view.connect('drag-drop', self.file_drag_drop)
        view.connect('drag-data-received', self.file_drag_data)
        view.connect('key-press-event', self.on_paste_key)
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
        m = ATT_PATH.fullmatch(path)
        if m:                                   # imágenes adjuntas: solo nombres sha256 del almacén de adjuntos
            f = ATT_DIR / m.group(1)
            try:
                stream = Gio.File.new_for_path(str(f)).read(None)
                size = stream.query_info('standard::size', None).get_size()
            except GLib.Error:
                req.finish_error(GLib.Error.new_literal(GLib.quark_from_string('rory-chat'), 'no encontrado', 404))
                return
            req.finish(stream, size, ATT_MIME[m.group(1).rsplit('.', 1)[1]])
            return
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
        if not self.drag and not self.resize:
            self.geo['x'], self.geo['y'] = self.anchored_xy(c)
        GtkLayerShell.set_layer(self.win, GtkLayerShell.Layer.OVERLAY if self.above or c['layer'] == 'overlay' else GtkLayerShell.Layer.TOP)
        self.apply_geometry()

    def anchored_xy(self, c):
        """Posición según el anclaje: bajo la barra superior (centrado, izquierda o derecha) o libre (x, y)."""
        m, w = self.monitor, self.clamped_size()[0]
        anchor = c.get('anchor', 'free')
        if anchor == 'free':
            if c['x'] is None or c['y'] is None:
                return self.place('avatar', apply=False)
            return int(c['x']), int(c['y'])
        y = int(c.get('bar_height', 52)) + int(c.get('offset_y', 8))
        ox = int(c.get('offset_x', 0))
        x = {'top-left': 16 + ox, 'top-right': m['w'] - w - 16 - ox}.get(anchor, (m['w'] - w) // 2 + ox)
        return x, y

    def anchor_offsets(self):
        """Inverso de anchored_xy para la posición actual (tras arrastrar o redimensionar con anclaje)."""
        c, m, w = self.settings['chat'], self.monitor, self.geo['w']
        anchor = c.get('anchor', 'free')
        ox = {'top-left': self.geo['x'] - 16, 'top-right': m['w'] - w - 16 - self.geo['x']}.get(anchor, self.geo['x'] - (m['w'] - w) // 2)
        return {'offset_x': int(ox), 'offset_y': int(self.geo['y'] - int(c.get('bar_height', 52)))}

    def clamped_size(self):
        m = self.monitor
        return max(320, min(self.geo['w'], m['w'] - 16)), max(360, min(self.geo['h'], m['h'] - 16))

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
            self.save_geometry(free=True)
        return x, y

    def save_geometry(self, free=False):
        if self.save_timer:
            GLib.source_remove(self.save_timer)

        def go():
            self.save_timer = None
            ch = {'width': self.geo['w'], 'height': self.geo['h']}
            if free or self.settings['chat'].get('anchor', 'free') == 'free':
                ch.update(x=self.geo['x'], y=self.geo['y'], anchor='free')
            else:
                ch.update(self.anchor_offsets())     # conserva el anclaje bajo la barra
            self.core({'cmd': 'settings.set', 'changes': {'chat': ch}})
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
        GLib.timeout_add(240, self.restore_layer)
        if self.import_cancel is not None:
            self.import_cancel.set()
        self.js('window.rory.hide()')
        GLib.timeout_add(230, lambda: (self.win.hide(), False)[1])
        self.core({'cmd': 'ui.state', 'visible': False})
        after = (self.settings or {}).get('chat', {}).get('close_after_s', 60)
        if after:
            self.hide_timer = GLib.timeout_add_seconds(int(after), self.expire)

    def restore_layer(self):
        if not self.visible and self.settings:
            self.above = False
            over = self.settings['chat']['layer'] == 'overlay'
            GtkLayerShell.set_layer(self.win, GtkLayerShell.Layer.OVERLAY if over else GtkLayerShell.Layer.TOP)
        return False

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
            log('página →', msg.get('op') or msg.get('req', {}).get('cmd'))
        if t == 'core':
            req = msg['req']
            req['id'] = msg['id']
            if req.get('cmd') == 'attach.import':
                self.js(f"window.rory.reply({int(msg['id'])}, {{ok:false,error:'Selecciona los archivos en el explorador'}})")
                return
            if req.get('cmd') in ('chat.send', 'chat.regenerate'):
                self.check_image_send(req)
                return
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
        elif op in ('drag-start', 'resize-start') and self.settings and self.settings['chat'].get('locked'):
            pass                                    # posición bloqueada: ni mover ni redimensionar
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
        elif op == 'above':                          # elegir el juego con él a pantalla completa
            self.above = True
            GtkLayerShell.set_layer(self.win, GtkLayerShell.Layer.OVERLAY)
        elif op == 'normal-layer':
            self.above = False
            over = self.settings and self.settings['chat']['layer'] == 'overlay'
            GtkLayerShell.set_layer(self.win, GtkLayerShell.Layer.OVERLAY if over else GtkLayerShell.Layer.TOP)
        elif op == 'place':
            self.place(msg.get('where', 'avatar'))
        elif op == 'pick-images':
            self.pick_images()
        elif op == 'draft-size':
            self.draft_size = max(0, min(10, int(msg.get('count', 0))))
            self.draft_docs = max(0, min(10, int(msg.get('documents', 0))))
        elif op == 'cancel-attachment':
            if int(msg['id']) in self.import_wait and self.import_cancel is not None:
                self.import_cancel.set()
        elif op == 'copy':
            Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD).set_text(str(msg.get('text', '')), -1)
        elif op == 'open-url':
            url = str(msg.get('url', ''))
            if url.startswith(('https://', 'http://', 'mailto:')) and len(url) < 2000:
                try:
                    Gio.AppInfo.launch_default_for_uri(url, None)
                except GLib.Error as e:
                    log('no se pudo abrir el enlace')

    FILE_TARGET = 'text/uri-list'
    PASTE_TYPES = ('image/png', 'image/jpeg', 'image/webp', FILE_TARGET)
    URI_MAX = 64 * 1024
    INPUT_MAX = 50 * 1024 * 1024
    IMPORT_TIMEOUT = 170

    def file_drag_motion(self, view, context, _x, _y, stamp):
        if Gtk.drag_get_source_widget(context) is not None or not any(
                atom.name() == self.FILE_TARGET for atom in context.list_targets()):
            return False
        if self.file_drop != context:
            self.file_drop = context
            self.js('window.rory.dragImages(true)')
        allowed = context.get_actions() & Gdk.DragAction.COPY
        Gdk.drag_status(context, allowed, stamp)
        return True

    def file_drag_leave(self, _view, context, _stamp):
        if context == self.file_drop:
            self.js("window.rory.dragImages(false)")
            # GTK puede anunciar leave justo antes de drop.
            GLib.idle_add(self.clear_file_drag, context)

    def clear_file_drag(self, context):
        if self.file_drop == context:
            self.file_drop = None
        return False

    def file_drag_drop(self, view, context, x, y, stamp):
        if not self.file_drag_motion(view, context, x, y, stamp):
            return False
        self.file_drop = None
        self.js("window.rory.dragImages(false)")
        if not context.get_actions() & Gdk.DragAction.COPY:
            Gtk.drag_finish(context, False, False, stamp)
            return True
        self.drop_request = context, stamp
        GLib.timeout_add_seconds(5, self.expire_drop, context, stamp)
        view.drag_get_data(context, Gdk.Atom.intern(self.FILE_TARGET, False), stamp)
        return True

    def expire_drop(self, context, stamp):
        if self.drop_request == (context, stamp):
            self.drop_request = None
            Gtk.drag_finish(context, False, False, stamp)
        return False

    def file_drag_data(self, view, context, _x, _y, selection, _info, stamp):
        if self.drop_request is None or self.drop_request[0] != context or selection.get_target().name() != self.FILE_TARGET:
            return
        self.drop_request = None
        view.stop_emission_by_name('drag-data-received')
        size = selection.get_length()
        queued = self.queue_images(selection.get_uris() or [], uris=True) if 0 < size <= self.URI_MAX else False
        if not 0 < size <= self.URI_MAX:
            self.attach_notice('La lista de archivos está vacía o es demasiado grande')
        Gtk.drag_finish(context, queued, False, stamp)

    def pick_images(self):
        if self.chooser is not None:
            return
        chooser = Gtk.FileChooserNative.new('Seleccionar archivos', self.win, Gtk.FileChooserAction.OPEN,
                                            'Abrir', 'Cancelar')
        self.chooser = chooser
        chooser.set_local_only(True)
        chooser.set_select_multiple(True)
        images = Gtk.FileFilter()
        images.set_name('PNG, JPEG y WebP')
        for mime in self.PASTE_TYPES[:-1]:
            images.add_mime_type(mime)
        files = Gtk.FileFilter()
        files.set_name('Imágenes, vídeos, documentos y archivos de texto')
        files.add_pattern('*')
        chooser.add_filter(files)
        chooser.add_filter(images)

        def picked(dialog, response):
            if response == Gtk.ResponseType.ACCEPT:
                self.queue_images(dialog.get_uris(), uris=True)
            dialog.destroy()
            self.chooser = None

        chooser.connect('response', picked)
        chooser.show()

    def on_paste_key(self, _view, event):
        if (event.state & Gtk.accelerator_get_default_mod_mask()) == Gdk.ModifierType.CONTROL_MASK and (
                Gdk.keyval_to_lower(event.keyval) == Gdk.KEY_v):
            self.paste_image()
            return True
        return False

    def paste_image(self):
        self.queue_images([], clipboard=True)

    def attach_notice(self, message):
        self.js(f'window.rory.attachNotice({json.dumps(message)})')

    def queue_images(self, selected, *, uris=False, clipboard=False):
        if self.import_cancel is not None:
            self.attach_notice('Ya se están preparando archivos')
            return False
        cfg = (self.settings or {}).get('vision', {})
        docs = (self.settings or {}).get('documents', {})
        image_room = max(0, int(cfg.get('max_count', 6)) - self.draft_size)
        doc_room = max(0, int(docs.get('max_count', 6)) - self.draft_docs)
        room = image_room + doc_room
        if not room and not clipboard:
            self.attach_notice('Ya alcanzaste el máximo de archivos')
            return False
        cap = min(self.INPUT_MAX, max(int(cfg.get('max_file_mb', 20)),
                                      int(docs.get('max_file_mb', 20))) * 1024 * 1024)
        self.import_cancel = threading.Event()
        if not clipboard:
            self.js('window.rory.nativeBusy(true)')
        threading.Thread(target=self.import_images, args=(selected[:room + 1], room, cap, uris, clipboard,
                                                          self.import_cancel), daemon=True).start()
        return True

    def clipboard_bytes(self, args, limit, cancel, deadline, output):
        with subprocess.Popen(['wl-paste', '--no-newline', *args], stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL) as proc:
            try:
                return self.copy_limited(proc.stdout, output, limit, cancel, deadline, poll=True)
            finally:
                if proc.poll() is None:
                    proc.kill()

    @staticmethod
    def copy_limited(src, dst, limit, cancel, deadline, *, poll=False):
        total = 0
        while not cancel.is_set() and time.monotonic() < deadline:
            if poll and not select.select([src], [], [], 0.15)[0]:
                continue
            chunk = os.read(src.fileno(), min(128 * 1024, limit - total + 1))
            if not chunk:
                return total
            total += len(chunk)
            if total > limit:
                raise ValueError('El archivo o el lote supera el límite de tamaño')
            dst.write(chunk)
        raise ValueError('Lectura de adjuntos cancelada o agotada')

    @staticmethod
    def local_path(uri):
        if not uri.lower().startswith('file://'):
            raise ValueError('Selecciona un archivo local')
        path, host = GLib.filename_from_uri(uri)
        if host and host.lower() != 'localhost':
            raise ValueError('Selecciona un archivo local')
        return path

    @staticmethod
    def copy_local_file(filename, dest, limit, cancel, deadline):
        # O_PATH comprueba el inode sin activar dispositivos ni abrir un FIFO para lectura.
        fd = os.open(filename, os.O_PATH | os.O_NOFOLLOW)
        try:
            st = os.fstat(fd)
            if not stat.S_ISREG(st.st_mode) or not 0 < st.st_size <= limit:
                raise ValueError('El archivo está vacío, no es regular o supera el límite')
            with open(f'/proc/self/fd/{fd}', 'rb') as src:
                return Chat.copy_limited(src, dest, limit, cancel, deadline)
        finally:
            os.close(fd)

    def import_images(self, selected, room, cap, uris, clipboard, cancel):
        from io import BytesIO

        deadline = time.monotonic() + self.IMPORT_TIMEOUT
        try:
            mime = None
            if clipboard:
                types = BytesIO()
                try:
                    self.clipboard_bytes(['--list-types'], 8192, cancel, deadline, types)
                except OSError:
                    pass
                names = types.getvalue().decode(errors='replace').splitlines()
                mime = next((t for t in self.PASTE_TYPES if t in names), None)
                if mime is None:
                    GLib.idle_add(self.view.execute_editing_command, WebKit2.EDITING_COMMAND_PASTE)
                    return
                GLib.idle_add(self.js, 'window.rory.nativeBusy(true)')
                if mime == self.FILE_TARGET:
                    listing = BytesIO()
                    self.clipboard_bytes(['--type', mime], self.URI_MAX, cancel, deadline, listing)
                    selected = [line for line in listing.getvalue().decode().splitlines()
                                if line.strip() and not line.startswith('#')][:room + 1]
                    uris = True
                    mime = None
                else:
                    selected = ['imagen pegada.' + mime.split('/')[1].replace('jpeg', 'jpg')]
            if len(selected) > room:
                GLib.idle_add(self.attach_notice, f'Se permite adjuntar {room} archivo(s) más')
            remaining = self.INPUT_MAX
            for item in dict.fromkeys(selected[:room]):
                if cancel.is_set() or time.monotonic() >= deadline:
                    break
                path = None
                try:
                    filename = self.local_path(item) if uris else item
                    INBOX.mkdir(mode=0o700, parents=True, exist_ok=True)
                    with tempfile.NamedTemporaryFile(dir=INBOX, suffix='.bin', delete=False) as dest:
                        path = Path(dest.name)
                        limit = min(cap, remaining)
                        if mime:
                            count = self.clipboard_bytes(['--type', mime], limit, cancel, deadline, dest)
                        else:
                            count = self.copy_local_file(filename, dest, limit, cancel, deadline)
                    remaining -= count
                    done = threading.Event()
                    GLib.idle_add(self.submit_image, path, os.path.basename(filename), done, cancel)
                    path = None  # desde aquí el host GTK o el núcleo retira el temporal
                    while not done.wait(0.15):
                        if cancel.is_set() or time.monotonic() >= deadline:
                            return
                except (OSError, ValueError, GLib.Error):
                    GLib.idle_add(self.attach_notice, 'No se pudo leer un archivo local dentro de los límites')
                finally:
                    if path is not None:
                        path.unlink(missing_ok=True)
        except (OSError, ValueError):
            GLib.idle_add(self.attach_notice, 'No se pudo leer el portapapeles dentro de los límites')
        finally:
            GLib.idle_add(self.finish_import, cancel)

    def submit_image(self, path, name, done, cancel):
        if cancel.is_set():
            path.unlink(missing_ok=True)
            done.set()
            return False
        rid = self.import_id
        self.import_id -= 1
        self.js(f'window.rory.nativeItem({rid}, {json.dumps(name)})')
        if self.core({'cmd': 'attach.import', 'path': str(path), 'name': name, 'id': rid}):
            timeout_id = GLib.timeout_add_seconds(self.IMPORT_TIMEOUT, self.expire_image, rid)
            self.import_wait[rid] = (done, cancel, timeout_id)
        else:
            path.unlink(missing_ok=True)
            self.js(f"window.rory.nativeResult({rid}, {{error:'núcleo no disponible'}})")
            done.set()
        return False

    def expire_image(self, rid):
        entry = self.import_wait.pop(rid, None)
        if entry:
            done, cancel, _ = entry
            cancel.set()
            done.set()
            self.js(f"window.rory.nativeResult({rid}, {{error:'Se agotó el tiempo de importación'}})")
        return False

    def image_reply(self, rid, msg):
        entry = self.import_wait.pop(rid, None)
        lease = (msg.get('result') or {}).get('lease')
        if not entry:
            if lease:
                self.core({'cmd': 'attach.release', 'lease': lease})
            return
        done, cancel, timer = entry
        GLib.source_remove(timer)
        if cancel.is_set() and lease:
            self.core({'cmd': 'attach.release', 'lease': lease})
            msg = {'error': 'Importación cancelada'}
        done.set()
        self.js(f'window.rory.nativeResult({rid}, {json.dumps(msg)})')

    def finish_import(self, cancel):
        if self.import_cancel is cancel:
            self.import_cancel = None
            self.js('window.rory.nativeBusy(false)')
        return False

    def send_reply(self, req, error):
        self.js(f'window.rory.reply({req["id"]}, {json.dumps({"ok": False, "error": error})})')

    def check_image_send(self, req):
        req.pop('image_approvals', None)
        req.pop('image_remember', None)
        req.pop('document_approvals', None)
        req.pop('document_remember', None)
        if self.send_checks or self.send_dialog is not None:
            self.send_reply(req, 'Hay otro envío pendiente de autorización')
            return
        rid = self.import_id
        self.import_id -= 1
        check = {'cmd': 'vision.destinations', 'conv': req.get('conv'), 'text': req.get('text', ''),
                 'attached': bool(req.get('attachments')), 'regenerate': req['cmd'] == 'chat.regenerate', 'id': rid}
        if not self.core(check):
            self.send_reply(req, 'núcleo no disponible')
            return
        self.send_checks[rid] = (self.image_destinations_reply, req)
        GLib.timeout_add_seconds(10, self.expire_send_check, rid)

    def expire_send_check(self, rid):
        pending = self.send_checks.pop(rid, None)
        if pending:
            self.send_reply(pending[1], 'No se pudo comprobar el destino de los adjuntos')
        return False

    def image_destinations_reply(self, req, result):
        if not result.get('ok'):
            self.send_reply(req, result.get('error', 'No se pudo comprobar el destino de las imágenes'))
            return
        destinations = [d for d in result['result'] if d['external'] and d['allowed']]
        conv = req.get('conv')
        if destinations and destinations[0].get('reason') == 'history' and \
                all((conv, d['id']) in self.text_only for d in destinations):
            destinations = []                       # ya eligió «solo texto» en esta conversación (esta sesión)
        if not destinations:
            self.check_document_send(req)
            return
        history = destinations[0].get('reason') == 'history'
        n = destinations[0].get('history', 0)
        labels = '\n'.join('• ' + d['label'] for d in destinations)
        if history:
            title = 'Este mensaje reenviaría imágenes anteriores'
            body = (f'Tu mensaje es solo texto, pero para responder con contexto Rory reenviaría '
                    f'{n} imagen{"" if n == 1 else "es"} anterior{"" if n == 1 else "es"} de esta conversación a un destino '
                    'que todavía no autorizaste:\n\n' + labels +
                    '\n\n«Enviar solo el texto» manda el mensaje sin esas imágenes.')
        else:
            title = '¿Autorizar el envío de imágenes?'
            body = ('Las imágenes saldrán del equipo hacia este destino (si hay respaldo, también hacia el segundo):\n\n'
                    + labels + '\n\n«Permitir siempre» guarda la autorización para este proveedor, endpoint y modelo; '
                    'puedes revocarla en Ajustes → IA → Imágenes y visión.')
        dialog = Gtk.MessageDialog(transient_for=self.win, modal=True, message_type=Gtk.MessageType.QUESTION, text=title)
        dialog.format_secondary_text(body)
        dialog.add_button('Cancelar', Gtk.ResponseType.CANCEL)
        if history:
            dialog.add_button('Enviar solo el texto', 1)
        dialog.add_button('Permitir una vez', Gtk.ResponseType.ACCEPT)
        dialog.add_button('Permitir siempre', Gtk.ResponseType.YES)
        dialog.set_default_response(Gtk.ResponseType.CANCEL)
        self.send_dialog = dialog

        def answered(window, reply):
            window.destroy()
            self.send_dialog = None
            if reply in (Gtk.ResponseType.ACCEPT, Gtk.ResponseType.YES):
                req['image_approvals'] = [d['id'] for d in destinations]
                if reply == Gtk.ResponseType.YES:
                    req['image_remember'] = True
            elif reply == 1:
                self.text_only.update((conv, d['id']) for d in destinations)
            else:
                self.send_reply(req, 'Envío cancelado')
                return
            self.check_document_send(req)

        dialog.connect('response', answered)
        dialog.show()

    def check_document_send(self, req):
        if not req.get('conv') and not req.get('documents'):
            if not self.core(req):
                self.send_reply(req, 'núcleo no disponible')
            return
        rid = self.import_id
        self.import_id -= 1
        check = {'cmd': 'documents.destinations', 'id': rid, 'conv': req.get('conv'),
                 'documents': req.get('documents'), 'text': req.get('text', ''),
                 'regenerate': req['cmd'] == 'chat.regenerate'}
        if not self.core(check):
            self.send_reply(req, 'núcleo no disponible')
            return
        self.send_checks[rid] = (self.document_destinations_reply, req)
        GLib.timeout_add_seconds(self.IMPORT_TIMEOUT, self.expire_send_check, rid)

    def document_destinations_reply(self, req, result):
        if not result.get('ok'):
            self.send_reply(req, result.get('error', 'No se pudo comprobar el destino de los documentos'))
            return
        destinations = result['result']
        if not destinations:
            if not self.core(req):
                self.send_reply(req, 'núcleo no disponible')
            return
        approvals = [d['approval'] for d in destinations if d['approval']]
        if not approvals:
            summary = []
            for dest in destinations:
                names = ', '.join(d['name'] for d in dest['manifest'] if d['included'])
                summary.append(f"{dest['label']}: {names}")
            self.attach_notice('Permiso vigente · ' + ' | '.join(summary))
            if not self.core(req):
                self.send_reply(req, 'núcleo no disponible')
            return
        blocks = []
        for dest in destinations:
            items = []
            for doc in dest['manifest']:
                if doc['included']:
                    span = doc['first_ref']
                    if doc['last_ref'] != span:
                        span += ' → ' + doc['last_ref']
                    items.append(f"• {doc['name']} · {doc['included']}/{doc['total']} fragmentos ({span})")
            status = ' · local' if not dest['external'] else ' · permiso vigente' if dest['has_permission'] else ''
            volume = f"{dest['requests']} llamadas pendientes · ≈ {dest['tokens']:,} tokens de evidencia en total"
            blocks.append(f"{dest['label']}{status} · {volume}\n" + '\n'.join(items))
        has_new_permission = any(not d['has_permission'] for d in destinations if d['approval'])
        title = ('¿Confirmar el análisis por lotes?' if not has_new_permission
                 else '¿Autorizar el envío de contenido de documentos?')
        dialog = Gtk.MessageDialog(transient_for=self.win, modal=True, message_type=Gtk.MessageType.QUESTION, text=title)
        dialog.format_secondary_text('\n\n'.join(blocks) +
                                     '\n\nSe procesará texto extraído en los destinos indicados. '
                                     'La estimación no incluye la pregunta, la consolidación ni la respuesta. '
                                     'Si reintentas, se reutilizan las notas disponibles del mismo destino.')
        dialog.add_button('Cancelar', Gtk.ResponseType.CANCEL)
        dialog.add_button('Permitir una vez' if has_new_permission else 'Confirmar análisis', Gtk.ResponseType.ACCEPT)
        if has_new_permission:
            dialog.add_button('Permitir siempre', Gtk.ResponseType.YES)
        dialog.set_default_response(Gtk.ResponseType.CANCEL)
        self.send_dialog = dialog

        def answered(window, response):
            window.destroy()
            self.send_dialog = None
            if response not in (Gtk.ResponseType.ACCEPT, Gtk.ResponseType.YES):
                self.send_reply(req, 'Envío cancelado')
                return
            req['document_approvals'] = approvals
            req['document_remember'] = response == Gtk.ResponseType.YES
            if not self.core(req):
                self.send_reply(req, 'núcleo no disponible')

        dialog.connect('response', answered)
        dialog.show()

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
                for rid in tuple(self.import_wait):
                    self.image_reply(rid, {'error': 'núcleo desconectado'})
                self.js('window.rory.core(false)')
                GLib.timeout_add_seconds(2, self.retry_core)
                return
            self.on_core(line)
            self.read()
        self.inp.read_line_async(GLib.PRIORITY_DEFAULT, None, got)

    def on_core(self, line):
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
            elif ev == 'ui.attach':
                self.queue_images(msg.get('paths') or [], uris=False)
                return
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
        if rid in self.send_checks:
            callback, request = self.send_checks.pop(rid)
            callback(request, msg)
            return
        if isinstance(rid, int) and rid <= -10 and (rid in self.import_wait or 'lease' in (msg.get('result') or {})):
            self.image_reply(rid, msg)
            return
        if isinstance(rid, int) and rid > 0:
            self.js(f'window.rory.reply({rid}, {json.dumps(msg, ensure_ascii=False)})')


def _debug_next(self):
    """Solo diagnóstico: envía el siguiente texto de RORY_CHAT_DEBUG_SEND desde la propia interfaz."""
    if self.debug_queue:
        t = self.debug_queue.pop(0)
        log('prueba: enviando', repr(t[:60]))
        if t.startswith('!drop:'):
            self.queue_images(t[6:].split(','))
            GLib.timeout_add(3000, self.debug_next)
            return False
        elif t == '!paste':
            self.paste_image()
            GLib.timeout_add(3000, self.debug_next)
            return False
        elif t.startswith('!shot:'):          # captura de la ventana del chat (grim)
            m = self.monitor
            os.system(f"grim -g '{m['x'] + self.geo['x']},{m['y'] + self.geo['y']} {self.geo['w']}x{self.geo['h']}' '{t[6:]}'")
            GLib.timeout_add(500, self.debug_next)
            return False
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
