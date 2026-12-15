"""CA-2R Attempt a002: Expanded DEV-Only Preflight, Inherited-DEV Freeze & Monotone-Exposure EVAL Runner."""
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

import argparse
import difflib
import json
import math
import pathlib
import shutil
import tempfile
import time
from typing import Any, Dict, List

import numpy as np

ROOT_DIR = pathlib.Path(__file__).resolve().parent.parent
SRC_DIR = pathlib.Path(__file__).resolve().parent
A001_ROOT = ROOT_DIR.parent / "sbp-15-ca02-acquired-geometry-v02"
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from ca02r_adjacent import (
    _run_worker_adjacent_chain,
    solve_r9_adjacent_joint_eiv,
    run_stage_r1,
    verify_r9_finite_diff_jacobian,
)
from ca02r_closeout import run_stage_r5
from ca02r_common import (
    ATTEMPT_ID,
    CAMPAIGN_ID,
    DEV_SEEDS,
    EVAL_FAMILY_SEEDS,
    FAMILIES,
    PARENT_CA2R_A001_RUN_KEY,
    PARENT_CA2_V01_RUN_KEY,
    RCOND_FIXED,
    TOPOLOGY_ADJACENT,
    TOPOLOGY_CUMULATIVE,
    ResourceLedgerMonitor,
    eval_map_metrics,
    make_pcg64,
    norm_project_sqrt_d,
    ridge_solve_right,
    sample_audit_slot_noise,
    sample_noise_prefix,
    sample_sham_unitaries,
    sha256_file,
    svd_solve_right,
    tsvd_solve_right,
    write_json_checked,
    write_jsonl,
)
from ca02r_integration import _run_ipc_policy_chain, run_stage_r4
from ca02r_paired_topol import (
    _run_worker_cumulative_chain,
    _verify_cumulative_gauge_witness,
    run_stage_r2,
)
from ca02r_teach_uncert import (
    _deterministic_bound_suite,
    _run_u0_u1_resampling,
    compute_adj_certificate,
    run_stage_r3,
)
from ca02r_topology import generate_paired_world, independent_verify_tapes, run_stage_r0_preflight
from ca02r_worker_abi import IpcWorkerSession, LearnerWorker, encode_bridge_wire, encode_observation_wire


def _has_a002_eval_exposure() -> bool:
    exp_p = ROOT_DIR / "EXPOSURE-LEDGER.jsonl"
    if not exp_p.exists():
        return False
    for line in exp_p.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        rec = json.loads(line)
        if rec.get("attempt") == "a002" and rec.get("split") == "EVAL":
            return True
    return False


def run_dev_preflight_expanded() -> Dict[str, Any]:
    """Option 2 Section 5: Expanded DEV-only runtime verification across EVERY comparator, topology, policy & closeout."""
    t0 = time.perf_counter()
    assert not _has_a002_eval_exposure(), "a002 EVAL exposure detected during preflight!"
    branches: Dict[str, Any] = {}

    # 1. Norm projection at d=4, d=8 + zero & near-zero matrix checks
    w4 = generate_paired_world("DEV", "F1", DEV_SEEDS[0], 0, 4, 4, 8, 10.0, 1.0, 0.001)
    w8 = generate_paired_world("DEV", "F2", DEV_SEEDS[1], 1, 8, 4, 16, 30.0, 10.0, 0.001)
    p4 = norm_project_sqrt_d(w4["Ms"][0])
    p8 = norm_project_sqrt_d(w8["Ms"][0])
    p_zero = norm_project_sqrt_d(np.zeros((4, 4)))
    p_near = norm_project_sqrt_d(np.full((4, 4), 1e-18))
    p_nan = norm_project_sqrt_d(np.array([[float("nan"), 0.0], [0.0, 1.0]]))
    branches["R10_norm_proj_d4_d8_edge"] = {
        "d4_frob": float(np.linalg.norm(p4, ord="fro")) if p4 is not None else None,
        "d8_frob": float(np.linalg.norm(p8, ord="fro")) if p8 is not None else None,
        "zero_returns_none": (p_zero is None),
        "near_zero_returns_none": (p_near is None),
        "nonfinite_returns_none": (p_nan is None),
        "pass": bool(p4 is not None and abs(np.linalg.norm(p4, "fro") - 2.0) < 1e-12 and p8 is not None and abs(np.linalg.norm(p8, "fro") - math.sqrt(8.0)) < 1e-12 and p_zero is None and p_near is None and p_nan is None),
    }

    # 2. All R1 comparators + stress regimes (d=4, n=4/8/16, kx=1/10, d=8, rank-3 singular) on DEV
    r1_arm_checks: Dict[str, bool] = {}
    for label, d_v, n_v, kx_v, k_v, sig_v, sing in [
        ("p_k1_s0", 4, 8, 1.0, 1.0, 0.0, None),
        ("p_k30_s001", 4, 8, 1.0, 30.0, 0.001, None),
        ("s_n4_k30", 4, 4, 1.0, 30.0, 0.001, None),
        ("s_n16_k30", 4, 16, 1.0, 30.0, 0.001, None),
        ("s_kx10_k30", 4, 8, 10.0, 30.0, 0.001, None),
        ("s_d8_k30_kx10", 8, 16, 10.0, 30.0, 0.001, None),
        ("s_sing_rank3", 4, 8, 1.0, 10.0, 0.0, 3),
    ]:
        ep = generate_paired_world("DEV", "F3", DEV_SEEDS[2], 2, d_v, 4, n_v, k_v, kx_v, sig_v, singular_rank_m0=sing)
        rw = _run_worker_adjacent_chain(ep, d_v, 4, sig_v, f"pf_{label}")
        if sing is None:
            # Verify R5, R6, R7, R8, R9, R10 execution on DEV
            M0 = rw["M_hats"][0]
            assert M0 is not None
            _, ok_r, _ = ridge_solve_right(M0 @ ep["Xs"][1], ep["Ys_adj"][1], 0.0)
            _, rk_t, _, _ = tsvd_solve_right(M0 @ ep["Xs"][1], ep["Ys_adj"][1], 1e-12)
            sv_p = np.linalg.svd(M0, compute_uv=False); Us, Vs = sample_sham_unitaries("DEV", "F3", DEV_SEEDS[2], 2, 1, d_v)
            _, ok_sh, _ = svd_solve_right(((Us * sv_p[None, :]) @ Vs.T) @ ep["Xs"][1], ep["Ys_adj"][1])
            _, ok_ora, _ = svd_solve_right(ep["Ms"][0] @ ep["Xs"][1], ep["Ys_adj"][1])
            r9_sol, _ = solve_r9_adjacent_joint_eiv(ep["Xs"][:2], ep["Ys_adj"][:2], rw["M_hats"][:2], sig_v)
            m_r10 = eval_map_metrics(norm_project_sqrt_d(rw["M_hats"][1]), ep["Ms"][1])
            r1_arm_checks[label] = bool(rw["retention_ok"] and ok_r and rk_t == d_v and ok_sh and ok_ora and np.all(np.isfinite(r9_sol[1])) and m_r10["finite"])
        else:
            wA_p = LearnerWorker("A", 4, TOPOLOGY_ADJACENT, 0)
            wB_p = LearnerWorker("B", 4, TOPOLOGY_ADJACENT, 1)
            wA_p.ingest_observation_bytes(encode_observation_wire("pf_s0", "dev", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", ep["Xs"][0], ep["Ys_adj"][0], 1.0, 0.0))
            wA_p.shadow_fit_target("M0", solver_mode="svd")
            cm_0 = wA_p.commit_shadow("M0")
            H0_p = wA_p.export_public_read_view("M0")["coeff_matrix"]
            _, _, Vt_h0 = np.linalg.svd(H0_p)
            null_h0_ok = float(np.linalg.norm(H0_p @ Vt_h0[-1])) <= 1e-10
            br0 = wA_p.export_bridge_bytes("M0", "B", 1)
            adm0 = wB_p.admit_bridge_bytes(br0, expected_predecessor_target="M0")
            wB_p.ingest_observation_bytes(encode_observation_wire("pf_s1", "dev", "B", "M1", TOPOLOGY_ADJACENT, 1, 2, "composite", ep["Xs"][1], ep["Ys_adj"][1], 2.0, 0.0))
            wB_p.shadow_fit_target("M1", solver_mode="tsvd", bridge_target_id="M0", extra_param=1e-6, materialize_partial=True)
            cm_p = wB_p.commit_shadow("M1", allow_partial=True)
            pc = wB_p.partial_commits["M1"]
            P_sup = pc["projector"]
            U_r = pc["U_kept"]
            mix_sup = (U_r[:, 0] + 0.5 * U_r[:, 1] - 0.3 * U_r[:, 2]); mix_sup = mix_sup / np.linalg.norm(mix_sup)
            sup_ok = all(wB_p.execute_partial_query("M1", qv)["ok"] for qv in (U_r[:, 0], U_r[:, 1], U_r[:, 2], mix_sup, np.zeros(4)))
            U_ln, _, _ = np.linalg.svd(np.eye(4) - P_sup)
            mix_out = (U_r[:, 0] + 0.25 * U_ln[:, 0]); mix_out = mix_out / np.linalg.norm(mix_out)
            q_out1 = wB_p.execute_partial_query("M1", U_ln[:, 0])
            q_out2 = wB_p.execute_partial_query("M1", mix_out)
            try:
                wB_p.export_bridge_bytes("M1", "A", 2); br_blk = False
            except KeyError:
                br_blk = True
            r1_arm_checks[label] = bool(
                cm_0["ok"] and ("M0" in wA_p.own_factors) and ("M0" not in wA_p.partial_commits) and null_h0_ok and adm0["accepted"]
                and cm_p["ok"] and pc["kept_rank"] == 3 and ("M1" not in wB_p.own_factors)
                and float(np.linalg.norm(P_sup - P_sup.T)) <= 1e-10 and float(np.linalg.norm(P_sup @ P_sup - P_sup)) <= 1e-10
                and sup_ok and (q_out1["code"] == "UNSUPPORTED_SUBSPACE_DIRECTION") and (q_out2["code"] == "UNSUPPORTED_SUBSPACE_DIRECTION")
                and br_blk and wA_p.verify_retention()["ok"]
            )
    branches["R1_all_regimes_and_arms"] = {"checks": r1_arm_checks, "pass": all(r1_arm_checks.values())}

    # 3. R2 paired ADJACENT vs CUMULATIVE + first-link + cancellation + gauge witness
    ep_r2 = generate_paired_world("DEV", "F4", DEV_SEEDS[0], 3, 4, 4, 8, 30.0, 1.0, 0.0)
    rc_dev = _run_worker_cumulative_chain(ep_r2, 4, 4, 0.0, "pf_r2")
    gw = _verify_cumulative_gauge_witness()
    branches["R2_paired_topologies"] = {
        "cum_clean_cancel": max(c for c in rc_dev["cancel_diffs"] if c is not None) <= 1e-10,
        "gauge_pass": gw["identified_without_C0"],
        "pass": bool(max(c for c in rc_dev["cancel_diffs"] if c is not None) <= 1e-10 and gw["identified_without_C0"]),
    }

    # 4. R3 uncertainty issuance, nonfinite U1 handling & misspecification paths
    det_r3 = _deterministic_bound_suite()
    ep_r3 = generate_paired_world("DEV", "F5", DEV_SEEDS[1], 1, 4, 4, 8, 100.0, 1.0, 0.05)  # high noise triggers nonfinite U1
    Qs = [svd_solve_right(ep_r3["Xs"][i], ep_r3["Ys_adj"][i])[0] for i in range(4)]
    Hs = [Qs[0]]
    for i in range(1, 4):
        Hs.append(svd_solve_right(Hs[-1] @ ep_r3["Xs"][i], ep_r3["Ys_adj"][i])[0] if Hs[-1] is not None else None)
    u_test = _run_u0_u1_resampling(ep_r3["Xs"], Qs, Hs, 0.05, TOPOLOGY_ADJACENT, make_pcg64("DEV", "F5", DEV_SEEDS[1], 1, "pf_u1", "x"), 32)
    # Check misspec perturbation construction
    rng_m = make_pcg64("DEV", "F1", DEV_SEEDS[0], 0, "pf_mis", "x")
    ub = rng_m.standard_normal(4); ub /= np.linalg.norm(ub)
    Y_bias = ep_r3["Ps_adj"][0] @ ep_r3["Xs"][0] + 0.01 * np.outer(ub, ub) @ ep_r3["Xs"][0]
    Q_bias, ok_b, _ = svd_solve_right(ep_r3["Xs"][0], Y_bias)
    branches["R3_uncertainty_and_misspec"] = {
        "det_pass": det_r3["pass"],
        "u1_exercised_and_returned": isinstance(u_test, dict) and u_test.get("available", False),
        "bias_branch_ok": ok_b,
        "pass": bool(det_r3["pass"] and ok_b),
    }

    # 5. R4 real IPC worker policies F0..F5 commit/defer + clones + donor-off
    ipc = IpcWorkerSession(SRC_DIR / "ca02r_worker_abi.py")
    r4_checks: Dict[str, Any] = {}
    ep_f = generate_paired_world("DEV", "F1", DEV_SEEDS[0], 0, 4, 4, 8, 30.0, 1.0, 0.001)
    for pol in ("F0_unaudited", "F1_fixed1_weak", "F2_fixed2_weak", "F3_fixed2_random", "F4_cond_thresh", "F5_governed_cert"):
        rp = _run_ipc_policy_chain(ipc, ep_f, "DEV", "F1", DEV_SEEDS[0], 0, pol, 0.001, 10.0, f"pf_{pol}")
        r4_checks[pol] = {"ret_ok": rp["retention_ok"], "commits": rp["commits_ok"], "defers": rp["defers"], "audits": rp["audits_used"]}
    ipc_close = ipc.close()
    branches["R4_ipc_all_policies"] = {
        "policies": r4_checks,
        "f5_deferred": r4_checks["F5_governed_cert"]["defers"] > 0,
        "all_ret_ok": all(v["ret_ok"] for v in r4_checks.values()),
        "pass": bool(all(v["ret_ok"] for v in r4_checks.values()) and r4_checks["F5_governed_cert"]["defers"] > 0),
    }

    # 6. R5 closeout synthetic complete/failure compilation dry-run in temporary directory
    with tempfile.TemporaryDirectory() as tmpd:
        tp = pathlib.Path(tmpd)
        shutil.copy2(SRC_DIR / "ca02r_common.py", tp / "ca02r_common.py")
        (tp / "src").mkdir()
        for p in SRC_DIR.glob("*.py"):
            shutil.copy2(p, tp / "src" / p.name)
        for req_f in ("README.md", "CAMP-VI-BINDING.md", "CA02R-TOPOLOGY-CONTRACT.md", "EXPOSURE-LEDGER-A001-HISTORICAL.jsonl", "DEV-CALIBRATION-LEDGER.jsonl", "FROZEN-EXPERIMENTAL-DESIGN.json", "FROZEN-EXPERIMENTAL-DESIGN.md", "CA02R-CASE-REGISTRY.json", "EXPOSURE-LEDGER.jsonl", "NONCOMMUTING-TOPOLOGY-VERIFIER.json", "ACTUAL-GENERATOR-TOPOLOGY-RECEIPTS.jsonl", "ACQUIRED-BRIDGE-IDENTITY-VERIFIER.json", "STATEFUL-WORKER-ABI.md", "PREFIX-STATE-CLONE-VERIFIER.json", "NEGATIVE-INTERFACE-RECEIPTS.jsonl", "ADJACENT-FACTOR-ACQUISITION-ATLAS.md", "ADJACENT-ACQUISITION-TRAJECTORIES.jsonl", "ORDINARY-COMPARATOR-RESULTS.json", "SUPPORT-AND-FUNCTION-GEOMETRY-ATLAS.md", "PARTIAL-FUNCTION-EXECUTION-RECEIPTS.jsonl", "CLEAN-ACQUISITION-VERIFIER.json", "PAIRED-ACQUISITION-TOPOLOGY-ATLAS.md", "CUMULATIVE-CANCELLATION-VERIFIER.json", "TOPOLOGY-IDENTIFIABILITY-BOUNDARIES.md", "LOCAL-INHERITED-INTERVENTION-LEDGER.jsonl", "ORACLE-CONDITIONING-AND-TAIL-RISK.json", "PAIRED-TOPOLOGY-TRAJECTORIES.jsonl", "CORRECTED-TEACHING-COMPETENCE-ATLAS.md", "DONOR-FACTOR-COMPETENCE-CONTINGENCY.json", "TOPOLOGY-SPECIFIC-UNCERTAINTY-ATLAS.md", "PROPAGATED-CERTIFICATE-VERIFIER.json", "CALIBRATION-AND-ISSUANCE-LEDGER.jsonl", "CUMULATIVE-DIRECT-UNCERTAINTY-COMPARISON.json", "SHARED-ANCESTRAL-COVARIANCE-ATLAS.md", "UNCERTAINTY-MISSPECIFICATION-LEDGER.jsonl", "ACTUAL-STATEFUL-INTEGRATION-ATLAS.md", "OPERATIONAL-POLICY-TRAJECTORIES.jsonl", "ACTUAL-AUDIT-REQUEST-RESPONSE-LEDGER.jsonl", "COMPLETE-PREFIX-CAUSAL-FORK-RECEIPTS.jsonl", "POST-ACQUISITION-DONOR-OFF-RECEIPTS.jsonl", "PROTECTED-FUNCTION-PRESERVATION-LEDGER.jsonl", "MATCHED-ADMITTED-EVIDENCE-COMPARATORS.md", "DIRECT-ONLY-ACQUISITION-REFERENCE.md", "COMPLETE-LIFECYCLE-COST-LEDGER.jsonl", "COLLECTIVE-PARETO-FRONTIER.json", "AMENDED-REPAIR-DIFF.md", "PREFLIGHT-DEV-RUNTIME-RECEIPTS.json"):
            (tp / req_f).write_text("{}", encoding="utf-8")
        # Construct mock synthetic complete + partial/failure stats objects cleanly
        stub_arm = {"episodes": 1, "novel_bounded_loss_mean": 0.1, "novel_relF_summary": {"median": 0.1}, "joint_4stage_competent_fraction": 0.5, "novel_full_competent_fraction": 0.5}
        r0_s = {"overall_pass": True, "witness": {"wrong_order_diff_M1M0_vs_M0M1": 1.4}, "neg_passed": 15, "neg_count": 15, "dev_max_scaled_gen_err": 0.0}
        r1_s = {"generator_verif_failures": 0, "clean_480_all_exact_le_1e7": True, "primary_cells": 12, "stress_cells": 11, "cells": {
            "ADJ_P_d4_n8_kx1_k10_s0.001": {"arms": {"R2_reciprocal_worker": stub_arm}},
            "ADJ_P_d4_n8_kx1_k30_s0.001": {"arms": {"R2_reciprocal_worker": stub_arm, "R8_oracle_adjacent": stub_arm, "R9_joint_eiv": stub_arm}},
            "ADJ_P_d4_n8_kx1_k100_s0.001": {"arms": {"R2_reciprocal_worker": stub_arm, "R8_oracle_adjacent": stub_arm}},
            "ADJ_P_d4_n8_kx1_k30_s0.01": {"arms": {"R2_reciprocal_worker": stub_arm}},
            "ADJ_S_d4_n8_kx1_singular_rank3_s0": {"arms": {"R2_reciprocal_worker": stub_arm}},
            "ADJ_S_d4_n8_kx10_k30_s0.001": {"arms": {"R2_reciprocal_worker": stub_arm}},
        }}
        r2_s = {"gen_failures": 0, "clean_cum_all_exact": True, "max_first_link_diff": 0.0, "max_clean_cancel_diff": 0.0, "gauge_witness": {"identified_without_C0": True}, "cells": {
            "PAIRED_d4_k30_s0.001": {"cum_oracle_final_relF_summary": {"median": 0.5}, "factorial_final_stage_mean_bloss": {"adj_local_only": 0.1, "adj_inherited_only": 0.1, "adj_combined": 0.2}},
            "PAIRED_d4_k100_s0.001": {"adj_pred_cond_median": 100.0, "cum_pred_cond_median": 10000.0, "adj_oracle_final_relF_summary": {"median": 0.1}, "cum_oracle_final_relF_summary": {"median": 5.0}, "factorial_final_stage_mean_bloss": {"adj_inherited_only": 0.2, "cum_inherited_only": 0.5}},
        }}
        r3_s = {"det_res": {"pass": True, "violations": 0}, "anc_res": {"shared_corr_dd": -0.1, "var_ratio_shared_over_indep": 1.0}, "contingency_2880": {"comp_comp": 10, "comp_incomp": 5, "incomp_comp": 0, "incomp_incomp": 5}, "oracle_also_failed": 2, "cal_cells": {
            "CAL_k30_s0.001": {"issued_finite_frac": 0.5, "issued_le01_frac": 0.2, "u1_joint_cov": 0.9, "u0_joint_cov": 0.3, "u1_unavail_count": 5, "cum_direct_valid_frac": 0.9},
            "MIS_rank1_bias": {"unconditional_valid_frac": 0.0},
        }}
        pol_s = {"novel_full_comp_frac": 0.5, "mean_audits": 2.0, "mean_defers": 1.0}
        r4_s = {"ipc_pid": 1, "worlds": {"INT_k30_s0.001": {"F0_unaudited": pol_s, "F2_fixed2_weak": pol_s, "F3_fixed2_random": pol_s, "F4_cond_thresh": pol_s, "F5_governed_cert": pol_s}, "INT_k30_s0.01": {"F5_governed_cert": pol_s}, "INT_k100_s0.01": {"F5_governed_cert": pol_s}}, "direct_only": {"INT_k100_s0.001": {"novel_full_comp_frac": 1.0, "mean_novel_bounded_loss": 1e-5}}, "fork_summary": {"total_groups": 1, "clone_hash_verified": 1, "remove_rejected": 1, "withheld_rejected": 1, "retention_ok_all_branches": 1, "post_commit_donor_off_ok": 1}}
        mon_tmp = ResourceLedgerMonitor(0.5)
        mon_tmp.alloc_acquire("dry_alloc", "dry_run", 128); mon_tmp.alloc_release("dry_alloc", "dry_run")
        fr_tmp = {"source_hashes": {p.name: sha256_file(tp / "src" / p.name) for p in (tp / "src").glob("*.py")}}
        r5_dry = run_stage_r5(tp, r0_s, r1_s, r2_s, r3_s, r4_s, fr_tmp, mon_tmp)
        branches["R5_closeout_synthetic_dryrun"] = {"pass": bool((tp / "RESULTS.json").exists() and len(r5_dry["freeze_drift"]) == 0)}

    overall = all(v["pass"] for v in branches.values())
    receipt = {
        "attempt": ATTEMPT_ID,
        "eval_seeds_touched": False,
        "preflight_wall_s": round(time.perf_counter() - t0, 3),
        "overall_pass": overall,
        "branches": branches,
    }
    write_json_checked(ROOT_DIR / "PREFLIGHT-DEV-RUNTIME-RECEIPTS.json", receipt)
    print(f"[CA2R-A002-PREFLIGHT] overall_pass={overall}, wall={receipt['preflight_wall_s']}s")
    if not overall:
        raise RuntimeError(f"DEV preflight failed: {receipt}")
    return receipt


def run_freeze_a002() -> None:
    if _has_a002_eval_exposure():
        raise RuntimeError("REFUSING a002 FREEZE: a002 EVAL exposure already recorded!")
    pf_p = ROOT_DIR / "PREFLIGHT-DEV-RUNTIME-RECEIPTS.json"
    if not pf_p.exists() or not json.loads(pf_p.read_text(encoding="utf-8")).get("overall_pass"):
        raise RuntimeError("Run --phase preflight cleanly BEFORE --phase freeze_a002!")

    # Verify import repair diff against immutable a001
    a1_adj_p = A001_ROOT / "src" / "ca02r_adjacent.py"
    a2_adj_p = SRC_DIR / "ca02r_adjacent.py"
    a1_hash = sha256_file(a1_adj_p)
    assert a1_hash == "ba23f9ada36d30d831a5559457ecaff9086f10673b19db2d9090d1063d060cce"
    a2_hash = sha256_file(a2_adj_p)
    diff_txt = "".join(difflib.unified_diff(
        a1_adj_p.read_text(encoding="utf-8").splitlines(keepends=True),
        a2_adj_p.read_text(encoding="utf-8").splitlines(keepends=True),
        fromfile="a001/src/ca02r_adjacent.py",
        tofile="a002/src/ca02r_adjacent.py",
    ))
    (ROOT_DIR / "AMENDED-REPAIR-DIFF.md").write_text(
        "\n".join([
            "# Authorized Repair Diff — Attempt `a001` -> `a002`",
            "",
            f"- **Parent Halted Attempt (`a001`):** `{PARENT_CA2R_A001_RUN_KEY}`",
            "- **Owner Amendments:** `note_1d59eb771f4a4fff@1` (import-only + fresh EVAL seeds), `note_249b7aa445134361@1` (supplementary singular-bridge partial M1 fix)",
            f"- **Original `a001` `ca02r_adjacent.py` SHA256:** `{a1_hash}`",
            f"- **Repaired `a002` `ca02r_adjacent.py` SHA256:** `{a2_hash}`",
            "",
            "```diff",
            diff_txt.rstrip("\n"),
            "```",
            "",
        ]),
        encoding="utf-8",
    )

    # Inherit EXACT original DEV calibration from immutable a001 without recalibrating
    a1_frozen = json.loads((A001_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
    dev_tuning = a1_frozen["dev_tuning"]
    assert dev_tuning["d4"]["selected_ridge_alpha_mult"] == 0.0
    assert dev_tuning["d8"]["selected_ridge_alpha_mult"] == 0.0
    assert dev_tuning["d4"]["selected_tsvd_rel_cutoff"] == 1e-12
    assert dev_tuning["d8"]["selected_tsvd_rel_cutoff"] == 1e-12
    assert dev_tuning["f4"]["selected_f4_thresh"] == 10.0

    # Seed monotone a002 EXPOSURE-LEDGER linked to historical a001 exposure ledger
    shutil.copy2(A001_ROOT / "EXPOSURE-LEDGER.jsonl", ROOT_DIR / "EXPOSURE-LEDGER-A001-HISTORICAL.jsonl")
    hist_a001_lines = [json.loads(l) for l in (A001_ROOT / "EXPOSURE-LEDGER.jsonl").read_text(encoding="utf-8").splitlines() if l.strip()]
    for h in hist_a001_lines:
        h["attempt"] = "a001_historical"
    write_jsonl(ROOT_DIR / "EXPOSURE-LEDGER.jsonl", hist_a001_lines)

    monitor = ResourceLedgerMonitor(sample_interval_s=0.5)
    r0 = run_stage_r0_preflight(ROOT_DIR, monitor)
    if not r0["overall_pass"]:
        raise RuntimeError(f"a002 R0 preflight failed: {r0}")

    write_json_checked(ROOT_DIR / "CA02R-CASE-REGISTRY.json", {
        "campaign": CAMPAIGN_ID,
        "attempt": ATTEMPT_ID,
        "parent_ca2_v01": PARENT_CA2_V01_RUN_KEY,
        "parent_halted_a001": PARENT_CA2R_A001_RUN_KEY,
        "owner_amendments": ["note_1d59eb771f4a4fff@1", "note_249b7aa445134361@1"],
        "dev_seeds": DEV_SEEDS,
        "eval_seeds_a002": EVAL_FAMILY_SEEDS,
        "families": FAMILIES,
        "rcond": RCOND_FIXED,
        "envelope_min": {"R0": 12, "R1": 18, "R2": 10, "R3": 12, "R4": 16, "R5": 7, "Total": 75},
    })

    blob_dir = ROOT_DIR / "frozen_source_blobs"
    blob_dir.mkdir(parents=True, exist_ok=True)
    src_hashes: Dict[str, str] = {}
    for p in sorted(SRC_DIR.glob("*.py")):
        shutil.copy2(p, blob_dir / p.name)
        src_hashes[p.name] = sha256_file(p)

    freeze_manifest = {
        "campaign": CAMPAIGN_ID,
        "attempt": ATTEMPT_ID,
        "parent_halted_a001": PARENT_CA2R_A001_RUN_KEY,
        "owner_amendments": ["note_1d59eb771f4a4fff@1", "note_249b7aa445134361@1"],
        "frozen_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "a002_eval_exposed_before_freeze": _has_a002_eval_exposure(),
        "a001_historical_eval_exposure_preserved": True,
        "dev_tuning": dev_tuning,
        "source_hashes": src_hashes,
        "r0_preflight_pass": r0["overall_pass"],
    }
    write_json_checked(ROOT_DIR / "FROZEN-EXPERIMENTAL-DESIGN.json", freeze_manifest)
    (ROOT_DIR / "FROZEN-EXPERIMENTAL-DESIGN.md").write_text(
        "\n".join([
            "# Frozen Experimental Design v2.0 — FIREFLY XVII · CA-2R Attempt `a002`",
            "",
            f"- **Parent Attempt (`a001`, HALTED):** `{PARENT_CA2R_A001_RUN_KEY}` (`a001` historical `ADJ_P_d4_n8_kx1_k1_s0.0` preserved intact)",
            f"- **Frozen At (UTC):** `{freeze_manifest['frozen_at_utc']}` | **Fresh `a002` EVAL Exposed Before Freeze:** `False`",
            "- **Inherited DEV Tuning:** `d4/d8 ridge=0.0`, `d4/d8 tsvd=1e-12`, `F4_thresh=10.0`",
            f"- **Fresh EVAL Seeds (`a002`):** `{EVAL_FAMILY_SEEDS}`",
            "",
            *[f"- `src/{k}`: `{v}`" for k, v in src_hashes.items()],
            "",
        ]),
        encoding="utf-8",
    )
    print(f"[CA2R-A002-FREEZE] Frozen {len(src_hashes)} modules cleanly with fresh EVAL seeds {EVAL_FAMILY_SEEDS}.")


def run_eval_a002() -> None:
    if _has_a002_eval_exposure():
        raise RuntimeError("REFUSING RE-RUN: a002 EVAL exposure already exists!")
    freeze_manifest = json.loads((ROOT_DIR / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
    for fname, exp_sha in freeze_manifest["source_hashes"].items():
        if sha256_file(SRC_DIR / fname) != exp_sha:
            raise RuntimeError(f"PRE-EVAL FREEZE VIOLATION on src/{fname}")

    monitor = ResourceLedgerMonitor(sample_interval_s=0.5)
    monitor.start_background_sampler()
    print(f"[CA2R-A002-EVAL] Priority verified={monitor.priority_info['priority_verified']} ({monitor.priority_info['priority_class_hex']}), Avail RAM={monitor.host_startup['avail_phys_gib']} GiB")

    r0 = run_stage_r0_preflight(ROOT_DIR, monitor)
    print(f"[CA2R-A002-EVAL] Stage R0 pass={r0['overall_pass']}")

    dt = freeze_manifest["dev_tuning"]
    r1 = run_stage_r1(ROOT_DIR, EVAL_FAMILY_SEEDS, {"d4": dt["d4"], "d8": dt["d8"]}, monitor)
    print(f"[CA2R-A002-EVAL] Stage R1 complete (clean_480_exact={r1['clean_480_all_exact_le_1e7']}, gen_fail={r1['generator_verif_failures']}).")

    r2 = run_stage_r2(ROOT_DIR, EVAL_FAMILY_SEEDS, r1, monitor)
    print(f"[CA2R-A002-EVAL] Stage R2 complete (first_link_diff={r2['max_first_link_diff']:.2e}, clean_cancel={r2['max_clean_cancel_diff']:.2e}).")

    r3 = run_stage_r3(ROOT_DIR, EVAL_FAMILY_SEEDS, monitor)
    print(f"[CA2R-A002-EVAL] Stage R3 complete (det_viol={r3['det_res']['violations']}, comp_incomp={r3['contingency_2880']['comp_incomp']}).")

    f4_raw = dt["f4"]["selected_f4_thresh"]
    f4_thresh = float("inf") if f4_raw == "inf" else float(f4_raw)
    r4 = run_stage_r4(ROOT_DIR, EVAL_FAMILY_SEEDS, f4_thresh, monitor)
    print(f"[CA2R-A002-EVAL] Stage R4 complete (ipc_pid={r4['ipc_pid']}, fork_groups={r4['fork_summary']['total_groups']}).")

    r5 = run_stage_r5(ROOT_DIR, r0, r1, r2, r3, r4, freeze_manifest, monitor)
    print(f"[CA2R-A002-EVAL] Stage R5 complete: all_gates_pass={r5['all_gates_pass']}, missing={len(r5['missing'])}, drift={len(r5['freeze_drift'])}.")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--phase", choices=["preflight", "freeze_a002", "eval_a002"], required=True)
    args = ap.parse_args()
    if args.phase == "preflight":
        run_dev_preflight_expanded()
    elif args.phase == "freeze_a002":
        run_freeze_a002()
    elif args.phase == "eval_a002":
        run_eval_a002()
