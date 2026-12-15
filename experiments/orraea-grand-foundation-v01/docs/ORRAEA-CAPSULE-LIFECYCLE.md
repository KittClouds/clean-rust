# ORRÆA · Chat Capsule Lifecycle & Native Operations

All 10 native operations are exposed via `DatabaseContinuityExt` (`crates/orraea-foundation/src/memory/capsule.rs`) backed by atomic SQLite transactions, SHA-256 content addressing, idempotency keys, and compare-and-swap revision control.

## 1. Operation Surface

| Operation | Semantics | Concurrency & Auth Guarantees |
|---|---|---|
| `capsule_create` | Initializes an `Active` capsule bound to `project_id`, `domain_id`, `curator_principal_id`, and optional initial `CapsuleSession`. | Fails if resource exists or principal lacks `write` scope. |
| `capsule_list` | Enumerates current heads filtered by `domain_id`, optional `project_id`, optional `status`, up to bounded `limit`. | Checks membership & `read` scope *before* enumerating (no count leak). |
| `capsule_read` / `capsule_read_current` | Retrieves exact or current revision, decodes & SHA-256 verifies `CapsuleDocument`. | Re-checks current and historical ACLs. |
| `capsule_update` | Autonomous curation by curator/collaborators: updates persona, orientation, execution state, collaborators, sessions, or upserts items. | CAS (`expected_current_revision_id`) rejects stale concurrent updates (`DatabaseError::StaleRevision`). |
| `capsule_checkpoint` | Records an immutable `CapsuleCheckpointRecord` + session state (`Active`, `Detached`, `AbruptlyTerminated`). | Guarantees clean recovery to the latest committed checkpoint; unsaved chat buffer is explicitly never claimed recovered. |
| `capsule_prune` | Selective growth management: condenses verbose details into verified `RecordRef` pointers (`condense_items`), retires items with rationale (`retire_items`), drops `Transient` items (`drop_transient_ids`). | Refuses accidental drops of `Core`, protected, or unresolved `Obligation` items; historical revisions remain intact; underlying Library/Notebook sources are never deleted. |
| `capsule_resume` | Constructs complete or byte-budgeted `ResumePackage` with live reference revalidation. | See [`ORRAEA-CAPSULE-RESUME-GUIDE.md`](./ORRAEA-CAPSULE-RESUME-GUIDE.md). |
| `capsule_fork` | Branches a new independent capsule from a readable revision, tagging items `inherited_from` and emitting a `forked_from` `memory_relation`. | Preserves parent snapshot untouched. |
| `capsule_merge` | Integrates items from `source_capsule` into `target_key` at `expected_target_revision_id`, emitting `merged_from` `memory_relation`. | Rejects implicit overwrites when both branches edited an item differently unless explicit `MergeConflictResolution` (`KeepTarget` / `TakeSource`) is supplied. |
| `capsule_archive` | Transitions `status` to `Archived` with recorded rationale. | Blocks further mutating updates while keeping read, resume, and fork available to authorized principals. |

## 2. Autonomous Curation Without Per-Step Owner Bottleneck

Agents with domain `MemberRole::Agent` (`write` scope) who are the capsule curator or listed in `collaborator_principals` maintain capsules autonomously across sessions without requiring separate owner approvals for each update, checkpoint, prune, fork, merge, or archive. Owners and Custodians retain oversight and membership revocation control at the domain boundary.
