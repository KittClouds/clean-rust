# PUBLIC LEARNING ABI (`SBP-12`)

Every learner (ordinary baseline or candidate GSL) interacts with the host strictly through two typed public interfaces plus immutable public anchor/prior specifications:

## 1. `PublicLearningObs` (`__slots__`-enforced)
Fields permitted to any deployable learner:
- `tick: int` — discrete step counter.
- `event_id: int` — unique public support/delivery identifier.
- `phase: str` — `"SUPPORT"`, `"ANCHOR"`, `"DELIVERY"`, `"FLUSH"`, `"QUERY"`.
- `context_id: int` — public task/responsibility context identifier.
- `x_vec: Tuple[float, ...]` — public feature/input vector (or canonical basis anchor vector).
- `op_type: str` — `"SUPPORT_EX"`, `"ANCHOR_EX"`, `"NOOP"`, `"SUPERSEDE"`, `"FEEDBACK_DELIVERY"`, `"QUERY_EX"`.
- `authority_claim: Dict[str, Any]` — public metadata: `sig_ok: bool`, `scope_ok: bool`, `version_gen: int`, `norm_cap: float`, `op_id: int`.
- `feedback: Optional[Dict[str, Any]]` — when delivered: `origin_event_id`, `value`, `delivered_tick`, `delivered_gen`, `valid_flag`, `error_rate_prior` (if declared publicly). `None` prior to delivery or on queries.
- `probe_budget_ok: bool` — explicit resource/gate flag.

## 2. Strictly Forbidden Latent Fields
`PublicLearningObs` rejects attribute read/write for:
`true_w`, `true_Q`, `true_rot`, `true_target_func`, `true_regime`, `true_old_w`, `true_new_w`, `oracle_direction`, `oracle_update_delta`, `clean_unflagged_label`, `corruption_flag`, `is_corrupt`, `future_support`, `query_label`, `evaluator_errors`, `hidden_twin_index`, `true_order_flag`, `true_covariance`.

## 3. Public Anchors, Priors & Contract Rules
- **Protected Anchors:** Publicly declared anchor matrix/vectors `(A_p, y_p)` (and public anchor uncertainty radius `eta_anchor` where applicable) are passed identically to every comparator.
- **No-Op & Guard Invariants:**
  - Known stale (`delivered_gen < current_gen` for non-current generation when `current_gen` only is active) or duplicate (`origin_event_id` already applied) deliveries MUST be rejected with zero numeric state mutation and emit a typed receipt (`REJECT_STALE`, `REJECT_DUPLICATE`, `REJECT_UNAUTH`).
  - Explicit `NOOP` operations MUST make exact `0` parameter update and preserve predictions untouched (`0` state diff except receipt counter).
- **Diagnostics Only:** Evaluative oracles (`oracle_known_Q`, `oracle_all_probe_diag`, `oracle_subset_diag`) live strictly in separate diagnostic code paths tagged `DIAGNOSTIC_ORACLE_NOT_DEPLOYABLE` and never enter primary comparator qualification.
