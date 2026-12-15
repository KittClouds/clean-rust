# ORRÆA · Functional Memory Architecture (`III-E`)

**Implementation:** [functional.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/functional.rs), [mind_storage.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/mind_storage.rs)

---

## 1. Separated Concerns

Functional Memory enforces strict architectural separation between four distinct phases before any execution runs:

1. **Discovery (`capability_resolve`)**: Retrieves registered `Family::Functional` descriptors matching a query via `orraea-recall` (`OutputProfile::Inspection`, lexical-only).
2. **Applicability & Authorization (`capability_check`)**:
   - Checks `Lifecycle` (`Withdrawn`/`Rejected` -> `Unavailable`).
   - Checks `allowed_domain_scopes` & `SideEffectClass::DerivedDomainWrite` via `db.can_actor_write` -> `Unauthorized`.
   - Checks `input_schema_tag == expected_schema_tag` -> `Incompatible`.
   - Verifies caller read access over every cited input revision before certifying `ApplicableAndAuthorized`.
3. **Bounded Native Execution (`capability_invoke`)**: Only allowlisted `NativeOperationKind` variants execute (`ManifestIntegrityVerify`, `DerivedReportBuild`, `ClaimRevalidationOp`, `ViewRefreshOp`); arbitrary shell or code injection is structurally impossible.
4. **CAS-Keyed Artifact Reuse**: Queries `functional_execution_receipt` keyed by `(domain_id, capability_id, capability_version, implementation_id, input_digest, dependency_digest, reusable=1, status='succeeded')` with SQL-enforced `AccessTier` checks before executing.

## 2. Measured Reuse Economy

- Fresh execution (`capability_fresh_exec_us`): `4054 us` (`ExecutionDisposition::ExecutedFresh`)
- Cached reuse (`capability_reused_exec_us`): `1028 us` (`ExecutionDisposition::ReusedCached`, **~3.9x** speedup returning identical pinned `output_ref`)
- Modifying any input revision mutates `input_digest`, automatically bypassing stale cached outputs (`Scenario F`).
