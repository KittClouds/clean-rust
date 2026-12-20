"""Determinism check: first-pass results against the recorded run, ignoring timing fields.

usage: python -I -B compare_runs.py <first-dir> <final-dir> <out-json>
"""
import hashlib
import json
import sys
from pathlib import Path

TIMING = {"seconds", "build_seconds", "local_ns_per_pair", "global_ns_per_pair"}


def strip(x):
    if isinstance(x, dict):
        return {k: strip(v) for k, v in x.items() if k not in TIMING}
    if isinstance(x, list):
        return [strip(v) for v in x]
    return x


def load(p):
    text = p.read_text(encoding="utf-8")
    return [json.loads(l) for l in text.splitlines()] if p.suffix == ".jsonl" else json.loads(text)


first, final = Path(sys.argv[1]), Path(sys.argv[2])
out = []
for p in sorted(first.iterdir()):
    a, b = strip(load(p)), strip(load(final / p.name))
    if p.name == "R00-REFERENCE.json":
        a.pop("outputs_sha256", None), b.pop("outputs_sha256", None)
    rec = {"file": p.name, "identical_ignoring_timing": a == b}
    if a != b and isinstance(a, list):
        rec["first_rows"], rec["final_rows"] = len(a), len(b)
        rec["differing_stages"] = sorted({str(y.get("stage", y.get("depth"))) for x, y in zip(a, b) if x != y})
    out.append(rec)
    print(rec)
Path(sys.argv[3]).write_text(json.dumps(out, indent=1), encoding="utf-8")
