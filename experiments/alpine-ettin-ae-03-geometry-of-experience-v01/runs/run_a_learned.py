"""AE-03A/C learned half: U4 edge scorers, correspondence, arity transfer, U3/U5."""
from __future__ import annotations

import sys
import time
from pathlib import Path

import numpy as np
import torch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from ae03 import core, stats  # noqa: E402
from ae03.models import EdgeScorer  # noqa: E402

torch.set_num_threads(4)
SEEDS = (31, 32, 33)
VARIANTS = {"EQ_SUM": ("eq", "sum"), "EQ_MEAN": ("eq", "mean"), "RAW_SUM": ("raw", "sum")}
TRAIN_STEPS, BATCH = 3000, 128


def sample(rng, B, n, T, K, eps, reveal=0.85):
    a = rng.integers(0, n + 1, (B, n))
    x = rng.integers(0, K + 1, (B, T, n))
    y = core.apply_map(a[:, None, :], x)
    y = np.where(rng.random(y.shape) < eps, (y + rng.integers(1, K + 1, y.shape)) % (K + 1), y)
    return a, x, y, rng.random(y.shape) < reveal


def tensors(x, y, m, eps):
    return torch.from_numpy(x), torch.from_numpy(y), torch.from_numpy(m), torch.full((len(x),), float(eps))


def train(variant, seed):
    torch.manual_seed(seed)
    rng = np.random.default_rng(1000 * seed + 1)
    model = EdgeScorer(*VARIANTS[variant])
    opt = torch.optim.AdamW(model.parameters(), lr=4e-3, weight_decay=1e-4)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, TRAIN_STEPS)
    t0 = time.perf_counter()
    for step in range(TRAIN_STEPS):
        n, T, K, eps = int(rng.choice([3, 4])), int(rng.integers(0, 9)), int(rng.integers(2, 5)), float(rng.choice([0.0, 0.1]))
        a, x, y, m = sample(rng, BATCH, n, T, K, eps)
        logits = model(*tensors(x, y, m, eps))
        loss = torch.nn.functional.cross_entropy(logits.reshape(-1, n + 1), torch.from_numpy(a).reshape(-1))
        opt.zero_grad()
        loss.backward()
        opt.step()
        sched.step()
    model.eval()
    return model, time.perf_counter() - t0


def exact_marginals(x, y, m, n, K, eps):
    p = core.factor_prior(n)
    for t in range(len(x)):
        p = core.factor_update(p, x[t], y[t], m[t], eps, K)
    return p


def state_of(support, q, n, n_obs):
    """support: (n, n+1) bool. Returns the epistemic state for query q."""
    if (support.sum(1) == 0).any():
        return "rejected"
    if (support.sum(1) == 1).all():
        return "identified"
    src = np.concatenate([[0], q])
    if all(len(set(src[support[j]])) == 1 for j in range(n)):
        return "ambiguous_agreed"
    return "insufficient" if n_obs == 0 else "ambiguous_divergent"


def evaluate(model, n, T, K, eps, seed, tasks, tau):
    rng = np.random.default_rng(seed)
    a, x, y, m = sample(rng, tasks, n, T, K, eps, reveal=1.0)
    q = rng.integers(0, K + 1, (tasks, n))
    with torch.no_grad():
        prob = torch.softmax(model(*tensors(x, y, m, eps)), -1).numpy().astype(np.float64)
    rows = []
    for i in range(tasks):
        exact = exact_marginals(x[i], y[i], m[i], n, K, eps)
        pe, pm = core.predictive(exact, q[i], K), core.predictive(prob[i], q[i], K)
        truth = core.apply_map(a[i], q[i])
        row = {"n": n, "T": T, "eps": eps, "task": i,
               "model_correct": bool((pm.argmax(1) == truth).all()), "exact_correct": bool((pe.argmax(1) == truth).all()),
               "tv": float(0.5 * np.abs(exact - prob[i]).sum(1).mean()),
               "conf": pm.max(1).round(5).tolist(), "hit": (pm.argmax(1) == truth).astype(int).tolist()}
        if eps == 0:
            row["exact_state"] = state_of(exact > 0, q[i], n, T)
            row["model_state"] = state_of(prob[i] > tau, q[i], n, T)
        rows.append(row)
    return rows


def ece_of(rows):
    conf = np.concatenate([r["conf"] for r in rows])
    hit = np.concatenate([r["hit"] for r in rows]).astype(float)
    bins = np.minimum((conf * 10).astype(int), 9)
    return float(sum(abs(hit[bins == b].mean() - conf[bins == b].mean()) * (bins == b).mean() for b in range(10) if (bins == b).any()))


def equivariance_gap(model, n, seed):
    rng = np.random.default_rng(seed)
    a, x, y, m = sample(rng, 64, n, 4, 3, 0.1)
    pi, sigma = rng.permutation(n), rng.permutation(n)
    with torch.no_grad():
        base = model(*tensors(x, y, m, 0.1))
        moved = model(*tensors(x[..., pi], y[..., sigma], m[..., sigma], 0.1))
    cols = np.concatenate([[0], pi + 1])
    return float((moved - base[:, sigma][:, :, cols]).abs().max())


def correspondence(model, seed, tasks=1000):
    """Pairs of functions differing in one coordinate, identical inputs."""
    rng = np.random.default_rng(seed)
    n, K, T = 4, 4, 4
    a = rng.integers(0, n + 1, (tasks, n))
    b = a.copy()
    j = rng.integers(0, n, tasks)
    b[np.arange(tasks), j] = (b[np.arange(tasks), j] + rng.integers(1, n + 1, tasks)) % (n + 1)
    x = np.stack([[rng.permutation(n) + 1 for _ in range(T)] for _ in range(tasks)])
    q = np.stack([rng.permutation(n) + 1 for _ in range(tasks)])
    ok = []
    for f in (a, b):
        y = core.apply_map(f[:, None, :], x)
        with torch.no_grad():
            prob = torch.softmax(model(*tensors(x, y, np.ones_like(y, bool), 0.0)), -1).numpy()
        pred = np.stack([core.predictive(prob[i], q[i], K).argmax(1) for i in range(tasks)])
        ok.append((pred == core.apply_map(f, q)).all(1))
    return stats.ci(ok[0] & ok[1])


def proposal_and_banks(model, seed, tasks=300):
    """n=8: sparse prior bank (U3) against learned proposal plus exact check (U5)."""
    rng = np.random.default_rng(seed)
    n, K, T, M = 8, 3, 3, 256
    a, x, y, m = sample(rng, tasks, n, T, K, 0.0, reveal=1.0)
    q = rng.integers(0, K + 1, (tasks, n))
    with torch.no_grad():
        prob = torch.softmax(model(*tensors(x, y, m, 0.0)), -1).numpy().astype(np.float64)
    out = {k: [] for k in ("U3_any_survivor", "U3_truth_answer_covered", "U5_any_survivor", "U5_truth_answer_covered", "U5_yield")}
    for i in range(tasks):
        truth = core.apply_map(a[i], q[i])
        for name, source in (("U3", None), ("U5", prob[i])):
            if source is None:
                bank = rng.integers(0, n + 1, (M, n))
            else:
                cum = (source / source.sum(1, keepdims=True)).cumsum(1)
                bank = np.minimum((rng.random((M, n))[:, :, None] > cum[None]).sum(2), n)
            keep = np.ones(M, bool)
            for t in range(T):
                keep &= (core.apply_map(bank, x[i, t]) == y[i, t]).all(1)
            out[f"{name}_any_survivor"].append(bool(keep.any()))
            out[f"{name}_truth_answer_covered"].append(bool(keep.any() and (core.apply_map(bank[keep], q[i]) == truth).all(1).any()))
            if name == "U5":
                out["U5_yield"].append(float(keep.mean()))
    return {k: float(np.mean(v)) for k, v in out.items()}


def inadequacy_confidence(model, seed, tasks=500):
    """Value-modifying evidence: the softmax cannot say that no hypothesis fits."""
    rng = np.random.default_rng(seed)
    n, K, T = 3, 3, 4
    x = rng.integers(0, K + 1, (tasks, T, n))
    y = np.array([0, 2, 3, 1])[x]
    with torch.no_grad():
        prob = torch.softmax(model(*tensors(x, y, np.ones_like(y, bool), 0.0)), -1).numpy()
    rejected = [bool((exact_marginals(x[i], y[i], np.ones((T, n), bool), n, K, 0.0).sum(1) == 0).any()) for i in range(tasks)]
    return {"exact_rejection_rate": float(np.mean(rejected)), "model_mean_top_probability": float(prob.max(-1).mean()),
            "model_coordinates_above_0.95": float((prob.max(-1) > 0.95).mean())}


def main():
    core.CKPT.mkdir(parents=True, exist_ok=True)
    result, raw = {}, []
    for variant in VARIANTS:
        for seed in SEEDS:
            model, fit_s = train(variant, seed)
            torch.save(model.state_dict(), core.CKPT / f"scorer_{variant}_s{seed}.pt")
            # tau is chosen on dev (population seed 2000), never on evaluation seeds
            dev = {}
            for tau in (0.01, 0.02, 0.05, 0.1):
                rows = [r for n in (3, 4) for T in (1, 2, 4) for r in evaluate(model, n, T, 3, 0.0, 2000 + 10 * n + T, 150, tau)]
                dev[tau] = np.mean([r["exact_state"] == r["model_state"] for r in rows])
            tau = max(dev, key=dev.get)
            cells, train_rows = {}, []
            for n in (3, 4, 2, 5, 8, 12):
                for eps in (0.0, 0.1):
                    for T in (0, 1, 2, 4, 8):
                        split = 3000 if n in (3, 4) else 4000
                        rows = evaluate(model, n, T, 3, eps, split + 100 * n + 10 * T + int(eps * 10), 1000 if n in (3, 4) else 400, tau)
                        for r in rows:
                            raw.append({"variant": variant, "seed": seed, **r})
                        if n in (3, 4):
                            train_rows += rows
                        cell = {"model_query_accuracy": float(np.mean([r["model_correct"] for r in rows])),
                                "exact_query_accuracy": float(np.mean([r["exact_correct"] for r in rows])),
                                "mean_tv": float(np.mean([r["tv"] for r in rows])), "ece": ece_of(rows)}
                        if eps == 0:
                            cell["state_agreement"] = float(np.mean([r["exact_state"] == r["model_state"] for r in rows]))
                        cells[f"n={n}/eps={eps}/T={T}"] = cell
            exact_rows = [r for r in train_rows if "exact_state" in r]
            per_arity = {}
            for n in (2, 3, 4, 5, 8, 12):
                sel = [c for k, c in cells.items() if k.startswith(f"n={n}/")]
                per_arity[n] = float(np.mean([c["model_query_accuracy"] for c in sel]) / np.mean([c["exact_query_accuracy"] for c in sel]))
            res = {"fit_seconds": round(fit_s, 1), "parameters": sum(p.numel() for p in model.parameters()), "tau_from_dev": tau,
                   "G3_state_agreement_train_arity": stats.ci([r["exact_state"] == r["model_state"] for r in exact_rows]),
                   "G3_ece_train_arity": ece_of(train_rows),
                   "G4_pair_both_correct": correspondence(model, 3000 + seed),
                   "G6_accuracy_ratio_by_arity": per_arity,
                   "G6_equivariance_max_logit_gap": max(equivariance_gap(model, n, 5) for n in (3, 5, 8, 12)),
                   "U3_U5_n8": proposal_and_banks(model, 4000 + seed),
                   "inadequacy": inadequacy_confidence(model, 4100 + seed), "cells": cells}
            result[f"{variant}/s{seed}"] = res
            print(variant, seed, "fit", res["fit_seconds"], "tau", tau, "G3", round(res["G3_state_agreement_train_arity"]["estimate"], 3),
                  "ece", round(res["G3_ece_train_arity"], 3), "G4", round(res["G4_pair_both_correct"]["estimate"], 3),
                  "G6", {k: round(v, 3) for k, v in per_arity.items()}, "equiv", f"{res['G6_equivariance_max_logit_gap']:.1e}", flush=True)
            print("   ", res["U3_U5_n8"], res["inadequacy"], flush=True)
    core.save_json("a_learned_summary.json", result)
    core.save_raw("a_learned_rows.jsonl", raw)


if __name__ == "__main__":
    main()
