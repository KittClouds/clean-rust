# ORRÆNIX · THE FOUNDRY — C078 Inheritance Audit (`INHERITANCE-AUDIT-C078-V01`)

**Commission:** `orraenix-foundry-fdr06-c07-c08-v01`  
**Qualification:** `HOLD` (`authority: proposed`, `review: exploratory_ai_only`)  
**Workspace:** `C:\code land\clean-rust\experiments\orraenix-foundry-fdr06-c07-c08-v01`

---

## 1. Located & Preserved Predecessor Implementations

Preflight located the frozen Camp 00–06 implementation at `C:\code land\clean-rust\experiments\orraenix-foundry-fdr06-v01` (`FREEZE-MANIFEST.json`, `foundry-resolution`, `foundry-graph`, `foundry-lab6`). All predecessor workspaces (`fdr02-v01`, `fdr03-v01`, `fdr04-05-v01`, `fdr06-v01`, and `C:\mafp\...\pharos-reality`) remain completely unmodified.

| Predecessor Contract | Source Location Audited | Inherited Role in C078 | Seam / Adaptation Required |
|---|---|---|---|
| **FDR-02 SourceCatalog & CatalogStore** | [api.rs:110](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr02-v01/crates/foundry-contract/src/api.rs#L110), [lib.rs:56](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr02-v01/crates/foundry-catalog/src/lib.rs#L56) | Revision binding, `read_span()`, `access_scopes` ACL cascade, `consumer_watermarks`, `downstream_events` | Closed **Seam A** (`after_event_seq` + pinned ceiling) & **Seam B** (`worktree_id IS NULL` same-gen `AccessRevoked` + live permission epoch) via read-only `GovernedCatalogObserver` without mutating frozen FDR-02. |
| **FDR-03 References & MappedPack** | [references.rs:1](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr03-v01/crates/foundry-structure/src/references.rs#L1), [storage.rs:372](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr03-v01/crates/foundry-structure/src/storage.rs#L372) | Zero-copy AST & candidate acquisition (`20B` `RelationCandidateRecord`, `28B` `ReferenceRecord`) | Closed **Seam C** by pairing `RelationCandidateRecord` + `ReferenceRecord` via `correlate_fdr03_relations_and_refs` without altering FDR-03's C-ABI pack layout. |
| **FDR-04/05 Retrieval** | [lib.rs:412](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr04-05-v01/crates/foundry-retrieval/src/lib.rs#L412) | `ActorContext` propagation & `SpanRequest` bounded acquisition pattern | Extended into 6-checkpoint governed traversal + pre-delivery revalidation (`checkpoints_passed: [bool; 6]`). |
| **FDR-06 Camps 00–06 Graph** | [adjacency.rs](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-v01/crates/foundry-graph/src/adjacency.rs), [projection.rs](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-v01/crates/foundry-graph/src/projection.rs) | `ComputationalGraph`, `12B` `CodeEdge`, `FDR06GRP` mmap pack, `StableSymbolId`, `ComputeEnvironmentKey` | Extended cleanly in `foundry-governed` (`GovernedGraph` with lazy `witness_v2` materialization & multi-witness `LogicalMultiWitnessEdge`) and `foundry-reactive-pub`. |
| **Pharos Reality (`graph.rs`, `reactive.rs`, `durable.rs`)** | [graph.rs:1428](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/graph.rs#L1428), `reactive.rs`, `durable.rs` | `EnvironmentSnapshot` / `partition_env_cache_key` pattern, bidirectional `trace_evidence`, 4+ stage permission checks, negative dependencies & durable compact generation lifecycle | Kept strictly read-only in `C:\mafp`; computational graph adopts equivalent contracts natively over CSR + mmap (`FDR06GRP`). |

---

## 2. Three Seams Diagnosed & Resolved (`foundry-governed/src/seams.rs`)

1. **Seam A — Event Pagination Loss:** Confirmed `CatalogStore::changes_since` executes `WHERE generation_id > ?1 AND generation_id <= ?2 ORDER BY event_seq ASC LIMIT ?3`. Across a `1,201`-event single generation (`limit: 64`), legacy pagination returns `64` truncated events (risking `1,137` skipped events if a consumer bumps generation). `ChangeRequestV2` (`after_event_seq`, `pinned_until_generation`, `limit`) recovered all **`1,201 / 1,201`** events cleanly across pages and `10,398 / 10,398` mixed incremental events (`0` lost).
2. **Seam B — In-Generation Null-Worktree Revocations:** Confirmed `CatalogStore::set_access_scope(..., ScopePermission::Denied)` inserts `AccessRevoked` at `generation_id = active_gen` with `worktree_id = NULL`. Legacy `changes_since(since_generation: active_gen, worktree: Some(wt))` missed it. `poll_events_v2(include_global_permission_events: true)` caught all **`110 / 110`** null-worktree revocations, and live `check_live_authorization` + `current_permission_epoch()` enforce revocations even when no event poll occurs.
3. **Seam C — Relationship-to-Occurrence Witnesses:** `correlate_fdr03_relations_and_refs` pairs `RelationCandidateRecord` with `ReferenceRecord` spans, binding all `20 / 20` repeated calls inside one function to distinct byte occurrences without mutating FDR-03 pack formats.
