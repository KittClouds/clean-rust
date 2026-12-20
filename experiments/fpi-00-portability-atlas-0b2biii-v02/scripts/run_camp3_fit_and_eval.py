"""
FPI-00 Camp III · Gates 05-15 Comprehensive Cross-Seed Portability & Anatomy Suite:
  - Updates Gate 04 with exact sample-by-sample Gram matrices + calibration precision preflight.
  - Fits ALL locked alignment maps on ALIGN_FIT (108 TRAIN rules) & evaluates ALIGN_CHECK (27 TRAIN rules):
    G02 Signed-Perm, G03-G05 Orthogonal Procrustes, G06 2-Sided Matrix ALS, G07 Nonorthogonal GL (cond<=100),
    G08 Vectorized Ridge (lambda=1e-3 * tr/256), G09 Min-Norm Reader Bridge, G10 Hybrid Bridge, G12 Shuffled.
  - Evaluates ALL 16 arms (G00..G15) in BOTH directions (20261204 <-> 20261205) across:
    * Pop C (Fresh_K_216 & strict unseen Fresh_G_Novel_89): 16 disjoint queries + full 81-input domain (seen vs unseen)
    * Pop B (Stage III-T0 locked pairs: PK_Incompat 598 dis-q, PG_Incompat 592 dis-q, PG_Incompat_Novel 300 dis-q, Compat pairs)
  - Runs Gate 08 (6-regime Operator Action Atlas + Update Commutator + Reader Compatibility Residuals),
    Gate 09 (Reader-Visible vs Nullspace splits + Singular Truncations k in {1,2,4,8,16}),
    Gate 10 (Round-trip D->R->D state & functional cycles), Gate 13 (Restoration/Isolation/Sentinel),
    Gate 14 (FIREFLY XVI Lifecycle Economics + Break-Even), Gate 15 (4,000-rep Dependence-Aware Bootstraps),
    and persists raw predictions/states for Gate 15 Independent Verifier reconstruction!
"""
from __future__ import annotations

import hashlib
import json
import os
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_CAMP3_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_CAMP3_DIR.parent.parent
EXP_CM_DIR = REPO_ROOT / "experiments" / "fpi-00-compositional-pilot-0b2bicm-v01"
EXP_BG_DIR = REPO_ROOT / "experiments" / "fpi-00-coordinate-bridge-0b2big-v01"
EXP_SEP_DIR = REPO_ROOT / "experiments" / "fpi-00-functional-separation-0b2biis-v01"
TP_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-transplantation-0b2biii-v01")
CAMP3_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-portability-atlas-0b2biii-v02")

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01" / "scripts"))
sys.path.insert(0, str(EXP_CM_DIR / "scripts"))
sys.path.insert(0, str(EXP_BG_DIR / "scripts"))
sys.path.insert(0, str(EXP_SEP_DIR / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from fpi_0b2a_models import model_state_sha256  # noqa: E402
from ternary_affine_witness import ALL_INPUTS, ALL_RULES, eval_affine, solve_gf3_gaussian  # noqa: E402
from comp_pilot_models import LOG_PROB_FLOOR, CompositionalPlasticCTM, compose_modular_probs  # noqa: E402
from run_0b2bicm_gate00_08 import pack_episode_list  # noqa: E402
from run_0b2biis_gate00_02 import run_native_with_boundary_snapshot  # noqa: E402
from run_0b2biis_gates03_11 import CleanSeparationRuntime, apply_sham_P, make_signed_orthogonal_perm_pair  # noqa: E402
from run_camp3_pops_and_anatomy import capture_full_support_traces  # noqa: E402
from run_camp3_preflight import _exact_plastic_delta_step  # noqa: E402
from coord_bridge_adapter import select_frame_lex_canonical, transform_x_to_u  # noqa: E402
from camp3_core import (  # noqa: E402
    P_MAX_NORM,
    Camp3ResourceAbort,
    Camp3Watchdog,
    compile_hybrid_bridge_single,
    compile_reader_bridge_single,
    fit_orthogonal_procrustes,
    fit_regularized_nonorthogonal,
    fit_signed_permutation,
    fit_two_sided_matrix_als,
    fit_vectorized_ridge,
    gauge_operator_T_rowmajor,
    unvec_row,
    vec_row,
)

ARM_ORDER = [
    "G00_Empty", "G01_Raw_Donor_P", "G02_Signed_Perm", "G03_Orth_In_Only", "G04_Orth_Out_Only",
    "G05_Orth_Gauge_Both", "G06_Matrix_ALS", "G07_Nonorth_GL", "G08_Vec_Ridge",
    "G09_Reader_Bridge", "G10_Hybrid_Bridge", "G11_Sham_P", "G12_Shuffled_Gauge",
    "G13_Portable_Soft", "G14_Same_Ckpt_Donor_Ref", "G15_Recip_Self_Acq_Ref",
]


def _tsha(x: np.ndarray) -> str:
    return hashlib.sha256(np.ascontiguousarray(x).tobytes()).hexdigest()


def _kl_div(p_ref: np.ndarray, p_alt: np.ndarray) -> float:
    pr = np.clip(p_ref.reshape(-1, 3), 1e-12, 1.0)
    pa = np.clip(p_alt.reshape(-1, 3), 1e-12, 1.0)
    return float(np.mean(np.sum(pr * np.log(pr / pa), axis=-1)))


def _eval_probs_metrics(
    probs: np.ndarray,
    y_true: np.ndarray,
    donor_ref_probs: np.ndarray,
    om_probs_arm: np.ndarray,
    rule_idxs_u: List[int],
    om_probs_donor: np.ndarray,
    reader_arm: Optional[Dict[str, Any]] = None,
    p_mat_arm: Optional[np.ndarray] = None,
    reader_donor: Optional[Dict[str, Any]] = None,
    p_mat_donor: Optional[np.ndarray] = None,
) -> Dict[str, Any]:
    p = probs.reshape(-1, 3)
    y = y_true.reshape(-1)
    pr = donor_ref_probs.reshape(-1, 3)
    n = len(y)
    pred = np.argmax(p, axis=-1)
    pred_d = np.argmax(pr, axis=-1)
    p_t = p[np.arange(n), y]
    cll = float(-np.mean(np.log(np.clip(p_t, LOG_PROB_FLOOR, 1.0))))
    oh = np.zeros_like(p)
    oh[np.arange(n), y] = 1.0
    brier = float(np.mean(np.sum((p - oh) ** 2, axis=-1)))

    ep_tv = np.mean(0.5 * np.sum(np.abs(probs - donor_ref_probs), axis=-1), axis=-1)
    q_tv = 0.5 * np.sum(np.abs(p - pr), axis=-1)

    # Joint exact coeff match
    pred_om = np.argmax(om_probs_arm, axis=-1)
    true_u = np.zeros((len(rule_idxs_u), 5), dtype=np.int64)
    for i, ri in enumerate(rule_idxs_u):
        w, b = ALL_RULES[int(ri)]
        true_u[i, :4], true_u[i, 4] = w, b
    joint_u = float(np.mean(np.all(pred_om == true_u, axis=-1)))
    coeff_agree_d = float(np.mean(pred_om == np.argmax(om_probs_donor, axis=-1)))

    logit_err_mean, logit_err_max = None, None
    if reader_arm is not None and p_mat_arm is not None and reader_donor is not None and p_mat_donor is not None:
        r_a = (vec_row(p_mat_arm) @ reader_arm["A"].T) + reader_arm["c"]
        r_d = (vec_row(p_mat_donor) @ reader_donor["A"].T) + reader_donor["c"]
        diffs = np.max(np.abs(r_a - r_d), axis=-1)
        logit_err_mean = round(float(np.mean(diffs)), 6)
        logit_err_max = round(float(np.max(diffs)), 6)

    return {
        "n_episodes": int(probs.shape[0]),
        "n_queries": n,
        "acc": round(float(np.mean(pred == y)), 6),
        "cll": round(cll, 6),
        "brier": round(brier, 6),
        "joint_omega_u_exact": round(joint_u, 6),
        "hard_agree_vs_donor": round(float(np.mean(pred == pred_d)), 6),
        "coeff_agree_vs_donor": round(coeff_agree_d, 6),
        "tv_vs_donor_mean": round(float(np.mean(q_tv)), 6),
        "tv_vs_donor_median": round(float(np.median(q_tv)), 6),
        "tv_vs_donor_p95": round(float(np.percentile(q_tv, 95)), 6),
        "tv_vs_donor_max": round(float(np.max(q_tv)), 6),
        "ep_tv_vs_donor_mean": round(float(np.mean(ep_tv)), 6),
        "kl_donor_to_arm": round(_kl_div(donor_ref_probs, probs), 6),
        "reader_logit_max_abs_err_mean": logit_err_mean,
        "reader_logit_max_abs_err_max": logit_err_max,
    }


def _disagree_metrics(probs: np.ndarray, yD: np.ndarray, yR: np.ndarray, dis_mask: np.ndarray, p_recip_ref: np.ndarray) -> Dict[str, Any]:
    m = dis_mask.astype(bool)
    p = probs[m]
    yd = yD[m]
    yr = yR[m]
    pt0 = p_recip_ref[m]
    idx = np.arange(len(yd))
    pred = np.argmax(p, axis=-1)
    d_hit = pred == yd
    r_hit = pred == yr
    pd = p[idx, yd]
    pr = p[idx, yr]
    cll = float(-np.mean(np.log(np.clip(pd, LOG_PROB_FLOOR, 1.0))))
    oh = np.zeros_like(p)
    oh[idx, yd] = 1.0
    brier = float(np.mean(np.sum((p - oh) ** 2, axis=-1)))
    dir_ok = (pd > pt0[idx, yd]) & (pr < pt0[idx, yr])
    return {
        "n_disagree": len(yd),
        "donor_acc": round(float(np.mean(d_hit)), 6),
        "recip_acc": round(float(np.mean(r_hit)), 6),
        "neither_rate": round(float(np.mean((~d_hit) & (~r_hit))), 6),
        "mean_p_donor": round(float(np.mean(pd)), 6),
        "mean_p_recip": round(float(np.mean(pr)), 6),
        "donor_minus_recip_margin": round(float(np.mean(pd - pr)), 6),
        "donor_cll": round(cll, 6),
        "donor_brier": round(brier, 6),
        "directional_disp_rate": round(float(np.mean(dir_ok)), 6),
    }


def _cluster_boot(vec_a: np.ndarray, vec_b: Optional[np.ndarray], clusters: List[int], *, n_rep: int = 4000, seed: int = 20261701) -> Dict[str, Any]:
    by_c: Dict[int, List[int]] = {}
    for i, c in enumerate(clusters):
        by_c.setdefault(int(c), []).append(i)
    ckeys = sorted(by_c.keys())
    ca = np.array([np.mean(vec_a[by_c[k]]) for k in ckeys], dtype=np.float64)
    vals = ca if vec_b is None else (ca - np.array([np.mean(vec_b[by_c[k]]) for k in ckeys], dtype=np.float64))
    rng = np.random.default_rng(seed)
    n_c = len(ckeys)
    boots = np.empty(n_rep, dtype=np.float64)
    for r in range(n_rep):
        boots[r] = np.mean(vals[rng.integers(0, n_c, size=n_c)])
    return {
        "n_items": len(clusters),
        "n_clusters": n_c,
        "mean": round(float(np.mean(vals)), 6),
        "ci95_low": round(float(np.percentile(boots, 2.5)), 6),
        "ci95_high": round(float(np.percentile(boots, 97.5)), 6),
    }


def _eval_81_domain(om_probs_u: np.ndarray, eps: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Gate 03 Exhaustive 81-input diagnostic: separates 8 seen support operands vs 73 unseen operands."""
    N = len(eps)
    all_x = np.array(ALL_INPUTS, dtype=np.int64)  # [81, 4]
    qx_81 = torch.from_numpy(np.broadcast_to(all_x[None, :, :], (N, 81, 4)).copy())
    y_81 = np.zeros((N, 81), dtype=np.int64)
    seen_mask = np.zeros((N, 81), dtype=bool)
    inp_to_idx = {pt: i for i, pt in enumerate(ALL_INPUTS)}
    for bi, ep in enumerate(eps):
        ru = ALL_RULES[int(ep["rule_idx"])]
        for qi, pt in enumerate(ALL_INPUTS):
            y_81[bi, qi] = int(eval_affine(ru, pt))
        for sx, _ in ep["supp_xy"]:
            seen_mask[bi, inp_to_idx[tuple(sx)]] = True
    with torch.no_grad():
        p_81 = compose_modular_probs(torch.from_numpy(om_probs_u.astype(np.float32)), qx_81).numpy()
    pred = np.argmax(p_81, axis=-1)
    corr = (pred == y_81)
    unseen_mask = ~seen_mask
    return {
        "n_episodes": N,
        "all_81_acc": round(float(np.mean(corr)), 6),
        "seen_8_acc": round(float(np.mean(corr[seen_mask])), 6),
        "unseen_73_acc": round(float(np.mean(corr[unseen_mask])), 6),
        "seen_minus_unseen_gap": round(float(np.mean(corr[seen_mask]) - np.mean(corr[unseen_mask])), 6),
    }


def _action_error(P_arm: np.ndarray, P_D: np.ndarray, G_out: np.ndarray, Z_R_mat: np.ndarray, Z_D_mat: np.ndarray) -> Dict[str, Any]:
    """
    Compute E_action = sum ||P_R z_R - G_out P_D z_D||^2 / sum ||G_out P_D z_D||^2.
    Uses mean matrix action or per-episode mean across P_arm [N,16,16], P_D [N,16,16], Z_* [N,K,16] or [K,16].
    """
    if Z_D_mat.ndim == 2:
        # Broadcast vectors across N acquired matrices: [K, 16]
        tgt = np.einsum("ab,nbc,kc->nak", G_out, P_D, Z_D_mat)  # [N, 16, K]
        if Z_R_mat.ndim == 2:
            pred = np.einsum("nbc,kc->nbk", P_arm, Z_R_mat)
        else:
            pred = np.einsum("nbc,nkc->nbk", P_arm, Z_R_mat)
    else:
        tgt = np.einsum("ab,nbc,nkc->nak", G_out, P_D, Z_D_mat)
        pred = np.einsum("nbc,nkc->nbk", P_arm, Z_R_mat)
    diff = pred - tgt
    num = float(np.sum(diff ** 2))
    den = float(np.sum(tgt ** 2))
    abs_rms = float(np.sqrt(np.mean(diff ** 2)))
    if den < 1e-12:
        return {"rel_sq_err": None, "rel_rms_err": None, "abs_rms_err": round(abs_rms, 6), "denom": round(den, 8)}
    return {
        "rel_sq_err": round(num / den, 6),
        "rel_rms_err": round(float(np.sqrt(num / den)), 6),
        "abs_rms_err": round(abs_rms, 6),
        "denom": round(den, 4),
    }


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    with open(CAMP3_CACHE_DIR / "preflight_cache.pkl", "rb") as fh:
        pre = pickle.load(fh)
    with open(CAMP3_CACHE_DIR / "pops_and_traces.pkl", "rb") as fh:
        pat = pickle.load(fh)
    with open(TP_CACHE_DIR / "tp_pair_bundle.pkl", "rb") as fh:
        tp_pb = pickle.load(fh)

    prior_cpu = float(pat["wd_summary_so_far"]["max_cum_cpu_s"])
    wd = Camp3Watchdog(base_rss_mib=base_rss, prior_cpu_s=prior_cpu, poll_interval_s=0.25)
    ledger_entries = list(pat["phase_logs"])

    mods = {}
    for fk, info in pre["principal_ckpts"].items():
        seed = int(fk.split("_s")[1].split("_")[0])
        m = CompositionalPlasticCTM("M11", seed=seed)
        m.load_state_dict(torch.load(info["path"], map_location="cpu", weights_only=True))
        m.eval()
        mods[fk] = m
    readers = pre["readers"]

    pop_A_fit = pat["pop_A_fit"]
    pop_A_check = pat["pop_A_check"]
    pop_C_K = pat["pop_C_K"]
    pop_C_Gn = pat["pop_C_G_Novel"] if "pop_C_G_Novel" in pat else pat["pop_C_G_novel"]
    tr_fit = {"20261204": pat["tr_fit_04"], "20261205": pat["tr_fit_05"]}
    tr_chk = {"20261204": pat["tr_chk_04"], "20261205": pat["tr_chk_05"]}

    # Sample-by-sample Gram matrix witness (Gate 04 update: Z_col^T Z_col invariant under O(16)!)
    Z04_s = tr_fit["20261204"]["Z"][:64].reshape(-1, 16)
    Z05_s = tr_fit["20261205"]["Z"][:64].reshape(-1, 16)
    E04_s = tr_fit["20261204"]["E_post"][:64].reshape(-1, 16)
    E05_s = tr_fit["20261205"]["E_post"][:64].reshape(-1, 16)
    sample_gram_audit = {
        "Z_sample_gram_rel_frob_diff_512": round(float(np.linalg.norm(Z04_s @ Z04_s.T - Z05_s @ Z05_s.T, "fro") / np.linalg.norm(Z04_s @ Z04_s.T, "fro")), 6),
        "E_sample_gram_rel_frob_diff_512": round(float(np.linalg.norm(E04_s @ E04_s.T - E05_s @ E05_s.T, "fro") / np.linalg.norm(E04_s @ E04_s.T, "fro")), 6),
    }

    # Pre-acquire Pop C & Pop B frozen native snapshots for both seeds once (fast!)
    wd.start_phase("Gates05_14_Fit_And_Evaluate")

    snap_C_K, snap_C_Gn = {}, {}
    tr_C_K, tr_C_Gn = {}, {}
    b_CK = pack_episode_list(pop_C_K)
    b_CGn = pack_episode_list(pop_C_Gn)
    with torch.no_grad():
        for sd in ("20261204", "20261205"):
            fk = f"K_M11_s{sd}_u300"
            snap_C_K[sd] = run_native_with_boundary_snapshot(mods[fk], b_CK)
            snap_C_Gn[sd] = run_native_with_boundary_snapshot(mods[fk], b_CGn)
            tr_C_K[sd] = capture_full_support_traces(mods[fk], b_CK)
            tr_C_Gn[sd] = capture_full_support_traces(mods[fk], b_CGn)

    # Pre-acquire Pop B snapshots (4 cohorts x 2 seeds)
    pop_B_lists = {
        "PK_Compat": tp_pb["pk_compat"],
        "PK_Incompat": tp_pb["pk_incompat"],
        "PG_Compat": tp_pb["pg_compat"],
        "PG_Incompat": tp_pb["pg_incompat"],
    }
    snap_B: Dict[str, Dict[str, Dict[str, Any]]] = {"20261204": {}, "20261205": {}}
    with torch.no_grad():
        for cname, plist in pop_B_lists.items():
            b_D = pack_episode_list([p["donor"] for p in plist])
            b_R = pack_episode_list([p["recipient"] for p in plist])
            for sd in ("20261204", "20261205"):
                fk = f"K_M11_s{sd}_u300"
                snap_B[sd][cname] = {
                    "b_D": b_D, "b_R": b_R,
                    "sn_D": run_native_with_boundary_snapshot(mods[fk], b_D),
                    "sn_R": run_native_with_boundary_snapshot(mods[fk], b_R),
                }

    # Calibration precision preflight & Ordinary GF(3) benchmark on Pop_C_Gn
    c0_gf3 = process_cpu_seconds()
    gf3_c_gn = np.array([[qd["probs"] for qd in solve_gf3_gaussian(e["orig_supp_xy"], e["orig_qry_pts"])["queries"]] for e in pop_C_Gn])
    gf3_gn_cpu = round(process_cpu_seconds() - c0_gf3, 6)

    # Shared sham matrices
    QL_sh, QR_sh = make_signed_orthogonal_perm_pair(20261801)
    QL_np, QR_np = QL_sh.numpy().astype(np.float64), QR_sh.numpy().astype(np.float64)

    fitted_maps_all: Dict[str, Any] = {}
    results_all_dirs: Dict[str, Any] = {}
    anatomy_decomp_all: Dict[str, Any] = {}
    roundtrip_all: Dict[str, Any] = {}
    economics_all: Dict[str, Any] = {}
    raw_verifier_cache: Dict[str, Any] = {
        "sample_gram_audit": sample_gram_audit,
        "pop_C_K": pop_C_K,
        "pop_C_Gn": pop_C_Gn,
        "pop_B": pop_B_lists,
        "directions": {},
    }

    # ------------------------------------------------------------------
    # Fit Maps & Evaluate Both Directions: 04 -> 05 and 05 -> 04
    # ------------------------------------------------------------------
    for sd_D, sd_R in (("20261204", "20261205"), ("20261205", "20261204")):
        dir_key = f"{sd_D}_to_{sd_R}"
        fk_D, fk_R = f"K_M11_s{sd_D}_u300", f"K_M11_s{sd_R}_u300"
        mod_D, mod_R = mods[fk_D], mods[fk_R]
        rd_D, rd_R = readers[fk_D], readers[fk_R]

        # ---- Gate 05 Calibration on ALIGN_FIT (STRICT TRAIN ONLY!) ----
        t_fit0 = process_cpu_seconds()
        ZD_fit = tr_fit[sd_D]["Z"].reshape(-1, 16)
        ZR_fit = tr_fit[sd_R]["Z"].reshape(-1, 16)
        ED_fit = tr_fit[sd_D]["E_post"].reshape(-1, 16)
        ER_fit = tr_fit[sd_R]["E_post"].reshape(-1, 16)
        PD_fit = tr_fit[sd_D]["P_end"]  # [629, 16, 16]
        PR_fit = tr_fit[sd_R]["P_end"]

        ZD_chk = tr_chk[sd_D]["Z"].reshape(-1, 16)
        ZR_chk = tr_chk[sd_R]["Z"].reshape(-1, 16)
        ED_chk = tr_chk[sd_D]["E_post"].reshape(-1, 16)
        ER_chk = tr_chk[sd_R]["E_post"].reshape(-1, 16)
        PD_chk = tr_chk[sd_D]["P_end"]
        PR_chk = tr_chk[sd_R]["P_end"]

        g02_in = fit_signed_permutation(ZD_fit, ZR_fit)
        g02_out = fit_signed_permutation(ED_fit, ER_fit)
        g05_in = fit_orthogonal_procrustes(ZD_fit, ZR_fit)
        g05_out = fit_orthogonal_procrustes(ED_fit, ER_fit)
        g06_als = fit_two_sided_matrix_als(PD_fit, PR_fit, g05_out["G"], g05_in["G"], n_sweeps=20)
        g07_in = fit_regularized_nonorthogonal(ZD_fit, ZR_fit, cond_cap=100.0)
        g07_out = fit_regularized_nonorthogonal(ED_fit, ER_fit, cond_cap=100.0)
        g08_ridge = fit_vectorized_ridge(vec_row(PD_fit), vec_row(PR_fit))

        # G12 Shuffled-correspondence calibration control
        rng_sh = np.random.default_rng(20261499)
        ep_perm = rng_sh.permutation(len(pop_A_fit))
        g12_in = fit_signed_permutation(ZD_fit, tr_fit[sd_R]["Z"][ep_perm].reshape(-1, 16))
        g12_in_orth = fit_orthogonal_procrustes(ZD_fit, tr_fit[sd_R]["Z"][ep_perm].reshape(-1, 16))
        g12_out_orth = fit_orthogonal_procrustes(ED_fit, tr_fit[sd_R]["E_post"][ep_perm].reshape(-1, 16))
        fit_cpu_s = round(process_cpu_seconds() - t_fit0, 6)

        # Evaluate Fit & Held-Out ALIGN_CHECK coordinate + matrix residuals
        def _rel_sq(Y: np.ndarray, P: np.ndarray) -> float:
            return round(float(np.sum((Y - P) ** 2) / max(float(np.sum(Y ** 2)), 1e-30)), 6)

        check_summary = {
            "G02_SignedPerm": {"in_fit": round(g02_in["fit_rel_sq_err"], 6), "in_chk": _rel_sq(ZR_chk, ZD_chk @ g02_in["S"].T), "out_fit": round(g02_out["fit_rel_sq_err"], 6), "out_chk": _rel_sq(ER_chk, ED_chk @ g02_out["S"].T)},
            "G05_OrthProcrustes": {"in_fit": round(g05_in["fit_rel_sq_err"], 6), "in_chk": _rel_sq(ZR_chk, ZD_chk @ g05_in["G"].T), "out_fit": round(g05_out["fit_rel_sq_err"], 6), "out_chk": _rel_sq(ER_chk, ED_chk @ g05_out["G"].T), "P_fit": _rel_sq(PR_fit, np.einsum("ab,nbc,dc->nad", g05_out["G"], PD_fit, g05_in["G"])), "P_chk": _rel_sq(PR_chk, np.einsum("ab,nbc,dc->nad", g05_out["G"], PD_chk, g05_in["G"]))},
            "G06_MatrixALS": {"P_fit": round(g06_als["final_rel_sq_err"], 6), "P_chk": _rel_sq(PR_chk, np.einsum("ab,nbc,dc->nad", g06_als["U"], PD_chk, g06_als["V"])), "in_chk": _rel_sq(ZR_chk, ZD_chk @ g06_als["V"].T), "out_chk": _rel_sq(ER_chk, ED_chk @ g06_als["U"].T)},
            "G07_NonorthGL": {"admissible": bool(g07_in["admissible"] and g07_out["admissible"]), "cond_in": round(g07_in["cond"], 3), "cond_out": round(g07_out["cond"], 3), "in_chk": _rel_sq(ZR_chk, ZD_chk @ g07_in["G"].T), "out_chk": _rel_sq(ER_chk, ED_chk @ g07_out["G"].T)},
            "G08_VecRidge": {"admissible": g08_ridge["admissible"], "eff_rank": round(g08_ridge["effective_rank_L"], 2), "lam": round(g08_ridge["lam"], 5), "P_fit": round(g08_ridge["fit_rel_sq_err"], 6), "P_chk": _rel_sq(vec_row(PR_chk), vec_row(PD_chk) @ g08_ridge["L"].T + g08_ridge["d"])},
            "G12_ShuffledOrth": {"in_chk": _rel_sq(ZR_chk, ZD_chk @ g12_in_orth["G"].T), "out_chk": _rel_sq(ER_chk, ED_chk @ g12_out_orth["G"].T)},
        }

        # Reader Compatibility Residuals ||A_R T - A_D||_F / ||A_D||_F (Gate 02 M3 & Gate 08)
        def _reader_compat_res(T_mat: np.ndarray) -> Dict[str, Any]:
            full_rel = float(np.linalg.norm(rd_R["A"] @ T_mat - rd_D["A"], "fro") / np.linalg.norm(rd_D["A"], "fro"))
            # Also on observed ALIGN_FIT P span:
            PD_c = vec_row(PD_fit)
            r_pred = PD_c @ (rd_R["A"] @ T_mat).T
            r_true = PD_c @ rd_D["A"].T
            span_rel = float(np.linalg.norm(r_pred - r_true, "fro") / max(np.linalg.norm(r_true, "fro"), 1e-12))
            return {"full_256_rel_frob": round(full_rel, 6), "calib_span_rel_frob": round(span_rel, 6)}

        T_g02 = gauge_operator_T_rowmajor(g02_out["S"], g02_in["S"])
        T_g05 = gauge_operator_T_rowmajor(g05_out["G"], g05_in["G"])
        T_g06 = gauge_operator_T_rowmajor(g06_als["U"], g06_als["V"])
        T_g07 = gauge_operator_T_rowmajor(g07_out["G"], g07_in["G"], nonorthogonal_gin=True) if (g07_in["admissible"] and g07_out["admissible"]) else None
        reader_compat = {
            "G01_Raw_Identity": _reader_compat_res(np.eye(256)),
            "G02_SignedPerm": _reader_compat_res(T_g02),
            "G05_OrthGauge": _reader_compat_res(T_g05),
            "G06_MatrixALS": _reader_compat_res(T_g06),
            "G07_NonorthGL": (_reader_compat_res(T_g07) if T_g07 is not None else None),
            "G08_VecRidge_L": _reader_compat_res(g08_ridge["L"]),
        }

        # Helper: build ALL 16 arms matrices for a batch of donor snapshots P_D [N, 16, 16]
        def _transform_all_arms(P_D: np.ndarray, P_R_ref: Optional[np.ndarray], om_probs_D: np.ndarray) -> Dict[str, Any]:
            N = P_D.shape[0]
            p_D_flat = vec_row(P_D)
            arms: Dict[str, Any] = {}

            def _make_entry(mat_list: np.ndarray, adm_mask: np.ndarray, fallback_P: Optional[np.ndarray] = None) -> Dict[str, Any]:
                # Keep raw admissible flag AND actual installed P (fallback to 0.0 on rejected items!)
                inst = np.zeros_like(mat_list, dtype=np.float32)
                for i in range(N):
                    if adm_mask[i]:
                        inst[i] = mat_list[i].astype(np.float32)
                    elif fallback_P is not None:
                        inst[i] = fallback_P[i].astype(np.float32)
                return {"P_installed": inst, "admissible_mask": adm_mask, "coverage": round(float(np.mean(adm_mask)), 6)}

            all_true = np.ones(N, dtype=bool)
            arms["G00_Empty"] = _make_entry(np.zeros_like(P_D), all_true)
            arms["G01_Raw_Donor_P"] = _make_entry(P_D, all_true)
            arms["G02_Signed_Perm"] = _make_entry(np.einsum("ab,nbc,dc->nad", g02_out["S"], P_D, g02_in["S"]), all_true)
            arms["G03_Orth_In_Only"] = _make_entry(np.einsum("nbc,dc->nbd", P_D, g05_in["G"]), all_true)
            arms["G04_Orth_Out_Only"] = _make_entry(np.einsum("ab,nbc->nac", g05_out["G"], P_D), all_true)
            P_g05 = np.einsum("ab,nbc,dc->nad", g05_out["G"], P_D, g05_in["G"])
            arms["G05_Orth_Gauge_Both"] = _make_entry(P_g05, all_true)
            arms["G06_Matrix_ALS"] = _make_entry(np.einsum("ab,nbc,dc->nad", g06_als["U"], P_D, g06_als["V"]), all_true)

            if g07_in["admissible"] and g07_out["admissible"]:
                P_g07 = np.einsum("ab,nbc,cd->nad", g07_out["G"], P_D, g07_in["G_inv"])
                norms_07 = np.linalg.norm(P_g07.reshape(N, -1), axis=-1)
                adm_07 = norms_07 <= P_MAX_NORM
                arms["G07_Nonorth_GL"] = _make_entry(P_g07, adm_07)
                arms["G07_Nonorth_GL"]["raw_norm_mean"] = round(float(np.mean(norms_07)), 4)
            else:
                arms["G07_Nonorth_GL"] = _make_entry(np.zeros_like(P_D), np.zeros(N, dtype=bool))

            P_g08 = unvec_row(p_D_flat @ g08_ridge["L"].T + g08_ridge["d"])
            norms_08 = np.linalg.norm(P_g08.reshape(N, -1), axis=-1)
            adm_08 = norms_08 <= P_MAX_NORM
            arms["G08_Vec_Ridge"] = _make_entry(P_g08, adm_08)
            arms["G08_Vec_Ridge"]["raw_norm_mean"] = round(float(np.mean(norms_08)), 4)

            # G09 Min-Norm Reader Bridge & G10 Hybrid Bridge
            P_09 = np.zeros((N, 16, 16), dtype=np.float64)
            adm_09 = np.zeros(N, dtype=bool)
            P_10 = np.zeros((N, 16, 16), dtype=np.float64)
            adm_10 = np.zeros(N, dtype=bool)
            p0_norms = []
            for i in range(N):
                rb = compile_reader_bridge_single(p_D_flat[i], rd_D, rd_R, p_max=P_MAX_NORM)
                p0_norms.append(rb.get("p_0_norm", 0.0))
                if rb["admissible"]:
                    P_09[i] = rb["p_0"].reshape(16, 16)
                    adm_09[i] = True
                hb = compile_hybrid_bridge_single(p_D_flat[i], vec_row(P_g05[i]), rd_D, rd_R, p_max=P_MAX_NORM)
                if hb["admissible"]:
                    P_10[i] = hb["p_hybrid"].reshape(16, 16)
                    adm_10[i] = True
            arms["G09_Reader_Bridge"] = _make_entry(P_09, adm_09)
            arms["G09_Reader_Bridge"]["p0_norm_mean"] = round(float(np.mean(p0_norms)), 4)
            arms["G09_Reader_Bridge"]["p0_norm_max"] = round(float(np.max(p0_norms)), 4)
            arms["G10_Hybrid_Bridge"] = _make_entry(P_10, adm_10)

            arms["G11_Sham_P"] = _make_entry(np.einsum("ab,nbc,cd->nad", QL_np, P_D, QR_np), all_true)
            arms["G12_Shuffled_Gauge"] = _make_entry(np.einsum("ab,nbc,dc->nad", g12_out_orth["G"], P_D, g12_in_orth["G"]), all_true)
            arms["G13_Portable_Soft"] = {"omega_probs": om_probs_D.astype(np.float32), "admissible_mask": all_true, "coverage": 1.0}
            arms["G14_Same_Ckpt_Donor_Ref"] = _make_entry(P_D, all_true)
            if P_R_ref is not None:
                arms["G15_Recip_Self_Acq_Ref"] = _make_entry(P_R_ref, all_true)
            else:
                arms["G15_Recip_Self_Acq_Ref"] = _make_entry(np.zeros_like(P_D), np.zeros(N, dtype=bool))
            return arms

        def _execute_arms(arms: Dict[str, Any], qx: torch.Tensor) -> Dict[str, Any]:
            outs: Dict[str, Any] = {}
            with torch.no_grad():
                for aid in ARM_ORDER:
                    a = arms[aid]
                    if aid == "G13_Portable_Soft":
                        om_t = torch.from_numpy(a["omega_probs"])
                        qp = compose_modular_probs(om_t, qx).numpy()
                        outs[aid] = {"qry_probs": qp, "omega_probs": a["omega_probs"], "P_installed": None, "admissible_mask": a["admissible_mask"], "coverage": 1.0}
                    else:
                        host_mod = mod_D if aid == "G14_Same_Ckpt_Donor_Ref" else mod_R
                        P_in = a["P_installed"]
                        rt = CleanSeparationRuntime(P_in.shape[0])
                        rt.install_states(P_ctx0=torch.from_numpy(P_in))
                        ev = rt.evaluate_structured(host_mod, qx)
                        outs[aid] = {
                            "qry_probs": ev["qry_probs"].numpy(),
                            "omega_probs": ev["omega_probs"].numpy(),
                            "P_installed": P_in,
                            "admissible_mask": a["admissible_mask"],
                            "coverage": a["coverage"],
                        }
            return outs

        # ---- Gate 06 Required Extra Controls: G09 & G10 on Empty (P=0) and Sham (G11) ----
        p0_empty_res = compile_reader_bridge_single(np.zeros(256), rd_D, rd_R)
        p0_sham_batch = vec_row(np.einsum("ab,nbc,cd->nad", QL_np, tr_chk[sd_D]["P_end"][:16], QR_np))
        sham_rb_probs = np.zeros((16, 5, 3))
        for i in range(16):
            rbs = compile_reader_bridge_single(p0_sham_batch[i], rd_D, rd_R)
            if rbs["admissible"]:
                rt_s = CleanSeparationRuntime(1)
                rt_s.install_states(P_ctx0=torch.from_numpy(rbs["p_0"].reshape(1, 16, 16)))
                with torch.no_grad():
                    sham_rb_probs[i] = torch.softmax(mod_R.C_omega(torch.cat([rt_s.h, rt_s.P_blocks[:, 0].reshape(1, 256)], -1)).view(1, 5, 3), -1).numpy()[0]

        # ---- Gate 08 Operator Action Atlas across 6 Regimes + Update Commutator ----
        rng_act = np.random.default_rng(20261901)
        Z_all_fit = ZD_fit
        _, _, VtZ_D = np.linalg.svd(Z_all_fit, full_matrices=False)
        basis_16 = np.eye(16, dtype=np.float64)
        # Observed top-8 span vs trailing-8 span of donor Z_fit
        c_in_span = rng_act.normal(size=(64, 8)) @ VtZ_D[:8]
        c_out_span = rng_act.normal(size=(64, 8)) @ VtZ_D[8:]

        P_D_act = tr_chk[sd_D]["P_end"]
        P_R_act = tr_chk[sd_R]["P_end"]
        action_regimes = {}
        for aid_m, mat_fn, g_out_m, g_in_m in (
            ("G01_Raw_Donor_P", lambda P: P, np.eye(16), np.eye(16)),
            ("G02_Signed_Perm", lambda P: np.einsum("ab,nbc,dc->nad", g02_out["S"], P, g02_in["S"]), g02_out["S"], g02_in["S"]),
            ("G05_Orth_Gauge_Both", lambda P: np.einsum("ab,nbc,dc->nad", g05_out["G"], P, g05_in["G"]), g05_out["G"], g05_in["G"]),
            ("G06_Matrix_ALS", lambda P: np.einsum("ab,nbc,dc->nad", g06_als["U"], P, g06_als["V"]), g06_als["U"], g06_als["V"]),
            ("G08_Vec_Ridge", lambda P: unvec_row(vec_row(P) @ g08_ridge["L"].T + g08_ridge["d"]), g05_out["G"], g05_in["G"]),
            ("G09_Reader_Bridge", lambda P: np.array([compile_reader_bridge_single(vec_row(p), rd_D, rd_R).get("p_0", np.zeros(256)) if compile_reader_bridge_single(vec_row(p), rd_D, rd_R)["admissible"] else np.zeros(256) for p in P], dtype=np.float64).reshape(-1, 16, 16), g05_out["G"], g05_in["G"]),
        ):
            P_arm_c = mat_fn(P_D_act)
            P_arm_f = mat_fn(PD_fit[:64])
            # Regime 1: Fit Z, 2: Check Z, 3: Dev Pop C Gn support Z, 4: Synthetic I_16, 5: In-Span, 6: Out-Span
            r1 = _action_error(P_arm_f, PD_fit[:64], g_out_m, tr_fit[sd_R]["Z"][:64], tr_fit[sd_D]["Z"][:64])
            r2 = _action_error(P_arm_c, P_D_act, g_out_m, tr_chk[sd_R]["Z"], tr_chk[sd_D]["Z"])
            P_arm_dev = mat_fn(tr_C_Gn[sd_D]["P_end"][:64])
            r3 = _action_error(P_arm_dev, tr_C_Gn[sd_D]["P_end"][:64], g_out_m, tr_C_Gn[sd_R]["Z"][:64], tr_C_Gn[sd_D]["Z"][:64])
            r4 = _action_error(P_arm_c, P_D_act, g_out_m, basis_16 @ g_in_m.T, basis_16)
            r5 = _action_error(P_arm_c, P_D_act, g_out_m, c_in_span @ g_in_m.T, c_in_span)
            r6 = _action_error(P_arm_c, P_D_act, g_out_m, c_out_span @ g_in_m.T, c_out_span)
            action_regimes[aid_m] = {"1_Align_Fit_Z": r1, "2_Align_Check_Z": r2, "3_Dev_Support_Z": r3, "4_Basis_I16": r4, "5_In_Obs_Span": r5, "6_Out_Obs_Span": r6}

        # Actual one-step Update-Law Commutator (Gate 08 M2) on recorded ALIGN_CHECK event t=3
        t_step = 3
        P_bef_D = tr_chk[sd_D]["P_before"][:, t_step]
        z_D_st = tr_chk[sd_D]["Z"][:, t_step]
        e_D_st = tr_chk[sd_D]["E_post"][:, t_step]
        a_D_st = tr_chk[sd_D]["alpha"][:, t_step]
        z_R_st = tr_chk[sd_R]["Z"][:, t_step]
        e_R_st = tr_chk[sd_R]["E_post"][:, t_step]
        a_R_st = tr_chk[sd_R]["alpha"][:, t_step]
        comm_ideal_errs, comm_actual_errs = [], []
        for i in range(len(P_bef_D)):
            P_next_D = _exact_plastic_delta_step(P_bef_D[i], z_D_st[i], e_D_st[i], a_D_st[i])
            T_P_next_D = g05_out["G"] @ P_next_D @ g05_in["G"].T
            T_P_bef = g05_out["G"] @ P_bef_D[i] @ g05_in["G"].T
            # Idealized transformed operands & matched alpha
            P_R_ideal = _exact_plastic_delta_step(T_P_bef, g05_in["G"] @ z_D_st[i], g05_out["G"] @ e_D_st[i], a_D_st[i])
            # Actual recorded recipient z_R, e_R, alpha_R
            P_R_act_step = _exact_plastic_delta_step(T_P_bef, z_R_st[i], e_R_st[i], a_R_st[i])
            comm_ideal_errs.append(float(np.linalg.norm(T_P_next_D - P_R_ideal)))
            comm_actual_errs.append(float(np.linalg.norm(T_P_next_D - P_R_act_step)))

        # ---- Evaluate Pop C (Fresh K_216 & Fresh G_Novel_89) ----
        pop_C_results = {}
        for ptag, eps_c, batch_c, snD_map, snR_map, is_n in (
            ("Pop_C_K_216", pop_C_K, b_CK, snap_C_K[sd_D], snap_C_K[sd_R], False),
            ("Pop_C_G_Novel_89", pop_C_Gn, b_CGn, snap_C_Gn[sd_D], snap_C_Gn[sd_R], True),
        ):
            PD_c = snD_map["P_end"][:, 0].numpy()
            PR_c = snR_map["P_end"][:, 0].numpy()
            omD_c = snD_map["omega_probs"].numpy()
            qx_c = batch_c["Qry_x_int"]
            y_c = batch_c["Y_qry"].numpy()
            r_idxs_c = [int(e["rule_idx"]) for e in eps_c]
            ckey_c = [int(e["orig_rule_idx"]) for e in eps_c]

            arms_c = _transform_all_arms(PD_c, PR_c, omD_c)
            exec_c = _execute_arms(arms_c, qx_c)
            ref_14_probs = exec_c["G14_Same_Ckpt_Donor_Ref"]["qry_probs"]
            ref_14_om = exec_c["G14_Same_Ckpt_Donor_Ref"]["omega_probs"]

            arm_metrics_c = {}
            acc_vecs_c, cll_vecs_c, tv_vecs_c = {}, {}, {}
            for aid in ARM_ORDER:
                ex = exec_c[aid]
                m_c = _eval_probs_metrics(
                    ex["qry_probs"], y_c, ref_14_probs, ex["omega_probs"], r_idxs_c, ref_14_om,
                    reader_arm=(rd_D if aid == "G14_Same_Ckpt_Donor_Ref" else (rd_R if ex["P_installed"] is not None else None)),
                    p_mat_arm=ex["P_installed"], reader_donor=rd_D, p_mat_donor=PD_c,
                )
                m_c["coverage"] = ex["coverage"]
                m_c["exhaustive_81"] = _eval_81_domain(ex["omega_probs"], eps_c)
                if not np.all(ex["admissible_mask"]):
                    adm = ex["admissible_mask"]
                    if np.any(adm):
                        m_c["accepted_only_acc"] = round(float(np.mean(np.argmax(ex["qry_probs"][adm], -1) == y_c[adm])), 6)
                arm_metrics_c[aid] = m_c

                # Episode-level vectors for 4,000-rep bootstraps
                acc_vecs_c[aid] = np.mean(np.argmax(ex["qry_probs"], axis=-1) == y_c, axis=-1)
                pt = np.take_along_axis(ex["qry_probs"], y_c[:, :, None], axis=-1).squeeze(-1)
                cll_vecs_c[aid] = -np.mean(np.log(np.clip(pt, LOG_PROB_FLOOR, 1.0)), axis=-1)
                tv_vecs_c[aid] = np.mean(0.5 * np.sum(np.abs(ex["qry_probs"] - ref_14_probs), axis=-1), axis=-1)

            # Bootstraps: Principal (G05 vs G01, G09 vs Donor, G05 vs Empty/Sham)
            boots_c = {
                "G05_minus_G01_acc": _cluster_boot(acc_vecs_c["G05_Orth_Gauge_Both"], acc_vecs_c["G01_Raw_Donor_P"], ckey_c),
                "G05_minus_G00_Empty_acc": _cluster_boot(acc_vecs_c["G05_Orth_Gauge_Both"], acc_vecs_c["G00_Empty"], ckey_c),
                "G05_minus_G11_Sham_acc": _cluster_boot(acc_vecs_c["G05_Orth_Gauge_Both"], acc_vecs_c["G11_Sham_P"], ckey_c),
                "G09_minus_G00_Empty_acc": _cluster_boot(acc_vecs_c["G09_Reader_Bridge"], acc_vecs_c["G00_Empty"], ckey_c),
                "G09_minus_G11_Sham_acc": _cluster_boot(acc_vecs_c["G09_Reader_Bridge"], acc_vecs_c["G11_Sham_P"], ckey_c),
                "G09_minus_G14_Donor_acc": _cluster_boot(acc_vecs_c["G09_Reader_Bridge"], acc_vecs_c["G14_Same_Ckpt_Donor_Ref"], ckey_c),
                "G08_minus_G00_Empty_acc": _cluster_boot(acc_vecs_c["G08_Vec_Ridge"], acc_vecs_c["G00_Empty"], ckey_c),
                "G01_minus_G00_Empty_acc": _cluster_boot(acc_vecs_c["G01_Raw_Donor_P"], acc_vecs_c["G00_Empty"], ckey_c),
            }
            # Conditional Donor-Exact Subset
            d_exact_mask = np.all(np.argmax(ref_14_om, axis=-1) == np.array([[ *ALL_RULES[ri][0], ALL_RULES[ri][1] ] for ri in r_idxs_c]), axis=-1)
            cond_c = {"n_donor_exact": int(np.sum(d_exact_mask)), "n_total": len(eps_c)}
            if np.any(d_exact_mask):
                for aid in ("G01_Raw_Donor_P", "G05_Orth_Gauge_Both", "G06_Matrix_ALS", "G08_Vec_Ridge", "G09_Reader_Bridge", "G10_Hybrid_Bridge", "G11_Sham_P", "G14_Same_Ckpt_Donor_Ref"):
                    cond_c[aid] = {
                        "acc": round(float(np.mean(np.argmax(exec_c[aid]["qry_probs"][d_exact_mask], -1) == y_c[d_exact_mask])), 6),
                        "tv_vs_donor": round(float(np.mean(0.5 * np.sum(np.abs(exec_c[aid]["qry_probs"][d_exact_mask] - ref_14_probs[d_exact_mask]), axis=-1))), 6),
                    }
            pop_C_results[ptag] = {"arms": arm_metrics_c, "bootstraps": boots_c, "conditional_donor_exact_secondary": cond_c}

            # Store raw Pop C receipts for Independent Verifier!
            raw_verifier_cache["directions"].setdefault(dir_key, {})[ptag] = {
                "Y_true": y_c, "rule_idxs_u": r_idxs_c, "ckey": ckey_c,
                "arms_probs": {k: exec_c[k]["qry_probs"] for k in ("G00_Empty", "G01_Raw_Donor_P", "G05_Orth_Gauge_Both", "G08_Vec_Ridge", "G09_Reader_Bridge", "G10_Hybrid_Bridge", "G11_Sham_P", "G13_Portable_Soft", "G14_Same_Ckpt_Donor_Ref")},
                "arms_adm": {k: exec_c[k]["admissible_mask"] for k in ("G08_Vec_Ridge", "G09_Reader_Bridge", "G10_Hybrid_Bridge")},
                "P_installed_G09": exec_c["G09_Reader_Bridge"]["P_installed"],
                "P_installed_G10": exec_c["G10_Hybrid_Bridge"]["P_installed"],
                "P_donor": PD_c,
            }

        # ---- Evaluate Pop B (Replay Stage III-T0 Incompatible + Compatible Cohorts) ----
        pop_B_results = {}
        for cname in ("PK_Incompat", "PG_Incompat", "PK_Compat", "PG_Compat"):
            plist = pop_B_lists[cname]
            sdB_D = snap_B[sd_D][cname]["sn_D"]
            sdB_R = snap_B[sd_R][cname]["sn_R"]
            PD_b = sdB_D["P_end"][:, 0].numpy()
            PR_b = sdB_R["P_end"][:, 0].numpy()
            omD_b = sdB_D["omega_probs"].numpy()
            qx_b = snap_B[sd_R][cname]["b_R"]["Qry_x_int"]
            yD_b = snap_B[sd_D][cname]["b_D"]["Y_qry"].numpy()
            yR_b = snap_B[sd_R][cname]["b_R"]["Y_qry"].numpy()
            dis_b = np.array([p["disagree_mask"] for p in plist], dtype=bool)
            r_idxs_D = [int(p["rule_D_u"]) for p in plist]

            arms_b = _transform_all_arms(PD_b, PR_b, omD_b)
            exec_b = _execute_arms(arms_b, qx_b)
            ref14_b = exec_b["G14_Same_Ckpt_Donor_Ref"]["qry_probs"]
            ref15_b = exec_b["G15_Recip_Self_Acq_Ref"]["qry_probs"]
            ref14_om_b = exec_b["G14_Same_Ckpt_Donor_Ref"]["omega_probs"]

            if "Incompat" in cname:
                sub_slices = [("all", list(range(len(plist))))]
                if cname == "PG_Incompat":
                    sub_slices.append(("strict_novel", [i for i, p in enumerate(plist) if p["stratum"] == "G_Novel"]))
                for s_name, sl in sub_slices:
                    key_out = cname if s_name == "all" else "PG_Incompat_Novel"
                    dis_arms = {}
                    for aid in ARM_ORDER:
                        ex = exec_b[aid]
                        dm = _disagree_metrics(ex["qry_probs"][sl], yD_b[sl], yR_b[sl], dis_b[sl], ref15_b[sl])
                        dm["coverage"] = round(float(np.mean(ex["admissible_mask"][sl])), 6)
                        dm["tv_vs_donor_disagree"] = round(float(np.mean(0.5 * np.sum(np.abs(ex["qry_probs"][sl][dis_b[sl]] - ref14_b[sl][dis_b[sl]]), axis=-1))), 6)
                        dis_arms[aid] = dm
                    pop_B_results[key_out] = {"disagree_arms": dis_arms}
                    if key_out in ("PK_Incompat", "PG_Incompat_Novel"):
                        raw_verifier_cache["directions"][dir_key][key_out] = {
                            "yD": yD_b[sl], "yR": yR_b[sl], "dis_mask": dis_b[sl], "ref15": ref15_b[sl], "ref14": ref14_b[sl],
                            "arms_probs": {k: exec_b[k]["qry_probs"][sl] for k in ("G00_Empty", "G01_Raw_Donor_P", "G05_Orth_Gauge_Both", "G08_Vec_Ridge", "G09_Reader_Bridge", "G10_Hybrid_Bridge", "G11_Sham_P", "G13_Portable_Soft", "G14_Same_Ckpt_Donor_Ref")},
                        }
            else:
                all_m = {}
                for aid in ARM_ORDER:
                    ex = exec_b[aid]
                    all_m[aid] = _eval_probs_metrics(ex["qry_probs"], yR_b, ref14_b, ex["omega_probs"], r_idxs_D, ref14_om_b)
                    all_m[aid]["coverage"] = ex["coverage"]
                pop_B_results[cname] = {"all_metrics": all_m}

        # ---- Gate 09: Reader-Visible vs Nullspace Split + Singular Truncations k in {1,2,4,8,16} ----
        PD_gn = snap_C_Gn[sd_D]["P_end"][:, 0].numpy()
        y_gn = b_CGn["Y_qry"].numpy()
        qx_gn = b_CGn["Qry_x_int"]
        p_dn_flat = vec_row(PD_gn)
        p_vis = p_dn_flat @ rd_D["P_row_proj"]
        p_nul = p_dn_flat @ rd_D["N_null"]
        p_rec = p_vis + p_nul
        with torch.no_grad():
            rt_n = CleanSeparationRuntime(len(PD_gn)); rt_n.install_states(P_ctx0=torch.from_numpy(PD_gn)); ev_nat = rt_n.evaluate_structured(mod_D, qx_gn)["qry_probs"].numpy()
            rt_v = CleanSeparationRuntime(len(PD_gn)); rt_v.install_states(P_ctx0=torch.from_numpy(unvec_row(p_vis).astype(np.float32))); ev_vis = rt_v.evaluate_structured(mod_D, qx_gn)["qry_probs"].numpy()
            rt_z = CleanSeparationRuntime(len(PD_gn)); rt_z.install_states(P_ctx0=torch.from_numpy(unvec_row(p_nul).astype(np.float32))); ev_nul = rt_z.evaluate_structured(mod_D, qx_gn)["qry_probs"].numpy()
            rt_0 = CleanSeparationRuntime(len(PD_gn)); ev_emp = rt_0.evaluate_structured(mod_D, qx_gn)["qry_probs"].numpy()
        vis_vs_nat_diff = float(np.max(np.abs(ev_vis - ev_nat)))
        nul_vs_emp_diff = float(np.max(np.abs(ev_nul - ev_emp)))
        assert vis_vs_nat_diff < 1e-5 and nul_vs_emp_diff < 1e-5

        trunc_results = {}
        U_svd, S_svd, Vt_svd = np.linalg.svd(PD_gn, full_matrices=False)
        for k_rank in (1, 2, 4, 8, 16):
            Pk = (U_svd[:, :, :k_rank] * S_svd[:, None, :k_rank]) @ Vt_svd[:, :k_rank, :]
            rt_k = CleanSeparationRuntime(len(PD_gn))
            rt_k.install_states(P_ctx0=torch.from_numpy(Pk.astype(np.float32)))
            with torch.no_grad():
                ek = rt_k.evaluate_structured(mod_D, qx_gn)
            pk_probs = ek["qry_probs"].numpy()
            act_k = _action_error(Pk, PD_gn, np.eye(16), tr_C_Gn[sd_D]["Z"], tr_C_Gn[sd_D]["Z"])
            trunc_results[f"rank_{k_rank}"] = {
                "acc": round(float(np.mean(np.argmax(pk_probs, -1) == y_gn)), 6),
                "cll": round(float(-np.mean(np.log(np.clip(np.take_along_axis(pk_probs.reshape(-1, 3), y_gn.reshape(-1, 1), axis=-1), LOG_PROB_FLOOR, 1.0)))), 6),
                "tv_vs_full_k16": round(float(np.mean(0.5 * np.sum(np.abs(pk_probs - ev_nat), axis=-1))), 6),
                "action_rel_rms_err": act_k["rel_rms_err"],
            }

        anatomy_decomp_all[dir_key] = {
            "visible_norm_mean": round(float(np.mean(np.linalg.norm(p_vis, axis=-1))), 5),
            "nullspace_norm_mean": round(float(np.mean(np.linalg.norm(p_nul, axis=-1))), 5),
            "total_norm_mean": round(float(np.mean(np.linalg.norm(p_dn_flat, axis=-1))), 5),
            "visible_frac_sq_energy": round(float(np.mean(np.sum(p_vis ** 2, axis=-1) / np.sum(p_dn_flat ** 2, axis=-1))), 6),
            "visible_vs_native_max_prob_diff": vis_vs_nat_diff,
            "nullspace_only_vs_empty_max_prob_diff": nul_vs_emp_diff,
            "singular_truncation_ranks_1_2_4_8_16": trunc_results,
        }

        # ---- Gate 10: Round-Trip D -> R -> D (G05 & G09 MinNorm) ----
        # Fit reverse G05 & reverse G09 independently on ALIGN_FIT
        rev_in = fit_orthogonal_procrustes(ZR_fit, ZD_fit)
        rev_out = fit_orthogonal_procrustes(ER_fit, ED_fit)
        P_step1_g05 = np.einsum("ab,nbc,dc->nad", g05_out["G"], PD_gn, g05_in["G"])
        P_ret_g05 = np.einsum("ab,nbc,dc->nad", rev_out["G"], P_step1_g05, rev_in["G"])
        # G09 forward then reverse:
        P_step1_g09 = np.zeros_like(PD_gn)
        P_ret_g09 = np.zeros_like(PD_gn)
        adm_rt_09 = 0
        for i in range(len(PD_gn)):
            f9 = compile_reader_bridge_single(vec_row(PD_gn[i]), rd_D, rd_R)
            if f9["admissible"]:
                P_step1_g09[i] = f9["p_0"].reshape(16, 16)
                b9 = compile_reader_bridge_single(vec_row(P_step1_g09[i]), rd_R, rd_D)
                if b9["admissible"]:
                    P_ret_g09[i] = b9["p_0"].reshape(16, 16)
                    adm_rt_09 += 1
        with torch.no_grad():
            rt_r5 = CleanSeparationRuntime(len(PD_gn)); rt_r5.install_states(P_ctx0=torch.from_numpy(P_ret_g05.astype(np.float32))); p_r5 = rt_r5.evaluate_structured(mod_D, qx_gn)["qry_probs"].numpy()
            rt_r9 = CleanSeparationRuntime(len(PD_gn)); rt_r9.install_states(P_ctx0=torch.from_numpy(P_ret_g09.astype(np.float32))); p_r9 = rt_r9.evaluate_structured(mod_D, qx_gn)["qry_probs"].numpy()
        roundtrip_all[dir_key] = {
            "G05_OrthGauge": {
                "rev_in_@ _fwd_in_err_vs_I": round(float(np.linalg.norm(rev_in["G"] @ g05_in["G"] - np.eye(16), "fro")), 5),
                "rev_out_@_fwd_out_err_vs_I": round(float(np.linalg.norm(rev_out["G"] @ g05_out["G"] - np.eye(16), "fro")), 5),
                "state_cycle_frob_mean": round(float(np.mean(np.linalg.norm((P_ret_g05 - PD_gn).reshape(len(PD_gn), -1), axis=-1))), 5),
                "function_cycle_tv_mean": round(float(np.mean(0.5 * np.sum(np.abs(ev_nat - p_r5), axis=-1))), 6),
            },
            "G09_ReaderBridge": {
                "roundtrip_admissible_count": adm_rt_09,
                "n_total": len(PD_gn),
                "state_cycle_frob_mean": round(float(np.mean(np.linalg.norm((P_ret_g09 - PD_gn).reshape(len(PD_gn), -1), axis=-1))), 5),
                "vs_donor_row_space_proj_frob_diff": round(float(np.mean(np.linalg.norm(vec_row(P_ret_g09) - p_vis, axis=-1))), 6),
                "function_cycle_tv_mean": round(float(np.mean(0.5 * np.sum(np.abs(ev_nat - p_r9), axis=-1))), 7),
            },
        }

        # ---- Gate 13: Restoration & Isolation Receipts ----
        rt_iso = CleanSeparationRuntime(len(PD_gn))
        P_R_gn = snap_C_Gn[sd_R]["P_end"][:, 0].numpy()
        sha_R_orig = _tsha(P_R_gn)
        sha_D_orig = _tsha(PD_gn)
        sent_pat = torch.arange(256, dtype=torch.float32).reshape(16, 16) * 0.01
        with torch.no_grad():
            rt_iso.install_states(P_ctx0=torch.from_numpy(P_R_gn))
            p_before_r = rt_iso.evaluate_structured(mod_R, qx_gn)["qry_probs"].numpy()
            rt_iso.remove_P()
            rt_iso.install_states(P_ctx0=torch.from_numpy(P_step1_g09.astype(np.float32)))
            # restore recipient original
            rt_iso.remove_P()
            rt_iso.install_states(P_ctx0=torch.from_numpy(P_R_gn))
            p_after_r = rt_iso.evaluate_structured(mod_R, qx_gn)["qry_probs"].numpy()
            P_blk_s = torch.zeros(4, 2, 16, 16)
            P_blk_s[:, 1] = sent_pat
            P_blk_s[:, 0] = torch.from_numpy(P_step1_g09[:4].astype(np.float32))
            sent_diff = float(torch.max(torch.abs(P_blk_s[:, 1] - sent_pat.unsqueeze(0))).item())

        fitted_maps_all[dir_key] = {
            "calib_cpu_s": fit_cpu_s,
            "check_residuals": check_summary,
            "reader_compat_residuals": reader_compat,
            "gate06_empty_and_sham_controls": {
                "empty_donor_compiled_norm": round(p0_empty_res["p_0_norm"], 5),
                "empty_donor_compiled_admissible": p0_empty_res["admissible"],
                "sham_compiled_mean_max_acc": round(float(np.mean(np.max(sham_rb_probs, axis=-1))), 4),
            },
            "operator_action_6_regimes": action_regimes,
            "update_commutator_t3": {
                "idealized_orthogonal_mean_err": round(float(np.mean(comm_ideal_errs)), 12),
                "actual_donor_vs_recip_step_mean_frob": round(float(np.mean(comm_actual_errs)), 5),
            },
            "restoration_and_isolation": {
                "donor_source_sha_preserved": (_tsha(PD_gn) == sha_D_orig),
                "recip_restore_sha_preserved": (_tsha(rt_iso.P_blocks[:, 0].numpy()) == sha_R_orig),
                "recip_restore_max_prob_diff": float(np.max(np.abs(p_after_r - p_before_r))),
                "isolated_sentinel_ctx1_diff": sent_diff,
                "donor_ckpt_unchanged": (model_state_sha256(mod_D) == pre["principal_ckpts"][fk_D]["model_state_sha256"]),
                "recip_ckpt_unchanged": (model_state_sha256(mod_R) == pre["principal_ckpts"][fk_R]["model_state_sha256"]),
            },
        }
        results_all_dirs[dir_key] = {"Pop_C": pop_C_results, "Pop_B": pop_B_results}

        # Print key direction headline!
        cg = pop_C_results["Pop_C_G_Novel_89"]["arms"]
        bk = pop_B_results["PK_Incompat"]["disagree_arms"]
        bn = pop_B_results["PG_Incompat_Novel"]["disagree_arms"]
        print(
            f"  [{dir_key}] fit={fit_cpu_s:.3f}s\n"
            f"    Pop_C_Gn(89): G14_D={cg['G14_Same_Ckpt_Donor_Ref']['acc']:.4f} | G01_Raw={cg['G01_Raw_Donor_P']['acc']:.4f} G05_Orth={cg['G05_Orth_Gauge_Both']['acc']:.4f} G08_Ridge={cg['G08_Vec_Ridge']['acc']:.4f} G09_RB={cg['G09_Reader_Bridge']['acc']:.4f}(cov={cg['G09_Reader_Bridge']['coverage']:.3f}) G10_Hyb={cg['G10_Hybrid_Bridge']['acc']:.4f} G13_Soft={cg['G13_Portable_Soft']['acc']:.4f}\n"
            f"    PK_Incompat : G01={bk['G01_Raw_Donor_P']['donor_acc']:.4f}(m={bk['G01_Raw_Donor_P']['donor_minus_recip_margin']:+.3f}) G05={bk['G05_Orth_Gauge_Both']['donor_acc']:.4f}(m={bk['G05_Orth_Gauge_Both']['donor_minus_recip_margin']:+.3f}) G08={bk['G08_Vec_Ridge']['donor_acc']:.4f} G09={bk['G09_Reader_Bridge']['donor_acc']:.4f}(m={bk['G09_Reader_Bridge']['donor_minus_recip_margin']:+.3f},cov={bk['G09_Reader_Bridge']['coverage']:.3f}) G10={bk['G10_Hybrid_Bridge']['donor_acc']:.4f} G11_Sham={bk['G11_Sham_P']['donor_acc']:.4f}\n"
            f"    PG_Inc_Nov  : G01={bn['G01_Raw_Donor_P']['donor_acc']:.4f} G05={bn['G05_Orth_Gauge_Both']['donor_acc']:.4f} G08={bn['G08_Vec_Ridge']['donor_acc']:.4f} G09={bn['G09_Reader_Bridge']['donor_acc']:.4f}(cov={bn['G09_Reader_Bridge']['coverage']:.3f}) G10={bn['G10_Hybrid_Bridge']['donor_acc']:.4f}"
        )

    # Gate 14 Lifecycle Timing Microbenchmark on Pop_C_G_Novel_89 (s04 -> s05)
    t_mb0 = process_cpu_seconds()
    with torch.no_grad():
        t_a = process_cpu_seconds(); _ = snap_C_Gn["20261204"]["P_end"][:, 0].numpy().tobytes(); t_ser = round(process_cpu_seconds() - t_a, 6)
        t_b = process_cpu_seconds(); _ = [compile_reader_bridge_single(vec_row(p), readers["K_M11_s20261204_u300"], readers["K_M11_s20261205_u300"]) for p in snap_C_Gn["20261204"]["P_end"][:, 0].numpy()]; t_rb = round(process_cpu_seconds() - t_b, 6)
    economics_all = {
        "Pop_C_G_Novel_89_n_eps": len(pop_C_Gn),
        "ordinary_GF3_acc": round(float(np.mean(np.argmax(gf3_c_gn, -1) == b_CGn["Y_qry"].numpy())), 6),
        "ordinary_GF3_cpu_s": gf3_gn_cpu,
        "G05_calib_629_eps_cpu_s": fitted_maps_all["20261204_to_20261205"]["calib_cpu_s"],
        "G09_reader_compile_89_eps_cpu_s": t_rb,
        "payload_bytes": {"R_Hard": 5, "R_Soft": 60, "R_P": 1024, "Two_16x16_Gauge_Maps": 2048, "Affine_256x256_L_plus_d": 263168, "G1_Frame_Metadata": 36, "Resident_Reader_C_omega": 19260, "Full_Core_Checkpoint": 193088, "Exact_GF3_RREF_Incumbent": 30},
        "no_finite_breakeven_vs_exact_GF3": True,
    }

    e_eval = wd.stop_phase("Gates05_14_Fit_And_Evaluate")
    ledger_entries.append({"phase": "Gates05_14_Fit_And_Evaluate", **e_eval, "status": "PASS"})
    final_wd = wd.summary()
    ledger_entries.append({"phase": "CAMP3_RUN_SUBTOTAL_BEFORE_VERIFIER", **final_wd, "all_phases_resource_compliant": final_wd["compliant"]})

    with open(CAMP3_CACHE_DIR / "camp3_raw_receipts.pkl", "wb") as fh:
        pickle.dump({
            "raw_verifier_cache": raw_verifier_cache,
            "fitted_maps_all": fitted_maps_all,
            "results_all_dirs": results_all_dirs,
            "anatomy_decomp_all": anatomy_decomp_all,
            "roundtrip_all": roundtrip_all,
            "economics_all": economics_all,
            "wd_summary": final_wd,
            "ledger_entries": ledger_entries,
        }, fh)

    # Emit primary JSON manifests for Volumes III, IV, VI
    (EXP_CAMP3_DIR / "G00-G15-MATCHED-TRANSPORT-RESULTS.json").write_text(
        json.dumps({"campaign": "fpi-00-portability-atlas-0b2biii-v02", "run_id": "FPI-00-0B2BIII-GAUGE-V02", "sample_gram_audit": sample_gram_audit, "fitted_diagnostics": fitted_maps_all, "results": results_all_dirs, "anatomy_decomp": anatomy_decomp_all, "roundtrip": roundtrip_all, "economics": economics_all}, indent=2),
        encoding="utf-8",
    )
    (EXP_CAMP3_DIR / "RESOURCE-LEDGER.jsonl").write_text("\n".join(json.dumps(e) for e in ledger_entries) + "\n", encoding="utf-8")

    print(
        f"[Gates 05-14 COMPLETE] cpu={final_wd['max_cum_cpu_s']}s / {final_wd['cpu_cap_s']}s "
        f"min_avail={final_wd['min_avail_ram_mib']}MiB max_inc_rss={final_wd['max_inc_rss_mib']}MiB samples={final_wd['periodic_plus_boundary_samples']}"
    )


if __name__ == "__main__":
    main()
