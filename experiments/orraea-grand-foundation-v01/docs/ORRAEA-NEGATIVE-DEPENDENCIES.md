# ORRÆA · Negative Dependencies Contract

**Implementation:** [evidence.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/evidence.rs) (`evaluate_negative_absence`, `NegativeDependencySpec`, `NegativeAbsenceState`)

---

## 1. Semantics of Absence Predicates

Negative dependencies track assumptions of **non-existence** (`"no matching record in scope"`), indexed by `dependency_neg_scope(domain_id, target_domain_scope, active)` so newly published scope records wake previously valid claims without full-graph scans:

| `NegativeAbsenceState` | Meaning |
|---|---|
| `VerifiedAbsent` | Caller can inspect the target scope cleanly and the active match count equals `expected_count` (typically `0`) |
| `InvalidatedByRecord` | An active authorized record matching `excluded_marker` and `scope_tag` now exists (`matches != expected_count`) |
| `IncompleteOrUnavailable` | Scope inventory is incomplete/unbuilt |
| `PermissionDenied` | Caller lacks read visibility over the scoped population (fails closed: never certifies `VerifiedAbsent`) |

## 2. Verified Behavior (Scenario D)

- In `scenario_c_and_d_living_evidence_retraction_cycles_and_negative_deps` and Arena Scenario `D`, claim `"Zero quench faults in cryostat_scope"` evaluates to `EvidentialState::Supported` (`VerifiedAbsent`).
- Publishing a matching record `"cryostat_scope detected quench-fault on coil 3"` and calling `revalidate_affected_closure(..., Some("cryostat_scope"))` transitions the dependent claim to `EvidentialState::Unknown` (`InvalidatedByRecord`) with `oracle_agreement = true`.
