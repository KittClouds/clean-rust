#!/usr/bin/env python3
"""Track 1 — Append-Only 8-Point BANK-07-P0 Verification Addendum.

Reads D:\\kammi-preservation\\ctg-01-bank-07-p0-v01\\ctg-01-canonical-table-v01.json
strictly read-only and writes an append-only verification addendum closing all
eight joint Scientist-1 + Scientist-2 audit requirements, without modifying
bank-07-p0-atlas-results-v01.json or touching any sealed confirmatory partition.
"""
from __future__ import annotations

import json
import math
import sys
import time
import urllib.request
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

THIS_DIR = Path(__file__).resolve().parent
if str(THIS_DIR) not in sys.path:
    sys.path.insert(0, str(THIS_DIR))

import run_bank07_p0_track2_atlas_v01 as p0  # noqa: E402

ADDENDUM_OUT_PATH = p0.OUT_DIR / "bank-07-p0-verification-addendum-v01.json"
RECEIPT_V02_PATH = p0.OUT_DIR / "v3-registration-receipt-v02.json"
KAMMI_V3_HEALTH_URL = "http://127.0.0.1:4193/health"

# Reduce small-matrix Windows threadpool overhead while preserving determinism.
torch.set_num_threads(1)


def rankdata_avg(x: np.ndarray) -> np.ndarray:
    return p0._rankdata_avg(np.asarray(x, dtype=np.float64))


def partial_spearman_corr(x: np.ndarray, y: np.ndarray, z: np.ndarray) -> float:
    """Rank-based partial Spearman correlation between x and y controlling for z."""
    x = np.asarray(x, dtype=np.float64)
    y = np.asarray(y, dtype=np.float64)
    z = np.asarray(z, dtype=np.float64)
    if len(x) < 5 or np.std(x) < 1e-12 or np.std(y) < 1e-12:
        return 0.0
    if np.std(z) < 1e-12:
        return p0.spearman_corr(x, y)
    rx = rankdata_avg(x)
    ry = rankdata_avg(y)
    rz = rankdata_avg(z)
    rx -= np.mean(rx)
    ry -= np.mean(ry)
    rz -= np.mean(rz)
    denom_z = float(np.dot(rz, rz))
    if denom_z < 1e-12:
        return p0.spearman_corr(x, y)
    res_x = rx - (float(np.dot(rx, rz)) / denom_z) * rz
    res_y = ry - (float(np.dot(ry, rz)) / denom_z) * rz
    return p0.pearson_corr(res_x, res_y)


def build_filtered_design_matrices(
    rows: list[dict],
    tr_idx: np.ndarray,
    te_idx: np.ndarray,
    allowed_cols: list[str],
    mode: str = "full",
) -> tuple[np.ndarray, np.ndarray, list[str]]:
    """Mode-aware train-fold design matrix:
    - 'full': standardized numeric + is_missing__* flags (matches P0)
    - 'missingness_only': strictly binary is_missing__* flags (Audit 6 comparator)
    - 'values_only': standardized numeric only, stripping is_missing__* flags
    """
    n_tr, n_te = len(tr_idx), len(te_idx)
    cols_tr, cols_te, col_names = [], [], []
    for c in allowed_cols:
        tr_raw = [rows[i]["features"][c] for i in tr_idx]
        te_raw = [rows[i]["features"][c] for i in te_idx]
        tr_miss = np.array([1.0 if v is None else 0.0 for v in tr_raw], dtype=np.float64)
        te_miss = np.array([1.0 if v is None else 0.0 for v in te_raw], dtype=np.float64)
        tr_obs = np.array([float(v) for v in tr_raw if v is not None], dtype=np.float64)

        if mode in ("full", "values_only") and len(tr_obs) > 0:
            med = float(np.median(tr_obs))
            tr_num = np.array([med if v is None else float(v) for v in tr_raw], dtype=np.float64)
            te_num = np.array([med if v is None else float(v) for v in te_raw], dtype=np.float64)
            std = float(np.std(tr_num))
            if std > 1e-8:
                mean = float(np.mean(tr_num))
                cols_tr.append(np.clip((tr_num - mean) / std, -8.0, 8.0))
                cols_te.append(np.clip((te_num - mean) / std, -8.0, 8.0))
                col_names.append(c)

        if mode in ("full", "missingness_only") and float(np.std(tr_miss)) > 1e-8:
            cols_tr.append(tr_miss)
            cols_te.append(te_miss)
            col_names.append(f"is_missing__{c}")

    if not cols_tr:
        return (
            np.zeros((n_tr, 1), dtype=np.float64),
            np.zeros((n_te, 1), dtype=np.float64),
            ["__const_zero__"],
        )
    return np.column_stack(cols_tr), np.column_stack(cols_te), col_names


def _fit_logreg_irls_single(X_tr: np.ndarray, y_tr: np.ndarray, X_te: np.ndarray, lam: float = 1.0) -> np.ndarray:
    """Fast exact L2-regularized logistic regression via damped Newton/IRLS (unregularized bias)."""
    n, d = X_tr.shape
    p0_rate = float(np.clip(np.mean(y_tr), 1e-4, 1.0 - 1e-4))
    if p0_rate <= 1e-4 or p0_rate >= 1.0 - 1e-4 or n < 8:
        return np.full(len(X_te), float(np.mean(y_tr)), dtype=np.float64)
    X1_tr = np.empty((n, d + 1), dtype=np.float64)
    X1_tr[:, :d] = X_tr
    X1_tr[:, d] = 1.0
    X1_te = np.empty((len(X_te), d + 1), dtype=np.float64)
    X1_te[:, :d] = X_te
    X1_te[:, d] = 1.0

    w = np.zeros(d + 1, dtype=np.float64)
    w[d] = math.log(p0_rate / (1.0 - p0_rate))
    reg_vec = np.empty(d + 1, dtype=np.float64)
    reg_vec[:d] = lam / max(1, n)
    reg_vec[d] = 0.0
    reg_diag = np.diag(reg_vec + 1e-8)

    for _ in range(12):
        logits = np.clip(X1_tr @ w, -20.0, 20.0)
        p = 1.0 / (1.0 + np.exp(-logits))
        grad = (X1_tr.T @ (p - y_tr)) / n + reg_vec * w
        wt = np.maximum(p * (1.0 - p), 1e-6) / n
        H = (X1_tr.T * wt) @ X1_tr + reg_diag
        try:
            step = np.linalg.solve(H, grad)
        except np.linalg.LinAlgError:
            break
        w -= step
        if float(np.max(np.abs(step))) < 1e-6:
            break
    return 1.0 / (1.0 + np.exp(-np.clip(X1_te @ w, -20.0, 20.0)))


def fit_predict_logreg_fast(X_tr: np.ndarray, y_tr: np.ndarray, X_te: np.ndarray) -> np.ndarray:
    n = len(y_tr)
    p0_rate = float(np.mean(y_tr))
    if p0_rate == 0.0 or p0_rate == 1.0 or n < 12:
        return np.full(len(X_te), p0_rate, dtype=np.float64)
    lams = (1e-2, 1e-1, 1.0, 10.0, 100.0)
    fold_ids = np.arange(n) % 3
    best_lam, best_bce = 1.0, 1e18
    for lam in lams:
        losses = []
        for f in range(3):
            va = fold_ids == f
            tr = ~va
            if np.std(y_tr[tr]) < 1e-8:
                continue
            pr = np.clip(_fit_logreg_irls_single(X_tr[tr], y_tr[tr], X_tr[va], lam), 1e-6, 1.0 - 1e-6)
            yv = y_tr[va]
            losses.append(float(-np.mean(yv * np.log(pr) + (1.0 - yv) * np.log(1.0 - pr))))
        if losses and float(np.mean(losses)) < best_bce:
            best_bce = float(np.mean(losses))
            best_lam = lam
    return _fit_logreg_irls_single(X_tr, y_tr, X_te, best_lam)


def fit_predict_mlp_ensemble_full(
    X_tr: np.ndarray,
    y_tr: np.ndarray,
    X_te: np.ndarray,
    task: str,
    seeds: tuple[int, ...] = (11, 22, 33, 44, 55),
    wd: float = 1e-2,
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Batched M-seed GELU-32 MLP ensemble via torch.bmm (equivalent independent init & AdamW updates)."""
    M = len(seeds)
    d = X_tr.shape[1]
    xt = torch.from_numpy(X_tr.astype(np.float32)).unsqueeze(0).expand(M, -1, -1)
    xe = torch.from_numpy(X_te.astype(np.float32)).unsqueeze(0).expand(M, -1, -1)
    yt = torch.from_numpy(y_tr.astype(np.float32)).view(1, -1, 1).expand(M, -1, -1)

    w1s, b1s, w2s, b2s = [], [], [], []
    for sd in seeds:
        torch.manual_seed(sd)
        l1 = nn.Linear(d, 32)
        l2 = nn.Linear(32, 1)
        w1s.append(l1.weight.detach().t())
        b1s.append(l1.bias.detach().unsqueeze(0))
        w2s.append(l2.weight.detach().t())
        b2s.append(l2.bias.detach().unsqueeze(0))

    W1 = nn.Parameter(torch.stack(w1s, dim=0))  # (M, d, 32)
    b1 = nn.Parameter(torch.stack(b1s, dim=0))  # (M, 1, 32)
    W2 = nn.Parameter(torch.stack(w2s, dim=0))  # (M, 32, 1)
    b2 = nn.Parameter(torch.stack(b2s, dim=0))  # (M, 1, 1)

    opt = torch.optim.AdamW([W1, b1, W2, b2], lr=2e-2, weight_decay=wd)
    for _ in range(90):
        opt.zero_grad(set_to_none=True)
        h = F.gelu(torch.bmm(xt, W1) + b1)
        out = torch.bmm(h, W2) + b2
        loss = (
            float(M) * F.binary_cross_entropy_with_logits(out, yt)
            if task == "binary"
            else float(M) * F.mse_loss(out, yt)
        )
        loss.backward()
        opt.step()

    with torch.no_grad():
        h_te = F.gelu(torch.bmm(xe, W1) + b1)
        o_te = (torch.bmm(h_te, W2) + b2).squeeze(2)
        if task == "binary":
            o_te = torch.sigmoid(o_te)
        arr = o_te.numpy().astype(np.float64)
    return np.mean(arr, axis=0), np.std(arr, axis=0), arr


def host_cluster_bootstrap_auroc(
    y_true: np.ndarray,
    y_score: np.ndarray,
    cluster_ids: list[str],
    n_boot: int = 1000,
    seed: int = 2026,
) -> list[float] | None:
    """Resamples unique recipient_host clusters with replacement (exact vectorized tie-aware Mann-Whitney AUROC) and returns 95% CI."""
    yt = np.asarray(y_true, dtype=np.int64)
    ys = np.asarray(y_score, dtype=np.float64)
    if len(np.unique(yt)) < 2:
        return None
    clusters = defaultdict(list)
    for idx, cid in enumerate(cluster_ids):
        clusters[cid].append(idx)
    c_keys = sorted(clusters.keys())
    n_c = len(c_keys)
    if n_c < 4:
        return None

    _, score_bins = np.unique(ys, return_inverse=True)
    k = int(np.max(score_bins)) + 1
    pos_c = np.zeros((n_c, k), dtype=np.float64)
    neg_c = np.zeros((n_c, k), dtype=np.float64)
    for ci, ck in enumerate(c_keys):
        idxs = np.array(clusters[ck], dtype=np.int64)
        p_m = yt[idxs] == 1
        if np.any(p_m):
            pos_c[ci] = np.bincount(score_bins[idxs[p_m]], minlength=k)
        if np.any(~p_m):
            neg_c[ci] = np.bincount(score_bins[idxs[~p_m]], minlength=k)

    # Exact equality sanity check against tie-aware p0.auroc_score on observed sample
    obs_p = pos_c.sum(axis=0)
    obs_n = neg_c.sum(axis=0)
    obs_auc = float(np.sum(obs_p * (np.cumsum(obs_n) - obs_n + 0.5 * obs_n)) / (obs_p.sum() * obs_n.sum()))
    ref_auc = p0.auroc_score(yt, ys)
    if ref_auc is not None:
        assert abs(obs_auc - ref_auc) < 1e-10, f"Bootstrap AUROC mismatch: {obs_auc} vs {ref_auc}"

    rng = np.random.default_rng(seed)
    draws = rng.integers(0, n_c, size=(n_boot, n_c))
    counts = np.zeros((n_boot, n_c), dtype=np.float64)
    for b in range(n_boot):
        counts[b] = np.bincount(draws[b], minlength=n_c)

    P = counts @ pos_c  # (B, K)
    N = counts @ neg_c  # (B, K)
    n_pos = P.sum(axis=1)
    n_neg = N.sum(axis=1)
    valid = (n_pos > 0) & (n_neg > 0)
    if int(np.sum(valid)) < 100:
        return None
    P = P[valid]
    N = N[valid]
    neg_below = np.cumsum(N, axis=1) - N
    aucs = np.sum(P * (neg_below + 0.5 * N), axis=1) / (n_pos[valid] * n_neg[valid])
    return [round(float(np.percentile(aucs, 2.5)), 4), round(float(np.percentile(aucs, 97.5)), 4)]


def summarize_binary_predictions(
    fold_names: list[str],
    y_true_parts: list[np.ndarray],
    y_pred_parts: list[np.ndarray],
    cluster_parts: list[list[str]],
    ep_std_parts: list[np.ndarray] | None = None,
) -> dict:
    yt_cat = np.concatenate(y_true_parts)
    yp_cat = np.clip(np.concatenate(y_pred_parts), 1e-7, 1.0 - 1e-7)
    clusters_cat = [c for part in cluster_parts for c in part]

    per_fold = {}
    valid_aucs = []
    for fn, yt_f, yp_f in zip(fold_names, y_true_parts, y_pred_parts):
        auc_f = p0.auroc_score(yt_f, yp_f)
        per_fold[fn] = {
            "n": int(len(yt_f)),
            "pos_rate": round(float(np.mean(yt_f)), 4),
            "auroc": round(auc_f, 4) if auc_f is not None else None,
        }
        if auc_f is not None:
            valid_aucs.append(auc_f)

    pooled_auc = p0.auroc_score(yt_cat, yp_cat)
    macro_auc = float(np.mean(valid_aucs)) if valid_aucs else None
    pr_auc = p0.pr_auc_score(yt_cat, yp_cat)
    brier = float(np.mean((yp_cat - yt_cat) ** 2))
    ece = p0.ece_binary(yt_cat, yp_cat)
    ci95 = host_cluster_bootstrap_auroc(yt_cat, yp_cat, clusters_cat, n_boot=1000, seed=2026)

    out = {
        "n": int(len(yt_cat)),
        "pos_rate": round(float(np.mean(yt_cat)), 4),
        "pooled_auroc": round(pooled_auc, 4) if pooled_auc is not None else None,
        "macro_auroc": round(macro_auc, 4) if macro_auc is not None else None,
        "valid_folds_count": len(valid_aucs),
        "ci95_host_cluster": ci95,
        "pr_auc": round(pr_auc, 4) if pr_auc is not None else None,
        "brier": round(brier, 5),
        "ece": round(ece, 5),
        "per_fold": per_fold,
    }
    if ep_std_parts is not None:
        std_cat = np.concatenate(ep_std_parts)
        abs_err = np.abs(yt_cat - yp_cat)
        aleat_sd = np.sqrt(np.clip(yp_cat * (1.0 - yp_cat), 0.0, 0.25))
        out["uncertainty"] = {
            "definition": "5-seed MLP ensemble across-seed std(p_m) vs binary residual |y - mean(p_m)|; strictly OOF",
            "spearman_abs_err_vs_ep_std": round(p0.spearman_corr(abs_err, std_cat), 4),
            "spearman_abs_err_vs_aleatoric_sd": round(p0.spearman_corr(abs_err, aleat_sd), 4),
            "partial_spearman_ep_std_ctrl_p1mp": round(partial_spearman_corr(abs_err, std_cat, aleat_sd), 4),
            "mean_ep_std": round(float(np.mean(std_cat)), 5),
        }
    return out


def summarize_reg_predictions(
    fold_names: list[str],
    y_true_parts: list[np.ndarray],
    y_pred_parts: list[np.ndarray],
    harm_gt_zero: bool = True,
    ep_std_parts: list[np.ndarray] | None = None,
    member_parts: list[np.ndarray] | None = None,
) -> dict:
    yt_cat = np.concatenate(y_true_parts)
    yp_cat = np.concatenate(y_pred_parts)
    res = p0.eval_regression(yt_cat, yp_cat, harm_gt_zero=harm_gt_zero)
    per_fold_sp = []
    for yt_f, yp_f in zip(y_true_parts, y_pred_parts):
        per_fold_sp.append(p0.spearman_corr(yt_f, yp_f))
    res["macro_spearman"] = round(float(np.mean(per_fold_sp)), 4) if per_fold_sp else None
    if ep_std_parts is not None and member_parts is not None:
        std_cat = np.concatenate(ep_std_parts)
        mem_cat = np.concatenate(member_parts, axis=1)  # (M, N)
        abs_err = np.abs(yt_cat - yp_cat)
        gauss_90_cov = float(np.mean(abs_err <= 1.6448536 * std_cat))
        minmax_cov = float(np.mean((yt_cat >= np.min(mem_cat, axis=0)) & (yt_cat <= np.max(mem_cat, axis=0))))
        res["uncertainty"] = {
            "definition": "5-seed MLP ensemble across-seed std(y_m) vs continuous |y - mean(y_m)|; strictly OOF",
            "spearman_abs_err_vs_ep_std": round(p0.spearman_corr(abs_err, std_cat), 4),
            "gaussian_90_pi_coverage": round(gauss_90_cov, 4),
            "ensemble_minmax_coverage": round(minmax_cov, 4),
            "mean_ep_std": round(float(np.mean(std_cat)), 5),
            "mean_gaussian_90_pi_width": round(float(2.0 * 1.6448536 * np.mean(std_cat)), 5),
            "mean_ensemble_minmax_width": round(float(np.mean(np.max(mem_cat, axis=0) - np.min(mem_cat, axis=0))), 5),
        }
    return res


def run_suite_with_mode(
    rows: list[dict],
    folds: list[tuple[str, np.ndarray, np.ndarray]],
    allowed_cols: list[str],
    target_key: str,
    task: str,
    mode: str = "full",
    harm_gt_zero: bool = True,
    include_operator_mean: bool = False,
    run_models: tuple[str, ...] = ("BaseRate", "RegularizedLinear", "ShallowGBDT", "ShallowMLPEnsemble"),
) -> dict:
    y_all = np.array([row["targets"][target_key] for row in rows], dtype=np.float64)
    fold_names = [f for f, _, _ in folds]
    y_true_parts, cluster_parts = [], []
    preds = defaultdict(list)
    ep_std_parts = []
    member_parts = []

    for _fn, tr_idx, te_idx in folds:
        X_tr, X_te, _ = build_filtered_design_matrices(rows, tr_idx, te_idx, allowed_cols, mode=mode)
        y_tr = y_all[tr_idx]
        y_te = y_all[te_idx]
        y_true_parts.append(y_te)
        cluster_parts.append([rows[i]["recipient_host"] for i in te_idx])

        if "BaseRate" in run_models:
            preds["BaseRate"].append(np.full(len(te_idx), float(np.mean(y_tr)), dtype=np.float64))

        if include_operator_mean and "OperatorMean" in run_models:
            arm_sum = defaultdict(list)
            for idx in tr_idx:
                arm_sum[rows[idx]["arm"]].append(y_all[idx])
            g_mean = float(np.mean(y_tr))
            arm_map = {a: float(np.mean(v)) for a, v in arm_sum.items()}
            preds["OperatorMean"].append(np.array([arm_map.get(rows[idx]["arm"], g_mean) for idx in te_idx], dtype=np.float64))

        if "RegularizedLinear" in run_models:
            if task == "binary":
                preds["RegularizedLinear"].append(fit_predict_logreg_fast(X_tr, y_tr, X_te))
            else:
                preds["RegularizedLinear"].append(p0.fit_predict_ridge(X_tr, y_tr, X_te))

        if "ShallowGBDT" in run_models:
            preds["ShallowGBDT"].append(p0.fit_predict_gbdt(X_tr, y_tr, X_te, task=task, n_trees=40, lr=0.1))

        if "ShallowMLPEnsemble" in run_models:
            m_mean, m_std, m_arr = fit_predict_mlp_ensemble_full(X_tr, y_tr, X_te, task=task)
            preds["ShallowMLPEnsemble"].append(m_mean)
            ep_std_parts.append(m_std)
            member_parts.append(m_arr)

    out = {}
    for mname, plist in preds.items():
        if task == "binary":
            out[mname] = summarize_binary_predictions(
                fold_names,
                y_true_parts,
                plist,
                cluster_parts,
                ep_std_parts if mname == "ShallowMLPEnsemble" else None,
            )
            if mname == "BaseRate":
                for fn, pf in out[mname]["per_fold"].items():
                    if pf["auroc"] is not None:
                        assert abs(pf["auroc"] - 0.5) < 1e-6, f"BaseRate fold {fn} auroc={pf['auroc']}"
        else:
            out[mname] = summarize_reg_predictions(
                fold_names,
                y_true_parts,
                plist,
                harm_gt_zero=harm_gt_zero,
                ep_std_parts=ep_std_parts if mname == "ShallowMLPEnsemble" else None,
                member_parts=member_parts if mname == "ShallowMLPEnsemble" else None,
            )
    return out


def fit_candidate_predictor(
    cand: tuple[str, dict],
    X_tr: np.ndarray,
    y_tr: np.ndarray,
    X_te: np.ndarray,
    inner_mlp_seeds: tuple[int, ...] = (11, 22, 33),
) -> np.ndarray:
    fam, hp = cand
    if np.std(y_tr) < 1e-8:
        return np.full(len(X_te), float(np.mean(y_tr)), dtype=np.float64)
    if fam == "LogReg":
        return _fit_logreg_irls_single(X_tr, y_tr, X_te, lam=hp["lam"])
    if fam == "GBDT":
        return p0.fit_predict_gbdt(X_tr, y_tr, X_te, task="binary", n_trees=hp["n_trees"], lr=hp["lr"])
    if fam == "MLP":
        mean_p, _, _ = fit_predict_mlp_ensemble_full(X_tr, y_tr, X_te, task="binary", seeds=inner_mlp_seeds, wd=hp["wd"])
        return mean_p
    raise ValueError(f"Unknown candidate family: {fam}")


def run_strict_nested_cv(
    rows: list[dict],
    outer_folds: list[tuple[str, np.ndarray, np.ndarray]],
    allowed_cols: list[str],
    target_key: str,
    inner_group_fn,
) -> dict:
    """Strictly nested dependency-grouped CV: preprocessing + hyperparameters + model family
    all selected inside inner group-disjoint folds of each outer training split."""
    y_all = np.array([row["targets"][target_key] for row in rows], dtype=np.float64)
    candidates = [
        ("LogReg", {"lam": 0.1}),
        ("LogReg", {"lam": 1.0}),
        ("LogReg", {"lam": 10.0}),
        ("GBDT", {"n_trees": 25, "lr": 0.1}),
        ("GBDT", {"n_trees": 40, "lr": 0.1}),
        ("MLP", {"wd": 1e-2}),
        ("MLP", {"wd": 1e-1}),
    ]
    fold_names = [f for f, _, _ in outer_folds]
    y_true_parts, pred_parts, cluster_parts = [], [], []
    chosen_per_fold = {}

    for fname, tr_idx, te_idx in outer_folds:
        inner_folds = p0.make_group_kfolds(rows, tr_idx, inner_group_fn, k=3)
        # Fallback if a grouping collapses to <2 non-empty folds
        non_empty = [f for f in inner_folds if len(f[1]) > 0 and len(f[2]) > 0]
        if len(non_empty) < 2:
            inner_folds = p0.make_group_kfolds(rows, tr_idx, lambda r: r["recipient_host"], k=3)

        best_score = -1e18
        best_cand = candidates[0]
        inner_scores = {}

        # Precompute inner design matrices ONCE per inner fold (no leakage!)
        inner_mats = []
        for _ifn, itr, ite in inner_folds:
            if len(itr) == 0 or len(ite) == 0:
                continue
            Xi_tr, Xi_te, _ = build_filtered_design_matrices(rows, itr, ite, allowed_cols, mode="full")
            inner_mats.append((Xi_tr, y_all[itr], Xi_te, y_all[ite]))

        for cand in candidates:
            fold_aucs = []
            fold_bces = []
            for Xi_tr, yi_tr, Xi_te, yi_te in inner_mats:
                pr = np.clip(fit_candidate_predictor(cand, Xi_tr, yi_tr, Xi_te, inner_mlp_seeds=(11, 22, 33)), 1e-6, 1.0 - 1e-6)
                auc = p0.auroc_score(yi_te, pr)
                if auc is not None:
                    fold_aucs.append(auc)
                bce = float(-np.mean(yi_te * np.log(pr) + (1.0 - yi_te) * np.log(1.0 - pr)))
                fold_bces.append(bce)
            score = float(np.mean(fold_aucs)) - 0.05 * float(np.mean(fold_bces)) if fold_aucs else -float(np.mean(fold_bces))
            label = f"{cand[0]}({cand[1]})"
            inner_scores[label] = round(score, 4)
            if score > best_score:
                best_score = score
                best_cand = cand

        Xo_tr, Xo_te, _ = build_filtered_design_matrices(rows, tr_idx, te_idx, allowed_cols, mode="full")
        pred_te = fit_candidate_predictor(best_cand, Xo_tr, y_all[tr_idx], Xo_te, inner_mlp_seeds=(11, 22, 33, 44, 55))
        y_true_parts.append(y_all[te_idx])
        pred_parts.append(pred_te)
        cluster_parts.append([rows[i]["recipient_host"] for i in te_idx])
        chosen_per_fold[fname] = {"selected": f"{best_cand[0]}({best_cand[1]})", "inner_score": round(best_score, 4)}

    summary = summarize_binary_predictions(fold_names, y_true_parts, pred_parts, cluster_parts)
    summary["selected_per_fold"] = chosen_per_fold
    return summary


def main() -> int:
    t0 = time.perf_counter()
    mem_start = p0.get_process_memory_mib()

    tbl = json.loads(p0.CANONICAL_TABLE_PATH.read_text(encoding="utf-8"))
    rows = tbl["rows"]
    feature_stages = tbl["feature_stages"]

    cols_stage_a = [c for c, st in feature_stages.items() if st == "PRE_COMPILE"]
    cols_stage_b = [c for c, st in feature_stages.items() if st in ("PRE_COMPILE", "POST_COMPILE_PRE_EVAL")]
    # Clean feature lists removing global z-scored pre_headroom_z for Audits 5 & 6
    cols_stage_a_no_z = [c for c in cols_stage_a if c != "pre_headroom_z"]
    cols_stage_b_no_z = [c for c in cols_stage_b if c != "pre_headroom_z"]

    jev_idx = np.array([i for i, r in enumerate(rows) if r["substrate"] == "JEV"], dtype=np.int64)
    lfm_all71_idx = np.array([i for i, r in enumerate(rows) if r["substrate"] == "LFM3"], dtype=np.int64)
    lfm48_arms = ("A4_from_MLP_Donor", "A4_from_Lin_Distill", "A6_NegSign_MLP_Donor", "A7_Zero_Identity")
    lfm48_idx = np.array([i for i in lfm_all71_idx if rows[i]["arm"] in lfm48_arms], dtype=np.int64)
    assert len(lfm_all71_idx) == 71, len(lfm_all71_idx)
    assert len(lfm48_idx) == 48, len(lfm48_idx)

    # -------------------------------------------------------------------------
    # AUDIT 1: LFM3 STANDALONE 48-EDGE FILTER (ZERO A8 / AGGREGATE CONTAMINATION)
    # -------------------------------------------------------------------------
    shared_stage_a = ["dose_alpha", "rank_k", "is_negative_sign", "is_random_control", "is_same_seed", "pre_headroom_z"]
    shared_stage_a_no_z = ["dose_alpha", "rank_k", "is_negative_sign", "is_random_control", "is_same_seed"]
    shared_stage_b = shared_stage_a + ["src_fit_acc_delta", "compile_wall_ms"]
    shared_stage_b_no_z = shared_stage_a_no_z + ["src_fit_acc_delta", "compile_wall_ms"]

    audit1 = {
        "bug_diagnosed": "ctg-01-canonical-table-v01.json marked standalone_test_time=True on all 71 LFM3 rows, causing P0's standalone_48_lfm3_edges bucket to keep 17 A8_Diagnostic_* rows and 6 aggregate/baseline rows (A0..A3).",
        "true_standalone_48_arms": list(lfm48_arms),
        "n_true_standalone": int(len(lfm48_idx)),
        "true_48_cat_ANY_positives": int(sum(rows[i]["targets"]["target_cat_ANY"] for i in lfm48_idx)),
        "true_48_cat_Sn_or_nll_positives": int(sum(rows[i]["targets"]["target_cat_Sn_or_nll"] for i in lfm48_idx)),
        "all_71_cat_ANY_positives": int(sum(rows[i]["targets"]["target_cat_ANY"] for i in lfm_all71_idx)),
        "excluded_23_arms": sorted({rows[i]["arm"] for i in lfm_all71_idx if i not in set(lfm48_idx.tolist())}),
        "tier4_re_evaluation": {},
    }
    for sub_label, te_sub in (("true_standalone_48_edges", lfm48_idx), ("all_71_edges_reference", lfm_all71_idx)):
        fl = [("JEV_to_LFM3", jev_idx, te_sub)]
        sub_out = {}
        for tname, ttask, harm0 in (
            ("target_cat_ANY", "binary", True),
            ("target_cat_Sn_or_nll", "binary", True),
            ("target_delta_nll", "reg", True),
            ("target_delta_norm_margin", "reg", False),
        ):
            sub_out[tname] = {
                "StageA_SharedOnly": run_suite_with_mode(rows, fl, shared_stage_a, tname, ttask, harm_gt_zero=harm0),
                "StageB_SharedOnly": run_suite_with_mode(rows, fl, shared_stage_b, tname, ttask, harm_gt_zero=harm0),
                "StageA_SharedNoGlobalZ": run_suite_with_mode(rows, fl, shared_stage_a_no_z, tname, ttask, harm_gt_zero=harm0),
                "StageB_SharedNoGlobalZ": run_suite_with_mode(rows, fl, shared_stage_b_no_z, tname, ttask, harm_gt_zero=harm0),
            }
        audit1["tier4_re_evaluation"][sub_label] = sub_out
    print("[ADDENDUM] Audit 1 (LFM3 48-edge filter) done.", flush=True)

    # -------------------------------------------------------------------------
    # CONSTRUCT STANDARD DEPENDENCY-AWARE SPLITS (TIERS 1, 2, 3) + AUDIT 4
    # -------------------------------------------------------------------------
    tier1_arms = ["Dose-0.50", "Dose-1.00", "R2-TopNorm-k8", "R1-preU-k8", "D3-D-FullHead-FuncReadout", "D3-C-ProjAndMLP0-Proc"]
    tier1_folds_map = {
        arm: p0.make_group_kfolds(
            rows,
            np.array([i for i in jev_idx if rows[i]["arm"] == arm], dtype=np.int64),
            lambda r: r["recipient_host"],
            k=4,
        )
        for arm in tier1_arms
    }

    tier2_families = [
        "JEV_SameSeed_R1",
        "JEV_CrossSeed_R2_Subspace",
        "JEV_Direct_FT_Ridge",
        "JEV_D3_FullHead_Transport",
        "JEV_D3_DoseBounded",
        "JEV_Negative_Controls",
    ]
    tier2_folds = [
        (
            fam,
            np.array([i for i in jev_idx if rows[i]["operator_family"] != fam], dtype=np.int64),
            np.array([i for i in jev_idx if rows[i]["operator_family"] == fam], dtype=np.int64),
        )
        for fam in tier2_families
    ]

    folds_rec = p0.make_group_kfolds(rows, jev_idx, lambda r: r["recipient_host"], k=4)
    folds_don = p0.make_group_kfolds(rows, jev_idx, lambda r: r["donor_host"] or r["recipient_host"], k=4)

    all_hosts = sorted({rows[i]["recipient_host"] for i in jev_idx})
    folds_doubly = []
    doubly_role_audit = []
    for f in range(4):
        te_h = {h for idx, h in enumerate(all_hosts) if idx % 4 == f}
        tr_h = set(all_hosts) - te_h
        tr_i = np.array(
            [i for i in jev_idx if (rows[i]["recipient_host"] in tr_h) and (rows[i]["donor_host"] is None or rows[i]["donor_host"] in tr_h)],
            dtype=np.int64,
        )
        te_i = np.array(
            [i for i in jev_idx if (rows[i]["recipient_host"] in te_h) and (rows[i]["donor_host"] is None or rows[i]["donor_host"] in te_h)],
            dtype=np.int64,
        )
        tr_rec = {rows[i]["recipient_host"] for i in tr_i}
        tr_don = {rows[i]["donor_host"] for i in tr_i if rows[i]["donor_host"]}
        te_rec = {rows[i]["recipient_host"] for i in te_i}
        te_don = {rows[i]["donor_host"] for i in te_i if rows[i]["donor_host"]}
        overlap = (tr_rec | tr_don) & (te_rec | te_don)
        assert len(overlap) == 0, f"Doubly-unseen role violation in fold {f}: {overlap}"
        folds_doubly.append((f"doubly_{f}", tr_i, te_i))
        doubly_role_audit.append(
            {
                "fold": f"doubly_{f}",
                "n_tr_edges": int(len(tr_i)),
                "n_te_edges": int(len(te_i)),
                "n_dropped_cross_bucket_edges": int(len(jev_idx) - len(tr_i) - len(te_i)),
                "n_tr_hosts_union": int(len(tr_rec | tr_don)),
                "n_te_hosts_union": int(len(te_rec | te_don)),
                "two_role_overlap_count": 0,
            }
        )

    def _cross_role_overlap(flist: list[tuple[str, np.ndarray, np.ndarray]]) -> list[dict]:
        rep = []
        for fn, tri, tei in flist:
            tr_r = {rows[i]["recipient_host"] for i in tri}
            tr_d = {rows[i]["donor_host"] for i in tri if rows[i]["donor_host"]}
            te_r = {rows[i]["recipient_host"] for i in tei}
            te_d = {rows[i]["donor_host"] for i in tei if rows[i]["donor_host"]}
            rep.append(
                {
                    "fold": fn,
                    "recip_overlap": len(tr_r & te_r),
                    "donor_overlap": len(tr_d & te_d),
                    "union_two_role_overlap": len((tr_r | tr_d) & (te_r | te_d)),
                }
            )
        return rep

    audit4 = {
        "bbt_m01_doubly_unseen_strict_two_role_isolation_verified": True,
        "doubly_unseen_folds": doubly_role_audit,
        "unseen_recipient_cross_role_audit": _cross_role_overlap(folds_rec),
        "unseen_donor_cross_role_audit": _cross_role_overlap(folds_don),
        "note": "In Doubly_Unseen_BBT_M01, zero held-out hosts appear in either donor or recipient roles inside training (union_two_role_overlap=0 on all 4 folds). By design, Unseen_Recipient holds out only recipients (donors may overlap), and Unseen_Donor holds out donors (recipients may overlap).",
    }
    print("[ADDENDUM] Audit 4 (BBT-M01 role isolation) done.", flush=True)

    fold_a = np.array([i for i in jev_idx if rows[i]["fold"] == "FoldA_exp_resp_to_sal_vib"], dtype=np.int64)
    fold_b = np.array([i for i in jev_idx if rows[i]["fold"] == "FoldB_sal_vib_to_exp_resp"], dtype=np.int64)
    folds_cross = [("A_to_B", fold_a, fold_b), ("B_to_A", fold_b, fold_a)]

    # -------------------------------------------------------------------------
    # AUDITS 2, 3 (binary), & 7: MACRO-AUROC + CLUSTERED CIs + DISAGGREGATED TARGETS
    # -------------------------------------------------------------------------
    audit2_and_7 = {
        "tier1_within_operator": {},
        "tier2_loo_operator_family": {},
        "tier3_host_and_cross_fold": {},
    }
    targets_bin = ("target_cat_Sn_or_nll", "target_cat_Sn", "target_cat_nll")

    for arm in tier1_arms:
        fl = tier1_folds_map[arm]
        arm_res = {}
        for tname in targets_bin:
            y_sub = np.array([rows[i]["targets"][tname] for _, _, te in fl for i in te])
            if np.min(y_sub) == np.max(y_sub):
                arm_res[tname] = {"skipped_constant_target": True, "pos_rate": round(float(np.mean(y_sub)), 4), "n": int(len(y_sub))}
                continue
            arm_res[tname] = {
                "StageA": run_suite_with_mode(rows, fl, cols_stage_a, tname, "binary", include_operator_mean=False),
                "StageB": run_suite_with_mode(rows, fl, cols_stage_b, tname, "binary", include_operator_mean=False),
            }
        audit2_and_7["tier1_within_operator"][arm] = arm_res
    print(f"[ADDENDUM] Audit 2&7 Tier 1 done ({time.perf_counter()-t0:.1f}s).", flush=True)

    for tname in targets_bin:
        audit2_and_7["tier2_loo_operator_family"][tname] = {
            "StageA": run_suite_with_mode(rows, tier2_folds, cols_stage_a, tname, "binary", include_operator_mean=False),
            "StageB": run_suite_with_mode(rows, tier2_folds, cols_stage_b, tname, "binary", include_operator_mean=False),
        }
    print(f"[ADDENDUM] Audit 2&7 Tier 2 done ({time.perf_counter()-t0:.1f}s).", flush=True)

    tier3_splits = (
        ("Unseen_Recipient", folds_rec),
        ("Unseen_Donor", folds_don),
        ("Doubly_Unseen_BBT_M01", folds_doubly),
        ("Cross_Fold_A_to_B_and_B_to_A", folds_cross),
    )
    models_t3 = ("BaseRate", "OperatorMean", "RegularizedLinear", "ShallowGBDT", "ShallowMLPEnsemble")
    for sname, fl in tier3_splits:
        s_res = {}
        for tname in targets_bin:
            s_res[tname] = {
                "StageA": run_suite_with_mode(rows, fl, cols_stage_a, tname, "binary", include_operator_mean=True, run_models=models_t3),
                "StageB": run_suite_with_mode(rows, fl, cols_stage_b, tname, "binary", include_operator_mean=True, run_models=models_t3),
            }
        audit2_and_7["tier3_host_and_cross_fold"][sname] = s_res
    print(f"[ADDENDUM] Audits 2 & 7 Tier 3 done ({time.perf_counter()-t0:.1f}s).", flush=True)

    # -------------------------------------------------------------------------
    # AUDIT 3: UNCERTAINTY & INTERVAL COVERAGE (BINARY + CONTINUOUS REGRESSION)
    # -------------------------------------------------------------------------
    audit3 = {
        "out_of_fold_verification": "Confirmed in run_bank07_p0_track2_atlas_v01.py lines 453-547: 5-seed MLP ensemble (seeds 11,22,33,44,55) predicts te_idx strictly from models fit on tr_idx; m_std = np.std(member_preds, axis=0) uses zero evaluation residuals or test information.",
        "binary_cat_Sn_or_nll_epistemic_vs_aleatoric": {
            "Dose-0.50_StageB": audit2_and_7["tier1_within_operator"]["Dose-0.50"]["target_cat_Sn_or_nll"]["StageB"]["ShallowMLPEnsemble"]["uncertainty"],
            "Dose-1.00_StageB": audit2_and_7["tier1_within_operator"]["Dose-1.00"]["target_cat_Sn_or_nll"]["StageB"]["ShallowMLPEnsemble"]["uncertainty"],
            "R2-TopNorm-k8_StageB": audit2_and_7["tier1_within_operator"]["R2-TopNorm-k8"]["target_cat_Sn_or_nll"]["StageB"]["ShallowMLPEnsemble"]["uncertainty"],
            "Tier3_Unseen_Recipient_StageA": audit2_and_7["tier3_host_and_cross_fold"]["Unseen_Recipient"]["target_cat_Sn_or_nll"]["StageA"]["ShallowMLPEnsemble"]["uncertainty"],
            "Tier3_Unseen_Recipient_StageB": audit2_and_7["tier3_host_and_cross_fold"]["Unseen_Recipient"]["target_cat_Sn_or_nll"]["StageB"]["ShallowMLPEnsemble"]["uncertainty"],
            "Tier3_Doubly_Unseen_StageA": audit2_and_7["tier3_host_and_cross_fold"]["Doubly_Unseen_BBT_M01"]["target_cat_Sn_or_nll"]["StageA"]["ShallowMLPEnsemble"]["uncertainty"],
            "Tier3_Doubly_Unseen_StageB": audit2_and_7["tier3_host_and_cross_fold"]["Doubly_Unseen_BBT_M01"]["target_cat_Sn_or_nll"]["StageB"]["ShallowMLPEnsemble"]["uncertainty"],
            "Tier3_Cross_Fold_StageB": audit2_and_7["tier3_host_and_cross_fold"]["Cross_Fold_A_to_B_and_B_to_A"]["target_cat_Sn_or_nll"]["StageB"]["ShallowMLPEnsemble"]["uncertainty"],
        },
        "continuous_regression_interval_coverage": {},
    }
    for sname, fl in tier3_splits:
        audit3["continuous_regression_interval_coverage"][sname] = {}
        for tname, harm0 in (("target_delta_nll", True), ("target_delta_norm_margin", False)):
            audit3["continuous_regression_interval_coverage"][sname][tname] = {
                "StageA": run_suite_with_mode(rows, fl, cols_stage_a, tname, "reg", harm_gt_zero=harm0, run_models=("ShallowMLPEnsemble",)),
                "StageB": run_suite_with_mode(rows, fl, cols_stage_b, tname, "reg", harm_gt_zero=harm0, run_models=("ShallowMLPEnsemble",)),
            }
    print("[ADDENDUM] Audit 3 (Uncertainty & PI coverage) done.", flush=True)

    # -------------------------------------------------------------------------
    # AUDIT 5: NESTED CV + D2-VS-D3 SCHEMA HARMONIZATION CATCH
    # -------------------------------------------------------------------------
    d50_map = {(rows[i]["fold"], rows[i]["recipient_host"]): rows[i] for i in jev_idx if rows[i]["arm"] == "Dose-0.50"}
    d100_map = {(rows[i]["fold"], rows[i]["recipient_host"]): rows[i] for i in jev_idx if rows[i]["arm"] == "Dose-1.00"}
    r2_map = {(rows[i]["fold"], rows[i]["recipient_host"]): rows[i] for i in jev_idx if rows[i]["arm"] == "R2-TopNorm-k8"}
    common_keys = sorted(d50_map.keys())
    target_diff_d100_r2 = max(abs(d100_map[k]["targets"]["target_delta_norm_margin"] - r2_map[k]["targets"]["target_delta_norm_margin"]) for k in common_keys)
    sn_diff_d100_r2 = max(abs(d100_map[k]["features"]["rec_S_norm_src"] - r2_map[k]["features"]["rec_S_norm_src"]) for k in common_keys)

    host_bucket = {h: (idx % 4) for idx, h in enumerate(all_hosts)}
    nested_targets = [
        ("Tier1_Dose-0.50", tier1_folds_map["Dose-0.50"], lambda r: r["recipient_host"]),
        ("Tier1_Dose-1.00", tier1_folds_map["Dose-1.00"], lambda r: r["recipient_host"]),
        ("Tier1_R2-TopNorm-k8", tier1_folds_map["R2-TopNorm-k8"], lambda r: r["recipient_host"]),
        ("Tier2_LOO_Operator", tier2_folds, lambda r: r["operator_family"]),
        ("Tier3_Unseen_Recipient", folds_rec, lambda r: r["recipient_host"]),
        ("Tier3_Unseen_Donor", folds_don, lambda r: r["donor_host"] or r["recipient_host"]),
        ("Tier3_Doubly_Unseen_BBT_M01", folds_doubly, lambda r: host_bucket[r["recipient_host"]]),
        ("Tier3_Cross_Fold", folds_cross, lambda r: r["recipient_host"]),
    ]
    nested_res = {}
    for label, fl, gfn in nested_targets:
        nested_res[label] = {
            "StageA_Clean": run_strict_nested_cv(rows, fl, cols_stage_a_no_z, "target_cat_Sn_or_nll", gfn),
            "StageB_Clean": run_strict_nested_cv(rows, fl, cols_stage_b_no_z, "target_cat_Sn_or_nll", gfn),
        }

    audit5 = {
        "code_level_findings": {
            "outer_preprocessing_leak": "NONE (build_design_matrices median-imputes, standardizes, and quantile-bins strictly inside outer tr_idx).",
            "minor_global_feature_leak": "pre_headroom_z in ctg-01-canonical-table-v01.json was computed using global JEV mean/std across all 64 hosts rather than train-fold mean/std; removed in Nested_Clean and Audit 6.",
            "d2_vs_d3_schema_discrepancy": {
                "finding": "Dose-1.00 (JEV_D3) and R2-TopNorm-k8 (JEV_D2) represent the exact same compiled intervention (max |delta_S_norm| diff = 2.05e-7), yet JEV_D2 mapped S_norm_gap_src (= ONE_X_S_norm - HALF_S_norm!) to rec_S_norm_src whereas JEV_D3 mapped HALF_S_norm (= rec_S_norm_src) cleanly.",
                "max_abs_target_diff_Dose100_vs_R2TopNormK8": float(target_diff_d100_r2),
                "max_abs_rec_S_norm_src_diff_Dose100_vs_R2TopNormK8": float(sn_diff_d100_r2),
            },
            "inner_cv_non_grouped_in_p0": "fit_predict_logreg/fit_predict_ridge used non-grouped fold_ids = np.arange(n) % 3 after outer standardization, and outer model selection across Lin/GBDT/MLP was unnested.",
        },
        "strict_nested_grouped_cv_cat_Sn_or_nll": nested_res,
    }
    print("[ADDENDUM] Audit 5 (Nested CV + schema check) done.", flush=True)

    # -------------------------------------------------------------------------
    # AUDIT 6: MISSINGNESS-ONLY COMPARATOR VS VALUES-ONLY VS FULL
    # -------------------------------------------------------------------------
    audit6 = {}
    miss_splits = [
        ("Tier1_Dose-0.50", tier1_folds_map["Dose-0.50"]),
        ("Tier1_Dose-1.00", tier1_folds_map["Dose-1.00"]),
        ("Tier1_R2-TopNorm-k8", tier1_folds_map["R2-TopNorm-k8"]),
        ("Tier2_LOO_Operator", tier2_folds),
        ("Tier3_Unseen_Recipient", folds_rec),
        ("Tier3_Unseen_Donor", folds_don),
        ("Tier3_Doubly_Unseen_BBT_M01", folds_doubly),
        ("Tier3_Cross_Fold", folds_cross),
    ]
    for label, fl in miss_splits:
        audit6[label] = {}
        for st_name, st_cols in (("StageA", cols_stage_a_no_z), ("StageB", cols_stage_b_no_z)):
            audit6[label][st_name] = {
                "MissingnessOnly": run_suite_with_mode(rows, fl, st_cols, "target_cat_Sn_or_nll", "binary", mode="missingness_only", run_models=("RegularizedLinear", "ShallowGBDT", "ShallowMLPEnsemble")),
                "ValuesOnly_NoMissFlags": run_suite_with_mode(rows, fl, st_cols, "target_cat_Sn_or_nll", "binary", mode="values_only", run_models=("RegularizedLinear", "ShallowGBDT", "ShallowMLPEnsemble")),
                "Full_NoGlobalZ": run_suite_with_mode(rows, fl, st_cols, "target_cat_Sn_or_nll", "binary", mode="full", run_models=("RegularizedLinear", "ShallowGBDT", "ShallowMLPEnsemble")),
            }
    print("[ADDENDUM] Audit 6 (Missingness-only comparator) done.", flush=True)

    # -------------------------------------------------------------------------
    # AUDIT 8: LIVE KAMMI V3 CUSTODY RECEIPT + HEALTH VERIFICATION
    # -------------------------------------------------------------------------
    receipt_v2 = json.loads(RECEIPT_V02_PATH.read_text(encoding="utf-8"))
    with urllib.request.urlopen(KAMMI_V3_HEALTH_URL, timeout=5) as resp:
        health_v3 = json.loads(resp.read().decode("utf-8"))
    assert health_v3["status"] == "ok"

    mem_end = p0.get_process_memory_mib()
    out_doc = {
        "schema": "forge.bank07_p0.verification_addendum.v1",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "runtime_seconds": round(time.perf_counter() - t0, 3),
        "memory_telemetry": {"start": mem_start, "end": mem_end},
        "custody_boundary": {
            "held_out_128_opened": False,
            "r3_eval_panel_opened": False,
            "retired_ff_lfm3_terminal_opened": False,
            "original_atlas_unmodified_sha256": p0.sha256_file(p0.ATLAS_RESULTS_PATH),
        },
        "audit1_lfm3_standalone_48_filter": audit1,
        "audit2_and_7_macro_auroc_ci_and_disaggregated_targets": audit2_and_7,
        "audit3_uncertainty_and_interval_coverage": audit3,
        "audit4_doubly_unseen_role_isolation": audit4,
        "audit5_nested_cv_and_schema_audit": audit5,
        "audit6_missingness_only_vs_values_only": audit6,
        "audit8_live_kammi_v3_verification": {
            "receipt_path": str(RECEIPT_V02_PATH),
            "receipt": receipt_v2,
            "live_health": health_v3,
        },
    }
    ADDENDUM_OUT_PATH.write_text(json.dumps(out_doc, indent=2) + "\n", encoding="utf-8")
    print(f"[ADDENDUM] Complete in {out_doc['runtime_seconds']}s -> {ADDENDUM_OUT_PATH}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
