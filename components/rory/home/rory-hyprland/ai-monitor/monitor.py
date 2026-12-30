#!/usr/bin/python3 -I
"""Rory AI Monitor: shared local reader (v2).

Quotas are kept per provider (quotas.json, persistent), so closing a Claude Code or Codex session (Ctrl+C) never
removes the indicator: the last valid reading stays, with its date, marked out of date. No credentials, no model
requests, no undocumented endpoints. Settings are independent of wallpapers and visual profiles.
"""
import copy
import datetime as dt
import fcntl
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from adapters import ADAPTERS, Claude, hook, plan_event, ident, number, label  # noqa: E402
import quotas as Q  # noqa: E402

HOME = Path.home()


def folder(key, default):
    return Path(os.getenv(key) or HOME / default) / "rory-ai-monitor"


CONFIG = folder("XDG_CONFIG_HOME", ".config") / "settings.json"
STORAGE = folder("XDG_STATE_HOME", ".local/state")
RUNTIME = Path(os.environ["RORY_AI_RUNTIME"]) if os.getenv("RORY_AI_RUNTIME") else folder("XDG_RUNTIME_DIR", ".cache")   # pruebas aisladas
CACHE = RUNTIME / "monitor.json"
SCRIPT = Path(__file__).resolve()

# Alert kinds. The first group is per provider (alerts.<provider>.<kind>); the rest are the earlier session alerts.
ALERTS = {"threshold": "Umbral de consumo alcanzado", "near": "Cuota próxima a agotarse", "empty": "Cuota agotada",
          "reset": "Cuota restablecida", "lost": "Conexión perdida", "back": "Conexión recuperada",
          "context": "Contexto próximo al límite", "done": "Tarea terminada", "approval": "Autorización pendiente",
          "error": "Error de sesión", "renew": "Renovación de suscripción"}
PROVIDER_ALERTS = ("threshold", "near", "empty", "reset", "lost", "back")
NAMES = {p: v["name"] for p, v in Q.PROVIDERS.items()}

LOOK = dict(
    style="bars",            # bars | ring | icon  (classic styles of v1 remain available: see STYLES)
    orientation="vertical",  # vertical bars (side by side) | horizontal (stacked)
    iconSize=16, barThickness=4, barLength=16, gap=2, spacing=6, radius=2,
    colorMode="usage",       # usage (colour by consumption) | fixed | gradient
    color="#75dfce", color2="#a69bff", claudeColor="#f6b188", codexColor="#75dfce", antigravityColor="#87bcff", perProvider=True,
    low="#8fd18b", mid="#f0b56e", high="#ff5b6e", midAt=75, highAt=90,
    track="#ffffff", trackOpacity=0.18, opacity=1.0,
    outline=False, outlineColor="#000000", outlineWidth=1.0,
    neon=False, neonColor="", neonSize=6,
    staleOpacity=0.45,
    showSession=True, showWeek=True, showModels=False, showIcon=True,
    claudeIcon="", codexIcon="", antigravityIcon="",            # own icon: absolute path to an SVG/PNG/WebP image ("" = built-in)
    # panel (clic en el indicador)
    panelLayout="side",                      # side (tarjetas una al lado de otra) | stack (una encima de otra)
    panelColors="theme",                     # theme (tema activo de Rory) | custom
    panelCard="#1b1015", panelText="#f4e8eb", panelAccent="#e32b4a",
    claudeAccent="#e0896a", codexAccent="#8f9cff", antigravityAccent="#87bcff", panelBar=7,
)
STYLES = ("bars", "ring", "week", "count", "timer", "weekTimer", "bar", "progress", "icon", "context")


def alert_defaults():
    return dict(threshold=False, levels=[50, 75, 90, 100], near=False, nearAt=90, empty=False, reset=False, lost=False, back=False)


DEFAULTS = dict(enabled=False, claude=True, codex=True, antigravity=False, antigravityInterval=300, gemini=False, ollama=False, history=False, show=False, animate=False,
                display="both", style="bars", size=19, color=0, interval=30, stale=15,
                codexQuery=True, codexQueryInterval=300, look=copy.deepcopy(LOOK),
                alerts={p: alert_defaults() for p in Q.PROVIDERS})
for p in Q.PROVIDERS:
    DEFAULTS[p + "Renew"] = ""
for key in ALERTS:
    DEFAULTS[key + "On"] = False
    DEFAULTS[key + "Tone"] = 0
    DEFAULTS[key + "Color"] = 0
    DEFAULTS[key + "Seconds"] = 6
for k in ("sessionLimit", "weekLimit", "contextLimit"):
    DEFAULTS[k] = 85

COLOR = re.compile(r"^#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$")
RANGES = {"size": (14, 28), "interval": (5, 600), "stale": (1, 1440), "codexQueryInterval": (60, 3600), "antigravityInterval": (60, 3600)}
LOOK_RANGES = dict(iconSize=(10, 32), barThickness=(1, 12), barLength=(4, 48), gap=(0, 12), spacing=(0, 24), radius=(0, 12),
                   midAt=(1, 100), highAt=(1, 100), trackOpacity=(0, 1), opacity=(0.1, 1), outlineWidth=(0.5, 4),
                   neonSize=(1, 24), staleOpacity=(0.1, 1), panelBar=(3, 14))
LOOK_CHOICES = dict(style=STYLES, orientation=("vertical", "horizontal"), colorMode=("usage", "fixed", "gradient"),
                    panelLayout=("side", "stack"), panelColors=("theme", "custom"))


def read(path, default):
    try:
        if not path.is_file() or path.is_symlink() or path.stat().st_size > 4_000_000:
            return default
        return json.loads(path.read_bytes())
    except (OSError, ValueError):
        return default


def write(path, data):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(data, f, allow_nan=False, separators=(",", ":"))
        os.replace(tmp, path)
    finally:
        Path(tmp).unlink(missing_ok=True)


def icon_path(v):
    if v == "":
        return v
    p = Path(v)
    if not p.is_absolute() or p.suffix.lower() not in (".svg", ".png", ".webp", ".jpg", ".jpeg") or len(v) > 512:
        raise ValueError("icon")
    return str(p)


def validate_look(v):
    if not isinstance(v, dict):
        raise ValueError("look")
    out = copy.deepcopy(LOOK)
    for k, x in v.items():
        if k not in LOOK:
            continue                                   # unknown keys from a newer version are dropped, not fatal
        d = LOOK[k]
        if isinstance(d, bool):
            if type(x) is not bool:
                raise ValueError("look." + k)
        elif k in LOOK_CHOICES:
            if x not in LOOK_CHOICES[k]:
                raise ValueError("look." + k)
        elif k.endswith("Icon"):
            x = icon_path(x)
        elif isinstance(d, str):
            if not (x == "" and k == "neonColor") and not (isinstance(x, str) and COLOR.match(x)):
                raise ValueError("look." + k)
        else:
            if type(x) not in (int, float) or isinstance(x, bool):
                raise ValueError("look." + k)
            lo, hi = LOOK_RANGES[k]
            if not lo <= x <= hi:
                raise ValueError("look." + k)
        out[k] = x
    return out


def validate_alerts(v):
    if not isinstance(v, dict):
        raise ValueError("alerts")
    out = {p: alert_defaults() for p in Q.PROVIDERS}
    for p, a in v.items():
        if p not in out or not isinstance(a, dict):
            raise ValueError("alerts." + str(p))
        for k, x in a.items():
            if k not in out[p]:
                raise ValueError("alerts." + k)
            if k == "levels":
                if not isinstance(x, list) or len(x) > 8 or any(type(i) is not int or not 1 <= i <= 100 for i in x):
                    raise ValueError("alerts.levels")
                x = sorted(set(x))
            elif k == "nearAt":
                if type(x) is not int or not 1 <= x <= 100:
                    raise ValueError("alerts.nearAt")
            elif type(x) is not bool:
                raise ValueError("alerts." + k)
            out[p][k] = x
    return out


def validate(k, v):
    if k not in DEFAULTS:
        raise ValueError(k)
    if k == "look":
        return validate_look(v)
    if k == "alerts":
        return validate_alerts(v)
    if type(v) is not type(DEFAULTS[k]):
        raise ValueError(k)
    if isinstance(v, bool):
        return v
    if k.endswith("Renew"):
        if v and dt.date.fromisoformat(v).isoformat() != v:
            raise ValueError(k)
    elif k == "display":
        if v not in ("both", "claude", "codex", "antigravity"):
            raise ValueError(k)
    elif k == "style":
        if v not in STYLES:
            raise ValueError(k)
    else:
        lo, hi = RANGES.get(k, (1, 100) if k.endswith("Limit") else (2, 30) if k.endswith("Seconds") else (0, 3))
        if not lo <= v <= hi:
            raise ValueError(k)
    return v


def settings():
    """Stored preferences over the defaults. One bad key is dropped alone (the rest of the user's choices stay)."""
    cfg = read(CONFIG, {})
    out = copy.deepcopy(DEFAULTS)
    if not isinstance(cfg, dict):
        return out
    for k, v in cfg.items():
        try:
            out[k] = validate(k, v)
        except (ValueError, TypeError, AttributeError):
            continue
    # v1 → v2: a classic style the user picked is kept; "ring" was only the v1 default, so it becomes the new default
    if "look" not in cfg and cfg.get("style") in STYLES and cfg["style"] != "ring":
        out["look"]["style"] = cfg["style"]
    return out


def lock():
    RUNTIME.mkdir(mode=0o700, parents=True, exist_ok=True)
    if RUNTIME.is_symlink() or RUNTIME.stat().st_uid != os.getuid():
        raise ValueError("unsafe runtime")
    f = os.fdopen(os.open(RUNTIME / "lock", os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600), "r+")
    fcntl.flock(f, fcntl.LOCK_EX)
    return f


# ---------------------------------------------------------------- receivers (hooks, statusLine, plans)
def merge(row, event):
    if event.get("at", 0) < row.get("at", 0) and event.get("stateAt", 0) < row.get("stateAt", 0):
        return
    if event.get("state") in ("done", "idle", "error", "offline", "exhausted"):
        row.pop("progress", None)
    if event.get("stateAt", 0) < row.get("stateAt", 0):
        event = {k: v for k, v in event.items() if k not in ("state", "stateAt", "estimated")}
    event["at"] = max(event["at"], row.get("at", 0))
    row.update(event)


def status_text(event):
    def part(lid, name):
        q = next((x for x in event.get("limits", []) if x["id"] == lid), None)
        return f"{name} {q['used']:g}%" if q else ""
    return " · ".join(x for x in (event.get("model"), part("session", "5h"), part("week", "7d")) if x) or "Claude"


def receive(provider, source, now):
    message = sys.stdin.buffer.read(1024 * 1024 + 1)
    chain = Q.claude_chain(HOME) if (provider, source) == ("claude", "status") else None
    out = None
    if chain:
        # The user's own previous statusLine keeps working: same input, its output is what Claude Code shows.
        try:
            out = subprocess.run(["/bin/sh", "-c", chain], input=message, capture_output=True, timeout=5).stdout.decode(errors="replace").rstrip("\n")
        except (OSError, subprocess.TimeoutExpired):
            out = ""
    cfg = settings()
    event = None
    if cfg["enabled"] and cfg.get(provider) and provider in ADAPTERS and len(message) <= 1024 * 1024:
        data = json.loads(message)
        if source == "plan" and provider == "codex":
            event = plan_event(data, now)
        elif source == "status" and provider == "claude":
            event = Claude.statusline(data, now)
            if event is not None:
                # Claude Code vuelve a ejecutar la línea de estado (refreshInterval) con las cuotas de su ÚLTIMA respuesta:
                # la lectura se fecha con la última actividad de la sesión (fecha de modificación de su transcripción,
                # solo metadatos; el contenido no se lee), no con la hora de la ejecución.
                at = Q.claude_reading_time(data, now, HOME)
                event["limits"] = Q.claude_limits(data, at)
                for key in ("session", "week"):                # copia por sesión (v1): misma fecha de lectura
                    if isinstance(event.get(key), dict):
                        event[key]["at"] = at
                event["feed"] = now
                model = data.get("model") if isinstance(data.get("model"), dict) else {}
                event["modelName"] = label(model.get("display_name")) or None
        elif source == "hook":
            event = hook(provider, data, now)
        if event:
            with lock():
                cfg = settings()
                if cfg["enabled"] and cfg[provider]:
                    queue = read(RUNTIME / "events.json", [])
                    write(RUNTIME / "events.json", queue[-199:] + [event])
    if source == "status":
        print(out if out is not None else (status_text(event) if event else "Claude"))


# ---------------------------------------------------------------- provider store
def store_update(store, p, limits=(), **extra):
    s = store.setdefault(p, {"limits": {}, "conn": {}})
    for q in limits:
        old = s["limits"].get(q["id"])
        if not old or q["at"] >= old["at"]:
            s["limits"][q["id"]] = q
    for k, v in extra.items():
        if v is not None:
            s[k] = v
    return s


def fresh(q, cfg, now):
    return bool(q and -120 <= now - q["at"] < cfg["stale"] * 60 and (not q.get("reset") or now < q["reset"]))


def codex_due(store, cfg, now):
    c = store.get("codex", {}).get("conn", {})
    if not cfg["codexQuery"]:
        return False
    last = c.get("lastTry", 0)
    # a failed query is retried at most every minute; a good one every codexQueryInterval
    wait = cfg["codexQueryInterval"] if c.get("ok") else min(60 * 2 ** min(c.get("fails", 1) - 1, 4), cfg["codexQueryInterval"])
    if now - last < wait:
        return False
    # an active Codex session already writes the account quota to its log: no need for a new process
    local = max((q["at"] for q in store.get("codex", {}).get("limits", {}).values() if q.get("source") == "registro"), default=0)
    return now - local >= cfg["codexQueryInterval"]


def run_codex(store, now, query=Q.codex_query):
    s = store.setdefault("codex", {"limits": {}, "conn": {}})
    conn = s.setdefault("conn", {})
    conn["lastTry"] = now
    try:
        r = query(HOME)
    except (RuntimeError, OSError, ValueError) as e:
        conn.update(ok=False, error=label(str(e)) or "Error de consulta", fails=conn.get("fails", 0) + 1)
        return False
    store_update(store, "codex", r["limits"], plan=r.get("plan"), credits=r.get("credits"), reached=r.get("reached") or "", allowed=r.get("allowed"))
    conn.update(ok=True, error="", lastOk=now, fails=0, source="app-server")
    return True


def refresh_antigravity(force=False):
    # Reserve the slot under the existing lock, release it before waiting for agy.
    # Claude and Codex hooks must never have to wait for this network round trip.
    path = STORAGE / "quotas.json"
    with lock():
        cfg = settings()
        if not cfg["enabled"] or not cfg["antigravity"]:
            return
        store = read(path, {})
        if not isinstance(store, dict):
            return
        conn = store_update(store, "antigravity")["conn"]
        now = int(time.time())
        if 0 <= now - conn.get("lastTry", 0) < (15 if force else cfg["antigravityInterval"]):
            return
        conn["lastTry"] = now
        write(path, store)
    limits, state, error = Q.antigravity_query(HOME)
    with lock():
        cfg = settings()
        store = read(path, {})
        if not cfg["enabled"] or not cfg["antigravity"] or not isinstance(store, dict):
            return
        item = store.get("antigravity", {})
        conn = item.get("conn", {})
        if conn.get("lastTry") != now:
            return
        conn.update(state=state, source="agy-usage", error=error)
        if state == "ok":
            conn["lastOk"] = limits[0]["at"]
            item["limits"] = {q["id"]: q for q in limits}
        elif state in ("signin", "unknown"):
            item["limits"] = {}
        write(path, store)


def provider_view(p, store, rows, cfg, now, live):
    s = store.get(p, {"limits": {}, "conn": {}})
    limits = []
    order = {"session": 0, "week": 1, "model": 2, "other": 3}
    for q in sorted(s.get("limits", {}).values(), key=lambda q: (order.get(q["kind"], 9), q["label"])):
        q = dict(q)
        q["fresh"] = fresh(q, cfg, now)
        q["resetPassed"] = bool(q.get("reset") and now >= q["reset"])
        q["age"] = now - q["at"]
        limits.append(q)
    conn = dict(s.get("conn", {}))
    sessions = [r for r in rows if r["provider"] == p]
    active = [r for r in sessions if r.get("alive")]
    if p == "antigravity":
        state = conn.get("state", "pending")
        for q in limits:
            q["fresh"] = q["fresh"] and state == "ok"
    elif p == "codex":
        if not cfg["codexQuery"]:
            state = "local"
        elif conn.get("ok") is None:
            state = "pending"
        else:
            state = "ok" if conn.get("ok") else "error"
        if state == "error" and not Q.codex_binary(HOME):
            state = "missing"
    else:
        feed = s.get("feed", 0)
        conn["lastOk"] = feed or None
        conn["source"] = "statusline"
        if feed and now - feed < 180:
            state = "ok"
        elif active and cfg_claude_linked(cfg):
            state = "error" if feed and now - feed >= 300 else "waiting"
        elif not cfg_claude_linked(cfg) and not feed:
            state = "unlinked"
        else:
            state = "idle"
    model = s.get("model")
    for r in sorted(active, key=lambda r: r.get("at", 0), reverse=True):
        if r.get("model"):
            model = r["model"]
            break
    return dict(name=NAMES[p], ready=Q.PROVIDERS[p]["ready"], sources=Q.PROVIDERS[p]["sources"], limits=limits,
                conn=dict(state=state, lastOk=conn.get("lastOk"), lastTry=conn.get("lastTry"), error=conn.get("error") or "",
                          source=conn.get("source", "")),
                model=model, modelName=s.get("modelName"), plan=s.get("plan"), credits=s.get("credits"),
                reached=s.get("reached") or None, allowed=s.get("allowed"), active=len(active),
                exhausted=any(q["fresh"] and q["used"] >= 100 for q in limits) or bool(s.get("reached")) or s.get("allowed") is False)


_LINK = {}


def cfg_claude_linked(cfg):
    if "v" not in _LINK:
        try:
            _LINK["v"] = Q.claude_link(HOME, SCRIPT, "status", None, None)["linked"]
        except (RuntimeError, OSError):
            _LINK["v"] = False
    return _LINK["v"]


# ---------------------------------------------------------------- sessions (per terminal, optional detail)
def snapshot_sessions(rows, cfg, now, live_codex):
    sessions = []
    alive_codex = {ident("codex", m[1]) for f in live_codex for m in [re.search(r"([a-fA-F0-9-]{36})\.jsonl$", f["file"])] if m}
    for row in rows.values():
        p = row.get("provider")
        if p not in ADAPTERS or not cfg.get(p) or not row.get("at") or not 0 <= now - row["at"] < 86400:
            continue
        r = {k: v for k, v in row.items() if k not in ("offset", "inode", "session", "week", "testSignal", "limits", "feed")}
        r["alive"] = bool(row.get("connected")) if p == "claude" else row["id"] in alive_codex
        age = now - row.get("stateAt", row["at"])
        r["stale"] = age >= cfg["stale"] * 60 or not r["alive"]
        r["metricsStale"] = now - row.get("metricsAt", 0) >= cfg["stale"] * 60
        r.setdefault("state", "unknown")
        if not r["alive"] and r["state"] not in ("offline",):
            r["state"] = "offline" if now - row.get("stateAt", row["at"]) > 120 else r["state"]
        if r.get("input") is not None and r.get("output") is not None and "total" not in r:
            r["total"] = r["input"] + r["output"]
        if r["stale"]:
            r["progress"] = None
        sessions.append(r)
    return sorted(sessions, key=lambda r: r["at"], reverse=True)


def new_window(q, prev_reset):
    """A later reset time only means a new window when it jumps by at least half the window (or 5 min if unknown):
    providers may round the announced time slightly between readings."""
    return (q.get("reset") or 0) > prev_reset + max(300, (q.get("window") or 0) * 30)


# ---------------------------------------------------------------- alerts
def alerts(view, cfg, memory, now, events=()):
    out = []
    seen = memory.setdefault("seen", {})

    def emit(kind, p, tag, detail="", title=None):
        key = ident(p, kind + ":" + str(tag))
        if key in seen:
            return
        seen[key] = now
        out.append(dict(kind=kind, provider=p, title=title or ALERTS[kind], detail=NAMES.get(p, p) + (" · " + detail if detail else "")))

    def mark(kind, p, tag):
        seen[ident(p, kind + ":" + str(tag))] = now

    windows = memory.setdefault("windows", {})
    conns = memory.setdefault("conns", {})
    for p, info in view["providers"].items():
        a = cfg["alerts"].get(p, alert_defaults())
        for q in info["limits"]:
            wkey = p + ":" + q["id"]
            last = windows.get(wkey, {})
            tag = q["id"] + ":" + str(q.get("reset") or "sin-fecha")
            # Reset: the provider-announced reset time passed (or a newer window was observed) after a reading with use.
            prev_reset = last.get("reset")
            if prev_reset and last.get("used", 0) > 0 and (now >= prev_reset or new_window(q, prev_reset)):
                if a["reset"]:
                    emit("reset", p, q["id"] + ":" + str(prev_reset), q["label"] + (" · confirmado por una lectura nueva" if q["fresh"] and q["at"] >= prev_reset else " · según la hora anunciada por el proveedor"))
                else:
                    mark("reset", p, q["id"] + ":" + str(prev_reset))
                last = {}
            if q["fresh"]:
                crossed = [lv for lv in a["levels"] if q["used"] >= lv]
                new = [lv for lv in crossed if ident(p, "threshold:" + tag + ":" + str(lv)) not in seen]
                if new:
                    top = max(new)
                    for lv in new:
                        if lv != top or not a["threshold"]:
                            mark("threshold", p, tag + ":" + str(lv))
                    if a["threshold"]:
                        emit("threshold", p, tag + ":" + str(top), f"{q['label']} · {q['used']:g} % usado", f"Consumo al {top} %")
                if q["used"] >= 100:
                    (emit if a["empty"] else mark)("empty", p, tag, *([q["label"]] if a["empty"] else []))
                elif q["used"] >= a["nearAt"]:
                    (emit if a["near"] else mark)("near", p, tag, *([f"{q['label']} · quedan {q['remaining']:g} %"] if a["near"] else []))
                windows[wkey] = dict(reset=q.get("reset"), used=q["used"])
            elif not last:
                windows.pop(wkey, None)
            else:
                windows[wkey] = last
        # Connection: only for a real source failure (Codex query error; Claude: live session without statusLine feed).
        state = info["conn"]["state"]
        before = conns.get(p)
        bad = state == "error" or (p == "antigravity" and state in ("missing", "signin"))
        if before is not None and before != bad:
            if bad and a["lost"]:
                emit("lost", p, f"{now // 60}", info["conn"].get("error") or "Sin datos de la fuente")
            elif not bad and before and a["back"] and state == "ok":
                emit("back", p, f"{now // 60}")
        if state == "ok" or bad:
            conns[p] = bad
    for p in view["providers"]:
        date = cfg.get(p + "Renew")
        if date and cfg["renewOn"]:
            days = (dt.date.fromisoformat(date) - dt.date.fromtimestamp(now)).days
            if 0 <= days <= 3:
                emit("renew", p, date, date)
    for r in list(events) + view["sessions"]:
        p = r["provider"]
        if not cfg.get(p) or r.get("stale"):
            continue
        sid = r["id"]
        if cfg["contextOn"] and not r.get("metricsStale") and (r.get("context") or 0) >= cfg["contextLimit"]:
            emit("context", p, sid, r.get("project", ""))
        kind = r.get("state")
        if kind in ("approval", "done", "error") and cfg[kind + "On"] and 0 <= now - r.get("stateAt", 0) <= max(60, cfg["interval"] * 2):
            recent = memory.setdefault("transitions", {})
            key = ident(p, kind + sid)
            if abs(recent.get(key, -100) - r["stateAt"]) > 3:
                emit(kind, p, sid + str(r["stateAt"]), r.get("project", ""))
                recent[key] = r["stateAt"]
    memory["transitions"] = {k: v for k, v in memory.get("transitions", {}).items() if now - v < 300}
    memory["seen"] = {k: v for k, v in sorted(seen.items(), key=lambda x: x[1])[-2000:] if now - v < 32 * 86400}
    return out


# ---------------------------------------------------------------- history (observed quota readings)
def history(view, now, record=True):
    path = STORAGE / "history.json"
    hist = read(path, [])
    if not isinstance(hist, list):
        hist = []
    hist = [h for h in hist if isinstance(h, dict) and "limit" in h]      # v1 token rows are not quota readings
    if record:
        last = {}
        for h in hist:
            last[(h["provider"], h["limit"])] = h
        for p, info in view["providers"].items():
            for q in info["limits"]:
                if not q["fresh"]:
                    continue
                prev = last.get((p, q["id"]))
                if prev and prev["used"] == q["used"] and not (prev.get("reset") and new_window(q, prev["reset"])):
                    continue
                if prev and prev["at"] >= q["at"]:
                    continue
                hist.append(dict(provider=p, limit=q["id"], label=q["label"], used=q["used"], reset=q.get("reset"), at=q["at"], source=q["source"]))
        hist = [h for h in hist[-3000:] if now - h["at"] < 30 * 86400]
        if hist != read(path, []):
            write(path, hist)
    return sorted(hist, key=lambda h: h["at"], reverse=True)[:200]


def codex_model(path, span=8 * 1024 * 1024):
    """Model of the last turn in a Codex log: only the small turn_context lines are parsed (never messages)."""
    try:
        with path.open("rb") as fh:
            size = os.fstat(fh.fileno()).st_size
            fh.seek(max(0, size - span))
            tail = fh.read(span)
    except OSError:
        return None
    i = tail.rfind(b'"type":"turn_context"')
    while i >= 0:
        start = tail.rfind(b"\n", 0, i) + 1
        end = tail.find(b"\n", i)
        line = tail[start:end if end >= 0 else len(tail)]
        if len(line) < 65536:
            try:
                m = json.loads(line)["payload"].get("model")
                if isinstance(m, str):
                    return label(m) or None
            except (ValueError, KeyError, TypeError, AttributeError):
                pass
        i = tail.rfind(b'"type":"turn_context"', 0, i)
    return None


# ---------------------------------------------------------------- poll
def poll(cfg, now, query=Q.codex_query):
    if not cfg["enabled"]:
        return dict(sessions=[], providers={}, alerts=[], history=[], enabled=False)
    rows = read(CACHE, {})
    old = copy.deepcopy(rows)
    rows = {k: dict(v, connected=False) for k, v in rows.items() if isinstance(v, dict) and v.get("provider") in ADAPTERS
            and cfg.get(v["provider"]) and now - v.get("at", 0) < 86400}
    for p, adapter in ADAPTERS.items():
        if cfg[p]:
            adapter.scan(HOME, rows, now)
    spath = STORAGE / "quotas.json"
    store = read(spath, {})
    if not isinstance(store, dict):
        store = {}
    before = json.dumps(store, sort_keys=True)
    events = [e for e in read(RUNTIME / "events.json", []) if cfg.get(e.get("provider")) and now - e.get("at", 0) < 86400]
    for event in events:
        limits = event.pop("limits", None)
        feed = event.pop("feed", None)
        model_name = event.pop("modelName", None)
        if limits is not None or feed:
            store_update(store, event["provider"], limits or [], feed=feed, model=event.get("model") or None, modelName=model_name)
        merge(rows.setdefault(event["id"], {}), dict(event, bridge=True))
    # local Codex logs (account quota written by an active session) → provider store
    for r in rows.values():
        if r.get("provider") == "codex":
            for k in ("session", "week"):
                q = r.get(k)
                if isinstance(q, dict) and q.get("used") is not None:
                    v = Q.limit(k, k, q["used"], q.get("reset"), q["at"], "registro", 300 if k == "session" else 10080)
                    if v:
                        store_update(store, "codex", [v])
    # v1 → v2: quotas that were only kept inside per-session rows are moved to the provider store (not lost)
    for r in rows.values():
        if r.get("provider") == "claude":
            for k in ("session", "week"):
                q = r.get(k)
                if isinstance(q, dict) and q.get("used") is not None:
                    v = Q.limit(k, k, q["used"], q.get("reset"), q["at"], "statusline", 300 if k == "session" else 10080)
                    if v:
                        store_update(store, "claude", [v], model=r.get("model") or None)
    if cfg["codex"] and codex_due(store, cfg, now):
        run_codex(store, now, query)
    live_codex = Q.codex_live_sessions() if cfg["codex"] else []
    for f in live_codex:
        m = re.search(r"([a-fA-F0-9-]{36})\.jsonl$", f["file"])
        if m:
            uid = ident("codex", m[1])
            path = Path(f["file"])
            try:
                if uid not in rows:
                    ADAPTERS["codex"].read(path, rows, now)
                row = rows.setdefault(uid, dict(id=uid, provider="codex"))
                if not row.get("at"):
                    row["at"] = min(now, int(path.stat().st_mtime))
                if not row.get("project"):                  # the first line (session_meta) names the project folder
                    with path.open("rb") as fh:
                        first = json.loads(fh.readline(1024 * 1024))
                    meta = first.get("payload") if isinstance(first, dict) and first.get("type") == "session_meta" else None
                    if isinstance(meta, dict) and isinstance(meta.get("cwd"), str):
                        row["project"] = label(Path(meta["cwd"]).name)
                if not row.get("model"):                    # last turn_context (small line) names the model in use
                    row["model"] = codex_model(path)
            except (OSError, ValueError, TypeError, AttributeError):
                pass
    rows = dict(sorted(rows.items(), key=lambda kv: kv[1].get("at", 0), reverse=True)[:96])
    sessions = snapshot_sessions(rows, cfg, now, live_codex)
    view = dict(sessions=sessions, providers={}, at=now, enabled=True)
    for p, provider in Q.PROVIDERS.items():
        if provider["ready"] and cfg[p]:
            view["providers"][p] = provider_view(p, store, sessions, cfg, now, live_codex)
    if old != rows:
        write(CACHE, rows)
    if json.dumps(store, sort_keys=True) != before:
        write(spath, store)
    (RUNTIME / "events.json").unlink(missing_ok=True)
    mpath = STORAGE / "notified.json"
    memory = read(mpath, {})
    if not isinstance(memory, dict):
        memory = {}
    view["alerts"] = alerts(view, cfg, memory, now, events)
    if memory != read(mpath, {}):
        write(mpath, memory)
    view["history"] = history(view, now, cfg["history"])
    return view


def main(args):
    os.umask(0o077)
    cmd = args[0]
    if cmd == "receive":
        try:
            receive(args[1], args[2], int(time.time()))
        except Exception:
            if args[1:3] == ["claude", "status"]:
                print("Claude")
        return              # an observer must never block a tool, a status line or an approval
    if cmd == "get":
        result = dict(settings=settings(), names=ALERTS, providers=Q.PROVIDERS, look=LOOK, styles=STYLES)
    elif cmd == "claude-link":
        with lock():
            result = Q.claude_link(HOME, SCRIPT, args[1], STORAGE / "respaldos", None)
    else:
        if cmd in ("poll", "refresh-antigravity"):
            refresh_antigravity(force=cmd == "refresh-antigravity")
        with lock():
            cfg = settings()
            if cmd == "set":
                key, value = args[1], json.loads(args[2])
                stored = read(CONFIG, {})
                stored = stored if isinstance(stored, dict) else {}
                stored[key] = validate(key, value)
                write(CONFIG, stored)
                cfg = settings()
                if not cfg["enabled"]:
                    CACHE.unlink(missing_ok=True)
                    (RUNTIME / "events.json").unlink(missing_ok=True)
                result = dict(settings=cfg)
            elif cmd in ("poll", "refresh-antigravity"):
                result = poll(cfg, int(time.time()))
            elif cmd == "refresh":                      # «Consultar ahora» (Codex): ignores the interval once
                store = read(STORAGE / "quotas.json", {})
                store = store if isinstance(store, dict) else {}
                if cfg["enabled"] and cfg["codex"] and cfg["codexQuery"]:
                    run_codex(store, int(time.time()))
                    write(STORAGE / "quotas.json", store)
                result = poll(cfg, int(time.time()))
            elif cmd == "clear":
                (STORAGE / "history.json").unlink(missing_ok=True)
                result = dict(cleared=True)
            else:
                raise ValueError(cmd)
    print(json.dumps(result, allow_nan=False, separators=(",", ":")))


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except (ValueError, TypeError, KeyError, OSError, AttributeError, IndexError, RuntimeError) as e:
        print(json.dumps({"error": True, "message": label(str(e))[:120]}))
        sys.exit(1)
