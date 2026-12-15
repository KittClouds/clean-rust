# ORRÆA · Engineering Block II · Architecture of Recall

**Classification:** Direct product engineering  
**Frozen ORRÆA I Predecessor:** `70a79eba2af1be6a61fcb431b16e8eb31382087f`  
**Immediate Block I Predecessor:** `c81a4e83` (`The Grand Foundation + Addendum 01: The Lifeboat`)  
**Workspace:** `crates/orraea-foundation`, `crates/orraea-recall`, `crates/orraea-arena`

## 1. Architectural Purpose

`ORRÆA · Engineering Block II` constructs the unified native memory acquisition and context-assembly engine across all ORRÆA domains (`ScientificLibrary`, `ScientistNotebook`, `Foxglove`, `AgentMemory`, and `Generic`). Rather than building separate search pipelines per application, all applications share one deterministic acquisition pipeline, one SQLite Schema v4 persistence foundation, one pre-candidate ACL/perspective/temporal eligibility boundary, one Reciprocal Rank Fusion (`RRF`) + correspondence layer, one dynamic Context Weaver, and one read-only RLM-style `ContextEnvironment`.

## 2. Crate & Responsibility Topology

| Crate | Core Responsibilities | Canonical vs Rebuildable |
|---|---|---|
| `orraea-foundation` | Immutable BC1 5-table core + 13 Governance/Typed/Lifeboat tables + Schema v4 rebuildable representation tables (`representation_generation`, `contextual_entry`, `numerical_vector_entry`), ACL checks, perspective/temporal filtering | Authoritative Canonical Core (18 immutable tables) + Derived Views (3 tables) |
| `orraea-recall` | `RecallRequest`/`RecallPacket` (`v2`) contracts, query planner (`planner`), unified pre-candidate organ adapters (`organs`), `phoenix-embed-wire` client (`plug`), index lifecycle builder (`index`), `RRF` + correspondence (`confluence`), dynamic `ContextWeaver` (`weaver`), and `ContextEnvironment` (`environment`) | Stateless/Derived Acquisition & Assembly Engine |
| `orraea-arena` | Integrated Section 28 application tours (`tours`) + firewall-verified `PHXLMW01`/`PHXLMG01` `LongMemEval-S` 5-arm benchmark harness (`longmemeval`) + release CLI `orraea_recall_arena` | Verification & Evaluation Instrumentation |

## 3. End-to-End Execution Pipeline

1. **Authentication & Domain Boundary (`execute_recall`)**: Verifies `actor.domain_id == req.domain_id` upfront and checks active domain role on every database call (`check_domain_read_access`).
2. **Native Query Preparation (`planner::prepare_query`)**: Preserves `original_query`, distinguishes explicit caller parameters (`families`, `identities`, `temporal`) from soft `QueryHint` items, parses ISO (`YYYY-MM-DD` and `YYYY/MM/DD`) and relative dates (`yesterday`, `last week`, `last month`) anchored to `reference_time_unix_ms`, and expands temporal cues without silently imposing hard restrictions when ambiguous.
3. **Pre-Candidate Eligibility (`DatabaseRepresentationExt`)**: Enforces domain membership, `access_tier` (`domain_shared`, `private`, `sealed`), head & revision access consistency, `AccessPolicy` (`CurrentOnly` vs `AllowHistorical`), `branch_id`, `families`, Foxglove `epistemic_layer` / `holder_id` / `max_disclosure_ordinal`, and temporal bounds **before** any organ scores or ranks a record.
4. **Cooperating Acquisition Organs (`organs::gather_all_organs`)**: Runs `DirectRecord`, `TemporalIndex` / Foxglove perspective, `ContextualLexical` (multi-resolution BM25F over active `LexicalContext` generation, with automatic `RawSourceFallback` when missing, stale, or lagging), `NumericalPlug` (optional external `phoenix-embedd.exe` via `phoenix-embed-wire` + 4-bit TQ4 shortlist + exact `f32` refinement), `RegisteredGraph` (`memory_relation` bounded traversal), optional `LifeboatCapsule` continuity injection, and optional `PharosExact` external gateway bridge (`the-joining-gateway.exe --reality`).
5. **Confluence & Obligation Checks (`confluence::fuse_and_reconcile`)**: Applies Reciprocal Rank Fusion (`1 / (k + rank)`, default `k = 60.0`), merges multi-organ hits onto `(domain, local_id, revision_id, span_start, span_end)` without collapsing distinct equal-content resources (`attempt-01` vs `attempt-02`), and evaluates `AcquisitionObligation` satisfaction.
6. **Context Weaving (`weaver::weave_context`)**: Re-verifies ACL & currentness per `(domain_id, local_id, revision_id)` immediately before payload materialization, merges overlapping/adjacent byte intervals (`max_gap = 64`), enforces `OutputBudget` (`max_items`, `max_bytes`, `max_estimated_tokens`, `per_source_limit`, `per_family_limit`), computes `StageLossMetrics`, assigns honest `RecallCompleteness`, and emits `ContinuationToken` when items are deferred.

## 4. Separation of Responsibilities & Boundaries

- **Derived Organ Invariant**: `orraea-recall` never promotes `Lifecycle::Proposed` to `Verified` or `Governing`, never bypasses ACLs via derived tables, and never mutates the 18 canonical Bedrock/Foundation tables.
- **Process Isolation**: External numerical embeddings run over named pipe `phoenix-embed-wire` (`phoenix-embedd.exe`), and optional Pharos/Reality acquisition runs via stdio JSON-RPC (`the-joining-gateway.exe --reality`). When either external process is unavailable, `execute_recall` completes deterministically with explicit `RecallCompleteness::PartialOrganUnavailable` provenance.
