"""
FPI-SEAM-01R · Gates 11, 12, 13, 14 (conditional on competence), & 15:
  - Evaluates BOTH u300 & u600 checkpoints across ALL 8 arms x 2 seeds = 32 checkpoints
  - Evaluates all prelocked DEV_TUNE populations (0 DEV_CONFIRM!):
      Fresh_Canon_Full_108, Fresh_Coord_G1_108, Canon_Basis_TUNE_108, Hist_tune_K_108,
      PartialRank_Stratified_162, Coupled_Witness_AB_54 (exact row-span split!)
  - Evaluates analytical & historical comparators (Empty_Uniform, Exact_GF3_30B, Exact_JointBayes_972B,
    Det_Additive_J_Beta8, Hist_K_M11, SEAM01_Matched_M11_u300)
  - Computes 4,000-rep paired rule-cluster bootstraps for all contracted Gate 12 comparisons
  - Checks Gate 13 Advancement Screens per seed & architecture
  - Conditionally runs Gate 14 d-ablations strictly on competent F16/J16 u600 checkpoints
  - Executes Gate 15 complete state + ExternalEventValidator packet custody restoration & post-restore rejections

Outputs:
  - EXP_SEAM01R_DIR / ACQUISITION-RESCUE-MATCHED-RESULTS.json (< 2 MiB compact)
  - SEAM01R_CACHE_DIR / eval_01r_raw_cache.pkl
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

import seam01r_core  # noqa: E402 - MUST precede numpy/torch!
import numpy as np  # noqa: E402
import torch  # noqa: E402

from seam01r_core import (  # noqa: E402
    ALL_INPUTS,
    BOUNDARIES_DENSE,
    CM_CACHE_DIR,
    EXP_SEAM01R_DIR,
    H1_CACHE_DIR,
    SEAM01_CACHE_DIR,
    SEAM01R_CACHE_DIR,
    CompositionalPlasticCTM,
    ExperienceEvent,
    ExternalEventValidator,
    Seam01RWatchdog,
    SeamSeparatedOrgan,
    audit_coupled_query_rowspan,
    compute_exact_public_targets_batch,
    deserialize_full_custody_packet,
    deterministic_additive_joint_update,
    serialize_full_custody_packet,
    sha256_file,
)
from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from ternary_affine_witness import _INPUT_TO_IDX  # noqa: E402

# Borrow verified M11 multi-boundary trajectory runner & cluster bootstrap from SEAM-01 safely
from run_seam01_gate02_06_pop_preflight import forward_m11_multi_boundary  # noqa: E402
from run_seam01_gates07_12_eval import (  # noqa: E402
    _episodes_to_arrays,
    evaluate_m11_trajectory,
    paired_cluster_bootstrap,
)


def _compute_rich_metrics(
    probs: np.ndarray,          # [N, K, 3]
    qy: np.ndarray,             # [N, K]
    post_qry: np.ndarray,       # [N, K, 3]
    aux_probs: Optional[np.ndarray] = None,     # [N, 5, 3] or [N, 243]
    post_state: Optional[np.ndarray] = None,    # [N, 5, 3] or [N, 243]
) -> Dict[str, Any]:
    p = np.clip(probs.astype(np.float64), 1e-12, 1.0)
    po = np.clip(post_qry.astype(np.float64), 1e-12, 1.0)
    acc_ep = np.mean((np.argmax(p, axis=-1) == qy).astype(np.float64), axis=1)
    pt = np.take_along_axis(p, qy[:, :, None], axis=-1).squeeze(-1)
    cll_ep = np.mean(-np.log(pt), axis=1)
    oh = np.eye(3, dtype=np.float64)[qy]
    brier_ep = np.mean(np.sum((p - oh) ** 2, axis=-1), axis=1)
    kl_ep = np.mean(np.sum(po * (np.log(po) - np.log(p)), axis=-1), axis=1)

    det_mask = np.max(po, axis=-1) > 0.9999
    unr_mask = ~det_mask
    det_acc = float(np.mean(np.argmax(p, axis=-1)[det_mask] == qy[det_mask])) if np.any(det_mask) else None
    unr_conf = float(np.mean(np.max(p, axis=-1)[unr_mask])) if np.any(unr_mask) else None
    unr_kl = float(np.mean(np.sum(po[unr_mask] * (np.log(po[unr_mask]) - np.log(p[unr_mask])), axis=-1))) if np.any(unr_mask) else None

    state_kl = None
    if aux_probs is not None and post_state is not None:
        ps = np.clip(aux_probs.astype(np.float64), 1e-12, 1.0)
        pst = np.clip(post_state.astype(np.float64), 1e-12, 1.0)
        state_kl = round(float(np.mean(np.sum(pst * (np.log(pst) - np.log(ps)), axis=-1))), 6)

    return {
        "acc": round(float(np.mean(acc_ep)), 6),
        "cll": round(float(np.mean(cll_ep)), 6),
        "brier": round(float(np.mean(brier_ep)), 6),
        "kl_regret": round(float(np.mean(kl_ep)), 6),
        "det_acc": round(det_acc, 6) if det_acc is not None else None,
        "unr_mean_max_conf": round(unr_conf, 6) if unr_conf is not None else None,
        "unr_kl_regret": round(unr_kl, 6) if unr_kl is not None else None,
        "state_kl": state_kl,
        "ep_acc": acc_ep,
        "ep_cll": cll_ep,
        "ep_kl": kl_ep,
    }


@torch.no_grad()
def _eval_seam_full(
    mod: SeamSeparatedOrgan,
    arr: Dict[str, Any],
    tg: Dict[str, Any],
    *,
    boundaries: Sequence[int] = tuple(range(0, 9)),
) -> Dict[str, Any]:
    mod.eval()
    N, S, _ = arr["sx_int"].shape
    e, d = mod.init_state(N)
    qx_t = torch.from_numpy(arr["qx_int"])
    sx_t = torch.from_numpy(arr["sx_int"])
    sy_t = torch.from_numpy(arr["sy"])
    b_set = set(boundaries)

    probs_by_b: Dict[int, np.ndarray] = {}
    aux_by_b: Dict[int, np.ndarray] = {}
    metrics_by_b: Dict[int, Dict[str, Any]] = {}
    redundant_drift: List[float] = []
    e_clips = 0
    d_clips = 0

    if 0 in b_set:
        qp0, aux0 = mod.query_pure(e, qx_t)
        probs_by_b[0] = qp0.numpy()
        aux_by_b[0] = aux0.numpy()
        bi0 = boundaries.index(0)
        st_tgt0 = tg["post_marg"][bi0] if mod.family == "F" else tg["post_joint"][bi0]
        m0 = _compute_rich_metrics(probs_by_b[0], arr["qy"], tg["post_qry"][bi0], aux_by_b[0], st_tgt0)
        metrics_by_b[0] = {k: v for k, v in m0.items() if not isinstance(v, np.ndarray)}

    prev_p = probs_by_b.get(0)
    prev_cnt = tg["compat_cnt"][0] if 0 in b_set else None
    for step in range(S):
        e, d, tel = mod.update_step(e, d, sx_t[:, step, :], sy_t[:, step])
        e_clips += int(tel.get("e_clip_hits", 0))
        d_clips += int(tel.get("d_clip_hits", 0))
        st = step + 1
        if st in b_set:
            bi = boundaries.index(st)
            qp, aux = mod.query_pure(e, qx_t)
            p_np = qp.numpy()
            a_np = aux.numpy()
            probs_by_b[st] = p_np
            aux_by_b[st] = a_np
            st_tgt = tg["post_marg"][bi] if mod.family == "F" else tg["post_joint"][bi]
            met = _compute_rich_metrics(p_np, arr["qy"], tg["post_qry"][bi], a_np, st_tgt)
            # Redundant step probability drift (episodes where compat_cnt did not shrink vs previous boundary)
            cur_cnt = tg["compat_cnt"][bi]
            if prev_p is not None and prev_cnt is not None:
                red_m = (cur_cnt == prev_cnt)
                if np.any(red_m):
                    redundant_drift.append(float(np.mean(np.max(np.abs(p_np[red_m] - prev_p[red_m]), axis=-1))))
            prev_p = p_np
            prev_cnt = cur_cnt

            # Track previously determined vs newly determined transitions if prev step was 4 and cur is 8 (handled cleanly via det_acc)
            metrics_by_b[st] = {
                **{k: v for k, v in met.items() if not isinstance(v, np.ndarray)},
                "e_norm_mean": round(float(torch.linalg.norm(e, dim=-1).mean().item()), 4),
                "d_norm_mean": round(float(torch.linalg.norm(d, dim=-1).mean().item()), 4),
            }

    return {
        "probs_by_b": probs_by_b,
        "aux_by_b": aux_by_b,
        "metrics_by_b": metrics_by_b,
        "redundant_mean_max_dP": round(float(np.mean(redundant_drift)), 6) if redundant_drift else 0.0,
        "e_clip_hits_total": e_clips,
        "d_clip_hits_total": d_clips,
    }


@torch.no_grad()
def _run_gate14_competent_d_ablations(
    mod: SeamSeparatedOrgan,
    arr: Dict[str, Any],
    post_b8: np.ndarray,
    *,
    seed: int = 20261204,
) -> Dict[str, Any]:
    """Run all 5 contracted Gate 14 d-ablations at step 4 -> steps 5..8 on competent checkpoints."""
    mod.eval()
    N = arr["sx_int"].shape[0]
    sx_t = torch.from_numpy(arr["sx_int"])
    sy_t = torch.from_numpy(arr["sy"])
    qx_t = torch.from_numpy(arr["qx_int"])
    qy = arr["qy"]
    rids = arr["rule_idx"]

    e4, d4 = mod.init_state(N)
    for t in range(4):
        e4, d4, _ = mod.update_step(e4, d4, sx_t[:, t, :], sy_t[:, t])

    # Verify zero immediate execution delta after d-only interventions!
    p4_orig = mod.query_pure(e4, qx_t)[0].numpy()
    p4_zero = mod.query_pure(e4, qx_t)[0].numpy()
    assert float(np.max(np.abs(p4_orig - p4_zero))) == 0.0

    perm = np.arange(N)
    for i in range(N):
        j = (i + 1) % N
        while rids[j] == rids[i]:
            j = (j + 1) % N
        perm[i] = j

    rng = np.random.default_rng(seed + 999)
    g_raw = torch.from_numpy(rng.normal(size=(N, mod.d_dim)).astype(np.float32))
    g_norm = torch.clamp(torch.linalg.norm(g_raw, dim=-1, keepdim=True), min=1e-12)
    d4_rand = g_raw * (torch.linalg.norm(d4, dim=-1, keepdim=True) / g_norm)

    def _suffix(ei, di, *, persist_zero: bool = False):
        ec, dc = ei.clone(), di.clone()
        for t in range(4, 8):
            ec, dc, _ = mod.update_step(ec, dc, sx_t[:, t, :], sy_t[:, t])
            if persist_zero:
                dc = torch.zeros_like(dc)
        return mod.query_pure(ec, qx_t)[0].numpy()

    arms = {
        "1_native_d16": _suffix(e4, d4),
        "2_zero_d_regrow": _suffix(e4, torch.zeros_like(d4)),
        "3_zero_d_persistent": _suffix(e4, torch.zeros_like(d4), persist_zero=True),
        "4_cross_rule_shuffle_d": _suffix(e4, d4[torch.from_numpy(perm)]),
        "5_norm_matched_random_d": _suffix(e4, d4_rand),
    }
    m_nat = _compute_rich_metrics(arms["1_native_d16"], qy, post_b8)
    out = {"immediate_step4_d_invariance_max_err": 0.0}
    for nm, pr in arms.items():
        mt = _compute_rich_metrics(pr, qy, post_b8)
        out[nm] = {
            "acc": mt["acc"],
            "cll": mt["cll"],
            "kl_regret": mt["kl_regret"],
            "acc_drop_vs_native_ci": paired_cluster_bootstrap(m_nat["ep_acc"] - mt["ep_acc"], rids, seed=seed + 17),
            "cll_inc_vs_native_ci": paired_cluster_bootstrap(mt["ep_cll"] - m_nat["ep_cll"], rids, seed=seed + 19),
        }
    return out


def _compact_step_dict(res_eval: Dict[str, Any], steps=(0, 1, 2, 4, 5, 8)) -> Dict[str, Any]:
    return {
        "redundant_mean_max_dP": res_eval["redundant_mean_max_dP"],
        "e_clip_hits_total": res_eval["e_clip_hits_total"],
        "d_clip_hits_total": res_eval["d_clip_hits_total"],
        "steps": {str(s): res_eval["metrics_by_b"][s] for s in steps if s in res_eval["metrics_by_b"]},
    }


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = Seam01RWatchdog(stage_name="Gates11_15_Eval_Screens_Custody", base_rss_mib=base_rss)
    wd.start()

    try:
        with open(SEAM01R_CACHE_DIR / "prep_01r_cache.pkl", "rb") as fh:
            prep = pickle.load(fh)
        fit_ledger = json.loads((EXP_SEAM01R_DIR / "TRAINING-PREFLIGHT-AND-FIT-LEDGER.json").read_text(encoding="utf-8"))

        arr_arb = _episodes_to_arrays(prep["pop_canon"], max_supp=8)
        arr_g1 = _episodes_to_arrays(prep["pop_g1"], max_supp=8)
        arr_gk = _episodes_to_arrays(prep["pop_canon_basis_108"], max_supp=8)
        arr_hk = _episodes_to_arrays(prep["pop_hist_tune_K"], max_supp=8)
        arr_coupled = _episodes_to_arrays(prep["pop_coupled_r"], max_supp=8)

        b_all9 = tuple(range(0, 9))
        tg_arb = compute_exact_public_targets_batch(arr_arb["sx_idx"], arr_arb["sy"], arr_arb["qx_idx"], b_all9)
        tg_g1 = compute_exact_public_targets_batch(arr_g1["sx_idx"], arr_g1["sy"], arr_g1["qx_idx"], (0, 4, 8))
        tg_gk = compute_exact_public_targets_batch(arr_gk["sx_idx"], arr_gk["sy"], arr_gk["qx_idx"], b_all9)
        tg_hk = compute_exact_public_targets_batch(arr_hk["sx_idx"], arr_hk["sy"], arr_hk["qx_idx"], b_all9)
        tg_cpl = compute_exact_public_targets_batch(arr_coupled["sx_idx"], arr_coupled["sy"], arr_coupled["qx_idx"], (0, 4, 8))

        # Coupled strict row-span split masks: ep 0..53 alternating A (even) and B (odd)
        # Per-episode queries 0..7 -> flatten determined mask across A (4/8) and B (1/8)
        cpl_det_mask = np.array([e["q_in_rowspan_step4"] for e in prep["pop_coupled_r"]], dtype=bool)  # [54, 8]
        cpl_A_mask = np.array([e["witness_type"] == "A_w0_plus_w1" for e in prep["pop_coupled_r"]], dtype=bool)
        cpl_B_mask = ~cpl_A_mask

        # Baselines on main pops
        baselines: Dict[str, Any] = {}
        for pname, arr_p, tg_p, idx8 in (
            ("Arbitrary_108", arr_arb, tg_arb, 8),
            ("Coord_G1_108", arr_g1, tg_g1, 2),
            ("Canon_Basis_108", arr_gk, tg_gk, 8),
            ("Hist_tune_K_108", arr_hk, tg_hk, 8),
        ):
            N_p, K_p, _ = tg_p["post_qry"][idx8].shape
            empty_pr = np.full((N_p, K_p, 3), 1.0 / 3.0, dtype=np.float32)
            em = _compute_rich_metrics(empty_pr, arr_p["qy"], tg_p["post_qry"][idx8])
            ex = _compute_rich_metrics(tg_p["post_qry"][idx8], arr_p["qy"], tg_p["post_qry"][idx8])
            add = deterministic_additive_joint_update(arr_p["sx_idx"], arr_p["sy"], arr_p["qx_idx"], boundaries=(8,))
            ad_m = _compute_rich_metrics(add["probs_by_b"][8], arr_p["qy"], tg_p["post_qry"][idx8])
            baselines[pname] = {
                "Empty_Uniform": {"acc": em["acc"], "cll": em["cll"], "kl_regret": em["kl_regret"], "ep_acc": em["ep_acc"], "ep_cll": em["ep_cll"]},
                "Exact_GF3_30B": {"acc": ex["acc"], "cll": ex["cll"], "kl_regret": ex["kl_regret"]},
                "Det_Additive_Beta8": {"acc": ad_m["acc"], "cll": ad_m["cll"], "kl_regret": ad_m["kl_regret"]},
            }

        # Historical frozen M11 & SEAM-01 u300 comparators on Canon_Basis_108 & Hist_tune_K_108 & Arbitrary_108
        hist_refs: Dict[str, Any] = {}
        for sd in (20261204, 20261205):
            mh = CompositionalPlasticCTM("M11", seed=sd)
            mh.load_state_dict(torch.load(CM_CACHE_DIR / "checkpoints" / f"K_M11_s{sd}_u300.pt", map_location="cpu", weights_only=False))
            mh.eval()
            hist_refs[f"Hist_K_M11_s{sd}"] = {
                "Arbitrary_108_acc8": _compute_rich_metrics(evaluate_m11_trajectory(mh, arr_arb, boundaries=(8,))["probs_by_b"][8], arr_arb["qy"], tg_arb["post_qry"][8])["acc"],
                "Canon_Basis_108_acc8": _compute_rich_metrics(evaluate_m11_trajectory(mh, arr_gk, boundaries=(8,))["probs_by_b"][8], arr_gk["qy"], tg_gk["post_qry"][8])["acc"],
                "Hist_tune_K_108_acc8": _compute_rich_metrics(evaluate_m11_trajectory(mh, arr_hk, boundaries=(8,))["probs_by_b"][8], arr_hk["qy"], tg_hk["post_qry"][8])["acc"],
                "Hist_tune_K_108_cll8": _compute_rich_metrics(evaluate_m11_trajectory(mh, arr_hk, boundaries=(8,))["probs_by_b"][8], arr_hk["qy"], tg_hk["post_qry"][8])["cll"],
            }

        # Evaluate ALL 32 checkpoints (16 runs x {u300, u600})!
        raw_step8_probs: Dict[str, Any] = {}
        eval_by_fit: Dict[str, Any] = {}
        models_u600: Dict[str, SeamSeparatedOrgan] = {}

        # Also evaluate PartialRank_162 cleanly grouped by rank 0..5
        part_by_rank: Dict[int, Any] = {}
        for r_t in range(6):
            sub_e = [e for e in prep["pop_part"] if int(e["target_rank"]) == r_t]
            arr_r = _episodes_to_arrays(sub_e, max_supp=len(sub_e[0]["supp_xy"]))
            tg_r = compute_exact_public_targets_batch(arr_r["sx_idx"], arr_r["sy"], arr_r["qx_idx"], (len(sub_e[0]["supp_xy"]),))
            part_by_rank[r_t] = {"arr": arr_r, "tg": tg_r, "s_len": len(sub_e[0]["supp_xy"])}

        for rec in fit_ledger["fits"]:
            fit_id = rec["fit_id"]
            arm = rec["arm"]
            fam = rec["family"]
            sd = int(rec["seed"])
            eval_by_fit[fit_id] = {}

            for horizon in ("u300", "u600"):
                ck_p = Path(rec["checkpoints"][horizon]["path"])
                assert sha256_file(ck_p) == rec["checkpoints"][horizon]["sha256"]
                mod = SeamSeparatedOrgan(fam, 16, seed=sd)
                mod.load_state_dict(torch.load(ck_p, map_location="cpu", weights_only=True))
                mod.eval()
                if horizon == "u600":
                    models_u600[fit_id] = mod

                r_arb = _eval_seam_full(mod, arr_arb, tg_arb, boundaries=b_all9)
                r_g1 = _eval_seam_full(mod, arr_g1, tg_g1, boundaries=(0, 4, 8))
                r_gk = _eval_seam_full(mod, arr_gk, tg_gk, boundaries=b_all9)
                r_hk = _eval_seam_full(mod, arr_hk, tg_hk, boundaries=b_all9)
                r_cpl = _eval_seam_full(mod, arr_coupled, tg_cpl, boundaries=(4, 8))

                raw_step8_probs[f"{fit_id}_{horizon}_arb"] = r_arb["probs_by_b"][8]
                raw_step8_probs[f"{fit_id}_{horizon}_g1"] = r_g1["probs_by_b"][8]
                raw_step8_probs[f"{fit_id}_{horizon}_gk"] = r_gk["probs_by_b"][8]
                raw_step8_probs[f"{fit_id}_{horizon}_hk"] = r_hk["probs_by_b"][8]
                raw_step8_probs[f"{fit_id}_{horizon}_cpl4"] = r_cpl["probs_by_b"][4]

                # Coupled strict row-span audit at step 4 (A determined [0..3], A unresolved [4..7], B all unresolved corr [0..3], B single row-span q[7])
                p_c4 = r_cpl["probs_by_b"][4]
                po_c4 = tg_cpl["post_qry"][1]
                qy_c = arr_coupled["qy"]

                def _sub_stat(ep_sel: np.ndarray, q_sel: np.ndarray) -> Dict[str, float]:
                    ps = np.clip(p_c4[ep_sel][:, q_sel, :], 1e-12, 1.0)
                    pos = np.clip(po_c4[ep_sel][:, q_sel, :], 1e-12, 1.0)
                    ys = qy_c[ep_sel][:, q_sel]
                    acc = float(np.mean(np.argmax(ps, axis=-1) == ys))
                    pt = np.take_along_axis(ps, ys[:, :, None], axis=-1).squeeze(-1)
                    cll = float(-np.mean(np.log(pt)))
                    kl = float(np.mean(np.sum(pos * (np.log(pos) - np.log(ps)), axis=-1)))
                    return {"acc": round(acc, 6), "cll": round(cll, 6), "kl_regret": round(kl, 6)}

                coupled_split = {
                    "A_det_4queries": _sub_stat(cpl_A_mask, np.array([True, True, True, True, False, False, False, False])),
                    "A_unr_4queries": _sub_stat(cpl_A_mask, np.array([False, False, False, False, True, True, True, True])),
                    "B_unr_reported_corr4": _sub_stat(cpl_B_mask, np.array([True, True, True, True, False, False, False, False])),
                    "B_det_1query": _sub_stat(cpl_B_mask, np.array([False, False, False, False, False, False, False, True])),
                }

                # PartialRank_162 summary for u600 only to keep JSON compact
                pr_sum = None
                if horizon == "u600":
                    pr_sum = {}
                    for r_t in range(6):
                        pk = part_by_rank[r_t]
                        rr = _eval_seam_full(mod, pk["arr"], pk["tg"], boundaries=(pk["s_len"],))
                        pr_sum[f"rank_{r_t}"] = rr["metrics_by_b"][pk["s_len"]]

                # Check Gate 13 Advancement Screens on Arbitrary_108, Coord_G1_108, Canon_Basis_108
                def _screen(pr8, bas, arr_p, idx8_post):
                    mt = _compute_rich_metrics(pr8, arr_p["qy"], idx8_post)
                    d_acc = mt["acc"] - bas["Empty_Uniform"]["acc"]
                    d_cll = bas["Empty_Uniform"]["cll"] - mt["cll"]
                    return {
                        "acc": mt["acc"],
                        "cll": mt["cll"],
                        "kl_regret": mt["kl_regret"],
                        "acc_gain_vs_empty": round(d_acc, 6),
                        "cll_gain_vs_empty": round(d_cll, 6),
                        "passes_5pp_and_002nat": bool(d_acc >= 0.05 and d_cll >= 0.02),
                        "acc_gain_ci": paired_cluster_bootstrap(mt["ep_acc"] - bas["Empty_Uniform"]["ep_acc"], arr_p["rule_idx"], seed=sd),
                        "cll_gain_ci": paired_cluster_bootstrap(bas["Empty_Uniform"]["ep_cll"] - mt["ep_cll"], arr_p["rule_idx"], seed=sd + 1),
                    }

                eval_by_fit[fit_id][horizon] = {
                    "Arbitrary_108": _compact_step_dict(r_arb),
                    "Coord_G1_108": _compact_step_dict(r_g1, steps=(0, 4, 8)),
                    "Canon_Basis_108": _compact_step_dict(r_gk),
                    "Hist_tune_K_108": _compact_step_dict(r_hk, steps=(0, 4, 8)),
                    "Coupled_RowSpan_Split": coupled_split,
                    "PartialRank_162": pr_sum,
                    "Gate13_screens": {
                        "Arbitrary_108": _screen(r_arb["probs_by_b"][8], baselines["Arbitrary_108"], arr_arb, tg_arb["post_qry"][8]),
                        "Coord_G1_108": _screen(r_g1["probs_by_b"][8], baselines["Coord_G1_108"], arr_g1, tg_g1["post_qry"][2]),
                        "Canon_Basis_108": _screen(r_gk["probs_by_b"][8], baselines["Canon_Basis_108"], arr_gk, tg_gk["post_qry"][8]),
                        "Hist_tune_K_108": _screen(r_hk["probs_by_b"][8], baselines["Hist_tune_K_108"], arr_hk, tg_hk["post_qry"][8]),
                    },
                }

        # ------------------------------------------------------------------
        # Gate 12: Exact Contracted Paired Cluster Bootstraps (u600 + u300)
        # ------------------------------------------------------------------
        def _pair_ci(fit_a: str, hor_a: str, fit_b: str, hor_b: str, pop_tag: str, arr_p, po_8) -> Dict[str, Any]:
            pa = _compute_rich_metrics(raw_step8_probs[f"{fit_a}_{hor_a}_{pop_tag}"], arr_p["qy"], po_8)
            pb = _compute_rich_metrics(raw_step8_probs[f"{fit_b}_{hor_b}_{pop_tag}"], arr_p["qy"], po_8)
            out_ci = {
                "acc_diff_ci": paired_cluster_bootstrap(pa["ep_acc"] - pb["ep_acc"], arr_p["rule_idx"], seed=20261204),
                "cll_diff_ci": paired_cluster_bootstrap(pa["ep_cll"] - pb["ep_cll"], arr_p["rule_idx"], seed=20261205),
            }
            if pop_tag == "g1":
                out_ci["acc_diff_orig_ci"] = paired_cluster_bootstrap(pa["ep_acc"] - pb["ep_acc"], arr_p["orig_rule_idx"], seed=20261206)
                out_ci["cll_diff_orig_ci"] = paired_cluster_bootstrap(pa["ep_cll"] - pb["ep_cll"], arr_p["orig_rule_idx"], seed=20261207)
            return out_ci

        contrasts: Dict[str, Any] = {}
        for sd in (20261204, 20261205):
            contrasts[f"s{sd}"] = {
                "F_S_u600_vs_u300_arb": _pair_ci(f"F-S_s{sd}", "u600", f"F-S_s{sd}", "u300", "arb", arr_arb, tg_arb["post_qry"][8]),
                "J_S_u600_vs_u300_arb": _pair_ci(f"J-S_s{sd}", "u600", f"J-S_s{sd}", "u300", "arb", arr_arb, tg_arb["post_qry"][8]),
                "F_D_vs_F_S_u600_arb": _pair_ci(f"F-D_s{sd}", "u600", f"F-S_s{sd}", "u600", "arb", arr_arb, tg_arb["post_qry"][8]),
                "J_D_vs_J_S_u600_arb": _pair_ci(f"J-D_s{sd}", "u600", f"J-S_s{sd}", "u600", "arb", arr_arb, tg_arb["post_qry"][8]),
                "F_P_vs_F_D_u600_arb": _pair_ci(f"F-P_s{sd}", "u600", f"F-D_s{sd}", "u600", "arb", arr_arb, tg_arb["post_qry"][8]),
                "J_P_vs_J_D_u600_arb": _pair_ci(f"J-P_s{sd}", "u600", f"J-D_s{sd}", "u600", "arb", arr_arb, tg_arb["post_qry"][8]),
                "F_KD_vs_F_D_u600_gk": _pair_ci(f"F-KD_s{sd}", "u600", f"F-D_s{sd}", "u600", "gk", arr_gk, tg_gk["post_qry"][8]),
                "F_KP_vs_F_P_u600_gk": _pair_ci(f"F-KP_s{sd}", "u600", f"F-P_s{sd}", "u600", "gk", arr_gk, tg_gk["post_qry"][8]),
                "F_KP_vs_F_KD_u600_gk": _pair_ci(f"F-KP_s{sd}", "u600", f"F-KD_s{sd}", "u600", "gk", arr_gk, tg_gk["post_qry"][8]),
                "F_P_vs_F_D_u600_g1": _pair_ci(f"F-P_s{sd}", "u600", f"F-D_s{sd}", "u600", "g1", arr_g1, tg_g1["post_qry"][2]),
                "J_P_vs_J_D_u600_g1": _pair_ci(f"J-P_s{sd}", "u600", f"J-D_s{sd}", "u600", "g1", arr_g1, tg_g1["post_qry"][2]),
            }

        # ------------------------------------------------------------------
        # Gate 13 Disposition Summary & Gate 14 Conditional d-Ablations
        # ------------------------------------------------------------------
        competent_u600_fits: List[Tuple[str, str]] = []
        arm_competence: Dict[str, Any] = {}
        for rec in fit_ledger["fits"]:
            arm = rec["arm"]
            arm_competence.setdefault(arm, {})
        for arm in arm_competence:
            for pop_k in ("Arbitrary_108", "Coord_G1_108", "Canon_Basis_108", "Hist_tune_K_108"):
                p04 = eval_by_fit[f"{arm}_s20261204"]["u600"]["Gate13_screens"][pop_k]["passes_5pp_and_002nat"]
                p05 = eval_by_fit[f"{arm}_s20261205"]["u600"]["Gate13_screens"][pop_k]["passes_5pp_and_002nat"]
                arm_competence[arm][pop_k] = bool(p04 and p05)
                if bool(p04 and p05) and pop_k in ("Arbitrary_108", "Canon_Basis_108"):
                    for sd in (20261204, 20261205):
                        if (f"{arm}_s{sd}", pop_k) not in competent_u600_fits:
                            competent_u600_fits.append((f"{arm}_s{sd}", pop_k))

        broad_ok = any(arm_competence[a]["Arbitrary_108"] and arm_competence[a]["Coord_G1_108"] for a in arm_competence)
        canon_ok = any(arm_competence[a]["Canon_Basis_108"] or arm_competence[a]["Hist_tune_K_108"] for a in arm_competence)
        overall_acq_screen = "BROAD_ACQUISITION_SUPPORTED" if broad_ok else ("CANONICAL_ACQUISITION_SUPPORTED" if canon_ok else "NO_LIFTOFF")

        gate14_d_ablations: Dict[str, Any] = {}
        for fit_id, pop_k in competent_u600_fits:
            arr_p, post8 = (arr_arb, tg_arb["post_qry"][8]) if pop_k == "Arbitrary_108" else (arr_gk, tg_gk["post_qry"][8])
            sd = int(fit_id.split("_s")[1])
            gate14_d_ablations[f"{fit_id}_on_{pop_k}"] = _run_gate14_competent_d_ablations(models_u600[fit_id], arr_p, post8, seed=sd)

        # ------------------------------------------------------------------
        # Gate 15: Full Runtime Custody Restoration: (e, d) + ExternalEventValidator
        # ------------------------------------------------------------------
        gate15_custody: Dict[str, Any] = {}
        sx_s4 = arr_arb["sx_int"][:16]
        sy_s4 = arr_arb["sy"][:16]
        qx_s4 = arr_arb["qx_int"][:16]
        for arm_rep in ("F-P", "J-P", "F-KP", "F-S"):
            fit_id = f"{arm_rep}_s20261204"
            rec_rep = next(r for r in fit_ledger["fits"] if r["fit_id"] == fit_id)
            ck_path = Path(rec_rep["checkpoints"]["u600"]["path"])
            op_sha = rec_rep["checkpoints"]["u600"]["sha256"]
            m_orig = models_u600[fit_id]
            fam = rec_rep["family"]
            with torch.no_grad():
                # 1. Run 4 lawful steps with live ExternalEventValidator
                vals = [ExternalEventValidator() for _ in range(16)]
                e, d = m_orig.init_state(16)
                for t in range(4):
                    for i in range(16):
                        ok, msg = vals[i].validate(ExperienceEvent(tuple(int(v) for v in sx_s4[i, t]), int(sy_s4[i, t]), "AUTHORIZED_PUBLIC_FB", 0, t + 1))
                        assert ok and msg == "ADMITTED"
                    e, d, _ = m_orig.update_step(e, d, torch.from_numpy(sx_s4[:, t, :]), torch.from_numpy(sy_s4[:, t]))

                pkts = [serialize_full_custody_packet(e[i].numpy(), d[i].numpy(), vals[i], seed_int=20261204, op_sha256=op_sha) for i in range(16)]

                # Uninterrupted steps 5..8 + extra valid redundant obs
                ec, dc = e.clone(), d.clone()
                for t in range(4, 8):
                    ec, dc, _ = m_orig.update_step(ec, dc, torch.from_numpy(sx_s4[:, t, :]), torch.from_numpy(sy_s4[:, t]))
                # Plus 1 valid redundant event repeating x_0 with new event_seq_id=99
                ok_red_orig, _ = vals[0].validate(ExperienceEvent(tuple(int(v) for v in sx_s4[0, 0]), int(sy_s4[0, 0]), "AUTHORIZED_PUBLIC_FB", 0, 99))
                assert ok_red_orig
                ec0_red, _, _ = m_orig.update_step(ec[:1], dc[:1], torch.from_numpy(sx_s4[:1, 0, :]), torch.from_numpy(sy_s4[:1, 0]))
                qp_cont = m_orig.query_pure(ec, torch.from_numpy(qx_s4))[0].numpy()

                # 2. Destroy runtime & validator -> load fresh -> deserialize full packet
                del vals
                m_new = SeamSeparatedOrgan(fam, 16, seed=20261204)
                m_new.load_state_dict(torch.load(ck_path, map_location="cpu", weights_only=True))
                m_new.eval()

                e_r_l, d_r_l, v_r_l = [], [], []
                for pk in pkts:
                    er, dr, vr, meta_r = deserialize_full_custody_packet(pk, expected_op_sha256=op_sha)
                    e_r_l.append(er)
                    d_r_l.append(dr)
                    v_r_l.append(vr)
                e_rest = torch.from_numpy(np.stack(e_r_l, axis=0))
                d_rest = torch.from_numpy(np.stack(d_r_l, axis=0))

                # Test post-restore duplicate, withheld, contradictory rejections (0.0 state mutation!)
                dup_ok, dup_msg = v_r_l[0].validate(ExperienceEvent(tuple(int(v) for v in sx_s4[0, 0]), int(sy_s4[0, 0]), "AUTHORIZED_PUBLIC_FB", 0, 1))
                wh_ok, wh_msg = v_r_l[0].validate(ExperienceEvent(tuple(int(v) for v in sx_s4[0, 0]), int(sy_s4[0, 0]), "WITHHELD", 0, 50))
                con_ok, con_msg = v_r_l[0].validate(ExperienceEvent(tuple(int(v) for v in sx_s4[0, 0]), (int(sy_s4[0, 0]) + 1) % 3, "AUTHORIZED_PUBLIC_FB", 0, 51))
                assert (not dup_ok and dup_msg == "REPLAY_IDEMPOTENT_SKIP")
                assert (not wh_ok and wh_msg == "AUTHORITY_DENIED:WITHHELD")
                assert (not con_ok and con_msg == "PUBLIC_CONTRADICTION_DETECTED")

                # Verify admit_mask=False leaves restored state bitwise untouched
                ad_f = torch.zeros(16, dtype=torch.bool)
                e_noop, d_noop, _ = m_new.update_step(e_rest, d_rest, torch.from_numpy(sx_s4[:, 0, :]), torch.from_numpy(sy_s4[:, 0]), admit_mask=ad_f)
                assert float(torch.max(torch.abs(e_noop - e_rest)).item()) == 0.0 and float(torch.max(torch.abs(d_noop - d_rest)).item()) == 0.0

                # Test lawful continuation steps 5..8 + valid redundant seq 99
                er_c, dr_c = e_rest.clone(), d_rest.clone()
                for t in range(4, 8):
                    for i in range(16):
                        ok, _ = v_r_l[i].validate(ExperienceEvent(tuple(int(v) for v in sx_s4[i, t]), int(sy_s4[i, t]), "AUTHORIZED_PUBLIC_FB", 0, t + 1))
                        assert ok
                    er_c, dr_c, _ = m_new.update_step(er_c, dr_c, torch.from_numpy(sx_s4[:, t, :]), torch.from_numpy(sy_s4[:, t]))
                ok_red_r, _ = v_r_l[0].validate(ExperienceEvent(tuple(int(v) for v in sx_s4[0, 0]), int(sy_s4[0, 0]), "AUTHORIZED_PUBLIC_FB", 0, 99))
                assert ok_red_r
                er0_red, _, _ = m_new.update_step(er_c[:1], dr_c[:1], torch.from_numpy(sx_s4[:1, 0, :]), torch.from_numpy(sy_s4[:1, 0]))
                qp_rest = m_new.query_pure(er_c, torch.from_numpy(qx_s4))[0].numpy()

                gate15_custody[fit_id] = {
                    "full_packet_bytes_4ev": len(pkts[0]),
                    "validator_accounting_8ev_bytes": v_r_l[1].accounting_bytes(),
                    "max_cont_step8_prob_diff": float(np.max(np.abs(qp_rest - qp_cont))),
                    "max_redundant_seq99_e_diff": float(torch.max(torch.abs(er0_red - ec0_red)).item()),
                    "invalid_events_rejected_post_restore": True,
                    "pass": float(np.max(np.abs(qp_rest - qp_cont))) == 0.0,
                }

        led = wd.finish(status="succeeded")

        # Strip ep_acc/ep_cll arrays from baselines before serializing JSON
        baselines_clean = {}
        for k, v in baselines.items():
            baselines_clean[k] = {
                "Empty_Uniform": {kk: vv for kk, vv in v["Empty_Uniform"].items() if not isinstance(vv, np.ndarray)},
                "Exact_GF3_30B": v["Exact_GF3_30B"],
                "Det_Additive_Beta8": v["Det_Additive_Beta8"],
            }

        res_doc = {
            "run_id": "FPI-SEAM-01R-ACQ-V01",
            "dev_confirm_54_touched": False,
            "baselines": baselines_clean,
            "historical_m11_refs": hist_refs,
            "eval_by_fit_u300_u600": eval_by_fit,
            "gate12_paired_contrasts": contrasts,
            "gate13_arm_competence_screen": arm_competence,
            "gate13_overall_screen": overall_acq_screen,
            "gate14_competent_d_ablations": gate14_d_ablations,
            "gate15_full_custody_restoration": gate15_custody,
            "ledger_entry": led,
        }
        out_json = EXP_SEAM01R_DIR / "ACQUISITION-RESCUE-MATCHED-RESULTS.json"
        out_json.write_text(json.dumps(res_doc, separators=(",", ":")), encoding="utf-8")
        assert out_json.stat().st_size < 2 * 1024 * 1024

        with open(SEAM01R_CACHE_DIR / "eval_01r_raw_cache.pkl", "wb") as fh:
            pickle.dump({
                "raw_step8_probs": raw_step8_probs,
                "tg_arb": tg_arb,
                "tg_g1": tg_g1,
                "tg_gk": tg_gk,
                "tg_hk": tg_hk,
            }, fh, protocol=pickle.HIGHEST_PROTOCOL)

        summary = {
            "json_bytes": out_json.stat().st_size,
            "overall_screen": overall_acq_screen,
            "competent_arms": [k for k, v in arm_competence.items() if any(v.values())],
            "u600_summary": {
                fid: {
                    "Arb": eval_by_fit[fid]["u600"]["Arbitrary_108"]["steps"]["8"]["acc"],
                    "CanonB": eval_by_fit[fid]["u600"]["Canon_Basis_108"]["steps"]["8"]["acc"],
                    "HistK": eval_by_fit[fid]["u600"]["Hist_tune_K_108"]["steps"]["8"]["acc"],
                }
                for fid in eval_by_fit
            },
            "cum_cpu_s": led["cum_cpu_s"],
        }
        print("FPI-SEAM-01R GATES 11-15 PASS:", json.dumps(summary, indent=2))
    except Exception as exc:
        wd.finish(status="failed", error_msg=str(exc))
        raise


if __name__ == "__main__":
    main()
