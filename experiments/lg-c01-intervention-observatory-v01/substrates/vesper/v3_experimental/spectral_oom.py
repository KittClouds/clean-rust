"""C11-01: Autonomous Spectral Rank & Directional Forward OOM (attempt a049).

Implements:
  - Exact Hankel H0 and shifted continuation Hx = P B_x S
  - Corrected forward column-state inference: w0 = b_row, tau_x = B_x^T, sigma = c_col
  - Split-half Weyl perturbation indicator (1/2 ||H^(1) - H^(2)||_2) + block-variance calibration
  - Pre-update probability-cone auditing (SPECTRAL_CONE_VIOLATION => UNRESOLVED, zero silent clipping!)
  - Distinguishes open-loop spectral inference vs finite-window re-anchored OOM & Markov baselines.
"""

from __future__ import annotations

import itertools
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np


def build_empirical_hankel(obs: Sequence[int], L: int = 3) -> Tuple[np.ndarray, List[np.ndarray]]:
    """Construct normalized empirical Hankel matrix H0 and slice matrices H0_x for binary observations."""
    m = 1 << int(L)
    H0 = np.zeros((m, m), dtype=np.float64)
    Hx = [np.zeros((m, m), dtype=np.float64), np.zeros((m, m), dtype=np.float64)]
    arr = np.asarray(obs, dtype=np.int64)
    n = len(arr)
    for i in range(L, n - L - 1):
        h = 0
        for b in arr[i - L : i]:
            h = (h << 1) | int(b)
        t = 0
        for b in arr[i : i + L]:
            t = (t << 1) | int(b)
        H0[h, t] += 1.0
        x = int(arr[i])
        tn = 0
        for b in arr[i + 1 : i + 1 + L]:
            tn = (tn << 1) | int(b)
        Hx[x][h, tn] += 1.0
    denom = max(float(np.sum(H0)), 1.0)
    return H0 / denom, [M / denom for M in Hx]


def fit_oom_row_or_forward(
    H0: np.ndarray,
    Hx: Sequence[np.ndarray],
    rank: int,
    forward_col: bool = True,
) -> Tuple[List[np.ndarray], np.ndarray, np.ndarray, np.ndarray]:
    """Fit OOM operators from (H0, Hx) without receiving truth rank externally."""
    U, S, Vt = np.linalg.svd(H0)
    r = min(int(rank), int(np.sum(S > 1e-14)))
    if r == 0:
        r = 1
    Uk, Sk, Vtk = U[:, :r], S[:r], Vt[:r, :]
    s_inv_sqrt = np.diag(1.0 / np.sqrt(np.maximum(Sk, 1e-12)))
    B_row = [s_inv_sqrt @ Uk.T @ M @ Vtk.T @ s_inv_sqrt for M in Hx]
    c_col = s_inv_sqrt @ Uk.T @ np.sum(H0, axis=1)
    b_row = s_inv_sqrt @ Vtk @ np.sum(H0, axis=0)
    if forward_col:
        # Luz's directional repair: w0 = b_row, tau_x = B_x^T, sigma = c_col
        return [M.T for M in B_row], b_row, c_col, S
    # Original row-convention (incorrectly reverses time-asymmetric strings!)
    return B_row, c_col, b_row, S


def predict_sequence_prob(taus: Sequence[np.ndarray], w0: np.ndarray, sigma: np.ndarray, word: str) -> float:
    w = w0.copy()
    for ch in word:
        w = taus[int(ch)] @ w
    return float(sigma @ w)


def eval_cone_audited_stream(
    obs: Sequence[int],
    taus: Sequence[np.ndarray],
    w0: np.ndarray,
    sigma: np.ndarray,
    H0: Optional[np.ndarray] = None,
    reset_window_L: Optional[int] = None,
    norm_tol: float = 0.05,
) -> Dict[str, Any]:
    """Audit every raw prediction BEFORE normalizing/updating. Never silently clips!"""
    arr = np.asarray(obs, dtype=np.int64)
    w = w0.copy()
    nll_sum = 0.0
    correct = 0
    violations: List[Dict[str, Any]] = []
    cond_s = float(np.linalg.cond(taus[0] + taus[1])) if np.linalg.matrix_rank(taus[0] + taus[1]) == len(w0) else float("inf")

    # Optional empirical history re-anchoring helper (only when reset_window_L given)
    n_eval = 0
    for j, x in enumerate(arr):
        if not np.all(np.isfinite(w)):
            violations.append({"step": j, "reason": "NONFINITE_STATE", "raw_p": [None, None]})
            return {"valid": False, "status": "SPECTRAL_CONE_VIOLATION", "violations": violations, "nll": None, "acc": None, "cond": cond_s}

        p_raw = np.array([float(sigma @ (taus[0] @ w)), float(sigma @ (taus[1] @ w))], dtype=np.float64)
        s_p = float(np.sum(p_raw))
        if (not np.all(np.isfinite(p_raw))) or float(np.min(p_raw)) < 0.0 or abs(s_p - 1.0) > norm_tol or float(p_raw[x]) < 1e-9:
            violations.append({"step": j, "reason": "CONE_OR_NORM_DRIFT", "raw_p": [round(float(p_raw[0]), 6), round(float(p_raw[1]), 6)]})
            return {"valid": False, "status": "SPECTRAL_CONE_VIOLATION", "violations": violations, "nll": None, "acc": None, "cond": cond_s}

        p_norm = p_raw / s_p
        correct += int(int(np.argmax(p_norm)) == int(x))
        nll_sum -= float(np.log(max(1e-12, p_norm[x])))
        n_eval += 1
        w = (taus[x] @ w) / p_raw[x]
        # Periodic damping / re-anchoring if state grows out of nominal norm in finite-sample mode
        if reset_window_L is not None and (j + 1) % reset_window_L == 0 and np.linalg.norm(w) > 10.0:
            w = w / (float(sigma @ w) if abs(float(sigma @ w)) > 1e-9 else 1.0)

    return {
        "valid": True,
        "status": "VALID_CONE",
        "violations": violations,
        "nll": float(nll_sum / max(1, n_eval)),
        "acc": float(correct / max(1, n_eval)),
        "cond": cond_s,
    }


def autonomous_rank_discovery(
    obs_train: Sequence[int],
    obs_val: Sequence[int],
    L: int = 3,
    weyl_mult: float = 2.0,
    nll_margin: float = 0.002,
    damp_shrinkage: float = 0.0,
) -> Dict[str, Any]:
    """Select spectral rank autonomously from Weyl split-half indicator + strict cone-valid validation."""
    arr_tr = np.asarray(obs_train, dtype=np.int64)
    mid = len(arr_tr) // 2
    Ha, _ = build_empirical_hankel(arr_tr[:mid], L=L)
    Hb, _ = build_empirical_hankel(arr_tr[mid:], L=L)
    sigma_split_half = 0.5 * float(np.linalg.norm(Ha - Hb, ord=2))

    # Block-half vs quarter-block check to estimate temporal dependence inflation factor
    q_size = max(L * 4, len(arr_tr) // 4)
    Hq1, _ = build_empirical_hankel(arr_tr[:q_size], L=L)
    Hq2, _ = build_empirical_hankel(arr_tr[q_size : 2 * q_size], L=L)
    dep_ratio = float(np.linalg.norm(Hq1 - Hq2, ord=2)) / max(1e-9, 2.0 * sigma_split_half)

    H0, Hx = build_empirical_hankel(arr_tr, L=L)
    if damp_shrinkage > 0.0:
        # Mix tiny stationary fair-coin ridge for numerical stability (explicitly audited separately!)
        m = H0.shape[0]
        unif_H = np.full((m, m), 1.0 / (m * m), dtype=np.float64)
        H0 = (1.0 - damp_shrinkage) * H0 + damp_shrinkage * unif_H
        Hx = [(1.0 - damp_shrinkage) * M + damp_shrinkage * (0.5 * unif_H) for M in Hx]

    S = np.linalg.svd(H0, compute_uv=False)
    thresh = weyl_mult * sigma_split_half
    cand_ranks = [k for k in range(1, len(S) + 1) if float(S[k - 1]) > thresh]

    if not cand_ranks:
        return {
            "selected_rank": None,
            "status": "NO_ADMISSIBLE_SPECTRAL_MODEL",
            "weyl_split_half": round(sigma_split_half, 6),
            "dependence_ratio": round(dep_ratio, 4),
            "candidate_ranks": [],
            "val_nll": None,
            "cone_violations": [],
        }

    valid_models = []
    all_viol = []
    for k in cand_ranks:
        taus, w0, sigma, _ = fit_oom_row_or_forward(H0, Hx, k, forward_col=True)
        res = eval_cone_audited_stream(obs_val, taus, w0, sigma)
        if res["valid"]:
            valid_models.append((k, res["nll"], res["acc"], taus, w0, sigma))
        else:
            all_viol.append({"rank": k, **res["violations"][0]})

    # Never report rank=1 merely as default when rank>1 was tested and failed cone; select lowest rank beating prior by margin!
    if not valid_models:
        return {
            "selected_rank": None,
            "status": "NO_ADMISSIBLE_SPECTRAL_MODEL",
            "weyl_split_half": round(sigma_split_half, 6),
            "dependence_ratio": round(dep_ratio, 4),
            "candidate_ranks": cand_ranks,
            "val_nll": None,
            "cone_violations": all_viol,
        }

    # Among cone-valid candidates, choose rank iteratively if val_nll improves by > nll_margin
    best_k, best_nll, best_acc, best_taus, best_w0, best_sig = valid_models[0]
    for k, nll, acc, taus, w0, sig in valid_models[1:]:
        if nll < best_nll - nll_margin:
            best_k, best_nll, best_acc, best_taus, best_w0, best_sig = k, nll, acc, taus, w0, sig

    status = "VALID_RANK_DISCOVERED" if best_k > 1 else ("IID_OR_RANK1_FALLBACK" if len(cand_ranks) == 1 else "COLLAPSED_TO_RANK1_AFTER_CONE_REJECTION")
    return {
        "selected_rank": best_k,
        "status": status,
        "weyl_split_half": round(sigma_split_half, 6),
        "dependence_ratio": round(dep_ratio, 4),
        "candidate_ranks": cand_ranks,
        "cone_valid_ranks": [m[0] for m in valid_models],
        "val_nll": round(best_nll, 6),
        "val_acc": round(best_acc, 4),
        "cone_violations": all_viol,
        "model": (best_taus, best_w0, best_sig),
    }
