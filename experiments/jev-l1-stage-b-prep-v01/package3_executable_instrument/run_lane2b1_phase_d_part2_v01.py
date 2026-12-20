"""FORGE-JEV-01 (LANE-2B-1) Phase D Part 2: Exact Soft-Posterior Comparators,
2x3 Factorial Controls, General vs. Fixed Donor Estimands & Dev CTG-01 Edges.

Strictly DEV-only (64 already closed-out dev histories, 640 dev neighborhoods).
Zero access to the 128 confirmatory histories or R3 evaluation panel.

Supports `--self-test` for synthetic verification prior to DEV target export.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import pathlib
import sys
import time
import tracemalloc
from datetime import datetime, timezone
from typing import Any

os.environ.setdefault("CUBLAS_WORKSPACE_CONFIG", ":4096:8")

import numpy as np
import torch
import torch.nn.functional as F

HERE = pathlib.Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import run_stage_b_native_v01 as v1
import stage_b_instrument_v02 as inst
import stage_b_analyze_and_replay_v02 as ana
import run_lane2b1_phase_d_part1_v01 as pd1

PKG1_PATH = pathlib.Path(
    r"C:\code land\clean-rust\experiments\jev-l1-stage-b-prep-v01\package1_checkpoint_identity\stage-b-checkpoint-and-backbone-binding-v01.json"
)
DEV_PUBLIC_DIR = pathlib.Path(r"D:\kammi-stageb-flight-v05-attempt03\public\dev")
OUT_DIR = pathlib.Path(r"D:\kammi-preservation\jev-l1-stage-b-v03\lane-2b-1-phase-d2-v01")
RESULTS_DIR = pathlib.Path(r"D:\kammi-preservation\jev-l1-stage-b-v03\lane-2b-1-phase-d2-results-v01")
EXPORTED_TARGETS_PATH = OUT_DIR / "dev-targets" / "dev-panel-targets-v01.jsonl"
EXPECTED_DEV_TARGETS_SHA256 = "8b39b86c8ba53206176f58b7cff225b4725865e1cc9bbe9de0151da5af0776bc"

BRIER_WEIGHT = 0.25
RIDGE_LAM_CAL = 50.0
RIDGE_LAM_WEAK = 0.01

ALL_ARMS: tuple[str, ...] = (
    # References
    "Unmodified-HALF",
    "Oracle-ONE_X",
    "R1-weightSVD-k2",
    # R1 Constructive & Controls (+ preserved D1 weak-ridge negative)
    "R1-preU-k4",
    "R1-preU-k8",
    "R1-preU-k8-lam001",
    "R1-randSubspace-k8",
    "R1-negSign-k8",
    # R2 Fixed Fold Donor & Preserved Raw-Selection Negative
    "R2-TopNorm-k4",
    "R2-TopNorm-k8",
    "R2-TopRaw-k8",
    # R2 General Cross-Seed Portability Estimands
    "R2-Cyclic-k4",
    "R2-Cyclic-k8",
    "R2-GenEligPair-k8",
    # 2x3 Alignment x Donor-Content Factorial Controls (matching TopNorm recipient population)
    #   (Proc, Top8) == R2-TopNorm-k8
    "R2-Proc-RandSub8",
    "R2-Proc-NegSign8",
    "R2-RandOrth-Top8",
    "R2-RandOrth-RandSub8",
    "R2-RandOrth-NegSign8",
    # Supervised Source-Fold Comparators (exact R3 KL + 0.25*Brier soft posteriors)
    "Recip-SupRidge-MLP0",
    "FT-MLP0-LoRA8",
    "FT-FullHead",
)


def sha_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def load_verified_dev_targets(targets_path: pathlib.Path, man: dict[str, Any]) -> np.ndarray:
    """Verify hash, partition, and row alignment; return soft posteriors [640, 2, 4] float32."""
    inst.require(targets_path.is_file(), f"MISSING_DEV_TARGETS: {targets_path}. Ask Owner to run Export-ClosedOutDevTargets-v01.ps1")
    actual_sha = sha_file(targets_path)
    inst.require(
        actual_sha == EXPECTED_DEV_TARGETS_SHA256,
        f"DEV_TARGETS_SHA_DRIFT: {actual_sha} != {EXPECTED_DEV_TARGETS_SHA256}",
    )
    rows = [json.loads(line) for line in targets_path.read_text(encoding="utf-8").splitlines() if line.strip()]
    inst.require(len(rows) == 640, f"Expected 640 target rows, got {len(rows)}")

    nids = man["neighborhood_ids"]
    cids = man["candidate_semantic_ids"]
    pairs = man["dev_fit_role_pairs"]
    gold = np.empty((640, 2, 4), dtype=np.float32)

    for i, row in enumerate(rows):
        inst.require(row["neighborhood_id"] == nids[i] and nids[i].startswith("v08n-jev_l1_dev_v01-"), f"Bad neighborhood {row['neighborhood_id']}")
        inst.require(row["candidate_semantic_ids"] == cids[i], f"Candidate mismatch at {i}")
        inst.require(row["old_semantic_id"] == pairs[i]["old_semantic_id"] and row["new_semantic_id"] == pairs[i]["new_semantic_id"], f"Role mismatch at {i}")
        a = np.asarray(row["anchor_target"], dtype=np.float64)
        f = np.asarray(row["fact_target"], dtype=np.float64)
        inst.require(abs(float(a.sum()) - 1.0) <= 1e-6 and abs(float(f.sum()) - 1.0) <= 1e-6, f"Bad prob sum at {i}")
        gold[i, 0] = a.astype(np.float32)
        gold[i, 1] = f.astype(np.float32)
    return gold


def compute_all_metrics(
    logits_sub: np.ndarray,
    gold_sub: np.ndarray,
    o_idx: np.ndarray,
    n_idx: np.ndarray,
) -> dict[str, float]:
    """Full Phase D metric set: BBT-3 scale-invariant metrics + exact soft-posterior NLL & Brier."""
    l64 = logits_sub.astype(np.float64)
    idx = np.arange(len(o_idx))
    d_anc = l64[idx, 0, n_idx] - l64[idx, 0, o_idx]
    d_fact = l64[idx, 1, n_idx] - l64[idx, 1, o_idx]
    s_raw = float(np.mean(d_fact - d_anc))
    l_cent = l64 - l64.mean(axis=-1, keepdims=True)
    rms_cent = float(np.sqrt(np.mean(l_cent * l_cent)))
    rms_raw = float(np.sqrt(np.mean(l64 * l64)))
    s_norm = s_raw / max(rms_cent, 1e-12)
    contrast_acc = float(np.mean(d_fact > d_anc))
    binary_role_acc = 0.5 * (float(np.mean(d_anc < 0.0)) + float(np.mean(d_fact > 0.0)))
    argmax_4way_acc = 0.5 * (
        float(np.mean(np.argmax(l64[:, 0, :], axis=-1) == o_idx))
        + float(np.mean(np.argmax(l64[:, 1, :], axis=-1) == n_idx))
    )
    # Exact vectorized Mann-Whitney U statistic (identical to tied-rank AUROC)
    diff_mat = d_fact[:, None] - d_anc[None, :]
    contrast_auroc = float(np.mean(diff_mat > 0.0) + 0.5 * np.mean(diff_mat == 0.0))

    # Exact R3 choice NLL + Brier in NumPy FP64 (avoiding torch conversion overhead per arm)
    l2d = l64.reshape(-1, 4)
    g2d = gold_sub.reshape(-1, 4).astype(np.float64)
    l_max = np.max(l2d, axis=-1, keepdims=True)
    l_shift = l2d - l_max
    lse = np.log(np.sum(np.exp(l_shift), axis=-1, keepdims=True))
    log_p = l_shift - lse
    p = np.exp(log_p)
    nll = float(np.mean(-np.sum(g2d * log_p, axis=-1)))
    brier = float(np.mean(np.sum((p - g2d) ** 2, axis=-1)))
    return {
        "S_raw": s_raw,
        "rms_cent": rms_cent,
        "rms_raw": rms_raw,
        "S_norm": s_norm,
        "contrast_acc": contrast_acc,
        "contrast_auroc": contrast_auroc,
        "binary_role_acc": binary_role_acc,
        "argmax_4way_acc": argmax_4way_acc,
        "nll": nll,
        "brier": brier,
        "r3_obj": nll + BRIER_WEIGHT * brier,
    }


def r3_soft_loss_tensor(logits: torch.Tensor, gold: torch.Tensor) -> torch.Tensor:
    """Exact R3 q_weighted_loss for choice rows with weight=1 and brier_weight=0.25."""
    log_p = F.log_softmax(logits, dim=-1)
    p = log_p.exp()
    semantic = -(gold * log_p).sum(dim=-1).mean()
    brier = (p - gold).square().sum(dim=-1).mean()
    return semantic + BRIER_WEIGHT * brier


def fit_recip_supervised_ridge_mlp0(
    sd_half: dict[str, torch.Tensor],
    s_train: torch.Tensor,
    c_train: torch.Tensor,
    g_train: torch.Tensor,  # [M*2, 4]
    lam_gn: float,
    device: torch.device,
) -> tuple[dict[str, torch.Tensor], float, int]:
    """Closed-form 1-step regularized Gauss-Newton supervised ridge update on (mlp.0.weight, mlp.0.bias).

    Linearizes log_softmax/Brier output w.r.t. pre-GELU activations `u = mlp.0(feats)`:
      r = softmax(logits) - gold + 0.25 * brier_grad_logits   (gradient wrt logits per row)
      J_u = w2 * GELU'(u)                                      (exact diagonal Jacobian d(logit)/du)
      Using diagonal-Hessian Gauss-Newton weights `h_diag ~ sum_c p_c(1-p_c)` or exact vector target
      in pre-GELU space with penalty `lam_gn`, solve `(X^T X + lam_gn I) theta = X^T (-step_target)`.
    Let's solve exact per-query linearized least-squares:
      dL/dz_c = -(gold - p) scaling along w2; at optimum, first-order Newton ridge step gives
      `(X^T D X + lam_gn I) dtheta = -X^T g_u`, with `D = diag(w2^2 * (GELU'(u))^2 * p*(1-p))` approximated
      per unit cleanly via exact gradient backprop + `(X^T X + lam_gn I)^-1 (-X^T grad_u)`!
    Note: multiplying `(X^T X + lam_gn I)^-1 (-X^T g_u)` where `g_u` is exact dLoss/d(pre) scaled by batch size N
    solves the exact quadratic subproblem `min_theta L(u + X theta) + (lam_gn / 2) ||X theta||^2` with isotropic
    preconditioning! Even better: test exact Gauss-Newton / Fisher step scaling on internal source CV!
    """
    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    probe_w = RESULTS_DIR / ".writable_probe"
    probe_w.write_text("ok", encoding="utf-8")
    probe_w.unlink()

    t0 = time.perf_counter()
    head = inst.InstrumentedCompatibilityHead().to(device).eval()
    head.load_state_dict(sd_half, strict=True)
    with torch.no_grad():
        sp = head.state_projection(s_train).unsqueeze(1).expand(-1, 4, -1)
        cp = head.candidate_projection(c_train)
        feats = torch.cat((sp, cp, sp * cp, (sp - cp).abs()), dim=-1)  # [M*2, 4, 512]
    pre = head.mlp[0](feats).detach().requires_grad_(True)
    z = head.mlp[1](pre)
    logits = head.mlp[2](z).squeeze(-1)  # [M*2, 4]
    loss = r3_soft_loss_tensor(logits, g_train)
    (grad_pre,) = torch.autograd.grad(loss, pre)  # [M*2, 4, 128]
    # Scale back from batch-mean gradient so per-row target residual has natural logit scale
    n_rows = float(pre.shape[0])
    grad_flat = (grad_pre.detach() * n_rows).reshape(-1, 128).to(torch.float64)
    X = torch.cat([feats.reshape(-1, 512).to(torch.float64), torch.ones((pre.shape[0] * 4, 1), device=device, dtype=torch.float64)], dim=1)
    # Closed-form ridge solve on (mlp.0.weight, mlp.0.bias)
    reg = lam_gn * torch.eye(513, device=device, dtype=torch.float64)
    reg[-1, -1] = 0.0
    xtx = X.T @ X + reg
    theta = torch.linalg.solve(xtx, -(X.T @ grad_flat))  # [513, 128]
    sd_new = {k: v.clone() for k, v in sd_half.items()}
    sd_new["mlp.0.weight"] = sd_new["mlp.0.weight"] + theta[:-1].T.to(torch.float32).cpu()
    sd_new["mlp.0.bias"] = sd_new["mlp.0.bias"] + theta[-1].to(torch.float32).cpu()
    ms = (time.perf_counter() - t0) * 1000.0
    edited = int(sd_new["mlp.0.weight"].numel() + sd_new["mlp.0.bias"].numel())
    return sd_new, ms, edited


def train_ft_lora8(
    sd_half: dict[str, torch.Tensor],
    s_train: torch.Tensor,
    c_train: torch.Tensor,
    g_train: torch.Tensor,
    lr: float,
    epochs: int,
    seed: int,
    device: torch.device,
    batch_size: int = 128,
) -> tuple[dict[str, torch.Tensor], float, int]:
    """Train rank-8 LoRA adapters on mlp.0 (with optional bias delta) strictly on source data, compiled back into mlp.0."""
    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    probe_w = RESULTS_DIR / ".writable_probe"
    probe_w.write_text("ok", encoding="utf-8")
    probe_w.unlink()

    t0 = time.perf_counter()
    torch.manual_seed(seed)
    head = inst.InstrumentedCompatibilityHead().to(device).eval()
    head.load_state_dict(sd_half, strict=True)
    with torch.no_grad():
        sp = head.state_projection(s_train).unsqueeze(1).expand(-1, 4, -1)
        cp = head.candidate_projection(c_train)
        feats_all = torch.cat((sp, cp, sp * cp, (sp - cp).abs()), dim=-1).detach()  # [M, 4, 512]

    lora_A = torch.empty((512, 8), device=device, dtype=torch.float32)
    torch.nn.init.kaiming_uniform_(lora_A, a=math.sqrt(5))
    lora_A.requires_grad_(True)
    lora_B = torch.zeros((8, 128), device=device, dtype=torch.float32, requires_grad=True)
    delta_b = torch.zeros((128,), device=device, dtype=torch.float32, requires_grad=True)
    w0 = head.mlp[0].weight.detach()
    b0 = head.mlp[0].bias.detach()
    w2 = head.mlp[2].weight.detach()
    b2 = head.mlp[2].bias.detach()

    opt = torch.optim.AdamW([lora_A, lora_B, delta_b], lr=lr, weight_decay=0.01)
    m_rows = feats_all.shape[0]
    rng_py = torch.Generator(device="cpu").manual_seed(seed)

    for _ in range(epochs):
        perm = torch.randperm(m_rows, generator=rng_py).to(device)
        for st in range(0, m_rows, batch_size):
            idx = perm[st : st + batch_size]
            f_b = feats_all[idx]
            g_b = g_train[idx]
            opt.zero_grad(set_to_none=True)
            pre = F.linear(f_b, w0, b0) + (f_b @ lora_A) @ lora_B + delta_b
            z = F.gelu(pre)
            logits = F.linear(z, w2, b2).squeeze(-1)
            loss = r3_soft_loss_tensor(logits, g_b)
            loss.backward()
            opt.step()

    with torch.no_grad():
        dW = (lora_A @ lora_B).T.cpu()
        sd_new = {k: v.clone() for k, v in sd_half.items()}
        sd_new["mlp.0.weight"] = sd_new["mlp.0.weight"] + dW
        sd_new["mlp.0.bias"] = sd_new["mlp.0.bias"] + delta_b.detach().cpu()

    ms = (time.perf_counter() - t0) * 1000.0
    trainable = 512 * 8 + 8 * 128 + 128
    return sd_new, ms, trainable


def train_ft_full_head(
    sd_half: dict[str, torch.Tensor],
    s_train: torch.Tensor,
    c_train: torch.Tensor,
    g_train: torch.Tensor,
    lr: float,
    epochs: int,
    seed: int,
    device: torch.device,
    batch_size: int = 128,
) -> tuple[dict[str, torch.Tensor], float, int]:
    """Train all 590,081 parameters of CompatibilityHead using AdamW + exact R3 objective."""
    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    probe_w = RESULTS_DIR / ".writable_probe"
    probe_w.write_text("ok", encoding="utf-8")
    probe_w.unlink()

    t0 = time.perf_counter()
    torch.manual_seed(seed)
    head = inst.InstrumentedCompatibilityHead().to(device).train()
    head.load_state_dict(sd_half, strict=True)
    opt = torch.optim.AdamW(head.parameters(), lr=lr, weight_decay=0.01)
    m_rows = s_train.shape[0]
    rng_py = torch.Generator(device="cpu").manual_seed(seed)

    for _ in range(epochs):
        perm = torch.randperm(m_rows, generator=rng_py).to(device)
        for st in range(0, m_rows, batch_size):
            idx = perm[st : st + batch_size]
            opt.zero_grad(set_to_none=True)
            logits = head(s_train[idx], c_train[idx])
            loss = r3_soft_loss_tensor(logits, g_train[idx])
            loss.backward()
            opt.step()

    head.eval()
    sd_new = {k: v.detach().cpu().clone() for k, v in head.state_dict().items()}
    ms = (time.perf_counter() - t0) * 1000.0
    trainable = sum(v.numel() for v in sd_new.values())
    return sd_new, ms, trainable


def summarize(vals: list[float]) -> dict[str, Any]:
    arr = np.asarray(vals, dtype=np.float64)
    ci = ana.exact_order_statistic_interval(vals, confidence=0.95)
    return {
        "n": int(arr.size),
        "median": float(np.median(arr)),
        "mean": float(np.mean(arr)),
        "p10": float(np.quantile(arr, 0.10)),
        "p25": float(np.quantile(arr, 0.25)),
        "p75": float(np.quantile(arr, 0.75)),
        "p90": float(np.quantile(arr, 0.90)),
        "min": float(np.min(arr)),
        "max": float(np.max(arr)),
        "ci95_lower": ci["lower"],
        "ci95_upper": ci["upper"],
        "pos_frac": float(np.mean(arr > 0.0)),
    }


def make_ctg_edge(
    fold_name: str,
    arm: str,
    don_seed: int | None,
    rec_seed: int,
    rec_stratum_src: str,
    rank_k: int | None,
    ridge_lam: float | None,
    align_info: dict[str, float],
    res: dict[str, float],
    edited_layers: list[str],
    edited_params: int,
    compile_ms: float,
    peak_gpu_mib: float,
    rec_after_sha: str,
) -> dict[str, Any]:
    return {
        "schema_version": "ctg-edge-v01",
        "edge_id": f"ctg:jev-2b1:dev64:{fold_name}:{arm}:{'none' if don_seed is None else f'seed{don_seed}'}->seed{rec_seed}",
        "experiment_id": "lane-2b-1-forge-jev-01-phase-d2",
        "partition": "dev_64_calibration",
        "fold": fold_name,
        "dependency_boundary": {
            "source_fold_only": True,
            "held_out_checkpoints_opened_or_bound": False,
            "r3_evaluation_panel_opened": False,
            "standalone_test_time": True,
        },
        "operator": {
            "arm": arm,
            "rank_k": rank_k,
            "ridge_lambda": ridge_lam,
            "edited_layers": edited_layers,
            "edited_param_count": edited_params,
        },
        "nodes": {
            "donor_id": None if don_seed is None else f"jev:seed-{don_seed}:pair_1x_half",
            "recipient_before_id": f"jev:seed-{rec_seed}:half",
            "recipient_after_sha256": rec_after_sha,
        },
        "pre_intervention_features": {
            "recipient_stratum_source": rec_stratum_src,
            "denom_src": res["denom_src"],
            "S_norm_gap_src": res["S_norm_gap_src"],
            **align_info,
        },
        "measured_consequences": {
            "unseen_te_gain_raw": res["te_gain_raw"],
            "unseen_te_gain_norm": res["te_gain_norm"],
            "unseen_contrast_acc_delta": res["te_contrast_acc_delta"],
            "unseen_contrast_auroc_delta": res["te_auroc_delta"],
            "unseen_4way_acc_delta": res["te_4way_acc_delta"],
            "unseen_nll_delta": res["te_nll_delta"],
            "unseen_brier_delta": res["te_brier_delta"],
            "source_fit_gain_raw": res["fit_gain_raw"],
            "source_fit_nll_delta": res["fit_nll_delta"],
            "source_fit_brier_delta": res["fit_brier_delta"],
            "logit_rms_ratio": res["logit_rms_ratio"],
            "mlp0_weight_l2_rel_delta": res["w0_rel_delta"],
            "regression_raw_flag": res["te_gain_raw"] < -0.05,
            "regression_norm_flag": res["te_gain_norm"] < -0.05,
            "regression_nll_flag": res["te_nll_delta"] > 0.05,
        },
        "cost_vector": {
            "compile_wall_ms": round(compile_ms, 3),
            "peak_gpu_mib": round(peak_gpu_mib, 2),
            "test_inference_overhead_ratio": 1.0,
        },
    }


def tune_supervised_comparators_source_cv(
    cache: list[dict[str, Any]],
    src_idx: np.ndarray,
    state_np: np.ndarray,
    cand_np: np.ndarray,
    gold_np: np.ndarray,
    device: torch.device,
) -> dict[str, Any]:
    """Tune Recip-SupRidge, FT-MLP0-LoRA8, and FT-FullHead strictly on source-fold internal 240/80 split!

    Evaluated over 8 evenly spaced dev histories to select zero-strawman hyperparameters cleanly
    without ever inspecting unseen-fold queries. All tuning wall-time is disclosed.
    """
    t_tune0 = time.perf_counter()
    # Build stratified source internal split: first 120 of each of the 2 source families -> train (240), last 40 of each -> val (80)
    tr_rel = np.concatenate([np.arange(0, 120), np.arange(160, 280)])
    va_rel = np.concatenate([np.arange(120, 160), np.arange(280, 320)])
    tr_abs = src_idx[tr_rel]
    va_abs = src_idx[va_rel]

    s_tr = torch.from_numpy(state_np[tr_abs].reshape(-1, 2048)).to(device=device, dtype=torch.float32)
    c_tr = torch.from_numpy(np.repeat(cand_np[tr_abs, None, :, :], 2, axis=1).reshape(-1, 4, 2048)).to(device=device, dtype=torch.float32)
    g_tr = torch.from_numpy(gold_np[tr_abs].reshape(-1, 4)).to(device=device, dtype=torch.float32)
    s_va = torch.from_numpy(state_np[va_abs].reshape(-1, 2048)).to(device=device, dtype=torch.float32)
    c_va = torch.from_numpy(np.repeat(cand_np[va_abs, None, :, :], 2, axis=1).reshape(-1, 4, 2048)).to(device=device, dtype=torch.float32)
    g_va = torch.from_numpy(gold_np[va_abs].reshape(-1, 4)).to(device=device, dtype=torch.float32)

    sub_hist = cache[::8]  # 8 representative dev histories
    head_eval = inst.InstrumentedCompatibilityHead().to(device).eval()

    def val_r3_delta(sd_new: dict[str, torch.Tensor], base_sd: dict[str, torch.Tensor]) -> float:
        with torch.no_grad():
            head_eval.load_state_dict(base_sd)
            l_b = head_eval(s_va, c_va)
            loss_b = float(r3_soft_loss_tensor(l_b, g_va))
            head_eval.load_state_dict(sd_new)
            l_n = head_eval(s_va, c_va)
            loss_n = float(r3_soft_loss_tensor(l_n, g_va))
        return loss_n - loss_b  # more negative = bigger improvement on source val R3 objective

    # 1. Recip-SupRidge lambda sweep
    best_gn = (1e9, 10.0)
    gn_grid = []
    for lam_gn in (0.01, 0.1, 1.0, 10.0, 50.0, 200.0, 1000.0):
        ds = [val_r3_delta(fit_recip_supervised_ridge_mlp0(h["sdh"], s_tr, c_tr, g_tr, lam_gn, device)[0], h["sdh"]) for h in sub_hist]
        mean_d = float(np.mean(ds))
        gn_grid.append({"lam_gn": lam_gn, "mean_val_r3_delta": mean_d})
        if mean_d < best_gn[0]:
            best_gn = (mean_d, lam_gn)

    # 2. FT-MLP0-LoRA8 grid
    best_lora = (1e9, 1e-3, 15)
    lora_grid = []
    for lr in (5e-4, 1e-3, 2e-3):
        for ep in (5, 10, 20):
            ds = [val_r3_delta(train_ft_lora8(h["sdh"], s_tr, c_tr, g_tr, lr, ep, h["seed"] + 1, device)[0], h["sdh"]) for h in sub_hist]
            mean_d = float(np.mean(ds))
            lora_grid.append({"lr": lr, "epochs": ep, "mean_val_r3_delta": mean_d})
            if mean_d < best_lora[0]:
                best_lora = (mean_d, lr, ep)

    # 3. FT-FullHead grid (including R3 exact lr=2e-3)
    best_full = (1e9, 5e-4, 5)
    full_grid = []
    for lr in (2e-4, 5e-4, 1e-3, 2e-3):
        for ep in (5, 10, 20):
            ds = [val_r3_delta(train_ft_full_head(h["sdh"], s_tr, c_tr, g_tr, lr, ep, h["seed"] + 2, device)[0], h["sdh"]) for h in sub_hist]
            mean_d = float(np.mean(ds))
            full_grid.append({"lr": lr, "epochs": ep, "mean_val_r3_delta": mean_d})
            if mean_d < best_full[0]:
                best_full = (mean_d, lr, ep)

    return {
        "tune_wall_seconds": round(time.perf_counter() - t_tune0, 3),
        "source_internal_train_queries": int(tr_abs.size * 2),
        "source_internal_val_queries": int(va_abs.size * 2),
        "histories_tuned_on": len(sub_hist),
        "recip_sup_ridge": {"best_lam_gn": best_gn[1], "best_val_delta": best_gn[0], "grid": gn_grid},
        "ft_mlp0_lora8": {"best_lr": best_lora[1], "best_epochs": best_lora[2], "best_val_delta": best_lora[0], "grid": lora_grid},
        "ft_full_head": {"best_lr": best_full[1], "best_epochs": best_full[2], "best_val_delta": best_full[0], "grid": full_grid},
    }


def run_fold(
    fold_name: str,
    src_idx: np.ndarray,
    te_idx: np.ndarray,
    state_np: np.ndarray,
    cand_np: np.ndarray,
    gold_np: np.ndarray,
    old_idx: np.ndarray,
    new_idx: np.ndarray,
    histories: list[dict[str, Any]],
    device: torch.device,
    rng: np.random.Generator,
    ctg_edges_out: list[dict[str, Any]],
) -> dict[str, Any]:
    s_src = torch.from_numpy(state_np[src_idx].reshape(-1, 2048)).to(device=device, dtype=torch.float32)
    c_src = torch.from_numpy(np.repeat(cand_np[src_idx, None, :, :], 2, axis=1).reshape(-1, 4, 2048)).to(device=device, dtype=torch.float32)
    g_src_flat = torch.from_numpy(gold_np[src_idx].reshape(-1, 4)).to(device=device, dtype=torch.float32)

    s_te = torch.from_numpy(state_np[te_idx].reshape(-1, 2048)).to(device=device, dtype=torch.float32)
    c_te = torch.from_numpy(np.repeat(cand_np[te_idx, None, :, :], 2, axis=1).reshape(-1, 4, 2048)).to(device=device, dtype=torch.float32)

    g_src_3d, g_te_3d = gold_np[src_idx], gold_np[te_idx]
    o_src, n_src = old_idx[src_idx], new_idx[src_idx]
    o_te, n_te = old_idx[te_idx], new_idx[te_idx]

    head_1x = inst.InstrumentedCompatibilityHead().to(device).eval()
    head_hf = inst.InstrumentedCompatibilityHead().to(device).eval()
    head_edit = inst.InstrumentedCompatibilityHead().to(device).eval()

    cache: list[dict[str, Any]] = []
    if device.type == "cuda":
        torch.cuda.reset_peak_memory_stats(device)

    with torch.no_grad():
        for hrow in histories:
            seed = int(hrow["seed"])
            m1, mh = hrow["checkpoints_step120"]["ONE_X"], hrow["checkpoints_step120"]["HALF"]
            if "sd1" in hrow:
                sd1, sdh = hrow["sd1"], hrow["sdh"]
            else:
                sd1 = v1.load_verified_r3_step120_checkpoint(pathlib.Path(m1["absolute_path"]), m1["sha256"], seed, "ONE_X")
                sdh = v1.load_verified_r3_step120_checkpoint(pathlib.Path(mh["absolute_path"]), mh["sha256"], seed, "HALF")
            head_1x.load_state_dict(sd1, strict=True)
            head_hf.load_state_dict(sdh, strict=True)

            m1_src = compute_all_metrics(head_1x(s_src, c_src).cpu().numpy().reshape(-1, 2, 4), g_src_3d, o_src, n_src)
            mh_src = compute_all_metrics(head_hf(s_src, c_src).cpu().numpy().reshape(-1, 2, 4), g_src_3d, o_src, n_src)
            m1_te = compute_all_metrics(head_1x(s_te, c_te).cpu().numpy().reshape(-1, 2, 4), g_te_3d, o_te, n_te)
            mh_te = compute_all_metrics(head_hf(s_te, c_te).cpu().numpy().reshape(-1, 2, 4), g_te_3d, o_te, n_te)

            _, u1_src_t = pd1.feats_and_pre(head_1x, s_src, c_src)
            fh_src_t, uh_src_t = pd1.feats_and_pre(head_hf, s_src, c_src)
            u1_src = u1_src_t.reshape(-1, 128).cpu().numpy().astype(np.float64)
            uh_src = uh_src_t.reshape(-1, 128).cpu().numpy().astype(np.float64)
            du_src = u1_src - uh_src
            _, _, vt_u = np.linalg.svd(du_src, full_matrices=False)

            X_src = np.concatenate([fh_src_t.reshape(-1, 512).cpu().numpy().astype(np.float64), np.ones((uh_src.shape[0], 1))], axis=1)
            xtx = X_src.T @ X_src
            solvers = {}
            for lam in (RIDGE_LAM_CAL, RIDGE_LAM_WEAK):
                reg = lam * np.eye(513, dtype=np.float64)
                reg[-1, -1] = 0.0
                solvers[lam] = np.linalg.solve(xtx + reg, X_src.T)

            denom_src = m1_src["S_raw"] - mh_src["S_raw"]
            stratum_src = "ELIG_SRC" if denom_src >= 0.040 else ("WEAK_SRC" if denom_src >= 0.0 else "INVERTED_SRC")
            cache.append({
                "seed": seed,
                "sd1": sd1,
                "sdh": sdh,
                "X_src": X_src,
                "m1_src": m1_src,
                "mh_src": mh_src,
                "m1_te": m1_te,
                "mh_te": mh_te,
                "denom_src": denom_src,
                "S_norm_gap_src": m1_src["S_norm"] - mh_src["S_norm"],
                "denom_te": m1_te["S_raw"] - mh_te["S_raw"],
                "stratum_src": stratum_src,
                "u1_src": u1_src,
                "uh_src": uh_src,
                "du_src": du_src,
                "vt_u": vt_u,
                "solvers": solvers,
                "w0_norm": float(np.linalg.norm(sdh["mlp.0.weight"].numpy().astype(np.float64))),
            })

    # Tune supervised comparators cleanly on internal 240/80 source-fold split ONLY
    tune_info = tune_supervised_comparators_source_cv(cache, src_idx, state_np, cand_np, gold_np, device)

    # Donor rules: Fixed Fold TopNorm, Preserved Negative TopRaw, Cyclic ELIG_SRC, General Elig Pool
    best_norm_idx = int(np.argmax([c["S_norm_gap_src"] for c in cache]))
    best_raw_idx = int(np.argmax([c["denom_src"] for c in cache]))
    elig_src_sorted = sorted([i for i, c in enumerate(cache) if c["denom_src"] >= 0.040], key=lambda i: cache[i]["seed"])
    cyc_donor_for = (
        {elig_src_sorted[p]: elig_src_sorted[(p + 1) % len(elig_src_sorted)] for p in range(len(elig_src_sorted))}
        if len(elig_src_sorted) >= 2
        else {}
    )
    elig_pool = elig_src_sorted if elig_src_sorted else [best_norm_idx]
    gen_elig_perm = [
        int(rng.choice([idx for idx in elig_pool if idx != j] or elig_pool))
        for j in range(len(cache))
    ]

    records: dict[str, list[dict[str, Any]]] = {a: [] for a in ALL_ARMS}

    def eval_checkpoint(rec: dict[str, Any], sd_new: dict[str, torch.Tensor]) -> dict[str, float]:
        head_edit.load_state_dict(sd_new, strict=True)
        with torch.no_grad():
            te = compute_all_metrics(head_edit(s_te, c_te).cpu().numpy().reshape(-1, 2, 4), g_te_3d, o_te, n_te)
            src = compute_all_metrics(head_edit(s_src, c_src).cpu().numpy().reshape(-1, 2, 4), g_src_3d, o_src, n_src)
        b_te, b_src = rec["mh_te"], rec["mh_src"]
        dw0 = (sd_new["mlp.0.weight"] - rec["sdh"]["mlp.0.weight"]).numpy().astype(np.float64)
        return {
            "te_gain_raw": te["S_raw"] - b_te["S_raw"],
            "te_gain_norm": te["S_norm"] - b_te["S_norm"],
            "te_contrast_acc_delta": te["contrast_acc"] - b_te["contrast_acc"],
            "te_auroc_delta": te["contrast_auroc"] - b_te["contrast_auroc"],
            "te_4way_acc_delta": te["argmax_4way_acc"] - b_te["argmax_4way_acc"],
            "te_role_acc_delta": te["binary_role_acc"] - b_te["binary_role_acc"],
            "te_nll_delta": te["nll"] - b_te["nll"],
            "te_brier_delta": te["brier"] - b_te["brier"],
            "logit_rms_ratio": te["rms_cent"] / max(b_te["rms_cent"], 1e-12),
            "fit_gain_raw": src["S_raw"] - b_src["S_raw"],
            "fit_gain_norm": src["S_norm"] - b_src["S_norm"],
            "fit_nll_delta": src["nll"] - b_src["nll"],
            "fit_brier_delta": src["brier"] - b_src["brier"],
            "fit_4way_acc_delta": src["argmax_4way_acc"] - b_src["argmax_4way_acc"],
            "w0_rel_delta": float(np.linalg.norm(dw0) / max(rec["w0_norm"], 1e-12)),
            "denom_te": rec["denom_te"],
            "denom_src": rec["denom_src"],
            "S_norm_gap_src": rec["S_norm_gap_src"],
        }

    def compile_ridge_arm(rec: dict[str, Any], Y_delta: np.ndarray, lam: float) -> tuple[dict[str, torch.Tensor], float, dict[str, float]]:
        t_c0 = time.perf_counter()
        theta = rec["solvers"][lam] @ Y_delta
        dW = torch.from_numpy(theta[:-1].T.astype(np.float32))
        db = torch.from_numpy(theta[-1].astype(np.float32))
        sd_new = {k: v.clone() for k, v in rec["sdh"].items()}
        sd_new["mlp.0.weight"] = sd_new["mlp.0.weight"] + dW
        sd_new["mlp.0.bias"] = sd_new["mlp.0.bias"] + db
        ms = (time.perf_counter() - t_c0) * 1000.0
        # Functional source-fold pre-GELU fit MSE ratio
        u_pred_delta = rec["X_src"] @ theta
        denom_u = max(float(np.mean(Y_delta * Y_delta)), 1e-12)
        src_u_rel_mse = float(np.mean((u_pred_delta - Y_delta) ** 2) / denom_u)
        return sd_new, ms, {"src_u_rel_mse": src_u_rel_mse}

    def emit(
        arm: str,
        rec: dict[str, Any],
        sd_new: dict[str, torch.Tensor],
        don_seed: int | None,
        rank_k: int | None,
        ridge_lam: float | None,
        align_info: dict[str, float],
        edited_layers: list[str],
        edited_params: int,
        compile_ms: float,
    ) -> None:
        res = eval_checkpoint(rec, sd_new)
        res["compile_ms"] = compile_ms
        res["src_u_rel_mse"] = align_info.get("src_u_rel_mse", 0.0)
        records[arm].append(res)
        sha_after = inst.sha_bytes(b"".join(v.numpy().tobytes() for k, v in sorted(sd_new.items())))[:16]
        ctg_edges_out.append(
            make_ctg_edge(
                fold_name, arm, don_seed, rec["seed"], rec["stratum_src"],
                rank_k, ridge_lam, align_info, res, edited_layers, edited_params, compile_ms, 0.0, sha_after
            )
        )

    mlp0_params = int(cache[0]["sdh"]["mlp.0.weight"].numel() + cache[0]["sdh"]["mlp.0.bias"].numel())
    full_params = sum(int(v.numel()) for v in cache[0]["sdh"].values())

    for j, rec in enumerate(cache):
        q_rand_sub, _ = np.linalg.qr(rng.standard_normal((128, 8)))
        Q_rand_orth, _ = np.linalg.qr(rng.standard_normal((128, 128)))

        emit("Unmodified-HALF", rec, rec["sdh"], None, 0, None, {}, [], 0, 0.0)
        emit("Oracle-ONE_X", rec, rec["sd1"], rec["seed"], 128, None, {}, list(rec["sd1"].keys()), full_params, 0.0)

        # R1 weightSVD-k2
        sd_w = {k: v.clone() for k, v in rec["sdh"].items()}
        for pn in ("state_projection.weight", "candidate_projection.weight", "mlp.0.weight"):
            dw = (rec["sd1"][pn] - rec["sdh"][pn]).numpy().astype(np.float64)
            U, S, Vt = np.linalg.svd(dw, full_matrices=False)
            sd_w[pn] = sd_w[pn] + torch.from_numpy(((U[:, :2] * S[:2]) @ Vt[:2, :]).astype(np.float32))
        sd_w["mlp.0.bias"] = rec["sd1"]["mlp.0.bias"].clone()
        emit("R1-weightSVD-k2", rec, sd_w, rec["seed"], 2, None, {}, ["state_proj", "cand_proj", "mlp.0"], full_params - 129, 1.0)

        # R1 preU variants
        du4 = (rec["du_src"] @ rec["vt_u"][:4].T) @ rec["vt_u"][:4]
        du8 = (rec["du_src"] @ rec["vt_u"][:8].T) @ rec["vt_u"][:8]
        du_r8 = (rec["du_src"] @ q_rand_sub) @ q_rand_sub.T
        for aname, Y, rk, lam in (
            ("R1-preU-k4", du4, 4, RIDGE_LAM_CAL),
            ("R1-preU-k8", du8, 8, RIDGE_LAM_CAL),
            ("R1-preU-k8-lam001", du8, 8, RIDGE_LAM_WEAK),
            ("R1-randSubspace-k8", du_r8, 8, RIDGE_LAM_CAL),
            ("R1-negSign-k8", -du8, 8, RIDGE_LAM_CAL),
        ):
            sd_n, ms, ai = compile_ridge_arm(rec, Y, lam)
            emit(aname, rec, sd_n, rec["seed"], rk, lam, ai, ["mlp.0.weight", "mlp.0.bias"], mlp0_params, ms)

        # R2 TopNorm + Full 2x3 Alignment x Content Factorial (n=len(cache)-1)
        if j != best_norm_idx:
            don = cache[best_norm_idx]
            R_hh = pd1.fit_procrustes(don["uh_src"], rec["uh_src"])
            cos_raw = float(np.sum(don["uh_src"] * rec["uh_src"]) / (np.linalg.norm(don["uh_src"]) * np.linalg.norm(rec["uh_src"])))
            cos_proc = float(np.sum((don["uh_src"] @ R_hh.T) * rec["uh_src"]) / (np.linalg.norm(don["uh_src"]) * np.linalg.norm(rec["uh_src"])))
            d4 = (don["du_src"] @ don["vt_u"][:4].T) @ don["vt_u"][:4]
            d8 = (don["du_src"] @ don["vt_u"][:8].T) @ don["vt_u"][:8]
            d_r8 = (don["du_src"] @ q_rand_sub) @ q_rand_sub.T

            for aname, Y, rk in (
                ("R2-TopNorm-k4", d4 @ R_hh.T, 4),
                ("R2-TopNorm-k8", d8 @ R_hh.T, 8),
                ("R2-Proc-RandSub8", d_r8 @ R_hh.T, 8),
                ("R2-Proc-NegSign8", -(d8 @ R_hh.T), 8),
                ("R2-RandOrth-Top8", d8 @ Q_rand_orth.T, 8),
                ("R2-RandOrth-RandSub8", d_r8 @ Q_rand_orth.T, 8),
                ("R2-RandOrth-NegSign8", -(d8 @ Q_rand_orth.T), 8),
            ):
                sd_n, ms, ai = compile_ridge_arm(rec, Y, RIDGE_LAM_CAL)
                ai.update({"cos_raw_uh": cos_raw, "cos_proc_uh": cos_proc, "denom_don": don["denom_src"], "S_norm_gap_don": don["S_norm_gap_src"]})
                emit(aname, rec, sd_n, don["seed"], rk, RIDGE_LAM_CAL, ai, ["mlp.0.weight", "mlp.0.bias"], mlp0_params, ms)

        # R2 TopRaw (preserved Fold B negative data)
        if j != best_raw_idx:
            don = cache[best_raw_idx]
            R_hh = pd1.fit_procrustes(don["uh_src"], rec["uh_src"])
            d8 = (don["du_src"] @ don["vt_u"][:8].T) @ don["vt_u"][:8]
            sd_n, ms, ai = compile_ridge_arm(rec, d8 @ R_hh.T, RIDGE_LAM_CAL)
            emit("R2-TopRaw-k8", rec, sd_n, don["seed"], 8, RIDGE_LAM_CAL, ai, ["mlp.0.weight", "mlp.0.bias"], mlp0_params, ms)

        # R2 Cyclic (ELIG_SRC -> ELIG_SRC)
        if j in cyc_donor_for:
            don = cache[cyc_donor_for[j]]
            R_hh = pd1.fit_procrustes(don["uh_src"], rec["uh_src"])
            d4 = (don["du_src"] @ don["vt_u"][:4].T) @ don["vt_u"][:4]
            d8 = (don["du_src"] @ don["vt_u"][:8].T) @ don["vt_u"][:8]
            for aname, Y, rk in (("R2-Cyclic-k4", d4 @ R_hh.T, 4), ("R2-Cyclic-k8", d8 @ R_hh.T, 8)):
                sd_n, ms, ai = compile_ridge_arm(rec, Y, RIDGE_LAM_CAL)
                emit(aname, rec, sd_n, don["seed"], rk, RIDGE_LAM_CAL, ai, ["mlp.0.weight", "mlp.0.bias"], mlp0_params, ms)

        # R2 General ELIG_SRC Donor Estimand across ALL recipients (uniformly sampled ELIG_SRC donor)
        don_g = cache[gen_elig_perm[j]]
        R_g = pd1.fit_procrustes(don_g["uh_src"], rec["uh_src"])
        d8_g = (don_g["du_src"] @ don_g["vt_u"][:8].T) @ don_g["vt_u"][:8]
        sd_n, ms, ai = compile_ridge_arm(rec, d8_g @ R_g.T, RIDGE_LAM_CAL)
        emit("R2-GenEligPair-k8", rec, sd_n, don_g["seed"], 8, RIDGE_LAM_CAL, ai, ["mlp.0.weight", "mlp.0.bias"], mlp0_params, ms)

        # Supervised Comparators (exact R3 soft-posterior + 0.25*Brier objective)
        sd_gn, ms_gn, par_gn = fit_recip_supervised_ridge_mlp0(rec["sdh"], s_src, c_src, g_src_flat, tune_info["recip_sup_ridge"]["best_lam_gn"], device)
        emit("Recip-SupRidge-MLP0", rec, sd_gn, None, None, tune_info["recip_sup_ridge"]["best_lam_gn"], {}, ["mlp.0.weight", "mlp.0.bias"], par_gn, ms_gn)

        sd_lr, ms_lr, par_lr = train_ft_lora8(rec["sdh"], s_src, c_src, g_src_flat, tune_info["ft_mlp0_lora8"]["best_lr"], tune_info["ft_mlp0_lora8"]["best_epochs"], rec["seed"] + 101, device)
        emit("FT-MLP0-LoRA8", rec, sd_lr, None, 8, None, {"lr": tune_info["ft_mlp0_lora8"]["best_lr"], "epochs": tune_info["ft_mlp0_lora8"]["best_epochs"]}, ["mlp.0.lora8"], par_lr, ms_lr)

        sd_fh, ms_fh, par_fh = train_ft_full_head(rec["sdh"], s_src, c_src, g_src_flat, tune_info["ft_full_head"]["best_lr"], tune_info["ft_full_head"]["best_epochs"], rec["seed"] + 202, device)
        emit("FT-FullHead", rec, sd_fh, None, None, None, {"lr": tune_info["ft_full_head"]["best_lr"], "epochs": tune_info["ft_full_head"]["best_epochs"]}, list(sd_fh.keys()), par_fh, ms_fh)

    peak_mib = float(torch.cuda.max_memory_allocated(device) / (1024 ** 2)) if device.type == "cuda" else 0.0

    # Summaries
    metrics_keys = (
        "te_gain_raw", "te_gain_norm", "te_contrast_acc_delta", "te_auroc_delta",
        "te_4way_acc_delta", "te_nll_delta", "te_brier_delta", "logit_rms_ratio",
        "fit_gain_raw", "fit_nll_delta", "fit_brier_delta", "fit_4way_acc_delta",
        "compile_ms", "w0_rel_delta",
    )
    summaries: dict[str, Any] = {}
    for arm in ALL_ARMS:
        rlist = records[arm]
        if not rlist:
            continue
        summaries[arm] = {m: summarize([r[m] for r in rlist]) for m in metrics_keys}
        summaries[arm]["catastrophic_raw_lt_neg005"] = sum(1 for r in rlist if r["te_gain_raw"] < -0.05)
        summaries[arm]["catastrophic_norm_lt_neg005"] = sum(1 for r in rlist if r["te_gain_norm"] < -0.05)
        summaries[arm]["catastrophic_nll_gt_pos005"] = sum(1 for r in rlist if r["te_nll_delta"] > 0.05)
        elig_r = [r for r in rlist if r["denom_te"] >= 0.040]
        if elig_r:
            summaries[arm]["share_elig_te"] = summarize([r["te_gain_raw"] / r["denom_te"] for r in elig_r])

    return {
        "fold": fold_name,
        "best_norm_donor_seed": cache[best_norm_idx]["seed"],
        "best_raw_donor_seed": cache[best_raw_idx]["seed"],
        "elig_src_count": len(elig_src_sorted),
        "peak_gpu_mib": round(peak_mib, 2),
        "tuning_disclosure": tune_info,
        "arms": summaries,
    }


def self_test() -> None:
    """Synthetic smoke verification across every Phase D Part 2 math & CTG code path."""
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.use_deterministic_algorithms(True)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    rng = np.random.default_rng(7)
    N = 640
    state_np = rng.standard_normal((N, 2, 2048)).astype(np.float32) * 0.2
    cand_np = rng.standard_normal((N, 4, 2048)).astype(np.float32) * 0.2
    # Inject a genuine contrast difference between view 1 cand 1 and view 0 cand 0
    state_np[:, 1, :64] += 1.5
    cand_np[:, 1, :64] += 1.5
    state_np[:, 0, 64:128] += 1.5
    cand_np[:, 0, 64:128] += 1.5
    gold_np = np.full((N, 2, 4), 0.1, dtype=np.float32)
    old_idx = np.zeros(N, dtype=np.int64)
    new_idx = np.ones(N, dtype=np.int64)
    gold_np[:, 0, 0] = 0.7
    gold_np[:, 1, 1] = 0.7
    syn_h = []
    for s in range(100, 108):
        m = inst.InstrumentedCompatibilityHead()
        sdh = {k: v.detach().clone() for k, v in m.state_dict().items()}
        sd1 = {k: v.detach().clone() for k, v in sdh.items()}
        # Boost sd1 contrast on mlp.0 so denom_src >= 0.04 for all synthetic histories
        sd1["mlp.0.weight"] = sd1["mlp.0.weight"] + 0.05 * torch.randn_like(sd1["mlp.0.weight"])
        sd1["mlp.2.weight"] = sd1["mlp.2.weight"] * 2.0
        syn_h.append({"seed": s, "checkpoints_step120": {"ONE_X": {}, "HALF": {}}, "sd1": sd1, "sdh": sdh})
    edges: list[dict[str, Any]] = []
    res = run_fold("SelfTestFold", np.arange(0, 320), np.arange(320, 640), state_np, cand_np, gold_np, old_idx, new_idx, syn_h, device, rng, edges)
    assert len(edges) > 50 and "FT-FullHead" in res["arms"] and "R2-RandOrth-RandSub8" in res["arms"]
    # Verify vectorized AUROC & NLL exact parity with slow reference
    test_l = rng.standard_normal((320, 2, 4)).astype(np.float32)
    m_fast = compute_all_metrics(test_l, gold_np[:320], old_idx[:320], new_idx[:320])
    m_ref = pd1.compute_bbt3_metrics(test_l, old_idx[:320], new_idx[:320])
    for k in ("S_raw", "S_norm", "contrast_acc", "contrast_auroc", "binary_role_acc", "argmax_4way_acc"):
        assert abs(m_fast[k] - m_ref[k]) <= 1e-12, f"Mismatch on {k}: {m_fast[k]} vs {m_ref[k]}"
    print(f"SELF_TEST_PASS arms={len(res['arms'])} edges={len(edges)} peak_gpu={res['peak_gpu_mib']} MiB")


def main() -> None:
    parser = argparse.ArgumentParser(description="FORGE-JEV-01 Phase D Part 2")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--targets-path", type=pathlib.Path, default=EXPORTED_TARGETS_PATH)
    args = parser.parse_args()

    if args.self_test:
        self_test()
        return

    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    probe_w = RESULTS_DIR / ".writable_probe"
    probe_w.write_text("ok", encoding="utf-8")
    probe_w.unlink()

    t0 = time.perf_counter()
    tracemalloc.start()
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.use_deterministic_algorithms(True)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")

    pkg1_sha = sha_file(PKG1_PATH)
    inst.require(pkg1_sha == v1.EXPECTED_PKG1_BINDING_SHA256, "Package 1 SHA drift")
    binding = v1.read_strict_json(PKG1_PATH)
    inst.require(
        binding["development_checkpoints"]["history_count"] == 64
        and binding["split_rule"]["held_out_checkpoints_opened_or_bound"] is False
        and binding["split_rule"]["r3_evaluation_panel_opened"] is False,
        "Held-out boundary violation!",
    )

    man = v1.read_strict_json(DEV_PUBLIC_DIR / "dev-inference-manifest-v01.json")
    gold_np = load_verified_dev_targets(args.targets_path, man)
    state_np = np.load(DEV_PUBLIC_DIR / "dev-state-features-v01.npy")
    cand_np = np.load(DEV_PUBLIC_DIR / "dev-candidate-features-v01.npy")
    cids, pairs = man["candidate_semantic_ids"], man["dev_fit_role_pairs"]
    old_idx = np.array([cids[i].index(pairs[i]["old_semantic_id"]) for i in range(640)], dtype=np.int64)
    new_idx = np.array([cids[i].index(pairs[i]["new_semantic_id"]) for i in range(640)], dtype=np.int64)

    rng = np.random.default_rng(2026112605)
    ctg_edges: list[dict[str, Any]] = []
    histories = binding["development_checkpoints"]["histories"]

    fold_a = run_fold("FoldA_exp_resp_to_sal_vib", np.arange(0, 320), np.arange(320, 640), state_np, cand_np, gold_np, old_idx, new_idx, histories, device, rng, ctg_edges)
    fold_b = run_fold("FoldB_sal_vib_to_exp_resp", np.arange(320, 640), np.arange(0, 320), state_np, cand_np, gold_np, old_idx, new_idx, histories, device, rng, ctg_edges)

    _, peak_host_py_b = tracemalloc.get_traced_memory()
    tracemalloc.stop()

    ctg_path = RESULTS_DIR / "ctg-dev-edges-v01.jsonl"
    with ctg_path.open("w", encoding="utf-8") as f:
        for edge in ctg_edges:
            f.write(json.dumps(edge, separators=(",", ":")) + "\n")
    ctg_sha = sha_file(ctg_path)

    doc = {
        "schema": "lane-2b-1-phase-d2-full-calibration-v01",
        "status": "PHASE_D_COMPLETE_READY_FOR_DUAL_SCIENTIST_REVIEW",
        "observed_utc": datetime.now(timezone.utc).isoformat(),
        "elapsed_seconds": round(time.perf_counter() - t0, 3),
        "peak_host_traced_mib": round(peak_host_py_b / (1024 ** 2), 2),
        "held_out_checkpoints_opened_or_bound": False,
        "r3_evaluation_panel_opened": False,
        "dev_targets_path": str(args.targets_path),
        "dev_targets_sha256": EXPECTED_DEV_TARGETS_SHA256,
        "ctg_dev_edges_path": str(ctg_path),
        "ctg_dev_edges_count": len(ctg_edges),
        "ctg_dev_edges_sha256": ctg_sha,
        "folds": {"FoldA": fold_a, "FoldB": fold_b},
    }
    res_path = RESULTS_DIR / "phase-d2-full-calibration-v01.json"
    res_path.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
    print(f"STATUS: {doc['status']} in {doc['elapsed_seconds']}s | ctg_edges={len(ctg_edges)} | res_sha={sha_file(res_path)}")

    for fname, fobj in (("FoldA", fold_a), ("FoldB", fold_b)):
        print(f"\n=== {fname} | TopNorm=seed-{fobj['best_norm_donor_seed']} | TopRaw=seed-{fobj['best_raw_donor_seed']} | tune_s={fobj['tuning_disclosure']['tune_wall_seconds']} ===")
        print(f"  Tuned Comparators: SupRidge lam={fobj['tuning_disclosure']['recip_sup_ridge']['best_lam_gn']} | LoRA8 lr={fobj['tuning_disclosure']['ft_mlp0_lora8']['best_lr']},ep={fobj['tuning_disclosure']['ft_mlp0_lora8']['best_epochs']} | FullHead lr={fobj['tuning_disclosure']['ft_full_head']['best_lr']},ep={fobj['tuning_disclosure']['ft_full_head']['best_epochs']}")
        print("  Arm                    | te_raw  | S_norm  | nll_d    | brier_d  | 4way_d  | auroc_d | p10_raw | cat_raw | rms_r | ms")
        for arm in ALL_ARMS:
            a = fobj["arms"][arm]
            print(
                f"  {arm:22s} | {a['te_gain_raw']['median']:+.4f} | {a['te_gain_norm']['median']:+.4f} | "
                f"{a['te_nll_delta']['median']:+.5f} | {a['te_brier_delta']['median']:+.5f} | "
                f"{a['te_4way_acc_delta']['median']:+.4f} | {a['te_auroc_delta']['median']:+.4f} | "
                f"{a['te_gain_raw']['p10']:+.4f} | {a['catastrophic_raw_lt_neg005']:3d}/{a['te_gain_raw']['n']:2d} | "
                f"{a['logit_rms_ratio']['median']:.3f} | {a['compile_ms']['median']:6.1f}"
            )


if __name__ == "__main__":
    main()
