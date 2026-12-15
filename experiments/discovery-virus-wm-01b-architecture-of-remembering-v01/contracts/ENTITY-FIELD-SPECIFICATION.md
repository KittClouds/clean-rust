# Entity Field Specification (`WM-01B · Stage B5`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Governing Modules:** `src/acquisition/mod.rs`, `src/exact_register/mod.rs`, `src/eligibility/mod.rs`, `src/lifecycle/mod.rs`

## 1. Definition & Role of the Entity Field

The **Entity Field** maintains per-entity operational witness bindings (`WitnessEntry`) indexed by target-blind surface keys (`AQ0..AQ7`) inside a bounded document-local register (`DR7_BOUNDED_MULTI_WITNESS`: `k_read=4`, `R=4`, `COMPETING_PRESERVING`).

- **State Content:** Frozen Pass-1 `DVRVGEN2` candidate observations (`q >= 0.24`, `EntityTyped` or `EntityOutOfOntology`), reliability `c_w`, spatial indices `(sentence_id, paragraph_id, section_id)`, and competing `BindingHypothesis` summaries.
- **Read Semantics (`&self`):** Immutable, anti-self-reinforcing retrieval strictly excluding target self and overlapping byte spans (`w.start < t.end && t.start < w.end`).
- **Selectivity (`SP7_SELECTIVE_PRESERVATION`):** Preserves confident frozen predictions (`best_tp >= 0.68` or `margin >= 0.35`) and `EntityOutOfOntology` (`U4`), intervening on deferred (`EntityTypeUnknown`) or low-margin spans.
- **Persistence vs Scope Separation:** Entity bindings persist across non-competing structural shifts (capitalization changes, sparse mention gaps, dialogue turns, same-entity section transitions), while `COMPETING_PRESERVING` eviction + conflict abstention (or section-scoped isolation) prevents cross-identity contamination when an ambiguous surface is rebound in a new section.

## 2. Hard Firewall & Invariants

1. **Zero Regime/Corpus Coupling:** The Entity Field stores zero corpus/source labels (`source_id`, `la02_partition`) and zero gold/evaluator fields.
2. **Zero-Evidence Invariant:** When zero eligible witnesses match (`witness_count_used == 0`), `g_entity == 0.0` and `Delta == 0`, preserving frozen `DVRVGEN2` bit-for-bit.
3. **Zero Cross-Document Leakage:** `RESET_OR_RELEASE` clears all buckets and verifies `active_keys == 0 && active_witnesses == 0`.
