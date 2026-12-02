#!/usr/bin/env python3
"""Validates an SVG or PNG chosen in Studio › Decoraciones and copies it into
the project's decor-assets/ folder, so decorations keep working even if the
original file moves. Prints one JSON object: {"ok": true, ...} or
{"ok": false, "error": "..."}. Uses only the standard library.

SVG files are rejected when they contain scripts, event handlers, external
references, entities/DOCTYPE or embedded foreign content. PNG files must have
a valid signature and reasonable dimensions.
"""

import hashlib
import json
import os
import re
import shutil
import struct
import sys
import xml.parsers.expat

MAX_BYTES = 4 * 1024 * 1024
MAX_SIDE = 4096
SVG_NS = "http://www.w3.org/2000/svg"


def fail(message):
    print(json.dumps({"ok": False, "error": message}, ensure_ascii=False))
    return 1


def png_size(data):
    if data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        raise ValueError("No es un PNG válido.")
    width, height = struct.unpack(">II", data[16:24])
    return width, height


def parse_length(value):
    match = re.match(r"\s*([0-9.]+)", value or "")
    return float(match.group(1)) if match else None


def svg_size(data):
    state = {"root": None, "width": None, "height": None, "viewbox": None, "depth": 0}
    problems = []

    def start(name, attrs):
        local = name.split("}")[-1].lower()
        if state["root"] is None:
            state["root"] = local
            state["width"] = parse_length(attrs.get("width"))
            state["height"] = parse_length(attrs.get("height"))
            state["viewbox"] = attrs.get("viewBox")
        if local in ("script", "foreignobject", "iframe", "embed", "object"):
            problems.append("contiene <" + local + ">")
        for key, value in attrs.items():
            k = key.split("}")[-1].lower()
            if k.startswith("on"):
                problems.append("contiene el manejador de eventos " + k)
            if k == "href":
                v = value.strip()
                if not (v.startswith("#") or v.startswith("data:image/")):
                    problems.append("hace referencia a un recurso externo")
            if "javascript:" in value.lower():
                problems.append("contiene javascript:")
            if k == "style" and "url(" in value and "url(#" not in value:
                problems.append("usa url() externa en estilos")

    def forbid(*_args):
        raise ValueError("Los SVG con DOCTYPE o entidades no se admiten.")

    parser = xml.parsers.expat.ParserCreate(namespace_separator="}")
    parser.StartElementHandler = start
    parser.StartDoctypeDeclHandler = forbid
    parser.EntityDeclHandler = forbid
    parser.ExternalEntityRefHandler = lambda *a: False
    try:
        parser.Parse(data, True)
    except xml.parsers.expat.ExpatError as error:
        raise ValueError("El SVG no es XML válido: " + str(error)) from error
    if state["root"] != "svg":
        raise ValueError("El archivo no tiene un elemento <svg> raíz.")
    if problems:
        raise ValueError("SVG rechazado por seguridad: " + "; ".join(sorted(set(problems))) + ".")
    width, height = state["width"], state["height"]
    if (not width or not height) and state["viewbox"]:
        parts = re.split(r"[\s,]+", state["viewbox"].strip())
        if len(parts) == 4:
            width, height = float(parts[2]), float(parts[3])
    return round(width or 100), round(height or 100)


def main(argv):
    if len(argv) != 3:
        return fail("Uso: decor-import.py ARCHIVO CARPETA_DESTINO")
    source, target = argv[1], argv[2]
    if source.startswith("file://"):
        from urllib.parse import unquote
        source = unquote(source[7:])
    extension = os.path.splitext(source)[1].lower()
    if extension not in (".svg", ".png"):
        return fail("Solo se admiten archivos SVG y PNG.")
    try:
        if not os.path.isfile(source):
            return fail("El archivo no existe o no es un archivo normal.")
        size = os.path.getsize(source)
        if size > MAX_BYTES:
            return fail("El archivo supera el límite de 4 MiB.")
        with open(source, "rb") as handle:
            data = handle.read()
    except OSError as error:
        return fail("No se pudo leer el archivo: " + error.strerror)
    try:
        width, height = png_size(data) if extension == ".png" else svg_size(data)
    except ValueError as error:
        return fail(str(error))
    if width < 1 or height < 1 or width > MAX_SIDE * 4 or height > MAX_SIDE * 4:
        return fail("Dimensiones no válidas.")
    if extension == ".png" and (width > MAX_SIDE or height > MAX_SIDE):
        return fail("El PNG supera 4096 píxeles por lado.")
    digest = hashlib.sha1(data).hexdigest()[:12]
    name = re.sub(r"[^\w .-]", "", os.path.splitext(os.path.basename(source))[0])[:48] or "Imagen"
    file = digest + extension
    try:
        os.makedirs(target, exist_ok=True)
        destination = os.path.join(target, file)
        if not os.path.exists(destination):
            temporary = destination + ".tmp"
            shutil.copyfile(source, temporary)
            os.replace(temporary, destination)
    except OSError as error:
        return fail("No se pudo copiar a decor-assets: " + error.strerror)
    print(json.dumps({"ok": True, "id": digest, "file": file, "name": name, "width": width, "height": height,
                      "kind": extension[1:]}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
