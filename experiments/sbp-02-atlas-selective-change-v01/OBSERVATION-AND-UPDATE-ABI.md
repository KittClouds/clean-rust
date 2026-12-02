# OBSERVATION AND UPDATE ABI · `SBP-02`

All `G00`–`G09` implementations interact with environments exclusively through:
1. `PublicWriteRequest(req_id, query_key_obs, value_obs, is_replacement, target_delta_or_value, timestamp, source_id, rev_hint, exact_key=None)` — `exact_key` is `None` in every ordinary arm and populated ONLY for `G03`.
2. `PublicReadQuery(query_key_obs, exact_key=None)` — returns $\hat{v} \in \mathbb{R}^{d_v}$ plus action status (`COMMITTED | DEFERRED | REJECTED | NO_OP`).
3. `MechanismInterface`:
   - `predict(query_obs) -> np.ndarray` (pure read — instrumentation asserts zero state mutation!)
   - `update(write_req) -> UpdateReceipt(action, proposed_delta_norm, actual_update_norm, residual_norm, reg_lambda, target_slot)`
   - `footprint() -> FullResourceFootprint` (`persistent_repr_bytes`, `param_bytes`, `address_vectors_bytes`, `address_table_bytes`, `provenance_collision_meta_bytes`, `cached_obs_bytes`, `temp_solver_alloc_bytes`, `optimizer_bytes`).
