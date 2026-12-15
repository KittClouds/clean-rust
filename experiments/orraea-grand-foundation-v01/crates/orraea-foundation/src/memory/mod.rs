use std::collections::HashSet;

use rusqlite::{OptionalExtension, TransactionBehavior, params};
use sha2::{Digest, Sha256};

use crate::{
    ChangeSet, Database, DatabaseError, ResourceMutation, RevisionInput, RevisionRef, records::*,
};

pub trait DatabaseMemoryExt {
    fn create_domain(&mut self, definition: &DomainDefinition) -> Result<bool, DatabaseError>;
    fn change_membership(
        &mut self,
        actor: &RequestActor,
        change: &MembershipChange,
    ) -> Result<bool, DatabaseError>;
    fn publish(
        &mut self,
        actor: &RequestActor,
        change: &TypedChangeSet,
    ) -> Result<crate::CommitReceipt, DatabaseError>;
    fn read_record(
        &self,
        actor: &RequestActor,
        reference: &RecordRef,
    ) -> Result<StoredRecord, DatabaseError>;
    fn read_current(
        &self,
        actor: &RequestActor,
        key: &RecordKey,
    ) -> Result<StoredRecord, DatabaseError>;
    fn list_records(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        family: Option<Family>,
        branch: Option<&str>,
        limit: usize,
    ) -> Result<Vec<RecordSummary>, DatabaseError>;
    fn list_records_after(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        family: Option<Family>,
        branch: Option<&str>,
        after_local_id: Option<&str>,
        limit: usize,
    ) -> Result<Vec<RecordSummary>, DatabaseError>;
    fn read_source_span(
        &self,
        actor: &RequestActor,
        target: &RecordRef,
        binding_id: &str,
    ) -> Result<Vec<u8>, DatabaseError>;
    fn narrative_as_of(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        branch_id: &str,
        reader_chapter: u64,
        limit: usize,
    ) -> Result<Vec<StoredRecord>, DatabaseError>;
    fn history(&self, actor: &RequestActor, key: &RecordKey) -> Result<Vec<String>, DatabaseError>;
    fn legacy_target(
        &self,
        actor: &RequestActor,
        source_system: &str,
        source_key: &str,
    ) -> Result<Option<RecordKey>, DatabaseError>;
    fn external_references(
        &self,
        actor: &RequestActor,
        from: &RecordRef,
    ) -> Result<Vec<StoredExternalReference>, DatabaseError>;
    fn inspect_record(
        &self,
        actor: &RequestActor,
        reference: &RecordRef,
    ) -> Result<RecordInspection, DatabaseError>;
    fn relations_from_record(
        &self,
        actor: &RequestActor,
        from: &RecordRef,
    ) -> Result<Vec<StoredMemoryRelation>, DatabaseError>;
    fn relations_to_record(
        &self,
        actor: &RequestActor,
        to: &RecordRef,
    ) -> Result<Vec<StoredMemoryRelation>, DatabaseError>;
    fn authority_history(
        &self,
        actor: &RequestActor,
        reference: &RecordRef,
    ) -> Result<Vec<AuthorityEvent>, DatabaseError>;
    fn foxglove_perspective(
        &self,
        actor: &RequestActor,
        query: &FoxglovePerspectiveQuery<'_>,
    ) -> Result<Vec<StoredRecord>, DatabaseError>;
    #[cfg(feature = "test-fault-injection")]
    fn publish_crash_before_commit(
        &mut self,
        actor: &RequestActor,
        change: &TypedChangeSet,
    ) -> Result<crate::CommitReceipt, DatabaseError>;
}

impl DatabaseMemoryExt for Database {
    fn create_domain(&mut self, d: &DomainDefinition) -> Result<bool, DatabaseError> {
        validate_id("domain", &d.domain_id)?;
        validate_id("owner principal", &d.owner_principal_id)?;
        validate_id("idempotency key", &d.idempotency_key)?;
        validate_id("commit", &d.commit_id)?;
        if d.domain_id.contains("::") || d.policy_version == 0 || d.display_name.trim().is_empty() {
            return Err(invalid(
                "domain identity, display name, or policy version is invalid",
            ));
        }
        let digest = digest_json(d)?;
        let tx = self
            .conn
            .transaction_with_behavior(TransactionBehavior::Immediate)?;
        if replay_or_record(&tx, &d.commit_id, &d.idempotency_key, &digest)? {
            tx.commit()?;
            return Ok(true);
        }
        if tx
            .query_row(
                "SELECT 1 FROM domain WHERE domain_id=?1",
                [&d.domain_id],
                |_| Ok(()),
            )
            .optional()?
            .is_some()
        {
            return Err(invalid(
                "domain exists without this idempotent creation receipt",
            ));
        }
        let domains: i64 = tx.query_row("SELECT count(*) FROM domain", [], |r| r.get(0))?;
        let dedicated: i64 = tx.query_row(
            "SELECT count(*) FROM domain WHERE isolation_mode='dedicated_database'",
            [],
            |r| r.get(0),
        )?;
        if domains > 0 && (dedicated > 0 || d.isolation == IsolationMode::DedicatedDatabase) {
            return Err(invalid(
                "dedicated-isolation domain requires its own ORRAEA database file",
            ));
        }
        ensure_principal(&tx, &d.owner_principal_id, d.owner_kind, &d.commit_id)?;
        tx.execute(
            "INSERT INTO domain(domain_id,domain_kind,display_name,isolation_mode,policy_version,created_commit_id) VALUES(?1,?2,?3,?4,?5,?6)",
            params![d.domain_id,d.kind.as_str(),d.display_name,d.isolation.as_str(),d.policy_version,d.commit_id],
        )?;
        tx.execute(
            "INSERT INTO membership_event(event_id,domain_id,principal_id,role,scopes_json,active,actor_principal_id,created_commit_id) VALUES(?1,?2,?3,'owner','[\"*\"]',1,?3,?4)",
            params![format!("{}:owner", d.commit_id),d.domain_id,d.owner_principal_id,d.commit_id],
        )?;
        tx.commit()?;
        Ok(false)
    }

    fn change_membership(
        &mut self,
        actor: &RequestActor,
        c: &MembershipChange,
    ) -> Result<bool, DatabaseError> {
        validate_actor(actor)?;
        validate_id("membership event", &c.event_id)?;
        validate_id("principal", &c.principal_id)?;
        validate_id("idempotency key", &c.idempotency_key)?;
        validate_id("commit", &c.commit_id)?;
        let digest = digest_json(c)?;
        let tx = self
            .conn
            .transaction_with_behavior(TransactionBehavior::Immediate)?;
        if replay_or_record(&tx, &c.commit_id, &c.idempotency_key, &digest)? {
            tx.commit()?;
            return Ok(true);
        }
        require_role(&tx, &actor.principal_id, &c.domain_id, &[MemberRole::Owner])?;
        ensure_principal(&tx, &c.principal_id, c.principal_kind, &c.commit_id)?;
        if !c.active && c.role == MemberRole::Owner {
            let active_owners: i64 = tx.query_row(
                "SELECT count(*) FROM membership_event m WHERE m.domain_id=?1 AND m.role='owner' AND m.active=1 AND m.event_seq=(SELECT max(x.event_seq) FROM membership_event x WHERE x.domain_id=m.domain_id AND x.principal_id=m.principal_id)",
                [&c.domain_id], |r| r.get(0))?;
            if active_owners <= 1 {
                return Err(invalid("cannot revoke the final active domain owner"));
            }
        }
        let scopes = serde_json::to_string(&c.scopes).map_err(|e| invalid(e.to_string()))?;
        tx.execute(
            "INSERT INTO membership_event(event_id,domain_id,principal_id,role,scopes_json,active,actor_principal_id,created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8)",
            params![c.event_id,c.domain_id,c.principal_id,c.role.as_str(),scopes,c.active as i64,actor.principal_id,c.commit_id],
        )?;
        tx.commit()?;
        Ok(false)
    }

    fn publish(
        &mut self,
        actor: &RequestActor,
        c: &TypedChangeSet,
    ) -> Result<crate::CommitReceipt, DatabaseError> {
        let (base, extension) = prepare_typed_change(actor, c)?;
        self.apply_change_inner(&base, Some(extension), |tx| write_extensions(tx, actor, c))
    }

    #[cfg(feature = "test-fault-injection")]
    fn publish_crash_before_commit(
        &mut self,
        actor: &RequestActor,
        c: &TypedChangeSet,
    ) -> Result<crate::CommitReceipt, DatabaseError> {
        let (base, extension) = prepare_typed_change(actor, c)?;
        self.apply_change_inner(&base, Some(extension), |tx| {
            write_extensions(tx, actor, c)?;
            std::process::abort()
        })
    }

    fn read_record(
        &self,
        actor: &RequestActor,
        reference: &RecordRef,
    ) -> Result<StoredRecord, DatabaseError> {
        validate_actor(actor)?;
        let physical = reference.key.physical_id();
        let metadata = self.conn.query_row(
            "SELECT domain_id,local_id,family,schema_version,lifecycle,access_tier,owner_principal_id,branch_id,title,family_data_json FROM typed_record WHERE resource_id=?1 AND revision_id=?2",
            params![physical,reference.revision_id], |r| Ok((r.get::<_,String>(0)?,r.get::<_,String>(1)?,r.get::<_,String>(2)?,r.get::<_,u32>(3)?,r.get::<_,String>(4)?,r.get::<_,String>(5)?,r.get::<_,String>(6)?,r.get::<_,Option<String>>(7)?,r.get::<_,String>(8)?,r.get::<_,String>(9)?)),
        ).optional()?.ok_or(DatabaseError::TypedRecordNotFound)?;
        if metadata.0 != reference.key.domain_id || metadata.1 != reference.key.local_id {
            return Err(DatabaseError::TypedRecordIntegrity(
                "domain-qualified identity disagrees with typed record".into(),
            ));
        }
        let access: Option<(String, String, String, String)> = self.conn.query_row(
            "SELECT current.access_tier,current.owner_principal_id,historical.access_tier,historical.owner_principal_id FROM resource r JOIN typed_record current ON current.resource_id=r.resource_id AND current.revision_id=r.current_revision_id JOIN typed_record historical ON historical.resource_id=r.resource_id AND historical.revision_id=?2 WHERE r.resource_id=?1",
            params![physical,reference.revision_id],
            |r| Ok((r.get(0)?,r.get(1)?,r.get(2)?,r.get(3)?)),
        ).optional()?;
        let (current_tier, current_owner, historical_tier, historical_owner) =
            access.ok_or(DatabaseError::TypedRecordNotFound)?;
        authorize_read(
            &self.conn,
            actor,
            &metadata.0,
            &current_tier,
            &current_owner,
        )?;
        authorize_read(
            &self.conn,
            actor,
            &metadata.0,
            &historical_tier,
            &historical_owner,
        )?;
        let family = parse_family(&metadata.2)?;
        let envelope: RecordEnvelope = serde_json::from_str(&metadata.9)
            .map_err(|e| DatabaseError::TypedRecordIntegrity(e.to_string()))?;
        if envelope.family_data.family() != family
            || envelope.schema_version != metadata.3
            || metadata.3 != 1
        {
            return Err(DatabaseError::TypedRecordIntegrity(
                "family/schema version mismatch".into(),
            ));
        }
        let rev = self.get_revision(&RevisionRef::new(
            physical.clone(),
            reference.revision_id.clone(),
        ))?;
        let computed: [u8; 32] = Sha256::digest(&rev.payload).into();
        if computed != rev.payload_digest {
            return Err(DatabaseError::TypedRecordIntegrity(
                "payload digest mismatch".into(),
            ));
        }
        let temporal_coordinates = load_temporal(&self.conn, &physical, &reference.revision_id)?;
        let source_bindings =
            load_visible_bindings(&self.conn, actor, &physical, &reference.revision_id)?;
        Ok(StoredRecord {
            key: RecordKey::new(metadata.0, metadata.1),
            revision_id: reference.revision_id.clone(),
            payload_digest: hex(&rev.payload_digest),
            payload: rev.payload,
            format_id: rev.format_id,
            schema_id: rev.schema_id,
            envelope: RecordEnvelope {
                schema_version: metadata.3,
                lifecycle: parse_lifecycle(&metadata.4)?,
                access_tier: parse_access(&metadata.5)?,
                owner_principal_id: metadata.6,
                branch_id: metadata.7,
                title: metadata.8,
                family_data: envelope.family_data,
                authority_evidence: envelope.authority_evidence,
                authority_rationale: envelope.authority_rationale,
            },
            created_commit_id: rev.created_commit_id,
            created_unix_ms: rev.created_unix_ms,
            temporal_coordinates,
            source_bindings,
            external_references: load_external_references(
                &self.conn,
                actor,
                &physical,
                &reference.revision_id,
            )?,
        })
    }

    fn read_current(
        &self,
        actor: &RequestActor,
        key: &RecordKey,
    ) -> Result<StoredRecord, DatabaseError> {
        let resource = self
            .get_resource(&key.physical_id())?
            .ok_or(DatabaseError::TypedRecordNotFound)?;
        self.read_record(
            actor,
            &RecordRef {
                key: key.clone(),
                revision_id: resource.current_revision_id,
            },
        )
    }

    fn list_records(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        family: Option<Family>,
        branch: Option<&str>,
        limit: usize,
    ) -> Result<Vec<RecordSummary>, DatabaseError> {
        self.list_records_after(actor, domain_id, family, branch, None, limit)
    }

    fn list_records_after(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        family: Option<Family>,
        branch: Option<&str>,
        after_local_id: Option<&str>,
        limit: usize,
    ) -> Result<Vec<RecordSummary>, DatabaseError> {
        validate_actor(actor)?;
        if actor.domain_id != domain_id || limit == 0 || limit > 10_000 {
            return Err(DatabaseError::PermissionDenied(
                "listing requires the authenticated domain and a 1..=10000 bound".into(),
            ));
        }
        let role = require_role_conn(
            &self.conn,
            &actor.principal_id,
            domain_id,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Reader,
                MemberRole::Agent,
            ],
        )?;
        require_scope_conn(&self.conn, &actor.principal_id, domain_id, "read")?;
        let is_custodian = i64::from(role == MemberRole::Custodian);
        let mut stmt = if family.is_some() {
            self.conn.prepare(
                "SELECT t.resource_id,t.local_id,t.revision_id,t.family,t.lifecycle,t.access_tier,t.owner_principal_id,t.title,t.branch_id
                 FROM typed_record t INDEXED BY typed_record_scope
                 JOIN resource r ON r.resource_id=t.resource_id AND r.current_revision_id=t.revision_id
                 WHERE t.domain_id=?1 AND t.family=?2 AND (?3 IS NULL OR t.branch_id=?3)
                   AND (?4 IS NULL OR t.local_id > ?4)
                   AND (t.access_tier='domain_shared' OR (t.access_tier='private' AND t.owner_principal_id=?5) OR (t.access_tier='sealed' AND ?6=1))
                 ORDER BY t.local_id LIMIT ?7",
            )?
        } else {
            self.conn.prepare(
                "SELECT t.resource_id,t.local_id,t.revision_id,t.family,t.lifecycle,t.access_tier,t.owner_principal_id,t.title,t.branch_id
                 FROM typed_record t
                 JOIN resource r ON r.resource_id=t.resource_id AND r.current_revision_id=t.revision_id
                 WHERE t.domain_id=?1 AND (?2 IS NULL OR t.family=?2) AND (?3 IS NULL OR t.branch_id=?3)
                   AND (?4 IS NULL OR t.local_id > ?4)
                   AND (t.access_tier='domain_shared' OR (t.access_tier='private' AND t.owner_principal_id=?5) OR (t.access_tier='sealed' AND ?6=1))
                 ORDER BY t.local_id LIMIT ?7",
            )?
        };
        let mut rows = stmt.query(params![
            domain_id,
            family.map(Family::as_str),
            branch,
            after_local_id,
            actor.principal_id,
            is_custodian,
            limit as i64
        ])?;
        let mut out = Vec::new();
        while let Some(row) = rows.next()? {
            let tier: String = row.get(5)?;
            let owner: String = row.get(6)?;
            match authorize_read(&self.conn, actor, domain_id, &tier, &owner) {
                Ok(()) => {}
                Err(DatabaseError::PermissionDenied(_)) => continue,
                Err(error) => return Err(error),
            }
            let family_text: String = row.get(3)?;
            let lifecycle: String = row.get(4)?;
            out.push(RecordSummary {
                key: RecordKey::new(domain_id, row.get::<_, String>(1)?),
                revision_id: row.get(2)?,
                family: parse_family(&family_text)?,
                lifecycle: parse_lifecycle(&lifecycle)?,
                access_tier: parse_access(&tier)?,
                title: row.get(7)?,
                branch_id: row.get(8)?,
            });
        }
        Ok(out)
    }

    fn read_source_span(
        &self,
        actor: &RequestActor,
        target: &RecordRef,
        binding_id: &str,
    ) -> Result<Vec<u8>, DatabaseError> {
        let _target_record = self.read_record(actor, target)?;
        let target_id = target.key.physical_id();
        let binding = self.conn.query_row(
            "SELECT source_resource_id,source_revision_id,byte_start,byte_end FROM source_binding WHERE binding_id=?1 AND target_resource_id=?2 AND target_revision_id=?3",
            params![binding_id,target_id,target.revision_id], |r| Ok((r.get::<_,String>(0)?,r.get::<_,String>(1)?,r.get::<_,i64>(2)?,r.get::<_,i64>(3)?)),
        ).optional()?.ok_or(DatabaseError::TypedRecordNotFound)?;
        let (domain, local) = split_physical(&binding.0)?;
        let source_ref = RecordRef {
            key: RecordKey::new(domain, local),
            revision_id: binding.1.clone(),
        };
        let source_record = self.read_record(actor, &source_ref)?;
        if !matches!(
            source_record.envelope.family_data,
            FamilyData::Source { .. }
        ) {
            return Err(DatabaseError::TypedRecordIntegrity(
                "bound citation source is not a typed source record".into(),
            ));
        }
        self.read_payload_range(
            &RevisionRef::new(binding.0, binding.1),
            crate::PayloadRange {
                offset: binding.2 as u64,
                length: usize::try_from(binding.3 - binding.2)
                    .map_err(|_| invalid("source range does not fit memory"))?,
            },
        )
    }

    fn narrative_as_of(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        branch_id: &str,
        chapter: u64,
        limit: usize,
    ) -> Result<Vec<StoredRecord>, DatabaseError> {
        if actor.domain_id != domain_id || limit == 0 || limit > 10_000 {
            return Err(DatabaseError::PermissionDenied(
                "narrative retrieval requires the authenticated domain and a bounded limit".into(),
            ));
        }
        let candidates = self.list_records(actor, domain_id, None, Some(branch_id), limit)?;
        let mut out = Vec::new();
        for item in candidates {
            if !matches!(item.family, Family::Narrative | Family::Epistemic) {
                continue;
            }
            let record = self.read_record(
                actor,
                &RecordRef {
                    key: item.key,
                    revision_id: item.revision_id,
                },
            )?;
            let visible = match &record.envelope.family_data {
                FamilyData::Narrative {
                    branch_id: b,
                    epistemic_layer,
                    disclosure_chapter: Some(c),
                    ..
                } => b == branch_id && epistemic_layer == "reader_disclosed" && *c <= chapter,
                FamilyData::Epistemic {
                    layer,
                    disclosure_ordinal: Some(c),
                    ..
                } => layer == "reader_disclosed" && *c <= chapter,
                _ => false,
            };
            if visible {
                out.push(record);
            }
        }
        Ok(out)
    }

    fn history(&self, actor: &RequestActor, key: &RecordKey) -> Result<Vec<String>, DatabaseError> {
        let mut stmt = self
            .conn
            .prepare("SELECT revision_id FROM typed_record WHERE resource_id=?1 ORDER BY rowid")?;
        let revisions = stmt
            .query_map([key.physical_id()], |r| r.get::<_, String>(0))?
            .collect::<Result<Vec<_>, _>>()?;
        let mut out = Vec::new();
        for revision in revisions {
            match self.read_record(
                actor,
                &RecordRef {
                    key: key.clone(),
                    revision_id: revision.clone(),
                },
            ) {
                Ok(_) => out.push(revision),
                Err(DatabaseError::PermissionDenied(_)) => {}
                Err(DatabaseError::TypedRecordNotFound) => {}
                Err(error) => return Err(error),
            }
        }
        if out.is_empty() {
            return Err(DatabaseError::TypedRecordNotFound);
        }
        Ok(out)
    }

    fn legacy_target(
        &self,
        actor: &RequestActor,
        source_system: &str,
        source_key: &str,
    ) -> Result<Option<RecordKey>, DatabaseError> {
        let physical: Option<String> = self
            .conn
            .query_row(
                "SELECT resource_id FROM legacy_identity WHERE source_system=?1 AND source_key=?2",
                params![source_system, source_key],
                |r| r.get(0),
            )
            .optional()?;
        let Some(physical) = physical else {
            return Ok(None);
        };
        let (domain, local) = split_physical(&physical)?;
        let current = self
            .get_resource(&physical)?
            .ok_or(DatabaseError::TypedRecordNotFound)?;
        let _ = self.read_record(
            actor,
            &RecordRef {
                key: RecordKey::new(domain.clone(), local.clone()),
                revision_id: current.current_revision_id,
            },
        )?;
        Ok(Some(RecordKey::new(domain, local)))
    }

    fn external_references(
        &self,
        actor: &RequestActor,
        from: &RecordRef,
    ) -> Result<Vec<StoredExternalReference>, DatabaseError> {
        self.read_record(actor, from)?;
        load_external_references(
            &self.conn,
            actor,
            &from.key.physical_id(),
            &from.revision_id,
        )
    }

    fn inspect_record(
        &self,
        actor: &RequestActor,
        reference: &RecordRef,
    ) -> Result<RecordInspection, DatabaseError> {
        validate_actor(actor)?;
        let physical = reference.key.physical_id();
        let meta = self
            .conn
            .query_row(
                "SELECT t.domain_id,t.local_id,t.family,t.record_kind,t.lifecycle,t.access_tier,t.owner_principal_id,t.branch_id,t.title,r.current_revision_id,v.created_commit_id,v.created_unix_ms,p.digest,p.byte_length
                 FROM typed_record t
                 JOIN resource r ON r.resource_id=t.resource_id
                 JOIN revision v ON v.resource_id=t.resource_id AND v.revision_id=t.revision_id
                 JOIN payload p ON p.payload_id=v.payload_id
                 WHERE t.resource_id=?1 AND t.revision_id=?2",
                params![physical, reference.revision_id],
                |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, String>(2)?,
                        row.get::<_, String>(3)?,
                        row.get::<_, String>(4)?,
                        row.get::<_, String>(5)?,
                        row.get::<_, String>(6)?,
                        row.get::<_, Option<String>>(7)?,
                        row.get::<_, String>(8)?,
                        row.get::<_, String>(9)?,
                        row.get::<_, String>(10)?,
                        row.get::<_, i64>(11)?,
                        row.get::<_, Vec<u8>>(12)?,
                        row.get::<_, i64>(13)?,
                    ))
                },
            )
            .optional()?
            .ok_or(DatabaseError::TypedRecordNotFound)?;
        if meta.0 != reference.key.domain_id || meta.1 != reference.key.local_id {
            return Err(DatabaseError::TypedRecordIntegrity(
                "domain-qualified identity disagrees with typed record".into(),
            ));
        }
        authorize_read_for_key(&self.conn, actor, &reference.key, &reference.revision_id)?;
        let authority_history = load_authority_history(&self.conn, &physical, &reference.revision_id)?;
        let temporal_coordinates = load_temporal(&self.conn, &physical, &reference.revision_id)?;
        let outgoing_relation_count = self
            .relations_from_record(actor, reference)?
            .len();
        let external_reference_count =
            load_external_references(&self.conn, actor, &physical, &reference.revision_id)?.len();
        Ok(RecordInspection {
            key: reference.key.clone(),
            revision_id: reference.revision_id.clone(),
            is_current: meta.9 == reference.revision_id,
            current_revision_id: meta.9,
            family: parse_family(&meta.2)?,
            record_kind: meta.3,
            lifecycle: parse_lifecycle(&meta.4)?,
            access_tier: parse_access(&meta.5)?,
            owner_principal_id: meta.6,
            branch_id: meta.7,
            title: meta.8,
            payload_digest: hex(&meta.12),
            payload_length: meta.13.max(0) as u64,
            created_commit_id: meta.10,
            created_unix_ms: meta.11.max(0) as u64,
            temporal_coordinates,
            authority_history,
            outgoing_relation_count,
            external_reference_count,
        })
    }

    fn relations_from_record(
        &self,
        actor: &RequestActor,
        from: &RecordRef,
    ) -> Result<Vec<StoredMemoryRelation>, DatabaseError> {
        load_memory_relations(self, actor, from, true)
    }

    fn relations_to_record(
        &self,
        actor: &RequestActor,
        to: &RecordRef,
    ) -> Result<Vec<StoredMemoryRelation>, DatabaseError> {
        load_memory_relations(self, actor, to, false)
    }

    fn authority_history(
        &self,
        actor: &RequestActor,
        reference: &RecordRef,
    ) -> Result<Vec<AuthorityEvent>, DatabaseError> {
        authorize_read_for_key(&self.conn, actor, &reference.key, &reference.revision_id)?;
        load_authority_history(&self.conn, &reference.key.physical_id(), &reference.revision_id)
    }

    fn foxglove_perspective(
        &self,
        actor: &RequestActor,
        query: &FoxglovePerspectiveQuery<'_>,
    ) -> Result<Vec<StoredRecord>, DatabaseError> {
        let domain_id = query.domain_id;
        let branch_id = query.branch_id;
        let holder_id = query.holder_id;
        let include_world_truth = query.include_world_truth;
        let max_chapter = query.max_chapter;
        let limit = query.limit;
        if actor.domain_id != domain_id || limit == 0 || limit > 10_000 {
            return Err(DatabaseError::PermissionDenied(
                "foxglove retrieval requires the authenticated domain and a bounded limit".into(),
            ));
        }
        let domain_kind: Option<String> = self
            .conn
            .query_row(
                "SELECT domain_kind FROM domain WHERE domain_id=?1",
                [domain_id],
                |r| r.get(0),
            )
            .optional()?;
        if domain_kind.as_deref() != Some("foxglove") {
            return Err(invalid(
                "foxglove_perspective requires a foxglove domain",
            ));
        }
        if include_world_truth {
            require_role_conn(
                &self.conn,
                &actor.principal_id,
                domain_id,
                &[MemberRole::Owner, MemberRole::Custodian],
            )?;
        }
        let candidates = self.list_records(actor, domain_id, None, Some(branch_id), limit)?;
        let mut out = Vec::new();
        for item in candidates {
            if !matches!(item.family, Family::Narrative | Family::Epistemic) {
                continue;
            }
            let record = self.read_record(
                actor,
                &RecordRef {
                    key: item.key,
                    revision_id: item.revision_id,
                },
            )?;
            let visible = match &record.envelope.family_data {
                FamilyData::Narrative {
                    branch_id: b,
                    epistemic_layer,
                    holder_id: rec_holder,
                    disclosure_chapter,
                    ..
                } if b == branch_id => match epistemic_layer.as_str() {
                    "reader_disclosed" => {
                        matches!((disclosure_chapter, max_chapter), (Some(dc), Some(mc)) if *dc <= mc)
                    }
                    "holder_knowledge" | "holder_belief" => {
                        holder_id.is_some()
                            && rec_holder.as_deref() == holder_id
                            && match (disclosure_chapter, max_chapter) {
                                (Some(dc), Some(mc)) => *dc <= mc,
                                (None, _) => true,
                                _ => false,
                            }
                    }
                    "world_truth" => include_world_truth,
                    "author_working" => {
                        include_world_truth || record.envelope.owner_principal_id == actor.principal_id
                    }
                    "external_source" => true,
                    _ => false,
                },
                FamilyData::Epistemic {
                    layer,
                    holder: rec_holder,
                    disclosure_ordinal,
                    ..
                } => match layer.as_str() {
                    "reader_disclosed" => {
                        matches!((disclosure_ordinal, max_chapter), (Some(dc), Some(mc)) if *dc <= mc)
                    }
                    "holder_knowledge" | "holder_belief" => {
                        holder_id.is_some() && rec_holder.as_deref() == holder_id
                    }
                    "world_truth" => include_world_truth,
                    _ => false,
                },
                _ => false,
            };
            if visible {
                out.push(record);
            }
        }
        Ok(out)
    }
}

fn prepare_typed_change(
    actor: &RequestActor,
    c: &TypedChangeSet,
) -> Result<(ChangeSet, [u8; 32]), DatabaseError> {
    validate_actor(actor)?;
    validate_id("commit", &c.commit_id)?;
    validate_id("idempotency key", &c.idempotency_key)?;
    if c.records.is_empty()
        && c.relations.is_empty()
        && c.cross_domain_grants.is_empty()
        && c.external_references.is_empty()
        && c.legacy_mappings.is_empty()
    {
        return Err(invalid(
            "typed publication requires at least one record or metadata change",
        ));
    }
    let mut seen = HashSet::with_capacity(c.records.len());
    let mut resources = Vec::with_capacity(c.records.len());
    for record in &c.records {
        validate_record(record)?;
        if record.key.domain_id != actor.domain_id {
            return Err(DatabaseError::PermissionDenied(
                "writes must originate in the authenticated request domain".into(),
            ));
        }
        if !seen.insert(record.key.physical_id()) {
            return Err(invalid(
                "one changeset cannot revise a resource more than once",
            ));
        }
        resources.push(ResourceMutation {
            resource_id: record.key.physical_id(),
            expected_current: record
                .expected_current_revision_id
                .as_ref()
                .map(|revision| RevisionRef::new(record.key.physical_id(), revision)),
            revision: RevisionInput {
                revision_id: record.revision_id.clone(),
                format_id: record.format_id.clone(),
                schema_id: record.schema_id.clone(),
                payload: record.payload.clone(),
            },
        });
    }
    let base = ChangeSet {
        commit_id: c.commit_id.clone(),
        idempotency_key: c.idempotency_key.clone(),
        resources,
        relations: vec![],
    };
    let extension = extension_digest(c)?;
    Ok((base, extension))
}

fn load_memory_relations(
    db: &Database,
    actor: &RequestActor,
    endpoint: &RecordRef,
    forward: bool,
) -> Result<Vec<StoredMemoryRelation>, DatabaseError> {
    authorize_read_for_key(&db.conn, actor, &endpoint.key, &endpoint.revision_id)?;
    let (res_col, rev_col) = if forward {
        ("from_resource_id", "from_revision_id")
    } else {
        ("to_resource_id", "to_revision_id")
    };
    let sql = format!(
        "SELECT relation_id,relation_kind,from_resource_id,from_revision_id,to_resource_id,to_revision_id,rationale,created_commit_id
         FROM memory_relation WHERE {res_col}=?1 AND {rev_col}=?2 ORDER BY relation_id"
    );
    let mut stmt = db.conn.prepare(&sql)?;
    let rows = stmt.query_map(params![endpoint.key.physical_id(), endpoint.revision_id], |row| {
        Ok((
            row.get::<_, String>(0)?,
            row.get::<_, String>(1)?,
            row.get::<_, String>(2)?,
            row.get::<_, String>(3)?,
            row.get::<_, String>(4)?,
            row.get::<_, String>(5)?,
            row.get::<_, String>(6)?,
            row.get::<_, String>(7)?,
        ))
    })?;
    let mut out = Vec::new();
    for row in rows {
        let row = row?;
        let (fd, fl) = split_physical(&row.2)?;
        let (td, tl) = split_physical(&row.4)?;
        let from_ref = RecordRef {
            key: RecordKey::new(fd, fl),
            revision_id: row.3,
        };
        let to_ref = RecordRef {
            key: RecordKey::new(td, tl),
            revision_id: row.5,
        };
        let other = if forward { &to_ref } else { &from_ref };
        // Cross-domain relations require at least an active ReadReference grant plus local read permission if same domain.
        let allowed = if other.key.domain_id == actor.domain_id {
            authorize_read_for_key(&db.conn, actor, &other.key, &other.revision_id).is_ok()
        } else {
            authorize_reference_conn(&db.conn, actor, &actor.domain_id, &other.key.domain_id, "read_reference").is_ok()
                || authorize_reference_conn(&db.conn, actor, &actor.domain_id, &other.key.domain_id, "read_content").is_ok()
        };
        if !allowed {
            continue;
        }
        out.push(StoredMemoryRelation {
            relation_id: row.0,
            relation_kind: row.1,
            from: from_ref,
            to: to_ref,
            rationale: row.6,
            created_commit_id: row.7,
        });
    }
    Ok(out)
}

fn load_authority_history(
    conn: &rusqlite::Connection,
    physical_id: &str,
    revision_id: &str,
) -> Result<Vec<AuthorityEvent>, DatabaseError> {
    let mut stmt = conn.prepare(
        "SELECT event_id,revision_id,prior_state,next_state,actor_principal_id,evidence_resource_id,evidence_revision_id,rationale,created_commit_id
         FROM authority_history WHERE resource_id=?1 AND revision_id=?2 ORDER BY event_id",
    )?;
    let rows = stmt.query_map(params![physical_id, revision_id], |row| {
        Ok((
            row.get::<_, String>(0)?,
            row.get::<_, String>(1)?,
            row.get::<_, Option<String>>(2)?,
            row.get::<_, String>(3)?,
            row.get::<_, String>(4)?,
            row.get::<_, Option<String>>(5)?,
            row.get::<_, Option<String>>(6)?,
            row.get::<_, String>(7)?,
            row.get::<_, String>(8)?,
        ))
    })?;
    let mut out = Vec::new();
    for row in rows {
        let row = row?;
        let evidence = match (row.5, row.6) {
            (Some(ev_res), Some(ev_rev)) => {
                let (d, l) = split_physical(&ev_res)?;
                Some(RecordRef {
                    key: RecordKey::new(d, l),
                    revision_id: ev_rev,
                })
            }
            _ => None,
        };
        out.push(AuthorityEvent {
            event_id: row.0,
            revision_id: row.1,
            prior_state: row.2,
            next_state: row.3,
            actor_principal_id: row.4,
            evidence,
            rationale: row.7,
            created_commit_id: row.8,
        });
    }
    Ok(out)
}

mod capsule;
pub(crate) mod support;
pub(crate) mod write;
pub use capsule::DatabaseContinuityExt;
use support::*;
use write::*;
