#!/usr/bin/env python3
"""FORGE-LFM3-00 · Refinement Flight (DUAL_SCIENTIST_DEV_REFINEMENT_CONCURRENCE / OWNER_AUDIBLE_GO).

DEV-only scientific refinement pass on LFM3-1.7B-Base (Neon S02-D3a frozen LFM3 surface).
Zero Neon contact; zero retired FF-LFM3 terminal contact; zero JEV 128 held-out / R3 contact.
"""
from __future__ import annotations

import os

os.environ.setdefault("CUBLAS_WORKSPACE_CONFIG", ":4096:8")

import ctypes
import gc
import hashlib
import json
import math
import sys
import time
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

NEON_SCRIPTS_DIR = Path(r"C:\code land\clean-rust\experiments\neon-standalone\scripts")
if str(NEON_SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(NEON_SCRIPTS_DIR))

from s02d3_common import (  # noqa: E402
    D3_CACHE_DIR,
    D3_DATA_DIR,
    D3_MODELS_DIR,
    EXPECTED_LFM3_WEIGHTS_SHA,
    HEAD_LABEL_TO_IDX,
    HEAD_SIZES,
    HEAD_SPECS,
    LFM3_MODEL_DIR,
    TOTAL_LOGITS,
    FactorizedReadout,
    extract_lfm3_features,
    load_lfm3_backbone,
    query_nvidia_smi,
    release_cuda_model,
    sha256_file,
)

RESULTS_DIR = Path(r"D:\kammi-preservation\forge-lfm3-00-refinement-v01")
RES_JSON_PATH = RESULTS_DIR / "forge-lfm3-00-results-v01.json"
FROZEN_EDIT_PT_PATH = RESULTS_DIR / "frozen-intervention-surface1-v01.pt"
CTG_LFM3_JSONL_PATH = RESULTS_DIR / "ctg-lfm3-00-edges-v01.jsonl"
EXPERIMENT_ID = "forge-lfm3-00-refinement-v01"
EXPOSURE_STATUS = "dev_lfm3_00_sanity"

HIGH_RETENTION_FAMILIES = (
    "F02_SubjectObjectExchange",
    "F06_TemporalLifecycleScope",
    "F07_CorrectSubjectWrongOperation",
    "F08_PartialVsCompleteSufficiency",
    "F10_UnderdeterminedOpenDirection",
)
CF_FAMILIES = (
    "F01_ActivePassiveEquivalence",
    "F02_SubjectObjectExchange",
    "F09_IdenticalEvidenceDifferentOperation",
)

RANKS = (1, 2, 4, 8)
DOSES = (0.0, 0.05, 0.10, 0.20, 0.35, 0.50, 0.75, 1.00)


def ensure_dev_only_path(path: Path) -> None:
    low = str(path).lower()
    for bad in ("terminal", "held_out", "heldout", "witness", "ff-wtns", "validation", "r3_eval"):
        if bad in low:
            raise RuntimeError(f"Custody guard triggered: refused protected path {path} (matched {bad!r})")


def verify_writable_dir(target_dir: Path) -> None:
    target_dir.mkdir(parents=True, exist_ok=True)
    probe = target_dir / ".writable_probe"
    probe.write_text("ok\n", encoding="utf-8")
    probe.unlink()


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
if hasattr(_K32, "K32GetProcessMemoryInfo"):
    _K32.K32GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(PROCESS_MEMORY_COUNTERS), ctypes.c_ulong]
    _K32.K32GetProcessMemoryInfo.restype = ctypes.c_int


def get_process_memory_mib() -> dict:
    pmc = PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(pmc)
    handle = _K32.GetCurrentProcess()
    ok = _PSAPI.GetProcessMemoryInfo(handle, ctypes.byref(pmc), pmc.cb)
    method = "psapi.GetProcessMemoryInfo"
    if not ok and hasattr(_K32, "K32GetProcessMemoryInfo"):
        ok = _K32.K32GetProcessMemoryInfo(handle, ctypes.byref(pmc), pmc.cb)
        method = "kernel32.K32GetProcessMemoryInfo"
    if not ok:
        raise RuntimeError(f"Windows GetProcessMemoryInfo failed (last_error={ctypes.get_last_error()})")
    rss = round(pmc.WorkingSetSize / (1024**2), 3)
    peak_rss = round(pmc.PeakWorkingSetSize / (1024**2), 3)
    assert rss > 10.0 and peak_rss >= rss, f"Invalid telemetry values: rss={rss}, peak={peak_rss}"
    return {
        "method": method,
        "rss_mib": rss,
        "peak_rss_mib": peak_rss,
        "pagefile_mib": round(pmc.PagefileUsage / (1024**2), 3),
    }


def set_deterministic(seed: int) -> None:
    torch.manual_seed(seed)
    np.random.seed(seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(seed)
    torch.backends.cudnn.deterministic = True
    torch.backends.cudnn.benchmark = False
    torch.use_deterministic_algorithms(True)


# =============================================================================
# HETEROGENEOUS RECIPIENT ARCHITECTURES
# =============================================================================
class BottleneckSiLU(nn.Module):
    """Distinct depth/width/activation recipient architecture: 8192 -> 64 -> 64 (SiLU) -> 20."""

    def __init__(self, d_in: int = 8192, bottleneck: int = 64, dropout: float = 0.15):
        super().__init__()
        self.d_in = d_in
        self.arch = "bottleneck_silu"
        self.net = nn.Sequential(
            nn.Linear(d_in, bottleneck),
            nn.LayerNorm(bottleneck),
            nn.SiLU(),
            nn.Dropout(dropout),
            nn.Linear(bottleneck, bottleneck),
            nn.LayerNorm(bottleneck),
            nn.SiLU(),
            nn.Linear(bottleneck, TOTAL_LOGITS),
        )

    def forward(self, x: torch.Tensor) -> list[torch.Tensor]:
        logits = self.net(x)
        return list(torch.split(logits, HEAD_SIZES, dim=-1))


class BlockFactorizedTanh(nn.Module):
    """Distinct topology & activation: splits [hq, hd, hq-hd, hq*hd] into 4 x 2048 blocks -> Tanh."""

    def __init__(self, d_in: int = 8192, block_hidden: int = 32):
        super().__init__()
        assert d_in == 8192
        self.d_in = d_in
        self.arch = "block_factorized_tanh"
        self.branches = nn.ModuleList(
            [
                nn.Sequential(
                    nn.Linear(2048, block_hidden),
                    nn.LayerNorm(block_hidden),
                    nn.Tanh(),
                )
                for _ in range(4)
            ]
        )
        self.out = nn.Linear(4 * block_hidden, TOTAL_LOGITS)

    def forward(self, x: torch.Tensor) -> list[torch.Tensor]:
        chunks = torch.split(x, 2048, dim=-1)
        h = torch.cat([br(ch) for br, ch in zip(self.branches, chunks)], dim=-1)
        logits = self.out(h)
        return list(torch.split(logits, HEAD_SIZES, dim=-1))


def build_reader_model(arch: str, d_in: int = 8192, hidden: int = 128) -> nn.Module:
    if arch == "linear":
        return FactorizedReadout(d_in, arch="linear")
    if arch == "small_mlp":
        return FactorizedReadout(d_in, arch="small_mlp", hidden=hidden, dropout=0.15)
    if arch == "bottleneck_silu":
        return BottleneckSiLU(d_in, bottleneck=64, dropout=0.15)
    if arch == "block_factorized_tanh":
        return BlockFactorizedTanh(d_in, block_hidden=32)
    raise ValueError(f"Unknown reader arch: {arch}")


def build_label_matrix(items: list[dict]) -> dict[str, np.ndarray]:
    return {
        h: np.array([HEAD_LABEL_TO_IDX[h][it["labels"][h]] for it in items], dtype=np.int64)
        for h, _ in HEAD_SPECS
    }


def macro_f1(y_true: np.ndarray, y_pred: np.ndarray, n_classes: int) -> float:
    f1s = []
    for c in range(n_classes):
        tp = int(((y_true == c) & (y_pred == c)).sum())
        fp = int(((y_true != c) & (y_pred == c)).sum())
        fn = int(((y_true == c) & (y_pred != c)).sum())
        if tp + fp + fn == 0:
            continue
        f1s.append((2.0 * tp) / (2.0 * tp + fp + fn))
    return float(sum(f1s) / len(f1s)) if f1s else 0.0


def _softmax_np(z: np.ndarray) -> np.ndarray:
    z_shift = z - np.max(z, axis=1, keepdims=True)
    e = np.exp(z_shift)
    return e / np.sum(e, axis=1, keepdims=True)


def _compute_ece(probs: np.ndarray, y_true: np.ndarray, n_bins: int = 10) -> float:
    conf = np.max(probs, axis=1)
    pred = np.argmax(probs, axis=1)
    acc = (pred == y_true).astype(np.float64)
    edges = np.linspace(0.0, 1.0, n_bins + 1)
    ece = 0.0
    n = len(y_true)
    for b in range(n_bins):
        lo, hi = edges[b], edges[b + 1]
        if b == n_bins - 1:
            mask = (conf >= lo) & (conf <= hi)
        else:
            mask = (conf >= lo) & (conf < hi)
        if np.any(mask):
            ece += (float(np.sum(mask)) / max(1, n)) * abs(float(np.mean(acc[mask])) - float(np.mean(conf[mask])))
    return float(ece)


def evaluate_logits(
    head_logits_or_probs: list[np.ndarray],
    items: list[dict],
    y_true: dict[str, np.ndarray],
    is_probs: bool = False,
    ref_metrics: dict | None = None,
) -> dict:
    n = len(items)
    probs_by_head: dict[str, np.ndarray] = {}
    logits_by_head: dict[str, np.ndarray] = {}

    per_head = {}
    f1_list = []
    nlls = []
    briers = []
    raw_margins = []
    rms_list = []

    for (hname, labels), arr in zip(HEAD_SPECS, head_logits_or_probs):
        arr64 = np.asarray(arr, dtype=np.float64)
        if is_probs:
            p = np.clip(arr64, 1e-12, 1.0)
            p = p / np.sum(p, axis=1, keepdims=True)
            z = np.log(p)
            z = z - np.mean(z, axis=1, keepdims=True)
        else:
            z = arr64
            p = _softmax_np(z)
        probs_by_head[hname] = p
        logits_by_head[hname] = z

        yt = y_true[hname]
        pred = np.argmax(p, axis=1)
        acc = float((pred == yt).mean()) * 100.0
        mf1 = macro_f1(yt, pred, len(labels)) * 100.0
        per_head[hname] = {"acc_pct": round(acc, 4), "macro_f1_pct": round(mf1, 4)}
        f1_list.append(mf1)

        nlls.append(float(-np.mean(np.log(np.clip(p[np.arange(n), yt], 1e-12, 1.0)))))
        onehot = np.zeros_like(p)
        onehot[np.arange(n), yt] = 1.0
        briers.append(float(np.mean(np.sum((p - onehot) ** 2, axis=1))))

        true_z = z[np.arange(n), yt]
        z_mask = z.copy()
        z_mask[np.arange(n), yt] = -1e18
        max_other = np.max(z_mask, axis=1)
        raw_margins.append(float(np.mean(true_z - max_other)))
        rms_list.append(float(np.sqrt(np.mean(z**2))))

    mean_6h_f1 = float(sum(f1_list) / len(f1_list))
    mean_nll = float(np.mean(nlls))
    mean_brier = float(np.mean(briers))
    raw_margin = float(np.mean(raw_margins))
    logit_rms = float(np.mean(rms_list))
    norm_margin = float(raw_margin / max(logit_rms, 1e-8))
    ece_compat = _compute_ece(probs_by_head["z_compatibility"], y_true["z_compatibility"], n_bins=10)

    compat_pred = np.argmax(probs_by_head["z_compatibility"], axis=1)
    compat_true = y_true["z_compatibility"]

    groups = defaultdict(list)
    for idx, it in enumerate(items):
        if it["transformation_family"] in CF_FAMILIES:
            groups[(it["transformation_family"], it["group_id"])].append(idx)
    cf_by_fam = defaultdict(lambda: [0, 0])
    cf_ok = cf_tot = 0
    for (fam, _gid), idxs in groups.items():
        ok = all(int(compat_pred[i]) == int(compat_true[i]) for i in idxs)
        cf_by_fam[fam][0] += int(ok)
        cf_by_fam[fam][1] += 1
        cf_ok += int(ok)
        cf_tot += 1

    # F10 unresolved abstention (matches s02d3a logic verbatim)
    tp_u = fp_u = fn_u = 0
    for idx in range(n):
        is_true_u = int(compat_true[idx]) == 3
        is_pred_u = (int(compat_pred[idx]) == 3) or (
            max(float(probs_by_head["z_compatibility"][idx][3]), float(probs_by_head["z_sufficiency"][idx][3])) >= 0.45
        )
        if is_true_u and is_pred_u:
            tp_u += 1
        elif (not is_true_u) and is_pred_u:
            fp_u += 1
        elif is_true_u and (not is_pred_u):
            fn_u += 1
    prec_u = (100.0 * tp_u / (tp_u + fp_u)) if (tp_u + fp_u) else 0.0
    rec_u = (100.0 * tp_u / (tp_u + fn_u)) if (tp_u + fn_u) else 0.0
    f1_u = (2.0 * prec_u * rec_u / (prec_u + rec_u)) if (prec_u + rec_u) else 0.0

    fam_idxs = defaultdict(list)
    for idx, it in enumerate(items):
        fam_idxs[it["transformation_family"]].append(idx)
    fam_acc = {}
    for fam, idxs in sorted(fam_idxs.items()):
        fam_acc[fam] = round(float(np.mean([compat_pred[i] == compat_true[i] for i in idxs])) * 100.0, 4)

    out = {
        "mean_6head_macro_f1_pct": round(mean_6h_f1, 4),
        "z_compatibility_acc_pct": round(per_head["z_compatibility"]["acc_pct"], 4),
        "counterfactual_consistency_pct": round((100.0 * cf_ok / max(1, cf_tot)), 4),
        "counterfactual_passed": cf_ok,
        "counterfactual_denominator": cf_tot,
        "counterfactual_by_family": {k: f"{v[0]}/{v[1]} ({100.0*v[0]/v[1]:.1f}%)" for k, v in sorted(cf_by_fam.items())},
        "f10_unresolved_abstention": {
            "precision_pct": round(prec_u, 4),
            "recall_pct": round(rec_u, 4),
            "f1_pct": round(f1_u, 4),
            "tp": tp_u,
            "fp": fp_u,
            "fn": fn_u,
        },
        "mean_nll": round(mean_nll, 6),
        "mean_brier": round(mean_brier, 6),
        "ece_compat": round(ece_compat, 6),
        "raw_margin": round(raw_margin, 6),
        "logit_rms": round(logit_rms, 6),
        "norm_margin": round(norm_margin, 6),
        "per_head": per_head,
        "compat_acc_by_family_pct": fam_acc,
    }

    if ref_metrics is not None:
        d_f1 = out["mean_6head_macro_f1_pct"] - ref_metrics["mean_6head_macro_f1_pct"]
        d_acc = out["z_compatibility_acc_pct"] - ref_metrics["z_compatibility_acc_pct"]
        d_cf = out["counterfactual_consistency_pct"] - ref_metrics["counterfactual_consistency_pct"]
        d_nll = out["mean_nll"] - ref_metrics["mean_nll"]
        d_brier = out["mean_brier"] - ref_metrics["mean_brier"]
        d_raw = out["raw_margin"] - ref_metrics["raw_margin"]
        d_norm = out["norm_margin"] - ref_metrics["norm_margin"]
        rms_ratio = out["logit_rms"] / max(ref_metrics["logit_rms"], 1e-8)

        fam_deltas = {
            fam: round(fam_acc[fam] - ref_metrics["compat_acc_by_family_pct"][fam], 4)
            for fam in fam_acc
        }
        worst_fam_d = min(fam_deltas.values())
        hist_ret_d = float(np.mean([fam_deltas[f] for f in HIGH_RETENTION_FAMILIES]))

        cat_raw = bool((d_raw < -0.05) or (d_f1 < -2.0))
        cat_sn = bool(d_norm < -0.05)
        cat_nll = bool(d_nll > 0.05)
        cat_comb = bool(cat_raw or cat_sn or cat_nll)

        out["comparison_vs_ref"] = {
            "delta_6h_f1_pp": round(d_f1, 4),
            "delta_compat_acc_pp": round(d_acc, 4),
            "delta_cf_pct": round(d_cf, 4),
            "delta_nll": round(d_nll, 6),
            "delta_brier": round(d_brier, 6),
            "delta_raw_margin": round(d_raw, 6),
            "delta_norm_margin": round(d_norm, 6),
            "logit_rms_ratio": round(rms_ratio, 6),
            "worst_family_delta_pp": round(worst_fam_d, 4),
            "hist_high_fam_retention_pp": round(hist_ret_d, 4),
            "family_deltas_pp": fam_deltas,
            "cat_raw": cat_raw,
            "cat_Sn": cat_sn,
            "cat_nll": cat_nll,
            "cat_combined": cat_comb,
        }
    return out


@torch.no_grad()
def predict_model_logits(model: nn.Module, x: np.ndarray, device: str = "cuda") -> list[np.ndarray]:
    model.eval()
    xt = torch.from_numpy(x).to(device)
    logits = model(xt)
    return [lg.detach().cpu().numpy() for lg in logits]


def train_reader_seed(
    arch: str,
    hidden: int,
    epochs: int,
    seed: int,
    x_tr: np.ndarray,
    y_tr: dict[str, np.ndarray],
    x_dv: np.ndarray,
    y_dv: dict[str, np.ndarray],
    dv_items: list[dict],
    device: str = "cuda",
) -> tuple[nn.Module, float, float]:
    set_deterministic(seed)
    t0 = time.perf_counter()

    model = build_reader_model(arch, d_in=x_tr.shape[1], hidden=hidden).to(device)
    opt = torch.optim.AdamW(model.parameters(), lr=1e-3, weight_decay=1e-2)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=epochs)
    ce = nn.CrossEntropyLoss()

    xt = torch.from_numpy(x_tr).to(device)
    xd = torch.from_numpy(x_dv).to(device)
    yt_t = [torch.from_numpy(y_tr[h]).to(device) for h, _ in HEAD_SPECS]
    n = x_tr.shape[0]
    batch_size = 64

    best_f1 = -1.0
    best_state = None
    for _ep in range(epochs):
        model.train()
        perm = torch.randperm(n, device=device)
        for s in range(0, n, batch_size):
            idx = perm[s : s + batch_size]
            opt.zero_grad(set_to_none=True)
            hl = model(xt[idx])
            loss = sum(ce(lg, yt_t[hi][idx]) for hi, lg in enumerate(hl)) / len(HEAD_SPECS)
            loss.backward()
            opt.step()
        sched.step()

        model.eval()
        with torch.no_grad():
            hl_dv = model(xd)
            f1s = []
            for (h, lbls), lg in zip(HEAD_SPECS, hl_dv):
                pred = lg.argmax(dim=-1).cpu().numpy()
                f1s.append(macro_f1(y_dv[h], pred, len(lbls)) * 100.0)
            mf1 = sum(f1s) / len(f1s)
        if mf1 > best_f1:
            best_f1 = mf1
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}

    model.load_state_dict(best_state)
    model.eval()
    return model, best_f1, round(time.perf_counter() - t0, 4)


# =============================================================================
# GEOMETRY HELPERS (PER-SEED BEFORE POOLING)
# =============================================================================
def _effective_rank_and_energy(svals: np.ndarray) -> dict:
    s2 = (svals.astype(np.float64)) ** 2
    tot = float(np.sum(s2))
    if tot <= 1e-18:
        return {"effective_rank": 0.0, "top1_frac": 0.0, "top2_frac": 0.0, "top4_frac": 0.0, "top8_frac": 0.0, "top8_svals": []}
    p = s2 / tot
    p_nz = p[p > 1e-15]
    erank = float(np.exp(-np.sum(p_nz * np.log(p_nz))))
    cum = np.cumsum(p)
    return {
        "effective_rank": round(erank, 4),
        "top1_frac": round(float(cum[min(0, len(cum) - 1)]), 4),
        "top2_frac": round(float(cum[min(1, len(cum) - 1)]), 4),
        "top4_frac": round(float(cum[min(3, len(cum) - 1)]), 4),
        "top8_frac": round(float(cum[min(7, len(cum) - 1)]), 4),
        "top8_svals": [round(float(v), 5) for v in svals[:8]],
    }


def _svd_summary(mat: np.ndarray) -> dict:
    # Center rows slightly? Actually inspect raw centered vs uncentered — let's report centered for activation/grad spectra
    _, s, vh = np.linalg.svd(mat.astype(np.float64), full_matrices=False)
    info = _effective_rank_and_energy(s)
    return info, vh


def _subspace_cosines(vh_a: np.ndarray, vh_b: np.ndarray, ks=(1, 2, 4, 8)) -> dict:
    res = {}
    for k in ks:
        ka = min(k, vh_a.shape[0], vh_b.shape[0])
        if ka == 0:
            res[f"k{k}"] = 0.0
            continue
        ua = vh_a[:ka]
        ub = vh_b[:ka]
        ov = np.linalg.svd(ua @ ub.T, compute_uv=False)
        res[f"k{k}_rms_cos"] = round(float(np.sqrt(np.mean(ov**2))), 4)
        res[f"k{k}_top1_cos"] = round(float(ov[0]), 4)
    return res


def compute_loss_input_gradients(model: nn.Module, x_np: np.ndarray, y_dict: dict[str, np.ndarray], device: str = "cuda") -> np.ndarray:
    """Compute gradient of 6-head task CE w.r.t. shared input representation h in R^8192."""
    model.eval()
    ce = nn.CrossEntropyLoss(reduction="sum")
    xt = torch.from_numpy(x_np).to(device).detach().requires_grad_(True)
    hl = model(xt)
    loss = torch.zeros((), device=device)
    for (h, _), lg in zip(HEAD_SPECS, hl):
        yt = torch.from_numpy(y_dict[h]).to(device)
        loss = loss + ce(lg, yt)
    loss = loss / float(len(HEAD_SPECS))
    (g,) = torch.autograd.grad(loss, xt, retain_graph=False)
    return g.detach().cpu().numpy().astype(np.float64)


def compute_gap_input_gradients(mlp: nn.Module, lin: nn.Module, x_np: np.ndarray, device: str = "cuda") -> np.ndarray:
    """Compute gradient of ||f_mlp(h) - f_lin(h)||^2 w.r.t. shared input representation h."""
    mlp.eval()
    lin.eval()
    xt = torch.from_numpy(x_np).to(device).detach().requires_grad_(True)
    l_mlp = torch.cat(mlp(xt), dim=-1)
    with torch.no_grad():
        l_lin = torch.cat(lin(xt), dim=-1)
    gap_sq = torch.sum((l_mlp - l_lin) ** 2)
    (g,) = torch.autograd.grad(gap_sq, xt, retain_graph=False)
    return g.detach().cpu().numpy().astype(np.float64)


def extract_smallmlp_hidden(model: FactorizedReadout, x_np: np.ndarray, device: str = "cuda") -> tuple[np.ndarray, np.ndarray]:
    """Extract 128-d pre-GELU (after LayerNorm) and post-GELU activations for SmallMLP."""
    model.eval()
    xt = torch.from_numpy(x_np).to(device)
    with torch.no_grad():
        u = model.net[1](model.net[0](xt))  # Linear -> LayerNorm
        a = F.gelu(u)
    return u.cpu().numpy().astype(np.float64), a.cpu().numpy().astype(np.float64)


def analyze_flight1_geometry(
    mlp_models: list[tuple[int, FactorizedReadout]],
    lin_models: list[tuple[int, FactorizedReadout]],
    x_tr: np.ndarray,
    y_tr: dict[str, np.ndarray],
    tr_items: list[dict],
    device: str = "cuda",
) -> dict:
    # 1. Parameter Space (SmallMLP net[0].weight [128, 8192] vs Linear [20, 8192])
    mlp_w1s = [m.net[0].weight.detach().cpu().numpy().astype(np.float64) for _, m in mlp_models]
    lin_ws = [m.net.weight.detach().cpu().numpy().astype(np.float64) for _, m in lin_models]

    param_per_seed_mlp = []
    param_vhs_mlp = []
    for (sd, _), w in zip(mlp_models, mlp_w1s):
        info, vh = _svd_summary(w)
        param_per_seed_mlp.append({"seed": sd, **info})
        param_vhs_mlp.append(vh)
    param_pooled_mlp_info, _ = _svd_summary(np.mean(mlp_w1s, axis=0))

    raw_w1_cos_pairs = []
    sub_w1_k8_pairs = []
    for i in range(len(mlp_w1s)):
        for j in range(i + 1, len(mlp_w1s)):
            a_f = mlp_w1s[i].reshape(-1)
            b_f = mlp_w1s[j].reshape(-1)
            raw_w1_cos_pairs.append(float(np.dot(a_f, b_f) / (np.linalg.norm(a_f) * np.linalg.norm(b_f) + 1e-12)))
            sub_w1_k8_pairs.append(_subspace_cosines(param_vhs_mlp[i], param_vhs_mlp[j], ks=(8,))["k8_rms_cos"])

    param_per_seed_lin = []
    for (sd, _), w in zip(lin_models, lin_ws):
        info, _ = _svd_summary(w)
        param_per_seed_lin.append({"seed": sd, **info})
    param_pooled_lin_info, _ = _svd_summary(np.mean(lin_ws, axis=0))
    raw_lin_cos_pairs = []
    for i in range(len(lin_ws)):
        for j in range(i + 1, len(lin_ws)):
            a_f = lin_ws[i].reshape(-1)
            b_f = lin_ws[j].reshape(-1)
            raw_lin_cos_pairs.append(float(np.dot(a_f, b_f) / (np.linalg.norm(a_f) * np.linalg.norm(b_f) + 1e-12)))

    # 2. Activation Space (128-d pre-GELU u and post-GELU a on W1..W6)
    acts_u = []
    acts_a = []
    act_a_per_seed = []
    v1_a_list = []
    for sd, m in mlp_models:
        u, a = extract_smallmlp_hidden(m, x_tr, device=device)
        acts_u.append(u)
        acts_a.append(a)
        info_a, vh_a = _svd_summary(a - a.mean(axis=0, keepdims=True))
        act_a_per_seed.append({"seed": sd, **info_a})
        v1_a_list.append(vh_a[0])

    act_pooled_a_info, _ = _svd_summary(np.mean([a - a.mean(axis=0, keepdims=True) for a in acts_a], axis=0))
    raw_v1_act_cos = []
    proc_act_cos = []
    gelu_noneq_ratios = []
    for i in range(len(mlp_models)):
        for j in range(i + 1, len(mlp_models)):
            raw_v1_act_cos.append(abs(float(np.dot(v1_a_list[i], v1_a_list[j]))))
            # Procrustes aligning u_i @ R -> u_j on W1..W6
            u_i, u_j = acts_u[i], acts_u[j]
            m_svd_u, _, m_svd_vt = np.linalg.svd(u_i.T @ u_j, full_matrices=False)
            R = m_svd_u @ m_svd_vt
            u_rot = u_i @ R
            a_i = acts_a[i]
            # GELU(R u_i) vs R GELU(u_i)
            gelu_u_rot = F.gelu(torch.from_numpy(u_rot)).numpy()
            r_gelu_u = a_i @ R
            gelu_noneq = float(np.linalg.norm(gelu_u_rot - r_gelu_u) / (np.linalg.norm(gelu_u_rot) + 1e-12))
            gelu_noneq_ratios.append(gelu_noneq)
            a_j = acts_a[j]
            m_a_u, _, m_a_vt = np.linalg.svd(a_i.T @ a_j, full_matrices=False)
            R_a = m_a_u @ m_a_vt
            a_rot = a_i @ R_a
            p_cos = float(np.sum(a_rot * a_j) / (np.linalg.norm(a_rot) * np.linalg.norm(a_j) + 1e-12))
            proc_act_cos.append(p_cos)

    # 3. Functional Space (logit gap delta f(h) & input-space gradient sensitivity g_i(h) in shared R^8192)
    logit_gaps = []
    grad_mlp_list = []
    grad_lin_list = []
    grad_gap_list = []
    grad_mlp_per_seed = []
    grad_mlp_vhs = []
    grad_lin_per_seed = []
    grad_lin_vhs = []
    grad_gap_per_seed = []
    grad_gap_vhs = []
    fdiff_per_seed = []

    for (sd_m, m_mlp), (sd_l, m_lin) in zip(mlp_models, lin_models):
        lm = np.concatenate(predict_model_logits(m_mlp, x_tr, device=device), axis=-1)
        ll = np.concatenate(predict_model_logits(m_lin, x_tr, device=device), axis=-1)
        df = lm - ll
        logit_gaps.append(df)
        info_df, _ = _svd_summary(df - df.mean(axis=0, keepdims=True))
        fdiff_per_seed.append({"seed": sd_m, **info_df})

        gm = compute_loss_input_gradients(m_mlp, x_tr, y_tr, device=device)
        gl = compute_loss_input_gradients(m_lin, x_tr, y_tr, device=device)
        gg = compute_gap_input_gradients(m_mlp, m_lin, x_tr, device=device)

        grad_mlp_list.append(gm)
        grad_lin_list.append(gl)
        grad_gap_list.append(gg)

        im, vhm = _svd_summary(gm)
        il, vhl = _svd_summary(gl)
        ig, vhg = _svd_summary(gg)
        grad_mlp_per_seed.append({"seed": sd_m, **im})
        grad_mlp_vhs.append(vhm)
        grad_lin_per_seed.append({"seed": sd_l, **il})
        grad_lin_vhs.append(vhl)
        grad_gap_per_seed.append({"seed": sd_m, **ig})
        grad_gap_vhs.append(vhg)

    fdiff_pooled_info, _ = _svd_summary(np.mean(logit_gaps, axis=0) - np.mean(logit_gaps, axis=0).mean(axis=0, keepdims=True))
    grad_mlp_pooled_info, vh_gm_pool = _svd_summary(np.mean(grad_mlp_list, axis=0))
    grad_lin_pooled_info, vh_gl_pool = _svd_summary(np.mean(grad_lin_list, axis=0))
    grad_gap_pooled_info, _ = _svd_summary(np.mean(grad_gap_list, axis=0))

    # Cross-seed subspace agreement in shared R^8192 input sensitivity space!
    seed_gm_subspace_k8 = []
    seed_gl_subspace_k8 = []
    seed_gm_gl_cross_k8 = []
    for i in range(len(mlp_models)):
        seed_gm_gl_cross_k8.append(_subspace_cosines(grad_mlp_vhs[i], grad_lin_vhs[i], ks=(1, 2, 4, 8)))
        for j in range(i + 1, len(mlp_models)):
            seed_gm_subspace_k8.append(_subspace_cosines(grad_mlp_vhs[i], grad_mlp_vhs[j], ks=(1, 2, 4, 8)))
            seed_gl_subspace_k8.append(_subspace_cosines(grad_lin_vhs[i], grad_lin_vhs[j], ks=(1, 2, 4, 8)))

    # Cross-world & cross-family stability of shared-space sensitivity for seed 0 (seed=101) and pooled
    w_half1 = np.array([it["world"] in ("W1_Avionics", "W2_Maritime", "W3_PowerGrid") for it in tr_items])
    w_half2 = ~w_half1
    f_half1 = np.array([it["transformation_family"][:3] in ("F01", "F02", "F03", "F04", "F05") for it in tr_items])
    f_half2 = ~f_half1

    gm0 = grad_mlp_list[0]
    _, vh_w1 = _svd_summary(gm0[w_half1])
    _, vh_w2 = _svd_summary(gm0[w_half2])
    _, vh_f1 = _svd_summary(gm0[f_half1])
    _, vh_f2 = _svd_summary(gm0[f_half2])

    return {
        "parameter_space": {
            "small_mlp_per_seed_w1": param_per_seed_mlp,
            "small_mlp_pooled_mean_w1": param_pooled_mlp_info,
            "small_mlp_pairwise_raw_cos_mean": round(float(np.mean(raw_w1_cos_pairs)), 4),
            "small_mlp_pairwise_k8_subspace_cos_mean": round(float(np.mean(sub_w1_k8_pairs)), 4),
            "linear_per_seed_w": param_per_seed_lin,
            "linear_pooled_mean_w": param_pooled_lin_info,
            "linear_pairwise_raw_cos_mean": round(float(np.mean(raw_lin_cos_pairs)), 4),
        },
        "activation_space_128d": {
            "small_mlp_post_gelu_per_seed": act_a_per_seed,
            "small_mlp_post_gelu_pooled_mean": act_pooled_a_info,
            "pairwise_raw_top1_pc_abs_cos_mean": round(float(np.mean(raw_v1_act_cos)), 4),
            "pairwise_procrustes_post_gelu_cos_mean": round(float(np.mean(proc_act_cos)), 4),
            "pairwise_gelu_non_equivariance_rel_mean": round(float(np.mean(gelu_noneq_ratios)), 4),
        },
        "functional_space": {
            "logit_gap_20d_per_seed": fdiff_per_seed,
            "logit_gap_20d_pooled": fdiff_pooled_info,
            "input_loss_grad_small_mlp_per_seed": grad_mlp_per_seed,
            "input_loss_grad_small_mlp_pooled": grad_mlp_pooled_info,
            "input_loss_grad_linear_per_seed": grad_lin_per_seed,
            "input_loss_grad_linear_pooled": grad_lin_pooled_info,
            "input_gap_grad_per_seed": grad_gap_per_seed,
            "input_gap_grad_pooled": grad_gap_pooled_info,
            "pairwise_small_mlp_input_subspace_cos_mean": {
                f"k{k}": round(float(np.mean([d[f"k{k}_rms_cos"] for d in seed_gm_subspace_k8])), 4) for k in (1, 2, 4, 8)
            },
            "pairwise_linear_input_subspace_cos_mean": {
                f"k{k}": round(float(np.mean([d[f"k{k}_rms_cos"] for d in seed_gl_subspace_k8])), 4) for k in (1, 2, 4, 8)
            },
            "matched_seed_mlp_vs_linear_input_subspace_cos_mean": {
                f"k{k}": round(float(np.mean([d[f"k{k}_rms_cos"] for d in seed_gm_gl_cross_k8])), 4) for k in (1, 2, 4, 8)
            },
            "cross_world_stability_seed101_W123_vs_W456": _subspace_cosines(vh_w1, vh_w2, ks=(1, 2, 4, 8)),
            "cross_family_stability_seed101_F01_05_vs_F06_10": _subspace_cosines(vh_f1, vh_f2, ks=(1, 2, 4, 8)),
        },
    }


# =============================================================================
# SURFACE 1 SHARED-COORDINATE LOW-RANK RESIDUAL INTERVENTION
# =============================================================================
class LowRankResidualTransform:
    """Standalone frozen shared-coordinate rank-r residual edit: h' = h + alpha * (h @ V) @ U_norm.T"""

    def __init__(self, V: np.ndarray, U_norm: np.ndarray, alpha: float, rank: int, metadata: dict):
        self.V = np.asarray(V, dtype=np.float32)          # (8192, r)
        self.U_norm = np.asarray(U_norm, dtype=np.float32) # (8192, r)
        self.alpha = float(alpha)
        self.rank = int(rank)
        self.metadata = dict(metadata)

    def apply(self, h: np.ndarray, alpha_override: float | None = None, sign: float = 1.0) -> np.ndarray:
        a = self.alpha if alpha_override is None else float(alpha_override)
        if a == 0.0:
            return h.copy()
        delta = (h @ self.V) @ self.U_norm.T
        return (h + (sign * a) * delta).astype(np.float32)

    def save_standalone(self, path: Path) -> str:
        # Strictly zero donor model weights saved!
        payload = {
            "schema": "forge.lfm3_00.standalone_residual_transform.v1",
            "V": torch.from_numpy(self.V.copy()),
            "U_norm": torch.from_numpy(self.U_norm.copy()),
            "alpha": float(self.alpha),
            "rank": int(self.rank),
            "metadata": self.metadata,
        }
        torch.save(payload, path)
        return sha256_file(path)

    @classmethod
    def load_standalone(cls, path: Path) -> "LowRankResidualTransform":
        ckpt = torch.load(path, map_location="cpu", weights_only=False)
        return cls(
            V=ckpt["V"].numpy(),
            U_norm=ckpt["U_norm"].numpy(),
            alpha=float(ckpt["alpha"]),
            rank=int(ckpt["rank"]),
            metadata=ckpt.get("metadata", {}),
        )


def fit_low_rank_residual_intervention(
    target_reader: nn.Module,
    rank: int,
    x_tr: np.ndarray,
    y_tr: dict[str, np.ndarray],
    teacher_probs_tr: list[np.ndarray] | None = None,
    seed: int = 20261126,
    epochs: int = 60,
    lr: float = 2e-3,
    device: str = "cuda",
) -> tuple[LowRankResidualTransform, float]:
    """Optimize rank-r residual edit h' = h + (h @ V) @ U.T on W1..W6 with target_reader 100% FROZEN."""
    set_deterministic(seed + rank)
    t0 = time.perf_counter()

    d = x_tr.shape[1]
    reader = target_reader.to(device).eval()
    for p in reader.parameters():
        p.requires_grad_(False)

    # Small orthogonal initialization for V and near-zero init for U so edit starts gentle
    g_init = torch.Generator(device="cpu").manual_seed(seed + rank)
    q_init = torch.linalg.qr(torch.randn(d, rank, generator=g_init))[0]
    V = nn.Parameter(q_init.to(device))
    U = nn.Parameter((0.02 * torch.linalg.qr(torch.randn(d, rank, generator=g_init))[0]).to(device))

    opt = torch.optim.AdamW([V, U], lr=lr, weight_decay=1e-2)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=epochs)
    ce = nn.CrossEntropyLoss()

    xt = torch.from_numpy(x_tr).to(device)
    yt_t = [torch.from_numpy(y_tr[h]).to(device) for h, _ in HEAD_SPECS]
    tp_t = [torch.from_numpy(p).to(device) for p in teacher_probs_tr] if teacher_probs_tr is not None else None
    n = x_tr.shape[0]
    batch_size = 64

    for _ep in range(epochs):
        perm = torch.randperm(n, device=device)
        for s in range(0, n, batch_size):
            idx = perm[s : s + batch_size]
            opt.zero_grad(set_to_none=True)
            xb = xt[idx]
            delta = (xb @ V) @ U.T
            xb_ed = xb + delta
            hl = reader(xb_ed)
            ce_loss = sum(ce(lg, yt_t[hi][idx]) for hi, lg in enumerate(hl)) / len(HEAD_SPECS)
            if tp_t is not None:
                kl_loss = sum(
                    F.kl_div(F.log_softmax(lg, dim=-1), tp_t[hi][idx], reduction="batchmean")
                    for hi, lg in enumerate(hl)
                ) / len(HEAD_SPECS)
                task_loss = 0.5 * ce_loss + 0.5 * kl_loss
            else:
                task_loss = ce_loss
            rel_pen = 1e-2 * (delta.pow(2).mean() / xb.pow(2).mean().clamp(min=1e-8))
            loss = task_loss + rel_pen
            loss.backward()
            opt.step()
        sched.step()

    with torch.no_grad():
        raw_delta = (xt @ V) @ U.T
        rms_x = float(torch.sqrt(torch.mean(xt.pow(2))).item())
        rms_d = float(torch.sqrt(torch.mean(raw_delta.pow(2))).item())
        scale = rms_x / max(rms_d, 1e-8)
        V_np = V.detach().cpu().numpy().astype(np.float32)
        U_norm_np = (U.detach() * scale).cpu().numpy().astype(np.float32)
        # Orthonormalize V and absorb R into U_norm without materializing an 8192x8192 dense matrix
        qv, rv = np.linalg.qr(V_np, mode="reduced")
        u_eff = U_norm_np @ rv.T
        _, ru = np.linalg.qr(u_eff, mode="reduced")
        s_uv = np.linalg.svd(ru, compute_uv=False)

    # Restore requires_grad if ever needed cleanly (though donors stay frozen)
    transform = LowRankResidualTransform(
        V=qv.astype(np.float32),
        U_norm=u_eff.astype(np.float32),
        alpha=1.0,
        rank=rank,
        metadata={
            "mode": "A3-Lin-Distill" if teacher_probs_tr is not None else "A3-MLP-Donor",
            "train_rms_scale_absorbed": round(scale, 6),
            "operator_top_svals": [round(float(v), 5) for v in s_uv],
        },
    )
    return transform, round(time.perf_counter() - t0, 4)


def make_random_subspace_control(rank: int, x_tr: np.ndarray, alpha: float, seed: int) -> LowRankResidualTransform:
    rng = np.random.default_rng(seed)
    d = x_tr.shape[1]
    V = np.linalg.qr(rng.standard_normal((d, rank)).astype(np.float32))[0].astype(np.float32)
    U = np.linalg.qr(rng.standard_normal((d, rank)).astype(np.float32))[0].astype(np.float32)
    delta_tr = (x_tr @ V) @ U.T
    rms_x = float(np.sqrt(np.mean(x_tr.astype(np.float64) ** 2)))
    rms_d = float(np.sqrt(np.mean(delta_tr.astype(np.float64) ** 2)))
    U_norm = (U * (rms_x / max(rms_d, 1e-8))).astype(np.float32)
    return LowRankResidualTransform(V=V, U_norm=U_norm, alpha=alpha, rank=rank, metadata={"mode": "A5-RandomSubspace", "seed": seed})


# =============================================================================
# CTG EDGE BUILDER (exposure_status: dev_lfm3_00_sanity)
# =============================================================================
def emit_ctg_edge(
    edge_id: str,
    arm: str,
    donor_id: str | None,
    recipient_id: str,
    recipient_arch: str,
    pre_gap_6h_f1_pp: float,
    rank: int | None,
    dose_alpha: float,
    eval_res: dict,
    ret_res: dict | None,
    cost_ms: float,
    mem_mib: dict,
    extra: dict | None = None,
) -> dict:
    comp = eval_res.get("comparison_vs_ref") or {}
    return {
        "schema_version": "ctg-edge-v03",
        "edge_id": edge_id,
        "experiment_id": EXPERIMENT_ID,
        "exposure_status": EXPOSURE_STATUS,
        "dependency_boundary": {
            "surface": "Neon_S02_D3a_frozen_LFM3",
            "train_split": "W1..W6",
            "dev_select_split": "W7..W8",
            "eval_split": "W9..W10_internal_transfer_test",
            "zero_neon_contact": True,
            "retired_ff_lfm3_terminal_opened": False,
            "jev_128_sealed_opened": False,
            "r3_eval_panel_opened": False,
            "standalone_test_time": arm not in ("A8-LogitBlend", "A8-ProcActPatch"),
        },
        "operator": {
            "arm": arm,
            "rank": rank,
            "dose_alpha": float(dose_alpha),
            "shared_coordinate_channel": "LFM3_0.5*(L14_attn+L15_conv)_span_8192",
        },
        "nodes": {
            "donor_id": donor_id,
            "recipient_before_id": recipient_id,
            "recipient_arch": recipient_arch,
        },
        "pre_intervention_features": {
            "recipient_w7_w8_gap_vs_donor_6h_f1_pp": round(float(pre_gap_6h_f1_pp), 4),
        },
        "measured_consequences": {
            "w9_w10_6h_f1_pct": eval_res["mean_6head_macro_f1_pct"],
            "w9_w10_compat_acc_pct": eval_res["z_compatibility_acc_pct"],
            "w9_w10_cf_pct": eval_res["counterfactual_consistency_pct"],
            "w9_w10_nll": eval_res["mean_nll"],
            "w9_w10_brier": eval_res["mean_brier"],
            "w9_w10_ece_compat": eval_res["ece_compat"],
            "w9_w10_raw_margin": eval_res["raw_margin"],
            "w9_w10_norm_margin": eval_res["norm_margin"],
            "w9_w10_logit_rms": eval_res["logit_rms"],
            "delta_6h_f1_pp": comp.get("delta_6h_f1_pp", 0.0),
            "delta_compat_acc_pp": comp.get("delta_compat_acc_pp", 0.0),
            "delta_cf_pct": comp.get("delta_cf_pct", 0.0),
            "delta_nll": comp.get("delta_nll", 0.0),
            "delta_brier": comp.get("delta_brier", 0.0),
            "delta_raw_margin": comp.get("delta_raw_margin", 0.0),
            "delta_norm_margin": comp.get("delta_norm_margin", 0.0),
            "logit_rms_ratio": comp.get("logit_rms_ratio", 1.0),
            "worst_family_delta_pp": comp.get("worst_family_delta_pp", 0.0),
            "hist_high_fam_retention_pp": comp.get("hist_high_fam_retention_pp", 0.0),
            "w1_w6_retention_delta_6h_f1_pp": (ret_res.get("comparison_vs_ref", {}).get("delta_6h_f1_pp") if ret_res else None),
            "cat_raw": comp.get("cat_raw", False),
            "cat_Sn": comp.get("cat_Sn", False),
            "cat_nll": comp.get("cat_nll", False),
            "cat_combined": comp.get("cat_combined", False),
        },
        "resource_expenditure": {
            "wall_ms": round(float(cost_ms), 3),
            "rss_mib": mem_mib["rss_mib"],
            "peak_rss_mib": mem_mib["peak_rss_mib"],
            "memory_telemetry_method": mem_mib["method"],
        },
        "extra": extra or {},
    }


def main() -> int:
    t_start = time.perf_counter()
    verify_writable_dir(RESULTS_DIR)
    mem_start = get_process_memory_mib()
    gpu_start = query_nvidia_smi()
    device = "cuda" if torch.cuda.is_available() else "cpu"
    print(f"[INIT] device={device} mem_start={mem_start} gpu={gpu_start}", flush=True)

    # Guard & load strictly DEV splits
    paths_to_check = [
        D3_DATA_DIR / "s02d3_teaching_train.json",
        D3_DATA_DIR / "s02d3_teaching_dev_select.json",
        D3_DATA_DIR / "s02d3_teaching_internal_transfer_test.json",
        D3_CACHE_DIR / "d3a_LFM3_Frozen.npz",
        D3_CACHE_DIR / "d3a_LFM3_Random.npz",
        D3_MODELS_DIR / "D3-LFM3-Frozen.pt",
        D3_MODELS_DIR / "D3-LFM3-Random.pt",
        LFM3_MODEL_DIR / "model.safetensors",
    ]
    for p in paths_to_check:
        ensure_dev_only_path(p)
        assert p.exists(), f"Missing required authorized input: {p}"

    tr_items = json.loads((D3_DATA_DIR / "s02d3_teaching_train.json").read_text(encoding="utf-8"))["items"]
    dv_items = json.loads((D3_DATA_DIR / "s02d3_teaching_dev_select.json").read_text(encoding="utf-8"))["items"]
    te_items = json.loads((D3_DATA_DIR / "s02d3_teaching_internal_transfer_test.json").read_text(encoding="utf-8"))["items"]
    y_tr, y_dv, y_te = build_label_matrix(tr_items), build_label_matrix(dv_items), build_label_matrix(te_items)

    z_fr = np.load(D3_CACHE_DIR / "d3a_LFM3_Frozen.npz")
    tr_raw, dv_raw, te_raw = z_fr["tr_sp"], z_fr["dv_sp"], z_fr["te_sp"]
    z_rn = np.load(D3_CACHE_DIR / "d3a_LFM3_Random.npz")

    # Standardize strictly on train (W1..W6)
    s_mean = tr_raw.mean(axis=0, keepdims=True).astype(np.float32)
    s_std = np.where(tr_raw.std(axis=0, keepdims=True) < 1e-6, 1.0, tr_raw.std(axis=0, keepdims=True)).astype(np.float32)
    x_tr = np.clip((tr_raw - s_mean) / s_std, -8.0, 8.0).astype(np.float32)
    x_dv = np.clip((dv_raw - s_mean) / s_std, -8.0, 8.0).astype(np.float32)
    x_te = np.clip((te_raw - s_mean) / s_std, -8.0, 8.0).astype(np.float32)

    # Verify byte-identical scaler match with D3-LFM3-Frozen.pt
    ckpt_a0 = torch.load(D3_MODELS_DIR / "D3-LFM3-Frozen.pt", map_location="cpu", weights_only=False)
    scaler_diff = float(
        max(
            np.max(np.abs(s_mean.squeeze(0) - np.asarray(ckpt_a0["scaler_mean"]))),
            np.max(np.abs(s_std.squeeze(0) - np.asarray(ckpt_a0["scaler_std"]))),
        )
    )
    assert scaler_diff < 1e-5, f"Train scaler mismatch vs frozen A0 ckpt: {scaler_diff}"

    # -------------------------------------------------------------------------
    # STEP 0 / FLIGHT 1A: LIVE LFM3 HOOK & CHECKPOINT PARITY VERIFICATION
    # -------------------------------------------------------------------------
    lfm3_sha = sha256_file(LFM3_MODEL_DIR / "model.safetensors")
    assert lfm3_sha == EXPECTED_LFM3_WEIGHTS_SHA, f"LFM3 weights SHA drift: {lfm3_sha}"
    print(f"[FLIGHT-1] Verifying live LFM3-1.7B-Base layers & hooks (sha={lfm3_sha[:16]}...)", flush=True)
    tok, lfm3_model = load_lfm3_backbone(random_init=False)
    assert len(lfm3_model.layers) == 24
    layer_14_type = str(lfm3_model.config.layer_types[14])
    layer_15_type = str(lfm3_model.config.layer_types[15])
    assert layer_14_type == "full_attention" and layer_15_type == "conv", (layer_14_type, layer_15_type)
    live_dv16, _, live_tel = extract_lfm3_features(dv_items[:16], tok, lfm3_model, batch_size=8)
    release_cuda_model(lfm3_model, tok)
    hook_diff = np.abs(live_dv16 - dv_raw[:16])
    hook_cos = np.sum(live_dv16 * dv_raw[:16], axis=1) / (
        np.linalg.norm(live_dv16, axis=1) * np.linalg.norm(dv_raw[:16], axis=1) + 1e-12
    )
    hook_parity = {
        "lfm3_weights_sha256": lfm3_sha,
        "num_hidden_layers": 24,
        "hook_layer_14_type": layer_14_type,
        "hook_layer_15_type": layer_15_type,
        "formula": "0.5*(hidden_states[15]+hidden_states[16]) -> [hq, hd, hq-hd, hq*hd]",
        "n_checked": 16,
        "max_abs_diff": round(float(np.max(hook_diff)), 6),
        "mean_cosine_sim": round(float(np.mean(hook_cos)), 8),
        "min_cosine_sim": round(float(np.min(hook_cos)), 8),
        "telemetry": live_tel,
    }
    print(f"[FLIGHT-1] Hook parity OK: max_abs={hook_parity['max_abs_diff']} min_cos={hook_parity['min_cosine_sim']}", flush=True)
    assert hook_parity["min_cosine_sim"] > 0.999, f"Hook parity failed: {hook_parity}"

    # -------------------------------------------------------------------------
    # FLIGHT 1B: A0 FROZEN BASELINE REPRODUCTION
    # -------------------------------------------------------------------------
    a0_seed_res = {}
    a0_dv_probs, a0_te_probs, a0_tr_probs = [], [], []
    for sd_i, st_dict in zip(ckpt_a0["seeds"], ckpt_a0["state_dicts"]):
        m = FactorizedReadout(8192, arch=ckpt_a0["arch"], hidden=128).to(device)
        m.load_state_dict(st_dict)
        ltr = predict_model_logits(m, x_tr, device=device)
        ldv = predict_model_logits(m, x_dv, device=device)
        lte = predict_model_logits(m, x_te, device=device)
        a0_tr_probs.append([_softmax_np(z) for z in ltr])
        a0_dv_probs.append([_softmax_np(z) for z in ldv])
        a0_te_probs.append([_softmax_np(z) for z in lte])
        a0_seed_res[str(sd_i)] = {
            "dev_select": evaluate_logits(ldv, dv_items, y_dv),
            "internal_transfer_test": evaluate_logits(lte, te_items, y_te),
        }
    a0_ens_dv = evaluate_logits([np.mean([p[h] for p in a0_dv_probs], axis=0) for h in range(6)], dv_items, y_dv, is_probs=True)
    a0_ens_te = evaluate_logits([np.mean([p[h] for p in a0_te_probs], axis=0) for h in range(6)], te_items, y_te, is_probs=True)
    a0_ens_tr = evaluate_logits([np.mean([p[h] for p in a0_tr_probs], axis=0) for h in range(6)], tr_items, y_tr, is_probs=True)
    print(
        f"[A0] Reproduced D3-LFM3-Frozen: dev_6hF1={a0_ens_dv['mean_6head_macro_f1_pct']:.2f}% "
        f"test_6hF1={a0_ens_te['mean_6head_macro_f1_pct']:.2f}% test_compat={a0_ens_te['z_compatibility_acc_pct']:.2f}%",
        flush=True,
    )
    assert abs(a0_ens_dv["mean_6head_macro_f1_pct"] - 89.27) < 0.1
    assert abs(a0_ens_te["mean_6head_macro_f1_pct"] - 87.82) < 0.1

    # Random backbone A0 reference
    ckpt_rn = torch.load(D3_MODELS_DIR / "D3-LFM3-Random.pt", map_location="cpu", weights_only=False)
    xr_te = np.clip((z_rn["te_sp"] - np.asarray(ckpt_rn["scaler_mean"])[None, :]) / np.asarray(ckpt_rn["scaler_std"])[None, :], -8.0, 8.0).astype(np.float32)
    rn_te_probs = []
    for st_dict in ckpt_rn["state_dicts"]:
        m = FactorizedReadout(8192, arch=ckpt_rn["arch"]).to(device)
        m.load_state_dict(st_dict)
        rn_te_probs.append([_softmax_np(z) for z in predict_model_logits(m, xr_te, device=device)])
    a0_random_te = evaluate_logits([np.mean([p[h] for p in rn_te_probs], axis=0) for h in range(6)], te_items, y_te, is_probs=True)

    # -------------------------------------------------------------------------
    # FLIGHT 1C: TRAIN READERS (A1 ORIGINAL, A2 MATCHED EXTRA, + HETEROGENEOUS)
    # -------------------------------------------------------------------------
    print("[FLIGHT-1] Training A1 (6+6 seeds), A2 controls (3+3+3 seeds), and heterogeneous recipients...", flush=True)
    ctg_edges: list[dict] = []
    all_models: dict[str, dict] = {}

    def _register_trained_model(
        mid: str, arch: str, hidden: int, epochs: int, seed: int, role: str
    ) -> dict:
        model, best_dv_f1, fit_sec = train_reader_seed(arch, hidden, epochs, seed, x_tr, y_tr, x_dv, y_dv, dv_items, device=device)
        l_tr = predict_model_logits(model, x_tr, device=device)
        l_dv = predict_model_logits(model, x_dv, device=device)
        l_te = predict_model_logits(model, x_te, device=device)
        ev_tr = evaluate_logits(l_tr, tr_items, y_tr)
        ev_dv = evaluate_logits(l_dv, dv_items, y_dv)
        ev_te = evaluate_logits(l_te, te_items, y_te)
        n_params = int(sum(p.numel() for p in model.parameters()))
        rec = {
            "id": mid,
            "arch": arch,
            "hidden": hidden,
            "epochs": epochs,
            "seed": seed,
            "role": role,
            "parameters": n_params,
            "fit_seconds": fit_sec,
            "model": model.cpu(),
            "train": ev_tr,
            "dev_select": ev_dv,
            "internal_transfer_test": ev_te,
        }
        all_models[mid] = rec
        return rec

    a1_lin_seeds = [_register_trained_model(f"A1-Linear-s{sd}", "linear", 0, 40, sd, "a1_or_recipient") for sd in (101, 202, 303, 404, 505, 606)]
    a1_mlp_seeds = [_register_trained_model(f"A1-SmallMLP-s{sd}", "small_mlp", 128, 40, sd, "a1_or_recipient") for sd in (101, 202, 303, 404, 505, 606)]

    a2_lin_120 = [_register_trained_model(f"A2-Linear-120ep-s{sd}", "linear", 0, 120, sd, "a2_control") for sd in (101, 202, 303)]
    a2_mlp_120 = [_register_trained_model(f"A2-SmallMLP-120ep-s{sd}", "small_mlp", 128, 120, sd, "a2_control") for sd in (101, 202, 303)]
    a2_wide_120 = [_register_trained_model(f"A2-SmallMLP-W192-120ep-s{sd}", "small_mlp", 192, 120, sd, "a2_control") for sd in (101, 202, 303)]

    low_mlp_recips = [_register_trained_model(f"Recip-SmallMLP-8ep-s{sd}", "small_mlp", 128, 8, sd, "recipient") for sd in (707, 808)]
    silu_recips = [_register_trained_model(f"Recip-BottleneckSiLU-s{sd}", "bottleneck_silu", 64, 40, sd, "recipient") for sd in (404, 505)]
    tanh_recips = [_register_trained_model(f"Recip-BlockTanh-s{sd}", "block_factorized_tanh", 32, 40, sd, "recipient") for sd in (404, 505)]

    def _ensemble_eval(records: list[dict], split_x: np.ndarray, split_items: list[dict], split_y: dict[str, np.ndarray]) -> dict:
        probs = []
        for rec in records:
            lg = predict_model_logits(rec["model"].to(device), split_x, device=device)
            probs.append([_softmax_np(z) for z in lg])
            rec["model"].cpu()
        return evaluate_logits([np.mean([p[h] for p in probs], axis=0) for h in range(6)], split_items, split_y, is_probs=True)

    tier_comparators = {
        "A0_D3_LFM3_Random": {"dev_select": None, "internal_transfer_test": a0_random_te},
        "A0_Original_D3_LFM3_Frozen_3seed": {"dev_select": a0_ens_dv, "internal_transfer_test": a0_ens_te, "per_seed": a0_seed_res},
        "A1_Original_Linear_40ep_seeds101_303": {"dev_select": _ensemble_eval(a1_lin_seeds[:3], x_dv, dv_items, y_dv), "internal_transfer_test": _ensemble_eval(a1_lin_seeds[:3], x_te, te_items, y_te)},
        "A1_Original_SmallMLP_40ep_seeds101_303": {"dev_select": _ensemble_eval(a1_mlp_seeds[:3], x_dv, dv_items, y_dv), "internal_transfer_test": _ensemble_eval(a1_mlp_seeds[:3], x_te, te_items, y_te)},
        "A2_Matched_Linear_120ep_3seed": {"dev_select": _ensemble_eval(a2_lin_120, x_dv, dv_items, y_dv), "internal_transfer_test": _ensemble_eval(a2_lin_120, x_te, te_items, y_te)},
        "A2_Matched_SmallMLP_120ep_3seed": {"dev_select": _ensemble_eval(a2_mlp_120, x_dv, dv_items, y_dv), "internal_transfer_test": _ensemble_eval(a2_mlp_120, x_te, te_items, y_te)},
        "A2_Matched_Wide192_120ep_3seed": {"dev_select": _ensemble_eval(a2_wide_120, x_dv, dv_items, y_dv), "internal_transfer_test": _ensemble_eval(a2_wide_120, x_te, te_items, y_te)},
    }

    # -------------------------------------------------------------------------
    # FLIGHT 1D: PER-SEED GEOMETRY BEFORE POOLING
    # -------------------------------------------------------------------------
    print("[FLIGHT-1] Running per-seed geometry reinspection (param / activation / functional)...", flush=True)
    mlp_pairs = [(r["seed"], r["model"].to(device)) for r in a1_mlp_seeds]
    lin_pairs = [(r["seed"], r["model"].to(device)) for r in a1_lin_seeds]
    geometry_report = analyze_flight1_geometry(mlp_pairs, lin_pairs, x_tr, y_tr, tr_items, device=device)
    for _, m in mlp_pairs + lin_pairs:
        m.cpu()
    mem_mid1 = get_process_memory_mib()

    # -------------------------------------------------------------------------
    # FLIGHT 2: FREEZE DONORS ON DEV_SELECT & MANUFACTURE A3 (RANKS 1,2,4,8)
    # -------------------------------------------------------------------------
    donor_mlp_rec = max(a1_mlp_seeds[:3], key=lambda r: r["dev_select"]["mean_6head_macro_f1_pct"])
    donor_lin_rec = max(a1_lin_seeds[:3], key=lambda r: r["dev_select"]["mean_6head_macro_f1_pct"])
    print(
        f"[FLIGHT-2] Frozen donors (selected strictly on W7-W8): "
        f"donor_mlp={donor_mlp_rec['id']} (dev6hF1={donor_mlp_rec['dev_select']['mean_6head_macro_f1_pct']:.2f}%) | "
        f"donor_lin={donor_lin_rec['id']} (dev6hF1={donor_lin_rec['dev_select']['mean_6head_macro_f1_pct']:.2f}%)",
        flush=True,
    )

    with torch.no_grad():
        donor_mlp_probs_tr = [_softmax_np(z).astype(np.float32) for z in predict_model_logits(donor_mlp_rec["model"].to(device), x_tr, device=device)]
        donor_mlp_rec["model"].cpu()

    a3_catalog = {}
    for variant_name, target_rec, teacher_probs in (
        ("A3-MLP-Donor", donor_mlp_rec, None),
        ("A3-Lin-Distill", donor_lin_rec, donor_mlp_probs_tr),
    ):
        rank_dict = {}
        target_m = target_rec["model"].to(device)
        ref_tr = target_rec["train"]
        ref_dv = target_rec["dev_select"]
        ref_te = target_rec["internal_transfer_test"]

        best_choice = None
        fallback_choice = None
        for r in RANKS:
            trf, fit_s = fit_low_rank_residual_intervention(
                target_reader=target_m,
                rank=r,
                x_tr=x_tr,
                y_tr=y_tr,
                teacher_probs_tr=teacher_probs,
                seed=20261126 if teacher_probs is None else 20261226,
                epochs=60,
                lr=2e-3,
                device=device,
            )
            dose_rows = {}
            for alpha in DOSES:
                x_tr_e = trf.apply(x_tr, alpha_override=alpha)
                x_dv_e = trf.apply(x_dv, alpha_override=alpha)
                x_te_e = trf.apply(x_te, alpha_override=alpha)
                ev_tr = evaluate_logits(predict_model_logits(target_m, x_tr_e, device=device), tr_items, y_tr, ref_metrics=ref_tr)
                ev_dv = evaluate_logits(predict_model_logits(target_m, x_dv_e, device=device), dv_items, y_dv, ref_metrics=ref_dv)
                ev_te = evaluate_logits(predict_model_logits(target_m, x_te_e, device=device), te_items, y_te, ref_metrics=ref_te)
                # Verify A7 zero identity at alpha == 0.0
                if alpha == 0.0:
                    assert float(np.max(np.abs(x_dv_e - x_dv))) == 0.0
                    assert ev_te["comparison_vs_ref"]["delta_6h_f1_pp"] == 0.0
                dose_key = f"alpha_{alpha:.2f}"
                dose_rows[dose_key] = {
                    "alpha": alpha,
                    "train_retention": ev_tr,
                    "dev_select": ev_dv,
                    "internal_transfer_test": ev_te,
                }
                if alpha > 0.0:
                    d_f1_dv = ev_dv["mean_6head_macro_f1_pct"]
                    d_nll_dv = ev_dv["comparison_vs_ref"]["delta_nll"]
                    ret_tr = ev_tr["comparison_vs_ref"]["delta_6h_f1_pp"]
                    cand_tuple = (round(d_f1_dv, 4), round(ev_dv["z_compatibility_acc_pct"], 4), -r, -alpha)
                    if fallback_choice is None or cand_tuple > fallback_choice[0]:
                        fallback_choice = (cand_tuple, r, alpha, dose_rows[dose_key])
                    if d_nll_dv <= 0.02 and ret_tr >= -1.0:
                        if best_choice is None or cand_tuple > best_choice[0]:
                            best_choice = (cand_tuple, r, alpha, dose_rows[dose_key])
            rank_dict[f"r{r}"] = {
                "rank": r,
                "fit_seconds": fit_s,
                "transform": trf,
                "operator_top_svals": trf.metadata["operator_top_svals"],
                "train_rms_scale_absorbed": trf.metadata["train_rms_scale_absorbed"],
                "doses": dose_rows,
            }
        target_m.cpu()
        guard_met = best_choice is not None
        chosen = best_choice if guard_met else fallback_choice
        _, r_star, alpha_star, chosen_row = chosen
        trf_star = rank_dict[f"r{r_star}"]["transform"]
        trf_star.alpha = float(alpha_star)

        a3_catalog[variant_name] = {
            "donor_id": target_rec["id"],
            "ranks": rank_dict,
            "frozen_selection_strictly_dev": {
                "selected_rank": r_star,
                "selected_alpha": alpha_star,
                "nll_and_retention_guard_met": guard_met,
                "dev_select": chosen_row["dev_select"],
                "internal_transfer_test": chosen_row["internal_transfer_test"],
                "train_retention": chosen_row["train_retention"],
            },
            "transform_star": trf_star,
        }
        print(
            f"[FLIGHT-2] {variant_name} frozen (W7-W8): r*={r_star} alpha*={alpha_star} guard={guard_met} | "
            f"dev6hF1={chosen_row['dev_select']['mean_6head_macro_f1_pct']:.2f}% (d={chosen_row['dev_select']['comparison_vs_ref']['delta_6h_f1_pp']:+.2f}pp) | "
            f"test6hF1={chosen_row['internal_transfer_test']['mean_6head_macro_f1_pct']:.2f}% (d={chosen_row['internal_transfer_test']['comparison_vs_ref']['delta_6h_f1_pp']:+.2f}pp) | "
            f"dNLL={chosen_row['internal_transfer_test']['comparison_vs_ref']['delta_nll']:+.4f}",
            flush=True,
        )

    # Save Primary Standalone Surface-1 Artifact & Verify Zero Donor Weights + Isolated Reload
    primary_variant = "A3-MLP-Donor"
    primary_trf: LowRankResidualTransform = a3_catalog[primary_variant]["transform_star"]
    distill_trf: LowRankResidualTransform = a3_catalog["A3-Lin-Distill"]["transform_star"]
    saved_sha = primary_trf.save_standalone(FROZEN_EDIT_PT_PATH)
    ckpt_inspect = torch.load(FROZEN_EDIT_PT_PATH, map_location="cpu", weights_only=False)
    assert set(ckpt_inspect.keys()) == {"schema", "V", "U_norm", "alpha", "rank", "metadata"}, f"Unexpected keys in standalone artifact: {ckpt_inspect.keys()}"
    del ckpt_inspect

    # -------------------------------------------------------------------------
    # FLIGHT 3: FREEZE 12-RECIPIENT ROSTER BEFORE EVALUATING A4..A8
    # -------------------------------------------------------------------------
    frozen_recip_list = [
        a1_lin_seeds[3], a1_lin_seeds[4], a1_lin_seeds[5],           # Linear seeds 404, 505, 606
        a1_mlp_seeds[3], a1_mlp_seeds[4], a1_mlp_seeds[5],           # SmallMLP unseen seeds 404, 505, 606
        low_mlp_recips[0], low_mlp_recips[1],                        # SmallMLP-8ep weak same-arch 707, 808
        silu_recips[0], silu_recips[1],                              # BottleneckSiLU 404, 505
        tanh_recips[0], tanh_recips[1],                              # BlockFactorizedTanh 404, 505
    ]
    donor_dev_f1 = donor_mlp_rec["dev_select"]["mean_6head_macro_f1_pct"]
    frozen_roster_metadata = []
    for rec in frozen_recip_list:
        gap_dv = donor_dev_f1 - rec["dev_select"]["mean_6head_macro_f1_pct"]
        frozen_roster_metadata.append({
            "recipient_id": rec["id"],
            "arch": rec["arch"],
            "hidden": rec["hidden"],
            "epochs": rec["epochs"],
            "seed": rec["seed"],
            "parameters": rec["parameters"],
            "pre_w7_w8_6h_f1_pct": rec["dev_select"]["mean_6head_macro_f1_pct"],
            "pre_w7_w8_gap_vs_donor_mlp_pp": round(gap_dv, 4),
            "pre_w9_w10_6h_f1_pct": rec["internal_transfer_test"]["mean_6head_macro_f1_pct"],
            "pre_w9_w10_compat_acc_pct": rec["internal_transfer_test"]["z_compatibility_acc_pct"],
            "pre_w9_w10_cf_pct": rec["internal_transfer_test"]["counterfactual_consistency_pct"],
            "pre_w9_w10_nll": rec["internal_transfer_test"]["mean_nll"],
        })

    # Reload standalone transform from disk cleanly (zero donor access!)
    reloaded_primary_trf = LowRankResidualTransform.load_standalone(FROZEN_EDIT_PT_PATH)
    # Also verify exact reload parity against in-memory primary_trf
    x_te_mem = primary_trf.apply(x_te)
    x_te_rel = reloaded_primary_trf.apply(x_te)
    reload_max_diff = float(np.max(np.abs(x_te_mem - x_te_rel)))
    assert reload_max_diff == 0.0, f"Isolated reload mismatch: {reload_max_diff}"

    # Prepare A5 (5 random draws matched to primary r*, alpha* and distill r*, alpha*), A6, A7
    a5_prim_trfs = [make_random_subspace_control(primary_trf.rank, x_tr, primary_trf.alpha, 9001 + k) for k in range(5)]
    a5_dist_trfs = [make_random_subspace_control(distill_trf.rank, x_tr, distill_trf.alpha, 9101 + k) for k in range(5)]

    # Precompute A8 donor logits & Procrustes rotations on W1..W6 for diagnostic reference
    with torch.no_grad():
        dm = donor_mlp_rec["model"].to(device)
        donor_te_logits = predict_model_logits(dm, x_te, device=device)
        donor_tr_u, donor_tr_a = extract_smallmlp_hidden(dm, x_tr, device=device)
        donor_te_u, donor_te_a = extract_smallmlp_hidden(dm, x_te, device=device)
        dm.cpu()

    print("[FLIGHT-3] Evaluating A4 (reloaded standalone), A5 (5 random), A6 (neg-sign), A7 (zero), A8 (diagnostic) across 12 frozen recipients...", flush=True)
    mem_mid2 = get_process_memory_mib()
    flight3_per_recipient = {}

    # Also collect rank {1,2,4,8} inheritance curves on all 12 recipients across both modes!
    rank_inheritance_summary = {}
    for var_name in ("A3-MLP-Donor", "A3-Lin-Distill"):
        r_star = a3_catalog[var_name]["frozen_selection_strictly_dev"]["selected_rank"]
        a_star = a3_catalog[var_name]["frozen_selection_strictly_dev"]["selected_alpha"]
        rank_inheritance_summary[var_name] = {}
        for r in RANKS:
            trf_r = a3_catalog[var_name]["ranks"][f"r{r}"]["transform"]
            a_use = a_star  # compare rank at the frozen selected dose
            xr_te = trf_r.apply(x_te, alpha_override=a_use)
            d_f1s, d_accs, d_cfs, d_nlls, cats = [], [], [], [], 0
            for rec in frozen_recip_list:
                m = rec["model"].to(device)
                ev = evaluate_logits(predict_model_logits(m, xr_te, device=device), te_items, y_te, ref_metrics=rec["internal_transfer_test"])
                m.cpu()
                c = ev["comparison_vs_ref"]
                d_f1s.append(c["delta_6h_f1_pp"])
                d_accs.append(c["delta_compat_acc_pp"])
                d_cfs.append(c["delta_cf_pct"])
                d_nlls.append(c["delta_nll"])
                cats += int(c["cat_combined"])
            rank_inheritance_summary[var_name][f"r{r}"] = {
                "rank": r,
                "alpha": a_use,
                "mean_delta_6h_f1_pp": round(float(np.mean(d_f1s)), 4),
                "mean_delta_compat_acc_pp": round(float(np.mean(d_accs)), 4),
                "mean_delta_cf_pct": round(float(np.mean(d_cfs)), 4),
                "mean_delta_nll": round(float(np.mean(d_nlls)), 6),
                "cat_combined_count": f"{cats}/{len(frozen_recip_list)}",
            }

    for rec, meta in zip(frozen_recip_list, frozen_roster_metadata):
        rid = rec["id"]
        gap_dv = meta["pre_w7_w8_gap_vs_donor_mlp_pp"]
        m = rec["model"].to(device)
        ref_te = rec["internal_transfer_test"]
        ref_tr = rec["train"]

        # A4 Primary (using isolated reloaded transform!)
        t0_inf = time.perf_counter()
        ev_a4_prim = evaluate_logits(predict_model_logits(m, reloaded_primary_trf.apply(x_te), device=device), te_items, y_te, ref_metrics=ref_te)
        inf_prim_ms = (time.perf_counter() - t0_inf) * 1000.0
        ret_a4_prim = evaluate_logits(predict_model_logits(m, reloaded_primary_trf.apply(x_tr), device=device), tr_items, y_tr, ref_metrics=ref_tr)

        # A4 Distill
        t0_inf2 = time.perf_counter()
        ev_a4_dist = evaluate_logits(predict_model_logits(m, distill_trf.apply(x_te), device=device), te_items, y_te, ref_metrics=ref_te)
        inf_dist_ms = (time.perf_counter() - t0_inf2) * 1000.0
        ret_a4_dist = evaluate_logits(predict_model_logits(m, distill_trf.apply(x_tr), device=device), tr_items, y_tr, ref_metrics=ref_tr)

        # A7 Zero control (alpha = 0)
        x_a7 = reloaded_primary_trf.apply(x_te, alpha_override=0.0)
        assert float(np.max(np.abs(x_a7 - x_te))) == 0.0
        ev_a7 = evaluate_logits(predict_model_logits(m, x_a7, device=device), te_items, y_te, ref_metrics=ref_te)
        assert ev_a7["comparison_vs_ref"]["delta_6h_f1_pp"] == 0.0

        # A6 Negative sign controls
        ev_a6_prim = evaluate_logits(predict_model_logits(m, reloaded_primary_trf.apply(x_te, sign=-1.0), device=device), te_items, y_te, ref_metrics=ref_te)
        ev_a6_dist = evaluate_logits(predict_model_logits(m, distill_trf.apply(x_te, sign=-1.0), device=device), te_items, y_te, ref_metrics=ref_te)

        # A5 Random-subspace controls (5 seeds each)
        a5_prim_evals = [evaluate_logits(predict_model_logits(m, rt.apply(x_te), device=device), te_items, y_te, ref_metrics=ref_te) for rt in a5_prim_trfs]
        a5_dist_evals = [evaluate_logits(predict_model_logits(m, rt.apply(x_te), device=device), te_items, y_te, ref_metrics=ref_te) for rt in a5_dist_trfs]

        # A8 LogitBlend (donor-dependent diagnostic only!)
        rec_te_logits = predict_model_logits(m, x_te, device=device)
        blend_logits = [0.5 * rl + 0.5 * dl for rl, dl in zip(rec_te_logits, donor_te_logits)]
        ev_a8_blend = evaluate_logits(blend_logits, te_items, y_te, ref_metrics=ref_te)

        # A8 Procrustes Activation Patching (SmallMLP recipients only — compares vs JEV D3 failure!)
        ev_a8_proc = None
        if rec["arch"] == "small_mlp":
            rec_tr_u, rec_tr_a = extract_smallmlp_hidden(m, x_tr, device=device)
            rec_te_u, rec_te_a = extract_smallmlp_hidden(m, x_te, device=device)
            up, _, vtp = np.linalg.svd(donor_tr_a.T @ rec_tr_a, full_matrices=False)
            R_act = up @ vtp
            a_patched = (0.5 * rec_te_a + 0.5 * (donor_te_a @ R_act)).astype(np.float32)
            with torch.no_grad():
                # Map post-GELU activation through recipient's final Linear(128, 20) layer
                out_lg = m.net[4](torch.from_numpy(a_patched).to(device))
                lg_proc = [x.cpu().numpy() for x in torch.split(out_lg, HEAD_SIZES, dim=-1)]
            ev_a8_proc = evaluate_logits(lg_proc, te_items, y_te, ref_metrics=ref_te)

        m.cpu()

        def _agg_a5(evs: list[dict]) -> dict:
            return {
                "mean_delta_6h_f1_pp": round(float(np.mean([e["comparison_vs_ref"]["delta_6h_f1_pp"] for e in evs])), 4),
                "worst_delta_6h_f1_pp": round(float(np.min([e["comparison_vs_ref"]["delta_6h_f1_pp"] for e in evs])), 4),
                "mean_delta_compat_acc_pp": round(float(np.mean([e["comparison_vs_ref"]["delta_compat_acc_pp"] for e in evs])), 4),
                "mean_delta_nll": round(float(np.mean([e["comparison_vs_ref"]["delta_nll"] for e in evs])), 6),
                "mean_delta_norm_margin": round(float(np.mean([e["comparison_vs_ref"]["delta_norm_margin"] for e in evs])), 6),
                "cat_combined_count": sum(int(e["comparison_vs_ref"]["cat_combined"]) for e in evs),
            }

        flight3_per_recipient[rid] = {
            "meta": meta,
            "A4_from_MLP_Donor": ev_a4_prim,
            "A4_from_Lin_Distill": ev_a4_dist,
            "A5_Random_Matched_MLP_Donor": _agg_a5(a5_prim_evals),
            "A5_Random_Matched_Lin_Distill": _agg_a5(a5_dist_evals),
            "A6_NegSign_MLP_Donor": ev_a6_prim,
            "A6_NegSign_Lin_Distill": ev_a6_dist,
            "A7_Zero_Identity": ev_a7,
            "A8_Diagnostic_LogitBlend": ev_a8_blend,
            "A8_Diagnostic_ProcActPatch": ev_a8_proc,
        }

        # Emit CTG edges with dev_lfm3_00_sanity
        ctg_edges.append(emit_ctg_edge(f"ctg:lfm3-00:A4-MLP-Donor:{rid}", "A4_from_MLP_Donor", donor_mlp_rec["id"], rid, rec["arch"], gap_dv, primary_trf.rank, primary_trf.alpha, ev_a4_prim, ret_a4_prim, inf_prim_ms, mem_mid2))
        ctg_edges.append(emit_ctg_edge(f"ctg:lfm3-00:A4-Lin-Distill:{rid}", "A4_from_Lin_Distill", donor_lin_rec["id"], rid, rec["arch"], gap_dv, distill_trf.rank, distill_trf.alpha, ev_a4_dist, ret_a4_dist, inf_dist_ms, mem_mid2))
        ctg_edges.append(emit_ctg_edge(f"ctg:lfm3-00:A6-NegSign-MLP:{rid}", "A6_NegSign_MLP_Donor", donor_mlp_rec["id"], rid, rec["arch"], gap_dv, primary_trf.rank, -primary_trf.alpha, ev_a6_prim, None, inf_prim_ms, mem_mid2))
        ctg_edges.append(emit_ctg_edge(f"ctg:lfm3-00:A7-Zero:{rid}", "A7_Zero_Identity", None, rid, rec["arch"], gap_dv, 0, 0.0, ev_a7, None, 0.0, mem_mid2))
        ctg_edges.append(emit_ctg_edge(f"ctg:lfm3-00:A8-LogitBlend:{rid}", "A8_Diagnostic_LogitBlend", donor_mlp_rec["id"], rid, rec["arch"], gap_dv, None, 0.5, ev_a8_blend, None, 0.0, mem_mid2, extra={"donor_dependent_diagnostic_only": True}))
        if ev_a8_proc is not None:
            ctg_edges.append(emit_ctg_edge(f"ctg:lfm3-00:A8-ProcActPatch:{rid}", "A8_Diagnostic_ProcActPatch", donor_mlp_rec["id"], rid, rec["arch"], gap_dv, 128, 0.5, ev_a8_proc, None, 0.0, mem_mid2, extra={"donor_dependent_diagnostic_only": True}))

    # Add A0, A1, A2, A3 donor-side CTG edges
    for k_name, ev_t in (
        ("A0_Original_3seed", a0_ens_te),
        ("A1_SmallMLP_3seed", tier_comparators["A1_Original_SmallMLP_40ep_seeds101_303"]["internal_transfer_test"]),
        ("A2_Matched_SmallMLP_120ep_3seed", tier_comparators["A2_Matched_SmallMLP_120ep_3seed"]["internal_transfer_test"]),
        ("A2_Matched_Wide192_120ep_3seed", tier_comparators["A2_Matched_Wide192_120ep_3seed"]["internal_transfer_test"]),
    ):
        ctg_edges.append(emit_ctg_edge(f"ctg:lfm3-00:{k_name}", k_name, None, k_name, "ensemble", 0.0, None, 0.0, ev_t, None, 0.0, mem_mid2))

    for var_name in ("A3-MLP-Donor", "A3-Lin-Distill"):
        sel = a3_catalog[var_name]["frozen_selection_strictly_dev"]
        d_rec = donor_mlp_rec if var_name == "A3-MLP-Donor" else donor_lin_rec
        ctg_edges.append(emit_ctg_edge(f"ctg:lfm3-00:{var_name}", var_name, d_rec["id"], d_rec["id"], d_rec["arch"], 0.0, sel["selected_rank"], sel["selected_alpha"], sel["internal_transfer_test"], sel["train_retention"], 0.0, mem_mid2))

    # -------------------------------------------------------------------------
    # AGGREGATE FLIGHT 3 SUMMARY & CHECK SURFACE 1 -> SURFACE 2 GATE
    # -------------------------------------------------------------------------
    def _summarize_inheritance(key: str, a5_key: str, a6_key: str) -> dict:
        by_arch = defaultdict(list)
        all_rows = []
        cats_raw = cats_sn = cats_nll = cats_comb = 0
        for rid, d in flight3_per_recipient.items():
            c = d[key]["comparison_vs_ref"]
            a5 = d[a5_key]
            a6 = d[a6_key]["comparison_vs_ref"]
            row = {
                "recipient_id": rid,
                "arch": d["meta"]["arch"],
                "gap_dv": d["meta"]["pre_w7_w8_gap_vs_donor_mlp_pp"],
                "d_f1": c["delta_6h_f1_pp"],
                "d_acc": c["delta_compat_acc_pp"],
                "d_cf": c["delta_cf_pct"],
                "d_nll": c["delta_nll"],
                "d_norm": c["delta_norm_margin"],
                "rms_ratio": c["logit_rms_ratio"],
                "hist_ret_pp": c["hist_high_fam_retention_pp"],
                "cat_combined": c["cat_combined"],
                "a5_d_f1": a5["mean_delta_6h_f1_pp"],
                "a6_d_f1": a6["delta_6h_f1_pp"],
            }
            by_arch[d["meta"]["arch"]].append(row)
            all_rows.append(row)
            cats_raw += int(c["cat_raw"])
            cats_sn += int(c["cat_Sn"])
            cats_nll += int(c["cat_nll"])
            cats_comb += int(c["cat_combined"])

        arch_summary = {}
        qualifying_arches = []
        for arch, rows in sorted(by_arch.items()):
            mf1 = round(float(np.mean([r["d_f1"] for r in rows])), 4)
            macc = round(float(np.mean([r["d_acc"] for r in rows])), 4)
            mcf = round(float(np.mean([r["d_cf"] for r in rows])), 4)
            mnll = round(float(np.mean([r["d_nll"] for r in rows])), 6)
            ma5 = round(float(np.mean([r["a5_d_f1"] for r in rows])), 4)
            ma6 = round(float(np.mean([r["a6_d_f1"] for r in rows])), 4)
            arch_cats = sum(int(r["cat_combined"]) for r in rows)
            beats = (mf1 >= 1.0 or macc >= 1.0 or mcf >= 3.0) and (mf1 > ma5) and (mf1 > ma6) and (arch_cats == 0)
            if beats:
                qualifying_arches.append(arch)
            arch_summary[arch] = {
                "n_recipients": len(rows),
                "mean_delta_6h_f1_pp": mf1,
                "mean_delta_compat_acc_pp": macc,
                "mean_delta_cf_pct": mcf,
                "mean_delta_nll": mnll,
                "mean_a5_delta_6h_f1_pp": ma5,
                "mean_a6_delta_6h_f1_pp": ma6,
                "cat_combined_count": f"{arch_cats}/{len(rows)}",
                "non_donor_arch_improved_cleanly": beats,
            }

        overall = {
            "n_recipients": len(all_rows),
            "improved_6h_f1_count": sum(1 for r in all_rows if r["d_f1"] > 0.0),
            "damaged_6h_f1_count": sum(1 for r in all_rows if r["d_f1"] < -0.5),
            "mean_delta_6h_f1_pp": round(float(np.mean([r["d_f1"] for r in all_rows])), 4),
            "mean_delta_compat_acc_pp": round(float(np.mean([r["d_acc"] for r in all_rows])), 4),
            "mean_delta_cf_pct": round(float(np.mean([r["d_cf"] for r in all_rows])), 4),
            "mean_delta_nll": round(float(np.mean([r["d_nll"] for r in all_rows])), 6),
            "mean_delta_norm_margin": round(float(np.mean([r["d_norm"] for r in all_rows])), 6),
            "mean_logit_rms_ratio": round(float(np.mean([r["rms_ratio"] for r in all_rows])), 6),
            "mean_hist_high_fam_retention_pp": round(float(np.mean([r["hist_ret_pp"] for r in all_rows])), 4),
            "mean_a5_delta_6h_f1_pp": round(float(np.mean([r["a5_d_f1"] for r in all_rows])), 4),
            "mean_a6_delta_6h_f1_pp": round(float(np.mean([r["a6_d_f1"] for r in all_rows])), 4),
            "cat_raw_count": cats_raw,
            "cat_Sn_count": cats_sn,
            "cat_nll_count": cats_nll,
            "cat_combined_count": cats_comb,
        }
        non_donor_qualifying = [a for a in qualifying_arches if a != "small_mlp"]
        passed = (
            len(qualifying_arches) >= 2
            and len(non_donor_qualifying) >= 1
            and overall["mean_delta_6h_f1_pp"] > overall["mean_a5_delta_6h_f1_pp"]
            and overall["mean_delta_6h_f1_pp"] > overall["mean_a6_delta_6h_f1_pp"]
            and cats_comb <= 3
            and overall["mean_delta_nll"] <= 0.02
            and (0.85 <= overall["mean_logit_rms_ratio"] <= 1.25)
        )
        return {
            "overall": overall,
            "by_architecture": arch_summary,
            "qualifying_architectures": qualifying_arches,
            "surface1_inheritance_passed": passed,
        }

    inh_prim = _summarize_inheritance("A4_from_MLP_Donor", "A5_Random_Matched_MLP_Donor", "A6_NegSign_MLP_Donor")
    inh_dist = _summarize_inheritance("A4_from_Lin_Distill", "A5_Random_Matched_Lin_Distill", "A6_NegSign_Lin_Distill")

    surface1_passed = inh_prim["surface1_inheritance_passed"] or inh_dist["surface1_inheritance_passed"]
    chosen_s2_key = "A3-Lin-Distill" if inh_dist["surface1_inheritance_passed"] and (
        inh_dist["overall"]["mean_delta_6h_f1_pp"] >= inh_prim["overall"]["mean_delta_6h_f1_pp"]
    ) else "A3-MLP-Donor"

    print(
        f"[FLIGHT-3] A4-from-MLP-Donor: d6hF1={inh_prim['overall']['mean_delta_6h_f1_pp']:+.2f}pp cat={inh_prim['overall']['cat_combined_count']}/12 pass={inh_prim['surface1_inheritance_passed']} | "
        f"A4-from-Lin-Distill: d6hF1={inh_dist['overall']['mean_delta_6h_f1_pp']:+.2f}pp cat={inh_dist['overall']['cat_combined_count']}/12 pass={inh_dist['surface1_inheritance_passed']}",
        flush=True,
    )

    # -------------------------------------------------------------------------
    # OPTIONAL SURFACE 2 DIAGNOSTIC (STRICTLY GATED ON SURFACE 1 INHERITANCE)
    # -------------------------------------------------------------------------
    surface2_report = {
        "surface2_executed": False,
        "surface2_gate_reason": "SURFACE1_INHERITANCE_CRITERION_NOT_MET",
    }
    if surface1_passed:
        print(f"[SURFACE-2] Surface 1 inheritance PASSED ({chosen_s2_key}). Running gated internal residual-stream diagnostic...", flush=True)
        # Project frozen 8192-d [hq, hd, hq-hd, hq*hd] V*, U* onto the direct representation block h_q + h_d (first 4096 dims -> average 2048-d linear edit)
        trf_s2 = a3_catalog[chosen_s2_key]["transform_star"]
        V_2048 = 0.5 * (trf_s2.V[:2048, :] + trf_s2.V[2048:4096, :])
        U_2048 = 0.5 * (trf_s2.U_norm[:2048, :] + trf_s2.U_norm[2048:4096, :])
        tok, lfm3_model = load_lfm3_backbone(random_init=False)
        V_t = torch.from_numpy(V_2048).to(device=device, dtype=torch.float32)
        U_t = torch.from_numpy(U_2048).to(device=device, dtype=torch.float32)
        # Compute internal RMS ratio scaling on 32 dev items, then test dose 0.05 on W9..W10
        alpha_s2 = 0.05

        def _make_s2_hook(a_val: float):
            def _hook(_mod, _inp, out):
                x_f = out.float()
                dx = (x_f @ V_t) @ U_t.T
                return (x_f + a_val * dx).to(dtype=out.dtype)
            return _hook

        h14 = lfm3_model.layers[14].register_forward_hook(_make_s2_hook(alpha_s2))
        h15 = lfm3_model.layers[15].register_forward_hook(_make_s2_hook(alpha_s2))
        try:
            te_raw_s2, _, s2_tel = extract_lfm3_features(te_items, tok, lfm3_model, batch_size=16)
        finally:
            h14.remove()
            h15.remove()
            release_cuda_model(lfm3_model, tok)

        x_te_s2 = np.clip((te_raw_s2 - s_mean) / s_std, -8.0, 8.0).astype(np.float32)
        s2_per_recip = {}
        for rec in frozen_recip_list:
            m = rec["model"].to(device)
            ev_s2 = evaluate_logits(predict_model_logits(m, x_te_s2, device=device), te_items, y_te, ref_metrics=rec["internal_transfer_test"])
            m.cpu()
            s2_per_recip[rec["id"]] = ev_s2["comparison_vs_ref"]
        surface2_report = {
            "surface2_executed": True,
            "surface2_gate_reason": f"SURFACE1_PASSED_ON_{chosen_s2_key}",
            "hooked_layers": ["layers[14] (full_attention)", "layers[15] (conv)"],
            "alpha_s2": alpha_s2,
            "extraction_telemetry": s2_tel,
            "mean_delta_6h_f1_pp": round(float(np.mean([v["delta_6h_f1_pp"] for v in s2_per_recip.values()])), 4),
            "mean_delta_compat_acc_pp": round(float(np.mean([v["delta_compat_acc_pp"] for v in s2_per_recip.values()])), 4),
            "mean_delta_nll": round(float(np.mean([v["delta_nll"] for v in s2_per_recip.values()])), 6),
            "cat_combined_count": sum(int(v["cat_combined"]) for v in s2_per_recip.values()),
            "per_recipient": s2_per_recip,
        }

    # Clean non-JSON-serializable model/transform objects before dumping results
    a3_json_clean = {}
    for var_name, v in a3_catalog.items():
        ranks_clean = {}
        for rk, rv in v["ranks"].items():
            ranks_clean[rk] = {
                "rank": rv["rank"],
                "fit_seconds": rv["fit_seconds"],
                "operator_top_svals": rv["operator_top_svals"],
                "train_rms_scale_absorbed": rv["train_rms_scale_absorbed"],
                "doses": rv["doses"],
            }
        a3_json_clean[var_name] = {
            "donor_id": v["donor_id"],
            "ranks": ranks_clean,
            "frozen_selection_strictly_dev": v["frozen_selection_strictly_dev"],
        }

    # Outcome classification (Scientist 1's 4 outcomes)
    mlp_ir_k8 = geometry_report["functional_space"]["input_loss_grad_small_mlp_per_seed"][0]["effective_rank"]
    donor_d_f1 = a3_catalog["A3-MLP-Donor"]["frozen_selection_strictly_dev"]["internal_transfer_test"]["comparison_vs_ref"]["delta_6h_f1_pp"]
    dist_d_f1 = a3_catalog["A3-Lin-Distill"]["frozen_selection_strictly_dev"]["internal_transfer_test"]["comparison_vs_ref"]["delta_6h_f1_pp"]
    if inh_prim["surface1_inheritance_passed"] or inh_dist["surface1_inheritance_passed"]:
        outcome_label = "OUTCOME_4_MULTIPLE_HETEROGENEOUS_RECIPIENTS_IMPROVE"
    elif donor_d_f1 >= 1.0 or dist_d_f1 >= 1.0:
        outcome_label = "OUTCOME_3_DONOR_IMPROVES_BUT_HETEROGENEOUS_RECIPIENTS_DO_NOT_OR_DIVIDE"
    elif mlp_ir_k8 <= 32.0:
        outcome_label = "OUTCOME_2_GEOMETRY_FOUND_BUT_CONSTRUCTIVE_INTERVENTION_MODEST_OR_FAILS"
    else:
        outcome_label = "OUTCOME_1_NO_LOW_RANK_GEOMETRY"

    mem_end = get_process_memory_mib()
    gpu_end = query_nvidia_smi()

    # Write CTG edges jsonl
    with CTG_LFM3_JSONL_PATH.open("w", encoding="utf-8") as f:
        for edge in ctg_edges:
            f.write(json.dumps(edge, separators=(",", ":")) + "\n")

    report = {
        "schema": "forge.lfm3_00.refinement_flight_results.v1",
        "experiment_id": EXPERIMENT_ID,
        "exposure_status": EXPOSURE_STATUS,
        "completed_utc": datetime.now(timezone.utc).isoformat(),
        "total_runtime_seconds": round(time.perf_counter() - t_start, 3),
        "custody_boundary": {
            "selected_surface": "Neon_S02_D3a_frozen_LFM3",
            "rejected_surface": "FF_LFM3_09_Iter0_no_cached_features_and_nonshared_word_pointers",
            "zero_neon_contact": True,
            "retired_ff_lfm3_terminal_opened": False,
            "jev_128_sealed_opened": False,
            "r3_eval_panel_opened": False,
            "train_scaler_diff_vs_a0_ckpt": scaler_diff,
            "isolated_reload_max_abs_diff": reload_max_diff,
            "standalone_artifact_path": str(FROZEN_EDIT_PT_PATH),
            "standalone_artifact_sha256": saved_sha,
            "standalone_artifact_bytes": FROZEN_EDIT_PT_PATH.stat().st_size,
        },
        "memory_telemetry": {
            "start": mem_start,
            "mid_flight1": mem_mid1,
            "mid_flight3": mem_mid2,
            "end": mem_end,
            "gpu_start": gpu_start,
            "gpu_end": gpu_end,
        },
        "flight1_hook_parity": hook_parity,
        "flight1_tier_comparators": tier_comparators,
        "flight1_geometry": geometry_report,
        "flight2_refinement_a3": a3_json_clean,
        "flight3_frozen_recipient_roster": frozen_roster_metadata,
        "flight3_rank_inheritance_summary": rank_inheritance_summary,
        "flight3_inheritance_summary": {
            "A4_from_MLP_Donor": inh_prim,
            "A4_from_Lin_Distill": inh_dist,
        },
        "flight3_per_recipient": flight3_per_recipient,
        "surface2_diagnostic": surface2_report,
        "scientist1_outcome_classification": outcome_label,
        "ctg_lfm3_edges_count": len(ctg_edges),
        "ctg_lfm3_edges_path": str(CTG_LFM3_JSONL_PATH),
    }
    RES_JSON_PATH.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"[DONE] Saved results -> {RES_JSON_PATH} ({len(ctg_edges)} CTG edges, runtime={report['total_runtime_seconds']}s, outcome={outcome_label})", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
