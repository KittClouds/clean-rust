"""Per-arm totals, ratios against a no-library comparator, and correctness from arms.jsonl.

    python -I analyze_arms.py <arms.jsonl> <out.json>

Ratios against a comparator use the comparator that received the same general search improvement
(E arms against E0, D against D0, F against F0, G and L against G0).
"""
import collections
import gzip
import json
import math
import sys

def open_text(path):
    """Receipts are committed gzipped."""
    return gzip.open(path, "rt", encoding="utf-8") if str(path).endswith(".gz") else open(path, encoding="utf-8")


rows = [json.loads(l) for l in open_text(sys.argv[1])]
arms = collections.defaultdict(dict)
for r in rows:
    arms[r["arm"]][(r["population"], r["task"])] = r
# Where eager search is out of reach, the goal-directed no-library arm is the reference.
ZERO = "E0" if "E0" in arms else "G0"
keys = sorted(arms[ZERO])
pops = sorted({k[0] for k in keys})
COMPARATOR = {"E": "E0", "D": "D0", "F": "F0", "G": "G0", "L": "G0", "A": "G0"}


def time_us(r):
    return r["prepare_us"] + r["search_us"] + r["verify_us"]


MEASURES = {
    "wall": time_us,
    "search_us": lambda r: r["search_us"],
    "examined": lambda r: r["examined"],
    "constructed": lambda r: r["constructed"],
    "sig_ops": lambda r: r["sig_ops"],
}


def geo(xs):
    return math.exp(sum(map(math.log, xs)) / len(xs)) if xs else None


def ratios(arm, base, ts, measure):
    a, b = arms[arm], arms[base]
    total = sum(measure(a[t]) for t in ts) / sum(measure(b[t]) for t in ts)
    pairs = [measure(a[t]) / measure(b[t]) for t in ts
             if a[t]["identified"] is not False and a[t]["correct"] and b[t]["correct"] and measure(b[t]) > 0 and measure(a[t]) > 0]
    return {"total": round(total, 4), "geometric": round(geo(pairs), 4) if pairs else None, "pairs": len(pairs)}


out = {"tasks": len(keys), "populations": pops, "arms": {}}
for name in sorted(arms):
    a = arms[name]
    base = COMPARATOR[name[0]]
    summary = {
        "comparator": base,
        "correct": sum(a[t]["correct"] for t in keys),
        "incomplete": sum(a[t]["incomplete"] for t in keys),
        "lost_vs_E0": sum(arms[ZERO][t]["correct"] and not a[t]["correct"] for t in keys),
        "incorrect_unique_unidentified": sum(
            a[t]["identified"] is not True and a[t]["classes"] == 1 and not a[t]["holds_target"] for t in keys),
        "differs_from_E0": sum(not a[t]["same_as_E0"] for t in keys),
        "differs_from_E1": sum(not a[t]["same_as_E1"] for t in keys),
        "totals": {m: round(sum(f(a[t]) for t in keys), 1) for m, f in MEASURES.items()},
        "k0_verify_steps": sum(a[t]["k0_verify_steps"] for t in keys),
        "base_us": round(sum(a[t]["base_us"] for t in keys), 1),
        "vs_comparator": {m: ratios(name, base, keys, f) for m, f in MEASURES.items()},
        "vs_E0": {m: ratios(name, ZERO, keys, f) for m, f in MEASURES.items()},
        "wall_total_by_population": {p: ratios(name, base, [k for k in keys if k[0] == p], time_us)["total"]
                                     for p in pops},
    }
    strata = collections.defaultdict(list)
    for t in keys:
        strata[f"{a[t]['class']}:{a[t]['kind']}"].append(t)
    summary["wall_by_stratum"] = {k: ratios(name, base, ts, time_us)["total"] for k, ts in sorted(strata.items())}
    levels = collections.defaultdict(list)
    for t in keys:
        levels[str(arms[ZERO][t]["level"])].append(t)
    summary["wall_by_primitive_level"] = {k: {"tasks": len(ts), "total": ratios(name, base, ts, time_us)["total"],
                                             "us": round(sum(time_us(a[t]) for t in ts), 1)}
                                         for k, ts in sorted(levels.items())}
    out["arms"][name] = summary

json.dump(out, open(sys.argv[2], "w", encoding="utf-8", newline="\n"), indent=1)
print(f"{'arm':24s} {'wall_s':>8s} {'vs':>3s} {'wall tot':>8s} {'geo':>7s} {'vsE0 tot':>8s} {'constr':>10s} {'corr':>5s} {'lost':>4s} {'wrong':>5s} {'!=E0':>5s} {'!=E1':>5s}")
for name, s in sorted(out["arms"].items(), key=lambda kv: kv[1]["totals"]["wall"]):
    v = s["vs_comparator"]["wall"]
    print(f"{name:24s} {s['totals']['wall'] / 1e6:8.2f} {s['comparator']:>3s} {v['total']:8.3f} {v['geometric']:7.3f} "
          f"{s['vs_E0']['wall']['total']:8.3f} {s['totals']['constructed']:10.0f} {s['correct']:5d} {s['lost_vs_E0']:4d} "
          f"{s['incorrect_unique_unidentified']:5d} {s['differs_from_E0']:5d} {s['differs_from_E1']:5d}")
