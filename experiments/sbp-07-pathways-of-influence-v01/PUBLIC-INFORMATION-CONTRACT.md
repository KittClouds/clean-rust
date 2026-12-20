# Public Information & Communication Access Contract (`SBP-07`)

Every ordinary sender, relay, router, and receiver interacts exclusively via frozen `__slots__` objects (`PublicPropMsg` / `PublicDAGEvent`) exposing strictly public fields:
`tick`, `event_id`, `src_node`, `dst_hint`, `payload`, `version_gen`, `op_type`, `headers`, `round_idx`, `valid_delivery_flag`, `context_hint`, `metadata`.

All `12` evaluator-only / oracle / hidden fields MUST raise `AttributeError` (`Stage 0C` regression test):
`true_sender_state`, `latent_dest_node`, `oracle_route`, `hidden_epoch`, `global_stale_mask`, `future_operations`, `evaluator_target`, `M_full_hidden`, `protected_gradient_oracle`, `latent_side_bit`, `hidden_topology_rewire`, `oracle_cut_schedule`.

No hidden side channels: timing, message length, control headers, feedback bits, intermediate persistent state, and retry rounds are counted explicitly inside `total_transmitted_bits` and `bit_hops`. Missing messages (`None`) and `NOOP` operations leave protected outputs uncorrupted and trigger explicit `ABSTAIN` / `MISSING_MSG` / `NOOP_OK` handling.
