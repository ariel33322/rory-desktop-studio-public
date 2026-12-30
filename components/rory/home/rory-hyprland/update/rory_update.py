#!/usr/bin/python3 -I
"""Rory Update Center · motor de usuario (sin privilegios).

Comprueba actualizaciones sin tocar el sistema, guarda las preferencias
operativas (validadas), evalúa las reglas opcionales, sincroniza los
temporizadores de systemd del usuario y ejecuta la automatización.

Nunca ejecuta operaciones privilegiadas por sí mismo: para instalar llama al
servicio privilegiado con pkexec, que solo acepta un vocabulario cerrado.

Archivos (XDG):
  ~/.config/rory-update/settings.json   preferencias operativas (no visuales)
  ~/.local/state/rory-update/state.json resultado de la última comprobación y de la automatización
  ~/.cache/rory-update/pacman-db/       copia privada de las bases de datos de sincronización

Comprobación en Arch y derivadas: como `checkupdates`, descarga las bases de
datos de sincronización a una carpeta propia (con `local` enlazada a la del
sistema) y consulta con `pacman -Qu --dbpath`. La base de datos de
sincronización del sistema no se modifica, así que nunca se provoca un estado
de actualización parcial.
"""
import fcntl
import hashlib, tempfile, pwd, secrets, urllib.parse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

VERSION = 1
HOME = Path(os.environ.get("HOME", "/"))
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config") / "rory-update"
STATE_DIR = Path(os.environ.get("XDG_STATE_HOME") or HOME / ".local/state") / "rory-update"
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or HOME / ".cache") / "rory-update"
RUNTIME = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp") / "rory-update"
UNITS = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config") / "systemd/user"
SETTINGS = CONFIG / "settings.json"
STATE = STATE_DIR / "state.json"

# Rutas del sistema (las pruebas las sustituyen con RORY_UPDATE_SYSROOT).
SYSROOT = Path(os.environ.get("RORY_UPDATE_SYSROOT", "/"))
def sys_path(p): return SYSROOT / p.lstrip("/")
HELPER = "/usr/local/lib/rory-update/rory-update-helper"
HELPER_KEEP = "/usr/local/lib/rory-update/rory-update-helper-keep"
ADMIN = "/usr/local/lib/rory-update/rory-update-admin"
SERVICE_VERSION_FILE = "/usr/local/lib/rory-update/VERSION"
AUTO_MARKER = "/var/lib/rory-update/auto-authorized"
SANDBOX = SYSROOT != Path("/") and os.geteuid()!=0
HISTORY = "/var/lib/rory-update/history.jsonl" if SANDBOX else "/var/lib/rory-update/history-%d.jsonl"%os.getuid()
AUTO_HELPER = "/usr/local/lib/rory-update/rory-update-auto"
TX_STATUS = "/run/rory-update/status.json"
PACMAN_LOCAL = "/var/lib/pacman/local"
PACMAN_SYNC = "/var/lib/pacman/sync"
PACMAN_LOCK = "/var/lib/pacman/db.lck"

ARCH_LIKE = {"arch", "manjaro", "cachyos", "endeavouros", "garuda", "artix", "arcolinux"}
OFFICIAL_REPOS = {
    "manjaro": {"core", "extra", "multilib"},
    "arch": {"core", "extra", "multilib", "core-testing", "extra-testing", "multilib-testing"},
    "cachyos": {"core", "extra", "multilib", "cachyos", "cachyos-v3", "cachyos-v4", "cachyos-core-v3", "cachyos-extra-v3",
                "cachyos-core-v4", "cachyos-extra-v4", "cachyos-znver4", "cachyos-core-znver4", "cachyos-extra-znver4"},
    "endeavouros": {"core", "extra", "multilib", "endeavouros"},
}
# Paquetes cuya actualización recomienda reiniciar.
REBOOT_RE = re.compile(r"^(linux-cachyos.*|linux\d*(-lts|-zen|-hardened|-rt)?|linux\d+(-rt)?|systemd|glibc|mesa|nvidia.*|amd-ucode|intel-ucode|"
                       r"linux-firmware.*|cachyos-.*kernel.*|dbus|dbus-broker|lib32-nvidia.*)$")
NAME_RE = re.compile(r"^[A-Za-z0-9@._+-]{1,128}$")
APP_RE = re.compile(r"^[A-Za-z][A-Za-z0-9_.-]{1,254}$")

# ---------------------------------------------------------------- preferencias operativas
# Todo lo opcional está desactivado de fábrica. Solo la comprobación manual de
# repositorios y Flatpak funciona sin tocar nada.
DEFAULTS = {
    "version": VERSION,
    "sources": {"repo": True, "flatpak": True, "aur": False, "firmware": False},
    "auth": {"mode": "ask"},                              # ask | keep (auto lo decide la regla de Polkit instalada)
    "check": {"auto": False, "intervalHours": 6},
    "download": {"auto": False},
    "install": {"auto": False},
    "schedule": {"enabled": False, "days": [1, 2, 3, 4, 5, 6, 7], "times": ["03:00"]},
    "postponeUntil": 0,
    "paused": False,
    "retries": {"enabled": False, "count": 2, "delayMinutes": 30},
    "notify": {"available": False, "before": False, "during": False, "after": False},
    "silent": False,
    "rules": {
        "acOnly": False,
        "minBattery": {"enabled": False, "percent": 50},
        "noGames": False,
        "noFullscreen": False,
        "waitIdle": {"enabled": False, "minutes": 10},
        "snapshot": False,
        "confirmBeforeInstall": {"enabled": False, "minutes": 5},
        "retryNetwork": False,
        "autoReboot": {"enabled": False, "consent": False},
    },
}
# Validación de cada clave: (tipo, mínimo, máximo) o lista de valores.
SCHEMA = {
    "sources.repo": bool, "sources.flatpak": bool, "sources.aur": bool, "sources.firmware": bool,
    "auth.mode": ("ask", "keep"),
    "check.auto": bool, "check.intervalHours": (int, 1, 168),
    "download.auto": bool, "install.auto": bool,
    "schedule.enabled": bool, "schedule.days": "days", "schedule.times": "times",
    "postponeUntil": (int, 0, 4102444800), "paused": bool,
    "retries.enabled": bool, "retries.count": (int, 1, 10), "retries.delayMinutes": (int, 5, 1440),
    "notify.available": bool, "notify.before": bool, "notify.during": bool, "notify.after": bool, "silent": bool,
    "rules.acOnly": bool, "rules.minBattery.enabled": bool, "rules.minBattery.percent": (int, 5, 100),
    "rules.noGames": bool, "rules.noFullscreen": bool,
    "rules.waitIdle.enabled": bool, "rules.waitIdle.minutes": (int, 1, 240),
    "rules.snapshot": bool,
    "rules.confirmBeforeInstall.enabled": bool, "rules.confirmBeforeInstall.minutes": (int, 1, 120),
    "rules.retryNetwork": bool,
    "rules.autoReboot.enabled": bool, "rules.autoReboot.consent": bool,
}


def copy(o): return json.loads(json.dumps(o))


def merge(base, extra):
    """Mezcla lo guardado sobre los valores de fábrica, conservando solo claves conocidas y válidas."""
    out = copy(base)
    def walk(dst, src, prefix):
        for k, v in (src or {}).items():
            path = prefix + k
            if k not in dst:
                continue
            if isinstance(dst[k], dict) and isinstance(v, dict):
                walk(dst[k], v, path + ".")
            elif path in SCHEMA:
                try:
                    dst[k] = validate(path, v)
                except ValueError:
                    pass
    walk(out, extra, "")
    return out


def validate(path, value):
    rule = SCHEMA.get(path)
    if rule is None:
        raise ValueError("Ajuste desconocido: " + path)
    if rule is bool:
        if not isinstance(value, bool):
            raise ValueError(path + " debe ser verdadero o falso")
        return value
    if isinstance(rule, tuple) and rule and rule[0] is int:
        if isinstance(value, bool) or not isinstance(value, (int, float)) or value != int(value):
            raise ValueError(path + " debe ser un número entero")
        v = int(value)
        if v < rule[1] or v > rule[2]:
            raise ValueError("%s debe estar entre %d y %d" % (path, rule[1], rule[2]))
        return v
    if isinstance(rule, tuple):
        if value not in rule:
            raise ValueError(path + " no admite ese valor")
        return value
    if rule == "days":
        if not isinstance(value, list) or not value or any(isinstance(d, bool) or d not in range(1, 8) for d in value):
            raise ValueError("Los días deben ser números del 1 (lunes) al 7 (domingo)")
        return sorted(set(int(d) for d in value))
    if rule == "times":
        if not isinstance(value, list) or not value or len(value) > 6:
            raise ValueError("Indica entre una y seis horas")
        out = []
        for t in value:
            m = re.fullmatch(r"([01]\d|2[0-3]):([0-5]\d)", str(t))
            if not m:
                raise ValueError("Hora no válida: %s (formato HH:MM)" % t)
            out.append(t)
        return sorted(set(out))
    raise ValueError("Ajuste no válido")


def write_json(path, data, mode=0o600):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd,name = tempfile.mkstemp(dir=path.parent)
    tmp = Path(name)
    with os.fdopen(fd, "w") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
        f.flush()
        os.fsync(f.fileno())
    os.chmod(tmp, mode)
    os.replace(tmp, path)


def read_json(path, default=None):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def load_settings():
    if not SETTINGS.exists():
        return copy(DEFAULTS)
    raw = read_json(SETTINGS, None)
    if not isinstance(raw, dict):
        # Copia del archivo dañado y valores de fábrica (nunca se pierde en silencio).
        try:
            shutil.copy2(SETTINGS, SETTINGS.with_name("settings.defectuoso-%d.json" % int(time.time())))
        except OSError:
            pass
        return copy(DEFAULTS)
    return merge(DEFAULTS, raw)


def set_path(doc, path, value):
    keys = path.split(".")
    cur = doc
    for k in keys[:-1]:
        cur = cur[k]
    cur[keys[-1]] = value


def get_path(doc, path):
    cur = doc
    for k in path.split("."):
        cur = cur[k]
    return cur


def revision():
    raw=read_json(SETTINGS,{})
    return raw.get("_revision","initial") if isinstance(raw,dict) else "invalid"


def save_settings(s):
    write_json(SETTINGS, dict(s,_revision=secrets.token_hex(16)))


def load_state():
    st = read_json(STATE, None)
    return st if isinstance(st, dict) else {"version": VERSION}


def save_state(st):
    write_json(STATE, st)


class Locked(Exception):
    pass


class Lock:
    """Candado de usuario: una sola comprobación o automatización a la vez."""
    def __init__(self, name, wait=False):
        self.wait = wait
        self.path = RUNTIME / (name + ".lock")
        self.fd = None
    def __enter__(self):
        RUNTIME.mkdir(parents=True, exist_ok=True)
        self.fd = os.open(self.path, os.O_RDWR | os.O_CREAT, 0o600)
        try:
            fcntl.flock(self.fd, fcntl.LOCK_EX | (0 if self.wait else fcntl.LOCK_NB))
        except OSError:
            os.close(self.fd)
            raise Locked()
        return self
    def __exit__(self, *a):
        os.close(self.fd)


def run(cmd, timeout=120, env=None, input=None):
    e = dict(os.environ)
    e["LC_ALL"] = "C"
    if env:
        e.update(env)
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=e, input=input)
        return p.returncode, p.stdout, p.stderr
    except FileNotFoundError:
        return 127, "", "no encontrado: " + cmd[0]
    except subprocess.TimeoutExpired:
        return 124, "", "tiempo agotado: " + " ".join(cmd[:3])


def have(cmd): return shutil.which(cmd) is not None


# ---------------------------------------------------------------- sistema
def os_release():
    info = {}
    try:
        for line in sys_path("/etc/os-release").read_text().splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                info[k] = v.strip().strip('"')
    except OSError:
        pass
    return info


def distro():
    r = os_release()
    ids = [r.get("ID", "")] + r.get("ID_LIKE", "").split()
    family = "arch" if any(i in ARCH_LIKE for i in ids) else "unknown"
    return {"id": r.get("ID", "unknown"), "name": r.get("PRETTY_NAME") or r.get("NAME") or "Sistema desconocido",
            "family": family, "supported": family == "arch" and have("pacman")}


def official_repos(distro_id):
    return OFFICIAL_REPOS.get(distro_id, OFFICIAL_REPOS["arch"])


def snapshot_info():
    """Mecanismos de instantáneas Btrfs detectados. Nunca se dan por buenos sin configuración."""
    root_fs = ""
    rc, out, _ = run(["findmnt", "-no", "FSTYPE", "/"], 10)
    if rc == 0:
        root_fs = out.strip()
    info = {"rootFs": root_fs, "btrfs": root_fs == "btrfs", "tool": "", "configured": False, "detail": "",
            "autosnapHook": False, "grubBtrfs": False}
    hooks = [sys_path("/usr/share/libalpm/hooks"), sys_path("/etc/pacman.d/hooks")]
    for d in hooks:
        try:
            for f in d.iterdir():
                if "autosnap" in f.name or "snap-pac" in f.name:
                    info["autosnapHook"] = True
        except OSError:
            pass
    info["grubBtrfs"] = sys_path("/etc/grub.d/41_snapshots-btrfs").exists()
    ts = read_json(sys_path("/etc/timeshift/timeshift.json"), None)
    snapper_configs = sys_path("/etc/snapper/configs")
    if have("snapper") and snapper_configs.is_dir() and (snapper_configs / "root").exists():
        info.update(tool="snapper", configured=info["btrfs"], detail="Snapper con la configuración «root».")
    elif have("timeshift") and isinstance(ts, dict):
        btrfs_mode = str(ts.get("btrfs_mode", "false")).lower() == "true"
        device = str(ts.get("backup_device_uuid") or "")
        ok = btrfs_mode and bool(device) and info["btrfs"]
        info.update(tool="timeshift", configured=ok,
                    detail="Timeshift en modo Btrfs." if ok else
                    "Timeshift está instalado, pero no está configurado en modo Btrfs con un dispositivo de copia. "
                    "Configúralo en Timeshift para poder crear instantáneas antes de actualizar.")
    elif info["btrfs"]:
        info["detail"] = "El sistema usa Btrfs, pero no hay Snapper ni Timeshift configurados."
    else:
        info["detail"] = "El sistema de archivos raíz no es Btrfs: no hay instantáneas disponibles."
    return info


def service_info():
    helper = sys_path(HELPER)
    ver = ""
    try:
        ver = sys_path(SERVICE_VERSION_FILE).read_text().strip()
    except OSError:
        pass
    auto_users = []
    try:
        auto_users = [l.strip() for l in sys_path(AUTO_MARKER).read_text().splitlines() if l.strip()]
    except OSError:
        pass
    user = os.environ.get("USER") if SANDBOX else pwd.getpwuid(os.getuid()).pw_name
    marker = user in auto_users
    effective = marker if SANDBOX else (permission() if marker or helper.exists() else False)
    bootstrap=sys_path("/usr/lib/rory-update-bootstrap")
    ready=SANDBOX or all((bootstrap/name).is_file() for name in ("install.py","rory-auth"))
    return {"installed": ready and helper.exists() and sys_path(ADMIN).exists() and sys_path(AUTO_HELPER).exists() and ver=="2", "version":ver,
            "autoAuthorized": marker and effective is True, "uncertain":effective is None or marker!=effective,
            "bootstrap":ready}


def revoke_temporary(authority=None,session=None):
    """Limit revocation to this session's Rory keep action and verify it."""
    if authority is None:
        if SANDBOX:
            raise ValueError("Se requiere una autoridad simulada")
        import gi
        gi.require_version("Polkit","1.0")
        from gi.repository import Polkit
        session=Polkit.UnixSession.new_for_process_sync(os.getpid(),None)
        authority=Polkit.Authority.get_sync(None)
    if not session or not authority:
        raise ValueError("No se pudo verificar la sesión de Polkit")
    def grants():
        return [a.get_id() for a in authority.enumerate_temporary_authorizations_sync(session,None)
                if a.get_action_id()=="org.rory.update.upgrade-keep"]
    for token in grants():
        if not authority.revoke_temporary_authorization_by_id_sync(token,None):
            raise ValueError("Polkit rechazó la revocación")
    if grants():
        raise ValueError("Persiste una autorización temporal de Rory")


def permission():
    pid=os.getpid()
    start=Path("/proc/self/stat").read_text().rsplit(")",1)[1].split()[19]
    rc,_,_=run(["/usr/bin/pkcheck","--action-id","org.rory.update.upgrade-auto","--process",f"{pid},{start},{os.getuid()}"],5)
    return True if rc==0 else False if rc==1 else None


def pacman_lock():
    lock = sys_path(PACMAN_LOCK)
    if not lock.exists():
        return {"locked": False}
    # ¿Hay un gestor de paquetes en marcha? Sin él, el bloqueo es antiguo (no se borra nunca automáticamente).
    busy = []
    for p in Path("/proc").iterdir() if SYSROOT == Path("/") else []:
        try:
            comm = (p / "comm").read_text().strip()
        except OSError:
            continue
        if comm in ("pacman", "pamac", "pamac-daemon", "yay", "paru", "packagekitd"):
            busy.append(comm)
    try:
        age = int(time.time() - lock.stat().st_mtime)
    except OSError:
        age = 0
    return {"locked": True, "stale": not busy, "by": sorted(set(busy)), "age": age}


# ---------------------------------------------------------------- comprobación (repositorios)
def repo_servers():
    rc, out, err = run(["pacman-conf", "--repo-list"], 20)
    if rc != 0:
        raise RuntimeError("No se pudo leer la configuración de pacman: " + err.strip())
    repos = []
    for name in out.split():
        rc, conf, _ = run(["pacman-conf", "-r", name], 20)
        if rc or not re.fullmatch("[A-Za-z0-9_.+-]+",name):
            raise ValueError("Configuración de repositorio inválida")
        servers = [l.split("=", 1)[1].strip() for l in conf.splitlines() if l.strip().startswith("Server")]
        siglevel = " ".join(l.split("=", 1)[1].strip() for l in conf.splitlines() if l.strip().startswith("SigLevel"))
        repos.append({"name": name, "servers": servers, "sig": "DatabaseRequired" in siglevel or ("Required" in siglevel.split() and "DatabaseOptional" not in siglevel and "DatabaseNever" not in siglevel)})
    return repos


def sync_private_db(dbpath, repos, errors):
    """Descarga las bases de datos de sincronización a la carpeta privada (descarga condicional)."""
    sync = dbpath / "sync"
    sync.mkdir(parents=True, exist_ok=True)
    local = dbpath / "local"
    target = sys_path(PACMAN_LOCAL)
    if local.is_symlink() and os.readlink(local) != str(target):
        local.unlink()
    if not local.exists():
        local.symlink_to(target)
    for repo in repos:
        name = repo["name"]
        for server in repo["servers"][:4]:
            with tempfile.TemporaryDirectory(dir=dbpath) as tmp:
                stage=Path(tmp)
                (stage/"sync").mkdir()
                (stage/"local").symlink_to(target)
                files = [name+".db"] + ([name+".db.sig"] if repo["sig"] else [])
                for filename in files:
                    dest=stage/"sync"/filename
                    cached=sync/filename
                    cmd=["curl","-q","-fsSL","--retry","1","--connect-timeout","15","--max-time","180","-R","-o",str(dest)]
                    if cached.is_file():
                        cmd+=["-z",str(cached)]
                    rc,_,_=run(cmd+["--",server.rstrip("/")+"/"+filename],200)
                    if rc:
                        break
                    if not dest.exists() and cached.is_file():
                        shutil.copy2(cached,dest)
                    if not dest.is_file() or not dest.stat().st_size:
                        break
                else:
                    rc,_,err=run(["pacman","-Sl","--dbpath",str(stage),name],120)
                    if rc or "error:" in err:
                        continue
                    for filename in files:
                        os.replace(stage/"sync"/filename,sync/filename)
                    if not repo["sig"]:
                        (sync/(name+".db.sig")).unlink(missing_ok=True)
                    break
        else:
            errors.append(dict(source="repo",repo=name,kind="network",message="No se pudo descargar o validar "+name))
            return 0
    return len(repos)


def parse_si(text):
    """Bloques de `pacman -Si` (LC_ALL=C) → {nombre: campos}."""
    out, cur, last = {}, {}, None
    for line in text.splitlines():
        if not line.strip():
            if cur.get("Name"):
                out[cur["Name"]] = cur
            cur, last = {}, None
            continue
        m = re.match(r"^([A-Za-z][A-Za-z ]*?)\s*: (.*)$", line)
        if m:
            last = m.group(1).strip()
            cur[last] = m.group(2).strip()
        elif last and line.startswith(" "):
            cur[last] += "\n" + line.strip()
    if cur.get("Name"):
        out[cur["Name"]] = cur
    return out


def size_bytes(text):
    m = re.match(r"([\d.]+)\s*(B|KiB|MiB|GiB|TiB)", text or "")
    if not m:
        return None
    mult = {"B": 1, "KiB": 1024, "MiB": 1024 ** 2, "GiB": 1024 ** 3, "TiB": 1024 ** 4}[m.group(2)]
    return int(float(m.group(1)) * mult)


def category_of(name, repo_info):
    if REBOOT_RE.match(name) or name in ("filesystem", "pacman", "bash", "coreutils", "openssl", "sudo", "polkit", "grub", "mkinitcpio", "dracut"):
        return "system"
    if name.startswith("lib32-"):
        return "lib32"
    if name.startswith(("lib", "python", "perl", "ruby", "nodejs", "java", "jdk", "jre", "qt5", "qt6", "gtk", "glib", "kf5", "kf6", "kirigami")):
        return "libraries"
    if re.match(r"^(hypr|plasma|kwin|xorg|wayland|xdg-|pipewire|wireplumber|sddm|gnome|kde|sway|wlroots|mesa|vulkan|noto|ttf)", name):
        return "desktop"
    return "apps"


def ignored_packages():
    rc, out, _ = run(["pacman-conf", "IgnorePkg"], 10)
    return set(out.split()) if rc == 0 else set()


def check_repos(d, errors):
    dbpath = CACHE / "pacman-db"
    repos = repo_servers()
    if not repos:
        raise ValueError("Sin repositorios configurados")
    ok = sync_private_db(dbpath, repos, errors)
    if ok == 0:
        return []
    rc, out, err = run(["pacman", "-Qu", "--dbpath", str(dbpath), "--logfile", "/dev/null"], 120)
    if rc not in (0, 1) or (rc and err.strip()) or "error:" in err or (rc==0 and not out.strip()):
        errors.append({"source": "repo", "kind": "pacman", "message": "pacman no pudo calcular las actualizaciones: " + (err.strip() or "error %d" % rc)})
        return []
    ignored = ignored_packages()
    items = []
    for line in out.splitlines():
        m = re.match(r"^(\S+) (\S+) -> (\S+)( \[ignored\])?$", line.strip())
        if not m and line.strip():
            raise ValueError("Respuesta de pacman no reconocida")
        if m:
            items.append({"name": m.group(1), "from": m.group(2), "to": m.group(3), "ignored": bool(m.group(4)) or m.group(1) in ignored})
    if not items:
        return []
    rc, si, _ = run(["pacman", "-Si", "--dbpath", str(dbpath)] + [i["name"] for i in items], 120)
    if rc:
        raise ValueError("No se pudieron leer los paquetes")
    info = parse_si(si)
    official = official_repos(d["id"])
    out_items = []
    for it in items:
        f = info.get(it["name"], {})
        repo = f.get("Repository", "")
        out_items.append({
            "id": "repo:" + it["name"], "name": it["name"], "from": it["from"], "to": it["to"],
            "source": "repo", "repo": repo, "official": repo in official,
            "size": size_bytes(f.get("Download Size")), "installedSize": size_bytes(f.get("Installed Size")),
            "description": f.get("Description", ""), "url": f.get("URL", "") if f.get("URL", "") != "None" else "",
            "category": category_of(it["name"], f), "ignored": it["ignored"],
            "reboot": bool(REBOOT_RE.match(it["name"])),
            # En Arch y derivadas, las actualizaciones de los repositorios se instalan juntas.
            "selectable": False, "installable": not it["ignored"],
        })
    return out_items


# ---------------------------------------------------------------- comprobación (Flatpak, AUR, firmware)
def check_flatpak(errors):
    if not have("flatpak"):
        return []
    items = []
    for inst in ("system", "user"):
        rc, out, err = run(["flatpak", "remote-ls", "--" + inst, "--updates", "--columns=application,version,branch,origin,download-size,name"], 120)
        if rc != 0:
            if "No remote" not in err:
                err=err.strip() or "Error de consulta"
                errors.append({"source": "flatpak", "kind": "network" if re.search(r"(resolve|connect|network|timed out)", err, re.I) else "flatpak",
                               "message": "Flatpak (%s): %s" % ("sistema" if inst == "system" else "usuario", err.strip().splitlines()[-1])})
            continue
        rc2, installed, _ = run(["flatpak", "list", "--" + inst, "--columns=application,version,branch"], 60)
        if rc2:
            raise ValueError("Inventario Flatpak no disponible")
        old = {}
        for l in installed.splitlines():
            c = l.split("\t")
            if len(c) >= 3:
                old[(c[0], c[2])] = c[1]
        for line in out.splitlines():
            c = line.split("\t")
            if len(c) < 4 or not APP_RE.fullmatch(c[0]) or not re.fullmatch("[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}",c[2]):
                raise ValueError("Referencia Flatpak no reconocida")
            items.append({
                "id": "flatpak:%s:%s/%s" % (inst, c[0], c[2]), "name": c[0], "displayName": c[5] if len(c) > 5 else c[0],
                "from": old.get((c[0], c[2]), ""), "to": c[1] or c[2], "branch": c[2], "origin": c[3],
                "source": "flatpak", "installation": inst, "repo": c[3], "official": c[3] == "flathub",
                "size": size_bytes(c[4].replace("\xa0", " ").replace(" MB", " MiB").replace(" kB", " KiB").replace(" GB", " GiB")) if len(c) > 4 else None,
                "category": "flatpak", "selectable": True, "installable": True, "reboot": False, "description": "", "url": "",
            })
    return items


def check_aur(errors):
    rc, out, _ = run(["pacman", "-Qm"], 30)
    if rc not in (0,1):
        raise ValueError("No se pudo consultar el inventario externo")
    if not out.strip():
        return []
    foreign = dict(l.split(" ", 1) for l in out.splitlines() if " " in l)
    items = []
    names = sorted(foreign)
    for i in range(0, len(names), 100):
        batch = names[i:i + 100]
        url = "https://aur.archlinux.org/rpc/v5/info?" + "&".join("arg[]=" + n for n in batch if NAME_RE.match(n))
        rc, body, err = run(["curl", "-fsSL", "--connect-timeout", "15", "--max-time", "60", url], 80)
        if rc != 0:
            errors.append({"source": "aur", "kind": "network", "message": "No se pudo consultar el AUR."})
            return items
        try:
            results = json.loads(body).get("results", [])
        except ValueError:
            errors.append({"source": "aur", "kind": "aur", "message": "Respuesta del AUR no válida."})
            return items
        for r in results:
            name, new = r.get("Name"), r.get("Version")
            old = foreign.get(name)
            if not name or not new or not old:
                continue
            rc, cmp_out, _ = run(["vercmp", new, old], 10)
            if rc == 0 and cmp_out.strip().lstrip("-").isdigit() and int(cmp_out) > 0:
                items.append({"id": "aur:" + name, "name": name, "from": old, "to": new, "source": "aur", "repo": "AUR", "official": False,
                              "size": None, "description": r.get("Description") or "", "url": r.get("URL") or "",
                              "aurUrl": "https://aur.archlinux.org/packages/" + name, "category": "aur", "selectable": False,
                              "installable": False, "reboot": False, "outOfDate": bool(r.get("OutOfDate"))})
    return items


def check_firmware(errors):
    if not have("fwupdmgr"):
        raise ValueError("fwupd no disponible")
    rc, out, err = run(["fwupdmgr", "get-updates", "--json", "--no-unreported-check", "--no-metadata-check"], 60)
    if rc not in (0, 2):
        if not err.strip():
            raise ValueError("Falló la consulta de firmware")
        if err.strip():
            errors.append({"source": "firmware", "kind": "firmware", "message": "fwupd: " + err.strip().splitlines()[-1]})
        return []
    try:
        devices = json.loads(out or "{}").get("Devices", [])
    except ValueError:
        raise ValueError("Respuesta de firmware no válida")
    items = []
    for dev in devices:
        rels = dev.get("Releases") or []
        if not rels:
            continue
        r = rels[0]
        items.append({"id": "firmware:" + str(dev.get("DeviceId", dev.get("Name"))), "name": dev.get("Name", "Dispositivo"),
                      "from": dev.get("Version", ""), "to": r.get("Version", ""), "source": "firmware", "repo": r.get("RemoteId", "LVFS"),
                      "official": True, "size": r.get("Size"), "description": r.get("Summary", ""), "url": r.get("Homepage", ""),
                      "notes": re.sub(r"<[^>]+>", "", r.get("Description", "")).strip(), "category": "firmware",
                      "selectable": False, "installable": False, "reboot": True})
    return items


def check(settings=None, quiet=False):
    with Lock("check"):
        return _check(settings,quiet)


def manifest(items):
    names=sorted(i["name"]+"-"+i["to"] for i in items if i["source"]=="repo" and i["installable"])
    return hashlib.sha256("\n".join(names).encode()).hexdigest()


def _check(settings=None, quiet=False):
    s = settings or load_settings()
    st = load_state()
    st["status"] = "checking"
    st["checkStartedAt"] = int(time.time())
    save_state(st)
    d = distro()
    errors, items = [], []
    try:
        if s["sources"]["repo"]:
            if d["supported"]:
                items += check_repos(d, errors)
            else:
                errors.append({"source": "repo", "kind": "unsupported",
                               "message": "Distribución no compatible (%s): solo se admiten Arch, Manjaro, CachyOS y derivadas." % d["name"]})
        if s["sources"]["flatpak"]:
            items += check_flatpak(errors)
        if s["sources"]["aur"] and d["supported"]:
            items += check_aur(errors)
        if s["sources"]["firmware"]:
            items += check_firmware(errors)
    except Exception as e:  # nunca deja el estado en «comprobando»
        errors.append({"source": "engine", "kind": "internal", "message": str(e)})
    st = load_state()
    if not errors and not (s["sources"]["repo"] or (s["sources"]["flatpak"] and have("flatpak"))):
        errors.append(dict(source="engine",kind="empty",message="Sin fuentes instalables comprobadas"))
    if errors:
        st.update(status="stale" if st.get("lastSuccess") else "error",errors=errors,attemptedAt=int(time.time()))
        save_state(st)
        return st
    st.update({"version": VERSION, "status":"idle","lastSuccess":int(time.time()),"sources":s["sources"],"manifest":manifest(items),
               "checkedAt": int(time.time()), "distro": d, "updates": items, "errors": errors,
               "count": len([i for i in items if i["installable"] and not i.get("ignored")]),
               "totalSize": sum(i["size"] or 0 for i in items if i["installable"] and not i.get("ignored"))})
    save_state(st)
    return st


def _any_success(errors, s):
    # Error total solo si todas las fuentes activas fallaron.
    active = [k for k, v in s["sources"].items() if v]
    failed = {e["source"] for e in errors}
    return any(a not in failed for a in active)


# ---------------------------------------------------------------- información de un paquete
def web_link(value):
    if not isinstance(value,str) or re.search(r"[\s\\\x00-\x1f\x7f]",value):
        return False
    try:
        url=urllib.parse.urlsplit(value)
        return url.scheme in ("https","http") and bool(url.hostname) and not url.username and not url.password and (url.port is None or url.port>0)
    except ValueError:
        return False


def info(item_id, security=False):
    st = load_state()
    item = next((i for i in st.get("updates", []) if i.get("id") == item_id), None)
    if not item:
        raise ValueError("Ese paquete ya no está en la lista de actualizaciones.")
    out = dict(item)
    links = []
    if item["source"] == "repo":
        dbpath = CACHE / "pacman-db"
        rc, si, _ = run(["pacman", "-Si", "--dbpath", str(dbpath), item["name"]], 30)
        f = parse_si(si).get(item["name"], {}) if rc == 0 else {}
        for key, label in (("Depends On", "depends"), ("Optional Deps", "optional"), ("Provides", "provides"), ("Replaces", "replaces"),
                           ("Conflicts With", "conflicts"), ("Packager", "packager"), ("Build Date", "buildDate"), ("Licenses", "licenses")):
            v = f.get(key, "")
            out[label] = "" if v == "None" else v
        d = st.get("distro", {}).get("id", "")
        if item.get("url"):
            links.append({"label": "Sitio del proyecto", "url": item["url"]})
        if item.get("official"):
            if d == "manjaro":
                links.append({"label": "Paquete en Manjaro", "url": "https://packages.manjaro.org/?query=" + item["name"]})
            links.append({"label": "Paquete en Arch Linux", "url": "https://archlinux.org/packages/?q=" + item["name"]})
            links.append({"label": "Historial de cambios del empaquetado (Arch)", "url": "https://gitlab.archlinux.org/archlinux/packaging/packages/" + item["name"] + "/-/commits/main"})
    elif item["source"] == "flatpak":
        links.append({"label": "Página en Flathub", "url": "https://flathub.org/apps/" + item["name"]} if item.get("official") else {})
        rc, remote_info, _ = run(["flatpak", "remote-info", "--" + item["installation"], item["origin"], item["name"] + "//" + item.get("branch", "stable")], 60)
        if rc == 0:
            for line in remote_info.splitlines():
                m = re.match(r"^\s*(Subject|Date|Commit):\s*(.*)$", line)
                if m:
                    out[{"Subject": "commitSubject", "Date": "commitDate", "Commit": "commit"}[m.group(1)]] = m.group(2)
    elif item["source"] == "aur":
        links.append({"label": "Página en el AUR", "url": item.get("aurUrl", "")})
        links.append({"label": "Cambios del PKGBUILD", "url": "https://aur.archlinux.org/cgit/aur.git/log/?h=" + item["name"]})
    out["links"] = [l for l in links if l and web_link(l.get("url",""))]
    # Notas de versión: solo si existen. Nunca se inventan.
    out.setdefault("notes", "")
    out["notesAvailable"] = bool(out.get("notes"))
    if security and item["source"] == "repo":
        out["security"] = security_for(item)
    return out


def security_for(item):
    """Avisos del rastreador de seguridad de Arch Linux para este paquete (consulta bajo demanda)."""
    cache = CACHE / "arch-security.json"
    data = None
    if cache.exists() and time.time() - cache.stat().st_mtime < 6 * 3600:
        data = read_json(cache)
    if data is None:
        rc, body, _ = run(["curl", "-fsSL", "--connect-timeout", "15", "--max-time", "60", "https://security.archlinux.org/issues/all.json"], 80)
        if rc != 0:
            return {"available": False, "message": "No se pudo consultar el rastreador de seguridad de Arch Linux."}
        try:
            data = json.loads(body)
        except ValueError:
            return {"available": False, "message": "Respuesta no válida del rastreador de seguridad."}
        write_json(cache, data, 0o644)
    fixes = []
    for adv in data if isinstance(data, list) else []:
        if item["name"] not in (adv.get("packages") or []):
            continue
        fixed = adv.get("fixed")
        if not fixed:
            continue
        # Corrige si la versión instalada es anterior a la corregida y la nueva la alcanza.
        rc1, a, _ = run(["vercmp", item["from"], fixed], 5)
        rc2, b, _ = run(["vercmp", item["to"], fixed], 5)
        try:
            if int(a) < 0 and int(b) >= 0:
                fixes.append({"name": adv.get("name"), "severity": adv.get("severity"), "type": adv.get("type"),
                              "issues": adv.get("issues", [])[:8], "url": "https://security.archlinux.org/" + str(adv.get("name"))})
        except ValueError:
            pass
    return {"available": True, "fixes": fixes,
            "message": "" if fixes else "El rastreador de seguridad de Arch Linux no registra correcciones para esta actualización."}


# ---------------------------------------------------------------- reglas
def power_state():
    base = sys_path("/sys/class/power_supply")
    ac, batteries = None, []
    try:
        for dev in base.iterdir():
            typ = (dev / "type").read_text().strip() if (dev / "type").exists() else ""
            if typ == "Mains":
                try:
                    ac = (ac or False) or (dev / "online").read_text().strip() == "1"
                except OSError:
                    pass
            elif typ == "Battery":
                try:
                    batteries.append(int((dev / "capacity").read_text().strip()))
                except (OSError, ValueError):
                    pass
    except OSError:
        pass
    return {"ac": ac, "battery": min(batteries) if batteries else None}


GAME_COMMS = {"gamescope", "gamescope-wl", "wine64-preloader", "wine-preloader", "wineserver", "steam-runtime-l", "lutris-wrapper"}


def games_running():
    """Heurística: procesos de juegos de Steam (SteamGameId), gamescope, Wine o GameMode activo."""
    if SYSROOT != Path("/"):
        f = sys_path("/run/fake-games")
        return f.read_text().split() if f.exists() else []
    found = []
    uid = os.getuid()
    for p in Path("/proc").iterdir():
        if not p.name.isdigit():
            continue
        try:
            if p.stat().st_uid != uid:
                continue
            comm = (p / "comm").read_text().strip()
            if comm in GAME_COMMS:
                found.append(comm)
                continue
            env = (p / "environ").read_bytes()
            if b"SteamGameId=" in env and comm not in ("steam", "steamwebhelper", "reaper"):
                found.append(comm)
        except OSError:
            continue
    if have("gamemoded"):
        rc, out, _ = run(["gamemoded", "-s"], 5)
        if rc == 0 and "is active" in out:
            found.append("GameMode")
    return sorted(set(found))


def hypr_env():
    if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return {}
    base = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp") / "hypr"
    try:
        dirs = sorted((d for d in base.iterdir() if (d / ".socket.sock").exists()), key=lambda d: d.stat().st_mtime, reverse=True)
        return {"HYPRLAND_INSTANCE_SIGNATURE": dirs[0].name} if dirs else {}
    except OSError:
        return {}


def fullscreen_active():
    env = hypr_env()
    rc, out, _ = run(["hyprctl", "-j", "monitors"], 5, env)
    if rc != 0:
        return None
    try:
        active = {m["activeWorkspace"]["id"] for m in json.loads(out)}
        rc, out, _ = run(["hyprctl", "-j", "workspaces"], 5, env)
        return any(w.get("hasfullscreen") and w.get("id") in active for w in json.loads(out))
    except (ValueError, KeyError, TypeError):
        return None


def open_windows():
    rc, out, _ = run(["hyprctl", "-j", "clients"], 5, hypr_env())
    if rc != 0:
        return None
    try:
        return len([c for c in json.loads(out) if c.get("mapped", True)])
    except ValueError:
        return None


def idle_minutes():
    """Minutos de inactividad que publica la shell de Rory (IdleMonitor); None si no hay fuente."""
    marker = RUNTIME / "idle-since"
    try:
        if not 0 <= time.time()-marker.stat().st_mtime <= 45:
            return None
        text = marker.read_text().strip()
    except OSError:
        return None
    if text == "active":
        return 0
    try:
        return max(0, (time.time() - int(text)) / 60)
    except ValueError:
        return None


def evaluate_rules(s, for_install=True):
    """Todas las reglas activas deben cumplirse (son condiciones Y). Devuelve cada una con su motivo."""
    r = s["rules"]
    out = []
    pw = None
    if r["acOnly"] or r["minBattery"]["enabled"]:
        pw = power_state()
    if r["acOnly"]:
        ok = pw["ac"] is True
        out.append({"rule": "acOnly", "ok": ok, "reason": "" if ok else "El equipo no está conectado a la corriente."})
    if r["minBattery"]["enabled"]:
        b = pw["battery"]
        ok = (b is not None and b >= r["minBattery"]["percent"]) or pw["ac"] is True
        out.append({"rule": "minBattery", "ok": ok,
                    "reason": "" if ok else "Batería desconocida" if b is None else "Batería al %d %% (mínimo %d %%)." % (b, r["minBattery"]["percent"])})
    if r["noGames"]:
        g = games_running()
        out.append({"rule": "noGames", "ok": not g, "reason": "" if not g else "Hay un juego en marcha (%s)." % ", ".join(g)})
    if r["noFullscreen"]:
        fs = fullscreen_active()
        ok = fs is False
        out.append({"rule": "noFullscreen", "ok": ok,
                    "reason": "" if ok else "Hay una ventana a pantalla completa." if fs else "No se puede saber si hay una ventana a pantalla completa."})
    if r["waitIdle"]["enabled"]:
        m = idle_minutes()
        ok = m is not None and m >= r["waitIdle"]["minutes"]
        out.append({"rule": "waitIdle", "ok": ok,
                    "reason": "" if ok else "No se puede saber si el equipo está inactivo (la shell de Rory no está en marcha)." if m is None
                    else "El equipo no lleva %d minutos inactivo." % r["waitIdle"]["minutes"]})
    if r["snapshot"] and for_install:
        sn = snapshot_info()
        out.append({"rule": "snapshot", "ok": sn["configured"],
                    "reason": "" if sn["configured"] else "Pediste una instantánea antes de actualizar, pero no hay un mecanismo configurado: " + sn["detail"]})
    blocked = [x for x in out if not x["ok"]]
    return {"ok": not blocked, "rules": out, "blocked": blocked,
            "explanation": "" if not blocked else "No se actualiza porque no se cumple: " + " ".join(b["reason"] for b in blocked)}


# ---------------------------------------------------------------- notificaciones
def notify(s, kind, title, body, urgency="normal"):
    if s["silent"] and urgency != "critical":
        return
    if kind in ("before", "during", "after", "available") and not s["notify"].get(kind) and urgency != "critical":
        return
    if have("notify-send"):
        return run(["notify-send", "-a", "Rory Update Center", "-i", "system-software-update", "-u", urgency, title, body], 10)[0] == 0
    return False


# ---------------------------------------------------------------- temporizadores de systemd (usuario)
UNIT_PREFIX = "rory-update-"


def engine_path():
    return str(Path(__file__).resolve().with_name("rory-update"))


def calendar_lines(sch):
    days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    d = ",".join(days[i - 1] for i in sch["days"])
    return ["OnCalendar=%s *-*-* %s:00" % (d, t) for t in sch["times"]]


def desired_units(s):
    """Unidades que deben existir según las preferencias. En pausa no hay ninguna activa."""
    units = {}
    exe = engine_path()
    auto_any = s["check"]["auto"] or s["download"]["auto"] or s["install"]["auto"]
    if s["paused"] or not auto_any:
        return units
    svc = ("[Unit]\nDescription=Rory Update Center · %s\nAfter=network-online.target\n\n[Service]\nType=oneshot\n"
           "ExecStart=%s auto --job %s\nNice=10\nIOSchedulingClass=idle\n")
    if s["check"]["auto"] or not s["schedule"]["enabled"]:
        units["check.service"] = svc % ("comprobación", exe, "check")
        units["check.timer"] = ("[Unit]\nDescription=Rory Update Center · comprobación periódica\n\n[Timer]\nOnBootSec=10min\n"
                                "OnUnitActiveSec=%dh\nRandomizedDelaySec=10min\n\n[Install]\nWantedBy=timers.target\n" % s["check"]["intervalHours"])
    if s["schedule"]["enabled"] and (s["download"]["auto"] or s["install"]["auto"]):
        units["auto.service"] = svc % ("actualización programada", exe, "scheduled")
        units["auto.timer"] = ("[Unit]\nDescription=Rory Update Center · programación\n\n[Timer]\n" + "\n".join(calendar_lines(s["schedule"])) +
                               "\nAccuracySec=1s\nPersistent=false\n\n[Install]\nWantedBy=timers.target\n")
    return units


def systemctl(*args):
    result=run(["systemctl","--user"]+list(args),30)
    if result[0] and args[0] not in ("show","is-active"):
        raise ValueError("No se pudo aplicar la programación: "+result[2][:250])
    return result


def apply_timers(s=None):
    s = s or load_settings()
    want = desired_units(s)
    if not want or not s["retries"]["enabled"] or s["paused"]:
        for unit in systemctl("list-units","--no-legend","--plain","rory-update-retry-*.timer")[1].splitlines():
            if re.fullmatch(r"rory-update-retry-\d+\.timer",unit.split()[0]):
                systemctl("stop",unit.split()[0])
    UNITS.mkdir(parents=True, exist_ok=True)
    changed = False
    for name in ("check.service", "check.timer", "auto.service", "auto.timer"):
        path = UNITS / (UNIT_PREFIX + name)
        if name in want:
            if not path.exists() or path.read_text() != want[name]:
                path.write_text(want[name])
                changed = True
        elif path.exists():
            if name.endswith(".timer"):
                systemctl("disable", "--now", path.name)
                if systemctl("is-active",path.name)[1].strip()=="active":
                    raise ValueError("El temporizador sigue activo: "+path.name)
            path.unlink()
            changed = True
    if changed:
        systemctl("daemon-reload")
    for name in ("check.timer", "auto.timer"):
        if name in want:
            systemctl("enable", "--now", UNIT_PREFIX + name)
            if changed:
                systemctl("restart", UNIT_PREFIX + name)
            if systemctl("is-active", UNIT_PREFIX+name)[1].strip()!="active":
                raise ValueError("El temporizador no está activo: "+name)
    return {"units": sorted(UNIT_PREFIX + n for n in want)}


def timers_state():
    out = {}
    for name in ("check.timer", "auto.timer"):
        unit = UNIT_PREFIX + name
        exists = (UNITS / unit).exists()
        rc, active, _ = systemctl("is-active", unit) if exists else (3, "inactive", "")
        nxt = ""
        if exists:
            rc2, show, _ = systemctl("show", unit, "-p", "NextElapseUSecRealtime", "--value")
            nxt = show.strip()
        out[name.split(".")[0]] = {"installed": exists, "active": active.strip() == "active", "next": nxt}
    return out


# ---------------------------------------------------------------- automatización
def pkexec_helper(args, timeout=60):
    """Llama al servicio privilegiado sin interfaz: solo funciona si Polkit lo autoriza sin pedir contraseña."""
    return run(["pkexec", "--disable-internal-agent", AUTO_HELPER] + args, timeout)


def schedule_retry(s, job, attempt):
    if not s["retries"]["enabled"] or attempt >= s["retries"]["count"] or s!=load_settings():
        return None
    delay = s["retries"]["delayMinutes"]
    rc, _, err = run(["systemd-run", "--user", "--collect", "--quiet", "--unit", "rory-update-retry-%d" % int(time.time()),
                      "--on-active=%dm" % delay, engine_path(), "auto", "--job", job, "--attempt", str(attempt + 1),"--revision",revision()], 20)
    return int(time.time()) + delay * 60 if rc == 0 else None


def record(st, **kw):
    with Lock("check",wait=True):
        latest=load_state()
        a=latest.setdefault("automation",{})
        if "notifiedCount" in st.get("automation",{}):
            a["notifiedCount"]=st["automation"]["notifiedCount"]
        a.update(kw)
        a["lastRun"]=int(time.time())
        save_state(latest)


def scheduled_slot(s,job,when):
    sch=s["schedule"]
    if not sch["enabled"]:
        return job!="scheduled"
    local=time.localtime(when)
    return job in ("scheduled","retry") and local.tm_wday+1 in sch["days"] and time.strftime("%H:%M",local) in sch["times"]


def eligible(s,version,job,install=True):
    current=load_settings()
    if current!=s or revision()!=version or current["paused"] or current["postponeUntil"]>time.time():
        return False
    if not current["install" if install else "download"]["auto"]:
        return False
    kind,started=job if isinstance(job,tuple) else (job,time.time())
    # Calendar selects the start of the job, including its configured notice interval.
    if not scheduled_slot(s,kind,started):
        return False
    svc=service_info()
    return svc["installed"] and svc["autoAuthorized"] and evaluate_rules(current,install)["ok"]


def auto(job="check", attempt=0, expected=None):
    with Lock("settings",wait=True):
        version=revision()
        if expected is not None and expected!=version:
            return {"result":"superseded"}
        s=load_settings()
    st = load_state()
    now = int(time.time())
    if not any(s[k]["auto"] for k in ("install","download","check")):
        return {"result":"disabled"}
    if job in ("scheduled","retry") and not scheduled_slot(s,job,now):
        return {"result":"outside-schedule"}
    if s["paused"]:
        record(st, lastResult="paused", message="Automatizaciones en pausa.")
        return {"result": "paused"}
    if s["postponeUntil"] > now:
        record(st, lastResult="postponed", message="Actualizaciones pospuestas.")
        return {"result": "postponed"}
    try:
        with Lock("auto"):
            if s["check"]["auto"] or job in ("scheduled", "retry") or s["install"]["auto"] or s["download"]["auto"]:
                st = check(s, quiet=True)
            if st.get("errors") or st.get("status") in ("error","stale","checking"):
                record(st,lastResult="error",message="Comprobación incompleta. No se actualizó.")
                return {"result":"error"}
            if any(i.get("ignored") for i in st.get("updates",[])) and (s["install"]["auto"] or not st.get("count")):
                record(st,lastResult="blocked",message="Paquetes excluidos. Revisa IgnorePkg antes de instalar.")
                return {"result":"blocked"}
            if st.get("count", 0) == 0:
                record(st, lastResult="uptodate", message="Sin actualizaciones.")
                return {"result": "uptodate"}
            if s["notify"]["available"] and st.get("count") != (st.get("automation") or {}).get("notifiedCount"):
                notify(s, "available", "Actualizaciones disponibles", "%d actualizaciones listas para instalar." % st["count"])
                st.setdefault("automation", {})["notifiedCount"] = st["count"]
            # Con programación, descargar/instalar solo ocurre en su horario.
            if s["schedule"]["enabled"] and job == "check":
                record(st, lastResult="checked", message="Comprobado; se instalará en el horario programado.")
                return {"result": "checked"}
            if not (s["install"]["auto"] or s["download"]["auto"]):
                record(st, lastResult="checked", message="Comprobado.")
                return {"result": "checked"}
            job=(job,now)
            svc = service_info()
            if not svc["installed"]:
                record(st, lastResult="needs-service", message="El servicio de actualizaciones no está instalado.")
                notify(s, "after", "Rory Update Center", "Para actualizar automáticamente instala el servicio desde el panel.")
                return {"result": "needs-service"}
            if not svc["autoAuthorized"]:
                record(st, lastResult="needs-authorization",
                       message="Las actualizaciones automáticas necesitan la modalidad «Autorizar futuras actualizaciones sin contraseña».")
                notify(s, "available", "Actualizaciones disponibles", "Abre Rory Update Center para instalarlas.")
                return {"result": "needs-authorization"}
            if s["install"]["auto"]:
                ev = evaluate_rules(s)
                if not ev["ok"]:
                    retry_at = schedule_retry(s, "retry", attempt)
                    record(st, lastResult="blocked", blocked=ev["blocked"], message=ev["explanation"], nextRetry=retry_at or 0)
                    return {"result": "blocked", "rules": ev}
                c = s["rules"]["confirmBeforeInstall"]
                if c["enabled"]:
                    if not notify(s, "before", "Actualización en %d min" % c["minutes"],
                           "Se instalarán %d actualizaciones. Puedes posponerlas desde Rory Update Center." % st["count"], "critical"):
                        record(st,lastResult="blocked",message="No se pudo entregar el aviso previo")
                        return {"result":"blocked"}
                    for _ in range(c["minutes"]*60):
                        time.sleep(1)
                        if revision()!=version:
                            return {"result":"superseded"}
                    if load_settings()!=s:
                        return {"result":"superseded"}
                    if s["paused"] or s["postponeUntil"] > time.time():
                        record(st, lastResult="postponed", message="Pospuesta por el usuario.")
                        return {"result": "postponed"}
                    ev = evaluate_rules(s)
                    if not ev["ok"]:
                        record(st, lastResult="blocked", blocked=ev["blocked"], message=ev["explanation"])
                        return {"result": "blocked", "rules": ev}
                elif s["notify"]["before"]:
                    notify(s, "before", "Actualizando el sistema", "Rory Update Center empieza a instalar %d actualizaciones." % st["count"])
                args = ["start", "--trigger", "auto"]
                if any(i["source"] == "repo" and i["installable"] for i in st["updates"]):
                    args += ["--system","--manifest",manifest(st["updates"])]
                for i in st["updates"]:
                    if i["source"] == "flatpak" and i["installation"] == "system":
                        args += ["--flatpak", i["name"] + "//" + i["branch"]]
                if s["rules"]["snapshot"]:
                    args.append("--snapshot")
                if "--system" in args and s["rules"]["retryNetwork"]:
                    args += ["--retry-network", "2"]
                refs=[i["name"]+"//"+i["branch"] for i in st["updates"] if i["source"]=="flatpak" and i["installation"]=="user"]
                if "--system" not in args and "--flatpak" not in args and "--snapshot" not in args:
                    if not eligible(s,version,job):
                        return {"result":"blocked"}
                    ok=user_flatpak(refs,s,version,job)
                    record(st,lastResult="done" if ok else "failed",message="Flatpak de usuario")
                    return {"result":"done" if ok else "failed"}
                if "--system" not in args and "--flatpak" not in args:
                    args.append("--snapshot-only")
                if not eligible(s,version,job):
                    return {"result":"blocked"}
                rc, out, err = pkexec_helper(args)
                if rc != 0:
                    retry_at = schedule_retry(s, "retry", attempt)
                    record(st, lastResult="failed", message=(err or out).strip()[-300:], nextRetry=retry_at or 0)
                    notify(s, "after", "No se pudo empezar la actualización", (err or out).strip()[-200:], "critical")
                    return {"result": "failed"}
                record(st, lastResult="started", message="Actualización automática en curso.", blocked=[])
                # La transacción continúa sola; el resultado lo vigila «auto --job watch».
                result=watch(s,json.loads(out)["id"],version,job,refs)
                return {"result":"started" if result=="done" else result}
            if not any(i["source"]=="repo" and i["installable"] for i in st["updates"]):
                record(st,lastResult="checked",message="Solo se descargan paquetes de repositorios")
                return {"result":"checked"}
            if not eligible(s,version,job,False):
                return {"result":"blocked"}
            rc,out,err=pkexec_helper(["download","--trigger","auto"])
            if rc:
                record(st,lastResult="failed",message=err or out)
                return {"result":"failed"}
            result=watch(s,json.loads(out)["id"],version,job,[])
            return {"result":"download-started" if result=="done" else result}
    except Locked:
        return {"result": "busy"}


def tx_status():
    return read_json(sys_path(TX_STATUS), None)


def user_flatpak(refs,s=None,version=None,job=None):
    for ref in refs:
        if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_.-]{1,254}//[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}",ref):
            return False
        info=["flatpak","info","--user","--show-commit",ref]
        rc,old,_=run(info)
        if rc or not old.strip():
            return False
        with Lock("settings",wait=True):
            if s and not eligible(s,version,job):
                return False
            child=subprocess.Popen(["flatpak","update","--user","--noninteractive","-y",ref],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        if child.wait():
            return False
        rc,new,_=run(info)
        if rc or not new.strip() or old==new:
            return False
    return bool(refs)


def watch(s,expected_id,version,job,refs,poll=1,limit=21600):
    start=time.monotonic()
    seen=set()
    during=False
    while time.monotonic()-start<limit:
        tx=tx_status()
        if not tx or tx.get("id")!=expected_id or time.time()-tx.get("updatedAt",0)>90:
            break
        install=tx.get("kind")=="upgrade"
        if tx["state"]=="running":
            token=tx.get("challenge")
            if token and token not in seen:
                with Lock("settings",wait=True):
                    ok=eligible(s,version,job,install)
                    pkexec_helper(["permit",token,"yes" if ok else "no"],10)
                seen.add(token)
            if not during and tx.get("phase")=="install":
                notify(s,"during","Instalando actualizaciones","No apagues el equipo")
                during=True
            time.sleep(poll)
            continue
        result=tx["state"]
        if result=="done" and refs and not user_flatpak(refs,s,version,job):
            result="failed"
            tx["error"]="No se completó Flatpak de usuario"
        record(load_state(),lastResult=result,message=tx.get("error") or "")
        if result=="done":
            notify(s,"after","Actualización terminada" if install else "Descarga terminada","Comprueba el resultado en Rory")
            if install and tx.get("reboot"):
                maybe_reboot(s,expected_id,version)
        else:
            notify(s,"after","Actualización incompleta",tx.get("error") or "Consulta el registro","critical")
        try:
            check(load_settings(),quiet=True)
        except Locked:
            pass
        return result
    record(load_state(),lastResult="interrupted",message="Transacción sin confirmar. Revisa el historial y pacman.")
    return "interrupted"


def maybe_reboot(s,expected_id=None,version=None):
    r=s["rules"]["autoReboot"]
    if not (expected_id and r["enabled"] and r["consent"]):
        return False
    for tick in range(181):
        tx=tx_status() or {}
        if (revision()!=version or load_settings()!=s or not s["install"]["auto"] or s["paused"]
            or tx.get("id")!=expected_id or tx.get("state")!="done" or not tx.get("reboot")
            or open_windows()!=0 or not service_info()["autoAuthorized"]):
            return False
        if tick in (0,180):
            rc,sessions,_=run(["loginctl","list-sessions","--no-legend","--no-pager"],5)
            if rc or len(sessions.strip().splitlines())!=1 or not evaluate_rules(s)["ok"]:
                return False
        if tick==0 and not notify(s,"after","Reinicio automático en tres minutos","Desactiva el reinicio o pausa para cancelar.","critical"):
            return False
        if tick<180:
            time.sleep(1)
    with Lock("settings",wait=True):
        if revision()!=version or load_settings()!=s or open_windows()!=0 or (tx_status() or {}).get("id")!=expected_id:
            return False
        return run(["systemctl","--check-inhibitors=yes","--no-ask-password","reboot"],30)[0]==0


def history(limit=200):
    out = []
    try:
        lines = sys_path(HISTORY).read_text().splitlines()
    except OSError:
        return out
    for line in lines[-limit:]:
        try:
            e = json.loads(line)
            if isinstance(e, dict):
                out.append(e)
        except ValueError:
            continue
    return list(reversed(out))


def probe():
    s = load_settings()
    unfinished=read_json(sys_path("/var/lib/rory-update/pending.json"))
    tx=tx_status()
    interrupted=bool(unfinished and (not tx or tx.get("id")!=unfinished.get("id") or time.time()-tx.get("updatedAt",0)>90))
    return {"interrupted":interrupted,"distro": distro(), "service": service_info(), "snapshots": snapshot_info(), "lock": pacman_lock(),
            "timers": timers_state(), "flatpak": have("flatpak"), "fwupd": have("fwupdmgr"),
            "rules": evaluate_rules(s) if any(v if isinstance(v, bool) else v.get("enabled") for k, v in s["rules"].items() if k not in ("retryNetwork", "confirmBeforeInstall", "autoReboot")) else {"ok": True, "rules": [], "blocked": [], "explanation": ""},
            "engine": engine_path()}


# ---------------------------------------------------------------- línea de órdenes
def main(argv):
    if not argv:
        print("uso: rory-update check|info ID [--security]|probe|settings|set CLAVE JSON|reset|apply-timers|auto [--job J]|rules|history", file=sys.stderr)
        return 2
    cmd = argv[0]
    if cmd in ("set","reset","apply-timers"):
        with Lock("settings",wait=True):
            return dispatch(argv)
    return dispatch(argv)


def dispatch(argv):
    cmd=argv[0]
    try:
        if cmd == "check":
            try:
                st = check()
            except Locked:
                print(json.dumps({"busy": True}))
                return 3
            print(json.dumps({"count": st.get("count",0), "errors": st["errors"]}, ensure_ascii=False))
            if st["errors"]:
                return 1
        elif cmd == "info":
            print(json.dumps(info(argv[1], "--security" in argv), ensure_ascii=False))
        elif cmd == "probe":
            print(json.dumps(probe(), ensure_ascii=False))
        elif cmd == "settings":
            print(json.dumps(load_settings(), ensure_ascii=False))
        elif cmd == "set":
            if len(argv) != 3:
                raise ValueError("uso: set CLAVE VALOR_JSON")
            path, value = argv[1], json.loads(argv[2])
            s = load_settings()
            v = validate(path, value)
            # El reinicio automático exige su consentimiento explícito aparte.
            if path == "rules.autoReboot.enabled" and v and not s["rules"]["autoReboot"]["consent"]:
                raise ValueError("Primero confirma el consentimiento para reiniciar automáticamente.")
            if path == "rules.autoReboot.consent" and not v:
                s["rules"]["autoReboot"]["enabled"] = False
            set_path(s, path, v)
            save_settings(s)
            if path.split(".")[0] in ("check", "download", "install", "schedule", "paused", "retries"):
                apply_timers(s)
            print(json.dumps({"ok": True, "settings": s}, ensure_ascii=False))
        elif cmd == "reset":
            s = copy(DEFAULTS)
            save_settings(s)
            apply_timers(s)
            print(json.dumps({"ok": True}))
        elif cmd == "apply-timers":
            print(json.dumps(apply_timers()))
        elif cmd == "auto":
            job = argv[argv.index("--job") + 1] if "--job" in argv else "check"
            attempt = int(argv[argv.index("--attempt") + 1]) if "--attempt" in argv else 0
            if job not in ("check", "scheduled", "retry"):
                raise ValueError("Trabajo desconocido")
            expected=argv[argv.index("--revision")+1] if "--revision" in argv else None
            if job=="retry" and expected is None and not SANDBOX:
                print(json.dumps(dict(result="superseded")))
                return 0
            print(json.dumps(auto(job, attempt,expected), ensure_ascii=False))
        elif cmd=="user-flatpak":
            expected=argv[1]
            if expected!="-":
                for _ in range(21600):
                    tx=tx_status() or {}
                    if tx.get("id")!=expected or time.time()-tx.get("updatedAt",0)>90:
                        return 1
                    if tx.get("state")!="running":
                        if tx["state"]!="done":
                            return 1
                        break
                    time.sleep(1)
                else:
                    return 1
            return 0 if user_flatpak(argv[2:]) else 1
        elif cmd=="revoke-temporary":
            try:
                revoke_temporary()
            except Exception as error:
                raise ValueError("No se pudo confirmar la revocación temporal") from error
            print('{"ok":true}')
        elif cmd=="verify-revoke":
            for _ in range(30):
                svc=service_info()
                if not svc["autoAuthorized"] and not svc["uncertain"]:
                    print('{"ok":true}')
                    return 0
                time.sleep(.2)
            raise ValueError("Revocación sin confirmar")
        elif cmd == "rules":
            print(json.dumps(evaluate_rules(load_settings()), ensure_ascii=False))
        elif cmd == "history":
            print(json.dumps(history(), ensure_ascii=False))
        else:
            raise ValueError("Orden desconocida: " + cmd)
    except (OSError, ValueError, KeyError, IndexError) as e:
        print(json.dumps({"ok": False, "error": str(e)}, ensure_ascii=False))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
