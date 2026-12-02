"""Stage D Deliverable Compiler: builds RESULTS.json, MECHANISM-REGISTRY.json, PARETO-CANDIDATES.json, and REPRODUCTION-RECEIPTS.json."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

import json
import pathlib
from typing import Any

from sbp02r_common import (
    ROOT_DIR,
    RunTimer,
    configure_cpu_runtime,
    log_resource,
    sha256_file,
    utc_now_iso,
    verify_parent_integrity,
    write_json_compact,
)


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2, require_torch=False)

    # Assert zero __pycache__
    pycaches = [str(p) for p in ROOT_DIR.rglob("__pycache__")]
    assert not pycaches, f"Unexpected __pycache__ directories: {pycaches}"

    stage_a = json.loads((ROOT_DIR / "STAGE-A-DISPOSITION.json").read_text(encoding="utf-8"))
    src_rcp = json.loads((ROOT_DIR / "SOURCE-AND-INSTRUMENT-RECEIPTS.json").read_text(encoding="utf-8"))
    stage_b = json.loads((ROOT_DIR / "data" / "stage_b_robust.json").read_text(encoding="utf-8"))
    rob_comp = json.loads((ROOT_DIR / "ROBUST-UPDATE-COMPARISON.json").read_text(encoding="utf-8"))
    stage_c = json.loads((ROOT_DIR / "data" / "stage_c_temporal.json").read_text(encoding="utf-8"))

    # Verify parent immutability end-to-end
    parent_before = src_rcp["parent_snapshot"]["hashes"]
    parent_after = verify_parent_integrity()["hashes"]
    parent_diffs = [k for k in parent_before if parent_before[k] != parent_after.get(k)]
    assert not parent_diffs, f"Parent files altered unexpectedly: {parent_diffs}"

    # 1. MECHANISM-REGISTRY.json
    mech_reg = {
        "campaign": "sbp-02r-robust-selective-change-v01",
        "mechanisms": [
            {"id": "R00_noop", "stage": "B", "info_class": "ordinary", "update_form": "u = 0 (abstain)", "bytes_est": 0},
            {"id": "R01_naive_delta", "stage": "B", "info_class": "ordinary", "update_form": "u = q_obs", "bytes_est": 1024},
            {"id": "R02_ordinary_ridge", "stage": "B", "info_class": "ordinary", "update_form": "u = (Khat Khat^T + beta I)^-1 khat_j", "bytes_est": 1664},
            {"id": "R03_normalized_ridge", "stage": "B", "info_class": "ordinary_calibration_baseline", "update_form": "u_c = u_beta / (khat_j^T u_beta) [collinear w/ R02]", "bytes_est": 1664},
            {"id": "R04_exact_dual", "stage": "B", "info_class": "ordinary", "update_form": "u = r_hat / ||r_hat||^2", "bytes_est": 1664},
            {"id": "R05_scalar_shrunk_dual", "stage": "B", "info_class": "ordinary", "update_form": "u = gain_beta * r_hat / ||r_hat||^2", "bytes_est": 1664},
            {"id": "R06_directional_cov_penalty", "stage": "B", "info_class": "ordinary", "update_form": "u = (K_- K_-^T + reg I + khat khat^T)^-1 khat_j", "bytes_est": 1664},
            {"id": "R07_robust_socp_strict", "stage": "B", "info_class": "ordinary_or_calibrated", "update_form": "Lorentz-cone SOCP min norm/leak s.t. |u^T k_i - b_i| + eta_i ||u|| <= tol_i", "bytes_est": 1664},
            {"id": "R08_robust_socp_soft_fallback", "stage": "B", "info_class": "ordinary_or_calibrated", "update_form": "SOCP -> relaxed SOCP -> damped ridge fallback", "bytes_est": 1664},
            {"id": "R09_norm_capped_dual", "stage": "B", "info_class": "ordinary", "update_form": "clip(regularized_dual, U_max=2.2)", "bytes_est": 1664},
            {"id": "R10_diagnostic_clean_oracle", "stage": "B", "info_class": "DIAGNOSTIC_ORACLE_ONLY", "update_form": "SOCP on clean K_clean & true j*", "bytes_est": 1664},
            {"id": "Iter2_repaired_flush_and_uncert_gate", "stage": "C", "info_class": "ordinary_hybrid", "update_form": "zscore deadband + 2-slot residual cache + flush-on-evict", "bytes_est": 1984},
            {"id": "A4_selective_anchor_retraction", "stage": "C", "info_class": "ordinary_anchored", "update_form": "public history replay + unvisited initial-anchor regularizer", "bytes_est": 2944},
        ],
    }
    sha_reg = write_json_compact(ROOT_DIR / "MECHANISM-REGISTRY.json", mech_reg)

    # 2. PARETO-CANDIDATES.json
    pareto_rows = []
    for cond, info in rob_comp["conditions"].items():
        gate = info["candidate_gate_checks"]
        pareto_rows.append({
            "condition": cond,
            "any_candidate_passed_joint_gate": any(v["passes_full_candidate_gate"] for v in gate.values()),
            "strongest_simple_baseline": list(gate.values())[0]["vs_baseline"],
            "R02_L_mean": info["mechanisms"]["R02_ordinary_ridge"]["L_mean_all"]["mean"],
            "R02_E_target": info["mechanisms"]["R02_ordinary_ridge"]["E_target_all"]["mean"],
            "R06_L_mean": info["mechanisms"]["R06_directional_cov_penalty"]["L_mean_all"]["mean"],
            "R06_E_target": info["mechanisms"]["R06_directional_cov_penalty"]["E_target_all"]["mean"],
            "R07_coverage": info["mechanisms"]["R07_robust_socp_strict"]["commitment_coverage"],
            "R07_cond_L_mean": info["mechanisms"]["R07_robust_socp_strict"]["conditional_L_mean"],
            "R10_oracle_L_mean": info["mechanisms"]["R10_diagnostic_clean_oracle"]["L_mean_all"]["mean"],
        })
    sha_par = write_json_compact(ROOT_DIR / "PARETO-CANDIDATES.json", {"campaign": "sbp-02r-robust-selective-change-v01", "frontiers": pareto_rows})

    # 3. RESULTS.json (master empirical synthesis + hypothesis dispositions)
    results = {
        "campaign": "sbp-02r-robust-selective-change-v01",
        "disposition": "INDEPENDENT_EXPLORATORY_RESEARCH",
        "qualification": "HOLD",
        "generated_at_utc": utc_now_iso(),
        "runtime": rt,
        "parent_immutability_verified": True,
        "parent_files_verified": len(parent_after),
        "stage_a_summary": {
            "g08_d4_repro_drift": stage_a["a1_d4_localization"]["sbp02_exact_replay"]["protected_drift_mean"],
            "g08_isolated_clean_drift": stage_a["a1_d4_localization"]["isolated_clean_g08_replay"]["explicit_zero_increment_noop"]["protected_drift_2_11_mean"],
            "cap_1024B_bugged": stage_a["a2_capacity_reconciliation"]["rows"][0]["bugged_sbp02_sparse_acc"],
            "cap_1024B_repaired": stage_a["a2_capacity_reconciliation"]["rows"][0]["sparse_repaired_content_acc"],
            "cap_8192B_repaired": stage_a["a2_capacity_reconciliation"]["rows"][-1]["sparse_repaired_content_acc"],
            "ce09_corr_cos": stage_a["a3_ce09_reconciliation"]["ce09_notation_reconciliation"]["correlated_keys_rho0_96_cos"],
            "ce09_orth_cos": stage_a["a3_ce09_reconciliation"]["ce09_notation_reconciliation"]["orthonormal_keys_cos"],
        },
        "stage_b_summary": {
            "sherman_morrison_max_diff": stage_b["B1_sherman_morrison"]["max_sm_abs_diff_across_all_grid"],
            "b2_all_bounds_valid": all(r["bound_valid_min_ge_lb"] for r in stage_b["B2_necessary_bounds"]),
            "b4_known_bound_viol_rate": stage_b["B4_uncertainty_calibration"]["known_bound_public"]["true_key_leak_bound_violation_rate"],
            "b4_under_04x_viol_rate": stage_b["B4_uncertainty_calibration"]["misspecified_under_0.4x"]["true_key_leak_bound_violation_rate"],
            "joint_candidate_gate_passes_count": sum(1 for row in pareto_rows if row["any_candidate_passed_joint_gate"]),
            "joint_candidate_gate_total_conditions": len(pareto_rows),
        },
        "stage_c_summary": {
            "uncorr_scaling_alpha": stage_c["C1_C2_drift_decomposition"]["uncorrelated_random_walk"]["scaling_exponent_alpha_T10_500"],
            "bias_scaling_alpha": stage_c["C1_C2_drift_decomposition"]["systematic_directional_bias"]["scaling_exponent_alpha_T10_500"],
            "closed_loop_scaling_alpha": stage_c["C1_C2_drift_decomposition"]["closed_loop_state_feedback"]["scaling_exponent_alpha_T10_500"],
            "evict_no_flush_err": stage_c["Iter2_and_small_revision_ablations"]["iter2_causal_ablations"]["Abl_D_evict_without_flush_resurrection"]["post_eviction_key0_err"]["mean"],
            "repaired_flush_err": stage_c["Iter2_and_small_revision_ablations"]["iter2_causal_ablations"]["Iter2_repaired_flush_and_uncert_gate"]["post_eviction_key0_err"]["mean"],
            "anchoring_unanchored_prot_drift": stage_c["C4_history_aware_anchoring"]["A0_unanchored_sequential"]["protected_drift_keys0_1"]["mean"],
            "anchoring_selective_prot_drift": stage_c["C4_history_aware_anchoring"]["A4_selective_anchor_retraction"]["protected_drift_keys0_1"]["mean"],
            "anchoring_selective_tgt2_err": stage_c["C4_history_aware_anchoring"]["A4_selective_anchor_retraction"]["legitimate_target_key2_err"]["mean"],
            "h06r_1024B_dense": stage_c["H06R_strict_budget_crossover"][0]["dense_G02_acc"]["mean"],
            "h06r_1024B_sparse": stage_c["H06R_strict_budget_crossover"][0]["sparse_LRU_repaired_acc"]["mean"],
            "h06r_1024B_hybrid_strict_992B": stage_c["H06R_strict_budget_crossover"][0]["hybrid_strict_budget_acc"]["mean"],
        },
        "hypothesis_dispositions": {
            "C2-01_H01.3R_robust_updates": "FALSIFIED_UNIVERSAL_IMPROVEMENT_BOUNDARY_ESTABLISHED",
            "C2-02_H04R_noop_and_small_revisions": "PARTIALLY_SUPPORTED_CALIBRATED_GATE_PLUS_FLUSH_REQUIRED",
            "C2-03_H04_trajectory_history_anchoring": "SUPPORTED_WITHIN_TESTED_HORIZON_A4_BEATS_BLIND_RESET_AND_EMA",
            "C2-04_H06R_strict_budget_crossover": "SUPPORTED_REFINED_HYBRID_LEADS_1024_2048B_SPARSE_REACHES_1.0_AT_4096B",
            "C2-05_H07_link_identifiability_vs_feasibility": "CONFIRMED_SEPARATE_CONSTRUCTS_FUTURE_EXPEDITION_REQUIRED",
        },
    }
    sha_res = write_json_compact(ROOT_DIR / "RESULTS.json", results)

    # 4. REPRODUCTION-RECEIPTS.json covering ALL files under ROOT_DIR
    file_hashes = {}
    for p in sorted(ROOT_DIR.rglob("*")):
        if p.is_file() and p.name != "REPRODUCTION-RECEIPTS.json":
            rel = str(p.relative_to(ROOT_DIR)).replace("\\", "/")
            sz = p.stat().st_size
            assert not (p.suffix == ".json" and sz > 2_000_000), f"Oversize JSON: {rel} ({sz})"
            file_hashes[rel] = {"bytes": sz, "sha256": sha256_file(p)}

    # Check leaf JSON counts <= 40
    json_dirs: dict[str, int] = {}
    for rel in file_hashes:
        if rel.endswith(".json"):
            par = str(pathlib.Path(rel).parent)
            json_dirs[par] = json_dirs.get(par, 0) + 1
            assert json_dirs[par] <= 40, f"Too many JSONs in {par}: {json_dirs[par]}"

    receipts = {
        "campaign": "sbp-02r-robust-selective-change-v01",
        "generated_at_utc": utc_now_iso(),
        "parent_files_verified": len(parent_after),
        "parent_hashes": parent_after,
        "pycache_count": 0,
        "file_count": len(file_hashes),
        "files": file_hashes,
    }
    sha_rcp = write_json_compact(ROOT_DIR / "REPRODUCTION-RECEIPTS.json", receipts)

    wall = timer.elapsed()
    log_resource("build_sbp02r_deliverables", wall, {"results_sha256": sha_res, "receipts_sha256": sha_rcp, "file_count": len(file_hashes)})
    print(f"DELIVERABLES_OK files={len(file_hashes)} res_sha={sha_res[:12]} rcp_sha={sha_rcp[:12]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
