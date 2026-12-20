# PUBLIC-INFORMATION-CONTRACT · FIREFLY XII (`SBP-10`)

Every deployable organizational controller and substrate receives identically structured public observations `PublicCollObs` and permitted inquiry responses only after explicitly executing & paying for a `PROBE_EVIDENCE` operation.

## 1. Permitted Public Fields (`PublicCollObs`)

- `tick`: `int`
- `event_id`: `int`
- `op_type`: `"READ" | "WRITE_COMMON" | "WRITE_PRIVATE" | "MIGRATE" | "PROBE" | "REVOKE" | "RECOVER" | "NOOP"`
- `role_id`: `int`
- `entity_hint`: `Optional[int]`
- `version_gen`: `int`
- `public_vec`: `tuple[float, ...]`
- `public_payload`: `Optional[Any]`
- `authority_claim`: `dict` (`sig_ok`, `scope_ok`, `checksum_ok`)
- `public_telemetry`: `dict` (observed recent error rate, checksum fault count, queue depth, capacity pressure, active sparsity fraction estimate — strictly backward-looking public counters, NEVER hidden true regime or future dwell!)
- `deadline_tick`: `Optional[int]`
- `probe_budget_ok`: `bool`
- `metadata`: `dict`

## 2. Forbidden Evaluator-Only Fields (`AttributeError` Enforced)

1. `true_regime_label`
2. `true_future_dwell`
3. `true_support_mask`
4. `true_latent_cause`
5. `global_authority_state`
6. `future_disturbances`
7. `oracle_recovery_state`
8. `oracle_clean_vec`
9. `evaluator_target`
10. `hidden_fault_mask`
11. `true_common_state`
12. `protected_readout_oracle`
