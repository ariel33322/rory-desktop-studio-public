#!/usr/bin/env python3
"""Collector checks for Rory System Monitor Studio on a fake /proc and /sys
tree (RORY_SYSMON_ROOT): only demanded sensors are read, a suspended NVIDIA is
never queried, missing sensors are null (not zero) and real zeros stay zero.
A last test compares against the live /proc of this machine."""
import importlib.util, json, os, shutil, sys, tempfile, unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
SCRIPT = HERE.parent / "scripts" / "rory-sysmon.py"

def load(root):
    os.environ["RORY_SYSMON_ROOT"] = root
    spec = importlib.util.spec_from_file_location("rory_sysmon_" + str(abs(hash(root))), SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod

def write(root, rel, text):
    p = Path(root + rel); p.parent.mkdir(parents=True, exist_ok=True); p.write_text(text)

def tree(nvidia="suspended", hwmon=True, idle=False):
    root = tempfile.mkdtemp(prefix="rory-sysmon-root.")
    cpu = "cpu  100 0 100 800 0 0 0 0 0 0\ncpu0 50 0 50 400 0 0 0 0 0 0\ncpu1 50 0 50 400 0 0 0 0 0 0\n"
    if idle: cpu = "cpu  0 0 0 1000 0 0 0 0 0 0\ncpu0 0 0 0 500 0 0 0 0 0 0\ncpu1 0 0 0 500 0 0 0 0 0 0\n"
    write(root, "/proc/stat", cpu + "processes 10\nprocs_running 1\n")
    write(root, "/proc/meminfo", "MemTotal: 8000000 kB\nMemAvailable: 6000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n")
    write(root, "/proc/loadavg", "0.10 0.20 0.30 1/100 1234\n")
    write(root, "/proc/uptime", "12345.6 100.0\n")
    write(root, "/proc/net/dev", "Inter-|\n face |\n  eth9: 1000 10 0 0 0 0 0 0 2000 20 0 0 0 0 0 0\n")
    write(root, "/proc/diskstats", "")
    write(root, "/proc/mounts", "")
    write(root, "/sys/class/net/eth9/operstate", "up\n")
    if hwmon:
        write(root, "/sys/class/hwmon/hwmon0/name", "coretemp\n")
        write(root, "/sys/class/hwmon/hwmon0/temp1_input", "51000\n")
        write(root, "/sys/class/hwmon/hwmon0/temp1_label", "Package id 0\n")
    write(root, "/sys/class/drm/card0/device/vendor", "0x10de\n")
    write(root, "/sys/class/drm/card0/device/power/runtime_status", nvidia + "\n")
    os.makedirs(root + "/sys/bus/pci/drivers/nvidia", exist_ok=True)
    os.symlink(root + "/sys/bus/pci/drivers/nvidia", root + "/sys/class/drm/card0/device/driver")
    return root

class FakeNvml:
    calls = 0
    def __init__(self, *a, **k): pass
    def __getattr__(self, name):
        def f(*a, **k):
            FakeNvml.calls += 1
            raise RuntimeError("NVML no debía consultarse")
        return f

class CollectorStudio(unittest.TestCase):
    def sampler(self, root):
        mod = load(root)
        if hasattr(mod, "Nvml"):
            mod.Nvml = FakeNvml
        return mod, mod.Sampler()

    def sample(self, s, cfg=None, n=2):
        if cfg: s.command(json.dumps(cfg))
        out = None
        for _ in range(n): out = s.sample()
        return out

    def test_suspended_nvidia_not_queried(self):
        root = tree("suspended")
        try:
            FakeNvml.calls = 0
            mod, s = self.sampler(root)
            out = self.sample(s, {"need": ["gpu"], "rates": {}})
            self.assertEqual(FakeNvml.calls, 0)
            card = [g for g in out["gpus"] if g["id"] == "card0"]
            self.assertEqual(len(card), 1, out["gpus"])
            self.assertEqual(card[0]["driver"], "nvidia")
            self.assertEqual(card[0]["state"], "suspended")
            self.assertIsNone(card[0]["temp"])
        finally: shutil.rmtree(root)

    def test_active_nvidia_is_queried(self):
        root = tree("active")
        try:
            FakeNvml.calls = 0
            mod, s = self.sampler(root)
            try: self.sample(s, {"need": ["gpu"], "rates": {}})
            except RuntimeError: pass
            self.assertGreater(FakeNvml.calls, 0)   # control: the fake would have noticed a query
        finally: shutil.rmtree(root)

    def test_missing_sensors_are_null(self):
        root = tree(hwmon=False)
        try:
            mod, s = self.sampler(root)
            out = self.sample(s, {"need": ["temps", "fans", "power", "battery"], "rates": {}})
            self.assertEqual(out["temps"], [])
            self.assertEqual(out["fans"], [])
            self.assertIsNone(out["power"]) if not isinstance(out["power"], dict) else self.assertIsNone(out["power"].get("cpu"))
            self.assertEqual(out["battery"], [])
        finally: shutil.rmtree(root)

    def test_real_zero_stays_zero(self):
        root = tree(idle=True)
        try:
            mod, s = self.sampler(root)
            out = self.sample(s, {"need": ["cpu"], "rates": {}}, n=2)
            self.assertEqual(out["cpu"]["total"], 0)
        finally: shutil.rmtree(root)

    def test_need_restricts_reads(self):
        root = tree()
        try:
            mod, s = self.sampler(root)
            opened = []
            real = mod.read
            mod.read = lambda path, *a, **k: (opened.append(path), real(path, *a, **k))[1]
            self.sample(s, {"need": ["mem", "net"], "rates": {}})
            self.assertFalse([p for p in opened if "hwmon" in p or "/drm/" in p or p.endswith("/proc/stat")], opened)
            self.assertTrue([p for p in opened if p.endswith("meminfo")])
        finally: shutil.rmtree(root)

    def test_rates_reuse_cached_values(self):
        root = tree()
        try:
            mod, s = self.sampler(root)
            s.command(json.dumps({"need": ["mem"], "rates": {"mem": 60000}}))
            a = s.sample()
            write(root, "/proc/meminfo", "MemTotal: 8000000 kB\nMemAvailable: 1000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n")
            b = s.sample()
            self.assertEqual(a["mem"]["used"], b["mem"]["used"])
        finally: shutil.rmtree(root)

class AmdSleep(unittest.TestCase):
    """An idle AMD GPU must get more than 5 s without sensor reads, or the driver never lets it sleep."""
    D = "/sys/bus/pci/devices/0000:03:00.0"
    SENSORS = ("gpu_busy_percent", "temp1_input", "temp2_input", "power1_average", "freq1_input", "mem_info_vram_used")

    def setUp(self):
        self.root = root = tree(nvidia="suspended"); self.addCleanup(shutil.rmtree, root)
        shutil.rmtree(root + "/sys/class/drm")
        for rel, v in {"vendor": "0x1002", "power/runtime_status": "active", "power/control": "auto", "gpu_busy_percent": "0", "mem_info_vram_used": "11",
                       "mem_info_vram_total": "6000", "hwmon/hwmon5/name": "amdgpu", "hwmon/hwmon5/temp1_input": "50000", "hwmon/hwmon5/temp1_label": "edge",
                       "hwmon/hwmon5/temp2_input": "52000", "hwmon/hwmon5/temp2_label": "junction", "hwmon/hwmon5/power1_average": "11000000",
                       "hwmon/hwmon5/freq1_input": "300000000"}.items(): self.put(rel, v)
        os.makedirs(root + "/sys/bus/pci/drivers/amdgpu"); os.symlink(root + "/sys/bus/pci/drivers/amdgpu", root + self.D + "/driver")
        os.makedirs(root + "/sys/class/drm/card1"); os.symlink(root + self.D, root + "/sys/class/drm/card1/device")
        os.symlink(root + self.D + "/hwmon/hwmon5", root + "/sys/class/hwmon/hwmon5"); os.symlink(root + self.D, root + self.D + "/hwmon/hwmon5/device")
        self.start()

    def start(self, cfg=None):
        self.mod = mod = load(self.root); self.now = 1000.0; self.log = []
        self.s = mod.Sampler(); real = mod.read
        def spy(path, *a, **k):
            if "0000:03:00.0" in os.path.realpath(self.root + path) and os.path.basename(path) in self.SENSORS: self.log.append(self.now)
            return real(path, *a, **k)
        mod.read = spy
        class T:                    # simulated clock
            monotonic = staticmethod(lambda: self.now); time = staticmethod(lambda: self.now)
        mod.time = T
        self.s.command(json.dumps(cfg or {"interval": 1000, "procs": False, "rory": False, "need": ["cpu", "gpu", "mem", "temps"],
                                          "rates": {"cpu": 1000, "gpu": 2000, "mem": 1000, "temps": 1000}}))

    def put(self, rel, v): write(self.root, self.D + "/" + rel, v + "\n")

    def run_for(self, seconds, step=1.0):
        out = []
        for _ in range(int(seconds / step)):
            self.now += step; o = self.s.sample(); g = (o["gpus"] or [None])[0]
            out.append((g, {t["label"]: t["value"] for t in o["temps"] if t["chip"] == "amdgpu"}))
        return out

    def gaps(self): L = sorted(set(self.log)); return [round(b - a, 1) for a, b in zip(L, L[1:])]

    def test_busy_keeps_normal_pace(self):
        self.put("gpu_busy_percent", "40"); out = self.run_for(20)
        self.assertEqual(set(self.gaps()), {1.0}); self.assertEqual(out[-1][0]["util"], 40); self.assertEqual(out[-1][1]["edge"], 50)

    def test_idle_leaves_room_to_sleep_and_keeps_values(self):
        out = self.run_for(40); self.assertEqual(max(self.gaps()), 8.0); self.assertGreaterEqual(self.gaps().count(8.0), 3)
        for g, t in out[3:]: self.assertEqual((g["state"], g["util"], g["temp"], g["power"], t["edge"]), ("active", 0, 50, 11, 50))

    def test_after_hold_everything_is_refreshed_together(self):
        self.run_for(6); self.put("hwmon/hwmon5/temp1_input", "61000"); self.put("hwmon/hwmon5/power1_average", "12000000")
        g, t = self.run_for(9)[-1]; self.assertEqual((g["temp"], g["power"], t["edge"]), (61, 12, 61))

    def test_all_paces(self):
        for interval, rates in ((1000, {}), (2000, {"gpu": 2000, "temps": 2000}), (250, {"gpu": 250, "temps": 250}), (5000, {"gpu": 5000, "temps": 5000})):
            for need in (["gpu"], ["temps"], ["gpu", "temps"], None):
                self.start({"interval": interval, "procs": False, "rory": False, "need": need, "rates": rates}); self.run_for(60, interval / 1000)
                self.assertGreater(max(self.gaps()), 5, (interval, need)); self.assertLessEqual(max(self.gaps()), 10, (interval, need))

    def test_asleep_reads_nothing_and_says_so(self):
        self.run_for(6); self.put("power/runtime_status", "suspended"); self.log.clear(); out = self.run_for(30)
        self.assertEqual(self.log, []); g, t = out[-1]
        self.assertEqual((g["state"], g["util"], g["temp"], g["power"], g["memUsed"], g["memTotal"], t), ("suspended", None, None, None, None, 6000, {}))

    def test_asleep_from_the_start(self):
        self.put("power/runtime_status", "suspended"); self.start(); out = self.run_for(5); self.assertEqual(self.log, []); self.assertEqual(out[-1][0]["state"], "suspended")

    def test_wakes_to_normal_pace_at_once(self):
        self.run_for(6); self.put("power/runtime_status", "suspended"); self.run_for(5)
        self.put("power/runtime_status", "active"); self.put("gpu_busy_percent", "70"); self.log.clear(); out = self.run_for(10)
        self.assertEqual((out[0][0]["state"], out[0][0]["util"], out[0][1]["edge"]), ("active", 70, 50)); self.assertEqual(set(self.gaps()), {1.0})

    def test_work_starting_during_hold(self):
        self.run_for(5); self.put("gpu_busy_percent", "90"); out = self.run_for(9); self.assertEqual(out[-1][0]["util"], 90)
        self.log.clear(); self.run_for(10); self.assertEqual(set(self.gaps()), {1.0})

    def test_missing_sensor_is_unavailable_not_zero(self):
        self.put("gpu_busy_percent", "30"); self.run_for(3)
        for f in ("gpu_busy_percent", "hwmon/hwmon5/temp1_input", "hwmon/hwmon5/temp2_input", "hwmon/hwmon5/power1_average"): os.unlink(self.root + self.D + "/" + f)
        g, t = self.run_for(3)[-1]; self.assertEqual((g["state"], g["util"], g["temp"], g["power"], t), ("unavailable", None, None, None, {}))

    def test_gpu_that_cannot_sleep_is_untouched(self):
        self.put("power/control", "on"); self.start(); self.run_for(20); self.assertEqual(set(self.gaps()), {1.0})

class CollectorLive(unittest.TestCase):
    def test_memory_matches_proc(self):
        os.environ["RORY_SYSMON_ROOT"] = ""
        mod = load("")
        s = mod.Sampler(); s.command(json.dumps({"need": ["mem"], "rates": {}}))
        out = s.sample()
        info = {l.split(":")[0]: int(l.split()[1]) * 1024 for l in open("/proc/meminfo")}
        self.assertEqual(out["mem"]["total"], info["MemTotal"])
        self.assertLess(abs(out["mem"]["used"] - (info["MemTotal"] - info["MemAvailable"])), 64 * 1024 * 1024)

if __name__ == "__main__":
    unittest.main(verbosity=1)
