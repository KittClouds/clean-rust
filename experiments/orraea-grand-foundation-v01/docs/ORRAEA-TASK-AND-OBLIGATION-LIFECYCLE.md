# ORRÆA · Long-Horizon Task & Obligation Lifecycle

**Implementation:** [continuity.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/continuity.rs)

---

## 1. Operations & Revision Audit Trail

Every task revision is persisted immutably as `FamilyData::Collaborative { kind: CollaborativeKind::Obligation, ... }` (`orraea/task-obligation/v1`) with optimistic CAS (`expected_current_revision_id`):

- `task_create`, `task_activate`, `task_attach_dependency`, `task_register_blocker`, `task_checkpoint`, `task_complete`, `task_fail`, `task_suspend`, `task_resume`, `task_cancel`, `task_read`, `task_history`.

## 2. Integrity Invariants

1. **Blocker Guard:** `task_complete` fails closed with `MindError::StaleConflict` whenever any unresolved `TaskBlocker` remains attached; checkpoints explicitly resolve named blockers (`resolve_blocker_ids`).
2. **Stale Dependency Check:** `task_resume` re-evaluates all attached `TaskDependencySpec`s (`PinMode::ImmutableRevision` drift, `Withdrawn`/`Rejected`/`Superseded`, or inaccessible dependencies) and sets `can_proceed = false` when any dependency drifted (`Scenario H`).
3. **Explicit Cancellation Reason:** `task_cancel` rejects empty reasons and records `Lifecycle::Withdrawn` while preserving the full prior revision chain in `task_history`.
4. **Reverse Dependency Propagation:** Task dependencies are registered in `dependency_edge`, making obligations first-class dependents of upstream artifacts.
