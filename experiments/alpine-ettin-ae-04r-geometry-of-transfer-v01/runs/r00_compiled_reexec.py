"""Independent re-execution of compiled belief-state policies (AE-04R R00-D).

The AE-04 table keys decisions on the normalised posterior (with available actions and budget).
Here the table is REBUILT from scratch (own code) and then executed at every reachable raw
history. At each raw history the table decision is compared with a freshly computed optimum
(history-tree recursion with no memo and no normalisation). A decision is correct if the value
of the chosen action (or stopping) equals the fresh maximum. The walked policy's expected
accuracy is compared with the fresh optimum at the root.
"""
from __future__ import annotations

import json
import sys
import time
from fractions import Fraction as F
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PRED = ROOT.parent / "alpine-ettin-ae-04-geometry-of-foresight-v01"
MAN = ROOT / "manifests"
sys.path.insert(0, str(ROOT / "runs"))
sys.path.insert(0, str(PRED))
from ae04 import exact as X  # noqa: E402  (predecessor engine, read-only)
from r00_adjudication import make_instance, build, TERR  # noqa: E402

SPLITS = {"dev": 5000, "heldout": 6000}
PICK = ["T1_noiseless_identify", "T3_noisy_identify", "T4_noisy_query"]
BUDGET = 3


def key(joint, avail, budget, idx):
    t = sum(joint.values())
    return (tuple(sorted((idx[w], v / t) for w, v in joint.items())), avail, budget)


def build_table(prob, idx):
    """Own belief-state table: key -> (best action or None), value per unit mass."""
    table = {}
    acts = {a.name: a for a in prob.actions}

    def V(j, av, b):
        t = sum(j.values())
        k = key(j, av, b, idx)
        if k in table:
            return table[k][0] * t
        best = X.terminal_accuracy(j, prob.target)
        best_a = None
        if b > 0:
            for name in sorted(av):
                a = acts[name]
                val = sum((V(X.update(j, a, y), av - {name}, b - 1) for y in X.outcomes(j, a)), F(0))
                if val > best:
                    best, best_a = val, name
        table[k] = (best / t, best_a)
        return best

    V(X.prior_joint(prob), frozenset(acts), prob.budget)
    return table


def fresh_value(j, av, b, prob, acts):
    acc = X.terminal_accuracy(j, prob.target)
    if b == 0 or not av:
        return acc
    best = acc
    for name in sorted(av):
        a = acts[name]
        val = sum((fresh_value(X.update(j, a, y), av - {name}, b - 1, prob, acts) for y in X.outcomes(j, a)), F(0))
        best = max(best, val)
    return best


def action_value(j, av, b, name, prob, acts):
    a = acts[name]
    return sum((fresh_value(X.update(j, a, y), av - {name}, b - 1, prob, acts) for y in X.outcomes(j, a)), F(0))


def execute(prob, table, idx):
    acts = {a.name: a for a in prob.actions}
    stats = {"histories": 0, "decisions_optimal": 0, "decisions_suboptimal": 0, "missing_keys": 0}
    walked = {"value": F(0)}

    def rec(j, av, b):
        stats["histories"] += 1
        k = key(j, av, b, idx)
        if k not in table:
            stats["missing_keys"] += 1
            return X.terminal_accuracy(j, prob.target)
        fresh_best = fresh_value(j, av, b, prob, acts)
        stop_val = X.terminal_accuracy(j, prob.target)
        chosen = table[k][1]
        if chosen is None:
            if stop_val == fresh_best:
                stats["decisions_optimal"] += 1
            else:
                stats["decisions_suboptimal"] += 1
            return stop_val
        cv = action_value(j, av, b, chosen, prob, acts)
        if cv == fresh_best:
            stats["decisions_optimal"] += 1
        else:
            stats["decisions_suboptimal"] += 1
        out = F(0)
        for y in X.outcomes(j, acts[chosen]):
            out += rec(X.update(j, acts[chosen], y), av - {chosen}, b - 1)
        return out

    value = rec(X.prior_joint(prob), frozenset(acts), prob.budget)
    return value, stats


def main():
    t0 = time.time()
    rows = []
    for split, base in SPLITS.items():
        for tname in PICK:
            ti = list(TERR).index(tname)
            for i in range(12):
                seed = base + 1000 * ti + i
                prior, tgt, specs, M = make_instance(seed, TERR[tname])
                prob = build(prior, tgt, specs, BUDGET)
                idx = {w: j for j, (w, _) in enumerate(prior)}
                table = build_table(prob, idx)
                walked, st = execute(prob, table, idx)
                opt = fresh_value(X.prior_joint(prob), frozenset(a.name for a in prob.actions), BUDGET, prob, {a.name: a for a in prob.actions})
                rows.append({"split": split, "territory": tname, "seed": seed, "fresh_optimum": str(opt),
                             "walked_value": str(walked), "walked_equals_optimum": walked == opt,
                             "table_entries": len(table), **st})
    out = {
        "schema": "ae04r.compiled_reexecution/1",
        "status": "independent_reexecution",
        "instances": len(rows),
        "walked_equals_optimum": sum(1 for r in rows if r["walked_equals_optimum"]),
        "suboptimal_decisions_total": sum(r["decisions_suboptimal"] for r in rows),
        "optimal_decisions_total": sum(r["decisions_optimal"] for r in rows),
        "missing_table_keys_total": sum(r["missing_keys"] for r in rows),
        "rows": rows,
        "elapsed_s": round(time.time() - t0, 1),
    }
    (MAN / "POLICY-REEXECUTION-VERIFICATION.json").write_text(json.dumps(out, indent=1, default=str), encoding="utf-8")
    print({k: v for k, v in out.items() if k != "rows"})


if __name__ == "__main__":
    main()
