# ORRÆA · Incremental Dependency Maintenance & Oracle Verification

**Implementation:** [evidence.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/evidence.rs), [mind_storage.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/mind_storage.rs)

---

## 1. Directed Dependency & Reverse Closure Model

Every Claim, KnowledgeView, Task, and reusable Functional Artifact registers active forward edges in `dependency_edge` (indexed via `dependency_forward`, `dependency_reverse`, and `dependency_neg_scope`).

When an upstream resource changes or is withdrawn:
1. `revalidate_affected_closure(db, actor, trigger_key, scope_tag_hint)` walks only the reachable `dependency_reverse` closure + matching `dependency_neg_scope` dependents (`visited_keys` `HashSet<RecordKey>`).
2. Reachable `claim` dependents are re-evaluated and persisted in `maintained_artifact_state`.
3. Reachable `view`, `derived_artifact`, and `capability_cache` dependents are marked `MaintenanceState::Stale` with reason provenance.

---

## 2. Independent Full-Recompute Oracle

- `full_recompute_oracle(db, actor, domain_id)` scans caller-authorized `Epistemic::Claim` nodes from scratch and compares every invalidated node against incremental `revalidate_affected_closure` (`RevalidationReceipt::oracle_agreement`).
- Measured in [ORRAEA-III-INTEGRATED-TOURS-RECEIPT.json](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/docs/ORRAEA-III-INTEGRATED-TOURS-RECEIPT.json): `oracle_agreement_rate = 1.0` (`closure_dirty_nodes = 6`, `closure_revalidation_us = 11991`, `oracle_us = 5622`).
- Note: On small fixture graphs incremental closure + inline verification compares all `6` dirty dependents; the oracle guarantees exact parity without silent drift.
