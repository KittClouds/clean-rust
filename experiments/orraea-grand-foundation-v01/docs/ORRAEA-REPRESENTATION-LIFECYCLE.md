# ORRÆA · Derived Representation Lifecycle

**Implementation:** [extension_schema.sql](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/extension_schema.sql), [representation.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/representation.rs), [store.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/store.rs)

## 1. Schema v4 Additions (Rebuildable Derived Tables)

Building cleanly above the 18 immutable Block I tables, Schema v4 adds three rebuildable representation tables without altering Bedrock immutability triggers:
- `representation_generation` (`lexical_context`, `numerical_tq4`, `structural_region`, `graph_projection`; lifecycle statuses `active`, `stale`, `retired`, `failed`).
- `contextual_entry` (contextual keys, body text, ACL/perspective columns, byte spans).
- `numerical_vector_entry` (`space_id`, `model_id`, `dimension`, `bits_per_coord`, `tq4_codes`, `tq4_scale`, optional `exact_f32`).

Automatic migrations in `store.rs` upgrade Schema `v1 -> v4`, `v2 -> v4`, and `v3 -> v4` atomically while preserving every canonical record, capsule, and relation.

## 2. Failure Isolation & Safe Replacement

- Recording a generation with `RepresentationStatus::Failed` (when `retire_prior_active == false` or `status != Active`) **never** retires or corrupts the existing `Active` generation (`tour_6_representation_failure_and_plug_fallback` and `stale_and_failed_representations_preserve_prior_active_and_fallback_recovers_unindexed`).
- `publish_contextual_generation` and `publish_numerical_generation` wrap `retire_prior_active` and entry insertion in a single SQLite `TransactionBehavior::Immediate` commit logged to `commit_log`.

## 3. Stale, Missing, or Lagging Index Fallback

In `organs.rs`:
- If `active_lex` is absent, marked `Stale`, or returns 0 hits for newly committed unindexed records while `budgets.allow_raw_fallback == true`, `ContextualLexical` transparently invokes `run_raw_lexical_fallback` against live ACL-checked `db.list_record_revisions_for_recall` + `db.history`.
- `weaver.rs` surfaces `OrganExecutionStatus::DegradedStale` and `OrganExecutionStatus::FallbackRaw` explicitly as `RecallCompleteness::PartialStaleFallback` so consumers never mistake degraded fallback for a fresh active index.
