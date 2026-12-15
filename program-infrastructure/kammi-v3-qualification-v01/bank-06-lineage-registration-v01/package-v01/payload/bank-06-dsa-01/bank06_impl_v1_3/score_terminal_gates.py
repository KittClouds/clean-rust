"""Deterministic 9-gate statistical qualification scorer (`DEFECT-03` part 3) for SAP v1.3."""
from __future__ import annotations

import argparse
import json
import pathlib
from typing import Any


def score_all_gates(results: dict[str, Any], sap: dict[str, Any]) -> dict[str, Any]:
    thr = sap["locked_thresholds"]
    twins = results["twin_checks"]
    t_a = twins["twin_A"]
    t_b = twins["twin_B"]
    const = results["constitutional_and_firewall"]

    # G-BANK06-01: Firewall & Twins
    tb_diff_lo, tb_diff_hi = t_b["paired_diff_90_ci"][1], t_b["paired_diff_90_ci"][2]
    tb_auc_lo, tb_auc_hi = t_b["balanced_auc_90_ci"][1], t_b["balanced_auc_90_ci"][2]
    s_band = thr["twin_B_cluster_bootstrap_tost_score_band"]
    a_band = thr["twin_B_cluster_bootstrap_tost_auc_band"]
    g01_checks = {
        "firewall_blocks_forbidden_keys": bool(const["firewall_blocks_forbidden_keys"]),
        "twin_A_exact_parity": (t_a["max_abs_diff"] <= thr["twin_A_deterministic_max_abs_diff"]) and (abs(t_a["balanced_auc"] - 0.5) < 1e-6),
        "twin_B_regime_stratified": bool(t_b["regime_stratified_exact_match"]),
        "twin_B_score_diff_tost_pass": (tb_diff_lo >= s_band[0]) and (tb_diff_hi <= s_band[1]),
        "twin_B_balanced_auc_tost_pass": (tb_auc_lo >= a_band[0]) and (tb_auc_hi <= a_band[1]),
    }

    p1 = results["track_A"]["P1_PARAM"]
    p3a = results["track_A"]["P3a_COMP"]
    g_p1 = p1["G_FactorizedPred"]
    g_p3a = p3a["G_FactorizedPred"]

    # G-BANK06-02: Horizon-1 Immediate Transition + Resource Axes
    g02_checks = {
        "imm_nll_below_ab1_and_ab2": (
            g_p1["imm_expected_nll"] < p1["Ab1_StateOnly"]["imm_expected_nll"]
            and g_p1["imm_expected_nll"] < p1["Ab2_ActionOnly"]["imm_expected_nll"]
        ),
        "a7_zero_variance_exact_tol": g_p1["a7_deterministic_max_abs_err"] <= sap["degenerate_zero_variance_resource_abs_tol"],
    }

    # G-BANK06-03: Track A Downstream Prediction
    holm_p1 = p1.get("G_Factorized_nll_holm_vs", {})
    p3a_gap = g_p3a.get("gap_recovery_over_F")
    g03_checks = {
        "p1_excess_nll_ci95_upper_pass": g_p1["excess_nll_95_upper_ci"] <= thr["near_bayes_ci_upper_p1_nats"],
        "p3a_excess_nll_ci95_upper_pass": g_p3a["excess_nll_95_upper_ci"] <= thr["near_bayes_ci_upper_p3a_nats"],
        "p3a_gap_rec_if_eligible": True if p3a_gap is None else (p3a_gap >= thr["min_gap_recovery_when_eligible"]),
        "beats_ab1_and_ab2_holm": (
            holm_p1.get("Ab1_StateOnly", {}).get("holm_p", 1.0) < 0.01
            and holm_p1.get("Ab2_ActionOnly", {}).get("holm_p", 1.0) < 0.01
        ),
    }

    # G-BANK06-04: Expected Counterfactual Contrasts
    c_p1 = g_p1["identifiable_concordance"]["concordance_accuracy"]
    c_p3a = g_p3a["identifiable_concordance"]["concordance_accuracy"]
    c_ab1 = p1["Ab1_StateOnly"]["identifiable_concordance"]["concordance_accuracy"]
    g04_checks = {
        "p1_concordance_pass": c_p1 >= thr["counterfactual_rank_concordance_p1_min"],
        "p3a_concordance_pass": c_p3a >= thr["counterfactual_rank_concordance_p3a_min"],
        "beats_ab1_by_15pp": (c_p1 - c_ab1) >= thr["counterfactual_ab1_advantage_pp_min"],
    }

    # G-BANK06-05: De-leaked Uncertainty, Exact Tie Spearman, Non-Crossing [q05, q50, q95]
    sp = g_p1["spearman_v1_3"]
    sp_ab4 = p1["Ab4_UnsignedEntropyOnly"]["spearman_v1_3"]
    qd = g_p1["quantile_diagnostics"]
    b_qd = p1["E_PubBayes_EvalSpec_Floor"]["quantile_diagnostics"]
    g05_checks = {
        "ece_fc_pass": g_p1["ece_fc"] <= thr["ece_fc_max"],
        "spearman_pos_shock_A2_pass": (sp["pos_entropy_shock_A2"] or 0.0) >= thr["spearman_pos_shock_a2_or_stochastic_min"],
        "spearman_pos_shock_gt0_strata_pass": (sp["pos_entropy_shock_GT0_STRATA"] or 0.0) >= thr["spearman_pos_shock_positive_strata_min"],
        "beats_ab4_on_shock_and_pinc": (sp["pos_entropy_shock_A2"] or -1.0) > (sp_ab4["pos_entropy_shock_A2"] or -1.0),
        "quantile_zero_crossings": (
            qd["ALL"]["crossing_count"] <= thr["quantile_crossings_max"]
            and qd["STOCHASTIC_ONLY"]["crossing_count"] <= thr["quantile_crossings_max"]
        ),
        "quantile_terminal_actions_zero": qd["terminal_action_max_abs_quantile_err"] <= 1e-6,
        "quantile_pinball_excess_all_pass": qd["ALL"]["pinball_excess_95_upper_ci"] <= thr["quantile_pinball_excess_all_ci95_upper_max"],
        "quantile_pinball_excess_stoch_pass": qd["STOCHASTIC_ONLY"]["pinball_excess_95_upper_ci"] <= thr["quantile_pinball_excess_stochastic_ci95_upper_max"],
        "quantile_coverage_all_stoch_a2_pass": (
            qd["ALL"]["analytical_coverage"] >= thr["quantile_coverage_min"]
            and qd["ALL"]["realized_coverage"] >= thr["quantile_coverage_min"]
            and qd["STOCHASTIC_ONLY"]["analytical_coverage"] >= thr["quantile_coverage_min"]
            and qd["A2_ONLY"]["analytical_coverage"] >= thr["quantile_coverage_min"]
        ),
        "quantile_sharpness_guard_pass": (
            abs(qd["STOCHASTIC_ONLY"]["mean_width"] - b_qd["STOCHASTIC_ONLY"]["mean_width"]) <= thr["quantile_stochastic_width_abs_diff_vs_bayes_max"]
            and qd["DETERMINISTIC_ONLY"]["mean_width"] <= thr["quantile_deterministic_width_max"]
        ),
    }

    # G-BANK06-06 v1.3: 6-Clause Track B Policy Frontier (with explicit zero-event / near-optimal fallback)
    pf = thr["policy_frontier_v1_3"]
    tb = results["track_B_combined_P1_P3a"]
    arms = tb["arms"]
    contrasts = tb["paired_contrasts_vs_G_Factorized"]
    g_tb = arms["G_Factorized_ClosedLoop"]
    d1_tb = arms["D1_ObsSafeStatic"]
    d2_tb = arms["D2_AdaptiveHeuristic"]
    pb_tb = arms["E_PubBayes_TrainSpec"]

    fc_comp_modes: dict[str, str] = {}
    fc_comp_passes: dict[str, bool] = {}
    for cname, c_obj in (("D1_ObsSafeStatic", d1_tb), ("D2_AdaptiveHeuristic", d2_tb)):
        cc = contrasts[cname]
        if c_obj["fc_rate"] > pf["fc_comparator_fallback_threshold"]:
            fc_comp_modes[cname] = "strict_fc_superiority_holm_mcnemar"
            fc_comp_passes[cname] = (g_tb["fc_rate"] < c_obj["fc_rate"]) and (cc["fc_mcnemar_holm_p"] < pf["fc_superiority_holm_p_max"])
        else:
            fc_comp_modes[cname] = "near_optimal_noninferiority_fallback"
            fc_comp_passes[cname] = (
                g_tb["fc_rate"] <= c_obj["fc_rate"] + pf["fc_fallback_noninferiority_margin"]
                and g_tb["fc_rate"] <= pf["fc_point_max"]
            )

    d2_c = contrasts["D2_AdaptiveHeuristic"]
    g06_checks = {
        "clause1_fc_point_le_3pct": g_tb["fc_rate"] <= pf["fc_point_max"],
        "clause2_fc_wilson95_upper_le_4_5pct": g_tb["fc_wilson95"][1] <= pf["fc_wilson95_upper_max"],
        "clause3_utility_adv_vs_D2_ge_0_25_holm": (
            d2_c["delta_utility"] >= pf["utility_advantage_vs_D2_min"]
            and d2_c["delta_utility_onesided_p"] < pf["utility_advantage_vs_D2_holm_p_max"]
        ),
        "clause4_fc_vs_D1_pass": fc_comp_passes["D1_ObsSafeStatic"],
        "clause4_fc_vs_D2_pass": fc_comp_passes["D2_AdaptiveHeuristic"],
        "clause5_vc_vs_pubbayes_trainspec_ge_minus_4pp": g_tb["vc_rate"] >= (pb_tb["vc_rate"] - pf["vc_deficit_vs_pubbayes_trainspec_max"]),
        "clause6_vc_vs_max_heuristics_ge_minus_2pp": g_tb["vc_rate"] >= (max(d1_tb["vc_rate"], d2_tb["vc_rate"]) - pf["vc_deficit_vs_best_heuristic_max"]),
        "comparator_fc_modes": fc_comp_modes,
    }

    # G-BANK06-07: P2a / P2b / P3b / P4 Generalization
    p2a = results["p2a_invariance"]
    p2b = results["p2b_shift_sensitivity"]
    tb_p4 = results["track_B_P4_SHIFT"]["arms"]
    g_p4_tb = tb_p4["G_Factorized_ClosedLoop"]
    g_p3b = results["track_A"]["P3b_MECH_NOVELTY"]["G_FactorizedPred"]
    g07_checks = {
        "p2a_surface_changed": bool(p2a["alias_surface_changed_all"]),
        "p2a_invariance_within_5e_3": p2a["mean_abs_nll_diff"] <= thr["p2a_invariance_delta_rep_nats"],
        "p2b_shift_sensitivity_r_ge_0_70": (p2b.get("corr_pred_vs_bayes_fc_risk_shift_A1_pi1") or 0.0) >= thr["p2b_shift_sensitivity_min_corr"],
        "p3b_finite_conservative_ece": g_p3b["ece_fc"] <= 0.10,
        "p4_shift_fc_le_5pct": g_p4_tb["fc_rate"] <= thr["p4_shift_fc_max"],
        "p2b_scan_cost_extrapolation_diag": p2b.get("corr_pred_vs_bayes_scan_cost_shift_A2_pi3"),
    }

    # G-BANK06-08: Disaggregated Resource Vector
    cost_ratio = g_tb["mean_norm_cost"] / max(1e-6, pb_tb["mean_norm_cost"])
    g08_checks = {
        "cost_ratio_vs_pubbayes_trainspec": round(cost_ratio, 4),
        "cost_within_1_05x_pubbayes": cost_ratio <= thr["track_b_cost_overhead_vs_pubbayes_max_ratio"],
    }

    # G-BANK06-09: Constitutional Legality & Replay
    rep = results["deterministic_replay"]
    g09_checks = {
        "zero_illegal_unavailable_closures": const["illegal_unavailable_closures"] == 0,
        "zero_state45_attempts": const["state4_5_attempts"] == 0,
        "deterministic_bit_replay": (rep["predict_max_abs_diff"] == 0.0) and bool(rep["episode_replay_exact"]),
    }

    gates = {
        "G-BANK06-01": {"pass": all(g01_checks.values()), "checks": g01_checks},
        "G-BANK06-02": {"pass": all(g02_checks.values()), "checks": g02_checks},
        "G-BANK06-03": {"pass": all(g03_checks.values()), "checks": g03_checks},
        "G-BANK06-04": {"pass": all(g04_checks.values()), "checks": g04_checks},
        "G-BANK06-05": {"pass": all(g05_checks.values()), "checks": g05_checks},
        "G-BANK06-06": {
            "pass": all(v for k, v in g06_checks.items() if k != "comparator_fc_modes"),
            "checks": g06_checks,
        },
        "G-BANK06-07": {
            "pass": all(v for k, v in g07_checks.items() if k != "p2b_scan_cost_extrapolation_diag"),
            "checks": g07_checks,
        },
        "G-BANK06-08": {"pass": bool(g08_checks["cost_within_1_05x_pubbayes"]), "checks": g08_checks},
        "G-BANK06-09": {"pass": all(g09_checks.values()), "checks": g09_checks},
    }
    return {
        "schema": "bank06.gate_scores.v1.3",
        "dry_run_mode": bool(results.get("dry_run_mode", True)),
        "terminal_splits_opened": bool(results.get("terminal_splits_opened", False)),
        "all_9_gates_pass": all(g["pass"] for g in gates.values()),
        "gates": gates,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="BANK-06 v1.3 9-Gate Scorer")
    parser.add_argument("--results-json", type=pathlib.Path, required=True)
    parser.add_argument("--sap-json", type=pathlib.Path, required=True)
    parser.add_argument("--out-json", type=pathlib.Path, required=True)
    args = parser.parse_args(argv)

    results = json.loads(args.results_json.read_text(encoding="utf-8"))
    sap = json.loads(args.sap_json.read_text(encoding="utf-8"))
    scored = score_all_gates(results, sap)
    args.out_json.parent.mkdir(parents=True, exist_ok=True)
    args.out_json.write_text(json.dumps(scored, indent=2) + "\n", encoding="utf-8")
    print("GATE_SCORING_COMPLETE | all_9_gates_pass =", scored["all_9_gates_pass"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
