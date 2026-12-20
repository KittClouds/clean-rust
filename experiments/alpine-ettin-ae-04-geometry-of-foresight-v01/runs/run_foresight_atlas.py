"""Foresight and feedback atlas on seeded exact worlds (AE-04B).

Development seed block 5000, held-out block 6000 (precommitted in
contracts/AE04-STATISTICAL-PRECOMMITMENT.json). Both blocks share the generator family,
so the split is a replication split, not a structurally independent domain.

Per instance, all quantities are exact rationals:
  fixed-budget accuracy objective (budget b in {2,3}):
    adaptive*  = exact DP optimum over adaptive policies
    fixed*     = best non-adaptive sequence (exact, via fixed_design_value)
    greedy_t   = one-step greedy target-risk reduction
    greedy_i   = one-step greedy whole-world information gain (identification target only)
    feedback   = adaptive* - fixed*      (value of feedback)
    myopia_t   = adaptive* - greedy_t    (greedy regret, target objective)
    myopia_i   = adaptive* - greedy_i    (greedy regret, entropy objective; reported in accuracy)
  cost-sensitive stopping objective (per-observation cost c in {1/20, 1/8}):
    J*        = exact optimum (min expected risk + expected cost)
    J_greedy  = one-step net-gain greedy stopping policy
    cost_myopia = J_greedy - J*

Bootstrap: grouped by instance, 2000 replicates, seed 7.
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
from ae04.cost import greedy_stop_cost, optimal_cost_value  # noqa: E402

MAN = ROOT / "manifests"
N_INST = 40
BOOT = 2000
TERRITORIES = {
    "T1_noiseless_identify": dict(noise=False, target="identify"),
    "T2_noiseless_query": dict(noise=False, target="query"),
    "T3_noisy_identify": dict(noise=True, target="identify"),
    "T4_noisy_query": dict(noise=True, target="query"),
    "T5_restricted_noisy_query": dict(noise=True, target="query", pool=3),
}
SPLITS = {"dev": 5000, "heldout": 6000}


def make_instance(seed: int, cfg: dict):
    rng = random.Random(seed)
    M = rng.choice([4, 6, 8])
    worlds = list(range(M))
    prior = tuple((w, F(1, M)) for w in worlds)
    if cfg["target"] == "identify":
        target = lambda w: w  # noqa: E731
    else:
        target = lambda w: w % 2  # noqa: E731
    n_actions = cfg.get("pool", rng.choice([4, 5]))
    specs = []
    for j in range(n_actions):
        while True:
            bits = [rng.randint(0, 1) for _ in worlds]
            if 0 < sum(bits) < M:
                break
        if cfg["noise"]:
            def chan(w, bits=bits):
                b = bits[w]
                return {b: F(4, 5), 1 - b: F(1, 5)}
        else:
            def chan(w, bits=bits):
                return {bits[w]: F(1)}
        specs.append((f"a{j}", chan))
    return prior, target, specs, M


def build(prior, target, specs, budget=None, cost=F(0)):
    actions = tuple(X.Action(n, c, cost) for n, c in specs)
    return X.Problem(prior=prior, target=target, actions=actions, budget=budget or 0)


def fixed_budget_metrics(prior, target, specs, budget):
    prob = build(prior, target, specs, budget)
    adaptive, _ = X.optimal_value(prob)
    names = [n for n, _ in specs]
    fixed = max(
        X.fixed_design_value(prob, seq)
        for k in range(0, budget + 1)
        for seq in permutations(names, k)
    )
    gt, _ = X.greedy_policy_value(prob, "target_risk")
    out = {"adaptive": adaptive, "fixed": fixed, "greedy_t": gt,
           "feedback": adaptive - fixed, "myopia_t": adaptive - gt}
    if all(target(w) == w for w, _ in prior):
        # identification target: whole-world entropy greedy is meaningful
        gi, _ = X.greedy_policy_value(prob, "info_gain")
        out["greedy_i"] = gi
        out["myopia_i"] = adaptive - gi
    return out


def cost_metrics(prior, target, specs, c):
    prob = build(prior, target, specs, None, cost=c)
    jstar, _ = optimal_cost_value(prob)
    jg = greedy_stop_cost(prob)
    return {"J_star": jstar, "J_greedy": jg, "cost_myopia": jg - jstar}


def bootstrap_mean_ci(values, reps=BOOT, seed=7):
    rng = random.Random(seed)
    n = len(values)
    if n == 0:
        return None
    means = []
    for _ in range(reps):
        s = 0.0
        for _ in range(n):
            s += values[rng.randrange(n)]
        means.append(s / n)
    means.sort()
    lo = means[int(0.025 * reps)]
    hi = means[int(0.975 * reps) - 1]
    return [round(lo, 6), round(hi, 6)]


def summarise(rows, key):
    vals = [float(r[key]) for r in rows if key in r]
    if not vals:
        return None
    pos = sum(1 for v in vals if v > 1e-12)
    return {"n": len(vals), "positive": pos, "fraction_positive": round(pos / len(vals), 4),
            "mean": round(sum(vals) / len(vals), 6), "mean_CI95": bootstrap_mean_ci(vals),
            "max": round(max(vals), 6)}


def main():
    t0 = time.time()
    results = {}
    for split, base in SPLITS.items():
        for ti, (tname, cfg) in enumerate(TERRITORIES.items()):
            rows_b2, rows_b3, rows_c = [], [], []
            for i in range(N_INST):
                seed = base + 1000 * ti + i
                prior, target, specs, M = make_instance(seed, cfg)
                rec = {"seed": seed, "M": M, "n_actions": len(specs)}
                b2 = fixed_budget_metrics(prior, target, specs, 2)
                b3 = fixed_budget_metrics(prior, target, specs, 3)
                rows_b2.append({**rec, **{k: v for k, v in b2.items()}})
                rows_b3.append({**rec, **{k: v for k, v in b3.items()}})
                for cname, c in [("cheap", F(1, 20)), ("expensive", F(1, 8))]:
                    cm = cost_metrics(prior, target, specs, c)
                    rows_c.append({**rec, "cost_label": cname, **cm})
            results[f"{split}/{tname}"] = {
                "config": {"noise": cfg["noise"], "target": cfg["target"], "pool": cfg.get("pool")},
                "budget2": {"feedback": summarise(rows_b2, "feedback"), "myopia_t": summarise(rows_b2, "myopia_t"),
                             "myopia_i": summarise(rows_b2, "myopia_i")},
                "budget3": {"feedback": summarise(rows_b3, "feedback"), "myopia_t": summarise(rows_b3, "myopia_t"),
                             "myopia_i": summarise(rows_b3, "myopia_i")},
                "cost_cheap": {"cost_myopia": summarise([r for r in rows_c if r["cost_label"] == "cheap"], "cost_myopia")},
                "cost_expensive": {"cost_myopia": summarise([r for r in rows_c if r["cost_label"] == "expensive"], "cost_myopia")},
                "instances": {"budget2": [{k: (str(v) if isinstance(v, F) else v) for k, v in r.items()} for r in rows_b2[:3]]},
            }
            print(split, tname, "done", round(time.time() - t0, 1), "s", flush=True)

    out = {
        "schema": "ae04.planning_policy_comparison/1",
        "status": "exact_small_worlds_verification_run",
        "authority": "proposed",
        "qualification": "HOLD",
        "populations": {"dev": "seed block 5000", "heldout": "seed block 6000",
                        "n_instances_per_territory": N_INST, "bootstrap": {"replicates": BOOT, "seed": 7, "grouping": "instance"}},
        "estimands": "feedback = adaptive* - fixed*; myopia_t = adaptive* - greedy_t; myopia_i = adaptive* - greedy_i (accuracy); cost_myopia = J_greedy - J* (cost objective)",
        "results": results,
        "elapsed_s": round(time.time() - t0, 1),
    }
    (MAN / "PLANNING-POLICY-COMPARISON.json").write_text(json.dumps(out, indent=1, default=str), encoding="utf-8")
    print("wrote", MAN / "PLANNING-POLICY-COMPARISON.json", round(time.time() - t0, 1), "s")


if __name__ == "__main__":
    main()
