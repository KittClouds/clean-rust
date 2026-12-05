//! BONSAI-05 · OSG-02-R1 Engine Library.

pub mod audit_and_closed_loop;
pub mod partial_id_rg;
pub mod regimes;

#[cfg(test)]
mod tests {
    use crate::audit_and_closed_loop::*;
    use crate::partial_id_rg::*;
    use crate::regimes::*;

    #[test]
    fn clopper_pearson_ucb_bounds_exact() {
        // 0/120 exact 95% two-sided UCB ~= 0.0303; 5/120 ~= 0.0946 < 0.10
        let u0 = clopper_pearson_ucb95(0, 120);
        let u5 = clopper_pearson_ucb95(5, 120);
        assert!(u0 > 0.029 && u0 < 0.032, "u0={u0}");
        assert!(u5 > 0.092 && u5 < 0.098, "u5={u5}");
    }

    #[test]
    fn two_stage_regime_preserves_immutable_history_and_replays_deterministically() {
        let th = DetectorThresholds::default();
        let m1 = evaluate_regime("AbruptDegradation", 10, 42_000, &th, &["A5_RegimeManaged_TwoStage"]);
        let m2 = evaluate_regime("AbruptDegradation", 10, 42_000, &th, &["A5_RegimeManaged_TwoStage"]);
        assert_eq!(m1[0].prequential_mae, m2[0].prequential_mae);
        assert_eq!(m1[0].historical_records_preserved, m2[0].historical_records_preserved);
        assert!(m1[0].historical_records_preserved > 0);
    }

    #[test]
    fn stratum_weighted_manski_achieves_valid_coverage_under_combined_selection_and_mnar() {
        let res = run_partial_id_benchmark(20, 44_000);
        for r in &res {
            assert!(
                r.stratum_weighted_manski_ci95_coverage >= 0.85,
                "Low coverage on {}: {}",
                r.regime,
                r.stratum_weighted_manski_ci95_coverage
            );
        }
    }

    #[test]
    fn rogan_gladen_abstains_on_weak_discrimination_floor() {
        let res = run_verifier_correction_benchmark(20, 45_000);
        let weak = res.iter().find(|r| r.regime == "WeakDiscrimination_Abstain").unwrap();
        assert!(
            weak.rg_abstention_unidentifiable_rate >= 0.90,
            "Weak verifier abstention too low: {}",
            weak.rg_abstention_unidentifiable_rate
        );
    }

    #[test]
    fn closed_loop_two_stage_beats_static_baselines_on_net_utility() {
        let th = DetectorThresholds::default();
        let rep = run_closed_loop_prg_planner_campaign(16, 47_000, &th);
        assert_eq!(rep.g7_verdict, "PASS", "Closed-loop dev check failed: {:?}", rep.paired_bootstraps);
    }
}
