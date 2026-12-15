# ORRÆA · Justification Contract

**Implementation:** [evidence.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/evidence.rs)

---

## 1. OR-of-AND Conjunctive Justification Groups

Each `JustificationGroupInput` constitutes one disjunctive branch linked to a Claim (`DependencyRole::Alternative`), while every premise inside the group (`PremiseBindingInput`), cited claim, and `NegativeDependencySpec` acts as an `AND` conjunct:

- A justification group **holds** (`holds == true`) iff:
  1. Every `PremiseBindingInput` resolves to an accessible non-withdrawn/non-rejected/non-superseded revision (respecting `PinMode::ImmutableRevision` vs `PinMode::CurrentHead`).
  2. Every `cited_claims` target claim evaluates to `EvidentialState::Supported`.
  3. Every `NegativeDependencySpec` evaluates to `NegativeAbsenceState::VerifiedAbsent`.
- Multiple justifications attached to a Claim allow **disjunctive backup support**: retracting evidence `E1` in group `J1` preserves `EvidentialState::Supported` whenever independent alternative group `J2(E2)` still holds (verified in Scenario C).

## 2. Cycle & Role Distinction

- Circular claim dependencies are rejected eagerly inside `evidence_attach` via reachability search (`claim_reaches_target`), raising `MindError::JustificationCycle`.
- Dependency edges preserve distinct semantic roles (`Consumed`, `Cited`, `Retrieved`, `Presented`, `Required`, `Optional`, `Alternative`, `NegativeAbsence`).
- `PinMode::ImmutableRevision` detects head drift immediately; `PinMode::CurrentHead` tracks current revision transitions and propagates invalidation cleanly.
