"""Portfolio landscape, promotion debt, interactions and recruitment bounds from a census.

    python -I analyze_census.py <census.jsonl> <out.json>
"""
import collections
import itertools
import gzip
import json
import math
import sys

def open_text(path):
    """Receipts are committed gzipped."""
    return gzip.open(path, "rt", encoding="utf-8") if str(path).endswith(".gz") else open(path, encoding="utf-8")


rows = [json.loads(l) for l in open_text(sys.argv[1])]
pops = sorted({r["population"] for r in rows})
cell = {(r["population"], r["task"], r["portfolio"]): r for r in rows}
tasks = sorted({(r["population"], r["task"]) for r in rows})
N = 16
FULL = 15


def geo(xs):
    return math.exp(sum(map(math.log, xs)) / len(xs)) if xs else None


def cost(t, s):
    return cell[(*t, s)]["evaluated"]


def keeps(t, s):
    """No resolution the empty portfolio had is lost."""
    return cell[(*t, s)]["correct"] or not cell[(*t, 0)]["correct"]


def measure(ts, choose):
    """Total and geometric ratios of a per-task choice of portfolio against the empty portfolio."""
    total = sum(cost(t, choose(t)) for t in ts) / sum(cost(t, 0) for t in ts)
    pairs = [cost(t, choose(t)) / cost(t, 0) for t in ts
             if cell[(*t, 0)]["identified"] and cell[(*t, 0)]["correct"] and cell[(*t, choose(t))]["correct"]]
    lost = sum(not keeps(t, choose(t)) for t in ts)
    wrong_unique = sum(not cell[(*t, choose(t))]["identified"] and cell[(*t, choose(t))]["classes"] == 1
                       and not cell[(*t, choose(t))]["holds_target"] for t in ts)
    return {"total": round(total, 4), "geometric": round(geo(pairs), 4) if pairs else None,
            "pairs": len(pairs), "lost_resolutions": lost, "incorrect_unique_unidentified": wrong_unique}


by_pop = {p: [t for t in tasks if t[0] == p] for p in pops}
out = {"populations": pops, "tasks": len(tasks)}

# Fixed portfolios, pooled and per population.
out["fixed"] = {s: {"definitions": bin(s).count("1"), "pooled": measure(tasks, lambda t, s=s: s),
                    "total_by_population": {p: measure(by_pop[p], lambda t, s=s: s)["total"] for p in pops}}
                for s in range(N)}
eligible = [s for s in range(N) if out["fixed"][s]["pooled"]["lost_resolutions"] == 0]
out["best_fixed_by_total"] = min(eligible, key=lambda s: (out["fixed"][s]["pooled"]["total"], s))
out["leave_one_out"] = {f"without_{d}": out["fixed"][FULL & ~(1 << d)]["pooled"] for d in range(4)}
out["single"] = {f"only_{d}": out["fixed"][1 << d]["pooled"] for d in range(4)}

# Retrospective per-task optimum: any portfolio, and only those that keep the empty portfolio's result.
out["oracle_any"] = measure(tasks, lambda t: min(range(N), key=lambda s: (cost(t, s), s)))
out["oracle_keeping"] = measure(tasks, lambda t: min((s for s in range(N) if keeps(t, s)),
                                                     key=lambda s: (cost(t, s), s)))

# Promotion debt of the full library by stratum.
debt = collections.defaultdict(lambda: [0, 0, 0, 0])
for t in tasks:
    r = cell[(*t, FULL)]
    d = debt[f"{r['class']}:{r['kind']}"]
    d[0] += r["avoided"]
    d[1] += r["promoted"]
    d[2] += r["evaluated"] - cost(t, 0)
    d[3] += 1
out["promotion_debt_full_library"] = {k: {"avoided": v[0], "promoted": v[1], "net": v[2], "tasks": v[3]}
                                      for k, v in sorted(debt.items())}
out["identity_holds_on_every_row"] = all(r["evaluated"] - cost((r["population"], r["task"]), 0)
                                         == r["promoted"] - r["avoided"] for r in rows)

# Pairwise interactions.
inter = {}
for a, b in itertools.combinations(range(4), 2):
    vals = [cost(t, (1 << a) | (1 << b)) - cost(t, 1 << a) - cost(t, 1 << b) + cost(t, 0) for t in tasks]
    inter[f"{a}{b}"] = {"positive": sum(v > 0 for v in vals), "negative": sum(v < 0 for v in vals),
                        "zero": sum(v == 0 for v in vals), "sum": sum(vals)}
out["interactions"] = inter


# Feature-constrained optimum: one portfolio per feature value.
def vocabulary(t):
    k = cell[(*t, 0)]
    if k["kind"] == "inapplicable-vocabulary":
        return "UVR"
    return "UQR" if k["kind"] == "applicable-vocabulary" else "PQR"


def feats(t):
    return cell[(*t, 0)]["features"]


FEATURES = {
    "none": lambda t: 0,
    "vocabulary": vocabulary,
    "admitted_counts": lambda t: tuple(f["admitted"] for f in feats(t)),
    "direct_match": lambda t: tuple(f["direct"] > 0 for f in feats(t)),
    "compatible_match": lambda t: tuple(f["compatible"] > 0 for f in feats(t)),
    "direct_and_compatible": lambda t: tuple((f["direct"] > 0, f["compatible"] > 0) for f in feats(t)),
}


def fit(ts, z):
    cells = collections.defaultdict(list)
    for t in ts:
        cells[z(t)].append(t)
    return {k: min((s for s in range(N) if all(keeps(t, s) for t in c)),
                   key=lambda s: (sum(cost(t, s) for t in c), s)) for k, c in cells.items()}


out["feature_optimum"] = {}
for name, z in FEATURES.items():
    table = fit(tasks, z)
    held, unseen = {}, 0
    for p in pops:
        train = [t for t in tasks if t[0] != p]
        learned = fit(train, z)
        unseen += sum(z(t) not in learned for t in by_pop[p])
        held[p] = measure(by_pop[p], lambda t: learned.get(z(t), 0))
    pooled_held = {"total": round(sum(held[p]["total"] * sum(cost(t, 0) for t in by_pop[p]) for p in pops)
                                  / sum(cost(t, 0) for t in tasks), 4),
                   "lost_resolutions": sum(held[p]["lost_resolutions"] for p in pops), "unseen_feature_values": unseen}
    out["feature_optimum"][name] = {"cells": len(table), "retrospective": measure(tasks, lambda t: table[z(t)]),
                                    "leave_one_population_out": pooled_held,
                                    "policy": {str(k): v for k, v in table.items()} if len(table) <= 12 else None}

json.dump(out, open(sys.argv[2], "w", encoding="utf-8", newline="\n"), indent=1)
print("identity", out["identity_holds_on_every_row"], "best fixed", out["best_fixed_by_total"])
for s in range(N):
    f = out["fixed"][s]
    print(f"  {s:2d} {f['definitions']}def total={f['pooled']['total']:.4f} geo={f['pooled']['geometric']} lost={f['pooled']['lost_resolutions']} wrong={f['pooled']['incorrect_unique_unidentified']}")
print("oracle any", out["oracle_any"])
print("oracle keeping", out["oracle_keeping"])
for name, v in out["feature_optimum"].items():
    print(f"  feature {name:22s} cells={v['cells']:3d} retro total={v['retrospective']['total']} geo={v['retrospective']['geometric']} held-out total={v['leave_one_population_out']}")
for k, v in out["promotion_debt_full_library"].items():
    print(f"  debt {k:38s} {v}")
for k, v in inter.items():
    print("  interaction", k, v)
