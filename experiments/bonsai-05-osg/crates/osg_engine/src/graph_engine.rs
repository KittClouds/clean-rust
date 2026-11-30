//! Indexed 4-Layer Operational State Graph Engine (Arms C0, C1, D).
//!
//! Maintains four explicit indexed graph layers:
//! - Layer 1 (G_E): Evidence records + source_to_ev + prop_to_ev + ancestry root cache
//! - Layer 2 (G_J): Justification graph with forward (prop/ev/auth -> justifications)
//!   and reverse (output_prop -> active justifications) adjacency indexes
//! - Layer 3 (G_O): Obligation hypergraph with prop/auth -> dependent obligations & path counters
//! - Layer 4 (G_T): Transition guard contract
//!
//! Propagates updates incrementally ONLY across the affected dirty subgraph,
//! while guaranteeing 100% canonical semantic parity with CompleteFlatEngine (Gate G4).

use crate::flat_engine::{
    check_immediate_execution, count_independent_witnesses, creates_justification_cycle,
    OperationalEngine,
};
use crate::journal::EventJournal;
use crate::schema::*;
use std::collections::{BTreeMap, BTreeSet, VecDeque};

#[derive(Clone, Debug)]
pub struct IndexedGraphEngine {
    arm_id: String,
    goal: GoalContract,
    logical_time: LogicalTime,
    remaining_budget: u64,

    // Layer 1 (G_E): Evidence & Provenance Indexes
    evidence: BTreeMap<EvidenceId, EvidenceRecord>,
    source_to_ev: BTreeMap<SourceId, BTreeSet<EvidenceId>>,
    prop_to_ev: BTreeMap<PropId, BTreeSet<EvidenceId>>,
    ancestor_to_children: BTreeMap<EvidenceId, BTreeSet<EvidenceId>>,
    root_cache: BTreeMap<EvidenceId, BTreeSet<String>>,
    active_ev_ids: BTreeSet<EvidenceId>,
    temporal_ev_ids: BTreeSet<EvidenceId>, // evidence with bounded applicable_from/until

    // Layer 2 (G_J): Justification & Derivation Indexes
    justifications: BTreeMap<JustificationId, Justification>,
    prop_to_dep_justs: BTreeMap<PropId, BTreeSet<JustificationId>>,
    ev_to_dep_justs: BTreeMap<EvidenceId, BTreeSet<JustificationId>>,
    auth_to_dep_justs: BTreeMap<AuthId, BTreeSet<JustificationId>>,
    output_to_justs: BTreeMap<PropId, BTreeSet<JustificationId>>,
    active_just_ids: BTreeSet<JustificationId>,

    // Layer 3 (G_O): Obligation Hypergraph Indexes
    obligations_by_id: BTreeMap<String, (String, ObligationAtom)>, // ob_id -> (path_id, atom)
    prop_to_obligations: BTreeMap<PropId, BTreeSet<String>>,
    auth_to_obligations: BTreeMap<AuthId, BTreeSet<String>>,
    path_to_ob_ids: BTreeMap<String, Vec<String>>,

    // Materialized Projections
    authorities: BTreeMap<AuthId, AuthorityRecord>,
    auth_states: BTreeMap<AuthId, AuthorityStatus>,
    all_props: BTreeSet<PropId>,
    prop_states: BTreeMap<PropId, BelnapState>,
    ind_sup: BTreeMap<PropId, usize>,
    ind_ref: BTreeMap<PropId, usize>,
    active_ev_classes: BTreeMap<PropId, BTreeSet<AuthorityClass>>,
    ob_states: BTreeMap<String, ObligationStatus>,
    sat_paths: BTreeSet<String>,
    acq_states: BTreeMap<PropId, AcquisitionStatus>,

    // Accounting & Journal
    action_counts: BTreeMap<ActionId, u32>,
    executed_acquisitions: Vec<ActionId>,
    rejected_events: Vec<String>,
    journal: EventJournal,
    counters: WorkloadCounters,
}

impl IndexedGraphEngine {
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
            source_to_ev: BTreeMap::new(),
            prop_to_ev: BTreeMap::new(),
            ancestor_to_children: BTreeMap::new(),
            root_cache: BTreeMap::new(),
            active_ev_ids: BTreeSet::new(),
            temporal_ev_ids: BTreeSet::new(),
            justifications: BTreeMap::new(),
            prop_to_dep_justs: BTreeMap::new(),
            ev_to_dep_justs: BTreeMap::new(),
            auth_to_dep_justs: BTreeMap::new(),
            output_to_justs: BTreeMap::new(),
            active_just_ids: BTreeSet::new(),
            obligations_by_id: BTreeMap::new(),
            prop_to_obligations: BTreeMap::new(),
            auth_to_obligations: BTreeMap::new(),
            path_to_ob_ids: BTreeMap::new(),
            authorities: BTreeMap::new(),
            auth_states: BTreeMap::new(),
            all_props: BTreeSet::new(),
            prop_states: BTreeMap::new(),
            ind_sup: BTreeMap::new(),
            ind_ref: BTreeMap::new(),
            active_ev_classes: BTreeMap::new(),
            ob_states: BTreeMap::new(),
            sat_paths: BTreeSet::new(),
            acq_states: BTreeMap::new(),
            action_counts: BTreeMap::new(),
            executed_acquisitions: Vec::new(),
            rejected_events: Vec::new(),
            journal: EventJournal::new(),
            counters: WorkloadCounters::default(),
        }
    }

    fn ensure_prop(&mut self, p: &PropId) {
        if self.all_props.insert(p.clone()) {
            self.prop_states.insert(p.clone(), BelnapState::UNKNOWN);
            self.ind_sup.insert(p.clone(), 0);
            self.ind_ref.insert(p.clone(), 0);
        }
    }

    fn compute_and_cache_roots(&mut self, eid: &str) -> BTreeSet<String> {
        let mut roots = BTreeSet::new();
        let mut visited = BTreeSet::new();
        let mut stack = vec![eid.to_string()];
        while let Some(cur) = stack.pop() {
            if !visited.insert(cur.clone()) {
                continue;
            }
            self.counters.nodes_examined += 1;
            if let Some(rec) = self.evidence.get(&cur) {
                if !rec.ancestry_known {
                    roots.clear();
                    break;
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
                        self.counters.edges_examined += 1;
                        if let Some(cached) = self.root_cache.get(anc) {
                            if cached.is_empty() && self.evidence.get(anc).map_or(false, |r| !r.ancestry_known) {
                                roots.clear();
                                stack.clear();
                                break;
                            }
                            roots.extend(cached.iter().cloned());
                        } else if self.evidence.contains_key(anc) {
                            stack.push(anc.clone());
                        } else {
                            roots.insert(format!("orig:{anc}"));
                        }
                    }
                }
            }
        }
        self.root_cache.insert(eid.to_string(), roots.clone());
        roots
    }

    /// Recomputes a single proposition's (BelnapState, ind_sup, ind_ref, active_ev_classes)
    /// using ONLY its local incident evidence + active output justifications.
    fn recompute_single_prop(&mut self, p: &PropId) -> bool {
        self.counters.nodes_examined += 1;
        let mut raw_sup = false;
        let mut raw_ref = false;
        let mut sup_sigs = Vec::new();
        let mut ref_sigs = Vec::new();
        let mut classes = BTreeSet::new();

        if let Some(eids) = self.prop_to_ev.get(p) {
            for eid in eids {
                self.counters.edges_examined += 1;
                if self.active_ev_ids.contains(eid) {
                    if let Some(rec) = self.evidence.get(eid) {
                        let sig = self.root_cache.get(eid).cloned().unwrap_or_default();
                        match rec.statement_polarity {
                            Polarity::Support => {
                                raw_sup = true;
                                sup_sigs.push(sig);
                                classes.insert(rec.evidence_authority_class);
                            }
                            Polarity::Refute => {
                                raw_ref = true;
                                ref_sigs.push(sig);
                            }
                        }
                    }
                }
            }
        }

        let mut sup_cnt = count_independent_witnesses(&sup_sigs);
        let mut ref_cnt = count_independent_witnesses(&ref_sigs);

        if let Some(jids) = self.output_to_justs.get(p) {
            for jid in jids {
                self.counters.edges_examined += 1;
                if self.active_just_ids.contains(jid) {
                    if let Some(j) = self.justifications.get(jid) {
                        match j.output_polarity {
                            Polarity::Support => {
                                raw_sup = true;
                                if sup_cnt == 0 {
                                    sup_cnt = 1;
                                }
                            }
                            Polarity::Refute => {
                                raw_ref = true;
                                if ref_cnt == 0 {
                                    ref_cnt = 1;
                                }
                            }
                        }
                    }
                }
            }
        }

        let new_k = BelnapState::from_flags(raw_sup, raw_ref);
        let old_k = self.prop_states.insert(p.clone(), new_k).unwrap_or(BelnapState::UNKNOWN);
        let old_sc = self.ind_sup.insert(p.clone(), sup_cnt).unwrap_or(0);
        let old_rc = self.ind_ref.insert(p.clone(), ref_cnt).unwrap_or(0);
        let old_cls = self.active_ev_classes.insert(p.clone(), classes).unwrap_or_default();
        let new_cls = self.active_ev_classes.get(p).unwrap();

        old_k != new_k || old_sc != sup_cnt || old_rc != ref_cnt || &old_cls != new_cls
    }

    fn eval_justification_active(&mut self, jid: &str) -> bool {
        self.counters.derivations_recomputed += 1;
        let j = match self.justifications.get(jid) {
            Some(j) => j,
            None => return false,
        };
        self.counters.edges_examined += (j.input_literals.len() + j.input_evidence_ids.len()) as u64;
        if j.required_scope != self.goal.active_scope {
            return false;
        }
        if let Some(aid) = &j.required_authority {
            if self.auth_states.get(aid).copied().unwrap_or(AuthorityStatus::Unverified) != AuthorityStatus::Active {
                return false;
            }
        }
        if !j.input_evidence_ids.iter().all(|eid| self.active_ev_ids.contains(eid)) {
            return false;
        }
        j.input_literals.iter().all(|lp| {
            let ks = self.prop_states.get(lp).copied().unwrap_or(BelnapState::UNKNOWN);
            let cnt = self.ind_sup.get(lp).copied().unwrap_or(0);
            ks == BelnapState::SUPPORTED && cnt >= j.min_independent_witnesses.max(1)
        })
    }

    fn eval_single_obligation(&mut self, ob_id: &str) {
        self.counters.nodes_examined += 1;
        let (path_id, ob) = match self.obligations_by_id.get(ob_id) {
            Some(v) => v.clone(),
            None => return,
        };
        let status = if let Some(aid) = &ob.required_authority {
            if self.auth_states.get(aid).copied().unwrap_or(AuthorityStatus::Unverified) != AuthorityStatus::Active {
                ObligationStatus::BlockedByAuthority
            } else {
                self.eval_ob_prop_status(&ob)
            }
        } else {
            self.eval_ob_prop_status(&ob)
        };
        self.ob_states.insert(ob_id.to_string(), status);

        // Refresh path satisfaction locally
        if let Some(ob_ids) = self.path_to_ob_ids.get(&path_id) {
            let all_ok = ob_ids
                .iter()
                .all(|oid| self.ob_states.get(oid).copied() == Some(ObligationStatus::Satisfied));
            if all_ok {
                self.sat_paths.insert(path_id);
            } else {
                self.sat_paths.remove(&path_id);
            }
        }
    }

    fn eval_ob_prop_status(&self, ob: &ObligationAtom) -> ObligationStatus {
        let p = &ob.proposition_id;
        let k = self.prop_states.get(p).copied().unwrap_or(BelnapState::UNKNOWN);
        let sup_n = self.ind_sup.get(p).copied().unwrap_or(0);
        let ref_n = self.ind_ref.get(p).copied().unwrap_or(0);
        let has_active_derived = self.output_to_justs.get(p).map_or(false, |jids| {
            jids.iter().any(|jid| {
                self.active_just_ids.contains(jid)
                    && self.justifications.get(jid).map_or(false, |j| j.output_polarity == Polarity::Support)
            })
        });
        let class_ok = match ob.required_evidence_class {
            None => true,
            Some(cls) => {
                self.active_ev_classes.get(p).map_or(false, |s| s.contains(&cls)) || has_active_derived
            }
        };
        match (k.support, k.refutation) {
            (true, true) => {
                if !ob.require_no_conflict
                    || (self.goal.conflict_resolution_requires_independent_supermajority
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
                    match self.acq_states.get(p).copied().unwrap_or(AcquisitionStatus::Unqueried) {
                        AcquisitionStatus::Unavailable => ObligationStatus::Unavailable,
                        AcquisitionStatus::Denied => ObligationStatus::BlockedByAuthority,
                        _ => ObligationStatus::Unknown,
                    }
                }
            }
            (false, false) => match self.acq_states.get(p).copied().unwrap_or(AcquisitionStatus::Unqueried) {
                AcquisitionStatus::Unavailable => ObligationStatus::Unavailable,
                AcquisitionStatus::Denied => ObligationStatus::BlockedByAuthority,
                _ => ObligationStatus::Unknown,
            },
        }
    }

    /// Incremental dirty-subgraph propagation: touches ONLY affected propositions,
    /// justifications, and obligations!
    fn propagate_dirty(
        &mut self,
        seed_props: BTreeSet<PropId>,
        seed_justs: BTreeSet<JustificationId>,
        seed_obs: BTreeSet<String>,
    ) {
        self.counters.update_events_processed += 1;
        let mut dirty_props: VecDeque<PropId> = seed_props.iter().cloned().collect();
        let mut touched_props: BTreeSet<PropId> = seed_props;
        let mut dirty_justs: BTreeSet<JustificationId> = seed_justs;
        let mut dirty_obs: BTreeSet<String> = seed_obs;

        // First recompute seed props and enqueue their dependent justifications & obligations
        let mut work_props = Vec::new();
        while let Some(p) = dirty_props.pop_front() {
            work_props.push(p);
        }
        for p in work_props {
            self.recompute_single_prop(&p);
            if let Some(jids) = self.prop_to_dep_justs.get(&p) {
                dirty_justs.extend(jids.iter().cloned());
            }
            if let Some(oids) = self.prop_to_obligations.get(&p) {
                dirty_obs.extend(oids.iter().cloned());
            }
        }

        // Stratified propagation along dirty justifications ONLY!
        while !dirty_justs.is_empty() {
            // Pop smallest (stratum, justification_id) for deterministic stratified evaluation
            let next_jid = dirty_justs
                .iter()
                .min_by_key(|jid| (self.justifications.get(*jid).map_or(0, |j| j.stratum), jid.as_str()))
                .cloned()
                .unwrap();
            dirty_justs.remove(&next_jid);

            let now_active = self.eval_justification_active(&next_jid);
            let was_active = self.active_just_ids.contains(&next_jid);
            if now_active != was_active {
                if now_active {
                    self.active_just_ids.insert(next_jid.clone());
                } else {
                    self.active_just_ids.remove(&next_jid);
                }
                if let Some(out_p) = self.justifications.get(&next_jid).map(|j| j.output_literal.clone()) {
                    touched_props.insert(out_p.clone());
                    let prop_changed = self.recompute_single_prop(&out_p);
                    if prop_changed {
                        if let Some(dep_j) = self.prop_to_dep_justs.get(&out_p) {
                            dirty_justs.extend(dep_j.iter().cloned());
                        }
                    }
                    if let Some(dep_o) = self.prop_to_obligations.get(&out_p) {
                        dirty_obs.extend(dep_o.iter().cloned());
                    }
                }
            }
        }

        // Re-evaluate ONLY affected obligations
        for oid in dirty_obs {
            self.eval_single_obligation(&oid);
        }
        self.counters.affected_subgraph_nodes += touched_props.len() as u64;
    }

    fn index_goal(&mut self, goal: &GoalContract) {
        self.obligations_by_id.clear();
        self.prop_to_obligations.clear();
        self.auth_to_obligations.clear();
        self.path_to_ob_ids.clear();
        self.ob_states.clear();
        self.sat_paths.clear();
        let mut all_obs = BTreeSet::new();
        for path in &goal.paths {
            let mut ids = Vec::new();
            for ob in &path.obligations {
                self.ensure_prop(&ob.proposition_id);
                self.obligations_by_id
                    .insert(ob.obligation_id.clone(), (path.path_id.clone(), ob.clone()));
                self.prop_to_obligations
                    .entry(ob.proposition_id.clone())
                    .or_default()
                    .insert(ob.obligation_id.clone());
                if let Some(aid) = &ob.required_authority {
                    self.auth_to_obligations
                        .entry(aid.clone())
                        .or_default()
                        .insert(ob.obligation_id.clone());
                }
                ids.push(ob.obligation_id.clone());
                all_obs.insert(ob.obligation_id.clone());
            }
            self.path_to_ob_ids.insert(path.path_id.clone(), ids);
        }
        for oid in all_obs {
            self.eval_single_obligation(&oid);
        }
    }
}

impl OperationalEngine for IndexedGraphEngine {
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
            return Ok(false);
        }

        match payload {
            EventPayload::InitWorld { goal, budget, initial_time, .. } => {
                self.goal = goal.clone();
                self.remaining_budget = budget;
                self.logical_time = initial_time;
                self.index_goal(&goal);
            }
            EventPayload::InsertEvidence(ev) => {
                let eid = ev.evidence_id.clone();
                let pid = ev.proposition_id.clone();
                self.ensure_prop(&pid);
                self.source_to_ev.entry(ev.source_identity.clone()).or_default().insert(eid.clone());
                self.prop_to_ev.entry(pid.clone()).or_default().insert(eid.clone());
                for anc in &ev.provenance_ancestors {
                    self.ancestor_to_children.entry(anc.clone()).or_default().insert(eid.clone());
                }
                if ev.applicable_until.is_some() || ev.applicable_from > self.logical_time {
                    self.temporal_ev_ids.insert(eid.clone());
                }
                let is_app = ev.is_applicable(self.logical_time, &self.goal.active_scope);
                self.evidence.insert(eid.clone(), ev);
                if is_app {
                    self.active_ev_ids.insert(eid.clone());
                } else {
                    self.active_ev_ids.remove(&eid);
                }

                // Recompute root cache for this evidence and any already-inserted descendants
                let mut root_dirty = VecDeque::new();
                root_dirty.push_back(eid.clone());
                let mut seed_props = BTreeSet::new();
                seed_props.insert(pid);
                let mut seen_ev = BTreeSet::new();
                while let Some(cur_e) = root_dirty.pop_front() {
                    if !seen_ev.insert(cur_e.clone()) {
                        continue;
                    }
                    self.compute_and_cache_roots(&cur_e);
                    if let Some(r) = self.evidence.get(&cur_e) {
                        seed_props.insert(r.proposition_id.clone());
                    }
                    if let Some(ch) = self.ancestor_to_children.get(&cur_e) {
                        for c in ch {
                            root_dirty.push_back(c.clone());
                        }
                    }
                }
                let seed_justs = self.ev_to_dep_justs.get(&eid).cloned().unwrap_or_default();
                self.propagate_dirty(seed_props, seed_justs, BTreeSet::new());
            }
            EventPayload::SupersedeSource { source_identity, max_revision_superseded, .. } => {
                let mut seed_props = BTreeSet::new();
                let mut seed_justs = BTreeSet::new();
                let mut q_ev = VecDeque::new();
                if let Some(eids) = self.source_to_ev.get(&source_identity).cloned() {
                    for eid in eids {
                        if self.evidence.get(&eid).map_or(false, |r| r.source_revision <= max_revision_superseded) {
                            q_ev.push_back(eid);
                        }
                    }
                }
                let mut visited_ev = BTreeSet::new();
                while let Some(eid) = q_ev.pop_front() {
                    if !visited_ev.insert(eid.clone()) {
                        continue;
                    }
                    self.counters.nodes_examined += 1;
                    if let Some(rec) = self.evidence.get_mut(&eid) {
                        rec.lifecycle_status = LifecycleStatus::Superseded;
                        self.active_ev_ids.remove(&eid);
                        seed_props.insert(rec.proposition_id.clone());
                        if let Some(js) = self.ev_to_dep_justs.get(&eid) {
                            seed_justs.extend(js.iter().cloned());
                        }
                    }
                    if let Some(children) = self.ancestor_to_children.get(&eid) {
                        for ch in children {
                            self.counters.edges_examined += 1;
                            q_ev.push_back(ch.clone());
                        }
                    }
                }
                self.propagate_dirty(seed_props, seed_justs, BTreeSet::new());
            }
            EventPayload::WithdrawEvidence { evidence_id } => {
                let mut seed_props = BTreeSet::new();
                let mut seed_justs = BTreeSet::new();
                let mut q_ev = VecDeque::new();
                q_ev.push_back(evidence_id);
                let mut visited_ev = BTreeSet::new();
                while let Some(eid) = q_ev.pop_front() {
                    if !visited_ev.insert(eid.clone()) {
                        continue;
                    }
                    self.counters.nodes_examined += 1;
                    if let Some(rec) = self.evidence.get_mut(&eid) {
                        rec.lifecycle_status = LifecycleStatus::Withdrawn;
                        self.active_ev_ids.remove(&eid);
                        seed_props.insert(rec.proposition_id.clone());
                        if let Some(js) = self.ev_to_dep_justs.get(&eid) {
                            seed_justs.extend(js.iter().cloned());
                        }
                    }
                    if let Some(children) = self.ancestor_to_children.get(&eid) {
                        for ch in children {
                            self.counters.edges_examined += 1;
                            q_ev.push_back(ch.clone());
                        }
                    }
                }
                self.propagate_dirty(seed_props, seed_justs, BTreeSet::new());
            }
            EventPayload::InsertJustification(j) => {
                let jid = j.justification_id.clone();
                self.ensure_prop(&j.output_literal);
                for inp in &j.input_literals {
                    self.ensure_prop(inp);
                    self.prop_to_dep_justs.entry(inp.clone()).or_default().insert(jid.clone());
                }
                for eid in &j.input_evidence_ids {
                    self.ev_to_dep_justs.entry(eid.clone()).or_default().insert(jid.clone());
                }
                if let Some(aid) = &j.required_authority {
                    self.auth_to_dep_justs.entry(aid.clone()).or_default().insert(jid.clone());
                }
                self.output_to_justs.entry(j.output_literal.clone()).or_default().insert(jid.clone());
                self.justifications.insert(jid.clone(), j);

                let mut seed_justs = BTreeSet::new();
                seed_justs.insert(jid);
                self.propagate_dirty(BTreeSet::new(), seed_justs, BTreeSet::new());
            }
            EventPayload::UpsertAuthority(a) => {
                let aid = a.auth_id.clone();
                let st = a.effective_status(self.logical_time, &self.goal.active_scope);
                self.authorities.insert(aid.clone(), a);
                self.auth_states.insert(aid.clone(), st);
                let seed_justs = self.auth_to_dep_justs.get(&aid).cloned().unwrap_or_default();
                let seed_obs = self.auth_to_obligations.get(&aid).cloned().unwrap_or_default();
                self.propagate_dirty(BTreeSet::new(), seed_justs, seed_obs);
            }
            EventPayload::RevokeAuthority { auth_id } => {
                if let Some(a) = self.authorities.get_mut(&auth_id) {
                    a.status = AuthorityStatus::Revoked;
                }
                self.auth_states.insert(auth_id.clone(), AuthorityStatus::Revoked);
                let seed_justs = self.auth_to_dep_justs.get(&auth_id).cloned().unwrap_or_default();
                let seed_obs = self.auth_to_obligations.get(&auth_id).cloned().unwrap_or_default();
                self.propagate_dirty(BTreeSet::new(), seed_justs, seed_obs);
            }
            EventPayload::AdvanceTime { new_time } => {
                self.logical_time = new_time;
                let mut seed_props = BTreeSet::new();
                let mut seed_justs = BTreeSet::new();
                let mut seed_obs = BTreeSet::new();
                let scope = self.goal.active_scope.clone();

                // Only check temporal evidence records!
                for eid in self.temporal_ev_ids.clone() {
                    if let Some(rec) = self.evidence.get(&eid) {
                        let now_app = rec.is_applicable(new_time, &scope);
                        let was_app = self.active_ev_ids.contains(&eid);
                        if now_app != was_app {
                            if now_app {
                                self.active_ev_ids.insert(eid.clone());
                            } else {
                                self.active_ev_ids.remove(&eid);
                            }
                            seed_props.insert(rec.proposition_id.clone());
                            if let Some(js) = self.ev_to_dep_justs.get(&eid) {
                                seed_justs.extend(js.iter().cloned());
                            }
                        }
                    }
                }
                // Check authority temporal expiry
                for (aid, rec) in &self.authorities {
                    let st = rec.effective_status(new_time, &scope);
                    if self.auth_states.get(aid).copied() != Some(st) {
                        self.auth_states.insert(aid.clone(), st);
                        if let Some(js) = self.auth_to_dep_justs.get(aid) {
                            seed_justs.extend(js.iter().cloned());
                        }
                        if let Some(obs) = self.auth_to_obligations.get(aid) {
                            seed_obs.extend(obs.iter().cloned());
                        }
                    }
                }
                self.propagate_dirty(seed_props, seed_justs, seed_obs);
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
                let mut seed_obs = BTreeSet::new();
                for p in target_propositions {
                    self.acq_states.insert(p.clone(), st);
                    if let Some(obs) = self.prop_to_obligations.get(&p) {
                        seed_obs.extend(obs.iter().cloned());
                    }
                }
                for oid in seed_obs {
                    self.eval_single_obligation(&oid);
                }
            }
            EventPayload::RecordSimulatedExecution { .. } => {}
        }

        Ok(true)
    }

    fn projection(&self) -> CanonicalProjection {
        CanonicalProjection {
            logical_time: self.logical_time,
            active_scope: self.goal.active_scope.clone(),
            remaining_budget: self.remaining_budget,
            prop_states: self.prop_states.clone(),
            independent_support_counts: self.ind_sup.clone(),
            independent_refute_counts: self.ind_ref.clone(),
            active_evidence_ids: self.active_ev_ids.clone(),
            active_justification_ids: self.active_just_ids.clone(),
            authority_states: self.auth_states.clone(),
            obligation_states: self.ob_states.clone(),
            satisfied_paths: self.sat_paths.clone(),
            acquisition_states: self.acq_states.clone(),
        }
    }

    fn evaluate_transition(&self) -> Option<Disposition> {
        check_immediate_execution(&self.goal, &self.projection())
    }

    fn remaining_budget(&self) -> u64 { self.remaining_budget }
    fn logical_time(&self) -> LogicalTime { self.logical_time }
    fn goal(&self) -> &GoalContract { &self.goal }
    fn journal(&self) -> &EventJournal { &self.journal }
    fn workload(&self) -> &WorkloadCounters { &self.counters }
    fn rejected_events(&self) -> &[String] { &self.rejected_events }
    fn executed_acquisitions(&self) -> &[ActionId] { &self.executed_acquisitions }
    fn action_attempts(&self, action_id: &str) -> u32 { self.action_counts.get(action_id).copied().unwrap_or(0) }

    fn explain_proposition(&self, prop_id: &str) -> Vec<String> {
        // Indexed O(local degree) explanation!
        let mut out = Vec::new();
        if let Some(eids) = self.prop_to_ev.get(prop_id) {
            for eid in eids {
                if self.active_ev_ids.contains(eid) {
                    if let Some(rec) = self.evidence.get(eid) {
                        out.push(format!("ev:{eid}({:?})", rec.statement_polarity));
                    }
                }
            }
        }
        if let Some(jids) = self.output_to_justs.get(prop_id) {
            for jid in jids {
                if self.active_just_ids.contains(jid) {
                    if let Some(j) = self.justifications.get(jid) {
                        out.push(format!("just:{jid}<-{:?}", j.input_literals));
                    }
                }
            }
        }
        out.sort();
        out
    }

    fn provenance_roots_map(&self) -> BTreeMap<EvidenceId, Vec<OriginId>> {
        self.root_cache
            .iter()
            .map(|(k, v)| (k.clone(), v.iter().cloned().collect()))
            .collect()
    }
}
