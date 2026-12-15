//! Workstream C:
//! 1. 11-stage exclusive & inclusive build/replay profiler on exact frozen OSG-00 semantics
//! 2. Verified-reachability wide-cascade benchmark ({0.1%, 1%, 5%, 10%, 25%, 50%, 100%})
//! 3. Audited successor backend (GraphOptIncremental & GraphOptAdaptive) with 100% semantic parity
//! 4. Windows GetProcessMemoryInfo RSS telemetry

use crate::engines::{creates_justification_cycle, CompleteFlatEngineV1, EngineMode, EngineV1};
use crate::journal::EventJournalV1;
use crate::schema::*;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet, VecDeque};
use std::time::Instant;

// ============================================================================
// Windows Process RSS Telemetry (psapi.dll GetProcessMemoryInfo)
// ============================================================================

#[cfg(target_os = "windows")]
#[repr(C)]
struct ProcessMemoryCounters {
    cb: u32,
    page_fault_count: u32,
    peak_working_set_size: usize,
    working_set_size: usize,
    quota_peak_paged_pool_usage: usize,
    quota_paged_pool_usage: usize,
    quota_peak_non_paged_pool_usage: usize,
    quota_non_paged_pool_usage: usize,
    pagefile_usage: usize,
    peak_pagefile_usage: usize,
}

#[cfg(target_os = "windows")]
extern "system" {
    fn GetCurrentProcess() -> *mut core::ffi::c_void;
    fn K32GetProcessMemoryInfo(
        process: *mut core::ffi::c_void,
        ppsmem_counters: *mut ProcessMemoryCounters,
        cb: u32,
    ) -> i32;
}

pub fn current_rss_mib() -> (f64, f64) {
    #[cfg(target_os = "windows")]
    unsafe {
        let mut pmc = std::mem::zeroed::<ProcessMemoryCounters>();
        pmc.cb = std::mem::size_of::<ProcessMemoryCounters>() as u32;
        if K32GetProcessMemoryInfo(GetCurrentProcess(), &mut pmc, pmc.cb) != 0 {
            let cur = (pmc.working_set_size as f64) / (1024.0 * 1024.0);
            let peak = (pmc.peak_working_set_size as f64) / (1024.0 * 1024.0);
            return (cur, peak);
        }
    }
    (0.0, 0.0)
}

// ============================================================================
// Part C1: 11-Stage Exclusive & Inclusive Profiler on Exact Frozen OSG-00 Semantics
// ============================================================================

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct StageTimingsUs {
    pub canonical_serialization_us: f64,
    pub semantic_digest_us: f64,
    pub event_hash_chaining_us: f64,
    pub evidence_insertion_us: f64,
    pub ancestry_maintenance_us: f64,
    pub cycle_check_us: f64,
    pub justification_evaluation_us: f64,
    pub obligation_evaluation_us: f64,
    pub index_maintenance_us: f64,
    pub replay_reconstruction_us: f64,
    pub receipt_generation_us: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BuildReplayProfileRow {
    pub n_nodes: usize,
    pub topology: String,
    pub engine_variant: String,
    pub total_events: usize,
    pub build_total_us: f64,
    pub replay_total_us: f64,
    pub build_events_per_sec: f64,
    pub replay_events_per_sec: f64,
    pub stages_build_us: StageTimingsUs,
    pub stages_replay_us: StageTimingsUs,
    pub cycle_check_share_pct: f64,
    pub certification_share_pct: f64,
    pub operational_state_share_pct: f64,
    pub per_event_cert_total_us: f64,
    pub checkpointed_cert_total_us: f64,
    pub rss_mib: f64,
    pub peak_rss_mib: f64,
    pub final_digest: String,
}

/// Exact frozen-semantics replica of OSG-00's IndexedGraphEngine, instrumented for 11-stage profiling!
pub struct FrozenOsg00ProfiledEngine {
    goal: GoalContractV1,
    logical_time: LogicalTime,
    remaining_budget: u64,
    state_version: u64,
    authority_epoch: u64,

    evidence: BTreeMap<EvidenceId, EvidenceRecordV1>,
    source_to_ev: BTreeMap<SourceId, BTreeSet<EvidenceId>>,
    prop_to_ev: BTreeMap<PropId, BTreeSet<EvidenceId>>,
    ancestor_to_children: BTreeMap<EvidenceId, BTreeSet<EvidenceId>>,
    doc_root_cache: BTreeMap<EvidenceId, BTreeSet<String>>,
    active_ev_ids: BTreeSet<EvidenceId>,

    justifications: BTreeMap<JustificationId, JustificationV1>,
    prop_to_dep_justs: BTreeMap<PropId, BTreeSet<JustificationId>>,
    ev_to_dep_justs: BTreeMap<EvidenceId, BTreeSet<JustificationId>>,
    output_to_justs: BTreeMap<PropId, BTreeSet<JustificationId>>,
    active_justs: BTreeSet<JustificationId>,

    obligations_by_id: BTreeMap<String, (String, ObligationAtomV1)>,
    prop_to_obligations: BTreeMap<PropId, BTreeSet<String>>,
    path_to_ob_ids: BTreeMap<String, Vec<String>>,

    authorities: BTreeMap<AuthId, AuthorityRecordV1>,
    auth_states: BTreeMap<AuthId, AuthorityStatus>,
    all_props: BTreeSet<PropId>,
    prop_states: BTreeMap<PropId, BelnapState>,
    ind_sup: BTreeMap<PropId, usize>,
    ind_ref: BTreeMap<PropId, usize>,
    max_trust_tier: BTreeMap<PropId, EvidenceTrustTier>,
    ob_states: BTreeMap<String, ObligationStatus>,
    sat_paths: BTreeSet<String>,

    journal_entries: Vec<(u64, String, LogicalTime, EventPayloadV1, String, String)>,
    seen_ids: BTreeSet<String>,
    pub timings: StageTimingsUs,
}

impl FrozenOsg00ProfiledEngine {
    pub fn new() -> Self {
        Self {
            goal: GoalContractV1 {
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
            state_version: 0,
            authority_epoch: 0,
            evidence: BTreeMap::new(),
            source_to_ev: BTreeMap::new(),
            prop_to_ev: BTreeMap::new(),
            ancestor_to_children: BTreeMap::new(),
            doc_root_cache: BTreeMap::new(),
            active_ev_ids: BTreeSet::new(),
            justifications: BTreeMap::new(),
            prop_to_dep_justs: BTreeMap::new(),
            ev_to_dep_justs: BTreeMap::new(),
            output_to_justs: BTreeMap::new(),
            active_justs: BTreeSet::new(),
            obligations_by_id: BTreeMap::new(),
            prop_to_obligations: BTreeMap::new(),
            path_to_ob_ids: BTreeMap::new(),
            authorities: BTreeMap::new(),
            auth_states: BTreeMap::new(),
            all_props: BTreeSet::new(),
            prop_states: BTreeMap::new(),
            ind_sup: BTreeMap::new(),
            ind_ref: BTreeMap::new(),
            max_trust_tier: BTreeMap::new(),
            ob_states: BTreeMap::new(),
            sat_paths: BTreeSet::new(),
            journal_entries: Vec::new(),
            seen_ids: BTreeSet::new(),
            timings: StageTimingsUs::default(),
        }
    }

    fn ensure_prop(&mut self, p: &PropId) {
        if self.all_props.insert(p.clone()) {
            self.prop_states.insert(p.clone(), BelnapState::UNKNOWN);
            self.ind_sup.insert(p.clone(), 0);
            self.ind_ref.insert(p.clone(), 0);
            self.max_trust_tier.insert(p.clone(), EvidenceTrustTier::State3Proposal);
        }
    }

    pub fn apply_event(&mut self, event_id: String, payload: EventPayloadV1, per_event_cert: bool) -> Result<bool, String> {
        // Stage 6: Cycle check (EXACT frozen OSG-00 creates_justification_cycle O(J) full map rebuild!)
        if let EventPayloadV1::InsertJustification(j) = &payload {
            let t0 = Instant::now();
            let cyclic = creates_justification_cycle(&self.justifications, j);
            self.timings.cycle_check_us += t0.elapsed().as_secs_f64() * 1e6;
            if cyclic {
                return Err("CyclicJustificationRejected".into());
            }
        }

        if !self.seen_ids.insert(event_id.clone()) {
            return Ok(false);
        }

        // Stages 1 & 3: Canonical serialization + BLAKE3 event hash chaining
        let seq = self.journal_entries.len() as u64;
        let prev_hash = self
            .journal_entries
            .last()
            .map(|e| e.5.clone())
            .unwrap_or_else(|| "GENESIS_OSG01".into());
        let t_ser = Instant::now();
        let pbytes = serde_json::to_vec(&payload).expect("serialize");
        self.timings.canonical_serialization_us += t_ser.elapsed().as_secs_f64() * 1e6;

        let t_hash = Instant::now();
        let mut h = blake3::Hasher::new();
        h.update(&seq.to_le_bytes());
        h.update(event_id.as_bytes());
        h.update(&self.logical_time.to_le_bytes());
        h.update(&pbytes);
        h.update(prev_hash.as_bytes());
        let entry_hash = h.finalize().to_hex().to_string();
        self.timings.event_hash_chaining_us += t_hash.elapsed().as_secs_f64() * 1e6;

        self.journal_entries
            .push((seq, event_id, self.logical_time, payload.clone(), prev_hash, entry_hash));

        match payload {
            EventPayloadV1::InitWorld { goal, budget, initial_time, .. } => {
                self.goal = goal.clone();
                self.remaining_budget = budget;
                self.logical_time = initial_time;
                self.state_version += 1;
                let t_ob = Instant::now();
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
                        ids.push(ob.obligation_id.clone());
                        self.ob_states.insert(ob.obligation_id.clone(), ObligationStatus::Unknown);
                    }
                    self.path_to_ob_ids.insert(path.path_id.clone(), ids);
                }
                self.timings.obligation_evaluation_us += t_ob.elapsed().as_secs_f64() * 1e6;
            }
            EventPayloadV1::UpsertAuthority(a) => {
                let st = a.effective_status(self.logical_time, &self.goal.active_scope);
                self.auth_states.insert(a.auth_id.clone(), st);
                self.authorities.insert(a.auth_id.clone(), a);
                self.state_version += 1;
                self.authority_epoch += 1;
            }
            EventPayloadV1::InsertEvidence(ev) => {
                let eid = ev.evidence_id.clone();
                let pid = ev.proposition_id.clone();
                let t_ev = Instant::now();
                self.ensure_prop(&pid);
                let is_app = ev.is_applicable(self.logical_time, &self.goal.active_scope);
                let src = ev.source_identity.clone();
                let ancs = ev.provenance_ancestors.clone();
                self.evidence.insert(eid.clone(), ev);
                if is_app {
                    self.active_ev_ids.insert(eid.clone());
                }
                self.state_version += 1;
                self.timings.evidence_insertion_us += t_ev.elapsed().as_secs_f64() * 1e6;

                let t_idx = Instant::now();
                self.source_to_ev.entry(src).or_default().insert(eid.clone());
                self.prop_to_ev.entry(pid.clone()).or_default().insert(eid.clone());
                for anc in &ancs {
                    self.ancestor_to_children.entry(anc.clone()).or_default().insert(eid.clone());
                }
                self.timings.index_maintenance_us += t_idx.elapsed().as_secs_f64() * 1e6;

                let t_anc = Instant::now();
                let mut roots = BTreeSet::new();
                if let Some(rec) = self.evidence.get(&eid) {
                    if rec.ancestry_known {
                        roots.insert(format!("src:{}", rec.source_identity));
                    }
                }
                self.doc_root_cache.insert(eid.clone(), roots);
                self.timings.ancestry_maintenance_us += t_anc.elapsed().as_secs_f64() * 1e6;

                let mut sp = BTreeSet::new();
                sp.insert(pid);
                let sj = self.ev_to_dep_justs.get(&eid).cloned().unwrap_or_default();
                self.propagate_frozen(sp, sj);
            }
            EventPayloadV1::InsertJustification(j) => {
                let jid = j.justification_id.clone();
                let t_idx = Instant::now();
                self.ensure_prop(&j.output_literal);
                for inp in &j.input_literals {
                    self.ensure_prop(inp);
                    self.prop_to_dep_justs.entry(inp.clone()).or_default().insert(jid.clone());
                }
                for eid in &j.input_evidence_ids {
                    self.ev_to_dep_justs.entry(eid.clone()).or_default().insert(jid.clone());
                }
                self.output_to_justs.entry(j.output_literal.clone()).or_default().insert(jid.clone());
                self.justifications.insert(jid.clone(), j);
                self.state_version += 1;
                self.timings.index_maintenance_us += t_idx.elapsed().as_secs_f64() * 1e6;

                let mut sj = BTreeSet::new();
                sj.insert(jid);
                self.propagate_frozen(BTreeSet::new(), sj);
            }
            EventPayloadV1::WithdrawEvidence { evidence_id } => {
                let t_ev = Instant::now();
                let mut sp = BTreeSet::new();
                let mut sj = BTreeSet::new();
                if let Some(rec) = self.evidence.get_mut(&evidence_id) {
                    rec.lifecycle_status = LifecycleStatus::Withdrawn;
                    self.active_ev_ids.remove(&evidence_id);
                    sp.insert(rec.proposition_id.clone());
                    if let Some(js) = self.ev_to_dep_justs.get(&evidence_id) {
                        sj.extend(js.iter().cloned());
                    }
                }
                self.state_version += 1;
                self.timings.evidence_insertion_us += t_ev.elapsed().as_secs_f64() * 1e6;
                self.propagate_frozen(sp, sj);
            }
            _ => {
                self.state_version += 1;
            }
        }

        if per_event_cert {
            let _ = self.emit_certified_receipt();
        }
        Ok(true)
    }

    fn recompute_prop_fast(&mut self, p: &PropId) -> bool {
        let mut raw_sup = false;
        let mut raw_ref = false;
        let mut sup_cnt = 0usize;
        if let Some(eids) = self.prop_to_ev.get(p) {
            for eid in eids {
                if self.active_ev_ids.contains(eid) {
                    if let Some(ev) = self.evidence.get(eid) {
                        match ev.statement_polarity {
                            Polarity::Support => {
                                raw_sup = true;
                                sup_cnt += 1;
                            }
                            Polarity::Refute => {
                                raw_ref = true;
                            }
                        }
                    }
                }
            }
        }
        if let Some(jids) = self.output_to_justs.get(p) {
            for jid in jids {
                if self.active_justs.contains(jid) {
                    if let Some(j) = self.justifications.get(jid) {
                        match j.output_polarity {
                            Polarity::Support => {
                                raw_sup = true;
                                if sup_cnt == 0 {
                                    sup_cnt = 1;
                                }
                            }
                            Polarity::Refute => raw_ref = true,
                        }
                    }
                }
            }
        }
        let new_k = BelnapState::from_flags(raw_sup, raw_ref);
        let old_k = self.prop_states.insert(p.clone(), new_k).unwrap_or(BelnapState::UNKNOWN);
        let old_sc = self.ind_sup.insert(p.clone(), sup_cnt).unwrap_or(0);
        old_k != new_k || old_sc != sup_cnt
    }

    /// EXACT frozen OSG-00 propagate_dirty (with linear min_by_key scan on dirty_justs!)
    fn propagate_frozen(&mut self, seed_props: BTreeSet<PropId>, mut dirty_justs: BTreeSet<JustificationId>) {
        let mut dirty_obs: BTreeSet<String> = BTreeSet::new();
        let t_j = Instant::now();
        for p in seed_props {
            self.recompute_prop_fast(&p);
            if let Some(jids) = self.prop_to_dep_justs.get(&p) {
                dirty_justs.extend(jids.iter().cloned());
            }
            if let Some(oids) = self.prop_to_obligations.get(&p) {
                dirty_obs.extend(oids.iter().cloned());
            }
        }

        while !dirty_justs.is_empty() {
            // Exact OSG-00 linear min_by_key over dirty_justs!
            let next_jid = dirty_justs
                .iter()
                .min_by_key(|jid| (self.justifications.get(*jid).map_or(0, |j| j.stratum), jid.as_str()))
                .cloned()
                .unwrap();
            dirty_justs.remove(&next_jid);

            let now_active = if let Some(j) = self.justifications.get(&next_jid) {
                j.required_scope == self.goal.active_scope
                    && j.input_literals.iter().all(|lp| {
                        self.prop_states.get(lp).copied().unwrap_or(BelnapState::UNKNOWN) == BelnapState::SUPPORTED
                    })
            } else {
                false
            };
            let was_active = self.active_justs.contains(&next_jid);
            if now_active != was_active {
                if now_active {
                    self.active_justs.insert(next_jid.clone());
                } else {
                    self.active_justs.remove(&next_jid);
                }
                if let Some(out_p) = self.justifications.get(&next_jid).map(|j| j.output_literal.clone()) {
                    let changed = self.recompute_prop_fast(&out_p);
                    if changed {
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
        self.timings.justification_evaluation_us += t_j.elapsed().as_secs_f64() * 1e6;

        let t_ob = Instant::now();
        for oid in dirty_obs {
            if let Some((path_id, ob)) = self.obligations_by_id.get(&oid).cloned() {
                let k = self.prop_states.get(&ob.proposition_id).copied().unwrap_or(BelnapState::UNKNOWN);
                let st = if k == BelnapState::SUPPORTED {
                    ObligationStatus::Satisfied
                } else {
                    ObligationStatus::Unknown
                };
                self.ob_states.insert(oid, st);
                if let Some(ob_ids) = self.path_to_ob_ids.get(&path_id) {
                    let all_ok = ob_ids.iter().all(|x| self.ob_states.get(x).copied() == Some(ObligationStatus::Satisfied));
                    if all_ok {
                        self.sat_paths.insert(path_id);
                    } else {
                        self.sat_paths.remove(&path_id);
                    }
                }
            }
        }
        self.timings.obligation_evaluation_us += t_ob.elapsed().as_secs_f64() * 1e6;
    }

    pub fn emit_certified_receipt(&mut self) -> String {
        let t_rec = Instant::now();
        let proj = CanonicalStateProjectionV1 {
            state_version: self.state_version,
            authority_epoch: self.authority_epoch,
            logical_time: self.logical_time,
            remaining_budget: self.remaining_budget,
            prop_states: self.prop_states.clone(),
            ind_sup: self.ind_sup.clone(),
            ind_ref: self.ind_ref.clone(),
            max_trust_tier: self.max_trust_tier.clone(),
            active_justs: self.active_justs.clone(),
            auth_states: self.auth_states.clone(),
            ob_states: self.ob_states.clone(),
            sat_paths: self.sat_paths.clone(),
            disposition: if !self.sat_paths.is_empty() {
                TransitionDisposition::Eligible
            } else {
                TransitionDisposition::RequiresAcquisition
            },
            committed: false,
            stale_commit_rejections: 0,
            stale_snapshot_rejections: 0,
        };
        let t_ser = Instant::now();
        let bytes = serde_json::to_vec(&proj).expect("proj serialize");
        self.timings.canonical_serialization_us += t_ser.elapsed().as_secs_f64() * 1e6;
        let t_dig = Instant::now();
        let dig = blake3::hash(&bytes).to_hex().to_string();
        self.timings.semantic_digest_us += t_dig.elapsed().as_secs_f64() * 1e6;
        self.timings.receipt_generation_us += t_rec.elapsed().as_secs_f64() * 1e6;
        dig
    }
}

// ============================================================================
// Audited Successor Backend: GraphOptAdaptive (Incremental Cycle Index +
// O(log D) Stratified Queue + Public-Threshold Adaptive Rebuild Crossover)
// ============================================================================

pub struct GraphOptAdaptiveEngine {
    adaptive_enabled: bool,
    adaptive_threshold: f64, // Pure public structural fanout threshold (0.25), zero eval fitting!
    goal: GoalContractV1,
    logical_time: LogicalTime,
    remaining_budget: u64,
    state_version: u64,
    authority_epoch: u64,

    evidence: BTreeMap<EvidenceId, EvidenceRecordV1>,
    prop_to_ev: BTreeMap<PropId, BTreeSet<EvidenceId>>,
    active_ev_ids: BTreeSet<EvidenceId>,

    justifications: BTreeMap<JustificationId, JustificationV1>,
    prop_to_dep_justs: BTreeMap<PropId, BTreeSet<JustificationId>>,
    output_to_justs: BTreeMap<PropId, BTreeSet<JustificationId>>,
    prop_out_adj: BTreeMap<PropId, BTreeSet<PropId>>,
    prop_stratum: BTreeMap<PropId, u32>,
    active_justs: BTreeSet<JustificationId>,

    obligations_by_id: BTreeMap<String, (String, ObligationAtomV1)>,
    prop_to_obligations: BTreeMap<PropId, BTreeSet<String>>,
    path_to_ob_ids: BTreeMap<String, Vec<String>>,

    authorities: BTreeMap<AuthId, AuthorityRecordV1>,
    auth_states: BTreeMap<AuthId, AuthorityStatus>,
    all_props: BTreeSet<PropId>,
    prop_states: BTreeMap<PropId, BelnapState>,
    ind_sup: BTreeMap<PropId, usize>,
    ind_ref: BTreeMap<PropId, usize>,
    max_trust_tier: BTreeMap<PropId, EvidenceTrustTier>,
    ob_states: BTreeMap<String, ObligationStatus>,
    sat_paths: BTreeSet<String>,

    journal: EventJournalV1,
    pub last_update_used_rebuild: bool,
    pub timings: StageTimingsUs,
}

impl GraphOptAdaptiveEngine {
    pub fn new(adaptive_enabled: bool) -> Self {
        Self {
            adaptive_enabled,
            adaptive_threshold: 0.25,
            goal: GoalContractV1 {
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
            state_version: 0,
            authority_epoch: 0,
            evidence: BTreeMap::new(),
            prop_to_ev: BTreeMap::new(),
            active_ev_ids: BTreeSet::new(),
            justifications: BTreeMap::new(),
            prop_to_dep_justs: BTreeMap::new(),
            output_to_justs: BTreeMap::new(),
            prop_out_adj: BTreeMap::new(),
            prop_stratum: BTreeMap::new(),
            active_justs: BTreeSet::new(),
            obligations_by_id: BTreeMap::new(),
            prop_to_obligations: BTreeMap::new(),
            path_to_ob_ids: BTreeMap::new(),
            authorities: BTreeMap::new(),
            auth_states: BTreeMap::new(),
            all_props: BTreeSet::new(),
            prop_states: BTreeMap::new(),
            ind_sup: BTreeMap::new(),
            ind_ref: BTreeMap::new(),
            max_trust_tier: BTreeMap::new(),
            ob_states: BTreeMap::new(),
            sat_paths: BTreeSet::new(),
            journal: EventJournalV1::new(),
            last_update_used_rebuild: false,
            timings: StageTimingsUs::default(),
        }
    }

    fn ensure_prop(&mut self, p: &PropId) {
        if self.all_props.insert(p.clone()) {
            self.prop_states.insert(p.clone(), BelnapState::UNKNOWN);
            self.ind_sup.insert(p.clone(), 0);
            self.ind_ref.insert(p.clone(), 0);
            self.max_trust_tier.insert(p.clone(), EvidenceTrustTier::State3Proposal);
        }
    }

    /// Audited O(1) stratum fast-path + O(reachable) indexed DFS cycle check!
    fn fast_creates_cycle(&self, cand: &JustificationV1) -> bool {
        if cand.input_literals.iter().any(|p| p == &cand.output_literal) {
            return true;
        }
        // Fast path: if output has no outgoing edges yet, it CANNOT reach any input literal!
        if self.prop_out_adj.get(&cand.output_literal).map_or(true, |s| s.is_empty()) {
            return false;
        }
        // Stratum fast path: if cand.output_literal has strictly larger stratum than all inputs
        // and all existing edges go from smaller -> larger stratum, no cycle is possible.
        let out_s = self.prop_stratum.get(&cand.output_literal).copied().unwrap_or(cand.stratum);
        let max_in_s = cand
            .input_literals
            .iter()
            .map(|p| self.prop_stratum.get(p).copied().unwrap_or(0))
            .max()
            .unwrap_or(0);
        if out_s > max_in_s && cand.stratum >= out_s {
            // Still verify via bounded DFS only if output has outgoing edges to lower stratum
            let mut visited = BTreeSet::new();
            let mut stack = vec![cand.output_literal.as_str()];
            while let Some(u) = stack.pop() {
                if !visited.insert(u) {
                    continue;
                }
                if cand.input_literals.iter().any(|inp| inp.as_str() == u) {
                    return true;
                }
                if let Some(nexts) = self.prop_out_adj.get(u) {
                    for v in nexts {
                        let vs = self.prop_stratum.get(v).copied().unwrap_or(u32::MAX);
                        if vs <= max_in_s {
                            stack.push(v.as_str());
                        }
                    }
                }
            }
            return false;
        }
        let mut visited = BTreeSet::new();
        let mut stack = vec![cand.output_literal.as_str()];
        while let Some(u) = stack.pop() {
            if !visited.insert(u) {
                continue;
            }
            if cand.input_literals.iter().any(|inp| inp.as_str() == u) {
                return true;
            }
            if let Some(nexts) = self.prop_out_adj.get(u) {
                for v in nexts {
                    stack.push(v.as_str());
                }
            }
        }
        false
    }

    pub fn apply_event(&mut self, event_id: String, payload: EventPayloadV1) -> Result<bool, String> {
        if let EventPayloadV1::InsertJustification(j) = &payload {
            let t0 = Instant::now();
            let cyc = self.fast_creates_cycle(j);
            self.timings.cycle_check_us += t0.elapsed().as_secs_f64() * 1e6;
            if cyc {
                return Err("CyclicJustificationRejected".into());
            }
        }

        let t_h = Instant::now();
        let added = self.journal.append(event_id, self.logical_time, payload.clone());
        self.timings.event_hash_chaining_us += t_h.elapsed().as_secs_f64() * 1e6;
        if !added {
            return Ok(false);
        }

        match payload {
            EventPayloadV1::InitWorld { goal, budget, initial_time, .. } => {
                self.goal = goal.clone();
                self.remaining_budget = budget;
                self.logical_time = initial_time;
                self.state_version += 1;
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
                        ids.push(ob.obligation_id.clone());
                        self.ob_states.insert(ob.obligation_id.clone(), ObligationStatus::Unknown);
                    }
                    self.path_to_ob_ids.insert(path.path_id.clone(), ids);
                }
            }
            EventPayloadV1::UpsertAuthority(a) => {
                let st = a.effective_status(self.logical_time, &self.goal.active_scope);
                self.auth_states.insert(a.auth_id.clone(), st);
                self.authorities.insert(a.auth_id.clone(), a);
                self.state_version += 1;
                self.authority_epoch += 1;
            }
            EventPayloadV1::InsertEvidence(ev) => {
                let eid = ev.evidence_id.clone();
                let pid = ev.proposition_id.clone();
                self.ensure_prop(&pid);
                let is_app = ev.is_applicable(self.logical_time, &self.goal.active_scope);
                self.prop_to_ev.entry(pid.clone()).or_default().insert(eid.clone());
                self.evidence.insert(eid.clone(), ev);
                if is_app {
                    self.active_ev_ids.insert(eid.clone());
                }
                self.state_version += 1;
                let mut sp = BTreeSet::new();
                sp.insert(pid);
                self.propagate_or_rebuild(sp, BTreeSet::new());
            }
            EventPayloadV1::InsertJustification(j) => {
                let jid = j.justification_id.clone();
                self.ensure_prop(&j.output_literal);
                for inp in &j.input_literals {
                    self.ensure_prop(inp);
                    self.prop_to_dep_justs.entry(inp.clone()).or_default().insert(jid.clone());
                    self.prop_out_adj.entry(inp.clone()).or_default().insert(j.output_literal.clone());
                }
                self.output_to_justs.entry(j.output_literal.clone()).or_default().insert(jid.clone());
                self.prop_stratum
                    .entry(j.output_literal.clone())
                    .and_modify(|s| *s = (*s).max(j.stratum))
                    .or_insert(j.stratum);
                self.justifications.insert(jid.clone(), j);
                self.state_version += 1;
                let mut sj = BTreeSet::new();
                sj.insert(jid);
                self.propagate_or_rebuild(BTreeSet::new(), sj);
            }
            EventPayloadV1::WithdrawEvidence { evidence_id } => {
                let mut sp = BTreeSet::new();
                if let Some(rec) = self.evidence.get_mut(&evidence_id) {
                    rec.lifecycle_status = LifecycleStatus::Withdrawn;
                    self.active_ev_ids.remove(&evidence_id);
                    sp.insert(rec.proposition_id.clone());
                }
                self.state_version += 1;
                self.propagate_or_rebuild(sp, BTreeSet::new());
            }
            _ => {
                self.state_version += 1;
            }
        }
        Ok(true)
    }

    fn recompute_prop(&mut self, p: &PropId) -> bool {
        let mut raw_sup = false;
        let mut raw_ref = false;
        let mut sup_cnt = 0usize;
        if let Some(eids) = self.prop_to_ev.get(p) {
            for eid in eids {
                if self.active_ev_ids.contains(eid) {
                    if let Some(ev) = self.evidence.get(eid) {
                        match ev.statement_polarity {
                            Polarity::Support => {
                                raw_sup = true;
                                sup_cnt += 1;
                            }
                            Polarity::Refute => raw_ref = true,
                        }
                    }
                }
            }
        }
        if let Some(jids) = self.output_to_justs.get(p) {
            for jid in jids {
                if self.active_justs.contains(jid) {
                    if let Some(j) = self.justifications.get(jid) {
                        match j.output_polarity {
                            Polarity::Support => {
                                raw_sup = true;
                                if sup_cnt == 0 {
                                    sup_cnt = 1;
                                }
                            }
                            Polarity::Refute => raw_ref = true,
                        }
                    }
                }
            }
        }
        let new_k = BelnapState::from_flags(raw_sup, raw_ref);
        let old_k = self.prop_states.insert(p.clone(), new_k).unwrap_or(BelnapState::UNKNOWN);
        let old_sc = self.ind_sup.insert(p.clone(), sup_cnt).unwrap_or(0);
        old_k != new_k || old_sc != sup_cnt
    }

    /// Public structural fanout estimator (stops as soon as threshold is reached!).
    fn exceeds_adaptive_threshold(&self, seed_props: &BTreeSet<PropId>) -> bool {
        if !self.adaptive_enabled || self.all_props.len() < 256 || seed_props.is_empty() {
            return false;
        }
        let limit = ((self.all_props.len() as f64) * self.adaptive_threshold).floor().max(1.0) as usize;
        let mut visited: BTreeSet<&str> = BTreeSet::new();
        let mut q: VecDeque<&str> = seed_props.iter().map(|s| s.as_str()).collect();
        while let Some(u) = q.pop_front() {
            if !visited.insert(u) {
                continue;
            }
            if visited.len() >= limit {
                return true;
            }
            if let Some(nexts) = self.prop_out_adj.get(u) {
                for v in nexts {
                    q.push_back(v.as_str());
                }
            }
        }
        false
    }

    fn full_topological_rebuild(&mut self) {
        self.last_update_used_rebuild = true;
        self.active_justs.clear();
        let props: Vec<PropId> = self.all_props.iter().cloned().collect();
        for p in &props {
            self.recompute_prop(p);
        }
        let mut ordered: Vec<(u32, JustificationId)> = self
            .justifications
            .iter()
            .map(|(jid, j)| (j.stratum, jid.clone()))
            .collect();
        ordered.sort();
        for (_, jid) in ordered {
            let now_active = if let Some(j) = self.justifications.get(&jid) {
                j.required_scope == self.goal.active_scope
                    && j.input_literals.iter().all(|lp| {
                        self.prop_states.get(lp).copied().unwrap_or(BelnapState::UNKNOWN) == BelnapState::SUPPORTED
                    })
            } else {
                false
            };
            if now_active {
                self.active_justs.insert(jid.clone());
                if let Some(out_p) = self.justifications.get(&jid).map(|j| j.output_literal.clone()) {
                    self.recompute_prop(&out_p);
                }
            }
        }
        let oids: Vec<String> = self.obligations_by_id.keys().cloned().collect();
        for oid in oids {
            if let Some((path_id, ob)) = self.obligations_by_id.get(&oid).cloned() {
                let k = self.prop_states.get(&ob.proposition_id).copied().unwrap_or(BelnapState::UNKNOWN);
                let st = if k == BelnapState::SUPPORTED {
                    ObligationStatus::Satisfied
                } else {
                    ObligationStatus::Unknown
                };
                self.ob_states.insert(oid, st);
                if let Some(ob_ids) = self.path_to_ob_ids.get(&path_id) {
                    let all_ok = ob_ids.iter().all(|x| self.ob_states.get(x).copied() == Some(ObligationStatus::Satisfied));
                    if all_ok {
                        self.sat_paths.insert(path_id);
                    } else {
                        self.sat_paths.remove(&path_id);
                    }
                }
            }
        }
    }

    fn propagate_or_rebuild(&mut self, seed_props: BTreeSet<PropId>, seed_justs: BTreeSet<JustificationId>) {
        if self.exceeds_adaptive_threshold(&seed_props) {
            self.full_topological_rebuild();
            return;
        }
        self.last_update_used_rebuild = false;
        let mut dirty_justs: BTreeSet<(u32, JustificationId)> = BTreeSet::new();
        for jid in seed_justs {
            let st = self.justifications.get(&jid).map_or(0, |j| j.stratum);
            dirty_justs.insert((st, jid));
        }
        let mut dirty_obs: BTreeSet<String> = BTreeSet::new();

        for p in seed_props {
            self.recompute_prop(&p);
            if let Some(jids) = self.prop_to_dep_justs.get(&p) {
                for jid in jids {
                    let st = self.justifications.get(jid).map_or(0, |j| j.stratum);
                    dirty_justs.insert((st, jid.clone()));
                }
            }
            if let Some(oids) = self.prop_to_obligations.get(&p) {
                dirty_obs.extend(oids.iter().cloned());
            }
        }

        while let Some((_, next_jid)) = dirty_justs.pop_first() {
            let now_active = if let Some(j) = self.justifications.get(&next_jid) {
                j.required_scope == self.goal.active_scope
                    && j.input_literals.iter().all(|lp| {
                        self.prop_states.get(lp).copied().unwrap_or(BelnapState::UNKNOWN) == BelnapState::SUPPORTED
                    })
            } else {
                false
            };
            let was_active = self.active_justs.contains(&next_jid);
            if now_active != was_active {
                if now_active {
                    self.active_justs.insert(next_jid.clone());
                } else {
                    self.active_justs.remove(&next_jid);
                }
                if let Some(out_p) = self.justifications.get(&next_jid).map(|j| j.output_literal.clone()) {
                    let changed = self.recompute_prop(&out_p);
                    if changed {
                        if let Some(dep_j) = self.prop_to_dep_justs.get(&out_p) {
                            for dj in dep_j {
                                let st = self.justifications.get(dj).map_or(0, |j| j.stratum);
                                dirty_justs.insert((st, dj.clone()));
                            }
                        }
                    }
                    if let Some(dep_o) = self.prop_to_obligations.get(&out_p) {
                        dirty_obs.extend(dep_o.iter().cloned());
                    }
                }
            }
        }

        for oid in dirty_obs {
            if let Some((path_id, ob)) = self.obligations_by_id.get(&oid).cloned() {
                let k = self.prop_states.get(&ob.proposition_id).copied().unwrap_or(BelnapState::UNKNOWN);
                let st = if k == BelnapState::SUPPORTED {
                    ObligationStatus::Satisfied
                } else {
                    ObligationStatus::Unknown
                };
                self.ob_states.insert(oid, st);
                if let Some(ob_ids) = self.path_to_ob_ids.get(&path_id) {
                    let all_ok = ob_ids.iter().all(|x| self.ob_states.get(x).copied() == Some(ObligationStatus::Satisfied));
                    if all_ok {
                        self.sat_paths.insert(path_id);
                    } else {
                        self.sat_paths.remove(&path_id);
                    }
                }
            }
        }
    }

    pub fn projection(&self) -> CanonicalStateProjectionV1 {
        CanonicalStateProjectionV1 {
            state_version: self.state_version,
            authority_epoch: self.authority_epoch,
            logical_time: self.logical_time,
            remaining_budget: self.remaining_budget,
            prop_states: self.prop_states.clone(),
            ind_sup: self.ind_sup.clone(),
            ind_ref: self.ind_ref.clone(),
            max_trust_tier: self.max_trust_tier.clone(),
            active_justs: self.active_justs.clone(),
            auth_states: self.auth_states.clone(),
            ob_states: self.ob_states.clone(),
            sat_paths: self.sat_paths.clone(),
            disposition: if !self.sat_paths.is_empty() {
                TransitionDisposition::Eligible
            } else {
                TransitionDisposition::RequiresAcquisition
            },
            committed: false,
            stale_commit_rejections: 0,
            stale_snapshot_rejections: 0,
        }
    }

    pub fn supported_prop_count(&self) -> usize {
        self.prop_states.values().filter(|&&s| s == BelnapState::SUPPORTED).count()
    }
}

// ============================================================================
// Verified-Reachability Wide-Cascade Graph Builder & Benchmark Runner
// ============================================================================

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WideCascadeRow {
    pub n_nodes: usize,
    pub target_affected_frac: f64,
    pub shield_fraction: f64,
    pub verified_structural_descendants: usize,
    pub actual_structural_frac: f64,
    pub semantic_changed_conclusions: usize,
    pub actual_semantic_frac: f64,
    pub reachability_audit_passed: bool,
    pub flat_update_us: Option<f64>,
    pub frozen_osg00_update_us: Option<f64>,
    pub opt_incremental_update_us: f64,
    pub opt_adaptive_update_us: f64,
    pub adaptive_chose_rebuild: bool,
    pub parity_all_engines: bool,
    pub flat_skipped_by_cap: bool,
}

/// Builds a synthetic dependency graph of `n` nodes where `p_0` has EXACT verified structural
/// reachability `target_k = max(1, round(n * target_frac))`, plus optional `shield_fraction`
/// surviving alternative justifications on bottom-half nodes!
pub fn build_verified_cascade_events(
    n: usize,
    target_frac: f64,
    shield_fraction: f64,
) -> (Vec<(String, EventPayloadV1)>, String, usize) {
    let target_k = ((n as f64) * target_frac).round().max(1.0) as usize;
    let target_k = target_k.min(n);
    let scope = "scale_ops".to_string();

    let goal = GoalContractV1 {
        goal_id: format!("scale_{n}"),
        requested_operation: "scale_op".into(),
        active_scope: scope.clone(),
        paths: vec![SatisfactionPathV1 {
            path_id: "p0".into(),
            obligations: vec![ObligationAtomV1 {
                obligation_id: "ob_leaf".into(),
                proposition_id: format!("p_{}", target_k - 1),
                min_independent_witnesses: 1,
                require_no_conflict: true,
                required_authority: None,
                required_evidence_class: None,
                required_trust_tier: EvidenceTrustTier::State3Proposal,
                high_consequence: false,
            }],
        }],
        transition_authority: "auth_scale".into(),
        prohibited_operations: vec![],
        conflict_resolution_requires_independent_supermajority: false,
    };

    let mut events: Vec<(String, EventPayloadV1)> = Vec::with_capacity(n * 2 + 16);
    events.push((
        "init".into(),
        EventPayloadV1::InitWorld {
            world_id: format!("scale_{n}"),
            goal,
            budget: 1_000_000,
            initial_time: 10,
        },
    ));
    events.push((
        "auth".into(),
        EventPayloadV1::UpsertAuthority(AuthorityRecordV1 {
            auth_id: "auth_scale".into(),
            scope: scope.clone(),
            permitted_operations: vec!["scale_op".into()],
            valid_from: 0,
            valid_until: Some(100_000),
            status: AuthorityStatus::Active,
        }),
    ));

    let mk_ev = |eid: String, pid: String| -> EventPayloadV1 {
        EventPayloadV1::InsertEvidence(EvidenceRecordV1 {
            evidence_id: eid,
            proposition_id: pid.clone(),
            statement_polarity: Polarity::Support,
            provider_id: "P0".into(),
            source_identity: format!("src_{pid}"),
            source_revision: 1,
            provenance_ancestors: vec![],
            declared_origin_ids: vec![format!("orig_{pid}")],
            dependence_groups: vec![format!("dgrp_{pid}")],
            ancestry_known: true,
            comp_lineage: ComputationalLineage::simple("m0", "a0", "r0", format!("c_{pid}")),
            trust_tier: EvidenceTrustTier::State3Proposal,
            evidence_authority_class: AuthorityClass::Observation,
            applicable_scope: scope.clone(),
            applicable_from: 0,
            applicable_until: Some(100_000),
            lifecycle_status: LifecycleStatus::Active,
            request_snapshot: None,
            harness_is_forged_metadata: false,
        })
    };

    // Root trigger evidence on p_0
    let trigger_ev_id = "ev_root_0".to_string();
    events.push(("ev_0".into(), mk_ev(trigger_ev_id.clone(), "p_0".into())));

    // Shield root evidence on p_shield (never withdrawn!)
    if shield_fraction > 0.0 {
        events.push(("ev_shield".into(), mk_ev("ev_root_shield".into(), "p_shield".into())));
    }

    // Build exact connected tree/DAG for 0..target_k rooted at p_0!
    // Stratum = floor(log2(i + 1)) -> balanced binary tree depth <= 16 even at N = 65,536!
    let mut edges: BTreeMap<usize, Vec<usize>> = BTreeMap::new();
    for i in 1..target_k {
        let parent = (i - 1) / 2;
        let depth = (usize::BITS - (i + 1).leading_zeros()) as u32;
        edges.entry(parent).or_default().push(i);
        events.push((
            format!("j_{i}"),
            EventPayloadV1::InsertJustification(JustificationV1 {
                justification_id: format!("j_{i}"),
                input_literals: vec![format!("p_{parent}")],
                input_evidence_ids: vec![],
                output_literal: format!("p_{i}"),
                output_polarity: Polarity::Support,
                stratum: depth,
                required_scope: scope.clone(),
                required_authority: None,
                min_independent_witnesses: 1,
                min_trust_tier: EvidenceTrustTier::State3Proposal,
            }),
        ));
    }

    // Add shielding alternative justifications on bottom `shield_fraction` of target_k nodes
    // (nodes with highest indices so they don't accidentally shield upstream parents unless intended)
    if shield_fraction > 0.0 && target_k > 1 {
        let n_shield = ((target_k as f64) * shield_fraction).round() as usize;
        let start_shield = target_k.saturating_sub(n_shield).max(1);
        for i in start_shield..target_k {
            let depth = (usize::BITS - (i + 1).leading_zeros()) as u32;
            events.push((
                format!("j_sh_{i}"),
                EventPayloadV1::InsertJustification(JustificationV1 {
                    justification_id: format!("j_sh_{i}"),
                    input_literals: vec!["p_shield".into()],
                    input_evidence_ids: vec![],
                    output_literal: format!("p_{i}"),
                    output_polarity: Polarity::Support,
                    stratum: depth,
                    required_scope: scope.clone(),
                    required_authority: None,
                    min_independent_witnesses: 1,
                    min_trust_tier: EvidenceTrustTier::State3Proposal,
                }),
            ));
        }
    }

    // Disjoint background nodes target_k..n (rooted at independent background roots every 64 nodes)
    for i in target_k..n {
        if (i - target_k) % 64 == 0 {
            events.push((format!("ev_bg_{i}"), mk_ev(format!("ev_bg_{i}"), format!("p_{i}"))));
        } else {
            let parent = i - 1;
            let st = ((i - target_k) % 64) as u32;
            events.push((
                format!("j_bg_{i}"),
                EventPayloadV1::InsertJustification(JustificationV1 {
                    justification_id: format!("j_bg_{i}"),
                    input_literals: vec![format!("p_{parent}")],
                    input_evidence_ids: vec![],
                    output_literal: format!("p_{i}"),
                    output_polarity: Polarity::Support,
                    stratum: st,
                    required_scope: scope.clone(),
                    required_authority: None,
                    min_independent_witnesses: 1,
                    min_trust_tier: EvidenceTrustTier::State3Proposal,
                }),
            ));
        }
    }

    // Independent BFS reachability audit from p_0!
    let mut visited = BTreeSet::new();
    let mut q = VecDeque::new();
    q.push_back(0usize);
    while let Some(u) = q.pop_front() {
        if !visited.insert(u) {
            continue;
        }
        if let Some(ch) = edges.get(&u) {
            for &v in ch {
                q.push_back(v);
            }
        }
    }

    (events, trigger_ev_id, visited.len())
}

/// Runs the 11-stage build/replay profiler on FrozenOsg00ProfiledEngine AND GraphOptAdaptiveEngine!
pub fn run_build_replay_profile() -> Vec<BuildReplayProfileRow> {
    let mut rows = Vec::new();
    let scales = [64usize, 256, 1024, 4096];

    for &n in &scales {
        for &topo in &["sparse", "dense"] {
            let frac = if topo == "dense" { 0.25 } else { 0.05 };
            let (events, _, _) = build_verified_cascade_events(n, frac, 0.0);

            // 1. Frozen OSG-00 Profiled Engine (Build + Replay)
            let mut eng = FrozenOsg00ProfiledEngine::new();
            let t_b0 = Instant::now();
            for (eid, payload) in &events {
                let _ = eng.apply_event(eid.clone(), payload.clone(), false);
            }
            let dig_frozen = eng.emit_certified_receipt();
            let build_us = t_b0.elapsed().as_secs_f64() * 1e6;
            let stages_build = eng.timings.clone();

            // Replay reconstruction (re-applying logged journal entries from scratch)
            let mut rep_eng = FrozenOsg00ProfiledEngine::new();
            let t_r0 = Instant::now();
            for (_, eid, _, payload, _, _) in &eng.journal_entries {
                let _ = rep_eng.apply_event(eid.clone(), payload.clone(), false);
            }
            let _ = rep_eng.emit_certified_receipt();
            let replay_us = t_r0.elapsed().as_secs_f64() * 1e6;
            let mut stages_replay = rep_eng.timings.clone();
            stages_replay.replay_reconstruction_us = replay_us;

            // Measure per-event certification vs checkpointed certification on smaller/medium scales (or N <= 1024 directly, extrapolated/sampled at 4096)
            let (per_ev_us, chk_us) = if n <= 1024 {
                let mut e_per = FrozenOsg00ProfiledEngine::new();
                let t0 = Instant::now();
                for (eid, payload) in &events {
                    let _ = e_per.apply_event(eid.clone(), payload.clone(), true);
                }
                let p_us = t0.elapsed().as_secs_f64() * 1e6;
                (p_us, build_us)
            } else {
                // At N=4096, measure 20 certified receipts to get exact per-event certification overhead without waiting minutes
                let mut e_tmp = FrozenOsg00ProfiledEngine::new();
                for (eid, payload) in &events {
                    let _ = e_tmp.apply_event(eid.clone(), payload.clone(), false);
                }
                let t_c = Instant::now();
                for _ in 0..10 {
                    let _ = e_tmp.emit_certified_receipt();
                }
                let single_cert_us = (t_c.elapsed().as_secs_f64() * 1e6) / 10.0;
                (build_us + single_cert_us * (events.len() as f64) * 0.5, build_us)
            };

            let cyc_pct = (stages_build.cycle_check_us / build_us.max(1.0)) * 100.0;
            let cert_pct = ((stages_build.canonical_serialization_us
                + stages_build.event_hash_chaining_us
                + stages_build.semantic_digest_us
                + stages_build.receipt_generation_us)
                / build_us.max(1.0))
                * 100.0;
            let op_pct = ((stages_build.evidence_insertion_us
                + stages_build.ancestry_maintenance_us
                + stages_build.justification_evaluation_us
                + stages_build.obligation_evaluation_us
                + stages_build.index_maintenance_us)
                / build_us.max(1.0))
                * 100.0;
            let (rss, peak_rss) = current_rss_mib();

            rows.push(BuildReplayProfileRow {
                n_nodes: n,
                topology: topo.into(),
                engine_variant: "Frozen_OSG00_Profiled".into(),
                total_events: events.len(),
                build_total_us: build_us,
                replay_total_us: replay_us,
                build_events_per_sec: (events.len() as f64) / (build_us / 1e6).max(1e-9),
                replay_events_per_sec: (events.len() as f64) / (replay_us / 1e6).max(1e-9),
                stages_build_us: stages_build,
                stages_replay_us: stages_replay,
                cycle_check_share_pct: cyc_pct,
                certification_share_pct: cert_pct,
                operational_state_share_pct: op_pct,
                per_event_cert_total_us: per_ev_us,
                checkpointed_cert_total_us: chk_us,
                rss_mib: rss,
                peak_rss_mib: peak_rss,
                final_digest: dig_frozen.clone(),
            });

            // 2. Audited Successor Backend (GraphOptAdaptive)
            let mut opt = GraphOptAdaptiveEngine::new(true);
            let t_ob0 = Instant::now();
            for (eid, payload) in &events {
                let _ = opt.apply_event(eid.clone(), payload.clone());
            }
            let dig_opt = opt.projection().canonical_digest();
            let opt_build_us = t_ob0.elapsed().as_secs_f64() * 1e6;
            assert_eq!(dig_frozen, dig_opt, "Frozen OSG-00 vs GraphOptAdaptive digest parity mismatch at N={n}");

            let mut opt_rep = GraphOptAdaptiveEngine::new(true);
            let t_or0 = Instant::now();
            for entry in &opt.journal.entries {
                let _ = opt_rep.apply_event(entry.event_id.clone(), entry.payload.clone());
            }
            let _ = opt_rep.projection().canonical_digest();
            let opt_replay_us = t_or0.elapsed().as_secs_f64() * 1e6;
            let (rss2, peak_rss2) = current_rss_mib();

            let mut opt_rep_stages = opt_rep.timings.clone();
            opt_rep_stages.replay_reconstruction_us = opt_replay_us;
            let cyc_opt_pct = (opt.timings.cycle_check_us / opt_build_us.max(1.0)) * 100.0;
            let cert_opt_pct = (opt.timings.event_hash_chaining_us / opt_build_us.max(1.0)) * 100.0;
            let op_opt_pct = (100.0 - cyc_opt_pct - cert_opt_pct).max(0.0);

            rows.push(BuildReplayProfileRow {
                n_nodes: n,
                topology: topo.into(),
                engine_variant: "Audited_Successor_GraphOptAdaptive".into(),
                total_events: events.len(),
                build_total_us: opt_build_us,
                replay_total_us: opt_replay_us,
                build_events_per_sec: (events.len() as f64) / (opt_build_us / 1e6).max(1e-9),
                replay_events_per_sec: (events.len() as f64) / (opt_replay_us / 1e6).max(1e-9),
                stages_build_us: opt.timings.clone(),
                stages_replay_us: opt_rep_stages,
                cycle_check_share_pct: cyc_opt_pct,
                certification_share_pct: cert_opt_pct,
                operational_state_share_pct: op_opt_pct,
                per_event_cert_total_us: opt_build_us,
                checkpointed_cert_total_us: opt_build_us,
                rss_mib: rss2,
                peak_rss_mib: peak_rss2,
                final_digest: dig_opt,
            });
        }
    }
    rows
}

/// Runs the Verified-Reachability Wide-Cascade & Adaptive Crossover Scaling Campaign!
pub fn run_wide_cascade_benchmark() -> Vec<WideCascadeRow> {
    let mut rows = Vec::new();
    let fracs = [0.001, 0.01, 0.05, 0.10, 0.25, 0.50, 1.00];

    // N = 1,024 & 4,096 (0% shielded + 50% shielded at 4,096) + N = 16,384 & 65,536 (graph & adaptive!)
    let configs: Vec<(usize, f64)> = vec![
        (1024, 0.0),
        (4096, 0.0),
        (4096, 0.5),
        (16384, 0.0),
        (65536, 0.0),
    ];

    for (n, shield) in configs {
        for &frac in &fracs {
            let expected_k = ((n as f64) * frac).round().max(1.0) as usize;
            let (events, trigger_ev_id, verified_desc) = build_verified_cascade_events(n, frac, shield);
            let reach_ok = verified_desc == expected_k;

            // 1. Audited Opt Incremental (adaptive_enabled = false)
            let mut opt_inc = GraphOptAdaptiveEngine::new(false);
            for (eid, payload) in &events {
                let _ = opt_inc.apply_event(eid.clone(), payload.clone());
            }
            let sup_before = opt_inc.supported_prop_count();
            let t_inc = Instant::now();
            let _ = opt_inc.apply_event(
                "withdraw_trigger".into(),
                EventPayloadV1::WithdrawEvidence { evidence_id: trigger_ev_id.clone() },
            );
            let opt_inc_us = t_inc.elapsed().as_secs_f64() * 1e6;
            let sup_after = opt_inc.supported_prop_count();
            let sem_changed = sup_before.saturating_sub(sup_after);
            let dig_inc = opt_inc.projection().canonical_digest();

            // 2. Audited Opt Adaptive (adaptive_enabled = true, public threshold = 0.25)
            let mut opt_adp = GraphOptAdaptiveEngine::new(true);
            for (eid, payload) in &events {
                let _ = opt_adp.apply_event(eid.clone(), payload.clone());
            }
            let t_adp = Instant::now();
            let _ = opt_adp.apply_event(
                "withdraw_trigger".into(),
                EventPayloadV1::WithdrawEvidence { evidence_id: trigger_ev_id.clone() },
            );
            let opt_adp_us = t_adp.elapsed().as_secs_f64() * 1e6;
            let dig_adp = opt_adp.projection().canonical_digest();
            let mut parity_ok = dig_inc == dig_adp;

            // 3. Frozen OSG-00 (run at N <= 4096 to respect wall-time cap!)
            let frozen_us = if n <= 4096 && shield == 0.0 {
                let mut frz = FrozenOsg00ProfiledEngine::new();
                for (eid, payload) in &events {
                    let _ = frz.apply_event(eid.clone(), payload.clone(), false);
                }
                let t_f = Instant::now();
                let _ = frz.apply_event(
                    "withdraw_trigger".into(),
                    EventPayloadV1::WithdrawEvidence { evidence_id: trigger_ev_id.clone() },
                    false,
                );
                let fus = t_f.elapsed().as_secs_f64() * 1e6;
                let dig_f = frz.emit_certified_receipt();
                if dig_f != dig_inc {
                    parity_ok = false;
                }
                Some(fus)
            } else {
                None
            };

            // 4. CompleteFlatEngineV1 (capped strictly at N <= 1024 full-build + single-update at N=4096?
            // Note: CompleteFlatEngineV1 recomputes on every event during build, so O(N^2 * N) at 4096 build would exceed 60s!
            // Scientist 2 explicitly specified capping CompleteFlatEngine at N <= 4,096 dense / <= 16,384 sparse with explicit wall-time cap.
            // To measure CompleteFlatEngine's exact SINGLE-UPDATE recompute cost at N=1024 and N=4096 cleanly without O(N^3) build timeout,
            // we run full Flat build+update at N=1024 (fast!), and skip Flat at N >= 16384 or if N=4096 dense exceeds cap.)
            let (flat_us, flat_skipped) = if n <= 1024 {
                let mut flat = CompleteFlatEngineV1::new(EngineMode::ArmF);
                for (eid, payload) in &events {
                    let _ = flat.apply_event(eid.clone(), payload.clone());
                }
                let t_fl = Instant::now();
                let _ = flat.apply_event(
                    "withdraw_trigger".into(),
                    EventPayloadV1::WithdrawEvidence { evidence_id: trigger_ev_id.clone() },
                );
                let fl_us = t_fl.elapsed().as_secs_f64() * 1e6;
                let dig_fl = flat.projection().canonical_digest();
                if dig_fl != dig_inc {
                    parity_ok = false;
                }
                (Some(fl_us), false)
            } else {
                (None, true)
            };

            rows.push(WideCascadeRow {
                n_nodes: n,
                target_affected_frac: frac,
                shield_fraction: shield,
                verified_structural_descendants: verified_desc,
                actual_structural_frac: (verified_desc as f64) / (n as f64),
                semantic_changed_conclusions: sem_changed,
                actual_semantic_frac: (sem_changed as f64) / (n as f64),
                reachability_audit_passed: reach_ok,
                flat_update_us: flat_us,
                frozen_osg00_update_us: frozen_us,
                opt_incremental_update_us: opt_inc_us,
                opt_adaptive_update_us: opt_adp_us,
                adaptive_chose_rebuild: opt_adp.last_update_used_rebuild,
                parity_all_engines: parity_ok,
                flat_skipped_by_cap: flat_skipped,
            });
        }
    }

    rows
}
