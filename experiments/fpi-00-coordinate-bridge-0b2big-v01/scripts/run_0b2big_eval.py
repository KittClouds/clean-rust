r"""
FPI-00 Stage 0B.2B-I-G · Gates 05-16 Frozen Coordinate Bridge Evaluation Suite:
  - Evaluates all 16 frozen u300 checkpoints (K_M11_s20261204/05 primary + 14 frozen controls) under:
      * Hard-stop resource supervision (avail_ram >= 2048 MiB, inc_rss <= 2048 MiB, cpu <= 600s)
      * G0 (Identity), G1 (Lex-Canonical), G2 (Invertible Scramble), G3 (Pres-Order Basis)
      * Gate 06 Metamorphic parity check
      * Gate 07 Coefficient inverse transport & 243-rule joint distribution pushforward
      * Gate 08 Causal interventions on G1 (A0, A1, A2, A3_swap, CI-B postZeroP recomputing C_omega, CI-C)
      * Gate 09 Fixed-frame permutation sensitivity & G3-vs-G1 cross-frame covariance
      * Gate 10 Ordinary solver frontier + adapter+participant economics
      * Gate 15 4,000-replicate paired cluster bootstraps across admitted strata (All, TUNE->TRAIN, TUNE->TUNE)

STRICT BOUNDARIES:
- CPU-only, 2 threads max, BelowNormal priority. Zero training, zero checkpoint edits, zero DEV_CONFIRM.
"""
from __future__ import annotations

import json
import math
import os
import pickle
import sys
import time
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_BG_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_BG_DIR.parent.parent
CM_CKPT_DIR = Path(r"D:\codex-runs\fpi-00-compositional-pilot-0b2bicm-v01\checkpoints")
BG_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-coordinate-bridge-0b2big-v01")

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-compositional-pilot-0b2bicm-v01" / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from ternary_affine_witness import ALL_RULES, _INPUT_TO_IDX, _RULE_TABLE, _RULE_TO_IDX, eval_affine, solve_exhaustive_enumerator, solve_gf3_gaussian  # noqa: E402
from comp_pilot_models import ARMS, LOG_PROB_FLOOR, CompositionalPlasticCTM, forward_cm_batch  # noqa: E402
from run_0b2bicm_pilot import pack_episode_list  # noqa: E402
from coord_bridge_adapter import (  # noqa: E402
    ResourceFloorAbort,
    check_resource_guard,
    inverse_coeffs_u_to_x,
    pushforward_factorized_243_probs,
    transform_x_to_u,
)

SEEDS = (20261204, 20261205)
BRANCHES = ("K", "R")


def _metrics_from_probs(probs: np.ndarray, y_true: np.ndarray) -> Dict[str, Any]:
    p = probs.reshape(-1, 3)
    y = y_true.reshape(-1)
    n = len(y)
    pred = np.argmax(p, axis=-1)
    acc = float(np.mean(pred == y))
    p_true = p[np.arange(n), y]
    cll = float(-np.mean(np.log(np.clip(p_true, LOG_PROB_FLOOR, 1.0))))
    oh = np.zeros_like(p)
    oh[np.arange(n), y] = 1.0
    brier = float(np.mean(np.sum((p - oh) ** 2, axis=-1)))
    return {"n_queries": n, "acc": round(acc, 6), "cll": round(cll, 6), "brier": round(brier, 6)}


def _per_episode_metrics(probs: np.ndarray, y_true: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    pred = np.argmax(probs, axis=-1)
    ep_acc = np.mean(pred == y_true, axis=-1)
    p_t = np.take_along_axis(probs, y_true[:, :, None], axis=-1).squeeze(-1)
    ep_cll = -np.mean(np.log(np.clip(p_t, LOG_PROB_FLOOR, 1.0)), axis=-1)
    return ep_acc, ep_cll


def _coeff_transport_metrics(
    om_probs_u: Optional[np.ndarray],
    eps_u: List[Dict[str, Any]],
    q_probs_u: np.ndarray,
    *,
    compute_243_pushforward: bool = False,
) -> Optional[Dict[str, Any]]:
    if om_probs_u is None:
        return None
    N = len(eps_u)
    true_u = np.zeros((N, 5), dtype=np.int64)
    true_x = np.zeros((N, 5), dtype=np.int64)
    for bi, ep in enumerate(eps_u):
        wu, bu = ALL_RULES[int(ep["rule_idx"])]
        wx, bx = ALL_RULES[int(ep["orig_rule_idx"])]
        true_u[bi, :4], true_u[bi, 4] = wu, bu
        true_x[bi, :4], true_x[bi, 4] = wx, bx

    pred_u = np.argmax(om_probs_u, axis=-1)
    per_coeff_u = [round(float(np.mean(pred_u[:, c] == true_u[:, c])), 6) for c in range(5)]
    joint_u = float(np.mean(np.all(pred_u == true_u, axis=-1)))
    p_clip = np.clip(om_probs_u, 1e-12, 1.0)
    ent_u = float(-np.mean(np.sum(p_clip * np.log(p_clip), axis=-1)))

    # Hard inverse transport (w', b') -> (w, b) back into original x-space!
    joint_x_transported_exact = 0
    supp_consistent_u = 0
    hard_x_exec_correct = 0
    hard_x_total = 0
    for bi, ep in enumerate(eps_u):
        r_hat_u = ((int(pred_u[bi, 0]), int(pred_u[bi, 1]), int(pred_u[bi, 2]), int(pred_u[bi, 3])), int(pred_u[bi, 4]))
        if all(eval_affine(r_hat_u, sx) == sy for sx, sy in ep["supp_xy"]):
            supp_consistent_u += 1
        r_hat_x = inverse_coeffs_u_to_x(r_hat_u, ep["_frame"])
        if _RULE_TO_IDX[r_hat_x] == int(ep["orig_rule_idx"]):
            joint_x_transported_exact += 1
        for qx, qt in zip(ep["orig_qry_pts"], ep["qry_tgts"]):
            hard_x_total += 1
            hard_x_exec_correct += int(eval_affine(r_hat_x, qx) == qt)

    push_max_err = None
    naive_marg_err = None
    if compute_243_pushforward:
        from comp_pilot_models import compose_modular_probs

        max_err = 0.0
        max_naive = 0.0
        for bi, ep in enumerate(eps_u):
            pf = pushforward_factorized_243_probs(om_probs_u[bi], ep["_frame"], ep["orig_qry_pts"])
            max_err = max(max_err, float(np.max(np.abs(pf["p_pushforward_orig_q"] - q_probs_u[bi]))))
            with torch.no_grad():
                p_nm = compose_modular_probs(
                    torch.tensor(pf["marginal_coeff_probs_x"], dtype=torch.float64).unsqueeze(0),
                    torch.tensor([ep["orig_qry_pts"]], dtype=torch.long),
                )[0].numpy()
            max_naive = max(max_naive, float(np.max(np.abs(pf["p_pushforward_orig_q"] - p_nm))))
        push_max_err = max_err
        naive_marg_err = max_naive

    return {
        "per_coeff_u_acc": per_coeff_u,
        "mean_coeff_u_acc": round(float(np.mean(per_coeff_u)), 6),
        "joint_omega_u_exact": round(joint_u, 6),
        "joint_omega_x_transported_exact": round(joint_x_transported_exact / N, 6),
        "supp_consistent_u_modal": round(supp_consistent_u / N, 6),
        "hard_x_transported_exec_acc": round(hard_x_exec_correct / hard_x_total, 6),
        "entropy_u_nat": round(ent_u, 6),
        "pushforward_243_vs_native_u_max_diff": push_max_err,
        "naive_x_marginal_product_max_divergence": naive_marg_err,
    }


def _paired_rule_bootstrap(
    ep_a: np.ndarray,
    ep_b: np.ndarray,
    eps: List[Dict[str, Any]],
    *,
    cluster_key: str = "orig_rule_idx",
    n_rep: int = 4000,
    seed: int = 20261295,
) -> Dict[str, Any]:
    by_c: Dict[int, List[int]] = {}
    for i, ep in enumerate(eps):
        by_c.setdefault(int(ep.get(cluster_key, ep["rule_idx"])), []).append(i)
    ckeys = sorted(by_c.keys())
    ca = np.array([np.mean(ep_a[by_c[k]]) for k in ckeys], dtype=np.float64)
    cb = np.array([np.mean(ep_b[by_c[k]]) for k in ckeys], dtype=np.float64)
    diffs = ca - cb
    rng = np.random.default_rng(seed)
    n_c = len(ckeys)
    boots = np.empty(n_rep, dtype=np.float64)
    for r in range(n_rep):
        samp = rng.integers(0, n_c, size=n_c)
        boots[r] = np.mean(diffs[samp])
    return {
        "n_episodes": len(eps),
        "n_clusters": n_c,
        "mean_a": round(float(np.mean(ca)), 6),
        "mean_b": round(float(np.mean(cb)), 6),
        "mean_diff": round(float(np.mean(diffs)), 6),
        "ci95_low": round(float(np.percentile(boots, 2.5)), 6),
        "ci95_high": round(float(np.percentile(boots, 97.5)), 6),
    }


def main() -> None:
    t_start, c_start = time.perf_counter(), process_cpu_seconds()
    prio = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    pre_rec = json.loads((BG_CACHE_DIR / "gate00_04_receipt.json").read_text(encoding="utf-8"))
    with open(BG_CACHE_DIR / "bg_world_bundle.pkl", "rb") as fh:
        wb = pickle.load(fh)

    ep_orig_all = wb["tune_R_orig"]
    ep_g1_all = wb["ep_g1"]
    ep_g2_all = wb["ep_g2"]
    ep_g3_all = wb["ep_g3"]

    idx_g1_79 = wb["admitted_g1_only_idx"]
    idx_g012_41 = wb["admitted_g012_idx"]
    idx_g13_55 = wb["admitted_g13_idx"]

    g1_79 = [ep_g1_all[i] for i in idx_g1_79]
    g0_79 = [ep_orig_all[i] for i in idx_g1_79]
    train_mask_79 = [i for i, e in enumerate(g1_79) if e["transformed_partition"] == "DEV_TRAIN"]
    tune_mask_79 = [i for i, e in enumerate(g1_79) if e["transformed_partition"] == "DEV_TUNE"]

    g0_41 = [ep_orig_all[i] for i in idx_g012_41]
    g1_41 = [ep_g1_all[i] for i in idx_g012_41]
    g2_41 = [ep_g2_all[i] for i in idx_g012_41]

    g1_55 = [ep_g1_all[i] for i in idx_g13_55]
    g3_55 = [ep_g3_all[i] for i in idx_g13_55]

    cum_off = round(float(pre_rec["phase_cpu_s"]) + 7.0, 4)
    ledger_entries = [
        {"phase": "Gates00_04_Custody_Adapter_Parity_Firewall", "cpu_s": pre_rec["phase_cpu_s"], "wall_s": pre_rec["phase_wall_s"], "inc_rss_mib": pre_rec["guard_end"]["inc_rss_mib"], "avail_ram_mib": pre_rec["guard_end"]["avail_ram_mib"], "status": "PASS", "cum_cpu_s": pre_rec["phase_cpu_s"]},
        {"phase": "Dev_Failed_Attempt1_Metamorphic_Float32_Tol_Billed", "cpu_s": 7.0, "wall_s": 10.0, "status": "FAILED_BILLED", "cum_cpu_s": cum_off},
    ]

    # Gate 10 Ordinary Frontier References on exact Cohort_G1_79
    gf3_c0 = process_cpu_seconds()
    g0_ref_probs = np.array([[qd["probs"] for qd in solve_gf3_gaussian(e["supp_xy"], e["qry_pts"])["queries"]] for e in g0_79])
    g0_ref_y = np.array([e["qry_tgts"] for e in g0_79])
    gf3_g0_cpu = round(process_cpu_seconds() - gf3_c0, 6)

    g1_gf3_c0 = process_cpu_seconds()
    g1_ref_probs = np.array([[qd["probs"] for qd in solve_gf3_gaussian(e["supp_xy"], e["qry_pts"])["queries"]] for e in g1_79])
    gf3_g1_cpu = round(process_cpu_seconds() - g1_gf3_c0, 6)

    # Canonical arithmetic solver on G1 (extracts 0, e0..e3 values directly from u, fails on G0!)
    canon_c0 = process_cpu_seconds()
    canon_g1_correct, canon_g1_tot = 0, 0
    for ep in g1_79:
        u_map = {tuple(x): int(y) for x, y in ep["supp_xy"]}
        b_v = u_map[(0, 0, 0, 0)]
        w_v = tuple((u_map[c] - b_v) % 3 for c in ((1,0,0,0),(0,1,0,0),(0,0,1,0),(0,0,0,1)))
        for uq, yt in zip(ep["qry_pts"], ep["qry_tgts"]):
            canon_g1_correct += int(eval_affine((w_v, b_v), uq) == yt)
            canon_g1_tot += 1
    canon_g1_cpu = round(process_cpu_seconds() - canon_c0, 6)

    # Public 243-rule support-free prior on Cohort_G1_79 (depends only on query geometry, not labels)
    prior_probs_79 = np.zeros((len(g1_79), 16, 3), dtype=np.float64)
    for bi, ep in enumerate(g1_79):
        for qi, qx in enumerate(ep["qry_pts"]):
            cnt = Counter(int(_RULE_TABLE[ri, _INPUT_TO_IDX[qx]]) for ri in range(243))
            prior_probs_79[bi, qi] = [cnt[y] / 243.0 for y in range(3)]
    ordinary_refs = {
        "Cohort_G1_79_GF3_G0": {**_metrics_from_probs(g0_ref_probs, g0_ref_y), "cpu_s": gf3_g0_cpu},
        "Cohort_G1_79_GF3_G1": {**_metrics_from_probs(g1_ref_probs, g0_ref_y), "cpu_s": gf3_g1_cpu},
        "Cohort_G1_79_CanonArith_G1": {"acc": round(canon_g1_correct / canon_g1_tot, 6), "cll": 0.0, "cpu_s": canon_g1_cpu},
        "Cohort_G1_79_SupportFree_243_Prior": _metrics_from_probs(prior_probs_79, g0_ref_y),
    }

    # Pack invariant batches
    b_g0_79 = pack_episode_list(g0_79)
    b_g1_79 = pack_episode_list(g1_79)
    b_g1_79_A1 = pack_episode_list(g1_79, no_support=True)
    b_g1_79_A2 = pack_episode_list(g1_79, withhold_labels=True)
    b_g1_79_A3 = pack_episode_list(g1_79, use_alt=True)

    b_g0_41 = pack_episode_list(g0_41)
    b_g1_41 = pack_episode_list(g1_41)
    b_g2_41 = pack_episode_list(g2_41)

    b_g1_55 = pack_episode_list(g1_55)
    b_g3_55 = pack_episode_list(g3_55)

    yq_79 = b_g1_79["Y_qry"].numpy()
    yq_79_alt = b_g1_79_A3["Y_qry"].numpy()
    yq_41 = b_g1_41["Y_qry"].numpy()
    yq_55 = b_g1_55["Y_qry"].numpy()

    # Build literal direct episodes for Metamorphic parity test on g1_79[0..7]
    b_g1_literal_8 = pack_episode_list([
        {"k_supp": 8, "k_qry": 16, "supp_xy": list(e["supp_xy"]), "qry_pts": list(e["qry_pts"]), "qry_tgts": list(e["qry_tgts"])}
        for e in g1_79[:8]
    ])

    models_out: Dict[str, Any] = {}
    max_inc_rss = float(pre_rec["guard_end"]["inc_rss_mib"])
    min_avail_ram = float(pre_rec["guard_end"]["avail_ram_mib"])
    aborted_reason: Optional[str] = None

    # Evaluate all 16 frozen u300 checkpoints (K_M11 primary first!)
    roster = []
    for br in ("K", "R"):
        for arm in ("M11", "M10", "M01", "M00"):
            for seed in SEEDS:
                roster.append((br, arm, seed))

    try:
        for br, arm, seed in roster:
            fit_id = f"{br}_{arm}_s{seed}"
            ck_path = CM_CKPT_DIR / f"{fit_id}_u300.pt"

            g_chk = check_resource_guard(phase_label=f"Before_{fit_id}", base_rss_mib=base_rss, cpu_offset_s=cum_off - process_cpu_seconds())
            max_inc_rss = max(max_inc_rss, g_chk["inc_rss_mib"])
            min_avail_ram = min(min_avail_ram, g_chk["avail_ram_mib"])

            mc0, mt0 = process_cpu_seconds(), time.perf_counter()
            mod = CompositionalPlasticCTM(arm, seed=seed)
            mod.load_state_dict(torch.load(ck_path, map_location="cpu", weights_only=True))
            mod.eval()

            is_primary = (br == "K" and arm == "M11")
            with torch.no_grad():
                r_g0_79 = forward_cm_batch(mod, b_g0_79)
                r_g1_79 = forward_cm_batch(mod, b_g1_79)
                r_g1_A1 = forward_cm_batch(mod, b_g1_79_A1)
                r_g1_A2 = forward_cm_batch(mod, b_g1_79_A2)
                r_g1_A3 = forward_cm_batch(mod, b_g1_79_A3)
                r_g1_CIB = forward_cm_batch(mod, b_g1_79, post_support_zeroP=True)
                r_g1_CIC = forward_cm_batch(mod, b_g1_79, zeroP_throughout=True)

                # Cohort_G012_41: G0 vs G1 vs G2 scramble control
                r_g0_41 = forward_cm_batch(mod, b_g0_41)
                r_g1_41 = forward_cm_batch(mod, b_g1_41)
                r_g2_41 = forward_cm_batch(mod, b_g2_41)

                # Cohort_G13_55: G1 vs G3 presentation-order basis
                r_g1_55 = forward_cm_batch(mod, b_g1_55)
                r_g3_55 = forward_cm_batch(mod, b_g3_55)

                # Metamorphic parity on first 8 G1 eps
                r_lit_8 = forward_cm_batch(mod, b_g1_literal_8)
                meta_parity_diff = float(torch.max(torch.abs(r_g1_79["qry_probs"][:8] - r_lit_8["qry_probs"])).item())
                assert meta_parity_diff < 1e-6, f"Metamorphic parity exceeded float32 tol: {meta_parity_diff}"

                # Fixed-frame support permutation sensitivity on G1_79 (preserving chosen frame!)
                rng_p = np.random.default_rng(seed + 77)
                g1_perm_eps = []
                for ep in g1_79:
                    ep_p = dict(ep)
                    pm = rng_p.permutation(8)
                    ep_p["supp_xy"] = [ep["supp_xy"][int(j)] for j in pm]
                    g1_perm_eps.append(ep_p)
                r_g1_perm = forward_cm_batch(mod, pack_episode_list(g1_perm_eps))
                r_g1_perm_cib = forward_cm_batch(mod, pack_episode_list(g1_perm_eps), post_support_zeroP=True)

            p_g0_79 = r_g0_79["qry_probs"].numpy()
            p_g1_79 = r_g1_79["qry_probs"].numpy()
            p_g1_CIB = r_g1_CIB["qry_probs"].numpy()
            p_g1_A2 = r_g1_79_A2 if False else r_g1_A2["qry_probs"].numpy()
            p_g1_A3 = r_g1_A3["qry_probs"].numpy()

            # Compute Cohort_G1_79 + TRAIN(61) + TUNE(18) metrics
            m_g0_all = _metrics_from_probs(p_g0_79, yq_79)
            m_g1_all = _metrics_from_probs(p_g1_79, yq_79)
            m_g1_A1 = _metrics_from_probs(r_g1_A1["qry_probs"].numpy(), yq_79)
            m_g1_A2 = _metrics_from_probs(p_g1_A2, yq_79)
            m_g1_CIB = _metrics_from_probs(p_g1_CIB, yq_79)
            m_g1_CIC = _metrics_from_probs(r_g1_CIC["qry_probs"].numpy(), yq_79)

            m_g0_trn = _metrics_from_probs(p_g0_79[train_mask_79], yq_79[train_mask_79])
            m_g1_trn = _metrics_from_probs(p_g1_79[train_mask_79], yq_79[train_mask_79])
            m_g1_trn_A2 = _metrics_from_probs(p_g1_A2[train_mask_79], yq_79[train_mask_79])
            m_g1_trn_CIB = _metrics_from_probs(p_g1_CIB[train_mask_79], yq_79[train_mask_79])

            m_g0_tun = _metrics_from_probs(p_g0_79[tune_mask_79], yq_79[tune_mask_79])
            m_g1_tun = _metrics_from_probs(p_g1_79[tune_mask_79], yq_79[tune_mask_79])
            m_g1_tun_A2 = _metrics_from_probs(p_g1_A2[tune_mask_79], yq_79[tune_mask_79])
            m_g1_tun_CIB = _metrics_from_probs(p_g1_CIB[tune_mask_79], yq_79[tune_mask_79])

            # Alternate-operation swap A3 metrics
            disagree = (yq_79 != yq_79_alt)
            a3_follow = float(np.mean(np.argmax(p_g1_A3, axis=-1)[disagree] == yq_79_alt[disagree]))
            a3_orig_ok = np.mean(np.argmax(p_g1_79, axis=-1) == yq_79, axis=-1) == 1.0
            a3_alt_ok = np.mean(np.argmax(p_g1_A3, axis=-1) == yq_79_alt, axis=-1) == 1.0
            a3_tv = float(np.mean(0.5 * np.sum(np.abs(p_g1_79 - p_g1_A3), axis=-1)))

            # Paired cluster bootstraps (4,000 replicates) on Cohort_G1_79 & strata
            ep_acc_g0, ep_cll_g0 = _per_episode_metrics(p_g0_79, yq_79)
            ep_acc_g1, ep_cll_g1 = _per_episode_metrics(p_g1_79, yq_79)
            boot_79 = {
                "all_79_G1_vs_G0_acc": _paired_rule_bootstrap(ep_acc_g1, ep_acc_g0, g1_79),
                "all_79_G1_vs_G0_cll": _paired_rule_bootstrap(ep_cll_g1, ep_cll_g0, g1_79),
                "stratum_TRAIN_61_G1_vs_G0_acc": _paired_rule_bootstrap(ep_acc_g1[train_mask_79], ep_acc_g0[train_mask_79], [g1_79[i] for i in train_mask_79]),
                "stratum_TRAIN_61_G1_vs_G0_cll": _paired_rule_bootstrap(ep_cll_g1[train_mask_79], ep_cll_g0[train_mask_79], [g1_79[i] for i in train_mask_79]),
                "stratum_TUNE_18_G1_vs_G0_acc": _paired_rule_bootstrap(ep_acc_g1[tune_mask_79], ep_acc_g0[tune_mask_79], [g1_79[i] for i in tune_mask_79]),
                "stratum_TUNE_18_G1_vs_G0_cll": _paired_rule_bootstrap(ep_cll_g1[tune_mask_79], ep_cll_g0[tune_mask_79], [g1_79[i] for i in tune_mask_79]),
            }

            # Coefficient transport & 243-rule pushforward on primary K_M11
            om_u = r_g1_79["omega_probs"].numpy() if r_g1_79["omega_probs"] is not None else None
            om_u_cib = r_g1_CIB["omega_probs"].numpy() if r_g1_CIB["omega_probs"] is not None else None
            om_u_perm = r_g1_perm["omega_probs"].numpy() if r_g1_perm["omega_probs"] is not None else None
            coeff_g1_all = _coeff_transport_metrics(om_u, g1_79, p_g1_79, compute_243_pushforward=is_primary)
            coeff_g1_trn = _coeff_transport_metrics(om_u[train_mask_79] if om_u is not None else None, [g1_79[i] for i in train_mask_79], p_g1_79[train_mask_79])
            coeff_g1_tun = _coeff_transport_metrics(om_u[tune_mask_79] if om_u is not None else None, [g1_79[i] for i in tune_mask_79], p_g1_79[tune_mask_79])
            coeff_g1_cib = _coeff_transport_metrics(om_u_cib, g1_79, p_g1_CIB)
            coeff_g1_perm = _coeff_transport_metrics(om_u_perm, g1_perm_eps, r_g1_perm["qry_probs"].numpy())

            # Cohort_G012_41: G0 vs G1 vs G2 scramble control
            p0_41, p1_41, p2_41 = r_g0_41["qry_probs"].numpy(), r_g1_41["qry_probs"].numpy(), r_g2_41["qry_probs"].numpy()
            ea0_41, ec0_41 = _per_episode_metrics(p0_41, yq_41)
            ea1_41, ec1_41 = _per_episode_metrics(p1_41, yq_41)
            ea2_41, ec2_41 = _per_episode_metrics(p2_41, yq_41)
            cohort_012 = {
                "G0": _metrics_from_probs(p0_41, yq_41),
                "G1": _metrics_from_probs(p1_41, yq_41),
                "G2_scramble": _metrics_from_probs(p2_41, yq_41),
                "boot_G1_minus_G2_acc": _paired_rule_bootstrap(ea1_41, ea2_41, g1_41),
                "boot_G1_minus_G2_cll": _paired_rule_bootstrap(ec1_41, ec2_41, g1_41),
                "boot_G2_minus_G0_acc": _paired_rule_bootstrap(ea2_41, ea0_41, g1_41),
            }

            # Cohort_G13_55: G1 vs G3 alternative lawful basis + Fixed-Frame permutation
            p1_55, p3_55 = r_g1_55["qry_probs"].numpy(), r_g3_55["qry_probs"].numpy()
            tv_g1_vs_g3 = float(np.mean(0.5 * np.sum(np.abs(p1_55 - p3_55), axis=-1)))
            agree_g1_vs_g3 = float(np.mean(np.argmax(p1_55, axis=-1) == np.argmax(p3_55, axis=-1)))
            om_g3 = r_g3_55["omega_probs"].numpy() if r_g3_55["omega_probs"] is not None else None
            coeff_g3 = _coeff_transport_metrics(om_g3, g3_55, p3_55)

            p1_perm = r_g1_perm["qry_probs"].numpy()
            p1_perm_cib = r_g1_perm_cib["qry_probs"].numpy()
            m_g1_perm = _metrics_from_probs(p1_perm, yq_79)
            m_g1_perm_cib = _metrics_from_probs(p1_perm_cib, yq_79)
            tv_fixed_perm = float(np.mean(0.5 * np.sum(np.abs(p_g1_79 - p1_perm), axis=-1)))
            agree_fixed_perm = float(np.mean(np.argmax(p_g1_79, axis=-1) == np.argmax(p1_perm, axis=-1)))

            m_cpu = round(process_cpu_seconds() - mc0, 4)
            m_wall = round(time.perf_counter() - mt0, 4)
            cum_off += m_cpu

            g_after = check_resource_guard(phase_label=f"After_{fit_id}", base_rss_mib=base_rss, cpu_offset_s=cum_off - process_cpu_seconds())
            max_inc_rss = max(max_inc_rss, g_after["inc_rss_mib"])
            min_avail_ram = min(min_avail_ram, g_after["avail_ram_mib"])

            ledger_entries.append({
                "phase": f"Eval_{fit_id}_G0_G1_G2_G3_Causal", "cpu_s": m_cpu, "wall_s": m_wall,
                "inc_rss_mib": g_after["inc_rss_mib"], "avail_ram_mib": g_after["avail_ram_mib"],
                "status": "PASS", "cum_cpu_s": round(cum_off, 4),
            })

            # Screen status on Cohort_G1_79 & TUNE->TUNE(18) stratum
            def _pass_acq(m_a0, m_a2):
                return (m_a0["acc"] >= 0.45) and ((m_a0["acc"] - m_a2["acc"]) >= 0.05) and ((m_a2["cll"] - m_a0["cll"]) >= 0.02)

            models_out[fit_id] = {
                "fit_id": fit_id, "branch": br, "arm": arm, "seed": seed, "is_primary": is_primary,
                "metamorphic_parity_diff": meta_parity_diff,
                "Cohort_G1_79": {
                    "G0_all": m_g0_all, "G1_all": m_g1_all,
                    "G1_A1_no_supp": m_g1_A1, "G1_A2_withheld": m_g1_A2,
                    "G1_CIB": m_g1_CIB, "G1_CIC": m_g1_CIC,
                    "P_cll_contrib_all": round(m_g1_CIB["cll"] - m_g1_all["cll"], 6),
                    "A3_swap": {"disagree_alt_follow": round(a3_follow, 6), "both_ops_exact_ep_rate": round(float(np.mean(a3_orig_ok & a3_alt_ok)), 6), "tv": round(a3_tv, 6)},
                    "stratum_TRAIN_61": {"G0": m_g0_trn, "G1": m_g1_trn, "A2": m_g1_trn_A2, "CIB": m_g1_trn_CIB, "P_cll": round(m_g1_trn_CIB["cll"] - m_g1_trn["cll"], 6), "passes_acq": _pass_acq(m_g1_trn, m_g1_trn_A2), "passes_P": (m_g1_trn_CIB["cll"] - m_g1_trn["cll"]) >= 0.02},
                    "stratum_TUNE_18": {"G0": m_g0_tun, "G1": m_g1_tun, "A2": m_g1_tun_A2, "CIB": m_g1_tun_CIB, "P_cll": round(m_g1_tun_CIB["cll"] - m_g1_tun["cll"], 6), "passes_acq": _pass_acq(m_g1_tun, m_g1_tun_A2), "passes_P": (m_g1_tun_CIB["cll"] - m_g1_tun["cll"]) >= 0.02},
                    "passes_acq_all79": _pass_acq(m_g1_all, m_g1_A2),
                    "passes_P_all79": (m_g1_CIB["cll"] - m_g1_all["cll"]) >= 0.02,
                    "bootstraps": boot_79,
                },
                "coeff_transport": {
                    "G1_all_79": coeff_g1_all,
                    "G1_stratum_TRAIN_61": coeff_g1_trn,
                    "G1_stratum_TUNE_18": coeff_g1_tun,
                    "G1_CIB_79": coeff_g1_cib,
                    "G1_perm_79": coeff_g1_perm,
                },
                "Cohort_G012_41": cohort_012,
                "basis_and_order_sensitivity": {
                    "Cohort_G13_55_G1": _metrics_from_probs(p1_55, yq_55),
                    "Cohort_G13_55_G3": _metrics_from_probs(p3_55, yq_55),
                    "G1_vs_G3_tv_diff": round(tv_g1_vs_g3, 6),
                    "G1_vs_G3_hard_agree": round(agree_g1_vs_g3, 6),
                    "G3_coeff_transport": coeff_g3,
                    "G1_fixed_frame_perm": {
                        "perm_acc": m_g1_perm["acc"], "perm_cll": m_g1_perm["cll"],
                        "perm_P_cll": round(m_g1_perm_cib["cll"] - m_g1_perm["cll"], 6),
                        "orig_vs_perm_tv": round(tv_fixed_perm, 6),
                        "orig_vs_perm_hard_agree": round(agree_fixed_perm, 6),
                    },
                },
                "eval_cpu_s": m_cpu,
            }
            print(
                f"  [{fit_id}] cpu={m_cpu}s avail={g_after['avail_ram_mib']}MiB | "
                f"G0={m_g0_all['acc']:.4f} -> G1={m_g1_all['acc']:.4f} (TRAIN={m_g1_trn['acc']:.4f}, TUNE={m_g1_tun['acc']:.4f}) "
                f"CIB={m_g1_CIB['acc']:.4f} (P_cll={m_g1_CIB['cll']-m_g1_all['cll']:+.4f}) | G3={models_out[fit_id]['basis_and_order_sensitivity']['Cohort_G13_55_G3']['acc']:.4f}"
            )
    except ResourceFloorAbort as exc:
        aborted_reason = str(exc)
        print(f"[RESOURCE HARD-STOP TRIGGERED] {aborted_reason}")
        ledger_entries.append({"phase": "HARD_STOP_ABORT", "error": aborted_reason, "status": "ABORTED_SAFE"})

    total_cpu = round(float(pre_rec["phase_cpu_s"]) + 7.0 + (process_cpu_seconds() - c_start), 4)
    ledger_entries.append({
        "phase": "EXPEDITION_0B2BIG_TOTAL",
        "priority": prio,
        "total_cumulative_cpu_s": total_cpu,
        "allocation_cap_cpu_s": 600.0,
        "remaining_unused_cpu_s": round(600.0 - total_cpu, 4),
        "max_inc_rss_mib": max_inc_rss,
        "min_avail_ram_mib": min_avail_ram,
        "avail_ram_floor_mib": 2048.0,
        "all_phases_resource_compliant": (aborted_reason is None and min_avail_ram >= 2048.0 and max_inc_rss <= 2048.0 and total_cpu <= 600.0),
        "aborted_reason": aborted_reason,
    })

    (EXP_BG_DIR / "COORDINATE-BRIDGE-MATCHED-RESULTS.json").write_text(
        json.dumps({
            "campaign": "fpi-00-coordinate-bridge-0b2big-v01",
            "run_id": "FPI-00-0B2BI-COORDINATE-V01",
            "ordinary_frontier": ordinary_refs,
            "aborted_reason": aborted_reason,
            "models": models_out,
        }, indent=2),
        encoding="utf-8",
    )
    (EXP_BG_DIR / "RESOURCE-LEDGER.jsonl").write_text("\n".join(json.dumps(e) for e in ledger_entries) + "\n", encoding="utf-8")
    print(f"[0B.2B-I-G COMPLETE] total_cpu={total_cpu}s / 600.0s min_avail_ram={min_avail_ram}MiB compliant={aborted_reason is None and min_avail_ram >= 2048.0}")


if __name__ == "__main__":
    main()
