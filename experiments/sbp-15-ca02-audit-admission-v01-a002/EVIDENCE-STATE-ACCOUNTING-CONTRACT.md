# Stage P-a002 Evidence-State Accounting Contract

Every primary policy chain tracks unique audit `event_id`/`request_id` identities across `9` ordered states plus `REJECTED` and `NOOP`:
1. `REQUESTED` -> `2. AUTHORIZED` -> `3. GENERATED` -> `4. DELIVERED` -> `5. ADMITTED` (accepted non-noop `audit_direct`).
6. `USED_IN_SHADOW_FIT` (unique union across `shadow_fit_target` fits for the target).
7. `USED_IN_FINAL_CANDIDATE` (exact audit IDs in final candidate `shadow_fit` for the target).
8. `COMMITTED_EVIDENCE` (subset finalized into committed `own_factors` via hash-bound `commit_shadow`).
9. `DEFERRED_EVIDENCE` (subset in deferred candidate after `eps > 0.10` or fit failure; disjoint from `COMMITTED_EVIDENCE`).

Invariants enforced on every chain (`4,320/4,320` passed):
- `USED_IN_SHADOW_FIT <= ADMITTED`, `USED_IN_FINAL_CANDIDATE <= ADMITTED`, `COMMITTED_EVIDENCE <= USED_IN_FINAL_CANDIDATE`.
- `DEFERRED_EVIDENCE & COMMITTED_EVIDENCE == empty` and `COMMITTED_EVIDENCE | DEFERRED_EVIDENCE == USED_IN_FINAL_CANDIDATE`.
- `ADMITTED == USED_IN_SHADOW_FIT | UNUSED_ADMITTED` with `UNUSED_ADMITTED == 0` for `F0..F5`.
- Controller counts == worker `read_evidence_state` sets (`0` disagreements across `4,320` chains).
