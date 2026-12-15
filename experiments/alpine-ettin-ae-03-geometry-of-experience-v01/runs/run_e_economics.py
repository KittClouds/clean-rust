"""AE-03E: what earns its expenditure?

Recruitment: observations are offered by the world; the learner decides whether
to pay for each outcome. Teaching: experiments chosen for a particular
recipient. Break-even: fit and calibration costs against saved observations.
"""
from __future__ import annotations

import json
import sys
import time
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from ae03 import acquire as acq, core, stats  # noqa: E402

N, K, OFFERED, TASKS = 4, 3, 40, 400
POOL = acq.input_pool(N, K)


def offers(rng):
    """A repetitive world: new inputs come from a small habitual set most of the time."""
    habitual = POOL[rng.choice(len(POOL), 4, replace=False)]
    return [habitual[rng.integers(4)] if rng.random() < 0.7 else POOL[rng.integers(len(POOL))] for _ in range(OFFERED)]


def features(p, x, seen, eps):
    return np.array([1.0, acq.eig(p, x[None], K, eps)[0], float(tuple(x) in seen), acq.entropy(p).sum() / N, float(p.max(1).min())])


def run(policy, task, eps, weights=None, price=1.0, collect=None):
    rng = np.random.default_rng(3000 + task)
    a = rng.integers(0, N + 1, N)
    queries = rng.integers(0, K + 1, (8, N))
    stream = offers(rng)
    env = acq.Env(a, K, eps, frozen=False, seed=5000 + task)
    p = core.factor_prior(N)
    seen: set = set()
    bought, decide_ms = 0, 0.0
    for x in stream:
        t0 = time.perf_counter()
        if policy == "unconditional":
            take = True
        elif policy == "novelty_threshold":
            take = tuple(x) not in seen
        elif policy == "redundancy_certificate":
            take = acq.eig(p, x[None], K, eps)[0] > 1e-9
        elif policy == "uncertainty_driven":
            take = not acq.solved(p, K, "identify") and acq.eig(p, x[None], K, eps)[0] > 0.05
        elif policy == "expected_risk_driven":
            gain = acq.query_risk(p, queries, K) - acq.expected_risk(p, x[None], queries, K, eps)[0]
            take = gain > 0.02 * price
        elif policy == "learned_selective":
            take = 1 / (1 + np.exp(-features(p, x, seen, eps) @ weights)) > 0.5
        elif policy == "explore_collect":
            take = rng.random() < 0.5
        decide_ms += (time.perf_counter() - t0) * 1000
        if take:
            y, revealed, _ = env.observe(x)
            new = core.factor_update(p, x, y, revealed, eps, K)
            if collect is not None:
                gain = acq.query_risk(p, queries, K) - acq.query_risk(new, queries, K)
                collect.append((features(p, x, seen, eps), gain > 0.02))
            p = new
            bought += 1
            seen.add(tuple(x))
    pred = np.stack([core.predictive(p, q, K).argmax(1) for q in queries])
    return {"task": task, "bought": bought, "accuracy": float((pred == core.apply_map(a[None], queries)).all(1).mean()), "decide_ms": decide_ms}


def fit_gate(eps):
    data: list = []
    for task in range(600):
        run("explore_collect", 100_000 + task, eps, collect=data)
    X = np.stack([d[0] for d in data])
    y = np.array([d[1] for d in data], float)
    w = np.zeros(X.shape[1])
    for _ in range(3000):
        p = 1 / (1 + np.exp(-X @ w))
        w += 0.3 * X.T @ (y - p) / len(y)
    return w


def recruitment(rows):
    out = {}
    for eps in (0.0, 0.1):
        t0 = time.perf_counter()
        w = fit_gate(eps)
        fit_s = time.perf_counter() - t0
        cell = {"learned_gate_fit_seconds": round(fit_s, 1)}
        base = None
        for policy in ("unconditional", "novelty_threshold", "redundancy_certificate", "uncertainty_driven", "expected_risk_driven", "learned_selective"):
            res = [run(policy, t, eps, w) for t in range(TASKS)]
            rows += [{"experiment": "recruitment", "eps": eps, "policy": policy, **r} for r in res]
            bought, acc = np.array([r["bought"] for r in res]), np.array([r["accuracy"] for r in res])
            if base is None:
                base = (bought, acc)
            cell[policy] = {"observations_bought": float(bought.mean()), "final_accuracy": float(acc.mean()),
                            "accuracy_minus_unconditional": stats.ci(acc - base[1]), "saving_in_observations": stats.paired_ratio_saving(bought, base[0]),
                            "decide_ms_per_task": float(np.mean([r["decide_ms"] for r in res]))}
        out[f"eps={eps}"] = cell
    return out


def teaching(rows, n=8, tasks=300):
    """Each recipient already knows that output j uses one of two sources."""
    pool = acq.input_pool(n, 2)
    out = {}

    def recipient(task):
        rng = np.random.default_rng(7000 + task)
        a = rng.integers(0, n + 1, n)
        p = np.zeros((n, n + 1))
        for j in range(n):
            other = (a[j] + rng.integers(1, n + 1)) % (n + 1)
            p[j, a[j]] = p[j, other] = 0.5
        return a, p

    for policy in ("recipient_sensitive", "generic_uniform_prior", "shuffled_profile", "recipient_independent_code", "random_lawful"):
        res = []
        for task in range(tasks):
            rng = np.random.default_rng(8000 + task)
            a, p = recipient(task)
            teacher = {"recipient_sensitive": p, "generic_uniform_prior": core.factor_prior(n),
                       "shuffled_profile": recipient(task + 1)[1]}.get(policy)
            env = acq.Env(a, 2, 0.0, seed=task)
            used = 0
            while not acq.solved(p, 2, "identify") and used < 24:
                if policy == "random_lawful":
                    x = pool[rng.integers(len(pool))]
                elif policy == "recipient_independent_code":
                    x = acq.code_schedule(n, 2, used)
                else:
                    gain = acq.eig(teacher, pool, 2, 0.0)
                    x = pool[acq.argbest(gain, rng)] if gain.max() > 1e-9 else pool[rng.integers(len(pool))]
                y, revealed, _ = env.observe(x)
                p = core.factor_update(p, x, y, revealed, 0.0, 2)
                if teacher is not None:
                    if policy == "recipient_sensitive":
                        teacher = p
                    else:
                        q = core.factor_update(teacher, x, y, revealed, 0.0, 2)
                        teacher = q if (q.sum(1) > 0).all() else teacher
                used += 1
            res.append(used)
            rows.append({"experiment": "teaching", "policy": policy, "task": task, "observations": used})
        out[policy] = res
    base = out["recipient_sensitive"]
    summary = {p: {"mean_observations": float(np.mean(v)), "excess_over_sensitive": float(np.mean(v) - np.mean(base))} for p, v in out.items()}
    best_free = min(v["mean_observations"] for k, v in summary.items() if k != "recipient_sensitive")
    saving = best_free - summary["recipient_sensitive"]["mean_observations"]
    summary["calibration_break_even_observations"] = saving
    summary["note"] = "The recipient profile is read directly; no mechanism to elicit it was built. Sensitivity pays only if eliciting costs less than the saving."
    return summary


def break_even():
    acq_summary = json.loads((core.MANIFESTS / "ACQUISITION-POLICY-COMPARISON.json").read_text())
    fit = np.mean([v["fit_seconds"] for v in acq_summary["proposal_fit"].values()])
    out = {"proposal_fit_seconds": float(fit)}
    prices = {"favourable_1s_per_observation": 1.0, "moderate_10ms": 0.01, "unfavourable_10us": 1e-5}
    for territory in ("T1_repeated_values", "T3_noisy", "N8_arity_transfer", "N12_large_action_space", "N12_noisy"):
        pol = acq_summary["territories"][territory]["policies"]
        stat = {p: (float(np.mean([s["mean_observations"] for s in v.values()])), float(np.mean([s["plan_ms_per_decision"] for s in v.values()]))) for p, v in pol.items()}
        rows = {}
        free = [p for p in ("A1_random", "A2_canonical") if p in stat]
        cheap = min(free, key=lambda p: stat[p][0])
        for policy in ("A4_exact_eig", "CA_coordinate_ascent", "R32_random_plus_exact", "A6_learned", "A7_learned_plus_exact"):
            if policy not in stat:
                continue
            obs, plan_ms = stat[policy]
            investment = fit if policy.startswith(("A6", "A7")) else 0.0
            per = {}
            for regime, price in prices.items():
                total_free = stat[cheap][0] * (price + stat[cheap][1] / 1000)
                total = obs * (price + plan_ms / 1000)
                gain = total_free - total
                per[regime] = {"net_seconds_saved_per_task": float(gain),
                               "break_even_tasks": (0 if investment == 0 else float(investment / gain)) if gain > 0 else "never"}
            rows[policy] = {"mean_observations": obs, "plan_ms_per_decision": plan_ms, "regimes": per}
        out[territory] = {"cheapest_baseline": cheap, "baseline_mean_observations": stat[cheap][0], "policies": rows}
    return out


def main():
    rows: list = []
    r = recruitment(rows)
    t = teaching(rows)
    b = break_even()
    core.save_json("e_economics_summary.json", {"recruitment": r, "teaching": t, "break_even": b})
    core.save_raw("e_economics_rows.jsonl", rows)
    for eps, cell in r.items():
        print(eps, {p: (round(v["observations_bought"], 2), round(v["final_accuracy"], 3)) for p, v in cell.items() if isinstance(v, dict)})
    print("teaching", {k: v for k, v in t.items() if k != "note"})
    for k, v in b.items():
        if isinstance(v, dict):
            print(k, v["cheapest_baseline"], round(v["baseline_mean_observations"], 2),
                  {p: (round(x["mean_observations"], 2), round(x["plan_ms_per_decision"], 2), {g[:4]: y["break_even_tasks"] for g, y in x["regimes"].items()}) for p, x in v["policies"].items()})


if __name__ == "__main__":
    main()
