"""Exact statistical evaluation engine (v1.3): average-rank tie Spearman (`DEFECT-01`), pinball/coverage (`DEFECT-02`), Wilson, McNemar, TOST, Holm."""
from __future__ import annotations

import math
from typing import Any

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


def average_ranks(arr: np.ndarray, tie_tol: float = 1e-12) -> np.ndarray:
    """Compute exact 0-based average mid-ranks for ties within `tie_tol`."""
    a = np.asarray(arr, dtype=np.float64)
    n = len(a)
    order = np.argsort(a, kind="mergesort")
    sorted_a = a[order]
    ranks = np.empty(n, dtype=np.float64)
    i = 0
    while i < n:
        j = i + 1
        while j < n and abs(sorted_a[j] - sorted_a[i]) <= tie_tol:
            j += 1
        avg_r = 0.5 * (i + j - 1)
        for k in range(i, j):
            ranks[order[k]] = avg_r
        i = j
    return ranks


def spearman_corr(x: np.ndarray, y: np.ndarray, tie_tol: float = 1e-12) -> float | None:
    """
    Exact average-rank tie-corrected Spearman rank correlation (`DEFECT-01` fix).
    Returns `None` (`UNDEFINED_CONSTANT`) when `len < 3` or either vector is constant (`std < 1e-12`).
    """
    x_a = np.asarray(x, dtype=np.float64)
    y_a = np.asarray(y, dtype=np.float64)
    if len(x_a) < 3 or len(x_a) != len(y_a):
        return None
    if float(np.std(x_a)) < 1e-12 or float(np.std(y_a)) < 1e-12:
        return None
    rx = average_ranks(x_a, tie_tol=tie_tol)
    ry = average_ranks(y_a, tie_tol=tie_tol)
    rx -= rx.mean()
    ry -= ry.mean()
    denom = float(np.sqrt((rx ** 2).sum() * (ry ** 2).sum()))
    if denom <= 1e-15:
        return None
    return float((rx * ry).sum() / denom)


def spearman_corr_naive_reference(x: np.ndarray, y: np.ndarray, tie_tol: float = 1e-12) -> float | None:
    """Independent O(N^2) mid-rank reference implementation for unit-test parity verification."""
    x_a = np.asarray(x, dtype=np.float64)
    y_a = np.asarray(y, dtype=np.float64)
    n = len(x_a)
    if n < 3 or n != len(y_a):
        return None
    if float(np.std(x_a)) < 1e-12 or float(np.std(y_a)) < 1e-12:
        return None

    def naive_ranks(v: np.ndarray) -> np.ndarray:
        r = np.empty(n, dtype=np.float64)
        for i in range(n):
            less = 0
            eq = 0
            vi = v[i]
            for j in range(n):
                if abs(v[j] - vi) <= tie_tol:
                    eq += 1
                elif v[j] < vi:
                    less += 1
            r[i] = less + 0.5 * (eq - 1)
        return r

    rx = naive_ranks(x_a)
    ry = naive_ranks(y_a)
    rx -= rx.mean()
    ry -= ry.mean()
    denom = float(np.sqrt((rx ** 2).sum() * (ry ** 2).sum()))
    return float((rx * ry).sum() / denom) if denom > 1e-15 else None


def spearman_corr_v1_2_legacy(x: np.ndarray, y: np.ndarray) -> float:
    """Legacy buggy double-argsort Spearman preserved STRICTLY for historical v1.2 comparison tables."""
    if len(x) < 3 or np.std(x) < 1e-12 or np.std(y) < 1e-12:
        return 0.0
    rx = np.argsort(np.argsort(x)).astype(np.float64)
    ry = np.argsort(np.argsort(y)).astype(np.float64)
    rx -= rx.mean()
    ry -= ry.mean()
    denom = float(np.sqrt((rx ** 2).sum() * (ry ** 2).sum()))
    return float((rx * ry).sum() / denom) if denom > 1e-12 else 0.0


def pinball_loss_expected(
    q_pred: np.ndarray,
    dh_vals: np.ndarray,
    dh_probs: np.ndarray,
    taus: tuple[float, float, float] = (0.05, 0.50, 0.95),
) -> np.ndarray:
    """Per-row mean exact expected pinball loss across `taus` over discrete `(dh_vals, dh_probs)`."""
    q = np.asarray(q_pred, dtype=np.float64)      # [N, 3]
    v = np.asarray(dh_vals, dtype=np.float64)     # [N, K]
    p = np.asarray(dh_probs, dtype=np.float64)    # [N, K]
    total = np.zeros(q.shape[0], dtype=np.float64)
    for j, tau in enumerate(taus):
        err = v - q[:, j : j + 1]                 # [N, K]
        rho = np.where(err >= 0.0, tau * err, (tau - 1.0) * err)
        total += np.sum(p * rho, axis=-1)
    return total / float(len(taus))


def pinball_loss_realized(
    q_pred: np.ndarray,
    y_real: np.ndarray,
    taus: tuple[float, float, float] = (0.05, 0.50, 0.95),
) -> np.ndarray:
    q = np.asarray(q_pred, dtype=np.float64)
    y = np.asarray(y_real, dtype=np.float64)[:, None]
    total = np.zeros(q.shape[0], dtype=np.float64)
    for j, tau in enumerate(taus):
        err = y[:, 0] - q[:, j]
        rho = np.where(err >= 0.0, tau * err, (tau - 1.0) * err)
        total += rho
    return total / float(len(taus))


def interval_coverage_and_width(
    q_pred: np.ndarray,
    dh_vals: np.ndarray,
    dh_probs: np.ndarray,
    y_real: np.ndarray,
    tol: float = 1e-6,
) -> dict[str, Any]:
    """Compute crossing violations, analytical & realized coverage, and interval widths."""
    q = np.asarray(q_pred, dtype=np.float64)
    v = np.asarray(dh_vals, dtype=np.float64)
    p = np.asarray(dh_probs, dtype=np.float64)
    y = np.asarray(y_real, dtype=np.float64)
    if len(q) == 0:
        return {
            "n_rows": 0,
            "crossing_count": 0,
            "analytical_coverage": None,
            "realized_coverage": None,
            "mean_width": None,
            "median_width": None,
        }
    q05, q50, q95 = q[:, 0], q[:, 1], q[:, 2]
    crossings = int(np.sum((q05 > q50 + 1e-7) | (q50 > q95 + 1e-7)))
    widths = q95 - q05
    in_real = (y >= q05 - tol) & (y <= q95 + tol)
    in_atoms = (v >= q05[:, None] - tol) & (v <= q95[:, None] + tol)
    ana_cov = np.sum(p * in_atoms.astype(np.float64), axis=-1)
    return {
        "n_rows": int(len(q)),
        "crossing_count": crossings,
        "analytical_coverage": round(float(np.mean(ana_cov)), 6),
        "realized_coverage": round(float(np.mean(in_real)), 6),
        "mean_width": round(float(np.mean(widths)), 6),
        "median_width": round(float(np.median(widths)), 6),
    }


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
    pos = scores[labels == 1]
    neg = scores[labels == 0]
    if len(pos) == 0 or len(neg) == 0:
        return 0.5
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


def paired_cluster_onesided_p(
    cluster_ids: list[str],
    diff_vec: np.ndarray,
    null_margin: float = 0.0,
    B: int = 5000,
    seed: int = 700,
) -> float:
    """Paired cluster sign-flip / centered bootstrap one-sided p-value for H1: mean(diff) > null_margin."""
    unique_c = sorted(set(cluster_ids))
    c_to_idx: dict[str, list[int]] = {c: [] for c in unique_c}
    for i, c in enumerate(cluster_ids):
        c_to_idx[c].append(i)
    c_means = np.array([float(np.mean(diff_vec[c_to_idx[c]])) for c in unique_c], dtype=np.float64)
    obs = float(np.mean(c_means)) - null_margin
    if len(c_means) == 0:
        return 1.0
    centered = c_means - float(np.mean(c_means))
    rng = np.random.default_rng(seed)
    n_c = len(centered)
    signs = rng.choice([-1.0, 1.0], size=(B, n_c))
    boot_means = np.mean(signs * centered[None, :], axis=1)
    p = (1.0 + float(np.sum(boot_means >= obs))) / float(B + 1)
    return float(min(1.0, p))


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
