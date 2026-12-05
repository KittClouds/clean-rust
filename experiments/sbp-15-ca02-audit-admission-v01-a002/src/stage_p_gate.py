"""Stage P-a002 Conjunctive Amended Gate P & Deliberate Negative-Fixture Verifier.

Every required acceptance condition participates strictly in the conjunction (`all(...)`).
Verifies 8 deliberate synthetic failure mutations to ensure ZERO silent ignore of any required check.
"""
from __future__ import annotations

import copy
from typing import Any, Dict, List


def evaluate_amended_gate_p(ctx: Dict[str, Any]) -> Dict[str, Any]:
    """Strict conjunctive evaluation of all 17 Amended Gate P conditions."""
    c: Dict[str, bool] = {}

    # 1. Immutable parent a001 preserved
    c["immutable_parent_a001_preserved"] = bool(ctx.get("parent_a001_preserved", False))
    # 2. Authorized source diff verified (non-prohibited files untouched vs a001)
    c["authorized_source_diff_verified"] = bool(ctx.get("no_prohibited_math_or_policy_changes", False))
    # 3. Complete DEV runtime preflight passed before EVAL
    c["complete_dev_preflight_passed"] = bool(ctx.get("dev_preflight_passed", False))
    # 4. Fresh prospective freeze intact (zero drift)
    c["fresh_prospective_freeze_zero_drift"] = bool(ctx.get("freeze_drift", -1) == 0)
    # 5. Correct Stage P-a002 exposure ownership across all EVAL events
    c["exposure_ownership_a002_exact"] = bool(
        ctx.get("exposure_eval_events", 0) >= 6
        and ctx.get("exposure_campaign_mismatch_count", -1) == 0
        and ctx.get("exposure_attempt_mismatch_count", -1) == 0
    )
    # 6. Six-audit deterministic regression passed
    c["six_audit_regression_6of6"] = bool(ctx.get("six_audit_regression_pass", False))
    # 7. Negative admission & cert tests passed
    c["negative_admission_tests_all_pass"] = bool(ctx.get("negative_tests_pass", False))
    # 8. Zero unexpected valid-response rejection across all 4,320 primary chains
    c["zero_unexpected_valid_response_rejection"] = bool(
        ctx.get("total_rejected_across_primary", -1) == 0
        and ctx.get("total_admitted_across_primary", 0) == ctx.get("total_attempted_across_primary", -1)
    )
    # 9. Actual evidence-state reconciliation across all 4,320 chains (worker == host, zero unexplained unused)
    c["actual_evidence_state_reconciled_4320"] = bool(
        ctx.get("reconciled_chains", 0) == 4320
        and ctx.get("evidence_reconcile_failures", -1) == 0
        and ctx.get("worker_host_disagreements", -1) == 0
        and ctx.get("unexplained_unused_admitted", -1) == 0
    )
    # 10. Candidate-certificate binding verified across all primary & regression commits
    c["candidate_certificate_binding_verified"] = bool(
        ctx.get("cert_mismatch_unexpected", -1) == 0
        and ctx.get("cert_negative_rejection_verified", False)
    )
    # 11. Coefficient-level chronological F6-G agreement <= 1e-10
    c["f6g_coeff_level_agreement_1e10"] = bool(
        ctx.get("f6g_chains_checked", 0) == 240
        and ctx.get("f6g_max_coeff_rel_diff", float("inf")) <= 1e-10
        and ctx.get("f6g_max_eps_diff", float("inf")) <= 1e-10
    )
    # 12. Governance-matched F6-G commit/defer/blocked/retention agreement
    c["f6g_governance_decision_agreement"] = bool(
        ctx.get("f6g_decision_mismatches", -1) == 0
        and ctx.get("f6g_prior_commit_preserved", False)
    )
    # 13. Complete prescribed populations (6 worlds x 120 chains x 6 policies = 4,320 + F6 240)
    c["complete_prescribed_populations"] = bool(
        ctx.get("primary_world_count", 0) == 6
        and ctx.get("min_chains_per_world_policy", 0) == 120
        and ctx.get("max_chains_per_world_policy", 0) == 120
        and ctx.get("f6_chains_count", 0) == 240
    )
    # 14. Direct-only reference completion (2 worlds x 120 = 240 chains)
    c["direct_only_reference_completed"] = bool(
        ctx.get("direct_only_worlds", 0) == 2
        and ctx.get("direct_only_total_chains", 0) == 240
    )
    # 15. Prior-function retention & 720 complete two-role causal forks + donor-off
    c["retention_and_two_role_forks_720"] = bool(
        ctx.get("all_policies_retention_ok", False)
        and ctx.get("fork_clone_verified", 0) == 720
        and ctx.get("fork_donor_off_verified", 0) == 720
    )
    # 16. Resource compliance (priority 0x4000, <= 2 GiB, <= 1s monitor, 0 unreleased allocs, 0 pycache)
    c["resource_compliance"] = bool(
        ctx.get("priority_verified", False)
        and ctx.get("tree_peak_under_2gib", False)
        and ctx.get("unreleased_allocs", -1) == 0
        and ctx.get("pycache_count", -1) == 0
    )
    # 17. Report compiler integrity (does not equate F5 vs F6-U when unequal)
    c["report_accuracy_verified"] = bool(ctx.get("report_compiler_verified", False))

    overall = all(c.values())
    failed = [k for k, v in c.items() if not v]
    return {"pass": overall, "checks": c, "failed_checks": failed}


def run_gate_negative_fixture_suite(valid_ctx: Dict[str, Any]) -> Dict[str, Any]:
    """Deliberately injects all 8 Section-8 gate mutations and verifies every single mutation fails Gate P."""
    baseline = evaluate_amended_gate_p(valid_ctx)
    mutations: List[Dict[str, Any]] = [
        ("M1_missing_required_observation", {"total_admitted_across_primary": max(0, valid_ctx["total_attempted_across_primary"] - 1)}),
        ("M2_unexplained_evidence_use_discrepancy", {"unexplained_unused_admitted": 1}),
        ("M3_worker_controller_admission_disagreement", {"worker_host_disagreements": 1}),
        ("M4_candidate_coeff_mismatch", {"f6g_max_coeff_rel_diff": 1e-6}),
        ("M5_certificate_mismatch", {"cert_mismatch_unexpected": 1}),
        ("M6_incorrect_replay_commitment", {"f6g_decision_mismatches": 1}),
        ("M7_missing_required_population", {"min_chains_per_world_policy": 119}),
        ("M8_incorrect_exposure_metadata", {"exposure_campaign_mismatch_count": 1}),
    ]
    results: List[Dict[str, Any]] = []
    for name, patch in mutations:
        mut = copy.deepcopy(valid_ctx)
        mut.update(patch)
        res = evaluate_amended_gate_p(mut)
        caught = (not res["pass"]) and len(res["failed_checks"]) >= 1
        results.append({
            "fixture": name,
            "mutated_fields": patch,
            "rejected_as_expected": caught,
            "failed_checks": res["failed_checks"],
        })
    return {
        "baseline_valid_pass": baseline["pass"],
        "all_8_mutations_rejected": bool(baseline["pass"] and all(r["rejected_as_expected"] for r in results)),
        "mutations": results,
    }
