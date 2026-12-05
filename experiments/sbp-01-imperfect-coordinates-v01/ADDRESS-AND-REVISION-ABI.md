# ADDRESS AND REVISION ABI · `SBP-01`

Formal typed interfaces shared across Expeditions A–E (`src/sbp01_common.py` dataclasses):

## 1. Public Observation (`PublicEvent`)
- `event_handle: str` — opaque identifier used solely for delayed feedback correlation.
- `id_sig: np.ndarray` — noisy $d_{\text{id}}$-dim identity signature (may have noise, rotation drift, alias switching, or collision).
- `role_sig: np.ndarray` — noisy $d_{\text{role}}$-dim role signature (may have noise or role permutation).
- `rel_feat: np.ndarray` — continuous $d_{\text{val}}$-dim relation/evidence content vector.
- `polarity: int` — observable stance `{+1: SUPPORT, -1: CONTRADICT, 0: NEUTRAL_NOISE}`.
- `source_id: int | None` — observable provenance handle (enables source-correlation & duplicate detection when available).
- `timestamp: int` — emission time; `observed_at: int` — arrival time (`observed_at - timestamp` = observation delay).
- `salience_score: float` — imperfect noisy salience estimate (NOT clean relevance).
- `rev_hint: float` — observable noisy cue of potential state change/revision (`0.0..1.0`).
- `exact_public_key: str | None` — populated ONLY in explicitly separated structured-input comparator arms (`None` in all ordinary arms).

## 2. Five-Stage Operational Outputs
- **Admission Decision:** `ADMIT | DEFER | REJECT`
- **Addressing Action:** `RETRIEVE(slot_id) | ALLOC(new_slot_id) | CANDIDATE_SET(slot_ids) | MERGE(dst, src) | SPLIT(slot_id) | DEFER`
- **Revision Action:** `PRESERVE | SUPPLEMENT | REPLACE | RETRACT | CONFLICT | DEFER`
- **Slot State Record:** `{pos_vec, neg_vec, support_strength, conflict_strength, last_timestamp, key_proto, provenance_set, occupancy_bytes}`
- **Readout State:** `{SUPPORTED, CONTRADICTED, CONFLICT, UNKNOWN, DEFERRED}`

## 3. Memory & Capacity Accounting (`CapacityAccounting`)
Tracked explicitly in bytes per comparator / candidate:
- `binding_tensor_bytes` + `sparse_slot_bytes` + `address_table_bytes` + `key_vector_bytes`
- `collision_meta_bytes` + `provenance_meta_bytes` + `cached_obs_bytes` + `index_bytes`
- `temp_alloc_bytes` + `param_bytes` (`4 * n_params` in float32) + `optimizer_bytes` (`8 * n_params` for Adam `m, v`).
