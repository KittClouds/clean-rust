# Exact Discourse Register Specification (`Stages B2 & B2-B`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Modules:** `src/exact_register/mod.rs`, `src/lifecycle/mod.rs`

## 1. Register Comparators (`DR0..DR7` + `DrUnrestrictedRef`)

| Comparator | Scope / Mechanism | Acquisition Rules |
| :--- | :--- | :--- |
| `DR0_FROZEN_BASELINE` | Memory disabled; zero witness writes/reads | `AQ_NONE` |
| `DR1_LOCAL_W{1,3,5}` | Matched enlarged local window (`<= W` prior sentences in Causal mode, symmetric `+/-W` in Offline mode) using the exact same `SP*` correction head | `AQ0..AQ7` masked to `sent_dist <= W` |
| `DR2_OBS_DOC_STATS` | Strictly observable leave-one-out (`OOF`) document-level frozen base statistics excluding self and overlaps | `AQ_NONE` |
| `DR3_EXACT_SURFACE` | Exact byte-surface witness register | `AQ0` |
| `DR4_SOFT_STRUCT_ALIAS` | Exact + case + explicit alias + intro + super-entity | `AQ0..AQ5` |
| `DR5_RECENCY_CONDITIONED` | Recency-weighted retrieval (`1 / (1 + lambda * sent_dist)`) and `MOST_RECENT` eviction | `AQ0..AQ7` |
| `DR6_COMPETING_SCOPED` | Retains distinct bounded `BindingHypothesis` slots per ambiguous key instead of collapsing | `AQ0..AQ7` |
| `DR7_BOUNDED_MULTI_WITNESS` | Bounded exact multi-witness register with independent `k_read in {1,2,4,all}` x `R in {1,2,4,all}` x `EvictionPolicy` | `AQ0..AQ7` |
| `DR_UNRESTRICTED_REF` | Unrestricted exact reference (`k_read=all`, `R=all`, unlimited keys, zero eviction) | `AQ0..AQ7` |

## 2. Independent Cardinality & Eviction Controls

- **Read Cardinality (`k_read`):** `{1, 2, 4, all}` — truncates sorted eligible read bundle at retrieval time without mutating retained memory.
- **Retained Capacity (`R`):** `{1, 2, 4, all}` — bounds witnesses stored per key bucket at write time.
- **Eviction Policies:** `FIRST_RELIABLE`, `MOST_RECENT`, `HIGHEST_CONFIDENCE`, `NEAREST_ELIGIBLE`, `COMPETING_PRESERVING` (protects singleton minority hypotheses from eviction before duplicates of the majority hypothesis).

## 3. Bounded Document-Local Lifecycle (`B2-B`)

Every document executes strictly through seven explicit lifecycle transitions:
1. `CREATE_DOCUMENT_STATE`: Verifies `generation_id == "DVRVGEN2"` and `generation_sha256 == "91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb"` (fail-closed on mismatch).
2. `ACQUIRE_FROZEN_OBSERVATIONS`: Derives `AQ0..AQ7` operational edges from frozen `OperationalDocument`.
3. `READ_ELIGIBLE_WITNESSES(&self)`: Verified `&mut`-free (zero mutation on reads, checked via pre/post `RegisterMemoryAccounting` equality); strictly excludes target self, overlapping spans (`w.start < t.end && t.start < w.end`), and in Causal mode future spans (`w.end > t.start`).
4. `EXERCISE_SITUATIONAL_CORRECTION(&self)`: Computes zero-evidence-invariant delta without modifying the register.
5. `WRITE_ELIGIBLE_FROZEN_WITNESS(&mut self)`: Anchors **only** frozen Pass-1 `OperationalCandidate` observations (never `PostCorrectionCandidate`, never `EntityTypeUnknown` or `NonEntity`).
6. `UPDATE_SCOPE`: Advances observable sentence/paragraph/section cursor.
7. `RESET_OR_RELEASE`: Clears document-local state and verifies `active_keys == 0 && active_witnesses == 0` (zero cross-document leakage).
