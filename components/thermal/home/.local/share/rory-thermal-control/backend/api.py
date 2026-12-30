"""Rory v1. Pure simulation, JSON lines over stdio."""
import json
import sys

PROFILES = ["balanced", "balanced-performance", "performance", "custom"]
# CPU, iGPU, edge, junction, memory, CPU RPM, GPU RPM
CASES = {
    "idle": (43, 40, None, None, None, 0, 0),
    "load": (76, 59, 71, 86, 78, 3450, 3620),
    "hot": (95, 77, 89, 103, 92, 4900, 5100),
    "lost": (None, 50, 60, 72, 66, None, 2200),
}


def respond(q):
    base = dict(version=1, simulation=True, hardware_write=False)
    if not isinstance(q, dict) or q.get("op") != "snapshot" or q.keys() - {"op", "scenario"}:
        return dict(base, error="unsupported_request")
    case = q.get("scenario", "idle")
    if not isinstance(case, str) or case not in CASES:
        return dict(base, error="invalid_scenario")
    cpu, igpu, edge, junction, mem, f1, f2 = CASES[case]
    return dict(base, scenario=case, profiles=PROFILES, profile="balanced",
                alert={"hot": "thermal", "lost": "missing_sensor"}.get(case),
                dgpu="suspended" if edge is None else "active",
                temperatures_c=dict(tctl=cpu, igpu_edge=igpu, dgpu_edge=edge,
                                    dgpu_junction=junction, dgpu_mem=mem),
                fans=[dict(role=role, rpm=rpm, boost_raw=0)
                      for role, rpm in (("cpu", f1), ("gpu", f2))])


if __name__ == "__main__":
    for line in sys.stdin:
        try:
            request = json.loads(line)
        except (ValueError, RecursionError):
            request = None
        print(json.dumps(respond(request)), flush=True)
