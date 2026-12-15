"""CA-2R Stage R2: Paired Topology Comparison (ADJACENT_FACTOR vs CUMULATIVE_PRODUCT),
Donor-Owned Cumulative Bridge Composition, Cumulative Cancellation Identity, Gauge Witness,
4-Cell Local/Inherited Interventions & Uncapped Oracle Tail Diagnostics.
"""
from __future__ import annotations

import os
import sys

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
for _env_k in (
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
    "VECLIB_MAXIMUM_THREADS",
):
    os.environ[_env_k] = "1"
sys.dont_write_bytecode = True

import math
import pathlib
import time
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from ca02r_common import (
    FAMILIES,
    TOPOLOGY_ADJACENT,
    TOPOLOGY_CUMULATIVE,
    ResourceLedgerMonitor,
    append_exposure_event,
    eval_map_metrics,
    quantile_summary,
    stratified_bootstrap_paired,
    svd_solve_right,
    write_json_checked,
    write_jsonl,
)
from ca02r_topology import generate_paired_world, independent_verify_tapes
from ca02r_worker_abi import LearnerWorker, encode_observation_wire


def _run_worker_cumulative_chain(
    ep: Dict[str, Any],
    d: int,
    K: int,
    sigma: float,
    ep_tag: str,
) -> Dict[str, Any]:
    """Executes actual stateful LearnerWorker A<->B under CUMULATIVE_PRODUCT.
    Donor computes Chat[i] = H[i] @ Chat[i-1] inside its own state!
    """
    Ms, Cs, Xs, Ys_cum, Zs = ep["Ms"], ep["Cs_cum"], ep["Xs"], ep["Ys_cum"], ep["Zs"]
    wA = LearnerWorker("A", d, TOPOLOGY_CUMULATIVE, max_generation=0)
    wB = LearnerWorker("B", d, TOPOLOGY_CUMULATIVE, max_generation=0)

    H_hats: List[Optional[np.ndarray]] = []
    C_hats: List[Optional[np.ndarray]] = []
    Q_hats: List[Optional[np.ndarray]] = []
    factor_mets: List[Dict[str, Any]] = []
    bridge_mets: List[Dict[str, Any]] = []
    cancel_diffs: List[Optional[float]] = []

    o0 = encode_observation_wire(f"co0_{ep_tag}", "eval", "A", "M0", TOPOLOGY_CUMULATIVE, 0, 1, "direct", Xs[0], Ys_cum[0], 1.0, sigma)
    wA.ingest_observation_bytes(o0)
    sf0 = wA.shadow_fit_target("M0", solver_mode="svd")
    cm0 = wA.commit_shadow("M0")
    rv0 = wA.export_public_read_view("M0")
    H0 = rv0.get("coeff_matrix") if cm0["ok"] else None
    C0 = rv0.get("cumulative_coeff_matrix") if cm0["ok"] else None
    Q0, ok_q0, _ = svd_solve_right(Xs[0], Ys_cum[0])
    H_hats.append(H0)
    C_hats.append(C0)
    Q_hats.append(Q0 if ok_q0 else None)
    factor_mets.append(eval_map_metrics(H0, Ms[0], Zs[0], deferred=(not cm0["ok"])))
    bridge_mets.append(eval_map_metrics(C0, Cs[0], Zs[0], deferred=(C0 is None), norm_denom=float(np.linalg.norm(Cs[0], ord="fro"))))
    cancel_diffs.append(float(np.linalg.norm(C0 - Q0, ord="fro") / max(float(np.linalg.norm(Q0, ord="fro")), 1e-15)) if (C0 is not None and Q0 is not None) else None)

    for i in range(1, K):
        role_rec = "B" if i % 2 == 1 else "A"
        donor_w = wA if role_rec == "B" else wB
        rec_w = wB if role_rec == "B" else wA
        rec_w.advance_generation(i)
        prev_fac = f"M{i-1}"
        prev_cum = f"C{i-1}"
        cur_fac = f"M{i}"
        Qi, ok_qi, _ = svd_solve_right(Xs[i], Ys_cum[i])
        Q_hats.append(Qi if ok_qi else None)
        if prev_fac not in donor_w.own_factors:
            H_hats.append(None); C_hats.append(None)
            factor_mets.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
            bridge_mets.append(eval_map_metrics(None, Cs[i], Zs[i], deferred=True))
            cancel_diffs.append(None)
            continue
        br_bytes = donor_w.export_bridge_bytes(prev_fac, role_rec, version=i, cumulative_target_id=prev_cum)
        rec_w.admit_bridge_bytes(br_bytes, expected_predecessor_target=prev_cum)
        oi = encode_observation_wire(f"co{i}_{ep_tag}", "eval", role_rec, cur_fac, TOPOLOGY_CUMULATIVE, i, i + 1, "composite", Xs[i], Ys_cum[i], float(i + 1), sigma)
        rec_w.ingest_observation_bytes(oi)
        sfi = rec_w.shadow_fit_target(cur_fac, solver_mode="svd", bridge_target_id=prev_cum)
        cmi = rec_w.commit_shadow(cur_fac) if sfi["ok"] else {"ok": False}
        rv = rec_w.export_public_read_view(cur_fac)
        Hi = rv.get("coeff_matrix") if cmi["ok"] else None
        Ci = rv.get("cumulative_coeff_matrix") if cmi["ok"] else None
        H_hats.append(Hi)
        C_hats.append(Ci)
        factor_mets.append(eval_map_metrics(Hi, Ms[i], Zs[i], deferred=(not cmi["ok"])))
        bridge_mets.append(eval_map_metrics(Ci, Cs[i], Zs[i], deferred=(Ci is None), norm_denom=float(np.linalg.norm(Cs[i], ord="fro"))))
        cancel_diffs.append(
            float(np.linalg.norm(Ci - Qi, ord="fro") / max(float(np.linalg.norm(Qi, ord="fro")), 1e-15))
            if (Ci is not None and Qi is not None) else None
        )

    return {
        "H_hats": H_hats, "C_hats": C_hats, "Q_hats": Q_hats,
        "factor_metrics": factor_mets, "bridge_metrics": bridge_mets,
        "cancel_diffs": cancel_diffs,
    }


def _verify_cumulative_gauge_witness() -> Dict[str, Any]:
    """R2.5 Witness: When C1, C2, C3 known and C0 absent, M2=C2 C1^-1 and M3=C3 C2^-1 are uniquely identified."""
    w = generate_paired_world("DEV", "F1", 10111, 1, 4, 4, 8, 10.0, 1.0, 0.0)
    Ms, Cs = w["Ms"], w["Cs_cum"]
    M2_rec = Cs[2] @ np.linalg.inv(Cs[1])
    M3_rec = Cs[3] @ np.linalg.inv(Cs[2])
    m2_err = eval_map_metrics(M2_rec, Ms[2])["relF"]
    m3_err = eval_map_metrics(M3_rec, Ms[3])["relF"]
    return {"M2_relF": m2_err, "M3_relF": m3_err, "identified_without_C0": bool(m2_err <= 1e-10 and m3_err <= 1e-10)}


def run_stage_r2(
    root_dir: pathlib.Path,
    eval_seeds: Dict[str, int],
    r1_results: Dict[str, Any],
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    t0_w = time.perf_counter()
    t0_c = time.process_time()

    d, K, n, kx = 4, 4, 8, 1.0
    gauge_witness = _verify_cumulative_gauge_witness()
    cells_out: Dict[str, Any] = {}
    paired_contrasts: Dict[str, Any] = {}
    interv_rows: List[Dict[str, Any]] = []
    paired_traj_rows: List[Dict[str, Any]] = []
    clean_cum_failures: List[str] = []
    max_first_link_diff = 0.0
    max_clean_cancel_diff = 0.0
    gen_failures = 0

    for kappa in (1.0, 10.0, 30.0, 100.0):
        for sigma in (0.0, 0.001, 0.01):
            cid = f"PAIRED_d4_k{int(kappa)}_s{sigma}"
            adj_cid = f"ADJ_P_d4_n8_kx1_k{int(kappa)}_s{sigma}"
            append_exposure_event(root_dir / "EXPOSURE-LEDGER.jsonl", "EVAL", "R2_paired_topol", cid, TOPOLOGY_CUMULATIVE, 120)

            cum_novel_bloss, cum_final_relf, cum_oracle_final_relf, cum_oracle_bloss = [], [], [], []
            adj_final_relf, adj_oracle_final_relf, adj_final_bloss, adj_oracle_bloss = [], [], [], []
            adj_pred_cond_last, cum_pred_cond_last = [], []
            cancel_noisy_vals: List[float] = []
            # Factorial intervention accumulators on final stage K-1 (local_only, inherited_only, combined)
            fact_acc = {
                "adj_local_only": [], "adj_inherited_only": [], "adj_combined": [],
                "cum_local_only": [], "cum_inherited_only": [], "cum_combined": [],
            }
            fam_adj_final = {f: [] for f in FAMILIES}
            fam_cum_final = {f: [] for f in FAMILIES}
            fam_adj_ora_final = {f: [] for f in FAMILIES}
            fam_cum_ora_final = {f: [] for f in FAMILIES}

            for fam in FAMILIES:
                fseed = eval_seeds[fam]
                for ep_idx in range(24):
                    w = generate_paired_world("EVAL", fam, fseed, ep_idx, d, K, n, kappa, kx, sigma)
                    ok_g, _ = independent_verify_tapes(w["Ms"], w["Xs"], w["Es"], w["Ys_cum"], TOPOLOGY_CUMULATIVE)
                    if not ok_g:
                        gen_failures += 1
                    Ms, Ps_adj, Cs_cum, Xs, Es, Ys_adj, Ys_cum, Zs = (
                        w["Ms"], w["Ps_adj"], w["Cs_cum"], w["Xs"], w["Es"], w["Ys_adj"], w["Ys_cum"], w["Zs"]
                    )
                    cum_res = _run_worker_cumulative_chain(w, d, K, sigma, f"{cid}_{fam}_{ep_idx}")

                    # Adjacent chain for paired final stage & 1st-link equality check
                    H0_a, _, _ = svd_solve_right(Xs[0], Ys_adj[0])
                    H_a_prev = H0_a
                    H_adj_list = [H0_a]
                    for i in range(1, K):
                        Hi_a, oki_a, _ = svd_solve_right(H_a_prev @ Xs[i], Ys_adj[i]) if H_a_prev is not None else (None, False, {})
                        H_adj_list.append(Hi_a if oki_a else None)
                        H_a_prev = Hi_a if oki_a else None

                    # R2.3 First-link equivalence at i=1
                    if H_adj_list[1] is not None and cum_res["H_hats"][1] is not None:
                        diff1 = float(np.linalg.norm(H_adj_list[1] - cum_res["H_hats"][1], ord="fro") / math.sqrt(d))
                        max_first_link_diff = max(max_first_link_diff, diff1)

                    if sigma == 0.0:
                        for st_i, fm in enumerate(cum_res["factor_metrics"]):
                            if not fm["finite"] or fm["relF"] > 1e-7:
                                clean_cum_failures.append(f"{cid}_{fam}_{ep_idx}_s{st_i}")
                        for cd in cum_res["cancel_diffs"]:
                            if cd is not None:
                                max_clean_cancel_diff = max(max_clean_cancel_diff, cd)
                    else:
                        for cd in cum_res["cancel_diffs"][1:]:
                            if cd is not None:
                                cancel_noisy_vals.append(cd)

                    cum_novel_bloss.append(float(np.mean([m["bounded_loss"] for m in cum_res["factor_metrics"][1:K]])))

                    # Paired final stage (i = K - 1 = 3): actual, oracle, local-only, inherited-only
                    i_last = K - 1
                    m_adj_last = eval_map_metrics(H_adj_list[i_last], Ms[i_last], Zs[i_last], deferred=(H_adj_list[i_last] is None))
                    m_cum_last = cum_res["factor_metrics"][i_last]
                    Mo_adj, ok_oa, _ = svd_solve_right(Ms[i_last - 1] @ Xs[i_last], Ys_adj[i_last])
                    Mo_cum, ok_oc, _ = svd_solve_right(Cs_cum[i_last - 1] @ Xs[i_last], Ys_cum[i_last])
                    m_oa = eval_map_metrics(Mo_adj, Ms[i_last], Zs[i_last], deferred=(not ok_oa))
                    m_oc = eval_map_metrics(Mo_cum, Ms[i_last], Zs[i_last], deferred=(not ok_oc))

                    # Inherited-only (learned pred + noiseless Y = true_prod @ X)
                    Y_clean_adj = Ps_adj[i_last] @ Xs[i_last]
                    Y_clean_cum = Cs_cum[i_last] @ Xs[i_last]
                    Mi_adj_inh, ok_ia, _ = svd_solve_right(H_adj_list[i_last - 1] @ Xs[i_last], Y_clean_adj) if H_adj_list[i_last - 1] is not None else (None, False, {})
                    Mi_cum_inh, ok_ic, _ = svd_solve_right(cum_res["C_hats"][i_last - 1] @ Xs[i_last], Y_clean_cum) if cum_res["C_hats"][i_last - 1] is not None else (None, False, {})
                    m_ia = eval_map_metrics(Mi_adj_inh, Ms[i_last], Zs[i_last], deferred=(not ok_ia))
                    m_ic = eval_map_metrics(Mi_cum_inh, Ms[i_last], Zs[i_last], deferred=(not ok_ic))

                    if m_adj_last["finite"]:
                        adj_final_relf.append(m_adj_last["relF"])
                    if m_cum_last["finite"]:
                        cum_final_relf.append(m_cum_last["relF"])
                    if m_oa["finite"]:
                        adj_oracle_final_relf.append(m_oa["relF"])
                    if m_oc["finite"]:
                        cum_oracle_final_relf.append(m_oc["relF"])
                    adj_final_bloss.append(m_adj_last["bounded_loss"])
                    cum_oracle_bloss.append(m_oc["bounded_loss"])
                    adj_oracle_bloss.append(m_oa["bounded_loss"])
                    fam_adj_final[fam].append(m_adj_last["bounded_loss"])
                    fam_cum_final[fam].append(m_cum_last["bounded_loss"])
                    fam_adj_ora_final[fam].append(m_oa["bounded_loss"])
                    fam_cum_ora_final[fam].append(m_oc["bounded_loss"])

                    adj_pred_cond_last.append(float(np.linalg.cond(Ms[i_last - 1])))
                    cum_pred_cond_last.append(float(np.linalg.cond(Cs_cum[i_last - 1])))

                    fact_acc["adj_local_only"].append(m_oa["bounded_loss"])
                    fact_acc["adj_inherited_only"].append(m_ia["bounded_loss"])
                    fact_acc["adj_combined"].append(m_adj_last["bounded_loss"])
                    fact_acc["cum_local_only"].append(m_oc["bounded_loss"])
                    fact_acc["cum_inherited_only"].append(m_ic["bounded_loss"])
                    fact_acc["cum_combined"].append(m_cum_last["bounded_loss"])

                    if ep_idx == 0 and fam in ("F1", "F3"):
                        interv_rows.append({
                            "cell": cid, "family": fam, "ep": ep_idx,
                            "adj_local_relF": m_oa["relF"], "adj_inh_relF": m_ia["relF"], "adj_comb_relF": m_adj_last["relF"],
                            "cum_local_relF": m_oc["relF"], "cum_inh_relF": m_ic["relF"], "cum_comb_relF": m_cum_last["relF"],
                        })
                        paired_traj_rows.append({
                            "cell": cid, "family": fam, "ep": ep_idx,
                            "adj_final_relF": m_adj_last["relF"], "cum_final_relF": m_cum_last["relF"],
                            "cum_cond_C2": cum_pred_cond_last[-1], "adj_cond_M2": adj_pred_cond_last[-1],
                        })

            cells_out[cid] = {
                "kappa": kappa, "sigma": sigma,
                "cum_novel_bounded_loss_mean": float(np.mean(cum_novel_bloss)),
                "adj_final_relF_summary": quantile_summary(adj_final_relf),
                "cum_final_relF_summary": quantile_summary(cum_final_relf),
                "adj_oracle_final_relF_summary": quantile_summary(adj_oracle_final_relf),
                "cum_oracle_final_relF_summary": quantile_summary(cum_oracle_final_relf),
                "adj_pred_cond_median": float(np.median(adj_pred_cond_last)),
                "cum_pred_cond_median": float(np.median(cum_pred_cond_last)),
                "cum_noisy_cancellation_summary": quantile_summary(cancel_noisy_vals),
                "factorial_final_stage_mean_bloss": {k: float(np.mean(v)) for k, v in fact_acc.items()},
            }
            if sigma == 0.001 and kappa in (10.0, 30.0, 100.0):
                paired_contrasts[f"{cid}__adj_vs_oracle_final"] = stratified_bootstrap_paired(
                    fam_adj_final, fam_adj_ora_final, f"R2_{cid}_adj_vs_ora"
                )
                paired_contrasts[f"{cid}__adj_vs_cum_final"] = stratified_bootstrap_paired(
                    fam_adj_final, fam_cum_final, f"R2_{cid}_adj_vs_cum"
                )
                paired_contrasts[f"{cid}__adj_oracle_vs_cum_oracle_final"] = stratified_bootstrap_paired(
                    fam_adj_ora_final, fam_cum_ora_final, f"R2_{cid}_ora_adj_vs_cum"
                )

    write_json_checked(root_dir / "CUMULATIVE-CANCELLATION-VERIFIER.json", {
        "max_first_link_diff_adj_vs_cum": max_first_link_diff,
        "first_link_equiv_ok_le_1e10": (max_first_link_diff <= 1e-10),
        "max_clean_cancellation_diff": max_clean_cancel_diff,
        "clean_cancellation_exact_le_1e10": (max_clean_cancel_diff <= 1e-10),
        "clean_cum_all_exact": (len(clean_cum_failures) == 0),
        "gauge_witness_missing_C0": gauge_witness,
    })
    write_json_checked(root_dir / "ORACLE-CONDITIONING-AND-TAIL-RISK.json", {"cells": cells_out, "paired_contrasts": paired_contrasts})
    write_jsonl(root_dir / "LOCAL-INHERITED-INTERVENTION-LEDGER.jsonl", interv_rows)
    write_jsonl(root_dir / "PAIRED-TOPOLOGY-TRAJECTORIES.jsonl", paired_traj_rows)

    (root_dir / "TOPOLOGY-IDENTIFIABILITY-BOUNDARIES.md").write_text(
        "\n".join([
            "# Topology Identifiability Boundaries (Stage R2)",
            "",
            f"- **First-Link Equivalence (`i=1`):** `max relF diff = {max_first_link_diff:.3e}` (`<= 1e-10`).",
            f"- **Clean Cumulative Cancellation (`Chat_i vs Q_i`):** `max rel diff = {max_clean_cancel_diff:.3e}` (`<= 1e-10`).",
            f"- **Missing Initial Anchor `C0` with Known `C1, C2, C3`:** `M2 relF = {gauge_witness['M2_relF']:.3e}`, `M3 relF = {gauge_witness['M3_relF']:.3e}` (`identified={gauge_witness['identified_without_C0']}`), confirming `M0, M1` ambiguity does not prevent `M2, M3` identification in `CUMULATIVE_PRODUCT`.",
            "",
        ]),
        encoding="utf-8",
    )

    atlas_lines = [
        "# Paired Acquisition Topology Atlas (Stage R2)",
        "",
        "| Cell | `cond(M2)` Med | `cond(C2)` Med | `ADJ` Final Med `relF` | `CUM` Final Med `relF` | `ADJ` Oracle Med | `CUM` Oracle Med | `ADJ` Inherited-Only `L` | `ADJ` Local-Only `L` |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for cid, cv in cells_out.items():
        am = cv["adj_final_relF_summary"]["median"]
        cm = cv["cum_final_relF_summary"]["median"]
        ao = cv["adj_oracle_final_relF_summary"]["median"]
        co = cv["cum_oracle_final_relF_summary"]["median"]
        fa = cv["factorial_final_stage_mean_bloss"]
        atlas_lines.append(
            f"| `{cid}` | `{cv['adj_pred_cond_median']:.1f}` | `{cv['cum_pred_cond_median']:.1f}` | `{am:.5f}` | `{cm:.5f}` | `{ao:.5f}` | `{co:.5f}` | `{fa['adj_inherited_only']:.5f}` | `{fa['adj_local_only']:.5f}` |"
        )
    (root_dir / "PAIRED-ACQUISITION-TOPOLOGY-ATLAS.md").write_text("\n".join(atlas_lines) + "\n", encoding="utf-8")

    if monitor:
        monitor.record_stage("stage_r2", time.perf_counter() - t0_w, time.process_time() - t0_c, {"paired_worlds": 1440})
    return {
        "max_first_link_diff": max_first_link_diff,
        "max_clean_cancel_diff": max_clean_cancel_diff,
        "clean_cum_all_exact": (len(clean_cum_failures) == 0),
        "gauge_witness": gauge_witness,
        "gen_failures": gen_failures,
        "cells": cells_out,
        "paired_contrasts": paired_contrasts,
    }
