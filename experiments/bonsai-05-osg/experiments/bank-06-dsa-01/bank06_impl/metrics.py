"""Exact statistical evaluation engine: NLL, Delta_Bayes, GapRec, Trinomial McNemar, Wilson, TOST, Holm."""
from __future__ import annotations

import math
from typing import Iterable

import numpy as np


def multiclass_nll(probs: np.ndarray, targets: np.ndarray, eps: float = 1e-12) -> np.ndarray:
    p = np.clip(probs, eps, 1.0)
    return -(targets * np.log(p)).sum(axis=-1)


def multiclass_brier(probs: np.ndarray, targets: np.ndarray) -> np.ndarray:
    return ((probs - targets) ** 2).sum(axis=-1)


def binary_ece(probs_1d: np.ndarray, labels_1d: np.ndarray, n_bins: int = 10) -> float:
    bins = np.linspace(0.0, 1.0, n_bins + 1)
    ece = 0.0
    n = len(probs_1d)
    if n == 0:
        return 0.0
    for i in range(n_bins):
        lo, hi = bins[i], bins[i + 1]
        mask = (probs_1d >= lo) & (probs_1d <= hi if i == n_bins - 1 else probs_1d < hi)
        if np.any(mask):
            ece += (np.sum(mask) / n) * abs(float(np.mean(probs_1d[mask])) - float(np.mean(labels_1d[mask])))
    return float(ece)


def spearman_corr(x: np.ndarray, y: np.ndarray) -> float:
    if len(x) < 3 or np.std(x) < 1e-12 or np.std(y) < 1e-12:
        return 0.0
    rx = np.argsort(np.argsort(x)).astype(np.float64)
    ry = np.argsort(np.argsort(y)).astype(np.float64)
    rx -= rx.mean()
    ry -= ry.mean()
    denom = float(np.sqrt((rx ** 2).sum() * (ry ** 2).sum()))
    return float((rx * ry).sum() / denom) if denom > 1e-12 else 0.0


def wilson_ci_95(k: int, n: int) -> tuple[float, float]:
    if n <= 0:
        return (0.0, 1.0)
    z = 1.959963984540054
    p = k / n
    denom = 1.0 + z * z / n
    center = (p + z * z / (2 * n)) / denom
    half = z * math.sqrt((p * (1 - p) + z * z / (4 * n)) / n) / denom
    return (max(0.0, center - half), min(1.0, center + half))


def exact_mcnemar_one_sided_p(n10: int, n01: int) -> float:
    m = n10 + n01
    if m == 0:
        return 1.0
    return float(sum(math.comb(m, k) * (0.5 ** m) for k in range(n10, m + 1)))


def balanced_tie_auc(scores: np.ndarray, labels: np.ndarray) -> float:
    """Mann-Whitney AUC with exact average-rank tie handling (identical predictions => AUC = 0.5000)."""
    pos = scores[labels == 1]
    neg = scores[labels == 0]
    if len(pos) == 0 or len(neg) == 0:
        return 0.5
    wins = 0.0
    ties = 0.0
    # Vectorized exact O(n_pos * n_neg)
    diff = pos[:, None] - neg[None, :]
    wins = float(np.sum(diff > 1e-15))
    ties = float(np.sum(np.abs(diff) <= 1e-15))
    return (wins + 0.5 * ties) / float(len(pos) * len(neg))


def cluster_bootstrap_ci(
    cluster_ids: list[str],
    values: np.ndarray,
    stat_fn=np.mean,
    B: int = 2000,
    seed: int = 12345,
    alpha_two_sided: float = 0.10,
) -> tuple[float, float, float]:
    """Cluster-resampled bootstrap interval returning `(point_est, lo, hi)`."""
    unique_c = sorted(set(cluster_ids))
    c_to_idx: dict[str, list[int]] = {c: [] for c in unique_c}
    for i, c in enumerate(cluster_ids):
        c_to_idx[c].append(i)
    grouped = [np.array(values[c_to_idx[c]]) for c in unique_c]
    point = float(stat_fn(values))
    rng = np.random.default_rng(seed)
    n_c = len(unique_c)
    boot = np.empty(B, dtype=np.float64)
    for b in range(B):
        draw_idx = rng.integers(0, n_c, size=n_c)
        sample = np.concatenate([grouped[j] for j in draw_idx])
        boot[b] = float(stat_fn(sample))
    lo = float(np.quantile(boot, alpha_two_sided / 2.0))
    hi = float(np.quantile(boot, 1.0 - alpha_two_sided / 2.0))
    return point, lo, hi


def holm_bonferroni_adjust(pvals: list[float]) -> list[float]:
    m = len(pvals)
    indexed = sorted(enumerate(pvals), key=lambda t: t[1])
    adjusted = [0.0] * m
    running_max = 0.0
    for rank, (orig_idx, p) in enumerate(indexed):
        val = min(1.0, p * (m - rank))
        running_max = max(running_max, val)
        adjusted[orig_idx] = running_max
    return adjusted


def counterfactual_identifiable_concordance(
    true_fc: np.ndarray,
    true_vc: np.ndarray,
    true_u: np.ndarray,
    pred_fc: np.ndarray,
    pred_u: np.ndarray,
    group_fork_ids: list[str],
    tie_margin: float = 0.030,
    u_margin: float = 0.050,
) -> dict[str, float]:
    """Evaluate pairwise action-ranking concordance strictly on identifiable pairs (|delta| > eta_rank)."""
    by_fork: dict[str, list[int]] = {}
    for idx, fid in enumerate(group_fork_ids):
        by_fork.setdefault(fid, []).append(idx)

    total_ident = 0
    correct = 0
    total_pairs = 0
    for idxs in by_fork.values():
        m = len(idxs)
        for i in range(m):
            for j in range(i + 1, m):
                a, b = idxs[i], idxs[j]
                total_pairs += 1
                df = abs(float(true_fc[a] - true_fc[b]))
                dv = abs(float(true_vc[a] - true_vc[b]))
                du = float(true_u[a] - true_u[b])
                if df > tie_margin or dv > tie_margin or abs(du) > u_margin:
                    total_ident += 1
                    pdu = float(pred_u[a] - pred_u[b])
                    if (du > 0 and pdu > 0) or (du < 0 and pdu < 0):
                        correct += 1
    acc = (correct / total_ident) if total_ident > 0 else 1.0
    return {
        "identifiable_pairs": total_ident,
        "total_pairs": total_pairs,
        "concordant": correct,
        "concordance_accuracy": round(acc, 6),
    }
