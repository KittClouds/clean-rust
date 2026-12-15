# ORRÆA · Lifeboat Continuity Integration

**Implementation:** [organs.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/organs.rs), [weaver.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/weaver.rs), [tours.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-arena/src/tours.rs)

## 1. Resuming Directly Into Native Acquisition

Passing `OutputProfile::LifeboatResume { capsule: RecordRef }` causes `gather_all_organs` to load the ACL-checked capsule via `db.capsule_read(actor, capsule)`:
- Attaches `capsule_resume: Some(StoredCapsule)` into `RecallPacket`, preserving `persona_profile`, `project_orientation`, `execution_state`, `checkpoints`, `attached_sessions`, and `items` without stripping `ContinuityItemCategory` or `ContinuityEpistemicStatus`.
- Emits a prioritized `AcquisitionOrgan::LifeboatCapsule` anchor candidate (`fused_rrf_score` priority) while simultaneously querying `ContextualLexical`, `NumericalPlug`, and `RegisteredGraph` in the owning domain.

## 2. Non-Governing Separation Preserved

Working decisions, open questions, and active hypotheses from a Lifeboat capsule remain explicitly attributed (`AcquisitionOrgan::LifeboatCapsule`, `Lifecycle` preserved from the canonical capsule revision). Recalling a Lifeboat capsule never mutates Bedrock records and never promotes working notes into verified custody evidence (`tour_4_agent_memory_and_lifeboat` and `foxglove_perspective_layers_and_lifeboat_resume_integration`).
