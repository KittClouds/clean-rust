# PUBLIC-INFORMATION-CONTRACT · FIREFLY XI (`SBP-09`)

All deployable substrate mechanisms receive identically structured `PublicSubObs` events/queries per step (`PUBLIC_ABI`). Ordinary mechanisms cannot inspect hidden ground-truth targets, latent supports, oracle permissions, or future operations.

## 1. Permitted `PublicSubObs` Fields

- `tick`: `int`
- `event_id`: `int`
- `op_type`: `"READ" | "SET_COMMON" | "SET_PRIVATE" | "REASSIGN" | "REVOKE" | "READ_HIST" | "DEFER" | "NOOP" | "RECOVER"`
- `role_id`: `int` (requesting logical role `0..K-1`)
- `entity_hint`: `Optional[int]`
- `field_scope`: `"COMMON" | "PRIVATE" | "PROTECTED_ANCHOR" | "UNKNOWN"`
- `version_gen`: `int`
- `public_vec`: `tuple[float, ...]` (observed noisy signal/query vector)
- `public_payload`: `Optional[int | float | tuple]` (discretized public payload or candidate write value)
- `authority_claim`: `dict` (`sig_ok`, `writer_scope_ok`, `claim_epoch`, `checksum_ok`)
- `metadata`: `dict` (non-oracle event context & public checksum/header)

## 2. Forbidden Latent Fields (`AttributeError` Enforced)

1. `true_common_state`
2. `true_private_state`
3. `true_entity_id`
4. `true_version_gen`
5. `true_support_mask`
6. `global_revoked_mask`
7. `evaluator_target`
8. `oracle_recovery_state`
9. `oracle_clean_vec`
10. `future_operations`
11. `protected_readout_oracle`
12. `hidden_fault_mask`

Diagnostic arms referencing evaluator truth are explicitly labeled `ORACLE_DIAGNOSTIC` (`deployable=False`) and barred from competitive capability/economy claims.
