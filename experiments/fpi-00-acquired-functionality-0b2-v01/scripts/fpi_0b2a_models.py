"""
FPI-00 Stage 0B.2A Frozen Checkpoint Loader, Horizon/Lag-Generalized Evaluators,
CI-01 / CI-02a / CI-02b / CI-09b Causal Forks, Declared Bayes Prior Solver,
and Gate 05 Developmental Geometry & Operand/Error Span Auditor.

Preserves all 34 Stage 0B.1 checkpoints untouched in read-only mode.
"""
from __future__ import annotations

import hashlib
import math
import sys
from collections import deque
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np
import torch

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_0B2_DIR = SCRIPT_DIR.parent
EXPERIMENTS_ROOT = EXP_0B2_DIR.parent
EXP_0A3T_SCRIPTS = EXPERIMENTS_ROOT / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"
EXP_0B1_DIR = EXPERIMENTS_ROOT / "fpi-00-plastic-interface-0b-v01"
EXP_0B1_SCRIPTS = EXP_0B1_DIR / "scripts"
CKPT_0B1_DIR = Path(r"D:\codex-runs\fpi-00-plastic-interface-0b-v01\checkpoints")

sys.path.insert(0, str(EXP_0A3T_SCRIPTS))
sys.path.insert(0, str(EXP_0B1_SCRIPTS))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import compute_world_state  # noqa: E402
from fpi_0a3t_baselines import (  # noqa: E402
    B2LatestAuthFeedback,
    B3DecayedEvidence,
    B8PublicBayesFilter,
    PublicHistorySolverDiag,
    StaticClassifierArm,
    B6OnlineReadoutArm,
    B7GRUNet,
    addr_to_idx,
)
from fpi_0b1_models import CTMBaseW64, PlasticCTMFastPW64  # noqa: E402
from fpi_0b1_full_models import B6bKeyDeltaSGD, R1AddressableFixedGRUW64, UnifiedCMMCtrlW64  # noqa: E402
from fpi_0b2a_env import A1_DECISION_TICKS, A1_STOCH_KERNEL, LABELS, RELATIONS  # noqa: E402


ARCHES_ALL: Tuple[str, ...] = (
    "R0_Plain_GRU",
    "R1_Addressable_Fixed_GRU",
    "CTM_Base_T1",
    "CTM_Base_T4",
    "CMM_MDisabled_T4",
    "CMM_Ctrl_T4",
    "CMM_MatchedFixedP_T4",
    "PlasticCTM_FastP_T4",
)
SEEDS_0B1: Tuple[int, int] = (20261204, 20261205)


def instantiate_frozen_0b1_model(arch: str, width: int, seed: int) -> torch.nn.Module:
    if arch == "StaticClassifier":
        arm = StaticClassifierArm(hidden_dim=width, seed=seed)
        return arm.model
    if arch == "R0_Plain_GRU":
        return B7GRUNet(hidden_dim=width, seed=seed).module
    if arch == "R1_Addressable_Fixed_GRU":
        return R1AddressableFixedGRUW64(width=width, seed=seed)
    if arch == "CTM_Base_T1":
        return CTMBaseW64(width=width, seed=seed)
    if arch == "CTM_Base_T4":
        return CTMBaseW64(width=width, seed=seed)
    if arch == "CMM_MDisabled_T4":
        return UnifiedCMMCtrlW64(width=width, T_within=4, use_M=False, use_fixed_P=False, seed=seed)
    if arch == "CMM_Ctrl_T4":
        return UnifiedCMMCtrlW64(width=width, T_within=4, use_M=True, use_fixed_P=False, seed=seed)
    if arch == "CMM_MatchedFixedP_T4":
        return UnifiedCMMCtrlW64(width=width, T_within=4, use_M=True, use_fixed_P=True, seed=seed)
    if arch == "PlasticCTM_FastP_T4":
        return PlasticCTMFastPW64(width=width, T_within=4, seed=seed)
    raise ValueError(f"Unknown arch: {arch}")


def model_state_sha256(model: torch.nn.Module) -> str:
    h = hashlib.sha256()
    for k in sorted(model.state_dict().keys()):
        h.update(k.encode("utf-8"))
        h.update(model.state_dict()[k].detach().cpu().contiguous().numpy().tobytes())
    return h.hexdigest()


def file_sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load_frozen_0b1_checkpoint(arch: str, width: int, seed: int) -> Tuple[torch.nn.Module, Path, str, str]:
    ckpt_path = CKPT_0B1_DIR / f"{arch}_W{width}_s{seed}.pt"
    assert ckpt_path.exists(), f"Missing Stage 0B.1 checkpoint: {ckpt_path}"
    fsha = file_sha256(ckpt_path)
    mod = instantiate_frozen_0b1_model(arch, width, seed)
    sd = torch.load(ckpt_path, map_location="cpu", weights_only=True)
    mod.load_state_dict(sd)
    mod.eval()
    for p in mod.parameters():
        p.requires_grad_(False)
    msha = model_state_sha256(mod)
    return mod, ckpt_path, fsha, msha


def eval_batched_varT(arch: str, mod: torch.nn.Module, batch: Dict[str, Any]) -> np.ndarray:
    """
    Horizon-agnostic batched evaluator calling frozen Stage 0B.1 weights unchanged
    over T in {64, 96} without modifying original Stage 0B.1 source files.
    """
    T = int(batch["T"])
    X_obs = batch["X_obs"]
    B = X_obs.shape[0]
    b_arange = torch.arange(B, dtype=torch.long)

    with torch.no_grad():
        if arch == "StaticClassifier":
            lg = mod(X_obs.reshape(-1, 32)).reshape(B, T, 3)
            return torch.softmax(lg, dim=-1).numpy()

        if arch == "R0_Plain_GRU":
            h = torch.zeros(B, mod.gru_obs.hidden_size, dtype=torch.float32)
            logits_hist = []
            for t in range(T):
                x_t = X_obs[:, t, :]
                h = mod.obs_step(x_t, h)
                logits_hist.append(mod.pred_logits(x_t, h))
                fb_m = batch["FB_due_mask"][:, t]
                if bool(fb_m.any()):
                    h_fb = mod.fb_step(batch["FB_due_vec"][:, t, :], h)
                    h = torch.where(fb_m.unsqueeze(-1), h_fb, h)
            return torch.softmax(torch.stack(logits_hist, dim=1), dim=-1).numpy()

        if arch == "R1_Addressable_Fixed_GRU":
            h_slots = torch.zeros(B, 8, mod.width, dtype=torch.float32)
            logits_hist = []
            for t in range(T):
                x_t = X_obs[:, t, :]
                o_mask = batch["O_mask"][:, t]
                o_idx = batch["O_idx"][:, t]
                q_idx = batch["Q_idx"][:, t]
                if bool(o_mask.any()):
                    h_o_old = h_slots[b_arange, o_idx]
                    h_o_new = mod.gru_obs(x_t, h_o_old)
                    idx_a = torch.nonzero(o_mask, as_tuple=False).squeeze(-1)
                    h_slots[idx_a, o_idx[idx_a]] = h_o_new[idx_a]
                h_q = h_slots[b_arange, q_idx]
                need_q_step = (~o_mask) | (o_idx != q_idx)
                if bool(need_q_step.any()):
                    h_q_upd = mod.gru_obs(x_t, h_q)
                    h_q_out = torch.where(need_q_step.unsqueeze(-1), h_q_upd, h_q)
                else:
                    h_q_out = h_q
                logits_hist.append(mod.head(torch.cat([h_q_out, x_t], dim=-1)))
                fb_m = batch["FB_due_mask"][:, t]
                if bool(fb_m.any()):
                    s_idx = batch["FB_src_key_idx"][:, t]
                    h_s_old = h_slots[b_arange, s_idx]
                    h_s_new = mod.gru_fb(batch["FB_due_vec"][:, t, :], h_s_old)
                    idx_fb = torch.nonzero(fb_m, as_tuple=False).squeeze(-1)
                    h_slots[idx_fb, s_idx[idx_fb]] = h_s_new[idx_fb]
            return torch.softmax(torch.stack(logits_hist, dim=1), dim=-1).numpy()

        if arch in ("CTM_Base_T1", "CTM_Base_T4"):
            tw = 1 if arch == "CTM_Base_T1" else 4
            h = torch.zeros(B, mod.width, dtype=torch.float32)
            logits_hist = []
            for t in range(T):
                lg, h = mod.forward_step(X_obs[:, t, :], h, T_within=tw)
                logits_hist.append(lg)
                fb_m = batch["FB_due_mask"][:, t]
                if bool(fb_m.any()):
                    h_fb = mod.feedback_step(batch["FB_due_vec"][:, t, :], h)
                    h = torch.where(fb_m.unsqueeze(-1), h_fb, h)
            return torch.softmax(torch.stack(logits_hist, dim=1), dim=-1).numpy()

        if arch in ("CMM_MDisabled_T4", "CMM_Ctrl_T4", "CMM_MatchedFixedP_T4"):
            h = torch.zeros(B, mod.width, dtype=torch.float32)
            M_payload = torch.zeros(B, 8, 8, dtype=torch.float32)
            M_meta = torch.full((B, 8, 4), -1.0, dtype=torch.float32)
            logits_hist = []
            for t in range(T):
                x_t = X_obs[:, t, :]
                q_idx = batch["Q_idx"][:, t]
                q_ctx = batch["Q_ctx"][:, t]
                o_idx = batch["O_idx"][:, t]
                o_mask = batch["O_mask"][:, t]
                if mod.use_M and bool(o_mask.any()):
                    obs_v = torch.tanh(mod.m_write_obs(torch.cat([h, x_t], dim=-1)))
                    idx_a = torch.nonzero(o_mask, as_tuple=False).squeeze(-1)
                    slots = o_idx[idx_a]
                    M_payload[idx_a, slots] = 0.5 * M_payload[idx_a, slots] + 0.5 * obs_v[idx_a]
                m_q = torch.zeros(B, 8, dtype=torch.float32) if not mod.use_M else M_payload[b_arange, q_idx]
                for _ in range(mod.T_within):
                    z_raw = torch.tanh(mod.proj_z(torch.cat([h, x_t, m_q], dim=-1)))
                    z_norm = torch.sqrt(torch.sum(z_raw * z_raw, dim=-1, keepdim=True) + 1e-12)
                    z_t = z_raw / torch.clamp(z_norm, min=0.25)
                    if mod.use_fixed_P and mod.fixed_P is not None:
                        u_p = torch.bmm(mod.fixed_P[q_ctx], z_t.unsqueeze(-1)).squeeze(-1)
                    else:
                        u_p = torch.zeros(B, 16, dtype=torch.float32)
                    h = mod.gru_obs(torch.cat([x_t, m_q, u_p], dim=-1), h)
                logits_hist.append(mod.out_head(torch.cat([h, x_t, m_q], dim=-1)))
                fb_m = batch["FB_due_mask"][:, t]
                if bool(fb_m.any()):
                    fb_vec = batch["FB_due_vec"][:, t, :]
                    if mod.use_M:
                        s_idx = batch["FB_src_key_idx"][:, t]
                        src_t = batch["FB_src_step"][:, t].float()
                        fb_v = torch.tanh(mod.m_write_fb(torch.cat([h, fb_vec], dim=-1)))
                        idx_fb = torch.nonzero(fb_m, as_tuple=False).squeeze(-1)
                        sl_fb = s_idx[idx_fb]
                        prev_t = M_meta[idx_fb, sl_fb, 0]
                        valid = src_t[idx_fb] > prev_t
                        if bool(valid.any()):
                            va = idx_fb[valid]
                            vs = sl_fb[valid]
                            M_payload[va, vs] = fb_v[va]
                            M_meta[va, vs, 0] = src_t[va]
                    h_fb = mod.gru_fb(fb_vec, h)
                    h = torch.where(fb_m.unsqueeze(-1), h_fb, h)
            return torch.softmax(torch.stack(logits_hist, dim=1), dim=-1).numpy()

        if arch == "PlasticCTM_FastP_T4":
            return eval_plastic_with_interventions(mod, batch)["probs"]

    raise ValueError(f"Unsupported arch: {arch}")


def compute_spectrum_metrics_per_block(P_mat: torch.Tensor) -> Dict[str, Any]:
    """
    Reconciled Stage 0B.2A Section 11.1 spectral metrics for a single [16, 16] matrix:
      - svals: 16 singular values
      - eff_rank_1: exp(H(sigma_i / sum sigma_j))
      - eff_rank_2: exp(H(sigma_i^2 / sum sigma_j^2))
      - top1_energy_frac: sigma_1^2 / sum sigma_j^2 (per-block, NaN-safe for zero matrix)
      - top3_energy_frac: sum_{i<3} sigma_i^2 / sum sigma_j^2
      - is_zero: True if Frobenius norm <= 1e-12
    """
    with torch.no_grad():
        s = torch.linalg.svdvals(P_mat.detach().float())
        s_pos = torch.clamp(s, min=0.0)
        tot1 = float(s_pos.sum().item())
        s_sq = s_pos * s_pos
        tot2 = float(s_sq.sum().item())
        if tot1 <= 1e-12 or tot2 <= 1e-24:
            return {
                "svals": [0.0] * 16,
                "eff_rank_1": 0.0,
                "eff_rank_2": 0.0,
                "top1_energy_frac": None,
                "top3_energy_frac": None,
                "frob": 0.0,
                "spec": 0.0,
                "is_zero": True,
            }
        p1 = s_pos / tot1
        m1 = p1 > 1e-12
        er1 = math.exp(-float((p1[m1] * torch.log(p1[m1])).sum().item()))

        p2 = s_sq / tot2
        m2 = p2 > 1e-12
        er2 = math.exp(-float((p2[m2] * torch.log(p2[m2])).sum().item()))

        return {
            "svals": [float(v) for v in s_pos.tolist()],
            "eff_rank_1": er1,
            "eff_rank_2": er2,
            "top1_energy_frac": float(s_sq[0].item() / tot2),
            "top3_energy_frac": float(s_sq[:3].sum().item() / tot2),
            "frob": float(math.sqrt(tot2)),
            "spec": float(s_pos[0].item()),
            "is_zero": False,
        }


def eval_plastic_with_interventions(
    mod: PlasticCTMFastPW64,
    batch: Dict[str, Any],
    *,
    eta_0: float = PlasticCTMFastPW64.ETA_0_DEFAULT,
    freeze_step_vec: Optional[np.ndarray] = None,        # Per-world freeze step (>= freeze_step -> frozen_P=True)
    ctx_mask_mode: str = "native",                        # native, freeze_ctx0, zero_ctx0, freeze_ctx1, zero_ctx1
    prot_local_ctx_vec: Optional[np.ndarray] = None,     # Per-world local id of generator ctx1 (0 or 1)
    collect_anatomy: bool = False,
    record_span_worlds: Optional[Sequence[int]] = None,
) -> Dict[str, Any]:
    """
    Execute PlasticCTM_FastP_T4 across horizon T with exact CI-01, CI-02a, CI-02b,
    CI-09b targeted context perturbation, and Gate 05 SVD + Z/E span anatomy.
    """
    T = int(batch["T"])
    X_obs = batch["X_obs"]
    B = X_obs.shape[0]
    w = mod.width

    h = torch.zeros(B, w, dtype=torch.float32)
    M_payload = torch.zeros(B, 8, 8, dtype=torch.float32)
    M_meta = torch.full((B, 8, 4), -1.0, dtype=torch.float32)
    P_blocks = torch.zeros(B, 2, 16, 16, dtype=torch.float32)

    z_hist: List[torch.Tensor] = []
    p_hist: List[torch.Tensor] = []
    logits_hist: List[torch.Tensor] = []

    if freeze_step_vec is not None:
        fr_t = torch.from_numpy(np.asarray(freeze_step_vec, dtype=np.int64))
    else:
        fr_t = None

    # Precompute target block local index to perturb in CI-09b
    if ctx_mask_mode != "native":
        assert prot_local_ctx_vec is not None
        prot_loc = torch.from_numpy(np.asarray(prot_local_ctx_vec, dtype=np.int64))
        mut_loc = 1 - prot_loc
        target_blk = mut_loc if ctx_mask_mode.endswith("ctx0") else prot_loc
    else:
        target_blk = None

    # Anatomy & Span accumulators
    anat = {
        "updates": 0,
        "skipped": 0,
        "clip_hits": 0,
        "zero_p_blocks_end": 0,
        "max_contraction_err": 0.0,
        "delta_p_norms": [],
        "p_norms": [],
        "cos_align": [],
        "eff_rank_1_end": [],
        "eff_rank_2_end": [],
        "top1_e_end": [],
        "top3_e_end": [],
        "spec_norm_end": [],
        "svals_end_sum": np.zeros(16, dtype=np.float64),
        "svals_end_n": 0,
    }
    prev_dP = torch.zeros(B, 2, 16, 16, dtype=torch.float32)
    has_prev = np.zeros((B, 2), dtype=np.bool_)

    span_traces: Dict[int, Dict[int, Dict[str, List[np.ndarray]]]] = {}
    if record_span_worlds:
        for wi in record_span_worlds:
            span_traces[int(wi)] = {0: {"Z": [], "E": []}, 1: {"Z": [], "E": []}}

    # Verify byte-identical frozen block preservation under CI-02 / freeze_ctx if requested
    freeze_snap_taken = np.zeros(B, dtype=np.bool_)
    freeze_snap_P = torch.zeros(B, 2, 16, 16, dtype=torch.float32)
    max_freeze_drift = 0.0

    with torch.no_grad():
        for t in range(T):
            x_t = X_obs[:, t, :]
            qi = batch["Q_idx"][:, t]
            qc = batch["Q_ctx"][:, t]
            oi = batch["O_idx"][:, t]
            om = batch["O_mask"][:, t]

            if ctx_mask_mode in ("zero_ctx0", "zero_ctx1") and target_blk is not None:
                P_blocks[torch.arange(B), target_blk] = 0.0

            if bool(om.any()):
                obs_v = mod.m_write_obs(torch.cat([h, x_t], dim=-1))
                M_payload, M_meta = mod.write_M_slot(M_payload, M_meta, oi, om, obs_v, is_fb=False)

            lg, h, zt, _, _ = mod.infer_step(x_t, qi, qc, h, M_payload, P_blocks)
            pr = torch.softmax(lg, dim=-1)
            logits_hist.append(lg)
            z_hist.append(zt)
            p_hist.append(pr)

            if fr_t is not None:
                just_froze = (fr_t == t).numpy()
                if just_froze.any():
                    freeze_snap_P[just_froze] = P_blocks[just_froze].clone()
                    freeze_snap_taken[just_froze] = True

            fb_m = batch["FB_due_mask"][:, t]
            if eta_0 != 0.0 and bool(fb_m.any()):
                si = batch["FB_src_key_idx"][:, t]
                ss = batch["FB_src_step"][:, t]
                sc = batch["FB_src_ctx"][:, t]
                sy = batch["FB_src_y"][:, t]
                fbv = batch["FB_due_vec"][:, t, :]

                fb_v = mod.m_write_fb(torch.cat([h, fbv], dim=-1))
                M_payload, M_meta = mod.write_M_slot(M_payload, M_meta, si, fb_m, fb_v, is_fb=True, src_tick=ss)
                h = torch.where(fb_m.unsqueeze(-1), mod.gru_fb(fbv, h), h)

                # Gather source-time z and p cleanly (B, 16), (B, 3)
                b_idx = torch.arange(B, dtype=torch.long)
                ss_clamped = torch.clamp(ss, min=0, max=t)
                z_all = torch.stack(z_hist, dim=1)   # [B, t+1, 16]
                p_all = torch.stack(p_hist, dim=1)   # [B, t+1, 3]
                z_src = z_all[b_idx, ss_clamped]
                p_src = p_all[b_idx, ss_clamped]
                oms = batch["ObsMatch"][b_idx, ss_clamped]

                eff_m = fb_m.clone()
                if fr_t is not None:
                    eff_m = eff_m & (t < fr_t)
                if ctx_mask_mode in ("freeze_ctx0", "zero_ctx0", "freeze_ctx1", "zero_ctx1") and target_blk is not None:
                    eff_m = eff_m & (sc != target_blk)

                if bool(eff_m.any()):
                    telem = {
                        "updates": 0, "skipped_small_or_nonfinite": 0, "clip_hits": 0,
                        "max_contraction_identity_err": 0.0, "z_norms": [], "e_norms": [],
                        "delta_P_norms": [], "P_norms_after": [],
                    } if collect_anatomy else None
                    P_next = mod.apply_P_delta_update(
                        P_blocks, sc, eff_m, z_src, p_src, sy, oms, eta_0=eta_0, telemetry_out=telem
                    )
                    if collect_anatomy and telem is not None:
                        anat["updates"] += telem["updates"]
                        anat["skipped"] += telem["skipped_small_or_nonfinite"]
                        anat["clip_hits"] += telem["clip_hits"]
                        anat["max_contraction_err"] = max(anat["max_contraction_err"], telem["max_contraction_identity_err"])
                        anat["delta_p_norms"].extend(telem["delta_P_norms"])
                        anat["p_norms"].extend(telem["P_norms_after"])
                        dP = P_next - P_blocks
                        for bi in torch.nonzero(eff_m, as_tuple=False).squeeze(-1).tolist():
                            ci = int(sc[bi])
                            cur = dP[bi, ci]
                            nc = float(torch.linalg.norm(cur).item())
                            if has_prev[bi, ci] and nc > 1e-8:
                                npv = float(torch.linalg.norm(prev_dP[bi, ci]).item())
                                if npv > 1e-8:
                                    anat["cos_align"].append(float((cur * prev_dP[bi, ci]).sum().item() / (nc * npv)))
                            prev_dP[bi, ci] = cur
                            has_prev[bi, ci] = True
                            if bi in span_traces:
                                z_vec = z_src[bi].numpy()
                                onehot = np.zeros(3, dtype=np.float32)
                                onehot[int(sy[bi])] = 1.0
                                derr = torch.from_numpy(onehot - p_src[bi].numpy()).unsqueeze(0)
                                eraw = 2.0 * torch.tanh(mod.w_e(derr))
                                enorm = torch.sqrt(torch.sum(eraw * eraw, dim=-1, keepdim=True) + 1e-12)
                                ep = (eraw / torch.clamp(enorm / mod.E_MAX, min=1.0)).squeeze(0).numpy()
                                span_traces[bi][ci]["Z"].append(z_vec.copy())
                                span_traces[bi][ci]["E"].append(ep.copy())
                    P_blocks = P_next

            elif bool(fb_m.any()):
                # Eta_0 == 0 (CI-01 ZeroP): STILL apply normal non-plastic M & h feedback updates!
                si = batch["FB_src_key_idx"][:, t]
                ss = batch["FB_src_step"][:, t]
                fbv = batch["FB_due_vec"][:, t, :]
                fb_v = mod.m_write_fb(torch.cat([h, fbv], dim=-1))
                M_payload, M_meta = mod.write_M_slot(M_payload, M_meta, si, fb_m, fb_v, is_fb=True, src_tick=ss)
                h = torch.where(fb_m.unsqueeze(-1), mod.gru_fb(fbv, h), h)

            if freeze_snap_taken.any():
                diff = float(torch.max(torch.abs(P_blocks[freeze_snap_taken] - freeze_snap_P[freeze_snap_taken])).item())
                max_freeze_drift = max(max_freeze_drift, diff)

        if collect_anatomy:
            for bi in range(B):
                for cb in (0, 1):
                    sm = compute_spectrum_metrics_per_block(P_blocks[bi, cb])
                    if sm["is_zero"]:
                        anat["zero_p_blocks_end"] += 1
                    else:
                        anat["eff_rank_1_end"].append(sm["eff_rank_1"])
                        anat["eff_rank_2_end"].append(sm["eff_rank_2"])
                        anat["top1_e_end"].append(sm["top1_energy_frac"])
                        anat["top3_e_end"].append(sm["top3_energy_frac"])
                        anat["spec_norm_end"].append(sm["spec"])
                        anat["svals_end_sum"] += np.asarray(sm["svals"], dtype=np.float64)
                        anat["svals_end_n"] += 1

    span_reports = []
    if record_span_worlds and collect_anatomy:
        for wi, tr in span_traces.items():
            for cb in (0, 1):
                Z_list = tr[cb]["Z"]
                E_list = tr[cb]["E"]
                P_blk = P_blocks[wi, cb].numpy().astype(np.float64)
                p_norm = float(np.linalg.norm(P_blk))
                if not Z_list or p_norm <= 1e-12:
                    span_reports.append({
                        "world_idx": wi, "blk": cb, "n_updates": len(Z_list),
                        "rank_Z": 0, "rank_E": 0, "rank_P": 0, "bound_holds": True,
                        "out_col_span_rel": 0.0, "out_row_span_rel": 0.0,
                    })
                    continue
                Z_mat = np.stack(Z_list, axis=0).astype(np.float64)  # [k, 16]
                E_mat = np.stack(E_list, axis=0).astype(np.float64)  # [k, 16]
                sv_z = np.linalg.svd(Z_mat, compute_uv=False)
                sv_e = np.linalg.svd(E_mat, compute_uv=False)
                sv_p = np.linalg.svd(P_blk, compute_uv=False)
                rZ = int(np.sum(sv_z > 1e-5))
                rE = int(np.sum(sv_e > 1e-5))
                rP = int(np.sum(sv_p > 1e-5))
                # Orthonormal bases for span(E) (columns of P) and span(Z) (rows of P)
                U_e, s_e, _ = np.linalg.svd(E_mat.T, full_matrices=False)
                r_e_b = int(np.sum(s_e > 1e-8))
                Be = U_e[:, :r_e_b]
                U_z, s_z, _ = np.linalg.svd(Z_mat.T, full_matrices=False)
                r_z_b = int(np.sum(s_z > 1e-8))
                Bz = U_z[:, :r_z_b]

                res_col = P_blk - Be @ (Be.T @ P_blk)
                res_row = P_blk - (P_blk @ Bz) @ Bz.T
                span_reports.append({
                    "world_idx": wi, "blk": cb, "n_updates": len(Z_list),
                    "rank_Z": rZ, "rank_E": rE, "rank_P": rP,
                    "bound_holds": bool(rP <= min(rE, rZ)),
                    "out_col_span_rel": float(np.linalg.norm(res_col) / p_norm),
                    "out_row_span_rel": float(np.linalg.norm(res_row) / p_norm),
                    "svals_Z_top5": [round(float(x), 5) for x in sv_z[:5]],
                    "svals_E_top5": [round(float(x), 5) for x in sv_e[:5]],
                    "svals_P_top5": [round(float(x), 5) for x in sv_p[:5]],
                })

    return {
        "probs": torch.softmax(torch.stack(logits_hist, dim=1), dim=-1).numpy(),
        "P_end": P_blocks.numpy(),
        "max_freeze_drift": max_freeze_drift,
        "anatomy": anat if collect_anatomy else None,
        "span_reports": span_reports,
    }


class PublicHistorySolver0B2APrior:
    """
    Declared 0B.2A Bayes HMM solver over exact (track, lrot, ctx_off, ent_off, phase in 0..2)
    using ONLY declared axis prior transitions + correspondence reliability + delayed feedback rewind.
    Never inspects world_seed, family, or target_index.
    """

    def __init__(self, axis: str = "A0_LEX_ONLY", condition: str = "", obs_trust: float = 0.90) -> None:
        self.name = "PublicHistorySolver_0B2A_Prior"
        self.axis = axis
        self.condition = condition
        self.obs_trust = float(obs_trust)
        # 24 static hypotheses: track(2) * lrot(3) * ctx_off(2) * ent_off(2)
        self.static_table = np.zeros((24, 3, 8), dtype=np.int64)
        idx = 0
        for trk_i, trk in enumerate(("GLOBAL_RULE", "CONTEXT_BOUND")):
            for lrot in range(3):
                for co in range(2):
                    for eo in range(2):
                        for ph in range(3):
                            ws = compute_world_state(trk, ph, lrot)
                            for loc_k in range(8):
                                lc = (loc_k % 4) // 2
                                le = loc_k % 2
                                lr = loc_k // 4
                                gc = (lc - co) % 2
                                ge = (le - eo) % 2
                                gk = lr * 4 + gc * 2 + ge
                                self.static_table[idx, ph, loc_k] = ws[gk]
                        idx += 1

        # Transition matrix K_ph[3,3] per step category
        self._k_stoch = np.array(A1_STOCH_KERNEL, dtype=np.float64)
        self._k_drift = np.array([[0.94, 0.04, 0.02], [0.03, 0.94, 0.03], [0.03, 0.03, 0.94]], dtype=np.float64)
        self._k_sw3 = np.array([[0.93, 0.035, 0.035], [0.035, 0.93, 0.035], [0.035, 0.035, 0.93]], dtype=np.float64)
        self.reset()

    def reset(self) -> None:
        self.tick = 0
        self.handle_ledger: Dict[str, Tuple[int, Tuple[int, int, int]]] = {}
        self.history: List[Dict[str, Any]] = []
        # Belief [24, 3] starts purely at phase 0 across uniform 24 static configs
        self.belief = np.zeros((24, 3), dtype=np.float64)
        self.belief[:, 0] = 1.0 / 24.0
        self.snapshots: deque = deque(maxlen=24)

    def _step_transition(self, bel: np.ndarray, t0_idx: int) -> np.ndarray:
        if self.axis == "A1_GRAPH_STRUCT" and self.condition == "A1_1_STOCH_3STATE":
            if t0_idx in A1_DECISION_TICKS:
                return bel @ self._k_stoch
            return bel
        if self.axis == "A1_GRAPH_STRUCT" and self.condition == "A1_2_IRREGULAR_3SWITCH":
            if 10 <= t0_idx <= 50:
                return bel @ self._k_sw3
            return bel
        return bel @ self._k_drift

    def _apply_rec(self, bel: np.ndarray, t0_idx: int, rec: Dict[str, Any]) -> np.ndarray:
        b = self._step_transition(bel, t0_idx)
        if rec["obs_addr"] is not None and rec["obs_val"] is not None:
            ok = addr_to_idx(rec["obs_addr"])
            ov = rec["obs_val"]
            pred_mat = self.static_table[:, :, ok]  # [24, 3]
            trust = 0.72 if (self.axis == "A1_GRAPH_STRUCT" and self.condition == "A1_3_CTX_COUPLED_DIST") else self.obs_trust
            like = np.where(pred_mat == ov, trust, 0.5 * (1.0 - trust))
            b = b * like
            s = b.sum()
            if s > 1e-18:
                b /= s
        if rec["fb_addr"] is not None and rec["fb_val"] is not None:
            fk = addr_to_idx(rec["fb_addr"])
            fv = rec["fb_val"]
            pred_mat = self.static_table[:, :, fk]
            like = np.where(pred_mat == fv, 1.0 - 1e-6, 1e-6)
            b = b * like
            s = b.sum()
            if s > 1e-18:
                b /= s
        return b

    def observe(self, ev) -> None:
        t0 = self.tick
        self.tick += 1
        self.handle_ledger[ev.event_handle] = (self.tick, ev.queried_address)
        self.snapshots.append((self.tick, self.belief.copy()))
        rec = {
            "t0": t0,
            "obs_addr": ev.observed_address if (ev.observed_presence and ev.observed_is_eligible) else None,
            "obs_val": ev.observed_value_idx if (ev.observed_presence and ev.observed_is_eligible) else None,
            "fb_addr": None,
            "fb_val": None,
        }
        self.history.append(rec)
        self.belief = self._apply_rec(self.belief, t0, rec)

    def predict(self, ev) -> List[float]:
        qk = addr_to_idx(ev.queried_address)
        pred = np.zeros(3, dtype=np.float64)
        ans = self.static_table[:, :, qk]  # [24, 3]
        for c in range(3):
            pred[c] = float(np.sum(self.belief[ans == c]))
        s = float(pred.sum())
        if s <= 1e-12:
            return [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]
        pred /= s
        return pred.tolist()

    def on_feedback(self, items) -> None:
        earliest = None
        for it in items:
            src_tick, exp_k = self.handle_ledger.pop(it.source_handle)
            assert it.source_key == exp_k
            self.history[src_tick - 1]["fb_addr"] = it.source_key
            self.history[src_tick - 1]["fb_val"] = int(it.true_value)
            if earliest is None or src_tick < earliest:
                earliest = src_tick
        if earliest is None:
            return
        anchor = None
        for st, sb in self.snapshots:
            if st <= earliest:
                anchor = (st, sb)
        if anchor is None:
            b = np.zeros((24, 3), dtype=np.float64)
            b[:, 0] = 1.0 / 24.0
            start_t = 1
        else:
            start_t, sb = anchor
            b = sb.copy()
        kept = [sn for sn in self.snapshots if sn[0] < start_t]
        self.snapshots.clear()
        self.snapshots.extend(kept)
        for ti in range(start_t, self.tick + 1):
            self.snapshots.append((ti, b.copy()))
            rec = self.history[ti - 1]
            b = self._apply_rec(b, rec["t0"], rec)
        self.belief = b
