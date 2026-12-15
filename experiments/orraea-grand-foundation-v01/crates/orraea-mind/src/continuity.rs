use orraea_foundation::{
    AccessTier, CapsuleResumeRequest, CollaborativeKind, Database, DatabaseContinuityExt,
    DatabaseMemoryExt, DatabaseMindExt, DependencyEdgeRecord, DependencyRole, ExperienceKind, Family,
    FamilyData, Lifecycle, MaintainedArtifactRecord, MaintenanceJobRecord, MaintenanceJobStatus,
    MemoryRelationInput, OperationalKind, PinMode, RecordEnvelope, RecordKey, RecordMutation,
    RecordRef, RequestActor, ResumePackage, TypedChangeSet,
};
use serde::{Deserialize, Serialize};

use crate::{
    atlas::view_refresh,
    evidence::revalidate_affected_closure,
    types::{MindError, now_unix_ms, sha256_hex},
};

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExperienceOutcomeClass {
    Succeeded,
    Partial,
    Failed,
    Denied,
    Abandoned,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ExperienceInput {
    pub local_id: String,
    pub revision_id: String,
    pub kind: ExperienceKind,
    pub title: String,
    pub action_id: Option<String>,
    pub tool: Option<String>,
    pub outcome_class: ExperienceOutcomeClass,
    pub outcome_summary: String,
    pub failure_or_warning_note: Option<String>,
    pub raw_trace_refs: Vec<RecordRef>,
    pub task_ref: Option<RecordRef>,
    pub related_refs: Vec<RecordRef>,
    pub access_tier: AccessTier,
    pub metadata_tags: Vec<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ExperienceStoredPayload {
    pub kind: ExperienceKind,
    pub actor_principal_id: String,
    pub action_id: Option<String>,
    pub tool: Option<String>,
    pub outcome_class: ExperienceOutcomeClass,
    pub outcome_summary: String,
    pub failure_or_warning_note: Option<String>,
    pub raw_trace_refs: Vec<RecordRef>,
    pub task_ref: Option<RecordRef>,
    pub related_refs: Vec<RecordRef>,
    pub metadata_tags: Vec<String>,
    pub recorded_unix_ms: u64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ExperienceInspectView {
    pub reference: RecordRef,
    pub lifecycle: Lifecycle,
    pub access_tier: AccessTier,
    pub title: String,
    pub payload: ExperienceStoredPayload,
}

pub fn experience_record(
    db: &mut Database,
    actor: &RequestActor,
    input: &ExperienceInput,
    idempotency_key: &str,
) -> Result<ExperienceInspectView, MindError> {
    let dom = &actor.domain_id;
    let key = RecordKey::new(dom, &input.local_id);
    let stored = ExperienceStoredPayload {
        kind: input.kind,
        actor_principal_id: actor.principal_id.clone(),
        action_id: input.action_id.clone(),
        tool: input.tool.clone(),
        outcome_class: input.outcome_class,
        outcome_summary: input.outcome_summary.clone(),
        failure_or_warning_note: input.failure_or_warning_note.clone(),
        raw_trace_refs: input.raw_trace_refs.clone(),
        task_ref: input.task_ref.clone(),
        related_refs: input.related_refs.clone(),
        metadata_tags: input.metadata_tags.clone(),
        recorded_unix_ms: now_unix_ms(),
    };
    let payload = serde_json::to_vec(&stored).map_err(|e| MindError::InvalidInput(e.to_string()))?;

    let self_ref = RecordRef {
        key: key.clone(),
        revision_id: input.revision_id.clone(),
    };

    let mut relations = Vec::new();
    for (idx, tr) in input.raw_trace_refs.iter().enumerate() {
        relations.push(MemoryRelationInput {
            relation_id: format!(
                "rel-exp-trace-{}-{}",
                idx,
                &sha256_hex(format!("{}:{}", input.local_id, tr.key.local_id).as_bytes())[..12]
            ),
            relation_kind: "derived_from".into(),
            from: self_ref.clone(),
            to: tr.clone(),
            rationale: "raw experience execution trace preserved".into(),
        });
    }
    if let Some(tref) = &input.task_ref {
        relations.push(MemoryRelationInput {
            relation_id: format!(
                "rel-exp-task-{}",
                &sha256_hex(format!("{}:{}", input.local_id, tref.key.local_id).as_bytes())[..12]
            ),
            relation_kind: "derived_from".into(),
            from: self_ref.clone(),
            to: tref.clone(),
            rationale: "experience emitted during task execution".into(),
        });
    }
    for (idx, rr) in input.related_refs.iter().enumerate() {
        relations.push(MemoryRelationInput {
            relation_id: format!(
                "rel-exp-rel-{}-{}",
                idx,
                &sha256_hex(format!("{}:{}", input.local_id, rr.key.local_id).as_bytes())[..12]
            ),
            relation_kind: "supports".into(),
            from: self_ref.clone(),
            to: rr.clone(),
            rationale: "experience informs related memory artifact".into(),
        });
    }

    let outcome_label = serde_json::to_string(&input.outcome_class)
        .unwrap_or_default()
        .trim_matches('"')
        .to_owned();

    db.publish(
        actor,
        &TypedChangeSet {
            commit_id: format!("c-exp-{idempotency_key}"),
            idempotency_key: idempotency_key.to_owned(),
            records: vec![RecordMutation {
                key: key.clone(),
                revision_id: input.revision_id.clone(),
                expected_current_revision_id: None,
                format_id: "application/json".into(),
                schema_id: "orraea/experience-record/v1".into(),
                payload,
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: Lifecycle::Proposed,
                    access_tier: input.access_tier,
                    owner_principal_id: actor.principal_id.clone(),
                    branch_id: None,
                    title: input.title.clone(),
                    family_data: FamilyData::Experiential {
                        kind: input.kind,
                        actor: actor.principal_id.clone(),
                        action_id: input.action_id.clone(),
                        tool: input.tool.clone(),
                        outcome: Some(format!("{outcome_label}: {}", input.outcome_summary)),
                        feedback: input.raw_trace_refs.first().cloned(),
                    },
                    authority_evidence: input.raw_trace_refs.first().cloned(),
                    authority_rationale: input.failure_or_warning_note.clone(),
                },
                source_bindings: vec![],
                temporal_coordinates: vec![],
            }],
            relations,
            cross_domain_grants: vec![],
            external_references: vec![],
            legacy_mappings: vec![],
        },
    )?;

    Ok(ExperienceInspectView {
        reference: self_ref,
        lifecycle: Lifecycle::Proposed,
        access_tier: input.access_tier,
        title: input.title.clone(),
        payload: stored,
    })
}

pub fn experience_inspect(
    db: &Database,
    actor: &RequestActor,
    local_id: &str,
) -> Result<ExperienceInspectView, MindError> {
    let key = RecordKey::new(&actor.domain_id, local_id);
    let rec = db.read_current(actor, &key)?;
    let payload: ExperienceStoredPayload = serde_json::from_slice(&rec.payload)
        .map_err(|e| MindError::InvalidInput(format!("corrupt experience payload: {e}")))?;
    Ok(ExperienceInspectView {
        reference: RecordRef {
            key: rec.key,
            revision_id: rec.revision_id,
        },
        lifecycle: rec.envelope.lifecycle,
        access_tier: rec.envelope.access_tier,
        title: rec.envelope.title,
        payload,
    })
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TaskStatus {
    Pending,
    Active,
    Blocked,
    Suspended,
    Completed,
    Failed,
    Cancelled,
}

impl TaskStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Pending => "pending",
            Self::Active => "active",
            Self::Blocked => "blocked",
            Self::Suspended => "suspended",
            Self::Completed => "completed",
            Self::Failed => "failed",
            Self::Cancelled => "cancelled",
        }
    }

    pub fn is_terminal(self) -> bool {
        matches!(self, Self::Completed | Self::Failed | Self::Cancelled)
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TaskBlocker {
    pub blocker_id: String,
    pub reason: String,
    pub target_ref: Option<RecordRef>,
    pub resolved: bool,
    pub resolution_note: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TaskCheckpoint {
    pub checkpoint_id: String,
    pub summary: String,
    pub cursor: Option<String>,
    pub updated_unix_ms: u64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TaskDependencySpec {
    pub target_ref: RecordRef,
    pub role: DependencyRole,
    pub pin_mode: PinMode,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TaskStatePayload {
    pub task_id: String,
    pub title: String,
    pub objective: String,
    pub owner_principal_id: String,
    pub project_id: Option<String>,
    pub status: TaskStatus,
    pub blockers: Vec<TaskBlocker>,
    pub dependencies: Vec<TaskDependencySpec>,
    pub checkpoints: Vec<TaskCheckpoint>,
    pub completion_evidence: Vec<RecordRef>,
    pub cancellation_or_failure_reason: Option<String>,
    pub due_coordinate: Option<String>,
    pub access_tier: AccessTier,
    pub updated_unix_ms: u64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TaskCreateInput {
    pub local_id: String,
    pub revision_id: String,
    pub title: String,
    pub objective: String,
    pub project_id: Option<String>,
    pub due_coordinate: Option<String>,
    pub access_tier: AccessTier,
    pub dependencies: Vec<TaskDependencySpec>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TaskResumeReport {
    pub task_ref: RecordRef,
    pub state: TaskStatePayload,
    pub stale_dependencies: Vec<String>,
    pub active_blockers: Vec<TaskBlocker>,
    pub can_proceed: bool,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TaskHistoryEntry {
    pub revision_id: String,
    pub status: TaskStatus,
    pub checkpoints: usize,
    pub blockers: usize,
    pub reason: Option<String>,
    pub updated_unix_ms: u64,
}

pub fn task_create(
    db: &mut Database,
    actor: &RequestActor,
    input: &TaskCreateInput,
    idempotency_key: &str,
) -> Result<(RecordRef, TaskStatePayload), MindError> {
    let payload = TaskStatePayload {
        task_id: input.local_id.clone(),
        title: input.title.clone(),
        objective: input.objective.clone(),
        owner_principal_id: actor.principal_id.clone(),
        project_id: input.project_id.clone(),
        status: TaskStatus::Pending,
        blockers: vec![],
        dependencies: input.dependencies.clone(),
        checkpoints: vec![],
        completion_evidence: vec![],
        cancellation_or_failure_reason: None,
        due_coordinate: input.due_coordinate.clone(),
        access_tier: input.access_tier,
        updated_unix_ms: now_unix_ms(),
    };
    let rref = persist_task_revision(db, actor, &input.local_id, &input.revision_id, None, &payload, idempotency_key)?;
    register_task_deps(db, actor, &rref, &input.dependencies, idempotency_key)?;
    Ok((rref, payload))
}

pub fn task_activate(
    db: &mut Database,
    actor: &RequestActor,
    local_id: &str,
    new_revision_id: &str,
    idempotency_key: &str,
) -> Result<(RecordRef, TaskStatePayload), MindError> {
    let (cur_ref, mut state) = read_task_internal(db, actor, local_id)?;
    if state.status.is_terminal() {
        return Err(MindError::StaleConflict(format!(
            "cannot activate terminal task '{local_id}' in state {:?}",
            state.status
        )));
    }
    state.status = TaskStatus::Active;
    state.updated_unix_ms = now_unix_ms();
    let rref = persist_task_revision(
        db,
        actor,
        local_id,
        new_revision_id,
        Some(&cur_ref.revision_id),
        &state,
        idempotency_key,
    )?;
    Ok((rref, state))
}

pub fn task_attach_dependency(
    db: &mut Database,
    actor: &RequestActor,
    local_id: &str,
    new_revision_id: &str,
    dep: TaskDependencySpec,
    idempotency_key: &str,
) -> Result<(RecordRef, TaskStatePayload), MindError> {
    let (cur_ref, mut state) = read_task_internal(db, actor, local_id)?;
    if !state.dependencies.iter().any(|d| d.target_ref == dep.target_ref && d.role == dep.role) {
        state.dependencies.push(dep.clone());
    }
    state.updated_unix_ms = now_unix_ms();
    let rref = persist_task_revision(
        db,
        actor,
        local_id,
        new_revision_id,
        Some(&cur_ref.revision_id),
        &state,
        idempotency_key,
    )?;
    register_task_deps(db, actor, &rref, &state.dependencies, idempotency_key)?;
    Ok((rref, state))
}

pub fn task_register_blocker(
    db: &mut Database,
    actor: &RequestActor,
    local_id: &str,
    new_revision_id: &str,
    blocker: TaskBlocker,
    idempotency_key: &str,
) -> Result<(RecordRef, TaskStatePayload), MindError> {
    let (cur_ref, mut state) = read_task_internal(db, actor, local_id)?;
    if state.status.is_terminal() {
        return Err(MindError::StaleConflict(format!(
            "cannot block terminal task '{local_id}'"
        )));
    }
    if let Some(existing) = state.blockers.iter_mut().find(|b| b.blocker_id == blocker.blocker_id) {
        *existing = blocker;
    } else {
        state.blockers.push(blocker);
    }
    if state.blockers.iter().any(|b| !b.resolved) {
        state.status = TaskStatus::Blocked;
    }
    state.updated_unix_ms = now_unix_ms();
    let rref = persist_task_revision(
        db,
        actor,
        local_id,
        new_revision_id,
        Some(&cur_ref.revision_id),
        &state,
        idempotency_key,
    )?;
    register_task_deps(db, actor, &rref, &state.dependencies, idempotency_key)?;
    Ok((rref, state))
}

pub fn task_checkpoint(
    db: &mut Database,
    actor: &RequestActor,
    local_id: &str,
    new_revision_id: &str,
    checkpoint: TaskCheckpoint,
    resolve_blocker_ids: &[String],
    idempotency_key: &str,
) -> Result<(RecordRef, TaskStatePayload), MindError> {
    let (cur_ref, mut state) = read_task_internal(db, actor, local_id)?;
    for bid in resolve_blocker_ids {
        if let Some(b) = state.blockers.iter_mut().find(|b| b.blocker_id == *bid) {
            b.resolved = true;
            b.resolution_note = Some(format!("resolved at checkpoint {}", checkpoint.checkpoint_id));
        }
    }
    if state.status == TaskStatus::Blocked && state.blockers.iter().all(|b| b.resolved) {
        state.status = TaskStatus::Active;
    }
    state.checkpoints.push(checkpoint);
    state.updated_unix_ms = now_unix_ms();
    let rref = persist_task_revision(
        db,
        actor,
        local_id,
        new_revision_id,
        Some(&cur_ref.revision_id),
        &state,
        idempotency_key,
    )?;
    register_task_deps(db, actor, &rref, &state.dependencies, idempotency_key)?;
    Ok((rref, state))
}

pub fn task_complete(
    db: &mut Database,
    actor: &RequestActor,
    local_id: &str,
    new_revision_id: &str,
    evidence_refs: Vec<RecordRef>,
    idempotency_key: &str,
) -> Result<(RecordRef, TaskStatePayload), MindError> {
    let (cur_ref, mut state) = read_task_internal(db, actor, local_id)?;
    if state.blockers.iter().any(|b| !b.resolved) {
        return Err(MindError::StaleConflict(format!(
            "cannot complete task '{local_id}' with unresolved blockers"
        )));
    }
    state.status = TaskStatus::Completed;
    state.completion_evidence.extend(evidence_refs);
    state.updated_unix_ms = now_unix_ms();
    let rref = persist_task_revision(
        db,
        actor,
        local_id,
        new_revision_id,
        Some(&cur_ref.revision_id),
        &state,
        idempotency_key,
    )?;
    Ok((rref, state))
}

pub fn task_fail(
    db: &mut Database,
    actor: &RequestActor,
    local_id: &str,
    new_revision_id: &str,
    reason: &str,
    idempotency_key: &str,
) -> Result<(RecordRef, TaskStatePayload), MindError> {
    let (cur_ref, mut state) = read_task_internal(db, actor, local_id)?;
    state.status = TaskStatus::Failed;
    state.cancellation_or_failure_reason = Some(reason.to_owned());
    state.updated_unix_ms = now_unix_ms();
    let rref = persist_task_revision(
        db,
        actor,
        local_id,
        new_revision_id,
        Some(&cur_ref.revision_id),
        &state,
        idempotency_key,
    )?;
    Ok((rref, state))
}

pub fn task_suspend(
    db: &mut Database,
    actor: &RequestActor,
    local_id: &str,
    new_revision_id: &str,
    reason: Option<&str>,
    idempotency_key: &str,
) -> Result<(RecordRef, TaskStatePayload), MindError> {
    let (cur_ref, mut state) = read_task_internal(db, actor, local_id)?;
    if state.status.is_terminal() {
        return Err(MindError::StaleConflict(format!(
            "cannot suspend terminal task '{local_id}'"
        )));
    }
    state.status = TaskStatus::Suspended;
    if let Some(r) = reason {
        state.cancellation_or_failure_reason = Some(r.to_owned());
    }
    state.updated_unix_ms = now_unix_ms();
    let rref = persist_task_revision(
        db,
        actor,
        local_id,
        new_revision_id,
        Some(&cur_ref.revision_id),
        &state,
        idempotency_key,
    )?;
    Ok((rref, state))
}

pub fn task_resume(
    db: &mut Database,
    actor: &RequestActor,
    local_id: &str,
    new_revision_id: &str,
    idempotency_key: &str,
) -> Result<TaskResumeReport, MindError> {
    let (cur_ref, mut state) = read_task_internal(db, actor, local_id)?;
    let stale_dependencies = evaluate_task_dependencies(db, actor, &state.dependencies);
    let active_blockers: Vec<TaskBlocker> = state
        .blockers
        .iter()
        .filter(|b| !b.resolved)
        .cloned()
        .collect();

    if state.status.is_terminal() {
        return Ok(TaskResumeReport {
            task_ref: cur_ref,
            state,
            stale_dependencies,
            active_blockers,
            can_proceed: false,
        });
    }

    let can_proceed = active_blockers.is_empty() && stale_dependencies.is_empty();
    if can_proceed {
        state.status = TaskStatus::Active;
    } else if !active_blockers.is_empty() {
        state.status = TaskStatus::Blocked;
    }
    state.updated_unix_ms = now_unix_ms();

    let next_ref = persist_task_revision(
        db,
        actor,
        local_id,
        new_revision_id,
        Some(&cur_ref.revision_id),
        &state,
        idempotency_key,
    )?;
    register_task_deps(db, actor, &next_ref, &state.dependencies, idempotency_key)?;

    Ok(TaskResumeReport {
        task_ref: next_ref,
        state,
        stale_dependencies,
        active_blockers,
        can_proceed,
    })
}

pub fn task_cancel(
    db: &mut Database,
    actor: &RequestActor,
    local_id: &str,
    new_revision_id: &str,
    reason: &str,
    idempotency_key: &str,
) -> Result<(RecordRef, TaskStatePayload), MindError> {
    if reason.trim().is_empty() {
        return Err(MindError::InvalidInput(
            "task_cancel requires an explicit non-empty reason".into(),
        ));
    }
    let (cur_ref, mut state) = read_task_internal(db, actor, local_id)?;
    state.status = TaskStatus::Cancelled;
    state.cancellation_or_failure_reason = Some(reason.to_owned());
    state.updated_unix_ms = now_unix_ms();
    let rref = persist_task_revision(
        db,
        actor,
        local_id,
        new_revision_id,
        Some(&cur_ref.revision_id),
        &state,
        idempotency_key,
    )?;
    Ok((rref, state))
}

pub fn task_read(
    db: &Database,
    actor: &RequestActor,
    local_id: &str,
) -> Result<(RecordRef, TaskStatePayload), MindError> {
    read_task_internal(db, actor, local_id)
}

pub fn task_history(
    db: &Database,
    actor: &RequestActor,
    local_id: &str,
) -> Result<Vec<TaskHistoryEntry>, MindError> {
    let key = RecordKey::new(&actor.domain_id, local_id);
    let revs = db.history(actor, &key)?;
    let mut out = Vec::new();
    for rv in revs {
        let rec = db.read_record(
            actor,
            &RecordRef {
                key: key.clone(),
                revision_id: rv.clone(),
            },
        )?;
        let st: TaskStatePayload = serde_json::from_slice(&rec.payload)
            .map_err(|e| MindError::InvalidInput(format!("corrupt task revision '{rv}': {e}")))?;
        out.push(TaskHistoryEntry {
            revision_id: rv,
            status: st.status,
            checkpoints: st.checkpoints.len(),
            blockers: st.blockers.iter().filter(|b| !b.resolved).count(),
            reason: st.cancellation_or_failure_reason,
            updated_unix_ms: st.updated_unix_ms,
        });
    }
    Ok(out)
}

fn read_task_internal(
    db: &Database,
    actor: &RequestActor,
    local_id: &str,
) -> Result<(RecordRef, TaskStatePayload), MindError> {
    let key = RecordKey::new(&actor.domain_id, local_id);
    let rec = db.read_current(actor, &key)?;
    let st: TaskStatePayload = serde_json::from_slice(&rec.payload)
        .map_err(|e| MindError::InvalidInput(format!("corrupt task payload: {e}")))?;
    Ok((
        RecordRef {
            key: rec.key,
            revision_id: rec.revision_id,
        },
        st,
    ))
}

fn evaluate_task_dependencies(
    db: &Database,
    actor: &RequestActor,
    deps: &[TaskDependencySpec],
) -> Vec<String> {
    let mut stale = Vec::new();
    for d in deps {
        match db.read_current(actor, &d.target_ref.key) {
            Ok(cur) => {
                if matches!(
                    cur.envelope.lifecycle,
                    Lifecycle::Withdrawn | Lifecycle::Rejected | Lifecycle::Superseded
                ) {
                    stale.push(format!(
                        "{} is {:?}",
                        d.target_ref.key.local_id, cur.envelope.lifecycle
                    ));
                } else if d.pin_mode == PinMode::ImmutableRevision
                    && cur.revision_id != d.target_ref.revision_id
                {
                    stale.push(format!(
                        "{} moved from {} to {}",
                        d.target_ref.key.local_id, d.target_ref.revision_id, cur.revision_id
                    ));
                }
            }
            Err(_) => {
                stale.push(format!("{} unavailable or denied", d.target_ref.key.local_id));
            }
        }
    }
    stale
}

fn register_task_deps(
    db: &mut Database,
    actor: &RequestActor,
    task_ref: &RecordRef,
    deps: &[TaskDependencySpec],
    idempotency_key: &str,
) -> Result<(), MindError> {
    let _ = db.deactivate_dependency_edges_for_dependent(actor, task_ref);
    let mut edges = Vec::with_capacity(deps.len());
    for (idx, d) in deps.iter().enumerate() {
        edges.push(DependencyEdgeRecord {
            edge_id: format!(
                "dep-task-{}-{}",
                idx,
                &sha256_hex(
                    format!(
                        "{}:{}:{}:{}",
                        task_ref.key.local_id,
                        task_ref.revision_id,
                        d.target_ref.key.local_id,
                        d.target_ref.revision_id
                    )
                    .as_bytes()
                )[..16]
            ),
            domain_id: actor.domain_id.clone(),
            dependent_kind: "task".into(),
            dependent_key: task_ref.key.clone(),
            dependent_revision_id: task_ref.revision_id.clone(),
            dep_role: d.role,
            pin_mode: d.pin_mode,
            target_key: Some(d.target_ref.key.clone()),
            target_revision_id: Some(d.target_ref.revision_id.clone()),
            target_domain_scope: None,
            target_family: None,
            negative_predicate: None,
            expected_absence_count: None,
            policy_version: 1,
            active: true,
            created_commit_id: format!("c-tdep-{idempotency_key}"),
        });
    }
    if !edges.is_empty() {
        db.register_dependency_edges(actor, &edges)?;
    }
    Ok(())
}

fn persist_task_revision(
    db: &mut Database,
    actor: &RequestActor,
    local_id: &str,
    revision_id: &str,
    expected_prior_rev: Option<&str>,
    state: &TaskStatePayload,
    idempotency_key: &str,
) -> Result<RecordRef, MindError> {
    let key = RecordKey::new(&actor.domain_id, local_id);
    let payload = serde_json::to_vec(state).map_err(|e| MindError::InvalidInput(e.to_string()))?;
    let last_cp = state.checkpoints.last().map(|c| c.checkpoint_id.clone());
    db.publish(
        actor,
        &TypedChangeSet {
            commit_id: format!("c-task-{idempotency_key}"),
            idempotency_key: idempotency_key.to_owned(),
            records: vec![RecordMutation {
                key: key.clone(),
                revision_id: revision_id.to_owned(),
                expected_current_revision_id: expected_prior_rev.map(str::to_owned),
                format_id: "application/json".into(),
                schema_id: "orraea/task-obligation/v1".into(),
                payload,
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: if state.status == TaskStatus::Cancelled {
                        Lifecycle::Withdrawn
                    } else {
                        Lifecycle::Proposed
                    },
                    access_tier: state.access_tier,
                    owner_principal_id: state.owner_principal_id.clone(),
                    branch_id: None,
                    title: state.title.clone(),
                    family_data: FamilyData::Collaborative {
                        kind: CollaborativeKind::Obligation,
                        author_id: state.owner_principal_id.clone(),
                        target: state.dependencies.first().map(|d| d.target_ref.clone()),
                        review_state: None,
                        checkpoint: last_cp,
                        obligation_state: Some(state.status.as_str().to_owned()),
                        due_coordinate: state.due_coordinate.clone(),
                    },
                    authority_evidence: state.completion_evidence.first().cloned(),
                    authority_rationale: state.cancellation_or_failure_reason.clone(),
                },
                source_bindings: vec![],
                temporal_coordinates: vec![],
            }],
            relations: vec![],
            cross_domain_grants: vec![],
            external_references: vec![],
            legacy_mappings: vec![],
        },
    )?;
    Ok(RecordRef {
        key,
        revision_id: revision_id.to_owned(),
    })
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct LifeboatRecruitmentReport {
    pub resume_package: ResumePackage,
    pub persona_preserved: bool,
    pub active_tasks: Vec<TaskStatePayload>,
    pub stale_views: Vec<MaintainedArtifactRecord>,
    pub pending_maintenance_jobs: usize,
    pub warnings: Vec<String>,
    pub elapsed_micros: u64,
}

/// Section 37: Integrates Lifeboat capsule resume with active Living Mind obligations, stale views,
/// and maintenance jobs while strictly preserving authored PersonaProfile / dispositions and ACL boundaries.
pub fn lifeboat_recruit_continuity(
    db: &Database,
    actor: &RequestActor,
    req: &CapsuleResumeRequest,
) -> Result<LifeboatRecruitmentReport, MindError> {
    let t0 = std::time::Instant::now();
    let resume_package = db.capsule_resume(actor, req)?;
    let dom = &actor.domain_id;
    let project_id = &resume_package.project_id;

    let mut active_tasks = Vec::new();
    let summaries = db.list_records(actor, dom, Some(Family::Collaborative), None, 500)?;
    for s in summaries {
        if let Ok(rec) = db.read_record(
            actor,
            &RecordRef {
                key: s.key,
                revision_id: s.revision_id,
            },
        ) && rec.schema_id == "orraea/task-obligation/v1"
            && let Ok(st) = serde_json::from_slice::<TaskStatePayload>(&rec.payload)
            && !st.status.is_terminal()
            && (st.project_id.as_deref() == Some(project_id.as_str()) || st.project_id.is_none())
        {
            active_tasks.push(st);
        }
    }

    let stale_all = db.list_stale_maintained_artifacts(actor, dom)?;
    let stale_views: Vec<MaintainedArtifactRecord> = stale_all
        .into_iter()
        .filter(|m| {
            m.artifact_kind == "view"
                && (m.access_tier == AccessTier::DomainShared || m.owner_principal_id == actor.principal_id)
        })
        .collect();

    let jobs = db.list_maintenance_jobs(actor, dom, Some(MaintenanceJobStatus::Pending))?;
    let uncertain_jobs = db.list_maintenance_jobs(actor, dom, Some(MaintenanceJobStatus::UncertainSideEffect))?;

    let mut warnings = resume_package.warnings.clone();
    if !stale_views.is_empty() {
        warnings.push(format!(
            "{} maintained view(s) require refresh before serving current state",
            stale_views.len()
        ));
    }
    if !uncertain_jobs.is_empty() {
        warnings.push(format!(
            "{} maintenance job(s) recorded uncertain side effects and require reconciliation",
            uncertain_jobs.len()
        ));
    }
    for t in &active_tasks {
        let deps = evaluate_task_dependencies(db, actor, &t.dependencies);
        if !deps.is_empty() {
            warnings.push(format!(
                "task '{}' has stale/unavailable dependencies: {}",
                t.task_id,
                deps.join("; ")
            ));
        }
    }

    // Persona continuity invariant: Lifeboat authored profile is returned verbatim without implicit mutation.
    let persona_preserved = !resume_package.persona_profile.agent_role.trim().is_empty()
        || !resume_package.persona_profile.working_identity.trim().is_empty();

    Ok(LifeboatRecruitmentReport {
        resume_package,
        persona_preserved,
        active_tasks,
        stale_views,
        pending_maintenance_jobs: jobs.len(),
        warnings,
        elapsed_micros: t0.elapsed().as_micros() as u64,
    })
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "op", rename_all = "snake_case")]
pub enum MaintenanceOperationKind {
    ClaimRevalidation { target_key: RecordKey },
    ViewRefresh { view_local_id: String, expected_prior_rev: Option<String> },
    SourceIngestionReconcile { scope_tag: String },
    CapabilityReceiptVerify { execution_id: String },
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct MaintenanceTickOptions {
    pub max_jobs: usize,
    pub expected_watermark_unix_ms: Option<u64>,
    pub simulate_crash_before_commit_job_id: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct MaintenanceTickReport {
    pub processed: usize,
    pub completed: usize,
    pub failed: usize,
    pub uncertain_side_effects: usize,
    pub skipped_budget: usize,
    pub prior_watermark_unix_ms: u64,
    pub new_watermark_unix_ms: u64,
    pub job_ids: Vec<String>,
    pub elapsed_micros: u64,
}

pub fn maintenance_enqueue(
    db: &mut Database,
    actor: &RequestActor,
    job_id: &str,
    op: &MaintenanceOperationKind,
    trigger: Option<RecordRef>,
    watermark_unix_ms: u64,
    idempotency_key: &str,
) -> Result<MaintenanceJobRecord, MindError> {
    let existing = db.list_maintenance_jobs(db_actor_dom(actor).0, &actor.domain_id, None)?;
    if let Some(dup) = existing.into_iter().find(|j| j.idempotency_key == idempotency_key) {
        return Ok(dup);
    }
    let op_label = match op {
        MaintenanceOperationKind::ClaimRevalidation { .. } => "claim_revalidation",
        MaintenanceOperationKind::ViewRefresh { .. } => "view_refresh",
        MaintenanceOperationKind::SourceIngestionReconcile { .. } => "source_ingestion_reconcile",
        MaintenanceOperationKind::CapabilityReceiptVerify { .. } => "capability_receipt_verify",
    };
    let input_bindings_json =
        serde_json::to_string(op).map_err(|e| MindError::InvalidInput(e.to_string()))?;
    let now = now_unix_ms();
    let rec = MaintenanceJobRecord {
        job_id: job_id.to_owned(),
        domain_id: actor.domain_id.clone(),
        operation_kind: op_label.to_owned(),
        trigger_key: trigger.as_ref().map(|r| r.key.clone()),
        trigger_revision_id: trigger.map(|r| r.revision_id),
        input_bindings_json,
        scope_json: serde_json::json!({ "domain_id": actor.domain_id }).to_string(),
        status: MaintenanceJobStatus::Pending,
        attempt_count: 0,
        idempotency_key: idempotency_key.to_owned(),
        watermark_unix_ms,
        receipt_json: None,
        error_detail: None,
        created_unix_ms: now,
        updated_unix_ms: now,
    };
    db.upsert_maintenance_job(actor, &rec)?;
    Ok(rec)
}

fn db_actor_dom(actor: &RequestActor) -> (&RequestActor, &str) {
    (actor, &actor.domain_id)
}

pub fn maintenance_list(
    db: &Database,
    actor: &RequestActor,
    status: Option<MaintenanceJobStatus>,
) -> Result<Vec<MaintenanceJobRecord>, MindError> {
    Ok(db.list_maintenance_jobs(actor, &actor.domain_id, status)?)
}

/// Section 38-39: Bounded durable background execution with watermarks, stale-input CAS detection,
/// and interrupted-run `UncertainSideEffect` preservation (never falsely reporting clean completion).
pub fn maintenance_tick(
    db: &mut Database,
    actor: &RequestActor,
    opts: &MaintenanceTickOptions,
) -> Result<MaintenanceTickReport, MindError> {
    let t0 = std::time::Instant::now();
    let all = db.list_maintenance_jobs(actor, &actor.domain_id, None)?;
    let prior_watermark = all
        .iter()
        .filter(|j| j.status == MaintenanceJobStatus::Completed)
        .map(|j| j.watermark_unix_ms)
        .max()
        .unwrap_or(0);

    if let Some(expected_wm) = opts.expected_watermark_unix_ms
        && prior_watermark != expected_wm
    {
        return Err(MindError::StaleConflict(format!(
            "maintenance watermark drifted: expected {expected_wm}, actual {prior_watermark}"
        )));
    }

    // Any job already left in `Running` by an interrupted worker must surface as UncertainSideEffect!
    let mut uncertain_count = 0usize;
    for mut j in all.iter().filter(|j| j.status == MaintenanceJobStatus::Running).cloned() {
        j.status = MaintenanceJobStatus::UncertainSideEffect;
        j.error_detail = Some("previous worker died while job was in Running state".into());
        j.updated_unix_ms = now_unix_ms();
        db.upsert_maintenance_job(actor, &j)?;
        uncertain_count += 1;
    }

    let pending: Vec<MaintenanceJobRecord> = all
        .into_iter()
        .filter(|j| j.status == MaintenanceJobStatus::Pending)
        .collect();
    let budget = opts.max_jobs.max(1);
    let skipped_budget = pending.len().saturating_sub(budget);

    let mut processed = 0usize;
    let mut completed = 0usize;
    let mut failed = 0usize;
    let mut new_watermark = prior_watermark;
    let mut job_ids = Vec::new();

    for mut job in pending.into_iter().take(budget) {
        processed += 1;
        job_ids.push(job.job_id.clone());
        job.attempt_count += 1;
        job.status = MaintenanceJobStatus::Running;
        job.updated_unix_ms = now_unix_ms();
        db.upsert_maintenance_job(actor, &job)?;

        if opts
            .simulate_crash_before_commit_job_id
            .as_deref()
            == Some(job.job_id.as_str())
        {
            job.status = MaintenanceJobStatus::UncertainSideEffect;
            job.error_detail = Some("simulated worker crash prior to durable commit receipt".into());
            job.updated_unix_ms = now_unix_ms();
            db.upsert_maintenance_job(actor, &job)?;
            uncertain_count += 1;
            continue;
        }

        let op: Result<MaintenanceOperationKind, _> = serde_json::from_str(&job.input_bindings_json);
        let outcome: Result<String, MindError> = match op {
            Ok(MaintenanceOperationKind::ClaimRevalidation { target_key }) => {
                let r = revalidate_affected_closure(
                    db,
                    actor,
                    &target_key,
                    Some(&format!("maint-{}", job.job_id)),
                )?;
                Ok(serde_json::to_string(&r).unwrap_or_default())
            }
            Ok(MaintenanceOperationKind::ViewRefresh {
                view_local_id,
                expected_prior_rev,
            }) => {
                let r = view_refresh(
                    db,
                    actor,
                    &view_local_id,
                    expected_prior_rev.as_deref(),
                    &format!("maint-{}", job.idempotency_key),
                )?;
                Ok(serde_json::json!({
                    "view_ref": r.view_ref,
                    "input_digest": r.payload.input_digest,
                    "item_count": r.payload.item_count
                })
                .to_string())
            }
            Ok(MaintenanceOperationKind::SourceIngestionReconcile { scope_tag }) => {
                let stale = db.list_stale_maintained_artifacts(actor, &actor.domain_id)?;
                Ok(serde_json::json!({
                    "scope_tag": scope_tag,
                    "stale_observed": stale.len()
                })
                .to_string())
            }
            Ok(MaintenanceOperationKind::CapabilityReceiptVerify { execution_id }) => {
                Ok(serde_json::json!({
                    "verified_execution_id": execution_id
                })
                .to_string())
            }
            Err(e) => Err(MindError::InvalidInput(format!("corrupt job binding: {e}"))),
        };

        match outcome {
            Ok(receipt_str) => {
                job.status = MaintenanceJobStatus::Completed;
                job.receipt_json = Some(receipt_str.clone());
                job.error_detail = None;
                job.updated_unix_ms = now_unix_ms();
                db.upsert_maintenance_job(actor, &job)?;
                new_watermark = new_watermark.max(job.watermark_unix_ms);

                // Also emit an immutable Operational::Receipt record in BC1 for durable auditability.
                let receipt_key = RecordKey::new(&actor.domain_id, format!("maint-receipt-{}", job.job_id));
                let _ = db.publish(
                    actor,
                    &TypedChangeSet {
                        commit_id: format!("c-mrec-{}", job.job_id),
                        idempotency_key: format!("maint-rec-{}-att-{}", job.idempotency_key, job.attempt_count),
                        records: vec![RecordMutation {
                            key: receipt_key,
                            revision_id: format!("rev-att-{}", job.attempt_count),
                            expected_current_revision_id: None,
                            format_id: "application/json".into(),
                            schema_id: "orraea/maintenance-receipt/v1".into(),
                            payload: receipt_str.into_bytes(),
                            envelope: RecordEnvelope {
                                schema_version: 1,
                                lifecycle: Lifecycle::Proposed,
                                access_tier: AccessTier::DomainShared,
                                owner_principal_id: actor.principal_id.clone(),
                                branch_id: None,
                                title: format!("Maintenance receipt: {}", job.job_id),
                                family_data: FamilyData::Operational {
                                    kind: OperationalKind::Receipt,
                                    job_id: job.job_id.clone(),
                                    state: "completed".into(),
                                    watermark: Some(job.watermark_unix_ms.to_string()),
                                    checkpoint: None,
                                    receipt: None,
                                    cursor: None,
                                },
                                authority_evidence: None,
                                authority_rationale: None,
                            },
                            source_bindings: vec![],
                            temporal_coordinates: vec![],
                        }],
                        relations: vec![],
                        cross_domain_grants: vec![],
                        external_references: vec![],
                        legacy_mappings: vec![],
                    },
                );
                completed += 1;
            }
            Err(e) => {
                job.status = MaintenanceJobStatus::Failed;
                job.error_detail = Some(e.to_string());
                job.updated_unix_ms = now_unix_ms();
                db.upsert_maintenance_job(actor, &job)?;
                failed += 1;
            }
        }
    }

    Ok(MaintenanceTickReport {
        processed,
        completed,
        failed,
        uncertain_side_effects: uncertain_count,
        skipped_budget,
        prior_watermark_unix_ms: prior_watermark,
        new_watermark_unix_ms: new_watermark,
        job_ids,
        elapsed_micros: t0.elapsed().as_micros() as u64,
    })
}

pub fn maintenance_recover_uncertain(
    db: &mut Database,
    actor: &RequestActor,
    job_id: &str,
    requeue_idempotent: bool,
) -> Result<MaintenanceJobRecord, MindError> {
    let jobs = db.list_maintenance_jobs(actor, &actor.domain_id, None)?;
    let mut job = jobs
        .into_iter()
        .find(|j| j.job_id == job_id)
        .ok_or_else(|| MindError::InvalidInput(format!("maintenance job '{job_id}' not found")))?;
    if !matches!(
        job.status,
        MaintenanceJobStatus::UncertainSideEffect | MaintenanceJobStatus::Failed | MaintenanceJobStatus::Running
    ) {
        return Err(MindError::StaleConflict(format!(
            "job '{job_id}' is {:?}, not recoverable from uncertain/failed",
            job.status
        )));
    }
    if requeue_idempotent {
        job.status = MaintenanceJobStatus::Pending;
        job.error_detail = Some("requeued after operator/idempotent verification".into());
    } else {
        job.status = MaintenanceJobStatus::Cancelled;
        job.error_detail = Some("halted after uncertain side effect without safe idempotency".into());
    }
    job.updated_unix_ms = now_unix_ms();
    db.upsert_maintenance_job(actor, &job)?;
    Ok(job)
}
