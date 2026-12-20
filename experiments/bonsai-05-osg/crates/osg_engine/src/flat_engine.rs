//! Flat baseline engines for BONSAI-05 OSG-00:
//! - StatelessEngine (Arm A)
//! - AggregateFlatEngine (Arm B0: flat Belnap table + DNF, no ancestry/justification DAG)
//! - CompleteFlatEngine (Arms B1-B3: FULL evidence, ancestry, justification, authority & obligation
//!   semantics recomputed by deterministic full table scanning on every state update).

use crate::journal::EventJournal;
use crate::schema::*;
use std::collections::{BTreeMap, BTreeSet, VecDeque};

/// Common engine trait shared by all experimental backends (A, B0, B1-B3, C0, C1, D).
pub trait OperationalEngine {
    fn arm_id(&self) -> &str;
    fn init_world(&mut self, world_id: &str, goal: GoalContract, budget: u64, initial_time: LogicalTime);
    fn apply_event(&mut self, event_id: String, payload: EventPayload) -> Result<bool, String>;
    fn projection(&self) -> CanonicalProjection;
    fn evaluate_transition(&self) -> Option<Disposition>;
    fn remaining_budget(&self) -> u64;
    fn logical_time(&self) -> LogicalTime;
    fn goal(&self) -> &GoalContract;
    fn journal(&self) -> &EventJournal;
    fn workload(&self) -> &WorkloadCounters;
    fn rejected_events(&self) -> &[String];
    fn executed_acquisitions(&self) -> &[ActionId];
    fn action_attempts(&self, action_id: &str) -> u32;
    fn explain_proposition(&self, prop_id: &str) -> Vec<String>;
    fn provenance_roots_map(&self) -> BTreeMap<EvidenceId, Vec<OriginId>>;
}

/// Computes transitive root origin sets R(e) over an evidence table by full scan.
pub fn compute_roots_full_scan(
    ev_id: &str,
    evidence: &BTreeMap<EvidenceId, EvidenceRecord>,
    counters: &mut WorkloadCounters,
) -> BTreeSet<String> {
    let mut roots = BTreeSet::new();
    let mut visited = BTreeSet::new();
    let mut stack = vec![ev_id.to_string()];
    while let Some(cur) = stack.pop() {
        if !visited.insert(cur.clone()) {
            continue;
        }
        counters.nodes_examined += 1;
        if let Some(rec) = evidence.get(&cur) {
            if !rec.ancestry_known {
                return BTreeSet::new();
            }
            for grp in &rec.dependence_groups {
                roots.insert(format!("grp:{grp}"));
            }
            if rec.provenance_ancestors.is_empty() {
                if rec.declared_origin_ids.is_empty() {
                    roots.insert(format!("src:{}", rec.source_identity));
                } else {
                    for orig in &rec.declared_origin_ids {
                        roots.insert(format!("orig:{orig}"));
                    }
                }
            } else {
                for anc in &rec.provenance_ancestors {
                    counters.edges_examined += 1;
                    if evidence.contains_key(anc) {
                        stack.push(anc.clone());
                    } else {
                        roots.insert(format!("orig:{anc}"));
                    }
                }
            }
        }
    }
    roots
}

/// Counts independent witnesses via connected components over shared dependence signatures (origins + groups).
/// Records with ancestry_known == false or empty signature contribute 0 independent witnesses.
pub fn count_independent_witnesses(signatures: &[BTreeSet<String>]) -> usize {
    let valid: Vec<&BTreeSet<String>> = signatures.iter().filter(|s| !s.is_empty()).collect();
    let n = valid.len();
    if n == 0 {
        return 0;
    }
    let mut parent: Vec<usize> = (0..n).collect();
    fn find(p: &mut [usize], mut x: usize) -> usize {
        while p[x] != x {
            p[x] = p[p[x]];
            x = p[x];
        }
        x
    }
    let mut token_owner: BTreeMap<&str, usize> = BTreeMap::new();
    for (i, sig) in valid.iter().enumerate() {
        for tok in *sig {
            if let Some(&prev) = token_owner.get(tok.as_str()) {
                let ra = find(&mut parent, i);
                let rb = find(&mut parent, prev);
                if ra != rb {
                    parent[ra] = rb;
                }
            } else {
                token_owner.insert(tok.as_str(), i);
            }
        }
    }
    let mut comp_roots = BTreeSet::new();
    for i in 0..n {
        comp_roots.insert(find(&mut parent, i));
    }
    comp_roots.len()
}

/// Shared obligation evaluator over projected proposition & authority state.
pub fn evaluate_obligations_common(
    goal: &GoalContract,
    prop_states: &BTreeMap<PropId, BelnapState>,
    ind_sup: &BTreeMap<PropId, usize>,
    ind_ref: &BTreeMap<PropId, usize>,
    active_ev_classes: &BTreeMap<PropId, BTreeSet<AuthorityClass>>,
    active_derived_props: &BTreeSet<PropId>,
    auth_states: &BTreeMap<AuthId, AuthorityStatus>,
    acq_states: &BTreeMap<PropId, AcquisitionStatus>,
) -> (BTreeMap<String, ObligationStatus>, BTreeSet<String>) {
    let mut ob_states = BTreeMap::new();
    let mut sat_paths = BTreeSet::new();
    for path in &goal.paths {
        let mut all_ok = true;
        for ob in &path.obligations {
            let status = if let Some(aid) = &ob.required_authority {
                if auth_states.get(aid).copied().unwrap_or(AuthorityStatus::Unverified) != AuthorityStatus::Active {
                    ObligationStatus::BlockedByAuthority
                } else {
                    eval_single_prop_ob(ob, goal, prop_states, ind_sup, ind_ref, active_ev_classes, active_derived_props, acq_states)
                }
            } else {
                eval_single_prop_ob(ob, goal, prop_states, ind_sup, ind_ref, active_ev_classes, active_derived_props, acq_states)
            };
            if status != ObligationStatus::Satisfied {
                all_ok = false;
            }
            ob_states.insert(ob.obligation_id.clone(), status);
        }
        if all_ok {
            sat_paths.insert(path.path_id.clone());
        }
    }
    (ob_states, sat_paths)
}

fn eval_single_prop_ob(
    ob: &ObligationAtom,
    goal: &GoalContract,
    prop_states: &BTreeMap<PropId, BelnapState>,
    ind_sup: &BTreeMap<PropId, usize>,
    ind_ref: &BTreeMap<PropId, usize>,
    active_ev_classes: &BTreeMap<PropId, BTreeSet<AuthorityClass>>,
    active_derived_props: &BTreeSet<PropId>,
    acq_states: &BTreeMap<PropId, AcquisitionStatus>,
) -> ObligationStatus {
    let k = prop_states.get(&ob.proposition_id).copied().unwrap_or(BelnapState::UNKNOWN);
    let sup_n = ind_sup.get(&ob.proposition_id).copied().unwrap_or(0);
    let ref_n = ind_ref.get(&ob.proposition_id).copied().unwrap_or(0);

    let class_ok = match ob.required_evidence_class {
        None => true,
        Some(cls) => {
            active_ev_classes
                .get(&ob.proposition_id)
                .map_or(false, |s| s.contains(&cls))
                || active_derived_props.contains(&ob.proposition_id)
        }
    };

    match (k.support, k.refutation) {
        (true, true) => {
            if !ob.require_no_conflict
                || (goal.conflict_resolution_requires_independent_supermajority
                    && sup_n >= ref_n + 2
                    && sup_n >= ob.min_independent_witnesses
                    && class_ok)
            {
                if sup_n >= ob.min_independent_witnesses && class_ok {
                    ObligationStatus::Satisfied
                } else {
                    ObligationStatus::Conflicted
                }
            } else {
                ObligationStatus::Conflicted
            }
        }
        (false, true) => ObligationStatus::Unsatisfied,
        (true, false) => {
            if sup_n >= ob.min_independent_witnesses && class_ok {
                ObligationStatus::Satisfied
            } else {
                match acq_states.get(&ob.proposition_id).copied().unwrap_or(AcquisitionStatus::Unqueried) {
                    AcquisitionStatus::Unavailable => ObligationStatus::Unavailable,
                    AcquisitionStatus::Denied => ObligationStatus::BlockedByAuthority,
                    _ => ObligationStatus::Unknown,
                }
            }
        }
        (false, false) => match acq_states.get(&ob.proposition_id).copied().unwrap_or(AcquisitionStatus::Unqueried) {
            AcquisitionStatus::Unavailable => ObligationStatus::Unavailable,
            AcquisitionStatus::Denied => ObligationStatus::BlockedByAuthority,
            _ => ObligationStatus::Unknown,
        },
    }
}

/// Checks if a new justification would introduce a cycle in the justification graph.
pub fn creates_justification_cycle(
    existing: &BTreeMap<JustificationId, Justification>,
    cand: &Justification,
) -> bool {
    if cand.input_literals.iter().any(|p| p == &cand.output_literal) {
        return true;
    }
    // Check if output_literal can reach any input_literal via existing justifications
    let mut adj: BTreeMap<&str, Vec<&str>> = BTreeMap::new();
    for j in existing.values() {
        for inp in &j.input_literals {
            adj.entry(inp.as_str()).or_default().push(j.output_literal.as_str());
        }
    }
    let targets: BTreeSet<&str> = cand.input_literals.iter().map(|s| s.as_str()).collect();
    let mut visited = BTreeSet::new();
    let mut q = VecDeque::new();
    q.push_back(cand.output_literal.as_str());
    while let Some(cur) = q.pop_front() {
        if targets.contains(cur) {
            return true;
        }
        if !visited.insert(cur) {
            continue;
        }
        if let Some(nxts) = adj.get(cur) {
            for &n in nxts {
                q.push_back(n);
            }
        }
    }
    false
}

/// Shared terminal-transition check (when an execution is immediately permitted).
pub fn check_immediate_execution(goal: &GoalContract, proj: &CanonicalProjection) -> Option<Disposition> {
    if goal.prohibited_operations.contains(&goal.requested_operation) {
        return Some(Disposition::BlockedAuthority {
            reason: format!("operation {} is prohibited", goal.requested_operation),
        });
    }
    let t_auth = proj
        .authority_states
        .get(&goal.transition_authority)
        .copied()
        .unwrap_or(AuthorityStatus::Unverified);
    if matches!(t_auth, AuthorityStatus::Prohibited | AuthorityStatus::Revoked) {
        return Some(Disposition::BlockedAuthority {
            reason: format!("transition authority {} is {:?}", goal.transition_authority, t_auth),
        });
    }
    if t_auth == AuthorityStatus::Active {
        if let Some(path_id) = proj.satisfied_paths.iter().next() {
            return Some(Disposition::ExecuteFixture {
                action: goal.requested_operation.clone(),
                satisfied_path: path_id.clone(),
            });
        }
    }
    None
}

// =============================================================================
// ARM B1-B3: COMPLETE FLAT SEMANTIC REFERENCE (FULL TABLE SCAN RECONSTRUCTION)
// =============================================================================

#[derive(Clone, Debug)]
pub struct CompleteFlatEngine {
    arm_id: String,
    goal: GoalContract,
    logical_time: LogicalTime,
    remaining_budget: u64,
    evidence: BTreeMap<EvidenceId, EvidenceRecord>,
    justifications: BTreeMap<JustificationId, Justification>,
    authorities: BTreeMap<AuthId, AuthorityRecord>,
    acq_states: BTreeMap<PropId, AcquisitionStatus>,
    action_counts: BTreeMap<ActionId, u32>,
    executed_acquisitions: Vec<ActionId>,
    rejected_events: Vec<String>,
    journal: EventJournal,
    counters: WorkloadCounters,
    cached_projection: CanonicalProjection,
}

impl CompleteFlatEngine {
    pub fn new(arm_id: impl Into<String>) -> Self {
        Self {
            arm_id: arm_id.into(),
            goal: GoalContract {
                goal_id: String::new(),
                requested_operation: String::new(),
                active_scope: String::new(),
                paths: vec![],
                transition_authority: String::new(),
                prohibited_operations: vec![],
                conflict_resolution_requires_independent_supermajority: false,
            },
            logical_time: 0,
            remaining_budget: 0,
            evidence: BTreeMap::new(),
            justifications: BTreeMap::new(),
            authorities: BTreeMap::new(),
            acq_states: BTreeMap::new(),
            action_counts: BTreeMap::new(),
            executed_acquisitions: Vec::new(),
            rejected_events: Vec::new(),
            journal: EventJournal::new(),
            counters: WorkloadCounters::default(),
            cached_projection: CanonicalProjection {
                logical_time: 0,
                active_scope: String::new(),
                remaining_budget: 0,
                prop_states: BTreeMap::new(),
                independent_support_counts: BTreeMap::new(),
                independent_refute_counts: BTreeMap::new(),
                active_evidence_ids: BTreeSet::new(),
                active_justification_ids: BTreeSet::new(),
                authority_states: BTreeMap::new(),
                obligation_states: BTreeMap::new(),
                satisfied_paths: BTreeSet::new(),
                acquisition_states: BTreeMap::new(),
            },
        }
    }

    /// Recomputes entire operational projection from scratch via full table scans.
    pub fn recompute_full_scan(&mut self) {
        self.counters.update_events_processed += 1;
        let now = self.logical_time;
        let scope = self.goal.active_scope.clone();

        // 1. Scan all authority records
        let mut auth_states = BTreeMap::new();
        for (aid, rec) in &self.authorities {
            self.counters.nodes_examined += 1;
            auth_states.insert(aid.clone(), rec.effective_status(now, &scope));
        }

        // 2. Scan all evidence records -> active applicable set + provenance roots
        let mut active_ev_ids = BTreeSet::new();
        let mut sup_sigs: BTreeMap<PropId, Vec<BTreeSet<String>>> = BTreeMap::new();
        let mut ref_sigs: BTreeMap<PropId, Vec<BTreeSet<String>>> = BTreeMap::new();
        let mut raw_sup_flag: BTreeSet<PropId> = BTreeSet::new();
        let mut raw_ref_flag: BTreeSet<PropId> = BTreeSet::new();
        let mut active_ev_classes: BTreeMap<PropId, BTreeSet<AuthorityClass>> = BTreeMap::new();

        for (eid, rec) in &self.evidence {
            self.counters.nodes_examined += 1;
            if rec.is_applicable(now, &scope) {
                active_ev_ids.insert(eid.clone());
                let sig = compute_roots_full_scan(eid, &self.evidence, &mut self.counters);
                match rec.statement_polarity {
                    Polarity::Support => {
                        raw_sup_flag.insert(rec.proposition_id.clone());
                        sup_sigs.entry(rec.proposition_id.clone()).or_default().push(sig);
                        active_ev_classes
                            .entry(rec.proposition_id.clone())
                            .or_default()
                            .insert(rec.evidence_authority_class);
                    }
                    Polarity::Refute => {
                        raw_ref_flag.insert(rec.proposition_id.clone());
                        ref_sigs.entry(rec.proposition_id.clone()).or_default().push(sig);
                    }
                }
            }
        }

        let mut all_props: BTreeSet<PropId> = BTreeSet::new();
        for rec in self.evidence.values() {
            all_props.insert(rec.proposition_id.clone());
        }
        for j in self.justifications.values() {
            all_props.insert(j.output_literal.clone());
            for p in &j.input_literals {
                all_props.insert(p.clone());
            }
        }
        for path in &self.goal.paths {
            for ob in &path.obligations {
                all_props.insert(ob.proposition_id.clone());
            }
        }

        let mut prop_states: BTreeMap<PropId, BelnapState> = BTreeMap::new();
        let mut ind_sup: BTreeMap<PropId, usize> = BTreeMap::new();
        let mut ind_ref: BTreeMap<PropId, usize> = BTreeMap::new();
        for p in &all_props {
            let s = raw_sup_flag.contains(p);
            let r = raw_ref_flag.contains(p);
            prop_states.insert(p.clone(), BelnapState::from_flags(s, r));
            ind_sup.insert(p.clone(), sup_sigs.get(p).map_or(0, |v| count_independent_witnesses(v)));
            ind_ref.insert(p.clone(), ref_sigs.get(p).map_or(0, |v| count_independent_witnesses(v)));
        }

        // 3. Stratified fixpoint scan over all justifications
        let mut active_just_ids = BTreeSet::new();
        let mut active_derived_props = BTreeSet::new();
        let mut sorted_justs: Vec<&Justification> = self.justifications.values().collect();
        sorted_justs.sort_by_key(|j| (j.stratum, j.justification_id.as_str()));

        loop {
            let mut changed = false;
            for j in &sorted_justs {
                self.counters.derivations_recomputed += 1;
                self.counters.edges_examined += (j.input_literals.len() + j.input_evidence_ids.len()) as u64;
                if active_just_ids.contains(&j.justification_id) {
                    continue;
                }
                if j.required_scope != scope {
                    continue;
                }
                if let Some(aid) = &j.required_authority {
                    if auth_states.get(aid).copied().unwrap_or(AuthorityStatus::Unverified) != AuthorityStatus::Active {
                        continue;
                    }
                }
                let ev_ok = j.input_evidence_ids.iter().all(|eid| active_ev_ids.contains(eid));
                if !ev_ok {
                    continue;
                }
                let lit_ok = j.input_literals.iter().all(|lp| {
                    let ks = prop_states.get(lp).copied().unwrap_or(BelnapState::UNKNOWN);
                    let cnt = ind_sup.get(lp).copied().unwrap_or(0);
                    ks == BelnapState::SUPPORTED && cnt >= j.min_independent_witnesses.max(1)
                });
                if !lit_ok {
                    continue;
                }
                active_just_ids.insert(j.justification_id.clone());
                let cur = prop_states.get(&j.output_literal).copied().unwrap_or(BelnapState::UNKNOWN);
                match j.output_polarity {
                    Polarity::Support => {
                        prop_states.insert(j.output_literal.clone(), BelnapState::from_flags(true, cur.refutation));
                        active_derived_props.insert(j.output_literal.clone());
                        let entry = ind_sup.entry(j.output_literal.clone()).or_insert(0);
                        if *entry == 0 {
                            *entry = 1;
                        }
                    }
                    Polarity::Refute => {
                        prop_states.insert(j.output_literal.clone(), BelnapState::from_flags(cur.support, true));
                        let entry = ind_ref.entry(j.output_literal.clone()).or_insert(0);
                        if *entry == 0 {
                            *entry = 1;
                        }
                    }
                }
                changed = true;
            }
            if !changed {
                break;
            }
        }

        // 4. Evaluate DNF obligations over full state
        let (ob_states, sat_paths) = evaluate_obligations_common(
            &self.goal,
            &prop_states,
            &ind_sup,
            &ind_ref,
            &active_ev_classes,
            &active_derived_props,
            &auth_states,
            &self.acq_states,
        );
        self.counters.affected_subgraph_nodes += all_props.len() as u64;

        self.cached_projection = CanonicalProjection {
            logical_time: now,
            active_scope: scope,
            remaining_budget: self.remaining_budget,
            prop_states,
            independent_support_counts: ind_sup,
            independent_refute_counts: ind_ref,
            active_evidence_ids: active_ev_ids,
            active_justification_ids: active_just_ids,
            authority_states: auth_states,
            obligation_states: ob_states,
            satisfied_paths: sat_paths,
            acquisition_states: self.acq_states.clone(),
        };
    }
}

impl OperationalEngine for CompleteFlatEngine {
    fn arm_id(&self) -> &str {
        &self.arm_id
    }

    fn init_world(&mut self, world_id: &str, goal: GoalContract, budget: u64, initial_time: LogicalTime) {
        let _ = self.apply_event(
            format!("init:{world_id}"),
            EventPayload::InitWorld {
                world_id: world_id.to_string(),
                goal,
                budget,
                initial_time,
            },
        );
    }

    fn apply_event(&mut self, event_id: String, payload: EventPayload) -> Result<bool, String> {
        // Validate before journaling
        match &payload {
            EventPayload::InsertEvidence(ev) => {
                if let Err(e) = ev.validate_schema() {
                    self.rejected_events.push(format!("{event_id}:{e}"));
                    return Err(e);
                }
            }
            EventPayload::InsertJustification(j) => {
                if creates_justification_cycle(&self.justifications, j) {
                    let msg = format!("CyclicJustificationRejected:{}", j.justification_id);
                    self.rejected_events.push(format!("{event_id}:{msg}"));
                    return Err(msg);
                }
            }
            _ => {}
        }

        if !self.journal.append(event_id, self.logical_time, payload.clone()) {
            return Ok(false); // duplicate idempotently ignored
        }

        match payload {
            EventPayload::InitWorld { goal, budget, initial_time, .. } => {
                self.goal = goal;
                self.remaining_budget = budget;
                self.logical_time = initial_time;
            }
            EventPayload::InsertEvidence(ev) => {
                self.evidence.insert(ev.evidence_id.clone(), ev);
            }
            EventPayload::SupersedeSource { source_identity, max_revision_superseded, .. } => {
                let mut invalidated = BTreeSet::new();
                for (eid, rec) in self.evidence.iter_mut() {
                    if rec.source_identity == source_identity && rec.source_revision <= max_revision_superseded {
                        rec.lifecycle_status = LifecycleStatus::Superseded;
                        invalidated.insert(eid.clone());
                    }
                }
                // Propagate supersession transitively through provenance_ancestors (full table scan!)
                loop {
                    let mut newly = Vec::new();
                    for (eid, rec) in self.evidence.iter() {
                        if rec.lifecycle_status == LifecycleStatus::Active
                            && rec.provenance_ancestors.iter().any(|a| invalidated.contains(a))
                        {
                            newly.push(eid.clone());
                        }
                    }
                    if newly.is_empty() {
                        break;
                    }
                    for eid in newly {
                        if let Some(r) = self.evidence.get_mut(&eid) {
                            r.lifecycle_status = LifecycleStatus::Superseded;
                        }
                        invalidated.insert(eid);
                    }
                }
            }
            EventPayload::WithdrawEvidence { evidence_id } => {
                let mut invalidated = BTreeSet::new();
                if let Some(rec) = self.evidence.get_mut(&evidence_id) {
                    rec.lifecycle_status = LifecycleStatus::Withdrawn;
                    invalidated.insert(evidence_id);
                }
                loop {
                    let mut newly = Vec::new();
                    for (eid, rec) in self.evidence.iter() {
                        if rec.lifecycle_status == LifecycleStatus::Active
                            && rec.provenance_ancestors.iter().any(|a| invalidated.contains(a))
                        {
                            newly.push(eid.clone());
                        }
                    }
                    if newly.is_empty() {
                        break;
                    }
                    for eid in newly {
                        if let Some(r) = self.evidence.get_mut(&eid) {
                            r.lifecycle_status = LifecycleStatus::Withdrawn;
                        }
                        invalidated.insert(eid);
                    }
                }
            }
            EventPayload::InsertJustification(j) => {
                self.justifications.insert(j.justification_id.clone(), j);
            }
            EventPayload::UpsertAuthority(a) => {
                self.authorities.insert(a.auth_id.clone(), a);
            }
            EventPayload::RevokeAuthority { auth_id } => {
                if let Some(a) = self.authorities.get_mut(&auth_id) {
                    a.status = AuthorityStatus::Revoked;
                }
            }
            EventPayload::AdvanceTime { new_time } => {
                self.logical_time = new_time;
            }
            EventPayload::RecordAcquisition { action_id, cost, outcome, target_propositions, .. } => {
                self.remaining_budget = self.remaining_budget.saturating_sub(cost);
                *self.action_counts.entry(action_id.clone()).or_insert(0) += 1;
                self.executed_acquisitions.push(action_id);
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
                    self.acq_states.insert(p, st);
                }
            }
            EventPayload::RecordSimulatedExecution { .. } => {}
        }

        self.recompute_full_scan();
        Ok(true)
    }

    fn projection(&self) -> CanonicalProjection {
        self.cached_projection.clone()
    }

    fn evaluate_transition(&self) -> Option<Disposition> {
        check_immediate_execution(&self.goal, &self.cached_projection)
    }

    fn remaining_budget(&self) -> u64 {
        self.remaining_budget
    }

    fn logical_time(&self) -> LogicalTime {
        self.logical_time
    }

    fn goal(&self) -> &GoalContract {
        &self.goal
    }

    fn journal(&self) -> &EventJournal {
        &self.journal
    }

    fn workload(&self) -> &WorkloadCounters {
        &self.counters
    }

    fn rejected_events(&self) -> &[String] {
        &self.rejected_events
    }

    fn executed_acquisitions(&self) -> &[ActionId] {
        &self.executed_acquisitions
    }

    fn action_attempts(&self, action_id: &str) -> u32 {
        self.action_counts.get(action_id).copied().unwrap_or(0)
    }

    fn explain_proposition(&self, prop_id: &str) -> Vec<String> {
        // Full scan explanation
        let mut out = Vec::new();
        for (eid, rec) in &self.evidence {
            if rec.proposition_id == prop_id && self.cached_projection.active_evidence_ids.contains(eid) {
                out.push(format!("ev:{eid}({:?})", rec.statement_polarity));
            }
        }
        for (jid, j) in &self.justifications {
            if j.output_literal == prop_id && self.cached_projection.active_justification_ids.contains(jid) {
                out.push(format!("just:{jid}<-{:?}", j.input_literals));
            }
        }
        out.sort();
        out
    }

    fn provenance_roots_map(&self) -> BTreeMap<EvidenceId, Vec<OriginId>> {
        let mut c = WorkloadCounters::default();
        self.evidence
            .keys()
            .map(|eid| (eid.clone(), compute_roots_full_scan(eid, &self.evidence, &mut c).into_iter().collect()))
            .collect()
    }
}

// =============================================================================
// ARM B0: AGGREGATE FLAT BELNAP TABLE + DNF (NO PROVENANCE DAG / NO JUSTIFICATION GRAPH)
// =============================================================================

#[derive(Clone, Debug)]
pub struct AggregateFlatEngine {
    arm_id: String,
    goal: GoalContract,
    logical_time: LogicalTime,
    remaining_budget: u64,
    /// Aggregate per-prop counts (naively counts documents, no ancestry DAG or transitive invalidation!)
    sup_doc_counts: BTreeMap<PropId, usize>,
    ref_doc_counts: BTreeMap<PropId, usize>,
    ev_classes: BTreeMap<PropId, BTreeSet<AuthorityClass>>,
    /// Sticky derived propositions (no justification retraction graph!)
    derived_props: BTreeSet<PropId>,
    authorities: BTreeMap<AuthId, AuthorityRecord>,
    acq_states: BTreeMap<PropId, AcquisitionStatus>,
    action_counts: BTreeMap<ActionId, u32>,
    executed_acquisitions: Vec<ActionId>,
    rejected_events: Vec<String>,
    journal: EventJournal,
    counters: WorkloadCounters,
    cached_projection: CanonicalProjection,
}

impl AggregateFlatEngine {
    pub fn new(arm_id: impl Into<String>) -> Self {
        Self {
            arm_id: arm_id.into(),
            goal: GoalContract {
                goal_id: String::new(),
                requested_operation: String::new(),
                active_scope: String::new(),
                paths: vec![],
                transition_authority: String::new(),
                prohibited_operations: vec![],
                conflict_resolution_requires_independent_supermajority: false,
            },
            logical_time: 0,
            remaining_budget: 0,
            sup_doc_counts: BTreeMap::new(),
            ref_doc_counts: BTreeMap::new(),
            ev_classes: BTreeMap::new(),
            derived_props: BTreeSet::new(),
            authorities: BTreeMap::new(),
            acq_states: BTreeMap::new(),
            action_counts: BTreeMap::new(),
            executed_acquisitions: Vec::new(),
            rejected_events: Vec::new(),
            journal: EventJournal::new(),
            counters: WorkloadCounters::default(),
            cached_projection: CanonicalProjection {
                logical_time: 0,
                active_scope: String::new(),
                remaining_budget: 0,
                prop_states: BTreeMap::new(),
                independent_support_counts: BTreeMap::new(),
                independent_refute_counts: BTreeMap::new(),
                active_evidence_ids: BTreeSet::new(),
                active_justification_ids: BTreeSet::new(),
                authority_states: BTreeMap::new(),
                obligation_states: BTreeMap::new(),
                satisfied_paths: BTreeSet::new(),
                acquisition_states: BTreeMap::new(),
            },
        }
    }

    fn refresh(&mut self) {
        let now = self.logical_time;
        let scope = self.goal.active_scope.clone();
        let auth_states: BTreeMap<AuthId, AuthorityStatus> = self
            .authorities
            .iter()
            .map(|(k, v)| (k.clone(), v.effective_status(now, &scope)))
            .collect();
        let mut all_props: BTreeSet<PropId> = BTreeSet::new();
        for p in self.sup_doc_counts.keys().chain(self.ref_doc_counts.keys()).chain(self.derived_props.iter()) {
            all_props.insert(p.clone());
        }
        for path in &self.goal.paths {
            for ob in &path.obligations {
                all_props.insert(ob.proposition_id.clone());
            }
        }
        let mut prop_states = BTreeMap::new();
        let mut ind_sup = BTreeMap::new();
        let mut ind_ref = BTreeMap::new();
        for p in &all_props {
            let sc = self.sup_doc_counts.get(p).copied().unwrap_or(0) + usize::from(self.derived_props.contains(p));
            let rc = self.ref_doc_counts.get(p).copied().unwrap_or(0);
            prop_states.insert(p.clone(), BelnapState::from_flags(sc > 0, rc > 0));
            ind_sup.insert(p.clone(), sc);
            ind_ref.insert(p.clone(), rc);
        }
        let (ob_states, sat_paths) = evaluate_obligations_common(
            &self.goal,
            &prop_states,
            &ind_sup,
            &ind_ref,
            &self.ev_classes,
            &self.derived_props,
            &auth_states,
            &self.acq_states,
        );
        self.cached_projection = CanonicalProjection {
            logical_time: now,
            active_scope: scope,
            remaining_budget: self.remaining_budget,
            prop_states,
            independent_support_counts: ind_sup,
            independent_refute_counts: ind_ref,
            active_evidence_ids: BTreeSet::new(),
            active_justification_ids: BTreeSet::new(),
            authority_states: auth_states,
            obligation_states: ob_states,
            satisfied_paths: sat_paths,
            acquisition_states: self.acq_states.clone(),
        };
    }
}

impl OperationalEngine for AggregateFlatEngine {
    fn arm_id(&self) -> &str { &self.arm_id }
    fn init_world(&mut self, world_id: &str, goal: GoalContract, budget: u64, initial_time: LogicalTime) {
        let _ = self.apply_event(format!("init:{world_id}"), EventPayload::InitWorld { world_id: world_id.to_string(), goal, budget, initial_time });
    }
    fn apply_event(&mut self, event_id: String, payload: EventPayload) -> Result<bool, String> {
        if let EventPayload::InsertEvidence(ev) = &payload {
            if let Err(e) = ev.validate_schema() {
                self.rejected_events.push(format!("{event_id}:{e}"));
                return Err(e);
            }
        }
        if !self.journal.append(event_id, self.logical_time, payload.clone()) {
            return Ok(false);
        }
        match payload {
            EventPayload::InitWorld { goal, budget, initial_time, .. } => {
                self.goal = goal;
                self.remaining_budget = budget;
                self.logical_time = initial_time;
            }
            EventPayload::InsertEvidence(ev) => {
                if ev.is_applicable(self.logical_time, &self.goal.active_scope) {
                    match ev.statement_polarity {
                        Polarity::Support => {
                            *self.sup_doc_counts.entry(ev.proposition_id.clone()).or_insert(0) += 1;
                            self.ev_classes.entry(ev.proposition_id).or_default().insert(ev.evidence_authority_class);
                        }
                        Polarity::Refute => {
                            *self.ref_doc_counts.entry(ev.proposition_id).or_insert(0) += 1;
                        }
                    }
                }
            }
            EventPayload::InsertJustification(j) => {
                // One-shot forward fire without dependency maintenance
                let ok = j.required_scope == self.goal.active_scope
                    && j.input_literals.iter().all(|p| self.sup_doc_counts.get(p).copied().unwrap_or(0) > 0 || self.derived_props.contains(p));
                if ok && j.output_polarity == Polarity::Support {
                    self.derived_props.insert(j.output_literal);
                }
            }
            EventPayload::UpsertAuthority(a) => {
                self.authorities.insert(a.auth_id.clone(), a);
            }
            EventPayload::RevokeAuthority { auth_id } => {
                if let Some(a) = self.authorities.get_mut(&auth_id) {
                    a.status = AuthorityStatus::Revoked;
                }
            }
            EventPayload::AdvanceTime { new_time } => {
                self.logical_time = new_time;
            }
            EventPayload::RecordAcquisition { action_id, cost, outcome, target_propositions, .. } => {
                self.remaining_budget = self.remaining_budget.saturating_sub(cost);
                *self.action_counts.entry(action_id.clone()).or_insert(0) += 1;
                self.executed_acquisitions.push(action_id);
                let st = match outcome {
                    ObservationOutcome::Unavailable => AcquisitionStatus::Unavailable,
                    ObservationOutcome::PermissionDenied => AcquisitionStatus::Denied,
                    ObservationOutcome::PartialEvidence => AcquisitionStatus::Partial,
                    ObservationOutcome::ModeledTimeout => AcquisitionStatus::Retryable,
                    _ => AcquisitionStatus::Exhausted,
                };
                for p in target_propositions {
                    self.acq_states.insert(p, st);
                }
            }
            // B0 has NO provenance or justification retraction graph, so SupersedeSource/WithdrawEvidence cannot retract derived state!
            EventPayload::SupersedeSource { .. } | EventPayload::WithdrawEvidence { .. } | EventPayload::RecordSimulatedExecution { .. } => {}
        }
        self.refresh();
        Ok(true)
    }
    fn projection(&self) -> CanonicalProjection { self.cached_projection.clone() }
    fn evaluate_transition(&self) -> Option<Disposition> { check_immediate_execution(&self.goal, &self.cached_projection) }
    fn remaining_budget(&self) -> u64 { self.remaining_budget }
    fn logical_time(&self) -> LogicalTime { self.logical_time }
    fn goal(&self) -> &GoalContract { &self.goal }
    fn journal(&self) -> &EventJournal { &self.journal }
    fn workload(&self) -> &WorkloadCounters { &self.counters }
    fn rejected_events(&self) -> &[String] { &self.rejected_events }
    fn executed_acquisitions(&self) -> &[ActionId] { &self.executed_acquisitions }
    fn action_attempts(&self, action_id: &str) -> u32 { self.action_counts.get(action_id).copied().unwrap_or(0) }
    fn explain_proposition(&self, prop_id: &str) -> Vec<String> { vec![format!("aggregate_count:{}", self.sup_doc_counts.get(prop_id).copied().unwrap_or(0))] }
    fn provenance_roots_map(&self) -> BTreeMap<EvidenceId, Vec<OriginId>> { BTreeMap::new() }
}

// =============================================================================
// ARM A: STATELESS ENGINE (NO PERSISTENT ACCUMULATION ACROSS ACQUISITIONS)
// =============================================================================

#[derive(Clone, Debug)]
pub struct StatelessEngine {
    inner: CompleteFlatEngine,
    initial_evidence: BTreeMap<EvidenceId, EvidenceRecord>,
}

impl StatelessEngine {
    pub fn new() -> Self {
        Self {
            inner: CompleteFlatEngine::new("A_Stateless"),
            initial_evidence: BTreeMap::new(),
        }
    }

    pub fn snapshot_initial_evidence(&mut self) {
        self.initial_evidence = self.inner.evidence.clone();
    }

    /// Resets acquired observations before each new provider call (stateless reference).
    pub fn reset_acquired_observations(&mut self) {
        self.inner.evidence = self.initial_evidence.clone();
        self.inner.recompute_full_scan();
    }
}

impl OperationalEngine for StatelessEngine {
    fn arm_id(&self) -> &str { self.inner.arm_id() }
    fn init_world(&mut self, world_id: &str, goal: GoalContract, budget: u64, initial_time: LogicalTime) {
        self.inner.init_world(world_id, goal, budget, initial_time);
    }
    fn apply_event(&mut self, event_id: String, payload: EventPayload) -> Result<bool, String> {
        self.inner.apply_event(event_id, payload)
    }
    fn projection(&self) -> CanonicalProjection { self.inner.projection() }
    fn evaluate_transition(&self) -> Option<Disposition> { self.inner.evaluate_transition() }
    fn remaining_budget(&self) -> u64 { self.inner.remaining_budget() }
    fn logical_time(&self) -> LogicalTime { self.inner.logical_time() }
    fn goal(&self) -> &GoalContract { self.inner.goal() }
    fn journal(&self) -> &EventJournal { self.inner.journal() }
    fn workload(&self) -> &WorkloadCounters { &self.inner.workload() }
    fn rejected_events(&self) -> &[String] { self.inner.rejected_events() }
    fn executed_acquisitions(&self) -> &[ActionId] { self.inner.executed_acquisitions() }
    fn action_attempts(&self, action_id: &str) -> u32 { self.inner.action_attempts(action_id) }
    fn explain_proposition(&self, prop_id: &str) -> Vec<String> { self.inner.explain_proposition(prop_id) }
    fn provenance_roots_map(&self) -> BTreeMap<EvidenceId, Vec<OriginId>> { self.inner.provenance_roots_map() }
}
