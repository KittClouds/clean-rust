# ORRÆA · Acquisition Eligibility and Pre-Candidate Security Boundary

**Implementation:** [representation.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/representation.rs), [organs.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/organs.rs), [weaver.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/weaver.rs)

## 1. Core Zero-Leak Invariant

Derived indexes (`contextual_entry` and `numerical_vector_entry`) **never grant authority**. Every acquisition organ executes behind the unified `DatabaseRepresentationExt` pre-candidate boundary BEFORE candidate scoring, BM25F IDF statistics, TQ4 dot-product ranking, RRF fusion, graph traversal, or budget accounting occur. Unauthorized records therefore never affect candidate counts, `StageLossMetrics`, rankings, or diagnostics.

## 2. Unified Eligibility Criteria Enforced Across Both Index & Raw Paths

1. **Domain Membership & Role Check (`require_active_domain_role`)**:
   - Verifies `actor.domain_id == req.domain_id` and checks active domain membership (`Owner`, `Custodian`, `Editor`, `Reader`, `Agent`) with `"read"` privilege. Revoking a principal immediately rejects subsequent recall calls with `DatabaseError::PermissionDenied`.
2. **Double-Bound `access_tier` Enforcement (Revision AND Current Head)**:
   - Both `query_eligible_contextual_entries` and `query_eligible_numerical_entries` enforce ACLs against BOTH the candidate revision AND `head_tr` (`resource.current_revision_id`):
     - `domain_shared`: readable by active domain readers.
     - `private`: readable **only** when `owner_principal_id == actor.principal_id`.
     - `sealed`: readable **only** when the caller holds `MemberRole::Custodian`.
3. **Currentness (`allow_non_current`)**:
   - Computed dynamically against `resource.current_revision_id = entry.revision_id`. When `AccessPolicy::CurrentOnly` is active, superseded historical revisions are excluded prior to scoring even if present in an older representation generation.
4. **Shared Perspective, Family & Temporal Gate (`passes_perspective_and_temporal_eligibility`)**:
   - Executed uniformly by both `query_eligible_contextual_entries` and `query_eligible_numerical_entries`:
     - `families` allowlist filtering;
     - `branch_id` isolation;
     - `epistemic_layer` isolation (`world_truth` restricted to `include_world_truth == true` + `Owner | Custodian`; `author_working` owner-restricted unless `include_world_truth`; `reader_disclosed` capped by `max_disclosure_ordinal`; `holder_knowledge` / `holder_belief` / `character_belief` / `character_knowledge` scoped to matching `holder_id` and `max_disclosure_ordinal`);
     - `temporal_min` / `temporal_max` overlap checks.

## 3. Defense-in-Depth Revalidation at Delivery (`weave_context`)

Right before `ContextBlock` and `SourceHandle` materialization in `weaver::weave_context`, every selected `(key, revision_id)` is re-read through `db.read_record(actor, &rec_ref)` and re-checked against `db.get_resource(...)` currentness. If a record's access tier was revoked or superseded between candidate gathering and context weaving, it is dropped cleanly before bytes leave the engine.
