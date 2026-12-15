# ORRÆA · Lifeboat & Chat Capsule Continuity Integration

**Implementation:** [continuity.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/continuity.rs) (`lifeboat_recruit_continuity`, `LifeboatRecruitmentReport`)

---

## 1. Integrated Continuity Package

`lifeboat_recruit_continuity(db, actor, &CapsuleResumeRequest)` bridges Bedrock `DatabaseContinuityExt::capsule_resume` with Living Mind state in one ACL-enforced inspection (`1144 us` in Arena Scenario `I`):

1. Loads the authorized `ResumePackage` (`CapsuleDocument`, `PersonaProfile`, `ExecutionState`, `latest_checkpoint`, bounded items).
2. Recruits non-terminal `TaskStatePayload` obligations scoped to the capsule's `project_id` and re-evaluates dependency currentness.
3. Checks `db.list_stale_maintained_artifacts` for stale maintained views visible to `actor` (`AccessTier::DomainShared` or `owner == actor.principal_id`).
4. Reports active warnings without altering or overwriting authored `PersonaProfile` (`communication_style`, `intellectual_dispositions`, `agent_role`, `responsibilities`, `working_identity`).

## 2. Authenticity Guarantee

`ResumePackage::model_instance_continuity_asserted` remains strictly `false`: ORRAEA restores structured collaborator persona, obligations, and provenance rather than claiming shared weights or conversational selfhood.
