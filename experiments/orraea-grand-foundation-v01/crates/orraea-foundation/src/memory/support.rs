use super::write::authorize_read;
use crate::{DatabaseError, records::*};
use rusqlite::{OptionalExtension, Transaction, params};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::time::{SystemTime, UNIX_EPOCH};

const MAX_ID: usize = 512;

pub(super) fn require_role(
    tx: &Transaction<'_>,
    principal: &str,
    domain: &str,
    allowed: &[MemberRole],
) -> Result<MemberRole, DatabaseError> {
    require_role_conn(tx, principal, domain, allowed)
}
pub(crate) fn require_role_conn(
    conn: &rusqlite::Connection,
    principal: &str,
    domain: &str,
    allowed: &[MemberRole],
) -> Result<MemberRole, DatabaseError> {
    let role:Option<String>=conn.query_row("SELECT role FROM membership_event m WHERE domain_id=?1 AND principal_id=?2 AND event_seq=(SELECT max(x.event_seq) FROM membership_event x WHERE x.domain_id=m.domain_id AND x.principal_id=m.principal_id) AND active=1",params![domain,principal],|r|r.get(0)).optional()?;
    let role = role.as_deref().and_then(parse_role).ok_or_else(|| {
        DatabaseError::PermissionDenied(
            "principal has no active membership in the requested domain".into(),
        )
    })?;
    if allowed.contains(&role) {
        Ok(role)
    } else {
        Err(DatabaseError::PermissionDenied(
            "principal role does not authorize this operation".into(),
        ))
    }
}

pub(crate) fn require_scope_conn(
    conn: &rusqlite::Connection,
    principal: &str,
    domain: &str,
    action: &str,
) -> Result<(), DatabaseError> {
    let row: Option<(String, String)> = conn
        .query_row(
            "SELECT role,scopes_json FROM membership_event m WHERE domain_id=?1 AND principal_id=?2 AND event_seq=(SELECT max(x.event_seq) FROM membership_event x WHERE x.domain_id=m.domain_id AND x.principal_id=m.principal_id) AND active=1",
            params![domain, principal],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .optional()?;
    let Some((role, json)) = row else {
        return Err(DatabaseError::PermissionDenied(
            "principal has no active membership in the requested domain".into(),
        ));
    };
    if role == "owner" || role == "custodian" {
        return Ok(());
    }
    let scopes: Vec<String> = serde_json::from_str(&json)
        .map_err(|e| DatabaseError::TypedRecordIntegrity(e.to_string()))?;
    let domain_kind: String = conn.query_row(
        "SELECT domain_kind FROM domain WHERE domain_id=?1",
        [domain],
        |r| r.get(0),
    )?;
    let prefix = match domain_kind.as_str() {
        "scientific_library" => "library",
        "scientist_notebook" => "notebook",
        "foxglove" => "foxglove",
        "agent_memory" => "agent",
        _ => "record",
    };
    let required = format!("{prefix}:{action}");
    if scopes.iter().any(|s| {
        s == "*"
            || s == &required
            || s == "record:read" && action == "read"
            || s == "record:write" && action == "write"
    }) {
        Ok(())
    } else {
        Err(DatabaseError::PermissionDenied(format!(
            "principal lacks scope {required}"
        )))
    }
}

pub(super) fn ensure_principal(
    tx: &Transaction<'_>,
    id: &str,
    kind: PrincipalKind,
    commit: &str,
) -> Result<(), DatabaseError> {
    let old: Option<String> = tx
        .query_row(
            "SELECT principal_kind FROM principal WHERE principal_id=?1",
            [id],
            |r| r.get(0),
        )
        .optional()?;
    if let Some(old) = old {
        if old != kind.as_str() {
            return Err(invalid("principal identity already has a different kind"));
        }
        return Ok(());
    }
    tx.execute(
        "INSERT INTO principal(principal_id,principal_kind,created_commit_id) VALUES(?1,?2,?3)",
        params![id, kind.as_str(), commit],
    )?;
    Ok(())
}

pub(super) fn replay_or_record(
    tx: &Transaction<'_>,
    commit: &str,
    idem: &str,
    digest: &[u8; 32],
) -> Result<bool, DatabaseError> {
    let prior: Option<(Vec<u8>, i64)> = tx
        .query_row(
            "SELECT request_digest,committed_unix_ms FROM commit_log WHERE idempotency_key=?1",
            [idem],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .optional()?;
    if let Some((old, _)) = prior {
        if old.as_slice() != digest {
            return Err(DatabaseError::IdempotencyConflict(idem.to_owned()));
        }
        return Ok(true);
    }
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| DatabaseError::ClockBeforeEpoch)?
        .as_millis();
    let now =
        i64::try_from(now).map_err(|_| invalid("commit clock exceeds SQLite integer range"))?;
    tx.execute("INSERT INTO commit_log(commit_id,idempotency_key,request_digest,committed_unix_ms) VALUES(?1,?2,?3,?4)",params![commit,idem,digest.as_slice(),now])?;
    Ok(false)
}

pub(super) fn extension_digest(c: &TypedChangeSet) -> Result<[u8; 32], DatabaseError> {
    type RecordBindingRow<'a> = (
        &'a RecordKey,
        &'a str,
        &'a RecordEnvelope,
        &'a [SourceBinding],
        &'a [TemporalCoordinate],
    );
    #[derive(Serialize)]
    struct Binding<'a> {
        records: Vec<RecordBindingRow<'a>>,
        relations: &'a [MemoryRelationInput],
        grants: &'a [CrossDomainGrantChange],
        external_references: &'a [ExternalReferenceInput],
        legacy: &'a [LegacyMapping],
    }
    let records = c
        .records
        .iter()
        .map(|r| {
            (
                &r.key,
                r.revision_id.as_str(),
                &r.envelope,
                r.source_bindings.as_slice(),
                r.temporal_coordinates.as_slice(),
            )
        })
        .collect();
    let bytes = serde_json::to_vec(&Binding {
        records,
        relations: &c.relations,
        grants: &c.cross_domain_grants,
        external_references: &c.external_references,
        legacy: &c.legacy_mappings,
    })
    .map_err(|e| invalid(e.to_string()))?;
    Ok(Sha256::digest(bytes).into())
}
pub(super) fn digest_json<T: Serialize>(value: &T) -> Result<[u8; 32], DatabaseError> {
    let bytes = serde_json::to_vec(value).map_err(|e| invalid(e.to_string()))?;
    Ok(Sha256::digest(bytes).into())
}
pub(super) fn ensure_revision(
    tx: &Transaction<'_>,
    key: &RecordKey,
    revision: &str,
) -> Result<(), DatabaseError> {
    let found: i64 = tx.query_row(
        "SELECT count(*) FROM revision WHERE resource_id=?1 AND revision_id=?2",
        params![key.physical_id(), revision],
        |r| r.get(0),
    )?;
    if found == 1 {
        Ok(())
    } else {
        Err(DatabaseError::TypedRecordNotFound)
    }
}
pub(super) fn is_utf8_boundary(
    tx: &Transaction<'_>,
    resource: &str,
    revision: &str,
    offset: i64,
    length: i64,
) -> Result<bool, DatabaseError> {
    if offset == 0 || offset == length {
        return Ok(true);
    }
    let byte:Option<Vec<u8>>=tx.query_row("SELECT substr(p.bytes,?1,1) FROM revision r JOIN payload p ON p.payload_id=r.payload_id WHERE r.resource_id=?2 AND r.revision_id=?3",params![offset+1,resource,revision],|r|r.get(0)).optional()?;
    Ok(byte
        .and_then(|v| v.first().copied())
        .is_some_and(|b| b & 0xC0 != 0x80))
}
pub(super) fn load_temporal(
    conn: &rusqlite::Connection,
    resource: &str,
    revision: &str,
) -> Result<Vec<TemporalCoordinate>, DatabaseError> {
    let mut s=conn.prepare("SELECT coordinate_id,axis,calendar_id,precision,lower_bound,upper_bound,value_label,unknown_reason,branch_id,disclosure_ordinal FROM temporal_coordinate WHERE resource_id=?1 AND revision_id=?2 ORDER BY coordinate_id")?;
    let rows = s.query_map(params![resource, revision], |r| {
        Ok((
            r.get::<_, String>(0)?,
            r.get::<_, String>(1)?,
            r.get::<_, String>(2)?,
            r.get::<_, String>(3)?,
            r.get::<_, Option<i64>>(4)?,
            r.get::<_, Option<i64>>(5)?,
            r.get::<_, Option<String>>(6)?,
            r.get::<_, Option<String>>(7)?,
            r.get::<_, Option<String>>(8)?,
            r.get::<_, Option<i64>>(9)?,
        ))
    })?;
    let mut out = Vec::new();
    for row in rows {
        let v = row?;
        out.push(TemporalCoordinate {
            coordinate_id: v.0,
            axis: parse_axis(&v.1)?,
            calendar_id: v.2,
            precision: parse_precision(&v.3)?,
            lower_bound: v.4,
            upper_bound: v.5,
            value_label: v.6,
            unknown_reason: v.7,
            branch_id: v.8,
            disclosure_ordinal: v
                .9
                .map(|n| u64::try_from(n).map_err(|_| invalid("negative disclosure ordinal")))
                .transpose()?,
        });
    }
    Ok(out)
}

pub(super) fn load_external_references(
    conn: &rusqlite::Connection,
    actor: &RequestActor,
    resource: &str,
    revision: &str,
) -> Result<Vec<StoredExternalReference>, DatabaseError> {
    let mut stmt = conn.prepare(
        "SELECT e.reference_id,e.event_id,e.target_domain_id,e.target_resource_id,e.target_revision_id,e.permission,e.authorization_resource_id,e.authorization_revision_id,e.authorization_digest,e.resolver_id,e.state FROM external_reference e WHERE e.from_resource_id=?1 AND e.from_revision_id=?2 AND e.event_seq=(SELECT max(x.event_seq) FROM external_reference x WHERE x.reference_id=e.reference_id) ORDER BY e.reference_id",
    )?;
    let rows = stmt.query_map(params![resource, revision], |r| {
        Ok((
            r.get::<_, String>(0)?,
            r.get::<_, String>(1)?,
            r.get::<_, String>(2)?,
            r.get::<_, String>(3)?,
            r.get::<_, String>(4)?,
            r.get::<_, String>(5)?,
            r.get::<_, String>(6)?,
            r.get::<_, String>(7)?,
            r.get::<_, String>(8)?,
            r.get::<_, String>(9)?,
            r.get::<_, String>(10)?,
        ))
    })?;
    let mut out = Vec::new();
    for row in rows {
        let row = row?;
        let (auth_domain, auth_local) = split_physical(&row.6)?;
        let auth_key = RecordKey::new(auth_domain, auth_local);
        match authorize_read_for_key(conn, actor, &auth_key, &row.7) {
            Ok(()) => {}
            Err(DatabaseError::PermissionDenied(_)) => continue,
            Err(error) => return Err(error),
        }
        out.push(StoredExternalReference {
            reference_id: row.0,
            event_id: row.1,
            target: RecordRef {
                key: RecordKey::new(row.2, row.3),
                revision_id: row.4,
            },
            permission: parse_permission(&row.5)?,
            authorization_receipt: RecordRef {
                key: auth_key,
                revision_id: row.7,
            },
            authorization_digest: row.8,
            resolver_id: row.9,
            state: parse_external_reference_state(&row.10)?,
        });
    }
    Ok(out)
}
pub(super) fn load_visible_bindings(
    conn: &rusqlite::Connection,
    actor: &RequestActor,
    target: &str,
    revision: &str,
) -> Result<Vec<SourceBinding>, DatabaseError> {
    let mut s=conn.prepare("SELECT binding_id,occurrence_id,source_resource_id,source_revision_id,byte_start,byte_end,coordinate_kind,evidence_role FROM source_binding WHERE target_resource_id=?1 AND target_revision_id=?2 ORDER BY binding_id")?;
    let rows = s.query_map(params![target, revision], |r| {
        Ok((
            r.get::<_, String>(0)?,
            r.get::<_, String>(1)?,
            r.get::<_, String>(2)?,
            r.get::<_, String>(3)?,
            r.get::<_, i64>(4)?,
            r.get::<_, i64>(5)?,
            r.get::<_, String>(6)?,
            r.get::<_, String>(7)?,
        ))
    })?;
    let mut out = Vec::new();
    for row in rows {
        let v = row?;
        let (domain, local) = split_physical(&v.2)?;
        let key = RecordKey::new(domain, local);
        if authorize_read_for_key(conn, actor, &key, &v.3).is_err() {
            continue;
        }
        out.push(SourceBinding {
            binding_id: v.0,
            occurrence_id: v.1,
            source: RecordRef {
                key,
                revision_id: v.3,
            },
            byte_start: v.4 as u64,
            byte_end: v.5 as u64,
            coordinate_kind: match v.6.as_str() {
                "binary_bytes" => SourceCoordinateKind::BinaryBytes,
                "utf8_bytes" => SourceCoordinateKind::Utf8Bytes,
                _ => return Err(invalid("unknown source coordinate kind")),
            },
            evidence_role: v.7,
        });
    }
    Ok(out)
}
pub(crate) fn authorize_read_for_key(
    conn: &rusqlite::Connection,
    actor: &RequestActor,
    key: &RecordKey,
    revision: &str,
) -> Result<(), DatabaseError> {
    let mut stmt = conn.prepare_cached(
        "SELECT current.access_tier,current.owner_principal_id,historical.access_tier,historical.owner_principal_id
         FROM resource r
         JOIN typed_record current ON current.resource_id=r.resource_id AND current.revision_id=r.current_revision_id
         JOIN typed_record historical ON historical.resource_id=r.resource_id AND historical.revision_id=?2
         WHERE r.resource_id=?1",
    )?;
    let row: Option<(String, String, String, String)> = stmt
        .query_row(params![key.physical_id(), revision], |r| {
            Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))
        })
        .optional()?;
    let Some((tier, owner, historical_tier, historical_owner)) = row else {
        return Err(DatabaseError::TypedRecordNotFound);
    };
    authorize_read(conn, actor, &key.domain_id, &tier, &owner)?;
    if historical_tier != tier || historical_owner != owner {
        authorize_read(
            conn,
            actor,
            &key.domain_id,
            &historical_tier,
            &historical_owner,
        )?;
    }
    Ok(())
}
pub(crate) fn split_physical(value: &str) -> Result<(String, String), DatabaseError> {
    value
        .split_once("::")
        .map(|(a, b)| (a.to_owned(), b.to_owned()))
        .ok_or_else(|| invalid("stored domain-qualified resource identity is malformed"))
}
pub(crate) fn parse_family(s: &str) -> Result<Family, DatabaseError> {
    Family::ALL
        .into_iter()
        .find(|f| f.as_str() == s)
        .ok_or_else(|| invalid("unknown stored family"))
}
pub(crate) fn parse_lifecycle(s: &str) -> Result<Lifecycle, DatabaseError> {
    Ok(match s {
        "working" => Lifecycle::Working,
        "proposed" => Lifecycle::Proposed,
        "verified" => Lifecycle::Verified,
        "governing" => Lifecycle::Governing,
        "withdrawn" => Lifecycle::Withdrawn,
        "superseded" => Lifecycle::Superseded,
        "rejected" => Lifecycle::Rejected,
        _ => return Err(invalid("unknown stored lifecycle")),
    })
}
pub(crate) fn parse_access(s: &str) -> Result<AccessTier, DatabaseError> {
    Ok(match s {
        "private" => AccessTier::Private,
        "domain_shared" => AccessTier::DomainShared,
        "sealed" => AccessTier::Sealed,
        _ => return Err(invalid("unknown stored access tier")),
    })
}
pub(super) fn parse_role(s: &str) -> Option<MemberRole> {
    Some(match s {
        "owner" => MemberRole::Owner,
        "custodian" => MemberRole::Custodian,
        "editor" => MemberRole::Editor,
        "reader" => MemberRole::Reader,
        "agent" => MemberRole::Agent,
        _ => return None,
    })
}
pub(super) fn parse_axis(s: &str) -> Result<TemporalAxis, DatabaseError> {
    Ok(match s {
        "event_valid" => TemporalAxis::EventValid,
        "observation" => TemporalAxis::Observation,
        "recorded" => TemporalAxis::Recorded,
        "disclosure" => TemporalAxis::Disclosure,
        _ => return Err(invalid("unknown temporal axis")),
    })
}
pub(super) fn parse_precision(s: &str) -> Result<TemporalPrecision, DatabaseError> {
    Ok(match s {
        "unknown" => TemporalPrecision::Unknown,
        "year" => TemporalPrecision::Year,
        "month" => TemporalPrecision::Month,
        "day" => TemporalPrecision::Day,
        "second" => TemporalPrecision::Second,
        "millisecond" => TemporalPrecision::Millisecond,
        "chapter" => TemporalPrecision::Chapter,
        "ordinal" => TemporalPrecision::Ordinal,
        "interval" => TemporalPrecision::Interval,
        "custom" => TemporalPrecision::Custom,
        _ => return Err(invalid("unknown temporal precision")),
    })
}
pub(super) fn parse_permission(s: &str) -> Result<CrossDomainPermission, DatabaseError> {
    match s {
        "read_reference" => Ok(CrossDomainPermission::ReadReference),
        "read_content" => Ok(CrossDomainPermission::ReadContent),
        "write_reference" => Ok(CrossDomainPermission::WriteReference),
        _ => Err(invalid("unknown external-reference permission")),
    }
}
pub(super) fn parse_external_reference_state(
    s: &str,
) -> Result<ExternalReferenceState, DatabaseError> {
    match s {
        "authorized" => Ok(ExternalReferenceState::Authorized),
        "unresolved" => Ok(ExternalReferenceState::Unresolved),
        "unavailable" => Ok(ExternalReferenceState::Unavailable),
        "revoked" => Ok(ExternalReferenceState::Revoked),
        _ => Err(invalid("unknown external-reference state")),
    }
}
pub(super) fn validate_actor(a: &RequestActor) -> Result<(), DatabaseError> {
    validate_id("actor principal", &a.principal_id)?;
    validate_id("actor domain", &a.domain_id)
}
pub(super) fn validate_id(label: &str, s: &str) -> Result<(), DatabaseError> {
    if s.is_empty() || s.len() > MAX_ID || s.as_bytes().contains(&0) {
        Err(invalid(format!(
            "{label} must be 1..={MAX_ID} bytes and contain no NUL"
        )))
    } else {
        Ok(())
    }
}
pub(super) fn to_i64(v: Option<u64>) -> Result<Option<i64>, DatabaseError> {
    v.map(|n| i64::try_from(n).map_err(|_| invalid("temporal value exceeds SQLite integer range")))
        .transpose()
}
pub(super) fn invalid(s: impl Into<String>) -> DatabaseError {
    DatabaseError::InvalidInput(s.into())
}
pub(super) fn hex(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        use std::fmt::Write;
        let _ = write!(out, "{b:02x}");
    }
    out
}
