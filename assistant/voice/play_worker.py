"""PipeWire-Pulse playback with server latency observations, in a killable child."""
import ctypes as C
from array import array
import os
import sys
import time


class SampleSpec(C.Structure):
    _fields_ = [('format', C.c_int), ('rate', C.c_uint32), ('channels', C.c_uint8)]


class BufferAttr(C.Structure):
    _fields_ = [(name, C.c_uint32) for name in ('maxlength', 'tlength', 'prebuf', 'minreq', 'fragsize')]


def main():
    rate, target, volume = sys.argv[1:]
    rate = int(rate)
    gain = float(volume)
    size = rate * 2
    error = C.c_int()
    lib = C.CDLL('libpulse-simple.so.0')
    lib.pa_simple_new.argtypes = [C.c_char_p, C.c_char_p, C.c_int, C.c_char_p, C.c_char_p,
                                 C.POINTER(SampleSpec), C.c_void_p, C.POINTER(BufferAttr), C.POINTER(C.c_int)]
    lib.pa_simple_new.restype = C.c_void_p
    lib.pa_simple_free.argtypes = [C.c_void_p]
    lib.pa_simple_write.argtypes = [C.c_void_p, C.c_char_p, C.c_size_t, C.POINTER(C.c_int)]
    lib.pa_simple_get_latency.argtypes = [C.c_void_p, C.POINTER(C.c_int)]
    lib.pa_simple_get_latency.restype = C.c_uint64
    lib.pa_simple_drain.argtypes = [C.c_void_p, C.POINTER(C.c_int)]

    # PA_SAMPLE_S16LE, mono. PA_STREAM_PLAYBACK. UINT32_MAX requests the server default.
    chunk = rate // 25 * 2
    attrs = BufferAttr(chunk * 5, chunk * 2, chunk, chunk, 0xffffffff)
    runtime = os.environ.get('XDG_RUNTIME_DIR', f'/run/user/{os.getuid()}')
    server = os.fsencode(f'unix:{runtime}/pulse/native')
    stream = lib.pa_simple_new(server, b'Rory', 1, target.encode() if target else None, b'Voz',
                               C.byref(SampleSpec(3, rate, 1)), None, C.byref(attrs), C.byref(error))
    if not stream:
        return 1
    written = 0
    ipt = sys.stdin.buffer
    try:
        while data := ipt.read(chunk):
            if gain != 1:
                samples = array('h', data)
                data = array('h', (round(v * gain) for v in samples)).tobytes()
            if lib.pa_simple_write(stream, data, len(data), C.byref(error)) < 0:
                return 1
            written += len(data)
            latency = lib.pa_simple_get_latency(stream, C.byref(error))
            if latency != 0xffffffffffffffff:
                print(time.monotonic(), max(0, written / size - latency / 1_000_000), flush=True)
        # Continue sampling during the last buffered segment. Drain confirms the
        # end. A stalled or disconnected server remains bounded by the parent.
        end = time.monotonic() + 0.4
        while time.monotonic() < end:
            latency = lib.pa_simple_get_latency(stream, C.byref(error))
            if latency == 0xffffffffffffffff or latency < 20_000:
                break
            print(time.monotonic(), max(0, written / size - latency / 1_000_000), flush=True)
            time.sleep(0.04)
        return int(lib.pa_simple_drain(stream, C.byref(error)) < 0)
    finally:
        lib.pa_simple_free(stream)


if __name__ == '__main__':
    sys.exit(main())
