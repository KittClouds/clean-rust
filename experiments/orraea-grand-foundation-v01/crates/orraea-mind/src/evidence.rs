use std::collections::{HashMap, HashSet, VecDeque};

use orraea_foundation::{
    AccessTier, Database, DatabaseMemoryExt, DatabaseMindExt, DependencyEdgeRecord, DependencyRole,
    EpistemicKind, EvidenceKind, EvidentialState, Family, FamilyData, Lifecycle, MaintainedArtifactRecord,
    MaintenanceState, MemoryRelationInput, PinMode, RecordEnvelope, RecordKey, RecordMutation,
    RecordRef, RequestActor, TypedChangeSet,
};
use serde::{Deserialize, Serialize};

use crate::types::{MindError, now_unix_ms, sha256_hex};

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum JustificationPolarity {
    Supports,
    Opposes,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PremiseBindingInput {
    pub target: RecordRef,
    pub role: DependencyRole,
    pub pin_mode: PinMode,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct NegativeDependencySpec {
    pub scope_tag: String,
    pub target_family: Option<Family>,
    pub predicate: String,
    /// Matched substring or exact kind tag searched over authorized active records in `scope_tag`.
    pub excluded_marker: String,
    pub expected_count: i64,
    pub policy_version: i64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct JustificationGroupInput {
    pub justification_local_id: String,
    pub polarity: JustificationPolarity,
    pub access_tier: AccessTier,
    pub title: String,
    pub premises: Vec<PremiseBindingInput>,
    pub cited_claims: Vec<RecordRef>,
    pub negative_deps: Vec<NegativeDependencySpec>,
    pub rationale: String,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum NegativeAbsenceState {
    VerifiedAbsent,
    InvalidatedByRecord,
    IncompleteOrUnavailable,
    PermissionDenied,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct JustificationEvaluation {
    pub justification_ref: RecordRef,
    pub polarity: JustificationPolarity,
    pub active: bool,
    pub active_premises: usize,
    pub missing_or_withdrawn_premises: Vec<RecordRef>,
    pub negative_checks: Vec<(String, NegativeAbsenceState)>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ClaimEvaluationReport {
    pub claim_ref: RecordRef,
    pub evidential_state: EvidentialState,
    pub maintenance_state: MaintenanceState,
    pub lifecycle: Lifecycle,
    pub justification_groups: Vec<JustificationEvaluation>,
    pub affected_dependents_count: usize,
    pub input_digest: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct RevalidationReceipt {
    pub trigger_key: RecordKey,
    pub dirty_keys: Vec<RecordKey>,
    pub recomputed_claims: Vec<ClaimEvaluationReport>,
    pub stale_marked_artifacts: Vec<String>,
    pub oracle_agreement: bool,
    pub elapsed_micros: u64,
}

#[allow(clippy::too_many_arguments)]
pub fn publish_claim(
    db: &mut Database,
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
    let dom = &actor.domain_id;
    let key = RecordKey::new(dom, local_id);
    let rec_ref = RecordRef {
        key: key.clone(),
        revision_id: revision_id.to_owned(),
    };
    let digest = sha256_hex(proposition.as_bytes());
    db.publish(
        actor,
        &TypedChangeSet {
            commit_id: format!("c-claim-{idempotency_key}"),
            idempotency_key: idempotency_key.to_owned(),
            records: vec![RecordMutation {
                key: key.clone(),
                revision_id: revision_id.to_owned(),
                expected_current_revision_id: expected_current_rev.map(str::to_owned),
                format_id: "text/utf-8".into(),
                schema_id: "orraea/living-claim/v1".into(),
                payload: proposition.as_bytes().to_vec(),
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: Lifecycle::Proposed,
                    access_tier,
                    owner_principal_id: actor.principal_id.clone(),
                    branch_id: branch_id.map(str::to_owned),
                    title: proposition.to_owned(),
                    family_data: FamilyData::Epistemic {
                        kind: EpistemicKind::Claim,
                        proposition: proposition.to_owned(),
                        polarity: polarity.to_owned(),
                        layer: "living_evidence".into(),
                        holder: None,
                        confidence_millionths: None,
                        disclosure_ordinal: None,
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
    db.upsert_maintained_artifact_cas(
        actor,
        &MaintainedArtifactRecord {
            artifact_key: key.physical_id(),
            domain_id: dom.clone(),
            key,
            revision_id: revision_id.to_owned(),
            artifact_kind: "claim".into(),
            maintenance_state: MaintenanceState::Current,
            evidential_state: Some(EvidentialState::Unknown),
            stale_reason: None,
            input_digest: digest,
            access_tier,
            owner_principal_id: actor.principal_id.clone(),
            branch_id: branch_id.map(str::to_owned),
            holder_id: None,
            disclosure_ordinal: None,
            updated_unix_ms: now_unix_ms(),
            commit_id: format!("c-mclaim-{idempotency_key}"),
        },
        None,
    )?;
    Ok(rec_ref)
}

/// Attaches a disjunctive OR-of-AND justification group to an existing Claim (`Supports` or `Opposes`),
/// checking for circular `Evidential` justification cycles cleanly before persisting.
pub fn evidence_attach(
    db: &mut Database,
    actor: &RequestActor,
    claim_ref: &RecordRef,
    group: &JustificationGroupInput,
    idempotency_key: &str,
) -> Result<ClaimEvaluationReport, MindError> {
    let dom = &actor.domain_id;
    let _claim_rec = db.read_record(actor, claim_ref)?;
    if group.premises.is_empty() && group.cited_claims.is_empty() && group.negative_deps.is_empty() {
        return Err(MindError::InvalidInput(
            "justification group requires at least one premise, cited claim, or negative dependency".into(),
        ));
    }

    let j_key = RecordKey::new(dom, &group.justification_local_id);
    let j_rev = format!("{}-j-{}", group.justification_local_id, now_unix_ms());
    let j_ref = RecordRef {
        key: j_key.clone(),
        revision_id: j_rev.clone(),
    };

    // Section 16 cycle prevention on justification derivations (ordinary graph cycles stay permitted):
    for cited in &group.cited_claims {
        if cited.key == claim_ref.key {
            return Err(MindError::JustificationCycle(format!(
                "direct self-justification cycle on {}",
                claim_ref.key.local_id
            )));
        }
        if claim_reaches_target(db, actor, &cited.key, &claim_ref.key)? {
            return Err(MindError::JustificationCycle(format!(
                "transitive justification cycle: {} reaches {}",
                cited.key.local_id, claim_ref.key.local_id
            )));
        }
    }

    let mut relations = vec![MemoryRelationInput {
        relation_id: format!("rel-j-{}", sha256_hex(j_rev.as_bytes())[..16].to_owned()),
        relation_kind: match group.polarity {
            JustificationPolarity::Supports => "supports_claim",
            JustificationPolarity::Opposes => "opposes_claim",
        }
        .into(),
        from: j_ref.clone(),
        to: claim_ref.clone(),
        rationale: group.rationale.clone(),
    }];

    let group_bytes = serde_json::to_vec(group).map_err(|e| MindError::InvalidInput(e.to_string()))?;
    db.publish(
        actor,
        &TypedChangeSet {
            commit_id: format!("c-ev-{idempotency_key}"),
            idempotency_key: idempotency_key.to_owned(),
            records: vec![RecordMutation {
                key: j_key.clone(),
                revision_id: j_rev.clone(),
                expected_current_revision_id: None,
                format_id: "application/json".into(),
                schema_id: "orraea/justification-group/v1".into(),
                payload: group_bytes,
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: Lifecycle::Proposed,
                    access_tier: group.access_tier,
                    owner_principal_id: actor.principal_id.clone(),
                    branch_id: None,
                    title: group.title.clone(),
                    family_data: FamilyData::Evidential {
                        kind: EvidenceKind::Justification,
                        evidence: group
                            .premises
                            .first()
                            .map(|p| p.target.clone())
                            .or_else(|| group.cited_claims.first().cloned())
                            .unwrap_or_else(|| claim_ref.clone()),
                        proposition: Some(claim_ref.clone()),
                        role: match group.polarity {
                            JustificationPolarity::Supports => "supports",
                            JustificationPolarity::Opposes => "opposes",
                        }
                        .into(),
                        rationale: group.rationale.clone(),
                    },
                    authority_evidence: None,
                    authority_rationale: None,
                },
                source_bindings: vec![],
                temporal_coordinates: vec![],
            }],
            relations: std::mem::take(&mut relations),
            cross_domain_grants: vec![],
            external_references: vec![],
            legacy_mappings: vec![],
        },
    )?;

    // Persist durable dependency_edge rows linking Claim -> Justification -> Premises / Cited Claims / Negative Scopes:
    let mut dep_edges = vec![DependencyEdgeRecord {
        edge_id: format!("dep-c2j-{j_rev}"),
        domain_id: dom.clone(),
        dependent_kind: "claim".into(),
        dependent_key: claim_ref.key.clone(),
        dependent_revision_id: claim_ref.revision_id.clone(),
        dep_role: DependencyRole::Alternative,
        pin_mode: PinMode::CurrentHead,
        target_key: Some(j_key.clone()),
        target_revision_id: Some(j_rev.clone()),
        target_domain_scope: None,
        target_family: Some(Family::Evidential),
        negative_predicate: None,
        expected_absence_count: None,
        policy_version: 1,
        active: true,
        created_commit_id: format!("c-dep-{j_rev}"),
    }];

    for (i, p) in group.premises.iter().enumerate() {
        dep_edges.push(DependencyEdgeRecord {
            edge_id: format!("dep-j2p-{i}-{j_rev}"),
            domain_id: dom.clone(),
            dependent_kind: "justification".into(),
            dependent_key: j_key.clone(),
            dependent_revision_id: j_rev.clone(),
            dep_role: p.role,
            pin_mode: p.pin_mode,
            target_key: Some(p.target.key.clone()),
            target_revision_id: Some(p.target.revision_id.clone()),
            target_domain_scope: None,
            target_family: None,
            negative_predicate: None,
            expected_absence_count: None,
            policy_version: 1,
            active: true,
            created_commit_id: format!("c-dep-{j_rev}"),
        });
    }
    for (i, c) in group.cited_claims.iter().enumerate() {
        dep_edges.push(DependencyEdgeRecord {
            edge_id: format!("dep-j2c-{i}-{j_rev}"),
            domain_id: dom.clone(),
            dependent_kind: "justification".into(),
            dependent_key: j_key.clone(),
            dependent_revision_id: j_rev.clone(),
            dep_role: DependencyRole::Cited,
            pin_mode: PinMode::CurrentHead,
            target_key: Some(c.key.clone()),
            target_revision_id: Some(c.revision_id.clone()),
            target_domain_scope: None,
            target_family: Some(Family::Epistemic),
            negative_predicate: None,
            expected_absence_count: None,
            policy_version: 1,
            active: true,
            created_commit_id: format!("c-dep-{j_rev}"),
        });
    }
    for (i, nd) in group.negative_deps.iter().enumerate() {
        dep_edges.push(DependencyEdgeRecord {
            edge_id: format!("dep-neg-{i}-{j_rev}"),
            domain_id: dom.clone(),
            dependent_kind: "justification".into(),
            dependent_key: j_key.clone(),
            dependent_revision_id: j_rev.clone(),
            dep_role: DependencyRole::NegativeAbsence,
            pin_mode: PinMode::ScopePopulation,
            target_key: None,
            target_revision_id: None,
            target_domain_scope: Some(nd.scope_tag.clone()),
            target_family: nd.target_family,
            negative_predicate: Some(nd.predicate.clone()),
            expected_absence_count: Some(nd.expected_count),
            policy_version: nd.policy_version,
            active: true,
            created_commit_id: format!("c-dep-{j_rev}"),
        });
    }
    db.register_dependency_edges(actor, &dep_edges)?;
    claim_read_immutable(db, actor, claim_ref)
}

pub fn claim_read_immutable(
    db: &Database,
    actor: &RequestActor,
    claim_ref: &RecordRef,
) -> Result<ClaimEvaluationReport, MindError> {
    evaluate_claim_internal(db, actor, claim_ref, &mut HashSet::new())
}

pub fn claim_read(
    db: &mut Database,
    actor: &RequestActor,
    claim_ref: &RecordRef,
) -> Result<ClaimEvaluationReport, MindError> {
    let eval = evaluate_claim_internal(db, actor, claim_ref, &mut HashSet::new())?;
    let rec = db.read_record(actor, claim_ref)?;
    // Persist current maintained claim state cleanly unless read-only mismatch prevents update
    let _ = db.upsert_maintained_artifact_cas(
        actor,
        &MaintainedArtifactRecord {
            artifact_key: claim_ref.key.physical_id(),
            domain_id: actor.domain_id.clone(),
            key: claim_ref.key.clone(),
            revision_id: claim_ref.revision_id.clone(),
            artifact_kind: "claim".into(),
            maintenance_state: eval.maintenance_state,
            evidential_state: Some(eval.evidential_state),
            stale_reason: None,
            input_digest: eval.input_digest.clone(),
            access_tier: rec.envelope.access_tier,
            owner_principal_id: rec.envelope.owner_principal_id,
            branch_id: rec.envelope.branch_id,
            holder_id: None,
            disclosure_ordinal: None,
            updated_unix_ms: now_unix_ms(),
            commit_id: format!("c-eval-{}", sha256_hex(eval.input_digest.as_bytes())[..16].to_owned()),
        },
        None,
    );
    Ok(eval)
}

pub fn claim_history(
    db: &Database,
    actor: &RequestActor,
    key: &RecordKey,
) -> Result<Vec<String>, MindError> {
    Ok(db.history(actor, key)?)
}

pub fn justification_inspect(
    db: &Database,
    actor: &RequestActor,
    claim_ref: &RecordRef,
) -> Result<ClaimEvaluationReport, MindError> {
    evaluate_claim_internal(db, actor, claim_ref, &mut HashSet::new())
}

pub fn dependency_inspect(
    db: &Database,
    actor: &RequestActor,
    dependent_ref: &RecordRef,
) -> Result<Vec<DependencyEdgeRecord>, MindError> {
    Ok(db.list_dependencies_of(actor, dependent_ref)?)
}

pub fn retract_evidence(
    db: &mut Database,
    actor: &RequestActor,
    evidence_ref: &RecordRef,
    rationale: &str,
    idempotency_key: &str,
) -> Result<RevalidationReceipt, MindError> {
    let orig = db.read_record(actor, evidence_ref)?;
    let new_rev = format!(
        "{}-wd-{}-{}",
        evidence_ref.revision_id,
        now_unix_ms(),
        &sha256_hex(idempotency_key.as_bytes())[..8]
    );
    db.publish(
        actor,
        &TypedChangeSet {
            commit_id: format!("c-ret-{idempotency_key}"),
            idempotency_key: idempotency_key.to_owned(),
            records: vec![RecordMutation {
                key: evidence_ref.key.clone(),
                revision_id: new_rev.clone(),
                expected_current_revision_id: Some(evidence_ref.revision_id.clone()),
                format_id: orig.format_id,
                schema_id: orig.schema_id,
                payload: orig.payload,
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: Lifecycle::Withdrawn,
                    access_tier: orig.envelope.access_tier,
                    owner_principal_id: orig.envelope.owner_principal_id.clone(),
                    branch_id: orig.envelope.branch_id,
                    title: format!("Withdrawn: {}", orig.envelope.title),
                    family_data: orig.envelope.family_data,
                    authority_evidence: None,
                    authority_rationale: Some(rationale.to_owned()),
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
    let _ = db.mark_maintained_state(
        actor,
        &actor.domain_id,
        &evidence_ref.key.physical_id(),
        MaintenanceState::Withdrawn,
        Some(rationale),
    );
    revalidate_affected_closure(db, actor, &evidence_ref.key, None)
}

pub fn revalidate_affected_closure(
    db: &mut Database,
    actor: &RequestActor,
    trigger_key: &RecordKey,
    scope_tag_hint: Option<&str>,
) -> Result<RevalidationReceipt, MindError> {
    let t0 = std::time::Instant::now();
    let dom = &actor.domain_id;
    let mut visited_keys: HashSet<RecordKey> = HashSet::new();
    let mut queue: VecDeque<RecordKey> = VecDeque::new();
    visited_keys.insert(trigger_key.clone());
    queue.push_back(trigger_key.clone());

    if let Some(tag) = scope_tag_hint
        && let Ok(neg_edges) = db.list_negative_dependencies_for_scope(actor, dom, tag)
    {
        for e in neg_edges {
            if visited_keys.insert(e.dependent_key.clone()) {
                queue.push_back(e.dependent_key);
            }
        }
    }

    let mut dirty_keys = Vec::new();
    let mut recomputed_claims = Vec::new();
    let mut stale_marked_artifacts = Vec::new();

    while let Some(k) = queue.pop_front() {
        let rev_deps = db.list_reverse_dependents(actor, &k)?;
        for edge in rev_deps {
            if visited_keys.insert(edge.dependent_key.clone()) {
                queue.push_back(edge.dependent_key.clone());
                dirty_keys.push(edge.dependent_key.clone());
            }
            match edge.dependent_kind.as_str() {
                "claim" => {
                    let cref = RecordRef {
                        key: edge.dependent_key.clone(),
                        revision_id: edge.dependent_revision_id.clone(),
                    };
                    if let Ok(eval) = claim_read(db, actor, &cref) {
                        recomputed_claims.push(eval);
                    }
                }
                "view" | "derived_artifact" | "capability_cache" => {
                    let akey = edge.dependent_key.physical_id();
                    let _ = db.mark_maintained_state(
                        actor,
                        dom,
                        &akey,
                        MaintenanceState::Stale,
                        Some(&format!("Dependency {} changed", k.local_id)),
                    );
                    stale_marked_artifacts.push(akey);
                }
                _ => {}
            }
        }
    }

    // Verify against independent full-domain recomputation oracle (Section 14).
    let oracle_states = full_recompute_oracle(db, actor, dom)?;
    let mut oracle_agreement = true;
    for r in &recomputed_claims {
        if let Some(&o_st) = oracle_states.get(&r.claim_ref.key)
            && o_st != r.evidential_state
        {
            oracle_agreement = false;
        }
    }

    Ok(RevalidationReceipt {
        trigger_key: trigger_key.clone(),
        dirty_keys,
        recomputed_claims,
        stale_marked_artifacts,
        oracle_agreement,
        elapsed_micros: t0.elapsed().as_micros() as u64,
    })
}

pub fn full_recompute_oracle(
    db: &Database,
    actor: &RequestActor,
    domain_id: &str,
) -> Result<HashMap<RecordKey, EvidentialState>, MindError> {
    let ep_claims = db.list_records(actor, domain_id, Some(Family::Epistemic), None, 2_000)?;
    let mut map = HashMap::new();
    for s in ep_claims {
        let rr = RecordRef {
            key: s.key.clone(),
            revision_id: s.revision_id.clone(),
        };
        if let Ok(rec) = db.read_record(actor, &rr)
            && rec.schema_id == "orraea/living-claim/v1"
        {
            let eval = evaluate_claim_internal(db, actor, &rr, &mut HashSet::new())?;
            map.insert(s.key, eval.evidential_state);
        }
    }
    Ok(map)
}

fn evaluate_claim_internal(
    db: &Database,
    actor: &RequestActor,
    claim_ref: &RecordRef,
    visiting: &mut HashSet<RecordKey>,
) -> Result<ClaimEvaluationReport, MindError> {
    if !visiting.insert(claim_ref.key.clone()) {
        return Err(MindError::JustificationCycle(format!(
            "cycle encountered evaluating {}",
            claim_ref.key.local_id
        )));
    }
    let rec = db.read_record(actor, claim_ref)?;
    let mut has_support = false;
    let mut has_defeat = false;
    let mut j_evals = Vec::new();
    let mut digest_parts = vec![rec.payload_digest.clone()];

    let c_edges = db.list_dependencies_of(actor, claim_ref)?;
    for c_edge in c_edges {
        if c_edge.dep_role != DependencyRole::Alternative {
            continue;
        }
        let Some(jk) = c_edge.target_key else { continue };
        let Some(jr) = c_edge.target_revision_id else { continue };
        let j_ref = RecordRef {
            key: jk,
            revision_id: jr,
        };
        let Ok(j_rec) = db.read_record(actor, &j_ref) else {
            continue;
        };
        let Ok(group) = serde_json::from_slice::<JustificationGroupInput>(&j_rec.payload) else {
            continue;
        };
        digest_parts.push(j_rec.payload_digest.clone());

        let mut active = true;
        let mut active_premises = 0usize;
        let mut missing_or_withdrawn = Vec::new();
        let mut neg_checks = Vec::new();

        for p in &group.premises {
            if matches!(p.role, DependencyRole::Optional | DependencyRole::Retrieved | DependencyRole::Presented) {
                continue;
            }
            match db.read_record(actor, &p.target) {
                Ok(p_rec) => {
                    let withdrawn = matches!(
                        p_rec.envelope.lifecycle,
                        Lifecycle::Withdrawn | Lifecycle::Rejected
                    );
                    let cur_ok = match p.pin_mode {
                        PinMode::ImmutableRevision => !withdrawn,
                        PinMode::CurrentHead => {
                            if let Ok(cur) = db.read_current(actor, &p.target.key) {
                                !matches!(cur.envelope.lifecycle, Lifecycle::Withdrawn | Lifecycle::Rejected)
                            } else {
                                false
                            }
                        }
                        PinMode::ScopePopulation => !withdrawn,
                    };
                    if cur_ok {
                        active_premises += 1;
                        digest_parts.push(p_rec.payload_digest);
                    } else {
                        active = false;
                        missing_or_withdrawn.push(p.target.clone());
                    }
                }
                Err(_) => {
                    // Inaccessible / denied premise does NOT falsify the claim globally,
                    // it simply makes this specific justification branch non-applicable!
                    active = false;
                    missing_or_withdrawn.push(p.target.clone());
                }
            }
        }

        for cited in &group.cited_claims {
            match evaluate_claim_internal(db, actor, cited, visiting) {
                Ok(ce) => {
                    if ce.evidential_state == EvidentialState::Supported {
                        active_premises += 1;
                    } else {
                        active = false;
                        missing_or_withdrawn.push(cited.clone());
                    }
                }
                Err(_) => {
                    active = false;
                    missing_or_withdrawn.push(cited.clone());
                }
            }
        }

        for nd in &group.negative_deps {
            let st = evaluate_negative_absence(db, actor, nd);
            if st != NegativeAbsenceState::VerifiedAbsent {
                active = false;
            }
            neg_checks.push((nd.predicate.clone(), st));
        }

        if active {
            match group.polarity {
                JustificationPolarity::Supports => has_support = true,
                JustificationPolarity::Opposes => has_defeat = true,
            }
        }
        j_evals.push(JustificationEvaluation {
            justification_ref: j_ref,
            polarity: group.polarity,
            active,
            active_premises,
            missing_or_withdrawn_premises: missing_or_withdrawn,
            negative_checks: neg_checks,
        });
    }

    visiting.remove(&claim_ref.key);

    let evidential_state = match (has_support, has_defeat) {
        (true, true) => EvidentialState::BothSupportedAndRefuted,
        (true, false) => EvidentialState::Supported,
        (false, true) => EvidentialState::Refuted,
        (false, false) => EvidentialState::Unknown,
    };
    let maint = if matches!(rec.envelope.lifecycle, Lifecycle::Withdrawn | Lifecycle::Rejected) {
        MaintenanceState::Withdrawn
    } else {
        MaintenanceState::Current
    };
    let aff = db.list_reverse_dependents(actor, &claim_ref.key)?.len();
    let input_digest = sha256_hex(digest_parts.join("|").as_bytes());
    Ok(ClaimEvaluationReport {
        claim_ref: claim_ref.clone(),
        evidential_state,
        maintenance_state: maint,
        lifecycle: rec.envelope.lifecycle,
        justification_groups: j_evals,
        affected_dependents_count: aff,
        input_digest,
    })
}

pub fn evaluate_negative_absence(
    db: &Database,
    actor: &RequestActor,
    spec: &NegativeDependencySpec,
) -> NegativeAbsenceState {
    let Ok(recs) = db.list_records(actor, &actor.domain_id, spec.target_family, None, 10_000) else {
        return NegativeAbsenceState::PermissionDenied;
    };
    let mut matches = 0i64;
    let needle = spec.excluded_marker.to_lowercase();
    for sum in recs {
        let rr = RecordRef {
            key: sum.key,
            revision_id: sum.revision_id,
        };
        let Ok(rec) = db.read_record(actor, &rr) else {
            return NegativeAbsenceState::PermissionDenied;
        };
        if matches!(rec.envelope.lifecycle, Lifecycle::Withdrawn | Lifecycle::Rejected | Lifecycle::Superseded) {
            continue;
        }
        let body = String::from_utf8_lossy(&rec.payload).to_lowercase();
        let title = rec.envelope.title.to_lowercase();
        if (title.contains(&needle) || body.contains(&needle))
            && (spec.scope_tag.is_empty()
                || body.contains(&spec.scope_tag.to_lowercase())
                || title.contains(&spec.scope_tag.to_lowercase()))
        {
            matches += 1;
        }
    }
    if matches == spec.expected_count {
        NegativeAbsenceState::VerifiedAbsent
    } else {
        NegativeAbsenceState::InvalidatedByRecord
    }
}

fn claim_reaches_target(
    db: &Database,
    actor: &RequestActor,
    start: &RecordKey,
    target: &RecordKey,
) -> Result<bool, MindError> {
    let mut seen = HashSet::new();
    let mut q = VecDeque::new();
    seen.insert(start.clone());
    q.push_back(start.clone());
    while let Some(k) = q.pop_front() {
        let cur = db.read_current(actor, &k);
        let Ok(rec) = cur else { continue };
        let rref = RecordRef {
            key: rec.key,
            revision_id: rec.revision_id,
        };
        for e in db.list_dependencies_of(actor, &rref)? {
            if let Some(tk) = e.target_key {
                if &tk == target {
                    return Ok(true);
                }
                if seen.insert(tk.clone()) {
                    q.push_back(tk);
                }
            }
        }
    }
    Ok(false)
}
