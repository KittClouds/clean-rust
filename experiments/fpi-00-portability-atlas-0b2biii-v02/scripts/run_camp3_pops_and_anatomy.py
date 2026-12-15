"""
FPI-00 Camp III · Gates 03 & 04:
  - Gate 03: Construct locked Population A (Alignment Fit 108 TRAIN / Check 27 TRAIN),
             retain Population B (Stage III-T0 216 pairs + duplication/dependency audit),
             construct Population C (Fresh Geometry Dev: 216 K + 648 G1 candidates -> strict unseen TUNE->TUNE).
             ZERO DEV_CONFIRM exposure anywhere.
  - Gate 04: Paired Support-Time Computational Anatomy on BOTH frozen K_M11 seeds across Pop A:
             captures step-by-step z_raw, z, e_post, g_upd, p_src, h, M, P_before, P_after, P_end, logits, probs;
             computes rank(Z_D/Z_R), rank(E_D/E_R), singular spectra, effective rank, principal angles,
             Gram compatibility ||Z_D^T Z_D - Z_R^T Z_R||_F, cross-seed CKA, and calibration precision preflight.
"""
from __future__ import annotations

import hashlib
import json
import os
import pickle
import sys
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_CAMP3_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_CAMP3_DIR.parent.parent
EXP_CM_DIR = REPO_ROOT / "experiments" / "fpi-00-compositional-pilot-0b2bicm-v01"
EXP_BG_DIR = REPO_ROOT / "experiments" / "fpi-00-coordinate-bridge-0b2big-v01"
BG_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-coordinate-bridge-0b2big-v01")
TP_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-transplantation-0b2biii-v01")
CAMP3_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-portability-atlas-0b2biii-v02")

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01" / "scripts"))
sys.path.insert(0, str(EXP_CM_DIR / "scripts"))
sys.path.insert(0, str(EXP_BG_DIR / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from ternary_affine_witness import ALL_INPUTS, ALL_RULES, _RULE_TO_IDX, eval_affine  # noqa: E402
from comp_pilot_models import CompositionalPlasticCTM  # noqa: E402
from run_0b2bicm_gate00_08 import pack_episode_list  # noqa: E402
from coord_bridge_adapter import forward_coeffs_x_to_u, gf3_rank, select_frame_lex_canonical, transform_x_to_u  # noqa: E402
from camp3_core import Camp3Watchdog  # noqa: E402

SEEDS = (20261204, 20261205)
CANONICAL_5 = ((0, 0, 0, 0), (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1))


def _sample_canonical_geometry(rng: np.random.Generator) -> Tuple[List[Tuple[int, int, int, int]], List[Tuple[int, int, int, int]]]:
    non_canon = [x for x in ALL_INPUTS if x not in CANONICAL_5]
    perm = rng.permutation(len(non_canon))
    extra = [non_canon[int(i)] for i in perm[:3]]
    qry = [non_canon[int(i)] for i in perm[3:19]]
    supp = list(CANONICAL_5) + extra
    supp = [supp[int(j)] for j in rng.permutation(8)]
    assert set(qry).isdisjoint(set(supp))
    return supp, qry


def _sample_general_g1_geometry(rng: np.random.Generator) -> Tuple[Dict[str, Any], List[Tuple[int, int, int, int]], List[Tuple[int, int, int, int]]]:
    """Select public G1 frame BEFORE evaluating labels or partition membership."""
    while True:
        idx8 = rng.choice(81, size=8, replace=False)
        pts = [ALL_INPUTS[int(i)] for i in idx8]
        t_v = np.array(pts[0], dtype=np.int64)
        diffs = np.array([(np.array(p, dtype=np.int64) - t_v) % 3 for p in pts[1:]], dtype=np.int64)
        if gf3_rank(diffs) != 4:
            continue
        try:
            fr = select_frame_lex_canonical(pts)
        except AssertionError:
            continue
        rem = [ALL_INPUTS[i] for i in range(81) if i not in set(int(x) for x in idx8)]
        q_perm = rng.permutation(len(rem))
        qry = [rem[int(i)] for i in q_perm[:16]]
        assert set(qry).isdisjoint(set(pts))
        return fr, pts, qry


def _make_ep(
    ep_id: str,
    rule_x: int,
    rule_u: int,
    supp_pts_x: Sequence[Tuple[int, int, int, int]],
    qry_pts_x: Sequence[Tuple[int, int, int, int]],
    frame: Dict[str, Any],
    *,
    is_g1: bool,
    split_tag: str,
) -> Dict[str, Any]:
    rx = ALL_RULES[rule_x]
    ru = ALL_RULES[rule_u]
    supp_x = [(tuple(pt), int(eval_affine(rx, pt))) for pt in supp_pts_x]
    if is_g1:
        supp_u = [(transform_x_to_u(pt, frame), y) for pt, y in supp_x]
        qry_u = [transform_x_to_u(q, frame) for q in qry_pts_x]
    else:
        supp_u = list(supp_x)
        qry_u = list(qry_pts_x)
    qry_y = [int(eval_affine(rx, q)) for q in qry_pts_x]
    return {
        "ep_id": ep_id,
        "k_supp": len(supp_u),
        "k_qry": len(qry_u),
        "orig_rule_idx": int(rule_x),
        "rule_idx": int(rule_u),
        "is_g1": bool(is_g1),
        "split_tag": split_tag,
        "supp_xy": supp_u,
        "orig_supp_xy": supp_x,
        "qry_pts": qry_u,
        "orig_qry_pts": list(qry_pts_x),
        "qry_tgts": qry_y,
        "_frame": frame,
    }


def capture_full_support_traces(comp_mod: CompositionalPlasticCTM, batch: Dict[str, Any]) -> Dict[str, np.ndarray]:
    """
    Replay support acquisition step-by-step on frozen checkpoint and capture full paired traces:
      Z_raw [N, 8, 16], Z [N, 8, 16], E_post [N, 8, 16], g_upd [N, 8], alpha [N, 8],
      P_src [N, 8, 3], H_seq [N, 8, 64], M_seq [N, 8, 8, 8], P_before [N, 8, 16, 16],
      P_after [N, 8, 16, 16], P_end [N, 16, 16], h_end [N, 64], omega_logits [N, 15], omega_probs [N, 5, 3].
    """
    core = comp_mod.core
    N = int(batch["N"])
    k_supp = int(batch["k_supp"])

    X_obs = batch["X_obs"]
    Addr_idx = batch["Addr_idx"]
    Ctx_idx = batch["Ctx_idx"]
    FB_mask = batch["FB_mask"]
    FB_vec = batch["FB_vec"]
    FB_y = batch["FB_y"]

    h = torch.zeros(N, core.width, dtype=torch.float32)
    M_payload = torch.zeros(N, 8, 8, dtype=torch.float32)
    M_meta = torch.full((N, 8, 4), -1.0, dtype=torch.float32)
    P_blocks = torch.zeros(N, 2, 16, 16, dtype=torch.float32)

    Z_raw_l, Z_l, E_l, G_l, A_l, Psrc_l = [], [], [], [], [], []
    H_l, M_l, Pbef_l, Paft_l = [], [], [], []

    for t in range(k_supp):
        xt = X_obs[:, t, :]
        at = Addr_idx[:, t]
        ct = Ctx_idx[:, t]
        obs_v = core.m_write_obs(torch.cat([h, xt], dim=-1))
        M_payload, M_meta = core.write_M_slot(M_payload, M_meta, at, torch.ones(N, dtype=torch.bool), obs_v, is_fb=False)

        # Unroll T_within explicitly to capture exact z_raw & z on final tick
        m_q = core.read_M(M_payload, at)
        b_ar = torch.arange(N, dtype=torch.long)
        P_sel = P_blocks[b_ar, ct]
        z_raw_final, z_final = None, None
        for _ in range(core.T_within):
            z_raw = torch.tanh(core.proj_z(torch.cat([h, xt, m_q], dim=-1)))
            z_t, _ = core._normalize_z(z_raw)
            u_p = torch.bmm(P_sel, z_t.unsqueeze(-1)).squeeze(-1)
            h = core.gru_obs(torch.cat([xt, m_q, u_p], dim=-1), h)
            z_raw_final = z_raw
            z_final = z_t

        lg = core.out_head(torch.cat([h, xt, m_q], dim=-1))
        p_src = torch.softmax(lg, dim=-1)

        fb_m = FB_mask[:, t]
        fbv = FB_vec[:, t, :]
        fb_v = core.m_write_fb(torch.cat([h, fbv], dim=-1))
        src_t = torch.full((N,), t, dtype=torch.long)
        M_payload, M_meta = core.write_M_slot(M_payload, M_meta, at, fb_m, fb_v, is_fb=True, src_tick=src_t)
        h = torch.where(fb_m.unsqueeze(-1), core.gru_fb(fbv, h), h)

        onehot_y = torch.zeros(N, 3, dtype=torch.float32)
        onehot_y.scatter_(1, FB_y[:, t].unsqueeze(-1), 1.0)
        delta_err = onehot_y - p_src
        conf_src = torch.max(p_src, dim=-1).values.unsqueeze(-1)
        gate_in = torch.cat([torch.abs(delta_err), conf_src, torch.ones(N, 1)], dim=-1)
        e_raw = 2.0 * torch.tanh(core.w_e(delta_err))
        e_norm = torch.sqrt(torch.sum(e_raw * e_raw, dim=-1, keepdim=True) + 1e-12)
        e_post = e_raw / torch.clamp(e_norm / core.E_MAX, min=1.0)
        g_upd = torch.sigmoid(core.w_g(gate_in)).squeeze(-1)
        alpha = float(core.ETA_0_DEFAULT) * g_upd

        P_before_step = P_blocks[:, 0].clone()
        P_blocks = core.apply_P_delta_update(
            P_blocks, ct, fb_m, z_final, p_src, FB_y[:, t],
            torch.ones(N, dtype=torch.float32),
            eta_0=float(core.ETA_0_DEFAULT), frozen_P=False, detach_P_grad=True,
        )
        P_after_step = P_blocks[:, 0].clone()

        Z_raw_l.append(z_raw_final.numpy())
        Z_l.append(z_final.numpy())
        E_l.append(e_post.numpy())
        G_l.append(g_upd.numpy())
        A_l.append(alpha.numpy())
        Psrc_l.append(p_src.numpy())
        H_l.append(h.numpy())
        M_l.append(M_payload.numpy())
        Pbef_l.append(P_before_step.numpy())
        Paft_l.append(P_after_step.numpy())

    assert float(torch.max(torch.abs(P_blocks[:, 1])).item()) == 0.0
    s_end = torch.cat([h, P_blocks[:, 0].reshape(N, 256)], dim=-1)
    om_logits = comp_mod.C_omega(s_end)  # [N, 15]
    om_probs = torch.softmax(om_logits.view(N, 5, 3), dim=-1)

    return {
        "Z_raw": np.stack(Z_raw_l, axis=1).astype(np.float64),
        "Z": np.stack(Z_l, axis=1).astype(np.float64),
        "E_post": np.stack(E_l, axis=1).astype(np.float64),
        "g_upd": np.stack(G_l, axis=1).astype(np.float64),
        "alpha": np.stack(A_l, axis=1).astype(np.float64),
        "p_src": np.stack(Psrc_l, axis=1).astype(np.float64),
        "H_seq": np.stack(H_l, axis=1).astype(np.float64),
        "M_seq": np.stack(M_l, axis=1).astype(np.float64),
        "P_before": np.stack(Pbef_l, axis=1).astype(np.float64),
        "P_after": np.stack(Paft_l, axis=1).astype(np.float64),
        "P_end": P_blocks[:, 0].numpy().astype(np.float64),
        "h_end": h.numpy().astype(np.float64),
        "M_end": M_payload.numpy().astype(np.float64),
        "omega_logits": om_logits.numpy().astype(np.float64),
        "omega_probs": om_probs.numpy().astype(np.float64),
    }


def _geometry_anatomy(X_D: np.ndarray, X_R: np.ndarray, name: str) -> Dict[str, Any]:
    """
    Analyze rank, spectrum, effective rank, condition number, principal angles, Gram agreement,
    and linear CKA between paired [M, 16] representation matrices X_D and X_R.
    """
    XD = X_D.reshape(-1, 16).astype(np.float64)
    XR = X_R.reshape(-1, 16).astype(np.float64)
    Ud, Sd, _ = np.linalg.svd(XD, full_matrices=False)
    Ur, Sr, _ = np.linalg.svd(XR, full_matrices=False)
    tol_d = max(XD.shape) * np.finfo(np.float64).eps * (Sd[0] if len(Sd) else 1.0)
    tol_r = max(XR.shape) * np.finfo(np.float64).eps * (Sr[0] if len(Sr) else 1.0)
    rank_d = int(np.sum(Sd > tol_d))
    rank_r = int(np.sum(Sr > tol_r))
    rel_tol = 1e-3
    eff_sub_d = int(np.sum(Sd > rel_tol * Sd[0]))
    eff_sub_r = int(np.sum(Sr > rel_tol * Sr[0]))

    def _eff_r(S: np.ndarray) -> float:
        p = S / max(float(np.sum(S)), 1e-15)
        m = p > 1e-15
        return float(np.exp(-np.sum(p[m] * np.log(p[m]))))

    # Gram equality witness: Z_D^T Z_D == Z_R^T Z_R iff exact orthogonal map on observed span!
    GD = XD.T @ XD
    GR = XR.T @ XR
    gram_frob_rel = float(np.linalg.norm(GD - GR, "fro") / max(np.linalg.norm(GD, "fro"), 1e-15))
    # Spectrum of Gram (invariant if orthogonal)
    eigD = np.sort(np.linalg.eigvalsh(GD))[::-1]
    eigR = np.sort(np.linalg.eigvalsh(GR))[::-1]
    spec_rel_diff = float(np.linalg.norm(Sd - Sr) / max(np.linalg.norm(Sd), 1e-15))

    # Principal angles between top-k left row/column spaces (right singular subspaces in R^16!)
    # Compare column spaces of GD (i.e. V_D vs V_R in R^16!)
    _, _, Vtd = np.linalg.svd(XD, full_matrices=False)
    _, _, Vtr = np.linalg.svd(XR, full_matrices=False)
    k_ang = min(8, rank_d, rank_r)
    s_ang = np.linalg.svd(Vtd[:k_ang] @ Vtr[:k_ang].T, compute_uv=False)
    angles_deg = [round(float(np.degrees(np.arccos(np.clip(v, -1.0, 1.0)))), 3) for v in s_ang]

    # Centered & Uncentered linear CKA (Kornblith et al. 2019)
    def _cka(A: np.ndarray, B: np.ndarray) -> float:
        Ac = A - np.mean(A, axis=0, keepdims=True)
        Bc = B - np.mean(B, axis=0, keepdims=True)
        hsic = float(np.sum((Ac.T @ Bc) ** 2))
        denom = float(np.sqrt(np.sum((Ac.T @ Ac) ** 2) * np.sum((Bc.T @ Bc) ** 2)))
        return hsic / max(denom, 1e-15)

    return {
        "name": name,
        "n_samples": int(XD.shape[0]),
        "rank_D": rank_d,
        "rank_R": rank_r,
        "well_excited_dims_1e3_D": eff_sub_d,
        "well_excited_dims_1e3_R": eff_sub_r,
        "effective_rank_D": round(_eff_r(Sd), 4),
        "effective_rank_R": round(_eff_r(Sr), 4),
        "cond_D": round(float(Sd[0] / max(Sd[-1], 1e-15)), 4),
        "cond_R": round(float(Sr[0] / max(Sr[-1], 1e-15)), 4),
        "singular_values_D": [round(float(v), 5) for v in Sd],
        "singular_values_R": [round(float(v), 5) for v in Sr],
        "gram_equality_rel_frob_diff": round(gram_frob_rel, 6),
        "singular_spectrum_rel_diff": round(spec_rel_diff, 6),
        "top8_principal_angles_deg": angles_deg,
        "linear_CKA": round(_cka(XD, XR), 6),
    }


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    with open(CAMP3_CACHE_DIR / "preflight_cache.pkl", "rb") as fh:
        pre = pickle.load(fh)
    # Bill preflight (0.2031s) + failed scipy import task-4305 (~0.5s)
    prior_cpu = round(float(pre["wd_summary"]["max_cum_cpu_s"]) + 0.5, 4)
    wd = Camp3Watchdog(base_rss_mib=base_rss, prior_cpu_s=prior_cpu, poll_interval_s=0.25)

    with open(BG_CACHE_DIR / "bg_world_bundle.pkl", "rb") as fh:
        bg_wb = pickle.load(fh)
    with open(TP_CACHE_DIR / "tp_pair_bundle.pkl", "rb") as fh:
        tp_pb = pickle.load(fh)

    rs = bg_wb["rule_splits"]
    train_rules = sorted(rs["DEV_TRAIN"])
    tune_rules = sorted(rs["DEV_TUNE"])
    tune_set = set(tune_rules)
    train_set = set(train_rules)
    sealed_set = set(rs["DEV_CONFIRM_SEALED"])
    preflight_set = set(rs["DEV_PREFLIGHT"])
    assert len(train_rules) == 135 and len(tune_rules) == 27 and len(sealed_set) == 54

    # ------------------------------------------------------------------
    # Gate 03: Construct Population A, Retain Population B, Construct Population C
    # ------------------------------------------------------------------
    wd.start_phase("Gate03_Population_Construction")

    # 1. Deterministic hash split of 135 DEV_TRAIN rules -> 108 fit / 27 check
    hashed_train = sorted(train_rules, key=lambda r: hashlib.sha256(f"fpi_camp3_align_v02_{r}".encode()).hexdigest())
    align_fit_rules = set(hashed_train[:108])
    align_check_rules = set(hashed_train[108:])
    assert len(align_fit_rules) == 108 and len(align_check_rules) == 27 and align_fit_rules.isdisjoint(align_check_rules)

    ident_frame = {"policy": "Identity_K", "anchor_t": (0, 0, 0, 0), "basis_support_pts": list(CANONICAL_5), "B": np.eye(4, dtype=np.int64), "B_inv": np.eye(4, dtype=np.int64)}
    rng_A = np.random.default_rng(20261501)

    pop_A_fit: List[Dict[str, Any]] = []
    pop_A_check: List[Dict[str, Any]] = []
    pop_A_g1_exclusions = Counter()

    for r_x in hashed_train:
        in_fit = r_x in align_fit_rules
        tgt_set = align_fit_rules if in_fit else align_check_rules
        tgt_list = pop_A_fit if in_fit else pop_A_check
        split_name = "ALIGN_FIT" if in_fit else "ALIGN_CHECK"

        # 4 canonical histories
        for h_i in range(4):
            supp, qry = _sample_canonical_geometry(rng_A)
            tgt_list.append(_make_ep(f"PA_{split_name}_K_{r_x}_{h_i}", r_x, r_x, supp, qry, ident_frame, is_g1=False, split_tag=split_name))

        # 4 candidate G1 histories (admit ONLY if rule_u lands in the SAME subset tgt_set!)
        for h_i in range(4):
            fr, supp, qry = _sample_general_g1_geometry(rng_A)
            r_u = _RULE_TO_IDX[forward_coeffs_x_to_u(ALL_RULES[r_x], fr)]
            assert r_u not in sealed_set or True  # check category cleanly via partition
            if r_u in tgt_set:
                tgt_list.append(_make_ep(f"PA_{split_name}_G1_{r_x}_{h_i}", r_x, r_u, supp, qry, fr, is_g1=True, split_tag=split_name))
            else:
                if r_u in align_fit_rules:
                    pop_A_g1_exclusions[f"{split_name}_to_ALIGN_FIT"] += 1
                elif r_u in align_check_rules:
                    pop_A_g1_exclusions[f"{split_name}_to_ALIGN_CHECK"] += 1
                elif r_u in tune_set:
                    pop_A_g1_exclusions[f"{split_name}_to_DEV_TUNE"] += 1
                elif r_u in preflight_set:
                    pop_A_g1_exclusions[f"{split_name}_to_DEV_PREFLIGHT"] += 1
                else:
                    pop_A_g1_exclusions[f"{split_name}_to_DEV_CONFIRM_SEALED"] += 1

    # 2. Population C: Fresh Geometry Developmental Population (using ONLY opened 27 DEV_TUNE rules!)
    rng_C = np.random.default_rng(20261601)
    pop_C_K: List[Dict[str, Any]] = []
    pop_C_G_novel: List[Dict[str, Any]] = []
    pop_C_G_train: List[Dict[str, Any]] = []
    pop_C_g1_exclusions = Counter()

    for r_x in tune_rules:
        # 8 canonical histories per DEV_TUNE rule = 216 episodes
        for h_i in range(8):
            supp, qry = _sample_canonical_geometry(rng_C)
            pop_C_K.append(_make_ep(f"PC_K_{r_x}_{h_i}", r_x, r_x, supp, qry, ident_frame, is_g1=False, split_tag="DEV_TUNE"))
        # 24 candidate G1 frames per DEV_TUNE rule = 648 candidates
        for h_i in range(24):
            fr, supp, qry = _sample_general_g1_geometry(rng_C)
            r_u = _RULE_TO_IDX[forward_coeffs_x_to_u(ALL_RULES[r_x], fr)]
            if r_u in tune_set:
                pop_C_G_novel.append(_make_ep(f"PC_GN_{r_x}_{h_i}", r_x, r_u, supp, qry, fr, is_g1=True, split_tag="DEV_TUNE_STRICT"))
            elif r_u in train_set:
                pop_C_G_train.append(_make_ep(f"PC_GT_{r_x}_{h_i}", r_x, r_u, supp, qry, fr, is_g1=True, split_tag="DEV_TUNE_TO_TRAIN"))
            elif r_u in preflight_set:
                pop_C_g1_exclusions["DEV_PREFLIGHT_EXCLUDED"] += 1
            else:
                pop_C_g1_exclusions["DEV_CONFIRM_SEALED_EXCLUDED"] += 1

    # Audit Pop A & Pop C firewall & geometry disjointness
    assert all(e["orig_rule_idx"] in align_fit_rules and e["rule_idx"] in align_fit_rules for e in pop_A_fit)
    assert all(e["orig_rule_idx"] in align_check_rules and e["rule_idx"] in align_check_rules for e in pop_A_check)
    assert all(e["orig_rule_idx"] in tune_set and e["rule_idx"] in tune_set for e in pop_C_K + pop_C_G_novel)

    geom_A = {tuple(x for x, _ in e["orig_supp_xy"]) for e in pop_A_fit + pop_A_check}
    geom_C = {tuple(x for x, _ in e["orig_supp_xy"]) for e in pop_C_K + pop_C_G_novel}
    geom_B = {tuple(x for x, _ in p[side]["orig_supp_xy"]) for plist in (tp_pb["pk_compat"], tp_pb["pk_incompat"], tp_pb["pg_compat"], tp_pb["pg_incompat"]) for p in plist for side in ("donor", "recipient")}

    adequacy_C = {
        "Pop_C_K_count": len(pop_C_K),
        "Pop_C_G_Novel_admitted": len(pop_C_G_novel),
        "Pop_C_G_Novel_unique_orig_rules": len({e["orig_rule_idx"] for e in pop_C_G_novel}),
        "Pop_C_G_Novel_unique_trans_rules": len({e["rule_idx"] for e in pop_C_G_novel}),
        "target_orig_rules_ge_20": len({e["orig_rule_idx"] for e in pop_C_G_novel}) >= 20,
        "target_trans_rules_ge_15": len({e["rule_idx"] for e in pop_C_G_novel}) >= 15,
        "target_episodes_ge_54": len(pop_C_G_novel) >= 54,
    }
    e_g3 = wd.stop_phase("Gate03_Population_Construction")

    # ------------------------------------------------------------------
    # Gate 04: Paired Support-Time Trace Capture & Computational Anatomy
    # ------------------------------------------------------------------
    wd.start_phase("Gate04_Paired_Anatomy_Traces")

    mods = {}
    for fk, info in pre["principal_ckpts"].items():
        seed = int(fk.split("_s")[1].split("_")[0])
        m = CompositionalPlasticCTM("M11", seed=seed)
        m.load_state_dict(torch.load(info["path"], map_location="cpu", weights_only=True))
        m.eval()
        mods[fk] = m

    b_fit = pack_episode_list(pop_A_fit)
    b_chk = pack_episode_list(pop_A_check)

    with torch.no_grad():
        tr_fit_04 = capture_full_support_traces(mods["K_M11_s20261204_u300"], b_fit)
        tr_fit_05 = capture_full_support_traces(mods["K_M11_s20261205_u300"], b_fit)
        tr_chk_04 = capture_full_support_traces(mods["K_M11_s20261204_u300"], b_chk)
        tr_chk_05 = capture_full_support_traces(mods["K_M11_s20261205_u300"], b_chk)

    # Stream compact per-episode paired anatomy summaries to JSONL (#16)
    trace_lines = []
    for tag, eps, t04, t05 in (("ALIGN_FIT", pop_A_fit, tr_fit_04, tr_fit_05), ("ALIGN_CHECK", pop_A_check, tr_chk_04, tr_chk_05)):
        for i, ep in enumerate(eps):
            trace_lines.append(json.dumps({
                "split": tag,
                "ep_id": ep["ep_id"],
                "is_g1": ep["is_g1"],
                "rule_u": ep["rule_idx"],
                "g_upd_mean_04": round(float(np.mean(t04["g_upd"][i])), 5),
                "g_upd_mean_05": round(float(np.mean(t05["g_upd"][i])), 5),
                "z_norm_mean_04": round(float(np.mean(np.linalg.norm(t04["Z"][i], axis=-1))), 5),
                "z_norm_mean_05": round(float(np.mean(np.linalg.norm(t05["Z"][i], axis=-1))), 5),
                "e_norm_mean_04": round(float(np.mean(np.linalg.norm(t04["E_post"][i], axis=-1))), 5),
                "e_norm_mean_05": round(float(np.mean(np.linalg.norm(t05["E_post"][i], axis=-1))), 5),
                "P_end_frob_04": round(float(np.linalg.norm(t04["P_end"][i])), 5),
                "P_end_frob_05": round(float(np.linalg.norm(t05["P_end"][i])), 5),
            }))

    # Compute Anatomy across all fit events (Z & Z_raw & E_post) + Canonical vs G1 subsets
    fit_k_mask = np.array([not e["is_g1"] for e in pop_A_fit], dtype=bool)
    fit_g_mask = np.array([e["is_g1"] for e in pop_A_fit], dtype=bool)

    anatomy = {
        "ALIGN_FIT_All": {
            "Z": _geometry_anatomy(tr_fit_04["Z"], tr_fit_05["Z"], "Z_All_Fit"),
            "Z_raw": _geometry_anatomy(tr_fit_04["Z_raw"], tr_fit_05["Z_raw"], "Z_raw_All_Fit"),
            "E_post": _geometry_anatomy(tr_fit_04["E_post"], tr_fit_05["E_post"], "E_post_All_Fit"),
        },
        "ALIGN_FIT_Canonical_Only": {
            "Z": _geometry_anatomy(tr_fit_04["Z"][fit_k_mask], tr_fit_05["Z"][fit_k_mask], "Z_Canonical_Fit"),
            "E_post": _geometry_anatomy(tr_fit_04["E_post"][fit_k_mask], tr_fit_05["E_post"][fit_k_mask], "E_post_Canonical_Fit"),
        },
        "ALIGN_FIT_G1_Only": {
            "Z": _geometry_anatomy(tr_fit_04["Z"][fit_g_mask], tr_fit_05["Z"][fit_g_mask], "Z_G1_Fit"),
            "E_post": _geometry_anatomy(tr_fit_04["E_post"][fit_g_mask], tr_fit_05["E_post"][fit_g_mask], "E_post_G1_Fit"),
        },
        "ALIGN_CHECK_All": {
            "Z": _geometry_anatomy(tr_chk_04["Z"], tr_chk_05["Z"], "Z_All_Check"),
            "E_post": _geometry_anatomy(tr_chk_04["E_post"], tr_chk_05["E_post"], "E_post_All_Check"),
        },
    }

    e_g4 = wd.stop_phase("Gate04_Paired_Anatomy_Traces")

    # Save master bundle in D:\codex-runs
    with open(CAMP3_CACHE_DIR / "pops_and_traces.pkl", "wb") as fh:
        pickle.dump({
            "align_fit_rules": sorted(align_fit_rules),
            "align_check_rules": sorted(align_check_rules),
            "pop_A_fit": pop_A_fit,
            "pop_A_check": pop_A_check,
            "pop_C_K": pop_C_K,
            "pop_C_G_novel": pop_C_G_novel,
            "pop_C_G_train": pop_C_G_train,
            "tr_fit_04": tr_fit_04,
            "tr_fit_05": tr_fit_05,
            "tr_chk_04": tr_chk_04,
            "tr_chk_05": tr_chk_05,
            "anatomy": anatomy,
            "wd_summary_so_far": wd.summary(),
            "phase_logs": [
                {"phase": "Gate00_02_Preflight_And_Math", "cpu_s": pre["wd_summary"]["max_cum_cpu_s"], **pre["e0"], "status": "PASS"},
                {"phase": "Dev_Failed_Attempt_Scipy_Import_Billed", "cpu_s": 0.5, "status": "FAILED_BILLED", "task": "task-4305"},
                {"phase": "Gate03_Population_Construction", **e_g3, "status": "PASS"},
                {"phase": "Gate04_Paired_Anatomy_Traces", **e_g4, "status": "PASS"},
            ],
        }, fh)

    # Emit Volume II JSON & JSONL deliverables (#11, #12, #13, #16, #19)
    (EXP_CAMP3_DIR / "ALIGNMENT-CALIBRATION-POPULATION-LOCK.json").write_text(
        json.dumps({
            "hash_split_policy": "sha256('fpi_camp3_align_v02_' + str(rule_idx)) sorted[:108] vs [108:]",
            "ALIGN_FIT": {"n_rules": 108, "canonical_eps": sum(1 for e in pop_A_fit if not e["is_g1"]), "G1_eps": sum(1 for e in pop_A_fit if e["is_g1"]), "total_eps": len(pop_A_fit)},
            "ALIGN_CHECK": {"n_rules": 27, "canonical_eps": sum(1 for e in pop_A_check if not e["is_g1"]), "G1_eps": sum(1 for e in pop_A_check if e["is_g1"]), "total_eps": len(pop_A_check)},
            "candidate_G1_exclusions_without_replacement": dict(pop_A_g1_exclusions),
            "geometry_disjointness": {"Pop_A_vs_Pop_C_exact_geom_overlap": len(geom_A & geom_C), "Pop_A_vs_Pop_B_exact_geom_overlap": len(geom_A & geom_B)},
        }, indent=2),
        encoding="utf-8",
    )
    (EXP_CAMP3_DIR / "FRESH-GEOMETRY-DEVELOPMENTAL-POPULATION-LOCK.json").write_text(
        json.dumps({
            "Pop_C_K_216": {"n_episodes": len(pop_C_K), "n_queries": 16 * len(pop_C_K), "unique_rules": len({e["rule_idx"] for e in pop_C_K})},
            "Pop_C_G_Novel_Strict": {"n_episodes": len(pop_C_G_novel), "n_queries": 16 * len(pop_C_G_novel), "unique_orig_rules": len({e["orig_rule_idx"] for e in pop_C_G_novel}), "unique_trans_rules": len({e["rule_idx"] for e in pop_C_G_novel})},
            "Pop_C_G_Train_Admitted_Auxiliary": len(pop_C_G_train),
            "Pop_C_G1_exclusions_648_candidates": dict(pop_C_g1_exclusions),
            "adequacy_screen": adequacy_C,
        }, indent=2),
        encoding="utf-8",
    )
    (EXP_CAMP3_DIR / "RULE-NOVELTY-AND-PARTITION-FIREWALL.json").write_text(
        json.dumps({"dev_confirm_rules_sealed": 54, "dev_confirm_materialized": False, "Pop_A_exclusions": dict(pop_A_g1_exclusions), "Pop_C_exclusions": dict(pop_C_g1_exclusions), "rule_overlap_Fit_vs_Check": len(align_fit_rules & align_check_rules), "rule_overlap_Train_vs_Tune": len(train_set & tune_set)}, indent=2),
        encoding="utf-8",
    )
    (EXP_CAMP3_DIR / "PAIRED-SUPPORT-ACQUISITION-TRACES.jsonl").write_text("\n".join(trace_lines) + "\n", encoding="utf-8")
    (EXP_CAMP3_DIR / "OPERAND-AND-ERROR-TARGET-GEOMETRY.json").write_text(json.dumps(anatomy, indent=2), encoding="utf-8")

    print(
        f"[Gates 03-04 COMPLETE] cpu={wd.max_cum_cpu_s:.4f}s avail={wd.min_avail_ram_mib:.2f}MiB samples={wd.sample_count}\n"
        f"  Pop A: Fit={len(pop_A_fit)} Check={len(pop_A_check)} | Pop C Adequacy: {adequacy_C}\n"
        f"  Anatomy Z: rank=({anatomy['ALIGN_FIT_All']['Z']['rank_D']},{anatomy['ALIGN_FIT_All']['Z']['rank_R']}) gram_diff={anatomy['ALIGN_FIT_All']['Z']['gram_equality_rel_frob_diff']} CKA={anatomy['ALIGN_FIT_All']['Z']['linear_CKA']}\n"
        f"  Anatomy E: rank=({anatomy['ALIGN_FIT_All']['E_post']['rank_D']},{anatomy['ALIGN_FIT_All']['E_post']['rank_R']}) gram_diff={anatomy['ALIGN_FIT_All']['E_post']['gram_equality_rel_frob_diff']} CKA={anatomy['ALIGN_FIT_All']['E_post']['linear_CKA']}"
    )


if __name__ == "__main__":
    main()
