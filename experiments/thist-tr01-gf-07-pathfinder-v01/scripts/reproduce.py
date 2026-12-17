"""Reproduction: run the quick sets with the frozen binaries, rebuild both crates from a clean target directory,
rerun, and compare every non-timing field. Writes results/reproduction.json.
usage: python -I -B scripts/reproduce.py   (from the campaign folder, after the confirmation run)
"""
import hashlib, json, shutil, subprocess, sys
from pathlib import Path

camp = Path.cwd()
H = "C:/code land/clean-rust/experiments/phoenix-hybrid-01"
T = "D:/thist-tr01-gf-02-data/r01/h0scale-tree.json"
S = f"{H}/indexes/h0_scale/phxe1/gemma300_q4.spans.phxe1"
Q = f"{H}/indexes/h0_scale/phxe1/gemma300_q4.queries.phxe1"
QJ = f"{H}/queries/dev_queries_h0_scale.json"
DEP = "D:/thist-tr01-gf-05-data/real/dependency.json"
FB = "D:/thist-living-atlas-gf-01-v01-data"
SCR = "D:/thist-tr01-gf-07-data/fb-scratch"
OUT = camp / "results/repro"
TIMING = {"ms", "secs", "seconds", "serve_s", "lifecycle_s", "build_s", "stateless_s", "motion_s", "dijkstra_ms", "astar_ms"}


def runs(bindir, tag):
    b = lambda n: str(bindir / f"{n}.exe")
    o = lambda n: str(OUT / f"{tag}-{n}.json")
    return [("search", [b("p_search"), o("search"), "777", T, S, "quick"]),
            ("fb", [b("p_fb"), o("fb"), "31", T, S, FB, SCR, "quick"]),
            ("scope", [b("p_scope"), o("scope"), "20261214", T, S, SCR, "2"]),
            ("persist", [b("p_persist"), o("persist"), "5", T, S, "quick"]),
            ("typed", [b("p_typed"), o("typed"), "20261214", T, S, Q, QJ, DEP])]


def strip(x):
    if isinstance(x, dict):
        return {k: strip(v) for k, v in x.items() if k not in TIMING}
    if isinstance(x, list):
        return [strip(v) for v in x]
    return x


def go(cmd, cwd=None):
    r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    return r.returncode, (r.stdout + r.stderr)[-2000:]


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    steps = []
    for name, cmd in runs(camp / "native/target-b/release", "frozen"):
        rc, tail = go(cmd)
        steps.append({"step": f"frozen {name}", "exit": rc})
    for d in ["native/target-repro"]:
        shutil.rmtree(camp / d, ignore_errors=True)
    rc1, _ = go(["cargo", "build", "--release", "--target-dir", "target-repro"], cwd=camp / "native")
    rc2, _ = go(["cargo", "build", "--release", "--target-dir", "../native/target-repro"], cwd=camp / "native-fb")
    steps += [{"step": "clean build native", "exit": rc1}, {"step": "clean build native-fb", "exit": rc2}]
    rb = camp / "native/target-repro/release"
    frozen = json.loads((camp / "receipts/CONFIRMATION-FREEZE.json").read_text(encoding="utf-8"))["binaries"]
    rebuilt = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(rb.glob("p_*.exe"))}
    for name, cmd in runs(rb, "rebuilt"):
        rc, tail = go(cmd)
        steps.append({"step": f"rebuilt {name}", "exit": rc})
    compare = {}
    for name, _ in runs(rb, "x"):
        a = json.loads((OUT / f"frozen-{name}.json").read_text(encoding="utf-8"))
        b = json.loads((OUT / f"rebuilt-{name}.json").read_text(encoding="utf-8"))
        compare[name] = strip(a) == strip(b)
    out = {"steps": steps, "all_steps_ok": all(s["exit"] == 0 for s in steps), "non_timing_identical": compare,
           "all_identical": all(compare.values()), "binary_sha256_frozen": frozen, "binary_sha256_rebuilt": rebuilt,
           "binaries_bit_identical": {k: frozen.get(k) == v for k, v in rebuilt.items()},
           "note": "same machine, same toolchain, same author; not an independent reproduction"}
    (camp / "results/reproduction.json").write_text(json.dumps(out, indent=1), encoding="utf-8", newline="\n")
    print(json.dumps({k: out[k] for k in ("all_steps_ok", "non_timing_identical", "all_identical", "binaries_bit_identical")}, indent=1))


if __name__ == "__main__":
    main()
