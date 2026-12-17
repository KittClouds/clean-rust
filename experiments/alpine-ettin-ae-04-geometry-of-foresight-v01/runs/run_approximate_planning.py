"""Approximate receding-horizon planners against the exact optimum (AE-04B, G4).

Planners (fixed budget 3, accuracy objective, same instances as the atlas):
  R1  receding horizon, depth-1 exact lookahead (one-step exact expected accuracy)
  R2  receding horizon, depth-2 exact lookahead
  DP  exact optimum (reference)
Regret = DP - planner's expected accuracy on the same instance (exact rationals).
Populations: dev block 5000 and held-out block 6000, territories T1, T3, T4 (40 each).
"""
from __future__ import annotations

import json
import sys
import time
from fractions import Fraction as F
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "runs"))
from ae04 import exact as X  # noqa: E402
from run_foresight_atlas import TERRITORIES, make_instance, build, bootstrap_mean_ci  # noqa: E402

MAN = ROOT / "manifests"
PICK = ["T1_noiseless_identify", "T3_noisy_identify", "T4_noisy_query"]
SPLITS = {"dev": 5000, "heldout": 6000}
N = 40
BUDGET = 3


def lookahead(joint, avail, depth, target, actions):
    """Exact expected accuracy with depth-limited lookahead; stopping allowed at leaves."""
    stop = X.terminal_accuracy(joint, target)
    if depth == 0 or not avail:
        return stop
    best = stop
    for name in sorted(avail):
        a = actions[name]
        val = F(0)
        for y in X.outcomes(joint, a):
            val += lookahead(X.update(joint, a, y), avail - {name}, depth - 1, target, actions)
        if val > best:
            best = val
    return best


def receding_policy_value(prob, depth):
    actions = {a.name: a for a in prob.actions}
    target = prob.target

    def rec(joint, avail, budget):
        if budget == 0 or not avail:
            return X.terminal_accuracy(joint, target)
        best_name, best_val = None, None
        for name in sorted(avail):
            a = actions[name]
            val = F(0)
            # the lookahead after taking `name` may use at most budget-1 further observations
            for y in X.outcomes(joint, a):
                val += lookahead(X.update(joint, a, y), avail - {name}, min(depth - 1, budget - 1), target, actions)
            if best_val is None or val > best_val:
                best_name, best_val = name, val
        stop = X.terminal_accuracy(joint, target)
        if stop >= best_val:
            return stop
        a = actions[best_name]
        out = F(0)
        for y in X.outcomes(joint, a):
            out += rec(X.update(joint, a, y), avail - {best_name}, budget - 1)
        return out

    return rec(X.prior_joint(prob), frozenset(actions), prob.budget)


def main():
    t0 = time.time()
    rows = []
    for split, base in SPLITS.items():
        for tname in PICK:
            ti = list(TERRITORIES).index(tname)
            cfg = TERRITORIES[tname]
            for i in range(N):
                seed = base + 1000 * ti + i
                prior, target, specs, M = make_instance(seed, cfg)
                prob = build(prior, target, specs, budget=BUDGET)
                dp, _ = X.optimal_value(prob)
                r1 = receding_policy_value(prob, 1)
                r2 = receding_policy_value(prob, 2)
                rows.append({"split": split, "territory": tname, "seed": seed, "dp": str(dp),
                             "R1": str(r1), "R2": str(r2), "regret_R1": str(dp - r1), "regret_R2": str(dp - r2)})
    summary = {}
    for split in SPLITS:
        for tname in PICK:
            sub = [r for r in rows if r["split"] == split and r["territory"] == tname]
            for key in ("regret_R1", "regret_R2"):
                vals = [float(F(r[key])) for r in sub]
                summary[f"{split}/{tname}/{key}"] = {
                    "n": len(vals), "zero_regret": sum(1 for v in vals if v <= 1e-12),
                    "mean": round(sum(vals) / len(vals), 6), "mean_CI95": bootstrap_mean_ci(vals), "max": round(max(vals), 6)}
    out = {"schema": "ae04.approximate_planning/1", "status": "exact_verification_run", "authority": "proposed",
           "qualification": "HOLD", "budget": BUDGET, "rows": rows, "summary": summary,
           "elapsed_s": round(time.time() - t0, 1)}
    (MAN / "APPROXIMATE-PLANNING-REGRET.json").write_text(json.dumps(out, indent=1, default=str), encoding="utf-8")
    for k, v in summary.items():
        print(k, v["zero_regret"], "/", v["n"], "mean", v["mean"], "max", v["max"])
    print("elapsed", out["elapsed_s"])


if __name__ == "__main__":
    main()
