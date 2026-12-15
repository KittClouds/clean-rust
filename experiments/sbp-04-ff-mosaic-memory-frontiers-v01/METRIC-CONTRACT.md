# Metric Contract (`SBP-04`)

Never collapse metrics into a single aggregate scalar:

1. **Content Memory (`Stage A`):** Separately report `categorical_content_acc`, `continuous_recon_err` (`||v_hat - v_true||_2`), `exact_id_acc`, `joint_id_and_payload_acc`, `unknown_rate`, `wrong_retrieval_rate`, `eviction_count`, `protected_readout_drift`, `write_ops`, `read_ops`, `persistent_total_bytes`, `temp_solver_bytes`, `peak_working_bytes`, and `infeasible_at_budget`.
2. **Authority Memory (`Stage B`):** Separately report `stale_current_return_rate` (must be `0.0` under satisfied contract), `cond_valid_old_recovery` (for truly un-superseded items), `false_unknown_rate`, `historical_query_acc`, `false_positive_invalidation`, `false_negative_invalidation`, `overflow_or_saturated`, `authority_bytes`, `update_ops`, `lookup_ops`, and noisy-ID degradation.
3. **Migration (`Stage C`):** Separately track intermediate AND final states across `promotion`, `demotion`, `eviction`, `delayed_packet`, `retraction`, `reissue`, `alias`, `reassignment`, `lossy_flush`, `interrupted`, `failed_precond`, `TOCTOU_race`: `stale_return_any`, `valid_current_avail`, `wrong_identity_bind`, `lossy_payload_corrupt`, `rollback_safe`, `metadata_bytes`.
4. **H02 / M1-M4 Candidate Gate (`Stage A/B/C/D`):**
   - `>= +0.05` absolute improvement in valid-current coverage at **equal full persistent budget**,
   - `0` deterministic integrity violations (`stale_return == 0`, reject/defer mutation `== 0`),
   - `<= 0.02` regression in protected preservation or identity accuracy,
   - Paired episode-level 95% bootstrap CIs (`N = 120` episodes).
5. **Reconciliation Note (`Stage 0.3`):** `harmful_committed` vs `valid_omission` vs `general_state_error` tracked independently; conditional risk = `None` when committed coverage `== 0`.
