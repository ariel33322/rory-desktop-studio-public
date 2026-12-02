"""Validation of decorations imported in Studio › Decoraciones."""

import json
import os
import struct
import subprocess
import sys
import tempfile
import unittest
import zlib

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts", "decor-import.py")


def run(path, target):
    out = subprocess.run([sys.executable, "-I", SCRIPT, path, target], capture_output=True, text=True, check=False)
    return json.loads(out.stdout)


def png(width, height):
    raw = b"".join(b"\x00" + b"\xff\x00\x00\xff" * width for _ in range(height))
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)) \
        + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")


class DecorImport(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.target = os.path.join(self.dir.name, "decor-assets")

    def tearDown(self):
        self.dir.cleanup()

    def write(self, name, data):
        path = os.path.join(self.dir.name, name)
        with open(path, "wb") as handle:
            handle.write(data if isinstance(data, bytes) else data.encode())
        return path

    def test_valid_svg_is_copied(self):
        path = self.write("rosa.svg", '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 40 20"><path d="M0 0 L40 20" fill="#f00"/>'
                                      '<use href="#a"/></svg>')
        result = run(path, self.target)
        self.assertTrue(result["ok"], result)
        self.assertEqual((result["width"], result["height"]), (40, 20))
        self.assertTrue(os.path.isfile(os.path.join(self.target, result["file"])))
        self.assertEqual(result["name"], "rosa")

    def test_valid_png(self):
        result = run(self.write("hoja.png", png(3, 2)), self.target)
        self.assertTrue(result["ok"], result)
        self.assertEqual((result["width"], result["height"]), (3, 2))

    def test_rejects_scripts_handlers_and_external_refs(self):
        for body in ('<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>',
                     '<svg xmlns="http://www.w3.org/2000/svg" onload="x()"></svg>',
                     '<svg xmlns="http://www.w3.org/2000/svg"><image href="http://evil/x.png"/></svg>',
                     '<svg xmlns="http://www.w3.org/2000/svg"><foreignObject/></svg>'):
            result = run(self.write("x.svg", body), self.target)
            self.assertFalse(result["ok"], body)
        self.assertFalse(os.path.exists(self.target) and os.listdir(self.target))

    def test_rejects_entities_and_bad_files(self):
        bomb = '<?xml version="1.0"?><!DOCTYPE svg [<!ENTITY a "aaaa">]><svg xmlns="http://www.w3.org/2000/svg">&a;</svg>'
        self.assertFalse(run(self.write("b.svg", bomb), self.target)["ok"])
        self.assertFalse(run(self.write("fake.png", b"not a png"), self.target)["ok"])
        self.assertFalse(run(self.write("doc.txt", "hola"), self.target)["ok"])
        self.assertFalse(run(os.path.join(self.dir.name, "missing.svg"), self.target)["ok"])
        self.assertFalse(run(self.write("html.svg", "<html></html>"), self.target)["ok"])

    def test_rejects_large_files(self):
        big = self.write("big.svg", '<svg xmlns="http://www.w3.org/2000/svg">' + " " * (4 * 1024 * 1024 + 10) + "</svg>")
        self.assertFalse(run(big, self.target)["ok"])


if __name__ == "__main__":
    unittest.main()
