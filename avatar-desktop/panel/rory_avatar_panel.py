#!/usr/bin/env python3
"""Panel de pruebas del avatar de escritorio (herramienta TEMPORAL de desarrollo).

Ventana GTK normal que solo habla con el host por el socket IPC, igual que lo haría cualquier otro programa.
Uso: rory-avatar panel
"""
import json, os, socket
from pathlib import Path
import gi
gi.require_version('Gtk', '3.0')
from gi.repository import Gtk, GLib  # noqa: E402

SOCK = Path(os.environ.get('XDG_RUNTIME_DIR', f'/run/user/{os.getuid()}')) / 'rory-avatar' / 'control.sock'


def ipc(obj, timeout=10):
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(timeout)
            s.connect(str(SOCK))
            s.sendall((json.dumps(obj) + '\n').encode())
            buf = b''
            while not buf.endswith(b'\n'):
                c = s.recv(65536)
                if not c:
                    break
                buf += c
        return json.loads(buf)
    except (OSError, ValueError) as e:
        return {'ok': False, 'error': f'sin conexión con el host ({e})'}


class Panel(Gtk.Window):
    def __init__(self):
        super().__init__(title='Rory · panel de pruebas')
        self.set_default_size(440, 760)
        self.set_border_width(10)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        sc = Gtk.ScrolledWindow()
        sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sc.add(box)
        self.add(sc)
        self.result = Gtk.Label(xalign=0, wrap=True, selectable=True)

        def section(title):
            f = Gtk.Frame(label=title)
            b = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6, margin=6)
            f.add(b)
            box.pack_start(f, False, False, 0)
            return b

        def buttons(parent, items, per_row=3):
            grid = Gtk.Grid(column_spacing=4, row_spacing=4, column_homogeneous=True)
            for i, (label, req) in enumerate(items):
                b = Gtk.Button(label=label)
                b.connect('clicked', lambda _b, r=req: self.send(r))
                grid.attach(b, i % per_row, i // per_row, 1, 1)
            parent.pack_start(grid, False, False, 0)

        s = section('Presencia')
        buttons(s, [('Mostrar', {'cmd': 'show'}), ('Ocultar', {'cmd': 'hide'}), ('Despedirse', {'cmd': 'goodbye'}),
                    ('Interactivo', {'cmd': 'set-mode', 'mode': 'interactive'}), ('Paso de clics', {'cmd': 'set-mode', 'mode': 'passthrough'}),
                    ('Liberar recursos', {'cmd': 'sleep'})])
        s = section('Acciones')
        cat = ipc({'cmd': 'catalog'}).get('result', {})
        acts = cat.get('actions') or ['idle', 'greet', 'listen', 'think', 'talk', 'annoyed', 'goodbye']
        buttons(s, [(a, {'cmd': 'action', 'name': a}) for a in acts if a != 'goodbye'])
        self.anim = Gtk.ComboBoxText()
        for a in cat.get('animations', []):
            self.anim.append_text(a)
        self.anim.set_active(0)
        row = Gtk.Box(spacing=4)
        row.pack_start(self.anim, True, True, 0)
        b = Gtk.Button(label='Reproducir')
        b.connect('clicked', lambda *_: self.send({'cmd': 'play-animation', 'name': self.anim.get_active_text()}))
        row.pack_start(b, False, False, 0)
        s.pack_start(row, False, False, 0)

        s = section('Expresión')
        self.expr = Gtk.ComboBoxText()
        for e in ['neutral'] + [e for e in cat.get('expressions', []) if not e.startswith(('look', 'blink', 'aa', 'ih', 'ou', 'ee', 'oh'))]:
            self.expr.append_text(e)
        self.expr.set_active(0)
        self.weight = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 1, 0.05)
        self.weight.set_value(0.8)
        b = Gtk.Button(label='Aplicar')
        b.connect('clicked', lambda *_: self.send({'cmd': 'set-expression', 'name': self.expr.get_active_text(), 'weight': self.weight.get_value()}))
        for w in (self.expr, self.weight, b):
            s.pack_start(w, False, False, 0)

        s = section('Posición y escala')
        buttons(s, [('↙ Inf. izq.', {'cmd': 'set-position', 'corner': 'bottom-left'}), ('↘ Inf. der.', {'cmd': 'set-position', 'corner': 'bottom-right'}),
                    ('↗ Sup. der.', {'cmd': 'set-position', 'corner': 'top-right'})])
        grid = Gtk.Grid(column_spacing=4, row_spacing=4, column_homogeneous=True)
        for i, (lab, dx, dy) in enumerate([('←', -40, 0), ('↑', 0, -40), ('↓', 0, 40), ('→', 40, 0)]):
            b = Gtk.Button(label=lab)
            b.connect('clicked', lambda _b, dx=dx, dy=dy: self.nudge(dx, dy))
            grid.attach(b, i, 0, 1, 1)
        s.pack_start(grid, False, False, 0)
        self.scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0.35, 2.0, 0.05)
        self.scale.set_value(1.0)
        self.scale.connect('button-release-event', lambda *_: self.send({'cmd': 'set-scale', 'scale': self.scale.get_value()}) or False)
        s.pack_start(Gtk.Label(label='Escala (suelta el control para aplicar)', xalign=0), False, False, 0)
        s.pack_start(self.scale, False, False, 0)
        buttons(s, [('Capa: encima', {'cmd': 'set-layer', 'layer': 'top'}), ('Capa: escritorio', {'cmd': 'set-layer', 'layer': 'bottom'}),
                    ('Capa: superpuesta', {'cmd': 'set-layer', 'layer': 'overlay'})])

        s = section('Física y render')
        self.phys = Gtk.CheckButton(label='Física secundaria')
        self.phys.set_active(True)
        self.phys.connect('toggled', lambda c: self.send({'cmd': 'set-physics', 'enabled': c.get_active()}))
        self.follow = Gtk.CheckButton(label='Mirar al cursor')
        self.follow.set_active(True)
        self.follow.connect('toggled', lambda c: self.send({'cmd': 'set-follow-cursor', 'enabled': c.get_active()}))
        for w in (self.phys, self.follow):
            s.pack_start(w, False, False, 0)
        buttons(s, [('30 FPS', {'cmd': 'set-fps', 'fps': 30}), ('60 FPS', {'cmd': 'set-fps', 'fps': 60}), ('Reiniciar física', {'cmd': 'reset-physics'})])

        s = section('Estado y métricas (cada segundo)')
        self.metrics = Gtk.Label(xalign=0, selectable=True)
        self.metrics.set_line_wrap(True)
        s.pack_start(self.metrics, False, False, 0)
        box.pack_start(Gtk.Label(label='Última respuesta:', xalign=0), False, False, 0)
        box.pack_start(self.result, False, False, 0)
        self.prev = None
        GLib.timeout_add(1000, self.refresh)
        self.refresh()

    def send(self, req):
        r = ipc(req)
        self.result.set_text(json.dumps(r, ensure_ascii=False)[:400])

    def nudge(self, dx, dy):
        st = ipc({'cmd': 'status'}).get('result', {}).get('position', {})
        if st.get('x') is not None:
            self.send({'cmd': 'set-position', 'x': st['x'] + dx, 'y': st['y'] + dy})

    def refresh(self):
        r = ipc({'cmd': 'status'}, 3)
        if not r.get('ok'):
            self.metrics.set_text(r.get('error', '?'))
            return True
        st = r['result']
        procs = st.get('processes', [])
        cpu = sum(p['cpu_s'] for p in procs)
        rss = sum(p['rss_mb'] for p in procs)
        now = GLib.get_monotonic_time() / 1e6
        pct = None
        if self.prev:
            pct = 100 * (cpu - self.prev[0]) / max(1e-3, now - self.prev[1])
        self.prev = (cpu, now)
        m = st.get('metrics') or {}
        pos = st.get('position', {})
        lines = [
            f"Visible: {st.get('visible')} · durmiendo: {st.get('sleeping')} · modo: {st.get('mode')} · capa: {st.get('layer')}",
            f"Acción: {st.get('action')} · clip: {st.get('clip')} · física: {st.get('physics')}",
            f"Posición: {pos.get('x')},{pos.get('y')} · {pos.get('width')}×{pos.get('height')} px · escala {st.get('scale')}",
            f"Render: {m.get('fps', '—')} FPS · {m.get('frameMs', '—')} ms/cuadro · JS {m.get('jsMs', '—')} ms · {m.get('triangles', '—')} tri",
            f"CPU (host + WebKit): {pct:.1f} % de un núcleo" if pct is not None else 'CPU: midiendo…',
            f"RAM (RSS): {rss:.0f} MB en {len(procs)} procesos",
        ]
        self.metrics.set_text('\n'.join(lines))
        return True


if __name__ == '__main__':
    w = Panel()
    w.connect('destroy', Gtk.main_quit)
    w.show_all()
    Gtk.main()
