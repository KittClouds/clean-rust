"""Paired ratios for the search x library x confirmation factorial.

    python -I -B factorial.py <out.json> <arms.jsonl> [<arms.jsonl> ...]

A column is (search arm, confirmation). Its time on a task is the search median plus the
confirmation median. Ratios are per task against a comparator column; the table gives the
geometric mean of those and the ratio of totals, for each population and pooled.
"""
import collections
import gzip
import json
import math
import sys


def load(paths):
    rows = []
    for p in paths:
        opened = gzip.open(p, "rt", encoding="utf-8") if p.endswith(".gz") else open(p, encoding="utf-8")
        with opened:
            rows += [json.loads(line) for line in opened]
    by = collections.defaultdict(dict)
    for r in rows:
        by[(r["population"], r["task"])][r["arm"]] = r
    return by


def time(r, mode):
    return r["search_us"] + (r["k0_us"] if mode == "K0" else r["cert_us"] if mode == "cert" else 0.0)


def ratios(by, tasks, a, am, b, bm):
    xs = [time(by[t][a], am) for t in tasks]
    ys = [time(by[t][b], bm) for t in tasks]
    geo = math.exp(sum(math.log(x / y) for x, y in zip(xs, ys)) / len(tasks))
    return {"geo": round(geo, 4), "total": round(sum(xs) / sum(ys), 4)}


def main(out, paths):
    by = load(paths)
    arms = sorted({a for v in by.values() for a in v})
    populations = list(dict.fromkeys(p for p, _ in by))
    groups = {p: [t for t in by if t[0] == p] for p in populations}
    groups["pooled"] = list(by)
    # (label, arm, confirmation, comparator arm, comparator confirmation)
    pairs = [
        ("library, inherited search, K0", "G1", "K0", "G0", "K0"),
        ("library, inherited search, certified", "G1", "cert", "G0", "cert"),
        ("library, inherited search, search only", "G1", "none", "G0", "none"),
        ("library, guided search, K0", "S1", "K0", "S0", "K0"),
        ("library, guided search, certified", "S1", "cert", "S0", "cert"),
        ("library, guided search, search only", "S1", "none", "S0", "none"),
        ("four definitions always, guided, certified", "SL1", "cert", "S0", "cert"),
        ("all definitions always, guided, certified", "SLall", "cert", "S0", "cert"),
        ("four definitions always, inherited, certified", "L1", "cert", "G0", "cert"),
        ("certified confirmation alone", "G0", "cert", "G0", "K0"),
        ("flat families instead of the flat levels, search only", "F0", "none", "S0", "none"),
        ("flat families, library, certified", "F1", "cert", "S1", "cert"),
        ("guided search alone", "S0", "K0", "G0", "K0"),
        ("guided search alone, search only", "S0", "none", "G0", "none"),
        ("both general mechanisms", "S0", "cert", "G0", "K0"),
        ("everything with library against inherited no-library", "S1", "cert", "G0", "K0"),
    ]
    result = {"tasks": {g: len(t) for g, t in groups.items()}, "comparisons": {}, "totals_ms": {}, "outcomes": {}}
    for label, a, am, b, bm in pairs:
        if a in arms and b in arms:
            result["comparisons"][label] = {g: ratios(by, t, a, am, b, bm) for g, t in groups.items()}
    for a in arms:
        result["totals_ms"][a] = {
            g: {k: round(sum(by[t][a][k + "_us"] for t in tasks) / 1000, 3) for k in ("search", "k0", "cert")}
            for g, tasks in groups.items()}
        result["outcomes"][a] = {
            g: {"correct": sum(by[t][a]["correct"] for t in tasks),
                "differs_from_G0": sum(not by[t][a]["same_as_G0"] for t in tasks),
                "unresolved": sum(by[t][a]["level"] is None for t in tasks),
                "constructed": sum(by[t][a]["constructed"] for t in tasks)}
            for g, tasks in groups.items()}
    open(out, "w", encoding="utf-8", newline="\n").write(json.dumps(result, indent=2) + "\n")
    names = list(groups)
    print("tasks", result["tasks"])
    print(f"{'comparison (geo / total)':54s}" + "".join(f"{n[:13]:>14s}" for n in names))
    for label, v in result["comparisons"].items():
        print(f"{label:54s}" + "".join(f"{v[n]['geo']:>7.3f}/{v[n]['total']:<6.3f}" for n in names))
    print("\ntotals ms over all tasks (search, K0 confirm, certified confirm) and outcomes")
    for a in arms:
        t, o = result["totals_ms"][a]["pooled"], result["outcomes"][a]["pooled"]
        print(f"{a:6s} search {t['search']:10.1f}  k0 {t['k0']:9.1f}  cert {t['cert']:8.1f}  correct {o['correct']:5d}"
              f"  differs {o['differs_from_G0']:4d}  unresolved {o['unresolved']:4d}  constructed {o['constructed']}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
