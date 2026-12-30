#!/usr/bin/env python3
"""Rory Bar Studio · biblioteca local de recursos gráficos (solo biblioteca estándar).

Órdenes (salida: una línea JSON por orden):
  import <biblioteca> <archivo>...      copia validada → <biblioteca>/<sha256>.<ext>
  svgshape <archivo.svg>                trazados vectoriales de un SVG (para formas)
  export <biblioteca> <perfil.json> <destino.rorybar>
  unpack <biblioteca> <paquete.rorybar> imprime el perfil; guarda sus recursos verificados
  remove <biblioteca> <sha256>          borra una copia de la biblioteca (nunca el original)

Seguridad:
  · el tipo se reconoce por el contenido (no por la extensión);
  · límites de tamaño de archivo, de dimensiones y de memoria de las animaciones;
  · SVG: sin DOCTYPE/entidades, sin scripts, foreignObject, manejadores on* ni
    referencias externas (solo «#ancla» y «data:image/…»);
  · paquete: el nombre de cada recurso es su SHA-256 verificado y la extensión
    la del tipo detectado; nunca se usa una ruta del paquete.
"""
import base64, hashlib, json, os, re, struct, sys, tempfile
import xml.etree.ElementTree as ET

MAX_FILE = 32 * 1024 * 1024
MAX_SIDE = 8192
MAX_PIXELS = 40_000_000
MAX_ANIM_BYTES = 512 * 1024 * 1024     # fotogramas × ancho × alto × 4
MAX_BUNDLE = 256 * 1024 * 1024
EXT = {"png": "png", "apng": "png", "jpeg": "jpg", "gif": "gif", "webp": "webp", "svg": "svg"}


class Bad(Exception):
    pass


def sniff(data):
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "apng" if b"acTL" in data[:4096] and data.find(b"acTL") < data.find(b"IDAT") else "png"
    if data[:3] == b"\xff\xd8\xff":
        return "jpeg"
    if data[:6] in (b"GIF87a", b"GIF89a"):
        return "gif"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "webp"
    head = data[:2048].lstrip(b"\xef\xbb\xbf").lstrip()
    if head.startswith(b"<?xml") or head.startswith(b"<svg") or head.startswith(b"<!--"):
        if b"<svg" in data[:65536]:
            return "svg"
    raise Bad("Formato no admitido (PNG, JPG, SVG, WebP, GIF o APNG)")


def png_info(data):
    w, h = struct.unpack(">II", data[16:24])
    frames = 1
    i = data.find(b"acTL")
    if i > 0:
        frames = struct.unpack(">I", data[i + 4:i + 8])[0]
    return w, h, frames


def jpeg_info(data):
    i = 2
    while i < len(data) - 9:
        if data[i] != 0xFF:
            i += 1
            continue
        marker = data[i + 1]
        if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
            h, w = struct.unpack(">HH", data[i + 5:i + 9])
            return w, h, 1
        if marker in (0xD8, 0x01) or 0xD0 <= marker <= 0xD7:
            i += 2
            continue
        i += 2 + struct.unpack(">H", data[i + 2:i + 4])[0]
    raise Bad("JPG dañado")


def gif_info(data):
    w, h = struct.unpack("<HH", data[6:10])
    frames, i = 0, 13
    flags = data[10]
    if flags & 0x80:
        i += 3 * (2 << (flags & 7))
    while i < len(data):
        b = data[i]
        if b == 0x2C:                       # descriptor de imagen
            frames += 1
            lf = data[i + 9]
            i += 10
            if lf & 0x80:
                i += 3 * (2 << (lf & 7))
            i += 1                          # tamaño mínimo LZW
            while i < len(data) and data[i]:
                i += data[i] + 1
            i += 1
        elif b == 0x21:                     # extensión
            i += 2
            while i < len(data) and data[i]:
                i += data[i] + 1
            i += 1
        elif b == 0x3B:
            break
        else:
            raise Bad("GIF dañado")
    if not frames:
        raise Bad("GIF sin imágenes")
    return w, h, frames


def webp_info(data):
    chunk = data[12:16]
    if chunk == b"VP8X":
        w = 1 + int.from_bytes(data[24:27], "little")
        h = 1 + int.from_bytes(data[27:30], "little")
        return w, h, max(1, data.count(b"ANMF"))
    if chunk == b"VP8L":
        b = int.from_bytes(data[21:25], "little")
        return (b & 0x3FFF) + 1, ((b >> 14) & 0x3FFF) + 1, 1
    if chunk == b"VP8 ":
        w, h = struct.unpack("<HH", data[26:30])
        return w & 0x3FFF, h & 0x3FFF, 1
    raise Bad("WebP dañado")


SVG_NS = "{http://www.w3.org/2000/svg}"
XLINK = "{http://www.w3.org/1999/xlink}href"
BANNED = {"script", "foreignObject", "iframe", "embed", "object", "audio", "video", "handler", "listener"}


def local(tag):
    return tag.split("}", 1)[-1] if isinstance(tag, str) else ""


def svg_clean(data):
    text = data.decode("utf-8", "strict")
    if re.search(r"<!DOCTYPE|<!ENTITY", text, re.I):
        raise Bad("SVG con DOCTYPE o entidades: no se admite por seguridad")
    try:
        root = ET.fromstring(text)
    except ET.ParseError as e:
        raise Bad("SVG mal formado: %s" % e)
    if local(root.tag) != "svg":
        raise Bad("No es un SVG")
    removed = 0
    for parent in list(root.iter()):
        for child in list(parent):
            if local(child.tag) in BANNED:
                parent.remove(child)
                removed += 1
    for el in root.iter():
        for k in list(el.attrib):
            v = el.attrib[k].strip()
            name = local(k).lower()
            if name.startswith("on"):
                del el.attrib[k]; removed += 1
            elif name == "href" and not (v.startswith("#") or v.startswith("data:image/")):
                del el.attrib[k]; removed += 1
            elif "javascript:" in v.lower() or re.search(r"url\(\s*['\"]?(?!#)", v):
                del el.attrib[k]; removed += 1
    ET.register_namespace("", "http://www.w3.org/2000/svg")
    ET.register_namespace("xlink", "http://www.w3.org/1999/xlink")
    out = ET.tostring(root, encoding="utf-8", xml_declaration=True)
    return out, removed


def length(v):
    m = re.match(r"\s*([0-9.]+)", v or "")
    return float(m.group(1)) if m else 0


def svg_info(data):
    root = ET.fromstring(data.decode("utf-8"))
    vb = [float(x) for x in re.split(r"[\s,]+", root.get("viewBox", "").strip()) if x] or None
    w, h = length(root.get("width")), length(root.get("height"))
    if vb and len(vb) == 4:
        w, h = w or vb[2], h or vb[3]
    return max(1, round(w or 256)), max(1, round(h or 256)), 1


def validate(data):
    if len(data) > MAX_FILE:
        raise Bad("El archivo supera 32 MiB")
    kind = sniff(data)
    note = ""
    if kind == "svg":
        data, removed = svg_clean(data)
        if removed:
            note = "Se quitaron %d elementos o atributos activos del SVG" % removed
        w, h, frames = svg_info(data)
    else:
        w, h, frames = {"png": png_info, "apng": png_info, "jpeg": jpeg_info, "gif": gif_info, "webp": webp_info}[kind](data)
    if w < 1 or h < 1 or w > MAX_SIDE or h > MAX_SIDE or w * h > MAX_PIXELS:
        raise Bad("Dimensiones excesivas: %d × %d (máximo %d px por lado y 40 MP)" % (w, h, MAX_SIDE))
    if frames * w * h * 4 > MAX_ANIM_BYTES:
        raise Bad("Animación demasiado grande para la memoria (%d fotogramas de %d × %d)" % (frames, w, h))
    if kind == "apng" and frames > 1:
        note = "APNG: Qt no lo anima en este sistema; se mostrará su primer fotograma"
    return data, {"kind": kind, "ext": EXT[kind], "width": w, "height": h, "frames": frames,
                  "animated": frames > 1 and kind in ("gif", "webp"), "size": len(data), "note": note}


def store(lib, data, info):
    os.makedirs(lib, mode=0o700, exist_ok=True)
    sha = hashlib.sha256(data).hexdigest()
    dest = os.path.join(lib, sha + "." + info["ext"])
    if not os.path.exists(dest):
        fd, tmp = tempfile.mkstemp(dir=lib, prefix=".tmp-")
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.chmod(tmp, 0o600)
        os.replace(tmp, dest)
        info["duplicate"] = False
    else:
        info["duplicate"] = True
    info["sha"] = sha
    info["file"] = sha + "." + info["ext"]
    return info


def cmd_import(lib, paths):
    out = []
    for p in paths:
        try:
            if not os.path.isfile(p):
                raise Bad("No es un archivo")
            if os.path.getsize(p) > MAX_FILE:
                raise Bad("El archivo supera 32 MiB")
            with open(p, "rb") as f:
                data = f.read(MAX_FILE + 1)
            data, info = validate(data)
            info = store(lib, data, info)
            info["name"] = os.path.splitext(os.path.basename(p))[0][:80] or "Recurso"
            info["ok"] = True
        except (Bad, UnicodeDecodeError, OSError, struct.error, IndexError) as e:
            info = {"ok": False, "error": str(e) if isinstance(e, Bad) else "Archivo dañado o ilegible", "name": os.path.basename(p)}
        out.append(info)
    print(json.dumps({"ok": True, "items": out}))


NUM = r"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?"


def parse_transform(t):
    m = [1, 0, 0, 1, 0, 0]

    def mul(a, b):
        return [a[0] * b[0] + a[2] * b[1], a[1] * b[0] + a[3] * b[1], a[0] * b[2] + a[2] * b[3],
                a[1] * b[2] + a[3] * b[3], a[0] * b[4] + a[2] * b[5] + a[4], a[1] * b[4] + a[3] * b[5] + a[5]]
    import math
    for name, args in re.findall(r"(\w+)\s*\(([^)]*)\)", t or ""):
        v = [float(x) for x in re.findall(NUM, args)]
        if name == "matrix" and len(v) == 6:
            n = v
        elif name == "translate":
            n = [1, 0, 0, 1, v[0] if v else 0, v[1] if len(v) > 1 else 0]
        elif name == "scale":
            n = [v[0] if v else 1, 0, 0, v[1] if len(v) > 1 else (v[0] if v else 1), 0, 0]
        elif name == "rotate":
            a = math.radians(v[0] if v else 0)
            c, s = math.cos(a), math.sin(a)
            n = [c, s, -s, c, 0, 0]
            if len(v) == 3:
                n = mul(mul([1, 0, 0, 1, v[1], v[2]], n), [1, 0, 0, 1, -v[1], -v[2]])
        else:
            continue
        m = mul(m, n)
    return m


def cmd_svgshape(path):
    with open(path, "rb") as f:
        data, info = validate(f.read(MAX_FILE + 1))
    if info["kind"] != "svg":
        raise Bad("No es un SVG")
    root = ET.fromstring(data.decode("utf-8"))
    vb = [float(x) for x in re.split(r"[\s,]+", root.get("viewBox", "").strip()) if x]
    if len(vb) != 4:
        vb = [0, 0, info["width"], info["height"]]
    parts = []

    def walk(el, m):
        tag = local(el.tag)
        here = parse_transform(el.get("transform"))
        mm = [m[0] * here[0] + m[2] * here[1], m[1] * here[0] + m[3] * here[1], m[0] * here[2] + m[2] * here[3],
              m[1] * here[2] + m[3] * here[3], m[0] * here[4] + m[2] * here[5] + m[4], m[1] * here[4] + m[3] * here[5] + m[5]]
        d = None
        g = lambda k: float(re.findall(NUM, el.get(k, "0"))[0]) if re.findall(NUM, el.get(k, "0")) else 0.0
        if tag == "path":
            d = el.get("d", "")
        elif tag == "rect":
            x, y, w, h = g("x"), g("y"), g("width"), g("height")
            d = "M%s %sH%sV%sH%sZ" % (x, y, x + w, y + h, x)
        elif tag in ("circle", "ellipse"):
            cx, cy = g("cx"), g("cy")
            rx = g("r") if tag == "circle" else g("rx")
            ry = g("r") if tag == "circle" else g("ry")
            d = "M%s %sA%s %s 0 1 0 %s %sA%s %s 0 1 0 %s %sZ" % (cx - rx, cy, rx, ry, cx + rx, cy, rx, ry, cx - rx, cy)
        elif tag in ("polygon", "polyline"):
            pts = re.findall(NUM, el.get("points", ""))
            if len(pts) >= 4:
                d = "M" + " ".join(pts[:2]) + "L" + " ".join(pts[2:]) + ("Z" if tag == "polygon" else "")
        elif tag == "line":
            d = "M%s %sL%s %s" % (g("x1"), g("y1"), g("x2"), g("y2"))
        if d and re.fullmatch(r"[\s0-9MmLlHhVvCcSsQqTtAaZz.,eE+-]*", d):
            parts.append({"d": d[:200000], "m": [round(v, 6) for v in mm]})
        for c in el:
            if local(c.tag) not in ("defs", "clipPath", "mask", "symbol", "pattern", "marker"):
                walk(c, mm)
    walk(root, [1, 0, 0, 1, 0, 0])
    if not parts:
        raise Bad("El SVG no contiene formas vectoriales utilizables")
    print(json.dumps({"ok": True, "svg": parts[:200], "viewBox": vb}))


def cmd_export(lib, profile_path, out):
    with open(profile_path, "r", encoding="utf-8") as f:
        profile = json.load(f)
    refs = set(re.findall(r'"([0-9a-f]{64})"', json.dumps(profile)))
    resources, missing, total = {}, [], 0
    for sha in sorted(refs):
        files = [n for n in os.listdir(lib) if n.startswith(sha + ".")] if os.path.isdir(lib) else []
        if not files:
            missing.append(sha)
            continue
        with open(os.path.join(lib, files[0]), "rb") as f:
            data = f.read()
        if hashlib.sha256(data).hexdigest() != sha:
            missing.append(sha)
            continue
        total += len(data)
        if total > MAX_BUNDLE:
            raise Bad("Los recursos superan 256 MiB")
        resources[sha] = {"ext": files[0].rsplit(".", 1)[1], "data": base64.b64encode(data).decode("ascii")}
    bundle = {"format": "rory-bar-bundle", "version": 1, "profile": profile, "resources": resources}
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(os.path.abspath(out)) or ".", prefix=".rorybar-")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(bundle, f)
    os.replace(tmp, out)
    print(json.dumps({"ok": True, "resources": len(resources), "missing": missing, "bytes": total}))


def cmd_unpack(lib, path):
    if os.path.getsize(path) > MAX_BUNDLE * 4 // 3 + 16 * 1024 * 1024:
        raise Bad("El paquete es demasiado grande")
    with open(path, "r", encoding="utf-8") as f:
        try:
            bundle = json.load(f)
        except ValueError:
            raise Bad("El paquete no es JSON válido")
    if not isinstance(bundle, dict):
        raise Bad("Paquete inválido")
    if bundle.get("format") == "rory-bar-profile":      # perfil simple (sin recursos)
        print(json.dumps({"ok": True, "profile": bundle, "resources": [], "rejected": []}))
        return
    if bundle.get("format") != "rory-bar-bundle" or bundle.get("version") != 1 or not isinstance(bundle.get("resources"), dict):
        raise Bad("No es un paquete de Rory Bar Studio")
    saved, rejected = [], []
    for sha, item in bundle["resources"].items():
        try:
            if not re.fullmatch(r"[0-9a-f]{64}", sha) or not isinstance(item, dict) or not isinstance(item.get("data"), str):
                raise Bad("Entrada inválida")
            data = base64.b64decode(item["data"], validate=True)
            if hashlib.sha256(data).hexdigest() != sha:
                raise Bad("La suma SHA-256 no coincide")
            if sniff(data) == "svg" and svg_clean(data)[1]:
                raise Bad("El SVG contiene elementos activos")
            clean, info = validate(data)
            info["size"] = len(data)
            info = store(lib, data if info["kind"] == "svg" else clean, info)
            info["name"] = "Recurso importado"
            saved.append(info)
        except (Bad, ValueError, UnicodeDecodeError, struct.error, IndexError) as e:
            rejected.append({"sha": sha if isinstance(sha, str) and len(sha) <= 64 else "?", "error": str(e)})
    print(json.dumps({"ok": True, "profile": bundle.get("profile"), "resources": saved, "rejected": rejected}))


def cmd_remove(lib, sha):
    if not re.fullmatch(r"[0-9a-f]{64}", sha):
        raise Bad("Identificador inválido")
    removed = 0
    for n in os.listdir(lib) if os.path.isdir(lib) else []:
        if n.startswith(sha + ".") and os.path.isfile(os.path.join(lib, n)):
            os.remove(os.path.join(lib, n))
            removed += 1
    print(json.dumps({"ok": True, "removed": removed}))


def main(argv):
    try:
        if len(argv) >= 3 and argv[0] == "import":
            cmd_import(argv[1], argv[2:])
        elif len(argv) == 2 and argv[0] == "svgshape":
            cmd_svgshape(argv[1])
        elif len(argv) == 4 and argv[0] == "export":
            cmd_export(argv[1], argv[2], argv[3])
        elif len(argv) == 3 and argv[0] == "unpack":
            cmd_unpack(argv[1], argv[2])
        elif len(argv) == 3 and argv[0] == "remove":
            cmd_remove(argv[1], argv[2])
        else:
            raise Bad("Orden desconocida")
    except Bad as e:
        print(json.dumps({"ok": False, "error": str(e)}))
    except (OSError, ValueError, UnicodeDecodeError) as e:
        print(json.dumps({"ok": False, "error": "No se pudo leer o escribir: %s" % e.__class__.__name__}))


if __name__ == "__main__":
    main(sys.argv[1:])
