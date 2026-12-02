# Metric Contract (`SBP-02R`)

Every condition logs raw numerator/denominator quantities, unconditional and conditional-on-commit values, worst-case tails (`p90`, `max`), and paired differences with 95% confidence intervals (mean +- 1.96*SE + stratified percentile bootstrap across independent episodes).

## Core Metrics
1. `E_target = || (M_after k*_j - M_before k*_j) - dv_true ||_2 / (||dv_true||_2 + 1e-15)` (or relative to `v_req - M_before k*_j` when revision defined cleanly). Zero-dv no-op probes report unnormalized vector norm drift cleanly.
2. `L_mean`, `L_max`, `L_q90`: Protected readout shift `|| (M_after - M_before) k*_i ||_2` across `i != j*` using fixed true keys `k*_i` (never noisy read probes!).
3. `effort_u_norm = ||u||_2` and `effort_delta_fro = ||Delta M||_F`, plus `gain_j_obs = khat_j^T u` and `gain_j_true = k*_j^T u`.
4. `commitment_coverage`: Fraction of writes executed (`1.0` when always committed).
5. `harmful_commit_rate`: Fraction of commits with `L_max > 0.35` OR `E_target > 0.90` OR wrong-target argmax `j_hat != j*`.
6. **Zero-Baseline Safe Comparison:** Never divide `L_robust / 0.0`. Relative reduction ratios require strictly positive simple baseline `L_base >= 1e-4`; otherwise evaluate exact signed difference `L_robust - L_base` against absolute margin `+0.005`.
7. **Old-Map Weakening vs New-Map Acquisition (`Stage C`):** Separately record `old_map_err = ||readout(target) - v_old||_2` (retention/suppression) and `new_map_err = ||readout(target) - v_new||_2` on matched starting state `S_0`.
8. **True vs Observed Drift (`Stage C`):** Separate `drift_true_readout` (`||M_t K_clean[:, i] - v_init[:, i]||`) from `drift_noisy_probe` (`||M_t q_probe_i - v_init[:, i]||`).
9. **Full Bytes (`Stage A/C`):** `algorithm_managed_bytes` = `persistent_repr_bytes + param_bytes + address_vectors_bytes + address_table_bytes + provenance_collision_meta_bytes + cached_obs_bytes + optimizer_bytes` (`codebook_bytes` accounted symmetrically across all arms).
