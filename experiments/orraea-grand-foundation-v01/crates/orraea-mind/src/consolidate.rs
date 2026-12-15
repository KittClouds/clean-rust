use std::collections::BTreeSet;

use orraea_foundation::{
    AccessTier, Database, DatabaseMemoryExt, EpistemicKind, EvidenceKind, Family, FamilyData,
    Lifecycle, MemoryRelationInput, ObservationKind, OperationalKind, RecordEnvelope, RecordKey,
    RecordMutation, RecordRef, RequestActor, SourceBinding, SourceCoordinateKind, TemporalAxis,
    TemporalCoordinate, TemporalPrecision, TypedChangeSet,
};
use serde::{Deserialize, Serialize};

use crate::types::{MindError, now_unix_ms, sha256_hex};

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AssertionPolarity {
    Positive,
    ExplicitDenial,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AssertionModality {
    Established,
    Hypothetical,
    Quoted,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ConsolidationIntent {
    AutoCorrespondence,
    ExplicitCorrection,
    ExplicitSupersession,
    ExplicitRefinement,
    ExplicitWithdrawal,
    ForceUnresolved,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ConsolidationOutcome {
    Duplicate,
    Restatement,
    AdditionalWitness,
    NewObservation,
    Refinement,
    Supersession,
    Conflict,
    Withdrawal,
    Unresolved,
    Unavailable,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ObservationCorrespondenceKey {
    pub scope: String,
    pub identity_label: String,
    pub role: String,
    pub predicate: String,
    pub value: String,
    pub polarity: AssertionPolarity,
    pub modality: AssertionModality,
    pub branch_id: Option<String>,
    pub holder_id: Option<String>,
    pub disclosure_ordinal: Option<u64>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ObservationInput {
    pub local_id: String,
    pub title: String,
    pub statement_text: String,
    pub correspondence: ObservationCorrespondenceKey,
    pub access_tier: AccessTier,
    pub source_ref: Option<RecordRef>,
    pub source_span: Option<(u64, u64)>,
    pub witness_origin_id: String,
    pub event_valid_start_ms: Option<i64>,
    pub event_valid_end_ms: Option<i64>,
    pub observed_unix_ms: i64,
    pub recorded_unix_ms: i64,
    pub intent: ConsolidationIntent,
    pub target_ref: Option<RecordRef>,
    pub authority_evidence: Option<RecordRef>,
    pub rationale: String,
    pub idempotency_key: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ConsolidationReceipt {
    pub receipt_id: String,
    pub domain_id: String,
    pub outcome: ConsolidationOutcome,
    pub resulting_ref: Option<RecordRef>,
    pub matched_existing_refs: Vec<RecordRef>,
    pub preserved_historical_refs: Vec<RecordRef>,
    pub conflict_refs: Vec<RecordRef>,
    pub detail: String,
    pub elapsed_micros: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct StoredObsMeta {
    correspondence: ObservationCorrespondenceKey,
    statement_digest: String,
    witness_origin_id: String,
    source_ref: Option<RecordRef>,
    event_valid_start_ms: Option<i64>,
    event_valid_end_ms: Option<i64>,
    observed_unix_ms: i64,
    recorded_unix_ms: i64,
}

pub fn consolidate_observation(
    db: &mut Database,
    actor: &RequestActor,
    input: &ObservationInput,
) -> Result<ConsolidationReceipt, MindError> {
    let t0 = std::time::Instant::now();
    if actor.domain_id.is_empty() {
        return Err(MindError::InvalidInput("empty actor domain".into()));
    }
    let dom = &actor.domain_id;
    let stmt_digest = sha256_hex(input.statement_text.as_bytes());
    let now_ms = now_unix_ms();

    // 1. Validate source availability if explicitly cited; unavailable source yields Unavailable without erroring caller flow.
    if let Some(sref) = &input.source_ref
        && db.read_record(actor, sref).is_err()
    {
        return Ok(ConsolidationReceipt {
            receipt_id: format!("cons-unavail-{}", input.local_id),
            domain_id: dom.clone(),
            outcome: ConsolidationOutcome::Unavailable,
            resulting_ref: None,
            matched_existing_refs: vec![],
            preserved_historical_refs: vec![],
            conflict_refs: vec![],
            detail: format!("Cited source {} rev {} is unavailable or denied", sref.key.local_id, sref.revision_id),
            elapsed_micros: t0.elapsed().as_micros() as u64,
        });
    }

    // 2. Explicit Withdrawal preserves raw sources untouched while marking a non-destructive withdrawal record.
    if input.intent == ConsolidationIntent::ExplicitWithdrawal {
        let target = input
            .target_ref
            .clone()
            .ok_or_else(|| MindError::InvalidInput("ExplicitWithdrawal requires target_ref".into()))?;
        let orig = db.read_record(actor, &target)?;
        let rev_id = format!(
            "{}-rev-w-{}-{}",
            input.local_id,
            now_ms,
            &sha256_hex(input.idempotency_key.as_bytes())[..8]
        );
        let withdraw_rec = RecordMutation {
            key: RecordKey::new(dom, &input.local_id),
            revision_id: rev_id.clone(),
            expected_current_revision_id: None,
            format_id: "text/utf-8".into(),
            schema_id: "orraea/consolidation-withdrawal/v1".into(),
            payload: input.statement_text.as_bytes().to_vec(),
            envelope: RecordEnvelope {
                schema_version: 1,
                lifecycle: Lifecycle::Withdrawn,
                access_tier: orig.envelope.access_tier,
                owner_principal_id: actor.principal_id.clone(),
                branch_id: input.correspondence.branch_id.clone(),
                title: format!("Withdrawal: {}", input.title),
                family_data: FamilyData::Observation {
                    kind: ObservationKind::Witness,
                    subject: Some(target.clone()),
                    witness: input.source_ref.clone(),
                    value: Some(input.correspondence.value.clone()),
                    unit: None,
                    measurement_method: Some("explicit_withdrawal".into()),
                },
                authority_evidence: input.authority_evidence.clone(),
                authority_rationale: Some(input.rationale.clone()),
            },
            source_bindings: build_bindings(input, &target, "withdrawal_record"),
            temporal_coordinates: build_tcoords(input),
        };
        let rel = MemoryRelationInput {
            relation_id: format!("rel-wd-{}", sha256_hex(rev_id.as_bytes())[..16].to_owned()),
            relation_kind: "withdraws".into(),
            from: RecordRef {
                key: RecordKey::new(dom, &input.local_id),
                revision_id: rev_id.clone(),
            },
            to: target.clone(),
            rationale: input.rationale.clone(),
        };
        db.publish(
            actor,
            &TypedChangeSet {
                commit_id: format!("c-cons-{}", input.idempotency_key),
                idempotency_key: input.idempotency_key.clone(),
                records: vec![withdraw_rec],
                relations: vec![rel],
                cross_domain_grants: vec![],
                external_references: vec![],
                legacy_mappings: vec![],
            },
        )?;
        let res_ref = RecordRef {
            key: RecordKey::new(dom, &input.local_id),
            revision_id: rev_id,
        };
        persist_receipt_record(
            db,
            actor,
            dom,
            ConsolidationOutcome::Withdrawal,
            Some(&res_ref),
            std::slice::from_ref(&target),
            std::slice::from_ref(&target),
            &[],
            &input.idempotency_key,
            "Explicit non-destructive withdrawal recorded; raw source retained",
        )?;
        return Ok(ConsolidationReceipt {
            receipt_id: format!("cons-wd-{}", input.idempotency_key),
            domain_id: dom.clone(),
            outcome: ConsolidationOutcome::Withdrawal,
            resulting_ref: Some(res_ref),
            matched_existing_refs: vec![target.clone()],
            preserved_historical_refs: vec![target],
            conflict_refs: vec![],
            detail: "Explicit withdrawal recorded non-destructively".into(),
            elapsed_micros: t0.elapsed().as_micros() as u64,
        });
    }

    // 3. Quoted modality or missing referent fails closed to retained Unresolved (never forced!).
    if input.correspondence.modality == AssertionModality::Quoted
        || input.correspondence.identity_label.trim().is_empty()
        || input.correspondence.predicate.trim().is_empty()
        || input.intent == ConsolidationIntent::ForceUnresolved
    {
        let res_ref = publish_observation_record(
            db,
            actor,
            input,
            &stmt_digest,
            None,
            Lifecycle::Proposed,
            vec![],
            "unresolved_proposal",
        )?;
        persist_receipt_record(
            db,
            actor,
            dom,
            ConsolidationOutcome::Unresolved,
            Some(&res_ref),
            &[],
            &[],
            &[],
            &input.idempotency_key,
            "Retained as searchable unresolved observation without premature merge",
        )?;
        return Ok(ConsolidationReceipt {
            receipt_id: format!("cons-unres-{}", input.idempotency_key),
            domain_id: dom.clone(),
            outcome: ConsolidationOutcome::Unresolved,
            resulting_ref: Some(res_ref),
            matched_existing_refs: vec![],
            preserved_historical_refs: vec![],
            conflict_refs: vec![],
            detail: "Quoted/ambiguous observation retained as unresolved".into(),
            elapsed_micros: t0.elapsed().as_micros() as u64,
        });
    }

    // 4. Scan caller-accessible observations inside domain (never inspecting Private/Sealed records denied to caller).
    let existing_summaries = db.list_records(
        actor,
        dom,
        Some(Family::Observation),
        input.correspondence.branch_id.as_deref(),
        5_000,
    )?;
    let mut visible_existing: Vec<(RecordRef, orraea_foundation::StoredRecord, StoredObsMeta)> = Vec::new();
    for s in existing_summaries {
        let rr = RecordRef {
            key: s.key.clone(),
            revision_id: s.revision_id.clone(),
        };
        if let Ok(rec) = db.read_record(actor, &rr)
            && rec.schema_id == "orraea/consolidated-observation/v1"
            && let Ok(meta) = serde_json::from_slice::<StoredObsMeta>(&rec.payload)
        {
            visible_existing.push((rr, rec, meta));
        }
    }

    // 5. Explicit correction / supersession preserving temporal ordering rules (Section 7):
    // A late report about an earlier valid event does NOT erase or supersede a later valid state!
    if matches!(
        input.intent,
        ConsolidationIntent::ExplicitCorrection | ConsolidationIntent::ExplicitSupersession
    ) {
        let target = input
            .target_ref
            .clone()
            .ok_or_else(|| MindError::InvalidInput("Correction/Supersession requires target_ref".into()))?;
        let target_rec = db.read_record(actor, &target)?;

        // Check if another current observation on same key has LATER valid time than this report:
        let later_valid_exists = visible_existing.iter().any(|(_, rec, meta)| {
            rec.envelope.lifecycle != Lifecycle::Withdrawn
                && rec.envelope.lifecycle != Lifecycle::Superseded
                && same_subject_slot(&meta.correspondence, &input.correspondence)
                && is_strictly_later_valid(
                    (meta.event_valid_start_ms, meta.event_valid_end_ms),
                    (input.event_valid_start_ms, input.event_valid_end_ms),
                )
        });

        let (expected_rev, rel_kind, detail_msg) = if later_valid_exists {
            // Historical correction only; do not overwrite the later valid state's current slot.
            (
                None,
                "corrects_historical",
                "Late report about earlier event recorded historically without overwriting later valid state",
            )
        } else {
            // Supersede target resource cleanly via Bedrock expected_current_revision_id when revising same key,
            // or attach explicit supersedes edge when authoring derived successor resource.
            if target_rec.key.local_id == input.local_id {
                (
                    Some(target.revision_id.clone()),
                    "supersedes",
                    "Explicit supersession updated head revision cleanly while preserving history",
                )
            } else {
                (
                    None,
                    "supersedes",
                    "Explicit correction/supersession published with preserved predecessor",
                )
            }
        };

        let rev_hint = format!("{}-sup-{}", input.local_id, now_ms);
        let new_ref = publish_observation_record_with_rev(
            db,
            actor,
            input,
            &rev_hint,
            &stmt_digest,
            expected_rev,
            Lifecycle::Proposed,
            vec![MemoryRelationInput {
                relation_id: format!("rel-sup-{}", sha256_hex(rev_hint.as_bytes())[..16].to_owned()),
                relation_kind: rel_kind.into(),
                from: RecordRef {
                    key: RecordKey::new(dom, &input.local_id),
                    revision_id: rev_hint.clone(),
                },
                to: target.clone(),
                rationale: input.rationale.clone(),
            }],
            rel_kind,
        )?;
        persist_receipt_record(
            db,
            actor,
            dom,
            ConsolidationOutcome::Supersession,
            Some(&new_ref),
            std::slice::from_ref(&target),
            std::slice::from_ref(&target),
            &[],
            &input.idempotency_key,
            detail_msg,
        )?;
        return Ok(ConsolidationReceipt {
            receipt_id: format!("cons-sup-{}", input.idempotency_key),
            domain_id: dom.clone(),
            outcome: ConsolidationOutcome::Supersession,
            resulting_ref: Some(new_ref),
            matched_existing_refs: vec![target.clone()],
            preserved_historical_refs: vec![target],
            conflict_refs: vec![],
            detail: detail_msg.into(),
            elapsed_micros: t0.elapsed().as_micros() as u64,
        });
    }

    // 6. Correspondence analysis against visible observations
    for (existing_ref, _, meta) in &visible_existing {
        // Exact same source + content digest OR repeated acquisition of same witness origin + digest -> Duplicate!
        if meta.statement_digest == stmt_digest
            && meta.correspondence == input.correspondence
            && (meta.source_ref == input.source_ref || meta.witness_origin_id == input.witness_origin_id)
        {
            persist_receipt_record(
                db,
                actor,
                dom,
                ConsolidationOutcome::Duplicate,
                Some(existing_ref),
                std::slice::from_ref(existing_ref),
                &[],
                &[],
                &input.idempotency_key,
                "Exact repeated observation of existing source/witness; idempotent no-op",
            )?;
            return Ok(ConsolidationReceipt {
                receipt_id: format!("cons-dup-{}", input.idempotency_key),
                domain_id: dom.clone(),
                outcome: ConsolidationOutcome::Duplicate,
                resulting_ref: Some(existing_ref.clone()),
                matched_existing_refs: vec![existing_ref.clone()],
                preserved_historical_refs: vec![],
                conflict_refs: vec![],
                detail: "Duplicate acquisition detected; existing witness retained without inflation".into(),
                elapsed_micros: t0.elapsed().as_micros() as u64,
            });
        }
    }

    // Check independent additional witness vs restatement vs refinement vs conflict vs temporal distinct state
    let mut matched_same = Vec::new();
    let mut conflicts = Vec::new();
    let mut refinement_target = None;
    let mut prior_temporal = Vec::new();

    for (existing_ref, rec, meta) in &visible_existing {
        if rec.envelope.lifecycle == Lifecycle::Withdrawn {
            continue;
        }
        if !same_subject_slot(&meta.correspondence, &input.correspondence) {
            continue;
        }
        let overlap = intervals_overlap(
            (meta.event_valid_start_ms, meta.event_valid_end_ms),
            (input.event_valid_start_ms, input.event_valid_end_ms),
        );
        if input.intent == ConsolidationIntent::ExplicitRefinement {
            refinement_target = Some(existing_ref.clone());
            break;
        }
        if meta.correspondence.polarity == input.correspondence.polarity
            && normalize_val(&meta.correspondence.value) == normalize_val(&input.correspondence.value)
        {
            matched_same.push((existing_ref.clone(), meta.statement_digest == stmt_digest));
        } else if overlap {
            conflicts.push(existing_ref.clone());
        } else {
            prior_temporal.push(existing_ref.clone());
        }
    }

    if let Some(target) = refinement_target {
        let rev_hint = format!("{}-ref-{}", input.local_id, now_ms);
        let rel = MemoryRelationInput {
            relation_id: format!("rel-ref-{}", sha256_hex(rev_hint.as_bytes())[..16].to_owned()),
            relation_kind: "refines".into(),
            from: RecordRef {
                key: RecordKey::new(dom, &input.local_id),
                revision_id: rev_hint.clone(),
            },
            to: target.clone(),
            rationale: input.rationale.clone(),
        };
        let res_ref = publish_observation_record_with_rev(
            db,
            actor,
            input,
            &rev_hint,
            &stmt_digest,
            None,
            Lifecycle::Proposed,
            vec![rel],
            "explicit_refinement",
        )?;
        persist_receipt_record(
            db,
            actor,
            dom,
            ConsolidationOutcome::Refinement,
            Some(&res_ref),
            std::slice::from_ref(&target),
            &[],
            &[],
            &input.idempotency_key,
            "Explicit refinement linked without erasing baseline observation",
        )?;
        return Ok(ConsolidationReceipt {
            receipt_id: format!("cons-ref-{}", input.idempotency_key),
            domain_id: dom.clone(),
            outcome: ConsolidationOutcome::Refinement,
            resulting_ref: Some(res_ref),
            matched_existing_refs: vec![target],
            preserved_historical_refs: vec![],
            conflict_refs: vec![],
            detail: "Explicit refinement recorded".into(),
            elapsed_micros: t0.elapsed().as_micros() as u64,
        });
    }

    if !conflicts.is_empty() {
        let rev_hint = format!("{}-cnf-{}", input.local_id, now_ms);
        let rels: Vec<MemoryRelationInput> = conflicts
            .iter()
            .enumerate()
            .map(|(i, c)| MemoryRelationInput {
                relation_id: format!("rel-cnf-{i}-{}", sha256_hex(rev_hint.as_bytes())[..12].to_owned()),
                relation_kind: "conflicts_with".into(),
                from: RecordRef {
                    key: RecordKey::new(dom, &input.local_id),
                    revision_id: rev_hint.clone(),
                },
                to: c.clone(),
                rationale: "Incompatible assertion/polarity over overlapping interval".into(),
            })
            .collect();
        let res_ref = publish_observation_record_with_rev(
            db,
            actor,
            input,
            &rev_hint,
            &stmt_digest,
            None,
            Lifecycle::Proposed,
            rels,
            "conflicting_observation",
        )?;
        persist_receipt_record(
            db,
            actor,
            dom,
            ConsolidationOutcome::Conflict,
            Some(&res_ref),
            &[],
            &[],
            &conflicts,
            &input.idempotency_key,
            "Both conflicting observations preserved independently without forced overwrite",
        )?;
        return Ok(ConsolidationReceipt {
            receipt_id: format!("cons-cnf-{}", input.idempotency_key),
            domain_id: dom.clone(),
            outcome: ConsolidationOutcome::Conflict,
            resulting_ref: Some(res_ref),
            matched_existing_refs: vec![],
            preserved_historical_refs: vec![],
            conflict_refs: conflicts,
            detail: "Conflict recorded; both assertions retained independently".into(),
            elapsed_micros: t0.elapsed().as_micros() as u64,
        });
    }

    if !matched_same.is_empty() {
        let same_content_count = matched_same.iter().filter(|(_, eq)| *eq).count();
        let outcome = if same_content_count > 0 {
            ConsolidationOutcome::AdditionalWitness
        } else {
            ConsolidationOutcome::Restatement
        };
        let rev_hint = format!("{}-wit-{}", input.local_id, now_ms);
        let rels: Vec<MemoryRelationInput> = matched_same
            .iter()
            .enumerate()
            .map(|(i, (m, _))| MemoryRelationInput {
                relation_id: format!("rel-wit-{i}-{}", sha256_hex(rev_hint.as_bytes())[..12].to_owned()),
                relation_kind: if outcome == ConsolidationOutcome::AdditionalWitness {
                    "additional_witness_for"
                } else {
                    "restates"
                }
                .into(),
                from: RecordRef {
                    key: RecordKey::new(dom, &input.local_id),
                    revision_id: rev_hint.clone(),
                },
                to: m.clone(),
                rationale: format!("Origin {}", input.witness_origin_id),
            })
            .collect();
        let matched_refs: Vec<RecordRef> = matched_same.into_iter().map(|(r, _)| r).collect();
        let res_ref = publish_observation_record_with_rev(
            db,
            actor,
            input,
            &rev_hint,
            &stmt_digest,
            None,
            Lifecycle::Proposed,
            rels,
            if outcome == ConsolidationOutcome::AdditionalWitness {
                "independent_witness"
            } else {
                "structured_restatement"
            },
        )?;
        persist_receipt_record(
            db,
            actor,
            dom,
            outcome,
            Some(&res_ref),
            &matched_refs,
            &[],
            &[],
            &input.idempotency_key,
            "Distinct witness or restatement attached while preserving original sources",
        )?;
        return Ok(ConsolidationReceipt {
            receipt_id: format!("cons-m-{}", input.idempotency_key),
            domain_id: dom.clone(),
            outcome,
            resulting_ref: Some(res_ref),
            matched_existing_refs: matched_refs,
            preserved_historical_refs: vec![],
            conflict_refs: vec![],
            detail: format!("{outcome:?} linked with independent provenance"),
            elapsed_micros: t0.elapsed().as_micros() as u64,
        });
    }

    // Otherwise: NewObservation (including distinct valid-time transitions)
    let rev_hint = format!("{}-new-{}", input.local_id, now_ms);
    let rels: Vec<MemoryRelationInput> = prior_temporal
        .iter()
        .enumerate()
        .map(|(i, p)| MemoryRelationInput {
            relation_id: format!("rel-seq-{i}-{}", sha256_hex(rev_hint.as_bytes())[..12].to_owned()),
            relation_kind: "temporally_follows".into(),
            from: RecordRef {
                key: RecordKey::new(dom, &input.local_id),
                revision_id: rev_hint.clone(),
            },
            to: p.clone(),
            rationale: "Distinct valid-time state transition".into(),
        })
        .collect();
    let res_ref = publish_observation_record_with_rev(
        db,
        actor,
        input,
        &rev_hint,
        &stmt_digest,
        None,
        Lifecycle::Proposed,
        rels,
        "new_observation",
    )?;
    persist_receipt_record(
        db,
        actor,
        dom,
        ConsolidationOutcome::NewObservation,
        Some(&res_ref),
        &prior_temporal,
        &prior_temporal,
        &[],
        &input.idempotency_key,
        "New structured observation retained cleanly",
    )?;
    Ok(ConsolidationReceipt {
        receipt_id: format!("cons-new-{}", input.idempotency_key),
        domain_id: dom.clone(),
        outcome: ConsolidationOutcome::NewObservation,
        resulting_ref: Some(res_ref),
        matched_existing_refs: prior_temporal.clone(),
        preserved_historical_refs: prior_temporal,
        conflict_refs: vec![],
        detail: "New observation retained".into(),
        elapsed_micros: t0.elapsed().as_micros() as u64,
    })
}

pub fn inspect_consolidation(
    db: &Database,
    actor: &RequestActor,
    receipt_local_id: &str,
) -> Result<ConsolidationReceipt, MindError> {
    let rec = db.read_current(actor, &RecordKey::new(&actor.domain_id, receipt_local_id))?;
    serde_json::from_slice::<ConsolidationReceipt>(&rec.payload)
        .map_err(|e| MindError::InvalidInput(format!("corrupt consolidation receipt: {e}")))
}

#[allow(clippy::too_many_arguments)]
fn publish_observation_record(
    db: &mut Database,
    actor: &RequestActor,
    input: &ObservationInput,
    stmt_digest: &str,
    expected_rev: Option<String>,
    lifecycle: Lifecycle,
    relations: Vec<MemoryRelationInput>,
    method: &str,
) -> Result<RecordRef, MindError> {
    let rev = format!(
        "{}-r-{}-{}",
        input.local_id,
        now_unix_ms(),
        &sha256_hex(input.idempotency_key.as_bytes())[..8]
    );
    publish_observation_record_with_rev(
        db,
        actor,
        input,
        &rev,
        stmt_digest,
        expected_rev,
        lifecycle,
        relations,
        method,
    )
}

#[allow(clippy::too_many_arguments)]
fn publish_observation_record_with_rev(
    db: &mut Database,
    actor: &RequestActor,
    input: &ObservationInput,
    revision_id: &str,
    stmt_digest: &str,
    expected_rev: Option<String>,
    lifecycle: Lifecycle,
    relations: Vec<MemoryRelationInput>,
    method: &str,
) -> Result<RecordRef, MindError> {
    let dom = &actor.domain_id;
    let stored = StoredObsMeta {
        correspondence: input.correspondence.clone(),
        statement_digest: stmt_digest.to_owned(),
        witness_origin_id: input.witness_origin_id.clone(),
        source_ref: input.source_ref.clone(),
        event_valid_start_ms: input.event_valid_start_ms,
        event_valid_end_ms: input.event_valid_end_ms,
        observed_unix_ms: input.observed_unix_ms,
        recorded_unix_ms: input.recorded_unix_ms,
    };
    let payload = serde_json::to_vec(&stored).map_err(|e| MindError::InvalidInput(e.to_string()))?;
    let this_ref = RecordRef {
        key: RecordKey::new(dom, &input.local_id),
        revision_id: revision_id.to_owned(),
    };
    let mut recs = vec![RecordMutation {
        key: RecordKey::new(dom, &input.local_id),
        revision_id: revision_id.to_owned(),
        expected_current_revision_id: expected_rev,
        format_id: "application/json".into(),
        schema_id: "orraea/consolidated-observation/v1".into(),
        payload,
        envelope: RecordEnvelope {
            schema_version: 1,
            lifecycle,
            access_tier: input.access_tier,
            owner_principal_id: actor.principal_id.clone(),
            branch_id: input.correspondence.branch_id.clone(),
            title: input.title.clone(),
            family_data: FamilyData::Observation {
                kind: ObservationKind::Witness,
                subject: Some(RecordRef {
                    key: RecordKey::new(dom, format!("subj:{}", input.correspondence.identity_label)),
                    revision_id: "virtual".into(),
                }),
                witness: input.source_ref.clone(),
                value: Some(input.correspondence.value.clone()),
                unit: Some(input.correspondence.predicate.clone()),
                measurement_method: Some(method.into()),
            },
            authority_evidence: input.authority_evidence.clone(),
            authority_rationale: Some(input.rationale.clone()),
        },
        source_bindings: build_bindings(input, &this_ref, "consolidated_observation"),
        temporal_coordinates: build_tcoords(input),
    }];
    // Also mirror structured assertion as proposed Epistemic claim if value & predicate exist and not Unresolved.
    if method != "unresolved_proposal" {
        let ep_id = format!("ep:{}", input.local_id);
        let ep_key = RecordKey::new(dom, &ep_id);
        let ep_expected = db
            .get_resource(&ep_key.physical_id())
            .ok()
            .flatten()
            .map(|r| r.current_revision_id);
        let ep_rev = format!("{ep_id}-rev-{revision_id}");
        recs.push(RecordMutation {
            key: ep_key,
            revision_id: ep_rev,
            expected_current_revision_id: ep_expected,
            format_id: "text/utf-8".into(),
            schema_id: "orraea/assertion/v1".into(),
            payload: input.statement_text.as_bytes().to_vec(),
            envelope: RecordEnvelope {
                schema_version: 1,
                lifecycle,
                access_tier: input.access_tier,
                owner_principal_id: actor.principal_id.clone(),
                branch_id: input.correspondence.branch_id.clone(),
                title: format!("{} ({})", input.correspondence.identity_label, input.correspondence.predicate),
                family_data: FamilyData::Epistemic {
                    kind: if method == "conflicting_observation" {
                        EpistemicKind::Conflict
                    } else {
                        EpistemicKind::Claim
                    },
                    proposition: format!(
                        "{} {} = {}",
                        input.correspondence.identity_label,
                        input.correspondence.predicate,
                        input.correspondence.value
                    ),
                    polarity: match input.correspondence.polarity {
                        AssertionPolarity::Positive => "positive".into(),
                        AssertionPolarity::ExplicitDenial => "explicit_denial".into(),
                    },
                    layer: "proposed_observation".into(),
                    holder: input.correspondence.holder_id.clone(),
                    confidence_millionths: None,
                    disclosure_ordinal: input.correspondence.disclosure_ordinal,
                },
                authority_evidence: None,
                authority_rationale: None,
            },
            source_bindings: vec![],
            temporal_coordinates: vec![],
        });
    }
    let _ = EvidenceKind::EvidenceBinding;
    let _ = BTreeSet::<String>::new();
    db.publish(
        actor,
        &TypedChangeSet {
            commit_id: format!("c-obs-{}", input.idempotency_key),
            idempotency_key: format!("obs-{}", input.idempotency_key),
            records: recs,
            relations,
            cross_domain_grants: vec![],
            external_references: vec![],
            legacy_mappings: vec![],
        },
    )?;
    Ok(this_ref)
}

#[allow(clippy::too_many_arguments)]
fn persist_receipt_record(
    db: &mut Database,
    actor: &RequestActor,
    dom: &str,
    outcome: ConsolidationOutcome,
    resulting_ref: Option<&RecordRef>,
    matched_existing_refs: &[RecordRef],
    preserved_historical_refs: &[RecordRef],
    conflict_refs: &[RecordRef],
    idem: &str,
    detail: &str,
) -> Result<(), MindError> {
    let rc_id = format!("cons-receipt:{idem}");
    let receipt = ConsolidationReceipt {
        receipt_id: rc_id.clone(),
        domain_id: dom.to_owned(),
        outcome,
        resulting_ref: resulting_ref.cloned(),
        matched_existing_refs: matched_existing_refs.to_vec(),
        preserved_historical_refs: preserved_historical_refs.to_vec(),
        conflict_refs: conflict_refs.to_vec(),
        detail: detail.to_owned(),
        elapsed_micros: 0,
    };
    let bytes = serde_json::to_vec(&receipt).map_err(|e| MindError::InvalidInput(e.to_string()))?;
    db.publish(
        actor,
        &TypedChangeSet {
            commit_id: format!("c-rc-{idem}"),
            idempotency_key: format!("rc-{idem}"),
            records: vec![RecordMutation {
                key: RecordKey::new(dom, &rc_id),
                revision_id: format!("{rc_id}-r1"),
                expected_current_revision_id: None,
                format_id: "application/json".into(),
                schema_id: "orraea/consolidation-receipt/v1".into(),
                payload: bytes,
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: Lifecycle::Proposed,
                    access_tier: AccessTier::DomainShared,
                    owner_principal_id: actor.principal_id.clone(),
                    branch_id: None,
                    title: format!("Consolidation Receipt: {outcome:?}"),
                    family_data: FamilyData::Operational {
                        kind: OperationalKind::Receipt,
                        job_id: rc_id,
                        state: format!("{outcome:?}"),
                        watermark: None,
                        checkpoint: None,
                        receipt: resulting_ref.cloned(),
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
    )?;
    Ok(())
}

fn build_bindings(input: &ObservationInput, _target: &RecordRef, role: &str) -> Vec<SourceBinding> {
    let Some(sref) = &input.source_ref else {
        return vec![];
    };
    let (s, e) = input.source_span.unwrap_or((0, input.statement_text.len() as u64));
    vec![SourceBinding {
        binding_id: format!("sb-{}", sha256_hex(format!("{}:{}:{}", sref.key.local_id, sref.revision_id, input.idempotency_key).as_bytes())[..16].to_owned()),
        occurrence_id: input.local_id.clone(),
        source: sref.clone(),
        byte_start: s,
        byte_end: e,
        coordinate_kind: SourceCoordinateKind::Utf8Bytes,
        evidence_role: role.into(),
    }]
}

fn build_tcoords(input: &ObservationInput) -> Vec<TemporalCoordinate> {
    let mut out = Vec::new();
    if input.event_valid_start_ms.is_some() || input.event_valid_end_ms.is_some() {
        out.push(TemporalCoordinate {
            coordinate_id: format!("tc-ev-{}", input.idempotency_key),
            axis: TemporalAxis::EventValid,
            calendar_id: "gregorian".into(),
            precision: TemporalPrecision::Millisecond,
            lower_bound: input.event_valid_start_ms,
            upper_bound: input.event_valid_end_ms,
            value_label: None,
            unknown_reason: None,
            branch_id: input.correspondence.branch_id.clone(),
            disclosure_ordinal: input.correspondence.disclosure_ordinal,
        });
    }
    out.push(TemporalCoordinate {
        coordinate_id: format!("tc-obs-{}", input.idempotency_key),
        axis: TemporalAxis::Observation,
        calendar_id: "gregorian".into(),
        precision: TemporalPrecision::Millisecond,
        lower_bound: Some(input.observed_unix_ms),
        upper_bound: Some(input.observed_unix_ms),
        value_label: None,
        unknown_reason: None,
        branch_id: None,
        disclosure_ordinal: None,
    });
    out.push(TemporalCoordinate {
        coordinate_id: format!("tc-rec-{}", input.idempotency_key),
        axis: TemporalAxis::Recorded,
        calendar_id: "gregorian".into(),
        precision: TemporalPrecision::Millisecond,
        lower_bound: Some(input.recorded_unix_ms),
        upper_bound: Some(input.recorded_unix_ms),
        value_label: None,
        unknown_reason: None,
        branch_id: None,
        disclosure_ordinal: None,
    });
    out
}

fn same_subject_slot(a: &ObservationCorrespondenceKey, b: &ObservationCorrespondenceKey) -> bool {
    a.scope == b.scope
        && a.branch_id == b.branch_id
        && a.holder_id == b.holder_id
        && normalize_val(&a.identity_label) == normalize_val(&b.identity_label)
        && normalize_val(&a.role) == normalize_val(&b.role)
        && normalize_val(&a.predicate) == normalize_val(&b.predicate)
}

fn normalize_val(s: &str) -> String {
    s.split_whitespace().collect::<Vec<_>>().join(" ").to_lowercase()
}

fn intervals_overlap(a: (Option<i64>, Option<i64>), b: (Option<i64>, Option<i64>)) -> bool {
    match (a, b) {
        ((Some(a0), a1), (Some(b0), b1)) => {
            let ae = a1.unwrap_or(a0);
            let be = b1.unwrap_or(b0);
            a0 <= be && b0 <= ae
        }
        _ => true, // Unknown valid interval fails conservative -> check as potentially overlapping!
    }
}

fn is_strictly_later_valid(later: (Option<i64>, Option<i64>), earlier: (Option<i64>, Option<i64>)) -> bool {
    match (later.0, earlier.1.or(earlier.0)) {
        (Some(ls), Some(ee)) => ls > ee,
        _ => false,
    }
}
