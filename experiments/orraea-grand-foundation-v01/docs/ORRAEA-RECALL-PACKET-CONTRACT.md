# ORRÆA · Recall Packet Contract (`orraea.recall.packet/v2`)

**Implementation:** [contract.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/contract.rs)

## Structure of `RecallPacket`

| Field | Type | Guarantee / Provenance Meaning |
|---|---|---|
| `contract` | `String` | Fixed identifier `"orraea.recall.packet/v2"` |
| `profile` | `OutputProfile` | Requested delivery profile (`AgentContext`, `LibraryEvidence`, `NotebookContinuity`, `FoxglovePerspective`, `LifeboatResume`, `StructuredEnvironment`, `Inspection`) |
| `prepared_query` | `Option<PreparedQuery>` | Verbatim original query + derived `QueryHint`s + expanded terms + `direct_fast_path` flag |
| `ranked_candidates` | `Vec<RecallCandidate>` | Deduplicated RRF-ranked records preserving `key`, `revision_id`, `is_current`, `lifecycle`, `span`, `fused_rrf_score`, `generation_id`, and `contributing_organs` |
| `context_blocks` | `Vec<ContextBlock>` | Budget-fit woven excerpts with merged byte intervals, `temporal_label`, `negation_or_correction_flags`, `provenance_organs`, and `fused_score` |
| `source_handles` | `Vec<SourceHandle>` | Exact `RecordRef` + `byte_ranges` + `total_bytes` handles for slice navigation |
| `structured_records` | `Vec<StoredRecord>` | Full records populated under `OutputProfile::Inspection` |
| `capsule_resume` | `Option<StoredCapsule>` | Loaded Lifeboat capsule when `OutputProfile::LifeboatResume` is requested |
| `relationships` | `Vec<AcquiredRelationship>` | Bounded graph edges discovered during acquisition |
| `obligations` | `Vec<ObligationCoverage>` | Witness counts & satisfaction status per `AcquisitionObligation` |
| `stage_metrics` | `StageLossMetrics` | Stage funnel: `discovered -> exposed_after_eligibility -> ranked_after_fusion_dedup -> context_constructed -> context_fit_before_budget -> final_delivered` |
| `acquisition_trace` | `Vec<OrganTraceEntry>` | Per-organ status (`Executed`, `SkippedFastPath`, `Unavailable`, `FallbackRaw`, `DegradedStale`), candidate counts, microseconds, and detail |
| `warnings` | `Vec<String>` | Honest operational notes (stale fallback, unavailable external organ, budget exhaustion) |
| `rendered_bytes` / `estimated_tokens` / `tokenizer_kind` | `usize` / `usize` / `String` | Exact delivered UTF-8 JSON bytes and heuristic token count |
| `completeness` | `RecallCompleteness` | `Complete`, `PartialBudgetExhausted`, `PartialOrganUnavailable`, `PartialStaleFallback`, `EmptyAuthorizedPopulation` |
| `continuation` | `Option<ContinuationToken>` | Stateless cursor for `ContextEnvironment::continue_search` pagination |
