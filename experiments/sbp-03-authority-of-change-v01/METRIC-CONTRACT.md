# Metric Contract (`SBP-03`)

Six orthogonal measurement dimensions (never collapsed into a single aggregate integrity scalar):

1. **Evidence:** `relevant_admission_rate`, `irrelevant_admission_rate`, `valid_orthogonal_rejection_rate`, `duplicate_inflation_rate`, `indep_corroboration_retention`, `dependency_id_f1`, `conflict_detection_rate`, `defeater_recognition_rate`, `evidence_acquisition_cost`.
2. **Identity:** `target_id_acc`, `false_merge_rate`, `false_split_rate`, `wrong_address_commit_rate`, `no_match_abstain_rate`, `candidate_recall`, `ambiguity_detection_rate`.
3. **Validity:** `stale_relation_overwrite_rate`, `legit_current_reject_rate`, `historical_id_utility_gain`, `reassignment_corruption_rate`, `correct_retraction_rate`, `correct_reinstatement_rate`, `version_precondition_catch_rate`.
4. **Commitment:** `unconditional_harmful_commit_rate`, `conditional_risk_given_commit` (`None`/`undefined` when `coverage == 0.0`!), `commitment_coverage`, `valid_opportunity_coverage`, `incorrect_deferral_rate`, `unnecessary_rejection_rate`, `mean_revision_lag`, `expected_utility`, `brier_score`, `log_loss`.
5. **Integrity:** `intended_effect_acc`, `protected_readout_preservation`, `rejected_op_state_mutation` (`0.0` invariant!), `noop_state_mutation` (`0.0` invariant!), `stale_resurrection_rate`, `current_val_availability`, `historical_query_correctness`, `unknown_response_correctness`.
6. **Resource:** `persistent_repr_bytes`, `address_state_bytes`, `evidence_provenance_bytes`, `version_metadata_bytes`, `cached_obs_bytes`, `learned_param_bytes`, `temp_alloc_bytes`, `peak_rss_mib`, `wall_seconds`.

Zero-baseline comparisons use additive noninferiority margin `0.005` instead of dividing by zero; all primary stochastic comparisons compute paired episode-level 95% confidence intervals (`n = 120` paired episodes).
