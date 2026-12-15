# ORRÆA · Maintained Knowledge View Lifecycle

**Implementation:** [atlas.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/atlas.rs)

---

## 1. Operations & States

| Operation | Contract |
|---|---|
| `view_create` | Materializes sorted source-bound `ViewEntryItem`s, computes SHA-256 `input_digest`, registers `DependencyEdgeRecord` (`PinMode::CurrentHead`), and writes `MaintenanceState::Current` |
| `view_read(..., allow_stale)` | **Fail-closed:** checks `maintained_artifact_state` AND live revision/lifecycle readiness across all registered dependencies; rejects stale/withdrawn views with `MindError::StaleConflict` when `allow_stale == false` |
| `view_refresh` | Re-materializes against live state with optimistic CAS (`expected_current_revision_id` + `expected_prior_input_digest`), deactivates superseded view edges, and restores `MaintenanceState::Current` |

## 2. Measured Lifecycle Economics

From [ORRAEA-III-INTEGRATED-TOURS-RECEIPT.json](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/docs/ORRAEA-III-INTEGRATED-TOURS-RECEIPT.json) (Arena Scenario `E`):
- Initial view build (`view_initial_build_us`): `5313 us`
- Fail-closed staleness check (`view_staleness_check_us`): `377 us` (**~14.1x** cheaper than full view construction)
- Incremental refresh (`view_refresh_us`): `6581 us`
