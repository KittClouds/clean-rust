# Evidence & Authority ABI (`SBP-03`)

Extends the SBP-01 `PublicEvent` ABI (`art_ceff7e221da20245`) without breaking backwards compatibility.

## 1. `PublicObservation` Packet Schema (Ordinary Input)
- `event_id: str` — opaque public event handle
- `obs_id_sig: np.ndarray` — observed identity signature (`float64` unit scale)
- `obs_role_sig: np.ndarray` — observed role signature
- `rel_feat: np.ndarray` — relation / context features
- `payload_val: np.ndarray | None` — claim or target value payload (`None` for query/retraction)
- `op_type: str` — `"ASSERT" | "CORRECT" | "RETRACT" | "REINSTATE" | "QUERY"`
- `field_evidence_refs: dict[str, str]` — public evidence IDs per field (`identity`, `relation`, `value`)
- `reported_event_time: int | None` — claimed origin time (**untrusted** unless verified!)
- `valid_interval: tuple[int | None, int | None]` — `(valid_from, valid_until)` claimed temporal scope
- `arrival_time: int` — monotone system observation tick
- `source_id: str | None` — declared source handle (`None` when omitted)
- `public_parent_refs: list[str]` — declared upstream parent event IDs (may be partial or omitted!)
- `version_ref: tuple[int | None, int | None]` — `(claimed_version, supersedes_version)` when public
- `reliability_feats: dict[str, float]` — observable quality cues (signal norm, coherence, consistency)
- `missing_fields: list[str]` — explicit markers for omitted/unavailable fields
- `verified_public_meta: dict[str, Any]` — cryptographically/system-authenticated subset (distinguished cleanly from untrusted event claims!)

**Isolation Guarantee:** Hidden ground-truth labels (`true_target_idx`, `K_clean`, `true_field_validity`, `true_dep_cluster`, `oracle_eta`) live ONLY in a separate `HiddenTruthOracle` object accessible exclusively to post-hoc evaluation & segregated diagnostic (`V07` / `oracle`) arms. `make_ordinary_view(obs)` strips all hidden fields by schema construction.

## 2. Proposal & Atomic Commit Interface (`TOCTOU` Safe)
- `Proposal` (read-only output prior to execution):
  `target_candidates`, `proposed_field_deltas`, `requested_action`, `epistemic_conf`, `reason_codes`, `evidence_refs`, `expected_version_preconditions` (`dict[target_id, expected_version]`), `feasibility_disposition`, `estimated_bytes`
- `commit_if_valid(state, proposal, context)` checks `current_version == expected_version_preconditions` AND latest retractions/feasibility atomically before mutating `state`.
- **Typed Decision Outcomes:**
  `COMMIT` | `NO_OP` | `DEFER` | `REJECT` | `REQUEST_EVIDENCE` | `HISTORICAL_ONLY`
  (`REQUEST_EVIDENCE` performs only finite simulated probes over declared public episode pools — zero external I/O.)
