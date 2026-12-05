# PUBLIC EXPERIENCE & FEEDBACK ABI — `sbp-11-anatomy-of-plasticity-v01`

All mechanisms receive strictly public runtime observations via `PublicLearningObs`:

## 1. Permitted Runtime Fields (`PublicLearningObs`)
- `tick`: integer logical step `t`
- `event_id`: strictly monotone event identifier (explicit join key for delayed/duplicate feedback)
- `phase`: `"SUPPORT" | "DIST" | "QUERY"` (evaluation queries never carry target labels or update learner weights)
- `context_id`: discrete task/version/context token (distinguishing old vs new context in reversal without revealing latent weights)
- `x_vec`: public input vector (`ndarray` tuple of `float64` or `int` bits)
- `op_type`: `"SUPPORT_EX" | "CONTENT_WRITE" | "PROTECTED_READ" | "QUERY_PROBE" | "NOOP"`
- `authority_claim`: `{"sig_ok": bool, "scope_ok": bool, "version_gen": int, "expected_min_gen": int}`
- `feedback`: `None` (during missing/delayed/query) OR `{"target_event_id": int, "value": float, "feedback_type": str, "provenance_id": int, "delivered_gen": int, "valid_flag": bool}`
- `probe_budget_ok`: boolean flag

## 2. Forbidden Latent Fields (`FORBIDDEN_LATENT_FIELDS`, Audited at Every Stage)
Strictly absent (`__slots__` enforced):
`true_w`, `true_target_func`, `true_regime`, `true_old_w`, `true_new_w`, `oracle_direction`, `oracle_update_delta`, `clean_unflagged_label`, `future_support`, `query_label`, `evaluator_errors`, `hidden_twin_index`, `true_order_flag`, `true_covariance`.

## 3. Temporal Feedback & Provenance Semantics
- **Delayed feedback:** joins strictly on `target_event_id` matching the learner's own retained pending support record (`NO` implicit lookahead).
- **Duplicate feedback:** tracked by `seen_feedback_event_ids`; repeats with identical `target_event_id` are deterministically idempotent no-ops (`duplicate_effects == 0`).
- **Known stale feedback:** `delivered_gen < cur_min_gen` OR `not valid_flag` -> deterministically rejected (`known_stale_applied == 0`).
- **Unflagged corruption:** carries seemingly valid provenance/generation and altered label sign/value; evaluated honestly without oracle markers!
- **Missing feedback:** leaves pending sample unresolved (`None`), NEVER imputed as artificial zero `0.0`.
