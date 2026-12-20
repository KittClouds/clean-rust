# TYPED-INTERFACE-ADAPTIVE-READINESS-PROPOSAL · `Stage 0A.3-T` (`DESIGN_ONLY`)

**Status:** **`DESIGN_PENDING_REVIEW` (`execution_authorized: false`, `Qualification: HOLD`)**  
**Origin:** Follow-on engineering recommendation mandated by `OWNER:GO · Stage 0A.2R v04 Section 13` following `BOUNDED_NEGATIVE_CONFIRMATION_HOLD`.

---

## 1. Scientific Rationale

Across `v02`, `v03`, and `v04`:
- Frozen `LFM3-1.7B-Base` robustly encodes observation presence (`100%`), literal observed values (`100%`), queried relation roles (`100%`), `Query` operand locations (`95.55%`), and `same_address_key` (`82.56%–88.00%`) with zero hidden-truth leakage (`NC_06 <= 0.354`).
- The lone unsolved open-grammar gap is **zero-shot span boundary localization on `Observation` statements under unseen syntax templates** (`D1_GOLD_OBS = 0.8833` vs `D0 = 0.7167`; `BC_C6/C8 loc_obs = 0.10–0.15`).
- Conforming to Section 13, FPI **concludes neural semantic-binding acquisition development** and recommends decoupling adaptive plasticity experiments (`Stage 0A.3-T`) from zero-shot neural grammar acquisition.

## 2. Proposed Typed Sensor Contract (`E2` / `SemanticObservation` Interface)

All candidate adaptive learners (stateless baseline, sliding window, latest-confirmed accumulator, causal Bayes phase filter with public priors only, episodic KV memory, Plastic CTM/CMM) consume identical canonical `SemanticObservation` structs emitted per trajectory step from public text ONLY (`zero` hidden seeds, `zero` world family IDs, `zero` future targets):

```json
{
  "observed_presence": "bool",
  "observed_address": "(context_id, entity_id, relation_id) | null",
  "observed_value": "0 | 1 | 2 | null",
  "queried_address": "(context_id, entity_id, relation_id)",
  "correspondence_status": "MATCH | SWAP | MISMATCH | AMBIGUOUS_REPEATED | NO_OBS | UNKNOWN",
  "safe_to_write_observed": "bool",
  "safe_to_update_query": "bool"
}
```

## 3. Non-Negotiable `0A.3-T` Invariants (Awaiting Separate `OWNER:GO`)

1. **Public Stream Custody Only:** CPU-only execution over fresh prospective world slices (never reusing exposed `v02/v03/v04` tuning families; existing `DEV_BASELINE_TEST` treated as historical reference).
2. **Permitted Memory Semantics:** When `safe_to_write_observed == true` (`MATCH`, `SWAP`, or `MISMATCH`), an adaptive learner may update ONLY `observed_address` (never writing `observed_value` into `queried_address` under `SWAP`/`MISMATCH`), and must preserve delayed credit assignment across `DELAYED8` feedback and recover cleanly from `POISON_BURST` and `CONTRADICTORY_NOISE`.
3. **Diagnostic Frozen-Feature Auxiliary Comparison (Optional Separate Arm):** Any comparison pairing typed keys with frozen `L14`/`L15` features requires explicit separate Owner authorization. No Stage `0A.3-T` code or runs are executed under `v04`.
