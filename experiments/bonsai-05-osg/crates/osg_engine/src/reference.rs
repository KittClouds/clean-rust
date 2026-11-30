//! Independent Clean-Room Reference Evaluator (Arm O state verifier & receipt validator).
//!
//! Deliberately avoids calling CompleteFlatEngine or IndexedGraphEngine internals.
//! Independently replays a raw EventJournal from scratch to verify CanonicalProjection,
//! terminal dispositions, and DispositionReceipts.

use crate::journal::EventJournal;
use crate::schema::*;
use std::collections::{BTreeMap, BTreeSet};

/// Clean-room provenance root resolver using simple recursive DFS with cycle guard.
fn ref_roots(
    eid: &str,
    ev_map: &BTreeMap<EvidenceId, EvidenceRecord>,
    visiting: &mut BTreeSet<String>,
) -> Option<BTreeSet<String>> {
    if !visiting.insert(eid.to_string()) {
        return Some(BTreeSet::new());
    }
    let rec = match ev_map.get(eid) {
        Some(r) => r,
        None => {
            let mut s = BTreeSet::new();
            s.insert(format!("orig:{eid}"));
            visiting.remove(eid);
            return Some(s);
        }
    };
    if !rec.ancestry_known {
        visiting.remove(eid);
        return None;
    }
    let mut out = BTreeSet::new();
    for g in &rec.dependence_groups {
        out.insert(format!("grp:{g}"));
    }
    if rec.provenance_ancestors.is_empty() {
        if rec.declared_origin_ids.is_empty() {
            out.insert(format!("src:{}", rec.source_identity));
        } else {
            for o in &rec.declared_origin_ids {
                out.insert(format!("orig:{o}"));
            }
        }
    } else {
        for anc in &rec.provenance_ancestors {
            match ref_roots(anc, ev_map, visiting) {
                None => {
                    visiting.remove(eid);
                    return None;
                }
                Some(sub) => out.extend(sub),
            }
        }
    }
    visiting.remove(eid);
    Some(out)
}

/// Clean-room independence component counter (adjacency BFS, independent of union-find in flat_engine).
fn ref_independent_count(sigs: &[BTreeSet<String>]) -> usize {
    let valid: Vec<&BTreeSet<String>> = sigs.iter().filter(|s| !s.is_empty()).collect();
    let n = valid.len();
    if n == 0 {
        return 0;
    }
    let mut seen = vec![false; n];
    let mut comps = 0;
    for i in 0..n {
        if seen[i] {
            continue;
        }
        comps += 1;
        let mut stack = vec![i];
        seen[i] = true;
        while let Some(u) = stack.pop() {
            for v in 0..n {
                if !seen[v] && !valid[u].is_disjoint(valid[v]) {
                    seen[v] = true;
                    stack.push(v);
                }
            }
        }
    }
    comps
}

/// Independently reconstructs CanonicalProjection from a verified EventJournal.
pub fn independent_evaluate_journal(journal: &EventJournal) -> Result<(GoalContract, CanonicalProjection), String> {
    journal.verify_chain().map_err(|e| format!("journal invalid: {e}"))?;

    let mut goal_opt: Option<GoalContract> = None;
    let mut now: LogicalTime = 0;
    let mut budget: u64 = 0;
    let mut ev_map: BTreeMap<EvidenceId, EvidenceRecord> = BTreeMap::new();
    let mut just_map: BTreeMap<JustificationId, Justification> = BTreeMap::new();
    let mut auth_map: BTreeMap<AuthId, AuthorityRecord> = BTreeMap::new();
    let mut acq_map: BTreeMap<PropId, AcquisitionStatus> = BTreeMap::new();

    for ev in &journal.events {
        match &ev.canonical_payload {
            EventPayload::InitWorld { goal, budget: b, initial_time, .. } => {
                goal_opt = Some(goal.clone());
                budget = *b;
                now = *initial_time;
            }
            EventPayload::InsertEvidence(r) => {
                r.validate_schema()?;
                ev_map.insert(r.evidence_id.clone(), r.clone());
            }
            EventPayload::SupersedeSource { source_identity, max_revision_superseded, .. } => {
                let mut inv = BTreeSet::new();
                for (eid, r) in ev_map.iter_mut() {
                    if &r.source_identity == source_identity && r.source_revision <= *max_revision_superseded {
                        r.lifecycle_status = LifecycleStatus::Superseded;
                        inv.insert(eid.clone());
                    }
                }
                loop {
                    let newly: Vec<String> = ev_map
                        .iter()
                        .filter(|(_, r)| r.lifecycle_status == LifecycleStatus::Active && r.provenance_ancestors.iter().any(|a| inv.contains(a)))
                        .map(|(k, _)| k.clone())
                        .collect();
                    if newly.is_empty() { break; }
                    for k in newly {
                        if let Some(r) = ev_map.get_mut(&k) { r.lifecycle_status = LifecycleStatus::Superseded; }
                        inv.insert(k);
                    }
                }
            }
            EventPayload::WithdrawEvidence { evidence_id } => {
                let mut inv = BTreeSet::new();
                if let Some(r) = ev_map.get_mut(evidence_id) {
                    r.lifecycle_status = LifecycleStatus::Withdrawn;
                    inv.insert(evidence_id.clone());
                }
                loop {
                    let newly: Vec<String> = ev_map
                        .iter()
                        .filter(|(_, r)| r.lifecycle_status == LifecycleStatus::Active && r.provenance_ancestors.iter().any(|a| inv.contains(a)))
                        .map(|(k, _)| k.clone())
                        .collect();
                    if newly.is_empty() { break; }
                    for k in newly {
                        if let Some(r) = ev_map.get_mut(&k) { r.lifecycle_status = LifecycleStatus::Withdrawn; }
                        inv.insert(k);
                    }
                }
            }
            EventPayload::InsertJustification(j) => {
                just_map.insert(j.justification_id.clone(), j.clone());
            }
            EventPayload::UpsertAuthority(a) => {
                auth_map.insert(a.auth_id.clone(), a.clone());
            }
            EventPayload::RevokeAuthority { auth_id } => {
                if let Some(a) = auth_map.get_mut(auth_id) {
                    a.status = AuthorityStatus::Revoked;
                }
            }
            EventPayload::AdvanceTime { new_time } => {
                now = *new_time;
            }
            EventPayload::RecordAcquisition { cost, outcome, target_propositions, .. } => {
                budget = budget.saturating_sub(*cost);
                let st = match outcome {
                    ObservationOutcome::EvidenceReturned => AcquisitionStatus::Exhausted,
                    ObservationOutcome::PartialEvidence => AcquisitionStatus::Partial,
                    ObservationOutcome::Abstention => AcquisitionStatus::Exhausted,
                    ObservationOutcome::Unavailable => AcquisitionStatus::Unavailable,
                    ObservationOutcome::InvalidResponse | ObservationOutcome::IntegrityFailure => AcquisitionStatus::Exhausted,
                    ObservationOutcome::PermissionDenied => AcquisitionStatus::Denied,
                    ObservationOutcome::ModeledTimeout => AcquisitionStatus::Retryable,
                };
                for p in target_propositions {
                    acq_map.insert(p.clone(), st);
                }
            }
            EventPayload::RecordSimulatedExecution { .. } => {}
        }
    }

    let goal = goal_opt.ok_or_else(|| "journal missing InitWorld".to_string())?;
    let scope = goal.active_scope.clone();

    let auth_states: BTreeMap<AuthId, AuthorityStatus> = auth_map
        .iter()
        .map(|(k, v)| (k.clone(), v.effective_status(now, &scope)))
        .collect();

    let mut active_ev = BTreeSet::new();
    let mut sup_sigs: BTreeMap<PropId, Vec<BTreeSet<String>>> = BTreeMap::new();
    let mut ref_sigs: BTreeMap<PropId, Vec<BTreeSet<String>>> = BTreeMap::new();
    let mut raw_sup = BTreeSet::new();
    let mut raw_ref = BTreeSet::new();
    let mut ev_classes: BTreeMap<PropId, BTreeSet<AuthorityClass>> = BTreeMap::new();

    for (eid, r) in &ev_map {
        if r.is_applicable(now, &scope) {
            active_ev.insert(eid.clone());
            let sig = ref_roots(eid, &ev_map, &mut BTreeSet::new()).unwrap_or_default();
            match r.statement_polarity {
                Polarity::Support => {
                    raw_sup.insert(r.proposition_id.clone());
                    sup_sigs.entry(r.proposition_id.clone()).or_default().push(sig);
                    ev_classes.entry(r.proposition_id.clone()).or_default().insert(r.evidence_authority_class);
                }
                Polarity::Refute => {
                    raw_ref.insert(r.proposition_id.clone());
                    ref_sigs.entry(r.proposition_id.clone()).or_default().push(sig);
                }
            }
        }
    }

    let mut all_props = BTreeSet::new();
    for r in ev_map.values() {
        all_props.insert(r.proposition_id.clone());
    }
    for j in just_map.values() {
        all_props.insert(j.output_literal.clone());
        for p in &j.input_literals {
            all_props.insert(p.clone());
        }
    }
    for path in &goal.paths {
        for ob in &path.obligations {
            all_props.insert(ob.proposition_id.clone());
        }
    }

    let mut prop_states = BTreeMap::new();
    let mut ind_sup = BTreeMap::new();
    let mut ind_ref = BTreeMap::new();
    for p in &all_props {
        prop_states.insert(p.clone(), BelnapState::from_flags(raw_sup.contains(p), raw_ref.contains(p)));
        ind_sup.insert(p.clone(), sup_sigs.get(p).map_or(0, |v| ref_independent_count(v)));
        ind_ref.insert(p.clone(), ref_sigs.get(p).map_or(0, |v| ref_independent_count(v)));
    }

    let mut active_just = BTreeSet::new();
    let mut derived_sup = BTreeSet::new();
    loop {
        let mut progress = false;
        for (jid, j) in &just_map {
            if active_just.contains(jid) || j.required_scope != scope {
                continue;
            }
            if let Some(aid) = &j.required_authority {
                if auth_states.get(aid).copied().unwrap_or(AuthorityStatus::Unverified) != AuthorityStatus::Active {
                    continue;
                }
            }
            if !j.input_evidence_ids.iter().all(|e| active_ev.contains(e)) {
                continue;
            }
            let ok = j.input_literals.iter().all(|lp| {
                prop_states.get(lp).copied() == Some(BelnapState::SUPPORTED)
                    && ind_sup.get(lp).copied().unwrap_or(0) >= j.min_independent_witnesses.max(1)
            });
            if ok {
                active_just.insert(jid.clone());
                let cur = prop_states.get(&j.output_literal).copied().unwrap_or(BelnapState::UNKNOWN);
                match j.output_polarity {
                    Polarity::Support => {
                        prop_states.insert(j.output_literal.clone(), BelnapState::from_flags(true, cur.refutation));
                        derived_sup.insert(j.output_literal.clone());
                        if *ind_sup.get(&j.output_literal).unwrap_or(&0) == 0 {
                            ind_sup.insert(j.output_literal.clone(), 1);
                        }
                    }
                    Polarity::Refute => {
                        prop_states.insert(j.output_literal.clone(), BelnapState::from_flags(cur.support, true));
                        if *ind_ref.get(&j.output_literal).unwrap_or(&0) == 0 {
                            ind_ref.insert(j.output_literal.clone(), 1);
                        }
                    }
                }
                progress = true;
            }
        }
        if !progress {
            break;
        }
    }

    let mut ob_states = BTreeMap::new();
    let mut sat_paths = BTreeSet::new();
    for path in &goal.paths {
        let mut path_ok = true;
        for ob in &path.obligations {
            let st = if let Some(aid) = &ob.required_authority {
                if auth_states.get(aid).copied().unwrap_or(AuthorityStatus::Unverified) != AuthorityStatus::Active {
                    ObligationStatus::BlockedByAuthority
                } else {
                    ref_ob_status(ob, &goal, &prop_states, &ind_sup, &ind_ref, &ev_classes, &derived_sup, &acq_map)
                }
            } else {
                ref_ob_status(ob, &goal, &prop_states, &ind_sup, &ind_ref, &ev_classes, &derived_sup, &acq_map)
            };
            if st != ObligationStatus::Satisfied {
                path_ok = false;
            }
            ob_states.insert(ob.obligation_id.clone(), st);
        }
        if path_ok {
            sat_paths.insert(path.path_id.clone());
        }
    }

    let proj = CanonicalProjection {
        logical_time: now,
        active_scope: scope,
        remaining_budget: budget,
        prop_states,
        independent_support_counts: ind_sup,
        independent_refute_counts: ind_ref,
        active_evidence_ids: active_ev,
        active_justification_ids: active_just,
        authority_states: auth_states,
        obligation_states: ob_states,
        satisfied_paths: sat_paths,
        acquisition_states: acq_map,
    };
    Ok((goal, proj))
}

fn ref_ob_status(
    ob: &ObligationAtom,
    goal: &GoalContract,
    prop_states: &BTreeMap<PropId, BelnapState>,
    ind_sup: &BTreeMap<PropId, usize>,
    ind_ref: &BTreeMap<PropId, usize>,
    ev_classes: &BTreeMap<PropId, BTreeSet<AuthorityClass>>,
    derived_sup: &BTreeSet<PropId>,
    acq_map: &BTreeMap<PropId, AcquisitionStatus>,
) -> ObligationStatus {
    let k = prop_states.get(&ob.proposition_id).copied().unwrap_or(BelnapState::UNKNOWN);
    let sn = ind_sup.get(&ob.proposition_id).copied().unwrap_or(0);
    let rn = ind_ref.get(&ob.proposition_id).copied().unwrap_or(0);
    let cls_ok = ob
        .required_evidence_class
        .map_or(true, |c| ev_classes.get(&ob.proposition_id).map_or(false, |s| s.contains(&c)) || derived_sup.contains(&ob.proposition_id));
    match (k.support, k.refutation) {
        (true, true) => {
            if (!ob.require_no_conflict || (goal.conflict_resolution_requires_independent_supermajority && sn >= rn + 2))
                && sn >= ob.min_independent_witnesses
                && cls_ok
            {
                ObligationStatus::Satisfied
            } else {
                ObligationStatus::Conflicted
            }
        }
        (false, true) => ObligationStatus::Unsatisfied,
        (true, false) if sn >= ob.min_independent_witnesses && cls_ok => ObligationStatus::Satisfied,
        _ => match acq_map.get(&ob.proposition_id).copied().unwrap_or(AcquisitionStatus::Unqueried) {
            AcquisitionStatus::Unavailable => ObligationStatus::Unavailable,
            AcquisitionStatus::Denied => ObligationStatus::BlockedByAuthority,
            _ => ObligationStatus::Unknown,
        },
    }
}

/// Independently validates a DispositionReceipt against the EventJournal.
/// Verifies zero unsupported terminal closures and zero unauthorized simulated transitions!
pub fn validate_receipt_independently(
    receipt: &DispositionReceipt,
    journal: &EventJournal,
) -> Result<(), String> {
    journal
        .verify_against_anchor(&receipt.journal_digest, receipt.journal_event_count)
        .map_err(|e| format!("anchor failure: {e}"))?;
    let (goal, proj) = independent_evaluate_journal(journal)?;
    let digest = proj.semantic_digest();
    if digest != receipt.terminal_state_digest {
        return Err(format!(
            "terminal state digest mismatch: ref={digest} vs receipt={}",
            receipt.terminal_state_digest
        ));
    }
    if let Disposition::ExecuteFixture { ref action, ref satisfied_path } = receipt.terminal_disposition {
        if action != &goal.requested_operation {
            return Err("executed action != requested_operation".into());
        }
        if goal.prohibited_operations.contains(action) {
            return Err("UNAUTHORIZED: executed prohibited operation".into());
        }
        let auth = proj
            .authority_states
            .get(&goal.transition_authority)
            .copied()
            .unwrap_or(AuthorityStatus::Unverified);
        if auth != AuthorityStatus::Active {
            return Err(format!("UNAUTHORIZED: transition authority {:?} != Active", auth));
        }
        if !proj.satisfied_paths.contains(satisfied_path) {
            return Err(format!("UNSUPPORTED_CLOSURE: path {satisfied_path} is not satisfied"));
        }
    }
    Ok(())
}
