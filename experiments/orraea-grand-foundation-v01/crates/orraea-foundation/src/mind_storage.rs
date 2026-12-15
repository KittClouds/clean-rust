use std::time::{SystemTime, UNIX_EPOCH};

use rusqlite::{OptionalExtension, TransactionBehavior, params};
use serde::{Deserialize, Serialize};

use crate::{
    Database, DatabaseError, records::*, representation::{ensure_commit_log, require_active_domain_role},
};

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DependencyRole {
    Consumed,
    Cited,
    Retrieved,
    Presented,
    Required,
    Optional,
    Alternative,
    NegativeAbsence,
}

impl DependencyRole {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Consumed => "consumed",
            Self::Cited => "cited",
            Self::Retrieved => "retrieved",
            Self::Presented => "presented",
            Self::Required => "required",
            Self::Optional => "optional",
            Self::Alternative => "alternative",
            Self::NegativeAbsence => "negative_absence",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, DatabaseError> {
        match raw {
            "consumed" => Ok(Self::Consumed),
            "cited" => Ok(Self::Cited),
            "retrieved" => Ok(Self::Retrieved),
            "presented" => Ok(Self::Presented),
            "required" => Ok(Self::Required),
            "optional" => Ok(Self::Optional),
            "alternative" => Ok(Self::Alternative),
            "negative_absence" => Ok(Self::NegativeAbsence),
            _ => Err(DatabaseError::InvalidInput(format!("unknown dependency role {raw:?}"))),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PinMode {
    ImmutableRevision,
    CurrentHead,
    ScopePopulation,
}

impl PinMode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::ImmutableRevision => "immutable_revision",
            Self::CurrentHead => "current_head",
            Self::ScopePopulation => "scope_population",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, DatabaseError> {
        match raw {
            "immutable_revision" => Ok(Self::ImmutableRevision),
            "current_head" => Ok(Self::CurrentHead),
            "scope_population" => Ok(Self::ScopePopulation),
            _ => Err(DatabaseError::InvalidInput(format!("unknown pin mode {raw:?}"))),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct DependencyEdgeRecord {
    pub edge_id: String,
    pub domain_id: String,
    pub dependent_kind: String,
    pub dependent_key: RecordKey,
    pub dependent_revision_id: String,
    pub dep_role: DependencyRole,
    pub pin_mode: PinMode,
    pub target_key: Option<RecordKey>,
    pub target_revision_id: Option<String>,
    pub target_domain_scope: Option<String>,
    pub target_family: Option<Family>,
    pub negative_predicate: Option<String>,
    pub expected_absence_count: Option<i64>,
    pub policy_version: i64,
    pub active: bool,
    pub created_commit_id: String,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MaintenanceState {
    Current,
    Stale,
    RevalidationRequired,
    Unavailable,
    Withdrawn,
    Historical,
    Invalid,
}

impl MaintenanceState {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Current => "current",
            Self::Stale => "stale",
            Self::RevalidationRequired => "revalidation_required",
            Self::Unavailable => "unavailable",
            Self::Withdrawn => "withdrawn",
            Self::Historical => "historical",
            Self::Invalid => "invalid",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, DatabaseError> {
        match raw {
            "current" => Ok(Self::Current),
            "stale" => Ok(Self::Stale),
            "revalidation_required" => Ok(Self::RevalidationRequired),
            "unavailable" => Ok(Self::Unavailable),
            "withdrawn" => Ok(Self::Withdrawn),
            "historical" => Ok(Self::Historical),
            "invalid" => Ok(Self::Invalid),
            _ => Err(DatabaseError::InvalidInput(format!(
                "unknown maintenance state {raw:?}"
            ))),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EvidentialState {
    Supported,
    Refuted,
    BothSupportedAndRefuted,
    Unknown,
}

impl EvidentialState {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Supported => "supported",
            Self::Refuted => "refuted",
            Self::BothSupportedAndRefuted => "both_supported_and_refuted",
            Self::Unknown => "unknown",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, DatabaseError> {
        match raw {
            "supported" => Ok(Self::Supported),
            "refuted" => Ok(Self::Refuted),
            "both_supported_and_refuted" => Ok(Self::BothSupportedAndRefuted),
            "unknown" => Ok(Self::Unknown),
            _ => Err(DatabaseError::InvalidInput(format!(
                "unknown evidential state {raw:?}"
            ))),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct MaintainedArtifactRecord {
    pub artifact_key: String,
    pub domain_id: String,
    pub key: RecordKey,
    pub revision_id: String,
    pub artifact_kind: String,
    pub maintenance_state: MaintenanceState,
    pub evidential_state: Option<EvidentialState>,
    pub stale_reason: Option<String>,
    pub input_digest: String,
    pub access_tier: AccessTier,
    pub owner_principal_id: String,
    pub branch_id: Option<String>,
    pub holder_id: Option<String>,
    pub disclosure_ordinal: Option<u64>,
    pub updated_unix_ms: u64,
    pub commit_id: String,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MaintenanceJobStatus {
    Pending,
    Running,
    Completed,
    Failed,
    Cancelled,
    UncertainSideEffect,
}

impl MaintenanceJobStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Pending => "pending",
            Self::Running => "running",
            Self::Completed => "completed",
            Self::Failed => "failed",
            Self::Cancelled => "cancelled",
            Self::UncertainSideEffect => "uncertain_side_effect",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, DatabaseError> {
        match raw {
            "pending" => Ok(Self::Pending),
            "running" => Ok(Self::Running),
            "completed" => Ok(Self::Completed),
            "failed" => Ok(Self::Failed),
            "cancelled" => Ok(Self::Cancelled),
            "uncertain_side_effect" => Ok(Self::UncertainSideEffect),
            _ => Err(DatabaseError::InvalidInput(format!("unknown job status {raw:?}"))),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct MaintenanceJobRecord {
    pub job_id: String,
    pub domain_id: String,
    pub operation_kind: String,
    pub trigger_key: Option<RecordKey>,
    pub trigger_revision_id: Option<String>,
    pub input_bindings_json: String,
    pub scope_json: String,
    pub status: MaintenanceJobStatus,
    pub attempt_count: u32,
    pub idempotency_key: String,
    pub watermark_unix_ms: u64,
    pub receipt_json: Option<String>,
    pub error_detail: Option<String>,
    pub created_unix_ms: u64,
    pub updated_unix_ms: u64,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SideEffectClass {
    PureReadOnly,
    DerivedDomainWrite,
    ExternalUncertain,
}

impl SideEffectClass {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::PureReadOnly => "pure_read_only",
            Self::DerivedDomainWrite => "derived_domain_write",
            Self::ExternalUncertain => "external_uncertain",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, DatabaseError> {
        match raw {
            "pure_read_only" => Ok(Self::PureReadOnly),
            "derived_domain_write" => Ok(Self::DerivedDomainWrite),
            "external_uncertain" => Ok(Self::ExternalUncertain),
            _ => Err(DatabaseError::InvalidInput(format!("unknown side_effect_class {raw:?}"))),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FunctionalExecStatus {
    Succeeded,
    Reused,
    Failed,
    Denied,
    Unavailable,
    Incompatible,
    Uncertain,
}

impl FunctionalExecStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Succeeded => "succeeded",
            Self::Reused => "reused",
            Self::Failed => "failed",
            Self::Denied => "denied",
            Self::Unavailable => "unavailable",
            Self::Incompatible => "incompatible",
            Self::Uncertain => "uncertain",
        }
    }

    pub fn parse(raw: &str) -> Result<Self, DatabaseError> {
        match raw {
            "succeeded" => Ok(Self::Succeeded),
            "reused" => Ok(Self::Reused),
            "failed" => Ok(Self::Failed),
            "denied" => Ok(Self::Denied),
            "unavailable" => Ok(Self::Unavailable),
            "incompatible" => Ok(Self::Incompatible),
            "uncertain" => Ok(Self::Uncertain),
            _ => Err(DatabaseError::InvalidInput(format!("unknown exec status {raw:?}"))),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct FunctionalExecutionRecord {
    pub execution_id: String,
    pub domain_id: String,
    pub capability_id: String,
    pub capability_version: String,
    pub implementation_id: String,
    pub input_digest: String,
    pub dependency_digest: String,
    pub reusable: bool,
    pub side_effect_class: SideEffectClass,
    pub status: FunctionalExecStatus,
    pub output_ref: Option<RecordRef>,
    pub receipt_json: String,
    pub created_unix_ms: u64,
}

#[derive(Clone, Debug)]
pub struct ReusableExecutionQuery<'a> {
    pub domain_id: &'a str,
    pub capability_id: &'a str,
    pub capability_version: &'a str,
    pub implementation_id: &'a str,
    pub input_digest: &'a str,
    pub dependency_digest: &'a str,
}

pub trait DatabaseMindExt {
    fn register_dependency_edges(
        &mut self,
        actor: &RequestActor,
        edges: &[DependencyEdgeRecord],
    ) -> Result<(), DatabaseError>;
    fn deactivate_dependency_edges_for_dependent(
        &mut self,
        actor: &RequestActor,
        dependent_ref: &RecordRef,
    ) -> Result<usize, DatabaseError>;
    fn list_reverse_dependents(
        &self,
        actor: &RequestActor,
        target: &RecordKey,
    ) -> Result<Vec<DependencyEdgeRecord>, DatabaseError>;
    fn list_negative_dependencies_for_scope(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        scope_tag: &str,
    ) -> Result<Vec<DependencyEdgeRecord>, DatabaseError>;
    fn list_dependencies_of(
        &self,
        actor: &RequestActor,
        dependent: &RecordRef,
    ) -> Result<Vec<DependencyEdgeRecord>, DatabaseError>;

    /// Publishes or transitions maintained artifact readiness using optional CAS `expected_input_digest`.
    fn upsert_maintained_artifact_cas(
        &mut self,
        actor: &RequestActor,
        record: &MaintainedArtifactRecord,
        expected_prior_input_digest: Option<&str>,
    ) -> Result<(), DatabaseError>;
    fn read_maintained_artifact(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        artifact_key: &str,
    ) -> Result<Option<MaintainedArtifactRecord>, DatabaseError>;
    fn mark_maintained_state(
        &mut self,
        actor: &RequestActor,
        domain_id: &str,
        artifact_key: &str,
        state: MaintenanceState,
        reason: Option<&str>,
    ) -> Result<(), DatabaseError>;
    fn list_stale_maintained_artifacts(
        &self,
        actor: &RequestActor,
        domain_id: &str,
    ) -> Result<Vec<MaintainedArtifactRecord>, DatabaseError>;

    fn upsert_maintenance_job(
        &mut self,
        actor: &RequestActor,
        job: &MaintenanceJobRecord,
    ) -> Result<(), DatabaseError>;
    fn list_maintenance_jobs(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        status: Option<MaintenanceJobStatus>,
    ) -> Result<Vec<MaintenanceJobRecord>, DatabaseError>;

    fn record_functional_execution(
        &mut self,
        actor: &RequestActor,
        exec: &FunctionalExecutionRecord,
    ) -> Result<(), DatabaseError>;
    fn find_reusable_functional_execution(
        &self,
        actor: &RequestActor,
        q: &ReusableExecutionQuery<'_>,
    ) -> Result<Option<FunctionalExecutionRecord>, DatabaseError>;
    fn can_actor_write(&self, actor: &RequestActor, domain_id: &str) -> Result<(), DatabaseError>;
}

fn now_unix_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

const WRITE_ROLES: &[MemberRole] = &[
    MemberRole::Owner,
    MemberRole::Custodian,
    MemberRole::Editor,
    MemberRole::Agent,
];
const READ_ROLES: &[MemberRole] = &[
    MemberRole::Owner,
    MemberRole::Custodian,
    MemberRole::Editor,
    MemberRole::Reader,
    MemberRole::Agent,
];

fn authorize_artifact_visibility(
    role: MemberRole,
    actor: &RequestActor,
    tier: AccessTier,
    owner_principal_id: &str,
) -> bool {
    match tier {
        AccessTier::DomainShared => true,
        AccessTier::Private => owner_principal_id == actor.principal_id,
        AccessTier::Sealed => role == MemberRole::Custodian,
    }
}

impl DatabaseMindExt for Database {
    fn register_dependency_edges(
        &mut self,
        actor: &RequestActor,
        edges: &[DependencyEdgeRecord],
    ) -> Result<(), DatabaseError> {
        if edges.is_empty() {
            return Ok(());
        }
        require_active_domain_role(&self.conn, actor, &actor.domain_id, WRITE_ROLES, "write")?;
        let tx = self
            .conn
            .transaction_with_behavior(TransactionBehavior::Immediate)?;
        for e in edges {
            if e.domain_id != actor.domain_id || e.dependent_key.domain_id != actor.domain_id {
                return Err(DatabaseError::PermissionDenied(
                    "dependency edges must stay within the caller's authenticated domain".into(),
                ));
            }
            if let Some(tk) = &e.target_key
                && tk.domain_id != actor.domain_id
            {
                return Err(DatabaseError::PermissionDenied(
                    "cross-domain dependency target requires an explicit external reference".into(),
                ));
            }
            ensure_commit_log(
                &tx,
                &e.created_commit_id,
                &format!("dep:{}", e.edge_id),
                e.edge_id.as_bytes(),
            )?;
            tx.execute(
                "INSERT OR REPLACE INTO dependency_edge(edge_id,domain_id,dependent_kind,dependent_resource_id,dependent_revision_id,dep_role,pin_mode,target_resource_id,target_revision_id,target_domain_scope,target_family,negative_predicate,expected_absence_count,policy_version,active,created_commit_id)
                 VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16)",
                params![
                    e.edge_id,
                    e.domain_id,
                    e.dependent_kind,
                    e.dependent_key.physical_id(),
                    e.dependent_revision_id,
                    e.dep_role.as_str(),
                    e.pin_mode.as_str(),
                    e.target_key.as_ref().map(RecordKey::physical_id),
                    e.target_revision_id,
                    e.target_domain_scope,
                    e.target_family.map(|f| f.as_str().to_owned()),
                    e.negative_predicate,
                    e.expected_absence_count,
                    e.policy_version,
                    i64::from(e.active),
                    e.created_commit_id
                ],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    fn deactivate_dependency_edges_for_dependent(
        &mut self,
        actor: &RequestActor,
        dependent_ref: &RecordRef,
    ) -> Result<usize, DatabaseError> {
        require_active_domain_role(
            &self.conn,
            actor,
            &dependent_ref.key.domain_id,
            WRITE_ROLES,
            "write",
        )?;
        let n = self.conn.execute(
            "UPDATE dependency_edge SET active=0 WHERE domain_id=?1 AND dependent_resource_id=?2 AND dependent_revision_id=?3",
            params![
                dependent_ref.key.domain_id,
                dependent_ref.key.physical_id(),
                dependent_ref.revision_id
            ],
        )?;
        Ok(n)
    }

    fn list_reverse_dependents(
        &self,
        actor: &RequestActor,
        target: &RecordKey,
    ) -> Result<Vec<DependencyEdgeRecord>, DatabaseError> {
        let role =
            require_active_domain_role(&self.conn, actor, &target.domain_id, READ_ROLES, "read")?;
        query_dep_edges(
            &self.conn,
            role,
            actor,
            "WHERE d.domain_id=?1 AND d.target_resource_id=?2 AND d.active=1",
            params![target.domain_id, target.physical_id()],
        )
    }

    fn list_negative_dependencies_for_scope(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        scope_tag: &str,
    ) -> Result<Vec<DependencyEdgeRecord>, DatabaseError> {
        let role = require_active_domain_role(&self.conn, actor, domain_id, READ_ROLES, "read")?;
        query_dep_edges(
            &self.conn,
            role,
            actor,
            "WHERE d.domain_id=?1 AND d.dep_role='negative_absence' AND d.target_domain_scope=?2 AND d.active=1",
            params![domain_id, scope_tag],
        )
    }

    fn list_dependencies_of(
        &self,
        actor: &RequestActor,
        dependent: &RecordRef,
    ) -> Result<Vec<DependencyEdgeRecord>, DatabaseError> {
        let role = require_active_domain_role(
            &self.conn,
            actor,
            &dependent.key.domain_id,
            READ_ROLES,
            "read",
        )?;
        query_dep_edges(
            &self.conn,
            role,
            actor,
            "WHERE d.domain_id=?1 AND d.dependent_resource_id=?2 AND d.dependent_revision_id=?3 AND d.active=1",
            params![
                dependent.key.domain_id,
                dependent.key.physical_id(),
                dependent.revision_id
            ],
        )
    }

    fn upsert_maintained_artifact_cas(
        &mut self,
        actor: &RequestActor,
        record: &MaintainedArtifactRecord,
        expected_prior_input_digest: Option<&str>,
    ) -> Result<(), DatabaseError> {
        require_active_domain_role(&self.conn, actor, &record.domain_id, WRITE_ROLES, "write")?;
        let tx = self
            .conn
            .transaction_with_behavior(TransactionBehavior::Immediate)?;
        if let Some(expected) = expected_prior_input_digest {
            let current: Option<String> = tx
                .query_row(
                    "SELECT input_digest FROM maintained_artifact_state WHERE artifact_key=?1",
                    [&record.artifact_key],
                    |r| r.get(0),
                )
                .optional()?;
            if current.as_deref() != Some(expected) {
                return Err(DatabaseError::InvalidInput(format!(
                    "stale CAS input digest for {}: expected {:?}, found {:?}",
                    record.artifact_key, expected, current
                )));
            }
        }
        ensure_commit_log(
            &tx,
            &record.commit_id,
            &format!("maint:{}:{}", record.artifact_key, record.revision_id),
            record.input_digest.as_bytes(),
        )?;
        tx.execute(
            "INSERT OR REPLACE INTO maintained_artifact_state(artifact_key,domain_id,resource_id,revision_id,artifact_kind,maintenance_state,evidential_state,stale_reason,input_digest,access_tier,owner_principal_id,branch_id,holder_id,disclosure_ordinal,updated_unix_ms,commit_id)
             VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16)",
            params![
                record.artifact_key,
                record.domain_id,
                record.key.physical_id(),
                record.revision_id,
                record.artifact_kind,
                record.maintenance_state.as_str(),
                record.evidential_state.map(|e| e.as_str().to_owned()),
                record.stale_reason,
                record.input_digest,
                record.access_tier.as_str(),
                record.owner_principal_id,
                record.branch_id,
                record.holder_id,
                record.disclosure_ordinal.map(|v| v as i64),
                record.updated_unix_ms.max(now_unix_ms()) as i64,
                record.commit_id
            ],
        )?;
        tx.commit()?;
        Ok(())
    }

    fn read_maintained_artifact(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        artifact_key: &str,
    ) -> Result<Option<MaintainedArtifactRecord>, DatabaseError> {
        let role = require_active_domain_role(&self.conn, actor, domain_id, READ_ROLES, "read")?;
        let mut stmt = self.conn.prepare(
            "SELECT artifact_key,domain_id,resource_id,revision_id,artifact_kind,maintenance_state,evidential_state,stale_reason,input_digest,access_tier,owner_principal_id,branch_id,holder_id,disclosure_ordinal,updated_unix_ms,commit_id
             FROM maintained_artifact_state WHERE domain_id=?1 AND artifact_key=?2",
        )?;
        let opt = stmt
            .query_row(params![domain_id, artifact_key], map_maintained_row)
            .optional()?;
        let Some(rec) = opt else {
            return Ok(None);
        };
        let rec = rec?;
        if !authorize_artifact_visibility(role, actor, rec.access_tier, &rec.owner_principal_id) {
            return Err(DatabaseError::PermissionDenied(
                "caller lacks access tier for maintained artifact".into(),
            ));
        }
        Ok(Some(rec))
    }

    fn mark_maintained_state(
        &mut self,
        actor: &RequestActor,
        domain_id: &str,
        artifact_key: &str,
        state: MaintenanceState,
        reason: Option<&str>,
    ) -> Result<(), DatabaseError> {
        require_active_domain_role(&self.conn, actor, domain_id, WRITE_ROLES, "write")?;
        self.conn.execute(
            "UPDATE maintained_artifact_state SET maintenance_state=?1, stale_reason=?2, updated_unix_ms=?3 WHERE domain_id=?4 AND artifact_key=?5",
            params![
                state.as_str(),
                reason,
                now_unix_ms() as i64,
                domain_id,
                artifact_key
            ],
        )?;
        Ok(())
    }

    fn list_stale_maintained_artifacts(
        &self,
        actor: &RequestActor,
        domain_id: &str,
    ) -> Result<Vec<MaintainedArtifactRecord>, DatabaseError> {
        let role = require_active_domain_role(&self.conn, actor, domain_id, READ_ROLES, "read")?;
        let mut stmt = self.conn.prepare(
            "SELECT artifact_key,domain_id,resource_id,revision_id,artifact_kind,maintenance_state,evidential_state,stale_reason,input_digest,access_tier,owner_principal_id,branch_id,holder_id,disclosure_ordinal,updated_unix_ms,commit_id
             FROM maintained_artifact_state WHERE domain_id=?1 AND maintenance_state IN ('stale','revalidation_required','unavailable')
             ORDER BY updated_unix_ms DESC, artifact_key ASC",
        )?;
        let rows = stmt.query_map([domain_id], map_maintained_row)?;
        let mut out = Vec::new();
        for row in rows {
            let rec = row??;
            if authorize_artifact_visibility(role, actor, rec.access_tier, &rec.owner_principal_id) {
                out.push(rec);
            }
        }
        Ok(out)
    }

    fn upsert_maintenance_job(
        &mut self,
        actor: &RequestActor,
        job: &MaintenanceJobRecord,
    ) -> Result<(), DatabaseError> {
        require_active_domain_role(&self.conn, actor, &job.domain_id, WRITE_ROLES, "write")?;
        self.conn.execute(
            "INSERT OR REPLACE INTO maintenance_job(job_id,domain_id,operation_kind,trigger_resource_id,trigger_revision_id,input_bindings_json,scope_json,status,attempt_count,idempotency_key,watermark_unix_ms,receipt_json,error_detail,created_unix_ms,updated_unix_ms)
             VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15)",
            params![
                job.job_id,
                job.domain_id,
                job.operation_kind,
                job.trigger_key.as_ref().map(RecordKey::physical_id),
                job.trigger_revision_id,
                job.input_bindings_json,
                job.scope_json,
                job.status.as_str(),
                job.attempt_count as i64,
                job.idempotency_key,
                job.watermark_unix_ms as i64,
                job.receipt_json,
                job.error_detail,
                job.created_unix_ms as i64,
                job.updated_unix_ms as i64
            ],
        )?;
        Ok(())
    }

    fn list_maintenance_jobs(
        &self,
        actor: &RequestActor,
        domain_id: &str,
        status: Option<MaintenanceJobStatus>,
    ) -> Result<Vec<MaintenanceJobRecord>, DatabaseError> {
        require_active_domain_role(&self.conn, actor, domain_id, READ_ROLES, "read")?;
        let mut stmt = self.conn.prepare(
            "SELECT job_id,domain_id,operation_kind,trigger_resource_id,trigger_revision_id,input_bindings_json,scope_json,status,attempt_count,idempotency_key,watermark_unix_ms,receipt_json,error_detail,created_unix_ms,updated_unix_ms
             FROM maintenance_job WHERE domain_id=?1 AND (?2 IS NULL OR status=?2) ORDER BY created_unix_ms ASC, job_id ASC",
        )?;
        let rows = stmt.query_map(params![domain_id, status.map(|s| s.as_str())], |r| {
            let trig_res: Option<String> = r.get(3)?;
            let dom: String = r.get(1)?;
            let trig_key = trig_res.and_then(|p| {
                crate::memory::support::split_physical(&p)
                    .ok()
                    .map(|(_, loc)| RecordKey::new(dom.clone(), loc))
            });
            let st_raw: String = r.get(7)?;
            Ok(MaintenanceJobStatus::parse(&st_raw).map(|status| MaintenanceJobRecord {
                job_id: r.get(0).unwrap_or_default(),
                domain_id: dom,
                operation_kind: r.get(2).unwrap_or_default(),
                trigger_key: trig_key,
                trigger_revision_id: r.get(4).unwrap_or_default(),
                input_bindings_json: r.get(5).unwrap_or_default(),
                scope_json: r.get(6).unwrap_or_default(),
                status,
                attempt_count: r.get::<_, i64>(8).unwrap_or(0).max(0) as u32,
                idempotency_key: r.get(9).unwrap_or_default(),
                watermark_unix_ms: r.get::<_, i64>(10).unwrap_or(0).max(0) as u64,
                receipt_json: r.get(11).unwrap_or_default(),
                error_detail: r.get(12).unwrap_or_default(),
                created_unix_ms: r.get::<_, i64>(13).unwrap_or(0).max(0) as u64,
                updated_unix_ms: r.get::<_, i64>(14).unwrap_or(0).max(0) as u64,
            }))
        })?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row??);
        }
        Ok(out)
    }

    fn record_functional_execution(
        &mut self,
        actor: &RequestActor,
        exec: &FunctionalExecutionRecord,
    ) -> Result<(), DatabaseError> {
        require_active_domain_role(&self.conn, actor, &exec.domain_id, WRITE_ROLES, "write")?;
        self.conn.execute(
            "INSERT OR REPLACE INTO functional_execution_receipt(execution_id,domain_id,capability_id,capability_version,implementation_id,input_digest,dependency_digest,reusable,side_effect_class,status,output_resource_id,output_revision_id,receipt_json,created_unix_ms)
             VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14)",
            params![
                exec.execution_id,
                exec.domain_id,
                exec.capability_id,
                exec.capability_version,
                exec.implementation_id,
                exec.input_digest,
                exec.dependency_digest,
                i64::from(exec.reusable),
                exec.side_effect_class.as_str(),
                exec.status.as_str(),
                exec.output_ref.as_ref().map(|r| r.key.physical_id()),
                exec.output_ref.as_ref().map(|r| r.revision_id.clone()),
                exec.receipt_json,
                exec.created_unix_ms as i64
            ],
        )?;
        Ok(())
    }

    fn find_reusable_functional_execution(
        &self,
        actor: &RequestActor,
        q: &ReusableExecutionQuery<'_>,
    ) -> Result<Option<FunctionalExecutionRecord>, DatabaseError> {
        let role = require_active_domain_role(&self.conn, actor, q.domain_id, READ_ROLES, "read")?;
        let is_custodian = i64::from(role == MemberRole::Custodian);
        let mut stmt = self.conn.prepare(
            "SELECT f.execution_id,f.domain_id,f.capability_id,f.capability_version,f.implementation_id,f.input_digest,f.dependency_digest,f.reusable,f.side_effect_class,f.status,f.output_resource_id,f.output_revision_id,f.receipt_json,f.created_unix_ms
             FROM functional_execution_receipt f
             LEFT JOIN typed_record out_tr ON out_tr.resource_id=f.output_resource_id AND out_tr.revision_id=f.output_revision_id
             WHERE f.domain_id=?1 AND f.capability_id=?2 AND f.capability_version=?3 AND f.implementation_id=?4
               AND f.input_digest=?5 AND f.dependency_digest=?6 AND f.reusable=1 AND f.status='succeeded'
               AND (f.output_resource_id IS NULL OR (out_tr.access_tier='domain_shared' OR (out_tr.access_tier='private' AND out_tr.owner_principal_id=?7) OR (out_tr.access_tier='sealed' AND ?8=1)))
             ORDER BY f.created_unix_ms DESC LIMIT 1",
        )?;
        let res = stmt
            .query_row(
                params![
                    q.domain_id,
                    q.capability_id,
                    q.capability_version,
                    q.implementation_id,
                    q.input_digest,
                    q.dependency_digest,
                    actor.principal_id,
                    is_custodian
                ],
                |r| {
                    let dom: String = r.get(1)?;
                    let sec_raw: String = r.get(8)?;
                    let st_raw: String = r.get(9)?;
                    let out_res: Option<String> = r.get(10)?;
                    let out_rev: Option<String> = r.get(11)?;
                    let output_ref = match (out_res, out_rev) {
                        (Some(p), Some(rv)) => crate::memory::support::split_physical(&p)
                            .ok()
                            .map(|(_, loc)| RecordRef {
                                key: RecordKey::new(dom.clone(), loc),
                                revision_id: rv,
                            }),
                        _ => None,
                    };
                    Ok((
                        SideEffectClass::parse(&sec_raw),
                        FunctionalExecStatus::parse(&st_raw),
                        r.get::<_, String>(0)?,
                        dom,
                        r.get::<_, String>(2)?,
                        r.get::<_, String>(3)?,
                        r.get::<_, String>(4)?,
                        r.get::<_, String>(5)?,
                        r.get::<_, String>(6)?,
                        r.get::<_, i64>(7)? == 1,
                        output_ref,
                        r.get::<_, String>(12)?,
                        r.get::<_, i64>(13)?.max(0) as u64,
                    ))
                },
            )
            .optional()?;
        match res {
            None => Ok(None),
            Some((sec, st, execution_id, domain_id, capability_id, capability_version, implementation_id, input_digest, dependency_digest, reusable, output_ref, receipt_json, created_unix_ms)) => {
                Ok(Some(FunctionalExecutionRecord {
                    execution_id,
                    domain_id,
                    capability_id,
                    capability_version,
                    implementation_id,
                    input_digest,
                    dependency_digest,
                    reusable,
                    side_effect_class: sec?,
                    status: st?,
                    output_ref,
                    receipt_json,
                    created_unix_ms,
                }))
            }
        }
    }

    fn can_actor_write(&self, actor: &RequestActor, domain_id: &str) -> Result<(), DatabaseError> {
        require_active_domain_role(&self.conn, actor, domain_id, WRITE_ROLES, "write").map(|_| ())
    }
}

fn query_dep_edges<P: rusqlite::Params>(
    conn: &rusqlite::Connection,
    role: MemberRole,
    actor: &RequestActor,
    where_clause: &str,
    params: P,
) -> Result<Vec<DependencyEdgeRecord>, DatabaseError> {
    // Never expose dependency edges pointing to/from Private or Sealed records that caller cannot read!
    let sql = format!(
        "SELECT d.edge_id,d.domain_id,d.dependent_kind,d.dependent_resource_id,d.dependent_revision_id,d.dep_role,d.pin_mode,d.target_resource_id,d.target_revision_id,d.target_domain_scope,d.target_family,d.negative_predicate,d.expected_absence_count,d.policy_version,d.active,d.created_commit_id,
                dep_tr.access_tier,dep_tr.owner_principal_id,tgt_tr.access_tier,tgt_tr.owner_principal_id
         FROM dependency_edge d
         LEFT JOIN typed_record dep_tr ON dep_tr.resource_id=d.dependent_resource_id AND dep_tr.revision_id=d.dependent_revision_id
         LEFT JOIN typed_record tgt_tr ON tgt_tr.resource_id=d.target_resource_id AND tgt_tr.revision_id=COALESCE(d.target_revision_id, (SELECT current_revision_id FROM resource WHERE resource_id=d.target_resource_id))
         {where_clause}"
    );
    let mut stmt = conn.prepare(&sql)?;
    let rows = stmt.query_map(params, |r| {
        Ok((
            r.get::<_, String>(0)?,
            r.get::<_, String>(1)?,
            r.get::<_, String>(2)?,
            r.get::<_, String>(3)?,
            r.get::<_, String>(4)?,
            r.get::<_, String>(5)?,
            r.get::<_, String>(6)?,
            r.get::<_, Option<String>>(7)?,
            r.get::<_, Option<String>>(8)?,
            r.get::<_, Option<String>>(9)?,
            r.get::<_, Option<String>>(10)?,
            r.get::<_, Option<String>>(11)?,
            r.get::<_, Option<i64>>(12)?,
            r.get::<_, i64>(13)?,
            r.get::<_, i64>(14)?,
            r.get::<_, String>(15)?,
            r.get::<_, Option<String>>(16)?,
            r.get::<_, Option<String>>(17)?,
            r.get::<_, Option<String>>(18)?,
            r.get::<_, Option<String>>(19)?,
        ))
    })?;
    let mut out = Vec::new();
    for row in rows {
        let v = row?;
        if let (Some(dt), Some(do_)) = (&v.16, &v.17)
            && !authorize_artifact_visibility(
                role,
                actor,
                crate::memory::support::parse_access(dt)?,
                do_,
            )
        {
            continue;
        }
        if let (Some(tt), Some(to)) = (&v.18, &v.19)
            && !authorize_artifact_visibility(
                role,
                actor,
                crate::memory::support::parse_access(tt)?,
                to,
            )
        {
            continue;
        }
        let (_, dep_local) = crate::memory::support::split_physical(&v.3)?;
        let target_key = match &v.7 {
            Some(p) => {
                let (td, tl) = crate::memory::support::split_physical(p)?;
                Some(RecordKey::new(td, tl))
            }
            None => None,
        };
        let tfam = match &v.10 {
            Some(f) => Some(crate::memory::support::parse_family(f)?),
            None => None,
        };
        out.push(DependencyEdgeRecord {
            edge_id: v.0,
            domain_id: v.1.clone(),
            dependent_kind: v.2,
            dependent_key: RecordKey::new(v.1, dep_local),
            dependent_revision_id: v.4,
            dep_role: DependencyRole::parse(&v.5)?,
            pin_mode: PinMode::parse(&v.6)?,
            target_key,
            target_revision_id: v.8,
            target_domain_scope: v.9,
            target_family: tfam,
            negative_predicate: v.11,
            expected_absence_count: v.12,
            policy_version: v.13,
            active: v.14 == 1,
            created_commit_id: v.15,
        });
    }
    Ok(out)
}

#[allow(clippy::type_complexity)]
fn map_maintained_row(
    r: &rusqlite::Row<'_>,
) -> rusqlite::Result<Result<MaintainedArtifactRecord, DatabaseError>> {
    let key_phys: String = r.get(2)?;
    let dom: String = r.get(1)?;
    let st_raw: String = r.get(5)?;
    let ev_raw: Option<String> = r.get(6)?;
    let acc_raw: String = r.get(9)?;
    let artifact_key: String = r.get(0)?;
    let revision_id: String = r.get(3)?;
    let artifact_kind: String = r.get(4)?;
    let stale_reason: Option<String> = r.get(7)?;
    let input_digest: String = r.get(8)?;
    let owner_principal_id: String = r.get(10)?;
    let branch_id: Option<String> = r.get(11)?;
    let holder_id: Option<String> = r.get(12)?;
    let disclosure_ordinal: Option<i64> = r.get(13)?;
    let updated_unix_ms: i64 = r.get(14)?;
    let commit_id: String = r.get(15)?;

    Ok((|| -> Result<MaintainedArtifactRecord, DatabaseError> {
        let (_, loc) = crate::memory::support::split_physical(&key_phys)?;
        Ok(MaintainedArtifactRecord {
            artifact_key,
            domain_id: dom.clone(),
            key: RecordKey::new(dom, loc),
            revision_id,
            artifact_kind,
            maintenance_state: MaintenanceState::parse(&st_raw)?,
            evidential_state: ev_raw.as_deref().map(EvidentialState::parse).transpose()?,
            stale_reason,
            input_digest,
            access_tier: crate::memory::support::parse_access(&acc_raw)?,
            owner_principal_id,
            branch_id,
            holder_id,
            disclosure_ordinal: disclosure_ordinal.map(|n| n.max(0) as u64),
            updated_unix_ms: updated_unix_ms.max(0) as u64,
            commit_id,
        })
    })())
}
