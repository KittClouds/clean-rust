# PH-05 · Cooperative Circuits, Isolation Bridge & Bounded Scheduler

**Campaign:** `pharos-ph05-confluence-v01`  
**Implementation:** [`circuits.rs`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-confluence/src/circuits.rs), [`scheduler.rs`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-confluence/src/scheduler.rs), [`numerical_bridge.rs`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-confluence/src/numerical_bridge.rs), [`worker-fb/src/main.rs`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/worker-fb/src/main.rs)

---

## 1. Cooperative Circuits (0–VI)

1. **Circuit 0 (`circuit_direct_exact`) — Direct Path Preservation:** Handles `ObligationKind::RegisteredIdentity` with `direct_revision`. Invokes only `PharosExact` (`acquire_conserved_in_source`), bypassing GENESIS, Graph, First Breath, Structural NFA, and Approximate Lev without cross-organ tax (`1` organ invocation).
2. **Circuit I (`circuit_genesis_to_pharos`) — GENESIS -> Pharos:** Queries GENESIS `LexicalLayer` top-`limit` candidate doc IDs, enforces `revalidate_resource_currentness` (`PermissionCheckStage::BeforeRead`) **before** recording `RankedHint`s or exposing resource IDs into downstream seeds, and optionally qualifies via Three Eyes (`acquire_conserved_three_eyes_in_source`: Exact -> Thompson Structural -> Selective OSA Approximate).
3. **Circuit II (`circuit_pharos_to_genesis_and_reverse`) — Pharos <-> GENESIS & Batched Reverse:** Runs single-pass multi-identity [`occurrences_for_identities`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-lexicon/src/conservation.rs#L863) with shared `EphemeralOccurrenceCache` to produce a sound `CandidateSuperset`, while optionally projecting canonical/alias query terms to GENESIS under permission gating (`PermissionCheckStage::BeforeEnumeration`).
4. **Circuit III (`circuit_pharos_graph_to_pharos`) — Pharos -> Graph -> Pharos:** Uses `MaProvider` + `memory_ascent_graph::walk` over registered BC1 `DependsOn`/`Supersedes` edges (`SameEntity` only when explicitly authorized; `Supports`/`Contradicts` rejected by `LineageAutomaton`). Reached revisions are re-verified via BC1 (`circuit_direct_exact` or `resolve_verified_interval_authorized`, leaving `observed_identity: None` if the target contains no registered identity match).
5. **Circuit IV/V (`circuit_numerical_and_pharos_qualify`) — First Breath <-> Pharos:** Checks `NumericalSpaceId` pin compatibility, enumerates denied revisions, invokes `ph05-numerical-worker` (`acquire` with budget clamped to active `rows` when known -> `resolve`), verifies byte + SHA-256 equality directly against BC1 (`Bc1SourceProvider`), and inspects hits via Pharos (`circuit_direct_exact`), preserving geometric-similarity vs registered-identity separation. `STRICT_INTEGRITY_RETAINED__OPTIMIZATION_DEFERRED` holds on permission-filtered approximate scans.
6. **Circuit VI (`compose_witnesses`) — Compound Evidence Composition:** Groups complementary cross-organ `ConfluenceWitness`es by `(resource_id, revision_id)` with exact pairwise `CoordinateRelation` matrices and complete provenance DAGs without fabricating cross-organ scalar confidence scores.

---

## 2. First Breath Isolation Bridge (`blake3` Cargo Lock Resolution)

Protected `dragonfly-chrysalis` pins `blake3 = "=1.8.9"`, whereas protected `memory-ascent-vector` and `phoenix-turboquant-owned` pin `blake3 = "=1.8.2"`. Rather than mutating protected lockfiles or crates, Confluence runs `memory_ascent_vector::wire::handle_frame` inside [`worker-fb/src/main.rs`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/worker-fb/src/main.rs) (`ph05-numerical-worker.exe`) over synchronous newline-delimited JSON stdin/stdout frames against the shared SQLite path, and records every IPC roundtrip in `ComputationalLedger::worker_roundtrip_ns` (`C_transfer`).

---

## 3. Bounded Selective Scheduler & Deduplication

- **Arms Supported:** `SingleOrgan(OrganId)` (Arm A), `IndependentUnion` (Arm B), `FixedSequential` (Arm C), `SelectiveTyped` (Arm D), and `EqualInfoUnified` (Arm E), plus `sham_shuffle_hints` ablation control.
- **Full-Key Request Deduplication (`RequestDedupKey`):** Hashes `(organ, obligation, population_digest, query_digest, generation_digest, profile_digest, access_context_digest, read_policy)` so repeated sub-requests within a plan never re-run (`repeated_invocations_avoided`).
- **Explicit Termination Reasons (`SchedulerStopReason`):** `AllObligationsSatisfied`, `BudgetReached`, `Cancelled`, `PolicyStopped`, `CycleGuardTriggered`.
