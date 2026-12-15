"""ES-00B/C/D cells: functional arity, hypothesis-space and experiment-space scaling (AE-03 instruments, unchanged).

Each function runs inside a supervised child process and returns JSON-able per-task rows plus cell metadata.
"""
from __future__ import annotations

import math
import time

import numpy as np

from es00 import paths  # noqa: F401  (import paths)
from ae03 import acquire as acq, core

POLICIES_IMPLICIT = ("A1_random", "A2_canonical", "R32_random_plus_exact", "CA_coordinate_ascent", "A6_learned", "A7_learned_plus_exact")


def _load_proposal(seed):
    import torch
    from ae03.models import Proposal
    torch.set_num_threads(4)
    m = Proposal()
    m.load_state_dict(torch.load(paths.AE03_CKPT / f"proposal_s{seed}.pt", map_location="cpu"))
    m.eval()
    return m


def acquisition(n, K, eps, policy, seed, tasks, tmax, explicit_pool, block):
    """AE-03 episode() over an arity/experiment-space point. explicit_pool: materialise all K^n inputs (needed by A4/A5)."""
    import sys
    import torch
    sys.path.insert(0, str(paths.AE03 / "runs"))
    import run_b_acquisition as B
    model = _load_proposal(seed) if policy.startswith(("A6", "A7")) else None
    t = time.perf_counter()
    pool_fn = (lambda w: acq.input_pool(n, K)) if explicit_pool else None
    t_pool = time.perf_counter() - t
    spec = dict(n=n, K=K, eps=eps, tmax=tmax, seed=block)
    if pool_fn:
        pool = pool_fn(None)
        spec["pool"] = lambda w: pool
    gen = torch.Generator().manual_seed(seed + 5)
    torch.manual_seed(seed + 5)
    rows = []
    for task in range(tasks):
        t0 = time.perf_counter()
        r = B.episode(policy, model, spec, task, gen)
        r["episode_s"] = time.perf_counter() - t0
        rows.append({k: r[k] for k in ("task", "obs", "solved", "false_claim", "accuracy_final", "plan_ms", "episode_s", "deferred")})
    return {"n": n, "K": K, "eps": eps, "policy": policy, "seed": seed, "nominal_experiment_space": K ** n,
            "nominal_experiment_space_log10": n * math.log10(K), "explicit_pool": explicit_pool,
            "pool_materialise_s": t_pool, "candidates_scored_per_decision": _scored(policy, n, K, explicit_pool),
            "rows": rows}


def _scored(policy, n, K, explicit):
    if policy in ("A4_exact_eig", "A5_exact_risk"):
        return K ** n
    if policy in ("R32_random_plus_exact", "A7_learned_plus_exact"):
        return 32
    if policy == "CA_coordinate_ascent":
        return "variable (counted per sweep: K per slot visit, 2 restarts)"
    return 0


def _family(fam, n):
    if fam == "unrestricted":
        return core.all_maps(n)
    if fam == "permutation":
        return core.permutation_maps(n)
    raise ValueError(fam)


def hypothesis_scale(fam, n, K, eps, tasks, max_obs, bank_fracs, block):
    """Explicit joint vs factored vs sparse bank on a family of size |H|; random (non-adaptive) inputs isolate inference."""
    t = time.perf_counter()
    H = _family(fam, n)
    t_enum = time.perf_counter() - t
    rng = np.random.default_rng(block + 1000 * n)
    rows = []
    for task in range(tasks):
        truth = H[rng.integers(len(H))]
        banks = {}
        for f in bank_fracs:
            size = max(1, int(round(f * len(H))))
            idx = rng.choice(len(H), size, replace=False)
            banks[f] = idx
        lp = np.zeros(len(H))
        lpb = {f: np.zeros(len(b)) for f, b in banks.items()}
        p = core.factor_prior(n)
        t_joint = t_fact = 0.0
        tb = {f: 0.0 for f in banks}
        rec = {"task": task}
        for k in range(1, max_obs + 1):
            x = rng.integers(1, K + 1, n)
            y = core.apply_map(truth, x)
            if eps:
                y = np.where(rng.random(n) < eps, (y + rng.integers(1, K + 1, n)) % (K + 1), y)
            rev = np.ones(n, bool)
            t0 = time.perf_counter()
            lp += core.log_lik_values(core.apply_map(H, x[None]), y, rev, eps, K)
            t_joint += time.perf_counter() - t0
            t0 = time.perf_counter()
            p = core.factor_update(p, x, y, rev, eps, K)
            t_fact += time.perf_counter() - t0
            for f, idx in banks.items():
                t0 = time.perf_counter()
                lpb[f] += core.log_lik_values(core.apply_map(H[idx], x[None]), y, rev, eps, K)
                tb[f] += time.perf_counter() - t0
        w = np.exp(lp - lp.max())
        w /= w.sum()
        marg = np.stack([np.bincount(H[:, j], weights=w, minlength=n + 1) for j in range(n)])
        jmap = H[int(np.argmax(w))]
        fmap = p.argmax(1)
        f_is_member = bool((fam == "unrestricted") or (sorted(fmap.tolist()) == list(range(1, n + 1))))
        f_ident = bool((p.max(1) >= 0.95).all())
        j_ident = bool((marg.max(1) >= 0.95).all())
        onehot = np.eye(n + 1)[truth]
        rec.update({
            "obs": max_obs, "factored_vs_joint_max_abs": float(np.abs(marg - p).max()),
            "joint_identified": j_ident, "joint_correct": bool((jmap == truth).all()),
            "joint_false_identification": bool(j_ident and not (marg.argmax(1) == truth).all()),
            "factored_identified": f_ident, "factored_map_correct": bool((fmap == truth).all()),
            "factored_false_identification": bool(f_ident and not (fmap == truth).all()),
            "factored_map_in_family": f_is_member,
            "brier_joint": float(((marg - onehot) ** 2).sum(1).mean()), "brier_factored": float(((p - onehot) ** 2).sum(1).mean()),
            "joint_truth_prob": float(w[int(np.flatnonzero((H == truth).all(1))[0])]),
            "update_s_joint": t_joint, "update_s_factored": t_fact,
        })
        for f, idx in banks.items():
            covered = bool((H[idx] == truth).all(1).any())
            wb = np.exp(lpb[f] - lpb[f].max()) if np.isfinite(lpb[f].max()) else np.zeros(len(idx))
            ok = wb.sum() > 0
            if ok:
                wb /= wb.sum()
                mb = np.stack([np.bincount(H[idx][:, j], weights=wb, minlength=n + 1) for j in range(n)])
                b_ident = bool((mb.max(1) >= 0.95).all())
                b_correct = bool((mb.argmax(1) == truth).all())
            else:
                b_ident = b_correct = False
            rec[f"bank_{f}"] = {"size": len(idx), "covered": covered, "contradicted": not ok, "identified": b_ident,
                                "false_identification": bool(b_ident and not b_correct), "update_s": tb[f]}
        rows.append(rec)
    return {"family": fam, "n": n, "K": K, "eps": eps, "H": int(len(H)), "log10_H": math.log10(len(H)),
            "enumerate_s": t_enum, "joint_table_bytes": int(H.nbytes), "joint_logpost_bytes": int(len(H) * 8),
            "factored_bytes": int(n * (n + 1) * 8), "max_obs": max_obs, "rows": rows}


def eig_scoring_cost(n, K, eps, reps, block):
    """Pure candidate-scoring cost: exhaustive EIG over the explicit pool (chunked by the harness at 2^17 rows) vs R32 vs CA."""
    rng = np.random.default_rng(block + n)
    p = core.factor_prior(n)
    a = rng.integers(0, n + 1, n)
    for _ in range(2):  # a non-trivial posterior
        x = rng.integers(1, K + 1, n)
        p = core.factor_update(p, x, core.apply_map(a, x), np.ones(n, bool), eps, K)
    out = {"n": n, "K": K, "pool": K ** n}
    t = time.perf_counter()
    pool = acq.input_pool(n, K) if K ** n <= 2_000_000 else None
    out["materialise_s"] = time.perf_counter() - t if pool is not None else None
    out["pool_bytes"] = int(pool.nbytes) if pool is not None else None
    ex, r32, ca, ca_eval, best_ex, best_r32, best_ca = [], [], [], [], None, [], []
    for r in range(reps):
        if pool is not None:
            t = time.perf_counter()
            best = -1.0
            for s in range(0, len(pool), 1 << 17):
                best = max(best, float(acq.eig(p, pool[s:s + (1 << 17)], K, eps).max()))
            ex.append(time.perf_counter() - t)
            best_ex = best
        t = time.perf_counter()
        c = rng.integers(1, K + 1, (32, n))
        v = float(acq.eig(p, c, K, eps).max())
        r32.append(time.perf_counter() - t)
        best_r32.append(v)
        t = time.perf_counter()
        x, ev = acq.coordinate_ascent(p, K, eps, rng)
        ca.append(time.perf_counter() - t)
        ca_eval.append(ev)
        best_ca.append(float(acq.eig(p, x[None], K, eps)[0]))
    out.update({"exhaustive_s": ex, "exhaustive_best": best_ex, "r32_s": r32, "r32_best": best_r32,
                "ca_s": ca, "ca_evaluated": ca_eval, "ca_best": best_ca})
    return out
