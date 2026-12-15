pub mod atlas;
pub mod consolidate;
pub mod continuity;
pub mod evidence;
pub mod functional;
pub mod types;

pub use atlas::*;
pub use consolidate::*;
pub use continuity::*;
pub use evidence::*;
pub use functional::*;
pub use types::*;

use std::collections::HashMap;

use orraea_foundation::{
    AccessTier, CapsuleResumeRequest, Database, DependencyEdgeRecord, EvidentialState,
    MaintenanceJobRecord, MaintenanceJobStatus, RecordKey, RecordRef, RequestActor,
};

/// Unified facade exposing ORRÆA Block III (The Living Mind) native operations over a pinned `Database`.
pub struct LivingMindFacade<'a> {
    pub db: &'a mut Database,
}

impl<'a> LivingMindFacade<'a> {
    pub fn new(db: &'a mut Database) -> Self {
        Self { db }
    }

    pub fn consolidate_observation(
        &mut self,
        actor: &RequestActor,
        input: &ObservationInput,
    ) -> Result<ConsolidationReceipt, MindError> {
        consolidate::consolidate_observation(self.db, actor, input)
    }

    pub fn inspect_consolidation(
        &self,
        actor: &RequestActor,
        receipt_local_id: &str,
    ) -> Result<ConsolidationReceipt, MindError> {
        consolidate::inspect_consolidation(self.db, actor, receipt_local_id)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn publish_claim(
        &mut self,
        actor: &RequestActor,
        local_id: &str,
        revision_id: &str,
        expected_current_rev: Option<&str>,
        access_tier: AccessTier,
        branch_id: Option<&str>,
        proposition: &str,
        polarity: &str,
        idempotency_key: &str,
    ) -> Result<RecordRef, MindError> {
        evidence::publish_claim(
            self.db,
            actor,
            local_id,
            revision_id,
            expected_current_rev,
            access_tier,
            branch_id,
            proposition,
            polarity,
            idempotency_key,
        )
    }

    pub fn evidence_attach(
        &mut self,
        actor: &RequestActor,
        claim_ref: &RecordRef,
        group: &JustificationGroupInput,
        idempotency_key: &str,
    ) -> Result<ClaimEvaluationReport, MindError> {
        evidence::evidence_attach(self.db, actor, claim_ref, group, idempotency_key)
    }

    pub fn retract_evidence(
        &mut self,
        actor: &RequestActor,
        evidence_ref: &RecordRef,
        rationale: &str,
        idempotency_key: &str,
    ) -> Result<RevalidationReceipt, MindError> {
        evidence::retract_evidence(self.db, actor, evidence_ref, rationale, idempotency_key)
    }

    pub fn claim_read(
        &mut self,
        actor: &RequestActor,
        claim_ref: &RecordRef,
    ) -> Result<ClaimEvaluationReport, MindError> {
        evidence::claim_read(self.db, actor, claim_ref)
    }

    pub fn claim_read_immutable(
        &self,
        actor: &RequestActor,
        claim_ref: &RecordRef,
    ) -> Result<ClaimEvaluationReport, MindError> {
        evidence::claim_read_immutable(self.db, actor, claim_ref)
    }

    pub fn claim_history(
        &self,
        actor: &RequestActor,
        key: &RecordKey,
    ) -> Result<Vec<String>, MindError> {
        evidence::claim_history(self.db, actor, key)
    }

    pub fn justification_inspect(
        &self,
        actor: &RequestActor,
        claim_ref: &RecordRef,
    ) -> Result<ClaimEvaluationReport, MindError> {
        evidence::justification_inspect(self.db, actor, claim_ref)
    }

    pub fn dependency_inspect(
        &self,
        actor: &RequestActor,
        dependent_ref: &RecordRef,
    ) -> Result<Vec<DependencyEdgeRecord>, MindError> {
        evidence::dependency_inspect(self.db, actor, dependent_ref)
    }

    pub fn revalidate_affected_closure(
        &mut self,
        actor: &RequestActor,
        trigger_key: &RecordKey,
        scope_tag_hint: Option<&str>,
    ) -> Result<RevalidationReceipt, MindError> {
        evidence::revalidate_affected_closure(self.db, actor, trigger_key, scope_tag_hint)
    }

    pub fn full_recompute_oracle(
        &self,
        actor: &RequestActor,
        domain_id: &str,
    ) -> Result<HashMap<RecordKey, EvidentialState>, MindError> {
        evidence::full_recompute_oracle(self.db, actor, domain_id)
    }

    pub fn view_create(
        &mut self,
        actor: &RequestActor,
        def: &ViewDefinition,
        idempotency_key: &str,
    ) -> Result<ViewReadResult, MindError> {
        atlas::view_create(self.db, actor, def, idempotency_key)
    }

    pub fn view_refresh(
        &mut self,
        actor: &RequestActor,
        view_local_id: &str,
        expected_prior_rev: Option<&str>,
        idempotency_key: &str,
    ) -> Result<ViewReadResult, MindError> {
        atlas::view_refresh(self.db, actor, view_local_id, expected_prior_rev, idempotency_key)
    }

    pub fn view_read(
        &self,
        actor: &RequestActor,
        view_local_id: &str,
        allow_stale: bool,
    ) -> Result<ViewReadResult, MindError> {
        atlas::view_read(self.db, actor, view_local_id, allow_stale)
    }

    pub fn capability_register(
        &mut self,
        actor: &RequestActor,
        reg: &CapabilityRegistration,
        idempotency_key: &str,
    ) -> Result<RecordRef, MindError> {
        functional::capability_register(self.db, actor, reg, idempotency_key)
    }

    pub fn capability_resolve(&self, actor: &RequestActor, query: &str) -> Result<Vec<RecordRef>, MindError> {
        functional::capability_resolve(self.db, actor, query)
    }

    pub fn capability_check(
        &self,
        actor: &RequestActor,
        cap_ref: &RecordRef,
        expected_schema_tag: &str,
        input_refs: &[RecordRef],
    ) -> Result<(CapabilityCheckReport, Option<CapabilityRegistration>), MindError> {
        functional::capability_check(self.db, actor, cap_ref, expected_schema_tag, input_refs)
    }

    pub fn capability_invoke(
        &mut self,
        actor: &RequestActor,
        input: &CapabilityInvocationInput,
    ) -> Result<CapabilityInvocationOutcome, MindError> {
        functional::capability_invoke(self.db, actor, input)
    }

    pub fn procedure_register(
        &mut self,
        actor: &RequestActor,
        spec: &ProcedureSpec,
        idempotency_key: &str,
    ) -> Result<RecordRef, MindError> {
        functional::procedure_register(self.db, actor, spec, idempotency_key)
    }

    pub fn procedure_read(
        &self,
        actor: &RequestActor,
        procedure_local_id: &str,
    ) -> Result<ProcedureSpec, MindError> {
        functional::procedure_read(self.db, actor, procedure_local_id)
    }

    pub fn experience_record(
        &mut self,
        actor: &RequestActor,
        input: &ExperienceInput,
        idempotency_key: &str,
    ) -> Result<ExperienceInspectView, MindError> {
        continuity::experience_record(self.db, actor, input, idempotency_key)
    }

    pub fn experience_inspect(&self, actor: &RequestActor, local_id: &str) -> Result<ExperienceInspectView, MindError> {
        continuity::experience_inspect(self.db, actor, local_id)
    }

    pub fn task_create(
        &mut self,
        actor: &RequestActor,
        input: &TaskCreateInput,
        idempotency_key: &str,
    ) -> Result<(RecordRef, TaskStatePayload), MindError> {
        continuity::task_create(self.db, actor, input, idempotency_key)
    }

    pub fn task_activate(
        &mut self,
        actor: &RequestActor,
        local_id: &str,
        new_revision_id: &str,
        idempotency_key: &str,
    ) -> Result<(RecordRef, TaskStatePayload), MindError> {
        continuity::task_activate(self.db, actor, local_id, new_revision_id, idempotency_key)
    }

    pub fn task_attach_dependency(
        &mut self,
        actor: &RequestActor,
        local_id: &str,
        new_revision_id: &str,
        dep: TaskDependencySpec,
        idempotency_key: &str,
    ) -> Result<(RecordRef, TaskStatePayload), MindError> {
        continuity::task_attach_dependency(self.db, actor, local_id, new_revision_id, dep, idempotency_key)
    }

    pub fn task_register_blocker(
        &mut self,
        actor: &RequestActor,
        local_id: &str,
        new_revision_id: &str,
        blocker: TaskBlocker,
        idempotency_key: &str,
    ) -> Result<(RecordRef, TaskStatePayload), MindError> {
        continuity::task_register_blocker(self.db, actor, local_id, new_revision_id, blocker, idempotency_key)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn task_checkpoint(
        &mut self,
        actor: &RequestActor,
        local_id: &str,
        new_revision_id: &str,
        checkpoint: TaskCheckpoint,
        resolve_blocker_ids: &[String],
        idempotency_key: &str,
    ) -> Result<(RecordRef, TaskStatePayload), MindError> {
        continuity::task_checkpoint(
            self.db,
            actor,
            local_id,
            new_revision_id,
            checkpoint,
            resolve_blocker_ids,
            idempotency_key,
        )
    }

    pub fn task_complete(
        &mut self,
        actor: &RequestActor,
        local_id: &str,
        new_revision_id: &str,
        evidence_refs: Vec<RecordRef>,
        idempotency_key: &str,
    ) -> Result<(RecordRef, TaskStatePayload), MindError> {
        continuity::task_complete(self.db, actor, local_id, new_revision_id, evidence_refs, idempotency_key)
    }

    pub fn task_fail(
        &mut self,
        actor: &RequestActor,
        local_id: &str,
        new_revision_id: &str,
        reason: &str,
        idempotency_key: &str,
    ) -> Result<(RecordRef, TaskStatePayload), MindError> {
        continuity::task_fail(self.db, actor, local_id, new_revision_id, reason, idempotency_key)
    }

    pub fn task_suspend(
        &mut self,
        actor: &RequestActor,
        local_id: &str,
        new_revision_id: &str,
        reason: Option<&str>,
        idempotency_key: &str,
    ) -> Result<(RecordRef, TaskStatePayload), MindError> {
        continuity::task_suspend(self.db, actor, local_id, new_revision_id, reason, idempotency_key)
    }

    pub fn task_resume(
        &mut self,
        actor: &RequestActor,
        local_id: &str,
        new_revision_id: &str,
        idempotency_key: &str,
    ) -> Result<TaskResumeReport, MindError> {
        continuity::task_resume(self.db, actor, local_id, new_revision_id, idempotency_key)
    }

    pub fn task_cancel(
        &mut self,
        actor: &RequestActor,
        local_id: &str,
        new_revision_id: &str,
        reason: &str,
        idempotency_key: &str,
    ) -> Result<(RecordRef, TaskStatePayload), MindError> {
        continuity::task_cancel(self.db, actor, local_id, new_revision_id, reason, idempotency_key)
    }

    pub fn task_read(&self, actor: &RequestActor, local_id: &str) -> Result<(RecordRef, TaskStatePayload), MindError> {
        continuity::task_read(self.db, actor, local_id)
    }

    pub fn task_history(&self, actor: &RequestActor, local_id: &str) -> Result<Vec<TaskHistoryEntry>, MindError> {
        continuity::task_history(self.db, actor, local_id)
    }

    pub fn lifeboat_recruit_continuity(
        &self,
        actor: &RequestActor,
        req: &CapsuleResumeRequest,
    ) -> Result<LifeboatRecruitmentReport, MindError> {
        continuity::lifeboat_recruit_continuity(self.db, actor, req)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn maintenance_enqueue(
        &mut self,
        actor: &RequestActor,
        job_id: &str,
        op: &MaintenanceOperationKind,
        trigger: Option<RecordRef>,
        watermark_unix_ms: u64,
        idempotency_key: &str,
    ) -> Result<MaintenanceJobRecord, MindError> {
        continuity::maintenance_enqueue(self.db, actor, job_id, op, trigger, watermark_unix_ms, idempotency_key)
    }

    pub fn maintenance_tick(
        &mut self,
        actor: &RequestActor,
        opts: &MaintenanceTickOptions,
    ) -> Result<MaintenanceTickReport, MindError> {
        continuity::maintenance_tick(self.db, actor, opts)
    }

    pub fn maintenance_recover_uncertain(
        &mut self,
        actor: &RequestActor,
        job_id: &str,
        requeue_idempotent: bool,
    ) -> Result<MaintenanceJobRecord, MindError> {
        continuity::maintenance_recover_uncertain(self.db, actor, job_id, requeue_idempotent)
    }

    pub fn maintenance_list(
        &self,
        actor: &RequestActor,
        status: Option<MaintenanceJobStatus>,
    ) -> Result<Vec<MaintenanceJobRecord>, MindError> {
        continuity::maintenance_list(self.db, actor, status)
    }
}
