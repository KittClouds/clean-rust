"""Builds offline, runs the tests, re-runs the experiments and compares every non-timing field.

    python -I -B reproduce.py          held-out confirmations (about 10 minutes)
    python -I -B reproduce.py --full   plus census, exposed arms and stress workloads
"""
import gzip
import json
import os
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent
EXPERIMENTS = ROOT / "experiments"
CAMPAIGN = EXPERIMENTS / "grimoire-gr04r-invocation-rescue-v01"
MANIFEST = CAMPAIGN / "workspace/Cargo.toml"
RECEIPTS = CAMPAIGN / "receipts"
OUT = ROOT / "reproduction"
BINARY = CAMPAIGN / "workspace/target/release" / ("grimoire-gr04r.exe" if os.name == "nt" else "grimoire-gr04r")
CONFIRMATIONS = {
    "held-a001": ["held-w4", "held-sparse16", "held-domain5", "held-deep6", "held-deep7", "held-dual7"],
    "fresh-a001": ["fresh-w4", "fresh-deep6", "fresh-deep7", "fresh-dual7"],
}
STRESS = ["sparse8", "sparse16", "domain5", "deep6", "lib-placebo", "lib-arity3"]
results = []


def run(command):
    print(">", " ".join(str(c) for c in command), flush=True)
    subprocess.run([str(c) for c in command], cwd=ROOT, check=True)


def rows(path):
    """Rows keyed by identity, without timing fields."""
    path = path if path.exists() else path.with_name(path.name + ".gz")
    opened = gzip.open(path, "rt", encoding="utf-8") if path.suffix == ".gz" else open(path, encoding="utf-8")
    out = {}
    with opened:
        for line in opened:
            r = json.loads(line)
            key = (r["population"], r["task"], r.get("arm", r.get("portfolio")))
            out[key] = {k: v for k, v in r.items() if not k.endswith("_us")}
    return out


def compare(name, got, want):
    """Every row and field of the shipped receipt must be reproduced; newer arms or fields are ignored."""
    expected, actual = rows(want), rows(got)
    missing = [k for k in expected if k not in actual]
    differ = [k for k in expected if k in actual and any(actual[k].get(f) != v for f, v in expected[k].items())]
    results.append((name, len(expected), len(missing), len(differ)))
    for k in differ[:3]:
        print("  differs:", k, {f: (v, actual[k].get(f)) for f, v in expected[k].items() if actual[k].get(f) != v})


def arms_of(receipt):
    return ",".join(sorted({k[2] for k in rows(receipt)}))


def main(full):
    run([sys.executable, "-I", "-B", ROOT / "verify_checkpoint.py"])
    run([sys.executable, "-I", "-B", CAMPAIGN / "math/verify_math_pass1.py", OUT_FILE("math.json")])
    run(["cargo", "test", "--release", "--offline", "--manifest-path", MANIFEST])
    run(["cargo", "build", "--release", "--offline", "--manifest-path", MANIFEST])
    for attempt, populations in CONFIRMATIONS.items():
        for population in populations:
            want = RECEIPTS / attempt / population / "arms.jsonl"
            out = OUT / attempt / population
            run([BINARY, "stress", out, "1", population, arms_of(want)])
            compare(f"{attempt}/{population}", out / "arms.jsonl", want)
    if full:
        config = CAMPAIGN / "config/exposed-populations.json"
        run([BINARY, "census", EXPERIMENTS, config, OUT / "census"])
        compare("census-a003", OUT / "census/census.jsonl", RECEIPTS / "census-a003/census.jsonl")
        run([BINARY, "arms", EXPERIMENTS, config, OUT / "arms", "6", "1"])
        compare("arms-a002", OUT / "arms/arms.jsonl", RECEIPTS / "arms-a002/arms.jsonl")
        for population in STRESS:
            want = RECEIPTS / "stress-a002" / population / "arms.jsonl"
            out = OUT / "stress" / population
            run([BINARY, "stress", out, "1", population, arms_of(want)])
            compare(f"stress-a002/{population}", out / "arms.jsonl", want)
    print(f"\n{'receipt':34s} {'rows':>7s} {'missing':>8s} {'differ':>7s}")
    for name, total, missing, differ in results:
        print(f"{name:34s} {total:7d} {missing:8d} {differ:7d}")
    bad = sum(m + d for _, _, m, d in results)
    print("REPRODUCED" if not bad else f"{bad} ROWS DO NOT REPRODUCE")
    return 1 if bad else 0


def OUT_FILE(name):
    OUT.mkdir(exist_ok=True)
    return OUT / name


if __name__ == "__main__":
    sys.exit(main("--full" in sys.argv[1:]))
