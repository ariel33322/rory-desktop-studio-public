#!/usr/bin/env python3
"""Deterministic collector output for the Rory System Monitor Studio tests.

Shapes are those of scripts/rory-sysmon.py (one real sample of this machine is
used as template when given); values follow fixed curves so that captures of
the original overlay and of the migrated design can be compared pixel by pixel.
"""
import json, math, sys

def template(path):
    hello = sample = None
    if path:
        for line in open(path):
            d = json.loads(line)
            if d.get("type") == "hello": hello = d
            elif d.get("type") == "sample": sample = d
    if not hello or not sample:
        raise SystemExit("plantilla incompleta")
    return hello, sample

def main():
    hello, base = template(sys.argv[1])
    count = int(sys.argv[2]) if len(sys.argv) > 2 else 60
    suspended = len(sys.argv) > 3 and sys.argv[3] == "suspended"
    out = [hello]
    for i in range(count):
        s = json.loads(json.dumps(base))
        s["t"] = 1000 + i
        total = 30 + 25 * math.sin(i / 5) + (60 if i == count - 8 else 0)
        s["cpu"]["total"] = round(min(100, max(0, total)), 1)
        s["cpu"]["threads"] = [round(min(100, max(0, total + k * 3 - 4)), 1) for k in range(len(s["cpu"]["threads"]))]
        s["cpu"]["freq"] = [1500 + 400 * math.sin(i / 7 + k) for k in range(len(s["cpu"]["freq"]))]
        s["mem"]["used"] = int(s["mem"]["total"] * (0.42 + 0.1 * math.sin(i / 11)))
        s["mem"]["available"] = s["mem"]["total"] - s["mem"]["used"]
        for t in s["temps"]:
            if t["chip"] == "coretemp": t["value"] = round(55 + 12 * math.sin(i / 6), 1)
        for g in s["gpus"]:
            if g["kind"] == "dedicated" and suspended:
                g.update(state="suspended", util=0, freq=None, memUsed=None, temp=None, power=None, runtime="suspended")
            elif g["kind"] == "dedicated":
                g.update(state="active", util=round(20 + 15 * math.sin(i / 4)), temp=48, runtime="active")
            else:
                g["util"] = round(40 + 30 * math.sin(i / 3), 1)
        for n in s["net"]:
            if n["up"]:
                n["rx"] = int(120000 + 90000 * math.sin(i / 3)); n["tx"] = int(20000 + 15000 * math.cos(i / 4))
        for d in s["disks"]:
            d["read"] = int(500000 * max(0, math.sin(i / 2))); d["write"] = int(200000 * max(0, math.cos(i / 3)))
        s["uptime"] = 3 * 3600 + 25 * 60 + i
        out.append(s)
    for o in out: print(json.dumps(o))

main()
