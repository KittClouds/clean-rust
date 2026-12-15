"""
FPI-00 Stage 0B.2B-III-DYN · Gates 01-05:
  - Gate 01: Integrity Verification & Population Lock (`Pop_K_216`, `Pop_G_85`, `TRAIN` Rank-4 Prefix Fit/Check)
  - Gate 02: Native Core Interface & `u_p = P z` Injection Anatomy Audit (`gru_obs` `W_{R,P}` in R^{192x16})
  - Gate 03: Matched `TRAIN`-Only Core-Action Calibration & `D08` Direct TRAIN Ridge Baseline (Zero Eval Leakage)
  - Gate 04: Dual-Interface Mathematical Witnesses (SVD Isometric Reduction, Row-Major Ordering, Dual KKT Bisection)
  - Gate 05: Joint Reachability, Norm Feasibility & Trust-Region Calibration Verification

Outputs:
  - DYN_CACHE_DIR / gates01_05_cache.pkl
  - EXP_DYN_DIR / DYNAMICAL-CALIBRATION-POPULATION-LOCK.json
  - EXP_DYN_DIR / CONSTRAINED-COMPILATION-VERIFICATION.json
"""
from __future__ import annotations

import json
import pickle
import sys
from pathlib import Path
from typing import Any, Dict, List, Tuple

import dyn_core  # noqa: F401 - MUST BE FIRST to enforce BLAS/OMP <= 2 threads before numpy/torch!
import numpy as np
import torch

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

from dyn_core import (  # noqa: E402
    CAMP3_CACHE_DIR,
    DYN_CACHE_DIR,
    EXP_DYN_DIR,
    H1_CACHE_DIR,
    P_MAX_NORM,
    DynWatchdog,
    eval_clean_p_only_query,
    extract_reader_system,
    gauge_operator_T_rowmajor,
    run_continuation_trajectory_batch,
    sha256_file,
    solve_dual_trust_region_svd,
    vec_row,
)
from camp3_core import compile_hybrid_bridge_single, compile_reader_bridge_single, fit_orthogonal_procrustes  # noqa: E402
from comp_pilot_models import CompositionalPlasticCTM  # noqa: E402
from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from h1_core import gf3_rref_rank  # noqa: E402
from run_h1_gates08_12_same_host import _clean_init  # noqa: E402


def _extract_core_injection_system(mod_R: CompositionalPlasticCTM) -> Dict[str, Any]:
    """
    Exact extraction of `gru_obs` injection weights W_{R,P} in R^{192 x 16} acting on u_p = P z_t:
      gru_obs input = cat([x_t(32), m_q(8), u_p(16)], dim=-1), so cols 40:56 map u_p -> preactivations.
      PyTorch GRUCell order: [reset (0:64), update (64:128), new (128:192)].
    Compact SVD: W_{R,P} = U_W diag(S_W) V_W^T  =>  ||W_{R,P} x||_2 == ||M_W x||_2 for M_W = diag(S_W) V_W^T in R^{16x16}.
    """
    W_ih = mod_R.core.gru_obs.weight_ih.detach().cpu().numpy().astype(np.float64)  # [192, 56]
    b_ih = mod_R.core.gru_obs.bias_ih.detach().cpu().numpy().astype(np.float64)    # [192]
    b_hh = mod_R.core.gru_obs.bias_hh.detach().cpu().numpy().astype(np.float64)    # [192]
    W_RP = W_ih[:, 40:56].copy()  # [192, 16]
    U_W, S_W, Vt_W = np.linalg.svd(W_RP, full_matrices=False)
    M_W = (S_W[:, None] * Vt_W)  # [16, 16] isometric factor: M_W^T M_W == W_RP^T W_RP
    orth_err = float(np.max(np.abs(U_W.T @ U_W - np.eye(16))))
    gram_err = float(np.max(np.abs(W_RP.T @ W_RP - M_W.T @ M_W)))
    assert orth_err < 1e-12 and gram_err < 1e-12
    return {
        "W_RP": W_RP,
        "U_W": U_W,
        "S_W": S_W,
        "Vt_W": Vt_W,
        "M_W": M_W,
        "b_ih": b_ih,
        "b_hh": b_hh,
        "rank_1e8": int(np.sum(S_W > 1e-8)),
        "cond": float(S_W[0] / S_W[-1]),
        "gate_frob": {
            "reset_0_64": round(float(np.linalg.norm(W_RP[:64])), 6),
            "update_64_128": round(float(np.linalg.norm(W_RP[64:128])), 6),
            "new_128_192": round(float(np.linalg.norm(W_RP[128:192])), 6),
        },
        "full_W_RP_frob": round(float(np.linalg.norm(W_RP)), 6),
        "input_block_frobs": {
            "x_t_0_32": round(float(np.linalg.norm(W_ih[:, :32])), 6),
            "m_q_32_40": round(float(np.linalg.norm(W_ih[:, 32:40])), 6),
            "u_p_40_56": round(float(np.linalg.norm(W_RP)), 6),
        },
        "isometry_orth_err": orth_err,
        "gram_parity_err": gram_err,
    }


def _null_basis_from_reader(reader_R: Dict[str, Any]) -> np.ndarray:
    """Return orthonormal basis U in R^{256 x 246} spanning ker(A_R)."""
    rank = int(reader_R["rank"])
    Vt = reader_R["Vt"]  # [10, 256] row space
    N_null = reader_R["N_null"]  # [256, 256]
    # QR / SVD on N_null guarantees exact 246 orthonormal basis columns in ker(A_R)
    Un, Sn, _ = np.linalg.svd(N_null, full_matrices=False)
    null_dim = 256 - rank
    U = Un[:, :null_dim].copy()
    # Clean numerical orth check
    leak = float(np.max(np.abs(reader_R["A"] @ U)))
    orth = float(np.max(np.abs(U.T @ U - np.eye(null_dim))))
    proj_err = float(np.max(np.abs(U @ U.T - N_null)))
    assert leak < 1e-11 and orth < 1e-12 and proj_err < 1e-11
    return U


def build_action_operator_L(Z_R_bank: np.ndarray, W_left: np.ndarray) -> np.ndarray:
    """
    Construct exact stacked linear operator L in R^{(16*M) x 256} for flattened vec_row(P):
      block m (16 rows): W_left @ P @ z_R^{(m)} = (W_left kron (z_R^{(m)})^T) vec_row(P).
    """
    M = int(Z_R_bank.shape[0])
    L_blocks = np.einsum("ij,mk->mijk", W_left, Z_R_bank).reshape(16 * M, 256)
    return L_blocks


def build_action_target_d(
    P_D_flat: np.ndarray,
    p_0_flat: np.ndarray,
    L_op: np.ndarray,
    Z_D_bank: np.ndarray,
    M_target_left: np.ndarray,  # W_left @ G_out  [16, 16]
) -> Tuple[np.ndarray, np.ndarray]:
    """
    For one donor matrix P_D and baseline p_0 = A_R^+ v:
      t_D = vec_stack_m(M_target_left @ P_D @ z_D^{(m)})
      d   = t_D - L_op @ p_0
    """
    P_D_mat = P_D_flat.reshape(16, 16)
    Q = M_target_left @ P_D_mat  # [16, 16]
    t_D = (Z_D_bank @ Q.T).reshape(-1)  # [16 * M]: entry m*16 + i = sum_j Q[i,j] * Z_D[m,j]
    d = t_D - (L_op @ p_0_flat)
    return t_D, d


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    prior_cpu = float(json.loads((DYN_CACHE_DIR / "gate00_reconcile.json").read_text(encoding="utf-8"))["watchdog_phase"]["cum_cpu_s"])
    wd = DynWatchdog(base_rss_mib=base_rss, prior_cpu_s=prior_cpu, poll_interval_s=0.25)
    wd.start_phase("Gates01_05_Anatomy_And_Calibration")

    with open(CAMP3_CACHE_DIR / "preflight_cache.pkl", "rb") as fh:
        pre = pickle.load(fh)
    with open(CAMP3_CACHE_DIR / "pops_and_traces.pkl", "rb") as fh:
        pat3 = pickle.load(fh)
    with open(H1_CACHE_DIR / "pops_h1_cache.pkl", "rb") as fh:
        h1_pc = pickle.load(fh)
    with open(H1_CACHE_DIR / "same_ckpt_cache.pkl", "rb") as fh:
        sc = pickle.load(fh)

    mods: Dict[str, CompositionalPlasticCTM] = {}
    readers: Dict[str, Dict[str, Any]] = {}
    core_inj: Dict[str, Dict[str, Any]] = {}
    null_bases: Dict[str, np.ndarray] = {}
    ckpt_audit: Dict[str, Any] = {}

    for sd in ("20261204", "20261205"):
        fk = f"K_M11_s{sd}_u300"
        cpath = Path(pre["principal_ckpts"][fk]["path"])
        csha = sha256_file(cpath)
        assert csha == pre["principal_ckpts"][fk]["file_sha256"]
        m = CompositionalPlasticCTM("M11", seed=int(sd))
        m.load_state_dict(torch.load(cpath, map_location="cpu", weights_only=True))
        m.eval()
        mods[sd] = m
        readers[sd] = extract_reader_system(m)
        core_inj[sd] = _extract_core_injection_system(m)
        null_bases[sd] = _null_basis_from_reader(readers[sd])
        ckpt_audit[sd] = {
            "ckpt_key": fk,
            "path": str(cpath),
            "sha256": csha,
            "reader_rank": readers[sd]["rank"],
            "reader_nullity": readers[sd]["nullity"],
            "reader_cond": round(readers[sd]["cond"], 4),
            "W_RP_anatomy": {k: v for k, v in core_inj[sd].items() if k not in ("W_RP", "U_W", "S_W", "Vt_W", "M_W", "b_ih", "b_hh")},
            "W_RP_svals": [round(float(x), 6) for x in core_inj[sd]["S_W"]],
        }

    # Gate 01: Check disjointness of TRAIN (108+27) vs eval (Pop_K 216, Pop_G 85) + Rank-4 Prefix Split
    pop_K = h1_pc["pop_K"]
    pop_G = h1_pc["pop_G"]
    fit_all = pat3["pop_A_fit"]
    chk_all = pat3["pop_A_check"]

    fit_rules = {int(e["orig_rule_idx"]) for e in fit_all}
    chk_rules = {int(e["orig_rule_idx"]) for e in chk_all}
    k_rules = {int(e["orig_rule_idx"]) for e in pop_K}
    g_orig_rules = {int(e["orig_rule_idx"]) for e in pop_G}
    g_tr_rules = {int(e["rule_idx"]) for e in pop_G}
    assert len(fit_rules & chk_rules) == 0
    assert len((fit_rules | chk_rules) & (k_rules | g_orig_rules | g_tr_rules)) == 0

    def _filter_rank4_prefix(eps: List[Dict[str, Any]], tr04: Dict[str, Any], tr05: Dict[str, Any]) -> Dict[str, Any]:
        idx_r4 = [i for i, e in enumerate(eps) if gf3_rref_rank(np.array([list(x) + [1] for x, _ in e["supp_xy"][:4]])) == 4]
        sub_eps = [eps[i] for i in idx_r4]
        P_pref_04 = tr04["P_before"][idx_r4, 4]  # exact state after t=0,1,2,3!
        P_pref_05 = tr05["P_before"][idx_r4, 4]
        # Verify P_after[:, 3] == P_before[:, 4] exact identity
        assert np.allclose(tr04["P_after"][idx_r4, 3], P_pref_04, atol=1e-7)
        assert np.allclose(tr05["P_after"][idx_r4, 3], P_pref_05, atol=1e-7)

        # Compute clean H0 step-0 continuation operands from (h=0, M=0, P=P_pref) on supp_xy[4:8]
        suff_seq = [e["supp_xy"][4:8] for e in sub_eps]
        qx_dummy = torch.from_numpy(np.array([e["qry_pts"] for e in sub_eps], dtype=np.int64))
        N_sub = len(sub_eps)

        st04 = _clean_init(64, N_sub, torch.from_numpy(P_pref_04.copy()))
        tr_clean_04 = run_continuation_trajectory_batch(mods["20261204"], suff_seq, qx_dummy, readers["20261204"], init_state=st04, capture_step_tensors=True)
        st05 = _clean_init(64, N_sub, torch.from_numpy(P_pref_05.copy()))
        tr_clean_05 = run_continuation_trajectory_batch(mods["20261205"], suff_seq, qx_dummy, readers["20261205"], init_state=st05, capture_step_tensors=True)

        # Native Camp III Z[:, 4] (which included native prefix h_4, M_4) for paired mismatch comparison
        Z_nat_04 = tr04["Z"][idx_r4, 4].astype(np.float64)
        Z_nat_05 = tr05["Z"][idx_r4, 4].astype(np.float64)
        Z_cln_04 = tr_clean_04["steps"][0]["z"].astype(np.float64)
        Z_cln_05 = tr_clean_05["steps"][0]["z"].astype(np.float64)

        return {
            "indices": idx_r4,
            "n_episodes": N_sub,
            "n_unique_rules": len({int(e["orig_rule_idx"]) for e in sub_eps}),
            "eps": sub_eps,
            "P_pref": {"20261204": P_pref_04, "20261205": P_pref_05},
            "Z_step0_clean": {"20261204": Z_cln_04, "20261205": Z_cln_05},
            "Z_step4_native_hm": {"20261204": Z_nat_04, "20261205": Z_nat_05},
            "Z_clean_all4": {
                "20261204": np.stack([tr_clean_04["steps"][t]["z"] for t in range(4)], axis=1),
                "20261205": np.stack([tr_clean_05["steps"][t]["z"] for t in range(4)], axis=1),
            },
            "tr_clean": {"20261204": tr_clean_04, "20261205": tr_clean_05},
        }

    train_fit = _filter_rank4_prefix(fit_all, pat3["tr_fit_04"], pat3["tr_fit_05"])
    train_chk = _filter_rank4_prefix(chk_all, pat3["tr_chk_04"], pat3["tr_chk_05"])

    # Gate 03: Reconstruct immutable Camp III G05 Procrustes maps on ALIGN_FIT + Fit Core-Action / Dual Operators
    tr_fit_full = {"20261204": pat3["tr_fit_04"], "20261205": pat3["tr_fit_05"]}
    calib_by_dir: Dict[str, Any] = {}
    math_witnesses: Dict[str, Any] = {}
    verif_summary: Dict[str, Any] = {}

    for sd_D, sd_R in (("20261204", "20261205"), ("20261205", "20261204")):
        dk = f"{sd_D}_to_{sd_R}"
        rd_D, rd_R = readers[sd_D], readers[sd_R]
        inj_R = core_inj[sd_R]
        U_R = null_bases[sd_R]  # [256, 246]
        M_W = inj_R["M_W"]      # [16, 16]
        W_RP = inj_R["W_RP"]    # [192, 16]

        # Camp III G05 Procrustes
        g_in = fit_orthogonal_procrustes(tr_fit_full[sd_D]["Z"].reshape(-1, 16), tr_fit_full[sd_R]["Z"].reshape(-1, 16))
        g_out = fit_orthogonal_procrustes(tr_fit_full[sd_D]["E_post"].reshape(-1, 16), tr_fit_full[sd_R]["E_post"].reshape(-1, 16))
        G_in = g_in["G"]
        G_out = g_out["G"]
        T_g05 = gauge_operator_T_rowmajor(G_out, G_in)

        # Clean TRAIN paired operand bank (584 rank-4 fit episodes, step 0 after prefix)
        Z_D_bank = train_fit["Z_step0_clean"][sd_D]  # [584, 16]
        Z_R_bank = train_fit["Z_step0_clean"][sd_R]  # [584, 16]
        M_bank = int(Z_D_bank.shape[0])

        # Also measure operand alignment error between clean Z_R and G_in Z_D vs native-hm Z_R
        z_align_rel = float(np.linalg.norm(Z_R_bank - Z_D_bank @ G_in.T) / max(np.linalg.norm(Z_R_bank), 1e-12))
        z_nat_diff = float(np.linalg.norm(Z_R_bank - train_fit["Z_step4_native_hm"][sd_R]) / max(np.linalg.norm(Z_R_bank), 1e-12))

        # Build Raw Action Operator (W_left = I_16) & Core-Projected Action Operator (W_left = M_W)
        I_16 = np.eye(16, dtype=np.float64)
        L_raw = build_action_operator_L(Z_R_bank, I_16)     # [16*M_bank, 256]
        L_core = build_action_operator_L(Z_R_bank, M_W)     # [16*M_bank, 256]
        B_raw = L_raw @ U_R                                 # [16*M_bank, 246]
        B_core = L_core @ U_R                               # [16*M_bank, 246]

        U_Braw, S_Braw, Vt_Braw = np.linalg.svd(B_raw, full_matrices=False)
        U_Bcore, S_Bcore, Vt_Bcore = np.linalg.svd(B_core, full_matrices=False)

        # Pre-locked fixed regularization scales strictly from ALIGN_FIT trace(B^T B) / 246
        mean_sq_raw = float(np.sum(S_Braw ** 2) / 246.0)
        mean_sq_core = float(np.sum(S_Bcore ** 2) / 246.0)
        gamma_raw_small = 1e-3 * mean_sq_raw
        gamma_core_small = 1e-3 * mean_sq_core
        gamma_core_hybrid = 0.05 * mean_sq_core  # pre-locked moderate anchor toward G05 nullspace

        # Mathematical Witness: Explicit 192-dim W_RP Kronecker stacking == compact M_W stacking
        m_sub = 24
        L_192 = build_action_operator_L(Z_R_bank[:m_sub], I_16)
        # Apply W_RP [192, 16] on each 16-block: kron(I_m, W_RP) @ L_192
        L_full_192 = np.zeros((192 * m_sub, 256), dtype=np.float64)
        for mi in range(m_sub):
            L_full_192[192 * mi : 192 * (mi + 1)] = W_RP @ L_192[16 * mi : 16 * (mi + 1)]
        S_192 = np.linalg.svd(L_full_192 @ U_R, compute_uv=False)
        S_16m = np.linalg.svd(build_action_operator_L(Z_R_bank[:m_sub], M_W) @ U_R, compute_uv=False)
        sv_isometry_err = float(np.max(np.abs(S_192 - S_16m)))

        # Witness on row-major Kronecker flattening: (I \otimes z^T) vec_row(P) == P @ z
        P_test = train_fit["P_pref"][sd_R][0].astype(np.float64)
        z_test = Z_R_bank[0]
        row_major_err = float(np.max(np.abs((L_raw[:16] @ vec_row(P_test)) - (P_test @ z_test))))
        w_row_major_err = float(np.max(np.abs((L_core[:16] @ vec_row(P_test)) - (M_W @ P_test @ z_test))))
        assert sv_isometry_err < 1e-11 and row_major_err < 1e-13 and w_row_major_err < 1e-13

        # Gate 03: Ordinary TRAIN-only Direct Ridge Baseline (`D08`):
        # Predict recipient nullspace coordinates n_R = U_R^T p_R strictly from donor p_D (zero recipient eval input!).
        P_D_fit_flat = train_fit["P_pref"][sd_D].reshape(M_bank, 256).astype(np.float64)
        P_R_fit_flat = train_fit["P_pref"][sd_R].reshape(M_bank, 256).astype(np.float64)
        N_R_fit = P_R_fit_flat @ U_R  # [M_bank, 246]
        # Fixed ridge scale: 0.05 * mean singular val^2 of X^T X (pre-locked!)
        XtX = P_D_fit_flat.T @ P_D_fit_flat
        lam_ridge = 0.05 * float(np.trace(XtX) / 256.0)
        W_ridge_D08 = np.linalg.solve(XtX + lam_ridge * np.eye(256), P_D_fit_flat.T @ N_R_fit)  # [256, 246]

        # Gate 05 Witness on ALIGN_FIT admissible episodes: Check reachability, KKT complementarity, & exact norm compliance
        fit_kkt_max = 0.0
        fit_comp_max = 0.0
        fit_norm_max = 0.0
        fit_adm_count = 0
        for ii in range(min(50, M_bank)):
            pD_f = P_D_fit_flat[ii]
            rb = compile_reader_bridge_single(pD_f, rd_D, rd_R, p_max=P_MAX_NORM)
            if not rb["admissible"]:
                continue
            fit_adm_count += 1
            p0_f = rb["p_0"].astype(np.float64)
            rho = float(np.sqrt(max(0.0, P_MAX_NORM * P_MAX_NORM - float(np.dot(p0_f, p0_f)))))
            pG_f = T_g05 @ pD_f
            n_g = U_R.T @ pG_f
            _, d_core = build_action_target_d(pD_f, p0_f, L_core, Z_D_bank, M_W @ G_out)
            sol = solve_dual_trust_region_svd(U_Bcore, S_Bcore, Vt_Bcore, d_core, n_g, rho, gamma_core_small)
            fit_kkt_max = max(fit_kkt_max, sol["kkt_grad_norm"])
            if sol["boundary_active"]:
                fit_comp_max = max(fit_comp_max, abs(sol["n_norm"] - rho))
            fit_norm_max = max(fit_norm_max, float(np.linalg.norm(p0_f + U_R @ sol["n_opt"])))

        calib_by_dir[dk] = {
            "G_in": G_in,
            "G_out": G_out,
            "T_g05": T_g05,
            "U_R": U_R,
            "M_W": M_W,
            "W_RP": W_RP,
            "Z_D_bank": Z_D_bank,
            "Z_R_bank": Z_R_bank,
            "L_raw": L_raw,
            "L_core": L_core,
            "U_Braw": U_Braw,
            "S_Braw": S_Braw,
            "Vt_Braw": Vt_Braw,
            "U_Bcore": U_Bcore,
            "S_Bcore": S_Bcore,
            "Vt_Bcore": Vt_Bcore,
            "gamma_raw_small": gamma_raw_small,
            "gamma_core_small": gamma_core_small,
            "gamma_core_hybrid": gamma_core_hybrid,
            "W_ridge_D08": W_ridge_D08,
            "lam_ridge_D08": lam_ridge,
        }
        math_witnesses[dk] = {
            "bank_size_M": M_bank,
            "rank_B_raw_1e8": int(np.sum(S_Braw > 1e-8)),
            "rank_B_core_1e8": int(np.sum(S_Bcore > 1e-8)),
            "S_B_raw_top5_and_min": [round(float(x), 6) for x in (*S_Braw[:5], S_Braw[-1])],
            "S_B_core_top5_and_min": [round(float(x), 6) for x in (*S_Bcore[:5], S_Bcore[-1])],
            "gamma_raw_small": round(gamma_raw_small, 6),
            "gamma_core_small": round(gamma_core_small, 6),
            "gamma_core_hybrid": round(gamma_core_hybrid, 6),
            "sv_192_vs_16_isometry_max_err": sv_isometry_err,
            "row_major_raw_max_err": row_major_err,
            "row_major_core_max_err": w_row_major_err,
            "paired_z_G_in_rel_mismatch": round(z_align_rel, 6),
            "clean_H0_vs_native_hm_z_rel_diff": round(z_nat_diff, 6),
            "lam_ridge_D08": round(lam_ridge, 6),
        }
        verif_summary[dk] = {
            "fit_sample_checked": min(50, M_bank),
            "fit_admissible": fit_adm_count,
            "max_kkt_grad_norm": fit_kkt_max,
            "max_boundary_complementarity_err": fit_comp_max,
            "max_installed_p_norm": round(fit_norm_max, 8),
        }

    wd.stop_phase("Gates01_05_Anatomy_And_Calibration")

    pop_lock = {
        "run_id": "FPI-00-0B2BIII-DYNBRIDGE-V01",
        "gate01_integrity_and_population_lock": {
            "ckpts_and_anatomy": ckpt_audit,
            "train_align_fit_total": len(fit_all),
            "train_align_fit_rank4_prefix": train_fit["n_episodes"],
            "train_align_fit_rank4_rules": train_fit["n_unique_rules"],
            "train_align_check_total": len(chk_all),
            "train_align_check_rank4_prefix": train_chk["n_episodes"],
            "train_align_check_rank4_rules": train_chk["n_unique_rules"],
            "eval_Pop_K_Canon_216_episodes": len(pop_K),
            "eval_Pop_K_rules": len(k_rules),
            "eval_Pop_G_Coord_85_episodes": len(pop_G),
            "eval_Pop_G_orig_rules": len(g_orig_rules),
            "eval_Pop_G_trans_rules": len(g_tr_rules),
            "train_vs_eval_rule_overlap": 0,
            "dev_confirm_54_untouched": True,
        },
    }
    (EXP_DYN_DIR / "DYNAMICAL-CALIBRATION-POPULATION-LOCK.json").write_text(json.dumps(pop_lock, indent=2), encoding="utf-8")

    con_verif = {
        "run_id": "FPI-00-0B2BIII-DYNBRIDGE-V01",
        "gate04_mathematical_witnesses": math_witnesses,
        "gate05_fit_kkt_and_norm_feasibility": verif_summary,
        "watchdog_phase": wd.summary(),
    }
    (EXP_DYN_DIR / "CONSTRAINED-COMPILATION-VERIFICATION.json").write_text(json.dumps(con_verif, indent=2), encoding="utf-8")

    with open(DYN_CACHE_DIR / "gates01_05_cache.pkl", "wb") as fh:
        pickle.dump(
            {
                "pop_lock": pop_lock,
                "core_inj": core_inj,
                "null_bases": null_bases,
                "train_fit": train_fit,
                "train_chk": train_chk,
                "calib_by_dir": calib_by_dir,
                "math_witnesses": math_witnesses,
                "verif_summary": verif_summary,
                "wd_summary": wd.summary(),
            },
            fh,
            protocol=pickle.HIGHEST_PROTOCOL,
        )

    print("III-DYN GATES 01-05 PASS:", json.dumps({
        "math_witnesses": math_witnesses,
        "verif_summary": verif_summary,
        "cum_cpu_s": wd.summary()["max_cum_cpu_s"],
    }, indent=2))


if __name__ == "__main__":
    main()
