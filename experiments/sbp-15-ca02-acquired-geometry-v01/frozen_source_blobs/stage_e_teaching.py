"""CA-2 Stage E: Teaching Competence Contingency, Matched Perturbations, Causal Forks & Indicators."""
from __future__ import annotations

import os
import sys

for _env_k in (
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
    "VECLIB_MAXIMUM_THREADS",
):
    os.environ.setdefault(_env_k, "1")
sys.dont_write_bytecode = True

import math
import pathlib
import time
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from ca02_common import (
    EVAL_FAMILY_SEEDS,
    FAMILIES,
    ResourceLedgerMonitor,
    eval_map_metrics,
    quantile_summary,
    sample_sham_unitaries,
    svd_solve_right,
    write_json_checked,
)
from ca02_worker_abi import (
    LearnerWorker,
    encode_bridge_wire,
    encode_observation_wire,
)
from stage_b_continuous import generate_chain_episode


def _auc_binary(scores: List[float], labels: List[int]) -> Optional[float]:
    pos = [s for s, y in zip(scores, labels) if y == 1]
    neg = [s for s, y in zip(scores, labels) if y == 0]
    if not pos or not neg:
        return None
    wins = 0.0
    total = float(len(pos) * len(neg))
    for sp in pos:
        for sn in neg:
            if sp > sn:
                wins += 1.0
            elif sp == sn:
                wins += 0.5
    return float(wins / total)


def run_stage_e(root_dir: pathlib.Path, monitor: Optional[ResourceLedgerMonitor] = None) -> Dict[str, Any]:
    t0_w = time.perf_counter()
    t0_c = time.process_time()

    d = 4
    K = 4
    n = 2 * d
    kx = 1.0

    # E1 & E6: Donor execution competence vs downstream full competence across all 9 noisy primary cells (4 kappa x 2 noisy sigma = 8 + include s=0.001, 0.01 -> 8 cells * 120 * 3 = 2880 links)
    cont = {"donor_exec_ok_recip_ok": 0, "donor_exec_ok_recip_fail": 0, "donor_exec_fail_recip_ok": 0, "donor_exec_fail_recip_fail": 0}
    by_dir_ab = {"A_to_B": {"ok": 0, "n": 0, "relF": []}, "B_to_A": {"ok": 0, "n": 0, "relF": []}}
    ind_smin: List[float] = []
    ind_inv_cond: List[float] = []
    ind_labels: List[int] = []

    for kappa in (1.0, 10.0, 30.0, 100.0):
        for sigma in (0.001, 0.01):
            for fam in FAMILIES:
                fseed = EVAL_FAMILY_SEEDS[fam]
                for ep_idx in range(24):
                    ep = generate_chain_episode("EVAL", fam, fseed, ep_idx, d, K, n, kappa, kx, sigma)
                    Ms, Ps, Xs, Ys, Zs = ep["Ms"], ep["Ps"], ep["Xs"], ep["Ys"], ep["Zs"]
                    H0, ok0, _ = svd_solve_right(Xs[0], Ys[0])
                    P_prev = H0 if ok0 else None
                    for i in range(1, K):
                        if P_prev is None:
                            cont["donor_exec_fail_recip_fail"] += 1
                            continue
                        donor_met = eval_map_metrics(P_prev, Ps[i - 1], Zs[i - 1])
                        donor_exec_ok = bool(donor_met["exec_qualified"])
                        A_i = P_prev @ Xs[i]
                        sv = np.linalg.svd(A_i, compute_uv=False)
                        smin_A = float(sv[-1])
                        inv_cond = float(sv[-1] / max(sv[0], 1e-15))
                        Mi_hat, oki, _ = svd_solve_right(A_i, Ys[i])
                        rec_met = eval_map_metrics(Mi_hat, Ms[i], Zs[i], deferred=(not oki))
                        rec_ok = bool(rec_met["full_competent"])
                        if donor_exec_ok and rec_ok:
                            cont["donor_exec_ok_recip_ok"] += 1
                        elif donor_exec_ok and not rec_ok:
                            cont["donor_exec_ok_recip_fail"] += 1
                        elif (not donor_exec_ok) and rec_ok:
                            cont["donor_exec_fail_recip_ok"] += 1
                        else:
                            cont["donor_exec_fail_recip_fail"] += 1

                        # Bi-directional A->B (i in {1,3}) vs B->A (i==2)
                        dir_key = "A_to_B" if (i % 2 == 1) else "B_to_A"
                        by_dir_ab[dir_key]["n"] += 1
                        if rec_ok:
                            by_dir_ab[dir_key]["ok"] += 1
                        if rec_met["finite"]:
                            by_dir_ab[dir_key]["relF"].append(rec_met["relF"])

                        ind_smin.append(smin_A)
                        ind_inv_cond.append(inv_cond)
                        ind_labels.append(1 if rec_ok else 0)
                        P_prev = (Mi_hat @ P_prev) if (oki and Mi_hat is not None) else None

    # E2: Matched eps=0.001 strong vs weak bridge perturbation at k=30, 100 (evaluator diagnostic)
    e2_matched: Dict[str, Any] = {}
    for kappa in (30.0, 100.0):
        rel_strong, rel_weak = [], []
        for fam in FAMILIES:
            fseed = EVAL_FAMILY_SEEDS[fam]
            for ep_idx in range(24):
                ep = generate_chain_episode("EVAL", fam, fseed, ep_idx, d, 2, n, kappa, kx, 0.001)
                Ms, Xs, Ys = ep["Ms"], ep["Xs"], ep["Ys"]
                U0, _, Vt0 = np.linalg.svd(Ms[0], full_matrices=False)
                H_str = Ms[0] + 0.001 * np.outer(U0[:, 0], Vt0[0, :])
                H_wk = Ms[0] + 0.001 * np.outer(U0[:, -1], Vt0[-1, :])
                M1_str, ok_s, _ = svd_solve_right(H_str @ Xs[1], Ys[1])
                M1_wk, ok_w, _ = svd_solve_right(H_wk @ Xs[1], Ys[1])
                rel_strong.append(eval_map_metrics(M1_str, Ms[1], deferred=(not ok_s))["relF"])
                rel_weak.append(eval_map_metrics(M1_wk, Ms[1], deferred=(not ok_w))["relF"])
        e2_matched[f"k{int(kappa)}"] = {
            "eps_perturbation": 0.001,
            "strong_perturbation_relF": quantile_summary(rel_strong),
            "weak_perturbation_relF": quantile_summary(rel_weak),
        }

    # E3: Actual stateful LearnerWorker causal forks on EVERY primary k in {10, 30}, sigma=0.001 chain (2*120*3 = 720 links)
    e3_summary: Dict[str, Any] = {}
    for kappa in (10.0, 30.0):
        rel_actual, rel_sham = [], []
        bloss_actual, bloss_rm, bloss_sham, bloss_withheld = [], [], [], []
        comp_actual, comp_sham = [], []
        donor_off_denied_cnt = 0
        retention_ok_cnt = 0
        total_forks = 0

        for fam in FAMILIES:
            fseed = EVAL_FAMILY_SEEDS[fam]
            for ep_idx in range(24):
                ep = generate_chain_episode("EVAL", fam, fseed, ep_idx, d, K, n, kappa, kx, 0.001)
                Ms, Ps, Xs, Ys, Zs = ep["Ms"], ep["Ps"], ep["Xs"], ep["Ys"], ep["Zs"]

                wA = LearnerWorker("A", d=d, max_generation=0)
                wB = LearnerWorker("B", d=d, max_generation=0)
                obs0 = encode_observation_wire(f"e0_{ep_idx}", "eval", "A", "M0", 0, 1, "direct", Xs[0], Ys[0], 1.0, 0.001)
                wA.ingest_observation_bytes(obs0)
                wA.fit_target("M0", solver_mode="svd")
                H0 = wA.export_public_read_view("M0")["coeff_matrix"]
                P_prev_hat = H0

                for i in range(1, K):
                    total_forks += 1
                    role_tgt = "B" if (i % 2 == 1) else "A"
                    donor_role = "A" if role_tgt == "B" else "B"
                    w_tgt = wB if role_tgt == "B" else wA
                    w_tgt.advance_generation(i)
                    target_id = f"M{i}"
                    bridge_id_key = f"P{i-1}"

                    obs_i = encode_observation_wire(f"e{i}_{ep_idx}", "eval", role_tgt, target_id, i, i + 1, "composite", Xs[i], Ys[i], float(i + 1), 0.001)
                    br_actual = encode_bridge_wire(f"br_act_{i}_{ep_idx}", donor_role, f"worker_{donor_role}", bridge_id_key, i, i, [f"e{i-1}"], P_prev_hat, {}, {})

                    # Fork 1: remove_bridge
                    w_rm = LearnerWorker(role_tgt, d=d, max_generation=i)
                    w_rm.ingest_observation_bytes(obs_i)
                    w_rm.admit_bridge_bytes(br_actual)
                    w_rm.remove_bridge(bridge_id_key)
                    res_rm = w_rm.fit_target(target_id, solver_mode="svd", bridge_target_id=bridge_id_key)
                    bloss_rm.append(1.0 if not res_rm["ok"] else 0.0)

                    # Fork 2: sham_bridge
                    sv_p = np.linalg.svd(P_prev_hat, compute_uv=False)
                    Us, Vs = sample_sham_unitaries("EVAL", fam, fseed, ep_idx, i, d)
                    H_sham = (Us * sv_p[None, :]) @ Vs.T
                    br_sham = encode_bridge_wire(f"br_sh_{i}_{ep_idx}", donor_role, f"worker_{donor_role}", bridge_id_key, i, i, [], H_sham, {}, {})
                    w_sh = LearnerWorker(role_tgt, d=d, max_generation=i)
                    w_sh.ingest_observation_bytes(obs_i)
                    w_sh.admit_bridge_bytes(br_sham)
                    res_sh = w_sh.fit_target(target_id, solver_mode="svd", bridge_target_id=bridge_id_key)
                    M_sh = w_sh.export_public_read_view(target_id).get("coeff_matrix") if res_sh["ok"] else None
                    met_sh = eval_map_metrics(M_sh, Ms[i], Zs[i], deferred=(not res_sh["ok"]))
                    bloss_sham.append(met_sh["bounded_loss"])
                    comp_sham.append(1.0 if met_sh["full_competent"] else 0.0)
                    if met_sh["finite"]:
                        rel_sham.append(met_sh["relF"])

                    # Fork 3: withheld_support after actual bridge admission
                    w_wh = LearnerWorker(role_tgt, d=d, max_generation=i)
                    w_wh.admit_bridge_bytes(br_actual)
                    res_wh = w_wh.fit_target(target_id, solver_mode="svd", bridge_target_id=bridge_id_key)
                    bloss_withheld.append(1.0 if (not res_wh["ok"] and res_wh["code"] == "NO_ADMITTED_SUPPORT") else 0.0)

                    # Fork 4 (first link sample or every link): donor_off denial check + retention on main worker
                    w_off = LearnerWorker(role_tgt, d=d, max_generation=i)
                    w_off.own_commits = dict(w_tgt.own_commits)
                    w_off.prior_probes = dict(w_tgt.prior_probes)
                    w_off.set_donor_channel(False, False)
                    off_res = w_off.admit_bridge_bytes(br_actual)
                    if off_res["code"] == "ACCESS_DENIED_DONOR_OFF":
                        donor_off_denied_cnt += 1

                    # Actual execution commit on real chain worker
                    w_tgt.ingest_observation_bytes(obs_i)
                    w_tgt.admit_bridge_bytes(br_actual)
                    res_act = w_tgt.fit_target(target_id, solver_mode="svd", bridge_target_id=bridge_id_key)
                    if res_act["ok"] and res_act["retention"]["ok"]:
                        retention_ok_cnt += 1
                    M_act = w_tgt.export_public_read_view(target_id).get("coeff_matrix") if res_act["ok"] else None
                    met_act = eval_map_metrics(M_act, Ms[i], Zs[i], deferred=(not res_act["ok"]))
                    bloss_actual.append(met_act["bounded_loss"])
                    comp_actual.append(1.0 if met_act["full_competent"] else 0.0)
                    if met_act["finite"]:
                        rel_actual.append(met_act["relF"])
                    P_prev_hat = (M_act @ P_prev_hat) if (res_act["ok"] and M_act is not None) else P_prev_hat

        e3_summary[f"k{int(kappa)}_s0.001"] = {
            "total_fork_transitions": total_forks,
            "actual_bridge_relF": quantile_summary(rel_actual),
            "actual_bridge_full_comp_frac": float(np.mean(comp_actual)),
            "actual_bridge_bounded_loss_mean": float(np.mean(bloss_actual)),
            "sham_bridge_relF": quantile_summary(rel_sham),
            "sham_bridge_full_comp_frac": float(np.mean(comp_sham)),
            "sham_bridge_bounded_loss_mean": float(np.mean(bloss_sham)),
            "remove_bridge_all_rejected": bool(all(x == 1.0 for x in bloss_rm)),
            "withheld_support_all_rejected": bool(all(x == 1.0 for x in bloss_withheld)),
            "donor_off_all_denied": bool(donor_off_denied_cnt == total_forks),
            "retention_all_ok": bool(retention_ok_cnt == total_forks),
        }

    e_out = {
        "stage": "E",
        "E1_contingency_all_primary_noisy": cont,
        "E2_matched_eps0.001_perturbations": e2_matched,
        "E3_causal_stateful_forks": e3_summary,
        "E5_bidirectional_enabling": {
            k: {
                "n": v["n"],
                "full_comp_frac": float(v["ok"]) / float(max(v["n"], 1)),
                "relF_summary": quantile_summary(v["relF"]),
            }
            for k, v in by_dir_ab.items()
        },
        "E6_public_indicator_aucs": {
            "smin_Hprev_X_auc": _auc_binary(ind_smin, ind_labels),
            "inv_cond_Hprev_X_auc": _auc_binary(ind_inv_cond, ind_labels),
            "n_samples": len(ind_labels),
            "positive_rate": float(np.mean(ind_labels)),
        },
    }
    write_json_checked(root_dir / "CAUSAL-ENABLING-FORK-RECEIPTS.json", e_out)

    (root_dir / "TEACHING-COMPETENCE-RESULTS.md").write_text(
        "\n".join([
            "# Teaching Competence & Causal Enabling Results (Stage E)",
            "",
            "## E1 · Donor Execution Competence vs Downstream Full Competence (2,880 noisy links)",
            "",
            f"- Donor exec OK & Recip OK: `{cont['donor_exec_ok_recip_ok']}`",
            f"- Donor exec OK & Recip FAIL: `{cont['donor_exec_ok_recip_fail']}` (demonstrates execution competence does NOT guarantee teaching competence!)",
            f"- Donor exec FAIL & Recip OK: `{cont['donor_exec_fail_recip_ok']}`",
            f"- Donor exec FAIL & Recip FAIL: `{cont['donor_exec_fail_recip_fail']}`",
            "",
            "## E2 · Matched Perturbation Orientation (`eps = 0.001`)",
            "",
            f"- `kappa=30`: Strong-dir med `relF = {e2_matched['k30']['strong_perturbation_relF']['median']:.5f}` vs Weak-dir med `relF = {e2_matched['k30']['weak_perturbation_relF']['median']:.5f}`.",
            f"- `kappa=100`: Strong-dir med `relF = {e2_matched['k100']['strong_perturbation_relF']['median']:.5f}` vs Weak-dir med `relF = {e2_matched['k100']['weak_perturbation_relF']['median']:.5f}`.",
            "",
            "## E3 · Stateful Causal Forks (`2 x 360 = 720` transitions through `LearnerWorker`)",
            "",
            *[
                f"- `{ck}`: actual comp `{100*cv['actual_bridge_full_comp_frac']:.1f}%` (med `relF={cv['actual_bridge_relF']['median']:.5f}`) vs sham comp `{100*cv['sham_bridge_full_comp_frac']:.1f}%`; `remove_rejected={cv['remove_bridge_all_rejected']}`, `withheld_rejected={cv['withheld_support_all_rejected']}`, `donor_off_denied={cv['donor_off_all_denied']}`, `retention_ok={cv['retention_all_ok']}`."
                for ck, cv in e3_summary.items()
            ],
            "",
            "## E5 & E6 · Bi-Directional Enabling & Public Indicator Discrimination",
            "",
            f"- `A->B` full competence: `{100*e_out['E5_bidirectional_enabling']['A_to_B']['full_comp_frac']:.1f}%`; `B->A`: `{100*e_out['E5_bidirectional_enabling']['B_to_A']['full_comp_frac']:.1f}%`.",
            f"- Public `smin(H_prev X)` AUC: `{e_out['E6_public_indicator_aucs']['smin_Hprev_X_auc']:.4f}`, `inv_cond(H_prev X)` AUC: `{e_out['E6_public_indicator_aucs']['inv_cond_Hprev_X_auc']:.4f}`.",
            "",
        ]),
        encoding="utf-8",
    )

    wall_s = time.perf_counter() - t0_w
    cpu_s = time.process_time() - t0_c
    if monitor is not None:
        monitor.record_stage("stage_e", wall_s, cpu_s, {"fork_transitions": 720})
    return e_out
