# ORRÆA · Addendum 01 · Chat Capsule Contract ("The Lifeboat")

## 1. Purpose

Chat Capsules (Lifeboats) preserve intellectual, collaborative, and working-persona continuity across ephemeral agent chat sessions without degenerating into raw conversation transcript dumps. They are versioned, project-owned memory resources implementing the 18th logical family: **`Family::Continuity`**.

## 2. Schema & Representation (`continuity.rs`, `extension_schema.sql`)

- **Physical & Canonical Storage:** Stored as BC1 immutable `revision` payloads (`schema_id = "orraea/capsule-v1"`, `format_id = "application/vnd.orraea.capsule+json"`) paired with `typed_record` (`family = 'continuity'`), `capsule_index`, and `capsule_session_binding`.
- **Project Ownership & Multiplicity:** Every `CapsuleDocument` names an explicit `project_id`, `domain_id`, `curator_principal_id`, and `collaborator_principals`. Multiple independent capsules may coexist under one `project_id`.
- **Persona & Orientation (`PersonaProfile`, `ExecutionState`):**
  - Captures communication style, intellectual dispositions, agent role, responsibilities, working identity, project orientation, current focus, active branch, open questions, and next actions.
- **Typed Continuity Items (`ContinuityItem`):**
  - **Categories (`ContinuityItemCategory`):** `AccumulatedKnowledge`, `ActiveHypothesis`, `Disagreement`, `Decision`, `NegativeResult`, `OpenQuestion`, `Obligation`, `ExecutionState`, `NextAction`, `CollaborationHistory`, `SourceReference`.
  - **Epistemic Status (`ContinuityEpistemicStatus`):** `ObservedFact`, `Hypothesis`, `Speculation`, `PersonalInterpretation`.
  - **Retention Classes (`RetentionClass`):** `Core`, `Active`, `Reference`, `Transient`.
  - **References:** Exact `RecordRef` pointers to Library & Notebook resources and optional `external_reference_ids` for isolated databases.

## 3. Non-Authority & Governance Guarantees

1. **Non-Governing Continuity:** `Family::Continuity` records cannot enter `Lifecycle::Verified` or `Lifecycle::Governing` (`validate_record` rejects such attempts).
2. **Untrusted Data vs Host/ACL Control:** `ResumePackage` explicitly sets:
   - `authority_disposition = "non_governing_working_continuity"`
   - `model_instance_continuity_asserted = false`
   - `can_grant_permissions = false`
   - `can_override_host_instructions = false`
   Capsule contents can never grant permissions, authorize execution, or override host policy.
3. **Domain & Foxglove Isolation:** Domain ACLs, collaborator lists, access tiers (`Private`, `DomainShared`, `Sealed`), and Foxglove dedicated isolation apply to every capsule read, list, update, resume, fork, merge, and archive operation.
