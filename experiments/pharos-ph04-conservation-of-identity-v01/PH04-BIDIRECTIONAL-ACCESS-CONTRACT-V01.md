# PH-04 · Bidirectional Access Contract

**Campaign:** `pharos-ph04-conservation-of-identity-v01`  
**Module:** [conservation.rs](file:///C:/code%20land/clean-rust/experiments/pharos-ph04-conservation-of-identity-v01/workspace/crates/pharos-lexicon/src/conservation.rs)  
**Oracle Verification:** [bidirectional_oracle.rs](file:///C:/code%20land/clean-rust/experiments/pharos-ph04-conservation-of-identity-v01/workspace/crates/pharos-lexicon/tests/bidirectional_oracle.rs)

## 1. Forward & Reverse Interfaces
- **Forward:** `acquire_conserved_in_source` and `acquire_conserved_three_eyes_in_source` acquire occurrences over a verified `RevisionRef` under `ReadPolicy::{RequireCurrent, AllowHistorical}`, `PopulationMode::{EvidencePopulation, SelectedPopulation}`, and `ReverseInterpretation::{ObservedIdentity, CanonicalIdentity}`.
- **Reverse:** `occurrences_for_identities` scans a bounded `AuthorizedSourcePopulation` once per call across a batched `BTreeSet<IdentityRef>`, sharing source preparation and active Aho-Corasick generation rather than rebuilding per-entity automata (`6.63x` measured speedup for 8 IDs across 32 BC1 sources vs 8 separate calls).

## 2. Bidirectional Conservation Invariant
Within identical `AuthorizedSourcePopulation`, pinned source revisions, authority snapshot, `LexicalGeneration`, `LexicalProfile`, `SourceAccessContext`, `PopulationMode`, `ReverseInterpretation`, and complete execution (`complete_within_authorized_population == true`):
- Forward acquisition filtered by requested identities and batched/single Reverse acquisition agree **tuple-for-tuple** on `OccurrenceEquivalenceKey` (`0` disagreements vs independent naive oracle across `ObservedIdentity`, `CanonicalIdentity`, `EvidencePopulation`, and `SelectedPopulation`).

## 3. Currentness, Budgets & Dependency-Aware Invalidation
- `evaluate_currentness` verifies `source`, `identity`, `recognition`, `policy`, and `permission` independently; `RequireCurrent` fails closed on superseded sources or unavailable authorities.
- `MultiSourceBudget` bounds `max_sources`, `max_total_bytes`, `max_total_occurrences`, `max_expanded_associations`, `max_materialized_bytes`, `per_source_budget`, and cancellation (`AtomicBool`); oversized sources (`>65,536` bytes) emit typed `MultiSourceIncompleteReason::OversizedSource` without truncation.
- `EphemeralOccurrenceCache` pins entries by `(population_digest, revisions_digest, generation_digest, profile_digest, authority_revisions_digest, access_context_digest, interpretation, population_mode, requested_digest)` and supports both surgical `invalidate_resource` (supersession) and `invalidate_for_lexical_change` (ensuring newly added aliases illuminate previously-empty sources). No persistent reverse index was added.
