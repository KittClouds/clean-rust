# ORRÆA · Capability Registry Specification

**Implementation:** [functional.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/functional.rs)

---

## 1. `CapabilityRegistration` Contract

Capabilities persist inside canonical Bedrock as `FamilyData::Functional { kind: FunctionalKind::Capability, ... }` (`orraea/capability-descriptor/v1`) containing:
- `local_id`, `revision_id`, `operation_id`, `implementation_id`, `version`
- `native_op: NativeOperationKind` (`ManifestIntegrityVerify | DerivedReportBuild | ClaimRevalidationOp | ViewRefreshOp`)
- `access_tier: AccessTier` (`DomainShared | Private | Sealed`)
- `allowed_domain_scopes: Vec<String>`
- `side_effect_class: SideEffectClass` (`PureReadOnly | DerivedDomainWrite | ExternalUncertain`)
- `reusable: bool`
- `input_schema_tag`, `output_schema_tag`, `known_limitations`

## 2. Read-Only vs Mutating Enforcement

In `capability_check`, capabilities classified as `SideEffectClass::DerivedDomainWrite` validate caller domain write permissions (`DatabaseMindExt::can_actor_write` requiring `Owner | Custodian | Editor | Agent`). `Reader` principals are rejected cleanly with `CapabilityCheckOutcome::Unauthorized` / `FunctionalExecStatus::Denied` without emitting spurious partial artifacts.
