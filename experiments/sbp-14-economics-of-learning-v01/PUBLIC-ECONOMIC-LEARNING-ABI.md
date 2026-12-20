# PUBLIC ECONOMIC LEARNING ABI (`Stage 0C · FIREFLY XVI`)

- **Versioned Schemas:** `SupportEvent(id, context_id, generation, x_val, observed_at)`, `FeedbackEvent(id, origin_id, target, delivered_at, generation)`, `AuthorityEvent(id, op_kind, context_id, generation, target_id, authority_seq)`.
- **Blocked Latent Fields:** `hidden_target_coeff`, `future_context_requests`, `future_feedback`, `hidden_regime_id`, `oracle_action_value`, `query_label`, `future_authority_ops`, `unavailable_cold_history`.
- **Zero-Drift Valid NOOPs:** Explicit `NOOP` events increment `valid_noop_receipts` with `0.0` parameter drift, distinct from rejected stale/duplicate deliveries.
