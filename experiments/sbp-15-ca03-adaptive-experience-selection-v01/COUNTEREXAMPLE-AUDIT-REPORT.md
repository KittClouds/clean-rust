# CA-3 Counterexample & Boundary Audit (22 Controls)

| ID | Status | Empirical Finding |
|---|---|---|
| `CE01_rank_invariance_encoded_vs_canonical` | `Pass` | E2_no_inverse_encoded_rank_only achieves rank d in Z yet hyperplane escape drops to 53.6% vs E0 100.0%. |
| `CE02_public_x_eliminates_cache_advantage` | `Pass` | Phase B public_x_control achieves 40.0 queries at d=4 p=1 with zero ExperienceBasis cache. |
| `CE03_known_linear_map_eliminates_cache_advantage` | `Pass` | Phase B known_linear_map_control achieves 40.0 queries at d=4 p=1 via L^-1 without address caching. |
| `CE04_sham_storage_equal_bytes_fails` | `Pass` | Phase B sham_basis & Stage E E3_sham_GL (51.9% escape) match storage/wire byte shapes yet fail. |
| `CE05_stale_basis_under_drift_p0` | `Pass` | Phase B stale_no_update fails zero-drift efficiency when p=0.0; learned_cached_basis detects rank drop and repairs. |
| `CE06_stale_pi0_on_new_pi2` | `Pass` | E4_stale_pi0_selector escape=53.6% vs refreshed E0 100.0%. |
| `CE07_redundant_audit_in_rank3_subspace` | `Pass` | A4 redundant vector gives 0/120 recovery vs 120/120 independent. |
| `CE08_m0_singular_distinct_from_m1_partial` | `Pass` | A4 m0_singular_rank_lt_4_verified=True; M1 partial holds inside S only. |
| `CE09_static_pooled_solver_ties_A1_A2` | `Pass` | A1/A2 explicitly verify ordinary static/matroid greedy ties at 3.0 queries & min brute-force cost without RL. |
| `CE10_eig_misaligns_anisotropic_goal_C1` | `Pass` | C1: e1 has higher EIG (1.151 vs 0.347) yet 617x lower goal gain (0.081 vs 50.0). |
| `CE11_known_cov_gaussian_preplanned_equivalence` | `Pass` | Stage C learned_goal == preplanned_goal identically under fixed Gaussian covariance (zero outcome-adaptivity gain). |
| `CE12_nonmyopic_scout_zero_direct_eig` | `Pass` | A3 scout has 0.0 bits direct target EIG, boosting probe EIG 0.25->1.0 bit; ordinary exact POMDP matches. |
| `CE13_paid_scout_budget_exhaustion` | `Pass` | D1 exact 3-stage witness shows paid scout consuming 1 budget yields 2.6015 vs fixed [1,0,1] 1.8824. |
| `CE14_withheld_new_A2_cal_blocks_escape` | `Pass` | E5_withheld_new_A2_cal cannot escape arbitrary hyperplanes deterministically. |
| `CE15_withheld_B1_labels_breaks_inverse` | `Pass` | E6_withheld_B1_labels separates B1 failure (0% B1 success) from conditional-on-B1 metrics. |
| `CE16_withheld_B3_new_label_rank_d_minus_1` | `Pass` | E7_withheld_B3_new_label yields 0.0% full W' recovery despite A2 escape. |
| `CE17_raw_encoded_forwarding_strong_comparator` | `Pass` | E8_raw_encoded_forwarding_B matches 100% by paying encoded Z2 transfer & requiring retained W on B. |
| `CE18_centralized_same_info_strong_comparator` | `Pass` | E10_centralized_same_info matches E0 at 100.0% without distributed wire advantage claimed. |
| `CE19_rank_only_no_canon_negative` | `Pass` | E11_rank_only_no_canon_prior confirms rank-only non-canonical selection ~50% chance. |
| `CE20_stage_p_f5_conservative_cert_negative` | `Pass` | Stage P-a002 F5 conservative cert preserves negative economic outcome (33.3% vs F6-U 66.7%). |
| `CE21_donor_off_standalone_selector_isolation` | `Pass` | Stage F selector-only forks preserve W1 & achieve 20/20 escape with donor OFF. |
| `CE22_full_map_calibration_high_dim_cost` | `Pass` | Phase B full_map_paid_cal pays N=2^d-1 per unknown permutation vs blind d8 9.40 queries. |
