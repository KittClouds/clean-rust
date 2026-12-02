//! BONSAI-05 · OSG-02 Engine:
//! - Authenticated Dual-Tree State Commitment (`merkle`)
//! - Provider Reliability Graph, Unbiased Auditing & Drift/Recovery (`prg`)
//! - Exact Finite-Horizon Stochastic Verification-Reserve Planning (`reserve_planner`)
//! - Read-Only Archived Brick Readiness (`adapters`)

pub mod adapters;
pub mod merkle;
pub mod prg;
pub mod reserve_planner;

#[cfg(test)]
mod tests {
    use crate::adapters::*;
    use crate::merkle::*;
    use crate::prg::*;
    use crate::reserve_planner::*;

    #[test]
    fn merkle_dual_tree_parity_proofs_and_adversarial_integrity() {
        let rep = run_adversarial_integrity_suite(128);
        assert!(rep.g1_semantic_and_root_parity_passed, "G1 failed: {:?}", rep.checks);
        assert!(rep.g2_all_adversarial_checks_passed, "G2 failed: {:?}", rep.checks);
        assert!(rep.g3_authority_and_publication_boundaries_passed, "G3 failed: {:?}", rep.checks);
    }

    #[test]
    fn merkle_scaling_shielded_separates_ds_dm_dc_with_100pct_parity() {
        let rows = run_authenticated_scaling_frontier(&[1024]);
        assert!(!rows.is_empty());
        for r in &rows {
            assert!(r.all_roots_match, "Root mismatch on {:?}", r);
        }
        // Check batched hash ops <= per-leaf hash ops on clustered 10% cascade
        let cl10 = rows
            .iter()
            .find(|r| r.pattern == "clustered" && (r.target_frac - 0.10).abs() < 1e-6)
            .unwrap();
        assert!(cl10.batched_hash_ops < cl10.per_leaf_hash_ops);
    }

    #[test]
    fn selection_bias_correction_eliminates_pooled_bias() {
        let rep = run_selection_bias_benchmark(12, 31_000);
        assert!(
            rep.mae_reduction_strat_vs_pooled_pct >= 50.0,
            "Stratified MAE reduction too low: {}",
            rep.mae_reduction_strat_vs_pooled_pct
        );
        assert!(
            rep.mae_reduction_ipw_vs_pooled_pct >= 50.0,
            "IPW MAE reduction too low: {}",
            rep.mae_reduction_ipw_vs_pooled_pct
        );
        // MNAR unavailable ground truth must show non-trivial positive bias (honest unidentifiability!)
        assert!(rep.mnar_unavailable_ipw_bias > 0.02);
    }

    #[test]
    fn stochastic_reserve_adaptive_wins_both_strata_on_dev() {
        let dev_worlds = generate_reserve_worlds(20, 32_000, "dev");
        let rep = run_stochastic_reserve_campaign(&dev_worlds);
        assert_eq!(rep.g7_verdict, "PASS", "Dev G7 failed: {:?}", rep);
        assert!(rep.g7_adaptive_beats_andor_on_conflict_pp >= 15.0);
        assert!(rep.g7_adaptive_beats_fixed_on_clean_pp >= 15.0);
    }

    #[test]
    fn archived_adapters_read_only_neon_verified_and_frizz_witness_not_demonstrated() {
        let rec = run_archived_adapter_readiness();
        assert!(!rec.live_models_invoked);
        assert!(!rec.neon_eval_reopened);
        assert!(!rec.protected_partitions_accessed);
        assert!(rec.g9_verdict.starts_with("PASS"));
    }
}
