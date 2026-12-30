"""Rory v2. Passive Linux telemetry. Fixed read paths only."""
import json
import os
import struct
from pathlib import Path
import time

BASE = dict(version=2, simulation=False, hardware_write=False,
            capabilities=dict(boost_write=False, profile_write=False, independent_control=False))


def read(path):
    try:
        return path.read_text().strip()
    except (OSError, UnicodeError):
        return None


def number(path, upper, scale=1, lower=0):
    try:
        n = int(read(path))
        if lower * scale <= n <= upper * scale:
            return n if scale == 1 else round(n / scale, 3)
    except (TypeError, ValueError):
        pass
    return None


def unique(items):
    return items[0] if len(items) == 1 else None


def channel(node, kind, label):
    if node is None:
        return None
    return unique([p.name.split('_')[0] for p in node.glob(kind+'[0-9]*_label')
                   if read(p) == label])


def temp(node, label):
    key = channel(node, 'temp', label)
    return number(node/(key+'_input'), 150, 1000, -50) if key else None


def amd_metrics(node, name):
    """Only the Renoir 2.2 and Navi10 1.3 layouts observed on this Dell."""
    try:
        raw = (node/'device/gpu_metrics').read_bytes()
    except OSError:
        return {}
    apu = name == 'igpu'
    layout = (128, 2, 2) if apu else (120, 1, 3)
    if len(raw) != layout[0] or struct.unpack_from('<HBB', raw) != layout:
        return {}
    result = {}
    if apu:
        cpu, soc = struct.unpack_from('<HH', raw, 42)
        for key, mw in [('cpu_w', cpu), ('soc_w', soc)]:
            if mw != 0xffff:
                result[key] = mw / 1000
    # Firmware-specific throttle_status, not the independent bitset.
    flags, = struct.unpack_from('<I', raw, 108 if apu else 68)
    if flags != 0xffffffff:
        thermal, electrical, power = ((0x670, 0x1980, 0xf) if apu
                                      else (0xffe, 0x3000, 0x3c000))
        result['flags'] = dict(thermal=bool(flags & thermal),
                               electrical=bool(flags & electrical),
                               power=bool(flags & power))
    return result


def gpu(node, name, temps, paused=False, metrics=None):
    labels = ['edge'] if name == 'igpu' else ['edge','junction','mem']
    empty = dict(frequency_mhz=None, utilization_pct=None, power_w=None,
                 power_source=None, state='unavailable')
    temps.update({name+'_'+k: None for k in labels})
    if node is None:
        return empty
    status = node/'device/power/runtime_status'
    state = read(status)
    if state != 'active':
        return dict(empty, state='suspended' if state == 'suspended' else 'unavailable')
    if paused:
        return dict(empty, state="active")
    values = {name+'_'+k: temp(node,k) for k in labels}
    clock = channel(node,'freq','sclk')
    freq = number(node/(clock+'_input'),10000,1000000) if clock else None
    busy = number(node/'device/gpu_busy_percent',100)
    power = source = None
    fields = ('power1_average','power1_input')
    if name == 'igpu':
        fields = ('power1_input',) if read(node/'power1_label') == 'PPT' else ()
    for field in fields:
        power = number(node/field,1000,1000000)
        if power is not None:
            source = ('platform_ppt' if name == 'igpu' else 'dgpu') + '.' + field
            break
    extra = amd_metrics(node, name) if metrics is not None else {}
    if read(status) != 'active':
        return empty
    if metrics is not None:
        metrics.update(extra)
    temps.update(values)
    return dict(state='active', frequency_mhz=freq, utilization_pct=busy,
                power_w=power, power_source=source)


class Monitor:
    def __init__(self, root=Path('/'), *, idle_pause=False):
        self.idle_pause = idle_pause
        self.resume_ns = 0
        self.recent_busy_until = None
        self.root = root
        self.ticks = self.energy = None

    def cpu(self):
        sys = self.root/'sys'
        freqs = [number(p, 15000, 1000) for p in
                 (sys/'devices/system/cpu').glob('cpu[0-9]*/cpufreq/scaling_cur_freq')]
        valid = [f for f in freqs if f is not None]
        use = watts = None
        old, self.ticks = self.ticks, None
        try:
            fields = read(self.root/'proc/stat').splitlines()[0].split()
            ticks = list(map(int, fields[1:9]))
            if fields[0] == 'cpu' and len(ticks) == 8:
                self.ticks = sum(ticks), ticks[3]+ticks[4]
                if old:
                    total, idle = (a-b for a,b in zip(self.ticks, old))
                    if total > 0 and 0 <= idle <= total:
                        use = round(100*(total-idle)/total,2)
        except (ValueError, IndexError, AttributeError):
            pass
        pkg = sys/'class/powercap/intel-rapl:0'
        previous, self.energy = self.energy, None
        if read(pkg/'name') == 'package-0':
            energy = number(pkg/'energy_uj',10**16)
            if energy is not None:
                now = time.monotonic()
                self.energy = now, energy
                if previous:
                    dt, delta = now-previous[0], energy-previous[1]
                    if .1 <= dt <= 10 and 0 <= delta <= dt*1e9:
                        watts = round(delta/dt/1e6,3)
        return dict(frequency_mhz=round(sum(valid)/len(valid),2) if valid else None,
                    utilization_pct=use, power_w=watts,
                    power_source='rapl.package-0' if watts is not None else None)

    def snapshot(self):
        start = time.monotonic_ns()
        sys = self.root/'sys'
        nodes = {}
        for node in (sys/'class/hwmon').glob('hwmon*'):
            key = read(node/'name')
            if key == 'amdgpu':
                pci = node/'device'
                if read(pci/'vendor') != '0x1002':
                    continue
                key = {'0x1636':'igpu','0x731f':'dgpu'}.get(read(pci/'device'))
            nodes.setdefault(key, []).append(node)
        def get(name):
            return unique(nodes.get(name, []))
        dell = get('alienware_wmi')
        acpi = get('acpitz')
        temps = dict(tctl=temp(get('k10temp'),'Tctl'), dell_cpu=temp(dell,'CPU'),
                     dell_gpu=temp(dell,'GPU'),
                     acpitz=number(acpi/'temp1_input',150,1000,-50) if acpi else None)
        fans = []
        for role in ('cpu','gpu'):
            key = channel(dell,'fan',role.upper()+' Fan')
            def metric(field, maximum):
                return number(dell/(key+'_'+field),maximum) if key else None
            fans.append(dict(role=role,rpm=metric('input',20000),max_rpm=metric('max',20000),
                             boost_raw=metric('boost',255)))
        devices = dict(cpu=self.cpu())
        apu_data, dgpu_data = {}, {}
        devices['igpu'] = gpu(get('igpu'), 'igpu', temps, metrics=apu_data)
        paused = time.monotonic_ns() < self.resume_ns
        dgpu = devices['dgpu'] = gpu(get('dgpu'), 'dgpu', temps, paused, dgpu_data)
        end = time.monotonic_ns()
        reason = 'unavailable'
        if dgpu['state'] != 'active':
            self.resume_ns = 0
            self.recent_busy_until = None
            reason = dgpu['state']
        elif paused:
            reason = 'reposo'
        elif self.idle_pause:
            # Bridge short gaps between render passes. A zero never renews
            # the grace period. Then allow more than the PCI autosuspend delay.
            busy = dgpu['utilization_pct']
            if busy or self.recent_busy_until is None:
                self.recent_busy_until = end + 4_000_000_000
            elif end >= self.recent_busy_until:
                delay = number(get('dgpu')/'device/power/autosuspend_delay_ms', 60000)
                self.resume_ns = end + max(8000, (delay or 0) + 2000) * 1_000_000
        energy = dict(ppt_w=devices['igpu']['power_w'], cpu_w=apu_data.get('cpu_w'),
                      soc_w=apu_data.get('soc_w'), dgpu_w=dgpu['power_w'])
        throttling = {key: data.get('flags', dict(thermal=None, electrical=None, power=None))
                      for key, data in [('apu', apu_data), ('dgpu', dgpu_data)]}
        missing = {k: reason if k.startswith('dgpu_') else 'unavailable'
                   for k, v in temps.items() if v is None}
        return dict(BASE, energy=energy, throttling=throttling,
                    monotonic_ns=end, sample_span_ms=round((end-start)/1e6,2),
                    temperatures_c=temps, missing_temperatures=missing, fans=fans, devices=devices,
                    limits={k:dict(warning_c=None,cutoff_c=None) for k in temps},
                    profile=read(sys/'firmware/acpi/platform_profile'),
                    dgpu=devices['dgpu']['state'])

    def respond(self, line):
        try:
            if json.loads(line) == {'op':'snapshot'}:
                return self.snapshot()
        except (ValueError, RecursionError):
            pass
        except OSError:
            return dict(BASE,error='read_failed')
        return dict(BASE,error='unsupported_request')


def record_limits(sample, previous):
    """Log transitions only. Never substitute a zero for a missing reading."""
    flags = sample.get('throttling')
    if flags is None or previous == flags:
        return previous
    root = Path(os.environ.get('XDG_STATE_HOME') or Path.home()/'.local/state')
    folder = root/'rory-thermal-control'
    try:
        folder.mkdir(parents=True, exist_ok=True)
        path = folder/'limites.jsonl'
        if path.exists() and path.stat().st_size >= 2**21:
            path.replace(path.with_suffix('.jsonl.1'))
        with path.open('a', encoding='utf-8') as stream:
            event = dict(hora=time.strftime('%F %T'), perfil=sample['profile'],
                         energy=sample['energy'], throttling=flags)
            stream.write(json.dumps(event) + '\n')
    except OSError:
        return previous
    return flags


if __name__ == '__main__':
    import sys
    import argparse
    parser = argparse.ArgumentParser(allow_abbrev=False)
    parser.add_argument('--idle-pause', action='store_true',
                        help='Allow PCI autosuspend after sustained idle')
    monitor = Monitor(idle_pause=parser.parse_args().idle_pause)
    previous = None
    for line in sys.stdin:
        sample = monitor.respond(line)
        if monitor.idle_pause:
            previous = record_limits(sample, previous)
        print(json.dumps(sample),flush=True)
