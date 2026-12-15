"""
FPI-00 Stage 0B.2B-III-DYN · Gates 06-07:
  - Implement Dual-Interface / Core-Coupled / Direct-Ridge Constrained Compilation Batch Function
    covering D01 (G09), D02 (G10), D03 (G05), D04 (Dual Raw), D05 (Dual Core-Proj), D06 (Core-Coupled Hybrid),
    plus gamma=0 min-norm diagnostic & D08 (Direct TRAIN Ridge).
  - Run Gate 07 Pre-Evaluation Core-Action Qualification Check strictly on disjoint `ALIGN_CHECK` (115 rank-4 episodes,
    27 TRAIN rules): requires >= 10% relative core-action residual reduction vs D02 (G10 Hybrid) on admissible check pairs.
  - Also measures actual step-0 closed-loop hidden-state deviation `||h_1(arm) - h_1(Recip_Clean_P)||` on ALIGN_CHECK.

Outputs:
  - DYN_CACHE_DIR / gates06_07_qualify.json & gates06_07_cache.pkl
"""
from __future__ import annotations

import json
import pickle
import sys
from pathlib import Path
from typing import Any, Dict, List, Tuple

import dyn_core  # noqa: F401 - MUST precede numpy/torch!
import numpy as np
import torch

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

from dyn_core import (  # noqa: E402
    CAMP3_CACHE_DIR,
    DYN_CACHE_DIR,
    H0_PROB_TOL,
    P_MAX_NORM,
    DynWatchdog,
    eval_clean_p_only_query,
    extract_reader_system,
    solve_dual_trust_region_svd,
)
from run_dyn_gates01_05_anatomy_calib import build_action_target_d  # noqa: E402
from camp3_core import compile_hybrid_bridge_single, compile_reader_bridge_single  # noqa: E402
from comp_pilot_models import CompositionalPlasticCTM  # noqa: E402
from e2op_pilot_env import encode_e2op_event, public_addr_idx  # noqa: E402
from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from run_h1_gates08_12_same_host import _clean_init  # noqa: E402


def compile_dual_arm_batch(
    P_D_batch: np.ndarray,  # [N, 16, 16]
    rd_D: Dict[str, Any],
    rd_R: Dict[str, Any],
    calib: Dict[str, Any],
    arm_kind: str,
) -> Dict[str, Any]:
    """
    Deterministic per-payload linear algebra compiler using ONLY frozen TRAIN calibration (`calib`) and `P_D`:
      arm_kind in:
        - "D01_G09": min-norm reader bridge p_0
        - "D02_G10": norm-constrained hybrid G10
        - "D03_G05": raw T_g05 @ p_D (no H0 projection)
        - "D04_Dual_Raw": unweighted Pz trust-region SVD (anchor n_g=0, gamma_raw_small)
        - "D04_Dual_Raw_Gamma0": unweighted Pz trust-region SVD (gamma=0 min-norm diag)
        - "D05_Dual_Core": core-projected W_{R,P} Pz trust-region SVD (anchor n_g=0, gamma_core_small)
        - "D05_Dual_Core_Gamma0": core-projected W_{R,P} Pz trust-region SVD (gamma=0 min-norm diag)
        - "D06_Core_Hybrid": core-projected W_{R,P} Pz trust-region SVD anchored at n_g = U_R^T p_gauge (gamma_core_hybrid)
        - "D08_Direct_Ridge": TRAIN-fitted linear predictor W_ridge_D08 @ p_D projected to ||n|| <= rho
    Never performs silent clipping to repair ||p_0|| > 4.0 (`admissible == False -> zero empty fallback`).
    Applies tiny 1e-6 nullspace-only FP32 rounding guard ONLY if exact boundary ||p_64|| == 4.0 rounds to 4.0000001 in FP32.
    """
    N = int(P_D_batch.shape[0])
    P_out = np.zeros((N, 16, 16), dtype=np.float32)
    adm_mask = np.zeros(N, dtype=bool)
    p0_norms = np.zeros(N, dtype=np.float64)
    p_out_norms = np.zeros(N, dtype=np.float64)
    n_norms = np.zeros(N, dtype=np.float64)
    mu_kkts = np.zeros(N, dtype=np.float64)
    boundary_hits = 0
    fp32_guard_hits = 0

    U_R = calib["U_R"]
    T_g05 = calib["T_g05"]
    G_out = calib["G_out"]
    M_W = calib["M_W"]
    Z_D_bank = calib["Z_D_bank"]
    L_raw = calib["L_raw"]
    L_core = calib["L_core"]

    for i in range(N):
        pD_f = P_D_batch[i].reshape(256).astype(np.float64)
        pG_f = T_g05 @ pD_f
        if arm_kind == "D03_G05":
            P_out[i] = pG_f.reshape(16, 16).astype(np.float32)
            adm_mask[i] = bool(np.linalg.norm(pG_f) <= P_MAX_NORM)
            p_out_norms[i] = float(np.linalg.norm(P_out[i]))
            continue

        rb = compile_reader_bridge_single(pD_f, rd_D, rd_R, p_max=P_MAX_NORM)
        p0_norms[i] = float(rb["p_0_norm"])
        if not rb["admissible"]:
            # Admissibility is identical across D01, D02, D04, D05, D06, D08 (||p_0|| <= 4.0 & reachable)
            continue
        adm_mask[i] = True
        p0_f = rb["p_0"].astype(np.float64)

        if arm_kind == "D01_G09":
            p_final = p0_f
        elif arm_kind == "D02_G10":
            hb = compile_hybrid_bridge_single(pD_f, pG_f, rd_D, rd_R, p_max=P_MAX_NORM)
            p_final = hb["p_hybrid"].astype(np.float64)
            n_norms[i] = hb["null_norm_kept"]
            if hb["null_scale"] < 1.0 - 1e-9:
                boundary_hits += 1
        elif arm_kind == "D08_Direct_Ridge":
            rho = float(np.sqrt(max(0.0, P_MAX_NORM * P_MAX_NORM - float(np.dot(p0_f, p0_f)))))
            n_hat = calib["W_ridge_D08"].T @ pD_f
            nh_norm = float(np.linalg.norm(n_hat))
            if nh_norm > rho and nh_norm > 1e-12:
                n_hat = n_hat * (rho / nh_norm)
                boundary_hits += 1
            n_norms[i] = float(np.linalg.norm(n_hat))
            p_final = p0_f + U_R @ n_hat
        else:
            rho = float(np.sqrt(max(0.0, P_MAX_NORM * P_MAX_NORM - float(np.dot(p0_f, p0_f)))))
            n_g = np.zeros(U_R.shape[1], dtype=np.float64)
            if arm_kind in ("D04_Dual_Raw", "D04_Dual_Raw_Gamma0"):
                _, d = build_action_target_d(pD_f, p0_f, L_raw, Z_D_bank, G_out)
                gam = calib["gamma_raw_small"] if arm_kind == "D04_Dual_Raw" else 0.0
                sol = solve_dual_trust_region_svd(calib["U_Braw"], calib["S_Braw"], calib["Vt_Braw"], d, n_g, rho, gam)
            elif arm_kind in ("D05_Dual_Core", "D05_Dual_Core_Gamma0", "D06_Core_Hybrid"):
                _, d = build_action_target_d(pD_f, p0_f, L_core, Z_D_bank, M_W @ G_out)
                if arm_kind == "D05_Dual_Core":
                    gam = calib["gamma_core_small"]
                elif arm_kind == "D05_Dual_Core_Gamma0":
                    gam = 0.0
                else:
                    gam = calib["gamma_core_hybrid"]
                    n_g = U_R.T @ pG_f
                sol = solve_dual_trust_region_svd(calib["U_Bcore"], calib["S_Bcore"], calib["Vt_Bcore"], d, n_g, rho, gam)
            else:
                raise ValueError(f"Unknown arm_kind: {arm_kind}")

            n_opt = sol["n_opt"]
            n_norms[i] = sol["n_norm"]
            mu_kkts[i] = sol["mu_kkt"]
            if sol["boundary_active"]:
                boundary_hits += 1
            p_final = p0_f + U_R @ n_opt

        # Guard purely against FP32 rounding pushing ||p||_fp32 slightly > 4.0 while preserving p_0 component
        p_f32 = p_final.astype(np.float32)
        if float(np.linalg.norm(p_f32)) > P_MAX_NORM:
            n_part = p_final - p0_f
            if float(np.linalg.norm(n_part)) > 1e-12:
                p_final = p0_f + (1.0 - 1e-5) * n_part
                p_f32 = p_final.astype(np.float32)
                fp32_guard_hits += 1
        assert float(np.linalg.norm(p_f32)) <= P_MAX_NORM + 1e-7
        P_out[i] = p_f32.reshape(16, 16)
        p_out_norms[i] = float(np.linalg.norm(p_f32))

    return {
        "P": P_out,
        "adm_mask": adm_mask,
        "n_admitted": int(np.sum(adm_mask)),
        "p0_norms": p0_norms,
        "p_out_norms": p_out_norms,
        "n_norms": n_norms,
        "mu_kkts": mu_kkts,
        "boundary_hits": boundary_hits,
        "fp32_guard_hits": fp32_guard_hits,
    }


def _first_step_hidden_probe(
    mod_R: CompositionalPlasticCTM,
    eps_sub: List[Dict[str, Any]],
    P_installed: np.ndarray,  # [N, 16, 16]
) -> Tuple[np.ndarray, np.ndarray]:
    """Run clean H0 1st continuation step (step 4 of supp_xy) and return (h1 [N,64], p_src [N,3])."""
    N = len(eps_sub)
    X_0 = np.stack([encode_e2op_event(e["supp_xy"][4][0], is_query=False, ctx_id=0) for e in eps_sub], axis=0)
    A_0 = np.array([public_addr_idx(e["supp_xy"][4][0]) for e in eps_sub], dtype=np.int64)
    xt = torch.from_numpy(X_0)
    at = torch.from_numpy(A_0)
    ct = torch.zeros(N, dtype=torch.long)
    core = mod_R.core
    st = _clean_init(64, N, torch.from_numpy(P_installed.astype(np.float32)))
    h = st["h"]
    M_payload = st["M_payload"]
    M_meta = st["M_meta"]
    P_blocks = st["P_blocks"]
    with torch.no_grad():
        obs_v = core.m_write_obs(torch.cat([h, xt], dim=-1))
        M_payload, M_meta = core.write_M_slot(M_payload, M_meta, at, torch.ones(N, dtype=torch.bool), obs_v, is_fb=False)
        lg_src, h1, _, _, _ = core.infer_step(xt, at, ct, h, M_payload, P_blocks)
        p_src = torch.softmax(lg_src, dim=-1)
    return h1.numpy().astype(np.float64), p_src.numpy().astype(np.float64)


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    with open(DYN_CACHE_DIR / "gates01_05_cache.pkl", "rb") as fh:
        g05c = pickle.load(fh)
    with open(CAMP3_CACHE_DIR / "preflight_cache.pkl", "rb") as fh:
        pre = pickle.load(fh)

    prior_cpu = float(g05c["wd_summary"]["max_cum_cpu_s"])
    wd = DynWatchdog(base_rss_mib=base_rss, prior_cpu_s=prior_cpu, poll_interval_s=0.25)
    wd.start_phase("Gates06_07_ALIGN_CHECK_Qualification")

    mods: Dict[str, CompositionalPlasticCTM] = {}
    readers: Dict[str, Any] = {}
    for sd in ("20261204", "20261205"):
        m = CompositionalPlasticCTM("M11", seed=int(sd))
        m.load_state_dict(torch.load(pre["principal_ckpts"][f"K_M11_s{sd}_u300"]["path"], map_location="cpu", weights_only=True))
        m.eval()
        mods[sd] = m
        readers[sd] = extract_reader_system(m)

    chk = g05c["train_chk"]
    chk_eps = chk["eps"]
    qx_chk = torch.from_numpy(np.array([e["qry_pts"] for e in chk_eps], dtype=np.int64))
    arms_to_check = (
        "D01_G09",
        "D02_G10",
        "D03_G05",
        "D04_Dual_Raw",
        "D04_Dual_Raw_Gamma0",
        "D05_Dual_Core",
        "D05_Dual_Core_Gamma0",
        "D06_Core_Hybrid",
        "D08_Direct_Ridge",
    )

    check_report: Dict[str, Any] = {}
    qual_pass_by_dir: Dict[str, Dict[str, bool]] = {}

    for sd_D, sd_R in (("20261204", "20261205"), ("20261205", "20261204")):
        dk = f"{sd_D}_to_{sd_R}"
        cal = g05c["calib_by_dir"][dk]
        rd_D, rd_R = readers[sd_D], readers[sd_R]
        mod_R = mods[sd_R]
        G_out = cal["G_out"]
        W_RP = cal["W_RP"]  # [192, 16]

        P_D_chk = chk["P_pref"][sd_D].astype(np.float64)  # [115, 16, 16]
        P_R_chk = chk["P_pref"][sd_R].astype(np.float64)
        Z_D_chk = chk["Z_step0_clean"][sd_D]            # [115, 16]
        Z_R_chk = chk["Z_step0_clean"][sd_R]            # [115, 16]
        N_chk = len(chk_eps)

        # Recipient clean P step-0 hidden baseline
        h1_R_clean, psrc_R_clean = _first_step_hidden_probe(mod_R, chk_eps, P_R_chk)

        # First run D01 to fix joint admissibility mask
        c01 = compile_dual_arm_batch(P_D_chk, rd_D, rd_R, cal, "D01_G09")
        adm = c01["adm_mask"]
        adm_idx = np.where(adm)[0]
        _, _, qp_01 = eval_clean_p_only_query(mod_R, torch.from_numpy(c01["P"]), qx_chk)

        # Target denominator over disjoint ALIGN_CHECK paired operands and full Check bank
        t_pair_raw = np.einsum("ij,njk,nk->ni", G_out, P_D_chk, Z_D_chk)     # [115, 16]
        t_pair_core = t_pair_raw @ W_RP.T                                    # [115, 192]
        t_nat_R_core = np.einsum("njk,nk->nj", P_R_chk, Z_R_chk) @ W_RP.T    # [115, 192]
        den_pair_raw = float(np.sqrt(np.mean(np.sum(t_pair_raw[adm_idx] ** 2, axis=-1))))
        den_pair_core = float(np.sqrt(np.mean(np.sum(t_pair_core[adm_idx] ** 2, axis=-1))))
        den_nat_core = float(np.sqrt(np.mean(np.sum(t_nat_R_core[adm_idx] ** 2, axis=-1))))

        # All-115 check bank cross-product targets [n_ep, m_chk, 16/192]
        t_bank_raw = np.einsum("ij,njk,mk->nmi", G_out, P_D_chk[adm_idx], Z_D_chk)  # [N_adm, 115, 16]
        t_bank_core = t_bank_raw @ W_RP.T                                           # [N_adm, 115, 192]
        den_bank_core = float(np.sqrt(np.mean(np.sum(t_bank_core ** 2, axis=-1))))

        arm_metrics: Dict[str, Any] = {}
        for ak in arms_to_check:
            comp = compile_dual_arm_batch(P_D_chk, rd_D, rd_R, cal, ak)
            P_c = comp["P"].astype(np.float64)
            if ak != "D03_G05":
                assert np.array_equal(comp["adm_mask"], adm)
                _, _, qp_a = eval_clean_p_only_query(mod_R, torch.from_numpy(comp["P"]), qx_chk)
                h0_diff = float(torch.max(torch.abs(qp_a[adm_idx] - qp_01[adm_idx])).item())
                assert h0_diff <= H0_PROB_TOL
            else:
                h0_diff = None

            # Paired Check (same episode z_R[i], z_D[i])
            act_pair_raw = np.einsum("njk,nk->nj", P_c, Z_R_chk)
            act_pair_core = act_pair_raw @ W_RP.T
            rms_pair_raw = float(np.sqrt(np.mean(np.sum((act_pair_raw[adm_idx] - t_pair_raw[adm_idx]) ** 2, axis=-1))))
            rms_pair_core = float(np.sqrt(np.mean(np.sum((act_pair_core[adm_idx] - t_pair_core[adm_idx]) ** 2, axis=-1))))
            rms_nat_core = float(np.sqrt(np.mean(np.sum((act_pair_core[adm_idx] - t_nat_R_core[adm_idx]) ** 2, axis=-1))))

            # Bank Check (all 115 disjoint Check operands)
            act_bank_raw = np.einsum("njk,mk->nmj", P_c[adm_idx], Z_R_chk)
            act_bank_core = act_bank_raw @ W_RP.T
            rms_bank_core = float(np.sqrt(np.mean(np.sum((act_bank_core - t_bank_core) ** 2, axis=-1))))

            # Closed-loop step-0 hidden state error vs native Recipient Clean P
            h1_a, psrc_a = _first_step_hidden_probe(mod_R, chk_eps, comp["P"])
            h1_err_vs_R = float(np.sqrt(np.mean(np.sum((h1_a[adm_idx] - h1_R_clean[adm_idx]) ** 2, axis=-1))))
            psrc_tv_vs_R = float(np.mean(0.5 * np.sum(np.abs(psrc_a[adm_idx] - psrc_R_clean[adm_idx]), axis=-1)))

            arm_metrics[ak] = {
                "n_admitted": comp["n_admitted"],
                "h0_max_prob_diff": h0_diff,
                "mean_p_out_norm": round(float(np.mean(comp["p_out_norms"][adm_idx])), 6),
                "mean_null_norm": round(float(np.mean(comp["n_norms"][adm_idx])), 6),
                "boundary_hits": comp["boundary_hits"],
                "fp32_guard_hits": comp["fp32_guard_hits"],
                "pair_raw_pz_rms": round(rms_pair_raw, 6),
                "pair_raw_pz_rel": round(rms_pair_raw / max(den_pair_raw, 1e-12), 6),
                "pair_core_W_rms": round(rms_pair_core, 6),
                "pair_core_W_rel": round(rms_pair_core / max(den_pair_core, 1e-12), 6),
                "bank_core_W_rms": round(rms_bank_core, 6),
                "bank_core_W_rel": round(rms_bank_core / max(den_bank_core, 1e-12), 6),
                "native_R_core_W_rms": round(rms_nat_core, 6),
                "native_R_core_W_rel": round(rms_nat_core / max(den_nat_core, 1e-12), 6),
                "step0_h1_err_vs_R_clean": round(h1_err_vs_R, 6),
                "step0_psrc_tv_vs_R_clean": round(psrc_tv_vs_R, 6),
            }

        # Predeclared Gate 07 Qualification Criterion: >= 10% relative reduction in Check core-action residual vs D02 (G10 Hybrid)
        base_core_bank = arm_metrics["D02_G10"]["bank_core_W_rms"]
        base_core_pair = arm_metrics["D02_G10"]["pair_core_W_rms"]
        red_vs_d02: Dict[str, Any] = {}
        qual_pass_by_dir[dk] = {}
        for ak in ("D04_Dual_Raw", "D05_Dual_Core", "D06_Core_Hybrid", "D08_Direct_Ridge"):
            r_bank = (base_core_bank - arm_metrics[ak]["bank_core_W_rms"]) / max(base_core_bank, 1e-12)
            r_pair = (base_core_pair - arm_metrics[ak]["pair_core_W_rms"]) / max(base_core_pair, 1e-12)
            red_vs_d02[ak] = {
                "bank_core_rel_reduction_vs_D02": round(float(r_bank), 6),
                "pair_core_rel_reduction_vs_D02": round(float(r_pair), 6),
                "passes_10pct_bank": bool(r_bank >= 0.10),
                "passes_10pct_pair": bool(r_pair >= 0.10),
            }
            qual_pass_by_dir[dk][ak] = bool(r_bank >= 0.10)

        check_report[dk] = {
            "n_chk": N_chk,
            "n_admitted": int(len(adm_idx)),
            "arms": arm_metrics,
            "gate07_reduction_vs_D02_G10": red_vs_d02,
        }

    wd.stop_phase("Gates06_07_ALIGN_CHECK_Qualification")
    out = {
        "run_id": "FPI-00-0B2BIII-DYNBRIDGE-V01",
        "gate07_threshold": ">= 0.10 relative core-action residual reduction vs D02_G10 on ALIGN_CHECK",
        "qual_pass_summary": qual_pass_by_dir,
        "by_direction": check_report,
        "watchdog_phase": wd.summary(),
    }
    (DYN_CACHE_DIR / "gates06_07_qualify.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    print("III-DYN GATES 06-07 ALIGN_CHECK:", json.dumps({
        "qual_pass_summary": qual_pass_by_dir,
        "reductions": {dk: v["gate07_reduction_vs_D02_G10"] for dk, v in check_report.items()},
        "key_arms": {
            dk: {
                ak: {k: v["arms"][ak][k] for k in ("mean_p_out_norm", "pair_raw_pz_rel", "pair_core_W_rel", "bank_core_W_rel", "native_R_core_W_rel", "step0_h1_err_vs_R_clean")}
                for ak in ("D01_G09", "D02_G10", "D03_G05", "D04_Dual_Raw", "D05_Dual_Core", "D06_Core_Hybrid", "D08_Direct_Ridge")
            }
            for dk, v in check_report.items()
        },
        "cum_cpu_s": wd.summary()["max_cum_cpu_s"],
    }, indent=2))


if __name__ == "__main__":
    main()
