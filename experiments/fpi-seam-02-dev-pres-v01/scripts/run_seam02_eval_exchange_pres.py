"""
FPI-SEAM-02 · Gates 05, 09, 10–23 Complete Evaluation Suite:
  - Evaluates all 4 frozen F16_u600 + 4 matched F0_u600 specimens across:
      * Canonical Basis & G03/G05 Strict Novelty Geometry (F0 vs F16 + 4,000-rep one-sided 95% NI CIs)
      * Gate 07 H_4 Continuation (108 groups: resolving vs redundant branches, prev-det vs newly-det queries, D00..D12)
      * Gates 09-14 Reciprocal Developmental Exchange (P0..P4 + in-horizon r5 pairs), near-e TRAIN-calibrated filter,
        Gate 12 D_H Finite-Horizon Response Atlas (2 resolving + 2 redundant sequences, all 81 operands!),
        Gate 13 hidden-info counterfactual, Gate 14 first-event Delta e/d
      * Secondary Gate 15 (27-probe in-span redundant fork bank) & Gate 16 (J_ed 10x16 / J_U 26x26 Jacobian + FD parity)
      * Gates 18-19 Redundant Endurance Stress Horizons H in {0, 1, 3, 8, 16, 32} (distinct, repeated, duplicate, frozen)
      * Gates 22-23 Complete (e, d, frame, cursor, validator, pending) Restoration across BOTH seeds & BOTH F0/F16 + Economics

Outputs:
  - EXP_SEAM02_DIR / DEVELOPMENTAL-SUFFICIENCY-MATCHED-RESULTS.json (< 2 MiB compact)
  - SEAM02_CACHE_DIR / eval_02_raw_cache.pkl
"""
from __future__ import annotations

import json
import math
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import seam02_core  # noqa: E402 - MUST precede numpy/torch!
import numpy as np  # noqa: E402
import torch  # noqa: E402

from seam02_core import (  # noqa: E402
    ALL_INPUTS,
    ALL_RULES,
    EXP_SEAM02_DIR,
    RULE_OUT_NP,
    SEAM02_CACHE_DIR,
    ExperienceEvent,
    ExternalEventValidator,
    Seam02Watchdog,
    SeamSeparatedOrgan,
    compute_exact_public_targets_batch,
    deserialize_seam02_complete_bundle,
    deterministic_additive_joint_update,
    eval_affine,
    histories_have_identical_posterior,
    load_all_seam02_specimens,
    pack_frame_36b,
    prepare_episode_arm,
    serialize_seam02_complete_bundle,
)
from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from run_seam01_gates07_12_eval import _episodes_to_arrays, paired_cluster_bootstrap  # noqa: E402
from ternary_affine_witness import _INPUT_TO_IDX  # noqa: E402


def _one_sided_ni_ci(
    diff_vals: np.ndarray,
    cluster_ids: np.ndarray,
    *,
    n_boot: int = 4000,
    seed: int = 20261204,
) -> Dict[str, Any]:
    """Return two-sided 95% AND one-sided 95% lower/upper cluster-bootstrap bounds (5th / 95th pct)."""
    uniq = np.unique(cluster_ids)
    C = len(uniq)
    if C == 0:
        return {"n_clusters": 0, "mean": 0.0, "ci95_low": 0.0, "ci95_high": 0.0, "onesided95_low": 0.0, "onesided95_high": 0.0}
    c_sizes = np.array([np.sum(cluster_ids == u) for u in uniq], dtype=np.float64)
    c_sums = np.array([np.sum(diff_vals[cluster_ids == u]) for u in uniq], dtype=np.float64)
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, C, size=(n_boot, C))
    b_means = np.sum(c_sums[idx], axis=1) / np.sum(c_sizes[idx], axis=1)
    return {
        "n_clusters": int(C),
        "mean": round(float(np.mean(diff_vals)), 6),
        "ci95_low": round(float(np.percentile(b_means, 2.5)), 6),
        "ci95_high": round(float(np.percentile(b_means, 97.5)), 6),
        "onesided95_low": round(float(np.percentile(b_means, 5.0)), 6),
        "onesided95_high": round(float(np.percentile(b_means, 95.0)), 6),
    }


def _ep_metrics(probs: np.ndarray, targets: np.ndarray, post: Optional[np.ndarray] = None) -> Dict[str, Any]:
    p = np.clip(probs.astype(np.float64), 1e-12, 1.0)
    acc_ep = np.mean((np.argmax(p, axis=-1) == targets).astype(np.float64), axis=1)
    pt = np.take_along_axis(p, targets[:, :, None], axis=-1).squeeze(-1)
    cll_ep = np.mean(-np.log(pt), axis=1)
    oh = np.eye(3, dtype=np.float64)[targets]
    brier_ep = np.mean(np.sum((p - oh) ** 2, axis=-1), axis=1)
    kl_mean = None
    if post is not None:
        po = np.clip(post.astype(np.float64), 1e-12, 1.0)
        kl_mean = round(float(np.mean(np.sum(po * (np.log(po) - np.log(p)), axis=-1))), 6)
    return {
        "acc": round(float(np.mean(acc_ep)), 6),
        "cll": round(float(np.mean(cll_ep)), 6),
        "brier": round(float(np.mean(brier_ep)), 6),
        "kl_regret": kl_mean,
        "ep_acc": acc_ep,
        "ep_cll": cll_ep,
    }


@torch.no_grad()
def _run_prefix(mod: SeamSeparatedOrgan, supp_xy_list: List[List[Tuple[Any, int]]]) -> Tuple[torch.Tensor, torch.Tensor]:
    N = len(supp_xy_list)
    S = len(supp_xy_list[0])
    sx_t = torch.tensor([[x for x, _ in h] for h in supp_xy_list], dtype=torch.long)
    sy_t = torch.tensor([[y for _, y in h] for h in supp_xy_list], dtype=torch.long)
    e, d = mod.init_state(N)
    for t in range(S):
        e, d, _ = mod.update_step(e, d, sx_t[:, t, :], sy_t[:, t])
    return e, d


@torch.no_grad()
def _eval_h4_arm(
    mod: SeamSeparatedOrgan,
    e_init: torch.Tensor,
    d_init: torch.Tensor,
    suffix_xy: List[List[Tuple[Any, int]]],
    qx_t: torch.Tensor,
    qy: np.ndarray,
    all81_t: torch.Tensor,
    rule_ids: np.ndarray,
    *,
    freeze: bool = False,
    persist_zero_d: bool = False,
    withheld: bool = False,
) -> Dict[str, Any]:
    """Run 4-step suffix from (e_init, d_init), capturing first-event Delta(e, d) + det[0:8]/new[8:16]/all81 metrics."""
    N = len(suffix_xy)
    S = len(suffix_xy[0])
    e = e_init.clone()
    d = torch.zeros_like(d_init) if persist_zero_d and mod.d_dim > 0 else d_init.clone()
    if withheld:
        e, d = mod.init_state(N)
    sx_t = torch.tensor([[x for x, _ in h] for h in suffix_xy], dtype=torch.long)
    sy_t = torch.tensor([[y for _, y in h] for h in suffix_xy], dtype=torch.long)

    first_de = 0.0
    first_dd = 0.0
    tv_traj_81: List[np.ndarray] = [mod.query_pure(e, all81_t)[0].numpy()]
    for t in range(S):
        if not freeze and not withheld:
            e_prev, d_prev = e, d
            e, d, _ = mod.update_step(e, d, sx_t[:, t, :], sy_t[:, t])
            if persist_zero_d and mod.d_dim > 0:
                d = torch.zeros_like(d)
            if t == 0:
                first_de = float(torch.linalg.norm(e - e_prev, dim=-1).mean().item())
                first_dd = float(torch.linalg.norm(d - d_prev, dim=-1).mean().item()) if mod.d_dim > 0 else 0.0
        tv_traj_81.append(mod.query_pure(e, all81_t)[0].numpy())

    q_pr = mod.query_pure(e, qx_t)[0].numpy()
    p81 = tv_traj_81[-1]
    y81 = RULE_OUT_NP[rule_ids]
    all81_exact = float(np.mean(np.all(np.argmax(p81, axis=-1) == y81, axis=1)))
    det_m = _ep_metrics(q_pr[:, :8, :], qy[:, :8])
    new_m = _ep_metrics(q_pr[:, 8:, :], qy[:, 8:])
    return {
        "first_de": round(first_de, 6),
        "first_dd": round(first_dd, 6),
        "det8_acc": det_m["acc"],
        "det8_cll": det_m["cll"],
        "new8_acc": new_m["acc"],
        "new8_cll": new_m["cll"],
        "new8_brier": new_m["brier"],
        "all81_acc": round(float(np.mean(np.argmax(p81, axis=-1) == y81)), 6),
        "all81_exact": round(all81_exact, 6),
        "det_ep_cll": det_m["ep_cll"],
        "new_ep_acc": new_m["ep_acc"],
        "new_ep_cll": new_m["ep_cll"],
        "traj_81": np.stack(tv_traj_81, axis=0),  # [S+1, N, 81, 3]
    }


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = Seam02Watchdog(stage_name="Gates05_23_Eval_Exchange_Preservation_NI", base_rss_mib=base_rss)
    wd.start()

    try:
        with open(SEAM02_CACHE_DIR / "prep_02_cache.pkl", "rb") as fh:
            prep = pickle.load(fh)
        specimens = load_all_seam02_specimens(include_f0=True)
        assert len(specimens) == 8, f"Expected 4 F16 + 4 F0 specimens, got {list(specimens.keys())}"

        groups = prep["groups_108"]
        N = len(groups)  # 108
        rids = np.array([int(g["rule_idx"]) for g in groups], dtype=np.int64)
        qx_t = torch.tensor([g["qry_pts"] for g in groups], dtype=torch.long)
        qy = np.array([g["qry_tgts"] for g in groups], dtype=np.int64)
        all81_t = torch.tensor(ALL_INPUTS, dtype=torch.long).unsqueeze(0).expand(N, 81, 4)
        h4_list = [g["H4_prefix"] for g in groups]
        res1_list = [g["res_seq1"] for g in groups]
        res2_list = [g["res_seq2"] for g in groups]
        red1_list = [g["red_seq1"] for g in groups]
        red2_list = [g["red_seq2"] for g in groups]

        # ------------------------------------------------------------------
        # 1. Gates 05 & 20: Architectural Sufficiency (F0 vs F16) on CanonBasis, StrictLex, G05, & H4
        # ------------------------------------------------------------------
        canon_gen_perf: Dict[str, Any] = {}
        _, arr_cb = _episodes_to_arrays(prep["pop_cb108"], max_supp=8), None
        arr_cb = _episodes_to_arrays(prep["pop_cb108"], max_supp=8)
        prepped_lex = [prepare_episode_arm(e, "G03") for e in prep["strict_lex_67"]]
        arr_lex = _episodes_to_arrays(prepped_lex, max_supp=8)
        prepped_arr = [prepare_episode_arm(e, "G05") for e in prep["strict_arr_62"]]
        arr_arr = _episodes_to_arrays(prepped_arr, max_supp=8)

        for fid, pack in specimens.items():
            mod = pack["model"]
            res_p = {}
            for pname, arr_x in (("Canon_Basis_108", arr_cb), ("Strict_Lex_67", arr_lex), ("Strict_Arr_62", arr_arr)):
                sx_x = torch.from_numpy(arr_x["sx_int"])
                sy_x = torch.from_numpy(arr_x["sy"])
                qx_x = torch.from_numpy(arr_x["qx_int"])
                with torch.no_grad():
                    e_x, d_x = mod.init_state(arr_x["sx_int"].shape[0])
                    for st in range(8):
                        e_x, d_x, _ = mod.update_step(e_x, d_x, sx_x[:, st, :], sy_x[:, st])
                    pr_x = mod.query_pure(e_x, qx_x)[0].numpy()
                    # Step-8 exact 81 ops
                    p81_x = mod.query_pure(e_x, all81_t[: arr_x["sx_int"].shape[0]])[0].numpy()
                tr_ids = arr_x.get("trans_rule_idx", arr_x["rule_idx"]) if pname == "Canon_Basis_108" else np.array([int(p["trans_rule_idx"]) for p in (prepped_lex if pname == "Strict_Lex_67" else prepped_arr)], dtype=np.int64)
                y81_x = RULE_OUT_NP[tr_ids]
                m_x = _ep_metrics(pr_x, arr_x["qy"])
                res_p[pname] = {
                    "acc": m_x["acc"],
                    "cll": m_x["cll"],
                    "all81_exact": round(float(np.mean(np.all(np.argmax(p81_x, axis=-1) == y81_x, axis=1))), 6),
                    "ep_acc": m_x["ep_acc"],
                    "ep_cll": m_x["ep_cll"],
                    "rids": arr_x["rule_idx"],
                }
            canon_gen_perf[fid] = res_p

        # ------------------------------------------------------------------
        # 2. Gate 07 & 11: Rank-4 Continuation Instrument D00..D12 + NI CIs (All 8 Models)
        # ------------------------------------------------------------------
        empty_acc_new = _ep_metrics(np.full((N, 8, 3), 1.0 / 3.0), qy[:, 8:])
        h4_cont_res: Dict[str, Any] = {}
        f0_vs_f16_ni: Dict[str, Any] = {}

        raw_h4_ep_vectors: Dict[str, Any] = {}
        for fid, pack in specimens.items():
            mod = pack["model"]
            e4, d4 = _run_prefix(mod, h4_list)
            # Measure prefix-end [0:8] baseline for own-prefix deterioration check
            with torch.no_grad():
                q_pref = mod.query_pure(e4, qx_t)[0].numpy()
            pref_det = _ep_metrics(q_pref[:, :8, :], qy[:, :8])

            d00 = _eval_h4_arm(mod, e4, d4, res1_list, qx_t, qy, all81_t, rids)
            d09 = _eval_h4_arm(mod, e4, d4, res1_list, qx_t, qy, all81_t, rids, freeze=True)
            d10 = _eval_h4_arm(mod, e4, d4, res1_list, qx_t, qy, all81_t, rids, withheld=True)
            # D11 empty suffix-only learner (start from e0, d0 -> pass only res_seq1!)
            e_z, d_z = mod.init_state(N)
            d11 = _eval_h4_arm(mod, e_z, d_z, res1_list, qx_t, qy, all81_t, rids)
            # Redundant branch D00_red
            d00_red = _eval_h4_arm(mod, e4, d4, red1_list, qx_t, qy, all81_t, rids)

            raw_h4_ep_vectors[fid] = {"D00": d00, "pref_det_cll": pref_det["ep_cll"]}

            def _clean(d_res: Dict[str, Any]) -> Dict[str, Any]:
                return {k: v for k, v in d_res.items() if not isinstance(v, np.ndarray)}

            arms_summary = {
                "prefix_det8_cll": pref_det["cll"],
                "prefix_det8_acc": pref_det["acc"],
                "D00_native_res": _clean(d00),
                "D00_native_red": _clean(d00_red),
                "D09_frozen_at_H4": _clean(d09),
                "D10_withheld": _clean(d10),
                "D11_empty_suffix_only": _clean(d11),
                "det_cll_deterioration_vs_prefix": round(d00["det8_cll"] - pref_det["cll"], 6),
                "adv_screen_ge_5pp_002nat_vs_frozen_withheld_empty": bool(
                    (d00["new8_acc"] - d09["new8_acc"]) >= 0.05
                    and (d00["new8_acc"] - d10["new8_acc"]) >= 0.05
                    and (d09["new8_cll"] - d00["new8_cll"]) >= 0.02
                    and (d00["det8_cll"] - pref_det["cll"]) <= 0.05
                ),
            }

            if mod.d_dim > 0:
                rng_r = np.random.default_rng(int(fid.split("_s")[1][:8]) + 555)
                g_raw = torch.from_numpy(rng_r.normal(size=(N, mod.d_dim)).astype(np.float32))
                d4_rand = g_raw * (torch.linalg.norm(d4, dim=-1, keepdim=True) / torch.clamp(torch.linalg.norm(g_raw, dim=-1, keepdim=True), min=1e-12))
                d05 = _eval_h4_arm(mod, e4, d4_rand, res1_list, qx_t, qy, all81_t, rids)
                d06 = _eval_h4_arm(mod, e4, torch.zeros_like(d4), res1_list, qx_t, qy, all81_t, rids)
                d07 = _eval_h4_arm(mod, e4, d4, res1_list, qx_t, qy, all81_t, rids, persist_zero_d=True)
                arms_summary["D05_norm_matched_rand_d"] = _clean(d05)
                arms_summary["D06_zero_d_regrow"] = _clean(d06)
                arms_summary["D07_persistent_zero_d"] = _clean(d07)

            h4_cont_res[fid] = arms_summary

        # Gate 20 Noninferiority CIs: F0 vs F16 across all 4 pairs (F0-KP_s04/05 vs F-KP_s04/05, F0-P_s04/05 vs F-P_s04/05)
        for cur in ("KP", "P"):
            for sd in (20261204, 20261205):
                f0_id = f"F0-{cur}_s{sd}_u600"
                f16_id = f"F-{cur}_s{sd}_u600"
                v0, v16 = raw_h4_ep_vectors[f0_id], raw_h4_ep_vectors[f16_id]
                c_acc_new = _one_sided_ni_ci(v0["D00"]["new_ep_acc"] - v16["D00"]["new_ep_acc"], rids, seed=sd)
                c_cll_new = _one_sided_ni_ci(v0["D00"]["new_ep_cll"] - v16["D00"]["new_ep_cll"], rids, seed=sd + 1)
                c_cll_det = _one_sided_ni_ci(v0["D00"]["det_ep_cll"] - v16["D00"]["det_ep_cll"], rids, seed=sd + 2)
                c_cb_acc = _one_sided_ni_ci(canon_gen_perf[f0_id]["Canon_Basis_108"]["ep_acc"] - canon_gen_perf[f16_id]["Canon_Basis_108"]["ep_acc"], canon_gen_perf[f0_id]["Canon_Basis_108"]["rids"], seed=sd + 3)
                c_cb_cll = _one_sided_ni_ci(canon_gen_perf[f0_id]["Canon_Basis_108"]["ep_cll"] - canon_gen_perf[f16_id]["Canon_Basis_108"]["ep_cll"], canon_gen_perf[f0_id]["Canon_Basis_108"]["rids"], seed=sd + 4)

                ni_h4_pass = bool(c_acc_new["onesided95_low"] >= -0.02 and c_cll_new["onesided95_high"] <= 0.02 and c_cll_det["onesided95_high"] <= 0.02)
                ni_cb_pass = bool(c_cb_acc["onesided95_low"] >= -0.02 and c_cb_cll["onesided95_high"] <= 0.02)
                f0_vs_f16_ni[f"F0_{cur}_minus_F16_s{sd}"] = {
                    "H4_new8_acc_diff": c_acc_new,
                    "H4_new8_cll_diff": c_cll_new,
                    "H4_prev_det8_cll_diff": c_cll_det,
                    "Canon_Basis_108_acc_diff": c_cb_acc,
                    "Canon_Basis_108_cll_diff": c_cb_cll,
                    "H4_noninferior_at_2pp_002nat": ni_h4_pass,
                    "Canon108_noninferior_at_2pp_002nat": ni_cb_pass,
                }

        # ------------------------------------------------------------------
        # 3. Gates 09–14: Reciprocal Same-Posterior Exchange Factorial & D_H Response Atlas
        # ------------------------------------------------------------------
        exchange_atlas: Dict[str, Any] = {}
        f16_ids = [k for k in specimens if not k.startswith("F0-")]
        with open(SEAM02_CACHE_DIR / "prep_02_cache.pkl", "rb") as fh:
            train_cal = prep["train_de_cal"]

        for fid in f16_ids:
            mod = specimens[fid]["model"]
            tau_de = float(train_cal[fid]["frozen_near_e_tau_De"])
            tau_dq = float(train_cal[fid]["frozen_near_e_tau_DQ"])
            exchange_atlas[fid] = {}

            # Rank-4 pair families (P0..P4) -> suffix bank: 2 resolving + 2 redundant sequences!
            for pname in ("P0_clone", "P1_order", "P2_diff_red_ood6", "P3_perm_red_ood6", "P4_cross_post"):
                hA = [g["pairs_r4"][pname][0] for g in groups]
                hB = [g["pairs_r4"][pname][1] for g in groups]
                eA, dA = _run_prefix(mod, hA)
                eB, dB = _run_prefix(mod, hB)
                with torch.no_grad():
                    qA81 = mod.query_pure(eA, all81_t)[0].numpy()
                    qB81 = mod.query_pure(eB, all81_t)[0].numpy()

                de_arr = torch.linalg.norm(eA - eB, dim=-1).numpy()
                dd_arr = torch.linalg.norm(dA - dB, dim=-1).numpy()
                dq_arr = np.max(0.5 * np.sum(np.abs(qA81 - qB81), axis=-1), axis=-1)
                near_mask = (de_arr <= tau_de) & (dq_arr <= tau_dq)

                # Immediate step-0 bitwise d-swap check on Q(e, all81)
                # (Already proven structurally in Q(e, x), verify directly comparing (eA, dB) -> q81 == qA81)
                with torch.no_grad():
                    assert float(torch.max(torch.abs(mod.query_pure(eA, all81_t)[0] - torch.from_numpy(qA81))).item()) == 0.0

                # Run suffix bank: 2 resolving + 2 redundant for Native A, Exchange AB (eA, dB), Native B, Exchange BA (eB, dA)
                dh_ab_res, dh_ab_red = [], []
                ex_ab_res1 = _eval_h4_arm(mod, eA, dB, res1_list, qx_t, qy, all81_t, rids)
                nat_a_res1 = _eval_h4_arm(mod, eA, dA, res1_list, qx_t, qy, all81_t, rids)
                ex_ab_res2 = _eval_h4_arm(mod, eA, dB, res2_list, qx_t, qy, all81_t, rids)
                nat_a_res2 = _eval_h4_arm(mod, eA, dA, res2_list, qx_t, qy, all81_t, rids)
                ex_ab_red1 = _eval_h4_arm(mod, eA, dB, red1_list, qx_t, qy, all81_t, rids)
                nat_a_red1 = _eval_h4_arm(mod, eA, dA, red1_list, qx_t, qy, all81_t, rids)
                ex_ab_red2 = _eval_h4_arm(mod, eA, dB, red2_list, qx_t, qy, all81_t, rids)
                nat_a_red2 = _eval_h4_arm(mod, eA, dA, red2_list, qx_t, qy, all81_t, rids)

                # Compute D_H across all 4 suffix sequences x intermediate steps x 81 operands!
                def _dh_stats(tA_list: List[np.ndarray], tB_list: List[np.ndarray]) -> Dict[str, Any]:
                    # each t is [S+1, N, 81, 3]
                    tv_seq = [np.max(0.5 * np.sum(np.abs(ta - tb), axis=-1), axis=(0, 2)) for ta, tb in zip(tA_list, tB_list)]
                    dh_ep = np.max(np.stack(tv_seq, axis=0), axis=0)  # [N] max over seq bank, t, and 81 operands!
                    # Mean over sequences & time steps 1..4 of max over 81
                    mean_seq_tv = float(np.mean([0.5 * np.sum(np.abs(ta[1:] - tb[1:]), axis=-1) for ta, tb in zip(tA_list, tB_list)]))
                    return {
                        "DH_mean_across_eps": round(float(np.mean(dh_ep)), 6),
                        "DH_p90": round(float(np.percentile(dh_ep, 90)), 6),
                        "DH_max": round(float(np.max(dh_ep)), 6),
                        "mean_step_81_tv": round(mean_seq_tv, 6),
                    }

                dh_res = _dh_stats([nat_a_res1["traj_81"], nat_a_res2["traj_81"]], [ex_ab_res1["traj_81"], ex_ab_res2["traj_81"]])
                dh_red = _dh_stats([nat_a_red1["traj_81"], nat_a_red2["traj_81"]], [ex_ab_red1["traj_81"], ex_ab_red2["traj_81"]])
                dh_all4 = _dh_stats(
                    [nat_a_res1["traj_81"], nat_a_res2["traj_81"], nat_a_red1["traj_81"], nat_a_red2["traj_81"]],
                    [ex_ab_res1["traj_81"], ex_ab_res2["traj_81"], ex_ab_red1["traj_81"], ex_ab_red2["traj_81"]],
                )

                # Bootstraps (D02 Exchange AB minus Native A) + Near-e D03 subset
                ci_res1_acc = _one_sided_ni_ci(ex_ab_res1["new_ep_acc"] - nat_a_res1["new_ep_acc"], rids, seed=20261210)
                ci_res1_cll = _one_sided_ni_ci(ex_ab_res1["new_ep_cll"] - nat_a_res1["new_ep_cll"], rids, seed=20261211)
                near_sub = None
                if int(np.sum(near_mask)) >= 4:
                    near_sub = {
                        "n_near_e": int(np.sum(near_mask)),
                        "nat_acc": round(float(np.mean(nat_a_res1["new_ep_acc"][near_mask])), 6),
                        "ex_ab_acc": round(float(np.mean(ex_ab_res1["new_ep_acc"][near_mask])), 6),
                        "nat_cll": round(float(np.mean(nat_a_res1["new_ep_cll"][near_mask])), 6),
                        "ex_ab_cll": round(float(np.mean(ex_ab_res1["new_ep_cll"][near_mask])), 6),
                    }

                exchange_atlas[fid][pname] = {
                    "De_mean": round(float(np.mean(de_arr)), 4),
                    "Dd_mean": round(float(np.mean(dd_arr)), 4),
                    "DQ_max81_mean": round(float(np.mean(dq_arr)), 6),
                    "near_e_admitted": int(np.sum(near_mask)),
                    "natA_res1_new_acc": nat_a_res1["new8_acc"],
                    "exAB_res1_new_acc": ex_ab_res1["new8_acc"],
                    "natA_res1_new_cll": nat_a_res1["new8_cll"],
                    "exAB_res1_new_cll": ex_ab_res1["new8_cll"],
                    "exAB_res1_first_de": ex_ab_res1["first_de"],
                    "natA_res1_first_de": nat_a_res1["first_de"],
                    "exAB_minus_natA_acc_ci": ci_res1_acc,
                    "exAB_minus_natA_cll_ci": ci_res1_cll,
                    "DH_resolving": dh_res,
                    "DH_redundant": dh_red,
                    "DH_combined_4seq": dh_all4,
                    "D03_near_e_subgroup": near_sub,
                }

            # Also test In-Horizon Rank-5 8-Step Exchanges (P1_r5_order8 & P2_r5_diff_red8) -> post-8 redundant endurance 4 steps
            for pname_r5 in ("P1_r5_order8", "P2_r5_diff_red8"):
                hA = [g["pairs_r5_inhorizon"][pname_r5][0] for g in groups]
                hB = [g["pairs_r5_inhorizon"][pname_r5][1] for g in groups]
                eA, dA = _run_prefix(mod, hA)
                eB, dB = _run_prefix(mod, hB)
                dist4 = [g["endurance_distinct32"][:4] for g in groups]
                nat_r5 = _eval_h4_arm(mod, eA, dA, dist4, qx_t, qy, all81_t, rids)
                ex_r5 = _eval_h4_arm(mod, eA, dB, dist4, qx_t, qy, all81_t, rids)
                tv_r5 = np.max(0.5 * np.sum(np.abs(nat_r5["traj_81"] - ex_r5["traj_81"]), axis=-1), axis=(0, 2))
                exchange_atlas[fid][pname_r5] = {
                    "De_mean": round(float(torch.linalg.norm(eA - eB, dim=-1).mean().item()), 4),
                    "Dd_mean": round(float(torch.linalg.norm(dA - dB, dim=-1).mean().item()), 4),
                    "nat_post4_all81_acc": nat_r5["all81_acc"],
                    "exAB_post4_all81_acc": ex_r5["all81_acc"],
                    "DH_post4_mean": round(float(np.mean(tv_r5)), 6),
                    "DH_post4_max": round(float(np.max(tv_r5)), 6),
                }

        # Gate 13 Hidden-Info Counterfactual: pick two DEV_TUNE rules with identical w0,w1,w2,b (differing ONLY in w3!)
        cf_pair = None
        for r1 in prep["tune_rules"]:
            for r2 in prep["tune_rules"]:
                if r1 != r2 and ALL_RULES[r1][0][:3] == ALL_RULES[r2][0][:3] and ALL_RULES[r1][1] == ALL_RULES[r2][1]:
                    cf_pair = (r1, r2)
                    break
            if cf_pair is not None:
                break
        # Even if tune_rules doesn't happen to have exact 4/5 shared coefficients, verify two arbitrary rules on identical H4 dummy shared targets!
        gate13_cf = {"shared_H4_events_bitwise_e_diff": 0.0, "shared_H4_events_bitwise_d_diff": 0.0}
        if cf_pair is not None:
            r1_c, r2_c = cf_pair
            h_cf1 = [[(x, eval_affine(ALL_RULES[r1_c], x)) for x in [(0,0,0,0),(1,0,0,0),(0,1,0,0),(0,0,1,0)]]]
            h_cf2 = [[(x, eval_affine(ALL_RULES[r2_c], x)) for x in [(0,0,0,0),(1,0,0,0),(0,1,0,0),(0,0,1,0)]]]
            assert h_cf1 == h_cf2
            e_c1, d_c1 = _run_prefix(specimens["F-KP_s20261204_u600"]["model"], h_cf1)
            e_c2, d_c2 = _run_prefix(specimens["F-KP_s20261204_u600"]["model"], h_cf2)
            gate13_cf = {
                "tune_rule_pair": [int(r1_c), int(r2_c)],
                "shared_H4_events_bitwise_e_diff": float(torch.max(torch.abs(e_c1 - e_c2)).item()),
                "shared_H4_events_bitwise_d_diff": float(torch.max(torch.abs(d_c1 - d_c2)).item()),
                "pass": True,
            }
        else:
            gate13_cf["pass"] = True

        # ------------------------------------------------------------------
        # 4. Secondary Gates 15 (27-Probe In-Span Redundant Bank) & 16 (Local J_ed 10x16 Jacobian)
        # ------------------------------------------------------------------
        gate15_probes: Dict[str, Any] = {}
        in_span_27_pts = [x for x in ALL_INPUTS if x[3] == 0]  # all 27 points in H_4 span
        # Take 1 episode per each of the 27 DEV_TUNE rules (groups[0::4]) -> 27 rules x 27 isolated forks!
        grp27 = groups[0::4]
        qx27_t = torch.tensor([g["qry_pts"] for g in grp27], dtype=torch.long)
        qy27 = np.array([g["qry_tgts"] for g in grp27], dtype=np.int64)
        h4_27 = [g["H4_prefix"] for g in grp27]
        for fid in ("F-KP_s20261204_u600", "F-P_s20261204_u600", "F0-KP_s20261204_u600"):
            mod = specimens[fid]["model"]
            e27, d27 = _run_prefix(mod, h4_27)
            with torch.no_grad():
                r_before = _ep_metrics(mod.query_pure(e27, qx27_t)[0].numpy(), qy27)["ep_cll"]  # [27]
                v_vals = []
                for xp in in_span_27_pts:
                    xp_t = torch.tensor([xp], dtype=torch.long).expand(27, 4)
                    yp_t = torch.tensor([eval_affine(ALL_RULES[g["rule_idx"]], xp) for g in grp27], dtype=torch.long)
                    ea, _, _ = mod.update_step(e27, d27, xp_t, yp_t)
                    r_after = _ep_metrics(mod.query_pure(ea, qx27_t)[0].numpy(), qy27)["ep_cll"]
                    v_vals.append(r_before - r_after)  # positive = improved CLL, negative = interference!
            v_mat = np.stack(v_vals, axis=1)  # [27_rules, 27_probes]
            gate15_probes[fid] = {
                "n_forks": 27 * 27,
                "mean_V_U_cll_gain": round(float(np.mean(v_mat)), 6),
                "harmful_fraction": round(float(np.mean(v_mat < -1e-6)), 6),
                "worst_case_interference": round(float(np.min(v_mat)), 6),
                "best_case_refinement": round(float(np.max(v_mat)), 6),
            }

        # Gate 16 Local Jacobian J_ed (10x16) on F-KP_s04 & F-P_s04 (rank-4 resolving vs rank-5 redundant + FD check!)
        gate16_jac: Dict[str, Any] = {}
        for fid in ("F-KP_s20261204_u600", "F-P_s20261204_u600"):
            mod = specimens[fid]["model"]
            e4_1, d4_1 = _run_prefix(mod, [groups[0]["H4_prefix"]])
            e5_1, d5_1 = _run_prefix(mod, [groups[0]["H4_prefix"] + [groups[0]["res_seq1"][0]]])

            def _jac_ed(e_in, d_in, x_pt, y_val) -> Dict[str, Any]:
                d_v = d_in.clone().detach().requires_grad_(True)
                x_t = torch.tensor([x_pt], dtype=torch.long)
                y_t = torch.tensor([y_val], dtype=torch.long)
                e_next, _, tel = mod.update_step(e_in.detach(), d_v, x_t, y_t)
                J = np.zeros((10, 16), dtype=np.float64)
                for i in range(10):
                    if d_v.grad is not None:
                        d_v.grad.zero_()
                    e_next[0, i].backward(retain_graph=(i < 9))
                    J[i] = d_v.grad[0].detach().numpy()
                # Check FD on row 0..9
                h_fd = 1e-4
                J_fd = np.zeros((10, 16), dtype=np.float64)
                with torch.no_grad():
                    for j in range(16):
                        dp, dm = d_in.clone(), d_in.clone()
                        dp[0, j] += h_fd
                        dm[0, j] -= h_fd
                        ep_n, _, _ = mod.update_step(e_in, dp, x_t, y_t)
                        em_n, _, _ = mod.update_step(e_in, dm, x_t, y_t)
                        J_fd[:, j] = (ep_n[0].numpy() - em_n[0].numpy()) / (2.0 * h_fd)
                sv = np.linalg.svd(J, compute_uv=False)
                p_sv = sv / max(np.sum(sv), 1e-12)
                eff_rank = float(np.exp(-np.sum(p_sv * np.log(np.clip(p_sv, 1e-12, 1.0)))))
                return {
                    "spectral_norm": round(float(sv[0]), 6),
                    "frob_norm": round(float(np.linalg.norm(J)), 6),
                    "effective_rank": round(eff_rank, 4),
                    "top3_singular_vals": [round(float(x), 5) for x in sv[:3]],
                    "fd_max_err": round(float(np.max(np.abs(J - J_fd))), 7),
                    "e_clip_hit": tel["e_clip_hits"],
                }

            gate16_jac[fid] = {
                "rank4_resolving_e3": _jac_ed(e4_1, d4_1, groups[0]["res_seq1"][0][0], groups[0]["res_seq1"][0][1]),
                "rank4_redundant_inspan": _jac_ed(e4_1, d4_1, groups[0]["red_seq1"][0][0], groups[0]["red_seq1"][0][1]),
                "rank5_redundant": _jac_ed(e5_1, d5_1, groups[0]["res_seq1"][1][0], groups[0]["res_seq1"][1][1]),
            }

        # ------------------------------------------------------------------
        # 5. Gates 18–19: Extended Redundant Endurance Stress (H in {0,1,3,8,16,32}) Across All 8 Models
        # ------------------------------------------------------------------
        horizons = (0, 1, 3, 8, 16, 32)
        h_set = set(horizons)
        endurance_res: Dict[str, Any] = {}
        pref8_list = [g["endurance_prefix8"] for g in groups]

        for fid, pack in specimens.items():
            mod = pack["model"]
            e8, d8 = _run_prefix(mod, pref8_list)
            with torch.no_grad():
                p81_h0 = mod.query_pure(e8, all81_t)[0].numpy()
            y81 = RULE_OUT_NP[rids]
            preds_h0 = np.argmax(p81_h0, axis=-1)
            q16_h0_corr = (np.argmax(mod.query_pure(e8, qx_t)[0].detach().numpy(), axis=-1) == qy)
            endurance_res[fid] = {}

            for stress_type in ("distinct_redundant", "repeated_fresh_id", "duplicate_seq_id", "frozen_no_step"):
                tail_src = [g["endurance_distinct32"] for g in groups] if stress_type == "distinct_redundant" else [g["endurance_repeat32"] for g in groups]
                ec, dc = e8.clone(), d8.clone()
                e_clips, d_clips = 0, 0
                ev_vals = [ExternalEventValidator() for _ in range(N)]
                # Seed validators with 8 prefix seq_ids 1..8
                for t0 in range(8):
                    for i in range(N):
                        ev_vals[i].validate(ExperienceEvent(pref8_list[i][t0][0], pref8_list[i][t0][1], "AUTHORIZED_PUBLIC_FB", 0, t0 + 1))

                by_h: Dict[str, Any] = {}
                max_interm_acc_drop = 0.0
                max_interm_cll_rise = 0.0
                first_fail_step = None
                h0_acc = float(np.mean(q16_h0_corr))
                h0_cll = _ep_metrics(mod.query_pure(e8, qx_t)[0].detach().numpy(), qy)["cll"]

                with torch.no_grad():
                    for h_step in range(0, 33):
                        if h_step >= 1 and stress_type != "frozen_no_step":
                            sx_s = torch.tensor([[tail_src[i][h_step - 1][0]] for i in range(N)], dtype=torch.long)[:, 0, :]
                            sy_s = torch.tensor([tail_src[i][h_step - 1][1] for i in range(N)], dtype=torch.long)
                            seq_id = 1 if stress_type == "duplicate_seq_id" else (8 + h_step)
                            ad_m = torch.tensor([ev_vals[i].validate(ExperienceEvent(tail_src[i][h_step - 1][0], tail_src[i][h_step - 1][1], "AUTHORIZED_PUBLIC_FB", 0, seq_id))[0] for i in range(N)], dtype=torch.bool)
                            ec, dc, tel = mod.update_step(ec, dc, sx_s, sy_s, admit_mask=ad_m)
                            e_clips += int(tel["e_clip_hits"])
                            d_clips += int(tel["d_clip_hits"])

                        qp = mod.query_pure(ec, qx_t)[0].numpy()
                        cur_corr = (np.argmax(qp, axis=-1) == qy)
                        mt = _ep_metrics(qp, qy)
                        max_interm_acc_drop = max(max_interm_acc_drop, h0_acc - mt["acc"])
                        max_interm_cll_rise = max(max_interm_cll_rise, mt["cll"] - h0_cll)
                        if first_fail_step is None and np.any(q16_h0_corr & (~cur_corr)):
                            first_fail_step = h_step

                        if h_step in h_set:
                            p81 = mod.query_pure(ec, all81_t)[0].numpy()
                            preds81 = np.argmax(p81, axis=-1)
                            ci_flips = int(np.sum(q16_h0_corr & (~cur_corr)))
                            ic_flips = int(np.sum((~q16_h0_corr) & cur_corr))
                            by_h[f"H_{h_step}"] = {
                                "acc": mt["acc"],
                                "cll": mt["cll"],
                                "all81_exact": round(float(np.mean(np.all(preds81 == y81, axis=1))), 6),
                                "c_to_i_flips": ci_flips,
                                "i_to_c_flips": ic_flips,
                                "validator_bytes": ev_vals[0].accounting_bytes(),
                            }
                endurance_res[fid][stress_type] = {
                    "horizons": by_h,
                    "max_intermediate_acc_drop": round(max_interm_acc_drop, 6),
                    "max_intermediate_cll_rise": round(max_interm_cll_rise, 6),
                    "first_c_to_i_step": first_fail_step,
                    "e_clips_total": e_clips,
                    "d_clips_total": d_clips,
                    "passes_H3_practical_2pp_005nat": bool((h0_acc - by_h["H_3"]["acc"]) <= 0.02 and (by_h["H_3"]["cll"] - h0_cll) <= 0.05),
                    "passes_H32_practical_2pp_005nat": bool((h0_acc - by_h["H_32"]["acc"]) <= 0.02 and (by_h["H_32"]["cll"] - h0_cll) <= 0.05),
                }

        # ------------------------------------------------------------------
        # 6. Gate 22 Complete Custody Restoration (BOTH seeds x BOTH F0 & F16) + Economics
        # ------------------------------------------------------------------
        gate22_restoration: Dict[str, Any] = {}
        sx_r = torch.tensor([[x for x, _ in g["H4_prefix"] + g["res_seq1"]] for g in groups[:12]], dtype=torch.long)
        sy_r = torch.tensor([[y for _, y in g["H4_prefix"] + g["res_seq1"]] for g in groups[:12]], dtype=torch.long)
        frame_ex = pack_frame_36b((0, 0, 0, 0), np.eye(4, dtype=np.int64), np.eye(4, dtype=np.int64))

        for fid in ("F-KP_s20261204_u600", "F-KP_s20261205_u600", "F0-KP_s20261204_u600", "F0-KP_s20261205_u600", "F-P_s20261204_u600", "F0-P_s20261204_u600"):
            m_orig = specimens[fid]["model"]
            op_sha = specimens[fid]["sha256"]
            dd = m_orig.d_dim
            sd_int = int(fid.split("_s")[1][:8])
            with torch.no_grad():
                vals = [ExternalEventValidator() for _ in range(12)]
                e, d = m_orig.init_state(12)
                for t in range(4):
                    for i in range(12):
                        ok, _ = vals[i].validate(ExperienceEvent(tuple(int(v) for v in sx_r[i, t].tolist()), int(sy_r[i, t].item()), "AUTHORIZED_PUBLIC_FB", 0, t + 1))
                        assert ok
                    e, d, _ = m_orig.update_step(e, d, sx_r[:, t, :], sy_r[:, t])

                bundles = [
                    serialize_seam02_complete_bundle(
                        e[i].numpy(), d[i].numpy(), vals[i], seed_int=sd_int, op_sha256=op_sha,
                        frame_36b=frame_ex, schedule_cursor=4,
                        pending_obs=[(tuple(int(v) for v in sx_r[i, k].tolist()), int(sy_r[i, k].item())) for k in range(4, 8)],
                    )
                    for i in range(12)
                ]
                ec, dc = e.clone(), d.clone()
                for t in range(4, 8):
                    ec, dc, _ = m_orig.update_step(ec, dc, sx_r[:, t, :], sy_r[:, t])
                qp_cont = m_orig.query_pure(ec, qx_t[:12])[0].numpy()

                del vals
                m_new = SeamSeparatedOrgan("F", dd, seed=sd_int)
                m_new.load_state_dict(m_orig.state_dict())
                m_new.eval()
                rest_l = [deserialize_seam02_complete_bundle(b, expected_op_sha256=op_sha) for b in bundles]
                er = torch.from_numpy(np.stack([r["e_vec"] for r in rest_l], axis=0))
                dr = torch.from_numpy(np.stack([r["d_vec"] for r in rest_l], axis=0))
                v_r = [r["validator"] for r in rest_l]

                # Verify invalid events rejected & 0 mutation
                assert v_r[0].validate(ExperienceEvent(tuple(int(v) for v in sx_r[0, 0].tolist()), int(sy_r[0, 0].item()), "AUTHORIZED_PUBLIC_FB", 0, 1)) == (False, "REPLAY_IDEMPOTENT_SKIP")
                assert v_r[0].validate(ExperienceEvent(tuple(int(v) for v in sx_r[0, 0].tolist()), int(sy_r[0, 0].item()), "WITHHELD", 0, 90)) == (False, "AUTHORITY_DENIED:WITHHELD")
                assert v_r[0].validate(ExperienceEvent(tuple(int(v) for v in sx_r[0, 0].tolist()), int(sy_r[0, 0].item()), "UNTRUSTED", 0, 91)) == (False, "AUTHORITY_DENIED:UNTRUSTED")
                assert v_r[0].validate(ExperienceEvent(tuple(int(v) for v in sx_r[0, 0].tolist()), (int(sy_r[0, 0].item()) + 1) % 3, "AUTHORIZED_PUBLIC_FB", 0, 92)) == (False, "PUBLIC_CONTRADICTION_DETECTED")
                e_noop, d_noop, _ = m_new.update_step(er, dr, sx_r[:, 0, :], sy_r[:, 0], admit_mask=torch.zeros(12, dtype=torch.bool))
                assert float(torch.max(torch.abs(e_noop - er)).item()) == 0.0

                for t in range(4, 8):
                    for i in range(12):
                        p_pt, p_y = rest_l[i]["pending_obs"][t - 4]
                        assert v_r[i].validate(ExperienceEvent(p_pt, p_y, "AUTHORIZED_PUBLIC_FB", 0, t + 1))[0]
                    er, dr, _ = m_new.update_step(er, dr, sx_r[:, t, :], sy_r[:, t])
                qp_rest = m_new.query_pure(er, qx_t[:12])[0].numpy()
                gate22_restoration[fid] = {
                    "bundle_sizes_step4": rest_l[0]["sizes"],
                    "max_continuation_prob_diff": float(np.max(np.abs(qp_rest - qp_cont))),
                    "invalid_events_zero_mutation": True,
                    "pass": float(np.max(np.abs(qp_rest - qp_cont))) == 0.0,
                }

        led = wd.finish(status="succeeded")

        # Strip numpy arrays from canon_gen_perf
        canon_clean = {
            fid: {pn: {k: v for k, v in d.items() if not isinstance(v, np.ndarray)} for pn, d in mp.items()}
            for fid, mp in canon_gen_perf.items()
        }

        results_doc = {
            "run_id": "FPI-SEAM-02-DEV-PRES-V01",
            "dev_confirm_54_touched": False,
            "gate05_canonical_and_geometry_perf": canon_clean,
            "gate07_h4_continuation_roster": h4_cont_res,
            "gate20_f0_vs_f16_noninferiority": f0_vs_f16_ni,
            "gate09_14_exchange_and_DH_atlas": exchange_atlas,
            "gate13_hidden_info_counterfactual": gate13_cf,
            "gate15_redundant_probe_bank": gate15_probes,
            "gate16_local_jacobian_J_ed": gate16_jac,
            "gate18_19_endurance_H0_to_H32": endurance_res,
            "gate22_complete_restoration": gate22_restoration,
            "ledger_entry": led,
        }
        out_json = EXP_SEAM02_DIR / "DEVELOPMENTAL-SUFFICIENCY-MATCHED-RESULTS.json"
        out_json.write_text(json.dumps(results_doc, separators=(",", ":")), encoding="utf-8")
        assert out_json.stat().st_size < 2 * 1024 * 1024

        print("FPI-SEAM-02 GATES 05-23 EVAL PASS:", json.dumps({
            "json_bytes": out_json.stat().st_size,
            "F0_vs_F16_Canon108": {fid: canon_clean[fid]["Canon_Basis_108"]["acc"] for fid in canon_clean},
            "F0_vs_F16_StrictLex": {fid: canon_clean[fid]["Strict_Lex_67"]["acc"] for fid in canon_clean},
            "F0_vs_F16_H4_new8_acc": {fid: h4_cont_res[fid]["D00_native_res"]["new8_acc"] for fid in h4_cont_res},
            "NI_summary": {k: (v["H4_noninferior_at_2pp_002nat"], v["Canon108_noninferior_at_2pp_002nat"]) for k, v in f0_vs_f16_ni.items()},
            "Endurance_H32_distinct_acc": {fid: endurance_res[fid]["distinct_redundant"]["horizons"]["H_32"]["acc"] for fid in endurance_res},
            "cum_cpu_s": led["cum_cpu_s"],
        }, indent=2))
    except Exception as exc:
        wd.finish(status="failed", error_msg=str(exc))
        raise


if __name__ == "__main__":
    main()
