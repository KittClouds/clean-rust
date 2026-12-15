# ORRÆA · Engineering Block III · The Living Mind (Construction III-B through III-F)

**Classification:** Direct product engineering  
**Immediate Predecessor Commit:** `56c4170b2993795a3206b972dc234ecb092b3864`  
**Branch:** `codex/orraea-grand-foundation-v01`  
**Schema Version:** `5` (additive operational tables over preserved immutable Bedrock + v4 tables)  
**Primary Crates:** `crates/orraea-foundation`, `crates/orraea-recall`, `crates/orraea-mind`, `crates/orraea-arena`

---

## 1. Purpose & Architecture

Engineering Block III equips ORRÆA with a deterministic, non-LLM-dependent memory maintenance and operational lifecycle engine (**The Living Mind**), exposed coherently through [LivingMindFacade](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/lib.rs):

| Construction Part | Module | Core Responsibilities |
|---|---|---|
| **III-B · The Consolidator** | [consolidate.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/consolidate.rs) | Deterministic observation correspondence (`Duplicate`, `Restatement`, `AdditionalWitness`, `Refinement`, `Supersession`, `Withdrawal`, `Conflict`, `Unresolved`, `Unavailable`) without mutating raw source bytes |
| **III-C · Living Evidence** | [evidence.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/evidence.rs) | OR-of-AND justification groups, cycle rejection, 4-state `EvidentialState`, transitive reverse dependency closure revalidation, negative absence predicates, independent full-recompute oracle |
| **III-D · Mental Atlas** | [atlas.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/atlas.rs) | Domain-scoped maintained views (`ScientificLibraryCampaign`, `ScientistNotebookWorkspace`, `FoxglovePerspectiveView`, `AgentMemoryProfile`, `LifeboatProjectView`) with fail-closed `view_read` and [weaver.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/weaver.rs) integration |
| **III-E · Functional Memory** | [functional.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/functional.rs) | Typed capability descriptors, separated discovery/compatibility/ACL checks, allowlisted native execution (`ManifestIntegrityVerify`, `DerivedReportBuild`, `ClaimRevalidationOp`, `ViewRefreshOp`), CAS-keyed reuse |
| **III-F · Continuity Engine** | [continuity.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/continuity.rs) | Experiential failure-preserving records, multi-revision task/obligation lifecycle, Lifeboat persona-preserving continuity recruitment, watermarked bounded maintenance ticks & crash recovery |

---

## 2. Schema v5 Physical Foundation

Defined in [schema.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/schema.rs), [extension_schema.sql](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/extension_schema.sql), [mind_storage.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/mind_storage.rs), and [store.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/store.rs):
- Preserves all **18** immutable canonical Bedrock tables and **3** Schema v4 representation tables.
- Adds **4** operational maintenance tables (`dependency_edge`, `maintained_artifact_state`, `maintenance_job`, `functional_execution_receipt`) and **6** indexed lookup structures (`25` total tables, `26` triggers, `27` indexes, `0` SQL views).
- Automatic idempotent schema upgrades validated across `v1 -> v5`, `v2 -> v5`, `v3 -> v5`, and `v4 -> v5` in [lifeboat_continuity.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/tests/lifeboat_continuity.rs).

---

## 3. Non-Negotiable Safety Invariants Preserved

1. **Zero LLM Mandatory Dependency:** All Block III maintenance runs offline in Rust (`external_model_calls = 0` in [ORRAEA-III-INTEGRATED-TOURS-RECEIPT.json](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/docs/ORRAEA-III-INTEGRATED-TOURS-RECEIPT.json)).
2. **Evidence / Authority Separation:** Consolidated observations, maintained views, and experiential lessons remain `Lifecycle::Proposed` unless explicitly promoted via Custody workflows.
3. **Zero Protected Leakage:** Domain ACLs (`AccessTier::DomainShared` / `Private` / `Sealed`, `can_actor_write`, Foxglove holder/disclosure caps) are enforced prior to correspondence scanning, negative checks, view materialization, functional reuse, and Lifeboat resumption.
4. **Block II Recall Preservation:** Full 500-case cleaned `LongMemEval-S` CUDA evaluation shows identical retrieval and context delivery metrics relative to `56c4170b`.
