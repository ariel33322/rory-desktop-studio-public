import os, json, struct
import tempfile
import unittest
import runpy
from pathlib import Path
from unittest.mock import patch

api = runpy.run_path(str(Path(__file__).resolve().parents[1]/'backend/api_v2.py'))
Monitor = api['Monitor']


class Passive(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.r = Path(tmp.name)
        self.m = Monitor(self.r)
        self.h = 'sys/class/hwmon/hwmon17/'

    def put(self, path, value):
        f = self.r/path
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(str(value))

    def test_requests(self):
        for line in ('{','{"op":"write"}','{"op":"snapshot","scenario":"load"}'):
            self.assertIn('error', self.m.respond(line))
        s = self.m.respond('{"op":"snapshot"}')
        self.assertFalse(any(s['capabilities'].values()) or s['simulation'] or s['hardware_write'])
        self.assertIsNone(s['fans'][0]['rpm'])

    def test_identity(self):
        for key,value in [('name','alienware_wmi'),('fan3_label','CPU Fan'),('fan3_input',0),
                          ('temp9_label','GPU'),('temp9_input',41000)]:
            self.put(self.h+key,value)
        s = self.m.snapshot()
        self.assertEqual(s['fans'][0]['rpm'],0)
        self.assertEqual(s['temperatures_c']['dell_gpu'],41)
        self.put('sys/class/hwmon/hwmon20/name','alienware_wmi')
        self.assertIsNone(self.m.snapshot()['fans'][0]['rpm'])

    def test_sleep(self):
        for key,value in [('name','amdgpu'),('device/vendor','0x1002'),('device/device','0x731f'),
                          ('device/power/runtime_status','suspended'),('power1_average',12000000)]:
            self.put(self.h+key,value)
        self.assertIsNone(self.m.snapshot()['devices']['dgpu']['power_w'])
        self.put(self.h+'device/power/runtime_status','active')
        self.assertEqual(self.m.snapshot()['devices']['dgpu']['power_w'],12)

    def test_counters(self):
        pkg = 'sys/class/powercap/intel-rapl:0/'
        self.put(pkg+'name','package-0')
        with patch('time.monotonic',side_effect=[1,2,3]):
            for i,energy in enumerate([10,10000010,1]):
                self.put(pkg+'energy_uj',energy)
                self.put('proc/stat',f'cpu {i} 0 0 {3*i} 0 0 0 0')
                cpu = self.m.cpu()
                self.assertEqual(cpu['utilization_pct'],25 if i else None)
                self.assertEqual(cpu['power_w'],10 if i==1 else None)

    def setup_dgpu(self):
        for field, value in {'name': 'amdgpu', 'device/vendor': '0x1002',
                             'device/device': '0x731f', 'device/power/runtime_status': 'active',
                             'device/gpu_busy_percent': 0, 'temp1_label': 'edge',
                             'temp1_input': 42000, 'freq1_label': 'sclk',
                             'freq1_input': 300000000, 'power1_average': 12000000}.items():
            self.put(self.h + field, value)

    @patch('time.monotonic_ns', return_value=100)
    def test_idle_pause(self, clock):
        self.setup_dgpu()
        monitor = Monitor(self.r, idle_pause=True)
        self.assertEqual(monitor.snapshot()['temperatures_c']['dgpu_edge'], 42)
        clock.return_value += 4_000_000_000
        self.assertEqual(monitor.snapshot()['temperatures_c']['dgpu_edge'], 42)
        self.put(self.h + 'device/gpu_busy_percent', 80)
        clock.return_value += 7_999_999_999
        with patch.object(Path, 'read_text', autospec=True, side_effect=Path.read_text) as reads:
            sample = monitor.snapshot()
        node = self.r / self.h
        self.assertEqual({call.args[0].relative_to(node).as_posix()
                          for call in reads.call_args_list if node in call.args[0].parents},
                         {'name', 'device/vendor', 'device/device', 'device/power/runtime_status'})
        self.assertEqual(sample['dgpu'], 'active')
        for field in ('power_w', 'power_source', 'frequency_mhz', 'utilization_pct'):
            self.assertIsNone(sample['devices']['dgpu'][field])
        for key in ('dgpu_edge', 'dgpu_junction', 'dgpu_mem'):
            self.assertIsNone(sample['temperatures_c'][key])
            self.assertEqual(sample['missing_temperatures'][key], 'reposo')
        self.assertEqual(sample['missing_temperatures']['tctl'], 'unavailable')
        self.assertFalse(sample['hardware_write'] or any(sample['capabilities'].values()))
        clock.return_value += 1
        for _ in range(2):
            self.assertEqual(monitor.snapshot()['devices']['dgpu']['utilization_pct'], 80)

    def test_suspend_cancels_pause(self):
        self.setup_dgpu()
        monitor = Monitor(self.r, idle_pause=True)
        monitor.snapshot()
        status = self.h + 'device/power/runtime_status'
        self.put(status, 'suspended')
        self.assertEqual(monitor.snapshot()['missing_temperatures']['dgpu_edge'], 'suspended')
        self.put(status, 'active')
        self.put(self.h + 'device/gpu_busy_percent', 'invalid')
        for _ in range(2):
            self.assertEqual(monitor.snapshot()['temperatures_c']['dgpu_edge'], 42)

    def test_default_continuous(self):
        self.setup_dgpu()
        for _ in range(2):
            self.assertEqual(self.m.snapshot()['devices']['dgpu']['utilization_pct'], 0)

    @patch('time.monotonic_ns')
    def test_blender_gaps_then_sleep(self, clock):
        self.setup_dgpu()
        m = Monitor(self.r, idle_pause=True)
        # 16:35:08–16:35:20, Dell Blender capture (one second intervals).
        for t, busy in enumerate([0,0,17,98,99,98,98,98,99,76,0,27,99,0,0,0,0]):
            clock.return_value = t * 10**9
            self.put(self.h+'device/gpu_busy_percent', busy)
            self.assertEqual(m.snapshot()['devices']['dgpu']['utilization_pct'], busy)
        clock.return_value += 10**9
        with patch.object(Path, 'read_bytes', side_effect=AssertionError):
            self.assertEqual(m.snapshot()['missing_temperatures']['dgpu_edge'], 'reposo')
            self.put(self.h+'device/power/runtime_status', 'suspended')
            self.assertEqual(m.snapshot()['dgpu'], 'suspended')

    def test_blender_energy(self):
        self.setup_dgpu()
        a = 'sys/class/hwmon/hwmon3/'
        for key,value in [('name','amdgpu'),('device/vendor','0x1002'),('device/device','0x1636'),
                          ('device/power/runtime_status','active'),('power1_label','PPT')]:
            self.put(a+key,value)
        # Reconstructed fields, not a binary dump. GPU and PPT time windows differ.
        for ppt,cpu,soc,rx,flags,limits in [(116,3405,1463,112,2,0x2000),
                                           (42,21605,2050,15,0,0),
                                           (97,1390,1976,108,2,0x3000)]:
            self.put(a+'power1_input',ppt*1000000)
            self.put(self.h+'power1_average',rx*1000000)
            for path,size,major,minor,offset,status in [(a,128,2,2,108,flags),(self.h,120,1,3,68,limits)]:
                raw = bytearray(size)
                struct.pack_into('<HBB',raw,0,size,major,minor)
                if path==a:
                    struct.pack_into('<HH',raw,42,cpu,soc)
                struct.pack_into('<I',raw,offset,status)
                (self.r/path/'device/gpu_metrics').write_bytes(raw)
            s = self.m.snapshot()
            self.assertEqual(s['energy'],dict(cpu_w=cpu/1000,soc_w=soc/1000,ppt_w=ppt,dgpu_w=rx))
            self.assertEqual(s['throttling']['apu']['power'],bool(flags))
            self.assertEqual(s['throttling']['dgpu']['electrical'],bool(limits))
        with patch.dict(os.environ,XDG_STATE_HOME=str(self.r)):
            prev = api['record_limits'](s,None)
            api['record_limits'](s,prev)
            log = self.r/'rory-thermal-control/limites.jsonl'
            self.assertEqual(json.loads(log.read_text())['throttling'],s['throttling'])
        raw = bytearray(128)
        struct.pack_into('<HBB',raw,0,128,2,2)
        struct.pack_into('<HH',raw,42,65535,0)
        struct.pack_into('<I',raw,108,16)
        f = self.r/a/'device/gpu_metrics'
        f.write_bytes(raw)
        s = self.m.snapshot()
        self.assertTrue(s['throttling']['apu']['thermal'])
        self.assertIsNone(s['energy']['cpu_w'])
        self.assertEqual(s['energy']['soc_w'],0)
        for bad in (raw[:60],bytes(128)):
            f.write_bytes(bad)
            s = self.m.snapshot()
            self.assertIsNone(s['throttling']['apu']['thermal'])
            self.assertIsNone(s['energy']['soc_w'])
        self.put(a+'power1_label','unknown')
        self.assertIsNone(self.m.snapshot()['energy']['ppt_w'])
        raw = bytearray(120)
        struct.pack_into('<HBB',raw,0,120,1,3)
        for mask, expected in [(0xffffffff,(None,None,None)),(0x4004,(True,False,True))]:
            struct.pack_into('<I',raw,68,mask)
            (self.r/self.h/'device/gpu_metrics').write_bytes(raw)
            flags = self.m.snapshot()['throttling']['dgpu']
            self.assertEqual(tuple(flags[k] for k in ('thermal','electrical','power')),expected)
