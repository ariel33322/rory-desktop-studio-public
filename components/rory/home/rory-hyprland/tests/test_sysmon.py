"""Rory System Monitor backend (scripts/rory-sysmon.py): real readings, never invented values."""
import json
import os
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "rory-sysmon.py"


def once():
    out = subprocess.run([sys.executable, "-I", str(SCRIPT), "--once"], capture_output=True, text=True, timeout=30, check=True)
    lines = [json.loads(line) for line in out.stdout.splitlines() if line.strip()]
    return next(l for l in lines if l["type"] == "hello"), [l for l in lines if l["type"] == "sample"][-1]


class SysMon(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.hello, cls.sample = once()

    def test_cpu_and_memory_are_real(self):
        cpu = self.sample["cpu"]
        self.assertEqual(len(cpu["threads"]), os.cpu_count())
        self.assertTrue(0 <= cpu["total"] <= 100)
        mem = self.sample["mem"]
        self.assertGreater(mem["total"], 0)
        self.assertLessEqual(mem["used"], mem["total"])

    def test_unavailable_values_are_null_not_invented(self):
        for gpu in self.sample["gpus"]:
            self.assertIn(gpu["state"], ("active", "suspended", "unavailable"))
            if gpu["state"] == "suspended":
                self.assertIsNone(gpu["util"])
            for key in ("util", "temp", "power", "freq"):
                self.assertTrue(gpu[key] is None or isinstance(gpu[key], (int, float)))
        for bat in self.sample["battery"]:
            self.assertTrue(bat["temp"] is None or isinstance(bat["temp"], (int, float)))

    def test_rory_groups_do_not_double_count(self):
        rory = self.sample.get("rory")
        if not rory:
            self.skipTest("--once without the Rory scan")
        pids = [p["pid"] for g in rory["groups"] for p in g["procs"]]
        self.assertEqual(len(pids), len(set(pids)))
        total = sum(g["cpu"] for g in rory["groups"] if g["id"] != "hyprland")
        self.assertAlmostEqual(total, rory["total"]["cpu"], delta=0.05)

    def test_stops_when_stdin_closes(self):
        proc = subprocess.Popen([sys.executable, "-I", str(SCRIPT), json.dumps({"interval": 250})],
                                stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        self.assertIn('"hello"', proc.stdout.readline())
        proc.stdin.write(json.dumps({"interval": 500, "procs": True}) + "\n")
        proc.stdin.flush()
        proc.stdin.close()
        self.assertEqual(proc.wait(timeout=5), 0)
        proc.stdout.close()


class Wiring(unittest.TestCase):
    def test_monitor_routes(self):
        shell = (ROOT / "shell.qml").read_text()
        for name in ("toggleMonitor", "openMonitor", "closeMonitor", "openStudioDecorations", "openStudioPerformance"):
            self.assertIn("function " + name, shell)
        self.assertIn("SystemMonitor {", shell)
        self.assertIn("SysMonOverlay {", shell)
        phone = Path(os.environ.get("CRIMSON_NOIR_DIR", Path.home() / "crimson-noir")) / "shell.qml"
        if phone.exists():
            text = phone.read_text()
            self.assertIn('"toggleMonitor"', text)
            self.assertIn("function perfStats(): string", text)
        style = (ROOT / "RoryBarStyle.js").read_text()
        self.assertIn('clock: ["none", "center", "monitor"]', style)
        self.assertIn('clock: "none"', style, "RoryBar keeps its default clock action")

    def test_user_data_is_not_tracked(self):
        ignore = (ROOT / ".gitignore").read_text()
        self.assertIn(".rory-decor.json", ignore)
        self.assertIn("decor-assets/", ignore)


if __name__ == "__main__":
    unittest.main()
