"""Provider-level quota store, independent of terminal sessions.

Sources (all documented or local, never credentials, never a model request):
- Codex CLI: `codex app-server` JSON-RPC `account/rateLimits/read` (documented App Server API). A short-lived
  process is started only when the monitor and the Codex query are enabled, at most once per query interval, and is
  closed right after the answer (timeout 15 s). Local rollout `token_count` events are a secondary source.
- Claude Code: the documented statusLine JSON (`rate_limits.five_hour|seven_day|spend_limit`). It only exists while a
  Claude Code session runs, so the last reading is kept with its date and marked out of date.
"""
import datetime as dt
import json
import re
import os
import stat
import select
import shutil
import subprocess
import time
from pathlib import Path

from adapters import number, label

# Providers. `ready: False` = prepared in the architecture, no adapter yet (no data is ever invented for them).
PROVIDERS = {
    "claude": dict(name="Claude Code", short="Claude", ready=True, sources=["Línea de estado de Claude Code (documentada)", "Registro local de sesiones"]),
    "codex": dict(name="OpenAI Codex", short="Codex", ready=True, sources=["Codex App Server · account/rateLimits/read (documentado)", "Registros locales de sesión"]),
    "antigravity": dict(name="Google Antigravity", short="Antigravity", ready=True, sources=["Antigravity CLI · agy usage --json"]),
    "gemini": dict(name="Gemini CLI", short="Gemini", ready=False, sources=[]),
    "ollama": dict(name="Ollama", short="Ollama", ready=False, sources=[]),
}
WINDOW_KIND = {300: "session", 10080: "week"}
KIND_LABEL = {"session": "Cuota de 5 horas", "week": "Cuota semanal"}


def window_label(kind, minutes):
    if kind in KIND_LABEL:
        return KIND_LABEL[kind]
    if minutes:
        return "Ventana de " + (f"{minutes // 1440} días" if minutes % 1440 == 0 else f"{minutes // 60} h" if minutes % 60 == 0 else f"{minutes} min")
    return "Cuota"


def limit(lid, kind, used, reset, at, source, minutes=None, title=None, model=None):
    p = number(used, 1000)
    if p is None:
        return None
    p = min(100, p)
    return dict(id=lid, kind=kind, label=title or window_label(kind, minutes), window=number(minutes, 10**7),
                used=round(p, 2), remaining=round(100 - p, 2), reset=number(reset, 4102444800) or None,
                at=int(at), source=source, model=label(model) or None)


# Google Antigravity: dedicated CLI command only. Never dispatch a chat prompt.
def antigravity_limits(payload, at):
    if not isinstance(payload, dict) or payload.get("status") != "SUCCESS":
        return []
    command = payload.get("command")
    if not isinstance(command, dict) or command.get("name") != "usage":
        return []
    data = command.get("data")
    groups = data.get("groups") if isinstance(data, dict) else None
    if not isinstance(groups, list):
        return []
    result = {}
    for group in groups:
        if not isinstance(group, dict) or not isinstance(group.get("buckets"), list):
            continue
        name = label(group.get("name"))
        for b in group["buckets"]:
            if not isinstance(b, dict) or not name:
                continue
            key = b.get("id")
            fraction = number(b.get("remaining_fraction"), 1)
            if not isinstance(key, str) or not re.fullmatch(r"[a-zA-Z0-9._-]{1,64}", key) or fraction is None:
                continue
            if b.get("window") == "weekly":
                kind, minutes, title = "week", 10080, "Semanal"
            elif b.get("window") == "5h":
                kind, minutes, title = "session", 300, "5 horas"
            else:
                continue
            reset = None
            if isinstance(b.get("reset_time"), str):
                try:
                    stamp = dt.datetime.fromisoformat(b["reset_time"])
                    if stamp.tzinfo:
                        reset = int(stamp.timestamp())
                except (ValueError, OverflowError, OSError):
                    pass
            lid = "agy:" + key
            q = limit(lid, kind, (1 - fraction) * 100, reset, at, "agy-usage", minutes, name + " · " + title)
            q["group"] = name
            # Do not round a tiny positive remaining balance into an exhausted account.
            if fraction > 0 and q["used"] == 100:
                q.update(used=(1 - fraction) * 100, remaining=fraction * 100)
            result[lid] = q
    return list(result.values())


def antigravity_query(home):
    exe = home / ".local/bin/agy"
    if not exe.is_file() or not os.access(exe, os.X_OK):
        exe = shutil.which("agy")
    if not exe:
        return [], "missing", "No se encontró la CLI agy."
    try:
        proc = subprocess.run([str(exe), "usage", "--json"], cwd=home, stdin=subprocess.DEVNULL,
                              capture_output=True, timeout=12)
    except subprocess.TimeoutExpired:
        return [], "error", "La consulta excedió 12 segundos. Revisa la conexión."
    except OSError:
        return [], "error", "No se pudo iniciar la CLI de Antigravity."
    if proc.returncode:
        if b"sign in" in proc.stderr.lower():
            return [], "signin", "Abre agy e inicia sesión en la CLI de Antigravity."
        return [], "error", "No se pudo consultar la cuota. Revisa la red y la sesión de agy."
    try:
        limits = antigravity_limits(json.loads(proc.stdout), int(time.time()))
    except (ValueError, RecursionError):
        limits = []
    if not limits:
        return [], "unknown", "La CLI no publicó cuotas verificables en un formato compatible."
    return limits, "ok", ""


# ---------------------------------------------------------------- Codex
def codex_binary(home):
    for c in (shutil.which("codex"), str(home / ".local/bin/codex")):
        if c and os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    return None


def codex_windows(snapshot, at, source):
    """RateLimitSnapshot (App Server, camelCase) or rollout rate_limits (snake_case) -> limits."""
    out = []
    if not isinstance(snapshot, dict):
        return out
    lid = snapshot.get("limitId", snapshot.get("limit_id")) or "codex"
    name = snapshot.get("limitName", snapshot.get("limit_name"))
    model = snapshot.get("normalModelSlug")
    general = lid == "codex"
    for key in ("primary", "secondary"):
        w = snapshot.get(key)
        if not isinstance(w, dict):
            continue
        minutes = w.get("windowDurationMins", w.get("window_minutes"))
        kind = WINDOW_KIND.get(minutes, "other")
        used = w.get("usedPercent", w.get("used_percent"))
        reset = w.get("resetsAt", w.get("resets_at"))
        if general:
            ident, title = (kind if kind != "other" else f"codex:{minutes}"), None
        else:
            ident = f"{label(str(lid))}:{kind if kind != 'other' else minutes}"
            title = f"{label(name or model or lid)} · " + window_label(kind, minutes).replace("Cuota ", "").replace("de ", "")
        q = limit(ident, kind if general else "model", used, reset, at, source, minutes, title, model or (name if not general else None))
        if q:
            out.append(q)
    spend = snapshot.get("individualLimit")
    if isinstance(spend, dict) and spend.get("limit") not in (None, "unlimited") and number(spend.get("remainingPercent"), 100) is not None:
        q = limit("spend", "other", 100 - spend["remainingPercent"], spend.get("resetsAt"), at, source, None, "Límite de gasto individual")
        if q:
            out.append(q)
    return out


def codex_query(home, timeout=15.0):
    """One documented read. Returns dict(limits, plan, credits, reached, allowed) or raises RuntimeError."""
    exe = codex_binary(home)
    if not exe:
        raise RuntimeError("Codex CLI no está instalado")
    env = {k: v for k, v in os.environ.items() if k in ("HOME", "PATH", "USER", "LANG", "LC_ALL", "XDG_RUNTIME_DIR", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME") or k.startswith("CODEX_")}
    env["RUST_LOG"] = "error"
    proc = subprocess.Popen([exe, "app-server"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                            cwd=str(home), env=env, start_new_session=True)
    answer = None
    try:
        def send(o):
            proc.stdin.write((json.dumps(o) + "\n").encode())
            proc.stdin.flush()
        send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"clientInfo": {"name": "rory_ai_monitor", "title": "Rory AI Monitor", "version": "2.0"}}})
        send({"jsonrpc": "2.0", "method": "initialized"})
        send({"jsonrpc": "2.0", "id": 2, "method": "account/rateLimits/read"})
        deadline = time.monotonic() + timeout
        buf = b""
        while time.monotonic() < deadline and answer is None:
            r, _, _ = select.select([proc.stdout], [], [], max(0.05, deadline - time.monotonic()))
            if not r:
                break
            chunk = os.read(proc.stdout.fileno(), 65536)
            if not chunk:
                break
            buf += chunk
            if len(buf) > 4 * 1024 * 1024:
                raise RuntimeError("respuesta demasiado grande")
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                try:
                    msg = json.loads(line)
                except ValueError:
                    continue
                if isinstance(msg, dict) and msg.get("id") == 2:
                    answer = msg
                    break
    finally:
        try:
            proc.stdin.close()
        except OSError:
            pass
        try:
            proc.terminate()
            proc.wait(3)
        except (OSError, subprocess.TimeoutExpired):
            try:
                os.killpg(proc.pid, 9)
            except OSError:
                pass
            proc.wait(3)
    if answer is None:
        raise RuntimeError("Codex no respondió a tiempo")
    if "error" in answer:
        msg = answer["error"].get("message") if isinstance(answer["error"], dict) else None
        raise RuntimeError(label(msg or "") or "Codex rechazó la consulta (¿sesión de Codex iniciada?)")
    res = answer.get("result") or {}
    now = int(time.time())
    by = res.get("rateLimitsByLimitId") or {}
    snaps = list(by.values()) if isinstance(by, dict) and by else [res.get("rateLimits")]
    limits = []
    for s in snaps:
        limits += codex_windows(s, now, "app-server")
    main = res.get("rateLimits") or {}
    credits = main.get("credits") if isinstance(main.get("credits"), dict) else None
    return dict(limits=limits, plan=label(main.get("planType") or "") or None,
                credits=None if not credits else dict(has=bool(credits.get("hasCredits")), unlimited=bool(credits.get("unlimited")), balance=label(str(credits.get("balance") or "")) or None),
                reached=label(main.get("rateLimitReachedType") or "") or None,
                allowed=res.get("ordinaryUsageAllowed") if isinstance(res.get("ordinaryUsageAllowed"), bool) else None)


# ---------------------------------------------------------------- Claude
def claude_limits(data, at):
    out = []
    rl = data.get("rate_limits") if isinstance(data.get("rate_limits"), dict) else {}
    for raw, kind, minutes in (("five_hour", "session", 300), ("seven_day", "week", 10080)):
        q = rl.get(raw) if isinstance(rl.get(raw), dict) else {}
        v = limit(kind, kind, q.get("used_percentage"), q.get("resets_at"), at, "statusline", minutes)
        if v:
            out.append(v)
    q = rl.get("spend_limit") if isinstance(rl.get("spend_limit"), dict) else {}
    v = limit("spend", "other", q.get("used_percentage"), q.get("resets_at"), at, "statusline", None,
              "Límite de gasto" + (f" ({label(q.get('period'))})" if isinstance(q.get("period"), str) else ""))
    if v:
        out.append(v)
    return out


def claude_reading_time(data, now, home=None):
    """When Claude Code last got an API response in this session: mtime of its transcript (metadata only). A new
    session has no transcript yet: then the session's start (startedAt in ~/.claude/sessions/<pid>.json; only those
    JSON metadata files are read, never the .key files)."""
    tp = data.get("transcript_path")
    if isinstance(tp, str) and tp.endswith(".jsonl") and "/.claude/" in tp:
        try:
            st = os.stat(tp)
            if stat.S_ISREG(st.st_mode):
                return int(min(now, st.st_mtime))
        except OSError:
            pass
    sid = data.get("session_id")
    if home is not None and isinstance(sid, str) and sid:
        for f in list((home / ".claude/sessions").glob("*.json"))[:96]:
            try:
                if f.is_symlink() or not f.is_file() or f.stat().st_size > 65536:
                    continue
                d = json.loads(f.read_bytes())
                if d.get("sessionId") == sid and isinstance(d.get("startedAt"), (int, float)):
                    t = d["startedAt"] / 1000 if d["startedAt"] > 10**11 else d["startedAt"]
                    return int(min(now, t))
            except (OSError, ValueError, AttributeError):
                continue
    return int(now)


def claude_settings_path(home):
    return home / ".claude" / "settings.json"


def our_command(script):
    s = str(Path(script).resolve())
    home = str(Path.home())
    if s.startswith(home + "/"):
        s = "$HOME/" + s[len(home) + 1:]
    return f'/usr/bin/python3 -I "{s}" receive claude status'


def is_ours(cmd):
    return isinstance(cmd, str) and "ai-monitor/monitor.py" in cmd and "receive claude status" in cmd


def claude_link(home, script, action, backups, write):
    """Adds/removes the monitor statusLine in ~/.claude/settings.json. Never touches any other key.
    An existing statusLine is preserved and chained (its output is still what Claude Code shows)."""
    path = claude_settings_path(home)
    raw = path.read_bytes() if path.is_file() and not path.is_symlink() else b"{}"
    try:
        data = json.loads(raw or b"{}")
    except ValueError:
        raise RuntimeError("~/.claude/settings.json no es JSON válido; no se modifica")
    if not isinstance(data, dict):
        raise RuntimeError("~/.claude/settings.json no es un objeto; no se modifica")
    current = data.get("statusLine") if isinstance(data.get("statusLine"), dict) else None
    linked = bool(current and is_ours(current.get("command")))
    if action == "status":
        return dict(linked=linked, path=str(path), chained=bool(linked and current.get("rory_chain")), other=bool(current and not linked))
    if action == "on" and linked:
        return dict(linked=True, changed=False)
    if action == "off" and not linked:
        return dict(linked=False, changed=False)
    backups.mkdir(mode=0o700, parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    (backups / f"claude-settings-{stamp}.json").write_bytes(raw)
    os.chmod(backups / f"claude-settings-{stamp}.json", 0o600)
    if action == "on":
        line = {"type": "command", "command": our_command(script), "refreshInterval": 60}
        if current:
            line["padding"] = current.get("padding", 0)
            line["rory_chain"] = current          # the previous statusLine, verbatim, to restore and to chain
        data["statusLine"] = line
    elif action == "off":
        prev = current.get("rory_chain")
        if isinstance(prev, dict):
            data["statusLine"] = prev
        else:
            data.pop("statusLine", None)
    else:
        raise ValueError(action)
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(data, indent=2, ensure_ascii=False) + "\n"
    tmp = path.with_name(path.name + ".rory-tmp")
    tmp.write_text(text)
    os.chmod(tmp, os.stat(path).st_mode & 0o777 if path.exists() else 0o600)
    os.replace(tmp, path)
    return dict(linked=action == "on", changed=True, backup=str(backups / f"claude-settings-{stamp}.json"))


def claude_chain(home):
    """The user's own previous statusLine command, if the monitor chained one."""
    try:
        data = json.loads(claude_settings_path(home).read_bytes())
        prev = data["statusLine"]["rory_chain"]
        return prev.get("command") if isinstance(prev, dict) and prev.get("type") == "command" else None
    except (OSError, ValueError, KeyError, TypeError):
        return None


# ---------------------------------------------------------------- sessions
def codex_live_sessions(uid=None):
    """Codex processes of this user with a rollout file open: active sessions (local /proc data, no content read)."""
    uid = os.getuid() if uid is None else uid
    found = {}
    for proc in Path("/proc").iterdir():
        if not proc.name.isdigit():
            continue
        try:
            if proc.stat().st_uid != uid:
                continue
            comm = (proc / "comm").read_text().strip()
            if not comm.startswith("codex"):
                continue
            for fd in (proc / "fd").iterdir():
                try:
                    target = os.readlink(fd)
                except OSError:
                    continue
                if "/.codex/sessions/" in target and target.endswith(".jsonl") and "rollout-" in target:
                    found[target] = dict(pid=int(proc.name), file=target, cwd=label(Path(os.readlink(proc / "cwd")).name))
        except OSError:
            continue
    return list(found.values())
