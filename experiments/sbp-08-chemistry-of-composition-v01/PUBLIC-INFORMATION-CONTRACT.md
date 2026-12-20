# PUBLIC-INFORMATION-CONTRACT · FIREFLY X (`SBP-08`)

## 1. Admissible Runtime Input (`PublicCompObs`)

All deployable arms (independent, serial, parallel combiner, typed cooperative, unified arithmetic/atomic, sham control) receive the **exact same** immutable `PublicCompObs` object per event/tick.

**Permitted Public Fields:**
- `tick`: monotonic discrete simulation tick (`int`)
- `event_id`: strictly monotone/unique delivery envelope ID (`int`)
- `entity_hint`: public entity key or `None` when absent (`Optional[int]`)
- `noisy_vec`: quantized public observation vector (`tuple[float, ...]`, measured `.nbytes`)
- `role_obs`: observed noisy role token (`str`)
- `version_gen`: presented public version generation (`int`)
- `op_type`: `"PROPOSE" | "REVOKE" | "REASSIGN" | "COMMIT" | "READ"`
- `authority_claim`: public presented authority evidence (`dict` with signature_valid_local, claim_epoch, prior_ack_seen)
- `feasibility_obs`: public feasibility observation (`dict` with geometry_norm, domain_ok, conflict_hint)
- `history_anchor_hint`: optional prior public entity-anchor tuple (`Optional[tuple]`)
- `headers`: public routing/ordering headers (`dict`)
- `metadata`: public non-oracle event metadata (`dict`)

## 2. Forbidden Latent Fields (`AttributeError` Enforced)

The following fields exist **only** in the evaluator shadow ledger and raise `AttributeError` on `PublicCompObs` access, verified via explicit ABI probes and AST/runtime guards:
- `true_entity_id`
- `true_version_gen`
- `true_authority_state`
- `hidden_feasibility`
- `global_stale_mask`
- `future_operations`
- `evaluator_target`
- `oracle_route`
- `hidden_state_full`
- `latent_side_bit`
- `blind_key`
- `protected_label`

**Diagnostic Oracle Rule:** Any arm marked `ORACLE_DIAGNOSTIC` that consumes ground-truth labels is explicitly isolated in trace comparison, tagged `deployable=False`, and barred from winning any deployability or architectural comparison.
