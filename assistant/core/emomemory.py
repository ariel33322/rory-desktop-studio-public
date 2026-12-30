"""Memoria emocional de Rory (fase 6.2-E). Local, determinista y pequeña: sin IA, sin red, sin textos del usuario.

Lee el registro de acontecimientos del sistema emocional (core/emotion.py) y guarda solo las experiencias
significativas como datos estructurados (tipo, valencia, intensidad, veces, fechas y la causa que redacta el propio
sistema). Nunca guarda mensajes, imágenes ni nada de la conversación.

Qué aporta, sin duplicar lo que ya hace el sistema emocional (recuperación, resentimiento, disculpas, ausencias):
  · familiaridad: crece despacio con los días de trato (no con la cantidad de mensajes) y casi no baja;
  · confianza a largo plazo: desplaza el equilibrio de la variable «confianza» (−12…+20) según la familiaridad y el
    saldo de experiencias positivas y negativas que siguen siendo relevantes. Más confianza = el enfado se recupera
    antes (regla ya existente). Se mueve con una constante de un día: nada cambia de golpe;
  · relevancia que decae (vida media configurable): lo antiguo pesa cada vez menos y acaba olvidándose.
Recordar no es revivir: los recuerdos NO suben el enfado ni la frustración; solo matizan la confianza. El
resentimiento de corto plazo sigue siendo el del sistema emocional (y se pasa solo, con o sin disculpa).
"""
import json
import math
import os
import time

from . import emotion

SCHEMA = 'rory-emotional-memory/1'
MAX_ITEMS = 300
DAY = 86400.0
DEFAULTS = {'enabled': True, 'recovery': 1.0, 'positive': 1.0, 'negative': 1.0, 'duration_days': 30, 'trust_rate': 1.0}
# acontecimiento del sistema emocional → (valencia, intensidad, etiqueta del recuerdo)
SIGNIFICANT = {
    'conversacion_abandonada': (-1, 0.6, 'Dejó una conversación a medias'),
    'cierre_sin_despedida': (-1, 0.4, 'Cerró el chat sin despedirse'),
    'interrumpida': (-1, 0.25, 'Cortó una respuesta a medias'),
    'insistencia': (-1, 0.2, 'Clics insistentes (saturación)'),
    'disculpa': (1, 0.4, 'Se disculpó o se explicó'),
    'fin_resentimiento': (1, 0.45, 'Reconciliación: se le pasó el enojo'),
    'juego': (1, 0.2, 'Jugó con ella'),
    'interaccion': (1, 0.1, 'Le hizo caso con un clic'),
    'respuesta_fallida': (0, 0.15, 'Falló el proveedor de IA (no es culpa de nadie)'),
}
VALENCE = {1: 'positiva', -1: 'negativa', 0: 'neutral'}


def clamp(x, lo, hi):
    return lo if x < lo else hi if x > hi else x


def day_key(t):
    return time.strftime('%Y-%m-%d', time.localtime(t))


class EmotionalMemory:
    def __init__(self, path=None, cfg=None, clock=time.time):
        self.path, self.clock = path, clock
        self.cfg = dict(DEFAULTS, **(cfg or {}))
        self.pride = 1.0                # orgullo (rasgo de 6.2-B): cuánto pesan las experiencias negativas
        self.recovered = None           # E1: aviso si el archivo llegó dañado y se reparó al cargar
        self.reset(save=False)
        if path:
            self.load()

    def reset(self, save=True):
        """Solo la memoria emocional: no toca el estado emocional, conversaciones, memoria general ni ajustes."""
        self.items = []
        self.familiarity = 0.0
        self.contact_days = 0
        self.last_day = None
        self.last_contact = None
        self.bias = 0.0                 # desplazamiento actual del equilibrio de la confianza
        self.seen = round(self.clock(), 1) - 0.1   # registro emocional ya leído hasta aquí (las horas del registro van redondeadas)
        self.seen_n = 0                 # cuántos acontecimientos de ese mismo instante ya se leyeron
        self.last_update = self.clock()
        self.next_id = 1
        self.dirty = True
        if save:
            self.save()

    # ── lectura del sistema emocional ───────────────────────────────────
    def ingest(self, em):
        """Lee los acontecimientos nuevos del registro emocional. Con la memoria desactivada, no recuerda nada."""
        evs = [e for e in em.log if e.get('kind') == 'event' and not e.get('copia') and e['t'] >= self.seen]
        same = [e for e in evs if e['t'] == self.seen]
        new = same[self.seen_n:] + [e for e in evs if e['t'] > self.seen]   # varios en el mismo instante: ninguno se pierde
        if not new:
            return
        self.seen = max(e['t'] for e in new)
        self.seen_n = sum(1 for e in evs if e['t'] == self.seen)
        if not self.cfg['enabled']:
            return
        for e in new:
            if e.get('paused') or e['name'] in ('inactividad',):
                continue
            t, name = e['t'], e['name']
            if name == 'mensaje':
                if self.last_contact is not None and t - self.last_contact >= DAY:
                    d = (t - self.last_contact) / DAY
                    self.remember('ausencia', 0, 0.1, f'Ausencia de {d:.0f} día{"s" if d >= 1.5 else ""} (no es rechazo)', t)
                    self.remember('regreso', 1, min(0.35, 0.15 + 0.05 * d), 'Volvió después de unos días', t)
                self.last_contact = t
                k = day_key(t)
                if k != self.last_day:              # un día más de trato: la familiaridad crece por días, no por mensajes
                    self.last_day = k
                    self.contact_days += 1
                    self.familiarity += (100 - self.familiarity) * 0.025 * self.cfg['trust_rate']
                    self.dirty = True
            elif name == 'despedida' and em.engaged >= 6 and em.predominant not in ('irritada', 'enfadada'):
                self.remember('conversacion_agradable', 1, 0.3, 'Una buena conversación, con despedida', t)
            elif name in SIGNIFICANT:
                v, i, label = SIGNIFICANT[name]
                self.remember(name, v, i, label, t, cause=e.get('cause'))

    def remember(self, kind, valence, intensity, label, t, cause=None):
        """Un recuerdo estructurado. El mismo tipo el mismo día se fusiona (veces + 1): sin duplicados."""
        k = day_key(t)
        for it in self.items:
            if it['kind'] == kind and day_key(it['t']) == k:
                it['count'] += 1
                it['last'] = t
                it['intensity'] = round(min(1.0, max(it['intensity'], intensity) + 0.03), 3)
                self.dirty = True
                return it
        it = {'id': self.next_id, 't': round(t, 1), 'last': round(t, 1), 'kind': kind, 'label': label,
              'valence': valence, 'intensity': round(intensity, 3), 'count': 1}
        if cause and cause != label and len(cause) <= 160:
            it['cause'] = cause
        self.next_id += 1
        self.items.append(it)
        self.prune(t)
        self.dirty = True
        return it

    def relevance(self, it, now=None):
        now = self.clock() if now is None else now
        age = max(0.0, now - it['last']) / DAY
        return min(1.0, it['intensity'] * (1 + 0.15 * math.log(it['count'])) * 0.5 ** (age / self.cfg['duration_days']))

    def prune(self, now=None):
        now = self.clock() if now is None else now
        keep = [it for it in self.items if self.relevance(it, now) >= 0.02]
        keep.sort(key=lambda it: -self.relevance(it, now))
        self.items = sorted(keep[:MAX_ITEMS], key=lambda it: it['t'])

    def delete(self, item_id):
        n = len(self.items)
        self.items = [it for it in self.items if it['id'] != item_id]
        self.dirty = True
        return n - len(self.items)

    # ── efecto: confianza a largo plazo ─────────────────────────────────
    def balance(self, now=None):
        pos = sum(self.relevance(it, now) for it in self.items if it['valence'] > 0) * self.cfg['positive']
        neg = sum(self.relevance(it, now) for it in self.items if it['valence'] < 0) * self.cfg['negative'] * self.pride
        return pos, neg

    def target_bias(self, now=None):
        if not self.cfg['enabled']:
            return 0.0
        pos, neg = self.balance(now)
        return clamp(0.15 * self.familiarity + 10 * math.tanh((pos - neg) / 2), -12.0, 20.0)

    def update(self, em, now=None):
        """Lee lo nuevo, olvida lo irrelevante y acerca el desplazamiento de la confianza a su objetivo (≈1 día)."""
        now = self.clock() if now is None else now
        self.ingest(em)
        dt = max(0.0, now - self.last_update)
        self.last_update = now
        if self.last_contact is not None and now - self.last_contact > 30 * DAY and dt:
            self.familiarity *= 0.5 ** (dt / (180 * DAY))      # tras un mes sin trato, se diluye muy despacio
        target = self.target_bias(now)
        k = 1 - math.exp(-dt * max(0.1, self.cfg['trust_rate']) / DAY)
        nb = self.bias + (target - self.bias) * k
        if abs(nb - self.bias) > 1e-4:
            self.dirty = True
        self.bias = nb
        em.bias = {'confianza': round(self.bias, 3)}
        if dt > 3600:
            self.prune(now)

    # ── lectura para el modelo, el panel y el indicador ─────────────────
    def level(self):
        f = self.familiarity
        return 'nueva' if f < 10 else 'conocida' if f < 35 else 'cercana' if f < 65 else 'íntima'

    def context_line(self):
        """Media línea (≈15 tokens) para el modelo, solo si aporta. Sin acontecimientos concretos: nada de reproches."""
        if not self.cfg['enabled']:
            return None
        parts = []
        if self.familiarity >= 35:
            parts.append('Ya conoces bien al usuario' if self.familiarity < 65 else 'Tienes mucha confianza con el usuario')
        elif self.familiarity >= 10:
            parts.append('Empiezas a conocer al usuario')
        if self.bias <= -4:
            parts.append('te ha fallado alguna vez: algo de reserva, sin reprochárselo')
        return ('; '.join(parts) + '.') if parts else None

    def snapshot(self, now=None, items=True):
        now = self.clock() if now is None else now
        pos, neg = self.balance(now)
        out = {'enabled': self.cfg['enabled'], 'familiarity': round(self.familiarity, 1), 'level': self.level(),
               'contact_days': self.contact_days, 'trust_bias': round(self.bias, 1), 'trust_target': round(self.target_bias(now), 1),
               'positive': round(pos, 2), 'negative': round(neg, 2), 'count': len(self.items), 'cfg': dict(self.cfg)}
        if items:
            out['items'] = [dict(it, relevance=round(self.relevance(it, now), 3), valence_label=VALENCE[it['valence']])
                            for it in reversed(self.items)]
        return out

    # ── persistencia ────────────────────────────────────────────────────
    def save(self):
        if not self.path:
            return
        data = {'schema': SCHEMA, 'items': self.items, 'familiarity': self.familiarity, 'contact_days': self.contact_days,
                'last_day': self.last_day, 'last_contact': self.last_contact, 'bias': self.bias, 'seen': self.seen, 'seen_n': self.seen_n,
                'last_update': self.last_update, 'next_id': self.next_id}
        tmp = self.path.with_suffix('.tmp')
        tmp.write_text(json.dumps(data, ensure_ascii=False))
        os.chmod(tmp, 0o600)
        os.replace(tmp, self.path)
        self.dirty = False

    def load(self):
        """Carga validada (E1): raíz, esquema, tipos, números finitos y rangos. Un archivo ilegible o con datos fuera de
        forma nunca impide arrancar: se guarda una copia `.defectuoso-<fecha>` para diagnóstico, se conservan los
        recuerdos válidos y el resto toma valores seguros. Devuelve True si el archivo se leyó sin reparaciones."""
        try:
            raw = self.path.read_text()
        except OSError:
            return False
        try:
            d = json.loads(raw)
        except ValueError:
            d = None
        fixes = []
        if not isinstance(d, dict) or d.get('schema') != SCHEMA:
            self._quarantine(raw, 'raíz o esquema inválido')
            return False
        now = self.clock()

        def num(key, lo, hi, default, cast=float):
            v = d.get(key, default)
            try:
                v = cast(v)
            except (TypeError, ValueError, OverflowError):
                fixes.append(key)
                return default
            if isinstance(v, float) and not math.isfinite(v):
                fixes.append(key)
                return default
            if not lo <= v <= hi:
                fixes.append(key)
                return clamp(v, lo, hi)
            return v
        items = d.get('items', [])
        if not isinstance(items, list):
            fixes.append('items')
            items = []
        good = [it for it in (self._valid_item(x) for x in items) if it]
        if len(good) != len(items):
            fixes.append(f'{len(items) - len(good)} recuerdo(s) inválido(s)')
        ids = set()
        self.items = []
        for it in good[-MAX_ITEMS:]:
            if it['id'] not in ids:
                ids.add(it['id'])
                self.items.append(it)
        self.familiarity = num('familiarity', 0, 100, 0.0)
        self.contact_days = num('contact_days', 0, 10 ** 6, 0, int)
        ld = d.get('last_day')
        self.last_day = ld if isinstance(ld, str) and len(ld) == 10 else None
        lc = d.get('last_contact')
        self.last_contact = lc if isinstance(lc, (int, float)) and not isinstance(lc, bool) and math.isfinite(lc) else None
        self.bias = num('bias', -12, 20, 0.0)
        self.seen = num('seen', 0, now + DAY, now)
        self.seen_n = num('seen_n', 0, 10 ** 6, 0, int)
        self.last_update = min(num('last_update', 0, now + DAY, now), now)
        self.next_id = max(num('next_id', 1, 10 ** 9, len(self.items) + 1, int), max(ids, default=0) + 1)
        if fixes:
            self._quarantine(raw, ', '.join(fixes))
        self.dirty = bool(fixes)
        return not fixes

    @staticmethod
    def _valid_item(it):
        """Un recuerdo con forma, tipos y rangos correctos, o None (se descarta solo ese)."""
        if not isinstance(it, dict):
            return None
        try:
            iid, t, last = it['id'], float(it['t']), float(it['last'])
            kind, val, inten, count = it['kind'], it['valence'], float(it['intensity']), it['count']
        except (KeyError, TypeError, ValueError):
            return None
        if (not isinstance(iid, int) or isinstance(iid, bool) or iid < 1 or not isinstance(kind, str) or not 0 < len(kind) <= 60
                or val not in VALENCE or isinstance(val, bool) or not isinstance(count, int) or isinstance(count, bool) or count < 1
                or not all(math.isfinite(x) for x in (t, last, inten)) or not 0 <= inten <= 1 or t <= 0 or last < t):
            return None
        out = {'id': iid, 't': t, 'last': last, 'kind': kind, 'label': str(it.get('label') or kind)[:120], 'valence': val,
               'intensity': inten, 'count': count}
        if isinstance(it.get('cause'), str) and len(it['cause']) <= 160:
            out['cause'] = it['cause']
        return out

    def _quarantine(self, raw, why):
        """Copia privada del archivo tal como estaba, para diagnóstico (nunca se borra en silencio)."""
        self.recovered = f'memoria emocional reparada al cargar: {why}'
        try:
            bad = self.path.with_name(self.path.name + '.defectuoso-' + time.strftime('%Y%m%d-%H%M%S'))
            bad.write_text(raw)
            os.chmod(bad, 0o600)
        except OSError:
            pass

    def sandbox(self, clock, shift=0.0):
        """Copia para el simulador: reloj propio, sin archivo. Lo que pase en ella no toca la real."""
        sb = EmotionalMemory(cfg=self.cfg, clock=clock)
        sb.items = [dict(it, t=it['t'] + shift, last=it['last'] + shift) for it in self.items]
        sb.familiarity, sb.contact_days, sb.last_day, sb.bias, sb.next_id = (self.familiarity, self.contact_days, self.last_day,
                                                                            self.bias, self.next_id)
        sb.last_contact = None if self.last_contact is None else self.last_contact + shift
        sb.seen = sb.last_update = clock()
        sb.seen_n = 0
        return sb


assert set(SIGNIFICANT) <= set(emotion.EVENTS)
