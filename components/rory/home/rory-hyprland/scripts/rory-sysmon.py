#!/usr/bin/env python3
"""Rory System Monitor backend.

One long-lived process started by Quickshell only while the monitor (or its
desktop overlay) is visible. It reads /proc and /sys directly and writes one
JSON document per sample on stdout. It never invents values: a metric that the
hardware or the drivers do not expose is reported as null together with a
reason in "notes".

Commands arrive on stdin as JSON lines, for example:
    {"interval": 1000, "procs": true, "procEvery": 2, "rory": true, "gpuEvery": 2}

The NVIDIA GPU of hybrid laptops is only queried (through NVML, no external
command) while the kernel reports it as runtime-active, so opening the monitor
never wakes a suspended dedicated GPU.

An AMD GPU with runtime power management falls asleep after 5 s without sensor
reads, and every successful read restarts that count. SleepGate spaces them out
while it has no work, so watching it does not keep it awake.
"""

import ctypes
import json
import os
import select
import sys
import time

# Tests point RORY_SYSMON_ROOT at a fake /proc + /sys tree; normal use reads the real ones.
ROOT = os.environ.get("RORY_SYSMON_ROOT", "").rstrip("/")


def P(path):
    if ROOT and path.startswith(("/proc", "/sys")) and not path.startswith(ROOT):
        return ROOT + path
    return path


def listdir(path):
    return os.listdir(P(path))


def exists(path):
    return os.path.exists(P(path))


def realpath(path):
    real = os.path.realpath(P(path))
    return real[len(ROOT):] if ROOT and real.startswith(ROOT) else real


CLK = os.sysconf("SC_CLK_TCK")
PAGE = os.sysconf("SC_PAGE_SIZE")
SELF = os.getpid()

REAL_FS = {"ext2", "ext3", "ext4", "btrfs", "xfs", "f2fs", "vfat", "exfat", "ntfs", "ntfs3",
           "fuseblk", "zfs", "bcachefs", "jfs", "reiserfs", "hfsplus"}


def read(path, default=None):
    try:
        with open(P(path), "r", encoding="utf-8", errors="replace") as handle:
            return handle.read().strip()
    except OSError:
        return default


def read_int(path, default=None):
    value = read(path)
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


# ── CPU ──────────────────────────────────────────────────────────────────

def cpu_times():
    result = {}
    for line in (read("/proc/stat", "") or "").splitlines():
        if not line.startswith("cpu"):
            break
        parts = line.split()
        values = [int(v) for v in parts[1:9]]
        idle = values[3] + values[4]
        result[parts[0]] = (sum(values), idle)
    return result


def cpu_static():
    model, cores = "", set()
    for line in (read("/proc/cpuinfo", "") or "").splitlines():
        if line.startswith("model name") and not model:
            model = line.split(":", 1)[1].strip()
        if line.startswith("core id"):
            cores.add(line.split(":", 1)[1].strip())
    threads = sum(1 for line in (read("/proc/stat", "") or "").splitlines() if line[:3] == "cpu" and line[3:4].isdigit()) \
        or os.cpu_count() or 1
    vendor = "Intel" if "Intel" in model else "AMD" if "AMD" in model else ""
    base = "/sys/devices/system/cpu/cpu0/cpufreq/"
    return {
        "model": model or "Procesador", "vendor": vendor, "threads": threads,
        "cores": len(cores) or threads,
        "freqMin": (read_int(base + "cpuinfo_min_freq") or 0) // 1000 or None,
        "freqMax": (read_int(base + "cpuinfo_max_freq") or 0) // 1000 or None,
        "governor": read(base + "scaling_governor"),
        "driver": read(base + "scaling_driver"),
    }


def cpu_freqs(threads):
    freqs = []
    for index in range(threads):
        value = read_int(f"/sys/devices/system/cpu/cpu{index}/cpufreq/scaling_cur_freq")
        freqs.append(round(value / 1000) if value else None)
    return freqs


# ── Sensors ──────────────────────────────────────────────────────────────

def block_of(hwmon_path):
    """Block device (nvme0n1, sda…) a disk sensor belongs to, or None."""
    device = realpath(hwmon_path + "/device")
    for sub in ("block", "nvme"):
        try:
            names = sorted(listdir(device + "/" + sub))
        except OSError:
            continue
        for name in names:
            if sub == "block":
                return name
            try:
                blocks = sorted(b for b in listdir(device + "/nvme/" + name) if b.startswith(name + "n"))
            except OSError:
                blocks = []
            if blocks:
                return blocks[0]
    try:
        blocks = sorted(b for b in listdir(device) if b.startswith("nvme") and "n" in b[4:])
        if blocks:
            return blocks[0]
    except OSError:
        pass
    return None


def hwmon_chips():
    chips = []
    base = "/sys/class/hwmon"
    try:
        entries = sorted(listdir(base))
    except OSError:
        return chips
    for entry in entries:
        path = os.path.join(base, entry)
        name = read(os.path.join(path, "name"), entry)
        try:
            files = listdir(path)
        except OSError:
            continue
        sensors, fans = [], []
        for file in sorted(files):
            if file.startswith("temp") and file.endswith("_input"):
                key = file[:-6]
                label = read(os.path.join(path, key + "_label")) or key
                crit = read_int(os.path.join(path, key + "_crit"))
                high = read_int(os.path.join(path, key + "_max"))
                sensors.append({"path": os.path.join(path, file), "label": label,
                                "crit": crit / 1000 if crit and crit < 200000 else None,
                                "high": high / 1000 if high and high < 200000 else None})
            elif file.startswith("fan") and file.endswith("_input"):
                key = file[:-6]
                fans.append({"path": os.path.join(path, file), "label": read(os.path.join(path, key + "_label")) or key})
        if sensors or fans:
            disk = block_of(path) if name in ("nvme", "drivetemp") else None
            chips.append({"chip": name, "sensors": sensors, "fans": fans, "disk": disk,
                          "device": realpath(path + "/device") if name == "amdgpu" else None})
    return chips


def read_fans(chips):
    fans = []
    for chip in chips:
        for fan in chip["fans"]:
            value = read_int(fan["path"])
            if value is not None and 0 <= value < 100000:
                fans.append({"chip": chip["chip"], "label": fan["label"], "rpm": value})
    return fans


CHIP_NAMES = {
    "coretemp": "Procesador", "k10temp": "Procesador", "zenpower": "Procesador",
    "acpitz": "Placa (ACPI)", "pch_skylake": "Chipset", "pch_cannonlake": "Chipset",
    "nvme": "SSD NVMe", "amdgpu": "GPU AMD", "iwlwifi_1": "Wi-Fi", "drivetemp": "Disco",
    "thinkpad": "Placa", "dell_smm": "Placa", "BAT1": "Batería", "BAT0": "Batería",
}


def read_temps(chips, gate=None):
    temps = []
    for chip in chips:
        mode = gate.mode(chip.get("device")) if gate else "read"
        if mode == "asleep":
            continue
        if mode == "hold":
            temps.extend(gate.temps.get(chip["device"], []))
            continue
        first = len(temps)
        for sensor in chip["sensors"]:
            value = read_int(sensor["path"])
            if value is None:
                continue
            celsius = value / 1000
            if celsius <= -100 or celsius > 150:
                continue
            temps.append({"chip": chip["chip"], "group": CHIP_NAMES.get(chip["chip"], chip["chip"]),
                          "label": sensor["label"], "value": round(celsius, 1),
                          "crit": sensor["crit"], "high": sensor["high"], "disk": chip.get("disk")})
        if gate and chip.get("device"):
            gate.temps[chip["device"]] = temps[first:]
    return temps


# ── GPUs ─────────────────────────────────────────────────────────────────

class Nvml:
    """Minimal NVML binding. Loaded lazily; returns None for unavailable fields."""

    class Utilization(ctypes.Structure):
        _fields_ = [("gpu", ctypes.c_uint), ("memory", ctypes.c_uint)]

    class Memory(ctypes.Structure):
        _fields_ = [("total", ctypes.c_ulonglong), ("free", ctypes.c_ulonglong), ("used", ctypes.c_ulonglong)]

    def __init__(self):
        self.lib = None
        for name in ("libnvidia-ml.so.1", "libnvidia-ml.so"):
            try:
                self.lib = ctypes.CDLL(name)
                break
            except OSError:
                continue

    def query(self, bus_id):
        if not self.lib:
            return None
        lib = self.lib
        if lib.nvmlInit_v2() != 0:
            return None
        try:
            handle = ctypes.c_void_p()
            pci = ctypes.create_string_buffer(bus_id.encode())
            if lib.nvmlDeviceGetHandleByPciBusId_v2(pci, ctypes.byref(handle)) != 0:
                if lib.nvmlDeviceGetHandleByIndex_v2(0, ctypes.byref(handle)) != 0:
                    return None
            out = {}
            name = ctypes.create_string_buffer(96)
            if lib.nvmlDeviceGetName(handle, name, 96) == 0:
                out["name"] = name.value.decode(errors="replace")
            util = Nvml.Utilization()
            out["util"] = util.gpu if lib.nvmlDeviceGetUtilizationRates(handle, ctypes.byref(util)) == 0 else None
            mem = Nvml.Memory()
            if lib.nvmlDeviceGetMemoryInfo(handle, ctypes.byref(mem)) == 0:
                out["memUsed"], out["memTotal"] = mem.used, mem.total
            value = ctypes.c_uint()
            out["temp"] = value.value if lib.nvmlDeviceGetTemperature(handle, 0, ctypes.byref(value)) == 0 else None
            out["power"] = value.value / 1000 if lib.nvmlDeviceGetPowerUsage(handle, ctypes.byref(value)) == 0 else None
            out["freq"] = value.value if lib.nvmlDeviceGetClockInfo(handle, 0, ctypes.byref(value)) == 0 else None
            out["freqMax"] = value.value if lib.nvmlDeviceGetMaxClockInfo(handle, 0, ctypes.byref(value)) == 0 else None
            out["memFreq"] = value.value if lib.nvmlDeviceGetClockInfo(handle, 2, ctypes.byref(value)) == 0 else None
            return out
        except Exception:  # noqa: BLE001 - a driver mismatch must not stop the monitor
            return None
        finally:
            lib.nvmlShutdown()


def pci_name(device_path):
    vendor = read(os.path.join(device_path, "vendor"), "")
    return {"0x8086": "Intel", "0x1002": "AMD", "0x10de": "NVIDIA"}.get(vendor, vendor)


def detect_gpus():
    gpus, seen = [], set()
    base = "/sys/class/drm"
    try:
        cards = sorted(e for e in listdir(base) if e.startswith("card") and "-" not in e)
    except OSError:
        cards = []
    for card in cards:
        device = realpath(os.path.join(base, card, "device"))
        if device in seen:
            continue
        seen.add(device)
        driver = os.path.basename(realpath(os.path.join(device, "driver"))) if exists(os.path.join(device, "driver")) else ""
        vendor = pci_name(device)
        boot_vga = read(os.path.join(device, "boot_vga")) == "1"
        integrated = vendor == "Intel" or (vendor == "AMD" and boot_vga and not exists(os.path.join(device, "mem_info_vram_total")))
        gpus.append({
            "id": card, "device": device, "bus": os.path.basename(device), "vendor": vendor, "driver": driver,
            "kind": "integrated" if integrated else "dedicated",
            "card": os.path.join(base, card),
        })
    return gpus


class SleepGate:
    """Decides, once per tick, whether each AMD GPU that can sleep may be read.

    read    working, just woken or not yet known to be idle: normal pace
    hold    idle: its sensors are left alone for HOLD s and the last values stay
    asleep  runtime-suspended: only runtime_status is read, which neither wakes
            the GPU nor restarts its autosuspend count
    """
    HOLD = 8.0          # longer than the driver's 5 s autosuspend delay
    IDLE_READS = 3      # consecutive 0 % reads before holding

    def __init__(self, gpus):
        self.state = {}
        self.temps = {}
        for gpu in gpus:
            power = os.path.join(gpu["device"], "power")
            if gpu["driver"] == "amdgpu" and read(os.path.join(power, "control")) == "auto":
                self.state[gpu["device"]] = {"mode": "read", "idle": 0, "until": 0.0, "read": None}

    def mode(self, device):
        return self.state[device]["mode"] if device in self.state else "read"

    def step(self, now, due):
        """Updates every GPU. True when a hold has just ended: read everything now."""
        refresh = False
        for device, st in self.state.items():
            status = read(os.path.join(device, "power", "runtime_status"))
            if status in ("suspended", "suspending"):
                st.update(mode="asleep", idle=0, until=0.0, read=None)
                self.temps.pop(device, None)
                continue
            if st["mode"] == "hold" and now < st["until"]:
                continue
            ended = st["mode"] == "hold"
            woke = st["mode"] == "asleep"
            if not (due or ended or woke):
                continue
            busy = read_int(os.path.join(device, "gpu_busy_percent"))
            st["idle"] = st["idle"] + 1 if busy == 0 else 0
            st.update(mode="read", read=now)
            refresh = refresh or ended or woke
        return refresh

    def settle(self, now):
        """After the readings of this tick: start holding the GPUs that are idle."""
        for st in self.state.values():
            if st["mode"] == "read" and st["idle"] >= self.IDLE_READS and st["read"] == now:
                st.update(mode="hold", until=now + self.HOLD)


class GpuReader:
    def __init__(self):
        self.gpus = detect_gpus()
        self.gate = SleepGate(self.gpus)
        self.nvml = None
        self.rc6 = {}
        self.last = {}

    def sample(self, now):
        result = []
        for gpu in self.gpus:
            entry = {"id": gpu["id"], "vendor": gpu["vendor"], "driver": gpu["driver"], "kind": gpu["kind"],
                     "name": None, "state": "active", "util": None, "utilSource": None, "freq": None,
                     "freqMax": None, "memUsed": None, "memTotal": None, "temp": None, "power": None, "note": ""}
            runtime = read(os.path.join(gpu["device"], "power", "runtime_status"))
            entry["runtime"] = runtime
            if gpu["driver"] == "i915" or gpu["driver"] == "xe":
                entry["name"] = "Intel HD/UHD/Iris (" + gpu["driver"] + ")"
                card = gpu["card"]
                entry["freq"] = read_int(card + "/gt_act_freq_mhz") or read_int(card + "/device/tile0/gt0/freq0/act_freq")
                entry["freqMax"] = read_int(card + "/gt_max_freq_mhz") or read_int(card + "/device/tile0/gt0/freq0/max_freq")
                residency = read_int(card + "/power/rc6_residency_ms") or read_int(card + "/gt/gt0/rc6_residency_ms") \
                    or read_int(card + "/device/tile0/gt0/gtidle/idle_residency_ms")
                if residency is not None:
                    previous = self.rc6.get(gpu["id"])
                    self.rc6[gpu["id"]] = (now, residency)
                    if previous and now > previous[0]:
                        idle = (residency - previous[1]) / ((now - previous[0]) * 1000)
                        entry["util"] = round(max(0.0, min(1.0, 1 - idle)) * 100, 1)
                        entry["utilSource"] = "estimada por residencia RC6"
                entry["note"] = "Usa memoria compartida del sistema (sin VRAM propia)."
            elif gpu["driver"] == "amdgpu":
                dev = gpu["device"]
                entry["name"] = "AMD Radeon"
                mode = self.gate.mode(dev)
                cached = self.last.get(gpu["id"], {})
                if mode == "asleep":
                    entry.update(state="suspended", util=None, memTotal=cached.get("memTotal"),
                                 utilSource="GPU en reposo (D3): no se consulta para no despertarla")
                    result.append(entry)
                    continue
                if mode == "hold" and cached:
                    entry.update(cached, runtime=runtime)
                    entry["note"] = "Sin trabajo: se consulta cada 8 s para que pueda dormirse."
                    result.append(entry)
                    continue
                entry["util"] = read_int(dev + "/gpu_busy_percent")
                entry["utilSource"] = "gpu_busy_percent" if entry["util"] is not None else None
                entry["memUsed"] = read_int(dev + "/mem_info_vram_used")
                entry["memTotal"] = read_int(dev + "/mem_info_vram_total")
                hw = os.path.join(dev, "hwmon")
                if os.path.isdir(P(hw)):
                    for chip in listdir(hw):
                        p = os.path.join(hw, chip)
                        temp = read_int(p + "/temp1_input")
                        entry["temp"] = temp / 1000 if temp else None
                        power = read_int(p + "/power1_average") or read_int(p + "/power1_input")
                        entry["power"] = power / 1e6 if power else None
                        freq = read_int(p + "/freq1_input")
                        entry["freq"] = round(freq / 1e6) if freq else None
                if entry["util"] is None and entry["temp"] is None:
                    entry["state"] = "unavailable"
                    entry["note"] = "La GPU no entrega lecturas en este momento."
                else:
                    self.last[gpu["id"]] = dict(entry)
                if gpu["kind"] == "integrated":
                    entry["note"] = "GPU integrada: la VRAM indicada es la reserva de memoria del sistema."
            elif gpu["vendor"] == "NVIDIA":
                entry["name"] = "NVIDIA"
                if runtime == "suspended":
                    entry["state"] = "suspended"
                    entry["util"] = 0
                    entry["utilSource"] = "GPU en reposo (D3): no se consulta para no despertarla"
                    cached = self.last.get(gpu["id"], {})
                    entry["name"] = cached.get("name", "NVIDIA")
                    entry["memTotal"] = cached.get("memTotal")
                elif gpu["driver"] != "nvidia":
                    entry["state"] = "unavailable"
                    entry["note"] = "Controlador " + (gpu["driver"] or "desconocido") + ": sin métricas de NVML."
                else:
                    if self.nvml is None:
                        self.nvml = Nvml()
                    data = self.nvml.query(gpu["bus"])
                    if data:
                        entry.update({k: v for k, v in data.items() if k in entry or k == "memFreq"})
                        entry["utilSource"] = "NVML"
                        self.last[gpu["id"]] = data
                        if data.get("power") is None:
                            entry["note"] = "Este modelo no informa el consumo eléctrico."
                    else:
                        entry["state"] = "unavailable"
                        entry["note"] = "NVML no disponible."
            else:
                entry["name"] = gpu["vendor"] or gpu["id"]
                entry["state"] = "unavailable"
                entry["note"] = "Controlador sin métricas conocidas."
            result.append(entry)
        return result


# ── Memory, storage, network, battery ────────────────────────────────────

def memory():
    info = {}
    for line in (read("/proc/meminfo", "") or "").splitlines():
        key, _, rest = line.partition(":")
        try:
            info[key] = int(rest.split()[0]) * 1024
        except (IndexError, ValueError):
            pass
    total, available = info.get("MemTotal", 0), info.get("MemAvailable", 0)
    return {"total": total, "available": available, "used": total - available,
            "cached": info.get("Cached", 0) + info.get("SReclaimable", 0), "buffers": info.get("Buffers", 0),
            "swapTotal": info.get("SwapTotal", 0), "swapUsed": info.get("SwapTotal", 0) - info.get("SwapFree", 0),
            "zswap": info.get("Zswap")}


def disk_counters():
    """Bytes read/written per whole disk and per partition (sysfs block names)."""
    result = {}
    for line in (read("/proc/diskstats", "") or "").splitlines():
        parts = line.split()
        if len(parts) < 14:
            continue
        name = parts[2]
        if name.startswith(("loop", "ram", "zram", "dm-", "md")):
            continue
        if exists("/sys/block/" + name):
            parent = None
        elif exists("/sys/class/block/" + name + "/partition"):
            parent = os.path.basename(os.path.dirname(realpath("/sys/class/block/" + name)))
        else:
            continue
        result[name] = (int(parts[5]) * 512, int(parts[9]) * 512, parent)
    return result


def filesystems():
    result, seen = [], set()
    for line in (read("/proc/mounts", "") or "").splitlines():
        parts = line.split()
        if len(parts) < 3 or parts[2] not in REAL_FS:
            continue
        mount = parts[1].replace("\\040", " ")
        try:
            dev = os.stat(mount).st_dev
            if dev in seen and parts[2] != "btrfs":
                continue
            stat = os.statvfs(mount)
        except OSError:
            continue
        key = (parts[0], stat.f_blocks)
        if key in seen:
            continue
        seen.add(key)
        seen.add(dev)
        total = stat.f_blocks * stat.f_frsize
        if total <= 0:
            continue
        avail = stat.f_bavail * stat.f_frsize
        block = os.path.basename(parts[0]) if parts[0].startswith("/dev/") else ""
        disk = block
        if block and exists("/sys/class/block/" + block + "/partition"):
            disk = os.path.basename(os.path.dirname(realpath("/sys/class/block/" + block)))
        result.append({"mount": mount, "device": parts[0], "type": parts[2], "total": total,
                       "avail": avail, "used": total - stat.f_bfree * stat.f_frsize, "block": block, "disk": disk})
    return result


def net_counters():
    result = {}
    for line in (read("/proc/net/dev", "") or "").splitlines()[2:]:
        name, _, rest = line.partition(":")
        name = name.strip()
        if name == "lo":
            continue
        parts = rest.split()
        if len(parts) >= 9:
            result[name] = (int(parts[0]), int(parts[8]))
    return result


def batteries():
    result = []
    base = "/sys/class/power_supply"
    try:
        entries = sorted(listdir(base))
    except OSError:
        return result
    for entry in entries:
        path = os.path.join(base, entry)
        if read(path + "/type") != "Battery" or read(path + "/scope") == "Device":
            continue
        power = read_int(path + "/power_now")
        current, voltage = read_int(path + "/current_now"), read_int(path + "/voltage_now")
        watts = power / 1e6 if power is not None else (current * voltage / 1e12 if current is not None and voltage else None)
        full = read_int(path + "/energy_full") or read_int(path + "/charge_full")
        design = read_int(path + "/energy_full_design") or read_int(path + "/charge_full_design")
        now_e = read_int(path + "/energy_now")
        if now_e is None and read_int(path + "/charge_now") is not None and voltage:
            now_e = read_int(path + "/charge_now") * voltage / 1e6
        temp = read_int(path + "/temp")
        status = read(path + "/status", "Unknown")
        remaining = None
        if watts and watts > 0.05 and now_e and status == "Discharging":
            remaining = round(now_e / 1e6 / watts * 3600)
        result.append({
            "name": entry, "status": status, "capacity": read_int(path + "/capacity"),
            "power": round(watts, 2) if watts is not None else None,
            "voltage": round(voltage / 1e6, 2) if voltage else None,
            "health": round(full / design * 100, 1) if full and design else None,
            "cycles": read_int(path + "/cycle_count"),
            "temp": temp / 10 if temp is not None else None,
            "remaining": remaining,
            "model": read(path + "/model_name"),
        })
    for entry in entries:
        path = os.path.join(base, entry)
        if read(path + "/type") == "Mains":
            for item in result:
                item["ac"] = read(path + "/online") == "1"
    return result


class Rapl:
    """CPU package energy (intel-rapl). Since Linux 5.10 it is root-only on most
    systems: then it is reported as unavailable, never estimated."""

    def __init__(self):
        self.path = None
        self.prev = None
        try:
            for zone in sorted(listdir("/sys/class/powercap")):
                base = "/sys/class/powercap/" + zone
                if zone.count(":") == 1 and read(base + "/name") == "package-0" and read_int(base + "/energy_uj") is not None:
                    self.path = base
                    self.max = read_int(base + "/max_energy_range_uj") or 2 ** 32
                    break
        except OSError:
            pass

    def watts(self, now):
        if not self.path:
            return None
        energy = read_int(self.path + "/energy_uj")
        if energy is None:
            return None
        previous, self.prev = self.prev, (now, energy)
        if not previous or now <= previous[0]:
            return None
        delta = energy - previous[1]
        if delta < 0:
            delta += self.max
        return round(delta / 1e6 / (now - previous[0]), 2)


def process_count():
    try:
        return sum(1 for entry in listdir("/proc") if entry.isdigit())
    except OSError:
        return None


# ── Processes ────────────────────────────────────────────────────────────

def boot_time():
    for line in (read("/proc/stat", "") or "").splitlines():
        if line.startswith("btime"):
            return int(line.split()[1])
    return 0


def scan_processes():
    result = {}
    for pid in listdir("/proc"):
        if not pid.isdigit():
            continue
        try:
            with open(f"/proc/{pid}/stat", "rb") as handle:
                raw = handle.read().decode(errors="replace")
            close = raw.rfind(")")
            comm = raw[raw.find("(") + 1:close]
            fields = raw[close + 2:].split()
            ticks = int(fields[11]) + int(fields[12])
            ppid = int(fields[1])
            rss = int(fields[21]) * PAGE
            result[int(pid)] = {"comm": comm, "ticks": ticks, "ppid": ppid, "rss": rss}
        except (OSError, ValueError, IndexError):
            continue
    return result


def cmdline(pid):
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as handle:
            return handle.read().replace(b"\0", b" ").decode(errors="replace").strip()
    except OSError:
        return ""


def thread_ticks(pid):
    result = {}
    try:
        tasks = os.listdir(f"/proc/{pid}/task")
    except OSError:
        return result
    for tid in tasks:
        try:
            with open(f"/proc/{pid}/task/{tid}/stat", "rb") as handle:
                raw = handle.read().decode(errors="replace")
            close = raw.rfind(")")
            comm = raw[raw.find("(") + 1:close]
            fields = raw[close + 2:].split()
            result[int(tid)] = (comm, int(fields[11]) + int(fields[12]))
        except (OSError, ValueError, IndexError):
            continue
    return result


HYPR = ("Hyprland", "hyprland", "xdg-desktop-portal-hyprland", "hypridle", "hyprlock", "hyprpaper",
        "hyprpolkitagent", "hyprsunset", "start-hyprland", "Xwayland", "aquamarine")


def classify(pid, info, cmd, rory_qs):
    """Returns (group, role) for a process that belongs to Rory or Hyprland."""
    if pid == SELF:
        return "monitor", "Rory System Monitor (este muestreo)"
    if ("qs " in cmd + " " or "quickshell" in cmd) and "rory-hyprland" in cmd:
        return "rory", "Quickshell · Rory Desktop Studio"
    if ("qs " in cmd + " " or "quickshell" in cmd) and "crimson-noir" in cmd:
        return "phone", "Quickshell · Teléfono"
    if info["comm"] == "cava" or cmd.startswith("cava ") or "/cava " in cmd:
        return "cava", "CAVA (captura de audio)"
    if info["comm"] in HYPR or info["comm"].startswith("xdg-desktop-por") and "hyprland" in cmd \
            or os.path.basename(cmd.split(" ")[0]) in HYPR:
        return "hyprland", info["comm"]
    if "rory-hyprland/scripts" in cmd or "crimson-noir" in cmd:
        return "aux", os.path.basename(cmd.split(" ")[1]) if " " in cmd else info["comm"]
    if info["ppid"] in rory_qs:
        return "aux", info["comm"]
    return None, None


GROUP_LABELS = {
    "rory": "Quickshell · Rory", "phone": "Teléfono", "cava": "CAVA y visualizadores",
    "aux": "Servicios auxiliares", "monitor": "Monitor", "hyprland": "Hyprland",
}


# Sensor categories. "need" (list) limits sampling to them; absent = everything,
# as the monitor window and the original overlay expect. "rates" gives each
# category its own period in ms (rounded to the global interval).
CATEGORIES = ("cpu", "freq", "temps", "gpu", "mem", "disk", "fs", "net", "battery", "system", "fans", "power")
EMPTY = {
    "cpu": lambda threads: {"total": None, "threads": [None] * threads, "freq": [None] * threads, "load": [None, None, None]},
    "mem": lambda _: {"total": 0, "available": 0, "used": 0, "cached": 0, "buffers": 0, "swapTotal": 0, "swapUsed": 0, "zswap": None},
}


class Sampler:
    def __init__(self):
        self.static = cpu_static()
        self.chips = hwmon_chips()
        self.gpu = GpuReader()
        self.prev_cpu = cpu_times()
        self.prev_disk = disk_counters()
        self.prev_net = net_counters()
        self.prev_t = time.monotonic()
        self.prev_procs = {}
        self.prev_proc_t = None
        self.prev_threads = {}
        self.cmd_cache = {}
        self.tick = 0
        self.gpu_cache = []
        self.fs_cache = []
        self.config = {"interval": 1000, "procs": True, "procEvery": 2, "rory": True, "gpuEvery": 2,
                       "fsEvery": 10, "top": 12}
        self.need = None
        self.rates = {}
        self.last = {}
        self.cache = {}
        self.rapl = None
        self.prev_part = {}

    def hello(self):
        return {"type": "hello", "cpu": self.static,
                "gpus": [{k: g[k] for k in ("id", "vendor", "driver", "kind", "bus")} for g in self.gpu.gpus],
                "sensors": [{"chip": c["chip"], "count": len(c["sensors"])} for c in self.chips],
                "batteries": [b["name"] for b in batteries()], "pid": SELF,
                "fans": sum(len(c["fans"]) for c in self.chips),
                "rapl": Rapl().path is not None,
                "nvml": bool(Nvml().lib) if any(g["vendor"] == "NVIDIA" for g in self.gpu.gpus) else None}

    def command(self, line):
        try:
            data = json.loads(line)
        except ValueError:
            return
        if isinstance(data, dict):
            for key, value in data.items():
                if key in self.config and isinstance(value, (int, float, bool)):
                    self.config[key] = value
            self.config["interval"] = max(250, min(10000, int(self.config["interval"])))
            if "need" in data:
                need = data["need"]
                self.need = {c for c in need if c in CATEGORIES} if isinstance(need, list) else None
            if isinstance(data.get("rates"), dict):
                self.rates = {k: max(250, min(600000, int(v))) for k, v in data["rates"].items()
                              if k in CATEGORIES and isinstance(v, (int, float))}

    def due(self, category, now):
        """Whether a category is read in this tick (used + its own period elapsed)."""
        if self.need is not None and category not in self.need:
            return False
        rate = self.rates.get(category)
        last = self.last.get(category)
        if rate and last is not None and (now - last) * 1000 < rate - self.config["interval"] / 2:
            return False
        self.last[category] = now
        return True

    def cmd(self, pid):
        if pid not in self.cmd_cache:
            self.cmd_cache[pid] = cmdline(pid)
        return self.cmd_cache[pid]

    def processes(self, now):
        procs = scan_processes()
        dt = (now - self.prev_proc_t) if self.prev_proc_t else None
        prev = self.prev_procs
        self.prev_procs, self.prev_proc_t = procs, now
        for pid in list(self.cmd_cache):
            if pid not in procs:
                del self.cmd_cache[pid]
        if not dt:
            return None, None
        usage = {}
        for pid, info in procs.items():
            before = prev.get(pid)
            usage[pid] = max(0.0, (info["ticks"] - before["ticks"]) / CLK / dt * 100) if before else 0.0
        top = sorted(procs, key=lambda p: usage[p], reverse=True)[: int(self.config["top"])]
        top_list = [{"pid": p, "name": procs[p]["comm"], "cpu": round(usage[p], 1), "rss": procs[p]["rss"],
                     "cmd": self.cmd(p)[:160]} for p in top]
        mem_top = sorted(procs, key=lambda p: procs[p]["rss"], reverse=True)[:8]
        mem_list = [{"pid": p, "name": procs[p]["comm"], "cpu": round(usage[p], 1), "rss": procs[p]["rss"]} for p in mem_top]
        rory = None
        if self.config["rory"]:
            rory_qs = {pid for pid, info in procs.items()
                       if info["comm"] in ("qs", "quickshell") and "rory-hyprland" in self.cmd(pid)}
            groups = {}
            for pid, info in procs.items():
                if info["comm"] in ("kworker",) or info["ppid"] == 2:
                    continue
                cmd = self.cmd(pid) if (info["comm"] in ("qs", "quickshell", "python3", "python", "cava", "sh", "bash")
                                        or info["comm"] in HYPR or info["comm"].startswith("xdg-desktop-por")
                                        or info["ppid"] in rory_qs or pid == SELF) else ""
                group, role = classify(pid, info, cmd, rory_qs)
                if not group:
                    continue
                g = groups.setdefault(group, {"id": group, "label": GROUP_LABELS[group], "cpu": 0.0, "rss": 0, "procs": []})
                g["cpu"] += usage[pid]
                g["rss"] += info["rss"]
                entry = {"pid": pid, "name": info["comm"], "role": role, "cpu": round(usage[pid], 2), "rss": info["rss"]}
                if group in ("rory", "phone"):
                    entry["threads"] = self.threads(pid, dt)
                g["procs"].append(entry)
            for g in groups.values():
                g["cpu"] = round(g["cpu"], 2)
            own = [g for k, g in groups.items() if k not in ("hyprland",)]
            rory = {"groups": sorted(groups.values(), key=lambda g: list(GROUP_LABELS).index(g["id"])),
                    "total": {"cpu": round(sum(g["cpu"] for g in own), 2), "rss": sum(g["rss"] for g in own),
                              "pids": sum(len(g["procs"]) for g in own)}}
        return {"cpu": top_list, "mem": mem_list, "count": len(procs)}, rory

    def threads(self, pid, dt):
        current = thread_ticks(pid)
        previous = self.prev_threads.get(pid, {})
        self.prev_threads[pid] = current
        named = {}
        for tid, (comm, ticks) in current.items():
            before = previous.get(tid)
            cpu = max(0.0, (ticks - before[1]) / CLK / dt * 100) if before else 0.0
            # Group thread pools (e.g. "QQmlThread", "Thread (pooled)") by name.
            label = comm.rstrip("0123456789#") or comm
            named[label] = named.get(label, 0.0) + cpu
        return sorted(({"name": k, "cpu": round(v, 2)} for k, v in named.items() if v > 0.005),
                      key=lambda t: t["cpu"], reverse=True)[:8]

    def sample(self):
        now = time.monotonic()
        dt = max(1e-3, now - self.prev_t)
        self.prev_t = now
        self.tick += 1
        out = {"type": "sample", "t": time.time(), "interval": self.config["interval"]}
        threads = self.static["threads"]
        cache = self.cache
        legacy = self.need is None and not self.rates
        full = self.need is None

        if self.due("cpu", now):
            cpu = cpu_times()
            span = max(1e-3, now - self.last_cpu) if hasattr(self, "last_cpu") else dt
            self.last_cpu = now

            def usage(key):
                a, b = self.prev_cpu.get(key), cpu.get(key)
                if not a or not b or b[0] <= a[0]:
                    return 0.0
                return round(max(0.0, min(100.0, 100 * (1 - (b[1] - a[1]) / (b[0] - a[0])))), 1)
            entry = {"total": usage("cpu"), "threads": [usage(f"cpu{i}") for i in range(threads)],
                     "load": [float(x) for x in (read("/proc/loadavg", "0 0 0") or "0 0 0").split()[:3]]}
            self.prev_cpu = cpu
            pressure = read("/proc/pressure/cpu")
            if pressure:
                try:
                    entry["pressure"] = float(pressure.split()[1].split("=")[1])
                except (IndexError, ValueError):
                    pass
            cache["cpu"] = entry
        out["cpu"] = dict(cache.get("cpu") or EMPTY["cpu"](threads))
        if self.due("freq", now) or (legacy and "freq" not in cache):
            cache["freq"] = cpu_freqs(threads)
        out["cpu"]["freq"] = cache.get("freq", [None] * threads)

        # The GPU keeps its historical pace (gpuEvery) unless a rate is given.
        gpu_due = self.due("gpu", now) if "gpu" in self.rates or not full else \
            (self.tick == 1 or self.tick % max(1, int(self.config["gpuEvery"])) == 0)
        temps_due = self.due("temps", now)
        # Both categories share one decision per tick about reading each AMD GPU.
        gate = self.gpu.gate
        want_gpu = full or "gpu" in self.need
        want_temps = full or "temps" in self.need
        if (want_gpu or want_temps) and gate.step(now, gpu_due or temps_due):
            gpu_due, temps_due = want_gpu, want_temps
        if temps_due:
            cache["temps"] = read_temps(self.chips, gate)
        out["temps"] = cache.get("temps", [])
        if self.due("fans", now):
            cache["fans"] = read_fans(self.chips)
        out["fans"] = cache.get("fans", [])

        if self.due("mem", now):
            cache["mem"] = memory()
        out["mem"] = cache.get("mem") or EMPTY["mem"](0)

        if gpu_due:
            self.gpu_cache = self.gpu.sample(now)
        out["gpus"] = self.gpu_cache
        gate.settle(now)

        if self.due("disk", now):
            disks = disk_counters()
            span = max(1e-3, now - getattr(self, "last_disk", now - dt))
            self.last_disk = now
            rows = [{"name": n, "read": max(0, (v[0] - self.prev_disk.get(n, v)[0]) / span),
                     "write": max(0, (v[1] - self.prev_disk.get(n, v)[1]) / span), "parent": v[2]} for n, v in disks.items()]
            self.prev_disk = disks
            cache["disks"] = [{"name": r["name"], "read": r["read"], "write": r["write"]} for r in rows if not r["parent"]]
            cache["parts"] = [r for r in rows if r["parent"]]
        out["disks"] = cache.get("disks", [])
        out["parts"] = cache.get("parts", [])
        fs_due = self.due("fs", now) if "fs" in self.rates or not full else \
            (self.tick == 1 or self.tick % max(1, int(self.config["fsEvery"])) == 0)
        if fs_due:
            self.fs_cache = filesystems()
        out["fs"] = self.fs_cache

        if self.due("net", now):
            net = net_counters()
            span = max(1e-3, now - getattr(self, "last_net", now - dt))
            self.last_net = now
            cache["net"] = [{"name": n, "rx": max(0, (v[0] - self.prev_net.get(n, v)[0]) / span),
                             "tx": max(0, (v[1] - self.prev_net.get(n, v)[1]) / span), "rxTotal": v[0], "txTotal": v[1],
                             "up": read(f"/sys/class/net/{n}/operstate") == "up"} for n, v in net.items()]
            self.prev_net = net
        out["net"] = cache.get("net", [])

        if self.due("battery", now):
            cache["battery"] = batteries()
        out["battery"] = cache.get("battery", [])
        if self.due("system", now):
            try:
                cache["uptime"] = float((read("/proc/uptime", "0") or "0").split()[0])
            except ValueError:
                cache["uptime"] = None
            cache["procCount"] = process_count()
        out["uptime"] = cache.get("uptime")
        out["procCount"] = cache.get("procCount")
        if self.need is not None and "power" in self.need and self.due("power", now):
            if self.rapl is None:
                self.rapl = Rapl()
            cache["power"] = {"cpu": self.rapl.watts(now)}
        out["power"] = cache.get("power", {"cpu": None})

        if self.config["procs"] or self.config["rory"]:
            if self.tick == 1 or self.tick % max(1, int(self.config["procEvery"])) == 0:
                procs, rory = self.processes(now)
                if procs:
                    out["procs"] = procs
                if rory:
                    out["rory"] = rory
        return out


def main():
    sampler = Sampler()
    if len(sys.argv) > 1:
        sampler.command(sys.argv[1])
    once = "--once" in sys.argv
    write = sys.stdout.write
    write(json.dumps(sampler.hello(), separators=(",", ":")) + "\n")
    sys.stdout.flush()
    if once:
        time.sleep(0.5)
        sampler.sample()
        time.sleep(0.5)
        write(json.dumps(sampler.sample(), separators=(",", ":")) + "\n")
        return
    deadline = time.monotonic()
    while True:
        deadline += sampler.config["interval"] / 1000
        timeout = max(0.0, deadline - time.monotonic())
        ready, _, _ = select.select([sys.stdin], [], [], timeout)
        if ready:
            line = sys.stdin.readline()
            if not line:  # Quickshell closed our stdin: stop with it.
                return
            sampler.command(line)
            deadline = time.monotonic()
            continue
        if time.monotonic() - deadline > 5:
            deadline = time.monotonic()
        try:
            write(json.dumps(sampler.sample(), separators=(",", ":")) + "\n")
            sys.stdout.flush()
        except BrokenPipeError:
            return


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
