# ORRÆA · Engineering Backlog (Updated Post-Block III)

## Completed in Engineering Block II (`The Architecture of Recall`)
- **Unified Native Recall Engine (`crates/orraea-recall`)**: Delivered `RecallRequest`/`RecallPacket` (`v2`), native query planner (`planner`), unified pre-candidate eligibility boundary across all 18 families + 6 Foxglove layers, `ContextualLexical` BM25F + raw fallback (`organs`), live `The Plug` 4-bit TQ4 + exact shortlist refinement (`plug`), `RRF` + correspondence (`confluence`), dynamic `ContextWeaver` (`weaver`), and read-only RLM-style `ContextEnvironment` (`environment`).
- **Schema v4 Representation Lifecycle (`crates/orraea-foundation`)**: Added rebuildable `representation_generation`, `contextual_entry`, and `numerical_vector_entry` tables with automatic `v1/v2/v3 -> v4` migrations.

## Completed in Engineering Block III (`The Living Mind`)
- **Schema v5 Operational Maintenance Foundation (`crates/orraea-foundation`)**: Added `dependency_edge`, `maintained_artifact_state`, `maintenance_job`, and `functional_execution_receipt` with verified `v1/v2/v3/v4 -> v5` migrations (`25` tables, `26` triggers, `27` indexes) and `can_actor_write` domain enforcement.
- **Native Living Mind Engine (`crates/orraea-mind`)**: Delivered `LivingMindFacade` integrating deterministic observation consolidation (`consolidate.rs`), OR-of-AND living evidence + cycle detection + negative absence predicates + full-recompute oracle verification (`evidence.rs`), domain-templated Mental Atlas `KnowledgeView` lifecycle with fail-closed staleness & `orraea-recall` integration (`atlas.rs`, `weaver.rs`), capability descriptors & CAS-reused native execution (`functional.rs`), and experiential failure preservation, task/obligation lifecycles, Lifeboat persona continuity, and watermarked bounded maintenance + crash recovery (`continuity.rs`).
- **Verification Harness (`crates/orraea-arena`)**: Delivered release `orraea_living_mind_arena` verifying all Section 42 Scenarios (`A..K`: `11/11`) and Section 43 focused workloads (`8/8`, `external_model_calls = 0`) alongside exact `LongMemEval-S` (`500` cases) CUDA regression parity.

## Items Deferred to Subsequent Engineering Blocks
1. **Live Production Cutover & Data Migration Utilities**: Authorized batch importers from live Kammi V3 (`kammid`), Scientist Notebook V1 (`kammi-notebook-store`), and Foxglove exports under separate owner sign-off, emitting auditable `legacy_identity` mapping receipts without fabricating custody.
2. **External Daemon Scheduling Service**: Wiring OS/daemon timers to invoke `maintenance_tick` continuously in live background host processes (`the-joining-gateway.exe` / server loop).
3. **Full Bi-Temporal & Reality Living Graph Bridge Activation**: Permanent live host router wiring between canonical `orraea-foundation` databases and frozen `the-joining-gateway.exe --reality` Reality graph generations over persistent policies.
4. **Cross-Machine Isolated Resolver Federation**: Signed transport protocol for `external_reference.resolver_id` resolution across physically separated SQLite deployments.
5. **Interactive Capsule Diff & Three-Way Merge UI**: Fine-grained continuity item reconciliation tooling for collaborative `capsule_merge` workflows.
6. **Optional Downstream Generative Reader Integration & Prompt Harness**: Connecting an external reader LLM to `RecallPacket::context_blocks` / `ContextEnvironment` when end-to-end QA synthesis (beyond deterministic/embedding retrieval & context delivery) is commissioned.
