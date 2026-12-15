# ORRÆA · Chat Capsule Resume & Expansion Guide

## 1. Resume Philosophy

A `ResumePackage` equips a successor conversation session with working persona, intellectual dispositions, project orientation, current execution state, latest checkpoint, continuity items, and verified source pointers — without asserting continuity of the underlying language model instance (`model_instance_continuity_asserted = false`).

## 2. Budgeted Packing & Essential Protection

When `CapsuleResumeRequest::max_bytes` is specified:
1. **Essential Core Always Retained:** `persona_profile`, `project_orientation`, `execution_state`, `Core` items, unresolved `Obligation` items, and explicitly requested `expand_item_ids` are placed in the essential set and are **never silently truncated**.
2. **Deterministic Deferral:** If serialized `ResumePackage` size exceeds `max_bytes`, optional `detail` fields are trimmed first (setting `detail_omitted = true`), followed by deferring optional items in order `Transient -> Reference -> Active` into `omitted_items` with explicit `reason = "byte_budget_deferred"`.
3. **Budget Overflow Disclosure:** If even the minimal essential core exceeds `max_bytes`, `budget_respected = false` and an explicit warning is appended instead of silently dropping core continuity.

## 3. On-Demand Expansion & Live Permission Revalidation

- **On-Demand Expansion:** Pass `expand_item_ids` to include full `detail` payloads and reference excerpts for selected items, or set `expand_references = true` (`reference_excerpt_bytes`).
- **Live ACL & Currency Check:** Every `RecordRef` attached to a continuity item is re-checked against live DB ACLs and current resource heads during `capsule_resume`:
  - `CurrentAuthorized`: matches current head and caller holds read permission.
  - `StaleRevision`: target revision differs from current head (populates `current_revision_id` for authorized callers).
  - `SupersededOrWithdrawn`: target revision lifecycle is `Withdrawn`, `Superseded`, or `Rejected`.
  - `Unavailable`: returned when target was deleted, inaccessible, cross-domain grant was revoked, or current revision became `Private`/`Sealed` — with `title = None`, `lifecycle = None`, `current_revision_id = None`, and `expanded_excerpt = None` so **zero protected metadata leaks**.

## 4. Consumer Integration Hooks (Hermes, RLM, Agent Runtimes)

Agent runtimes call `DatabaseContinuityExt::capsule_resume` at session startup (`max_bytes: Some(16_384)` default), display any `warnings` (abrupt prior termination, stale/unavailable refs), inject `persona_profile` + `items` purely as non-authoritative collaboration memory, and call `capsule_checkpoint` / `capsule_update` at milestones.
