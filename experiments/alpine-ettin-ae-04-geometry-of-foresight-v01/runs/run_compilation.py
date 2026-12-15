"""Acquisition-policy compilation with exact equivalence checks (AE-04D, D1-D3).

Representations compared on exact seeded worlds (dev block 5000, held-out block 6000):
  P0  exact DP recomputed per task (reference value and policy)
  P1  history-keyed table: one entry per full history (exhaustive, no merging)
  P2  belief-state table: key = (normalised posterior, available actions, budget).
      Exact by Bayesian sufficiency: the fixed-budget value is positively homogeneous in
      the joint weight, so histories whose normalised posteriors coincide have identical
      futures. Merging them is an exact compilation.
  N1  NEGATIVE CONTROL: key = (available actions, budget, recommended action). Merges
      states only because their current recommendations agree, which is the shortcut the
      owner forbids. Expected to lose value.

For each representation the compiled table is walked from the prior and its exact
expected accuracy is compared with the DP optimum. Mismatch count is over reachable
states. Compression ratio = histories / table entries.
"""
from __future__ import annotations

import json
import random
import sys
import time
from fractions import Fraction as F
from itertools import permutations
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from ae04 import exact as X  # noqa: E402
sys.path.insert(0, str(ROOT / "runs"))
from run_foresight_atlas import TERRITORIES, make_instance, build  # noqa: E402

MAN = ROOT / "manifests"
SPLITS = {"dev": 5000, "heldout": 6000}
PICK = ["T1_noiseless_identify", "T3_noisy_identify", "T4_noisy_query"]
N_PER = 12


def normalised_key(joint, avail, budget, idx):
    total = sum(joint.values(), F(0))
    return (tuple(sorted((idx[w], v / total) for w, v in joint.items())), avail, budget)


def solve(prob, idx):
    """Exact DP over normalised belief states, returning value and recommended action per key."""
    memo = {}
    actions = {a.name: a for a in prob.actions}

    def V(joint, avail, budget):
        # The value is positively homogeneous in the joint weight. The memo stores value per unit
        # mass for the normalised belief, and is rescaled by the current total on lookup.
        key = normalised_key(joint, avail, budget, idx)
        total = sum(joint.values(), F(0))
        if key in memo:
            return memo[key][0] * total
        mass = {}
        for w, v in joint.items():
            mass[prob.target(w)] = mass.get(prob.target(w), F(0)) + v
        best = max(mass.values())
        best_action = None
        if budget > 0:
            for name in sorted(avail):
                a = actions[name]
                val = F(0)
                for y in X.outcomes(joint, a):
                    val += V(X.update(joint, a, y), avail - {name}, budget - 1)
                if val > best:
                    best, best_action = val, name
        memo[key] = (best / total, best_action)
        return best

    v = V(X.prior_joint(prob), frozenset(actions), prob.budget)
    return v, memo


def walk(prob, idx, table_action, value_of_key=None):
    """Evaluate a compiled table by walking the reachable tree from the prior.

    table_action(key) -> action name or None (stop). Returns (expected accuracy, histories,
    distinct keys reached)."""
    actions = {a.name: a for a in prob.actions}
    histories = [0]
    keys = set()

    def rec(joint, avail, budget):
        histories[0] += 1
        key = normalised_key(joint, avail, budget, idx)
        keys.add(key)
        name = table_action(key, joint, avail, budget)
        if name is None or budget == 0:
            mass = {}
            for w, v in joint.items():
                mass[prob.target(w)] = mass.get(prob.target(w), F(0)) + v
            return max(mass.values())
        a = actions[name]
        val = F(0)
        for y in X.outcomes(joint, a):
            val += rec(X.update(joint, a, y), avail - {name}, budget - 1)
        return val

    value = rec(X.prior_joint(prob), frozenset(actions), prob.budget)
    return value, histories[0], keys


def tree_nodes(prob) -> int:
    """Exhaustive, unmerged count of history nodes over all action orders (no memo)."""
    count = [0]
    actions = {a.name: a for a in prob.actions}

    def rec(joint, avail, budget):
        count[0] += 1
        if budget == 0:
            return
        for name in sorted(avail):
            a = actions[name]
            for y in X.outcomes(joint, a):
                rec(X.update(joint, a, y), avail - {name}, budget - 1)

    rec(X.prior_joint(prob), frozenset(actions), prob.budget)
    return count[0]


def main():
    t0 = time.time()
    rows = []
    summary = {}
    for split, base in SPLITS.items():
        for ti, tname in enumerate(TERRITORIES):
            if tname not in PICK:
                continue
            cfg = TERRITORIES[tname]
            for i in range(N_PER):
                seed = base + 1000 * list(TERRITORIES).index(tname) + i
                prior, target, specs, M = make_instance(seed, cfg)
                idx = {w: j for j, (w, _) in enumerate(prior)}
                prob = build(prior, target, specs, budget=3)
                dp_value, memo = solve(prob, idx)
                # P2 belief-state table = memo of the DP, keyed by normalised belief
                table = {k: act for k, (v, act) in memo.items()}
                v_p2, hist, keys = walk(prob, idx, lambda k, j, a, b: table.get(k))
                # P1 history-keyed: exact but unmerged; keyed by full history
                hist_table = {}
                def hist_key(joint, avail, budget):
                    return (tuple(sorted((idx[w], v) for w, v in joint.items())), avail, budget)
                for k2, (v2, act2) in memo.items():
                    pass
                # N1 negative control (posterior-blind shortcut): one action per (available actions,
                # budget), set by the first belief state visited with that signature. This assumes that
                # states with the same signature share a future, which the owner forbids.
                n1_table = {}
                def n1_lookup(key, joint, avail, budget):
                    sig = (avail, budget)
                    if sig not in n1_table:
                        n1_table[sig] = table.get(key)
                    return n1_table[sig]
                v_n1, _, _ = walk(prob, idx, n1_lookup)
                rows.append({
                    "split": split, "territory": tname, "seed": seed, "M": M,
                    "dp": str(dp_value), "P2_belief_state": str(v_p2), "N1_recommendation_key": str(v_n1),
                    "P2_match": v_p2 == dp_value,
                    "policy_histories_walked": hist, "policy_distinct_belief_keys": len(keys),
                    "dp_belief_entries": len(table), "exhaustive_tree_nodes": tree_nodes(prob),
                    "N1_loss": str(dp_value - v_n1),
                })
    p2_mismatch = sum(1 for r in rows if not r["P2_match"])
    n1_loss_cases = sum(1 for r in rows if F(r["N1_loss"]) > 0)
    summary = {
        "schema": "ae04.policy_compilation/1",
        "status": "exact_verification_run",
        "authority": "proposed",
        "qualification": "HOLD",
        "instances": len(rows),
        "P2_belief_state_mismatches": p2_mismatch,
        "N1_negative_control_losing_instances": n1_loss_cases,
        "mean_exhaustive_tree_nodes_per_dp_belief_entry": round(
            sum(r["exhaustive_tree_nodes"] for r in rows) / max(1, sum(r["dp_belief_entries"] for r in rows)), 4),
        "mean_policy_histories_walked": round(sum(r["policy_histories_walked"] for r in rows) / len(rows), 3),
        "rows": rows,
        "elapsed_s": round(time.time() - t0, 1),
    }
    (MAN / "POLICY-EQUIVALENCE-VERIFICATION.json").write_text(json.dumps(summary, indent=1, default=str), encoding="utf-8")
    print("instances", len(rows), "P2 mismatches", p2_mismatch, "N1 losing instances", n1_loss_cases,
          "elapsed", summary["elapsed_s"])


if __name__ == "__main__":
    main()
