use std::time::{SystemTime, UNIX_EPOCH};

use rusqlite::{OptionalExtension, TransactionBehavior, params};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::{Database, DatabaseError, records::*};

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RepresentationKind {
    LexicalContext,
    NumericalTq4,
    StructuralRegion,
    GraphProjection,
}

impl RepresentationKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::LexicalContext => "lexical_context",
            Self::NumericalTq4 => "numerical_tq4",
            Self::StructuralRegion => "structural_region",
            Self::GraphProjection => "graph_projection",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, DatabaseError> {
        match raw {
            "lexical_context" => Ok(Self::LexicalContext),
            "numerical_tq4" => Ok(Self::NumericalTq4),
            "structural_region" => Ok(Self::StructuralRegion),
            "graph_projection" => Ok(Self::GraphProjection),
            _ => Err(DatabaseError::InvalidInput(format!(
                "unknown representation_kind {raw:?}"
            ))),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RepresentationStatus {
    Active,
    Stale,
    Retired,
    Failed,
}

impl RepresentationStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Active => "active",
            Self::Stale => "stale",
            Self::Retired => "retired",
            Self::Failed => "failed",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, DatabaseError> {
        match raw {
            "active" => Ok(Self::Active),
            "stale" => Ok(Self::Stale),
            "retired" => Ok(Self::Retired),
            "failed" => Ok(Self::Failed),
            _ => Err(DatabaseError::InvalidInput(format!(
                "unknown representation status {raw:?}"
            ))),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ResolutionKind {
    Document,
    Session,
    Episode,
    ChapterRegion,
    ParagraphMessage,
    SentenceObservation,
    Occurrence,
    Relationship,
    Record,
}

impl ResolutionKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Document => "document",
            Self::Session => "session",
            Self::Episode => "episode",
            Self::ChapterRegion => "chapter_region",
            Self::ParagraphMessage => "paragraph_message",
            Self::SentenceObservation => "sentence_observation",
            Self::Occurrence => "occurrence",
            Self::Relationship => "relationship",
            Self::Record => "record",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, DatabaseError> {
        match raw {
            "document" => Ok(Self::Document),
            "session" => Ok(Self::Session),
            "episode" => Ok(Self::Episode),
            "chapter_region" => Ok(Self::ChapterRegion),
            "paragraph_message" => Ok(Self::ParagraphMessage),
            "sentence_observation" => Ok(Self::SentenceObservation),
            "occurrence" => Ok(Self::Occurrence),
            "relationship" => Ok(Self::Relationship),
            "record" => Ok(Self::Record),
            _ => Err(DatabaseError::InvalidInput(format!(
                "unknown resolution_kind {raw:?}"
            ))),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct RepresentationGeneration {
    pub generation_id: String,
    pub domain_id: String,
    pub producer_id: String,
    pub kind: RepresentationKind,
    pub configuration_digest: String,
    pub model_identity_json: String,
    pub status: RepresentationStatus,
    pub source_count: usize,
    pub entry_count: usize,
    pub byte_size: u64,
    pub failure_reason: Option<String>,
    pub created_commit_id: String,
    pub last_verified_unix_ms: u64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ContextualEntryInput {
    pub entry_id: String,
    pub key: RecordKey,
    pub revision_id: String,
    pub resolution: ResolutionKind,
    pub byte_start: u64,
    pub byte_end: u64,
    pub title: String,
    pub project_id: Option<String>,
    pub campaign_id: Option<String>,
    pub chapter_or_section: Option<String>,
    pub session_id: Option<String>,
    pub speaker_id: Option<String>,
    pub branch_id: Option<String>,
    pub epistemic_layer: Option<String>,
    pub holder_id: Option<String>,
    pub disclosure_ordinal: Option<u64>,
    pub family: Family,
    pub lifecycle: Lifecycle,
    pub access_tier: AccessTier,
    pub owner_principal_id: String,
    pub temporal_min: Option<i64>,
    pub temporal_max: Option<i64>,
    pub entities: Vec<String>,
    pub relationships: Vec<String>,
    pub contextual_keys_text: String,
    pub body_text: String,
    pub content_sha256: String,
}

#[derive(Clone, Debug, PartialEq)]
pub struct NumericalVectorInput {
    pub entry_id: String,
    pub key: RecordKey,
    pub revision_id: String,
    pub resolution: ResolutionKind,
    pub byte_start: u64,
    pub byte_end: u64,
    pub space_id: String,
    pub model_id: String,
    pub role: String,
    pub dimension: u32,
    pub bits_per_coord: u8,
    pub normalized: bool,
    pub metric: String,
    pub tq4_codes: Vec<u8>,
    pub tq4_scale: f32,
    pub exact_f32: Option<Vec<u8>>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct StoredNumericalEntry {
    pub entry_id: String,
    pub generation_id: String,
    pub key: RecordKey,
    pub revision_id: String,
    pub resolution: ResolutionKind,
    pub byte_start: u64,
    pub byte_end: u64,
    pub space_id: String,
    pub model_id: String,
    pub role: String,
    pub dimension: u32,
    pub bits_per_coord: u8,
    pub normalized: bool,
    pub metric: String,
    pub tq4_codes: Vec<u8>,
    pub tq4_scale: f32,
    pub exact_f32: Option<Vec<u8>>,
}

#[derive(Clone, Debug)]
pub struct EligibleContextQuery<'a> {
    pub domain_id: &'a str,
    pub generation_id: Option<&'a str>,
    pub families: &'a [Family],
    pub branch_id: Option<&'a str>,
    pub include_world_truth: bool,
    pub holder_id: Option<&'a str>,
    pub max_disclosure_ordinal: Option<u64>,
    pub allow_non_current: bool,
    pub temporal_min: Option<i64>,
    pub temporal_max: Option<i64>,
    pub limit: usize,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct StoredContextualEntry {
    pub entry_id: String,
    pub generation_id: String,
    pub key: RecordKey,
    pub revision_id: String,
    pub is_current: bool,
    pub resolution: ResolutionKind,
    pub byte_start: u64,
    pub byte_end: u64,
    pub title: String,
    pub project_id: Option<String>,
    pub campaign_id: Option<String>,
    pub chapter_or_section: Option<String>,
    pub session_id: Option<String>,
    pub speaker_id: Option<String>,
    pub branch_id: Option<String>,
    pub epistemic_layer: Option<String>,
    pub holder_id: Option<String>,
    pub disclosure_ordinal: Option<u64>,
    pub family: Family,
    pub lifecycle: Lifecycle,
    pub access_tier: AccessTier,
    pub owner_principal_id: String,
    pub temporal_min: Option<i64>,
    pub temporal_max: Option<i64>,
    pub entities: Vec<String>,
    pub relationships: Vec<String>,
    pub contextual_keys_text: String,
    pub body_text: String,
    pub content_sha256: String,
}

#[derive(Clone, Debug)]
pub struct ContextualIndexDoc {
    pub entry_id: String,
    pub resource_id: String,
    pub revision_id: String,
    pub local_id: String,
    pub byte_start: u64,
    pub title: String,
    pub contextual_keys_text: String,
    pub body_text: String,
    pub family: Family,
    pub access_tier: AccessTier,
    pub branch_id: Option<String>,
    pub epistemic_layer: Option<String>,
    pub holder_id: Option<String>,
    pub disclosure_ordinal: Option<i64>,
    pub owner_principal_id: String,
    pub temporal_min: Option<i64>,
    pub temporal_max: Option<i64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GraphSnapshotNode {
    pub domain_id: String,
    pub local_id: String,
    pub revision_id: String,
    pub is_current: bool,
    pub family: Family,
    pub record_kind: String,
    pub lifecycle: Lifecycle,
    pub access_tier: AccessTier,
    pub title: String,
    pub payload_digest: String,
    pub payload_length: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GraphSnapshotEdge {
    pub relation_id: String,
    pub relation_kind: String,
    pub from_idx: usize,
    pub to_idx: usize,
    pub rationale: String,
    pub created_commit_id: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GraphSnapshotResult {
    pub generation_commit_id: String,
    pub domains: Vec<String>,
    pub total_authorized_nodes: usize,
    pub total_authorized_edges: usize,
    pub node_offset: usize,
    pub truncated: bool,
    pub nodes: Vec<GraphSnapshotNode>,
    pub edges: Vec<GraphSnapshotEdge>,
}

pub trait DatabaseRepresentationExt {
    fn publish_contextual_generation(
        &mut self,
        actor: &RequestActor,
        generation: &RepresentationGeneration,
        entries: &[ContextualEntryInput],
        retire_prior_active: bool,
    ) -> Result<(), DatabaseError>;
    fn publish_numerical_generation(
        &mut self,
        actor: &RequestActor,
        generation: &RepresentationGeneration,
        entries: &[NumericalVectorInput],
        retire_prior_active: bool,
    ) -> Result<(), DatabaseError>;
    fn mark_representation_status(
        &mut self,
        actor: &RequestActor,
        domain_id: &str,
        generation_id: &str,
        status: RepresentationStatus,
        failure_reason: Option<&str>,
    ) -> Result<(), DatabaseError>;
    fn list_representation_generations(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        kind: Option<RepresentationKind>,
    ) -> Result<Vec<RepresentationGeneration>, DatabaseError>;
    fn query_eligible_contextual_entries(
        &self,
        actor: &RequestActor,
        q: &EligibleContextQuery<'_>,
    ) -> Result<Vec<StoredContextualEntry>, DatabaseError>;
    fn load_contextual_generation_for_indexing(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        generation_id: &str,
    ) -> Result<Vec<ContextualIndexDoc>, DatabaseError>;
    fn query_authorized_domain_heads(
        &self,
        actor: &RequestActor,
        domain_id: &str,
    ) -> Result<(MemberRole, std::collections::HashMap<String, String>), DatabaseError>;
    fn fetch_contextual_entries_by_ids(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        generation_id: &str,
        entry_ids: &[String],
    ) -> Result<Vec<StoredContextualEntry>, DatabaseError>;
    fn query_eligible_numerical_entries(
        &self,
        actor: &RequestActor,
        q: &EligibleContextQuery<'_>,
        space_id: Option<&str>,
    ) -> Result<Vec<StoredNumericalEntry>, DatabaseError>;
    fn check_domain_read_access(
        &self,
        actor: &RequestActor,
        domain_id: &str,
    ) -> Result<MemberRole, DatabaseError>;
    fn has_active_cross_domain_grant(
        &self,
        actor: &RequestActor,
        from_domain: &str,
        to_domain: &str,
        permission: &str,
    ) -> Result<bool, DatabaseError>;
    fn list_record_revisions_for_recall(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        families: &[Family],
        branch_id: Option<&str>,
        limit: usize,
    ) -> Result<Vec<RecordSummary>, DatabaseError>;
    fn check_record_read_eligibility(
        &self,
        actor: &RequestActor,
        reference: &RecordRef,
    ) -> Result<(bool, Family), DatabaseError>;
    fn list_relation_seed_records(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        limit: usize,
    ) -> Result<Vec<RecordRef>, DatabaseError>;
    #[allow(clippy::too_many_arguments)]
    fn query_graph_snapshot(
        &self,
        principal_id: &str,
        domains: &[String],
        kinds: &[String],
        max_nodes: usize,
        max_edges: usize,
        node_offset: usize,
        check_commit_only: bool,
    ) -> Result<GraphSnapshotResult, DatabaseError>;

    fn list_all_memory_relations_from(
        &self,
        actor: &RequestActor,
        from: &RecordRef,
    ) -> Result<Vec<(String, String, RecordRef, String)>, DatabaseError>;
}

pub(crate) fn require_active_domain_role(
    conn: &rusqlite::Connection,
    actor: &RequestActor,
    domain_id: &str,
    allowed: &[MemberRole],
    action: &str,
) -> Result<MemberRole, DatabaseError> {
    if actor.domain_id != domain_id {
        return Err(DatabaseError::PermissionDenied(
            "representation operation requires the authenticated domain".into(),
        ));
    }
    let role = crate::memory::support::require_role_conn(conn, &actor.principal_id, domain_id, allowed)?;
    crate::memory::support::require_scope_conn(conn, &actor.principal_id, domain_id, action)?;
    Ok(role)
}

pub(crate) fn ensure_commit_log(
    tx: &rusqlite::Transaction<'_>,
    commit_id: &str,
    idem: &str,
    tag: &[u8],
) -> Result<(), DatabaseError> {
    let exists: bool = tx.query_row(
        "SELECT EXISTS(SELECT 1 FROM commit_log WHERE commit_id=?1)",
        [commit_id],
        |r| r.get(0),
    )?;
    if exists {
        return Ok(());
    }
    let digest: [u8; 32] = Sha256::digest(tag).into();
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| DatabaseError::ClockBeforeEpoch)?
        .as_millis() as i64;
    tx.execute(
        "INSERT INTO commit_log(commit_id,idempotency_key,request_digest,committed_unix_ms) VALUES(?1,?2,?3,?4)",
        params![commit_id, idem, digest.as_slice(), now],
    )?;
    Ok(())
}

impl DatabaseRepresentationExt for Database {
    fn publish_contextual_generation(
        &mut self,
        actor: &RequestActor,
        generation: &RepresentationGeneration,
        entries: &[ContextualEntryInput],
        retire_prior_active: bool,
    ) -> Result<(), DatabaseError> {
        require_active_domain_role(
            &self.conn,
            actor,
            &generation.domain_id,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Agent,
            ],
            "write",
        )?;
        let tx = self
            .conn
            .transaction_with_behavior(TransactionBehavior::Immediate)?;
        ensure_commit_log(
            &tx,
            &generation.created_commit_id,
            &format!("rep:ctx:{}", generation.generation_id),
            generation.generation_id.as_bytes(),
        )?;
        if retire_prior_active && generation.status == RepresentationStatus::Active {
            tx.execute(
                "UPDATE representation_generation SET status='retired' WHERE domain_id=?1 AND representation_kind=?2 AND status='active'",
                params![generation.domain_id, generation.kind.as_str()],
            )?;
        }
        tx.execute(
            "INSERT INTO representation_generation(generation_id,domain_id,producer_id,representation_kind,configuration_digest,model_identity_json,status,source_count,entry_count,byte_size,failure_reason,created_commit_id,last_verified_unix_ms)
             VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13)",
            params![
                generation.generation_id,
                generation.domain_id,
                generation.producer_id,
                generation.kind.as_str(),
                generation.configuration_digest,
                generation.model_identity_json,
                generation.status.as_str(),
                generation.source_count as i64,
                entries.len() as i64,
                generation.byte_size as i64,
                generation.failure_reason,
                generation.created_commit_id,
                generation.last_verified_unix_ms as i64
            ],
        )?;
        for e in entries {
            if e.key.domain_id != generation.domain_id {
                return Err(DatabaseError::PermissionDenied(
                    "derived representation entries must stay within owning domain".into(),
                ));
            }
            let entities_json = serde_json::to_string(&e.entities)
                .map_err(|err| DatabaseError::InvalidInput(err.to_string()))?;
            let rels_json = serde_json::to_string(&e.relationships)
                .map_err(|err| DatabaseError::InvalidInput(err.to_string()))?;
            tx.execute(
                "INSERT INTO contextual_entry(entry_id,generation_id,domain_id,resource_id,revision_id,resolution_kind,byte_start,byte_end,title,project_id,campaign_id,chapter_or_section,session_id,speaker_id,branch_id,epistemic_layer,holder_id,disclosure_ordinal,family,lifecycle,access_tier,owner_principal_id,temporal_min,temporal_max,entities_json,relationships_json,contextual_keys_text,body_text,content_sha256)
                 VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16,?17,?18,?19,?20,?21,?22,?23,?24,?25,?26,?27,?28,?29)",
                params![
                    e.entry_id,
                    generation.generation_id,
                    generation.domain_id,
                    e.key.physical_id(),
                    e.revision_id,
                    e.resolution.as_str(),
                    e.byte_start as i64,
                    e.byte_end as i64,
                    e.title,
                    e.project_id,
                    e.campaign_id,
                    e.chapter_or_section,
                    e.session_id,
                    e.speaker_id,
                    e.branch_id,
                    e.epistemic_layer,
                    e.holder_id,
                    e.disclosure_ordinal.map(|v| v as i64),
                    e.family.as_str(),
                    e.lifecycle.as_str(),
                    e.access_tier.as_str(),
                    e.owner_principal_id,
                    e.temporal_min,
                    e.temporal_max,
                    entities_json,
                    rels_json,
                    e.contextual_keys_text,
                    e.body_text,
                    e.content_sha256
                ],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    fn publish_numerical_generation(
        &mut self,
        actor: &RequestActor,
        generation: &RepresentationGeneration,
        entries: &[NumericalVectorInput],
        retire_prior_active: bool,
    ) -> Result<(), DatabaseError> {
        require_active_domain_role(
            &self.conn,
            actor,
            &generation.domain_id,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Agent,
            ],
            "write",
        )?;
        let tx = self
            .conn
            .transaction_with_behavior(TransactionBehavior::Immediate)?;
        ensure_commit_log(
            &tx,
            &generation.created_commit_id,
            &format!("rep:num:{}", generation.generation_id),
            generation.generation_id.as_bytes(),
        )?;
        if retire_prior_active && generation.status == RepresentationStatus::Active {
            tx.execute(
                "UPDATE representation_generation SET status='retired' WHERE domain_id=?1 AND representation_kind=?2 AND status='active'",
                params![generation.domain_id, generation.kind.as_str()],
            )?;
        }
        tx.execute(
            "INSERT INTO representation_generation(generation_id,domain_id,producer_id,representation_kind,configuration_digest,model_identity_json,status,source_count,entry_count,byte_size,failure_reason,created_commit_id,last_verified_unix_ms)
             VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13)",
            params![
                generation.generation_id,
                generation.domain_id,
                generation.producer_id,
                generation.kind.as_str(),
                generation.configuration_digest,
                generation.model_identity_json,
                generation.status.as_str(),
                generation.source_count as i64,
                entries.len() as i64,
                generation.byte_size as i64,
                generation.failure_reason,
                generation.created_commit_id,
                generation.last_verified_unix_ms as i64
            ],
        )?;
        for e in entries {
            if e.key.domain_id != generation.domain_id {
                return Err(DatabaseError::PermissionDenied(
                    "numerical entries must stay within owning domain".into(),
                ));
            }
            tx.execute(
                "INSERT INTO numerical_vector_entry(entry_id,generation_id,domain_id,resource_id,revision_id,resolution_kind,byte_start,byte_end,space_id,model_id,role,dimension,bits_per_coord,normalized,metric,tq4_codes,tq4_scale,exact_f32)
                 VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16,?17,?18)",
                params![
                    e.entry_id,
                    generation.generation_id,
                    generation.domain_id,
                    e.key.physical_id(),
                    e.revision_id,
                    e.resolution.as_str(),
                    e.byte_start as i64,
                    e.byte_end as i64,
                    e.space_id,
                    e.model_id,
                    e.role,
                    e.dimension as i64,
                    e.bits_per_coord as i64,
                    e.normalized as i64,
                    e.metric,
                    e.tq4_codes.as_slice(),
                    e.tq4_scale as f64,
                    e.exact_f32.as_deref()
                ],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    fn mark_representation_status(
        &mut self,
        actor: &RequestActor,
        domain_id: &str,
        generation_id: &str,
        status: RepresentationStatus,
        failure_reason: Option<&str>,
    ) -> Result<(), DatabaseError> {
        require_active_domain_role(
            &self.conn,
            actor,
            domain_id,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Agent,
            ],
            "write",
        )?;
        let updated = self.conn.execute(
            "UPDATE representation_generation SET status=?1, failure_reason=?2 WHERE domain_id=?3 AND generation_id=?4",
            params![status.as_str(), failure_reason, domain_id, generation_id],
        )?;
        if updated == 0 {
            return Err(DatabaseError::TypedRecordNotFound);
        }
        Ok(())
    }

    fn list_representation_generations(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        kind: Option<RepresentationKind>,
    ) -> Result<Vec<RepresentationGeneration>, DatabaseError> {
        require_active_domain_role(
            &self.conn,
            actor,
            domain_id,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Reader,
                MemberRole::Agent,
            ],
            "read",
        )?;
        let mut stmt = self.conn.prepare(
            "SELECT generation_id,domain_id,producer_id,representation_kind,configuration_digest,model_identity_json,status,source_count,entry_count,byte_size,failure_reason,created_commit_id,last_verified_unix_ms
             FROM representation_generation
             WHERE domain_id=?1 AND (?2 IS NULL OR representation_kind=?2)
             ORDER BY last_verified_unix_ms DESC, generation_id DESC",
        )?;
        let rows = stmt.query_map(params![domain_id, kind.map(RepresentationKind::as_str)], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, String>(3)?,
                r.get::<_, String>(4)?,
                r.get::<_, String>(5)?,
                r.get::<_, String>(6)?,
                r.get::<_, i64>(7)?,
                r.get::<_, i64>(8)?,
                r.get::<_, i64>(9)?,
                r.get::<_, Option<String>>(10)?,
                r.get::<_, String>(11)?,
                r.get::<_, i64>(12)?,
            ))
        })?;
        let mut out = Vec::new();
        for row in rows {
            let v = row?;
            out.push(RepresentationGeneration {
                generation_id: v.0,
                domain_id: v.1,
                producer_id: v.2,
                kind: RepresentationKind::parse(&v.3)?,
                configuration_digest: v.4,
                model_identity_json: v.5,
                status: RepresentationStatus::parse(&v.6)?,
                source_count: v.7.max(0) as usize,
                entry_count: v.8.max(0) as usize,
                byte_size: v.9.max(0) as u64,
                failure_reason: v.10,
                created_commit_id: v.11,
                last_verified_unix_ms: v.12.max(0) as u64,
            });
        }
        Ok(out)
    }

    fn query_eligible_contextual_entries(
        &self,
        actor: &RequestActor,
        q: &EligibleContextQuery<'_>,
    ) -> Result<Vec<StoredContextualEntry>, DatabaseError> {
        let role = require_active_domain_role(
            &self.conn,
            actor,
            q.domain_id,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Reader,
                MemberRole::Agent,
            ],
            "read",
        )?;
        let gen_id: Option<String> = match q.generation_id {
            Some(g) => Some(g.to_owned()),
            None => self
                .conn
                .query_row(
                    "SELECT generation_id FROM representation_generation WHERE domain_id=?1 AND representation_kind='lexical_context' AND status='active' ORDER BY last_verified_unix_ms DESC LIMIT 1",
                    [q.domain_id],
                    |r| r.get(0),
                )
                .optional()?,
        };
        let Some(gen_id) = gen_id else {
            return Ok(Vec::new());
        };
        let mut stmt = self.conn.prepare(
            "SELECT c.entry_id,c.generation_id,c.resource_id,c.revision_id,r.current_revision_id,c.resolution_kind,c.byte_start,c.byte_end,c.title,c.project_id,c.campaign_id,c.chapter_or_section,c.session_id,c.speaker_id,c.branch_id,c.epistemic_layer,c.holder_id,c.disclosure_ordinal,c.family,c.lifecycle,c.access_tier,c.owner_principal_id,c.temporal_min,c.temporal_max,c.entities_json,c.relationships_json,c.contextual_keys_text,c.body_text,c.content_sha256,
                    head_tr.access_tier, head_tr.owner_principal_id
             FROM contextual_entry c
             JOIN resource r ON r.resource_id=c.resource_id
             JOIN typed_record head_tr ON head_tr.resource_id=r.resource_id AND head_tr.revision_id=r.current_revision_id
             WHERE c.domain_id=?1 AND c.generation_id=?2
               AND (?3 IS NULL OR c.branch_id=?3)
               AND (?4 = 1 OR r.current_revision_id=c.revision_id)
               AND (c.access_tier='domain_shared' OR (c.access_tier='private' AND c.owner_principal_id=?5) OR (c.access_tier='sealed' AND ?6 = 1))
               AND (head_tr.access_tier='domain_shared' OR (head_tr.access_tier='private' AND head_tr.owner_principal_id=?5) OR (head_tr.access_tier='sealed' AND ?6 = 1))
             LIMIT ?7",
        )?;
        let is_custodian = i64::from(role == MemberRole::Custodian);
        let rows = stmt.query_map(
            params![
                q.domain_id,
                gen_id,
                q.branch_id,
                i64::from(q.allow_non_current),
                actor.principal_id,
                is_custodian,
                q.limit.clamp(1, 50_000) as i64
            ],
            |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, String>(5)?,
                    r.get::<_, i64>(6)?,
                    r.get::<_, i64>(7)?,
                    r.get::<_, String>(8)?,
                    r.get::<_, Option<String>>(9)?,
                    r.get::<_, Option<String>>(10)?,
                    r.get::<_, Option<String>>(11)?,
                    r.get::<_, Option<String>>(12)?,
                    r.get::<_, Option<String>>(13)?,
                    r.get::<_, Option<String>>(14)?,
                    r.get::<_, Option<String>>(15)?,
                    r.get::<_, Option<String>>(16)?,
                    r.get::<_, Option<i64>>(17)?,
                    r.get::<_, String>(18)?,
                    r.get::<_, String>(19)?,
                    r.get::<_, String>(20)?,
                    r.get::<_, String>(21)?,
                    r.get::<_, Option<i64>>(22)?,
                    r.get::<_, Option<i64>>(23)?,
                    r.get::<_, String>(24)?,
                    r.get::<_, String>(25)?,
                    r.get::<_, String>(26)?,
                    r.get::<_, String>(27)?,
                    r.get::<_, String>(28)?,
                ))
            },
        )?;
        let mut out = Vec::new();
        for row in rows {
            let v = row?;
            let (_, local_id) = crate::memory::support::split_physical(&v.2)?;
            let family = crate::memory::support::parse_family(&v.18)?;
            if !passes_perspective_and_temporal_eligibility(
                family,
                v.15.as_deref(),
                v.16.as_deref(),
                v.17,
                &v.21,
                v.22,
                v.23,
                role,
                actor,
                q,
            ) {
                continue;
            }
            let entities: Vec<String> = serde_json::from_str(&v.24).unwrap_or_default();
            let relationships: Vec<String> = serde_json::from_str(&v.25).unwrap_or_default();
            out.push(StoredContextualEntry {
                entry_id: v.0,
                generation_id: v.1,
                key: RecordKey::new(q.domain_id, local_id),
                is_current: v.3 == v.4,
                revision_id: v.3,
                resolution: ResolutionKind::parse(&v.5)?,
                byte_start: v.6.max(0) as u64,
                byte_end: v.7.max(0) as u64,
                title: v.8,
                project_id: v.9,
                campaign_id: v.10,
                chapter_or_section: v.11,
                session_id: v.12,
                speaker_id: v.13,
                branch_id: v.14,
                epistemic_layer: v.15,
                holder_id: v.16,
                disclosure_ordinal: v.17.map(|n| n.max(0) as u64),
                family,
                lifecycle: crate::memory::support::parse_lifecycle(&v.19)?,
                access_tier: crate::memory::support::parse_access(&v.20)?,
                owner_principal_id: v.21,
                temporal_min: v.22,
                temporal_max: v.23,
                entities,
                relationships,
                contextual_keys_text: v.26,
                body_text: v.27,
                content_sha256: v.28,
            });
        }
        Ok(out)
    }

    fn load_contextual_generation_for_indexing(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        generation_id: &str,
    ) -> Result<Vec<ContextualIndexDoc>, DatabaseError> {
        require_active_domain_role(
            &self.conn,
            actor,
            domain_id,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Reader,
                MemberRole::Agent,
            ],
            "read",
        )?;
        let mut stmt = self.conn.prepare(
            "SELECT c.entry_id,c.resource_id,c.revision_id,c.byte_start,c.title,c.contextual_keys_text,c.body_text,
                    c.family,c.access_tier,c.branch_id,c.epistemic_layer,c.holder_id,c.disclosure_ordinal,
                    c.owner_principal_id,c.temporal_min,c.temporal_max
             FROM contextual_entry c
             WHERE c.domain_id=?1 AND c.generation_id=?2
             ORDER BY c.entry_id ASC",
        )?;
        let rows = stmt.query_map(params![domain_id, generation_id], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, i64>(3)?,
                r.get::<_, String>(4)?,
                r.get::<_, String>(5)?,
                r.get::<_, String>(6)?,
                r.get::<_, String>(7)?,
                r.get::<_, String>(8)?,
                r.get::<_, Option<String>>(9)?,
                r.get::<_, Option<String>>(10)?,
                r.get::<_, Option<String>>(11)?,
                r.get::<_, Option<i64>>(12)?,
                r.get::<_, String>(13)?,
                r.get::<_, Option<i64>>(14)?,
                r.get::<_, Option<i64>>(15)?,
            ))
        })?;
        let mut out = Vec::new();
        for row in rows {
            let v = row?;
            let (_, local_id) = crate::memory::support::split_physical(&v.1)?;
            let family = crate::memory::support::parse_family(&v.7)?;
            let access_tier = crate::memory::support::parse_access(&v.8)?;
            out.push(ContextualIndexDoc {
                entry_id: v.0,
                resource_id: v.1.clone(),
                revision_id: v.2,
                local_id: local_id.to_owned(),
                byte_start: v.3.max(0) as u64,
                title: v.4,
                contextual_keys_text: v.5,
                body_text: v.6,
                family,
                access_tier,
                branch_id: v.9,
                epistemic_layer: v.10,
                holder_id: v.11,
                disclosure_ordinal: v.12,
                owner_principal_id: v.13,
                temporal_min: v.14,
                temporal_max: v.15,
            });
        }
        Ok(out)
    }

    fn query_authorized_domain_heads(
        &self,
        actor: &RequestActor,
        domain_id: &str,
    ) -> Result<(MemberRole, std::collections::HashMap<String, String>), DatabaseError> {
        let role = require_active_domain_role(
            &self.conn,
            actor,
            domain_id,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Reader,
                MemberRole::Agent,
            ],
            "read",
        )?;
        let is_custodian = i64::from(role == MemberRole::Custodian);
        let mut stmt = self.conn.prepare(
            "SELECT r.resource_id, r.current_revision_id
             FROM typed_record head_tr
             JOIN resource r ON r.resource_id=head_tr.resource_id AND r.current_revision_id=head_tr.revision_id
             WHERE head_tr.domain_id=?1
               AND (head_tr.access_tier='domain_shared' OR (head_tr.access_tier='private' AND head_tr.owner_principal_id=?2) OR (head_tr.access_tier='sealed' AND ?3 = 1))",
        )?;
        let rows = stmt.query_map(params![domain_id, actor.principal_id, is_custodian], |r| {
            Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
        })?;
        let mut out = std::collections::HashMap::new();
        for row in rows {
            let (res_id, rev_id) = row?;
            out.insert(res_id, rev_id);
        }
        Ok((role, out))
    }

    fn fetch_contextual_entries_by_ids(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        generation_id: &str,
        entry_ids: &[String],
    ) -> Result<Vec<StoredContextualEntry>, DatabaseError> {
        let role = require_active_domain_role(
            &self.conn,
            actor,
            domain_id,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Reader,
                MemberRole::Agent,
            ],
            "read",
        )?;
        if entry_ids.is_empty() {
            return Ok(Vec::new());
        }
        let is_custodian = i64::from(role == MemberRole::Custodian);
        let mut stmt = self.conn.prepare(
            "SELECT c.entry_id,c.generation_id,c.resource_id,c.revision_id,r.current_revision_id,c.resolution_kind,c.byte_start,c.byte_end,c.title,c.project_id,c.campaign_id,c.chapter_or_section,c.session_id,c.speaker_id,c.branch_id,c.epistemic_layer,c.holder_id,c.disclosure_ordinal,c.family,c.lifecycle,c.access_tier,c.owner_principal_id,c.temporal_min,c.temporal_max,c.entities_json,c.relationships_json,'','',c.content_sha256
             FROM contextual_entry c
             JOIN resource r ON r.resource_id=c.resource_id
             JOIN typed_record head_tr ON head_tr.resource_id=r.resource_id AND head_tr.revision_id=r.current_revision_id
             WHERE c.entry_id=?1 AND c.domain_id=?2 AND c.generation_id=?3
               AND (c.access_tier='domain_shared' OR (c.access_tier='private' AND c.owner_principal_id=?4) OR (c.access_tier='sealed' AND ?5 = 1))
               AND (head_tr.access_tier='domain_shared' OR (head_tr.access_tier='private' AND head_tr.owner_principal_id=?4) OR (head_tr.access_tier='sealed' AND ?5 = 1))",
        )?;
        let mut out = Vec::with_capacity(entry_ids.len());
        for entry_id in entry_ids {
            let row = stmt
                .query_row(
                    params![entry_id, domain_id, generation_id, actor.principal_id, is_custodian],
                    |r| {
                        Ok((
                            r.get::<_, String>(0)?,
                            r.get::<_, String>(1)?,
                            r.get::<_, String>(2)?,
                            r.get::<_, String>(3)?,
                            r.get::<_, String>(4)?,
                            r.get::<_, String>(5)?,
                            r.get::<_, i64>(6)?,
                            r.get::<_, i64>(7)?,
                            r.get::<_, String>(8)?,
                            r.get::<_, Option<String>>(9)?,
                            r.get::<_, Option<String>>(10)?,
                            r.get::<_, Option<String>>(11)?,
                            r.get::<_, Option<String>>(12)?,
                            r.get::<_, Option<String>>(13)?,
                            r.get::<_, Option<String>>(14)?,
                            r.get::<_, Option<String>>(15)?,
                            r.get::<_, Option<String>>(16)?,
                            r.get::<_, Option<i64>>(17)?,
                            r.get::<_, String>(18)?,
                            r.get::<_, String>(19)?,
                            r.get::<_, String>(20)?,
                            r.get::<_, String>(21)?,
                            r.get::<_, Option<i64>>(22)?,
                            r.get::<_, Option<i64>>(23)?,
                            r.get::<_, String>(24)?,
                            r.get::<_, String>(25)?,
                            r.get::<_, String>(26)?,
                            r.get::<_, String>(27)?,
                            r.get::<_, String>(28)?,
                        ))
                    },
                )
                .optional()?;
            if let Some(v) = row {
                let (_, local_id) = crate::memory::support::split_physical(&v.2)?;
                let family = crate::memory::support::parse_family(&v.18)?;
                let entities: Vec<String> = serde_json::from_str(&v.24).unwrap_or_default();
                let relationships: Vec<String> = serde_json::from_str(&v.25).unwrap_or_default();
                out.push(StoredContextualEntry {
                    entry_id: v.0,
                    generation_id: v.1,
                    key: RecordKey::new(domain_id, local_id),
                    is_current: v.3 == v.4,
                    revision_id: v.3,
                    resolution: ResolutionKind::parse(&v.5)?,
                    byte_start: v.6.max(0) as u64,
                    byte_end: v.7.max(0) as u64,
                    title: v.8,
                    project_id: v.9,
                    campaign_id: v.10,
                    chapter_or_section: v.11,
                    session_id: v.12,
                    speaker_id: v.13,
                    branch_id: v.14,
                    epistemic_layer: v.15,
                    holder_id: v.16,
                    disclosure_ordinal: v.17.map(|n| n.max(0) as u64),
                    family,
                    lifecycle: crate::memory::support::parse_lifecycle(&v.19)?,
                    access_tier: crate::memory::support::parse_access(&v.20)?,
                    owner_principal_id: v.21,
                    temporal_min: v.22,
                    temporal_max: v.23,
                    entities,
                    relationships,
                    contextual_keys_text: v.26,
                    body_text: v.27,
                    content_sha256: v.28,
                });
            }
        }
        Ok(out)
    }

    fn query_eligible_numerical_entries(
        &self,
        actor: &RequestActor,
        q: &EligibleContextQuery<'_>,
        space_id: Option<&str>,
    ) -> Result<Vec<StoredNumericalEntry>, DatabaseError> {
        let role = require_active_domain_role(
            &self.conn,
            actor,
            q.domain_id,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Reader,
                MemberRole::Agent,
            ],
            "read",
        )?;
        let Some(gen_id) = q.generation_id else {
            return Ok(Vec::new());
        };
        let is_custodian = i64::from(role == MemberRole::Custodian);
        let mut stmt = self.conn.prepare(
            "SELECT n.entry_id,n.generation_id,n.resource_id,n.revision_id,n.resolution_kind,n.byte_start,n.byte_end,n.space_id,n.model_id,n.role,n.dimension,n.bits_per_coord,n.normalized,n.metric,n.tq4_codes,n.tq4_scale,n.exact_f32,
                    tr.family,tr.owner_principal_id,tr.family_data_json,
                    (SELECT MIN(tc.lower_bound) FROM temporal_coordinate tc WHERE tc.resource_id=n.resource_id AND tc.revision_id=n.revision_id),
                    (SELECT MAX(tc.upper_bound) FROM temporal_coordinate tc WHERE tc.resource_id=n.resource_id AND tc.revision_id=n.revision_id)
             FROM numerical_vector_entry n
             JOIN resource r ON r.resource_id=n.resource_id
             JOIN typed_record tr ON tr.resource_id=n.resource_id AND tr.revision_id=n.revision_id
             JOIN typed_record head_tr ON head_tr.resource_id=r.resource_id AND head_tr.revision_id=r.current_revision_id
             WHERE n.domain_id=?1 AND n.generation_id=?2
               AND (?3 IS NULL OR n.space_id=?3)
               AND (?4 = 1 OR r.current_revision_id=n.revision_id)
               AND (?5 IS NULL OR tr.branch_id=?5)
               AND (tr.access_tier='domain_shared' OR (tr.access_tier='private' AND tr.owner_principal_id=?6) OR (tr.access_tier='sealed' AND ?7 = 1))
               AND (head_tr.access_tier='domain_shared' OR (head_tr.access_tier='private' AND head_tr.owner_principal_id=?6) OR (head_tr.access_tier='sealed' AND ?7 = 1))
             LIMIT ?8",
        )?;
        let rows = stmt.query_map(
            params![
                q.domain_id,
                gen_id,
                space_id,
                i64::from(q.allow_non_current),
                q.branch_id,
                actor.principal_id,
                is_custodian,
                q.limit.clamp(1, 50_000) as i64
            ],
            |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, i64>(5)?,
                    r.get::<_, i64>(6)?,
                    r.get::<_, String>(7)?,
                    r.get::<_, String>(8)?,
                    r.get::<_, String>(9)?,
                    r.get::<_, i64>(10)?,
                    r.get::<_, i64>(11)?,
                    r.get::<_, i64>(12)?,
                    r.get::<_, String>(13)?,
                    r.get::<_, Vec<u8>>(14)?,
                    r.get::<_, f64>(15)?,
                    r.get::<_, Option<Vec<u8>>>(16)?,
                    r.get::<_, String>(17)?,
                    r.get::<_, String>(18)?,
                    r.get::<_, String>(19)?,
                    r.get::<_, Option<i64>>(20)?,
                    r.get::<_, Option<i64>>(21)?,
                ))
            },
        )?;
        let mut out = Vec::new();
        for row in rows {
            let v = row?;
            let family = crate::memory::support::parse_family(&v.17)?;
            let env: Option<RecordEnvelope> = serde_json::from_str(&v.19).ok();
            let (layer, holder, disc_ord) = match env.as_ref().map(|e| &e.family_data) {
                Some(FamilyData::Narrative {
                    epistemic_layer,
                    holder_id,
                    disclosure_chapter,
                    ..
                }) => (
                    Some(epistemic_layer.as_str()),
                    holder_id.as_deref(),
                    disclosure_chapter.map(|d| d as i64),
                ),
                Some(FamilyData::Epistemic {
                    layer,
                    holder,
                    disclosure_ordinal,
                    ..
                }) => (
                    Some(layer.as_str()),
                    holder.as_deref(),
                    disclosure_ordinal.map(|d| d as i64),
                ),
                _ => (None, None, None),
            };
            if !passes_perspective_and_temporal_eligibility(
                family,
                layer,
                holder,
                disc_ord,
                &v.18,
                v.20,
                v.21,
                role,
                actor,
                q,
            ) {
                continue;
            }
            let (_, local_id) = crate::memory::support::split_physical(&v.2)?;
            out.push(StoredNumericalEntry {
                entry_id: v.0,
                generation_id: v.1,
                key: RecordKey::new(q.domain_id, local_id),
                revision_id: v.3,
                resolution: ResolutionKind::parse(&v.4)?,
                byte_start: v.5.max(0) as u64,
                byte_end: v.6.max(0) as u64,
                space_id: v.7,
                model_id: v.8,
                role: v.9,
                dimension: v.10.max(0) as u32,
                bits_per_coord: v.11.max(0) as u8,
                normalized: v.12 == 1,
                metric: v.13,
                tq4_codes: v.14,
                tq4_scale: v.15 as f32,
                exact_f32: v.16,
            });
        }
        Ok(out)
    }

    fn check_domain_read_access(
        &self,
        actor: &RequestActor,
        domain_id: &str,
    ) -> Result<MemberRole, DatabaseError> {
        require_active_domain_role(
            &self.conn,
            actor,
            domain_id,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Reader,
                MemberRole::Agent,
            ],
            "read",
        )
    }

    fn has_active_cross_domain_grant(
        &self,
        actor: &RequestActor,
        from_domain: &str,
        to_domain: &str,
        permission: &str,
    ) -> Result<bool, DatabaseError> {
        Ok(crate::memory::write::authorize_reference_conn(
            &self.conn,
            actor,
            from_domain,
            to_domain,
            permission,
        )
        .is_ok())
    }

    fn list_record_revisions_for_recall(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        families: &[Family],
        branch_id: Option<&str>,
        limit: usize,
    ) -> Result<Vec<RecordSummary>, DatabaseError> {
        let sql_family = (families.len() == 1).then(|| families[0]);
        let mut all = crate::DatabaseMemoryExt::list_records(
            self, actor, domain_id, sql_family, branch_id, limit,
        )?;
        if families.len() > 1 {
            all.retain(|r| families.contains(&r.family));
        }
        Ok(all)
    }

    fn check_record_read_eligibility(
        &self,
        actor: &RequestActor,
        reference: &RecordRef,
    ) -> Result<(bool, Family), DatabaseError> {
        let physical = reference.key.physical_id();
        let mut stmt = self.conn.prepare_cached(
            "SELECT t.domain_id, t.local_id, t.family, r.current_revision_id
             FROM typed_record t
             JOIN resource r ON r.resource_id = t.resource_id
             WHERE t.resource_id = ?1 AND t.revision_id = ?2",
        )?;
        let meta: (String, String, String, String) = stmt
            .query_row(params![physical, reference.revision_id], |r| {
                Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))
            })
            .optional()?
            .ok_or(DatabaseError::TypedRecordNotFound)?;
        if meta.0 != reference.key.domain_id || meta.1 != reference.key.local_id {
            return Err(DatabaseError::TypedRecordIntegrity(
                "domain-qualified identity disagrees with typed record".into(),
            ));
        }
        crate::memory::support::authorize_read_for_key(
            &self.conn,
            actor,
            &reference.key,
            &reference.revision_id,
        )?;
        Ok((
            meta.3 == reference.revision_id,
            crate::memory::support::parse_family(&meta.2)?,
        ))
    }

    fn list_relation_seed_records(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        limit: usize,
    ) -> Result<Vec<RecordRef>, DatabaseError> {
        if actor.domain_id != domain_id || limit == 0 || limit > 1_000 {
            return Err(DatabaseError::PermissionDenied(
                "relation seed lookup requires the authenticated domain and a bounded limit".into(),
            ));
        }
        let role = require_active_domain_role(
            &self.conn,
            actor,
            domain_id,
            &[
                MemberRole::Owner,
                MemberRole::Custodian,
                MemberRole::Editor,
                MemberRole::Reader,
                MemberRole::Agent,
            ],
            "read",
        )?;
        let is_custodian = i64::from(role == MemberRole::Custodian);
        let mut stmt = self.conn.prepare(
            "SELECT t.local_id, t.revision_id
             FROM typed_record t
             JOIN resource r ON r.resource_id = t.resource_id AND r.current_revision_id = t.revision_id
             WHERE t.domain_id = ?1
               AND (t.access_tier='domain_shared' OR (t.access_tier='private' AND t.owner_principal_id=?2) OR (t.access_tier='sealed' AND ?3 = 1))
               AND (
                   EXISTS (SELECT 1 FROM memory_relation mr WHERE mr.from_resource_id = t.resource_id AND mr.from_revision_id = t.revision_id)
                   OR EXISTS (SELECT 1 FROM memory_relation mr WHERE mr.to_resource_id = t.resource_id AND mr.to_revision_id = t.revision_id)
               )
             ORDER BY t.local_id ASC
             LIMIT ?4",
        )?;
        let rows = stmt.query_map(
            params![domain_id, actor.principal_id, is_custodian, limit as i64],
            |r| {
                Ok(RecordRef {
                    key: RecordKey::new(domain_id, r.get::<_, String>(0)?),
                    revision_id: r.get(1)?,
                })
            },
        )?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row?);
        }
        Ok(out)
    }

    fn query_graph_snapshot(
        &self,
        principal_id: &str,
        domains: &[String],
        kinds: &[String],
        max_nodes: usize,
        max_edges: usize,
        node_offset: usize,
        check_commit_only: bool,
    ) -> Result<GraphSnapshotResult, DatabaseError> {
        use std::collections::{BTreeSet, HashMap, HashSet};
        if domains.is_empty() || domains.len() > 8 {
            return Err(DatabaseError::InvalidInput(
                "graph_snapshot requires 1 to 8 domains".into(),
            ));
        }
        let mut role_by_domain: HashMap<String, MemberRole> = HashMap::with_capacity(domains.len());
        let mut unique_domains: Vec<String> = Vec::with_capacity(domains.len());
        for dom in domains {
            if role_by_domain.contains_key(dom) {
                continue;
            }
            let actor = RequestActor {
                principal_id: principal_id.to_owned(),
                domain_id: dom.clone(),
            };
            let role = require_active_domain_role(
                &self.conn,
                &actor,
                dom,
                &[
                    MemberRole::Owner,
                    MemberRole::Custodian,
                    MemberRole::Editor,
                    MemberRole::Reader,
                    MemberRole::Agent,
                ],
                "read",
            )?;
            role_by_domain.insert(dom.clone(), role);
            unique_domains.push(dom.clone());
        }

        let generation_commit_id: String = self
            .conn
            .query_row(
                "SELECT commit_id FROM commit_log ORDER BY rowid DESC LIMIT 1",
                [],
                |r| r.get(0),
            )
            .optional()?
            .unwrap_or_else(|| "empty".into());

        if check_commit_only {
            return Ok(GraphSnapshotResult {
                generation_commit_id,
                domains: unique_domains,
                total_authorized_nodes: 0,
                total_authorized_edges: 0,
                node_offset,
                truncated: false,
                nodes: Vec::new(),
                edges: Vec::new(),
            });
        }

        let kind_filter: HashSet<&str> = kinds.iter().map(String::as_str).collect();

        // Single-pass authorized edge scan with both current & historical access_tier checks in SQL.
        let mut stmt = self.conn.prepare(
            "SELECT mr.relation_id, mr.relation_kind,
                    mr.from_resource_id, mr.from_revision_id,
                    ft.domain_id, ft.access_tier, ft.owner_principal_id,
                    fc.access_tier, fc.owner_principal_id,
                    mr.to_resource_id, mr.to_revision_id,
                    tt.domain_id, tt.access_tier, tt.owner_principal_id,
                    tc.access_tier, tc.owner_principal_id,
                    mr.rationale, mr.created_commit_id
             FROM memory_relation mr
             JOIN typed_record ft ON ft.resource_id = mr.from_resource_id AND ft.revision_id = mr.from_revision_id
             JOIN resource fr ON fr.resource_id = mr.from_resource_id
             JOIN typed_record fc ON fc.resource_id = fr.resource_id AND fc.revision_id = fr.current_revision_id
             JOIN typed_record tt ON tt.resource_id = mr.to_resource_id AND tt.revision_id = mr.to_revision_id
             JOIN resource tr ON tr.resource_id = mr.to_resource_id
             JOIN typed_record tc ON tc.resource_id = tr.resource_id AND tc.revision_id = tr.current_revision_id
             ORDER BY mr.relation_id ASC",
        )?;

        let tier_allowed = |dom: &str, tier: &str, owner: &str| -> bool {
            let Some(&role) = role_by_domain.get(dom) else {
                return false;
            };
            match tier {
                "domain_shared" => true,
                "private" => owner == principal_id,
                "sealed" => role == MemberRole::Custodian,
                _ => false,
            }
        };

        struct RawEdge {
            relation_id: String,
            relation_kind: String,
            from: (String, String),
            to: (String, String),
            rationale: String,
            created_commit_id: String,
        }

        let mut auth_edges: Vec<RawEdge> = Vec::new();
        let mut node_keys_set: BTreeSet<(String, String)> = BTreeSet::new();

        let mut rows = stmt.query([])?;
        while let Some(r) = rows.next()? {
            let rel_kind: String = r.get(1)?;
            if !kind_filter.is_empty() && !kind_filter.contains(rel_kind.as_str()) {
                continue;
            }
            let f_dom: String = r.get(4)?;
            let t_dom: String = r.get(11)?;
            if !role_by_domain.contains_key(&f_dom) || !role_by_domain.contains_key(&t_dom) {
                continue;
            }
            let f_tier: String = r.get(5)?;
            let f_owner: String = r.get(6)?;
            let fc_tier: String = r.get(7)?;
            let fc_owner: String = r.get(8)?;
            let t_tier: String = r.get(12)?;
            let t_owner: String = r.get(13)?;
            let tc_tier: String = r.get(14)?;
            let tc_owner: String = r.get(15)?;
            if !tier_allowed(&f_dom, &f_tier, &f_owner)
                || !tier_allowed(&f_dom, &fc_tier, &fc_owner)
                || !tier_allowed(&t_dom, &t_tier, &t_owner)
                || !tier_allowed(&t_dom, &tc_tier, &tc_owner)
            {
                continue;
            }
            let from_key = (r.get::<_, String>(2)?, r.get::<_, String>(3)?);
            let to_key = (r.get::<_, String>(9)?, r.get::<_, String>(10)?);
            node_keys_set.insert(from_key.clone());
            node_keys_set.insert(to_key.clone());
            auth_edges.push(RawEdge {
                relation_id: r.get(0)?,
                relation_kind: rel_kind,
                from: from_key,
                to: to_key,
                rationale: r.get(16)?,
                created_commit_id: r.get(17)?,
            });
        }
        drop(rows);
        drop(stmt);

        let total_authorized_nodes = node_keys_set.len();
        let total_authorized_edges = auth_edges.len();
        let max_n = max_nodes.clamp(1, 16_384);
        let max_e = max_edges.clamp(1, 32_768);

        let selected_keys: Vec<(String, String)> = node_keys_set
            .into_iter()
            .skip(node_offset)
            .take(max_n)
            .collect();

        // Single-pass metadata load for selected nodes via cached PK statement.
        let mut meta_stmt = self.conn.prepare_cached(
            "SELECT t.domain_id, t.local_id, t.revision_id, t.family, t.record_kind, t.lifecycle,
                    t.access_tier, t.title, r.current_revision_id, p.digest, p.byte_length
             FROM typed_record t
             JOIN resource r ON r.resource_id = t.resource_id
             JOIN revision v ON v.resource_id = t.resource_id AND v.revision_id = t.revision_id
             JOIN payload p ON p.payload_id = v.payload_id
             WHERE t.resource_id = ?1 AND t.revision_id = ?2",
        )?;

        let mut nodes = Vec::with_capacity(selected_keys.len());
        let mut idx_by_key: HashMap<(String, String), usize> =
            HashMap::with_capacity(selected_keys.len());

        for (res_id, rev_id) in selected_keys {
            let meta = meta_stmt
                .query_row(params![&res_id, &rev_id], |r| {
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
                        r.get::<_, Vec<u8>>(9)?,
                        r.get::<_, i64>(10)?,
                    ))
                })
                .optional()?;
            if let Some(m) = meta {
                let idx = nodes.len();
                let mut digest_hex = String::with_capacity(m.9.len() * 2);
                for b in &m.9 {
                    use std::fmt::Write as _;
                    let _ = write!(&mut digest_hex, "{b:02x}");
                }
                nodes.push(GraphSnapshotNode {
                    domain_id: m.0,
                    local_id: m.1,
                    revision_id: m.2.clone(),
                    is_current: m.8 == m.2,
                    family: crate::memory::support::parse_family(&m.3)?,
                    record_kind: m.4,
                    lifecycle: crate::memory::support::parse_lifecycle(&m.5)?,
                    access_tier: crate::memory::support::parse_access(&m.6)?,
                    title: m.7,
                    payload_digest: digest_hex,
                    payload_length: m.10.max(0) as u64,
                });
                idx_by_key.insert((res_id, rev_id), idx);
            }
        }

        let mut edges = Vec::new();
        for e in auth_edges {
            if edges.len() >= max_e {
                break;
            }
            if let (Some(&from_idx), Some(&to_idx)) =
                (idx_by_key.get(&e.from), idx_by_key.get(&e.to))
            {
                edges.push(GraphSnapshotEdge {
                    relation_id: e.relation_id,
                    relation_kind: e.relation_kind,
                    from_idx,
                    to_idx,
                    rationale: e.rationale,
                    created_commit_id: e.created_commit_id,
                });
            }
        }

        let truncated = node_offset + nodes.len() < total_authorized_nodes
            || edges.len() < total_authorized_edges;

        Ok(GraphSnapshotResult {
            generation_commit_id,
            domains: unique_domains,
            total_authorized_nodes,
            total_authorized_edges,
            node_offset,
            truncated,
            nodes,
            edges,
        })
    }

    fn list_all_memory_relations_from(
        &self,
        actor: &RequestActor,
        from: &RecordRef,
    ) -> Result<Vec<(String, String, RecordRef, String)>, DatabaseError> {
        let rels = crate::DatabaseMemoryExt::relations_from_record(self, actor, from)?;
        Ok(rels
            .into_iter()
            .map(|r| (r.relation_id, r.relation_kind, r.to, r.rationale))
            .collect())
    }
}

#[allow(clippy::too_many_arguments)]
pub fn passes_perspective_and_temporal_eligibility(
    family: Family,
    epistemic_layer: Option<&str>,
    holder_id: Option<&str>,
    disclosure_ordinal: Option<i64>,
    owner_principal_id: &str,
    temporal_min: Option<i64>,
    temporal_max: Option<i64>,
    role: MemberRole,
    actor: &RequestActor,
    q: &EligibleContextQuery<'_>,
) -> bool {
    if !q.families.is_empty() && !q.families.contains(&family) {
        return false;
    }
    if let Some(layer) = epistemic_layer {
        match layer {
            "world_truth" => {
                if !q.include_world_truth
                    || !matches!(role, MemberRole::Owner | MemberRole::Custodian)
                {
                    return false;
                }
            }
            "author_working" => {
                if !q.include_world_truth && owner_principal_id != actor.principal_id {
                    return false;
                }
            }
            "reader_disclosed" => {
                if let Some(max_c) = q.max_disclosure_ordinal
                    && disclosure_ordinal.is_none_or(|c| c < 0 || (c as u64) > max_c)
                {
                    return false;
                }
            }
            "holder_knowledge" | "holder_belief" | "character_belief" | "character_knowledge" => {
                if let Some(req_h) = q.holder_id
                    && holder_id != Some(req_h)
                {
                    return false;
                }
                if let Some(max_c) = q.max_disclosure_ordinal
                    && let Some(dc) = disclosure_ordinal
                    && (dc < 0 || (dc as u64) > max_c)
                {
                    return false;
                }
            }
            _ => {}
        }
    }
    if let (Some(qmin), Some(tmax)) = (q.temporal_min, temporal_max)
        && tmax < qmin
    {
        return false;
    }
    if let (Some(qmax), Some(tmin)) = (q.temporal_max, temporal_min)
        && tmin > qmax
    {
        return false;
    }
    true
}
