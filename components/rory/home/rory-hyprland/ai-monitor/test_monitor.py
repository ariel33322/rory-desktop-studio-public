"""Rory AI Monitor v2 — pruebas del lector (sin red, sin CLI reales, directorios temporales).
Uso: python3 -IB ai-monitor/test_monitor.py -v"""
import datetime
import json
import os
import stat
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import monitor as m  # noqa: E402
import quotas as Q  # noqa: E402
from adapters import hook  # noqa: E402

FAKE_CODEX = textwrap.dedent('''\
    #!/usr/bin/python3 -I
    import json, os, sys, time
    mode = os.environ.get("CODEX_FAKE_MODE", "ok")
    log = os.environ.get("CODEX_FAKE_LOG")
    if log:
        open(log, "a").write(" ".join(sys.argv[1:]) + "\\n")
    if sys.argv[1:] != ["app-server"]:
        sys.exit(2)
    for line in sys.stdin:
        msg = json.loads(line)
        if msg.get("method") == "initialize":
            print(json.dumps({"id": msg["id"], "result": {"userAgent": "fake"}}), flush=True)
            print(json.dumps({"method": "skills/changed", "params": {}}), flush=True)
        elif msg.get("method") == "account/rateLimits/read":
            if mode == "hang":
                time.sleep(30)
            if mode == "error":
                print(json.dumps({"id": msg["id"], "error": {"code": -32600, "message": "not logged in"}}), flush=True)
                continue
            w = lambda u, mins, r: {"usedPercent": u, "windowDurationMins": mins, "resetsAt": r}
            now = int(time.time())
            main = {"limitId": "codex", "primary": w(int(os.environ.get("CODEX_FAKE_USED", "45")), 300, now + 3600),
                    "secondary": w(7, 10080, now + 86400 * 3), "planType": "plus",
                    "credits": {"hasCredits": False, "unlimited": False, "balance": "0"}}
            extra = {"limitId": "codex_bengalfox", "limitName": "GPT-5.3-Codex-Spark", "primary": w(12, 300, now + 1800), "secondary": None}
            print(json.dumps({"id": msg["id"], "result": {"rateLimits": main, "rateLimitsByLimitId": {"codex": main, "codex_bengalfox": extra},
                              "ordinaryUsageAllowed": True, "accountId": "SECRET-ACCOUNT"}}), flush=True)
''')


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = h = Path(tmp.name)
        m.HOME = h
        m.RUNTIME = h / "run/rory-ai-monitor"
        m.CONFIG = h / "config/rory-ai-monitor/settings.json"
        m.STORAGE = h / "state/rory-ai-monitor"
        m.CACHE = m.RUNTIME / "monitor.json"
        m._LINK.clear()
        self.cfg = m.settings()
        self.cfg.update(enabled=True, codexQuery=False)
        self.t = int(time.time())
        self.bin = h / "bin"
        self.bin.mkdir()
        fake = self.bin / "codex"
        fake.write_text(FAKE_CODEX)
        fake.chmod(0o755)
        self.env_path = os.environ.get("PATH", "")
        os.environ["PATH"] = str(self.bin) + ":" + self.env_path
        self.addCleanup(lambda: os.environ.__setitem__("PATH", self.env_path))

    def statusline(self, used5, used7, at, sid="s1", reset5=None, reset7=None):
        reset7 = reset7 or self.t + 86400
        data = dict(session_id=sid, model=dict(id="claude-opus-5-5", display_name="Opus"),
                    rate_limits=dict(five_hour=dict(used_percentage=used5, resets_at=reset5 or at + 3600),
                                     seven_day=dict(used_percentage=used7, resets_at=reset7 or at + 86400)))
        ev = m.Claude.statusline(data, at)
        ev["limits"] = Q.claude_limits(data, at)
        ev["feed"] = at
        ev["modelName"] = "Opus"
        m.RUNTIME.mkdir(parents=True, exist_ok=True)
        q = m.read(m.RUNTIME / "events.json", [])
        m.write(m.RUNTIME / "events.json", q + [ev])


class Antigravity(Base):
    def test_limits(self):
        b = dict(id="weekly", window="weekly", remaining_fraction=0.0019, reset_time="2029-01-01T00:00:00Z")
        group = dict(name="Gemini Models", buckets=[b, dict(b), dict(b, id="short", window="5h", reset_time=None)])
        data = dict(status="SUCCESS", command=dict(name="usage", data=dict(groups=[group])))
        week, short = Q.antigravity_limits(data, self.t)
        self.assertEqual((week["remaining"], week["reset"], week["model"]), (0.19, 1861920000, None))
        self.assertEqual((short["kind"], short["reset"]), ("session", None))
        for bad in (None, True, -1, 2, "0.8"):
            group["buckets"] = [dict(b, remaining_fraction=bad)]
            self.assertEqual(Q.antigravity_limits(data, self.t), [])

    def test_refresh_and_history(self):
        from unittest.mock import patch
        self.cfg.update(antigravity=True, history=True, claude=False, codex=False)
        self.cfg["alerts"]["antigravity"]["empty"] = True
        m.write(m.CONFIG, self.cfg)
        q = Q.limit("agy:test", "week", 100, self.t + 60, self.t, "agy-usage")
        with patch.object(Q, "antigravity_query", return_value=([q], "ok", "")) as query:
            m.refresh_antigravity()
            m.refresh_antigravity()
            self.assertEqual(query.call_count, 1)
            v = m.poll(m.settings(), self.t)
            self.assertEqual(v["history"][0]["provider"], "antigravity")
            self.assertIn("empty", [a["kind"] for a in v["alerts"]])
            with patch.object(m.time, "time", return_value=self.t + 400):
                query.return_value = ([], "signin", "Sin sesión")
                m.refresh_antigravity()
            info = m.poll(m.settings(), self.t + 400)["providers"]["antigravity"]
            self.assertEqual((info["conn"]["state"], info["limits"]), ("signin", []))


class Settings(Base):
    def test_defaults_off_and_validation(self):
        d = m.DEFAULTS
        self.assertFalse(d["enabled"] or d["show"] or d["history"])
        self.assertTrue(all(not v for p in d["alerts"].values() for k, v in p.items() if isinstance(v, bool)))
        self.assertEqual(d["alerts"]["claude"]["levels"], [50, 75, 90, 100])
        self.assertEqual(m.poll(m.DEFAULTS, self.t)["providers"], {})
        for key, val in [("style", "bad"), ("enabled", 1), ("interval", 1), ("claudeRenew", "mañana"),
                         ("look", {"color": "red"}), ("look", {"claudeIcon": "relativo.svg"}), ("look", {"barLength": 999}),
                         ("alerts", {"claude": {"levels": [0]}}), ("alerts", {"nadie": {}}), ("codexQueryInterval", 5)]:
            self.assertRaises((ValueError, TypeError), m.validate, key, val)
        lk = m.validate("look", {"color": "#112233", "claudeIcon": "/home/x/i.svg", "neon": True, "futuro": 1})
        self.assertEqual((lk["color"], lk["neon"], lk["orientation"]), ("#112233", True, "vertical"))
        self.assertEqual(m.validate("alerts", {"codex": {"levels": [90, 50, 50]}})["codex"]["levels"], [50, 90])

    def test_v1_settings_are_kept(self):
        v1 = {"enabled": True, "show": True, "animate": True, "style": "ring", "color": 3, "interval": 10, "nearOn": False, "bogus": 7, "size": 99}
        m.write(m.CONFIG, v1)
        s = m.settings()
        self.assertEqual((s["enabled"], s["show"], s["animate"], s["style"], s["color"], s["interval"]), (True, True, True, "ring", 3, 10))
        self.assertEqual(s["look"]["style"], "bars", "ring was only the v1 default: the new default (icon + bars) applies")
        m.write(m.CONFIG, dict(v1, style="timer"))
        self.assertEqual(m.settings()["look"]["style"], "timer", "a classic style the user picked is kept")
        m.write(m.CONFIG, v1)
        self.assertEqual(s["size"], 19, "one bad value is dropped alone")
        m.main(["set", "look", json.dumps({"style": "bars"})])
        stored = json.loads(m.CONFIG.read_text())
        self.assertEqual((stored["interval"], stored["look"]["style"], stored["bogus"]), (10, "bars", 7))


class Independence(Base):
    def test_ctrl_c_keeps_last_reading(self):
        """A Claude Code session publishes quotas, then is closed (Ctrl+C): no more statusLine, no live process."""
        t = self.t
        self.statusline(62, 14, t, reset5=t + 1800)
        v = m.poll(self.cfg, t)
        c = v["providers"]["claude"]
        self.assertEqual([(q["id"], q["used"], q["fresh"]) for q in c["limits"]], [("session", 62, True), ("week", 14, True)])
        self.assertEqual(c["conn"]["state"], "ok")
        self.assertEqual(c["model"], "claude-opus-5-5")
        # session closed: nothing arrives for 20 minutes
        v = m.poll(self.cfg, t + 1200)
        c = v["providers"]["claude"]
        self.assertEqual([(q["used"], q["fresh"]) for q in c["limits"]], [(62, False), (14, False)], "last reading kept, marked out of date")
        self.assertEqual(c["limits"][0]["at"], t, "with the date of the reading")
        self.assertIn(c["conn"]["state"], ("idle", "unlinked"))
        self.assertEqual(c["conn"]["lastOk"], t)
        # after the announced 5-hour reset the old value is no longer the current window
        v = m.poll(self.cfg, t + 1801)
        q = v["providers"]["claude"]["limits"][0]
        self.assertTrue(q["resetPassed"])
        self.assertEqual(q["used"], 62)
        # a new session publishes again: recovered
        self.statusline(3, 15, t + 1900, sid="s2")
        v = m.poll(self.cfg, t + 1900)
        self.assertEqual([(q["used"], q["fresh"]) for q in v["providers"]["claude"]["limits"]], [(3, True), (15, True)])
        self.assertEqual(v["providers"]["claude"]["conn"]["state"], "ok")
        # the store survives a reboot (persistent state, not the runtime cache)
        m.CACHE.unlink()
        v = m.poll(self.cfg, t + 2000)
        self.assertEqual(v["providers"]["claude"]["limits"][0]["used"], 3)

    def test_v1_cache_quotas_migrate(self):
        t = self.t
        m.RUNTIME.mkdir(parents=True)
        m.write(m.CACHE, {"a": dict(id="a", provider="claude", at=t - 3000, state="offline", stateAt=t - 3000, model="claude-opus-5-5",
                                    session=dict(used=99, remaining=1, reset=t - 100, at=t - 3000), week=dict(used=14, remaining=86, reset=t + 9000, at=t - 3000))})
        c = m.poll(self.cfg, t)["providers"]["claude"]
        self.assertEqual([(q["used"], q["resetPassed"]) for q in c["limits"]], [(99, True), (14, False)])


class Codex(Base):
    def test_query_and_models(self):
        self.cfg.update(codexQuery=True)
        log = self.home / "calls.log"
        os.environ["CODEX_FAKE_LOG"] = str(log)
        self.addCleanup(os.environ.pop, "CODEX_FAKE_LOG", None)
        v = m.poll(self.cfg, self.t)
        c = v["providers"]["codex"]
        self.assertEqual(c["conn"]["state"], "ok")
        self.assertEqual(c["plan"], "plus")
        got = {q["id"]: (q["kind"], q["used"], q["fresh"]) for q in c["limits"]}
        self.assertEqual(got["session"], ("session", 45, True))
        self.assertEqual(got["week"], ("week", 7, True))
        extra = [q for q in c["limits"] if q["kind"] == "model"]
        self.assertEqual(len(extra), 1)
        self.assertIn("GPT-5.3-Codex-Spark", extra[0]["label"])
        self.assertNotIn("SECRET", json.dumps(m.read(m.STORAGE / "quotas.json", {})))
        # interval respected: no second process within codexQueryInterval
        m.poll(self.cfg, self.t + 30)
        self.assertEqual(log.read_text().count("app-server"), 1)
        m.poll(self.cfg, self.t + 301)
        self.assertEqual(log.read_text().count("app-server"), 2)
        # disabled monitor: no process at all
        m.poll(dict(self.cfg, enabled=False), self.t + 2000)
        m.poll(dict(self.cfg, codexQuery=False), self.t + 2000)
        self.assertEqual(log.read_text().count("app-server"), 2)

    def test_connection_lost_and_back(self):
        self.cfg.update(codexQuery=True)
        self.cfg["alerts"]["codex"].update(lost=True, back=True)
        v = m.poll(self.cfg, self.t)
        self.assertEqual(v["alerts"], [])
        os.environ["CODEX_FAKE_MODE"] = "error"
        self.addCleanup(os.environ.pop, "CODEX_FAKE_MODE", None)
        v = m.poll(self.cfg, self.t + 301)
        c = v["providers"]["codex"]
        self.assertEqual(c["conn"]["state"], "error")
        self.assertIn("not logged in", c["conn"]["error"])
        self.assertEqual([a["kind"] for a in v["alerts"]], ["lost"])
        self.assertEqual(c["limits"][0]["used"], 45, "the last good reading stays")
        self.assertEqual(c["conn"]["lastOk"], self.t)
        self.assertEqual(m.poll(self.cfg, self.t + 362)["alerts"], [], "no repeated alert while still down")
        os.environ["CODEX_FAKE_MODE"] = "ok"
        v = m.poll(self.cfg, self.t + 500)
        self.assertEqual(v["providers"]["codex"]["conn"]["state"], "ok")
        self.assertEqual([a["kind"] for a in v["alerts"]], ["back"])

    def test_timeout_and_cleanup(self):
        os.environ["CODEX_FAKE_MODE"] = "hang"
        self.addCleanup(os.environ.pop, "CODEX_FAKE_MODE", None)
        t0 = time.monotonic()
        with self.assertRaises(RuntimeError):
            Q.codex_query(self.home, timeout=1.5)
        self.assertLess(time.monotonic() - t0, 6)
        out = subprocess.run(["pgrep", "-f", str(self.bin / "codex")], capture_output=True, text=True).stdout
        self.assertEqual(out.strip(), "", "no app-server left running")

    def test_missing_cli(self):
        os.environ["PATH"] = "/nonexistent"
        self.cfg.update(codexQuery=True)
        c = m.poll(self.cfg, self.t)["providers"]["codex"]
        self.assertEqual(c["conn"]["state"], "missing")
        self.assertEqual(c["limits"], [])

    def test_rollout_windows(self):
        snap = dict(limit_id="codex", primary=dict(used_percent=10, window_minutes=300, resets_at=self.t + 60),
                    secondary=dict(used_percent=4, window_minutes=10080, resets_at=self.t + 600))
        got = Q.codex_windows(snap, self.t, "registro")
        self.assertEqual([(q["id"], q["used"]) for q in got], [("session", 10), ("week", 4)])


class Alerts(Base):
    def setUp(self):
        super().setUp()
        self.cfg["alerts"]["claude"].update(threshold=True, near=True, empty=True, reset=True)

    def kinds(self, used, at, reset=None):
        self.statusline(used, 1, at, reset5=reset)
        return [(a["kind"], a["title"]) for a in m.poll(self.cfg, at)["alerts"] if a["provider"] == "claude"]

    def test_thresholds_once(self):
        t, r = self.t, self.t + 5000
        self.assertEqual(self.kinds(40, t, r), [])
        self.assertEqual(self.kinds(55, t + 10, r), [("threshold", "Consumo al 50 %")])
        self.assertEqual(self.kinds(56, t + 20, r), [])
        self.assertEqual(self.kinds(95, t + 30, r), [("threshold", "Consumo al 90 %"), ("near", "Cuota próxima a agotarse")], "one alert for the highest level crossed")
        self.assertEqual(self.kinds(96, t + 40, r), [])
        self.assertEqual(self.kinds(100, t + 50, r), [("threshold", "Consumo al 100 %"), ("empty", "Cuota agotada")])
        self.assertEqual(self.kinds(100, t + 60, r), [])
        # reset announced by the provider passes: one reset alert, even without a new session
        got = [a["kind"] for a in m.poll(self.cfg, r + 1)["alerts"]]
        self.assertEqual(got, ["reset"])
        self.assertEqual(m.poll(self.cfg, r + 2)["alerts"], [])
        # the new window counts again
        self.assertEqual(self.kinds(52, r + 100, r + 9000), [("threshold", "Consumo al 50 %")])

    def test_disabled_alerts_never_fire_later(self):
        self.cfg["alerts"]["claude"].update(threshold=False, near=False, empty=False)
        t, r = self.t, self.t + 5000
        self.assertEqual(self.kinds(100, t, r), [])
        self.cfg["alerts"]["claude"].update(threshold=True, empty=True)
        self.assertEqual(self.kinds(100, t + 10, r), [], "turning an alert on does not replay what already happened")


class ClaudeLink(Base):
    def test_link_chain_and_restore(self):
        path = self.home / ".claude/settings.json"
        path.parent.mkdir()
        original = {"theme": "dark", "statusLine": {"type": "command", "command": "echo MINE", "padding": 1}, "model": "opus"}
        path.write_text(json.dumps(original, indent=2))
        os.chmod(path, 0o600)
        r = Q.claude_link(self.home, m.SCRIPT, "on", m.STORAGE / "respaldos", None)
        self.assertTrue(r["linked"] and r["changed"])
        data = json.loads(path.read_text())
        self.assertEqual((data["theme"], data["model"]), ("dark", "opus"))
        self.assertTrue(Q.is_ours(data["statusLine"]["command"]))
        self.assertEqual(data["statusLine"]["refreshInterval"], 60)
        self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
        self.assertEqual(json.loads(Path(r["backup"]).read_text()), original)
        self.assertEqual(Q.claude_chain(self.home), "echo MINE")
        # the user's own status line still shows (chained), monitor disabled or not
        env = dict(os.environ, HOME=str(self.home), XDG_RUNTIME_DIR=str(self.home / "run"), XDG_CONFIG_HOME=str(self.home / "config"), XDG_STATE_HOME=str(self.home / "state"))
        out = subprocess.run([sys.executable, "-IB", str(m.SCRIPT), "receive", "claude", "status"], input=b'{"session_id":"x"}', capture_output=True, env=env).stdout
        self.assertEqual(out.strip(), b"MINE")
        self.assertFalse(Q.claude_link(self.home, m.SCRIPT, "on", m.STORAGE / "respaldos", None)["changed"])
        Q.claude_link(self.home, m.SCRIPT, "off", m.STORAGE / "respaldos", None)
        self.assertEqual(json.loads(path.read_text()), original)

    def test_no_previous_and_invalid(self):
        path = self.home / ".claude/settings.json"
        path.parent.mkdir()
        path.write_text('{"theme":"light"}')
        Q.claude_link(self.home, m.SCRIPT, "on", m.STORAGE / "respaldos", None)
        Q.claude_link(self.home, m.SCRIPT, "off", m.STORAGE / "respaldos", None)
        self.assertEqual(json.loads(path.read_text()), {"theme": "light"})
        path.write_text("{roto")
        with self.assertRaises(RuntimeError):
            Q.claude_link(self.home, m.SCRIPT, "on", m.STORAGE / "respaldos", None)
        self.assertEqual(path.read_text(), "{roto")

    def test_statusline_output_when_disabled(self):
        env = dict(os.environ, HOME=str(self.home), XDG_RUNTIME_DIR=str(self.home / "run"), XDG_CONFIG_HOME=str(self.home / "config"), XDG_STATE_HOME=str(self.home / "state"))
        data = {"session_id": "q", "model": {"id": "claude-opus-5-5"}, "rate_limits": {"five_hour": {"used_percentage": 30, "resets_at": self.t + 99}}}
        out = subprocess.run([sys.executable, "-IB", str(m.SCRIPT), "receive", "claude", "status"], input=json.dumps(data).encode(), capture_output=True, env=env).stdout
        self.assertEqual(out.strip(), b"Claude")
        self.assertFalse((self.home / "run/rory-ai-monitor/events.json").exists(), "nothing recorded while the monitor is off")
        m.write(m.CONFIG, {"enabled": True})
        out = subprocess.run([sys.executable, "-IB", str(m.SCRIPT), "receive", "claude", "status"], input=json.dumps(data).encode(), capture_output=True, env=env).stdout
        self.assertEqual(out.strip(), b"claude-opus-5-5 \xc2\xb7 5h 30%")


    def test_idle_session_refresh_keeps_reading_date(self):
        """refreshInterval re-sends the quotas of the LAST response: an idle session must not make them look current."""
        env = dict(os.environ, HOME=str(self.home), XDG_RUNTIME_DIR=str(self.home / "run"), XDG_CONFIG_HOME=str(self.home / "config"), XDG_STATE_HOME=str(self.home / "state"))
        m.write(m.CONFIG, {"enabled": True})
        tr = self.home / ".claude/projects/p/sesion.jsonl"
        tr.parent.mkdir(parents=True)
        tr.write_text("{}\n")
        last = self.t - 3600                           # last API response one hour ago
        os.utime(tr, (last, last))
        data = {"session_id": "idle", "transcript_path": str(tr), "model": {"id": "claude-opus-5-5"},
                "rate_limits": {"five_hour": {"used_percentage": 40, "resets_at": self.t + 7200}}}
        subprocess.run([sys.executable, "-IB", str(m.SCRIPT), "receive", "claude", "status"], input=json.dumps(data).encode(), capture_output=True, env=env, check=True)
        c = m.poll(m.settings(), self.t)["providers"]["claude"]
        self.assertEqual(c["limits"][0]["at"], last, "dated with the session's last activity, not with the refresh")
        self.assertFalse(c["limits"][0]["fresh"], "an hour-old reading is out of date")
        self.assertEqual(c["conn"]["state"], "ok", "while the connection itself is alive")
        self.assertEqual(Q.claude_reading_time({"transcript_path": "/etc/passwd"}, 123), 123, "only Claude Code transcripts are looked at")
        # a new session (no transcript yet): its start time
        (self.home / ".claude/sessions").mkdir(parents=True)
        (self.home / ".claude/sessions/77.json").write_text(json.dumps({"pid": 77, "sessionId": "new", "startedAt": (self.t - 600) * 1000}))
        (self.home / ".claude/sessions/77.key").write_text("not read")
        self.assertEqual(Q.claude_reading_time({"session_id": "new", "transcript_path": str(self.home / ".claude/x/none.jsonl")}, self.t, self.home), self.t - 600)


class Privacy(Base):
    def test_no_content_stored(self):
        t = self.t
        path = self.home / ".codex/sessions/2026/12/17"
        path.mkdir(parents=True)

        def pack(kind, **values):
            return json.dumps(dict(timestamp=datetime.datetime.fromtimestamp(t, datetime.timezone.utc).isoformat(), type=kind, payload=values), separators=(",", ":")) + "\n"
        f = path / ("rollout-" + "1" * 36 + ".jsonl")
        f.write_text(pack("session_meta", cwd="/private/proyecto") + pack("response_item", content="SECRET") + pack("event_msg", type="task_started")
                     + pack("event_msg", type="token_count", info=dict(total_token_usage=dict(total_tokens=123)), rate_limits=dict(limit_id="codex", primary=dict(window_minutes=300, used_percent=33, resets_at=t + 100))))
        r = hook("claude", dict(session_id="s", hook_event_name="PreToolUse", tool_name="Bash", tool_input={"command": "pytest SECRET"}), t)
        self.assertNotIn("SECRET", str(r))
        v = m.poll(dict(self.cfg, history=True), t)
        self.assertEqual(v["providers"]["codex"]["limits"][0]["source"], "registro")
        self.assertEqual(v["providers"]["codex"]["limits"][0]["used"], 33)
        stored = "".join(p.read_text() for p in self.home.rglob("*.json") if ".codex" not in str(p))
        self.assertNotIn("SECRET", stored)

    def test_history_changes_only_and_clear(self):
        t = self.t
        for i, u in enumerate((10, 10, 20)):
            self.statusline(u, 1, t + i)
            m.poll(dict(self.cfg, history=True), t + i)
        h = m.history({"providers": {}}, t + 5, False)
        self.assertEqual([x["used"] for x in h if x["limit"] == "session"], [20, 10])
        m.main(["clear"])
        self.assertEqual(m.history({"providers": {}}, t + 6, False), [])


if __name__ == "__main__":
    unittest.main()
