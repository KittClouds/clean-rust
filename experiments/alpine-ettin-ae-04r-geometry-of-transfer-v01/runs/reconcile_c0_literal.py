"""Reconciliation 02: literal C0 (AE-04R brief section 10).

Brief: "C0 | Independent components and independent objectives" and "Verify that local optimality is sufficient
under the declared independent model. Measure coordination overhead."

The first R03 run labelled a multiplicative both-correct objective under one shared hard budget as C0. That
objective couples the components (it is a C2 feature), and the shared budget is the C1 coupling. It is kept as
reported and reclassified in RECONCILIATION-AE04R-01.json; it is not re-run.

Literal C0 here: the same frozen 12-component library and the same 66 pairs; each component has its own budget
(no shared resource) and its own objective (terminal accuracy); the global objective is their sum.
  S0  joint monolith: exact recursion over product worlds, with each action spending its own component's budget
  S3  local: V_A(bA) + V_B(bB), each solved alone with ae04.exact
Local optimality is sufficient iff S0 == S3 on every instance. Overhead is the provisional wall time of the joint
planner over the time of the two local solves.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
import time  # noqa: E402
from fractions import Fraction as F  # noqa: E402
from itertools import combinations  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PRED = ROOT.parent / "alpine-ettin-ae-04-geometry-of-foresight-v01"
MAN = ROOT / "manifests"
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "runs"))
sys.path.insert(0, str(PRED))
from ae04 import exact as X  # noqa: E402
from r02_r05_composition import build_library, lp  # noqa: E402

BUDGET_PAIRS = ((1, 1), (1, 2), (2, 1), (2, 2))
pc = time.perf_counter


def joint_separate_budgets(ca, cb, bA, bB):
    aa = {a.name: a for a in ca["actions"]}
    ab = {b.name: b for b in cb["actions"]}
    acts = {("A", n): X.Action("A:" + n, (lambda ch: (lambda w: ch(w[0])))(a.channel)) for n, a in aa.items()}
    acts.update({("B", n): X.Action("B:" + n, (lambda ch: (lambda w: ch(w[1])))(b.channel)) for n, b in ab.items()})
    prior = {(wa, wb): pa * pb for wa, pa in ca["prior"] for wb, pb in cb["prior"]}
    order = {w: i for i, w in enumerate(sorted(prior))}
    tA = lambda w: ca["target"](w[0])  # noqa: E731
    tB = lambda w: cb["target"](w[1])  # noqa: E731
    memo = {}

    def V(j, avail, ba, bb):
        k = (tuple(sorted((order[w], v) for w, v in j.items())), avail, ba, bb)
        if k in memo:
            return memo[k]
        best = X.terminal_accuracy(j, tA) + X.terminal_accuracy(j, tB)
        for key in sorted(avail):
            side = key[0]
            if (side == "A" and ba == 0) or (side == "B" and bb == 0):
                continue
            a = acts[key]
            nba, nbb = (ba - 1, bb) if side == "A" else (ba, bb - 1)
            val = sum((V(X.update(j, a, y), avail - {key}, nba, nbb) for y in X.outcomes(j, a)), F(0))
            if val > best:
                best = val
        memo[k] = best
        return best

    return V(prior, frozenset(acts), bA, bB), len(memo)


def main():
    t0 = pc()
    lib = build_library()
    pairs = list(combinations(range(len(lib)), 2))
    local_cache, rows = {}, []
    t_joint = t_local = 0.0
    for i, j in pairs:
        ca, cb = lib[i], lib[j]
        for bA, bB in BUDGET_PAIRS:
            t = pc()
            vj, memo_n = joint_separate_budgets(ca, cb, bA, bB)
            t_joint += pc() - t
            t = pc()
            va = X.optimal_value(lp(ca, bA))[0]
            vb = X.optimal_value(lp(cb, bB))[0]
            t_local += pc() - t
            rows.append({"pair": [i, j], "seeds": [ca["seed"], cb["seed"]], "budgets": [bA, bB],
                         "S0_joint": str(vj), "S3_local_sum": str(va + vb), "equal": vj == va + vb,
                         "joint_memo_states": memo_n})
    n = len(rows)
    eq = sum(1 for r in rows if r["equal"])
    out = {"schema": "ae04r.reconcile_c0_literal/1", "authority": "proposed", "qualification": "HOLD",
           "definition": "brief section 10: C0 = independent components and independent objectives; separate budgets, additive objective",
           "library": "frozen 12-component library from seed block 7500 (same as R02-R05); 66 pairs",
           "budget_pairs": [list(b) for b in BUDGET_PAIRS], "instances": n,
           "local_optimality_sufficient_on": eq, "violations": n - eq,
           "coordination_overhead_provisional_s": {"joint_planner": round(t_joint, 3), "local_solves": round(t_local, 3),
                                                   "ratio_joint_over_local": round(t_joint / t_local, 2) if t_local else None},
           "status": "Supported" if eq == n else "Falsified",
           "reading": "Under independent resources and objectives the joint optimum equals the sum of local optima on every instance; coordination adds only cost.",
           "elapsed_s": round(pc() - t0, 1), "rows": rows}
    (MAN / "C0-LITERAL.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    print({k: v for k, v in out.items() if k != "rows"})


if __name__ == "__main__":
    main()
