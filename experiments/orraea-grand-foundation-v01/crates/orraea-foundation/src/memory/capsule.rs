use std::collections::{BTreeMap, HashSet};

use rusqlite::params;

use crate::{
    Database, DatabaseError, continuity::*, memory::DatabaseMemoryExt, records::*,
};

use super::support::*;
use super::write::authorize_read;

pub trait DatabaseContinuityExt {
    fn capsule_create(
        &mut self,
        actor: &RequestActor,
        req: &CapsuleCreateRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError>;
    fn capsule_list(
        &self,
        actor: &RequestActor,
        req: &CapsuleListRequest,
    ) -> Result<Vec<CapsuleSummary>, DatabaseError>;
    fn capsule_read(
        &self,
        actor: &RequestActor,
        capsule: &RecordRef,
    ) -> Result<StoredCapsule, DatabaseError>;
    fn capsule_read_current(
        &self,
        actor: &RequestActor,
        key: &RecordKey,
    ) -> Result<StoredCapsule, DatabaseError>;
    fn capsule_update(
        &mut self,
        actor: &RequestActor,
        req: &CapsuleUpdateRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError>;
    fn capsule_checkpoint(
        &mut self,
        actor: &RequestActor,
        req: &CapsuleCheckpointRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError>;
    fn capsule_prune(
        &mut self,
        actor: &RequestActor,
        req: &CapsulePruneRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError>;
    fn capsule_resume(
        &self,
        actor: &RequestActor,
        req: &CapsuleResumeRequest,
    ) -> Result<ResumePackage, DatabaseError>;
    fn capsule_fork(
        &mut self,
        actor: &RequestActor,
        req: &CapsuleForkRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError>;
    fn capsule_merge(
        &mut self,
        actor: &RequestActor,
        req: &CapsuleMergeRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError>;
    fn capsule_archive(
        &mut self,
        actor: &RequestActor,
        req: &CapsuleArchiveRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError>;
}

impl DatabaseContinuityExt for Database {
    fn capsule_create(
        &mut self,
        actor: &RequestActor,
        req: &CapsuleCreateRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError> {
        let mut doc = req.document.clone();
        validate_capsule_doc(&doc)?;
        if doc.status != CapsuleStatus::Active {
            return Err(invalid("new chat capsules must begin in active status"));
        }
        if let Some(session) = &req.initial_session {
            upsert_session(&mut doc.attached_sessions, session.clone());
        }
        publish_capsule_revision(
            self,
            actor,
            &req.key,
            None,
            &req.revision_id,
            req.access_tier,
            &req.title,
            &doc,
            vec![],
            None,
            &req.commit_id,
            &req.idempotency_key,
        )
    }

    fn capsule_list(
        &self,
        actor: &RequestActor,
        req: &CapsuleListRequest,
    ) -> Result<Vec<CapsuleSummary>, DatabaseError> {
        validate_actor(actor)?;
        if actor.domain_id != req.domain_id || req.limit == 0 || req.limit > 10_000 {
            return Err(DatabaseError::PermissionDenied(
                "capsule listing requires the authenticated domain and a 1..=10000 bound".into(),
            ));
        }
        require_role_conn(
            &self.conn,
            &actor.principal_id,
            &req.domain_id,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Reader,
                MemberRole::Agent,
            ],
        )?;
        require_scope_conn(&self.conn, &actor.principal_id, &req.domain_id, "read")?;
        let status_str = req.status.map(CapsuleStatus::as_str);
        let mut stmt = self.conn.prepare(
            "SELECT t.local_id,c.revision_id,c.project_id,c.curator_principal_id,c.capsule_status,t.access_tier,t.owner_principal_id,t.title,c.item_count,c.checkpoint_count
             FROM capsule_index c
             JOIN resource r ON r.resource_id=c.resource_id AND r.current_revision_id=c.revision_id
             JOIN typed_record t ON t.resource_id=c.resource_id AND t.revision_id=c.revision_id
             WHERE c.domain_id=?1 AND (?2 IS NULL OR c.project_id=?2) AND (?3 IS NULL OR c.capsule_status=?3)
             ORDER BY t.local_id LIMIT ?4",
        )?;
        let rows = stmt.query_map(
            params![
                req.domain_id,
                req.project_id.as_deref(),
                status_str,
                req.limit as i64
            ],
            |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, String>(4)?,
                    row.get::<_, String>(5)?,
                    row.get::<_, String>(6)?,
                    row.get::<_, String>(7)?,
                    row.get::<_, i64>(8)?,
                    row.get::<_, i64>(9)?,
                ))
            },
        )?;
        let mut out = Vec::new();
        for row in rows {
            let v = row?;
            match authorize_read(&self.conn, actor, &req.domain_id, &v.5, &v.6) {
                Ok(()) => {}
                Err(DatabaseError::PermissionDenied(_)) => continue,
                Err(err) => return Err(err),
            }
            out.push(CapsuleSummary {
                key: RecordKey::new(&req.domain_id, v.0),
                revision_id: v.1,
                project_id: v.2,
                curator_principal_id: v.3,
                status: CapsuleStatus::parse(&v.4)
                    .ok_or_else(|| invalid("unknown stored capsule status"))?,
                access_tier: parse_access(&v.5)?,
                title: v.7,
                item_count: v.8.max(0) as usize,
                checkpoint_count: v.9.max(0) as usize,
            });
        }
        Ok(out)
    }

    fn capsule_read(
        &self,
        actor: &RequestActor,
        capsule: &RecordRef,
    ) -> Result<StoredCapsule, DatabaseError> {
        let rec = self.read_record(actor, capsule)?;
        decode_stored_capsule(rec)
    }

    fn capsule_read_current(
        &self,
        actor: &RequestActor,
        key: &RecordKey,
    ) -> Result<StoredCapsule, DatabaseError> {
        let rec = self.read_current(actor, key)?;
        decode_stored_capsule(rec)
    }

    fn capsule_update(
        &mut self,
        actor: &RequestActor,
        req: &CapsuleUpdateRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError> {
        let cur = load_expected_for_mutation(
            self,
            actor,
            &req.key,
            &req.expected_current_revision_id,
        )?;
        let mut doc = cur.document;
        if let Some(p) = &req.persona_profile {
            doc.persona_profile = p.clone();
        }
        if let Some(ori) = &req.project_orientation {
            doc.project_orientation = ori.clone();
        }
        if let Some(exec) = &req.execution_state {
            doc.execution_state = exec.clone();
        }
        for c in &req.add_collaborators {
            validate_id("collaborator principal", c)?;
            if !doc.collaborator_principals.contains(c) {
                doc.collaborator_principals.push(c.clone());
            }
        }
        if !req.remove_collaborators.is_empty() {
            doc.collaborator_principals
                .retain(|c| !req.remove_collaborators.contains(c));
        }
        for item in &req.upsert_items {
            upsert_continuity_item(&mut doc.items, item.clone())?;
        }
        for session in &req.session_updates {
            upsert_session(&mut doc.attached_sessions, session.clone());
        }
        validate_capsule_doc(&doc)?;
        publish_capsule_revision(
            self,
            actor,
            &req.key,
            Some(&req.expected_current_revision_id),
            &req.revision_id,
            req.access_tier.unwrap_or(cur.access_tier),
            req.title.as_deref().unwrap_or(&cur.title),
            &doc,
            vec![],
            None,
            &req.commit_id,
            &req.idempotency_key,
        )
    }

    fn capsule_checkpoint(
        &mut self,
        actor: &RequestActor,
        req: &CapsuleCheckpointRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError> {
        validate_id("checkpoint_id", &req.checkpoint_id)?;
        let cur = load_expected_for_mutation(
            self,
            actor,
            &req.key,
            &req.expected_current_revision_id,
        )?;
        let mut doc = cur.document;
        if let Some(exec) = &req.execution_state {
            doc.execution_state = exec.clone();
        }
        if let Some(session) = &req.session {
            upsert_session(&mut doc.attached_sessions, session.clone());
        }
        doc.execution_state.latest_checkpoint_id = Some(req.checkpoint_id.clone());
        doc.checkpoints.push(CapsuleCheckpointRecord {
            checkpoint_id: req.checkpoint_id.clone(),
            revision_id: req.revision_id.clone(),
            commit_id: req.commit_id.clone(),
            label: req.label.clone(),
            summary: req.summary.clone(),
            session_id: req.session.as_ref().map(|s| s.session_id.clone()),
            unsaved_state_note: req.unsaved_state_note.clone(),
        });
        publish_capsule_revision(
            self,
            actor,
            &req.key,
            Some(&req.expected_current_revision_id),
            &req.revision_id,
            cur.access_tier,
            &cur.title,
            &doc,
            vec![],
            Some(req.checkpoint_id.as_str()),
            &req.commit_id,
            &req.idempotency_key,
        )
    }

    fn capsule_prune(
        &mut self,
        actor: &RequestActor,
        req: &CapsulePruneRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError> {
        let cur = load_expected_for_mutation(
            self,
            actor,
            &req.key,
            &req.expected_current_revision_id,
        )?;
        let mut doc = cur.document;

        for rule in &req.condense_items {
            if rule.rationale.trim().is_empty() || rule.preserve_references.is_empty() {
                return Err(invalid(
                    "condensing a continuity item requires a rationale and preserved source references",
                ));
            }
            let item = doc
                .items
                .iter_mut()
                .find(|i| i.item_id == rule.item_id)
                .ok_or_else(|| invalid(format!("unknown continuity item {}", rule.item_id)))?;
            if item.is_protected_from_drop() {
                return Err(invalid(format!(
                    "protected, core, or unresolved obligation item {} cannot be condensed into reference-only form without explicit retirement",
                    rule.item_id
                )));
            }
            item.summary = rule.condensed_summary.clone();
            item.detail = None;
            item.retention_class = RetentionClass::Reference;
            for r in &rule.preserve_references {
                if !item.references.contains(r) {
                    item.references.push(r.clone());
                }
            }
            item.rationale = Some(rule.rationale.clone());
        }

        for ret in &req.retire_items {
            if ret.rationale.trim().is_empty() {
                return Err(invalid(
                    "explicit continuity retirement requires a non-empty rationale",
                ));
            }
            let item = doc
                .items
                .iter_mut()
                .find(|i| i.item_id == ret.item_id)
                .ok_or_else(|| invalid(format!("unknown continuity item {}", ret.item_id)))?;
            item.retired = true;
            item.protected = false;
            item.retirement_rationale = Some(ret.rationale.clone());
        }

        if !req.drop_transient_ids.is_empty() {
            let drop_set: HashSet<&str> = req.drop_transient_ids.iter().map(String::as_str).collect();
            for item in &doc.items {
                if drop_set.contains(item.item_id.as_str())
                    && (item.is_protected_from_drop()
                        || item.retention_class != RetentionClass::Transient)
                {
                    return Err(invalid(format!(
                        "cannot accidentally drop protected, core, unresolved obligation, or non-transient item {}",
                        item.item_id
                    )));
                }
            }
            doc.items
                .retain(|item| !drop_set.contains(item.item_id.as_str()));
        }

        validate_capsule_doc(&doc)?;
        publish_capsule_revision(
            self,
            actor,
            &req.key,
            Some(&req.expected_current_revision_id),
            &req.revision_id,
            cur.access_tier,
            &cur.title,
            &doc,
            vec![],
            None,
            &req.commit_id,
            &req.idempotency_key,
        )
    }

    fn capsule_resume(
        &self,
        actor: &RequestActor,
        req: &CapsuleResumeRequest,
    ) -> Result<ResumePackage, DatabaseError> {
        let cap = self.capsule_read(actor, &req.capsule)?;
        let doc = cap.document;
        let expand_set: HashSet<&str> =
            req.expand_item_ids.iter().map(String::as_str).collect();

        let mut essential = Vec::new();
        let mut optional = Vec::new();
        for item in &doc.items {
            let expanded = expand_set.contains(item.item_id.as_str());
            let mut refs = Vec::with_capacity(item.references.len());
            for rr in &item.references {
                refs.push(revalidate_reference(
                    self,
                    actor,
                    rr,
                    req.expand_references || expanded,
                    req.reference_excerpt_bytes,
                )?);
            }
            let view = ResumeItemView {
                item_id: item.item_id.clone(),
                category: item.category,
                epistemic_status: item.epistemic_status,
                retention_class: item.retention_class,
                summary: item.summary.clone(),
                detail_included: if expanded || item.retention_class == RetentionClass::Core {
                    item.detail.clone()
                } else {
                    None
                },
                detail_omitted: item.detail.is_some()
                    && !(expanded || item.retention_class == RetentionClass::Core),
                rationale: item.rationale.clone(),
                protected: item.protected,
                retired: item.retired,
                retirement_rationale: item.retirement_rationale.clone(),
                inherited_from: item.inherited_from.clone(),
                references: refs,
                external_reference_ids: item.external_reference_ids.clone(),
            };
            if item.is_protected_from_drop() || expanded {
                essential.push(view);
            } else {
                optional.push(view);
            }
        }

        // Deterministic eviction order for optional items when max_bytes is tight:
        // keep Active -> Reference -> Transient, evicting Transient first.
        let mut omitted_items = Vec::new();
        let mut pkg = build_resume_package(
            req.capsule.clone(),
            &doc,
            [essential.clone(), optional.clone()].concat(),
            omitted_items.clone(),
            req.max_bytes,
        )?;
        if let Some(budget) = req.max_bytes
            && pkg.estimated_bytes > budget
        {
            // Keep Core/essential summaries, strip non-Core details first, then evict Transient -> Reference -> Active from optional.
            for idx in 0..essential.len() {
                if pkg.estimated_bytes <= budget {
                    break;
                }
                if essential[idx].detail_included.is_some()
                    && essential[idx].retention_class != RetentionClass::Core
                    && !expand_set.contains(essential[idx].item_id.as_str())
                {
                    essential[idx].detail_included = None;
                    essential[idx].detail_omitted = true;
                    pkg = build_resume_package(
                        req.capsule.clone(),
                        &doc,
                        [essential.clone(), optional.clone()].concat(),
                        omitted_items.clone(),
                        req.max_bytes,
                    )?;
                }
            }
            optional.sort_by_key(|i| match i.retention_class {
                RetentionClass::Transient => 0u8,
                RetentionClass::Reference => 1u8,
                RetentionClass::Active => 2u8,
                RetentionClass::Core => 3u8,
            });
            let mut kept_optional = Vec::new();
            let mut candidates = optional;
            while pkg.estimated_bytes > budget && !candidates.is_empty() {
                let dropped = candidates.remove(0);
                omitted_items.push(OmittedContinuityItem {
                    item_id: dropped.item_id,
                    category: dropped.category,
                    retention_class: dropped.retention_class,
                    epistemic_status: dropped.epistemic_status,
                    reason: "byte_budget_deferred".into(),
                });
                let combined = [essential.clone(), candidates.clone()].concat();
                pkg = build_resume_package(
                    req.capsule.clone(),
                    &doc,
                    combined,
                    omitted_items.clone(),
                    req.max_bytes,
                )?;
            }
            kept_optional.extend(candidates);
            let combined = [essential, kept_optional].concat();
            pkg = build_resume_package(
                req.capsule.clone(),
                &doc,
                combined,
                omitted_items,
                req.max_bytes,
            )?;
        }
        Ok(pkg)
    }

    fn capsule_fork(
        &mut self,
        actor: &RequestActor,
        req: &CapsuleForkRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError> {
        if req.rationale.trim().is_empty() {
            return Err(invalid("forking a capsule requires a rationale"));
        }
        let source = self.capsule_read(actor, &req.source)?;
        let mut doc = source.document;
        doc.capsule_id = req.target_key.local_id.clone();
        doc.status = CapsuleStatus::Active;
        doc.archive_rationale = None;
        if let Some(c) = &req.curator_principal_id {
            doc.curator_principal_id = c.clone();
        } else {
            doc.curator_principal_id = actor.principal_id.clone();
        }
        doc.forked_from = Some(CapsuleLineageRef {
            capsule: req.source.clone(),
            relation_kind: "forked_from".into(),
            rationale: req.rationale.clone(),
        });
        doc.attached_sessions.clear();
        if let Some(session) = &req.initial_session {
            upsert_session(&mut doc.attached_sessions, session.clone());
        }
        for item in &mut doc.items {
            if item.inherited_from.is_none() {
                item.inherited_from = Some(req.source.clone());
            }
        }
        let rel = if req.source.key.domain_id == actor.domain_id {
            vec![MemoryRelationInput {
                relation_id: format!("fork:{}:{}", req.commit_id, req.target_key.local_id),
                relation_kind: "forked_from".into(),
                from: RecordRef {
                    key: req.target_key.clone(),
                    revision_id: req.target_revision_id.clone(),
                },
                to: req.source.clone(),
                rationale: req.rationale.clone(),
            }]
        } else {
            vec![]
        };
        publish_capsule_revision(
            self,
            actor,
            &req.target_key,
            None,
            &req.target_revision_id,
            source.access_tier,
            req.title.as_deref().unwrap_or(&source.title),
            &doc,
            rel,
            None,
            &req.commit_id,
            &req.idempotency_key,
        )
    }

    fn capsule_merge(
        &mut self,
        actor: &RequestActor,
        req: &CapsuleMergeRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError> {
        if req.rationale.trim().is_empty() {
            return Err(invalid("merging capsules requires a rationale"));
        }
        let target = load_expected_for_mutation(
            self,
            actor,
            &req.target_key,
            &req.expected_target_revision_id,
        )?;
        let source = self.capsule_read(actor, &req.source_capsule)?;
        let mut doc = target.document;
        let include_set: Option<HashSet<&str>> = req
            .include_item_ids
            .as_ref()
            .map(|v| v.iter().map(String::as_str).collect());
        let resolution_map: BTreeMap<&str, MergeResolutionChoice> = req
            .conflict_resolutions
            .iter()
            .map(|r| (r.item_id.as_str(), r.choice))
            .collect();

        for src_item in &source.document.items {
            if let Some(filter) = &include_set
                && !filter.contains(src_item.item_id.as_str())
            {
                continue;
            }
            let mut inherited = src_item.clone();
            if inherited.inherited_from.is_none() {
                inherited.inherited_from = Some(req.source_capsule.clone());
            }
            if let Some(pos) = doc.items.iter().position(|t| t.item_id == inherited.item_id) {
                let tgt = &doc.items[pos];
                let differs = tgt.summary != inherited.summary
                    || tgt.detail != inherited.detail
                    || tgt.category != inherited.category
                    || tgt.epistemic_status != inherited.epistemic_status;
                if differs {
                    match resolution_map.get(inherited.item_id.as_str()) {
                        Some(MergeResolutionChoice::KeepTarget) => {}
                        Some(MergeResolutionChoice::TakeSource) => {
                            doc.items[pos] = inherited;
                        }
                        None => {
                            return Err(invalid(format!(
                                "capsule merge conflict on item {} requires explicit MergeConflictResolution",
                                inherited.item_id
                            )));
                        }
                    }
                }
            } else {
                doc.items.push(inherited);
            }
        }
        doc.merged_from.push(CapsuleLineageRef {
            capsule: req.source_capsule.clone(),
            relation_kind: "merged_from".into(),
            rationale: req.rationale.clone(),
        });

        let rel = if req.source_capsule.key.domain_id == actor.domain_id {
            vec![MemoryRelationInput {
                relation_id: format!("merge:{}:{}", req.commit_id, req.new_target_revision_id),
                relation_kind: "merged_from".into(),
                from: RecordRef {
                    key: req.target_key.clone(),
                    revision_id: req.new_target_revision_id.clone(),
                },
                to: req.source_capsule.clone(),
                rationale: req.rationale.clone(),
            }]
        } else {
            vec![]
        };
        publish_capsule_revision(
            self,
            actor,
            &req.target_key,
            Some(&req.expected_target_revision_id),
            &req.new_target_revision_id,
            target.access_tier,
            &target.title,
            &doc,
            rel,
            None,
            &req.commit_id,
            &req.idempotency_key,
        )
    }

    fn capsule_archive(
        &mut self,
        actor: &RequestActor,
        req: &CapsuleArchiveRequest,
    ) -> Result<CapsuleWriteReceipt, DatabaseError> {
        if req.rationale.trim().is_empty() {
            return Err(invalid("archiving a capsule requires a rationale"));
        }
        let cur = load_expected_for_mutation(
            self,
            actor,
            &req.key,
            &req.expected_current_revision_id,
        )?;
        let mut doc = cur.document;
        doc.status = CapsuleStatus::Archived;
        doc.archive_rationale = Some(req.rationale.clone());
        publish_capsule_revision(
            self,
            actor,
            &req.key,
            Some(&req.expected_current_revision_id),
            &req.revision_id,
            cur.access_tier,
            &cur.title,
            &doc,
            vec![],
            None,
            &req.commit_id,
            &req.idempotency_key,
        )
    }
}

fn validate_capsule_doc(doc: &CapsuleDocument) -> Result<(), DatabaseError> {
    validate_id("capsule_id", &doc.capsule_id)?;
    validate_id("project_id", &doc.project_id)?;
    validate_id("curator_principal_id", &doc.curator_principal_id)?;
    let mut item_ids = HashSet::with_capacity(doc.items.len());
    for item in &doc.items {
        validate_id("continuity item_id", &item.item_id)?;
        if !item_ids.insert(&item.item_id) {
            return Err(invalid(format!(
                "duplicate continuity item_id {}",
                item.item_id
            )));
        }
    }
    Ok(())
}

fn upsert_session(list: &mut Vec<CapsuleSession>, next: CapsuleSession) {
    if let Some(pos) = list.iter().position(|s| s.session_id == next.session_id) {
        list[pos] = next;
    } else {
        list.push(next);
    }
}

fn upsert_continuity_item(
    list: &mut Vec<ContinuityItem>,
    next: ContinuityItem,
) -> Result<(), DatabaseError> {
    validate_id("continuity item_id", &next.item_id)?;
    if let Some(pos) = list.iter().position(|i| i.item_id == next.item_id) {
        if list[pos].is_protected_from_drop() && !next.retired && !next.is_protected_from_drop() {
            return Err(invalid(format!(
                "cannot silently strip protection from item {} without explicit retirement",
                next.item_id
            )));
        }
        list[pos] = next;
    } else {
        list.push(next);
    }
    Ok(())
}

fn decode_stored_capsule(rec: StoredRecord) -> Result<StoredCapsule, DatabaseError> {
    if !matches!(rec.envelope.family_data, FamilyData::Continuity { .. }) {
        return Err(DatabaseError::TypedRecordIntegrity(
            "referenced record does not belong to the continuity family".into(),
        ));
    }
    let doc: CapsuleDocument = serde_json::from_slice(&rec.payload).map_err(|e| {
        DatabaseError::TypedRecordIntegrity(format!("corrupt capsule payload: {e}"))
    })?;
    Ok(StoredCapsule {
        key: rec.key,
        revision_id: rec.revision_id,
        lifecycle: rec.envelope.lifecycle,
        access_tier: rec.envelope.access_tier,
        title: rec.envelope.title,
        document: doc,
        created_commit_id: rec.created_commit_id,
        created_unix_ms: rec.created_unix_ms,
        payload_digest: rec.payload_digest,
    })
}

fn load_expected_for_mutation(
    db: &Database,
    actor: &RequestActor,
    key: &RecordKey,
    expected_revision: &str,
) -> Result<StoredCapsule, DatabaseError> {
    if key.domain_id != actor.domain_id {
        return Err(DatabaseError::PermissionDenied(
            "capsule writes must originate in the authenticated request domain".into(),
        ));
    }
    let current = db
        .get_resource(&key.physical_id())?
        .ok_or(DatabaseError::TypedRecordNotFound)?;
    if current.current_revision_id != expected_revision {
        return Err(DatabaseError::StaleRevision {
            resource_id: key.physical_id(),
            expected: Some(expected_revision.to_owned()),
            actual: Some(current.current_revision_id),
        });
    }
    let cap = db.capsule_read(
        actor,
        &RecordRef {
            key: key.clone(),
            revision_id: expected_revision.to_owned(),
        },
    )?;
    if cap.document.status == CapsuleStatus::Archived {
        return Err(invalid("archived capsule cannot be mutated"));
    }
    let role = require_role_conn(
        &db.conn,
        &actor.principal_id,
        &key.domain_id,
        &[
            MemberRole::Owner,
            MemberRole::Custodian,
            MemberRole::Editor,
            MemberRole::Agent,
        ],
    )?;
    require_scope_conn(&db.conn, &actor.principal_id, &key.domain_id, "write")?;
    let authorized_collaborator = cap.document.curator_principal_id == actor.principal_id
        || cap
            .document
            .collaborator_principals
            .contains(&actor.principal_id)
        || matches!(role, MemberRole::Owner | MemberRole::Custodian);
    if !authorized_collaborator {
        return Err(DatabaseError::PermissionDenied(
            "principal is neither capsule curator, listed collaborator, nor domain owner/custodian"
                .into(),
        ));
    }
    Ok(cap)
}

#[allow(clippy::too_many_arguments)]
fn publish_capsule_revision(
    db: &mut Database,
    actor: &RequestActor,
    key: &RecordKey,
    expected_current_revision_id: Option<&str>,
    revision_id: &str,
    access_tier: AccessTier,
    title: &str,
    doc: &CapsuleDocument,
    relations: Vec<MemoryRelationInput>,
    checkpoint_id: Option<&str>,
    commit_id: &str,
    idempotency_key: &str,
) -> Result<CapsuleWriteReceipt, DatabaseError> {
    let payload = serde_json::to_vec(doc).map_err(|e| invalid(e.to_string()))?;
    let kind = ContinuityKind::ChatCapsule;
    let latest_session = doc
        .attached_sessions
        .iter()
        .find(|s| s.state == SessionBindingState::Active)
        .map(|s| s.session_id.clone());
    let summary = format!(
        "project={} status={} items={} checkpoints={} focus={}",
        doc.project_id,
        doc.status.as_str(),
        doc.items.len(),
        doc.checkpoints.len(),
        doc.execution_state.current_focus
    );
    let change = TypedChangeSet {
        commit_id: commit_id.to_owned(),
        idempotency_key: idempotency_key.to_owned(),
        records: vec![RecordMutation {
            key: key.clone(),
            revision_id: revision_id.to_owned(),
            expected_current_revision_id: expected_current_revision_id.map(str::to_owned),
            format_id: CAPSULE_FORMAT_ID.into(),
            schema_id: CAPSULE_SCHEMA_ID.into(),
            payload,
            envelope: RecordEnvelope {
                schema_version: 1,
                lifecycle: Lifecycle::Working,
                access_tier,
                owner_principal_id: doc.curator_principal_id.clone(),
                branch_id: doc.execution_state.active_branch.clone(),
                title: title.to_owned(),
                family_data: FamilyData::Continuity {
                    kind,
                    project_id: doc.project_id.clone(),
                    capsule_id: doc.capsule_id.clone(),
                    curator_principal_id: doc.curator_principal_id.clone(),
                    session_id: latest_session,
                    checkpoint_id: checkpoint_id.map(str::to_owned),
                    parent_capsule: doc.forked_from.as_ref().map(|f| f.capsule.clone()),
                    status: doc.status.as_str().to_owned(),
                    summary,
                },
                authority_evidence: None,
                authority_rationale: None,
            },
            source_bindings: vec![],
            temporal_coordinates: vec![],
        }],
        relations,
        cross_domain_grants: vec![],
        external_references: vec![],
        legacy_mappings: vec![],
    };
    let receipt = db.publish(actor, &change)?;
    Ok(CapsuleWriteReceipt {
        key: key.clone(),
        revision_id: revision_id.to_owned(),
        commit_id: receipt.commit_id,
        replayed: receipt.replayed,
        item_count: doc.items.len(),
        checkpoint_count: doc.checkpoints.len(),
    })
}

fn revalidate_reference(
    db: &Database,
    actor: &RequestActor,
    reference: &RecordRef,
    expand: bool,
    excerpt_bytes: usize,
) -> Result<ResolvedRefView, DatabaseError> {
    match db.read_record(actor, reference) {
        Ok(stored) => {
            let current_rev = db
                .get_resource(&reference.key.physical_id())?
                .map(|r| r.current_revision_id);
            let status = if matches!(
                stored.envelope.lifecycle,
                Lifecycle::Withdrawn | Lifecycle::Superseded | Lifecycle::Rejected
            ) {
                ResolvedRefStatus::SupersededOrWithdrawn
            } else if current_rev.as_deref() != Some(reference.revision_id.as_str()) {
                ResolvedRefStatus::StaleRevision
            } else {
                ResolvedRefStatus::CurrentAuthorized
            };
            let expanded_excerpt = if expand && excerpt_bytes > 0 {
                let take = stored.payload.len().min(excerpt_bytes);
                let mut end = take;
                while end > 0 && std::str::from_utf8(&stored.payload[..end]).is_err() {
                    end -= 1;
                }
                if end > 0 {
                    Some(
                        String::from_utf8_lossy(&stored.payload[..end])
                            .into_owned(),
                    )
                } else {
                    None
                }
            } else {
                None
            };
            Ok(ResolvedRefView {
                referenced: reference.clone(),
                status,
                current_revision_id: current_rev,
                title: Some(stored.envelope.title),
                lifecycle: Some(stored.envelope.lifecycle),
                expanded_excerpt,
            })
        }
        Err(DatabaseError::PermissionDenied(_)) | Err(DatabaseError::TypedRecordNotFound) => {
            // Do NOT leak title, lifecycle, current revision, or existence on unavailable/revoked/private references.
            Ok(ResolvedRefView {
                referenced: reference.clone(),
                status: ResolvedRefStatus::Unavailable,
                current_revision_id: None,
                title: None,
                lifecycle: None,
                expanded_excerpt: None,
            })
        }
        Err(other) => Err(other),
    }
}

fn build_resume_package(
    capsule: RecordRef,
    doc: &CapsuleDocument,
    items: Vec<ResumeItemView>,
    omitted_items: Vec<OmittedContinuityItem>,
    max_bytes: Option<usize>,
) -> Result<ResumePackage, DatabaseError> {
    let mut warnings = Vec::new();
    let stale_refs = items
        .iter()
        .flat_map(|i| i.references.iter())
        .filter(|r| matches!(r.status, ResolvedRefStatus::StaleRevision))
        .count();
    let unavail_refs = items
        .iter()
        .flat_map(|i| i.references.iter())
        .filter(|r| matches!(r.status, ResolvedRefStatus::Unavailable))
        .count();
    let withdrawn_refs = items
        .iter()
        .flat_map(|i| i.references.iter())
        .filter(|r| matches!(r.status, ResolvedRefStatus::SupersededOrWithdrawn))
        .count();
    if stale_refs > 0 {
        warnings.push(format!("{stale_refs} referenced resource(s) point to a superseded revision"));
    }
    if withdrawn_refs > 0 {
        warnings.push(format!("{withdrawn_refs} referenced resource(s) are withdrawn or superseded"));
    }
    if unavail_refs > 0 {
        warnings.push(format!("{unavail_refs} referenced resource(s) are unavailable or unauthorized"));
    }
    if doc
        .attached_sessions
        .iter()
        .any(|s| s.state == SessionBindingState::AbruptlyTerminated)
    {
        warnings.push(
            "a prior attached session terminated abruptly; recovered from latest committed checkpoint (unsaved conversation state is not claimed)".into(),
        );
    }

    let mut pkg = ResumePackage {
        capsule,
        project_id: doc.project_id.clone(),
        curator_principal_id: doc.curator_principal_id.clone(),
        status: doc.status,
        persona_profile: doc.persona_profile.clone(),
        project_orientation: doc.project_orientation.clone(),
        execution_state: doc.execution_state.clone(),
        latest_checkpoint: doc.checkpoints.last().cloned(),
        attached_sessions: doc.attached_sessions.clone(),
        items,
        omitted_items,
        warnings,
        estimated_bytes: 0,
        max_bytes,
        budget_respected: true,
        authority_disposition: "non_governing_working_continuity".into(),
        model_instance_continuity_asserted: false,
        can_grant_permissions: false,
        can_override_host_instructions: false,
    };
    let size = serde_json::to_vec(&pkg)
        .map_err(|e| invalid(e.to_string()))?
        .len();
    pkg.estimated_bytes = size;
    if let Some(budget) = max_bytes {
        pkg.budget_respected = size <= budget;
        if !pkg.budget_respected {
            pkg.warnings.push(
                "essential continuity records exceeded max_bytes and were preserved without silent truncation".into(),
            );
        }
    }
    Ok(pkg)
}
