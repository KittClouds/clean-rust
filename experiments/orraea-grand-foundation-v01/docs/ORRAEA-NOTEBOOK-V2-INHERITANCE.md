# ORRÆA · Scientist Notebook V2 Inheritance

## 1. Inherited Contracts from `kammi-notebook-store`

From `program-infrastructure/kammi-link-v01/crates/kammi-notebook-store/src/schema.rs`:
- `notebook_entries` & `notebook_revisions` (compare-and-swap revisions, author ownership, checkpoints, `tags_json`, `edit_reason`)
- `notebook_annotations` (non-mutating peer annotations targeting a specific `(note_id, revision)`)
- `notebook_links` & `notebook_feedback`
- `notebook_revocations` & `access_tier` (`private`, `domain_shared`, `sealed`)

## 2. Native ORRÆA Representation

In `orraea-foundation`:
- **Working Notes & Proposals:** `DomainKind::ScientistNotebook` with `Family::Collaborative` (`NotebookEntry`, `Annotation`, `Proposal`, `Review`, `Obligation`).
- **Compare-and-Swap Revisions:** Handled via `expected_current_revision_id` in `RecordMutation`, rejecting concurrent stale writes with `DatabaseError::StaleRevision`.
- **Non-Mutating Peer Annotations:** Peer critiques publish as separate `CollaborativeKind::Annotation` records linked to the target revision (`MemoryRelationInput` `annotates`) owned by the reviewer principal, leaving the author's original note unmutated.
- **Sharing, Unsharing, Revocation & Archival:**
  - `AccessTier::Private` restricts reads exclusively to `owner_principal_id`.
  - Transitioning a note from `Private -> DomainShared` grants domain peers read access.
  - Unsharing (`DomainShared -> Private`) immediately blocks peer reads on **both current and historical revisions** (`authorize_read_for_key` checks both heads).
  - `AccessTier::Sealed` restricts read/write strictly to `MemberRole::Custodian`.
- **Authoring Authority Separation:** Notebook entries remain `Lifecycle::Working` or `Proposed` unless promoted by an authorized custodian with evidence — preventing working notes from silently becoming canonical scientific authority.
