use constellation_kernels::{
    BoundedFactorCoupling, FactorActivationPolicy, FactorCostSpec, FactorFeasibilityOracle,
    FactorSupportBound, HistoricalHybridFactorization, LorentzQueryCompiler, MissingnessPolicy,
    PartialFactorQuery, ProductQueryCompiler, RobustWeightPolytope, StructuralSidecarF16,
    exact_tree_distance,
};

#[test]
fn cp01_historical_hybrid_factorization_and_root_degeneracy() {
    let hq = HistoricalHybridFactorization::depth_to_hyperbolic_radius(0.5, 1.0, 0.15, 12.0);
    let hd = HistoricalHybridFactorization::depth_to_hyperbolic_radius(2.2, 1.0, 0.15, 12.0);
    let r = HistoricalHybridFactorization::eval_blended(0.75, hq, hd, 0.72, 0.28, 1.0);
    assert!(r.distance > 0.0);
    assert!(r.hybrid_rank_score > 0.0 && r.hybrid_rank_score < 1.0);

    // Root radius hq=0 -> zero angular sensitivity
    let r_pos = HistoricalHybridFactorization::factorized_hyperbolic_distance(0.99, 0.0, 2.5, 1.0);
    let r_neg = HistoricalHybridFactorization::factorized_hyperbolic_distance(-0.99, 0.0, 2.5, 1.0);
    assert!((r_pos - r_neg).abs() < 1e-12);
    assert!((r_pos - 2.5).abs() < 1e-12);

    // Large radius stability (h=50) without NaN/Inf
    let d50 = HistoricalHybridFactorization::factorized_hyperbolic_distance(0.5, 50.0, 50.0, 1.0);
    assert!(d50.is_finite() && (d50 - (100.0 + (0.25_f64).ln())).abs() < 1e-10);
}

#[test]
fn cp03_to_06_feasibility_three_factor_robust_and_witness() {
    // Irreducible 3-factor cooperative example: t=(0.6,0.6,0.6) vs 3 permutations of (0.9,0.4,0.4)
    let diffs = vec![
        vec![0.6 - 0.9, 0.6 - 0.4, 0.6 - 0.4],
        vec![0.6 - 0.4, 0.6 - 0.9, 0.6 - 0.4],
        vec![0.6 - 0.4, 0.6 - 0.4, 0.6 - 0.9],
    ];
    let sol = FactorFeasibilityOracle::solve(&diffs).unwrap();
    assert!(sol.feasible_strict);
    assert!((sol.gamma_primal - 1.0 / 30.0).abs() < 1e-11);
    assert!(sol.primal_dual_gap < 1e-11);

    // Any 2-factor subset fails with -0.05
    for col in 0..3 {
        let drop = FactorFeasibilityOracle::leave_one_out_margin_drop(&diffs, sol.gamma_primal, col).unwrap();
        let g_sub = sol.gamma_primal - drop;
        assert!((g_sub + 0.05).abs() < 1e-11);
    }

    // Robust margin under +-0.01 error -> +0.013333
    let rob = RobustWeightPolytope::solve_uniform_eps(&diffs, 0.01).unwrap();
    assert!((rob.gamma_primal - (1.0 / 30.0 - 0.02)).abs() < 1e-11);

    // Dual witness on infeasible 2D example: t=(0.6,0.6) vs a=(0.9,0.4), b=(0.4,0.9)
    let d2 = vec![vec![-0.3, 0.2], vec![0.2, -0.3]];
    let w2 = FactorFeasibilityOracle::solve(&d2).unwrap();
    assert!(!w2.feasible_strict);
    assert!((w2.gamma_primal + 0.05).abs() < 1e-11);
    assert!((w2.gamma_dual + 0.05).abs() < 1e-11);
    assert!(w2.witness.dominated_target_coords.iter().all(|&b| b));
}

#[test]
fn cp08_to_14_missingness_fusion_coupling_sidecar_and_bounds() {
    // Missing factor reversal (CP-08)
    let q = PartialFactorQuery {
        factor_values: vec![Some(1.0), Some(1.0)],
        weights: vec![0.5, 0.5],
        lower_bounds: vec![0.0, 0.0],
        upper_bounds: vec![1.0, 1.0],
    };
    let (sa, _, _) = q.score_candidate(&[Some(0.80), Some(0.20)], MissingnessPolicy::FixedNeutralFill).unwrap();
    let (sb_zero, _, _) = q.score_candidate(&[Some(0.70), None], MissingnessPolicy::FixedNeutralFill).unwrap();
    let (sb_renorm, _, _) = q.score_candidate(&[Some(0.70), None], MissingnessPolicy::RenormalizePresentWeightsUnsafe).unwrap();
    let (sb_lo, sb_hi, _) = q.score_candidate(&[Some(0.70), None], MissingnessPolicy::ConservativeIntervalBounds).unwrap();
    assert!(sa > sb_zero && sb_renorm > sa);
    assert!(sb_lo <= sa && sa <= sb_hi);

    // Same-space fusion + block compilation (CP-09, CP-10)
    let h1 = [1.0_f32, 0.0, 0.0, 0.0];
    let h2 = [0.0_f32, 1.0, 0.0, 0.0];
    let q_f = ProductQueryCompiler::fuse_same_space(&[&h1, &h2], &[0.6, 0.8], false).unwrap();
    let cand = [0.5_f32, 0.5, 0.5, 0.5];
    let s_sep = 0.6 * 0.5 + 0.8 * 0.5;
    let s_fus: f32 = q_f.iter().zip(cand.iter()).map(|(a, b)| a * b).sum();
    assert!((s_sep - s_fus).abs() < 1e-6);

    // Coupled metric unit spectral bound (CP-11)
    let ok = BoundedFactorCoupling::new(2, 2, vec![0.4, 0.0, 0.0, 0.2]).unwrap();
    assert!((ok.spectral_norm_k - 0.4).abs() < 1e-6);
    assert!(ok.min_eigen_bound > 0.59 && ok.max_eigen_bound < 1.41);
    assert!(BoundedFactorCoupling::new(2, 2, vec![1.05, 0.0, 0.0, 0.2]).is_err());

    // FactorSupportBound pruning (CP-12)
    let (lo, hi) = FactorSupportBound::evaluate_bounds(0.4, &[0.3, 0.2], &[0.0, 0.0], &[1.0, 1.0]);
    assert!((lo - 0.4).abs() < 1e-12 && (hi - 0.9).abs() < 1e-12);
    assert!(FactorSupportBound::can_prune_strict(0.85, 0.86, 1e-6));
    assert!(!FactorSupportBound::can_prune_strict(0.86, 0.86, 1e-6));

    // Compact FP16 Lorentz Sidecar & exact tree LCA (CP-14)
    let spatial = vec![0.3_f32, 0.4, 0.1, 0.0, 0.9, -0.2, 0.5, 0.2]; // 2 items x 4D
    let sidecar = StructuralSidecarF16::from_spatial_f32(&spatial, 2, 4, 1.0).unwrap();
    assert_eq!(sidecar.raw_bytes(), 2 * (4 + 1) * 2); // 20 bytes total
    let jq = LorentzQueryCompiler::compile_from_spatial(&[0.3, 0.4, 0.1, 0.0]);
    let mut scores = Vec::new();
    sidecar.scan_lorentz_distance_utility(&jq, &mut scores).unwrap();
    assert!(scores[0] > scores[1]); // item 0 is near-exact match to query

    assert_eq!(exact_tree_distance(&[1, 2, 5], &[1, 2, 8]), 2);
    assert_eq!(exact_tree_distance(&[1, 2], &[1, 2, 8, 9]), 2);

    // Activation controller
    let pol = FactorActivationPolicy { min_gain_per_us: 0.001 };
    let dec = pol.decide_next(
        &[FactorCostSpec { factor_id: "lorentz_h8".into(), cost_us: 12.0, expected_marginal_gain: 0.15 }],
        &[false],
        true,
    );
    assert!(dec.unwrap().activate);
}
