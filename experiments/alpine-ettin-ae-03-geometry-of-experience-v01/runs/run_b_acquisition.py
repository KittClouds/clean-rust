"""AE-03B: which experience should be sought next?"""
from __future__ import annotations

import sys
import time
from pathlib import Path

import numpy as np
import torch

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT), str(ROOT / "runs")]
from ae03 import acquire as acq, core, stats  # noqa: E402
from ae03.models import Proposal, eig_torch  # noqa: E402

torch.set_num_threads(4)
SEEDS = (31, 32, 33)
TASKS = 400


def train_proposal(seed, steps=2000, states=64, samples=8):
    torch.manual_seed(seed)
    rng = np.random.default_rng(1000 * seed + 2)
    model = Proposal()
    opt = torch.optim.AdamW(model.parameters(), lr=5e-3)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, steps)
    t0 = time.perf_counter()
    curve = []
    for step in range(steps):
        n, K, eps = int(rng.choice([3, 4])), int(rng.integers(2, 4)), float(rng.choice([0.0, 0.1]))
        ps = []
        for _ in range(states):
            a = rng.integers(0, n + 1, n)
            p = core.factor_prior(n)
            for _ in range(rng.integers(0, 4)):
                x = rng.integers(1, K + 1, n)
                y = core.apply_map(a, x)
                y = np.where(rng.random(n) < eps, (y + rng.integers(1, K + 1, n)) % (K + 1), y)
                p = core.factor_update(p, x, y, np.ones(n, bool), eps, K)
            ps.append(p)
        pt = torch.from_numpy(np.stack(ps)).float().repeat_interleave(samples, 0)
        x, logp = model(pt, K)
        reward = eig_torch(pt, x, K, eps).reshape(states, samples)
        adv = (reward - reward.mean(1, keepdim=True)) / (reward.std() + 1e-6)
        loss = -(adv.detach() * logp.reshape(states, samples)).mean()
        opt.zero_grad()
        loss.backward()
        opt.step()
        sched.step()
        if step % 200 == 0:
            curve.append(float(reward.mean()))
    model.eval()
    return model, time.perf_counter() - t0, curve


def make_chooser(name, models, n, K, eps, gen):
    def learned(p, count):
        pt = torch.from_numpy(p).float()[None]
        with torch.no_grad():
            if count == 1:
                return models(pt, K, greedy=True, generator=gen)[0].numpy()
            return models(pt.repeat(count, 1, 1), K, generator=gen)[0].numpy()

    def choose(p, t, pool, queries, cost, rng):
        if name == "A0_passive":      # nature's inputs: strongly repetitive values
            base = rng.dirichlet(np.full(K, 0.25))
            if pool is not None and len(pool) < K ** n:
                return pool[rng.integers(len(pool))]
            return rng.choice(K, n, p=base) + 1
        if name == "A1_random":
            return pool[rng.integers(len(pool))] if pool is not None else rng.integers(1, K + 1, n)
        if name == "A2_canonical":
            if pool is not None and len(pool) < K ** n:
                return pool[(t - 1) % len(pool)]
            return acq.code_schedule(n, K, t - 1)
        if name == "A3_cheapest":
            gain = acq.eig(p, pool, K, eps)
            cheap = np.where(gain > 1e-9, cost, np.inf)
            return pool[rng.choice(np.flatnonzero(cheap == cheap.min()))]
        if name == "A4_exact_eig":
            return pool[acq.argbest(acq.eig(p, pool, K, eps), rng)]
        if name == "A4c_eig_per_cost":
            return pool[acq.argbest(acq.eig(p, pool, K, eps) / cost, rng)]
        if name == "A5_exact_risk":
            risk = acq.expected_risk(p, pool, queries, K, eps)
            if risk.min() >= acq.query_risk(p, queries, K) - 1e-9:     # no one-step progress: fall back to EIG
                return pool[acq.argbest(acq.eig(p, pool, K, eps), rng)]
            return pool[acq.argbest(-risk, rng)]
        if name == "CA_coordinate_ascent":
            return acq.coordinate_ascent(p, K, eps, rng)[0]
        if name == "R32_random_plus_exact":
            cands = rng.integers(1, K + 1, (32, n))
            return cands[acq.argbest(acq.eig(p, cands, K, eps), rng)]
        if name == "A6_learned":
            return learned(p, 1)[0]
        if name == "A7_learned_plus_exact":
            cands = learned(p, 32)
            return cands[acq.argbest(acq.eig(p, cands, K, eps), rng)]
        raise ValueError(name)

    return choose


def episode(policy, model, spec, task, gen):
    n, K, eps = spec["n"], spec["K"], spec.get("eps", 0.0)
    world = np.random.default_rng(spec["seed"] + task)
    a = world.integers(0, n + 1, n)
    pool = spec["pool"](world) if spec.get("pool") else None
    queries = spec["queries"](world) if spec.get("queries") else world.integers(0, K + 1, (8, n))
    cost = None
    if pool is not None:
        cost = np.array([len(set(x)) for x in pool], float) if spec.get("costly") else np.ones(len(pool))
    env = acq.Env(a, K, eps, spec.get("reveal"), spec.get("frozen", False), seed=spec["seed"] + 77 * task)
    rng = np.random.default_rng(spec["seed"] + 13 * task + 5)
    choose = make_chooser(policy, model, n, K, eps, gen)
    p = core.factor_prior(n)
    truth = core.apply_map(a[None], queries)
    mode = spec.get("mode", "identify")
    row = {"task": task, "t_solved": None, "deferred": False, "cost": 0.0, "plan_ms": 0.0, "replays": 0}
    acc = []
    for t in range(1, spec["tmax"] + 1):
        probe = pool if pool is not None else np.stack([acq.code_schedule(n, K, i) for i in range(8)])
        if pool is not None and len(pool) < K ** n and (len(pool) == 0 or acq.eig(p, probe, K, eps).max() <= 1e-9):
            row["deferred"] = True     # no available experiment can discriminate further
            break
        t0 = time.perf_counter()
        x = choose(p, t, pool, queries, cost, rng)
        row["plan_ms"] += (time.perf_counter() - t0) * 1000
        y, revealed, replay = env.observe(x)
        row["cost"] += len(set(x)) if spec.get("costly") else 1
        row["replays"] += replay
        if not replay:
            p = core.factor_update(p, x, y, revealed, eps, K)
        if spec.get("replay_aware"):     # successor repair: a frozen outcome already seen is worth nothing
            keep = ~(pool == x).all(1)
            pool, cost = pool[keep], cost[keep]
        if t <= 4:
            pred = np.stack([core.predictive(p, q, K).argmax(1) for q in queries])
            acc.append(float((pred == truth).all(1).mean()))
        if acq.solved(p, K, mode, queries):
            row["t_solved"] = t
            break
    pred = np.stack([core.predictive(p, q, K).argmax(1) for q in queries])
    final = float((pred == truth).all(1).mean())
    while len(acc) < 4:
        acc.append(final)
    row.update(accuracy_budget_1=acc[0], accuracy_budget_2=acc[1], accuracy_budget_3=acc[2], accuracy_final=final,
               solved=row["t_solved"] is not None, obs=row["t_solved"] or spec["tmax"],
               false_claim=bool(row["t_solved"] is not None and final < 1.0))
    if spec.get("costly") and row["t_solved"] is None:
        row["cost"] = max(row["cost"], spec["tmax"] * 2.0)
    return row


def specs():
    base = {"A": ["A0_passive", "A1_random", "A2_canonical", "A4_exact_eig", "A6_learned", "A7_learned_plus_exact"]}["A"]
    full = lambda n, K: (lambda w: acq.input_pool(n, K))  # noqa: E731

    def tied_pool(w):
        pool = acq.input_pool(4, 3)
        return pool[pool[:, 0] == pool[:, 1]]

    out = {
        "T0_trivial_control": dict(n=4, K=4, pool=full(4, 4), tmax=12, policies=base),
        "T1_repeated_values": dict(n=4, K=2, pool=full(4, 2), tmax=24, policies=base + ["A3_cheapest", "A5_exact_risk"]),
        "T2_partial_observation": dict(n=4, K=2, pool=full(4, 2), reveal=2, tmax=32, policies=base),
        "T3_noisy": dict(n=4, K=2, eps=0.1, pool=full(4, 2), tmax=48, policies=base),
        "T4_frozen_noise": dict(n=4, K=2, eps=0.1, frozen=True, pool=full(4, 2), tmax=48, policies=base),
        "T5_constrained_pool": dict(n=4, K=3, pool=lambda w: acq.input_pool(4, 3)[w.choice(81, 6, replace=False)], tmax=24,
                                    policies=["A0_passive", "A1_random", "A2_canonical", "A4_exact_eig"]),
        "T6_costly_labels": dict(n=4, K=4, pool=full(4, 4), costly=True, tmax=24,
                                 policies=["A1_random", "A2_canonical", "A3_cheapest", "A4_exact_eig", "A4c_eig_per_cost"]),
        "T9_no_discriminating_experiment": dict(n=4, K=3, pool=tied_pool, tmax=24, policies=["A1_random", "A4_exact_eig"]),
        "Q8_query_specific": dict(n=8, K=3, pool=full(8, 3), mode="query", queries=lambda w: w.integers(1, 3, (1, 8)), tmax=16,
                                  policies=["A1_random", "A2_canonical", "A4_exact_eig", "A5_exact_risk", "A6_learned"]),
        "N8_arity_transfer": dict(n=8, K=3, pool=full(8, 3), tmax=24, policies=base + ["CA_coordinate_ascent", "R32_random_plus_exact"]),
        "N12_large_action_space": dict(n=12, K=3, tmax=24, policies=["A1_random", "A2_canonical", "CA_coordinate_ascent",
                                                                     "R32_random_plus_exact", "A6_learned", "A7_learned_plus_exact"]),
        "N12_noisy": dict(n=12, K=3, eps=0.1, tmax=48, policies=["A1_random", "A2_canonical", "CA_coordinate_ascent",
                                                                 "R32_random_plus_exact", "A6_learned", "A7_learned_plus_exact"]),
    }
    for i, s in enumerate(out.values()):
        s["seed"] = 3000 * 1000 + 100_000 * i
    return out


def table_territory(family, name, rows):
    """Restricted families need the joint posterior; policies: random, fixed list, exact EIG."""
    X = core.all_inputs(3, 2)
    if family == "guard":
        T, _ = core.guard_table(X, 3)
    else:
        T = core.table_from_maps(core.grammar2_maps(3)[0], X)
    _, first = np.unique(T.reshape(len(T), -1), axis=0, return_index=True)
    T = T[np.sort(first)]
    codes = (T.astype(np.int64) * 3 ** np.arange(3)).sum(2)          # (h, inputs)
    one = np.eye(27)[codes]                                           # (h, inputs, outcome)
    fixed = np.random.default_rng(1).permutation(len(X))
    out = {}
    for policy in ("A1_random", "A2_fixed_list", "A4_exact_eig"):
        res = []
        for task in range(TASKS):
            rng = np.random.default_rng(9000 + task)
            h = int(rng.integers(len(T)))
            alive = np.ones(len(T), bool)
            t, ms = 0, 0.0
            while alive.sum() > 1 and t < 40:
                t0 = time.perf_counter()
                if policy == "A1_random":
                    i = int(rng.integers(len(X)))
                elif policy == "A2_fixed_list":
                    i = int(fixed[t % len(X)])
                else:
                    pred = one[alive].mean(0)
                    gain = acq.entropy(pred)
                    if gain.max() <= 1e-9:
                        break
                    i = acq.argbest(gain, rng)
                ms += (time.perf_counter() - t0) * 1000
                alive &= codes[:, i] == codes[h, i]
                t += 1
            res.append({"task": task, "obs": t, "solved": bool(alive.sum() == 1), "plan_ms": ms})
            rows.append({"territory": name, "policy": policy, "seed": 0, **res[-1]})
        out[policy] = res
    return {"hypotheses": len(T), "policies": out}


def summarise(res):
    return {"n": len(res), "mean_observations": float(np.mean([r["obs"] for r in res])), "solved_rate": float(np.mean([r["solved"] for r in res])),
            **{k: float(np.mean([r[k] for r in res])) for k in ("deferred", "false_claim", "cost", "accuracy_budget_1",
                                                                "accuracy_budget_2", "accuracy_budget_3", "accuracy_final", "replays") if k in res[0]},
            "plan_ms_per_decision": float(np.sum([r["plan_ms"] for r in res]) / max(1, np.sum([r["obs"] for r in res])))}


def main():
    core.CKPT.mkdir(parents=True, exist_ok=True)
    models, fit = {}, {}
    for seed in SEEDS:
        models[seed], seconds, curve = train_proposal(seed)
        torch.save(models[seed].state_dict(), core.CKPT / f"proposal_s{seed}.pt")
        fit[seed] = {"fit_seconds": round(seconds, 1), "reward_curve": curve}
        print("proposal", seed, fit[seed], flush=True)
    rows, summary = [], {"proposal_fit": fit, "territories": {}}
    for name, spec in specs().items():
        per = {}
        for policy in spec["policies"]:
            seeds = SEEDS if policy.startswith(("A6", "A7")) else (0,)
            for seed in seeds:
                gen = torch.Generator().manual_seed(seed + 5)
                torch.manual_seed(seed + 5)
                res = [episode(policy, models.get(seed), spec, task, gen) for task in range(TASKS)]
                per.setdefault(policy, {})[seed] = res
                rows += [{"territory": name, "policy": policy, "seed": seed, **r} for r in res]
        cell = {p: {str(s): summarise(r) for s, r in v.items()} for p, v in per.items()}
        # paired savings in observations (cost for the costly territory), relative to random lawful
        key = "cost" if spec.get("costly") else "obs"
        control = [r[key] for r in per["A1_random"][0]]
        savings = {}
        for p, v in per.items():
            if p != "A1_random":
                mean = np.mean([[r[key] for r in res] for res in v.values()], axis=0)
                savings[p] = stats.paired_ratio_saving(mean, control)
        gap = {}
        if "A4_exact_eig" in per:
            exact = np.array([r[key] for r in per["A4_exact_eig"][0]], float)
            for p in ("A6_learned", "A7_learned_plus_exact"):
                for s, res in per.get(p, {}).items():
                    gap[f"{p}/s{s}"] = float(np.mean([r[key] for r in res]) / exact.mean() - 1)
        summary["territories"][name] = {"policies": cell, "saving_vs_random": savings, "learned_excess_over_exact": gap}
        print(name, {p: round(float(np.mean([s["mean_observations"] for s in v.values()])), 2) for p, v in cell.items()}, flush=True)
        if spec.get("costly"):
            print("   cost", {p: round(float(np.mean([s["cost"] for s in v.values()])), 2) for p, v in cell.items()})
        print("   solved", {p: round(float(np.mean([s["solved_rate"] for s in v.values()])), 3) for p, v in cell.items()},
              "excess", {k: round(v, 3) for k, v in gap.items()}, flush=True)
    for family, name in (("guard", "T7_hidden_guard"), ("grammar2", "T8_unknown_composition")):
        t = table_territory(family, name, rows)
        control = [r["obs"] for r in t["policies"]["A1_random"]]
        summary["territories"][name] = {
            "hypotheses": t["hypotheses"], "policies": {p: {"0": summarise(r)} for p, r in t["policies"].items()},
            "saving_vs_random": {p: stats.paired_ratio_saving([r["obs"] for r in v], control) for p, v in t["policies"].items() if p != "A1_random"}}
        print(name, t["hypotheses"], {p: round(float(np.mean([r["obs"] for r in v])), 2) for p, v in t["policies"].items()}, flush=True)
    core.save_json("ACQUISITION-POLICY-COMPARISON.json", summary)
    core.save_raw("b_acquisition_rows.jsonl", rows)


if __name__ == "__main__":
    main()
