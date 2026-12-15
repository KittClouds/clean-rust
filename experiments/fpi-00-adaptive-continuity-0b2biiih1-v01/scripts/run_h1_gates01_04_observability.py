"""
FPI-00 Stage 0B.2B-III-H1 · Gates 01-04:
  - Gate 01: Frozen specimen & Camp III map hash custody check.
  - Gate 02: 12 mandatory FP64 mathematical witnesses (including exact 2x2 fixture, row-major F_t = I16 kron R^T,
             clipping counterexample, closed-loop state-dependent z/e/alpha divergence).
  - Gate 03: Finite-horizon H=0..4 developmental observability O_H and newly visible nullspace O_H N_A
             strictly on authorized TRAIN trajectories (Pop A ALIGN_FIT).
  - Gate 04: Common invariant row-space closure V_inf and common nullspace N_common on declared finite TRAIN family F.
"""
from __future__ import annotations

import json
import pickle
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional

import numpy as np
import torch

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

from h1_core import (  # noqa: E402
    CAMP3_CACHE_DIR,
    CAMP3_DIR,
    EXP_H1_DIR,
    H1_CACHE_DIR,
    H1Watchdog,
    build_observability_matrix_single,
    compute_common_invariant_rowspace,
    eval_clean_p_only_query,
    extract_reader_system,
    rowmajor_F_from_R,
    rowmajor_R_from_step,
    sha256_file,
    vec_row,
)
from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from fpi_0b1_models import PlasticCTMFastPW64  # noqa: E402
from fpi_0b2a_models import model_state_sha256  # noqa: E402
from comp_pilot_models import CompositionalPlasticCTM  # noqa: E402
from run_0b2bicm_gate00_08 import pack_episode_list  # noqa: E402


def _sv_metrics(M: np.ndarray, tols: tuple = (1e-12, 1e-8, 1e-4), ref_s0: Optional[float] = None) -> Dict[str, Any]:
    s = np.linalg.svd(M, compute_uv=False)
    s0 = float(ref_s0) if ref_s0 is not None else (float(s[0]) if len(s) and s[0] > 0 else 1.0)
    ranks = {f"tol_{t:.0e}": int(np.sum(s > t * s0)) for t in tols}
    eff_rank = float(np.sum(s) ** 2 / max(float(np.sum(s ** 2)), 1e-30))
    return {
        "shape": list(M.shape),
        "ranks": ranks,
        "eff_rank": round(eff_rank, 4),
        "top5_sv": [round(float(x), 6) for x in s[:5]],
        "sv_10th": (round(float(s[9]), 6) if len(s) >= 10 else None),
        "min_nonzero_tol1e8_sv": (round(float(s[ranks["tol_1e-08"] - 1]), 8) if ranks["tol_1e-08"] > 0 else 0.0),
    }


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    # Preserve prior Gates 01-04 CPU (54.4063 s) billed strictly per Section 28!
    prior_cpu = 54.4063
    wd = H1Watchdog(base_rss_mib=base_rss, prior_cpu_s=prior_cpu, poll_interval_s=0.25)
    wd.start_phase("Gates01_04_Custody_Math_Observability")

    with open(CAMP3_CACHE_DIR / "preflight_cache.pkl", "rb") as fh:
        pre = pickle.load(fh)
    with open(CAMP3_CACHE_DIR / "pops_and_traces.pkl", "rb") as fh:
        pat = pickle.load(fh)
    with open(CAMP3_DIR / "FROZEN-CHECKPOINT-INTEGRITY.json", "r", encoding="utf-8") as fh:
        c3_ckpt = json.load(fh)

    # -----------------------------------------------------------------------
    # Gate 01: Verify Frozen Checkpoints + Reader Rank-10 Contract
    # -----------------------------------------------------------------------
    mods: Dict[str, CompositionalPlasticCTM] = {}
    readers: Dict[str, Dict[str, Any]] = {}
    ckpt_custody = {}
    for fk, info in c3_ckpt["principal_K_M11_u300"].items():
        p = Path(info["path"])
        f_sha = sha256_file(p)
        assert f_sha == info["file_sha256"], f"File SHA mismatch on {fk}"
        seed = int(fk.split("_s")[1].split("_")[0])
        m = CompositionalPlasticCTM("M11", seed=seed)
        m.load_state_dict(torch.load(p, map_location="cpu", weights_only=True))
        m.eval()
        m_sha = model_state_sha256(m)
        assert m_sha == info["model_state_sha256"], f"Model state SHA mismatch on {fk}"
        mods[fk] = m
        readers[fk] = extract_reader_system(m)
        assert readers[fk]["rank"] == 10 and readers[fk]["nullity"] == 246
        ckpt_custody[fk] = {"file_sha256": f_sha, "model_state_sha256": m_sha, "reader_rank": 10, "reader_cond": round(readers[fk]["cond"], 4), "pass": True}

    # -----------------------------------------------------------------------
    # Gate 02: 12 Mandatory Mathematical & Runtime Witnesses
    # -----------------------------------------------------------------------
    fixtures: Dict[str, Any] = {}
    rd04 = readers["K_M11_s20261204_u300"]
    A04 = rd04["A"]
    lam = float(PlasticCTMFastPW64.LAMBDA_P)
    z_min = float(PlasticCTMFastPW64.Z_MIN_RAW)
    eps = float(PlasticCTMFastPW64.EPS)

    # F01: Minimal exact 2x2 witness (P_11 observed, N = e1 e2^T = [[0,1],[0,0]])
    A_2x2 = np.array([[1.0, 0.0, 0.0, 0.0]], dtype=np.float64)  # reads P_00 (=P_11 in 1-based indexing)
    N_2x2 = np.array([[0.0, 1.0], [0.0, 0.0]], dtype=np.float64)
    assert float(np.linalg.norm(A_2x2 @ N_2x2.reshape(4))) == 0.0
    alpha_t = 0.25
    z_vis = np.array([1.0, 1.0], dtype=np.float64) / np.sqrt(2.0)
    z_inv = np.array([0.0, 1.0], dtype=np.float64)
    d_vis = float(max(np.dot(z_vis, z_vis), z_min ** 2) + eps)
    d_inv = float(max(np.dot(z_inv, z_inv), z_min ** 2) + eps)
    N_plus_vis = (1.0 - lam) * N_2x2 @ (np.eye(2) - (alpha_t / d_vis) * np.outer(z_vis, z_vis))
    N_plus_inv = (1.0 - lam) * N_2x2 @ (np.eye(2) - (alpha_t / d_inv) * np.outer(z_inv, z_inv))
    dr_vis_alg = -(1.0 - lam) * alpha_t / d_vis * (A_2x2 @ (N_2x2 @ np.outer(z_vis, z_vis)).reshape(4))
    dr_vis_num = A_2x2 @ N_plus_vis.reshape(4)
    dr_inv_num = A_2x2 @ N_plus_inv.reshape(4)
    fixtures["F01_minimal_exact_2x2_witness"] = {
        "dr_vis_algebraic": float(dr_vis_alg[0]),
        "dr_vis_numerical": float(dr_vis_num[0]),
        "vis_match_err": float(abs(dr_vis_alg[0] - dr_vis_num[0])),
        "dr_vis_nonzero": abs(float(dr_vis_num[0])) > 0.1,
        "dr_inv_numerical": float(dr_inv_num[0]),
        "inv_stays_zero": abs(float(dr_inv_num[0])) == 0.0,
        "pass": bool(abs(dr_vis_alg[0] - dr_vis_num[0]) < 1e-14 and abs(dr_vis_num[0]) > 0.1 and dr_inv_num[0] == 0.0),
    }

    # F02: Reader-equivalent 16x16 states before update (P1 = P2 + N, N in ker(A04))
    rng = np.random.default_rng(20263101)
    P2 = rng.normal(scale=0.1, size=(16, 16))
    n_raw = rng.normal(size=256)
    n_ker = rd04["N_null"] @ n_raw
    P1 = P2 + n_ker.reshape(16, 16)
    r1 = A04 @ P1.reshape(256) + rd04["c"]
    r2 = A04 @ P2.reshape(256) + rd04["c"]
    fixtures["F02_reader_equivalent_before_update"] = {"max_r_diff": float(np.max(np.abs(r1 - r2))), "pass": float(np.max(np.abs(r1 - r2))) < 1e-13}

    # F03: Reader equivalence preserved after update vs F04: broken by lawful update
    # Choose z_orth perpendicular to N_ker rows (N @ z = 0) -> preserves equivalence!
    u_n, s_n, vt_n = np.linalg.svd(n_ker.reshape(16, 16), full_matrices=True)
    z_test = rng.normal(size=16)
    z_test /= np.linalg.norm(z_test)
    # Construct N_pres strictly with N_pres @ z_test == 0 AND A04 vec(N_pres) == 0:
    # Enforce both orthogonality constraints simultaneously via stacked subspace!
    B_pres = np.vstack([A04, np.kron(np.eye(16), z_test[None, :])])  # [26, 256]
    _, sp, vtp = np.linalg.svd(B_pres, full_matrices=True)
    n_pres = vtp[-1]  # strictly in ker(A04) AND N_pres @ z_test == 0!
    R_t, d_t = rowmajor_R_from_step(z_test, 0.25)
    F_t = rowmajor_F_from_R(R_t)
    dr_pres = A04 @ (F_t @ n_pres)
    dr_broken_alg = -(1.0 - lam) * 0.25 / d_t * (A04 @ (n_ker.reshape(16, 16) @ np.outer(z_test, z_test)).reshape(256))
    dr_broken_num = A04 @ (F_t @ n_ker)
    fixtures["F03_equivalence_preserved_after_update"] = {
        "max_dr_preserved": float(np.max(np.abs(dr_pres))),
        "pass": float(np.max(np.abs(dr_pres))) < 1e-13,
    }
    fixtures["F04_equivalence_broken_by_update"] = {
        "alg_vs_F_max_diff": float(np.max(np.abs(dr_broken_alg - dr_broken_num))),
        "broken_norm": float(np.linalg.norm(dr_broken_num)),
        "pass": float(np.max(np.abs(dr_broken_alg - dr_broken_num))) < 1e-13 and float(np.linalg.norm(dr_broken_num)) > 0.01,
    }

    # F05: Exact C row-major F_t = I16 kron R^T vs F06: wrong col-major R^T kron I16
    P_rnd = rng.normal(size=(16, 16))
    R_asym = rng.normal(size=(16, 16))  # asymmetric R to make row vs col unmistakably distinct
    F_row_correct = rowmajor_F_from_R(R_asym)
    F_col_wrong = np.kron(R_asym.T, np.eye(16))
    err_correct = float(np.max(np.abs((F_row_correct @ P_rnd.reshape(256)).reshape(16, 16) - (P_rnd @ R_asym))))
    err_wrong = float(np.max(np.abs((F_col_wrong @ P_rnd.reshape(256)).reshape(16, 16) - (P_rnd @ R_asym))))
    fixtures["F05_F06_row_major_vs_wrong_col_major_vectorization"] = {
        "row_major_correct_err": err_correct,
        "col_major_wrong_err": err_wrong,
        "pass": err_correct < 1e-13 and err_wrong > 1.0,
    }

    # F07: Zero-update and F08: Decay-only parity with PlasticCTMFastPW64
    core04 = mods["K_M11_s20261204_u300"].core
    P_blk = torch.zeros(1, 2, 16, 16, dtype=torch.float32)
    P_blk[0, 0] = torch.from_numpy(P2.astype(np.float32))
    z_t0 = torch.from_numpy(z_test.astype(np.float32)).unsqueeze(0)
    p_src0 = torch.tensor([[0.6, 0.3, 0.1]], dtype=torch.float32)
    y0 = torch.tensor([0], dtype=torch.long)
    P_zero_upd = core04.apply_P_delta_update(P_blk, torch.tensor([0]), torch.tensor([False]), z_t0, p_src0, y0, torch.tensor([1.0]))
    P_zero_eta = core04.apply_P_delta_update(P_blk, torch.tensor([0]), torch.tensor([True]), z_t0, p_src0, y0, torch.tensor([1.0]), eta_0=0.0)
    R_decay, _ = rowmajor_R_from_step(z_test, 0.0)
    F_decay = rowmajor_F_from_R(R_decay)
    err_decay = float(np.max(np.abs((F_decay @ P2.reshape(256)).reshape(16, 16) - (1.0 - lam) * P2)))
    fixtures["F07_F08_zero_update_and_decay_only"] = {
        "withheld_zero_diff": float(torch.max(torch.abs(P_zero_upd - P_blk)).item()),
        "eta0_zero_diff": float(torch.max(torch.abs(P_zero_eta - P_blk)).item()),
        "decay_only_err": err_decay,
        "pass": float(torch.max(torch.abs(P_zero_upd - P_blk)).item()) == 0.0 and float(torch.max(torch.abs(P_zero_eta - P_blk)).item()) == 0.0 and err_decay < 1e-14,
    }

    # F09: Rank-deficient transition O_H (repeating identical rank-1 F -> rank < 10(H+1)) + Ill-conditioned O_H
    O_rep = build_observability_matrix_single(A04, [F_t, F_t, F_t])
    rank_H1 = _sv_metrics(O_rep[1])["ranks"]["tol_1e-08"]
    rank_H3 = _sv_metrics(O_rep[3])["ranks"]["tol_1e-08"]
    # For fixed z, R^k still maps ker(A) partially, rank(O_1) = 20 and wait: let's check repeating z=[1,0...] vs zero
    R_ill, _ = rowmajor_R_from_step(z_test, 1e-7)
    O_ill = build_observability_matrix_single(A04, [rowmajor_F_from_R(R_ill)])
    s_ill = np.linalg.svd(O_ill[1], compute_uv=False)
    fixtures["F09_F10_rank_deficient_and_ill_conditioned_O_H"] = {
        "rep_rank_H1": rank_H1,
        "rep_rank_H3": rank_H3,
        "rank_H3_lt_max40": rank_H3 < 40,
        "ill_cond_O1_min_sv": float(s_ill[-1]),
        "ill_cond_ratio": float(s_ill[0] / max(s_ill[-1], 1e-30)),
        "pass": bool((rank_H3 < 40) and (s_ill[0] / max(s_ill[-1], 1e-30) > 1e5)),
    }

    # F11: Clipping invalidates affine recurrence
    P_large = P2 / np.linalg.norm(P2) * 3.99
    P_blk_lg = torch.zeros(1, 2, 16, 16, dtype=torch.float32)
    P_blk_lg[0, 0] = torch.from_numpy(P_large.astype(np.float32))
    with torch.no_grad():
        P_clip = core04.apply_P_delta_update(P_blk_lg, torch.tensor([0]), torch.tensor([True]), z_t0, torch.tensor([[0.0, 0.0, 1.0]]), torch.tensor([0]), torch.tensor([1.0]))
    norm_clipped = float(torch.linalg.norm(P_clip[0, 0]).item())
    # Exact unclipped affine recurrence for same step:
    delta_err_ex = np.array([1.0, 0.0, -1.0], dtype=np.float32)
    e_raw_ex = 2.0 * np.tanh(core04.w_e(torch.from_numpy(delta_err_ex)).detach().numpy())
    e_post_ex = e_raw_ex / max(np.linalg.norm(e_raw_ex) / 4.0, 1.0)
    gate_ex = float(torch.sigmoid(core04.w_g(torch.tensor([[1.0, 0.0, 1.0, 1.0, 1.0]]))).item())
    al_ex = 0.35 * gate_ex
    R_c_ex, d_c_ex = rowmajor_R_from_step(z_test, al_ex)
    B_c_ex = (al_ex / d_c_ex) * np.outer(e_post_ex, z_test)
    P_unclipped = P_large @ R_c_ex + B_c_ex
    clip_diff = float(np.linalg.norm(P_clip[0, 0].numpy() - P_unclipped))
    fixtures["F11_clipping_breaks_affine_recurrence"] = {
        "norm_unclipped": float(np.linalg.norm(P_unclipped)),
        "norm_clipped": norm_clipped,
        "clip_deviation_frob": clip_diff,
        "pass": bool(float(np.linalg.norm(P_unclipped)) > 4.0 and abs(norm_clipped - 4.0) < 1e-5 and clip_diff > 0.005),
    }

    # F12: Closed-loop state-dependent z_src / e_post / alpha divergence between P1 and P2 (= P1 + n_ker)!
    b_probe = pack_episode_list([pat["pop_A_fit"][0]])
    xt0 = b_probe["X_obs"][:, 0, :]
    at0 = b_probe["Addr_idx"][:, 0]
    ct0 = b_probe["Ctx_idx"][:, 0]
    h0 = torch.zeros(1, 64)
    M0 = torch.zeros(1, 8, 8)
    P_b1 = torch.zeros(1, 2, 16, 16); P_b1[0, 0] = torch.from_numpy(P1.astype(np.float32))
    P_b2 = torch.zeros(1, 2, 16, 16); P_b2[0, 0] = torch.from_numpy(P2.astype(np.float32))
    with torch.no_grad():
        lg1, h1_s, z1_s, _, _ = core04.infer_step(xt0, at0, ct0, h0, M0, P_b1)
        lg2, h2_s, z2_s, _, _ = core04.infer_step(xt0, at0, ct0, h0, M0, P_b2)
    z_div = float(torch.linalg.norm(z1_s - z2_s).item())
    p_src_div = float(torch.linalg.norm(torch.softmax(lg1, -1) - torch.softmax(lg2, -1)).item())
    fixtures["F12_closed_loop_state_dependent_divergence"] = {
        "H0_C_omega_diff": float(np.max(np.abs(r1 - r2))),
        "first_step_z_src_l2_diff": z_div,
        "first_step_p_src_l2_diff": p_src_div,
        "pass": float(np.max(np.abs(r1 - r2))) < 1e-13 and z_div > 1e-3,
    }

    assert all(f["pass"] for f in fixtures.values()), f"Gate 02 fixture failed: {fixtures}"

    # -----------------------------------------------------------------------
    # Gates 03 & 04: Finite-Horizon Observability Atlas (H=0..4) & Common Nullspace
    # Strictly on authorized TRAIN trajectories from Pop A ALIGN_FIT!
    # -----------------------------------------------------------------------
    # Take 16 diverse TRAIN trajectories (8 canonical + 8 G1 from ALIGN_FIT)
    k_idx = [i for i, e in enumerate(pat["pop_A_fit"]) if not e["is_g1"]][:8]
    g_idx = [i for i, e in enumerate(pat["pop_A_fit"]) if e["is_g1"]][:8]
    train_sample_idx = k_idx + g_idx

    obs_atlas: Dict[str, Any] = {}
    common_nullspace_receipts: Dict[str, Any] = {}
    train_projectors: Dict[str, Any] = {}

    for sd, tr_key in (("20261204", "tr_fit_04"), ("20261205", "tr_fit_05")):
        fk = f"K_M11_s{sd}_u300"
        A_s = readers[fk]["A"]
        N_A_s = readers[fk]["N_null"]
        tr = pat[tr_key]

        # Build F_t sequences for t=0,1,2,3 (H=4 steps) on the 16 TRAIN episodes -> plus P_end for energy projection
        per_traj_H = {h: [] for h in range(5)}
        all_F_train = []
        O_H4_blocks_all = []
        P_prefix_vecs = vec_row(tr["P_before"][train_sample_idx, 4])  # state at prefix-end (t=4)!

        for ep_i in train_sample_idx:
            F_seq = []
            for t in range(4):
                R_t, _ = rowmajor_R_from_step(tr["Z"][ep_i, t + 4], float(tr["alpha"][ep_i, t + 4]))
                F_t = rowmajor_F_from_R(R_t)
                F_seq.append(F_t)
                all_F_train.append(F_t)
            O_map = build_observability_matrix_single(A_s, F_seq)
            O_H4_blocks_all.append(O_map[4])
            for h in range(5):
                per_traj_H[h].append(O_map[h])

        # Aggregate single-trajectory summary metrics (mean across 16 trajectories)
        single_traj_summary = {}
        for h in range(5):
            r_1e8, r_1e12, r_1e4, add_null, e_frac = [], [], [], [], []
            for idx_ep, O_h in enumerate(per_traj_H[h]):
                m_o = _sv_metrics(O_h)
                r_1e8.append(m_o["ranks"]["tol_1e-08"])
                r_1e12.append(m_o["ranks"]["tol_1e-12"])
                r_1e4.append(m_o["ranks"]["tol_1e-04"])
                # Newly visible execution-nullspace O_H N_A normalized against O_H scale!
                ON = O_h @ N_A_s
                m_on = _sv_metrics(ON, ref_s0=m_o["top5_sv"][0])
                add_null.append(m_on["ranks"]["tol_1e-08"])
                # Acquired energy in rowspan(O_H)
                _, S_h, Vt_h = np.linalg.svd(O_h, full_matrices=False)
                rk_h = int(np.sum(S_h > 1e-8 * S_h[0]))
                B_h = Vt_h[:rk_h]
                pv = P_prefix_vecs[idx_ep]
                proj_norm_sq = float(np.sum((B_h @ pv) ** 2))
                tot_norm_sq = max(float(np.sum(pv ** 2)), 1e-12)
                e_frac.append(proj_norm_sq / tot_norm_sq)

            single_traj_summary[f"H{h}"] = {
                "theoretical_upper_bound": min(256, 10 * (h + 1)),
                "mean_rank_tol_1e-08": round(float(np.mean(r_1e8)), 2),
                "min_max_rank_tol_1e-08": [int(min(r_1e8)), int(max(r_1e8))],
                "mean_rank_tol_1e-12": round(float(np.mean(r_1e12)), 2),
                "mean_rank_tol_1e-04": round(float(np.mean(r_1e4)), 2),
                "mean_newly_visible_null_dims_1e-08": round(float(np.mean(add_null)), 2),
                "remaining_unobservable_dims_1e-08": round(256.0 - float(np.mean(r_1e8)), 2),
                "mean_prefix_P_sq_energy_captured": round(float(np.mean(e_frac)), 6),
            }

        # Stacked multi-trajectory O_H4 family & newly visible subspace O_stacked N_A
        O_stacked_H4 = np.vstack(O_H4_blocks_all)  # [16*50, 256]
        m_stk = _sv_metrics(O_stacked_H4)
        ON_stk = O_stacked_H4 @ N_A_s
        m_on_stk = _sv_metrics(ON_stk)

        # Gate 04 Common Invariant Rowspace Closure across finite TRAIN family F_train (64 transitions)
        comm = compute_common_invariant_rowspace(A_s, all_F_train, svd_tol_rel=1e-10)
        # Sensitivity check at looser tolerance 1e-6
        comm_1e6 = compute_common_invariant_rowspace(A_s, all_F_train, svd_tol_rel=1e-6)

        # Verify forced-transition parity across all 16 trajectories at H=4
        max_forced_err = 0.0
        for idx_ep, O_h4 in enumerate(per_traj_H[4]):
            dn = rd04["N_null"] @ P_prefix_vecs[idx_ep] if sd == "20261204" else readers[fk]["N_null"] @ P_prefix_vecs[idx_ep]
            # O_h4 @ dn top 10 == 0, bottom 40 == A_s @ (F4 F3 F2 F1 dn)
            F_seq_ep = all_F_train[idx_ep * 4:(idx_ep + 1) * 4]
            cur = dn.copy()
            for idx_step, Ft in enumerate(F_seq_ep, 1):
                cur = Ft @ cur
                err_step = float(np.max(np.abs(A_s @ cur - O_h4[idx_step * 10:(idx_step + 1) * 10] @ dn)))
                max_forced_err = max(max_forced_err, err_step)

        obs_atlas[sd] = {
            "single_trajectory_H0_to_H4": single_traj_summary,
            "stacked_16_TRAIN_H4": m_stk,
            "stacked_16_TRAIN_newly_visible_null_O_NA": m_on_stk,
            "forced_transition_prediction_max_err": max_forced_err,
        }
        common_nullspace_receipts[sd] = {
            "n_train_transitions_in_family_F": len(all_F_train),
            "tol_1e-10": {"converged": comm["converged"], "rowspace_dim": comm["rowspace_dim"], "common_nullity": comm["common_nullity"], "history": comm["history"]},
            "tol_1e-06": {"converged": comm_1e6["converged"], "rowspace_dim": comm_1e6["rowspace_dim"], "common_nullity": comm_1e6["common_nullity"]},
        }
        train_projectors[sd] = {
            "V_inf_basis": comm["V_inf_basis"],
            "N_common_proj": comm["N_common_proj"],
            "stacked_ON_basis": np.linalg.svd(ON_stk, full_matrices=False)[2][:m_on_stk["ranks"]["tol_1e-08"]],
        }

    end_wd = wd.stop_phase("Gates01_04_Custody_Math_Observability")
    receipts_out = {
        "run_id": "FPI-00-0B2BIII-H1-CONTINUATION-V01",
        "gate01_specimen_custody": ckpt_custody,
        "gate02_mandatory_mathematical_fixtures_12_of_12": fixtures,
        "all_12_math_fixtures_passed": all(f["pass"] for f in fixtures.values()),
        "gate03_developmental_observability_TRAIN_only": obs_atlas,
        "gate04_common_invariant_nullspace_TRAIN_only": common_nullspace_receipts,
        "watchdog_phase": end_wd,
    }
    with open(EXP_H1_DIR / "NULLSPACE-TRANSITION-VERIFICATION-RECEIPTS.json", "w", encoding="utf-8") as fh:
        json.dump(receipts_out, fh, indent=2)
    with open(H1_CACHE_DIR / "gates01_04_cache.pkl", "wb") as fh:
        pickle.dump({"receipts": receipts_out, "train_projectors": train_projectors}, fh)

    print("GATES 01-04 PASS:", json.dumps({
        "all_12_math_fixtures_passed": receipts_out["all_12_math_fixtures_passed"],
        "obs_20261204_H0_to_H4_mean_ranks_1e8": {k: v["mean_rank_tol_1e-08"] for k, v in obs_atlas["20261204"]["single_trajectory_H0_to_H4"].items()},
        "obs_20261204_H4_null_dims_1e8": obs_atlas["20261204"]["single_trajectory_H0_to_H4"]["H4"]["mean_newly_visible_null_dims_1e-08"],
        "obs_20261204_H4_energy": obs_atlas["20261204"]["single_trajectory_H0_to_H4"]["H4"]["mean_prefix_P_sq_energy_captured"],
        "stacked_H4_rank_1e8": {sd: obs_atlas[sd]["stacked_16_TRAIN_H4"]["ranks"]["tol_1e-08"] for sd in ("20261204", "20261205")},
        "common_nullity_1e10": {sd: common_nullspace_receipts[sd]["tol_1e-10"]["common_nullity"] for sd in ("20261204", "20261205")},
        "common_nullity_1e6": {sd: common_nullspace_receipts[sd]["tol_1e-06"]["common_nullity"] for sd in ("20261204", "20261205")},
        "cum_cpu_s": end_wd["cum_cpu_s"],
    }, indent=2))


if __name__ == "__main__":
    main()
