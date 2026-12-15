"""BANK-v5 Methodology Suite (M1, M2, M3 + Policy Stability) — Strictly DEV-only.

Zero contact with the 128 sealed JEV confirmatory histories, R3 evaluation panels,
or retired FF-LFM3 partitions. Reuses only:
  1. D:\\kammi-preservation\\ctg-01-bank-07-p0-v01\\ctg-01-canonical-table-v01.json
  2. D:\\kammi-preservation\\bank-forge-jev-c1-readiness-v01\\c1-harmonized-dev-table-v01.json
  3. C:\\phoenix-data\\banks\\BANK-v5-20261118-v01\\corpus (public pre-decision inputs & strata + decision target)

Environment note: scipy/sklearn are absent; all statistical, linear, boosted-tree,
conformal, quantile-regression, heteroscedastic-NLL, and policy-bagging methods
are implemented in deterministic pure NumPy + single-thread PyTorch.
"""

from collections import defaultdict
from datetime import datetime, timezone
import hashlib
import json
import math
from pathlib import Path
import random
import sys
import time

sys.dont_write_bytecode = True

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

torch.set_num_threads(1)

CTG_PATH = Path(r"D:\kammi-preservation\ctg-01-bank-07-p0-v01\ctg-01-canonical-table-v01.json")
C1_DEV_PATH = Path(r"D:\kammi-preservation\bank-forge-jev-c1-readiness-v01\c1-harmonized-dev-table-v01.json")
BANK_V5_ROOT = Path(r"C:\phoenix-data\banks\BANK-v5-20261118-v01\corpus")
OUT_DIR = Path(r"D:\kammi-preservation\bank-v5-methodology-v01")

BANK_V5_LANES = (
    "api_binding",
    "evidence_authorization",
    "graph",
    "household",
    "inspection_routing",
    "planning",
    "policy_tools",
    "resource_scheduling",
    "sokoban",
    "sudoku",
)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


# ==============================================================================
# Pure-NumPy Metrics & Statistical Utilities
# ==============================================================================
def regression_metrics(y_true: np.ndarray, y_pred: np.ndarray) -> dict:
    y_true = np.asarray(y_true, dtype=np.float64)
    y_pred = np.asarray(y_pred, dtype=np.float64)
    err = y_pred - y_true
    mae = float(np.mean(np.abs(err)))
    rmse = float(np.sqrt(np.mean(err * err)))
    bias = float(np.mean(err))
    var = float(np.sum((y_true - np.mean(y_true)) ** 2))
    r2 = float(1.0 - np.sum(err * err) / var) if var > 1e-12 else 0.0
    sp = spearman_corr(y_true, y_pred)
    return {"n": int(len(y_true)), "mae": mae, "rmse": rmse, "bias": bias, "r2": r2, "spearman": sp}


def _average_ranks(x: np.ndarray) -> np.ndarray:
    x = np.asarray(x, dtype=np.float64)
    n = len(x)
    order = np.argsort(x, kind="mergesort")
    ranks = np.empty(n, dtype=np.float64)
    sorted_x = x[order]
    i = 0
    while i < n:
        j = i + 1
        while j < n and sorted_x[j] == sorted_x[i]:
            j += 1
        avg_r = 0.5 * (i + j - 1) + 1.0
        ranks[order[i:j]] = avg_r
        i = j
    return ranks


def spearman_corr(x: np.ndarray, y: np.ndarray) -> float:
    if len(x) < 2:
        return 0.0
    rx = _average_ranks(x)
    ry = _average_ranks(y)
    rx = rx - np.mean(rx)
    ry = ry - np.mean(ry)
    denom = float(np.sqrt(np.sum(rx * rx) * np.sum(ry * ry)))
    if denom <= 1e-12:
        return 0.0
    return float(np.sum(rx * ry) / denom)


def auroc_exact(y_bin: np.ndarray, scores: np.ndarray) -> float:
    y_bin = np.asarray(y_bin, dtype=np.int64)
    scores = np.asarray(scores, dtype=np.float64)
    n_pos = int(np.sum(y_bin == 1))
    n_neg = int(np.sum(y_bin == 0))
    if n_pos == 0 or n_neg == 0:
        return 0.5
    ranks = _average_ranks(scores)
    sum_pos_ranks = float(np.sum(ranks[y_bin == 1]))
    u = sum_pos_ranks - n_pos * (n_pos + 1) / 2.0
    return float(u / (n_pos * n_neg))


def interval_metrics(y_true: np.ndarray, lo: np.ndarray, hi: np.ndarray, alpha: float = 0.10) -> dict:
    y_true = np.asarray(y_true, dtype=np.float64)
    lo = np.asarray(lo, dtype=np.float64)
    hi = np.asarray(hi, dtype=np.float64)
    hi = np.maximum(hi, lo)
    covered = (y_true >= lo) & (y_true <= hi)
    width = hi - lo
    winkler = width + (2.0 / alpha) * np.maximum(0.0, lo - y_true) + (2.0 / alpha) * np.maximum(0.0, y_true - hi)
    return {
        "n": int(len(y_true)),
        "coverage": float(np.mean(covered)),
        "mean_width": float(np.mean(width)),
        "median_width": float(np.median(width)),
        "winkler_score": float(np.mean(winkler)),
        "below_rate": float(np.mean(y_true < lo)),
        "above_rate": float(np.mean(y_true > hi)),
    }


def conformal_quantile(scores: np.ndarray, alpha: float = 0.10) -> float:
    n = len(scores)
    if n == 0:
        return 0.0
    q_level = min(1.0, math.ceil((n + 1) * (1.0 - alpha)) / n)
    return float(np.quantile(scores, q_level, method="higher"))


# ==============================================================================
# Preprocessing & Shared Pure-NumPy / Vectorized PyTorch Predictors
# ==============================================================================
def standardize_with_missing_indicators(X_tr: np.ndarray, *X_evals: np.ndarray):
    X_tr = np.asarray(X_tr, dtype=np.float64)
    n_tr, d = X_tr.shape
    nan_cols = [j for j in range(d) if np.any(np.isnan(X_tr[:, j]))]
    medians = np.zeros(d, dtype=np.float64)
    for j in range(d):
        col = X_tr[:, j]
        ok = ~np.isnan(col)
        medians[j] = float(np.median(col[ok])) if np.any(ok) else 0.0

    def transform_one(X: np.ndarray, mean_v=None, std_v=None):
        X = np.asarray(X, dtype=np.float64).copy()
        inds = []
        for j in nan_cols:
            inds.append(np.isnan(X[:, j]).astype(np.float64))
        for j in range(d):
            m = np.isnan(X[:, j])
            if np.any(m):
                X[m, j] = medians[j]
        if inds:
            X = np.column_stack([X] + inds)
        if mean_v is None:
            mean_v = np.mean(X, axis=0)
            std_v = np.std(X, axis=0)
            std_v = np.where(std_v < 1e-8, 1.0, std_v)
        return (X - mean_v) / std_v, mean_v, std_v

    X_tr_s, mean_v, std_v = transform_one(X_tr)
    outs = [transform_one(X, mean_v, std_v)[0] for X in X_evals]
    return (X_tr_s, *outs)


def fit_predict_ridge(X_tr: np.ndarray, y_tr: np.ndarray, *X_evals: np.ndarray, lam: float = 10.0):
    n, d = X_tr.shape
    X_aug = np.column_stack([np.ones(n, dtype=np.float64), X_tr])
    reg = np.eye(d + 1, dtype=np.float64) * lam
    reg[0, 0] = 0.0
    w = np.linalg.solve(X_aug.T @ X_aug + reg, X_aug.T @ y_tr)
    tr_pred = X_aug @ w
    eval_preds = [np.column_stack([np.ones(len(Xe), dtype=np.float64), Xe]) @ w for Xe in X_evals]
    return tr_pred, *eval_preds


def fit_predict_logreg_fast(X_tr: np.ndarray, y_tr: np.ndarray, *X_evals: np.ndarray, l2: float = 1.0, max_iter: int = 25):
    y_tr = np.asarray(y_tr, dtype=np.float64)
    n, d = X_tr.shape
    X_aug = np.column_stack([np.ones(n, dtype=np.float64), X_tr])
    w = np.zeros(d + 1, dtype=np.float64)
    reg = np.eye(d + 1, dtype=np.float64) * l2
    reg[0, 0] = 1e-6
    for _ in range(max_iter):
        z = np.clip(X_aug @ w, -30.0, 30.0)
        p = 1.0 / (1.0 + np.exp(-z))
        wt = np.maximum(p * (1.0 - p), 1e-6)
        grad = X_aug.T @ (p - y_tr) + reg @ w
        hess = (X_aug * wt[:, None]).T @ X_aug + reg
        step = np.linalg.solve(hess, grad)
        w -= step
        if float(np.max(np.abs(step))) < 1e-6:
            break
    eval_probs = []
    for Xe in X_evals:
        z = np.clip(np.column_stack([np.ones(len(Xe), dtype=np.float64), Xe]) @ w, -30.0, 30.0)
        eval_probs.append(1.0 / (1.0 + np.exp(-z)))
    return eval_probs[0] if len(eval_probs) == 1 else tuple(eval_probs)


def _fit_regression_stump_or_tree(X: np.ndarray, res: np.ndarray, max_depth: int = 3, min_leaf: int = 12):
    """Fast vectorized quantile-grid decision tree regressor in pure NumPy."""
    n, d = X.shape
    thresholds_per_feat = []
    qs = np.linspace(0.08, 0.92, 12)
    for j in range(d):
        col = X[:, j]
        if float(np.std(col)) < 1e-10:
            thresholds_per_feat.append(np.empty(0, dtype=np.float64))
        else:
            thresholds_per_feat.append(np.unique(np.quantile(col, qs)))

    def build(idx: np.ndarray, depth: int):
        val = float(np.mean(res[idx]))
        if depth >= max_depth or len(idx) < 2 * min_leaf:
            return ("leaf", val)
        y_sub = res[idx]
        total_sum = float(np.sum(y_sub))
        total_n = len(idx)
        best_gain = 1e-9
        best_split = None
        parent_score = (total_sum * total_sum) / total_n
        X_sub = X[idx]
        for j in range(d):
            thrs = thresholds_per_feat[j]
            if len(thrs) == 0:
                continue
            col = X_sub[:, j]
            for t in thrs:
                left_m = col <= t
                nl = int(np.sum(left_m))
                nr = total_n - nl
                if nl < min_leaf or nr < min_leaf:
                    continue
                sl = float(np.sum(y_sub[left_m]))
                sr = total_sum - sl
                gain = (sl * sl) / nl + (sr * sr) / nr - parent_score
                if gain > best_gain:
                    best_gain = gain
                    best_split = (j, float(t), left_m)
        if best_split is None:
            return ("leaf", val)
        j_b, t_b, left_m = best_split
        return ("node", j_b, t_b, build(idx[left_m], depth + 1), build(idx[~left_m], depth + 1))

    return build(np.arange(n), 0)


def _predict_tree_batch(tree, X: np.ndarray) -> np.ndarray:
    out = np.empty(len(X), dtype=np.float64)

    def walk(node, mask_idx):
        if len(mask_idx) == 0:
            return
        if node[0] == "leaf":
            out[mask_idx] = node[1]
            return
        _, j, thr, left_n, right_n = node
        go_left = X[mask_idx, j] <= thr
        walk(left_n, mask_idx[go_left])
        walk(right_n, mask_idx[~go_left])

    walk(tree, np.arange(len(X)))
    return out


def fit_predict_boosted_trees(
    X_tr: np.ndarray, y_tr: np.ndarray, *X_evals: np.ndarray, n_estimators: int = 35, max_depth: int = 3, lr: float = 0.12
):
    y_tr = np.asarray(y_tr, dtype=np.float64)
    base = float(np.mean(y_tr))
    pred_tr = np.full(len(y_tr), base, dtype=np.float64)
    eval_preds = [np.full(len(Xe), base, dtype=np.float64) for Xe in X_evals]
    trees = []
    for _ in range(n_estimators):
        resid = y_tr - pred_tr
        t = _fit_regression_stump_or_tree(X_tr, resid, max_depth=max_depth, min_leaf=12)
        trees.append(t)
        pred_tr += lr * _predict_tree_batch(t, X_tr)
        for k, Xe in enumerate(X_evals):
            eval_preds[k] += lr * _predict_tree_batch(t, Xe)
    return pred_tr, *eval_preds


def fit_predict_mlp_ensemble(
    X_tr: np.ndarray, y_tr: np.ndarray, *X_evals: np.ndarray, n_ens: int = 5, hidden: int = 48, epochs: int = 120, lr: float = 1e-2, wd: float = 1e-3, seed: int = 42
):
    """Vectorized 5-seed MLP ensemble via torch.bmm (zero Python seed loop)."""
    torch.manual_seed(seed)
    n_tr, d = X_tr.shape
    X_tr_t = torch.tensor(X_tr, dtype=torch.float32)
    y_tr_t = torch.tensor(y_tr, dtype=torch.float32)
    y_mean = float(y_tr_t.mean().item())
    y_std = max(float(y_tr_t.std().item()), 1e-4)
    y_norm = ((y_tr_t - y_mean) / y_std).unsqueeze(0).expand(n_ens, n_tr)  # [E, N]

    W1 = nn.Parameter(torch.randn(n_ens, d, hidden) * (1.0 / math.sqrt(max(1, d))))
    b1 = nn.Parameter(torch.zeros(n_ens, 1, hidden))
    W2 = nn.Parameter(torch.randn(n_ens, hidden, hidden) * (1.0 / math.sqrt(hidden)))
    b2 = nn.Parameter(torch.zeros(n_ens, 1, hidden))
    W3 = nn.Parameter(torch.randn(n_ens, hidden, 1) * (1.0 / math.sqrt(hidden)))
    b3 = nn.Parameter(torch.zeros(n_ens, 1, 1))

    opt = torch.optim.AdamW([W1, b1, W2, b2, W3, b3], lr=lr, weight_decay=wd)
    Xb = X_tr_t.unsqueeze(0).expand(n_ens, n_tr, d)
    for _ in range(epochs):
        opt.zero_grad()
        h1 = F.silu(torch.bmm(Xb, W1) + b1)
        h2 = F.silu(torch.bmm(h1, W2) + b2)
        out = (torch.bmm(h2, W3) + b3).squeeze(-1)  # [E, N]
        loss = F.mse_loss(out, y_norm)
        loss.backward()
        opt.step()

    def predict_one(X: np.ndarray):
        with torch.no_grad():
            Xt = torch.tensor(X, dtype=torch.float32).unsqueeze(0).expand(n_ens, len(X), d)
            h1 = F.silu(torch.bmm(Xt, W1) + b1)
            h2 = F.silu(torch.bmm(h1, W2) + b2)
            out = (torch.bmm(h2, W3) + b3).squeeze(-1) * y_std + y_mean
            mean = out.mean(dim=0).numpy().astype(np.float64)
            std = out.std(dim=0, unbiased=True).numpy().astype(np.float64)
        return mean, std

    tr_m, tr_s = predict_one(X_tr)
    ev_ms = [predict_one(Xe) for Xe in X_evals]
    return (tr_m, tr_s), *ev_ms


def fit_predict_cqr_mlp(
    X_tr: np.ndarray, y_tr: np.ndarray, *X_evals: np.ndarray, quantiles=(0.05, 0.50, 0.95), hidden: int = 64, epochs: int = 160, lr: float = 1e-2, wd: float = 1e-3, seed: int = 101
):
    """Multi-quantile MLP trained with pinball loss -> non-crossing (q05, q50, q95)."""
    torch.manual_seed(seed)
    n_tr, d = X_tr.shape
    X_tr_t = torch.tensor(X_tr, dtype=torch.float32)
    y_tr_t = torch.tensor(y_tr, dtype=torch.float32)
    y_mean = float(y_tr_t.mean().item())
    y_std = max(float(y_tr_t.std().item()), 1e-4)
    y_norm = ((y_tr_t - y_mean) / y_std).unsqueeze(-1)  # [N, 1]
    qs = torch.tensor(quantiles, dtype=torch.float32).view(1, -1)

    model = nn.Sequential(
        nn.Linear(d, hidden),
        nn.SiLU(),
        nn.Linear(hidden, hidden),
        nn.SiLU(),
        nn.Linear(hidden, len(quantiles)),
    )
    opt = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=wd)
    for _ in range(epochs):
        opt.zero_grad()
        pred = model(X_tr_t)  # [N, Q]
        err = y_norm - pred
        loss = torch.maximum(qs * err, (qs - 1.0) * err).mean()
        loss.backward()
        opt.step()

    def predict_one(X: np.ndarray):
        with torch.no_grad():
            p = model(torch.tensor(X, dtype=torch.float32)) * y_std + y_mean
            arr = p.numpy().astype(np.float64)
            q50 = arr[:, 1]
            qlo = np.minimum(arr[:, 0], q50)
            qhi = np.maximum(arr[:, 2], q50)
        return qlo, q50, qhi

    return predict_one(X_tr), *[predict_one(Xe) for Xe in X_evals]


def fit_predict_heteroscedastic_mlp(
    X_tr: np.ndarray, y_tr: np.ndarray, *X_evals: np.ndarray, hidden: int = 64, epochs: int = 160, lr: float = 8e-3, wd: float = 1e-3, seed: int = 202
):
    """Gaussian heteroscedastic NLL MLP outputting (mu, sigma)."""
    torch.manual_seed(seed)
    _, d = X_tr.shape
    X_tr_t = torch.tensor(X_tr, dtype=torch.float32)
    y_tr_t = torch.tensor(y_tr, dtype=torch.float32)
    y_mean = float(y_tr_t.mean().item())
    y_std = max(float(y_tr_t.std().item()), 1e-4)
    y_norm = (y_tr_t - y_mean) / y_std

    model = nn.Sequential(
        nn.Linear(d, hidden),
        nn.SiLU(),
        nn.Linear(hidden, hidden),
        nn.SiLU(),
        nn.Linear(hidden, 2),
    )
    opt = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=wd)
    for _ in range(epochs):
        opt.zero_grad()
        out = model(X_tr_t)
        mu = out[:, 0]
        log_var = torch.clamp(out[:, 1], -6.0, 4.0)
        inv_var = torch.exp(-log_var)
        loss = 0.5 * (log_var + inv_var * ((y_norm - mu) ** 2)).mean()
        loss.backward()
        opt.step()

    def predict_one(X: np.ndarray):
        with torch.no_grad():
            out = model(torch.tensor(X, dtype=torch.float32))
            mu = out[:, 0].numpy().astype(np.float64) * y_std + y_mean
            log_var = np.clip(out[:, 1].numpy().astype(np.float64), -6.0, 4.0)
            sig = np.exp(0.5 * log_var) * y_std
            sig = np.maximum(sig, 1e-4)
        return mu, sig

    return predict_one(X_tr), *[predict_one(Xe) for Xe in X_evals]


# ==============================================================================
# Dataset Loaders (CTG-01 DEV + C1 DEV + BANK-v5 Bounded Inquiry Corpus)
# ==============================================================================
def load_ctg01_data():
    d = json.loads(CTG_PATH.read_text(encoding="utf-8"))
    rows = d["rows"]
    jev_rows = [r for r in rows if r["substrate"] == "JEV"]
    lfm3_rows = [r for r in rows if r["substrate"] == "LFM3"]
    all_feat_cols = [c for c in sorted(d["feature_stages"].keys()) if c != "lfm3_pre_gap_6h_f1_pp"]
    stage_a_cols = [c for c in all_feat_cols if d["feature_stages"][c] == "PRE_COMPILE"]
    return d, jev_rows, lfm3_rows, all_feat_cols, stage_a_cols


def rows_to_matrix(rows, cols):
    X = np.full((len(rows), len(cols)), np.nan, dtype=np.float64)
    for i, r in enumerate(rows):
        f = r["features"]
        for j, c in enumerate(cols):
            v = f.get(c)
            if v is not None:
                X[i, j] = float(v)
    return X


def host_kfold_split(hosts, k: int = 4, seed: int = 7):
    uniq = sorted(set(hosts))
    rng = random.Random(seed)
    rng.shuffle(uniq)
    folds = {h: i % k for i, h in enumerate(uniq)}
    return np.array([folds[h] for h in hosts], dtype=np.int64)


def extract_bank_v5_public_features(pub: dict, strata: dict, lane: str) -> tuple:
    budget = float(pub.get("budget", strata.get("budget", 0)))
    depth_cap = float(pub.get("depth_cap", strata.get("depth_cap", 0)))
    slots = pub.get("slots", {})
    if isinstance(slots, dict):
        n_slots = float(len(slots))
        n_hidden_slots = float(sum(1 for v in slots.values() if v is None))
    else:
        n_slots = float(strata.get("slots", len(slots)))
        n_hidden_slots = float(strata.get("hidden_slots", 0))
    if n_hidden_slots == 0 and strata.get("hidden_slots", 0) > 0:
        n_hidden_slots = float(strata["hidden_slots"])

    reqs = pub.get("requests", [])
    req_costs = [float(r.get("cost", 1.0)) for r in reqs]
    aff_costs = sorted([c for c in req_costs if c <= budget + 1e-9])
    min_req_cost = min(req_costs) if req_costs else budget + 1.0
    min_aff_cost = aff_costs[0] if aff_costs else 0.0
    max_req_cost = max(req_costs) if req_costs else 0.0
    mean_req_cost = float(np.mean(req_costs)) if req_costs else 0.0
    perm_frac = float(np.mean([1.0 if r.get("permission") else 0.0 for r in reqs])) if reqs else 0.0
    pred_frac = float(np.mean([0.0 if r.get("binding", {}).get("kind") == "slot_value" else 1.0 for r in reqs])) if reqs else 0.0

    # Purely public structural priors (no hidden label leakage!):
    # Prior 1: if any hidden slots exist and budget/depth allow requests, min affordable cost * unknown factor
    # Prior 2 (greedy cover upper-capped by budget): sum of cheapest min(depth_cap, n_hidden_slots) affordable reqs
    est_k = int(min(max(0, round(depth_cap)), max(0, round(n_hidden_slots)), len(aff_costs)))
    greedy_cover_prior = float(min(budget, sum(aff_costs[:est_k]))) if n_hidden_slots > 0 and budget > 0 else 0.0
    min_req_prior = float(min_aff_cost) if (n_hidden_slots > 0 and len(aff_costs) > 0) else 0.0

    goal = pub.get("goal", [])
    n_goal = float(len(goal))
    n_act = float(len(pub.get("actions", [])))
    n_off = float(len(pub.get("offered_actions", [])))
    n_dom = float(len(pub.get("domains", [])))
    obs_partial = 0.0 if pub.get("observation") == "full" else 1.0

    feats = [
        budget,
        depth_cap,
        n_slots,
        n_hidden_slots,
        n_hidden_slots / max(1.0, n_slots),
        n_act,
        n_off,
        float(len(reqs)),
        float(len(aff_costs)),
        min_req_cost,
        min_aff_cost,
        max_req_cost,
        mean_req_cost,
        budget - min_req_cost,
        perm_frac,
        pred_frac,
        n_dom,
        n_goal,
        obs_partial,
        float(strata.get("candidate_count", n_act)),
        math.log1p(float(strata.get("reachable_states", 1.0))),
        greedy_cover_prior,
    ] + [1.0 if lane == ln else 0.0 for ln in BANK_V5_LANES]

    return np.array(feats, dtype=np.float64), greedy_cover_prior, min_req_prior, n_hidden_slots


def load_bank_v5_splits(max_per_split_lane: int = 350):
    """Deterministically load family-grouped non-ABSTAIN (ACT/ASK) roots across 5 splits x 10 lanes."""
    splits = ("TRAIN", "DEV", "IID_AUDIT", "MECHANISM_TRANSFER", "JOINT_TRANSFER")
    out = {}
    for sp in splits:
        X_list, y_cost, y_depth, p_greedy, p_min, n_hid, lanes, modes, fams = [], [], [], [], [], [], [], [], []
        for ln in BANK_V5_LANES:
            d = BANK_V5_ROOT / sp / ln
            inp_p, tgt_p, met_p = d / "inputs.jsonl", d / "targets.jsonl", d / "metadata.jsonl"
            taken = 0
            # Keep family intact: stop once we cross max_per_split_lane at a family boundary
            last_fam = None
            with inp_p.open("r", encoding="utf-8") as fi, tgt_p.open("r", encoding="utf-8") as ft, met_p.open("r", encoding="utf-8") as fm:
                for tline in ft:
                    iline0 = fi.readline()
                    _ = fi.readline()  # view 1 shares root_id
                    mline = fm.readline()
                    tgt = json.loads(tline)
                    dec = tgt["decision"]
                    if dec["mode"] == "ABSTAIN" or dec["worst_case_cost"] is None:
                        continue
                    inp0 = json.loads(iline0)
                    meta = json.loads(mline)
                    fam = meta["family_id"]
                    if taken >= max_per_split_lane and fam != last_fam:
                        break
                    last_fam = fam
                    pub = json.loads(inp0["input_text"])
                    fv, gp, mp, nh = extract_bank_v5_public_features(pub, meta["strata"], ln)
                    X_list.append(fv)
                    y_cost.append(float(dec["worst_case_cost"]))
                    y_depth.append(float(dec["worst_case_depth"]))
                    p_greedy.append(gp)
                    p_min.append(mp)
                    n_hid.append(nh)
                    lanes.append(ln)
                    modes.append(dec["mode"])
                    fams.append(fam)
                    taken += 1
        out[sp] = {
            "X": np.vstack(X_list),
            "y_cost": np.array(y_cost, dtype=np.float64),
            "y_depth": np.array(y_depth, dtype=np.float64),
            "prior_greedy": np.array(p_greedy, dtype=np.float64),
            "prior_min": np.array(p_min, dtype=np.float64),
            "n_hidden": np.array(n_hid, dtype=np.float64),
            "lane": np.array(lanes),
            "mode": np.array(modes),
            "family_id": np.array(fams),
        }
    return out


# ==============================================================================
# Conformal Interval Helper Shared Across M1-A and M1-B
# ==============================================================================
def evaluate_interval_suite(
    X_tr: np.ndarray,
    y_tr: np.ndarray,
    X_cal: np.ndarray,
    y_cal: np.ndarray,
    eval_sets: dict,
    seed: int = 42,
    alpha: float = 0.10,
    z_gauss: float = 1.6448536269514722,
):
    X_tr_s, X_cal_s, *X_eval_s_list = standardize_with_missing_indicators(X_tr, X_cal, *[v["X"] for v in eval_sets.values()])
    eval_names = list(eval_sets.keys())

    # 1. Ridge + Split Conformal Ridge + Homoscedastic Gaussian Ridge
    r_tr, r_cal, *r_evs = fit_predict_ridge(X_tr_s, y_tr, X_cal_s, *X_eval_s_list, lam=15.0)
    s_resid_lin = float(np.std(y_tr - r_tr, ddof=1))
    q_ridge = conformal_quantile(np.abs(y_cal - r_cal), alpha=alpha)

    # 2. 5-MLP Ensemble (Raw Gaussian + Split Conformal + Normalized Conformal)
    (_, _), (m_cal, s_cal), *ms_evs = fit_predict_mlp_ensemble(
        X_tr_s, y_tr, X_cal_s, *X_eval_s_list, n_ens=5, hidden=48, epochs=110, lr=1e-2, wd=1e-3, seed=seed
    )
    q_mlp = conformal_quantile(np.abs(y_cal - m_cal), alpha=alpha)
    eps_ep = max(float(np.median(s_cal)) * 0.1, 1e-4)
    q_norm_mlp = conformal_quantile(np.abs(y_cal - m_cal) / (s_cal + eps_ep), alpha=alpha)

    # 3. CQR (Conformalized Quantile Regression MLP)
    _, (cqr_lo_c, _, cqr_hi_c), *cqr_evs = fit_predict_cqr_mlp(
        X_tr_s, y_tr, X_cal_s, *X_eval_s_list, hidden=64, epochs=150, lr=1e-2, wd=1e-3, seed=seed + 10
    )
    cqr_scores = np.maximum(cqr_lo_c - y_cal, y_cal - cqr_hi_c)
    q_cqr = conformal_quantile(cqr_scores, alpha=alpha)

    # 4. Heteroscedastic Gaussian MLP (Raw + Conformalized)
    _, (h_mu_c, h_sig_c), *het_evs = fit_predict_heteroscedastic_mlp(
        X_tr_s, y_tr, X_cal_s, *X_eval_s_list, hidden=64, epochs=150, lr=8e-3, wd=1e-3, seed=seed + 20
    )
    q_het = conformal_quantile(np.abs(y_cal - h_mu_c) / h_sig_c, alpha=alpha)

    results = {}
    for idx, name in enumerate(eval_names):
        ev = eval_sets[name]
        ye = ev["y"]
        r_e = r_evs[idx]
        m_e, s_e = ms_evs[idx]
        c_lo, c_med, c_hi = cqr_evs[idx]
        h_mu, h_sig = het_evs[idx]

        bands = {
            "Linear_Homoscedastic_Gaussian": (r_e - z_gauss * s_resid_lin, r_e + z_gauss * s_resid_lin),
            "Raw_5MLP_Gaussian": (m_e - z_gauss * s_e, m_e + z_gauss * s_e),
            "Split_Conformal_Ridge": (r_e - q_ridge, r_e + q_ridge),
            "Split_Conformal_MLP": (m_e - q_mlp, m_e + q_mlp),
            "Locally_Weighted_Conformal_MLP": (m_e - q_norm_mlp * (s_e + eps_ep), m_e + q_norm_mlp * (s_e + eps_ep)),
            "Raw_Quantile_MLP": (c_lo, c_hi),
            "CQR_MLP": (c_lo - q_cqr, c_hi + q_cqr),
            "Raw_Heteroscedastic_Gaussian_MLP": (h_mu - z_gauss * h_sig, h_mu + z_gauss * h_sig),
            "Conformal_Heteroscedastic_MLP": (h_mu - q_het * h_sig, h_mu + q_het * h_sig),
        }

        ev_res = {"n": int(len(ye)), "methods": {}, "point_mae": {}}
        ev_res["point_mae"] = {
            "Ridge": float(np.mean(np.abs(ye - r_e))),
            "MLP_Ensemble": float(np.mean(np.abs(ye - m_e))),
            "CQR_Median": float(np.mean(np.abs(ye - c_med))),
            "Heteroscedastic_Mu": float(np.mean(np.abs(ye - h_mu))),
        }
        strata = ev.get("strata")
        for mname, (lo, hi) in bands.items():
            summary = interval_metrics(ye, lo, hi, alpha=alpha)
            if strata is not None:
                by_st = {}
                for st_val in sorted(set(strata)):
                    mask = strata == st_val
                    if int(np.sum(mask)) >= 5:
                        by_st[str(st_val)] = interval_metrics(ye[mask], lo[mask], hi[mask], alpha=alpha)
                summary["by_stratum"] = by_st
            ev_res["methods"][mname] = summary
        results[name] = ev_res
    return results


# ==============================================================================
# M1-A: JEV CTG-01 Interval Calibration Across Shift Regimes
# ==============================================================================
def run_m1_ctg01(jev_rows, feat_cols):
    X_all = rows_to_matrix(jev_rows, feat_cols)
    y_norm = np.array([float(r["targets"]["target_delta_norm_margin"]) for r in jev_rows], dtype=np.float64)
    y_nll = np.array([float(r["targets"]["target_delta_nll"]) for r in jev_rows], dtype=np.float64)
    rec_hosts = np.array([r["recipient_host"] for r in jev_rows])
    don_hosts = np.array([r["donor_host"] for r in jev_rows])
    folds = np.array([r["fold"] for r in jev_rows])
    ops = np.array([r["operator_family"] for r in jev_rows])
    weak = np.array(["weak" if float(r["features"]["rec_stratum_weak"]) > 0.5 else "strong" for r in jev_rows])

    # 1. Recipient-disjoint split (host-disjoint train / cal / test across all 5,598 JEV rows)
    h_fold = host_kfold_split(rec_hosts, k=5, seed=11)
    tr_m = h_fold < 3
    cal_m = h_fold == 3
    te_m = h_fold == 4

    # 2. Doubly-unseen split (disjoint donor & recipient hosts; exclude donor_host=None baselines/FT from doubly-unseen)
    all_hosts = sorted({str(h) for h in list(rec_hosts) + list(don_hosts) if h is not None})
    rng = random.Random(22)
    rng.shuffle(all_hosts)
    n_h = len(all_hosts)
    tr_hosts = set(all_hosts[: int(0.55 * n_h)])
    cal_hosts = set(all_hosts[int(0.55 * n_h) : int(0.75 * n_h)])
    te_hosts = set(all_hosts[int(0.75 * n_h) :])
    d_tr_m = np.array([(d is not None and str(r) in tr_hosts and str(d) in tr_hosts) for r, d in zip(rec_hosts, don_hosts)])
    d_cal_m = np.array([(d is not None and str(r) in cal_hosts and str(d) in cal_hosts) for r, d in zip(rec_hosts, don_hosts)])
    d_te_m = np.array([(d is not None and str(r) in te_hosts and str(d) in te_hosts) for r, d in zip(rec_hosts, don_hosts)])

    # 3. Cross-fold (FoldA -> FoldB) with host-disjoint cal inside FoldA
    fa_m = folds == "FoldA_exp_resp_to_sal_vib"
    fb_m = folds == "FoldB_sal_vib_to_exp_resp"
    fa_h = host_kfold_split(rec_hosts, k=4, seed=33)
    fa_tr_m = fa_m & (fa_h < 3)
    fa_cal_m = fa_m & (fa_h == 3)

    # 4. LOO-Operator: hold out JEV_D3_DoseBounded completely from train/cal
    loo_te_m = ops == "JEV_D3_DoseBounded"
    loo_h = host_kfold_split(rec_hosts, k=4, seed=44)
    loo_tr_m = (~loo_te_m) & (loo_h < 3)
    loo_cal_m = (~loo_te_m) & (loo_h == 3)

    m1_a = {}
    for target_name, y_vec in (("target_delta_norm_margin", y_norm), ("target_delta_nll", y_nll)):
        res_unseen_rec = evaluate_interval_suite(
            X_all[tr_m], y_vec[tr_m], X_all[cal_m], y_vec[cal_m],
            {"Unseen_Recipient": {"X": X_all[te_m], "y": y_vec[te_m], "strata": weak[te_m]}},
            seed=42,
        )["Unseen_Recipient"]

        res_doubly = evaluate_interval_suite(
            X_all[d_tr_m], y_vec[d_tr_m], X_all[d_cal_m], y_vec[d_cal_m],
            {"Doubly_Unseen": {"X": X_all[d_te_m], "y": y_vec[d_te_m], "strata": weak[d_te_m]}},
            seed=52,
        )["Doubly_Unseen"]

        res_cross = evaluate_interval_suite(
            X_all[fa_tr_m], y_vec[fa_tr_m], X_all[fa_cal_m], y_vec[fa_cal_m],
            {"Cross_Fold_A_to_B": {"X": X_all[fb_m], "y": y_vec[fb_m], "strata": weak[fb_m]}},
            seed=62,
        )["Cross_Fold_A_to_B"]

        res_loo = evaluate_interval_suite(
            X_all[loo_tr_m], y_vec[loo_tr_m], X_all[loo_cal_m], y_vec[loo_cal_m],
            {"LOO_Operator_DoseBounded": {"X": X_all[loo_te_m], "y": y_vec[loo_te_m], "strata": weak[loo_te_m]}},
            seed=72,
        )["LOO_Operator_DoseBounded"]

        m1_a[target_name] = {
            "Unseen_Recipient": res_unseen_rec,
            "Doubly_Unseen": res_doubly,
            "Cross_Fold_A_to_B": res_cross,
            "LOO_Operator_DoseBounded": res_loo,
        }
    return m1_a


# ==============================================================================
# M1-B: BANK-v5 Bounded Inquiry (Deterministic vs Homoscedastic vs Heteroscedastic)
# ==============================================================================
def run_m1_b_bank_v5(bv5):
    tr, cal, iid, mech, joint = bv5["TRAIN"], bv5["DEV"], bv5["IID_AUDIT"], bv5["MECHANISM_TRANSFER"], bv5["JOINT_TRANSFER"]
    rng = np.random.default_rng(2026)

    def make_stratum(d):
        nh = d["n_hidden"]
        return np.array(["h_0_1" if v <= 1 else ("h_2" if v == 2 else "h_3plus") for v in nh])

    noise_regimes = {}
    for regime in ("Deterministic_Sigma0", "Controlled_Homoscedastic_0p5", "Controlled_Heteroscedastic_Slots"):
        def perturb(d):
            y = d["y_cost"].copy()
            if regime == "Deterministic_Sigma0":
                return y
            if regime == "Controlled_Homoscedastic_0p5":
                return y + rng.normal(0.0, 0.50, size=len(y))
            sig = 0.20 + 0.35 * np.maximum(0.0, d["n_hidden"])
            return y + rng.normal(0.0, sig)

        y_tr = perturb(tr)
        y_cal = perturb(cal)
        eval_sets = {
            "IID_AUDIT": {"X": iid["X"], "y": perturb(iid), "strata": make_stratum(iid)},
            "MECHANISM_TRANSFER": {"X": mech["X"], "y": perturb(mech), "strata": make_stratum(mech)},
            "JOINT_TRANSFER": {"X": joint["X"], "y": perturb(joint), "strata": make_stratum(joint)},
        }
        noise_regimes[regime] = evaluate_interval_suite(tr["X"], y_tr, cal["X"], y_cal, eval_sets, seed=101)
    return noise_regimes


# ==============================================================================
# M2: Structural Magnitude & Regime Extrapolation (JEV Dose + BANK-v5 Cost/Depth)
# ==============================================================================
def run_m2_extrapolation(jev_rows, all_feat_cols, stage_a_cols, bv5):
    # --- M2-A: JEV Dose-Magnitude Extrapolation (train <= 0.50 -> test 0.75 & 1.00, host-disjoint) ---
    db_rows = [r for r in jev_rows if r["operator_family"] == "JEV_D3_DoseBounded" and r["arm"] in ("Dose-0.00", "Dose-0.25", "Dose-0.50", "Dose-0.75", "Dose-1.00")]
    doses = np.array([float(r["features"]["dose_alpha"]) for r in db_rows], dtype=np.float64)
    rec_hosts = np.array([r["recipient_host"] for r in db_rows])
    h_fold = host_kfold_split(rec_hosts, k=4, seed=91)
    y_norm = np.array([float(r["targets"]["target_delta_norm_margin"]) for r in db_rows], dtype=np.float64)
    y_nll = np.array([float(r["targets"]["target_delta_nll"]) for r in db_rows], dtype=np.float64)

    # Analytical Stage A structural basis: dose_alpha * rec_stratum_weak_weight * don_src_S_norm_delta (scalar proportionality fit on train)
    don_delta = np.array([float(r["features"]["don_src_S_norm_delta"] or 0.0) for r in db_rows], dtype=np.float64)
    src_fit_norm = np.array([float(r["features"]["src_fit_gain_norm"] or 0.0) for r in db_rows], dtype=np.float64)
    src_fit_nll = np.array([float(r["features"]["src_fit_nll_delta"] or 0.0) for r in db_rows], dtype=np.float64)

    m2_a = {}
    for stage_label, cols in (("StageA_PreCompile", stage_a_cols), ("StageB_PostCompile", all_feat_cols)):
        X_full = rows_to_matrix(db_rows, cols)
        stage_out = {}
        for tname, y_vec in (("target_delta_norm_margin", y_norm), ("target_delta_nll", y_nll)):
            oof_idx = []
            oof_preds = defaultdict(list)
            for f in range(4):
                tr_m = (h_fold != f) & (doses <= 0.50 + 1e-9)
                te_m = (h_fold == f) & (doses >= 0.75 - 1e-9)
                X_tr_s, X_te_s = standardize_with_missing_indicators(X_full[tr_m], X_full[te_m])

                # Analytical scaling prior
                if stage_label == "StageA_PreCompile":
                    basis = doses * don_delta
                else:
                    basis = src_fit_norm if tname == "target_delta_norm_margin" else src_fit_nll
                b_tr, b_te = basis[tr_m], basis[te_m]
                c_hat = float(np.dot(b_tr, y_vec[tr_m]) / (np.dot(b_tr, b_tr) + 1e-8))
                prior_tr = c_hat * b_tr
                prior_te = c_hat * b_te

                _, u_ridge = fit_predict_ridge(X_tr_s, y_vec[tr_m], X_te_s, lam=15.0)
                _, u_gbdt = fit_predict_boosted_trees(X_tr_s, y_vec[tr_m], X_te_s, n_estimators=35, max_depth=3)
                _, (u_mlp, _) = fit_predict_mlp_ensemble(X_tr_s, y_vec[tr_m], X_te_s, n_ens=5, hidden=48, epochs=110, seed=42 + f)

                res_tr = y_vec[tr_m] - prior_tr
                _, res_ridge = fit_predict_ridge(X_tr_s, res_tr, X_te_s, lam=25.0)
                _, (res_mlp, _) = fit_predict_mlp_ensemble(X_tr_s, res_tr, X_te_s, n_ens=5, hidden=48, epochs=110, seed=82 + f)

                oof_idx.append(np.where(te_m)[0])
                oof_preds["Analytical_Zero_Prior"].append(np.zeros(len(prior_te)))
                oof_preds["Analytical_Linear_Dose_Scaling"].append(prior_te)
                oof_preds["Unconstrained_Ridge"].append(u_ridge)
                oof_preds["Unconstrained_BoostedTrees"].append(u_gbdt)
                oof_preds["Unconstrained_MLP"].append(u_mlp)
                oof_preds["Structural_Prior_Plus_Ridge_Residual"].append(prior_te + res_ridge)
                oof_preds["Structural_Prior_Plus_MLP_Residual"].append(prior_te + res_mlp)

            cat_idx = np.concatenate(oof_idx)
            y_eval = y_vec[cat_idx]
            d_eval = doses[cat_idx]
            t_res = {"overall_high_dose": {}, "dose_0p75": {}, "dose_1p00": {}}
            for mname, plist in oof_preds.items():
                yp = np.concatenate(plist)
                t_res["overall_high_dose"][mname] = regression_metrics(y_eval, yp)
                m75 = np.abs(d_eval - 0.75) < 1e-6
                m100 = np.abs(d_eval - 1.00) < 1e-6
                t_res["dose_0p75"][mname] = regression_metrics(y_eval[m75], yp[m75])
                t_res["dose_1p00"][mname] = regression_metrics(y_eval[m100], yp[m100])
            stage_out[tname] = t_res
        m2_a[stage_label] = stage_out

    # --- M2-B: BANK-v5 Cost-Magnitude & Depth Extrapolation (train cost <= 1 -> test cost >= 2) ---
    tr, iid, mech, joint = bv5["TRAIN"], bv5["IID_AUDIT"], bv5["MECHANISM_TRANSFER"], bv5["JOINT_TRANSFER"]
    tr_low_m = tr["y_cost"] <= 1.0 + 1e-9
    eval_slices = {
        "IID_AUDIT_HighCost_ge2": (iid, iid["y_cost"] >= 2.0 - 1e-9),
        "MECHANISM_TRANSFER_HighCost_ge2": (mech, mech["y_cost"] >= 2.0 - 1e-9),
        "JOINT_TRANSFER_All_ACT_ASK": (joint, np.ones(len(joint["y_cost"]), dtype=bool)),
    }

    ev_Xs = [d["X"][m] for d, m in eval_slices.values()]
    X_tr_s, *X_ev_s = standardize_with_missing_indicators(tr["X"][tr_low_m], *ev_Xs)
    y_tr_low = tr["y_cost"][tr_low_m]
    p_tr_low = tr["prior_greedy"][tr_low_m]

    _, *u_ridges = fit_predict_ridge(X_tr_s, y_tr_low, *X_ev_s, lam=15.0)
    _, *u_gbdts = fit_predict_boosted_trees(X_tr_s, y_tr_low, *X_ev_s, n_estimators=35, max_depth=3)
    _, *u_mlps = fit_predict_mlp_ensemble(X_tr_s, y_tr_low, *X_ev_s, n_ens=5, hidden=48, epochs=110, seed=505)

    res_tr_low = y_tr_low - p_tr_low
    _, *r_ridges = fit_predict_ridge(X_tr_s, res_tr_low, *X_ev_s, lam=25.0)
    _, *r_mlps = fit_predict_mlp_ensemble(X_tr_s, res_tr_low, *X_ev_s, n_ens=5, hidden=48, epochs=110, seed=606)

    m2_b = {"train_low_cost_n": int(np.sum(tr_low_m)), "train_max_cost": float(np.max(y_tr_low))}
    for k, (sname, (d, m)) in enumerate(eval_slices.items()):
        ye = d["y_cost"][m]
        gp = d["prior_greedy"][m]
        mp = d["prior_min"][m]
        preds = {
            "Analytical_MinReq_LowerBound": mp,
            "Analytical_GreedyCover_Prior": gp,
            "Unconstrained_Ridge": u_ridges[k],
            "Unconstrained_BoostedTrees": u_gbdts[k],
            "Unconstrained_MLP": u_mlps[k][0],
            "Analytical_GreedyCover_Plus_Ridge_Residual": gp + r_ridges[k],
            "Analytical_GreedyCover_Plus_MLP_Residual": gp + r_mlps[k][0],
        }
        m2_b[sname] = {mn: regression_metrics(ye, yp) for mn, yp in preds.items()}

    return {"M2_A_JEV_DoseExtrapolation": m2_a, "M2_B_BANKv5_CostExtrapolation": m2_b}


# ==============================================================================
# M3-A: Selective Forecasting (AURC) & OOD Competence Detection
# ==============================================================================
def compute_competence_metrics(X_tr_s: np.ndarray, y_tr: np.ndarray, X_id_s: np.ndarray, y_id: np.ndarray, extra_ood_sets: dict, seed: int = 303):
    # Train 5-MLP, CQR, Hetero-MLP on proper train
    (m_tr, _), (m_id, s_id), *ms_ood = fit_predict_mlp_ensemble(
        X_tr_s, y_tr, X_id_s, *extra_ood_sets.values(), n_ens=5, hidden=48, epochs=110, seed=seed
    )
    _, (c_lo_id, _, c_hi_id), *cqr_ood = fit_predict_cqr_mlp(
        X_tr_s, y_tr, X_id_s, *extra_ood_sets.values(), hidden=64, epochs=140, seed=seed + 1
    )
    _, (_, h_sig_id), *het_ood = fit_predict_heteroscedastic_mlp(
        X_tr_s, y_tr, X_id_s, *extra_ood_sets.values(), hidden=64, epochs=140, seed=seed + 2
    )

    # Out-of-fold error predictor using 3-fold split on X_tr_s
    n_tr = len(X_tr_s)
    oof_abs_err = np.zeros(n_tr, dtype=np.float64)
    fold_idx = np.arange(n_tr) % 3
    for f in range(3):
        tr_sub, va_sub = fold_idx != f, fold_idx == f
        _, pr_va = fit_predict_ridge(X_tr_s[tr_sub], y_tr[tr_sub], X_tr_s[va_sub], lam=15.0)
        oof_abs_err[va_sub] = np.abs(y_tr[va_sub] - pr_va)
    _, err_pred_id, *err_pred_ood = fit_predict_ridge(X_tr_s, oof_abs_err, X_id_s, *extra_ood_sets.values(), lam=30.0)

    # Regularized Mahalanobis distance & kNN distance (k=5) in standardized feature space
    cov = np.cov(X_tr_s, rowvar=False) + 0.5 * np.eye(X_tr_s.shape[1])
    inv_cov = np.linalg.inv(cov)
    mu_tr = np.mean(X_tr_s, axis=0)

    def maha_and_knn(X: np.ndarray, ref: np.ndarray):
        diff = X - mu_tr
        maha = np.sqrt(np.maximum(0.0, np.sum((diff @ inv_cov) * diff, axis=1)))
        # Compute KNN against deterministic subsample of up to 1200 train rows for speed
        sub = ref[:1200]
        # ||a - b||^2 = ||a||^2 + ||b||^2 - 2 a.b
        a2 = np.sum(X * X, axis=1, keepdims=True)
        b2 = np.sum(sub * sub, axis=1, keepdims=True).T
        d2 = np.maximum(0.0, a2 + b2 - 2.0 * (X @ sub.T))
        part = np.partition(d2, kth=min(4, d2.shape[1] - 1), axis=1)[:, :5]
        knn = np.sqrt(np.mean(part, axis=1))
        return maha, knn

    maha_id, knn_id = maha_and_knn(X_id_s, X_tr_s)

    id_err = np.abs(y_id - m_id)
    id_scores = {
        "Ensemble_Std": s_id,
        "CQR_Width": c_hi_id - c_lo_id,
        "Hetero_Sigma": h_sig_id,
        "Mahalanobis_Dist": maha_id,
        "KNN_Dist_5": knn_id,
        "Aux_OOF_Error_Predictor": np.maximum(0.0, err_pred_id),
    }

    # Selective risk-coverage on ID test set
    n_id = len(id_err)
    oracle_order = np.argsort(id_err)
    oracle_sorted = id_err[oracle_order]
    cov_grid = np.linspace(0.10, 1.0, 19)
    oracle_curve = [float(np.mean(oracle_sorted[: max(1, int(round(c * n_id)))])) for c in cov_grid]
    oracle_aurc = float(np.trapezoid(oracle_curve, cov_grid) / 0.90)

    rc_res = {"base_mae_100pct": float(np.mean(id_err)), "oracle_aurc": oracle_aurc, "scores": {}}
    for sname, sc in id_scores.items():
        order = np.argsort(sc)  # ascending uncertainty = most competent first
        err_ord = id_err[order]
        curve = [float(np.mean(err_ord[: max(1, int(round(c * n_id)))])) for c in cov_grid]
        aurc = float(np.trapezoid(curve, cov_grid) / 0.90)
        rc_res["scores"][sname] = {
            "aurc": aurc,
            "excess_aurc": aurc - oracle_aurc,
            "mae_at_50pct_cov": float(np.mean(err_ord[: max(1, int(round(0.50 * n_id)))])),
            "mae_at_70pct_cov": float(np.mean(err_ord[: max(1, int(round(0.70 * n_id)))])),
            "mae_at_80pct_cov": float(np.mean(err_ord[: max(1, int(round(0.80 * n_id)))])),
            "spearman_with_abs_error": spearman_corr(sc, id_err),
        }

    # OOD detection AUROC (ID = 0, OOD = 1)
    ood_res = {}
    for k, (oname, X_ood_s) in enumerate(extra_ood_sets.items()):
        maha_o, knn_o = maha_and_knn(X_ood_s, X_tr_s)
        ood_scores = {
            "Ensemble_Std": ms_ood[k][1],
            "CQR_Width": cqr_ood[k][2] - cqr_ood[k][0],
            "Hetero_Sigma": het_ood[k][1],
            "Mahalanobis_Dist": maha_o,
            "KNN_Dist_5": knn_o,
            "Aux_OOF_Error_Predictor": np.maximum(0.0, err_pred_ood[k]),
        }
        y_bin = np.concatenate([np.zeros(n_id, dtype=np.int64), np.ones(len(X_ood_s), dtype=np.int64)])
        ood_res[oname] = {sn: auroc_exact(y_bin, np.concatenate([id_scores[sn], ood_scores[sn]])) for sn in ood_scores}

    return {"selective_risk_coverage": rc_res, "ood_detection_auroc": ood_res}


def run_m3_a_competence(jev_rows, lfm3_rows, all_feat_cols, bv5):
    # 1. JEV Unseen_Recipient vs LOO_Operator
    X_all = rows_to_matrix(jev_rows, all_feat_cols)
    y_norm = np.array([float(r["targets"]["target_delta_norm_margin"]) for r in jev_rows], dtype=np.float64)
    rec_hosts = np.array([r["recipient_host"] for r in jev_rows])
    ops = np.array([r["operator_family"] for r in jev_rows])
    non_db = ops != "JEV_D3_DoseBounded"
    h_fold = host_kfold_split(rec_hosts, k=5, seed=11)
    tr_m = non_db & (h_fold < 4)
    id_m = non_db & (h_fold == 4)
    ood_m = ~non_db

    X_tr_s, X_id_s, X_ood_s = standardize_with_missing_indicators(X_all[tr_m], X_all[id_m], X_all[ood_m])
    jev_comp = compute_competence_metrics(X_tr_s, y_norm[tr_m], X_id_s, y_norm[id_m], {"LOO_JEV_D3_DoseBounded": X_ood_s}, seed=303)

    # 2. Cross-substrate OOD detection on the exact 6 shared JEV/LFM3 columns
    shared6 = [c for c in all_feat_cols if all(r["features"].get(c) is not None for r in lfm3_rows) and any(r["features"].get(c) is not None for r in jev_rows[:50])]
    # Restrict to clean numeric shared features actually present in both
    shared6 = [c for c in ("dose_alpha", "is_negative_sign", "rec_denom_src", "rec_S_norm_src", "don_src_S_norm_delta", "align_cos_proc") if c in all_feat_cols]
    X_j = rows_to_matrix(jev_rows, shared6)
    X_l = rows_to_matrix(lfm3_rows, shared6)
    Xj_tr, Xj_id, Xl_ood = standardize_with_missing_indicators(X_j[h_fold < 4], X_j[h_fold == 4], X_l)
    cross_sub_comp = compute_competence_metrics(Xj_tr, y_norm[h_fold < 4], Xj_id, y_norm[h_fold == 4], {"LFM3_CrossSubstrate_OOD": Xl_ood}, seed=404)

    # 3. BANK-v5 IID_AUDIT vs MECHANISM_TRANSFER & JOINT_TRANSFER
    tr, iid, mech, joint = bv5["TRAIN"], bv5["IID_AUDIT"], bv5["MECHANISM_TRANSFER"], bv5["JOINT_TRANSFER"]
    Xb_tr, Xb_id, Xb_mech, Xb_joint = standardize_with_missing_indicators(tr["X"], iid["X"], mech["X"], joint["X"])
    bv5_comp = compute_competence_metrics(
        Xb_tr, tr["y_cost"], Xb_id, iid["y_cost"], {"MECHANISM_TRANSFER": Xb_mech, "JOINT_TRANSFER": Xb_joint}, seed=505
    )

    return {
        "JEV_Near_OOD": jev_comp,
        "JEV_vs_LFM3_CrossSubstrate_OOD": {"shared_features": shared6, **cross_sub_comp},
        "BANK_v5_Competence_and_OOD": bv5_comp,
    }


# ==============================================================================
# M3-B: Training-Population Sensitivity & Policy Stabilization (C1 Follow-up)
# ==============================================================================
def run_m3_b_policy_stability():
    c1 = json.loads(C1_DEV_PATH.read_text(encoding="utf-8"))
    rows_05 = c1["rows_by_action"]["Dose-0.50"]
    rows_10 = c1["rows_by_action"]["Dose-1.00"]
    assert len(rows_05) == len(rows_10) == 126

    # Align pairs
    unit_ids = []
    rec_hosts = []
    don_hosts = []
    u05 = np.zeros(len(rows_05), dtype=np.float64)
    u10 = np.zeros(len(rows_05), dtype=np.float64)
    rec_margin = np.zeros(len(rows_05), dtype=np.float64)
    cat05 = np.zeros(len(rows_05), dtype=np.float64)
    cat10 = np.zeros(len(rows_05), dtype=np.float64)

    # Pre-compile + post-compile differential features between Dose-1.00 and Dose-0.50
    feat_keys = sorted([k for k, v in rows_10[0]["features"].items() if k != "lfm3_pre_gap_6h_f1_pp"])
    X_list = []
    for i, (r05, r10) in enumerate(zip(rows_05, rows_10)):
        assert r05["donor_host"] == r10["donor_host"] and r05["recipient_host"] == r10["recipient_host"]
        unit_ids.append((r10["donor_host"], r10["recipient_host"]))
        don_hosts.append(r10["donor_host"])
        rec_hosts.append(r10["recipient_host"])
        t05, t10 = r05["targets"], r10["targets"]
        c05 = float(t05["target_cat_Sn_or_nll"])
        c10 = float(t10["target_cat_Sn_or_nll"])
        cat05[i], cat10[i] = c05, c10
        u05[i] = float(t05["target_delta_norm_margin"]) - 5.0 * c05
        u10[i] = float(t10["target_delta_norm_margin"]) - 5.0 * c10
        rec_margin[i] = float(r10["features"]["rec_S_norm_src"])
        row_v = [float(r10["features"][k]) if r10["features"][k] is not None else np.nan for k in feat_keys] + [
            float((r10["features"]["src_fit_gain_norm"] or 0.0) - (r05["features"]["src_fit_gain_norm"] or 0.0)),
            float((r10["features"]["src_fit_nll_delta"] or 0.0) - (r05["features"]["src_fit_nll_delta"] or 0.0)),
            float((r10["features"]["rel_weight_edit_norm"] or 0.0) - (r05["features"]["rel_weight_edit_norm"] or 0.0)),
        ]
        X_list.append(row_v)

    X_raw = np.array(X_list, dtype=np.float64)
    delta_u = u10 - u05  # Positive => Dose-1.00 strictly better than Dose-0.50 at 5:1 regime
    rec_hosts_arr = np.array(rec_hosts)
    don_hosts_arr = np.array(don_hosts)
    single_fold_donors = set(c1["single_fold_dev_donor_hosts"])
    balanced_mask = np.array([r not in single_fold_donors for r in rec_hosts_arr])

    def fit_arm_d(tr_idx, te_idx):
        # Arm D chooses Dose-1.00 iff rec_margin <= tau_margin (search grid minimizing empirical 5:1 risk on train)
        best_tau = float(np.median(rec_margin[tr_idx]))
        best_u = -1e18
        for q in np.linspace(0.1, 0.9, 17):
            tau = float(np.quantile(rec_margin[tr_idx], q))
            act = (rec_margin[tr_idx] <= tau).astype(np.float64)
            eu = float(np.mean(u05[tr_idx] + act * delta_u[tr_idx]))
            if eu > best_u:
                best_u = eu
                best_tau = tau
        return (rec_margin[te_idx] <= best_tau).astype(np.int64)

    def fit_arm_h_variants(tr_idx, te_idx, seed=0):
        X_tr, X_te = standardize_with_missing_indicators(X_raw[tr_idx], X_raw[te_idx])
        du_tr = delta_u[tr_idx]
        c10_tr = cat10[tr_idx]

        # 1. Unstabilized Arm H (lightly regularized Ridge on delta_U + LogReg P(cat10))
        _, pred_du_raw = fit_predict_ridge(X_tr, du_tr, X_te, lam=1.0)
        pcat_raw = fit_predict_logreg_fast(X_tr, c10_tr, X_te, l2=0.5)
        act_unstab = ((pred_du_raw - 0.5 * pcat_raw) > 0.0).astype(np.int64)

        # 2. Shrinkage-Regularized + Winsorized Arm H
        lo_w, hi_w = np.quantile(du_tr, [0.05, 0.95])
        du_win = np.clip(du_tr, lo_w, hi_w)
        _, pred_du_shrink = fit_predict_ridge(X_tr, du_win, X_te, lam=35.0)
        act_shrink = (pred_du_shrink > 0.0).astype(np.int64)

        # 3. Host-Block Bagged Arm H (K = 15 recipient-host-block resamples) + 4. Conformal/Bootstrap LCB Gate
        rng = np.random.default_rng(seed + 77)
        host_to_pos = defaultdict(list)
        for pos, gi in enumerate(tr_idx):
            host_to_pos[rec_hosts_arr[gi]].append(pos)
        host_keys = sorted(host_to_pos.keys())

        bag_preds = []
        for _b in range(15):
            sampled_h = rng.choice(host_keys, size=len(host_keys), replace=True)
            b_local = [p for h in sampled_h for p in host_to_pos[h]]
            if len(b_local) < 8:
                b_local = list(range(len(tr_idx)))
            b_arr = np.array(b_local, dtype=np.int64)
            Xb_s, Xte_b = standardize_with_missing_indicators(X_raw[tr_idx][b_arr], X_raw[te_idx])
            _, pb = fit_predict_ridge(Xb_s, np.clip(du_tr[b_arr], lo_w, hi_w), Xte_b, lam=20.0)
            bag_preds.append(pb)
        bag_mat = np.vstack(bag_preds)  # [15, N_te]
        bag_mean = np.mean(bag_mat, axis=0)
        bag_se = np.std(bag_mat, axis=0, ddof=1)
        act_bagged = (bag_mean > 0.0).astype(np.int64)
        act_conformal_lcb = ((bag_mean - 0.50 * bag_se) > 0.0).astype(np.int64)

        return {
            "Arm_H_Unstabilized": act_unstab,
            "Arm_H_Shrinkage": act_shrink,
            "Arm_H_Bagged": act_bagged,
            "Arm_H_Conformal_LCB": act_conformal_lcb,
        }

    # --- Test 1: Exact Two-Host Perturbation (126 full vs 124 balanced via recipient-host 4-fold CV) ---
    rng_cv = random.Random(19)
    bal_hosts = sorted(set(rec_hosts_arr[balanced_mask]))
    rng_cv.shuffle(bal_hosts)
    k_cv = 4
    folds_cv = [set(bal_hosts[i::k_cv]) for i in range(k_cv)]

    def run_cohort_eval(include_extra_two: bool):
        acts = defaultdict(lambda: np.zeros(126, dtype=np.int64))
        eval_mask = np.zeros(126, dtype=bool)
        for fold_i, test_h in enumerate(folds_cv):
            te_m = balanced_mask & np.array([r in test_h for r in rec_hosts_arr])
            tr_m = np.array([r not in test_h for r in rec_hosts_arr])
            if not include_extra_two:
                tr_m = tr_m & balanced_mask
            tr_idx = np.where(tr_m)[0]
            te_idx = np.where(te_m)[0]
            if len(te_idx) == 0:
                continue
            eval_mask[te_idx] = True
            acts["Arm_D_RecMargin"][te_idx] = fit_arm_d(tr_idx, te_idx)
            hv = fit_arm_h_variants(tr_idx, te_idx, seed=100 + fold_i)
            for k, v in hv.items():
                acts[k][te_idx] = v
        idx_e = np.where(eval_mask)[0]
        summary = {"n_common_eval_units": int(len(idx_e)), "policies": {}}
        for p, a in acts.items():
            ae = a[idx_e]
            ue = u05[idx_e] + ae * delta_u[idx_e]
            summary["policies"][p] = {
                "mean_utility_5to1": float(np.mean(ue)),
                "dose_100_rate": float(np.mean(ae)),
                "actions": ae.tolist(),
            }
        u_d = summary["policies"]["Arm_D_RecMargin"]["mean_utility_5to1"]
        for p in summary["policies"]:
            summary["policies"][p]["advantage_vs_ArmD"] = summary["policies"][p]["mean_utility_5to1"] - u_d
        return summary

    eval_with_126 = run_cohort_eval(include_extra_two=True)
    eval_with_124 = run_cohort_eval(include_extra_two=False)
    two_host_shift = {}
    for p in eval_with_126["policies"]:
        a126 = np.array(eval_with_126["policies"][p]["actions"])
        a124 = np.array(eval_with_124["policies"][p]["actions"])
        adv126 = eval_with_126["policies"][p]["advantage_vs_ArmD"]
        adv124 = eval_with_124["policies"][p]["advantage_vs_ArmD"]
        two_host_shift[p] = {
            "adv_vs_ArmD_with_126_train": adv126,
            "adv_vs_ArmD_with_124_train": adv124,
            "advantage_shift": adv124 - adv126,
            "action_flip_rate_on_common_units": float(np.mean(a126 != a124)),
        }

    # --- Test 2: B = 40 Random ~15%-Host-Drop Training Perturbations on Common Untouched Test Fold ---
    fixed_te_h = set(bal_hosts[: len(bal_hosts) // 2])
    common_te_idx = np.where(balanced_mask & np.array([r in fixed_te_h for r in rec_hosts_arr]))[0]
    pool_tr_idx = np.where(np.array([r not in fixed_te_h for r in rec_hosts_arr]))[0]
    pool_hosts = sorted(set(rec_hosts_arr[pool_tr_idx]))

    rng_p = random.Random(2027)
    B = 40
    n_drop = max(2, int(round(0.15 * len(pool_hosts))))
    hist_actions = defaultdict(list)
    hist_utilities = defaultdict(list)
    for b in range(B):
        dropped = set(rng_p.sample(pool_hosts, n_drop))
        b_tr_idx = np.array([gi for gi in pool_tr_idx if rec_hosts_arr[gi] not in dropped], dtype=np.int64)
        a_d = fit_arm_d(b_tr_idx, common_te_idx)
        hv = fit_arm_h_variants(b_tr_idx, common_te_idx, seed=500 + b)
        all_p = {"Arm_D_RecMargin": a_d, **hv}
        for pname, act in all_p.items():
            hist_actions[pname].append(act)
            hist_utilities[pname].append(float(np.mean(u05[common_te_idx] + act * delta_u[common_te_idx])))

    perturb_summary = {"B": B, "n_common_test_units": int(len(common_te_idx)), "n_hosts_dropped_per_run": n_drop, "policies": {}}
    u_d_arr = np.array(hist_utilities["Arm_D_RecMargin"])
    for pname in hist_utilities:
        amat = np.vstack(hist_actions[pname])  # [B, N_te]
        uarr = np.array(hist_utilities[pname])
        # Expected pairwise disagreement rate across two random training perturbations: 2 * p * (1 - p) * B/(B-1)
        p_unit = np.mean(amat, axis=0)
        pairwise_flip = float(np.mean(2.0 * p_unit * (1.0 - p_unit) * (B / max(1, B - 1))))
        adv_arr = uarr - u_d_arr
        perturb_summary["policies"][pname] = {
            "utility_mean": float(np.mean(uarr)),
            "utility_std": float(np.std(uarr, ddof=1)),
            "utility_p10": float(np.quantile(uarr, 0.10)),
            "adv_vs_ArmD_mean": float(np.mean(adv_arr)),
            "adv_vs_ArmD_p10": float(np.quantile(adv_arr, 0.10)),
            "win_rate_vs_ArmD": float(np.mean(adv_arr > 0)),
            "pairwise_action_flip_rate": pairwise_flip,
        }

    return {
        "exact_two_host_perturbation_126_vs_124": two_host_shift,
        "random_host_drop_stress": perturb_summary,
    }


def main():
    t0 = time.time()
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    print("Loading CTG-01 and BANK-v5 DEV datasets...", flush=True)
    _, jev_rows, lfm3_rows, all_feat_cols, stage_a_cols = load_ctg01_data()
    bv5 = load_bank_v5_splits(max_per_split_lane=350)
    print(f"Loaded CTG-01 (JEV={len(jev_rows)}, LFM3={len(lfm3_rows)}) & BANK-v5 ({ {k: len(v['y_cost']) for k, v in bv5.items()} }) in {time.time()-t0:.1f}s", flush=True)

    t1 = time.time()
    m1_a = run_m1_ctg01(jev_rows, all_feat_cols)
    m1_b = run_m1_b_bank_v5(bv5)
    print(f"M1 complete in {time.time()-t1:.1f}s", flush=True)

    t2 = time.time()
    m2 = run_m2_extrapolation(jev_rows, all_feat_cols, stage_a_cols, bv5)
    print(f"M2 complete in {time.time()-t2:.1f}s", flush=True)

    t3 = time.time()
    m3_a = run_m3_a_competence(jev_rows, lfm3_rows, all_feat_cols, bv5)
    m3_b = run_m3_b_policy_stability()
    print(f"M3 complete in {time.time()-t3:.1f}s", flush=True)

    report = {
        "schema": "kammi.bank_v5.methodology-suite/v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "scope": "DEVELOPMENTAL_ONLY_ZERO_SEALED_CONTACT",
        "elapsed_sec": float(time.time() - t0),
        "datasets": {
            "ctg01_jev_rows": len(jev_rows),
            "ctg01_lfm3_rows": len(lfm3_rows),
            "c1_harmonized_dev_units": 126,
            "bank_v5_sampled_roots_per_split": {k: int(len(v["y_cost"])) for k, v in bv5.items()},
        },
        "M1_Calibration": {
            "M1_A_JEV_CTG01": m1_a,
            "M1_B_BANK_v5_Noise_Separation": m1_b,
        },
        "M2_Structural_Extrapolation": m2,
        "M3_Competence_and_Policy_Stability": {
            "M3_A_Selective_Forecasting_and_OOD": m3_a,
            "M3_B_C1_Training_Population_Policy_Stability": m3_b,
        },
    }

    out_path = OUT_DIR / "bank-v5-methodology-results-v01.json"
    out_path.write_text(json.dumps(report, indent=2), encoding="utf-8")

    manifest = {
        "schema": "kammi.bank_v5.methodology-manifest/v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "inputs": {
            "ctg-01-canonical-table-v01.json": {"path": str(CTG_PATH), "sha256": sha256_file(CTG_PATH)},
            "c1-harmonized-dev-table-v01.json": {"path": str(C1_DEV_PATH), "sha256": sha256_file(C1_DEV_PATH)},
        },
        "outputs": {
            "bank-v5-methodology-results-v01.json": {
                "path": str(out_path),
                "bytes": out_path.stat().st_size,
                "sha256": sha256_file(out_path),
            }
        },
    }
    m_path = OUT_DIR / "bank-v5-methodology-manifest-v01.json"
    m_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")

    print(f"BANK_V5_METHODOLOGY_OK total_sec={time.time()-t0:.1f}")
    print(f"results={out_path} sha256={manifest['outputs']['bank-v5-methodology-results-v01.json']['sha256']}")
    print(f"manifest={m_path} sha256={sha256_file(m_path)}")


if __name__ == "__main__":
    main()
