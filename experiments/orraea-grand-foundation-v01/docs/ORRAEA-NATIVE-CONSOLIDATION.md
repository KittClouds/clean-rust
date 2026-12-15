# ORRÆA · Native Consolidation Contract (`III-B`)

**Implementation:** [consolidate.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/consolidate.rs)

---

## 1. Supported Outcomes (`ConsolidationOutcome`)

`consolidate_observation` deterministically evaluates an `ObservationInput` against caller-visible domain observations (`Family::Observation`, schema `orraea/consolidated-observation/v1`) and emits a durable `ConsolidationReceipt` (`FamilyData::Operational { kind: OperationalKind::Receipt, ... }`):

- **`NewObservation`**: No prior compatible correspondence exists for `(scope, identity_label, role, predicate, branch_id, holder_id)`.
- **`Duplicate`**: Equal normalized assertion value, polarity, modality, statement SHA-256 digest, and source witness origin.
- **`AdditionalWitness`**: Equal normalized assertion content arriving from an independent source/witness origin, linking provenance without overwriting the baseline observation.
- **`Restatement`**: Equivalent slot assertion re-expressed cleanly without conflicting polarity.
- **`Refinement`** (`ConsolidationIntent::ExplicitRefinement`): Attaches a typed `refines` relation to `target_ref` while preserving the original baseline.
- **`Supersession`** (`ExplicitCorrection` / `ExplicitSupersession`): Updates the current head revision (`expected_current_revision_id`) ONLY when no strictly later valid-time state occupies that slot; late-arriving historical reports link via `corrects_historical` without overwriting newer active state.
- **`Conflict`**: Competing polarity or distinct value over an overlapping `event_valid` interval publishes a `conflicts_with` relation and preserves both observations rather than silently discarding either.
- **`Withdrawal`** (`ExplicitWithdrawal`): Non-destructive withdrawal (`Lifecycle::Withdrawn`, `withdraws` relation) leaving cited raw `Source` records untouched.
- **`Unresolved`**: Quoted modality (`AssertionModality::Quoted`), blank referent/predicate, or `ForceUnresolved` retains a searchable `unresolved_proposal` without forced merge.
- **`Unavailable`**: Missing or unauthorized `source_ref` fails closed explicitly.

## 2. Inspection & Custody

Every call writes an inspectable receipt readable through `inspect_consolidation(db, actor, receipt_local_id)` and binds UTF-8 source coordinates via `SourceBinding` validated against raw Bedrock byte lengths.
