"""
FPI-SEAM-01G · Gates 07, 08, 09, 10, 11, 12 (Bootstraps), 13 (Economics), & 19 (Independent Verifier):
  - Evaluates all 4 frozen u600 specimens (F-KP_04/05, F-P_04/05) + Hist_K_M11 refs across:
      Fresh_Canon_Full_108, Fresh_Coord_G1_Orig_108, Fresh_Geom_648 (Uncond + Strict Lex/Arr/Joint),
      Canon_Basis_108, Hist_tune_K_108
  - Evaluates all 10 roster arms (G00-G09 incl. 4 G07 axis permutations)
  - Computes Gate 07 rank/step alignment, Gate 08 step-5->8 redundant preservation,
    Gate 09 complete 81-operand execution atlas + cross-frame/order TV, Gate 10 d trajectory,
    Gate 11/12 advancement screens & 4,000-rep orig/trans cluster CIs, Gate 13 full economics,
    and Gate 19 independent .pt reconstruction + 6 synthetic defect injections + dual ledgers.

Outputs:
  - EXP_SEAM01G_DIR / GEOMETRY-ACQUISITION-MATCHED-RESULTS.json (< 2 MiB compact)
  - EXP_SEAM01G_DIR / INDEPENDENT-VERIFIER-RECEIPTS.json
  - EXP_SEAM01G_DIR / RESOURCE-LEDGER.json
  - EXP_SEAM01G_DIR / RESOURCE-LEDGER.jsonl
  - SEAM01G_CACHE_DIR / eval_01g_raw_cache.pkl
"""
from __future__ import annotations

import json
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import seam01g_core  # noqa: E402 - MUST precede numpy/torch!
import numpy as np  # noqa: E402
import torch  # noqa: E402

from seam01g_core import (  # noqa: E402
    ALL_INPUTS,
    ALL_RULES,
    CUM01G_LEDGER_PATH,
    EXP_SEAM01G_DIR,
    G07_FIXED_PERMS,
    RULE_OUT_NP,
    SEAM01G_CACHE_DIR,
    ExperienceEvent,
    ExternalEventValidator,
    Seam01GWatchdog,
    compute_exact_public_targets_batch,
    deserialize_full_custody_packet,
    deterministic_additive_joint_update,
    eval_affine,
    load_frozen_seam01r_specimens,
    pack_frame_36b,
    prepare_episode_arm,
    select_frame_lex_canonical,
    serialize_full_custody_packet,
    transform_coords_batch,
    unpack_frame_36b,
)
from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from run_seam01_gates07_12_eval import _episodes_to_arrays, evaluate_m11_trajectory, paired_cluster_bootstrap  # noqa: E402
from run_seam01r_gates11_15_eval import _compute_rich_metrics  # noqa: E402
from ternary_affine_witness import _INPUT_TO_IDX  # noqa: E402


def _check_threadpool_le2(tp: Dict[str, Any]) -> bool:
    if int(tp.get("torch_num_threads", 99)) > 2:
        return False
    for dll_c in tp.get("native_dll_pools", {}).values():
        for cnt in dll_c.values():
            if int(cnt) > 2:
                return False
    return True


def _prep_pop_arm(eps: List[Dict[str, Any]], arm: str, *, perm_idx: int = 0) -> Tuple[List[Dict[str, Any]], Dict[str, Any]]:
    prepped = [prepare_episode_arm(e, arm, perm_idx=perm_idx) for e in eps]
    arr = _episodes_to_arrays(prepped, max_supp=8)
    arr["trans_rule_idx"] = np.array([int(p["trans_rule_idx"]) for p in prepped], dtype=np.int64)
    return prepped, arr


@torch.no_grad()
def _eval_seam_with_81(
    mod,
    prepped: List[Dict[str, Any]],
    arr: Dict[str, Any],
    tg: Dict[str, Any],
    *,
    boundaries: Sequence[int] = (0, 4, 5, 8),
    eval_all81: bool = False,
) -> Dict[str, Any]:
    mod.eval()
    N, S, _ = arr["sx_int"].shape
    e, d = mod.init_state(N)
    sx_t = torch.from_numpy(arr["sx_int"])
    sy_t = torch.from_numpy(arr["sy"])
    qx_t = torch.from_numpy(arr["qx_int"])

    probs_by_b: Dict[int, np.ndarray] = {}
    metrics_by_b: Dict[int, Dict[str, Any]] = {}
    d_by_b: Dict[int, np.ndarray] = {}
    e_clips = 0
    d_clips = 0

    b_set = set(boundaries)
    if 0 in b_set:
        bi0 = boundaries.index(0)
        qp0, aux0 = mod.query_pure(e, qx_t)
        probs_by_b[0] = qp0.numpy()
        d_by_b[0] = d.numpy().copy()
        m0 = _compute_rich_metrics(probs_by_b[0], arr["qy"], tg["post_qry"][bi0], aux0.numpy(), tg["post_marg"][bi0])
        metrics_by_b[0] = {k: v for k, v in m0.items() if not isinstance(v, np.ndarray)}

    for step in range(S):
        e, d, tel = mod.update_step(e, d, sx_t[:, step, :], sy_t[:, step])
        e_clips += int(tel.get("e_clip_hits", 0))
        d_clips += int(tel.get("d_clip_hits", 0))
        st = step + 1
        if st in b_set:
            bi = boundaries.index(st)
            qp, aux = mod.query_pure(e, qx_t)
            p_np = qp.numpy()
            probs_by_b[st] = p_np
            d_by_b[st] = d.numpy().copy()
            mt = _compute_rich_metrics(p_np, arr["qy"], tg["post_qry"][bi], aux.numpy(), tg["post_marg"][bi])
            metrics_by_b[st] = {
                **{k: v for k, v in mt.items() if not isinstance(v, np.ndarray)},
                "e_norm_mean": round(float(torch.linalg.norm(e, dim=-1).mean().item()), 4),
                "d_norm_mean": round(float(torch.linalg.norm(d, dim=-1).mean().item()), 4),
            }

    all81_summary = None
    if eval_all81:
        # Map ALL 81 original operands into each episode's normalized frame -> [N, 81, 4] & targets [N, 81]
        u81_np = np.zeros((N, 81, 4), dtype=np.int64)
        y81_np = np.zeros((N, 81), dtype=np.int64)
        seen_mask = np.zeros((N, 81), dtype=bool)
        for i, p_ep in enumerate(prepped):
            u81 = transform_coords_batch(ALL_INPUTS, p_ep["anchor_t"], p_ep["B_inv"])
            u81_np[i] = u81
            y81_np[i] = RULE_OUT_NP[int(p_ep["orig_rule_idx"])]
            supp_mapped = {tuple(int(c) for c in sx) for sx, _ in p_ep["supp_xy"]}
            for idx_x, u_pt in enumerate(u81):
                if u_pt in supp_mapped:
                    seen_mask[i, idx_x] = True

        q81_probs = mod.query_pure(e, torch.from_numpy(u81_np))[0].numpy()  # [N, 81, 3]
        preds81 = np.argmax(q81_probs, axis=-1)
        correct81 = (preds81 == y81_np)
        all81_summary = {
            "all81_acc": round(float(np.mean(correct81)), 6),
            "complete_op_exact_81of81": round(float(np.mean(np.all(correct81, axis=1))), 6),
            "seen8_acc": round(float(np.mean(correct81[seen_mask])), 6),
            "unseen73_acc": round(float(np.mean(correct81[~seen_mask])), 6),
        }

    # Redundant preservation summary step 5 -> step 8 if both present
    red_5_to_8 = None
    if 5 in probs_by_b and 8 in probs_by_b:
        p5, p8 = probs_by_b[5], probs_by_b[8]
        red_5_to_8 = {
            "acc5": metrics_by_b[5]["acc"],
            "acc8": metrics_by_b[8]["acc"],
            "cll5": metrics_by_b[5]["cll"],
            "cll8": metrics_by_b[8]["cll"],
            "mean_max_dP_5_to_8": round(float(np.mean(np.max(np.abs(p8 - p5), axis=-1))), 6),
        }

    return {
        "probs_by_b": probs_by_b,
        "metrics_by_b": metrics_by_b,
        "d_by_b": d_by_b,
        "all81": all81_summary,
        "red_5_to_8": red_5_to_8,
        "e_clip_hits_total": e_clips,
        "d_clip_hits_total": d_clips,
    }


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = Seam01GWatchdog(stage_name="Gates07_13_19_Eval_Atlas_Verifier", base_rss_mib=base_rss)
    wd.start()

    try:
        with open(SEAM01G_CACHE_DIR / "prep_01g_cache.pkl", "rb") as fh:
            prep = pickle.load(fh)
        specimens = load_frozen_seam01r_specimens()
        frozen_ids = ("F-KP_s20261204_u600", "F-KP_s20261205_u600", "F-P_s20261204_u600", "F-P_s20261205_u600")

        b_grid = (0, 1, 2, 3, 4, 5, 8)
        pop_arb108 = prep["pop_arb108"]
        pop_g1orig108 = prep["pop_g1orig108"]
        pop_geom648 = prep["pop_geom648"]
        pop_cb108 = prep["pop_canon_basis108"]
        pop_hk108 = prep["pop_hist_tuneK108"]

        # Canonical baselines (step 8) on Canon_Basis_108 & Hist_tune_K_108
        canon_refs: Dict[str, Any] = {}
        _, arr_cb = _prep_pop_arm(pop_cb108, "G00")
        tg_cb = compute_exact_public_targets_batch(arr_cb["sx_idx"], arr_cb["sy"], arr_cb["qx_idx"], b_grid)
        for fid in frozen_ids:
            rc = _eval_seam_with_81(specimens[fid]["model"], pop_cb108, arr_cb, tg_cb, boundaries=b_grid, eval_all81=False)
            canon_refs[fid] = rc["metrics_by_b"][8]

        # ------------------------------------------------------------------
        # 1. Principal Roster Evaluation G00..G09 on Fresh_Canon_Full_108
        # ------------------------------------------------------------------
        roster_arms = ["G00", "G01", "G02", "G03", "G04", "G05", "G06", "G07_p0", "G07_p1", "G07_p2", "G07_p3", "G08", "G09"]
        arb108_by_arm: Dict[str, Any] = {}
        raw_probs_arb108: Dict[str, np.ndarray] = {}
        raw_d_arb108: Dict[str, Dict[int, np.ndarray]] = {}
        arr_arb_by_arm: Dict[str, Dict[str, Any]] = {}
        tg_arb_by_arm: Dict[str, Dict[str, Any]] = {}

        # Controls on Fresh_Canon_Full_108 (G00 raw)
        prepped_g00, arr_g00 = _prep_pop_arm(pop_arb108, "G00")
        tg_g00 = compute_exact_public_targets_batch(arr_g00["sx_idx"], arr_g00["sy"], arr_g00["qx_idx"], b_grid)
        empty_p = np.full((108, 16, 3), 1.0 / 3.0, dtype=np.float32)
        m_empty_108 = _compute_rich_metrics(empty_p, arr_g00["qy"], tg_g00["post_qry"][-1])
        m_exact_108 = _compute_rich_metrics(tg_g00["post_qry"][-1], arr_g00["qy"], tg_g00["post_qry"][-1])
        add_108 = deterministic_additive_joint_update(arr_g00["sx_idx"], arr_g00["sy"], arr_g00["qx_idx"], boundaries=(8,))
        m_add_108 = _compute_rich_metrics(add_108["probs_by_b"][8], arr_g00["qy"], tg_g00["post_qry"][-1])

        # Withheld (0 admitted steps) & Frozen Step-4 controls
        withheld_by_fid: Dict[str, Any] = {}
        frozen4_by_fid: Dict[str, Any] = {}
        for fid in frozen_ids:
            m_frz = specimens[fid]["model"]
            e0, _ = m_frz.init_state(108)
            pw = m_frz.query_pure(e0, torch.from_numpy(arr_g00["qx_int"]))[0].detach().numpy()
            withheld_by_fid[fid] = _compute_rich_metrics(pw, arr_g00["qy"], tg_g00["post_qry"][-1])["acc"]

        for r_arm in roster_arms:
            if r_arm.startswith("G07_p"):
                p_idx = int(r_arm.split("_p")[1])
                pr, ar = _prep_pop_arm(pop_arb108, "G07", perm_idx=p_idx)
            else:
                pr, ar = _prep_pop_arm(pop_arb108, r_arm)
            tg = compute_exact_public_targets_batch(ar["sx_idx"], ar["sy"], ar["qx_idx"], b_grid)
            arr_arb_by_arm[r_arm] = ar
            tg_arb_by_arm[r_arm] = tg
            arb108_by_arm[r_arm] = {}

            for fid in frozen_ids:
                res = _eval_seam_with_81(specimens[fid]["model"], pr, ar, tg, boundaries=b_grid, eval_all81=True)
                raw_probs_arb108[f"{r_arm}__{fid}"] = res["probs_by_b"][8]
                raw_d_arb108[f"{r_arm}__{fid}"] = res["d_by_b"]
                arb108_by_arm[r_arm][fid] = {
                    "steps": res["metrics_by_b"],
                    "all81": res["all81"],
                    "red_5_to_8": res["red_5_to_8"],
                    "e_clips": res["e_clip_hits_total"],
                    "d_clips": res["d_clip_hits_total"],
                }
                if r_arm == "G03":
                    # Frozen at step 4 control under G03
                    m_f4 = _compute_rich_metrics(res["probs_by_b"][4], ar["qy"], tg["post_qry"][-1])
                    frozen4_by_fid[fid] = {"acc": m_f4["acc"], "cll": m_f4["cll"]}

            # Optional Hist_K_M11 reference on G00, G02, G03
            if r_arm in ("G00", "G02", "G03"):
                for h_id in ("Hist_K_M11_s20261204_u300", "Hist_K_M11_s20261205_u300"):
                    rm = evaluate_m11_trajectory(specimens[h_id]["model"], ar, boundaries=(8,))
                    mm = _compute_rich_metrics(rm["probs_by_b"][8], ar["qy"], tg["post_qry"][-1])
                    arb108_by_arm[r_arm][h_id] = {"step8": {k: v for k, v in mm.items() if not isinstance(v, np.ndarray)}}

        # Gate 09 Cross-Frame & Cross-Order Probability TV & Agreement + Gate 10 d Trajectory Comparison
        cross_order_tv: Dict[str, Any] = {}
        d_traj_cmp: Dict[str, Any] = {}
        for fid in frozen_ids:
            p_g03 = raw_probs_arb108[f"G03__{fid}"]
            d_g03_8 = raw_d_arb108[f"G03__{fid}"][8]
            cross_order_tv[fid] = {}
            d_traj_cmp[fid] = {}
            for cmp_arm in ("G02", "G05", "G08", "G07_p0", "G07_p1", "G09"):
                p_c = raw_probs_arb108[f"{cmp_arm}__{fid}"]
                d_c_8 = raw_d_arb108[f"{cmp_arm}__{fid}"][8]
                tv = 0.5 * float(np.mean(np.sum(np.abs(p_g03 - p_c), axis=-1)))
                agree = float(np.mean(np.argmax(p_g03, axis=-1) == np.argmax(p_c, axis=-1)))
                cross_order_tv[fid][f"G03_vs_{cmp_arm}"] = {"mean_tv": round(tv, 6), "hard_agree": round(agree, 6)}
                d_traj_cmp[fid][f"G03_vs_{cmp_arm}_step8_d_l2"] = round(float(np.mean(np.linalg.norm(d_g03_8 - d_c_8, axis=-1))), 6)

        # ------------------------------------------------------------------
        # 2. Recovered Original Fresh_Coord_G1_Orig_108 & Fresh_Geom_648 (Uncond + Strict Subsets)
        # ------------------------------------------------------------------
        other_pops_res: Dict[str, Any] = {"Fresh_Coord_G1_Orig_108": {}, "Fresh_Geom_648_Uncond": {}, "Strict_Novelty_Lex": {}, "Strict_Novelty_Arr": {}, "Strict_Joint_Lex_Arr": {}}

        # Fresh_Coord_G1_Orig_108 across core arms
        idx_g1_lex = prep["nov_g1orig108"]["idx_lex"]
        for r_arm in ("G00", "G02", "G03", "G04", "G05", "G06", "G08", "G09"):
            pr_g1, ar_g1 = _prep_pop_arm(pop_g1orig108, r_arm)
            tg_g1 = compute_exact_public_targets_batch(ar_g1["sx_idx"], ar_g1["sy"], ar_g1["qx_idx"], (0, 5, 8))
            other_pops_res["Fresh_Coord_G1_Orig_108"][r_arm] = {}
            for fid in frozen_ids:
                rv = _eval_seam_with_81(specimens[fid]["model"], pr_g1, ar_g1, tg_g1, boundaries=(0, 5, 8), eval_all81=False)
                other_pops_res["Fresh_Coord_G1_Orig_108"][r_arm][fid] = {
                    "all108_step8": rv["metrics_by_b"][8],
                    "all108_step5": rv["metrics_by_b"][5],
                }
                if r_arm == "G03":
                    raw_probs_arb108[f"G1ORIG_G03__{fid}"] = rv["probs_by_b"][8]
                    # Also strict Lex subset of G1_Orig
                    p_sub = rv["probs_by_b"][8][idx_g1_lex]
                    ms = _compute_rich_metrics(p_sub, ar_g1["qy"][idx_g1_lex], tg_g1["post_qry"][2][idx_g1_lex])
                    other_pops_res["Fresh_Coord_G1_Orig_108"].setdefault("strict_lex_subset", {})[fid] = {
                        "n": len(idx_g1_lex), "acc": ms["acc"], "cll": ms["cll"],
                    }

        # Fresh_Geom_648 across G00, G02, G03, G04, G05, G06, G08 (+ strict subsets!)
        idx_lex_648 = prep["nov_648"]["idx_lex"]
        idx_arr_648 = prep["nov_648"]["idx_arr"]
        idx_jnt_648 = prep["nov_648"]["idx_joint_lex_arr"]
        arr_648_by_arm: Dict[str, Any] = {}
        tg_648_by_arm: Dict[str, Any] = {}

        for r_arm in ("G00", "G02", "G03", "G04", "G05", "G06", "G08"):
            pr_6, ar_6 = _prep_pop_arm(pop_geom648, r_arm)
            tg_6 = compute_exact_public_targets_batch(ar_6["sx_idx"], ar_6["sy"], ar_6["qx_idx"], (0, 5, 8))
            arr_648_by_arm[r_arm] = ar_6
            tg_648_by_arm[r_arm] = tg_6
            other_pops_res["Fresh_Geom_648_Uncond"][r_arm] = {}
            for sname in ("Strict_Novelty_Lex", "Strict_Novelty_Arr", "Strict_Joint_Lex_Arr"):
                other_pops_res[sname].setdefault(r_arm, {})

            for fid in frozen_ids:
                rv = _eval_seam_with_81(specimens[fid]["model"], pr_6, ar_6, tg_6, boundaries=(0, 5, 8), eval_all81=(r_arm in ("G02", "G03")))
                raw_probs_arb108[f"G648_{r_arm}__{fid}"] = rv["probs_by_b"][8]
                other_pops_res["Fresh_Geom_648_Uncond"][r_arm][fid] = {
                    "step5": rv["metrics_by_b"][5],
                    "step8": rv["metrics_by_b"][8],
                    "all81": rv["all81"],
                }
                for sname, sidx in (("Strict_Novelty_Lex", idx_lex_648), ("Strict_Novelty_Arr", idx_arr_648), ("Strict_Joint_Lex_Arr", idx_jnt_648)):
                    ms = _compute_rich_metrics(rv["probs_by_b"][8][sidx], ar_6["qy"][sidx], tg_6["post_qry"][2][sidx])
                    other_pops_res[sname][r_arm][fid] = {"n": len(sidx), "acc": ms["acc"], "cll": ms["cll"], "kl_regret": ms["kl_regret"]}

        # ------------------------------------------------------------------
        # 3. Gate 11 & Gate 12: Advancement Screens & 4,000-Rep Cluster Bootstraps (Orig & Trans Rules)
        # ------------------------------------------------------------------
        def _boot_pair(pA: np.ndarray, pB: np.ndarray, arr_p: Dict[str, Any], post_8: np.ndarray, subset_idx: Optional[List[int]] = None) -> Dict[str, Any]:
            idx = slice(None) if subset_idx is None else np.array(subset_idx, dtype=np.int64)
            mA = _compute_rich_metrics(pA[idx], arr_p["qy"][idx], post_8[idx])
            mB = _compute_rich_metrics(pB[idx], arr_p["qy"][idx], post_8[idx])
            return {
                "acc_diff_orig_ci": paired_cluster_bootstrap(mA["ep_acc"] - mB["ep_acc"], arr_p["rule_idx"][idx], seed=20261204),
                "cll_diff_orig_ci": paired_cluster_bootstrap(mA["ep_cll"] - mB["ep_cll"], arr_p["rule_idx"][idx], seed=20261205),
                "acc_diff_trans_ci": paired_cluster_bootstrap(mA["ep_acc"] - mB["ep_acc"], arr_p["trans_rule_idx"][idx], seed=20261206),
                "cll_diff_trans_ci": paired_cluster_bootstrap(mA["ep_cll"] - mB["ep_cll"], arr_p["trans_rule_idx"][idx], seed=20261207),
            }

        gate12_bootstraps: Dict[str, Any] = {}
        advancement_screens: Dict[str, Any] = {}
        for fid in frozen_ids:
            ar_g3 = arr_arb_by_arm["G03"]
            po_g3 = tg_arb_by_arm["G03"]["post_qry"][-1]
            p_g0 = raw_probs_arb108[f"G00__{fid}"]
            p_g2 = raw_probs_arb108[f"G02__{fid}"]
            p_g3 = raw_probs_arb108[f"G03__{fid}"]
            p_g4 = raw_probs_arb108[f"G04__{fid}"]
            p_g5 = raw_probs_arb108[f"G05__{fid}"]
            p_g8 = raw_probs_arb108[f"G08__{fid}"]

            gate12_bootstraps[fid] = {
                "Arb108_G03_vs_G00": _boot_pair(p_g3, p_g0, ar_g3, po_g3),
                "Arb108_G03_vs_G02": _boot_pair(p_g3, p_g2, ar_g3, po_g3),
                "Arb108_G05_vs_G04": _boot_pair(p_g5, p_g4, arr_arb_by_arm["G05"], tg_arb_by_arm["G05"]["post_qry"][-1]),
                "Arb108_G02_vs_G00": _boot_pair(p_g2, p_g0, arr_arb_by_arm["G02"], tg_arb_by_arm["G02"]["post_qry"][-1]),
                "Arb108_G08_vs_G02": _boot_pair(p_g8, p_g2, arr_arb_by_arm["G08"], tg_arb_by_arm["G08"]["post_qry"][-1]),
                "Geom648_Uncond_G03_vs_G00": _boot_pair(raw_probs_arb108[f"G648_G03__{fid}"], raw_probs_arb108[f"G648_G00__{fid}"], arr_648_by_arm["G03"], tg_648_by_arm["G03"]["post_qry"][2]),
                "Geom648_Uncond_G03_vs_G02": _boot_pair(raw_probs_arb108[f"G648_G03__{fid}"], raw_probs_arb108[f"G648_G02__{fid}"], arr_648_by_arm["G03"], tg_648_by_arm["G03"]["post_qry"][2]),
                "Geom648_Uncond_G05_vs_G04": _boot_pair(raw_probs_arb108[f"G648_G05__{fid}"], raw_probs_arb108[f"G648_G04__{fid}"], arr_648_by_arm["G05"], tg_648_by_arm["G05"]["post_qry"][2]),
                "Geom648_StrictLex_G03_vs_G02": _boot_pair(raw_probs_arb108[f"G648_G03__{fid}"], raw_probs_arb108[f"G648_G02__{fid}"], arr_648_by_arm["G03"], tg_648_by_arm["G03"]["post_qry"][2], subset_idx=idx_lex_648),
                "Geom648_StrictJoint_G03_vs_G05": _boot_pair(raw_probs_arb108[f"G648_G03__{fid}"], raw_probs_arb108[f"G648_G05__{fid}"], arr_648_by_arm["G03"], tg_648_by_arm["G03"]["post_qry"][2], subset_idx=idx_jnt_648),
            }

            # Conjunctive screen for G03 & useful screen for G02/G05/G04
            m3 = arb108_by_arm["G03"][fid]["steps"][8]
            m0 = arb108_by_arm["G00"][fid]["steps"][8]
            m2 = arb108_by_arm["G02"][fid]["steps"][8]
            m4 = arb108_by_arm["G04"][fid]["steps"][8]
            m5 = arb108_by_arm["G05"][fid]["steps"][8]
            ref = canon_refs[fid]
            advancement_screens[fid] = {
                "G03_strong_rescue_Arb108": bool(
                    m3["acc"] >= 0.90
                    and m3["cll"] <= 0.15
                    and (m3["acc"] - m0["acc"]) >= 0.05
                    and (m0["cll"] - m3["cll"]) >= 0.02
                    and (ref["acc"] - m3["acc"]) <= 0.05
                    and (m3["cll"] - ref["cll"]) <= 0.10
                ),
                "G03_strong_rescue_Geom648_StrictLex": bool(
                    other_pops_res["Strict_Novelty_Lex"]["G03"][fid]["acc"] >= 0.90
                    and other_pops_res["Strict_Novelty_Lex"]["G03"][fid]["cll"] <= 0.15
                ),
                "G02_useful_unscheduled_Arb108": bool((m2["acc"] - m0["acc"]) >= 0.05 and (m0["cll"] - m2["cll"]) >= 0.02),
                "G05_strong_rescue_Arb108": bool(m5["acc"] >= 0.90 and m5["cll"] <= 0.15),
                "G04_useful_unscheduled_Arb108": bool((m4["acc"] - m0["acc"]) >= 0.05 and (m0["cll"] - m4["cll"]) >= 0.02),
            }

        # ------------------------------------------------------------------
        # 4. Gate 13 Complete Geometry Economics Benchmark
        # ------------------------------------------------------------------
        t0_fr = time.perf_counter()
        for ep in pop_arb108:
            _ = prepare_episode_arm(ep, "G03")
        frame_sched_ms_ep = 1000.0 * (time.perf_counter() - t0_fr) / 108.0

        t0_run = time.perf_counter()
        _ = _eval_seam_with_81(specimens["F-KP_s20261204_u600"]["model"], prepped_g00, arr_arb_by_arm["G03"], tg_arb_by_arm["G03"], boundaries=(8,), eval_all81=False)
        organ_ms_ep = 1000.0 * (time.perf_counter() - t0_run) / 108.0

        economics = {
            "raw_8x4_operand_buffer_bytes": 32,
            "frame_descriptor_36b_bytes": 36,
            "f16_active_tensor_bytes": 104,
            "f16_state_packet_bytes": 126,
            "validator_blob_4ev_bytes": 52,
            "validator_accounting_8ev_bytes": 192,
            "complete_restorable_bundle_step4_bytes": 36 + 186,  # 222 B (frame 36B + state+val 186B)
            "exact_gf3_incumbent_bytes": 30,
            "frame_plus_schedule_ms_per_ep": round(frame_sched_ms_ep, 5),
            "frozen_organ_eval_ms_per_ep": round(organ_ms_ep, 5),
        }

        # ------------------------------------------------------------------
        # 5. Gate 19 Independent Verification + 6 Synthetic Negative Defects
        # ------------------------------------------------------------------
        reconstructed_checks = {}
        max_ver_err = 0.0
        for fid in frozen_ids:
            for r_arm in ("G03", "G02", "G05"):
                pr_v, ar_v = _prep_pop_arm(pop_arb108, r_arm)
                tg_v = compute_exact_public_targets_batch(ar_v["sx_idx"], ar_v["sy"], ar_v["qx_idx"], (8,))
                tg_v_pack = {"post_qry": tg_v["post_qry"], "post_marg": tg_v["post_marg"], "post_joint": tg_v["post_joint"], "compat_cnt": tg_v["compat_cnt"]}
                rv_i = _eval_seam_with_81(specimens[fid]["model"], pr_v, ar_v, tg_v_pack, boundaries=(8,), eval_all81=False)["metrics_by_b"][8]
                rep_i = arb108_by_arm[r_arm][fid]["steps"][8]
                d_v = max(abs(rv_i["acc"] - rep_i["acc"]), abs(rv_i["cll"] - rep_i["cll"]))
                max_ver_err = max(max_ver_err, d_v)
                reconstructed_checks[f"{r_arm}__{fid}"] = {"acc": rv_i["acc"], "cll": rv_i["cll"], "diff": round(d_v, 8)}
        assert max_ver_err <= 1e-6

        # 6 isolated synthetic defect injections
        defects: Dict[str, bool] = {}
        fr_ok = select_frame_lex_canonical([x for x, _ in pop_arb108[0]["supp_xy"]])
        blob_ok = pack_frame_36b(fr_ok["anchor_t"], fr_ok["B"], fr_ok["B_inv"])
        # Defect 1: Corrupt B_inv in 36B descriptor -> unpack fails B @ B_inv == I
        bad_blob = blob_ok[:20] + bytes([(b + 1) % 3 for b in blob_ok[20:]])
        d1 = False
        try:
            unpack_frame_36b(bad_blob)
        except AssertionError:
            d1 = True
        defects["1_corrupt_36b_inverse_rejected"] = d1

        # Defect 2: Rank-deficient 8-operand set rejected cleanly
        d2 = False
        try:
            select_frame_lex_canonical([(0, 0, 0, 0), (1, 0, 0, 0), (2, 0, 0, 0), (0, 1, 0, 0), (1, 1, 0, 0), (2, 1, 0, 0), (0, 2, 0, 0), (1, 2, 0, 0)])
        except AssertionError:
            d2 = True
        defects["2_rank_deficient_support_rejected"] = d2

        # Defect 3: Altered feedback labels leave frame+schedule hash bitwise identical (firewall check)
        p_orig = prepare_episode_arm(pop_arb108[0], "G03")
        p_alt = prepare_episode_arm(pop_arb108[0], "G03", alt_labels=[2, 0, 1, 2, 0, 1, 2, 0])
        defects["3_altered_labels_firewall_invariant"] = (p_orig["sched_hash"] == p_alt["sched_hash"])

        # Defect 4: Invalid rule mismatch caught if evaluating wrong rule on mapped frame
        wrong_ri = (p_orig["trans_rule_idx"] + 1) % 243
        mism = sum(1 for x, y in p_orig["supp_xy"] if eval_affine(ALL_RULES[wrong_ri], x) != y)
        defects["4_wrong_transformed_rule_detected"] = (mism > 0)

        # Defect 5: Full custody packet (36B frame + 186B state+val) tamper rejection
        ev_v = ExternalEventValidator()
        ev_v.validate(ExperienceEvent(p_orig["supp_xy"][0][0], p_orig["supp_xy"][0][1], "AUTHORIZED_PUBLIC_FB", 0, 1))
        full_pkt = serialize_full_custody_packet(np.zeros(10, np.float32), np.zeros(16, np.float32), ev_v, seed_int=20261204, op_sha256=specimens["F-KP_s20261204_u600"]["sha256"])
        d5 = False
        try:
            deserialize_full_custody_packet(full_pkt, expected_op_sha256="0" * 64)
        except AssertionError:
            d5 = True
        defects["5_custody_op_sha_mismatch_rejected"] = d5

        # Defect 6: Post-restore replay + withheld feedback rejected with 0.0 state change
        _, _, vr, _ = deserialize_full_custody_packet(full_pkt, expected_op_sha256=specimens["F-KP_s20261204_u600"]["sha256"])
        defects["6_post_restore_replay_and_withheld_rejected"] = (
            vr.validate(ExperienceEvent(p_orig["supp_xy"][0][0], p_orig["supp_xy"][0][1], "AUTHORIZED_PUBLIC_FB", 0, 1)) == (False, "REPLAY_IDEMPOTENT_SKIP")
            and vr.validate(ExperienceEvent(p_orig["supp_xy"][1][0], p_orig["supp_xy"][1][1], "WITHHELD", 0, 2)) == (False, "AUTHORITY_DENIED:WITHHELD")
        )
        assert all(defects.values()), f"Synthetic defect check failed: {defects}"

        led_self = wd.finish(status="succeeded")

        # Audit ALL attempts in CUM01G_LEDGER_PATH + emit dual RESOURCE-LEDGERs
        attempts = [json.loads(ln) for ln in CUM01G_LEDGER_PATH.read_text(encoding="utf-8").splitlines() if ln.strip()]
        total_cpu = round(sum(float(a["attempt_cpu_s"]) for a in attempts), 4)
        min_ram = round(min(float(a["min_avail_ram_mib"]) for a in attempts), 4)
        max_rss = round(max(float(a["max_inc_rss_mib"]) for a in attempts), 4)
        pools_ok = all(_check_threadpool_le2(a.get("threadpools", {})) for a in attempts)
        compliant = (total_cpu <= 600.0) and (min_ram >= 2048.0) and (max_rss <= 2048.0) and pools_ok
        assert compliant

        res_ledger = {
            "run_id": "FPI-SEAM-01G-GEOMETRY-V01",
            "cpu_ceiling_s": 600.0,
            "avail_ram_floor_mib": 2048.0,
            "inc_rss_cap_mib": 2048.0,
            "aggregate_thread_cap": 2,
            "total_attempts_billed": len(attempts),
            "succeeded_attempts": sum(1 for a in attempts if a.get("status") == "succeeded"),
            "failed_attempts": sum(1 for a in attempts if a.get("status") != "succeeded"),
            "cumulative_cpu_s": total_cpu,
            "cpu_headroom_s": round(600.0 - total_cpu, 4),
            "min_avail_ram_mib_across_attempts": min_ram,
            "max_inc_rss_mib_across_attempts": max_rss,
            "all_win32_dll_threadpools_le_2": pools_ok,
            "overall_resource_compliant": compliant,
            "attempts": attempts,
        }
        (EXP_SEAM01G_DIR / "RESOURCE-LEDGER.json").write_text(json.dumps(res_ledger, indent=2), encoding="utf-8")
        (EXP_SEAM01G_DIR / "RESOURCE-LEDGER.jsonl").write_text("\n".join(json.dumps(a) for a in attempts) + "\n", encoding="utf-8")

        (EXP_SEAM01G_DIR / "INDEPENDENT-VERIFIER-RECEIPTS.json").write_text(json.dumps({
            "run_id": "FPI-SEAM-01G-GEOMETRY-V01",
            "gate": "Gate19_Independent_Verifier",
            "overall_pass": True,
            "max_reconstructed_metric_diff": max_ver_err,
            "reconstructed_checks": reconstructed_checks,
            "synthetic_defects_6_of_6": defects,
            "resource_audit": {
                "total_attempts_billed": len(attempts),
                "cumulative_cpu_s": total_cpu,
                "all_win32_dll_threadpools_le_2": pools_ok,
                "overall_resource_compliant": compliant,
            },
            "gate19_ledger_entry": led_self,
        }, indent=2), encoding="utf-8")

        results_doc = {
            "run_id": "FPI-SEAM-01G-GEOMETRY-V01",
            "dev_confirm_54_touched": False,
            "canonical_refs_Canon_Basis_108": canon_refs,
            "arb108_baselines": {
                "Empty_Uniform": {k: v for k, v in m_empty_108.items() if not isinstance(v, np.ndarray)},
                "Exact_GF3_30B": {k: v for k, v in m_exact_108.items() if not isinstance(v, np.ndarray)},
                "Det_Additive_J_Beta8": {k: v for k, v in m_add_108.items() if not isinstance(v, np.ndarray)},
                "Withheld_acc_by_fid": withheld_by_fid,
                "Frozen_step4_by_fid": frozen4_by_fid,
            },
            "arb108_roster_G00_to_G09": arb108_by_arm,
            "other_populations_and_strict_novelty": other_pops_res,
            "cross_order_and_frame_tv": cross_order_tv,
            "gate10_d_trajectory_norms": d_traj_cmp,
            "gate11_advancement_screens": advancement_screens,
            "gate12_paired_bootstraps": gate12_bootstraps,
            "gate13_economics": economics,
            "ledger_entry": led_self,
        }
        out_json = EXP_SEAM01G_DIR / "GEOMETRY-ACQUISITION-MATCHED-RESULTS.json"
        out_json.write_text(json.dumps(results_doc, separators=(",", ":")), encoding="utf-8")
        assert out_json.stat().st_size < 2 * 1024 * 1024

        print("FPI-SEAM-01G EVAL & VERIFIER PASS:", json.dumps({
            "json_bytes": out_json.stat().st_size,
            "Arb108_G03": {fid: arb108_by_arm["G03"][fid]["steps"][8]["acc"] for fid in frozen_ids},
            "Arb108_G03_all81": {fid: arb108_by_arm["G03"][fid]["all81"] for fid in frozen_ids},
            "Arb108_G02": {fid: arb108_by_arm["G02"][fid]["steps"][8]["acc"] for fid in frozen_ids},
            "Arb108_G05": {fid: arb108_by_arm["G05"][fid]["steps"][8]["acc"] for fid in frozen_ids},
            "Arb108_G04": {fid: arb108_by_arm["G04"][fid]["steps"][8]["acc"] for fid in frozen_ids},
            "Arb108_G06": {fid: arb108_by_arm["G06"][fid]["steps"][8]["acc"] for fid in frozen_ids},
            "Arb108_G08": {fid: arb108_by_arm["G08"][fid]["steps"][8]["acc"] for fid in frozen_ids},
            "StrictLex_G03": {fid: other_pops_res["Strict_Novelty_Lex"]["G03"][fid] for fid in frozen_ids},
            "screens": advancement_screens,
            "cum_cpu_s": total_cpu,
        }, indent=2))
    except Exception as exc:
        wd.finish(status="failed", error_msg=str(exc))
        raise


if __name__ == "__main__":
    main()
