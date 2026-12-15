# ORRÆA · Procedure Memory Contract

**Implementation:** [functional.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/functional.rs) (`procedure_register`, `procedure_read`, `ProcedureSpec`, `ProcedureStep`)

---

## 1. Bounded Declarative Procedures

Procedures are stored as `FamilyData::Functional { kind: FunctionalKind::Procedure, ... }` (`orraea/procedure-spec/v1`), recording an inspectable ordered list of `ProcedureStep` entries:

```rust
pub struct ProcedureStep {
    pub step_id: String,
    pub capability_ref: RecordRef,
    pub expected_schema_tag: String,
    pub halt_on_failure: bool,
}
```

## 2. Caller-Explicit Invocation

Procedures declare dependency compatibility expectations (`dependencies: Vec<String>`, `authorization_policy: "explicit_caller_invocation_required"`), never implicitly spawning background loops or arbitrary external processes on read.
