"""Rebuild, rerun every experiment into a scratch directory and compare every non-timing field.

usage: python -B reproduce.py <scratch-dir> [<receipt.json>]
Same machine, same author: this shows the results are deterministic, not that they are independently confirmed.
"""
import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
GF01 = "D:/thist-living-atlas-gf-01-v01-data"
GF02 = "D:/thist-tr01-gf-02-data"
TIMING = re.compile(r"(^us($|_))|(_us($|_))|seconds|(^ms_)|(_ms($|_))|(_s$)|^reads$|^inconsistent_reads$|^ms_per")


def strip(x):
    if isinstance(x, dict):
        return {k: strip(v) for k, v in x.items() if not TIMING.search(k)}
    if isinstance(x, list):
        return [strip(v) for v in x]
    return x


def run(cmd, cwd=ROOT):
    p = subprocess.run([str(c) for c in cmd], cwd=cwd, capture_output=True, text=True)
    return {"cmd": " ".join(map(str, cmd)), "exit": p.returncode, "tail": (p.stdout + p.stderr)[-1500:]}


def main():
    out = pathlib.Path(sys.argv[1]).resolve()
    out.mkdir(parents=True, exist_ok=True)
    nat, tq = ROOT / "native", ROOT / "native-tq4"
    bin_ = lambda n: nat / "target" / "release" / f"{n}.exe"
    steps = [
        run(["cargo", "build", "--release", "--offline", "-j", "3"], nat),
        run(["cargo", "build", "--release", "--offline", "-j", "3"], tq),
        run(["cargo", "test", "--release", "--offline", "-j", "3"], nat),
        run([bin_("e_numeric"), out / "r05a.json", out / "ref-numeric.json"]),
        run([bin_("e_forest"), out / "r05b.json", out / "ref-forest.json"]),
        run([bin_("e_validity"), out / "r05c.json", out / "ref-validity.json"]),
        run([bin_("e_life"), out / "r05d.json", out / "durable"]),
        run([bin_("e_real"), f"{GF02}/r01/h0scale-tree.json", f"{GF02}/r00/h0scale-hybrid-docs.f32", out / "r05e-real.json"]),
        run([tq / "target" / "release" / "thist_gf06_tq4.exe", GF01, f"{GF01}/queries.query-role.f32", f"{GF01}/queries.json",
             out, out / "r05e-tq4.json"]),
        run([sys.executable, "-I", "-B", ROOT / "scripts" / "e_quality.py", GF01, out / "r05e-quality.json"]),
        run([sys.executable, "-I", "-B", ROOT / "scripts" / "ref_independent.py", out, out / "reference-independent.json"]),
    ]
    compare = {}
    for name in ["r05a", "r05b", "r05c", "r05d", "r05e-real", "r05e-tq4", "r05e-quality", "reference-independent"]:
        old, new = ROOT / "results" / f"{name}.json", out / f"{name}.json"
        if old.exists() and new.exists():
            compare[name] = strip(json.loads(old.read_text())) == strip(json.loads(new.read_text()))
        else:
            compare[name] = None
    receipt = {"steps": steps, "non_timing_fields_identical": compare,
               "all_steps_ok": all(s["exit"] == 0 for s in steps), "all_identical": all(v is True for v in compare.values())}
    target = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else out / "reproduction.json"
    target.write_text(json.dumps(receipt, indent=1))
    print(json.dumps({k: receipt[k] for k in ("non_timing_fields_identical", "all_steps_ok", "all_identical")}, indent=1))


main()
