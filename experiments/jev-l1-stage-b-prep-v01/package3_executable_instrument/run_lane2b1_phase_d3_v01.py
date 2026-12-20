"""FORGE-JEV-01 (LANE-2B-1) Phase D3: High-SNR Full-Head Capability Inheritance
(`FT-FullHead_i - HALF_i` -> `HALF_j`), Dose-Bounded Original `ONE_X - HALF`
Transport, Equivariance/Reload Controls, and Expanded CTG-01 Registration.

Strictly DEV-only (64 already closed-out dev histories, exported DEV targets `8b39b86c...`).
Zero exposure to the 128 confirmatory histories or R3 evaluation panel.
"""
from __future__ import annotations

import argparse
import ctypes
import ctypes.wintypes
import hashlib
import json
import os
import pathlib
import sys
import tempfile
import time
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
import run_lane2b1_phase_d_part2_v01 as pd2

PKG1_PATH = pd2.PKG1_PATH
DEV_PUBLIC_DIR = pd2.DEV_PUBLIC_DIR
EXPORTED_TARGETS_PATH = pd2.EXPORTED_TARGETS_PATH
EXPECTED_DEV_TARGETS_SHA256 = pd2.EXPECTED_DEV_TARGETS_SHA256
RESULTS_DIR = pathlib.Path(r"D:\kammi-preservation\jev-l1-stage-b-v03\lane-2b-1-phase-d3-results-v01")

# Frozen from Phase D2 source-fold internal CV
FT_FULL_LR = 0.0005
FT_FULL_EPOCHS = 20
RIDGE_LAM_MLP0 = 50.0
RIDGE_LAM_READOUT = 10.0

PRIMARY_ARMS: tuple[str, ...] = (
    "Unmodified-HALF",
    "D3-E-DirectFT",
    "D3-A-MLP0-Full",
    "D3-A-MLP0-k8",
    "D3-B-ProjOnly-Proc",
    "D3-B-ProjOnly-Perm",
    "D3-C-ProjAndMLP0-Proc",
    "D3-C-ProjAndMLP0-Perm",
    "D3-D-FullHead-ProcReadout",
    "D3-D-FullHead-FuncReadout",
    "D3-D-FullHead-PermFunc",
    "D3-D-GenCyclic-FuncReadout",
    "D3-Ctrl-Proc-RandSub8",
    "D3-Ctrl-Proc-NegSign",
    "D3-Ctrl-RandOrth-Full",
    "D3-Ctrl-JointNeg",
)

DOSE_ARMS: tuple[str, ...] = (
    "Dose-0.00",
    "Dose-0.25",
    "Dose-0.50",
    "Dose-0.75",
    "Dose-1.00",
    "Dose-Adapt-SrcR3",
    "Dose-Adapt-TargetFree-RMS",
    "Dose-Adapt-StratumGate",
)


class _PROCESS_MEMORY_COUNTERS(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.wintypes.DWORD),
        ("PageFaultCount", ctypes.wintypes.DWORD),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
    ]


def get_peak_host_rss_mib() -> float:
    """Query Windows GetProcessMemoryInfo PeakWorkingSetSize without tracemalloc overhead."""
    try:
        pmc = _PROCESS_MEMORY_COUNTERS()
        pmc.cb = ctypes.sizeof(pmc)
        hproc = ctypes.windll.kernel32.GetCurrentProcess()
        ok = ctypes.windll.psapi.GetProcessMemoryInfo(hproc, ctypes.byref(pmc), pmc.cb)
        if ok:
            return round(float(pmc.PeakWorkingSetSize) / (1024.0 ** 2), 2)
    except Exception:
        pass
    return 0.0


def sha_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def hungarian_max_assignment(score_matrix: np.ndarray) -> np.ndarray:
    """Exact O(n^3) vectorized Jonker-Volgenant/Kuhn-Munkres maximizing sum_i score_matrix[i, assign[i]]."""
    n = score_matrix.shape[0]
    cost = (float(np.max(score_matrix)) - score_matrix).astype(np.float64)
    u = np.zeros(n + 1, dtype=np.float64)
    v = np.zeros(n + 1, dtype=np.float64)
    p = np.zeros(n + 1, dtype=np.int64)
    way = np.zeros(n + 1, dtype=np.int64)

    for i in range(1, n + 1):
        p[0] = i
        j0 = 0
        minv = np.full(n + 1, np.inf, dtype=np.float64)
        used = np.zeros(n + 1, dtype=bool)
        while True:
            used[j0] = True
            i0 = p[j0]
            rem = ~used[1:]
            cur = cost[i0 - 1, rem] - u[i0] - v[1:][rem]
            rem_idx = np.flatnonzero(rem) + 1
            upd = cur < minv[rem_idx]
            if np.any(upd):
                upd_cols = rem_idx[upd]
                minv[upd_cols] = cur[upd]
                way[upd_cols] = j0
            # Pick minimum minv among unused columns
            avail = minv[1:]
            avail_masked = np.where(~used[1:], avail, np.inf)
            j1 = int(np.argmin(avail_masked)) + 1
            delta = float(avail_masked[j1 - 1])
            used_mask = used
            u[p[used_mask]] += delta
            v[used_mask] -= delta
            minv[~used_mask] -= delta
            j0 = j1
            if p[j0] == 0:
                break
        while True:
            j1 = int(way[j0])
            p[j0] = p[j1]
            j0 = j1
            if j0 == 0:
                break

    assign = np.empty(n, dtype=np.int64)
    for j in range(1, n + 1):
        assign[p[j] - 1] = j - 1
    return assign


def fit_permutation_matrix(src: np.ndarray, dst: np.ndarray) -> np.ndarray:
    """Exact unsigned 128x128 permutation matrix P maximizing <src @ P.T, dst>."""
    m = dst.T @ src  # M[dst_col, src_col]
    # hungarian returns col assigned to each row: row=dst_col, col=src_col -> assign[dst_col] = src_col
    src_for_dst = hungarian_max_assignment(m)
    P = np.zeros((128, 128), dtype=np.float64)
    P[np.arange(128), src_for_dst] = 1.0
    return P


def extract_all_layers(
    head: inst.InstrumentedCompatibilityHead,
    s_t: torch.Tensor,
    c_t: torch.Tensor,
) -> dict[str, np.ndarray]:
    """Return FP64 numpy arrays for proj, feats, pre, post, logits."""
    with torch.no_grad():
        sp = head.state_projection(s_t)
        cp = head.candidate_projection(c_t)
        sp_e = sp.unsqueeze(1).expand(-1, 4, -1)
        feats = torch.cat((sp_e, cp, sp_e * cp, (sp_e - cp).abs()), dim=-1)
        pre = head.mlp[0](feats)
        post = head.mlp[1](pre)
        logits = head.mlp[2](post).squeeze(-1)
        proj_cat = torch.cat([sp, cp.reshape(-1, 128)], dim=0)
    return {
        "proj": proj_cat.cpu().numpy().astype(np.float64),
        "feats": feats.reshape(-1, 512).cpu().numpy().astype(np.float64),
        "pre": pre.reshape(-1, 128).cpu().numpy().astype(np.float64),
        "post": post.reshape(-1, 128).cpu().numpy().astype(np.float64),
        "logits": logits.cpu().numpy().astype(np.float64),
    }


def solve_ridge_mlp0(feats_np: np.ndarray, target_delta_u: np.ndarray, lam: float) -> tuple[torch.Tensor, torch.Tensor, float]:
    X = np.concatenate([feats_np, np.ones((feats_np.shape[0], 1), dtype=np.float64)], axis=1)
    reg = lam * np.eye(513, dtype=np.float64)
    reg[-1, -1] = 0.0
    theta = np.linalg.solve(X.T @ X + reg, X.T @ target_delta_u)
    pred = X @ theta
    rel_mse = float(np.mean((pred - target_delta_u) ** 2) / max(float(np.mean(target_delta_u ** 2)), 1e-12))
    return torch.from_numpy(theta[:-1].T.astype(np.float32)), torch.from_numpy(theta[-1].astype(np.float32)), rel_mse


def solve_ridge_readout(post_np: np.ndarray, target_delta_l: np.ndarray, lam: float) -> tuple[torch.Tensor, torch.Tensor, float]:
    X = np.concatenate([post_np, np.ones((post_np.shape[0], 1), dtype=np.float64)], axis=1)
    reg = lam * np.eye(129, dtype=np.float64)
    reg[-1, -1] = 0.0
    y = target_delta_l.reshape(-1, 1)
    theta = np.linalg.solve(X.T @ X + reg, X.T @ y)
    pred = X @ theta
    rel_mse = float(np.mean((pred - y) ** 2) / max(float(np.mean(y ** 2)), 1e-12))
    return torch.from_numpy(theta[:-1].T.astype(np.float32)), torch.from_numpy(theta[-1].astype(np.float32)), rel_mse


def compute_pair_alignments(
    don_acts_half: dict[str, np.ndarray],
    rec_acts_half: dict[str, np.ndarray],
) -> dict[str, Any]:
    """Compute and cache Procrustes, Permutation, and GELU non-equivariance for one (donor, recipient) pair."""
    t0 = time.perf_counter()
    R_proj = pd1.fit_procrustes(don_acts_half["proj"], rec_acts_half["proj"])
    P_proj = fit_permutation_matrix(don_acts_half["proj"], rec_acts_half["proj"])
    R_pre = pd1.fit_procrustes(don_acts_half["pre"], rec_acts_half["pre"])
    R_post = pd1.fit_procrustes(don_acts_half["post"], rec_acts_half["post"])

    n_d_proj = float(np.linalg.norm(don_acts_half["proj"]))
    n_r_proj = float(np.linalg.norm(rec_acts_half["proj"]))
    n_d_pre = float(np.linalg.norm(don_acts_half["pre"]))
    n_r_pre = float(np.linalg.norm(rec_acts_half["pre"]))

    cos_proj_proc = float(np.sum((don_acts_half["proj"] @ R_proj.T) * rec_acts_half["proj"]) / max(n_d_proj * n_r_proj, 1e-12))
    cos_proj_perm = float(np.sum((don_acts_half["proj"] @ P_proj.T) * rec_acts_half["proj"]) / max(n_d_proj * n_r_proj, 1e-12))
    cos_pre_proc = float(np.sum((don_acts_half["pre"] @ R_pre.T) * rec_acts_half["pre"]) / max(n_d_pre * n_r_pre, 1e-12))

    # Measure GELU(R x) vs R GELU(x) gap directly on source pre-GELU activations
    u_rot_t = torch.from_numpy((don_acts_half["pre"] @ R_pre.T).astype(np.float32))
    g_of_rx = F.gelu(u_rot_t).numpy().astype(np.float64)
    r_of_gx = don_acts_half["post"] @ R_pre.T
    gelu_non_equiv_rel = float(np.linalg.norm(g_of_rx - r_of_gx) / max(float(np.linalg.norm(don_acts_half["post"])), 1e-12))

    align_ms = (time.perf_counter() - t0) * 1000.0
    return {
        "R_proj": R_proj,
        "P_proj": P_proj,
        "R_pre": R_pre,
        "R_post": R_post,
        "cos_proj_proc": cos_proj_proc,
        "cos_proj_perm": cos_proj_perm,
        "cos_pre_proc": cos_pre_proc,
        "gelu_non_equiv_rel": gelu_non_equiv_rel,
        "align_ms": align_ms,
    }


def transport_full_head_variant(
    don_sd_half: dict[str, torch.Tensor],
    don_sd_ft: dict[str, torch.Tensor],
    don_acts_half: dict[str, np.ndarray],
    don_acts_ft: dict[str, np.ndarray],
    rec_sd_half: dict[str, torch.Tensor],
    rec_acts_half: dict[str, np.ndarray],
    pair_align: dict[str, Any],
    s_src: torch.Tensor,
    c_src: torch.Tensor,
    mode: str,
    device: torch.device,
    rng: np.random.Generator | None = None,
    alpha: float = 1.0,
) -> tuple[dict[str, torch.Tensor], dict[str, Any]]:
    t_comp0 = time.perf_counter()
    sd_new = {k: v.clone() for k, v in rec_sd_half.items()}

    if alpha == 0.0:
        return sd_new, {
            "align_ms": pair_align["align_ms"],
            "compile_ms": (time.perf_counter() - t_comp0) * 1000.0,
            "edited_layers": [],
            "cos_proj_proc": pair_align["cos_proj_proc"],
            "cos_pre_proc": pair_align["cos_pre_proc"],
            "cos_proj_perm": pair_align["cos_proj_perm"],
            "gelu_non_equiv_rel": pair_align["gelu_non_equiv_rel"],
            "src_u_rel_mse": 0.0,
            "src_l_rel_mse": 0.0,
        }

    dW_s = (don_sd_ft["state_projection.weight"] - don_sd_half["state_projection.weight"]).numpy().astype(np.float64)
    dW_c = (don_sd_ft["candidate_projection.weight"] - don_sd_half["candidate_projection.weight"]).numpy().astype(np.float64)
    du_don = don_acts_ft["pre"] - don_acts_half["pre"]
    dw2_don = (don_sd_ft["mlp.2.weight"] - don_sd_half["mlp.2.weight"]).numpy().astype(np.float64).reshape(128)
    db2_don = (don_sd_ft["mlp.2.bias"] - don_sd_half["mlp.2.bias"]).numpy().astype(np.float64).reshape(1)
    dl_don = don_acts_ft["logits"] - don_acts_half["logits"]

    R_proj = pair_align["R_proj"]
    P_proj = pair_align["P_proj"]
    R_pre = pair_align["R_pre"]
    R_post = pair_align["R_post"]

    if mode in ("D3-Ctrl-RandOrth-Full", "D3-Ctrl-JointNeg"):
        assert rng is not None
        R_proj, _ = np.linalg.qr(rng.standard_normal((128, 128)))
        R_pre, _ = np.linalg.qr(rng.standard_normal((128, 128)))
    if mode in ("D3-Ctrl-Proc-RandSub8", "D3-Ctrl-JointNeg"):
        assert rng is not None
        q_r_proj, _ = np.linalg.qr(rng.standard_normal((128, 8)))
        q_r_pre, _ = np.linalg.qr(rng.standard_normal((128, 8)))
        dW_s = q_r_proj @ (q_r_proj.T @ dW_s)
        dW_c = q_r_proj @ (q_r_proj.T @ dW_c)
        du_don = (du_don @ q_r_pre) @ q_r_pre.T
        dl_don = dl_don * 0.0625
    if mode == "D3-Ctrl-Proc-NegSign":
        dW_s, dW_c, du_don, dw2_don, db2_don, dl_don = -dW_s, -dW_c, -du_don, -dw2_don, -db2_don, -dl_don

    head_tmp = inst.InstrumentedCompatibilityHead().to(device).eval()
    src_u_rel_mse = 0.0
    src_l_rel_mse = 0.0
    edited_layers: list[str] = []

    use_proj = mode in (
        "D3-B-ProjOnly-Proc", "D3-B-ProjOnly-Perm",
        "D3-C-ProjAndMLP0-Proc", "D3-C-ProjAndMLP0-Perm",
        "D3-D-FullHead-ProcReadout", "D3-D-FullHead-FuncReadout", "D3-D-FullHead-PermFunc",
        "D3-D-GenCyclic-FuncReadout",
        "D3-Ctrl-Proc-RandSub8", "D3-Ctrl-Proc-NegSign", "D3-Ctrl-RandOrth-Full", "D3-Ctrl-JointNeg",
    )
    use_mlp0 = mode in (
        "D3-A-MLP0-Full", "D3-A-MLP0-k8",
        "D3-C-ProjAndMLP0-Proc", "D3-C-ProjAndMLP0-Perm",
        "D3-D-FullHead-ProcReadout", "D3-D-FullHead-FuncReadout", "D3-D-FullHead-PermFunc",
        "D3-D-GenCyclic-FuncReadout",
        "D3-Ctrl-Proc-RandSub8", "D3-Ctrl-Proc-NegSign", "D3-Ctrl-RandOrth-Full", "D3-Ctrl-JointNeg",
    )

    if use_proj:
        M_proj = P_proj if ("Perm" in mode) else R_proj
        sd_new["state_projection.weight"] = sd_new["state_projection.weight"] + torch.from_numpy((alpha * (M_proj @ dW_s)).astype(np.float32))
        sd_new["candidate_projection.weight"] = sd_new["candidate_projection.weight"] + torch.from_numpy((alpha * (M_proj @ dW_c)).astype(np.float32))
        edited_layers.extend(["state_projection.weight", "candidate_projection.weight"])

    if use_mlp0:
        if mode == "D3-A-MLP0-k8":
            _, _, vt_u = np.linalg.svd(du_don, full_matrices=False)
            du_use = (du_don @ vt_u[:8].T) @ vt_u[:8]
        else:
            du_use = du_don

        if mode.startswith("D3-A-"):
            feats_cur = rec_acts_half["feats"]
            u_cur = rec_acts_half["pre"]
        else:
            head_tmp.load_state_dict(sd_new, strict=True)
            acts_mid = extract_all_layers(head_tmp, s_src, c_src)
            feats_cur = acts_mid["feats"]
            u_cur = acts_mid["pre"]

        u_target = rec_acts_half["pre"] + alpha * (du_use @ R_pre.T)
        dW0, db0, src_u_rel_mse = solve_ridge_mlp0(feats_cur, u_target - u_cur, RIDGE_LAM_MLP0)
        sd_new["mlp.0.weight"] = sd_new["mlp.0.weight"] + dW0
        sd_new["mlp.0.bias"] = sd_new["mlp.0.bias"] + db0
        edited_layers.extend(["mlp.0.weight", "mlp.0.bias"])

    if mode == "D3-D-FullHead-ProcReadout":
        sd_new["mlp.2.weight"] = sd_new["mlp.2.weight"] + torch.from_numpy((alpha * (R_post @ dw2_don)).reshape(1, 128).astype(np.float32))
        sd_new["mlp.2.bias"] = sd_new["mlp.2.bias"] + torch.from_numpy((alpha * db2_don).astype(np.float32))
        edited_layers.extend(["mlp.2.weight", "mlp.2.bias"])
    elif mode in (
        "D3-D-FullHead-FuncReadout", "D3-D-FullHead-PermFunc", "D3-D-GenCyclic-FuncReadout",
        "D3-Ctrl-Proc-RandSub8", "D3-Ctrl-Proc-NegSign", "D3-Ctrl-RandOrth-Full", "D3-Ctrl-JointNeg",
    ):
        head_tmp.load_state_dict(sd_new, strict=True)
        acts_post = extract_all_layers(head_tmp, s_src, c_src)
        l_target = rec_acts_half["logits"] + alpha * dl_don
        dw2, db2, src_l_rel_mse = solve_ridge_readout(acts_post["post"], (l_target - acts_post["logits"]).reshape(-1), RIDGE_LAM_READOUT)
        sd_new["mlp.2.weight"] = sd_new["mlp.2.weight"] + dw2
        sd_new["mlp.2.bias"] = sd_new["mlp.2.bias"] + db2
        edited_layers.extend(["mlp.2.weight", "mlp.2.bias"])

    comp_ms = (time.perf_counter() - t_comp0) * 1000.0
    return sd_new, {
        "align_ms": pair_align["align_ms"],
        "compile_ms": comp_ms,
        "edited_layers": edited_layers,
        "cos_proj_proc": pair_align["cos_proj_proc"],
        "cos_pre_proc": pair_align["cos_pre_proc"],
        "cos_proj_perm": pair_align["cos_proj_perm"],
        "gelu_non_equiv_rel": pair_align["gelu_non_equiv_rel"],
        "src_u_rel_mse": src_u_rel_mse,
        "src_l_rel_mse": src_l_rel_mse,
    }


def run_integrity_and_equivariance_controls(
    don_sd_half: dict[str, torch.Tensor],
    don_sd_ft: dict[str, torch.Tensor],
    rec_sd_half: dict[str, torch.Tensor],
    s_src: torch.Tensor,
    c_src: torch.Tensor,
    s_te: torch.Tensor,
    c_te: torch.Tensor,
    device: torch.device,
) -> dict[str, Any]:
    head = inst.InstrumentedCompatibilityHead().to(device).eval()
    head.load_state_dict(don_sd_half); don_ah = extract_all_layers(head, s_src, c_src)
    head.load_state_dict(don_sd_ft); don_af = extract_all_layers(head, s_src, c_src)
    head.load_state_dict(rec_sd_half); rec_ah = extract_all_layers(head, s_src, c_src)
    pa_orig = compute_pair_alignments(don_ah, rec_ah)
    with torch.no_grad():
        base_te_logits = head(s_te, c_te).cpu().numpy()

    # 1. Zero-delta identity
    zero_errs = {}
    for m in ("D3-A-MLP0-Full", "D3-B-ProjOnly-Proc", "D3-C-ProjAndMLP0-Proc", "D3-D-FullHead-FuncReadout"):
        sd_z, _ = transport_full_head_variant(don_sd_half, don_sd_ft, don_ah, don_af, rec_sd_half, rec_ah, pa_orig, s_src, c_src, m, device, alpha=0.0)
        head.load_state_dict(sd_z)
        with torch.no_grad():
            lz = head(s_te, c_te).cpu().numpy()
        zero_errs[m] = float(np.max(np.abs(lz - base_te_logits)))

    # 2. Hidden-unit permutation equivariance
    rng_p = np.random.default_rng(2026112699)
    p1 = rng_p.permutation(128)
    p2 = rng_p.permutation(128)
    p1_512 = np.concatenate([p1, p1 + 128, p1 + 256, p1 + 384])

    sd_perm = {k: v.clone() for k, v in rec_sd_half.items()}
    sd_perm["state_projection.weight"] = rec_sd_half["state_projection.weight"][p1, :].clone()
    sd_perm["candidate_projection.weight"] = rec_sd_half["candidate_projection.weight"][p1, :].clone()
    sd_perm["mlp.0.weight"] = rec_sd_half["mlp.0.weight"][p2, :][:, p1_512].clone()
    sd_perm["mlp.0.bias"] = rec_sd_half["mlp.0.bias"][p2].clone()
    sd_perm["mlp.2.weight"] = rec_sd_half["mlp.2.weight"][:, p2].clone()

    head.load_state_dict(sd_perm)
    rec_perm_ah = extract_all_layers(head, s_src, c_src)
    pa_perm = compute_pair_alignments(don_ah, rec_perm_ah)
    with torch.no_grad():
        perm_base_logits = head(s_te, c_te).cpu().numpy()
    perm_func_invariance_err = float(np.max(np.abs(perm_base_logits - base_te_logits)))

    perm_equiv_errs = {}
    for m in ("D3-A-MLP0-Full", "D3-B-ProjOnly-Proc", "D3-B-ProjOnly-Perm", "D3-C-ProjAndMLP0-Proc", "D3-D-FullHead-ProcReadout", "D3-D-FullHead-FuncReadout"):
        sd_orig, _ = transport_full_head_variant(don_sd_half, don_sd_ft, don_ah, don_af, rec_sd_half, rec_ah, pa_orig, s_src, c_src, m, device)
        sd_pr, _ = transport_full_head_variant(don_sd_half, don_sd_ft, don_ah, don_af, sd_perm, rec_perm_ah, pa_perm, s_src, c_src, m, device)
        head.load_state_dict(sd_orig)
        with torch.no_grad():
            lo = head(s_te, c_te).cpu().numpy()
        head.load_state_dict(sd_pr)
        with torch.no_grad():
            lp = head(s_te, c_te).cpu().numpy()
        perm_equiv_errs[m] = float(np.max(np.abs(lo - lp)))

    # 3. Isolated standalone checkpoint reload
    sd_compiled, _ = transport_full_head_variant(don_sd_half, don_sd_ft, don_ah, don_af, rec_sd_half, rec_ah, pa_orig, s_src, c_src, "D3-D-FullHead-FuncReadout", device)
    head.load_state_dict(sd_compiled)
    with torch.no_grad():
        in_mem_logits = head(s_te, c_te).cpu().numpy()
    with tempfile.TemporaryDirectory() as td:
        ckpt_file = pathlib.Path(td) / "standalone_half_prime.pt"
        torch.save(sd_compiled, ckpt_file)
        loaded_sd = torch.load(ckpt_file, map_location="cpu", weights_only=True)
        fresh_head = inst.InstrumentedCompatibilityHead().to(device).eval()
        fresh_head.load_state_dict(loaded_sd, strict=True)
        with torch.no_grad():
            reloaded_logits = fresh_head(s_te, c_te).cpu().numpy()
    reload_err = float(np.max(np.abs(in_mem_logits - reloaded_logits)))

    return {
        "zero_delta_max_abs_err": zero_errs,
        "zero_delta_pass": all(v == 0.0 for v in zero_errs.values()),
        "perm_recipient_invariance_max_abs_err": perm_func_invariance_err,
        "perm_transport_equivariance_max_abs_err": perm_equiv_errs,
        "isolated_reload_max_abs_err": reload_err,
        "isolated_reload_pass": reload_err == 0.0,
    }


def layer_edit_norms(sd_before: dict[str, torch.Tensor], sd_after: dict[str, torch.Tensor]) -> dict[str, float]:
    out = {}
    for k in ("state_projection.weight", "candidate_projection.weight", "mlp.0.weight", "mlp.2.weight"):
        a = sd_before[k].numpy().astype(np.float64)
        b = sd_after[k].numpy().astype(np.float64)
        out[k] = float(np.linalg.norm(b - a) / max(np.linalg.norm(a), 1e-12))
    return out


def summarize_records(rlist: list[dict[str, Any]]) -> dict[str, Any]:
    keys = (
        "te_gain_raw", "te_gain_norm", "te_contrast_acc_delta", "te_auroc_delta",
        "te_4way_acc_delta", "te_nll_delta", "te_brier_delta", "logit_rms_ratio",
        "fit_gain_raw", "fit_gain_norm", "fit_nll_delta", "fit_brier_delta",
        "fit_4way_acc_delta", "align_ms", "compile_ms",
    )
    out = {k: pd2.summarize([r[k] for r in rlist]) for k in keys if k in rlist[0]}
    n = len(rlist)
    out["cat_raw"] = sum(1 for r in rlist if r["te_gain_raw"] < -0.05)
    out["cat_Sn"] = sum(1 for r in rlist if r["te_gain_norm"] < -0.05)
    out["cat_nll"] = sum(1 for r in rlist if r["te_nll_delta"] > 0.05)
    out["cat_ANY"] = sum(
        1 for r in rlist if (r["te_gain_raw"] < -0.05 or r["te_gain_norm"] < -0.05 or r["te_nll_delta"] > 0.05)
    )
    ci90_nll = ana.exact_order_statistic_interval([r["te_nll_delta"] for r in rlist], 0.90)
    ci90_4w = ana.exact_order_statistic_interval([r["te_4way_acc_delta"] for r in rlist], 0.90)
    ci90_sn = ana.exact_order_statistic_interval([r["te_gain_norm"] for r in rlist], 0.90)
    out["ni_95_upper_nll"] = ci90_nll["upper"]
    out["ni_95_lower_4way"] = ci90_4w["lower"]
    out["ni_95_lower_Sn"] = ci90_sn["lower"]
    out["n"] = n
    if "donor_rel_S_norm" in rlist[0]:
        out["donor_rel_S_norm"] = pd2.summarize([r["donor_rel_S_norm"] for r in rlist])
        out["donor_rel_nll"] = pd2.summarize([r["donor_rel_nll"] for r in rlist])
    if "dose_alpha" in rlist[0]:
        out["dose_alpha_mean"] = float(np.mean([r["dose_alpha"] for r in rlist]))
        out["dose_alpha_med"] = float(np.median([r["dose_alpha"] for r in rlist]))
    return out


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
    run_controls_here: bool = False,
) -> dict[str, Any]:
    s_src = torch.from_numpy(state_np[src_idx].reshape(-1, 2048)).to(device=device, dtype=torch.float32)
    c_src = torch.from_numpy(np.repeat(cand_np[src_idx, None, :, :], 2, axis=1).reshape(-1, 4, 2048)).to(device=device, dtype=torch.float32)
    g_src_flat = torch.from_numpy(gold_np[src_idx].reshape(-1, 4)).to(device=device, dtype=torch.float32)
    s_te = torch.from_numpy(state_np[te_idx].reshape(-1, 2048)).to(device=device, dtype=torch.float32)
    c_te = torch.from_numpy(np.repeat(cand_np[te_idx, None, :, :], 2, axis=1).reshape(-1, 4, 2048)).to(device=device, dtype=torch.float32)
    g_src_3d, g_te_3d = gold_np[src_idx], gold_np[te_idx]
    o_src, n_src = old_idx[src_idx], new_idx[src_idx]
    o_te, n_te = old_idx[te_idx], new_idx[te_idx]

    tr_rel = np.concatenate([np.arange(0, 120), np.arange(160, 280)])
    va_rel = np.concatenate([np.arange(120, 160), np.arange(280, 320)])
    tr_abs, va_abs = src_idx[tr_rel], src_idx[va_rel]
    s_tr = torch.from_numpy(state_np[tr_abs].reshape(-1, 2048)).to(device=device, dtype=torch.float32)
    c_tr = torch.from_numpy(np.repeat(cand_np[tr_abs, None, :, :], 2, axis=1).reshape(-1, 4, 2048)).to(device=device, dtype=torch.float32)
    g_tr = torch.from_numpy(gold_np[tr_abs].reshape(-1, 4)).to(device=device, dtype=torch.float32)
    s_va = torch.from_numpy(state_np[va_abs].reshape(-1, 2048)).to(device=device, dtype=torch.float32)
    c_va = torch.from_numpy(np.repeat(cand_np[va_abs, None, :, :], 2, axis=1).reshape(-1, 4, 2048)).to(device=device, dtype=torch.float32)
    g_va = torch.from_numpy(gold_np[va_abs].reshape(-1, 4)).to(device=device, dtype=torch.float32)

    head_eval = inst.InstrumentedCompatibilityHead().to(device).eval()
    if device.type == "cuda":
        torch.cuda.reset_peak_memory_stats(device)

    cache: list[dict[str, Any]] = []
    for hrow in histories:
        seed = int(hrow["seed"])
        if "sd1" in hrow:
            sd1, sdh = hrow["sd1"], hrow["sdh"]
        else:
            m1, mh = hrow["checkpoints_step120"]["ONE_X"], hrow["checkpoints_step120"]["HALF"]
            sd1 = v1.load_verified_r3_step120_checkpoint(pathlib.Path(m1["absolute_path"]), m1["sha256"], seed, "ONE_X")
            sdh = v1.load_verified_r3_step120_checkpoint(pathlib.Path(mh["absolute_path"]), mh["sha256"], seed, "HALF")

        head_eval.load_state_dict(sdh)
        acts_hf = extract_all_layers(head_eval, s_src, c_src)
        mh_src = pd2.compute_all_metrics(acts_hf["logits"].reshape(-1, 2, 4), g_src_3d, o_src, n_src)
        with torch.no_grad():
            mh_te = pd2.compute_all_metrics(head_eval(s_te, c_te).cpu().numpy().reshape(-1, 2, 4), g_te_3d, o_te, n_te)

        head_eval.load_state_dict(sd1)
        acts_1x = extract_all_layers(head_eval, s_src, c_src)
        m1_src = pd2.compute_all_metrics(acts_1x["logits"].reshape(-1, 2, 4), g_src_3d, o_src, n_src)
        with torch.no_grad():
            m1_te = pd2.compute_all_metrics(head_eval(s_te, c_te).cpu().numpy().reshape(-1, 2, 4), g_te_3d, o_te, n_te)

        sd_ft, ft_ms, ft_params = pd2.train_ft_full_head(sdh, s_src, c_src, g_src_flat, FT_FULL_LR, FT_FULL_EPOCHS, seed + 303, device)
        head_eval.load_state_dict(sd_ft)
        acts_ft = extract_all_layers(head_eval, s_src, c_src)
        mft_src = pd2.compute_all_metrics(acts_ft["logits"].reshape(-1, 2, 4), g_src_3d, o_src, n_src)
        with torch.no_grad():
            mft_te = pd2.compute_all_metrics(head_eval(s_te, c_te).cpu().numpy().reshape(-1, 2, 4), g_te_3d, o_te, n_te)

        denom_src = m1_src["S_raw"] - mh_src["S_raw"]
        stratum_src = "ELIG_SRC" if denom_src >= 0.040 else ("WEAK_SRC" if denom_src >= 0.0 else "INVERTED_SRC")
        cache.append({
            "seed": seed,
            "sd1": sd1,
            "sdh": sdh,
            "sd_ft": sd_ft,
            "ft_ms": ft_ms,
            "ft_params": ft_params,
            "acts_hf": acts_hf,
            "acts_1x": acts_1x,
            "acts_ft": acts_ft,
            "mh_src": mh_src,
            "mh_te": mh_te,
            "m1_src": m1_src,
            "m1_te": m1_te,
            "mft_src": mft_src,
            "mft_te": mft_te,
            "denom_src": denom_src,
            "S_norm_gap_src": m1_src["S_norm"] - mh_src["S_norm"],
            "denom_te": m1_te["S_raw"] - mh_te["S_raw"],
            "stratum_src": stratum_src,
        })

    # Leak-free donor selection via internal 240/80 source validation across 8 candidates
    t_sel0 = time.perf_counter()
    cand_indices = list(range(0, len(cache), max(1, len(cache) // 8)))[:8]
    best_ft_don_idx = cand_indices[0]
    best_val_r3 = 1e9
    for idx in cand_indices:
        sd_cv, _, _ = pd2.train_ft_full_head(cache[idx]["sdh"], s_tr, c_tr, g_tr, FT_FULL_LR, FT_FULL_EPOCHS, cache[idx]["seed"] + 404, device)
        head_eval.load_state_dict(sd_cv)
        with torch.no_grad():
            val_loss = float(pd2.r3_soft_loss_tensor(head_eval(s_va, c_va), g_va))
        if val_loss < best_val_r3:
            best_val_r3 = val_loss
            best_ft_don_idx = idx
    donor_select_ms = (time.perf_counter() - t_sel0) * 1000.0
    don_ft = cache[best_ft_don_idx]

    controls_report = None
    if run_controls_here:
        rec_ctrl_idx = (best_ft_don_idx + 1) % len(cache)
        controls_report = run_integrity_and_equivariance_controls(
            don_ft["sdh"], don_ft["sd_ft"], cache[rec_ctrl_idx]["sdh"], s_src, c_src, s_te, c_te, device
        )

    def eval_sd(rec: dict[str, Any], sd_new: dict[str, torch.Tensor]) -> tuple[dict[str, float], dict[str, float]]:
        head_eval.load_state_dict(sd_new, strict=True)
        with torch.no_grad():
            te = pd2.compute_all_metrics(head_eval(s_te, c_te).cpu().numpy().reshape(-1, 2, 4), g_te_3d, o_te, n_te)
            src = pd2.compute_all_metrics(head_eval(s_src, c_src).cpu().numpy().reshape(-1, 2, 4), g_src_3d, o_src, n_src)
        b_te, b_src = rec["mh_te"], rec["mh_src"]
        res = {
            "te_gain_raw": te["S_raw"] - b_te["S_raw"],
            "te_gain_norm": te["S_norm"] - b_te["S_norm"],
            "te_contrast_acc_delta": te["contrast_acc"] - b_te["contrast_acc"],
            "te_auroc_delta": te["contrast_auroc"] - b_te["contrast_auroc"],
            "te_4way_acc_delta": te["argmax_4way_acc"] - b_te["argmax_4way_acc"],
            "te_nll_delta": te["nll"] - b_te["nll"],
            "te_brier_delta": te["brier"] - b_te["brier"],
            "logit_rms_ratio": te["rms_cent"] / max(b_te["rms_cent"], 1e-12),
            "fit_gain_raw": src["S_raw"] - b_src["S_raw"],
            "fit_gain_norm": src["S_norm"] - b_src["S_norm"],
            "fit_nll_delta": src["nll"] - b_src["nll"],
            "fit_brier_delta": src["brier"] - b_src["brier"],
            "fit_4way_acc_delta": src["argmax_4way_acc"] - b_src["argmax_4way_acc"],
            "fit_rms_ratio": src["rms_cent"] / max(b_src["rms_cent"], 1e-12),
            "fit_r3_delta": src["r3_obj"] - b_src["r3_obj"],
        }
        return res, layer_edit_norms(rec["sdh"], sd_new)

    primary_recs: dict[str, list[dict[str, Any]]] = {a: [] for a in PRIMARY_ARMS}
    dose_recs: dict[str, list[dict[str, Any]]] = {a: [] for a in DOSE_ARMS}
    n_rec_total = max(len(cache) - 1, 1)

    def log_d3_edge(
        arm: str,
        scope: str,
        donor_obj: str,
        don_entry: dict[str, Any] | None,
        rec_entry: dict[str, Any],
        res: dict[str, float],
        l_norms: dict[str, float],
        diag: dict[str, Any],
        dose_alpha: float,
        c_donor_ms: float,
    ) -> None:
        don_tag = "none" if don_entry is None else f"seed{don_entry['seed']}"
        ctg_edges_out.append({
            "schema_version": "ctg-edge-v02",
            "edge_id": f"ctg:jev-2b1:d3:{fold_name}:{arm}:{don_tag}->seed{rec_entry['seed']}",
            "experiment_id": "lane-2b-1-forge-jev-01-phase-d3",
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
                "transformation_scope": scope,
                "dose_alpha": dose_alpha,
                "donor_training_objective": donor_obj,
                "edited_layers": diag.get("edited_layers", []),
            },
            "nodes": {
                "donor_id": None if don_entry is None else f"jev:seed-{don_entry['seed']}:{donor_obj}",
                "recipient_before_id": f"jev:seed-{rec_entry['seed']}:half",
            },
            "pre_intervention_features": {
                "recipient_stratum_source": rec_entry["stratum_src"],
                "rec_denom_src": rec_entry["denom_src"],
                "rec_S_norm_src": rec_entry["mh_src"]["S_norm"],
                "rec_rms_src": rec_entry["mh_src"]["rms_cent"],
                "cos_proj_proc": diag.get("cos_proj_proc"),
                "cos_pre_proc": diag.get("cos_pre_proc"),
                "cos_proj_perm": diag.get("cos_proj_perm"),
                "gelu_non_equiv_rel": diag.get("gelu_non_equiv_rel"),
                "src_u_rel_mse": diag.get("src_u_rel_mse"),
                "src_l_rel_mse": diag.get("src_l_rel_mse"),
            },
            "donor_behavioral_improvement": None if don_entry is None else {
                "don_src_S_norm_delta": (don_entry["mft_src"]["S_norm"] - don_entry["mh_src"]["S_norm"]) if "FT" in donor_obj else (don_entry["m1_src"]["S_norm"] - don_entry["mh_src"]["S_norm"]),
                "don_src_nll_delta": (don_entry["mft_src"]["nll"] - don_entry["mh_src"]["nll"]) if "FT" in donor_obj else (don_entry["m1_src"]["nll"] - don_entry["mh_src"]["nll"]),
            },
            "layer_edit_norms": l_norms,
            "measured_consequences": {
                **res,
                "cat_raw": res["te_gain_raw"] < -0.05,
                "cat_Sn": res["te_gain_norm"] < -0.05,
                "cat_nll": res["te_nll_delta"] > 0.05,
            },
            "amortized_cost_breakdown": {
                "c_donor_ms": round(c_donor_ms, 3),
                "c_align_ms": round(diag.get("align_ms", 0.0), 3),
                "c_compile_ms": round(diag.get("compile_ms", 0.0), 3),
                "amortized_per_host_ms": round(c_donor_ms / n_rec_total + diag.get("align_ms", 0.0) + diag.get("compile_ms", 0.0), 3),
            },
        })

    don_ft_sn_gain = don_ft["mft_te"]["S_norm"] - don_ft["mh_te"]["S_norm"]
    don_ft_nll_gain = don_ft["mh_te"]["nll"] - don_ft["mft_te"]["nll"]

    for j, rec in enumerate(cache):
        r0, _ = eval_sd(rec, rec["sdh"])
        r0.update({"align_ms": 0.0, "compile_ms": 0.0, "donor_rel_S_norm": 0.0, "donor_rel_nll": 0.0})
        primary_recs["Unmodified-HALF"].append(r0)

        re, lne = eval_sd(rec, rec["sd_ft"])
        re.update({
            "align_ms": 0.0,
            "compile_ms": rec["ft_ms"],
            "donor_rel_S_norm": re["te_gain_norm"] / max(abs(don_ft_sn_gain), 1e-6),
            "donor_rel_nll": (-re["te_nll_delta"]) / max(abs(don_ft_nll_gain), 1e-6),
        })
        primary_recs["D3-E-DirectFT"].append(re)
        log_d3_edge("D3-E-DirectFT", "direct_ft_full_head", "R3_soft_KL_plus_0.25Brier", None, rec, re, lne, {"align_ms": 0.0, "compile_ms": rec["ft_ms"], "edited_layers": list(rec["sd_ft"].keys())}, 1.0, 0.0)

        # Fixed donor cached pair alignment -> 13 intervention & control arms
        if j != best_ft_don_idx:
            pair_align_fixed = compute_pair_alignments(don_ft["acts_hf"], rec["acts_hf"])
            for arm in (
                "D3-A-MLP0-Full", "D3-A-MLP0-k8",
                "D3-B-ProjOnly-Proc", "D3-B-ProjOnly-Perm",
                "D3-C-ProjAndMLP0-Proc", "D3-C-ProjAndMLP0-Perm",
                "D3-D-FullHead-ProcReadout", "D3-D-FullHead-FuncReadout", "D3-D-FullHead-PermFunc",
                "D3-Ctrl-Proc-RandSub8", "D3-Ctrl-Proc-NegSign", "D3-Ctrl-RandOrth-Full", "D3-Ctrl-JointNeg",
            ):
                sd_t, diag = transport_full_head_variant(
                    don_ft["sdh"], don_ft["sd_ft"], don_ft["acts_hf"], don_ft["acts_ft"],
                    rec["sdh"], rec["acts_hf"], pair_align_fixed, s_src, c_src, arm, device, rng=rng, alpha=1.0,
                )
                rt, lnt = eval_sd(rec, sd_t)
                rt.update({
                    "align_ms": diag["align_ms"],
                    "compile_ms": diag["compile_ms"],
                    "donor_rel_S_norm": rt["te_gain_norm"] / max(abs(don_ft_sn_gain), 1e-6),
                    "donor_rel_nll": (-rt["te_nll_delta"]) / max(abs(don_ft_nll_gain), 1e-6),
                    "cos_proj_proc": diag["cos_proj_proc"],
                    "cos_pre_proc": diag["cos_pre_proc"],
                    "cos_proj_perm": diag["cos_proj_perm"],
                    "gelu_non_equiv_rel": diag["gelu_non_equiv_rel"],
                })
                primary_recs[arm].append(rt)
                log_d3_edge(arm, arm, "FT_FullHead_R3_soft", don_ft, rec, rt, lnt, diag, 1.0, don_ft["ft_ms"])

        # General multi-donor cyclic estimand i = (j+1)%N
        don_c = cache[(j + 1) % len(cache)]
        pair_align_cyc = compute_pair_alignments(don_c["acts_hf"], rec["acts_hf"])
        sd_gc, diag_gc = transport_full_head_variant(
            don_c["sdh"], don_c["sd_ft"], don_c["acts_hf"], don_c["acts_ft"],
            rec["sdh"], rec["acts_hf"], pair_align_cyc, s_src, c_src, "D3-D-GenCyclic-FuncReadout", device, rng=rng, alpha=1.0,
        )
        rgc, lngc = eval_sd(rec, sd_gc)
        don_c_sn = don_c["mft_te"]["S_norm"] - don_c["mh_te"]["S_norm"]
        don_c_nl = don_c["mh_te"]["nll"] - don_c["mft_te"]["nll"]
        rgc.update({
            "align_ms": diag_gc["align_ms"],
            "compile_ms": diag_gc["compile_ms"],
            "donor_rel_S_norm": rgc["te_gain_norm"] / max(abs(don_c_sn), 1e-6),
            "donor_rel_nll": (-rgc["te_nll_delta"]) / max(abs(don_c_nl), 1e-6),
        })
        primary_recs["D3-D-GenCyclic-FuncReadout"].append(rgc)
        log_d3_edge("D3-D-GenCyclic-FuncReadout", "full_head_func_cyclic", "FT_FullHead_R3_soft", don_c, rec, rgc, lngc, diag_gc, 1.0, don_c["ft_ms"])

    # Secondary: Dose-bounded original ONE_X - HALF transport
    best_norm_1x_idx = int(np.argmax([c["S_norm_gap_src"] for c in cache]))
    don_1x = cache[best_norm_1x_idx]
    du_1x = don_1x["acts_1x"]["pre"] - don_1x["acts_hf"]["pre"]
    _, _, vt_1x = np.linalg.svd(du_1x, full_matrices=False)
    du8_1x = (du_1x @ vt_1x[:8].T) @ vt_1x[:8]

    for j, rec in enumerate(cache):
        if j == best_norm_1x_idx:
            continue
        t_a0 = time.perf_counter()
        R_pre_1x = pd1.fit_procrustes(don_1x["acts_hf"]["pre"], rec["acts_hf"]["pre"])
        align_ms_1x = (time.perf_counter() - t_a0) * 1000.0
        t_c0 = time.perf_counter()
        dW0_base, db0_base, src_mse_1x = solve_ridge_mlp0(rec["acts_hf"]["feats"], du8_1x @ R_pre_1x.T, RIDGE_LAM_MLP0)
        comp_ms_1x = (time.perf_counter() - t_c0) * 1000.0

        fixed_evals: dict[float, tuple[dict[str, float], dict[str, float]]] = {}
        for alp in (0.0, 0.25, 0.50, 0.75, 1.00):
            sd_a = {k: v.clone() for k, v in rec["sdh"].items()}
            sd_a["mlp.0.weight"] = sd_a["mlp.0.weight"] + alp * dW0_base
            sd_a["mlp.0.bias"] = sd_a["mlp.0.bias"] + alp * db0_base
            ra, lna = eval_sd(rec, sd_a)
            ra.update({"align_ms": align_ms_1x, "compile_ms": comp_ms_1x, "dose_alpha": alp})
            fixed_evals[alp] = (ra, lna)
            arm_d = f"Dose-{alp:.2f}"
            dose_recs[arm_d].append(ra)
            log_d3_edge(arm_d, "mlp0_dose_original_1x_half", "R3_original_1x_minus_half", don_1x, rec, ra, lna, {"align_ms": align_ms_1x, "compile_ms": comp_ms_1x, "src_u_rel_mse": src_mse_1x, "edited_layers": ["mlp.0.weight", "mlp.0.bias"]}, alp, 0.0)

        elig_alphas = [a for a in (0.0, 0.25, 0.50, 0.75, 1.00) if fixed_evals[a][0]["fit_rms_ratio"] <= 1.15] or [0.0]
        a_src_r3 = min(elig_alphas, key=lambda a: fixed_evals[a][0]["fit_r3_delta"])
        r_sr3, ln_sr3 = fixed_evals[a_src_r3]
        dose_recs["Dose-Adapt-SrcR3"].append(dict(r_sr3))
        log_d3_edge("Dose-Adapt-SrcR3", "mlp0_dose_adapt_src_r3", "R3_original_1x_minus_half", don_1x, rec, r_sr3, ln_sr3, {"align_ms": align_ms_1x, "compile_ms": comp_ms_1x, "edited_layers": ["mlp.0.weight", "mlp.0.bias"]}, a_src_r3, 0.0)

        a_tf = max([a for a in (0.0, 0.25, 0.50, 0.75, 1.00) if fixed_evals[a][0]["fit_rms_ratio"] <= 1.10] or [0.0])
        r_tf, ln_tf = fixed_evals[a_tf]
        dose_recs["Dose-Adapt-TargetFree-RMS"].append(dict(r_tf))
        log_d3_edge("Dose-Adapt-TargetFree-RMS", "mlp0_dose_adapt_tf_rms", "R3_original_1x_minus_half", don_1x, rec, r_tf, ln_tf, {"align_ms": align_ms_1x, "compile_ms": comp_ms_1x, "edited_layers": ["mlp.0.weight", "mlp.0.bias"]}, a_tf, 0.0)

        a_sg = 0.0 if rec["stratum_src"] == "INVERTED_SRC" else (0.50 if rec["stratum_src"] == "WEAK_SRC" else 1.00)
        r_sg, ln_sg = fixed_evals[a_sg]
        dose_recs["Dose-Adapt-StratumGate"].append(dict(r_sg))
        log_d3_edge("Dose-Adapt-StratumGate", "mlp0_dose_adapt_stratum", "R3_original_1x_minus_half", don_1x, rec, r_sg, ln_sg, {"align_ms": align_ms_1x, "compile_ms": comp_ms_1x, "edited_layers": ["mlp.0.weight", "mlp.0.bias"]}, a_sg, 0.0)

    peak_mib = float(torch.cuda.max_memory_allocated(device) / (1024.0 ** 2)) if device.type == "cuda" else 0.0

    c_train_med = float(np.median([c["ft_ms"] for c in cache]))
    c_donor_single = float(don_ft["ft_ms"])
    c_trans_d3d = float(np.median([r["align_ms"] + r["compile_ms"] for r in primary_recs["D3-D-FullHead-FuncReadout"]]))
    breakeven_n = c_donor_single / max(c_train_med - c_trans_d3d, 1e-6) if c_train_med > c_trans_d3d else float("inf")

    return {
        "fold": fold_name,
        "selected_ft_donor_seed": don_ft["seed"],
        "selected_ft_donor_src_val_r3": best_val_r3,
        "selected_ft_donor_unseen_S_norm_delta": don_ft_sn_gain,
        "selected_ft_donor_unseen_nll_delta": -don_ft_nll_gain,
        "selected_ft_donor_unseen_4way_delta": don_ft["mft_te"]["argmax_4way_acc"] - don_ft["mh_te"]["argmax_4way_acc"],
        "selected_1x_donor_seed": don_1x["seed"],
        "donor_select_cv_ms": round(donor_select_ms, 2),
        "peak_gpu_mib": round(peak_mib, 2),
        "cost_model": {
            "c_train_independent_per_host_ms": round(c_train_med, 2),
            "c_donor_manufacture_ms": round(c_donor_single, 2),
            "c_transport_d3d_per_host_ms": round(c_trans_d3d, 2),
            "c_independent_N63_ms": round(n_rec_total * c_train_med, 2),
            "c_inheritance_N63_ms": round(c_donor_single + n_rec_total * c_trans_d3d, 2),
            "speedup_N63_x": round((n_rec_total * c_train_med) / max(c_donor_single + n_rec_total * c_trans_d3d, 1e-6), 2),
            "breakeven_N": round(breakeven_n, 2),
        },
        "gelu_non_equivariance_med": float(np.median([r["gelu_non_equiv_rel"] for r in primary_recs["D3-D-FullHead-ProcReadout"]])),
        "cos_proj_proc_med": float(np.median([r["cos_proj_proc"] for r in primary_recs["D3-D-FullHead-FuncReadout"]])),
        "cos_proj_perm_med": float(np.median([r["cos_proj_perm"] for r in primary_recs["D3-B-ProjOnly-Perm"]])),
        "cos_pre_proc_med": float(np.median([r["cos_pre_proc"] for r in primary_recs["D3-D-FullHead-FuncReadout"]])),
        "controls_report": controls_report,
        "primary_arms": {a: summarize_records(primary_recs[a]) for a in PRIMARY_ARMS if primary_recs[a]},
        "dose_arms": {a: summarize_records(dose_recs[a]) for a in DOSE_ARMS if dose_recs[a]},
    }


def self_test() -> None:
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    torch.use_deterministic_algorithms(True)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    rng = np.random.default_rng(11)

    perm_true = rng.permutation(128)
    A = rng.standard_normal((200, 128))
    B = A[:, perm_true]
    P = fit_permutation_matrix(A, B)
    assert np.allclose(A @ P.T, B, atol=1e-10), "Hungarian permutation recovery failed!"

    N = 640
    state_np = rng.standard_normal((N, 2, 2048)).astype(np.float32) * 0.2
    cand_np = rng.standard_normal((N, 4, 2048)).astype(np.float32) * 0.2
    state_np[:, 1, :64] += 1.2
    cand_np[:, 1, :64] += 1.2
    gold_np = np.full((N, 2, 4), 0.1, dtype=np.float32)
    gold_np[:, 0, 0] = 0.7
    gold_np[:, 1, 1] = 0.7
    old_idx = np.zeros(N, dtype=np.int64)
    new_idx = np.ones(N, dtype=np.int64)
    syn_h = []
    for s in range(200, 204):
        m = inst.InstrumentedCompatibilityHead()
        sdh = {k: v.detach().clone() for k, v in m.state_dict().items()}
        sd1 = {k: v.detach().clone() + 0.02 * torch.randn_like(v) for k, v in sdh.items()}
        syn_h.append({"seed": s, "sd1": sd1, "sdh": sdh})
    edges: list[dict[str, Any]] = []
    res = run_fold("SelfTestD3", np.arange(0, 320), np.arange(320, 640), state_np, cand_np, gold_np, old_idx, new_idx, syn_h, device, rng, edges, run_controls_here=True)
    ctrl = res["controls_report"]
    assert ctrl["zero_delta_pass"] and ctrl["isolated_reload_pass"], f"Control failed: {ctrl}"
    assert ctrl["perm_recipient_invariance_max_abs_err"] <= 1e-4, f"Perm invariance failed: {ctrl}"
    print(f"SELF_TEST_D3_PASS edges={len(edges)} perm_inv={ctrl['perm_recipient_invariance_max_abs_err']:.2e} perm_equiv={ctrl['perm_transport_equivariance_max_abs_err']} peak_rss={get_peak_host_rss_mib()} MiB")


def main() -> None:
    parser = argparse.ArgumentParser(description="FORGE-JEV-01 Phase D3")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return

    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    probe = RESULTS_DIR / ".writable"
    probe.write_text("ok", encoding="utf-8")
    probe.unlink()

    t0 = time.perf_counter()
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
    gold_np = pd2.load_verified_dev_targets(EXPORTED_TARGETS_PATH, man)
    state_np = np.load(DEV_PUBLIC_DIR / "dev-state-features-v01.npy")
    cand_np = np.load(DEV_PUBLIC_DIR / "dev-candidate-features-v01.npy")
    cids, pairs = man["candidate_semantic_ids"], man["dev_fit_role_pairs"]
    old_idx = np.array([cids[i].index(pairs[i]["old_semantic_id"]) for i in range(640)], dtype=np.int64)
    new_idx = np.array([cids[i].index(pairs[i]["new_semantic_id"]) for i in range(640)], dtype=np.int64)

    rng = np.random.default_rng(2026112606)
    ctg_edges: list[dict[str, Any]] = []
    histories = binding["development_checkpoints"]["histories"]

    fold_a = run_fold("FoldA_exp_resp_to_sal_vib", np.arange(0, 320), np.arange(320, 640), state_np, cand_np, gold_np, old_idx, new_idx, histories, device, rng, ctg_edges, run_controls_here=True)
    fold_b = run_fold("FoldB_sal_vib_to_exp_resp", np.arange(320, 640), np.arange(0, 320), state_np, cand_np, gold_np, old_idx, new_idx, histories, device, rng, ctg_edges, run_controls_here=False)

    peak_host_mib = get_peak_host_rss_mib()
    ctg_path = RESULTS_DIR / "ctg-dev-edges-d3-v01.jsonl"
    with ctg_path.open("w", encoding="utf-8") as f:
        for edge in ctg_edges:
            f.write(json.dumps(edge, separators=(",", ":")) + "\n")
    ctg_sha = sha_file(ctg_path)

    doc = {
        "schema": "lane-2b-1-phase-d3-inheritance-and-dose-v01",
        "status": "PHASE_D3_COMPLETE_DEV_ONLY_CONFIRMATORY_HELD",
        "observed_utc": datetime.now(timezone.utc).isoformat(),
        "elapsed_seconds": round(time.perf_counter() - t0, 3),
        "peak_host_rss_mib": peak_host_mib,
        "held_out_checkpoints_opened_or_bound": False,
        "r3_evaluation_panel_opened": False,
        "dev_targets_sha256": EXPECTED_DEV_TARGETS_SHA256,
        "ctg_d3_edges_path": str(ctg_path),
        "ctg_d3_edges_count": len(ctg_edges),
        "ctg_d3_edges_sha256": ctg_sha,
        "folds": {"FoldA": fold_a, "FoldB": fold_b},
    }
    res_path = RESULTS_DIR / "phase-d3-results-v01.json"
    res_path.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")

    print(f"STATUS: {doc['status']} in {doc['elapsed_seconds']}s | ctg_d3_edges={len(ctg_edges)} | ctg_sha={ctg_sha} | res_sha={sha_file(res_path)} | peak_rss={peak_host_mib} MiB")
    print("CONTROLS:", json.dumps(fold_a["controls_report"], indent=2))
    for fk, fo in (("FoldA", fold_a), ("FoldB", fold_b)):
        print(
            f"\n================ {fk} | FT_donor=seed-{fo['selected_ft_donor_seed']} "
            f"(don_Sn={fo['selected_ft_donor_unseen_S_norm_delta']:+.3f}, don_nll={fo['selected_ft_donor_unseen_nll_delta']:+.4f}, don_4w={fo['selected_ft_donor_unseen_4way_delta']:+.4f}) "
            f"| align(proj_proc={fo['cos_proj_proc_med']:.4f}, proj_perm={fo['cos_proj_perm_med']:.4f}, pre_proc={fo['cos_pre_proc_med']:.4f}) | GELU_non_equiv={fo['gelu_non_equivariance_med']:.4f} | cost={fo['cost_model']} ================"
        )
        print("  PRIMARY ARM                |  n | te_raw  | S_norm [CI95]           | nll_d [NI95_up]     | brier_d  | 4way_d [NI95_lo] | auroc_d | rel_Sn | cat_ANY | rms_r | ms_tot")
        for arm in PRIMARY_ARMS:
            a = fo["primary_arms"][arm]
            rsn = a.get("donor_rel_S_norm", {}).get("median", 0.0)
            print(
                f"  {arm:26s} | {a['n']:2d} | {a['te_gain_raw']['median']:+.4f} | "
                f"{a['te_gain_norm']['median']:+.4f}[{a['te_gain_norm']['ci95_lower']:+.3f},{a['te_gain_norm']['ci95_upper']:+.3f}] | "
                f"{a['te_nll_delta']['median']:+.5f}[{a['ni_95_upper_nll']:+.5f}] | {a['te_brier_delta']['median']:+.5f} | "
                f"{a['te_4way_acc_delta']['median']:+.4f}[{a['ni_95_lower_4way']:+.4f}] | {a['te_auroc_delta']['median']:+.4f} | "
                f"{rsn:+6.3f} | {a['cat_ANY']:3d}/{a['n']:2d}  | {a['logit_rms_ratio']['median']:.3f} | {a['align_ms']['median']+a['compile_ms']['median']:6.1f}"
            )
        print("  --- SECONDARY DOSE-BOUNDED (ONE_X - HALF, TopNorm donor seed-" + str(fo["selected_1x_donor_seed"]) + ") ---")
        print("  DOSE ARM                   | a_med | te_raw  | S_norm  | nll_d [NI95_up]     | 4way_d [NI95_lo] | cat_raw | cat_Sn | cat_ANY | rms_r")
        for arm in DOSE_ARMS:
            a = fo["dose_arms"][arm]
            print(
                f"  {arm:26s} | {a['dose_alpha_med']:5.2f} | {a['te_gain_raw']['median']:+.4f} | {a['te_gain_norm']['median']:+.4f} | "
                f"{a['te_nll_delta']['median']:+.5f}[{a['ni_95_upper_nll']:+.5f}] | "
                f"{a['te_4way_acc_delta']['median']:+.4f}[{a['ni_95_lower_4way']:+.4f}] | "
                f"{a['cat_raw']:7d} | {a['cat_Sn']:6d} | {a['cat_ANY']:7d} | {a['logit_rms_ratio']['median']:.3f}"
            )


if __name__ == "__main__":
    main()
