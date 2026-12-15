use super::support::*;
use crate::{DatabaseError, records::*};
use rusqlite::{OptionalExtension, Transaction, params};
use std::collections::HashSet;

pub(super) fn write_extensions(
    tx: &Transaction<'_>,
    actor: &RequestActor,
    c: &TypedChangeSet,
) -> Result<(), DatabaseError> {
    for r in &c.records {
        authorize_write(tx, actor, r)?;
    }
    for g in &c.cross_domain_grants {
        if g.source_domain_id != actor.domain_id || g.source_domain_id == g.target_domain_id {
            return Err(invalid(
                "cross-domain grants must originate in the caller domain and name a distinct target",
            ));
        }
        require_role(
            tx,
            &actor.principal_id,
            &g.source_domain_id,
            &[MemberRole::Owner],
        )?;
        require_role(
            tx,
            &actor.principal_id,
            &g.target_domain_id,
            &[MemberRole::Owner],
        )?;
        validate_id("cross-domain grant", &g.grant_id)?;
        tx.execute(
            "INSERT INTO cross_domain_grant_event(grant_id,source_domain_id,target_domain_id,principal_id,permission,active,actor_principal_id,created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8)",
            params![g.grant_id,g.source_domain_id,g.target_domain_id,g.principal_id,g.permission.as_str(),g.active as i64,actor.principal_id,c.commit_id],
        )?;
    }
    for relation in &c.relations {
        validate_relation(relation)?;
        authorize_reference(
            tx,
            actor,
            &relation.from.key.domain_id,
            &relation.to.key.domain_id,
            "write_reference",
        )?;
    }
    for record in &c.records {
        let family_json =
            serde_json::to_string(&record.envelope).map_err(|e| invalid(e.to_string()))?;
        tx.execute(
            "INSERT INTO typed_record(resource_id,revision_id,domain_id,local_id,family,schema_version,record_kind,lifecycle,access_tier,owner_principal_id,branch_id,title,family_data_json,created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14)",
            params![record.key.physical_id(),record.revision_id,record.key.domain_id,record.key.local_id,record.envelope.family_data.family().as_str(),record.envelope.schema_version,record.envelope.family_data.kind_label(),record.envelope.lifecycle.as_str(),record.envelope.access_tier.as_str(),record.envelope.owner_principal_id,record.envelope.branch_id,record.envelope.title,family_json,c.commit_id],
        )?;
        for t in &record.temporal_coordinates {
            insert_temporal(tx, record, t)?;
        }
        for b in &record.source_bindings {
            insert_source_binding(tx, actor, record, b)?;
        }
        insert_authority_transition(tx, actor, c, record)?;
        insert_capsule_index_if_applicable(tx, c, record)?;
    }
    for reference in &c.external_references {
        validate_id("external reference", &reference.reference_id)?;
        validate_id("external reference event", &reference.event_id)?;
        validate_id("external target domain", &reference.target.key.domain_id)?;
        validate_id("external target resource", &reference.target.key.local_id)?;
        validate_id("external target revision", &reference.target.revision_id)?;
        validate_id("external resolver", &reference.resolver_id)?;
        if reference.from.key.domain_id != actor.domain_id
            || reference.target.key.domain_id == actor.domain_id
            || reference.authorization_receipt.key.domain_id != actor.domain_id
            || reference.authorization_digest.len() != 64
            || !reference
                .authorization_digest
                .bytes()
                .all(|byte| byte.is_ascii_hexdigit())
        {
            return Err(invalid(
                "external reference binding is malformed or not domain-local",
            ));
        }
        let role = require_role(
            tx,
            &actor.principal_id,
            &actor.domain_id,
            &[MemberRole::Owner, MemberRole::Custodian],
        )?;
        super::support::require_scope_conn(tx, &actor.principal_id, &actor.domain_id, "write")?;
        ensure_revision(tx, &reference.from.key, &reference.from.revision_id)?;
        ensure_revision(
            tx,
            &reference.authorization_receipt.key,
            &reference.authorization_receipt.revision_id,
        )?;
        let receipt: (String, String) = tx.query_row(
            "SELECT family,lifecycle FROM typed_record WHERE resource_id=?1 AND revision_id=?2",
            params![
                reference.authorization_receipt.key.physical_id(),
                reference.authorization_receipt.revision_id
            ],
            |row| Ok((row.get(0)?, row.get(1)?)),
        )?;
        if reference.state == ExternalReferenceState::Authorized
            && (role != MemberRole::Custodian
                || receipt.1 != "governing"
                || !matches!(receipt.0.as_str(), "governance" | "custodial"))
        {
            return Err(DatabaseError::PermissionDenied(
                "authorized external references require a custodian and a governing local authorization record".into(),
            ));
        }
        let prior: Option<(String, String, String, String, String, String, String)> = tx
            .query_row(
                "SELECT from_resource_id,from_revision_id,target_domain_id,target_resource_id,target_revision_id,permission,state FROM external_reference WHERE reference_id=?1 ORDER BY event_seq DESC LIMIT 1",
                [&reference.reference_id],
                |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?, row.get(3)?, row.get(4)?, row.get(5)?, row.get(6)?)),
            )
            .optional()?;
        if let Some(prior) = prior {
            if prior.0 != reference.from.key.physical_id()
                || prior.1 != reference.from.revision_id
                || prior.2 != reference.target.key.domain_id
                || prior.3 != reference.target.key.physical_id()
                || prior.4 != reference.target.revision_id
                || prior.5 != reference.permission.as_str()
            {
                return Err(invalid("external reference identity cannot be rebound"));
            }
            if reference.state == ExternalReferenceState::Revoked && prior.6 != "authorized" {
                return Err(invalid("only an active authorized external reference can be revoked"));
            }
        } else if reference.state == ExternalReferenceState::Revoked {
            return Err(invalid("an external reference cannot begin in the revoked state"));
        }
        tx.execute(
            "INSERT INTO external_reference(reference_id,event_id,from_resource_id,from_revision_id,target_domain_id,target_resource_id,target_revision_id,permission,authorization_resource_id,authorization_revision_id,authorization_digest,resolver_id,state,created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14)",
            params![reference.reference_id,reference.event_id,reference.from.key.physical_id(),reference.from.revision_id,reference.target.key.domain_id,reference.target.key.physical_id(),reference.target.revision_id,reference.permission.as_str(),reference.authorization_receipt.key.physical_id(),reference.authorization_receipt.revision_id,reference.authorization_digest.to_ascii_lowercase(),reference.resolver_id,reference.state.as_str(),c.commit_id],
        )?;
    }
    for r in &c.relations {
        tx.execute("INSERT INTO memory_relation(relation_id,relation_kind,from_resource_id,from_revision_id,to_resource_id,to_revision_id,rationale,created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8)",params![r.relation_id,r.relation_kind,r.from.key.physical_id(),r.from.revision_id,r.to.key.physical_id(),r.to.revision_id,r.rationale,c.commit_id])?;
    }
    for m in &c.legacy_mappings {
        validate_id("legacy source system", &m.source_system)?;
        validate_id("legacy source key", &m.source_key)?;
        if m.target.domain_id != actor.domain_id {
            return Err(DatabaseError::PermissionDenied(
                "legacy identity mappings are local to the publishing domain".into(),
            ));
        }
        tx.execute("INSERT INTO legacy_identity(source_system,source_key,resource_id,created_commit_id,mapping_status,rationale) VALUES(?1,?2,?3,?4,?5,?6)",params![m.source_system,m.source_key,m.target.physical_id(),c.commit_id,m.status,m.rationale])?;
    }
    Ok(())
}

pub(super) fn validate_record(r: &RecordMutation) -> Result<(), DatabaseError> {
    validate_id("domain", &r.key.domain_id)?;
    validate_id("local resource", &r.key.local_id)?;
    validate_id("revision", &r.revision_id)?;
    validate_id("owner", &r.envelope.owner_principal_id)?;
    if r.key.domain_id.contains("::")
        || r.key.local_id.contains("::")
        || r.envelope.schema_version != 1
        || r.envelope.title.len() > 4096
        || r.envelope.family_data.family().as_str().is_empty()
    {
        return Err(invalid(
            "record identity, schema version, or title is invalid",
        ));
    }
    if matches!(
        r.envelope.lifecycle,
        Lifecycle::Verified | Lifecycle::Governing
    ) && r.envelope.authority_evidence.is_none()
    {
        return Err(invalid(
            "verified or governing records require an explicit evidence reference",
        ));
    }
    if matches!(r.envelope.family_data, FamilyData::Continuity { .. })
        && matches!(
            r.envelope.lifecycle,
            Lifecycle::Verified | Lifecycle::Governing
        )
    {
        return Err(invalid(
            "continuity and chat capsule records cannot be elevated into verified or governing authority",
        ));
    }
    if matches!(
        r.envelope.lifecycle,
        Lifecycle::Verified
            | Lifecycle::Governing
            | Lifecycle::Withdrawn
            | Lifecycle::Superseded
            | Lifecycle::Rejected
    ) && r
        .envelope
        .authority_rationale
        .as_deref()
        .unwrap_or("")
        .trim()
        .is_empty()
    {
        return Err(invalid(
            "authority or terminal-state changes require a rationale",
        ));
    }
    let mut ids = HashSet::with_capacity(r.temporal_coordinates.len());
    for t in &r.temporal_coordinates {
        validate_id("temporal coordinate", &t.coordinate_id)?;
        if !ids.insert(&t.coordinate_id)
            || t.calendar_id.is_empty()
            || t.lower_bound.zip(t.upper_bound).is_some_and(|(a, b)| a > b)
            || (t.precision == TemporalPrecision::Unknown
                && t.unknown_reason.as_deref().unwrap_or("").trim().is_empty())
        {
            return Err(invalid("temporal coordinate is duplicate or malformed"));
        }
    }
    for b in &r.source_bindings {
        validate_id("source binding", &b.binding_id)?;
        validate_id("occurrence", &b.occurrence_id)?;
        if b.byte_start > b.byte_end || b.evidence_role.is_empty() {
            return Err(invalid(
                "source span must be a valid half-open byte range with a role",
            ));
        }
    }
    Ok(())
}

pub(super) fn validate_relation(r: &MemoryRelationInput) -> Result<(), DatabaseError> {
    validate_id("memory relation", &r.relation_id)?;
    if r.relation_kind.trim().is_empty()
        || r.relation_kind.len() > 128
        || r.rationale.trim().is_empty()
    {
        return Err(invalid(
            "typed relation requires a bounded kind and rationale",
        ));
    }
    validate_id("from revision", &r.from.revision_id)?;
    validate_id("to revision", &r.to.revision_id)
}

pub(super) fn authorize_write(
    tx: &Transaction<'_>,
    actor: &RequestActor,
    r: &RecordMutation,
) -> Result<(), DatabaseError> {
    let role = require_role(
        tx,
        &actor.principal_id,
        &r.key.domain_id,
        &[
            MemberRole::Owner,
            MemberRole::Custodian,
            MemberRole::Editor,
            MemberRole::Agent,
        ],
    )?;
    if role == MemberRole::Reader {
        return Err(DatabaseError::PermissionDenied(
            "reader membership cannot publish".into(),
        ));
    }
    super::support::require_scope_conn(tx, &actor.principal_id, &r.key.domain_id, "write")?;
    if r.envelope.owner_principal_id != actor.principal_id
        && !matches!(role, MemberRole::Owner | MemberRole::Custodian)
    {
        return Err(DatabaseError::PermissionDenied(
            "only domain owners or custodians may write on behalf of another principal".into(),
        ));
    }
    if r.envelope.access_tier == AccessTier::Sealed {
        if role != MemberRole::Custodian {
            return Err(DatabaseError::PermissionDenied(
                "sealed access tier requires a domain custodian".into(),
            ));
        }
        let (kind, isolation): (String, String) = tx.query_row(
            "SELECT domain_kind,isolation_mode FROM domain WHERE domain_id=?1",
            [&r.key.domain_id],
            |row| Ok((row.get(0)?, row.get(1)?)),
        )?;
        if kind == "foxglove" && isolation != "dedicated_database" {
            return Err(invalid(
                "sealed Foxglove access requires a dedicated Foxglove database instance",
            ));
        }
    }
    let prior: Option<String> = match &r.expected_current_revision_id {
        Some(rev) => tx
            .query_row(
                "SELECT lifecycle FROM typed_record WHERE resource_id=?1 AND revision_id=?2",
                params![r.key.physical_id(), rev],
                |row| row.get(0),
            )
            .optional()?,
        None => None,
    };
    let authority_sensitive = matches!(
        r.envelope.lifecycle,
        Lifecycle::Verified | Lifecycle::Governing
    ) || prior
        .as_deref()
        .is_some_and(|p| matches!(p, "verified" | "governing"));
    if authority_sensitive && role != MemberRole::Custodian {
        return Err(DatabaseError::PermissionDenied(
            "verified and governing state transitions require a domain custodian".into(),
        ));
    }
    if let Some(evidence) = &r.envelope.authority_evidence {
        ensure_revision(tx, &evidence.key, &evidence.revision_id)?;
    }
    Ok(())
}

pub(super) fn insert_authority_transition(
    tx: &Transaction<'_>,
    actor: &RequestActor,
    c: &TypedChangeSet,
    r: &RecordMutation,
) -> Result<(), DatabaseError> {
    let prior: Option<String> = match &r.expected_current_revision_id {
        Some(rev) => tx
            .query_row(
                "SELECT lifecycle FROM typed_record WHERE resource_id=?1 AND revision_id=?2",
                params![r.key.physical_id(), rev],
                |row| row.get(0),
            )
            .optional()?,
        None => None,
    };
    let next = r.envelope.lifecycle.as_str();
    if prior.as_deref() == Some(next)
        || (prior.is_none()
            && matches!(
                r.envelope.lifecycle,
                Lifecycle::Working | Lifecycle::Proposed
            ))
    {
        return Ok(());
    }
    if let Some(rationale) = r
        .envelope
        .authority_rationale
        .as_deref()
        .filter(|v| !v.trim().is_empty())
    {
        let evidence = r.envelope.authority_evidence.as_ref();
        tx.execute("INSERT INTO authority_history(event_id,resource_id,revision_id,prior_state,next_state,actor_principal_id,evidence_resource_id,evidence_revision_id,rationale,created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10)",params![format!("{}:{}",c.commit_id,r.revision_id),r.key.physical_id(),r.revision_id,prior,next,actor.principal_id,evidence.map(|e|e.key.physical_id()),evidence.map(|e|e.revision_id.as_str()),rationale,c.commit_id])?;
    }
    Ok(())
}

fn ensure_principal_if_missing(
    tx: &Transaction<'_>,
    id: &str,
    commit_id: &str,
) -> Result<(), DatabaseError> {
    let exists: bool = tx.query_row(
        "SELECT EXISTS(SELECT 1 FROM principal WHERE principal_id=?1)",
        [id],
        |row| row.get(0),
    )?;
    if !exists {
        tx.execute(
            "INSERT INTO principal(principal_id,principal_kind,created_commit_id) VALUES(?1,'agent',?2)",
            params![id, commit_id],
        )?;
    }
    Ok(())
}

fn insert_capsule_index_if_applicable(
    tx: &Transaction<'_>,
    c: &TypedChangeSet,
    r: &RecordMutation,
) -> Result<(), DatabaseError> {
    if !matches!(
        r.envelope.family_data,
        FamilyData::Continuity {
            kind: ContinuityKind::ChatCapsule,
            ..
        }
    ) || r.schema_id != crate::continuity::CAPSULE_SCHEMA_ID
    {
        return Ok(());
    }
    let doc: crate::continuity::CapsuleDocument = serde_json::from_slice(&r.payload)
        .map_err(|e| invalid(format!("invalid capsule payload: {e}")))?;
    validate_id("capsule project_id", &doc.project_id)?;
    validate_id("capsule curator", &doc.curator_principal_id)?;
    ensure_principal_if_missing(tx, &doc.curator_principal_id, &c.commit_id)?;
    let (parent_res, parent_rev) = match &doc.forked_from {
        Some(fork) => (
            Some(fork.capsule.key.physical_id()),
            Some(fork.capsule.revision_id.clone()),
        ),
        None => (None, None),
    };
    tx.execute(
        "INSERT INTO capsule_index(resource_id,revision_id,domain_id,project_id,curator_principal_id,capsule_status,parent_resource_id,parent_revision_id,item_count,checkpoint_count,created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11)",
        params![
            r.key.physical_id(),
            r.revision_id,
            r.key.domain_id,
            doc.project_id,
            doc.curator_principal_id,
            doc.status.as_str(),
            parent_res,
            parent_rev,
            doc.items.len() as i64,
            doc.checkpoints.len() as i64,
            c.commit_id
        ],
    )?;
    for s in &doc.attached_sessions {
        validate_id("capsule session_id", &s.session_id)?;
        validate_id("capsule session principal", &s.principal_id)?;
        ensure_principal_if_missing(tx, &s.principal_id, &c.commit_id)?;
        let binding_row_id = format!("{}::{}::{}", r.key.physical_id(), r.revision_id, s.session_id);
        tx.execute(
            "INSERT INTO capsule_session_binding(binding_row_id,capsule_resource_id,capsule_revision_id,session_id,principal_id,conversation_label,state,created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8)",
            params![
                binding_row_id,
                r.key.physical_id(),
                r.revision_id,
                s.session_id,
                s.principal_id,
                s.conversation_label,
                s.state.as_str(),
                c.commit_id
            ],
        )?;
    }
    Ok(())
}

pub(super) fn insert_temporal(
    tx: &Transaction<'_>,
    r: &RecordMutation,
    t: &TemporalCoordinate,
) -> Result<(), DatabaseError> {
    let lower = t.lower_bound;
    let upper = t.upper_bound;
    let disclosure = to_i64(t.disclosure_ordinal)?;
    tx.execute("INSERT INTO temporal_coordinate(coordinate_id,resource_id,revision_id,axis,calendar_id,precision,lower_bound,upper_bound,value_label,unknown_reason,branch_id,disclosure_ordinal) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12)",params![t.coordinate_id,r.key.physical_id(),r.revision_id,t.axis.as_str(),t.calendar_id,t.precision.as_str(),lower,upper,t.value_label,t.unknown_reason,t.branch_id,disclosure])?;
    Ok(())
}

pub(super) fn insert_source_binding(
    tx: &Transaction<'_>,
    actor: &RequestActor,
    r: &RecordMutation,
    b: &SourceBinding,
) -> Result<(), DatabaseError> {
    validate_id("source domain", &b.source.key.domain_id)?;
    validate_id("source id", &b.source.key.local_id)?;
    let source_id = b.source.key.physical_id();
    authorize_reference(
        tx,
        actor,
        &r.key.domain_id,
        &b.source.key.domain_id,
        "read_content",
    )?;
    let metadata: Option<(i64, String)> = tx.query_row(
        "SELECT p.byte_length,v.format_id FROM revision v JOIN payload p ON p.payload_id=v.payload_id WHERE v.resource_id=?1 AND v.revision_id=?2",
        params![source_id,b.source.revision_id],
        |row| Ok((row.get(0)?,row.get(1)?)),
    ).optional()?;
    let (length, format) = metadata.ok_or(DatabaseError::TypedRecordNotFound)?;
    let start = i64::try_from(b.byte_start)
        .map_err(|_| invalid("source byte start exceeds SQLite range"))?;
    let end =
        i64::try_from(b.byte_end).map_err(|_| invalid("source byte end exceeds SQLite range"))?;
    if end > length {
        return Err(DatabaseError::RangeOutOfBounds);
    }
    if b.coordinate_kind == SourceCoordinateKind::Utf8Bytes
        && (format != "text/utf-8"
            || !is_utf8_boundary(tx, &source_id, &b.source.revision_id, start, length)?
            || !is_utf8_boundary(tx, &source_id, &b.source.revision_id, end, length)?)
    {
        return Err(DatabaseError::InvalidUtf8Boundary);
    }
    tx.execute("INSERT INTO source_binding(binding_id,target_resource_id,target_revision_id,occurrence_id,source_resource_id,source_revision_id,byte_start,byte_end,coordinate_kind,evidence_role) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10)",params![b.binding_id,r.key.physical_id(),r.revision_id,b.occurrence_id,source_id,b.source.revision_id,start,end,match b.coordinate_kind{SourceCoordinateKind::BinaryBytes=>"binary_bytes",SourceCoordinateKind::Utf8Bytes=>"utf8_bytes"},b.evidence_role])?;
    Ok(())
}

pub(super) fn authorize_reference(
    tx: &Transaction<'_>,
    actor: &RequestActor,
    from_domain: &str,
    to_domain: &str,
    permission: &str,
) -> Result<(), DatabaseError> {
    if from_domain == to_domain {
        require_role(
            tx,
            &actor.principal_id,
            from_domain,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Reader,
                MemberRole::Agent,
            ],
        )?;
        super::support::require_scope_conn(tx, &actor.principal_id, from_domain, "read")?;
        return Ok(());
    }
    if actor.domain_id != from_domain {
        return Err(DatabaseError::PermissionDenied(
            "cross-domain reference does not originate in the authenticated domain".into(),
        ));
    }
    require_role(
        tx,
        &actor.principal_id,
        from_domain,
        &[
            MemberRole::Owner,
            MemberRole::Custodian,
            MemberRole::Editor,
            MemberRole::Reader,
            MemberRole::Agent,
        ],
    )?;
    super::support::require_scope_conn(tx, &actor.principal_id, from_domain, "read")?;
    let active:i64=tx.query_row("SELECT coalesce((SELECT active FROM cross_domain_grant_event WHERE source_domain_id=?1 AND target_domain_id=?2 AND principal_id=?3 AND permission=?4 ORDER BY event_seq DESC LIMIT 1),0)",params![from_domain,to_domain,actor.principal_id,permission],|r|r.get(0))?;
    if active != 1 {
        return Err(DatabaseError::PermissionDenied(
            "cross-domain access requires an explicit active grant".into(),
        ));
    }
    Ok(())
}

pub(super) fn authorize_read(
    conn: &rusqlite::Connection,
    actor: &RequestActor,
    domain: &str,
    tier: &str,
    owner: &str,
) -> Result<(), DatabaseError> {
    if actor.domain_id == domain {
        let role = require_role_conn(
            conn,
            &actor.principal_id,
            domain,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Reader,
                MemberRole::Agent,
            ],
        )?;
        super::support::require_scope_conn(conn, &actor.principal_id, domain, "read")?;
        match tier {
            "private" if owner == actor.principal_id => Ok(()),
            "private" => Err(DatabaseError::PermissionDenied(
                "private record is not owned by this principal".into(),
            )),
            "domain_shared" => Ok(()),
            "sealed" if role == MemberRole::Custodian => Ok(()),
            "sealed" => Err(DatabaseError::PermissionDenied(
                "sealed record requires custodian membership".into(),
            )),
            _ => Err(invalid("unknown access tier")),
        }
    } else {
        authorize_reference_conn(conn, actor, &actor.domain_id, domain, "read_content")?;
        if tier == "domain_shared" {
            Ok(())
        } else {
            Err(DatabaseError::PermissionDenied(
                "cross-domain grants expose only domain-shared records".into(),
            ))
        }
    }
}

pub(crate) fn authorize_reference_conn(
    conn: &rusqlite::Connection,
    actor: &RequestActor,
    from: &str,
    to: &str,
    permission: &str,
) -> Result<(), DatabaseError> {
    if from != actor.domain_id {
        return Err(DatabaseError::PermissionDenied(
            "cross-domain read origin mismatch".into(),
        ));
    }
    require_role_conn(
        conn,
        &actor.principal_id,
        from,
        &[
            MemberRole::Owner,
            MemberRole::Custodian,
            MemberRole::Editor,
            MemberRole::Reader,
            MemberRole::Agent,
        ],
    )?;
    super::support::require_scope_conn(conn, &actor.principal_id, from, "read")?;
    let active:i64=conn.query_row("SELECT coalesce((SELECT active FROM cross_domain_grant_event WHERE source_domain_id=?1 AND target_domain_id=?2 AND principal_id=?3 AND permission=?4 ORDER BY event_seq DESC LIMIT 1),0)",params![from,to,actor.principal_id,permission],|r|r.get(0))?;
    if active != 1 {
        return Err(DatabaseError::PermissionDenied(
            "cross-domain access requires an explicit active grant".into(),
        ));
    }
    Ok(())
}
