# PUBLIC CONTINUITY ABI (`SBP-13`)

Every learner in `SBP-13` receives strictly typed public events with zero access to evaluator truth, future goal requests, hidden corruption flags, or oracle restoration state:

## 1. Event Types (`__slots__`-enforced)
- **`SupportEvent`:** `event_id`, `context_id`, `generation`, `x_vec`, `observed_at`, `permitted_provenance` (`op_type` e.g. `"SUPPORT_EX"`, `"NOOP"`).
- **`FeedbackEvent`:** `feedback_id`, `origin_event_id`, `delivered_target`, `delivered_at`, `generation`, `public_status` (`valid_flag`, `op_type`, `retractable`).
- **`AuthorityEvent`:** `authority_event_id`, `op_kind` (`"ACQUIRE"`, `"RETIRE"`, `"REINSTATE"`, `"RETRACT"`, `"SUPERSEDE"`, `"NOOP"`), `context_id`, `generation`, `scope`, `target_id`, `authority_seq`.

## 2. Strictly Forbidden Latent Attributes
All public event containers block get/set access to:
`true_w`, `future_goal`, `future_context`, `future_schedule`, `hidden_context`, `corruption_flag`, `is_corrupt`, `oracle_gradient`, `oracle_state`, `query_label`, `future_resource_demand`, `evaluator_restoration_state`, `hidden_twin_index`, `true_regime`.

## 3. Operational Invariants
- **Valid `NOOP`:** Admitted with a typed receipt (`NOOP_RECEIPT`) while mutating zero learned parameters, covariance geometry, or evidence statistics (`max_abs_diff == 0.0`).
- **Retire vs Retract vs Supersede:**
  - `RETIRE`: removes current execution authority for `context_id`; historical access remains governed separately by `scope`.
  - `REINSTATE`: restores authorized execution only when lawful surviving state exists and no prohibited resurrection rule blocks it.
  - `RETRACT`: removes specified `origin_event_id` evidence contribution if exact receipt/record exists, or explicitly defers/marks affected scope `UNSUPPORTED` (never silently commits incomplete subtraction).
  - `SUPERSEDE`: advances `generation` for `context_id`, rejecting subsequent stale feedback (`delivered_gen < cur_gen`).
- **Probe Clone Isolation:** Any Adaptive Potential probe executes strictly on an isolated clone; the original state and continuation trajectory remain bit-identical (`0.0` mutation).
