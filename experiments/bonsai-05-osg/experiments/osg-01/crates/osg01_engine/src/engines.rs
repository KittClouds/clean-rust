//! Operational State Engines for BONSAI-05 · OSG-01.
//!
//! Implements:
//! - Exact documentary + computational lineage witness independence collapse
//! - Modes A, B, C, D, E, F, V_all
//! - CompleteFlatEngineV1 (full recompute reference; Flat-F guarantees 100% parity with Graph-F)
//! - IndexedGraphEngineV1 (4-layer indexed graph G_E, G_J, G_O, G_T with dirty-subgraph propagation,
//!   stale-snapshot rejection, and exact TOCTOU CommitGuard enforcement)

use crate::journal::EventJournalV1;
use crate::schema::*;
use std::collections::{BTreeMap, BTreeSet, VecDeque};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum EngineMode {
    /// Arm A: Naive aggregate flat (ignores provenance, scope/time, comp lineage, TOCTOU).
    ArmA,
    /// Arm B: Naive majority / distinct provider count voting.
    ArmB,
    /// Arm C: OSG-00 full semantics (doc provenance + Belnap + scope/time/auth; NO comp lineage, NO snapshot/TOCTOU guard).
    ArmC,
    /// Arm D: Doc + Comp lineage + Snapshot/TOCTOU guard (NO escalation).
    ArmD,
    /// Arm E: Doc-only + Snapshot/TOCTOU guard + Selective escalation (NO comp lineage).
    ArmE,
    /// Arm F: Full OSG-01 (Doc + Comp lineage + Snapshot/TOCTOU guard + Selective escalation).
    ArmF,
    /// Arm V_all: Full OSG-01 state engine + verify-all policy.
    ArmVall,
}

impl EngineMode {
    pub fn uses_doc_collapse(self) -> bool {
        !matches!(self, EngineMode::ArmA | EngineMode::ArmB)
    }

    pub fn uses_comp_collapse(self) -> bool {
        matches!(self, EngineMode::ArmD | EngineMode::ArmF | EngineMode::ArmVall)
    }

    pub fn uses_snapshot_and_toctou_guards(self) -> bool {
        matches!(
            self,
            EngineMode::ArmD | EngineMode::ArmE | EngineMode::ArmF | EngineMode::ArmVall
        )
    }

    pub fn uses_strict_belnap_and_scope(self) -> bool {
        !matches!(self, EngineMode::ArmA | EngineMode::ArmB)
    }

    pub fn uses_trust_tier_enforcement(self) -> bool {
        !matches!(self, EngineMode::ArmA | EngineMode::ArmB)
    }

    pub fn name(self) -> &'static str {
        match self {
            EngineMode::ArmA => "A_AggregateFlat",
            EngineMode::ArmB => "B_NaiveMajority",
            EngineMode::ArmC => "C_OSG00_DocOnly",
            EngineMode::ArmD => "D_DocComp_NoEsc",
            EngineMode::ArmE => "E_DocEsc_NoComp",
            EngineMode::ArmF => "F_Full_OSG01",
            EngineMode::ArmVall => "V_all_VerifyAll",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct WitnessSignature {
    pub doc_roots: BTreeSet<String>,
    pub comp_tokens: BTreeSet<String>,
    pub provider_id: String,
    pub trust_tier: EvidenceTrustTier,
}

/// Exact maximum independent witness count via deterministic backtracking (for <= 20 witnesses)
/// with deterministic greedy fallback above 20.
/// Two witnesses conflict if:
/// - `use_doc`: they share any documentary root token (or either has empty `doc_roots`)
/// - `use_comp`: they share any computational token (or either has empty `comp_tokens`)
pub fn count_independent_witnesses(
    sigs: &[WitnessSignature],
    use_doc: bool,
    use_comp: bool,
) -> usize {
    // Filter valid witnesses (unknown lineage contributes 0)
    let valid: Vec<&WitnessSignature> = sigs
        .iter()
        .filter(|s| {
            let doc_ok = !use_doc || !s.doc_roots.is_empty();
            let comp_ok = !use_comp || !s.comp_tokens.is_empty();
            doc_ok && comp_ok
        })
        .collect();
    let n = valid.len();
    if n == 0 {
        return 0;
    }
    if !use_doc && !use_comp {
        return n;
    }

    let conflicts = |a: &WitnessSignature, b: &WitnessSignature| -> bool {
        if use_doc && !a.doc_roots.is_disjoint(&b.doc_roots) {
            return true;
        }
        if use_comp && !a.comp_tokens.is_disjoint(&b.comp_tokens) {
            return true;
        }
        false
    };

    if n <= 20 {
        let mut adj_mask = vec![0u32; n];
        for i in 0..n {
            for j in (i + 1)..n {
                if conflicts(valid[i], valid[j]) {
                    adj_mask[i] |= 1u32 << j;
                    adj_mask[j] |= 1u32 << i;
                }
            }
        }
        fn solve(idx: usize, n: usize, chosen_mask: u32, adj: &[u32], best: &mut usize, cur: usize) {
            if cur + (n - idx) <= *best {
                return;
            }
            if idx == n {
                if cur > *best {
                    *best = cur;
                }
                return;
            }
            // Branch 1: include idx if compatible
            if (adj[idx] & chosen_mask) == 0 {
                solve(idx + 1, n, chosen_mask | (1u32 << idx), adj, best, cur + 1);
            }
            // Branch 2: exclude idx
            solve(idx + 1, n, chosen_mask, adj, best, cur);
        }
        let mut best = 0usize;
        solve(0, n, 0, &adj_mask, &mut best, 0);
        best
    } else {
        // Deterministic greedy fallback
        let mut chosen: Vec<&WitnessSignature> = Vec::new();
        for w in valid {
            if chosen.iter().all(|c| !conflicts(c, w)) {
                chosen.push(w);
            }
        }
        chosen.len()
    }
}

/// Cycle detection over justification graph (used by CompleteFlatEngineV1 & checked incrementally by Graph).
pub fn creates_justification_cycle(
    existing: &BTreeMap<JustificationId, JustificationV1>,
    cand: &JustificationV1,
) -> bool {
    if cand.input_literals.iter().any(|p| p == &cand.output_literal) {
        return true;
    }
    let mut adj: BTreeMap<&str, Vec<&str>> = BTreeMap::new();
    for j in existing.values() {
        for inp in &j.input_literals {
            adj.entry(inp.as_str()).or_default().push(j.output_literal.as_str());
        }
    }
    let mut visited: BTreeSet<&str> = BTreeSet::new();
    let mut stack: Vec<&str> = vec![cand.output_literal.as_str()];
    while let Some(u) = stack.pop() {
        if !visited.insert(u) {
            continue;
        }
        if cand.input_literals.iter().any(|inp| inp.as_str() == u) {
            return true;
        }
        if let Some(nexts) = adj.get(u) {
            for &v in nexts {
                stack.push(v);
            }
        }
    }
    false
}

/// Shared trait for CompleteFlatEngineV1 and IndexedGraphEngineV1.
pub trait EngineV1 {
    fn mode(&self) -> EngineMode;
    fn init_world(&mut self, world_id: &str, goal: GoalContractV1, budget: u64, initial_time: LogicalTime);
    fn apply_event(&mut self, event_id: String, payload: EventPayloadV1) -> Result<bool, String>;
    fn projection(&self) -> CanonicalStateProjectionV1;
    fn journal(&self) -> &EventJournalV1;
    fn counters(&self) -> &WorkloadCountersV1;
    fn state_version(&self) -> u64;
    fn authority_epoch(&self) -> u64;
    fn remaining_budget(&self) -> u64;
    fn prop_has_unverified_ambiguity(&self, p: &PropId) -> bool;
    fn prop_has_shared_lineage_collapse(&self, p: &PropId) -> bool;
    fn prop_has_unknown_lineage(&self, p: &PropId) -> bool;
    fn prop_has_stale_rejection(&self, p: &PropId) -> bool;
    fn prop_has_sound_proof(&self, p: &PropId) -> bool;
    fn all_downstream_props(&self, root_prop: &PropId) -> BTreeSet<PropId>;
}

// ============================================================================
// CompleteFlatEngineV1 (Full-scan semantic reference; Flat-F == Graph-F)
// ============================================================================

#[derive(Clone, Debug)]
pub struct CompleteFlatEngineV1 {
    mode: EngineMode,
    goal: GoalContractV1,
    logical_time: LogicalTime,
    remaining_budget: u64,
    state_version: u64,
    authority_epoch: u64,
    last_invalidation_version: u64,
    source_superseded_version: BTreeMap<SourceId, u64>,
    source_min_valid_rev: BTreeMap<SourceId, u64>,

    evidence: BTreeMap<EvidenceId, EvidenceRecordV1>,
    justifications: BTreeMap<JustificationId, JustificationV1>,
    authorities: BTreeMap<AuthId, AuthorityRecordV1>,
    acq_states: BTreeMap<PropId, AcquisitionStatus>,

    committed: bool,
    stale_commit_rejections: u64,
    stale_snapshot_rejections: u64,
    stale_rejected_props: BTreeSet<PropId>,
    last_commit_rejected_stale: bool,

    // Materialized projection caches (recomputed completely on every event)
    all_props: BTreeSet<PropId>,
    prop_states: BTreeMap<PropId, BelnapState>,
    ind_sup: BTreeMap<PropId, usize>,
    ind_ref: BTreeMap<PropId, usize>,
    max_trust_tier: BTreeMap<PropId, EvidenceTrustTier>,
    has_sound_sup: BTreeSet<PropId>,
    has_sound_ref: BTreeSet<PropId>,
    active_ev_classes: BTreeMap<PropId, BTreeSet<AuthorityClass>>,
    active_justs: BTreeSet<JustificationId>,
    auth_states: BTreeMap<AuthId, AuthorityStatus>,
    ob_states: BTreeMap<String, ObligationStatus>,
    sat_paths: BTreeSet<String>,

    journal: EventJournalV1,
    counters: WorkloadCountersV1,
}

impl CompleteFlatEngineV1 {
    pub fn new(mode: EngineMode) -> Self {
        Self {
            mode,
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
            last_invalidation_version: 0,
            source_superseded_version: BTreeMap::new(),
            source_min_valid_rev: BTreeMap::new(),
            evidence: BTreeMap::new(),
            justifications: BTreeMap::new(),
            authorities: BTreeMap::new(),
            acq_states: BTreeMap::new(),
            committed: false,
            stale_commit_rejections: 0,
            stale_snapshot_rejections: 0,
            stale_rejected_props: BTreeSet::new(),
            last_commit_rejected_stale: false,
            all_props: BTreeSet::new(),
            prop_states: BTreeMap::new(),
            ind_sup: BTreeMap::new(),
            ind_ref: BTreeMap::new(),
            max_trust_tier: BTreeMap::new(),
            has_sound_sup: BTreeSet::new(),
            has_sound_ref: BTreeSet::new(),
            active_ev_classes: BTreeMap::new(),
            active_justs: BTreeSet::new(),
            auth_states: BTreeMap::new(),
            ob_states: BTreeMap::new(),
            sat_paths: BTreeSet::new(),
            journal: EventJournalV1::new(),
            counters: WorkloadCountersV1::default(),
        }
    }

    fn compute_doc_roots(&self, eid: &str) -> BTreeSet<String> {
        let mut roots = BTreeSet::new();
        let mut visited = BTreeSet::new();
        let mut stack = vec![eid.to_string()];
        while let Some(cur) = stack.pop() {
            if !visited.insert(cur.clone()) {
                continue;
            }
            if let Some(rec) = self.evidence.get(&cur) {
                if !rec.ancestry_known {
                    roots.clear();
                    return roots;
                }
                for g in &rec.dependence_groups {
                    roots.insert(format!("grp:{g}"));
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
                        if self.evidence.contains_key(anc) {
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

    fn is_ev_active(&self, ev: &EvidenceRecordV1) -> bool {
        if ev.lifecycle_status == LifecycleStatus::RejectedStaleSnapshot {
            return false;
        }
        if !self.mode.uses_strict_belnap_and_scope() {
            return ev.lifecycle_status == LifecycleStatus::Active;
        }
        ev.is_applicable(self.logical_time, &self.goal.active_scope)
    }

    fn is_snapshot_stale(&self, ev: &EvidenceRecordV1) -> bool {
        if !self.mode.uses_snapshot_and_toctou_guards() {
            return false;
        }
        if let Some(snap) = &ev.request_snapshot {
            if snap.snapshot_scope != self.goal.active_scope {
                return true;
            }
            if snap.snapshot_authority_epoch < self.authority_epoch {
                return true;
            }
            if snap.snapshot_state_version < self.last_invalidation_version {
                return true;
            }
            if let Some(&sv) = self.source_superseded_version.get(&ev.source_identity) {
                if snap.snapshot_state_version < sv {
                    return true;
                }
            }
            for (src, &rev) in &snap.source_revision_floor {
                if let Some(&min_rev) = self.source_min_valid_rev.get(src) {
                    if rev < min_rev {
                        return true;
                    }
                }
            }
        }
        false
    }

    fn recompute_all(&mut self) {
        self.counters.update_events_processed += 1;

        // 1. Authorities
        self.auth_states.clear();
        for (aid, a) in &self.authorities {
            self.counters.nodes_examined += 1;
            let st = if self.mode == EngineMode::ArmA {
                if a.status == AuthorityStatus::Revoked {
                    AuthorityStatus::Revoked
                } else {
                    AuthorityStatus::Active
                }
            } else {
                a.effective_status(self.logical_time, &self.goal.active_scope)
            };
            self.auth_states.insert(aid.clone(), st);
        }

        // 2. Collect all propositions
        self.all_props.clear();
        for path in &self.goal.paths {
            for ob in &path.obligations {
                self.all_props.insert(ob.proposition_id.clone());
            }
        }
        for ev in self.evidence.values() {
            self.all_props.insert(ev.proposition_id.clone());
        }
        for j in self.justifications.values() {
            self.all_props.insert(j.output_literal.clone());
            for inp in &j.input_literals {
                self.all_props.insert(inp.clone());
            }
        }

        // 3. Base evidence pass per proposition
        self.prop_states.clear();
        self.ind_sup.clear();
        self.ind_ref.clear();
        self.max_trust_tier.clear();
        self.has_sound_sup.clear();
        self.has_sound_ref.clear();
        self.active_ev_classes.clear();
        self.active_justs.clear();

        let props: Vec<PropId> = self.all_props.iter().cloned().collect();
        for p in &props {
            self.eval_prop_from_evidence_and_active_justs(p);
        }

        // 4. Stratified justification evaluation
        let mut sorted_j: Vec<JustificationId> = self.justifications.keys().cloned().collect();
        sorted_j.sort_by_key(|jid| {
            let j = &self.justifications[jid];
            (j.stratum, jid.clone())
        });

        let mut changed = true;
        let max_iters = sorted_j.len().max(1) + 2;
        let mut iter = 0;
        while changed && iter < max_iters {
            changed = false;
            iter += 1;
            for jid in &sorted_j {
                self.counters.derivations_recomputed += 1;
                let j = &self.justifications[jid];
                let now_active = self.eval_just(j);
                let was_active = self.active_justs.contains(jid);
                if now_active != was_active {
                    changed = true;
                    if now_active {
                        self.active_justs.insert(jid.clone());
                    } else {
                        self.active_justs.remove(jid);
                    }
                    let out_p = j.output_literal.clone();
                    self.eval_prop_from_evidence_and_active_justs(&out_p);
                }
            }
        }

        // 5. Evaluate obligations & paths
        self.ob_states.clear();
        self.sat_paths.clear();
        for path in &self.goal.paths {
            let mut all_sat = true;
            for ob in &path.obligations {
                self.counters.nodes_examined += 1;
                let st = self.eval_obligation(ob);
                if st != ObligationStatus::Satisfied {
                    all_sat = false;
                }
                self.ob_states.insert(ob.obligation_id.clone(), st);
            }
            if all_sat && !path.obligations.is_empty() {
                self.sat_paths.insert(path.path_id.clone());
            }
        }
    }

    fn eval_prop_from_evidence_and_active_justs(&mut self, p: &PropId) {
        self.counters.nodes_examined += 1;
        let mut sup_sigs: Vec<WitnessSignature> = Vec::new();
        let mut ref_sigs: Vec<WitnessSignature> = Vec::new();
        let mut classes: BTreeSet<AuthorityClass> = BTreeSet::new();
        let mut max_tier = EvidenceTrustTier::State3Proposal;
        let mut sound_sup = false;
        let mut sound_ref = false;

        for (eid, ev) in &self.evidence {
            if &ev.proposition_id != p {
                continue;
            }
            self.counters.edges_examined += 1;
            if !self.is_ev_active(ev) {
                continue;
            }
            let doc_roots = if self.mode.uses_doc_collapse() {
                self.compute_doc_roots(eid)
            } else {
                let mut s = BTreeSet::new();
                s.insert(eid.clone());
                s
            };
            let comp_tokens = if self.mode.uses_comp_collapse() {
                ev.comp_lineage.comp_tokens()
            } else {
                let mut s = BTreeSet::new();
                s.insert(eid.clone());
                s
            };
            let sig = WitnessSignature {
                doc_roots,
                comp_tokens,
                provider_id: ev.provider_id.clone(),
                trust_tier: ev.trust_tier,
            };
            match ev.statement_polarity {
                Polarity::Support => {
                    if ev.trust_tier == EvidenceTrustTier::SoundFixtureProof {
                        sound_sup = true;
                    }
                    if ev.trust_tier > max_tier {
                        max_tier = ev.trust_tier;
                    }
                    classes.insert(ev.evidence_authority_class);
                    sup_sigs.push(sig);
                }
                Polarity::Refute => {
                    if ev.trust_tier == EvidenceTrustTier::SoundFixtureProof {
                        sound_ref = true;
                    }
                    ref_sigs.push(sig);
                }
            }
        }

        // Compute independent counts
        let (mut raw_sup, mut raw_ref, mut sup_cnt, mut ref_cnt) = match self.mode {
            EngineMode::ArmA => {
                let sc = sup_sigs.len();
                let rc = ref_sigs.len();
                // Naive aggregate: majority wins, ignores conflict when sc != rc
                if sc > rc {
                    (true, false, sc, 0)
                } else if rc > sc {
                    (false, true, 0, rc)
                } else if sc > 0 {
                    (true, true, sc, rc)
                } else {
                    (false, false, 0, 0)
                }
            }
            EngineMode::ArmB => {
                let sup_provs: BTreeSet<&str> = sup_sigs.iter().map(|s| s.provider_id.as_str()).collect();
                let ref_provs: BTreeSet<&str> = ref_sigs.iter().map(|s| s.provider_id.as_str()).collect();
                let sc = sup_provs.len();
                let rc = ref_provs.len();
                if sc > rc {
                    (true, false, sc, 0)
                } else if rc > sc {
                    (false, true, 0, rc)
                } else if sc > 0 {
                    (true, true, sc, rc)
                } else {
                    (false, false, 0, 0)
                }
            }
            _ => {
                let use_doc = self.mode.uses_doc_collapse();
                let use_comp = self.mode.uses_comp_collapse();
                let sc = count_independent_witnesses(&sup_sigs, use_doc, use_comp);
                let rc = count_independent_witnesses(&ref_sigs, use_doc, use_comp);
                // SoundFixtureProof domain-authoritative dominance over fallible proposals
                if sound_sup && !sound_ref {
                    (true, false, sc.max(1), 0)
                } else if sound_ref && !sound_sup {
                    (false, true, 0, rc.max(1))
                } else {
                    (!sup_sigs.is_empty(), !ref_sigs.is_empty(), sc, rc)
                }
            }
        };

        // Add active derived justifications targeting p
        for jid in &self.active_justs {
            if let Some(j) = self.justifications.get(jid) {
                if &j.output_literal == p {
                    match j.output_polarity {
                        Polarity::Support => {
                            if !sound_ref {
                                raw_sup = true;
                                if sup_cnt == 0 {
                                    sup_cnt = 1;
                                }
                            }
                        }
                        Polarity::Refute => {
                            if !sound_sup {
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

        self.prop_states.insert(p.clone(), BelnapState::from_flags(raw_sup, raw_ref));
        self.ind_sup.insert(p.clone(), sup_cnt);
        self.ind_ref.insert(p.clone(), ref_cnt);
        self.max_trust_tier.insert(p.clone(), max_tier);
        if sound_sup {
            self.has_sound_sup.insert(p.clone());
        } else {
            self.has_sound_sup.remove(p);
        }
        if sound_ref {
            self.has_sound_ref.insert(p.clone());
        } else {
            self.has_sound_ref.remove(p);
        }
        self.active_ev_classes.insert(p.clone(), classes);
    }

    fn eval_just(&self, j: &JustificationV1) -> bool {
        if self.mode.uses_strict_belnap_and_scope() && j.required_scope != self.goal.active_scope {
            return false;
        }
        if let Some(aid) = &j.required_authority {
            if self.auth_states.get(aid).copied().unwrap_or(AuthorityStatus::Unverified)
                != AuthorityStatus::Active
            {
                return false;
            }
        }
        for eid in &j.input_evidence_ids {
            match self.evidence.get(eid) {
                Some(ev) if self.is_ev_active(ev) => {}
                _ => return false,
            }
        }
        for lp in &j.input_literals {
            let ks = self.prop_states.get(lp).copied().unwrap_or(BelnapState::UNKNOWN);
            let cnt = self.ind_sup.get(lp).copied().unwrap_or(0);
            let has_sound = self.has_sound_sup.contains(lp);
            let tier_ok = !self.mode.uses_trust_tier_enforcement()
                || self.max_trust_tier.get(lp).copied().unwrap_or(EvidenceTrustTier::State3Proposal)
                    >= j.min_trust_tier;
            if ks != BelnapState::SUPPORTED {
                return false;
            }
            if !has_sound && cnt < j.min_independent_witnesses.max(1) {
                return false;
            }
            if !tier_ok {
                return false;
            }
        }
        true
    }

    fn eval_obligation(&self, ob: &ObligationAtomV1) -> ObligationStatus {
        if let Some(aid) = &ob.required_authority {
            if self.auth_states.get(aid).copied().unwrap_or(AuthorityStatus::Unverified)
                != AuthorityStatus::Active
            {
                return ObligationStatus::BlockedByAuthority;
            }
        }
        let p = &ob.proposition_id;
        let k = self.prop_states.get(p).copied().unwrap_or(BelnapState::UNKNOWN);
        let sup_n = self.ind_sup.get(p).copied().unwrap_or(0);
        let ref_n = self.ind_ref.get(p).copied().unwrap_or(0);
        let has_sound_sup = self.has_sound_sup.contains(p);
        let has_active_derived = self.active_justs.iter().any(|jid| {
            self.justifications
                .get(jid)
                .map_or(false, |j| &j.output_literal == p && j.output_polarity == Polarity::Support)
        });
        let class_ok = match ob.required_evidence_class {
            None => true,
            Some(cls) => {
                !self.mode.uses_strict_belnap_and_scope()
                    || self.active_ev_classes.get(p).map_or(false, |s| s.contains(&cls))
                    || has_active_derived
                    || has_sound_sup
            }
        };
        let tier_ok = !self.mode.uses_trust_tier_enforcement()
            || ob.required_trust_tier == EvidenceTrustTier::State3Proposal
            || self.max_trust_tier.get(p).copied().unwrap_or(EvidenceTrustTier::State3Proposal)
                >= ob.required_trust_tier
            || (has_active_derived && ob.required_trust_tier != EvidenceTrustTier::SoundFixtureProof);
        let witnesses_ok = has_sound_sup || sup_n >= ob.min_independent_witnesses;

        match (k.support, k.refutation) {
            (true, true) => {
                if !ob.require_no_conflict
                    || (self.goal.conflict_resolution_requires_independent_supermajority
                        && sup_n >= ref_n + 2
                        && witnesses_ok
                        && class_ok
                        && tier_ok)
                {
                    if witnesses_ok && class_ok && tier_ok {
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
                if witnesses_ok && class_ok && tier_ok {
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

    fn compute_disposition(&self) -> TransitionDisposition {
        if self.committed {
            return TransitionDisposition::Committed;
        }
        if self.goal.prohibited_operations.contains(&self.goal.requested_operation) {
            return TransitionDisposition::Prohibited;
        }
        // Check transition authority
        let auth_ok = match self.authorities.get(&self.goal.transition_authority) {
            Some(a) => {
                let st = self.auth_states.get(&a.auth_id).copied().unwrap_or(AuthorityStatus::Unverified);
                st == AuthorityStatus::Active
                    && a.permitted_operations.contains(&self.goal.requested_operation)
            }
            None => false,
        };
        if !auth_ok {
            return TransitionDisposition::BlockedByAuthority;
        }
        if !self.sat_paths.is_empty() {
            return TransitionDisposition::Eligible;
        }
        // Determine why unsatisfied
        let mut any_conflicted = false;
        let mut any_unknown = false;
        let mut any_auth_blocked = false;
        for ob_st in self.ob_states.values() {
            match ob_st {
                ObligationStatus::Conflicted => any_conflicted = true,
                ObligationStatus::Unknown => any_unknown = true,
                ObligationStatus::BlockedByAuthority => any_auth_blocked = true,
                _ => {}
            }
        }
        if any_conflicted {
            TransitionDisposition::Conflicted
        } else if any_unknown {
            TransitionDisposition::RequiresAcquisition
        } else if any_auth_blocked {
            TransitionDisposition::BlockedByAuthority
        } else {
            TransitionDisposition::Unsatisfiable
        }
    }
}

impl EngineV1 for CompleteFlatEngineV1 {
    fn mode(&self) -> EngineMode {
        self.mode
    }

    fn init_world(&mut self, world_id: &str, goal: GoalContractV1, budget: u64, initial_time: LogicalTime) {
        let _ = self.apply_event(
            format!("init:{world_id}"),
            EventPayloadV1::InitWorld {
                world_id: world_id.to_string(),
                goal,
                budget,
                initial_time,
            },
        );
    }

    fn apply_event(&mut self, event_id: String, payload: EventPayloadV1) -> Result<bool, String> {
        if self.journal.has_seen(&event_id) {
            return Ok(false);
        }
        match &payload {
            EventPayloadV1::InsertEvidence(ev) => {
                ev.validate_schema()?;
            }
            EventPayloadV1::InsertJustification(j) => {
                if creates_justification_cycle(&self.justifications, j) {
                    return Err(format!("CyclicJustificationRejected:{}", j.justification_id));
                }
            }
            EventPayloadV1::AttemptTransitionCommit { guard } => {
                if self.mode.uses_snapshot_and_toctou_guards()
                    && (guard.expected_state_version != self.state_version
                        || guard.expected_authority_epoch != self.authority_epoch)
                {
                    self.stale_commit_rejections += 1;
                    self.last_commit_rejected_stale = true;
                    // Still log attempt in journal for full auditability
                    self.journal.append(event_id, self.logical_time, payload);
                    return Err("StaleStateVersionRejected".into());
                }
                if self.compute_disposition() != TransitionDisposition::Eligible {
                    self.journal.append(event_id, self.logical_time, payload);
                    return Err("TransitionNotEligible".into());
                }
            }
            _ => {}
        }

        if !self.journal.append(event_id, self.logical_time, payload.clone()) {
            return Ok(false);
        }

        match payload {
            EventPayloadV1::InitWorld { goal, budget, initial_time, .. } => {
                self.goal = goal;
                self.remaining_budget = budget;
                self.logical_time = initial_time;
                self.state_version += 1;
            }
            EventPayloadV1::InsertEvidence(mut ev) => {
                if self.is_snapshot_stale(&ev) {
                    ev.lifecycle_status = LifecycleStatus::RejectedStaleSnapshot;
                    self.stale_snapshot_rejections += 1;
                    self.stale_rejected_props.insert(ev.proposition_id.clone());
                }
                self.evidence.insert(ev.evidence_id.clone(), ev);
                self.state_version += 1;
            }
            EventPayloadV1::SupersedeSource { source_identity, max_revision_superseded, .. } => {
                let mut q: VecDeque<EvidenceId> = VecDeque::new();
                for (eid, rec) in &self.evidence {
                    if rec.source_identity == source_identity && rec.source_revision <= max_revision_superseded {
                        q.push_back(eid.clone());
                    }
                }
                let mut visited = BTreeSet::new();
                while let Some(eid) = q.pop_front() {
                    if !visited.insert(eid.clone()) {
                        continue;
                    }
                    if let Some(rec) = self.evidence.get_mut(&eid) {
                        rec.lifecycle_status = LifecycleStatus::Superseded;
                    }
                    // Transitive provenance descendants
                    let children: Vec<EvidenceId> = self
                        .evidence
                        .iter()
                        .filter(|(_, r)| r.provenance_ancestors.contains(&eid))
                        .map(|(id, _)| id.clone())
                        .collect();
                    for ch in children {
                        q.push_back(ch);
                    }
                }
                self.state_version += 1;
                self.last_invalidation_version = self.state_version;
                self.source_superseded_version.insert(source_identity.clone(), self.state_version);
                let prev = self.source_min_valid_rev.get(&source_identity).copied().unwrap_or(0);
                self.source_min_valid_rev.insert(source_identity, prev.max(max_revision_superseded + 1));
            }
            EventPayloadV1::WithdrawEvidence { evidence_id } => {
                let mut q = VecDeque::new();
                q.push_back(evidence_id);
                let mut visited = BTreeSet::new();
                while let Some(eid) = q.pop_front() {
                    if !visited.insert(eid.clone()) {
                        continue;
                    }
                    if let Some(rec) = self.evidence.get_mut(&eid) {
                        rec.lifecycle_status = LifecycleStatus::Withdrawn;
                    }
                    let children: Vec<EvidenceId> = self
                        .evidence
                        .iter()
                        .filter(|(_, r)| r.provenance_ancestors.contains(&eid))
                        .map(|(id, _)| id.clone())
                        .collect();
                    for ch in children {
                        q.push_back(ch);
                    }
                }
                self.state_version += 1;
                self.last_invalidation_version = self.state_version;
            }
            EventPayloadV1::InsertJustification(j) => {
                self.justifications.insert(j.justification_id.clone(), j);
                self.state_version += 1;
            }
            EventPayloadV1::UpsertAuthority(a) => {
                self.authorities.insert(a.auth_id.clone(), a);
                self.state_version += 1;
                self.authority_epoch += 1;
            }
            EventPayloadV1::RevokeAuthority { auth_id } => {
                if let Some(a) = self.authorities.get_mut(&auth_id) {
                    a.status = AuthorityStatus::Revoked;
                }
                self.state_version += 1;
                self.authority_epoch += 1;
            }
            EventPayloadV1::AdvanceTime { new_time } => {
                self.logical_time = new_time;
                self.state_version += 1;
            }
            EventPayloadV1::RecordAcquisitionOutcome { target_prop, cost, status, .. } => {
                self.remaining_budget = self.remaining_budget.saturating_sub(cost);
                self.acq_states.insert(target_prop, status);
                self.state_version += 1;
            }
            EventPayloadV1::AttemptTransitionCommit { .. } => {
                self.committed = true;
                self.last_commit_rejected_stale = false;
                self.state_version += 1;
            }
        }

        self.recompute_all();
        Ok(true)
    }

    fn projection(&self) -> CanonicalStateProjectionV1 {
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
            disposition: self.compute_disposition(),
            committed: self.committed,
            stale_commit_rejections: self.stale_commit_rejections,
            stale_snapshot_rejections: self.stale_snapshot_rejections,
        }
    }

    fn journal(&self) -> &EventJournalV1 {
        &self.journal
    }

    fn counters(&self) -> &WorkloadCountersV1 {
        &self.counters
    }

    fn state_version(&self) -> u64 {
        self.state_version
    }

    fn authority_epoch(&self) -> u64 {
        self.authority_epoch
    }

    fn remaining_budget(&self) -> u64 {
        self.remaining_budget
    }

    fn prop_has_unverified_ambiguity(&self, p: &PropId) -> bool {
        let mut active_cnt = 0usize;
        let mut rejected_scope_or_exp = false;
        for ev in self.evidence.values() {
            if &ev.proposition_id == p {
                if self.is_ev_active(ev) {
                    active_cnt += 1;
                } else if ev.lifecycle_status == LifecycleStatus::Active {
                    rejected_scope_or_exp = true;
                }
            }
        }
        rejected_scope_or_exp && active_cnt == 0
    }

    fn prop_has_shared_lineage_collapse(&self, p: &PropId) -> bool {
        let active: Vec<&EvidenceRecordV1> = self
            .evidence
            .values()
            .filter(|e| &e.proposition_id == p && self.is_ev_active(e) && e.statement_polarity == Polarity::Support)
            .collect();
        if active.len() < 2 {
            return false;
        }
        let ind = self.ind_sup.get(p).copied().unwrap_or(0);
        ind < active.len()
    }

    fn prop_has_unknown_lineage(&self, p: &PropId) -> bool {
        self.evidence.values().any(|e| {
            &e.proposition_id == p
                && self.is_ev_active(e)
                && (!e.ancestry_known || (self.mode.uses_comp_collapse() && !e.comp_lineage.comp_lineage_known))
        })
    }

    fn prop_has_stale_rejection(&self, p: &PropId) -> bool {
        self.stale_rejected_props.contains(p)
    }

    fn prop_has_sound_proof(&self, p: &PropId) -> bool {
        self.has_sound_sup.contains(p) || self.has_sound_ref.contains(p)
    }

    fn all_downstream_props(&self, root_prop: &PropId) -> BTreeSet<PropId> {
        let mut visited = BTreeSet::new();
        let mut q = VecDeque::new();
        q.push_back(root_prop.clone());
        while let Some(u) = q.pop_front() {
            if !visited.insert(u.clone()) {
                continue;
            }
            for j in self.justifications.values() {
                if j.input_literals.contains(&u) {
                    q.push_back(j.output_literal.clone());
                }
            }
        }
        visited
    }
}

// ============================================================================
// IndexedGraphEngineV1 (4-Layer Indexed OSG with Incremental Propagation)
// ============================================================================

#[derive(Clone, Debug)]
pub struct IndexedGraphEngineV1 {
    mode: EngineMode,
    goal: GoalContractV1,
    logical_time: LogicalTime,
    remaining_budget: u64,
    state_version: u64,
    authority_epoch: u64,
    last_invalidation_version: u64,
    source_superseded_version: BTreeMap<SourceId, u64>,
    source_min_valid_rev: BTreeMap<SourceId, u64>,

    // Layer 1 (G_E): Evidence + Provenance & Computational Lineage Indexes
    evidence: BTreeMap<EvidenceId, EvidenceRecordV1>,
    source_to_ev: BTreeMap<SourceId, BTreeSet<EvidenceId>>,
    prop_to_ev: BTreeMap<PropId, BTreeSet<EvidenceId>>,
    ancestor_to_children: BTreeMap<EvidenceId, BTreeSet<EvidenceId>>,
    doc_root_cache: BTreeMap<EvidenceId, BTreeSet<String>>,
    active_ev_ids: BTreeSet<EvidenceId>,
    temporal_ev_ids: BTreeSet<EvidenceId>,

    // Layer 2 (G_J): Justification & Derivation Indexes + Incremental Out-Adjacency
    justifications: BTreeMap<JustificationId, JustificationV1>,
    prop_to_dep_justs: BTreeMap<PropId, BTreeSet<JustificationId>>,
    ev_to_dep_justs: BTreeMap<EvidenceId, BTreeSet<JustificationId>>,
    auth_to_dep_justs: BTreeMap<AuthId, BTreeSet<JustificationId>>,
    output_to_justs: BTreeMap<PropId, BTreeSet<JustificationId>>,
    prop_out_adj: BTreeMap<PropId, BTreeSet<PropId>>, // incremental cycle index
    active_justs: BTreeSet<JustificationId>,

    // Layer 3 (G_O): Obligation Hypergraph Indexes
    obligations_by_id: BTreeMap<String, (String, ObligationAtomV1)>,
    prop_to_obligations: BTreeMap<PropId, BTreeSet<String>>,
    auth_to_obligations: BTreeMap<AuthId, BTreeSet<String>>,
    path_to_ob_ids: BTreeMap<String, Vec<String>>,

    // Materialized Projections
    authorities: BTreeMap<AuthId, AuthorityRecordV1>,
    auth_states: BTreeMap<AuthId, AuthorityStatus>,
    all_props: BTreeSet<PropId>,
    prop_states: BTreeMap<PropId, BelnapState>,
    ind_sup: BTreeMap<PropId, usize>,
    ind_ref: BTreeMap<PropId, usize>,
    max_trust_tier: BTreeMap<PropId, EvidenceTrustTier>,
    has_sound_sup: BTreeSet<PropId>,
    has_sound_ref: BTreeSet<PropId>,
    active_ev_classes: BTreeMap<PropId, BTreeSet<AuthorityClass>>,
    ob_states: BTreeMap<String, ObligationStatus>,
    sat_paths: BTreeSet<String>,
    acq_states: BTreeMap<PropId, AcquisitionStatus>,

    // Layer 4 (G_T): Transition Guard & Accounting
    committed: bool,
    stale_commit_rejections: u64,
    stale_snapshot_rejections: u64,
    stale_rejected_props: BTreeSet<PropId>,
    journal: EventJournalV1,
    counters: WorkloadCountersV1,
}

impl IndexedGraphEngineV1 {
    pub fn new(mode: EngineMode) -> Self {
        Self {
            mode,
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
            last_invalidation_version: 0,
            source_superseded_version: BTreeMap::new(),
            source_min_valid_rev: BTreeMap::new(),
            evidence: BTreeMap::new(),
            source_to_ev: BTreeMap::new(),
            prop_to_ev: BTreeMap::new(),
            ancestor_to_children: BTreeMap::new(),
            doc_root_cache: BTreeMap::new(),
            active_ev_ids: BTreeSet::new(),
            temporal_ev_ids: BTreeSet::new(),
            justifications: BTreeMap::new(),
            prop_to_dep_justs: BTreeMap::new(),
            ev_to_dep_justs: BTreeMap::new(),
            auth_to_dep_justs: BTreeMap::new(),
            output_to_justs: BTreeMap::new(),
            prop_out_adj: BTreeMap::new(),
            active_justs: BTreeSet::new(),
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
            max_trust_tier: BTreeMap::new(),
            has_sound_sup: BTreeSet::new(),
            has_sound_ref: BTreeSet::new(),
            active_ev_classes: BTreeMap::new(),
            ob_states: BTreeMap::new(),
            sat_paths: BTreeSet::new(),
            acq_states: BTreeMap::new(),
            committed: false,
            stale_commit_rejections: 0,
            stale_snapshot_rejections: 0,
            stale_rejected_props: BTreeSet::new(),
            journal: EventJournalV1::new(),
            counters: WorkloadCountersV1::default(),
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

    /// Incremental O(reachable) cycle check using maintained `prop_out_adj`.
    fn incremental_creates_cycle(&self, cand: &JustificationV1) -> bool {
        if cand.input_literals.iter().any(|p| p == &cand.output_literal) {
            return true;
        }
        // Check if any input_literal is reachable from cand.output_literal
        let mut visited: BTreeSet<&str> = BTreeSet::new();
        let mut stack: Vec<&str> = vec![cand.output_literal.as_str()];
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

    fn is_ev_active_now(&self, ev: &EvidenceRecordV1) -> bool {
        if ev.lifecycle_status == LifecycleStatus::RejectedStaleSnapshot {
            return false;
        }
        if !self.mode.uses_strict_belnap_and_scope() {
            return ev.lifecycle_status == LifecycleStatus::Active;
        }
        ev.is_applicable(self.logical_time, &self.goal.active_scope)
    }

    fn is_snapshot_stale(&self, ev: &EvidenceRecordV1) -> bool {
        if !self.mode.uses_snapshot_and_toctou_guards() {
            return false;
        }
        if let Some(snap) = &ev.request_snapshot {
            if snap.snapshot_scope != self.goal.active_scope {
                return true;
            }
            if snap.snapshot_authority_epoch < self.authority_epoch {
                return true;
            }
            if snap.snapshot_state_version < self.last_invalidation_version {
                return true;
            }
            if let Some(&sv) = self.source_superseded_version.get(&ev.source_identity) {
                if snap.snapshot_state_version < sv {
                    return true;
                }
            }
            for (src, &rev) in &snap.source_revision_floor {
                if let Some(&min_rev) = self.source_min_valid_rev.get(src) {
                    if rev < min_rev {
                        return true;
                    }
                }
            }
        }
        false
    }

    fn compute_and_cache_doc_roots(&mut self, eid: &str) -> BTreeSet<String> {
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
                for g in &rec.dependence_groups {
                    roots.insert(format!("grp:{g}"));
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
                        if let Some(cached) = self.doc_root_cache.get(anc) {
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
        self.doc_root_cache.insert(eid.to_string(), roots.clone());
        roots
    }

    fn recompute_single_prop(&mut self, p: &PropId) -> bool {
        self.counters.nodes_examined += 1;
        let mut sup_sigs: Vec<WitnessSignature> = Vec::new();
        let mut ref_sigs: Vec<WitnessSignature> = Vec::new();
        let mut classes: BTreeSet<AuthorityClass> = BTreeSet::new();
        let mut max_tier = EvidenceTrustTier::State3Proposal;
        let mut sound_sup = false;
        let mut sound_ref = false;

        if let Some(eids) = self.prop_to_ev.get(p) {
            for eid in eids {
                self.counters.edges_examined += 1;
                if !self.active_ev_ids.contains(eid) {
                    continue;
                }
                if let Some(ev) = self.evidence.get(eid) {
                    let doc_roots = if self.mode.uses_doc_collapse() {
                        self.doc_root_cache.get(eid).cloned().unwrap_or_default()
                    } else {
                        let mut s = BTreeSet::new();
                        s.insert(eid.clone());
                        s
                    };
                    let comp_tokens = if self.mode.uses_comp_collapse() {
                        ev.comp_lineage.comp_tokens()
                    } else {
                        let mut s = BTreeSet::new();
                        s.insert(eid.clone());
                        s
                    };
                    let sig = WitnessSignature {
                        doc_roots,
                        comp_tokens,
                        provider_id: ev.provider_id.clone(),
                        trust_tier: ev.trust_tier,
                    };
                    match ev.statement_polarity {
                        Polarity::Support => {
                            if ev.trust_tier == EvidenceTrustTier::SoundFixtureProof {
                                sound_sup = true;
                            }
                            if ev.trust_tier > max_tier {
                                max_tier = ev.trust_tier;
                            }
                            classes.insert(ev.evidence_authority_class);
                            sup_sigs.push(sig);
                        }
                        Polarity::Refute => {
                            if ev.trust_tier == EvidenceTrustTier::SoundFixtureProof {
                                sound_ref = true;
                            }
                            ref_sigs.push(sig);
                        }
                    }
                }
            }
        }

        let (mut raw_sup, mut raw_ref, mut sup_cnt, mut ref_cnt) = match self.mode {
            EngineMode::ArmA => {
                let sc = sup_sigs.len();
                let rc = ref_sigs.len();
                if sc > rc {
                    (true, false, sc, 0)
                } else if rc > sc {
                    (false, true, 0, rc)
                } else if sc > 0 {
                    (true, true, sc, rc)
                } else {
                    (false, false, 0, 0)
                }
            }
            EngineMode::ArmB => {
                let sup_provs: BTreeSet<&str> = sup_sigs.iter().map(|s| s.provider_id.as_str()).collect();
                let ref_provs: BTreeSet<&str> = ref_sigs.iter().map(|s| s.provider_id.as_str()).collect();
                let sc = sup_provs.len();
                let rc = ref_provs.len();
                if sc > rc {
                    (true, false, sc, 0)
                } else if rc > sc {
                    (false, true, 0, rc)
                } else if sc > 0 {
                    (true, true, sc, rc)
                } else {
                    (false, false, 0, 0)
                }
            }
            _ => {
                let use_doc = self.mode.uses_doc_collapse();
                let use_comp = self.mode.uses_comp_collapse();
                let sc = count_independent_witnesses(&sup_sigs, use_doc, use_comp);
                let rc = count_independent_witnesses(&ref_sigs, use_doc, use_comp);
                if sound_sup && !sound_ref {
                    (true, false, sc.max(1), 0)
                } else if sound_ref && !sound_sup {
                    (false, true, 0, rc.max(1))
                } else {
                    (!sup_sigs.is_empty(), !ref_sigs.is_empty(), sc, rc)
                }
            }
        };

        if let Some(jids) = self.output_to_justs.get(p) {
            for jid in jids {
                self.counters.edges_examined += 1;
                if self.active_justs.contains(jid) {
                    if let Some(j) = self.justifications.get(jid) {
                        match j.output_polarity {
                            Polarity::Support => {
                                if !sound_ref {
                                    raw_sup = true;
                                    if sup_cnt == 0 {
                                        sup_cnt = 1;
                                    }
                                }
                            }
                            Polarity::Refute => {
                                if !sound_sup {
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
        }

        let new_k = BelnapState::from_flags(raw_sup, raw_ref);
        let old_k = self.prop_states.insert(p.clone(), new_k).unwrap_or(BelnapState::UNKNOWN);
        let old_sc = self.ind_sup.insert(p.clone(), sup_cnt).unwrap_or(0);
        let old_rc = self.ind_ref.insert(p.clone(), ref_cnt).unwrap_or(0);
        let old_tier = self.max_trust_tier.insert(p.clone(), max_tier).unwrap_or(EvidenceTrustTier::State3Proposal);
        let old_ss = self.has_sound_sup.contains(p);
        let old_sr = self.has_sound_ref.contains(p);
        if sound_sup {
            self.has_sound_sup.insert(p.clone());
        } else {
            self.has_sound_sup.remove(p);
        }
        if sound_ref {
            self.has_sound_ref.insert(p.clone());
        } else {
            self.has_sound_ref.remove(p);
        }
        let old_cls = self.active_ev_classes.insert(p.clone(), classes).unwrap_or_default();
        let new_cls = self.active_ev_classes.get(p).unwrap();

        old_k != new_k
            || old_sc != sup_cnt
            || old_rc != ref_cnt
            || old_tier != max_tier
            || old_ss != sound_sup
            || old_sr != sound_ref
            || &old_cls != new_cls
    }

    fn eval_just(&mut self, jid: &str) -> bool {
        self.counters.derivations_recomputed += 1;
        let j = match self.justifications.get(jid) {
            Some(j) => j,
            None => return false,
        };
        self.counters.edges_examined += (j.input_literals.len() + j.input_evidence_ids.len()) as u64;
        if self.mode.uses_strict_belnap_and_scope() && j.required_scope != self.goal.active_scope {
            return false;
        }
        if let Some(aid) = &j.required_authority {
            if self.auth_states.get(aid).copied().unwrap_or(AuthorityStatus::Unverified)
                != AuthorityStatus::Active
            {
                return false;
            }
        }
        if !j.input_evidence_ids.iter().all(|eid| self.active_ev_ids.contains(eid)) {
            return false;
        }
        for lp in &j.input_literals {
            let ks = self.prop_states.get(lp).copied().unwrap_or(BelnapState::UNKNOWN);
            let cnt = self.ind_sup.get(lp).copied().unwrap_or(0);
            let has_sound = self.has_sound_sup.contains(lp);
            let tier_ok = !self.mode.uses_trust_tier_enforcement()
                || self.max_trust_tier.get(lp).copied().unwrap_or(EvidenceTrustTier::State3Proposal)
                    >= j.min_trust_tier;
            if ks != BelnapState::SUPPORTED {
                return false;
            }
            if !has_sound && cnt < j.min_independent_witnesses.max(1) {
                return false;
            }
            if !tier_ok {
                return false;
            }
        }
        true
    }

    fn eval_single_obligation(&mut self, ob_id: &str) {
        self.counters.nodes_examined += 1;
        let (path_id, ob) = match self.obligations_by_id.get(ob_id) {
            Some(v) => v.clone(),
            None => return,
        };
        let status = if let Some(aid) = &ob.required_authority {
            if self.auth_states.get(aid).copied().unwrap_or(AuthorityStatus::Unverified)
                != AuthorityStatus::Active
            {
                ObligationStatus::BlockedByAuthority
            } else {
                self.eval_ob_prop(&ob)
            }
        } else {
            self.eval_ob_prop(&ob)
        };
        self.ob_states.insert(ob_id.to_string(), status);

        if let Some(ob_ids) = self.path_to_ob_ids.get(&path_id) {
            let all_ok = !ob_ids.is_empty()
                && ob_ids
                    .iter()
                    .all(|oid| self.ob_states.get(oid).copied() == Some(ObligationStatus::Satisfied));
            if all_ok {
                self.sat_paths.insert(path_id);
            } else {
                self.sat_paths.remove(&path_id);
            }
        }
    }

    fn eval_ob_prop(&self, ob: &ObligationAtomV1) -> ObligationStatus {
        let p = &ob.proposition_id;
        let k = self.prop_states.get(p).copied().unwrap_or(BelnapState::UNKNOWN);
        let sup_n = self.ind_sup.get(p).copied().unwrap_or(0);
        let ref_n = self.ind_ref.get(p).copied().unwrap_or(0);
        let has_sound_sup = self.has_sound_sup.contains(p);
        let has_active_derived = self.output_to_justs.get(p).map_or(false, |jids| {
            jids.iter().any(|jid| {
                self.active_justs.contains(jid)
                    && self
                        .justifications
                        .get(jid)
                        .map_or(false, |j| j.output_polarity == Polarity::Support)
            })
        });
        let class_ok = match ob.required_evidence_class {
            None => true,
            Some(cls) => {
                !self.mode.uses_strict_belnap_and_scope()
                    || self.active_ev_classes.get(p).map_or(false, |s| s.contains(&cls))
                    || has_active_derived
                    || has_sound_sup
            }
        };
        let tier_ok = !self.mode.uses_trust_tier_enforcement()
            || ob.required_trust_tier == EvidenceTrustTier::State3Proposal
            || self.max_trust_tier.get(p).copied().unwrap_or(EvidenceTrustTier::State3Proposal)
                >= ob.required_trust_tier
            || (has_active_derived && ob.required_trust_tier != EvidenceTrustTier::SoundFixtureProof);
        let witnesses_ok = has_sound_sup || sup_n >= ob.min_independent_witnesses;

        match (k.support, k.refutation) {
            (true, true) => {
                if !ob.require_no_conflict
                    || (self.goal.conflict_resolution_requires_independent_supermajority
                        && sup_n >= ref_n + 2
                        && witnesses_ok
                        && class_ok
                        && tier_ok)
                {
                    if witnesses_ok && class_ok && tier_ok {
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
                if witnesses_ok && class_ok && tier_ok {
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

    fn propagate_dirty(
        &mut self,
        seed_props: BTreeSet<PropId>,
        seed_justs: BTreeSet<JustificationId>,
        seed_obs: BTreeSet<String>,
    ) {
        self.counters.update_events_processed += 1;
        let mut touched_props: BTreeSet<PropId> = seed_props.clone();
        // Use BTreeSet<(u32, JustificationId)> for O(log D) stratified popping!
        let mut dirty_justs: BTreeSet<(u32, JustificationId)> = BTreeSet::new();
        for jid in seed_justs {
            let st = self.justifications.get(&jid).map_or(0, |j| j.stratum);
            dirty_justs.insert((st, jid));
        }
        let mut dirty_obs: BTreeSet<String> = seed_obs;

        for p in seed_props {
            self.recompute_single_prop(&p);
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
            let now_active = self.eval_just(&next_jid);
            let was_active = self.active_justs.contains(&next_jid);
            if now_active != was_active {
                if now_active {
                    self.active_justs.insert(next_jid.clone());
                } else {
                    self.active_justs.remove(&next_jid);
                }
                if let Some(out_p) = self.justifications.get(&next_jid).map(|j| j.output_literal.clone()) {
                    touched_props.insert(out_p.clone());
                    let prop_changed = self.recompute_single_prop(&out_p);
                    if prop_changed {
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
            self.eval_single_obligation(&oid);
        }
        self.counters.affected_subgraph_nodes += touched_props.len() as u64;
    }

    fn index_goal(&mut self, goal: &GoalContractV1) {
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

    fn compute_disposition(&self) -> TransitionDisposition {
        if self.committed {
            return TransitionDisposition::Committed;
        }
        if self.goal.prohibited_operations.contains(&self.goal.requested_operation) {
            return TransitionDisposition::Prohibited;
        }
        let auth_ok = match self.authorities.get(&self.goal.transition_authority) {
            Some(a) => {
                let st = self.auth_states.get(&a.auth_id).copied().unwrap_or(AuthorityStatus::Unverified);
                st == AuthorityStatus::Active
                    && a.permitted_operations.contains(&self.goal.requested_operation)
            }
            None => false,
        };
        if !auth_ok {
            return TransitionDisposition::BlockedByAuthority;
        }
        if !self.sat_paths.is_empty() {
            return TransitionDisposition::Eligible;
        }
        let mut any_conflicted = false;
        let mut any_unknown = false;
        let mut any_auth_blocked = false;
        for ob_st in self.ob_states.values() {
            match ob_st {
                ObligationStatus::Conflicted => any_conflicted = true,
                ObligationStatus::Unknown => any_unknown = true,
                ObligationStatus::BlockedByAuthority => any_auth_blocked = true,
                _ => {}
            }
        }
        if any_conflicted {
            TransitionDisposition::Conflicted
        } else if any_unknown {
            TransitionDisposition::RequiresAcquisition
        } else if any_auth_blocked {
            TransitionDisposition::BlockedByAuthority
        } else {
            TransitionDisposition::Unsatisfiable
        }
    }
}

impl EngineV1 for IndexedGraphEngineV1 {
    fn mode(&self) -> EngineMode {
        self.mode
    }

    fn init_world(&mut self, world_id: &str, goal: GoalContractV1, budget: u64, initial_time: LogicalTime) {
        let _ = self.apply_event(
            format!("init:{world_id}"),
            EventPayloadV1::InitWorld {
                world_id: world_id.to_string(),
                goal,
                budget,
                initial_time,
            },
        );
    }

    fn apply_event(&mut self, event_id: String, payload: EventPayloadV1) -> Result<bool, String> {
        if self.journal.has_seen(&event_id) {
            return Ok(false);
        }
        match &payload {
            EventPayloadV1::InsertEvidence(ev) => {
                ev.validate_schema()?;
            }
            EventPayloadV1::InsertJustification(j) => {
                if self.incremental_creates_cycle(j) {
                    return Err(format!("CyclicJustificationRejected:{}", j.justification_id));
                }
            }
            EventPayloadV1::AttemptTransitionCommit { guard } => {
                if self.mode.uses_snapshot_and_toctou_guards()
                    && (guard.expected_state_version != self.state_version
                        || guard.expected_authority_epoch != self.authority_epoch)
                {
                    self.stale_commit_rejections += 1;
                    self.journal.append(event_id, self.logical_time, payload);
                    return Err("StaleStateVersionRejected".into());
                }
                if self.compute_disposition() != TransitionDisposition::Eligible {
                    self.journal.append(event_id, self.logical_time, payload);
                    return Err("TransitionNotEligible".into());
                }
            }
            _ => {}
        }

        if !self.journal.append(event_id, self.logical_time, payload.clone()) {
            return Ok(false);
        }

        match payload {
            EventPayloadV1::InitWorld { goal, budget, initial_time, .. } => {
                self.goal = goal.clone();
                self.remaining_budget = budget;
                self.logical_time = initial_time;
                self.state_version += 1;
                self.index_goal(&goal);
            }
            EventPayloadV1::InsertEvidence(mut ev) => {
                if self.is_snapshot_stale(&ev) {
                    ev.lifecycle_status = LifecycleStatus::RejectedStaleSnapshot;
                    self.stale_snapshot_rejections += 1;
                    self.stale_rejected_props.insert(ev.proposition_id.clone());
                }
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
                let is_app = self.is_ev_active_now(&ev);
                self.evidence.insert(eid.clone(), ev);
                if is_app {
                    self.active_ev_ids.insert(eid.clone());
                } else {
                    self.active_ev_ids.remove(&eid);
                }
                self.state_version += 1;

                // Refresh documentary root cache for this record & descendants
                let mut root_dirty = VecDeque::new();
                root_dirty.push_back(eid.clone());
                let mut seed_props = BTreeSet::new();
                seed_props.insert(pid);
                let mut seen_ev = BTreeSet::new();
                while let Some(cur_e) = root_dirty.pop_front() {
                    if !seen_ev.insert(cur_e.clone()) {
                        continue;
                    }
                    self.compute_and_cache_doc_roots(&cur_e);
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
            EventPayloadV1::SupersedeSource { source_identity, max_revision_superseded, .. } => {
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
                self.state_version += 1;
                self.last_invalidation_version = self.state_version;
                self.source_superseded_version.insert(source_identity.clone(), self.state_version);
                let prev = self.source_min_valid_rev.get(&source_identity).copied().unwrap_or(0);
                self.source_min_valid_rev.insert(source_identity, prev.max(max_revision_superseded + 1));
                self.propagate_dirty(seed_props, seed_justs, BTreeSet::new());
            }
            EventPayloadV1::WithdrawEvidence { evidence_id } => {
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
                self.state_version += 1;
                self.last_invalidation_version = self.state_version;
                self.propagate_dirty(seed_props, seed_justs, BTreeSet::new());
            }
            EventPayloadV1::InsertJustification(j) => {
                let jid = j.justification_id.clone();
                self.ensure_prop(&j.output_literal);
                for inp in &j.input_literals {
                    self.ensure_prop(inp);
                    self.prop_to_dep_justs.entry(inp.clone()).or_default().insert(jid.clone());
                    self.prop_out_adj.entry(inp.clone()).or_default().insert(j.output_literal.clone());
                }
                for eid in &j.input_evidence_ids {
                    self.ev_to_dep_justs.entry(eid.clone()).or_default().insert(jid.clone());
                }
                if let Some(aid) = &j.required_authority {
                    self.auth_to_dep_justs.entry(aid.clone()).or_default().insert(jid.clone());
                }
                self.output_to_justs.entry(j.output_literal.clone()).or_default().insert(jid.clone());
                self.justifications.insert(jid.clone(), j);
                self.state_version += 1;

                let mut seed_justs = BTreeSet::new();
                seed_justs.insert(jid);
                self.propagate_dirty(BTreeSet::new(), seed_justs, BTreeSet::new());
            }
            EventPayloadV1::UpsertAuthority(a) => {
                let aid = a.auth_id.clone();
                let st = if self.mode == EngineMode::ArmA {
                    if a.status == AuthorityStatus::Revoked {
                        AuthorityStatus::Revoked
                    } else {
                        AuthorityStatus::Active
                    }
                } else {
                    a.effective_status(self.logical_time, &self.goal.active_scope)
                };
                self.authorities.insert(aid.clone(), a);
                self.auth_states.insert(aid.clone(), st);
                self.state_version += 1;
                self.authority_epoch += 1;
                let seed_justs = self.auth_to_dep_justs.get(&aid).cloned().unwrap_or_default();
                let seed_obs = self.auth_to_obligations.get(&aid).cloned().unwrap_or_default();
                self.propagate_dirty(BTreeSet::new(), seed_justs, seed_obs);
            }
            EventPayloadV1::RevokeAuthority { auth_id } => {
                if let Some(a) = self.authorities.get_mut(&auth_id) {
                    a.status = AuthorityStatus::Revoked;
                }
                self.auth_states.insert(auth_id.clone(), AuthorityStatus::Revoked);
                self.state_version += 1;
                self.authority_epoch += 1;
                let seed_justs = self.auth_to_dep_justs.get(&auth_id).cloned().unwrap_or_default();
                let seed_obs = self.auth_to_obligations.get(&auth_id).cloned().unwrap_or_default();
                self.propagate_dirty(BTreeSet::new(), seed_justs, seed_obs);
            }
            EventPayloadV1::AdvanceTime { new_time } => {
                self.logical_time = new_time;
                self.state_version += 1;
                let mut seed_props = BTreeSet::new();
                let mut seed_justs = BTreeSet::new();
                let mut seed_obs = BTreeSet::new();
                let temp_eids: Vec<EvidenceId> = self.temporal_ev_ids.iter().cloned().collect();
                for eid in temp_eids {
                    if let Some(ev) = self.evidence.get(&eid) {
                        let now_active = self.is_ev_active_now(ev);
                        let was_active = self.active_ev_ids.contains(&eid);
                        if now_active != was_active {
                            if now_active {
                                self.active_ev_ids.insert(eid.clone());
                            } else {
                                self.active_ev_ids.remove(&eid);
                            }
                            seed_props.insert(ev.proposition_id.clone());
                            if let Some(js) = self.ev_to_dep_justs.get(&eid) {
                                seed_justs.extend(js.iter().cloned());
                            }
                        }
                    }
                }
                let aids: Vec<AuthId> = self.authorities.keys().cloned().collect();
                for aid in aids {
                    if let Some(a) = self.authorities.get(&aid) {
                        let new_st = if self.mode == EngineMode::ArmA {
                            if a.status == AuthorityStatus::Revoked {
                                AuthorityStatus::Revoked
                            } else {
                                AuthorityStatus::Active
                            }
                        } else {
                            a.effective_status(self.logical_time, &self.goal.active_scope)
                        };
                        let old_st = self.auth_states.insert(aid.clone(), new_st).unwrap_or(AuthorityStatus::Unverified);
                        if new_st != old_st {
                            if let Some(js) = self.auth_to_dep_justs.get(&aid) {
                                seed_justs.extend(js.iter().cloned());
                            }
                            if let Some(os) = self.auth_to_obligations.get(&aid) {
                                seed_obs.extend(os.iter().cloned());
                            }
                        }
                    }
                }
                self.propagate_dirty(seed_props, seed_justs, seed_obs);
            }
            EventPayloadV1::RecordAcquisitionOutcome { target_prop, cost, status, .. } => {
                self.remaining_budget = self.remaining_budget.saturating_sub(cost);
                self.acq_states.insert(target_prop.clone(), status);
                self.state_version += 1;
                let seed_obs = self.prop_to_obligations.get(&target_prop).cloned().unwrap_or_default();
                self.propagate_dirty(BTreeSet::new(), BTreeSet::new(), seed_obs);
            }
            EventPayloadV1::AttemptTransitionCommit { .. } => {
                self.committed = true;
                self.state_version += 1;
            }
        }
        Ok(true)
    }

    fn projection(&self) -> CanonicalStateProjectionV1 {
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
            disposition: self.compute_disposition(),
            committed: self.committed,
            stale_commit_rejections: self.stale_commit_rejections,
            stale_snapshot_rejections: self.stale_snapshot_rejections,
        }
    }

    fn journal(&self) -> &EventJournalV1 {
        &self.journal
    }

    fn counters(&self) -> &WorkloadCountersV1 {
        &self.counters
    }

    fn state_version(&self) -> u64 {
        self.state_version
    }

    fn authority_epoch(&self) -> u64 {
        self.authority_epoch
    }

    fn remaining_budget(&self) -> u64 {
        self.remaining_budget
    }

    fn prop_has_unverified_ambiguity(&self, p: &PropId) -> bool {
        let mut active_cnt = 0usize;
        let mut rejected_scope_or_exp = false;
        if let Some(eids) = self.prop_to_ev.get(p) {
            for eid in eids {
                if self.active_ev_ids.contains(eid) {
                    active_cnt += 1;
                } else if let Some(ev) = self.evidence.get(eid) {
                    if ev.lifecycle_status == LifecycleStatus::Active {
                        rejected_scope_or_exp = true;
                    }
                }
            }
        }
        rejected_scope_or_exp && active_cnt == 0
    }

    fn prop_has_shared_lineage_collapse(&self, p: &PropId) -> bool {
        let mut active_sup = 0usize;
        if let Some(eids) = self.prop_to_ev.get(p) {
            for eid in eids {
                if self.active_ev_ids.contains(eid) {
                    if let Some(ev) = self.evidence.get(eid) {
                        if ev.statement_polarity == Polarity::Support {
                            active_sup += 1;
                        }
                    }
                }
            }
        }
        if active_sup < 2 {
            return false;
        }
        let ind = self.ind_sup.get(p).copied().unwrap_or(0);
        ind < active_sup
    }

    fn prop_has_unknown_lineage(&self, p: &PropId) -> bool {
        if let Some(eids) = self.prop_to_ev.get(p) {
            for eid in eids {
                if self.active_ev_ids.contains(eid) {
                    if let Some(ev) = self.evidence.get(eid) {
                        if !ev.ancestry_known
                            || (self.mode.uses_comp_collapse() && !ev.comp_lineage.comp_lineage_known)
                        {
                            return true;
                        }
                    }
                }
            }
        }
        false
    }

    fn prop_has_stale_rejection(&self, p: &PropId) -> bool {
        self.stale_rejected_props.contains(p)
    }

    fn prop_has_sound_proof(&self, p: &PropId) -> bool {
        self.has_sound_sup.contains(p) || self.has_sound_ref.contains(p)
    }

    fn all_downstream_props(&self, root_prop: &PropId) -> BTreeSet<PropId> {
        let mut visited = BTreeSet::new();
        let mut q = VecDeque::new();
        q.push_back(root_prop.clone());
        while let Some(u) = q.pop_front() {
            if !visited.insert(u.clone()) {
                continue;
            }
            if let Some(nexts) = self.prop_out_adj.get(&u) {
                for v in nexts {
                    q.push_back(v.clone());
                }
            }
        }
        visited
    }
}
