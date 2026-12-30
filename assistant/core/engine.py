"""Supervisor del motor local (llama.cpp `llama-server`).

- Arranca bajo demanda y se detiene tras `idle_unload_s` sin uso: la RAM/VRAM del modelo se libera por completo
  (el archivo GGUF permanece en disco).
- Escucha SOLO en un socket Unix dentro de $XDG_RUNTIME_DIR/rory-assistant (0700); sin puertos TCP.
- Se ejecuta dentro de un espacio de nombres de red vacío (`unshare -rn`): ni siquiera tiene loopback.
- Prioridad baja (nice + --prio -1) para no quitar fluidez al avatar.
- Sin herramientas integradas, sin MCP, sin interfaz web: solo genera texto.
"""
import hashlib
import os
import shutil
import signal
import subprocess
import threading
import time

from . import net, paths

BIN = {'cpu': paths.RUNTIME_BIN / 'llama-cpu' / 'llama-server',
       'vulkan': paths.RUNTIME_BIN / 'llama-vulkan' / 'llama-server'}


class EngineError(Exception):
    pass


def proc_mem(pid):
    out = {}
    try:
        for line in open(f'/proc/{pid}/smaps_rollup'):
            k, v = line.split(':', 1)
            if k in ('Rss', 'Pss'):
                out[k.lower() + '_mb'] = round(int(v.split()[0]) / 1024, 1)
    except OSError:
        pass
    return out


def projector(model):
    path = paths.MODELS_DIR / 'Qwen3.5-4B.mmproj'
    if model == 'Qwen3.5-4B-Q4_K_M.gguf' and path.is_file() and path.stat().st_size == 672423616:
        return path


class LlamaEngine:
    def __init__(self, settings, log):
        self.settings = settings
        self.log = log
        self.proc = None
        self.sig = None                # (modelo, dispositivo, hilos, ctx, capas)
        self.state = 'descargado'      # descargado | cargando | listo | error
        self.error = ''
        self.lock = threading.RLock()
        self.last_use = 0.0
        self.active = 0
        self.primed = False
        self.prime_lock = threading.Lock()
        self.load_ms = None
        self.sock = paths.LLAMA_SOCK
        self.listeners = []
        self._stop_watch = threading.Event()
        threading.Thread(target=self._watch, daemon=True, name='engine-idle').start()

    # ── información ────────────────────────────────────────────────────
    def available_models(self):
        return sorted(p.name for p in paths.MODELS_DIR.glob('*.gguf'))

    def config(self):
        loc = self.settings['ai']['local']
        return (loc['model'], loc['device'], loc['threads'], loc['ctx'], loc['gpu_layers'])

    def check(self):
        if not shutil.which('unshare'):
            return False, 'se requiere unshare para aislar el motor local'
        model, device = self.config()[:2]
        if not (paths.MODELS_DIR / model).exists():
            return False, f'modelo no encontrado: {model}'
        if not BIN['vulkan' if device.startswith('vulkan') else 'cpu'].exists():
            return False, 'motor llama.cpp no instalado'
        if self.state == 'error':
            return False, self.error
        return True, {'descargado': 'en disco (se carga al usarlo)', 'cargando': 'cargando', 'listo': 'cargado'}.get(self.state, self.state)

    def status(self):
        d = {'state': self.state, 'model': self.config()[0], 'device': self.config()[1], 'load_ms': self.load_ms,
             'error': self.error or None, 'idle_s': round(time.monotonic() - self.last_use) if self.last_use else None}
        if self.proc and self.proc.poll() is None:
            d['pid'] = self.server_pid()
            d.update(proc_mem(d['pid']))
        return d

    def server_pid(self):
        """unshare ejecuta el servidor con exec: el PID es el mismo."""
        return self.proc.pid if self.proc else None

    def _notify(self):
        for fn in list(self.listeners):
            try:
                fn(self.status())
            except Exception:  # noqa: BLE001
                pass

    # ── ciclo de vida ──────────────────────────────────────────────────
    def command(self):
        model, device, threads, ctx, ngl = self.config()
        gpu = device.startswith('vulkan')
        args = [str(BIN['vulkan' if gpu else 'cpu']), '-m', str(paths.MODELS_DIR / model),
                '--host', str(self.sock), '--no-webui', '-c', str(ctx), '-t', str(threads), '-tb', str(threads),
                '-np', '1', '--ctx-checkpoints', '6', '--checkpoint-min-step', '64', '--reasoning', 'off', '--jinja', '--prio', '-1', '--poll', '0',
                '--cache-ram', '0', '--slot-save-path', str(self.cache_dir())]
        if projection := projector(model):
            args += ['--mmproj', str(projection), '--image-max-tokens', '512']
        if gpu:
            args += ['-dev', 'Vulkan' + device.split(':')[1]] + ([] if ngl < 0 else ['-ngl', str(ngl)])
        else:
            args += ['-dev', 'none', '-ngl', '0']
        if not shutil.which('unshare'):
            raise EngineError('Se requiere unshare para aislar llama.cpp de la red')
        return ['unshare', '-rn', '--'] + args

    def ensure(self, cancel=None):
        with self.lock:
            self.last_use = time.monotonic()
            if self.proc and self.proc.poll() is None and self.sig == self.config() and self.state == 'listo':
                return
            if self.proc and (self.proc.poll() is not None or self.sig != self.config()):
                self._kill()
            ok, why = self.check() if self.state != 'error' else (True, '')
            if not ok and self.state != 'error':
                raise EngineError(why)
            self._start(cancel)

    def _start(self, cancel):
        self.primed = False
        self.state, self.error = 'cargando', ''
        self._notify()
        self.sock.unlink(missing_ok=True)
        cmd = self.command()
        nice = self.settings['ai']['local']['nice']
        logf = open(paths.STATE / 'llama-server.log', 'w')
        t0 = time.monotonic()
        self.proc = subprocess.Popen(cmd, stdout=logf, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                                     preexec_fn=lambda: os.nice(nice), start_new_session=True)
        self.sig = self.config()
        self.log('motor local: arrancando', ' '.join(cmd[3:7]), self.sig[1])
        while True:
            if cancel is not None and cancel.is_set():
                self._kill()
                raise EngineError('carga cancelada')
            if self.proc.poll() is not None:
                self.state = 'error'
                self.error = 'el motor local terminó al cargar (ver llama-server.log)'
                self._notify()
                raise EngineError(self.error)
            if self.sock.exists():
                try:
                    r = net.Stream('GET', 'http://localhost/health', timeout=2, unix=self.sock).json()
                    if r.get('status') == 'ok':
                        self.sock.chmod(0o600)
                        break
                except Exception:  # noqa: BLE001
                    pass
            if time.monotonic() - t0 > 180:
                self._kill()
                self.state, self.error = 'error', 'el motor local no respondió en 180 s'
                raise EngineError(self.error)
            time.sleep(0.1)
        self.load_ms = round((time.monotonic() - t0) * 1000)
        self.state = 'listo'
        self.last_use = time.monotonic()
        self.log(f'motor local listo en {self.load_ms} ms (pid {self.proc.pid})')
        self._notify()

    def busy(self, on):
        with self.lock:
            self.active += 1 if on else -1
            self.last_use = time.monotonic()

    def touch(self):
        self.last_use = time.monotonic()

    def preload(self, prime=None):
        """Carga el modelo y, si se indica, procesa el prefijo estable (sistema) para que el primer mensaje no
        tenga que hacerlo. Se lanza al abrir el chat, mientras el usuario escribe."""
        threading.Thread(target=self._preload, args=(prime,), daemon=True, name='engine-preload').start()

    CACHE_KEEP = 3          # prefijos guardados en disco (≈70 MiB cada uno con el modelo de 2B)

    @staticmethod
    def cache_dir():
        d = paths.STATE / 'llm-cache'
        d.mkdir(parents=True, exist_ok=True)
        os.chmod(d, 0o700)
        return d

    def _post(self, path, body, timeout=180):
        return net.Stream('POST', 'http://localhost' + path, {}, body, timeout=timeout, unix=self.sock).json()

    def _preload(self, prime):
        """Deja procesado en el motor el prefijo estable (sistema + inicio del turno del usuario).

        El estado se guarda en disco (`--slot-save-path`, solo archivos locales) con una clave que depende del
        modelo, el contexto y el texto exacto del prefijo. En aperturas posteriores se restaura en ~50 ms en lugar
        de reprocesarlo (~16 s con el modelo de 2B en la 940MX)."""
        try:
            self.ensure()
            if not prime or self.active:
                return
            self.prime_prefix(prime)
        except Exception as e:  # noqa: BLE001
            self.log('precarga fallida:', e)

    def prime_prefix(self, prime):
        """Restaura (o procesa y guarda) el prefijo estable. Síncrono; el motor debe estar listo."""
        with self.prime_lock:              # la precarga y un mensaje temprano no lo procesan dos veces
            if self.primed:
                return
            self._prime(prime)

    def _prime(self, prime):
        t0 = time.monotonic()
        self.busy(True)
        try:
            full = self._post('/apply-template', {'messages': prime + [{'role': 'user', 'content': '\u0001'}],
                                                  'chat_template_kwargs': {'enable_thinking': False}}, 15)['prompt']
            prefix = full[:full.index('\u0001')]
            model, device, _threads, ctx, _ngl = self.config()
            key = hashlib.sha256(f'{model}|{ctx}|{prefix}'.encode()).hexdigest()[:20]
            name = f'prefijo-{key}.bin'
            f = self.cache_dir() / name
            how = 'procesado'
            if f.exists():
                try:
                    self._post('/slots/0?action=restore', {'filename': name}, 30)
                    how = 'restaurado de disco'
                    os.utime(f)
                except net.NetError as e:
                    self.log('caché de prefijo ilegible, se regenera:', e)
                    f.unlink(missing_ok=True)
            if how == 'procesado':
                self._post('/completion', {'prompt': prefix, 'n_predict': 0, 'cache_prompt': True})
                self._post('/slots/0?action=save', {'filename': name}, 30)
                for old in sorted(self.cache_dir().glob('prefijo-*.bin'), key=lambda p: p.stat().st_mtime)[:-self.CACHE_KEEP]:
                    old.unlink(missing_ok=True)
        finally:
            self.busy(False)
        self.primed = True
        self.log(f'prefijo {how} en {round((time.monotonic() - t0) * 1000)} ms')

    PARKED = 'charla.bin'

    def park(self):
        """Guarda lo que el motor ya procesó de la conversación antes de usarlo para otra cosa. ¿Hay algo que reponer?"""
        if not self.primed:
            return False
        try:
            self._post('/slots/0?action=save', {'filename': self.PARKED}, 30)
            return True
        except Exception as e:  # noqa: BLE001
            self.log('no se pudo apartar la conversación:', e)
            return False

    def unpark(self, kept):
        self.primed = False
        if kept:
            try:
                self._post('/slots/0?action=restore', {'filename': self.PARKED}, 30)
                self.primed = True
            except Exception as e:  # noqa: BLE001  (se reprocesa: solo cuesta tiempo)
                self.log('no se pudo reponer la conversación:', e)
        (self.cache_dir() / self.PARKED).unlink(missing_ok=True)

    def unload(self, reason='manual'):
        with self.lock:
            if self.proc:
                self.log('motor local: liberando memoria (' + reason + ')')
            self._kill()
            if self.state != 'error':
                self.state = 'descargado'
            self._notify()

    def reset_error(self):
        if self.state == 'error':
            self.state, self.error = 'descargado', ''

    def _kill(self):
        p, self.proc = self.proc, None
        if p and p.poll() is None:
            try:
                os.killpg(p.pid, signal.SIGTERM)
                p.wait(5)
            except (subprocess.TimeoutExpired, ProcessLookupError, PermissionError):
                try:
                    os.killpg(p.pid, signal.SIGKILL)
                except (ProcessLookupError, PermissionError):
                    pass
        self.sock.unlink(missing_ok=True)
        if self.state == 'listo' or self.state == 'cargando':
            self.state = 'descargado'

    def _watch(self):
        while not self._stop_watch.wait(5):
            idle = self.settings['ai']['local']['idle_unload_s']
            with self.lock:
                if self.proc and self.active == 0 and idle and time.monotonic() - self.last_use > idle:
                    self.unload(f'{idle} s sin uso')
                elif self.proc and self.proc.poll() is not None and self.state == 'listo':
                    self.log('motor local terminó inesperadamente')
                    self.proc = None
                    self.state = 'descargado'
                    self._notify()

    def shutdown(self):
        self._stop_watch.set()
        self.unload('cierre')


class OllamaEngine:
    """`ollama serve` gestionado (alternativa evaluada). Solo escucha en 127.0.0.1 con un puerto propio; los
    modelos se guardan en ~/rory-assistant/models-llm/ollama. Se detiene tras el tiempo de inactividad."""
    BIN = paths.RUNTIME_BIN / 'ollama' / 'bin' / 'ollama'

    def __init__(self, settings, log, vulkan=False):
        self.settings = settings
        self.log = log
        self.proc = None
        self.vulkan = vulkan
        self.last_use = 0.0

    def url(self):
        return self.settings['ai']['local']['ollama_url']

    def env(self):
        if not net.loopback_url(self.url()) or net.urlsplit(self.url()).hostname != '127.0.0.1':
            raise EngineError('Ollama gestionado solo puede escuchar en 127.0.0.1')
        host = net.urlsplit(self.url()).netloc
        if not host.startswith('127.0.0.1:'):
            raise EngineError('Ollama gestionado solo puede escuchar en 127.0.0.1')
        e = dict(os.environ, OLLAMA_HOST=host, OLLAMA_MODELS=str(paths.MODELS_DIR / 'ollama'),
                 OLLAMA_KEEP_ALIVE=f"{self.settings['ai']['local']['idle_unload_s']}s", OLLAMA_NOPRUNE='1',
                 OLLAMA_NO_CLOUD='1')
        if self.vulkan:
            e['OLLAMA_VULKAN'] = '1'
        return e

    def check(self):
        return (self.BIN.exists(), 'disponible' if self.BIN.exists() else 'Ollama no instalado')

    def ensure(self):
        self.last_use = time.monotonic()
        if self.proc and self.proc.poll() is None:
            return
        logf = open(paths.STATE / 'ollama.log', 'w')
        self.proc = subprocess.Popen([str(self.BIN), 'serve'], env=self.env(), stdout=logf, stderr=subprocess.STDOUT,
                                     preexec_fn=lambda: os.nice(self.settings['ai']['local']['nice']), start_new_session=True)
        t0 = time.monotonic()
        while time.monotonic() - t0 < 30:
            try:
                net.Stream('GET', self.url() + '/api/version', timeout=1).json()
                return
            except Exception:  # noqa: BLE001
                time.sleep(0.2)
        raise EngineError('Ollama no arrancó')

    def touch(self):
        self.last_use = time.monotonic()

    def shutdown(self):
        if self.proc and self.proc.poll() is None:
            os.killpg(self.proc.pid, signal.SIGTERM)
            try:
                self.proc.wait(5)
            except subprocess.TimeoutExpired:
                os.killpg(self.proc.pid, signal.SIGKILL)
        self.proc = None
