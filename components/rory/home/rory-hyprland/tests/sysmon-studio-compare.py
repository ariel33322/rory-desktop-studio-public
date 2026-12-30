#!/usr/bin/env python3
"""Compare the original overlay with the migrated design (same samples, same
theme). The studio surface is cropped at the place the overlay occupies."""
import json, sys
from pathlib import Path
from PIL import Image, ImageChops

out = Path(sys.argv[1])
legacy = json.loads((out / "legacy.json").read_text())
studio = json.loads((out / "studio.json").read_text())
a = Image.open(out / "legacy.png").convert("RGBA")
b = Image.open(out / "studio.png").convert("RGBA")
corner = legacy["corner"]
w, h = a.size
sw = legacy["screenW"]
lx = sw - legacy["marginX"] - w if corner.endswith("right") else legacy["marginX"]
ly = legacy["marginY"]           # the harness keeps a top corner
crop = b.crop((lx - studio["x"], ly - studio["y"], lx - studio["x"] + w, ly - studio["y"] + h))
crop.save(out / "studio-crop.png")
diff = ImageChops.difference(a, crop)
px = list(diff.get_flattened_data()) if hasattr(diff, "get_flattened_data") else list(diff.getdata())
big = sum(1 for p in px if max(p) > 24)
small = sum(1 for p in px if 0 < max(p) <= 24)
peak = max(max(p) for p in px)
total = len(px)
diff.point(lambda v: min(255, v * 4)).save(out / "diff.png")
print(f"compat: {w}x{h} px · iguales {total - big - small} · leves (≤24) {small} · distintos {big} ({100 * big / total:.3f} %) · máx {peak}")
sys.exit(0 if big / total < 0.002 else 1)
