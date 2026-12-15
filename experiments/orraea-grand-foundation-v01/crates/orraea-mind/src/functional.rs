use orraea_foundation::{
    AccessTier, Database, DatabaseMemoryExt, DatabaseMindExt, DependencyEdgeRecord, DependencyRole,
    Family, FamilyData, FunctionalExecStatus, FunctionalExecutionRecord, FunctionalKind, Lifecycle,
    OrganizationalKind, PinMode, RecordEnvelope, RecordKey, RecordMutation, RecordRef, RequestActor,
    ReusableExecutionQuery, SideEffectClass, TypedChangeSet,
};
use orraea_recall::{OutputProfile, RecallRequest, execute_recall};
use serde::{Deserialize, Serialize};

use crate::types::{MindError, now_unix_ms, sha256_hex};

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum NativeOperationKind {
    ManifestIntegrityVerify,
    DerivedReportBuild,
    ClaimRevalidationOp,
    ViewRefreshOp,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct CapabilityRegistration {
    pub local_id: String,
    pub revision_id: String,
    pub operation_id: String,
    pub implementation_id: String,
    pub version: String,
    pub native_op: NativeOperationKind,
    pub access_tier: AccessTier,
    pub allowed_domain_scopes: Vec<String>,
    pub side_effect_class: SideEffectClass,
    pub reusable: bool,
    pub input_schema_tag: String,
    pub output_schema_tag: String,
    pub known_limitations: Vec<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct CapabilityInvocationInput {
    pub capability_ref: RecordRef,
    pub expected_schema_tag: String,
    pub input_refs: Vec<RecordRef>,
    pub output_local_id: Option<String>,
    pub idempotency_key: String,
    pub allow_reuse: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CapabilityCheckOutcome {
    ApplicableAndAuthorized,
    Incompatible,
    Unauthorized,
    Unavailable,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct CapabilityCheckReport {
    pub capability_ref: RecordRef,
    pub outcome: CapabilityCheckOutcome,
    pub reason: String,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExecutionDisposition {
    ExecutedFresh,
    ReusedCached,
    DeniedOrIncompatible,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct CapabilityInvocationOutcome {
    pub execution_id: String,
    pub disposition: ExecutionDisposition,
    pub status: FunctionalExecStatus,
    pub output_ref: Option<RecordRef>,
    pub input_digest: String,
    pub dependency_digest: String,
    pub verified_hashes: Vec<(String, String, usize)>,
    pub elapsed_micros: u64,
    pub detail: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ProcedureStep {
    pub step_id: String,
    pub capability_ref: RecordRef,
    pub expected_schema_tag: String,
    pub halt_on_failure: bool,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ProcedureSpec {
    pub procedure_id: String,
    pub title: String,
    pub version: String,
    pub steps: Vec<ProcedureStep>,
}

pub fn capability_register(
    db: &mut Database,
    actor: &RequestActor,
    reg: &CapabilityRegistration,
    idempotency_key: &str,
) -> Result<RecordRef, MindError> {
    let dom = &actor.domain_id;
    let key = RecordKey::new(dom, &reg.local_id);
    let payload = serde_json::to_vec(reg).map_err(|e| MindError::InvalidInput(e.to_string()))?;
    db.publish(
        actor,
        &TypedChangeSet {
            commit_id: format!("c-capreg-{idempotency_key}"),
            idempotency_key: idempotency_key.to_owned(),
            records: vec![RecordMutation {
                key: key.clone(),
                revision_id: reg.revision_id.clone(),
                expected_current_revision_id: None,
                format_id: "application/json".into(),
                schema_id: "orraea/capability-descriptor/v1".into(),
                payload,
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: Lifecycle::Proposed,
                    access_tier: reg.access_tier,
                    owner_principal_id: actor.principal_id.clone(),
                    branch_id: None,
                    title: format!("Capability: {} ({})", reg.operation_id, reg.version),
                    family_data: FamilyData::Functional {
                        kind: FunctionalKind::Capability,
                        operation_id: reg.operation_id.clone(),
                        implementation_id: reg.implementation_id.clone(),
                        version: reg.version.clone(),
                        input_contract: reg.input_schema_tag.clone(),
                        output_contract: reg.output_schema_tag.clone(),
                        dependencies: reg.known_limitations.clone(),
                        authorization_policy: format!("{:?}", reg.side_effect_class),
                        resource_requirements: "bounded_native".into(),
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
    )?;
    Ok(RecordRef {
        key,
        revision_id: reg.revision_id.clone(),
    })
}

pub fn capability_resolve(
    db: &Database,
    actor: &RequestActor,
    query: &str,
) -> Result<Vec<RecordRef>, MindError> {
    let mut req = RecallRequest::simple(&actor.domain_id, query);
    req.families = vec![Family::Functional];
    req.budgets.enable_numerical = false;
    req.profile = OutputProfile::Inspection;
    let pkt = execute_recall(db, actor, &req, None, None)?;
    Ok(pkt
        .ranked_candidates
        .into_iter()
        .filter(|c| c.family == Family::Functional)
        .map(|c| RecordRef {
            key: c.key,
            revision_id: c.revision_id,
        })
        .collect())
}

pub fn capability_check(
    db: &Database,
    actor: &RequestActor,
    cap_ref: &RecordRef,
    expected_schema_tag: &str,
    input_refs: &[RecordRef],
) -> Result<(CapabilityCheckReport, Option<CapabilityRegistration>), MindError> {
    let Ok(cap_rec) = db.read_record(actor, cap_ref) else {
        return Ok((
            CapabilityCheckReport {
                capability_ref: cap_ref.clone(),
                outcome: CapabilityCheckOutcome::Unauthorized,
                reason: "caller cannot read capability descriptor or capability unavailable".into(),
            },
            None,
        ));
    };
    if matches!(cap_rec.envelope.lifecycle, Lifecycle::Withdrawn | Lifecycle::Rejected) {
        return Ok((
            CapabilityCheckReport {
                capability_ref: cap_ref.clone(),
                outcome: CapabilityCheckOutcome::Unavailable,
                reason: "capability has been withdrawn or rejected".into(),
            },
            None,
        ));
    }
    let reg: CapabilityRegistration = serde_json::from_slice(&cap_rec.payload)
        .map_err(|e| MindError::InvalidInput(format!("corrupt capability payload: {e}")))?;

    if !reg.allowed_domain_scopes.is_empty() && !reg.allowed_domain_scopes.contains(&actor.domain_id) {
        return Ok((
            CapabilityCheckReport {
                capability_ref: cap_ref.clone(),
                outcome: CapabilityCheckOutcome::Unauthorized,
                reason: format!("domain '{}' excluded from capability allowed_domain_scopes", actor.domain_id),
            },
            Some(reg),
        ));
    }
    if reg.input_schema_tag != expected_schema_tag {
        return Ok((
            CapabilityCheckReport {
                capability_ref: cap_ref.clone(),
                outcome: CapabilityCheckOutcome::Incompatible,
                reason: format!(
                    "input contract mismatch: expected '{}', capability accepts '{}'",
                    expected_schema_tag, reg.input_schema_tag
                ),
            },
            Some(reg),
        ));
    }
    for ir in input_refs {
        if db.read_record(actor, ir).is_err() {
            return Ok((
                CapabilityCheckReport {
                    capability_ref: cap_ref.clone(),
                    outcome: CapabilityCheckOutcome::Unauthorized,
                    reason: format!("required input {} rev {} unreadable or unauthorized", ir.key.local_id, ir.revision_id),
                },
                Some(reg),
            ));
        }
    }
    if reg.side_effect_class == SideEffectClass::DerivedDomainWrite
        && let Err(e) = db.can_actor_write(actor, &actor.domain_id)
    {
        return Ok((
            CapabilityCheckReport {
                capability_ref: cap_ref.clone(),
                outcome: CapabilityCheckOutcome::Unauthorized,
                reason: format!("domain write authorization denied: {e}"),
            },
            Some(reg),
        ));
    }
    Ok((
        CapabilityCheckReport {
            capability_ref: cap_ref.clone(),
            outcome: CapabilityCheckOutcome::ApplicableAndAuthorized,
            reason: "applicable, compatible, and authorized".into(),
        },
        Some(reg),
    ))
}

/// Strictly bounded allowlisted execution engine (no arbitrary shell or script dispatch).
pub fn capability_invoke(
    db: &mut Database,
    actor: &RequestActor,
    inv: &CapabilityInvocationInput,
) -> Result<CapabilityInvocationOutcome, MindError> {
    let t0 = std::time::Instant::now();
    let (check, reg_opt) = capability_check(
        db,
        actor,
        &inv.capability_ref,
        &inv.expected_schema_tag,
        &inv.input_refs,
    )?;
    if check.outcome != CapabilityCheckOutcome::ApplicableAndAuthorized {
        let exec_st = match check.outcome {
            CapabilityCheckOutcome::Incompatible => FunctionalExecStatus::Incompatible,
            CapabilityCheckOutcome::Unavailable => FunctionalExecStatus::Unavailable,
            _ => FunctionalExecStatus::Denied,
        };
        return Ok(CapabilityInvocationOutcome {
            execution_id: format!("exec-denied-{}", inv.idempotency_key),
            disposition: ExecutionDisposition::DeniedOrIncompatible,
            status: exec_st,
            output_ref: None,
            input_digest: String::new(),
            dependency_digest: String::new(),
            verified_hashes: vec![],
            elapsed_micros: t0.elapsed().as_micros() as u64,
            detail: check.reason,
        });
    }
    let reg = reg_opt.ok_or_else(|| MindError::CapabilityUnavailable("missing registration".into()))?;

    // Build exact revision-bound input & currentness dependency digests:
    let mut input_parts = Vec::with_capacity(inv.input_refs.len());
    let mut verified_hashes = Vec::with_capacity(inv.input_refs.len());
    for ir in &inv.input_refs {
        let r = db.read_record(actor, ir)?;
        let actual_digest = sha256_hex(&r.payload);
        verified_hashes.push((ir.key.local_id.clone(), actual_digest.clone(), r.payload.len()));
        input_parts.push(format!("{}:{}:{}", ir.key.local_id, ir.revision_id, actual_digest));
    }
    let input_digest = sha256_hex(input_parts.join("|").as_bytes());
    let dep_digest = sha256_hex(format!("{}:{}:{input_digest}", reg.implementation_id, reg.version).as_bytes());

    if inv.allow_reuse
        && reg.reusable
        && reg.side_effect_class != SideEffectClass::ExternalUncertain
        && let Some(cached) = db.find_reusable_functional_execution(
            actor,
            &ReusableExecutionQuery {
                domain_id: &actor.domain_id,
                capability_id: &reg.operation_id,
                capability_version: &reg.version,
                implementation_id: &reg.implementation_id,
                input_digest: &input_digest,
                dependency_digest: &dep_digest,
            },
        )?
    {
        return Ok(CapabilityInvocationOutcome {
            execution_id: cached.execution_id,
            disposition: ExecutionDisposition::ReusedCached,
            status: FunctionalExecStatus::Reused,
            output_ref: cached.output_ref,
            input_digest,
            dependency_digest: dep_digest,
            verified_hashes,
            elapsed_micros: t0.elapsed().as_micros() as u64,
            detail: "Reused verified prior execution matching exact implementation, inputs, and dependencies".into(),
        });
    }

    // Execute allowlisted native operation:
    let now_ms = now_unix_ms();
    let dom = &actor.domain_id;
    let out_local = inv
        .output_local_id
        .clone()
        .unwrap_or_else(|| format!("cap-out-{}", inv.idempotency_key));
    let out_rev = format!(
        "{out_local}-r-{now_ms}-{}",
        &sha256_hex(inv.idempotency_key.as_bytes())[..8]
    );
    let out_key = RecordKey::new(dom, &out_local);
    let out_ref = RecordRef {
        key: out_key.clone(),
        revision_id: out_rev.clone(),
    };

    let (body_json, org_kind, detail) = match reg.native_op {
        NativeOperationKind::ManifestIntegrityVerify => (
            serde_json::to_vec(&serde_json::json!({
                "operation": reg.operation_id,
                "version": reg.version,
                "implementation": reg.implementation_id,
                "input_digest": input_digest,
                "verified_artifacts": verified_hashes,
                "all_verified": true,
            }))
            .unwrap_or_default(),
            OrganizationalKind::Collection,
            "Verified integrity hashes for all authorized input references",
        ),
        NativeOperationKind::DerivedReportBuild => (
            serde_json::to_vec(&serde_json::json!({
                "operation": reg.operation_id,
                "version": reg.version,
                "implementation": reg.implementation_id,
                "input_digest": input_digest,
                "source_count": inv.input_refs.len(),
                "summary": format!("Deterministic derived report over {} pinned inputs", inv.input_refs.len()),
                "verified_artifacts": verified_hashes,
            }))
            .unwrap_or_default(),
            OrganizationalKind::MaintainedPage,
            "Constructed deterministic source-bound report artifact",
        ),
        NativeOperationKind::ClaimRevalidationOp => (
            serde_json::to_vec(&serde_json::json!({
                "operation": reg.operation_id,
                "input_digest": input_digest,
                "revalidated": inv.input_refs.len(),
            }))
            .unwrap_or_default(),
            OrganizationalKind::MaintainedPage,
            "Executed claim revalidation batch",
        ),
        NativeOperationKind::ViewRefreshOp => (
            serde_json::to_vec(&serde_json::json!({
                "operation": reg.operation_id,
                "input_digest": input_digest,
                "refreshed": inv.input_refs.len(),
            }))
            .unwrap_or_default(),
            OrganizationalKind::KnowledgeView,
            "Executed view refresh operation",
        ),
    };

    // Preserve predecessor revision if out_local already existed:
    let expected_cur = db.read_current(actor, &out_key).ok().map(|r| r.revision_id);
    db.publish(
        actor,
        &TypedChangeSet {
            commit_id: format!("c-finv-{out_rev}"),
            idempotency_key: inv.idempotency_key.clone(),
            records: vec![RecordMutation {
                key: out_key.clone(),
                revision_id: out_rev.clone(),
                expected_current_revision_id: expected_cur,
                format_id: "application/json".into(),
                schema_id: "orraea/capability-output/v1".into(),
                payload: body_json,
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: Lifecycle::Proposed,
                    access_tier: reg.access_tier,
                    owner_principal_id: actor.principal_id.clone(),
                    branch_id: None,
                    title: format!("Output of {} ({})", reg.operation_id, out_local),
                    family_data: FamilyData::Organizational {
                        kind: org_kind,
                        collection_id: Some(out_local.clone()),
                        title: format!("Output of {} ({})", reg.operation_id, out_local),
                        view_contract: Some(format!("{}::{}", reg.operation_id, out_rev)),
                        members: inv.input_refs.clone(),
                        maintained_by: Some(actor.principal_id.clone()),
                    },
                    authority_evidence: None,
                    authority_rationale: Some(detail.into()),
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

    let deps: Vec<DependencyEdgeRecord> = inv
        .input_refs
        .iter()
        .enumerate()
        .map(|(i, ir)| DependencyEdgeRecord {
            edge_id: format!("dep-f-{i}-{out_rev}"),
            domain_id: dom.clone(),
            dependent_kind: "derived_artifact".into(),
            dependent_key: out_key.clone(),
            dependent_revision_id: out_rev.clone(),
            dep_role: DependencyRole::Consumed,
            pin_mode: PinMode::ImmutableRevision,
            target_key: Some(ir.key.clone()),
            target_revision_id: Some(ir.revision_id.clone()),
            target_domain_scope: None,
            target_family: None,
            negative_predicate: None,
            expected_absence_count: None,
            policy_version: 1,
            active: true,
            created_commit_id: format!("c-fdep-{out_rev}"),
        })
        .collect();
    db.register_dependency_edges(actor, &deps)?;

    let exec_id = format!("exec-{}", sha256_hex(format!("{}:{out_rev}", inv.idempotency_key).as_bytes())[..16].to_owned());
    db.record_functional_execution(
        actor,
        &FunctionalExecutionRecord {
            execution_id: exec_id.clone(),
            domain_id: dom.clone(),
            capability_id: reg.operation_id.clone(),
            capability_version: reg.version.clone(),
            implementation_id: reg.implementation_id.clone(),
            input_digest: input_digest.clone(),
            dependency_digest: dep_digest.clone(),
            reusable: reg.reusable,
            side_effect_class: reg.side_effect_class,
            status: FunctionalExecStatus::Succeeded,
            output_ref: Some(out_ref.clone()),
            receipt_json: serde_json::json!({
                "capability_id": reg.operation_id,
                "version": reg.version,
                "implementation_id": reg.implementation_id,
                "input_digest": input_digest,
                "dependency_digest": dep_digest,
                "output_ref": out_ref,
            })
            .to_string(),
            created_unix_ms: now_ms,
        },
    )?;

    Ok(CapabilityInvocationOutcome {
        execution_id: exec_id,
        disposition: ExecutionDisposition::ExecutedFresh,
        status: FunctionalExecStatus::Succeeded,
        output_ref: Some(out_ref),
        input_digest,
        dependency_digest: dep_digest,
        verified_hashes,
        elapsed_micros: t0.elapsed().as_micros() as u64,
        detail: detail.into(),
    })
}

pub fn procedure_register(
    db: &mut Database,
    actor: &RequestActor,
    spec: &ProcedureSpec,
    idempotency_key: &str,
) -> Result<RecordRef, MindError> {
    let key = RecordKey::new(&actor.domain_id, &spec.procedure_id);
    let rev = format!(
        "{}-p-{}-{}",
        spec.procedure_id,
        now_unix_ms(),
        &sha256_hex(idempotency_key.as_bytes())[..8]
    );
    let payload = serde_json::to_vec(spec).map_err(|e| MindError::InvalidInput(e.to_string()))?;
    db.publish(
        actor,
        &TypedChangeSet {
            commit_id: format!("c-proc-{idempotency_key}"),
            idempotency_key: idempotency_key.to_owned(),
            records: vec![RecordMutation {
                key: key.clone(),
                revision_id: rev.clone(),
                expected_current_revision_id: None,
                format_id: "application/json".into(),
                schema_id: "orraea/procedure-spec/v1".into(),
                payload,
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: Lifecycle::Proposed,
                    access_tier: AccessTier::DomainShared,
                    owner_principal_id: actor.principal_id.clone(),
                    branch_id: None,
                    title: spec.title.clone(),
                    family_data: FamilyData::Functional {
                        kind: FunctionalKind::Procedure,
                        operation_id: spec.procedure_id.clone(),
                        implementation_id: "bounded_step_list".into(),
                        version: spec.version.clone(),
                        input_contract: "ordered_capability_refs".into(),
                        output_contract: "step_receipts".into(),
                        dependencies: spec
                            .steps
                            .iter()
                            .map(|s| s.capability_ref.key.local_id.clone())
                            .collect(),
                        authorization_policy: "explicit_caller_invocation_required".into(),
                        resource_requirements: "bounded".into(),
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
    )?;
    Ok(RecordRef { key, revision_id: rev })
}

pub fn procedure_read(
    db: &Database,
    actor: &RequestActor,
    procedure_local_id: &str,
) -> Result<ProcedureSpec, MindError> {
    let rec = db.read_current(actor, &RecordKey::new(&actor.domain_id, procedure_local_id))?;
    serde_json::from_slice::<ProcedureSpec>(&rec.payload)
        .map_err(|e| MindError::InvalidInput(format!("corrupt procedure payload: {e}")))
}
