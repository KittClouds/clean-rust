# ORRÆA · Candidate Fusion and Correspondence

**Implementation:** [confluence.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/confluence.rs)

## 1. Reciprocal Rank Fusion (`RRF`)

`confluence::fuse_and_reconcile` combines heterogeneous organ candidate lists using deterministic Reciprocal Rank Fusion:
- Standard organs (`ContextualLexical`, `RawSourceFallback`, `NumericalPlug`, `TemporalIndex`, `RegisteredGraph`, `PharosExact`, `RealityGraph`): score contribution `1.0 / (k + raw_rank.max(1))` with configurable `rrf_k` (default `60.0`).
- Explicit direct acquisition (`DirectRecord`) and explicitly attached continuity anchors (`LifeboatCapsule`): prioritized cleanly via `10.0 + 1.0 / (k + raw_rank.max(1))`.
- Deterministic total ordering: `(fused_rrf_score DESC, domain_id ASC, local_id ASC, revision_id ASC, span ASC)`.

## 2. Identity & Source Correspondence Rules

Fusion deduplicates strictly on `CorrespKey { domain, local_id, revision_id, span_start, span_end }`:
- **No False Multi-Organ Inflation**: When `ContextualLexical` and `NumericalPlug` discover the exact same `(domain, local_id, revision_id, span)`, their `OrganContribution` records merge onto a single candidate (summing RRF terms once per distinct organ) instead of appearing as duplicate witnesses.
- **No Equal-Content Identity Collapse**: Two distinct canonical resources with byte-identical payloads (`attempt-01` and `attempt-02`) keep distinct `local_id` keys and therefore stay separate entries in `ranked_candidates` and `context_blocks`.

## 3. Compound Obligation Coverage

`fuse_and_reconcile` evaluates each `AcquisitionObligation` against the fused candidate set:
- Tracks unique satisfying witnesses matching `required_families` (or all if empty), optional `required_identities`, and optional `require_temporal` (`temporal_min.is_some() || temporal_max.is_some()`).
- Emits `ObligationCoverage { obligation_id, description, satisfied: count >= min_witnesses, witness_count, supporting_refs }`.
