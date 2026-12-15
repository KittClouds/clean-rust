# ORRÆA · Native Recall Contract (`orraea.recall.request/v2`)

**Implementation:** [contract.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/contract.rs), [lib.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/lib.rs)

## 1. Entrypoint

```rust
pub fn execute_recall(
    db: &Database,
    actor: &RequestActor,
    req: &RecallRequest,
    plug: Option<&mut PlugConnection>,
    pharos: Option<&PharosBridgeConfig>,
) -> Result<RecallPacket, RecallError>
```

## 2. `RecallRequest` Fields (`orraea.recall.request/v2`)

- **Scope & Authentication Alignment**: `contract_version`, `domain_id` (must equal `actor.domain_id`), optional `project_id`, optional `branch_id`.
- **Natural-Language & Typed Targets**:
  - `query_text: Option<String>` (preserved verbatim in `PreparedQuery::original_query`).
  - `exact_refs: Vec<RecordRef>` and `exact_keys: Vec<RecordKey>` (enabling direct O(1) resource/revision fast path when `query_text` is empty and no obligations require wider search).
  - `families: Vec<Family>`, `identities: Vec<String>`.
- **Four-Axis Temporal & Perspective Control (`TemporalFilter`)**:
  - `as_of_event_unix_ms`, `as_of_recorded_unix_ms`, `as_of_knowledge_unix_ms`.
  - `valid_start_unix_ms`, `valid_end_unix_ms`.
  - `max_disclosure_ordinal: Option<u64>`, `holder_id: Option<String>`, `include_world_truth: bool`.
  - `reference_time_unix_ms: Option<i64>`, `calendar_id: Option<String>` (defaults to `"gregorian"`).
- **Compound Acquisition Obligations (`AcquisitionObligation`)**:
  - `obligation_id`, `description`, `required_families`, `required_identities`, `require_temporal`, `min_witnesses`.
- **Access & Execution Policy**:
  - `access_policy: AccessPolicy` (`CurrentOnly` vs `AllowHistorical`).
  - `budgets: RecallBudgets` (`max_candidates_per_organ = 64`, `max_total_candidates = 128`, `max_graph_hops = 2`, `shortlist_depth = 64`, individual toggles `enable_lexical`, `enable_numerical`, `enable_temporal`, `enable_graph`, `enable_pharos_organ`, `allow_raw_fallback`).
  - `rrf_k: f64` (default `60.0`).
- **Delivery Controls**:
  - `output_budget: OutputBudget` (`max_items = 24`, `max_bytes = 32_768`, `max_estimated_tokens = None`, `per_source_limit = 4`, `per_family_limit = None`).
  - `profile: OutputProfile` (`AgentContext`, `LibraryEvidence`, `NotebookContinuity`, `FoxglovePerspective`, `LifeboatResume { capsule: RecordRef }`, `StructuredEnvironment`, `Inspection`).
  - `continuation: Option<ContinuationToken>`.

## 3. Precedence Rules

1. Explicit typed constraints (`families`, `identities`, `branch_id`, `exact_refs`, `exact_keys`, explicit `valid_start_unix_ms`/`valid_end_unix_ms`, `AccessPolicy`) are hard filters enforced across organs.
2. Planner-derived cues (`QueryHint` with `inferred: true`) are additive expansion or explicit ambiguity markers; they never override caller-supplied bounds or manufacture silent ACL exceptions.
3. No external LLM is required to construct, plan, execute, or verify a `RecallRequest`.
