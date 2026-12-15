# ORRÆA · Maintenance Job, Watermark & Recovery Contract

**Implementation:** [continuity.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/continuity.rs) (`maintenance_enqueue`, `maintenance_tick`, `maintenance_recover_uncertain`, `maintenance_list`)

---

## 1. Bounded Execution & Watermark CAS

- **Enqueue (`maintenance_enqueue`)**: Deduplicates by `idempotency_key` inside `maintenance_job` (`Pending` state), storing bounded `MaintenanceOperationKind` bindings (`ClaimRevalidation`, `ViewRefresh`, `SourceIngestionReconcile`, `CapabilityReceiptVerify`).
- **Tick (`maintenance_tick`)**:
  - Enforces `max_jobs` budget (`skipped_budget` counts deferred work cleanly).
  - Supports optimistic `expected_watermark_unix_ms` CAS (failing closed with `MindError::StaleConflict` on concurrent watermark drift).
  - Advances watermark monotonically upon `Completed` execution and emits an immutable Bedrock `Operational::Receipt` (`orraea/maintenance-receipt/v1`).

## 2. Interruption & Crash Recovery (`Scenario J`)

- Any job left in `MaintenanceJobStatus::Running` from a dead worker (or encountering an interrupted pre-commit boundary such as `simulate_crash_before_commit_job_id`) is explicitly surfaced as **`MaintenanceJobStatus::UncertainSideEffect`** — never masked as clean completion.
- Operator/caller recovery via `maintenance_recover_uncertain(db, actor, job_id, requeue_idempotent)` explicitly requeues idempotent operations (`Pending`) or halts non-idempotent ones (`Cancelled`).
