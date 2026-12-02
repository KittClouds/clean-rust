# METRIC CONTRACT · `SBP-02` (`Section 10`)

Every experiment logs multi-coordinate measurements (no single collapsed scalar):
1. **Target Effect (`Section 10.1`):**
   - Requested nonzero change $\Delta v$: `E_target = ||(v_after - v_before) - delta_v|| / ||delta_v||`.
   - Requested zero change (`no-op`): `E_noop_abs = ||v_after - v_before||`.
   - Final value reconstruction error: `E_val_abs = ||v_after - v_target_true||`.
2. **Protected Interference (`Section 10.2`):**
   - Individual leakage `L_i = ||v_i_after - v_i_before||` over all protected $i \neq j$: report `L_mean`, `L_max`, `L_p90`, `violated_invariants` ($L_i > 10^{-3}$), `normalized_leakage = L_mean / ||delta_v||`, AND `protected_content_acc` separately from readout invariance!
3. **Geometric (`Section 10.3`):** `target_residual_norm`, `gram_min_eig`, `effective_rank`, `cond_number`, `u_norm`, `actual_deltaM_fro`, `solver_residual`.
4. **Temporal (`Section 10.4`):** `cumulative_E_target`, `cumulative_L_mean`, `final_retention_acc`, `revision_lag`, `drift`, `noop_abs_err`, `deferred_write_integrity`.
5. **Commitment (`Section 10.5`):** `correct_commit_rate`, `wrong_addr_commit_rate`, `false_merge_rate`, `false_split_rate`, `defer_rate`, `unnecessary_defer_rate`.
6. **Resources (`Section 10.6`):** all fields of `FullResourceFootprint` + `wall_us_per_update`, `wall_us_per_read`, and process RSS.
