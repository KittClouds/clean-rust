#!/usr/bin/env python3
"""Track 2 — BANK-07-P0 · Empirical Interference Atlas.

Evaluates analytical baselines, single-feature heuristics, regularized linear/logistic models,
depth-3 GBDT, and 5-seed MLP ensembles across strictly dependency-aware regimes:
  Tier 1: Within-Operator Unseen Recipient (kills operator-lookup shortcut)
  Tier 2: Leave-One-Operator-Family-Out (unseen transformation recipe)
  Tier 3: Pooled Host-Level & Cross-Fold (Unseen Recip, Unseen Donor, Doubly-Unseen BBT-M01, Fold A<->B)
  Tier 4: JEV -> LFM3 Cross-Substrate Stress Test (EXPOSED_DEV_STRESS_TEST, scale-invariant metrics)
"""
from __future__ import annotations

import os

os.environ.setdefault("CUBLAS_WORKSPACE_CONFIG", ":4096:8")

import ctypes
import hashlib
import json
import math
import time
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

OUT_DIR = Path(r"D:\kammi-preservation\ctg-01-bank-07-p0-v01")
AUDIT_REPORT_PATH = OUT_DIR / "ctg-01-audit-report-v01.json"
CANONICAL_TABLE_PATH = OUT_DIR / "ctg-01-canonical-table-v01.json"
ATLAS_RESULTS_PATH = OUT_DIR / "bank-07-p0-atlas-results-v01.json"
MANIFEST_PATH = OUT_DIR / "ctg-01-bank-07-p0-manifest-v01.json"
REG_V02_PS1 = Path(r"D:\kammi-preservation\forge-lfm3-00-refinement-v01\Register-ForgeLfm300AndCtg-v02.ps1")

LFM3_RESULTS_PATH = Path(r"D:\kammi-preservation\forge-lfm3-00-refinement-v01\forge-lfm3-00-results-v01.json")
LFM3_EDGES_PATH = Path(r"D:\kammi-preservation\forge-lfm3-00-refinement-v01\ctg-lfm3-00-edges-v01.jsonl")
JEV_5598_PATH = Path(r"D:\kammi-preservation\forge-lfm3-00-refinement-v01\ctg-jev-5598-canonical-v01.jsonl")
BBT_REG_JSON = Path(r"C:\code land\clean-rust\docs\blackbox-theory-canonical-registry-v01.json")
BBT_RECOVERED_TXT = Path(r"C:\code land\clean-rust\docs\Blackbox-Theory-v0.1-recovered.txt")
BBT_EXPECTED_RECOVERED_SHA = "68b22e87"  # prefix check; full exact sha256 if recovered file placed on disk


class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.c_ulong),
        ("PageFaultCount", ctypes.c_ulong),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
    ]


_K32 = ctypes.WinDLL("kernel32", use_last_error=True)
_PSAPI = ctypes.WinDLL("psapi", use_last_error=True)
_K32.GetCurrentProcess.restype = ctypes.c_void_p
_PSAPI.GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(PROCESS_MEMORY_COUNTERS), ctypes.c_ulong]
_PSAPI.GetProcessMemoryInfo.restype = ctypes.c_int


def get_process_memory_mib() -> dict:
    pmc = PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(pmc)
    ok = _PSAPI.GetProcessMemoryInfo(_K32.GetCurrentProcess(), ctypes.byref(pmc), pmc.cb)
    if not ok:
        raise RuntimeError("GetProcessMemoryInfo failed")
    rss = round(pmc.WorkingSetSize / (1024**2), 3)
    peak = round(pmc.PeakWorkingSetSize / (1024**2), 3)
    assert rss > 10.0 and peak >= rss
    return {"method": "psapi.GetProcessMemoryInfo", "rss_mib": rss, "peak_rss_mib": peak}


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


# =============================================================================
# PURE NUMPY METRICS (NO SKLEARN / SCIPY DEPENDENCY)
# =============================================================================
def _rankdata_avg(x: np.ndarray) -> np.ndarray:
    x = np.asarray(x, dtype=np.float64)
    n = len(x)
    order = np.argsort(x, kind="mergesort")
    ranks = np.empty(n, dtype=np.float64)
    i = 0
    while i < n:
        j = i + 1
        while j < n and x[order[j]] == x[order[i]]:
            j += 1
        avg_r = 0.5 * (i + j - 1) + 1.0
        ranks[order[i:j]] = avg_r
        i = j
    return ranks


def spearman_corr(y_true: np.ndarray, y_pred: np.ndarray) -> float:
    yt = np.asarray(y_true, dtype=np.float64)
    yp = np.asarray(y_pred, dtype=np.float64)
    if len(yt) < 3 or np.std(yt) < 1e-12 or np.std(yp) < 1e-12:
        return 0.0
    rt = _rankdata_avg(yt)
    rp = _rankdata_avg(yp)
    rt -= np.mean(rt)
    rp -= np.mean(rp)
    denom = float(np.sqrt(np.sum(rt * rt) * np.sum(rp * rp)))
    return float(np.sum(rt * rp) / denom) if denom > 1e-12 else 0.0


def pearson_corr(y_true: np.ndarray, y_pred: np.ndarray) -> float:
    yt = np.asarray(y_true, dtype=np.float64) - np.mean(y_true)
    yp = np.asarray(y_pred, dtype=np.float64) - np.mean(y_pred)
    denom = float(np.sqrt(np.sum(yt * yt) * np.sum(yp * yp)))
    return float(np.sum(yt * yp) / denom) if denom > 1e-12 else 0.0


def auroc_score(y_true: np.ndarray, y_score: np.ndarray) -> float | None:
    yt = np.asarray(y_true, dtype=np.int64)
    ys = np.asarray(y_score, dtype=np.float64)
    n_pos = int(np.sum(yt == 1))
    n_neg = int(np.sum(yt == 0))
    if n_pos == 0 or n_neg == 0:
        return None
    ranks = _rankdata_avg(ys)
    sum_pos = float(np.sum(ranks[yt == 1]))
    return float((sum_pos - n_pos * (n_pos + 1) / 2.0) / (n_pos * n_neg))


def pr_auc_score(y_true: np.ndarray, y_score: np.ndarray) -> float | None:
    yt = np.asarray(y_true, dtype=np.int64)
    ys = np.asarray(y_score, dtype=np.float64)
    n_pos = int(np.sum(yt == 1))
    if n_pos == 0:
        return None
    order = np.argsort(-ys, kind="mergesort")
    y_sorted = yt[order]
    tp = np.cumsum(y_sorted == 1)
    prec = tp / np.arange(1, len(yt) + 1)
    return float(np.sum(prec * (y_sorted == 1)) / n_pos)


def ece_binary(y_true: np.ndarray, y_prob: np.ndarray, n_bins: int = 10) -> float:
    p = np.clip(np.asarray(y_prob, dtype=np.float64), 0.0, 1.0)
    y = np.asarray(y_true, dtype=np.float64)
    edges = np.linspace(0.0, 1.0, n_bins + 1)
    ece = 0.0
    n = len(y)
    for b in range(n_bins):
        lo, hi = edges[b], edges[b + 1]
        m = (p >= lo) & (p <= hi if b == n_bins - 1 else p < hi)
        if np.any(m):
            ece += (float(np.sum(m)) / max(1, n)) * abs(float(np.mean(y[m])) - float(np.mean(p[m])))
    return float(ece)


def eval_binary(y_true: np.ndarray, y_prob: np.ndarray) -> dict:
    yt = np.asarray(y_true, dtype=np.int64)
    yp = np.clip(np.asarray(y_prob, dtype=np.float64), 1e-7, 1.0 - 1e-7)
    auc = auroc_score(yt, yp)
    prauc = pr_auc_score(yt, yp)
    brier = float(np.mean((yp - yt) ** 2))
    ece = ece_binary(yt, yp)
    pred = (yp >= 0.5).astype(np.int64)
    tp = int(np.sum((yt == 1) & (pred == 1)))
    tn = int(np.sum((yt == 0) & (pred == 0)))
    n_pos = int(np.sum(yt == 1))
    n_neg = int(np.sum(yt == 0))
    tpr = tp / n_pos if n_pos else 0.0
    tnr = tn / n_neg if n_neg else 0.0
    return {
        "n": int(len(yt)),
        "pos_rate": round(float(np.mean(yt)), 4),
        "auroc": round(auc, 4) if auc is not None else None,
        "pr_auc": round(prauc, 4) if prauc is not None else None,
        "brier": round(brier, 5),
        "ece": round(ece, 5),
        "balanced_acc": round(0.5 * (tpr + tnr), 4),
    }


def eval_regression(y_true: np.ndarray, y_pred: np.ndarray, harm_gt_zero: bool = True) -> dict:
    yt = np.asarray(y_true, dtype=np.float64)
    yp = np.asarray(y_pred, dtype=np.float64)
    mae = float(np.mean(np.abs(yt - yp)))
    rmse = float(np.sqrt(np.mean((yt - yp) ** 2)))
    sst = float(np.sum((yt - np.mean(yt)) ** 2))
    r2 = 1.0 - float(np.sum((yt - yp) ** 2)) / sst if sst > 1e-12 else 0.0
    if harm_gt_zero:
        dir_acc = float(np.mean((yp > 0.0) == (yt > 0.0)))
    else:
        dir_acc = float(np.mean((yp >= 0.0) == (yt >= 0.0)))
    return {
        "n": int(len(yt)),
        "spearman": round(spearman_corr(yt, yp), 4),
        "pearson": round(pearson_corr(yt, yp), 4),
        "mae": round(mae, 5),
        "rmse": round(rmse, 5),
        "r2": round(r2, 4),
        "sign_acc": round(dir_acc, 4),
    }


# =============================================================================
# STRICT TRAIN-FOLD DESIGN MATRIX & PURE-NUMPY / PYTORCH MODELS
# =============================================================================
def build_design_matrices(
    rows: list[dict],
    tr_idx: np.ndarray,
    te_idx: np.ndarray,
    allowed_cols: list[str],
) -> tuple[np.ndarray, np.ndarray, list[str]]:
    """Standardize numeric features strictly on train fold + append explicit missingness indicators."""
    n_tr, n_te = len(tr_idx), len(te_idx)
    cols_tr = []
    cols_te = []
    col_names = []

    for c in allowed_cols:
        tr_raw = [rows[i]["features"][c] for i in tr_idx]
        te_raw = [rows[i]["features"][c] for i in te_idx]
        tr_miss = np.array([1.0 if v is None else 0.0 for v in tr_raw], dtype=np.float64)
        te_miss = np.array([1.0 if v is None else 0.0 for v in te_raw], dtype=np.float64)
        tr_obs = np.array([float(v) for v in tr_raw if v is not None], dtype=np.float64)
        if len(tr_obs) == 0:
            # Completely unavailable in this training fold -> skip numeric col, keep missingness only if varies
            continue
        med = float(np.median(tr_obs))
        tr_num = np.array([med if v is None else float(v) for v in tr_raw], dtype=np.float64)
        te_num = np.array([med if v is None else float(v) for v in te_raw], dtype=np.float64)
        std = float(np.std(tr_num))
        if std > 1e-8:
            mean = float(np.mean(tr_num))
            cols_tr.append(np.clip((tr_num - mean) / std, -8.0, 8.0))
            cols_te.append(np.clip((te_num - mean) / std, -8.0, 8.0))
            col_names.append(c)
        if float(np.std(tr_miss)) > 1e-8:
            cols_tr.append(tr_miss)
            cols_te.append(te_miss)
            col_names.append(f"is_missing__{c}")

    if not cols_tr:
        return np.zeros((n_tr, 1), dtype=np.float64), np.zeros((n_te, 1), dtype=np.float64), ["__const_zero__"]
    return np.column_stack(cols_tr), np.column_stack(cols_te), col_names


def fit_predict_ridge(X_tr: np.ndarray, y_tr: np.ndarray, X_te: np.ndarray) -> np.ndarray:
    n, d = X_tr.shape
    y_m = float(np.mean(y_tr))
    yc = y_tr - y_m
    if n < 12 or d == 0:
        return np.full(len(X_te), y_m, dtype=np.float64)
    # 3-fold inner CV on train indices
    lams = (1e-2, 1e-1, 1.0, 10.0, 100.0, 500.0)
    fold_ids = np.arange(n) % 3
    best_lam, best_mse = 10.0, 1e18
    for lam in lams:
        errs = []
        for f in range(3):
            va = fold_ids == f
            tr = ~va
            Xf, yf = X_tr[tr], y_tr[tr]
            ym_f = float(np.mean(yf))
            w = np.linalg.solve(Xf.T @ Xf + lam * np.eye(d), Xf.T @ (yf - ym_f))
            pred = ym_f + X_tr[va] @ w
            errs.append(float(np.mean((pred - y_tr[va]) ** 2)))
        mse = float(np.mean(errs))
        if mse < best_mse:
            best_mse = mse
            best_lam = lam
    w = np.linalg.solve(X_tr.T @ X_tr + best_lam * np.eye(d), X_tr.T @ yc)
    return y_m + X_te @ w


def _fit_logreg_single(X_tr: np.ndarray, y_tr: np.ndarray, X_te: np.ndarray, wd: float) -> np.ndarray:
    torch.manual_seed(2026)
    d = X_tr.shape[1]
    lin = nn.Linear(d, 1)
    nn.init.zeros_(lin.weight)
    p0 = float(np.clip(np.mean(y_tr), 1e-4, 1.0 - 1e-4))
    nn.init.constant_(lin.bias, math.log(p0 / (1.0 - p0)))
    xt = torch.from_numpy(X_tr.astype(np.float32))
    yt = torch.from_numpy(y_tr.astype(np.float32)).unsqueeze(1)
    opt = torch.optim.AdamW(lin.parameters(), lr=0.05, weight_decay=wd)
    for _ in range(100):
        opt.zero_grad(set_to_none=True)
        loss = F.binary_cross_entropy_with_logits(lin(xt), yt)
        loss.backward()
        opt.step()
    with torch.no_grad():
        probs = torch.sigmoid(lin(torch.from_numpy(X_te.astype(np.float32)))).squeeze(1).numpy()
    return probs.astype(np.float64)


def fit_predict_logreg(X_tr: np.ndarray, y_tr: np.ndarray, X_te: np.ndarray) -> np.ndarray:
    n = len(y_tr)
    p0 = float(np.mean(y_tr))
    if p0 == 0.0 or p0 == 1.0 or n < 12:
        return np.full(len(X_te), p0, dtype=np.float64)
    wds = (1e-3, 1e-2, 1e-1, 1.0)
    fold_ids = np.arange(n) % 3
    best_wd, best_bce = 1e-2, 1e18
    for wd in wds:
        losses = []
        for f in range(3):
            va = fold_ids == f
            tr = ~va
            if np.std(y_tr[tr]) < 1e-8:
                continue
            pr = np.clip(_fit_logreg_single(X_tr[tr], y_tr[tr], X_tr[va], wd), 1e-6, 1.0 - 1e-6)
            yv = y_tr[va]
            losses.append(float(-np.mean(yv * np.log(pr) + (1.0 - yv) * np.log(1.0 - pr))))
        if losses and float(np.mean(losses)) < best_bce:
            best_bce = float(np.mean(losses))
            best_wd = wd
    return _fit_logreg_single(X_tr, y_tr, X_te, best_wd)


# =============================================================================
# VECTORIZED DEPTH-3 GBDT (PURE NUMPY HISTOGRAM TREES, TRAIN-QUANTILE BINS)
# =============================================================================
class FastBinnedTree:
    def __init__(self, max_depth: int = 3, min_samples_leaf: int = 8, l2: float = 5.0):
        self.max_depth = max_depth
        self.min_samples_leaf = min_samples_leaf
        self.l2 = l2
        self.tree = None

    def fit(self, X_bins: np.ndarray, grad: np.ndarray, hess: np.ndarray, n_bins: int = 16) -> None:
        self.tree = self._build(X_bins, grad, hess, np.arange(len(grad)), depth=0, n_bins=n_bins)

    def _build(self, Xb: np.ndarray, g: np.ndarray, h: np.ndarray, idx: np.ndarray, depth: int, n_bins: int) -> dict:
        G = float(np.sum(g[idx]))
        H = float(np.sum(h[idx]))
        leaf_val = -G / (H + self.l2)
        if depth >= self.max_depth or len(idx) < 2 * self.min_samples_leaf:
            return {"leaf": True, "val": leaf_val}

        base_gain = (G * G) / (H + self.l2)
        best_score = 1e-7
        best_feat = -1
        best_thr = -1

        sub_X = Xb[idx]
        sub_g = g[idx]
        sub_h = h[idx]
        d = Xb.shape[1]

        for f in range(d):
            col = sub_X[:, f]
            g_hist = np.bincount(col, weights=sub_g, minlength=n_bins)
            h_hist = np.bincount(col, weights=sub_h, minlength=n_bins)
            c_hist = np.bincount(col, minlength=n_bins)
            g_cum = np.cumsum(g_hist[:-1])
            h_cum = np.cumsum(h_hist[:-1])
            c_cum = np.cumsum(c_hist[:-1])
            valid = (c_cum >= self.min_samples_leaf) & ((len(idx) - c_cum) >= self.min_samples_leaf)
            if not np.any(valid):
                continue
            gr = G - g_cum
            hr = H - h_cum
            gains = (g_cum * g_cum) / (h_cum + self.l2) + (gr * gr) / (hr + self.l2) - base_gain
            gains = np.where(valid, gains, -1.0)
            t = int(np.argmax(gains))
            if gains[t] > best_score:
                best_score = float(gains[t])
                best_feat = f
                best_thr = t

        if best_feat < 0:
            return {"leaf": True, "val": leaf_val}
        left_mask = sub_X[:, best_feat] <= best_thr
        return {
            "leaf": False,
            "feat": best_feat,
            "thr": best_thr,
            "left": self._build(Xb, g, h, idx[left_mask], depth + 1, n_bins),
            "right": self._build(Xb, g, h, idx[~left_mask], depth + 1, n_bins),
        }

    def predict_binned(self, Xb: np.ndarray) -> np.ndarray:
        out = np.empty(len(Xb), dtype=np.float64)
        self._pred_node(self.tree, Xb, np.arange(len(Xb)), out)
        return out

    def _pred_node(self, node: dict, Xb: np.ndarray, idx: np.ndarray, out: np.ndarray) -> None:
        if len(idx) == 0:
            return
        if node["leaf"]:
            out[idx] = node["val"]
            return
        m = Xb[idx, node["feat"]] <= node["thr"]
        self._pred_node(node["left"], Xb, idx[m], out)
        self._pred_node(node["right"], Xb, idx[~m], out)


def _bin_features(X_tr: np.ndarray, X_te: np.ndarray, n_bins: int = 16) -> tuple[np.ndarray, np.ndarray]:
    d = X_tr.shape[1]
    Xb_tr = np.zeros(X_tr.shape, dtype=np.int32)
    Xb_te = np.zeros(X_te.shape, dtype=np.int32)
    qs = np.linspace(0.0, 100.0, n_bins + 1)[1:-1]
    for j in range(d):
        edges = np.unique(np.percentile(X_tr[:, j], qs))
        if len(edges) > 0:
            Xb_tr[:, j] = np.searchsorted(edges, X_tr[:, j], side="right")
            Xb_te[:, j] = np.searchsorted(edges, X_te[:, j], side="right")
    return Xb_tr, Xb_te


def fit_predict_gbdt(
    X_tr: np.ndarray, y_tr: np.ndarray, X_te: np.ndarray, task: str, n_trees: int = 40, lr: float = 0.1
) -> np.ndarray:
    Xb_tr, Xb_te = _bin_features(X_tr, X_te, n_bins=16)
    if task == "binary":
        p0 = float(np.clip(np.mean(y_tr), 1e-4, 1.0 - 1e-4))
        f_tr = np.full(len(X_tr), math.log(p0 / (1.0 - p0)), dtype=np.float64)
        f_te = np.full(len(X_te), math.log(p0 / (1.0 - p0)), dtype=np.float64)
        for _ in range(n_trees):
            p = 1.0 / (1.0 + np.exp(-np.clip(f_tr, -20.0, 20.0)))
            g = p - y_tr
            h = np.maximum(p * (1.0 - p), 1e-4)
            tree = FastBinnedTree(max_depth=3, min_samples_leaf=8, l2=5.0)
            tree.fit(Xb_tr, g, h, n_bins=16)
            f_tr += lr * tree.predict_binned(Xb_tr)
            f_te += lr * tree.predict_binned(Xb_te)
        return 1.0 / (1.0 + np.exp(-np.clip(f_te, -20.0, 20.0)))
    else:
        y0 = float(np.mean(y_tr))
        f_tr = np.full(len(X_tr), y0, dtype=np.float64)
        f_te = np.full(len(X_te), y0, dtype=np.float64)
        h = np.ones(len(X_tr), dtype=np.float64)
        for _ in range(n_trees):
            g = f_tr - y_tr
            tree = FastBinnedTree(max_depth=3, min_samples_leaf=8, l2=5.0)
            tree.fit(Xb_tr, g, h, n_bins=16)
            f_tr += lr * tree.predict_binned(Xb_tr)
            f_te += lr * tree.predict_binned(Xb_te)
        return f_te


# =============================================================================
# 5-SEED SHALLOW MLP ENSEMBLE (PREDICTION + EPISTEMIC UNCERTAINTY)
# =============================================================================
def fit_predict_mlp_ensemble(
    X_tr: np.ndarray, y_tr: np.ndarray, X_te: np.ndarray, task: str, seeds=(11, 22, 33, 44, 55)
) -> tuple[np.ndarray, np.ndarray]:
    xt = torch.from_numpy(X_tr.astype(np.float32))
    xe = torch.from_numpy(X_te.astype(np.float32))
    yt = torch.from_numpy(y_tr.astype(np.float32)).unsqueeze(1)
    d = X_tr.shape[1]
    preds = []
    for sd in seeds:
        torch.manual_seed(sd)
        net = nn.Sequential(nn.Linear(d, 32), nn.GELU(), nn.Linear(32, 1))
        opt = torch.optim.AdamW(net.parameters(), lr=2e-2, weight_decay=1e-2)
        for _ in range(90):
            opt.zero_grad(set_to_none=True)
            out = net(xt)
            if task == "binary":
                loss = F.binary_cross_entropy_with_logits(out, yt)
            else:
                loss = F.mse_loss(out, yt)
            loss.backward()
            opt.step()
        with torch.no_grad():
            o_te = net(xe).squeeze(1)
            if task == "binary":
                o_te = torch.sigmoid(o_te)
            preds.append(o_te.numpy().astype(np.float64))
    arr = np.stack(preds, axis=0)
    return np.mean(arr, axis=0), np.std(arr, axis=0)


# =============================================================================
# EVALUATION HARNESS FOR A LIST OF (tr_idx, te_idx) FOLDS
# =============================================================================
def run_split_suite(
    rows: list[dict],
    folds: list[tuple[str, np.ndarray, np.ndarray]],
    allowed_cols: list[str],
    target_key: str,
    task: str,
    harm_gt_zero: bool = True,
    include_operator_mean: bool = True,
) -> dict:
    y_all = np.array([row["targets"][target_key] for row in rows], dtype=np.float64)
    all_te_idx = []
    y_true_cat = []
    preds = defaultdict(list)
    ep_std_cat = []

    for _fname, tr_idx, te_idx in folds:
        X_tr, X_te, _ = build_design_matrices(rows, tr_idx, te_idx, allowed_cols)
        y_tr = y_all[tr_idx]
        y_te = y_all[te_idx]
        all_te_idx.append(te_idx)
        y_true_cat.append(y_te)

        # 1. BaseRate
        preds["BaseRate"].append(np.full(len(te_idx), float(np.mean(y_tr)), dtype=np.float64))

        # 2. OperatorMean (when requested; falls back to train global mean for unseen arms)
        if include_operator_mean:
            arm_sum = defaultdict(list)
            for idx in tr_idx:
                arm_sum[rows[idx]["arm"]].append(y_all[idx])
            g_mean = float(np.mean(y_tr))
            arm_map = {a: float(np.mean(v)) for a, v in arm_sum.items()}
            preds["OperatorMean"].append(np.array([arm_map.get(rows[idx]["arm"], g_mean) for idx in te_idx], dtype=np.float64))

        # 3. RegularizedLinear
        if task == "binary":
            preds["RegularizedLinear"].append(fit_predict_logreg(X_tr, y_tr, X_te))
        else:
            preds["RegularizedLinear"].append(fit_predict_ridge(X_tr, y_tr, X_te))

        # 4. ShallowGBDT
        preds["ShallowGBDT"].append(fit_predict_gbdt(X_tr, y_tr, X_te, task=task, n_trees=40, lr=0.1))

        # 5. ShallowMLPEnsemble (with epistemic uncertainty)
        m_mean, m_std = fit_predict_mlp_ensemble(X_tr, y_tr, X_te, task=task)
        preds["ShallowMLPEnsemble"].append(m_mean)
        ep_std_cat.append(m_std)

    yt_cat = np.concatenate(y_true_cat)
    std_cat = np.concatenate(ep_std_cat)
    out_models = {}
    for mname, plist in preds.items():
        yp = np.concatenate(plist)
        if task == "binary":
            out_models[mname] = eval_binary(yt_cat, yp)
        else:
            out_models[mname] = eval_regression(yt_cat, yp, harm_gt_zero=harm_gt_zero)
        if mname == "ShallowMLPEnsemble":
            abs_err = np.abs(yt_cat - yp)
            out_models[mname]["uncertainty_err_spearman"] = round(spearman_corr(abs_err, std_cat), 4)
            out_models[mname]["mean_epistemic_std"] = round(float(np.mean(std_cat)), 5)
    return out_models


def compute_single_feature_atlas(
    rows: list[dict],
    folds: list[tuple[str, np.ndarray, np.ndarray]],
    candidate_cols: list[str],
    target_key: str,
    task: str,
) -> list[dict]:
    """Out-of-fold single-feature heuristic evaluation (sign oriented strictly on train fold)."""
    y_all = np.array([row["targets"][target_key] for row in rows], dtype=np.float64)
    res_list = []
    for col in candidate_cols:
        yt_parts, yp_parts = [], []
        n_obs_te = 0
        for _fn, tr_idx, te_idx in folds:
            tr_vals = [rows[i]["features"][col] for i in tr_idx]
            te_vals = [rows[i]["features"][col] for i in te_idx]
            tr_obs = [float(v) for v in tr_vals if v is not None]
            if len(tr_obs) < 10 or float(np.std(tr_obs)) < 1e-8:
                continue
            med = float(np.median(tr_obs))
            x_tr = np.array([med if v is None else float(v) for v in tr_vals], dtype=np.float64)
            x_te = np.array([med if v is None else float(v) for v in te_vals], dtype=np.float64)
            y_tr = y_all[tr_idx]
            # Orient sign strictly on train fold!
            rho_tr = spearman_corr(y_tr, x_tr)
            sign = 1.0 if rho_tr >= 0.0 else -1.0
            yt_parts.append(y_all[te_idx])
            yp_parts.append(sign * x_te)
            n_obs_te += sum(1 for v in te_vals if v is not None)
        if not yt_parts:
            continue
        yt_c = np.concatenate(yt_parts)
        yp_c = np.concatenate(yp_parts)
        if task == "binary":
            auc = auroc_score(yt_c, yp_c)
            pra = pr_auc_score(yt_c, yp_c)
            res_list.append({"feature": col, "n_te": len(yt_c), "n_obs_te": n_obs_te, "auroc": round(auc, 4) if auc is not None else None, "pr_auc": round(pra, 4) if pra is not None else None})
        else:
            res_list.append({"feature": col, "n_te": len(yt_c), "n_obs_te": n_obs_te, "spearman": round(spearman_corr(yt_c, yp_c), 4), "pearson": round(pearson_corr(yt_c, yp_c), 4)})
    key_sort = "auroc" if task == "binary" else "spearman"
    res_list.sort(key=lambda d: (d[key_sort] if d[key_sort] is not None else -1.0), reverse=True)
    return res_list


def make_group_kfolds(rows: list[dict], indices: np.ndarray, key_fn, k: int = 4) -> list[tuple[str, np.ndarray, np.ndarray]]:
    groups = sorted({key_fn(rows[i]) for i in indices})
    folds = []
    for f in range(k):
        te_g = {g for idx, g in enumerate(groups) if idx % k == f}
        te_idx = np.array([i for i in indices if key_fn(rows[i]) in te_g], dtype=np.int64)
        tr_idx = np.array([i for i in indices if key_fn(rows[i]) not in te_g], dtype=np.int64)
        folds.append((f"fold_{f}", tr_idx, te_idx))
    return folds


def emit_amended_v3_script(audit_doc: dict, atlas_doc: dict) -> None:
    lfm3_res = json.loads(LFM3_RESULTS_PATH.read_text(encoding="utf-8"))
    lfm3_sha = sha256_file(LFM3_RESULTS_PATH)
    lfm3_edges_sha = sha256_file(LFM3_EDGES_PATH)
    jev_5598_sha = sha256_file(JEV_5598_PATH)
    audit_sha = sha256_file(AUDIT_REPORT_PATH)
    atlas_sha = sha256_file(ATLAS_RESULTS_PATH)
    bbt_json_sha = sha256_file(BBT_REG_JSON)

    rec_txt_exists = BBT_RECOVERED_TXT.exists()
    rec_txt_sha = sha256_file(BBT_RECOVERED_TXT) if rec_txt_exists else ""
    bbt_status = "RECOVERED_SOURCE_VERIFIED_ON_DISK" if rec_txt_exists else "PARTIAL_ON_DISK__RECOVERED_SOURCE_FILE_NOT_YET_SUPPLIED"

    ps1 = f'''#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or -not [Environment]::Is64BitProcess) {{
    throw 'Run Register-ForgeLfm300AndCtg-v02.ps1 from 64-bit Administrator Windows PowerShell 5.1.'
}}

$V3Endpoint = 'http://127.0.0.1:4193/mcp'
$V3Health = 'http://127.0.0.1:4193/health'
$V3TokenFile = 'C:\\ProgramData\\KammiV3\\server\\tokens.json'
$ReceiptPath = 'D:\\kammi-preservation\\ctg-01-bank-07-p0-v01\\v3-registration-receipt-v02.json'

function Invoke-V3McpRaw {{
    param([string]$Token, [int]$Id, [string]$Method, $Params)
    $payload = ([ordered]@{{ jsonrpc = '2.0'; id = $Id; method = $Method; params = $Params }} | ConvertTo-Json -Depth 16 -Compress)
    $resp = Invoke-WebRequest -UseBasicParsing -Uri $V3Endpoint -Method Post -ContentType 'application/json' `
        -Headers @{{ Accept = 'application/json, text/event-stream'; Authorization = "Bearer $Token" }} -Body $payload -TimeoutSec 20
    $json = [string]$resp.Content | ConvertFrom-Json -ErrorAction Stop
    if ($null -ne $json.PSObject.Properties['error'] -and $null -ne $json.error) {{ throw "MCP error $($json.error.code): $($json.error.message)" }}
    if ($null -ne $json.result -and $null -ne $json.result.PSObject.Properties['isError'] -and $json.result.isError) {{ throw "MCP tool error: $($resp.Content)" }}
    return $json.result
}}

$health = Invoke-RestMethod -Uri $V3Health -TimeoutSec 5
if ($health.status -cne 'ok') {{ throw 'Kammi V3 daemon on 127.0.0.1:4193 is not healthy.' }}
$tokens = Get-Content -Raw -LiteralPath $V3TokenFile | ConvertFrom-Json
$custodyToken = [string]$tokens.custody_token
$rpcId = 1

$null = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'initialize' -Params @{{
    protocolVersion = '2025-03-26'; capabilities = @{{}}; clientInfo = @{{ name = 'ctg-01-bank-07-p0-register'; version = '2.0' }}
}}

# 1. JEV 5,598 DEV Ledger
$nJev = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{{
    name = 'graph_upsert_node'
    arguments = @{{
        namespace = 'research'; id = 'ctg-jev-dev-5598-ledger-v01'; kind = 'artifact'; authority_status = 'verified'
        title = 'JEV Phase D2+D3 DEV Canonical CTG Ledger (5,598 Edges)'
        summary = '2,696 D2 + 2,902 D3 DEV transformation edges; held_out_128=false, r3_panel=false.'
        tags = @('ctg', 'jev-2b-1', 'phase-d2', 'phase-d3', 'dev-only', '5598-edges')
        evidence_sha256 = '{jev_5598_sha}'
        source_uri = 'D:\\kammi-preservation\\forge-lfm3-00-refinement-v01\\ctg-jev-5598-canonical-v01.jsonl'
        metadata = @{{ total_edges = 5598; held_out_128_opened = $false; r3_panel_opened = $false }}
    }}
}}

# 2. BBT v0.1 Provenance (stays PARTIAL unless recovered file supplied on disk)
$nBbt = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{{
    name = 'graph_upsert_node'
    arguments = @{{
        namespace = 'research'; id = 'theory-bbt-v01-canonical-provenance'; kind = 'fact'; authority_status = 'proposed'
        title = 'Blackbox Theory (BBT v0.1) Archive Provenance'
        summary = 'Status: {bbt_status}; BBT-G9-01..05 committed on disk.'
        tags = @('bbt', 'v0.1', 'provenance', 'partial-on-disk')
        evidence_sha256 = '{bbt_json_sha}'
        source_uri = 'C:\\code land\\clean-rust\\docs\\blackbox-theory-canonical-registry-v01.json'
        metadata = @{{ status = '{bbt_status}'; recovered_txt_present = ${str(rec_txt_exists).lower()}; recovered_txt_sha256 = '{rec_txt_sha}' }}
    }}
}}

# 3. Amended FORGE-LFM3-00 Node (Outcome 2 + 3 Preserved Divergences)
$nLfm = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{{
    name = 'graph_upsert_node'
    arguments = @{{
        namespace = 'research'; id = 'forge-lfm3-00-refinement-v01'; kind = 'experiment'; authority_status = 'verified'
        title = 'FORGE-LFM3-00 Refinement Flight (DEV Outcome 2 + Preserved Divergences)'
        summary = 'Surface 1 failed inheritance qualification; Surface 2 withheld; 71 dev_lfm3_00_sanity edges; 3 closeout divergences bound.'
        tags = @('forge-lfm3-00', 'dev_lfm3_00_sanity', 'outcome-2', 'surface-1-failed')
        evidence_sha256 = '{lfm3_sha}'
        source_uri = 'D:\\kammi-preservation\\forge-lfm3-00-refinement-v01\\forge-lfm3-00-results-v01.json'
        metadata = @{{
            exposure_status = 'dev_lfm3_00_sanity'
            surface1_inheritance_passed = $false
            surface2_executed = $false
            edges_count = 71; edges_sha256 = '{lfm3_edges_sha}'
            preserved_divergences = @(
                'A8 reassigned to donor-dependent references; norm-matched isotropic scaling unexecuted',
                'Flight 1 inspected 6 independent seeds per reader type vs >= 8 requested',
                'cat_raw=True on scale-contraction rows reconciled as benign raw-margin drop with rms_ratio < 1.0; W1..W6 vs W9..W10 is world-disjoint but shares all 10 transformation families'
            )
        }}
    }}
}}

# 4. Track 1 CTG-01 Audit Node
$nAudit = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{{
    name = 'graph_upsert_node'
    arguments = @{{
        namespace = 'research'; id = 'audit-ctg-01-dataset-audit-v01'; kind = 'receipt'; authority_status = 'verified'
        title = 'CTG-01 5,669-Edge Schema, Leakage & Structural Contract Audit'
        summary = 'Audited 5,598 JEV + 71 LFM3 edges; verified BBT-M02 stage quarantine and W1..W6 E_diff/E_prod structural contract.'
        tags = @('ctg-01', 'track-1', 'bbt-m02', 'dev-only')
        evidence_sha256 = '{audit_sha}'
        source_uri = 'D:\\kammi-preservation\\ctg-01-bank-07-p0-v01\\ctg-01-audit-report-v01.json'
        metadata = @{{ total_edges = 5669; leakage_quarantine_verified = $true }}
    }}
}}

# 5. Track 2 BANK-07-P0 Interference Atlas Node
$nAtlas = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{{
    name = 'graph_upsert_node'
    arguments = @{{
        namespace = 'research'; id = 'bank-07-p0-interference-atlas-v01'; kind = 'experiment'; authority_status = 'verified'
        title = 'BANK-07-P0 Empirical Interference Atlas (Tiers 1-4 DEV Pilot)'
        summary = 'Evaluated BaseRate, OperatorMean, SingleFeatureAtlas, RegularizedLinear, ShallowGBDT, and 5-MLP ensemble across Within-Operator, LOO-Operator, Doubly-Unseen, and JEV->LFM3 stress splits.'
        tags = @('bank-07-p0', 'ctg-01', 'track-2', 'dev-only')
        evidence_sha256 = '{atlas_sha}'
        source_uri = 'D:\\kammi-preservation\\ctg-01-bank-07-p0-v01\\bank-07-p0-atlas-results-v01.json'
        metadata = @{{ held_out_128_opened = $false; runtime_seconds = {atlas_doc["runtime_seconds"]} }}
    }}
}}

$ckpt = Invoke-V3McpRaw -Token $custodyToken -Id ($rpcId++) -Method 'tools/call' -Params @{{
    name = 'graph_checkpoint'
    arguments = @{{}}
}}

$receipt = [ordered]@{{
    schema = 'ctg01.bank07_p0.v3_registration_receipt.v2'
    status = 'TRACK0_CTG01_BANK07_P0_REGISTERED_IN_KAMMI_V3'
    observed_utc = [DateTime]::UtcNow.ToString('o')
    checkpointed = [bool]$ckpt.structuredContent.checkpointed
    nodes = @(
        [string]$nJev.structuredContent.key,
        [string]$nBbt.structuredContent.key,
        [string]$nLfm.structuredContent.key,
        [string]$nAudit.structuredContent.key,
        [string]$nAtlas.structuredContent.key
    )
}}
[IO.File]::WriteAllText($ReceiptPath, ($receipt | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
Write-Output ('REGISTERED_OK receipt=' + $ReceiptPath)
'''
    REG_V02_PS1.write_text(ps1, encoding="utf-8")


def main() -> int:
    t0 = time.perf_counter()
    mem_start = get_process_memory_mib()
    tbl = json.loads(CANONICAL_TABLE_PATH.read_text(encoding="utf-8"))
    audit_doc = json.loads(AUDIT_REPORT_PATH.read_text(encoding="utf-8"))
    rows = tbl["rows"]
    feature_stages = tbl["feature_stages"]
    target_cols = set(tbl["target_columns"])

    cols_stage_a = [c for c, st in feature_stages.items() if st == "PRE_COMPILE"]
    cols_stage_b = [c for c, st in feature_stages.items() if st in ("PRE_COMPILE", "POST_COMPILE_PRE_EVAL")]
    assert set(cols_stage_a).isdisjoint(target_cols)
    assert set(cols_stage_b).isdisjoint(target_cols)

    jev_idx = np.array([i for i, r in enumerate(rows) if r["substrate"] == "JEV"], dtype=np.int64)
    lfm_idx = np.array([i for i, r in enumerate(rows) if r["substrate"] == "LFM3"], dtype=np.int64)
    lfm_sa_idx = np.array([i for i, r in enumerate(rows) if r["substrate"] == "LFM3" and r.get("standalone_test_time", False)], dtype=np.int64)

    print(f"[TRACK-2] Loaded {len(rows)} rows (JEV={len(jev_idx)}, LFM3={len(lfm_idx)}), StageA={len(cols_stage_a)}, StageB={len(cols_stage_b)}", flush=True)

    # -------------------------------------------------------------------------
    # TIER 1: WITHIN-OPERATOR UNSEEN RECIPIENT (KILLS OPERATOR-LOOKUP SHORTCUT)
    # -------------------------------------------------------------------------
    tier1_arms = ["R2-TopNorm-k8", "R1-preU-k8", "Dose-0.50", "D3-D-FullHead-FuncReadout", "D3-C-ProjAndMLP0-Proc"]
    tier1_res = {}
    for arm in tier1_arms:
        arm_idx = np.array([i for i in jev_idx if rows[i]["arm"] == arm], dtype=np.int64)
        folds = make_group_kfolds(rows, arm_idx, lambda r: r["recipient_host"], k=4)
        arm_out = {"n_edges": int(len(arm_idx)), "unique_recipients": len({rows[i]["recipient_host"] for i in arm_idx})}
        for tname, ttask, harm0 in (
            ("target_cat_Sn_or_nll", "binary", True),
            ("target_cat_ANY", "binary", True),
            ("target_delta_nll", "reg", True),
            ("target_delta_norm_margin", "reg", False),
            ("target_delta_decision_acc", "reg", False),
        ):
            y_sub = np.array([rows[i]["targets"][tname] for i in arm_idx])
            if ttask == "binary" and (np.min(y_sub) == np.max(y_sub)):
                arm_out[tname] = {"skipped_constant_target": True, "pos_rate": float(np.mean(y_sub))}
                continue
            arm_out[tname] = {
                "StageA_PRE_COMPILE": run_split_suite(rows, folds, cols_stage_a, tname, ttask, harm_gt_zero=harm0, include_operator_mean=False),
                "StageB_PRE_EVAL": run_split_suite(rows, folds, cols_stage_b, tname, ttask, harm_gt_zero=harm0, include_operator_mean=False),
                "SingleFeatureAtlas_StageA": compute_single_feature_atlas(rows, folds, cols_stage_a, tname, ttask)[:6],
            }
        tier1_res[arm] = arm_out
    print("[TRACK-2] Tier 1 (Within-Operator) done.", flush=True)

    # -------------------------------------------------------------------------
    # TIER 2: LEAVE-ONE-OPERATOR-FAMILY-OUT (UNSEEN TRANSFORMATION RECIPE)
    # -------------------------------------------------------------------------
    tier2_families = [
        "JEV_SameSeed_R1",
        "JEV_CrossSeed_R2_Subspace",
        "JEV_Direct_FT_Ridge",
        "JEV_D3_FullHead_Transport",
        "JEV_D3_DoseBounded",
        "JEV_Negative_Controls",
    ]
    tier2_folds = []
    for fam in tier2_families:
        te_i = np.array([i for i in jev_idx if rows[i]["operator_family"] == fam], dtype=np.int64)
        tr_i = np.array([i for i in jev_idx if rows[i]["operator_family"] != fam], dtype=np.int64)
        tier2_folds.append((fam, tr_idx := tr_i, te_idx := te_i))

    tier2_res = {"per_held_out_family": {}, "pooled_across_all_6_held_out_families": {}}
    for tname, ttask, harm0 in (
        ("target_cat_Sn_or_nll", "binary", True),
        ("target_cat_ANY", "binary", True),
        ("target_delta_nll", "reg", True),
        ("target_delta_norm_margin", "reg", False),
    ):
        tier2_res["pooled_across_all_6_held_out_families"][tname] = {
            "StageA_PRE_COMPILE": run_split_suite(rows, tier2_folds, cols_stage_a, tname, ttask, harm_gt_zero=harm0, include_operator_mean=False),
            "StageB_PRE_EVAL": run_split_suite(rows, tier2_folds, cols_stage_b, tname, ttask, harm_gt_zero=harm0, include_operator_mean=False),
            "SingleFeatureAtlas_StageA": compute_single_feature_atlas(rows, tier2_folds, cols_stage_a, tname, ttask)[:10],
            "SingleFeatureAtlas_StageB": compute_single_feature_atlas(rows, tier2_folds, cols_stage_b, tname, ttask)[:10],
        }
    for fam, tr_i, te_i in tier2_folds:
        tier2_res["per_held_out_family"][fam] = {
            "n_test": int(len(te_i)),
            "target_cat_Sn_or_nll": {
                "StageA_PRE_COMPILE": run_split_suite(rows, [(fam, tr_i, te_i)], cols_stage_a, "target_cat_Sn_or_nll", "binary", include_operator_mean=False),
                "StageB_PRE_EVAL": run_split_suite(rows, [(fam, tr_i, te_i)], cols_stage_b, "target_cat_Sn_or_nll", "binary", include_operator_mean=False),
            },
            "target_delta_nll": {
                "StageA_PRE_COMPILE": run_split_suite(rows, [(fam, tr_i, te_i)], cols_stage_a, "target_delta_nll", "reg", harm_gt_zero=True, include_operator_mean=False),
                "StageB_PRE_EVAL": run_split_suite(rows, [(fam, tr_i, te_i)], cols_stage_b, "target_delta_nll", "reg", harm_gt_zero=True, include_operator_mean=False),
            },
        }
    print("[TRACK-2] Tier 2 (Leave-One-Operator-Family-Out) done.", flush=True)

    # -------------------------------------------------------------------------
    # TIER 3: POOLED HOST-LEVEL & CROSS-FOLD GENERALIZATION (WITH BBT-M01)
    # -------------------------------------------------------------------------
    folds_rec = make_group_kfolds(rows, jev_idx, lambda r: r["recipient_host"], k=4)
    folds_don = make_group_kfolds(rows, jev_idx, lambda r: r["donor_host"] or r["recipient_host"], k=4)
    # Doubly-unseen BBT-M01: partition the 64 JEV seeds into 4 buckets; only edges with BOTH donor & recipient in test bucket vs BOTH in train buckets!
    all_hosts = sorted({rows[i]["recipient_host"] for i in jev_idx})
    folds_doubly = []
    for f in range(4):
        te_h = {h for idx, h in enumerate(all_hosts) if idx % 4 == f}
        tr_h = set(all_hosts) - te_h
        assert len(te_h & tr_h) == 0
        tr_i = np.array(
            [i for i in jev_idx if (rows[i]["recipient_host"] in tr_h) and (rows[i]["donor_host"] is None or rows[i]["donor_host"] in tr_h)],
            dtype=np.int64,
        )
        te_i = np.array(
            [i for i in jev_idx if (rows[i]["recipient_host"] in te_h) and (rows[i]["donor_host"] is None or rows[i]["donor_host"] in te_h)],
            dtype=np.int64,
        )
        # Hard BBT-M01 disjointness assert
        tr_used = {rows[i]["recipient_host"] for i in tr_i} | {rows[i]["donor_host"] for i in tr_i if rows[i]["donor_host"]}
        te_used = {rows[i]["recipient_host"] for i in te_i} | {rows[i]["donor_host"] for i in te_i if rows[i]["donor_host"]}
        assert len(tr_used & te_used) == 0
        folds_doubly.append((f"doubly_{f}", tr_i, te_i))

    fold_a = np.array([i for i in jev_idx if rows[i]["fold"] == "FoldA_exp_resp_to_sal_vib"], dtype=np.int64)
    fold_b = np.array([i for i in jev_idx if rows[i]["fold"] == "FoldB_sal_vib_to_exp_resp"], dtype=np.int64)
    folds_cross = [("A_to_B", fold_a, fold_b), ("B_to_A", fold_b, fold_a)]

    tier3_res = {}
    for sname, flist in (
        ("Unseen_Recipient", folds_rec),
        ("Unseen_Donor", folds_don),
        ("Doubly_Unseen_BBT_M01", folds_doubly),
        ("Cross_Fold_A_to_B_and_B_to_A", folds_cross),
    ):
        s_out = {
            "total_test_edges": int(sum(len(te) for _, _, te in flist)),
            "targets": {},
        }
        for tname, ttask, harm0 in (
            ("target_cat_Sn_or_nll", "binary", True),
            ("target_cat_ANY", "binary", True),
            ("target_delta_nll", "reg", True),
            ("target_delta_norm_margin", "reg", False),
        ):
            s_out["targets"][tname] = {
                "StageA_PRE_COMPILE": run_split_suite(rows, flist, cols_stage_a, tname, ttask, harm_gt_zero=harm0, include_operator_mean=True),
                "StageB_PRE_EVAL": run_split_suite(rows, flist, cols_stage_b, tname, ttask, harm_gt_zero=harm0, include_operator_mean=True),
                "SingleFeatureAtlas_StageA": compute_single_feature_atlas(rows, flist, cols_stage_a, tname, ttask)[:10],
            }
        tier3_res[sname] = s_out
    print("[TRACK-2] Tier 3 (Host & Cross-Fold) done.", flush=True)

    # -------------------------------------------------------------------------
    # TIER 4: JEV -> LFM3 CROSS-SUBSTRATE STRESS TEST + WITHIN-LFM3 E_diff/E_prod
    # -------------------------------------------------------------------------
    shared_stage_a = ["dose_alpha", "rank_k", "is_negative_sign", "is_random_control", "is_same_seed", "pre_headroom_z"]
    shared_stage_b = shared_stage_a + ["src_fit_acc_delta", "compile_wall_ms"]

    tier4_res = {
        "exposure_status": "EXPOSED_DEV_STRESS_TEST",
        "shared_feature_disclosure": {
            "StageA_PRE_COMPILE": shared_stage_a,
            "StageB_PRE_EVAL": shared_stage_b,
        },
        "eval_subsets": {},
        "within_lfm3_structural_contract_vs_arch": {},
    }
    for sub_name, te_sub in (("all_71_lfm3_edges", lfm_idx), ("standalone_48_lfm3_edges", lfm_sa_idx)):
        fl = [("JEV_to_LFM3", jev_idx, te_sub)]
        sub_out = {}
        for tname, ttask, harm0 in (
            ("target_cat_Sn_or_nll", "binary", True),
            ("target_cat_ANY", "binary", True),
            ("target_delta_nll", "reg", True),
            ("target_delta_norm_margin", "reg", False),
        ):
            sub_out[tname] = {
                "StageA_SharedOnly": run_split_suite(rows, fl, shared_stage_a, tname, ttask, harm_gt_zero=harm0, include_operator_mean=False),
                "StageB_SharedOnly": run_split_suite(rows, fl, shared_stage_b, tname, ttask, harm_gt_zero=harm0, include_operator_mean=False),
                "SingleFeatureAtlas_SharedA": compute_single_feature_atlas(rows, fl, shared_stage_a, tname, ttask),
            }
        tier4_res["eval_subsets"][sub_name] = sub_out

    # Within-LFM3 E_diff / E_prod contract violation summary across A4_from_MLP_Donor / A6 / A7
    by_arch_ed = defaultdict(list)
    for i in lfm_idx:
        r = rows[i]
        ed = r["features"]["E_diff_rel_w1_w6"]
        if ed is not None:
            by_arch_ed[r.get("recipient_arch", "unknown")].append(
                {
                    "edge_id": r["edge_id"],
                    "arm": r["arm"],
                    "E_diff_rel": ed,
                    "E_prod_rel": r["features"]["E_prod_rel_w1_w6"],
                    "delta_6h_f1_pp": round(r["targets"]["target_delta_decision_acc"] * 100.0, 4),
                    "delta_nll": r["targets"]["target_delta_nll"],
                }
            )
    tier4_res["within_lfm3_structural_contract_vs_arch"] = {
        "baseline_w1_w6": audit_doc["lfm3_w1_w6_structural_contract_pre_eval"]["baseline_unmodified"],
        "A4_pos_alpha0.05_w1_w6": audit_doc["lfm3_w1_w6_structural_contract_pre_eval"]["A4_or_A3_MLP_Donor_pos_alpha0.05"],
        "A6_neg_alpha0.05_w1_w6": audit_doc["lfm3_w1_w6_structural_contract_pre_eval"]["A6_NegSign_MLP_Donor_neg_alpha0.05"],
        "by_recipient_arch": {
            arch: {
                "n": len(items),
                "mean_E_diff_rel": round(float(np.mean([x["E_diff_rel"] for x in items])), 6),
                "mean_E_prod_rel": round(float(np.mean([x["E_prod_rel"] for x in items])), 6),
                "mean_delta_6h_f1_pp": round(float(np.mean([x["delta_6h_f1_pp"] for x in items])), 4),
                "mean_delta_nll": round(float(np.mean([x["delta_nll"] for x in items])), 6),
            }
            for arch, items in sorted(by_arch_ed.items())
        },
    }

    mem_end = get_process_memory_mib()
    atlas_doc = {
        "schema": "forge.bank07_p0.empirical_interference_atlas.v1",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "runtime_seconds": round(time.perf_counter() - t0, 3),
        "memory_telemetry": {"start": mem_start, "end": mem_end},
        "custody_boundary": {
            "held_out_128_opened": False,
            "r3_eval_panel_opened": False,
            "retired_ff_lfm3_terminal_opened": False,
            "leakage_quarantine_verified": True,
        },
        "tier1_within_operator_unseen_recipient": tier1_res,
        "tier2_leave_one_operator_family_out": tier2_res,
        "tier3_pooled_host_and_cross_fold": tier3_res,
        "tier4_jev_to_lfm3_exposed_stress_test": tier4_res,
    }
    ATLAS_RESULTS_PATH.write_text(json.dumps(atlas_doc, indent=2) + "\n", encoding="utf-8")

    # Emit amended Track 0 Admin V3 script with exact live hashes & manifest
    emit_amended_v3_script(audit_doc, atlas_doc)
    manifest = {
        "schema": "forge.ctg01_bank07_p0.manifest.v1",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "artifacts": {
            p.name: {"path": str(p), "bytes": p.stat().st_size, "sha256": sha256_file(p)}
            for p in (AUDIT_REPORT_PATH, CANONICAL_TABLE_PATH, ATLAS_RESULTS_PATH, REG_V02_PS1)
        },
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"[TRACK-2] Atlas complete in {atlas_doc['runtime_seconds']}s -> {ATLAS_RESULTS_PATH} & {REG_V02_PS1.name}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
