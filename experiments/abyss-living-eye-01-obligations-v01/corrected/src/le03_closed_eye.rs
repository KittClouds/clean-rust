use std::collections::BTreeSet;

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::le01_contract::{
    exact_int_oracle, AccessTier, ArithmeticMode, AuthorityScope, ChangeReceipt, ContractError,
    GraphEdge, NodeMeta, OutputObligations, ReceiptOp, TaskContract,
};
use crate::le02_memory_of_distinction::{
    AnchorMode, AcquisitionStats, CoupledIntObserver, DeliveredIntOutput, IntNumericalAnchor,
    IntSourceProvider, ObservationArm, StructuralStatus,
};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum TransitionKind {
    Retain,
    Repair,
    Unknown,
    Refuse,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum UnresolvedObligation {
    StructuralUnknown { node: usize },
    ScoreIntervalTooWide { node: usize },
    ContractChanged { reason: String },
    ExactScoreNeeded { node: usize },
    WitnessNeeded { node: usize },
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct TypedDependencyLedger {
    pub bound_generation: u64,
    pub bound_contract_digest: String,
    pub bound_auth_digest: String,
    pub witness_edges_used: BTreeSet<(usize, usize, String)>,
    pub cut_boundary_nodes: BTreeSet<usize>,
    pub anchored_nodes: Vec<usize>,
    pub excluded_tracked_nodes: Vec<usize>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct DeliveredCertificate {
    pub cert_rev: u64,
    pub generation: u64,
    pub contract_digest: String,
    pub auth_digest: String,
    pub task: TaskContract,
    pub ordered_ids: Vec<String>,
    pub exact_scores: Option<Vec<(String, i128)>>,
    pub witnesses: Option<Vec<(String, Vec<GraphEdge>)>>,
    pub underfilled: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct LivingEyeIntState {
    pub generation: u64,
    pub auth: AuthorityScope,
    pub task: TaskContract,
    pub anchor_mode: AnchorMode,
    pub current_query: Vec<i64>,
    pub nodes: Vec<NodeMeta>,
    pub retained_anchors: Vec<Option<IntNumericalAnchor>>,
    pub retained_structural: Vec<StructuralStatus>,
    pub certificate: Option<DeliveredCertificate>,
    pub dependencies: TypedDependencyLedger,
    pub unresolved: Vec<UnresolvedObligation>,
    pub next_cert_rev: u64,
    pub last_transition: TransitionKind,
    pub last_reason: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct TransitionRecord {
    pub kind: TransitionKind,
    pub reason: String,
    pub from_gen: u64,
    pub to_gen: u64,
    pub cert_rev: Option<u64>,
    pub state_committed: bool,
    pub delivered: Option<DeliveredIntOutput>,
}

pub fn query_digest_i64(q: &[i64]) -> String {
    let mut h = Sha256::new();
    h.update(b"ABYSS-LE03/query_i64/v1\0");
    h.update(&(q.len() as u64).to_le_bytes());
    for &x in q {
        h.update(&x.to_le_bytes());
    }
    format!("{:x}", h.finalize())
}

impl LivingEyeIntState {
    pub fn new(
        nodes: Vec<NodeMeta>,
        auth: AuthorityScope,
        task: TaskContract,
        anchor_mode: AnchorMode,
        query: Vec<i64>,
    ) -> Self {
        let n = nodes.len();
        let qd = query_digest_i64(&query);
        let cd = task.digest(&qd);
        let ad = auth.digest();
        Self {
            generation: 0,
            auth,
            task,
            anchor_mode,
            current_query: query,
            nodes,
            retained_anchors: vec![None; n],
            retained_structural: vec![StructuralStatus::Unresolved; n],
            certificate: None,
            dependencies: TypedDependencyLedger {
                bound_generation: 0,
                bound_contract_digest: cd,
                bound_auth_digest: ad,
                witness_edges_used: BTreeSet::new(),
                cut_boundary_nodes: BTreeSet::new(),
                anchored_nodes: Vec::new(),
                excluded_tracked_nodes: Vec::new(),
            },
            unresolved: (0..n)
                .map(|i| UnresolvedObligation::StructuralUnknown { node: i })
                .collect(),
            next_cert_rev: 1,
            last_transition: TransitionKind::Unknown,
            last_reason: "Initial uncertified state".into(),
        }
    }

    pub fn to_json_bytes(&self) -> Result<Vec<u8>, ContractError> {
        serde_json::to_vec(self).map_err(|e| ContractError::InvalidWitness(e.to_string()))
    }

    pub fn from_json_bytes(bytes: &[u8]) -> Result<Self, ContractError> {
        serde_json::from_slice(bytes).map_err(|e| ContractError::InvalidWitness(e.to_string()))
    }

    /// Atomic receipt validation & ingestion. On validation error, `self` is NOT modified.
    pub fn apply_receipt_atomic(
        &mut self,
        receipt: &ChangeReceipt,
        new_query: &[i64],
    ) -> Result<(), TransitionRecord> {
        let from_gen = self.generation;
        if new_query.len() != self.current_query.len() {
            return Err(TransitionRecord {
                kind: TransitionKind::Refuse,
                reason: "Query dimension mismatch".into(),
                from_gen,
                to_gen: receipt.to_gen,
                cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                state_committed: false,
                delivered: None,
            });
        }
        if receipt.from_gen < from_gen || receipt.to_gen <= from_gen {
            return Err(TransitionRecord {
                kind: TransitionKind::Refuse,
                reason: format!(
                    "DuplicateOrStaleReceipt(expected={}, got={}->{})",
                    from_gen, receipt.from_gen, receipt.to_gen
                ),
                from_gen,
                to_gen: receipt.to_gen,
                cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                state_committed: false,
                delivered: None,
            });
        }
        if receipt.from_gen != from_gen || receipt.to_gen != from_gen + 1 {
            return Err(TransitionRecord {
                kind: TransitionKind::Refuse,
                reason: format!(
                    "SkippedOrMixedGeneration(expected={}, got={}->{})",
                    from_gen, receipt.from_gen, receipt.to_gen
                ),
                from_gen,
                to_gen: receipt.to_gen,
                cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                state_committed: false,
                delivered: None,
            });
        }
        if receipt.universe_hash != self.auth.universe_hash
            || receipt.authority_hash != self.auth.digest()
        {
            return Err(TransitionRecord {
                kind: TransitionKind::Refuse,
                reason: "UniverseOrAuthorityMismatch".into(),
                from_gen,
                to_gen: receipt.to_gen,
                cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                state_committed: false,
                delivered: None,
            });
        }

        // Work on cloned staging copy so failed mutation never leaks partial state!
        let mut staged = self.clone();
        let stage_res = (|| -> Result<(), ContractError> {
            let mut obs = CoupledIntObserver {
                nodes: staged.nodes.clone(),
                auth: staged.auth.clone(),
                gen: staged.generation,
                anchor_mode: staged.anchor_mode,
                last_query: staged.current_query.clone(),
                anchors: staged.retained_anchors.clone(),
                structural: staged.retained_structural.clone(),
                cached_root: staged.task.root,
                cached_filter: staged.task.relation_filter.clone(),
            };
            obs.apply_receipt(receipt, new_query)?;
            if let ReceiptOp::TaskChange { new_task } = &receipt.op {
                staged.task = new_task.clone();
            }
            staged.generation = obs.gen;
            staged.auth = obs.auth;
            staged.current_query = obs.last_query;
            staged.retained_anchors = obs.anchors;
            staged.retained_structural = obs.structural;
            Ok(())
        })();

        if let Err(err) = stage_res {
            return Err(TransitionRecord {
                kind: TransitionKind::Refuse,
                reason: format!("ReceiptExecutionError: {:?}", err),
                from_gen,
                to_gen: receipt.to_gen,
                cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                state_committed: false,
                delivered: None,
            });
        }

        staged.refresh_unresolved_and_deps();
        *self = staged;
        Ok(())
    }

    fn check_retained_certificate_still_sufficient(&self) -> Option<(DeliveredIntOutput, String)> {
        let cert = self.certificate.as_ref()?;
        if cert.auth_digest != self.auth.digest() {
            return None;
        }
        // Task compatibility: root and relation_filter must match, obligations satisfied,
        // and k must either match or if exact_scores/structural_witnesses only shrinking might work,
        // require exact task contract match (unless we check full sufficiency directly via anchors).
        let cur_contract = self.task.digest(&query_digest_i64(&self.current_query));
        let fast_same_contract = cert.contract_digest == cur_contract;

        if self.task.root >= self.nodes.len() || !self.auth.is_authorized(&self.nodes[self.task.root])
        {
            return None;
        }

        // Even if receipt occurred or k/obligations changed, check if existing anchors & structural witnesses ALREADY prove the current task with ZERO new acquisitions!
        let n = self.nodes.len();
        let mut intervals = Vec::with_capacity(n);
        let mut m_nodes = Vec::new();
        let mut p_nodes = Vec::new();
        for i in 0..n {
            if !self.auth.is_authorized(&self.nodes[i]) {
                intervals.push(crate::le01_contract::ExactIntInterval::exact(0));
                continue;
            }
            match &self.retained_structural[i] {
                StructuralStatus::Excluded { .. } => {
                    intervals.push(crate::le01_contract::ExactIntInterval::exact(0));
                }
                StructuralStatus::Established { .. } => {
                    let a = self.retained_anchors[i].as_ref()?;
                    let iv = a.evaluate_interval(self.anchor_mode, &self.current_query).ok()?;
                    intervals.push(iv);
                    m_nodes.push(i);
                    p_nodes.push(i);
                }
                StructuralStatus::Unresolved => {
                    // Wait: if underfilled, Unresolved cannot remain. If not underfilled, we MUST have an anchor interval for P!
                    let a = self.retained_anchors[i].as_ref()?;
                    let iv = a.evaluate_interval(self.anchor_mode, &self.current_query).ok()?;
                    intervals.push(iv);
                    p_nodes.push(i);
                }
            }
        }

        if self.task.obligations.membership_and_order
            && cert.task.root == self.task.root
            && cert.task.relation_filter == self.task.relation_filter
        {
            m_nodes.sort_by(|&a, &b| {
                intervals[b]
                    .lower
                    .cmp(&intervals[a].lower)
                    .then_with(|| self.nodes[a].id.cmp(&self.nodes[b].id))
            });
            if p_nodes.len() < self.task.k {
                if m_nodes.len() != p_nodes.len() {
                    return None;
                }
                for w in m_nodes.windows(2) {
                    if !crate::le02_memory_of_distinction::int_interval_strictly_beats(
                        intervals[w[0]],
                        &self.nodes[w[0]].id,
                        intervals[w[1]],
                        &self.nodes[w[1]].id,
                    ) {
                        return None;
                    }
                }
                if self.task.obligations.exact_scores {
                    for &w in &m_nodes {
                        let a = self.retained_anchors[w].as_ref()?;
                        if a.cum_edit_l1 != 0 || a.q0 != self.current_query {
                            return None;
                        }
                    }
                }
                return self.build_zero_acq_output(m_nodes, fast_same_contract);
            }
            if m_nodes.len() < self.task.k {
                return None;
            }
            let w_slice = m_nodes[..self.task.k].to_vec();
            for win in w_slice.windows(2) {
                if !crate::le02_memory_of_distinction::int_interval_strictly_beats(
                    intervals[win[0]],
                    &self.nodes[win[0]].id,
                    intervals[win[1]],
                    &self.nodes[win[1]].id,
                ) {
                    return None;
                }
            }
            let k_last = w_slice[self.task.k - 1];
            for &j in &p_nodes {
                if !w_slice.contains(&j)
                    && !crate::le02_memory_of_distinction::int_interval_strictly_beats(
                        intervals[k_last],
                        &self.nodes[k_last].id,
                        intervals[j],
                        &self.nodes[j].id,
                    )
                {
                    return None;
                }
            }
            if self.task.obligations.exact_scores {
                for &w in &w_slice {
                    let a = self.retained_anchors[w].as_ref()?;
                    if a.cum_edit_l1 != 0 || a.q0 != self.current_query {
                        return None;
                    }
                }
            }
            return self.build_zero_acq_output(w_slice, fast_same_contract);
        }

        None
    }

    fn build_zero_acq_output(
        &self,
        winners: Vec<usize>,
        same_contract: bool,
    ) -> Option<(DeliveredIntOutput, String)> {
        let ordered_ids: Vec<String> = winners.iter().map(|&i| self.nodes[i].id.clone()).collect();
        let exact_scores = if self.task.obligations.exact_scores {
            let mut out = Vec::with_capacity(winners.len());
            for &w in &winners {
                let a = self.retained_anchors[w].as_ref()?;
                out.push((self.nodes[w].id.clone(), a.s0));
            }
            Some(out)
        } else {
            None
        };
        let witnesses = if self.task.obligations.structural_witnesses {
            let mut out = Vec::with_capacity(winners.len());
            for &w in &winners {
                match &self.retained_structural[w] {
                    StructuralStatus::Established { path } => {
                        out.push((self.nodes[w].id.clone(), path.clone()));
                    }
                    _ => return None,
                }
            }
            Some(out)
        } else {
            None
        };
        let mut resolved_structural_count = 0;
        let mut unresolved_structural_count = 0;
        for (i, n) in self.nodes.iter().enumerate() {
            if !self.auth.is_authorized(n) {
                continue;
            }
            match self.retained_structural[i] {
                StructuralStatus::Established { .. } | StructuralStatus::Excluded { .. } => {
                    resolved_structural_count += 1;
                }
                StructuralStatus::Unresolved => unresolved_structural_count += 1,
            }
        }
        let reason = if same_contract {
            "Existing certificate survives intact".into()
        } else {
            "Retained directional/structural anchors prove new task without source acquisition"
                .into()
        };
        Some((
            DeliveredIntOutput {
                ordered_ids,
                exact_scores,
                witnesses,
                underfilled: winners.len() < self.task.k,
                resolved_structural_count,
                unresolved_structural_count,
                stats: AcquisitionStats {
                    structural_acquisitions: 0,
                    score_acquisitions: 0,
                    exact_completions_without_new_acq: 1,
                },
            },
            reason,
        ))
    }

    /// Observe and resolve under current `E_t`. If `provider` is `None` and retained state is
    /// insufficient, explicitly transitions to `UNKNOWN` (cannot repair offline) without lying!
    pub fn observe(
        &mut self,
        provider: Option<&mut IntSourceProvider<'_>>,
    ) -> TransitionRecord {
        if self.task.root >= self.nodes.len() || !self.auth.is_authorized(&self.nodes[self.task.root])
        {
            self.last_transition = TransitionKind::Refuse;
            self.last_reason = "UnauthorizedOrInvalidRoot".into();
            return TransitionRecord {
                kind: TransitionKind::Refuse,
                reason: self.last_reason.clone(),
                from_gen: self.generation,
                to_gen: self.generation,
                cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                state_committed: true,
                delivered: None,
            };
        }

        // Check RETAIN first
        if let Some((out, reason)) = self.check_retained_certificate_still_sufficient() {
            let rev = self.next_cert_rev;
            self.next_cert_rev += 1;
            let qd = query_digest_i64(&self.current_query);
            self.certificate = Some(DeliveredCertificate {
                cert_rev: rev,
                generation: self.generation,
                contract_digest: self.task.digest(&qd),
                auth_digest: self.auth.digest(),
                task: self.task.clone(),
                ordered_ids: out.ordered_ids.clone(),
                exact_scores: out.exact_scores.clone(),
                witnesses: out.witnesses.clone(),
                underfilled: out.underfilled,
            });
            self.last_transition = TransitionKind::Retain;
            self.last_reason = reason.clone();
            self.refresh_unresolved_and_deps();
            return TransitionRecord {
                kind: TransitionKind::Retain,
                reason,
                from_gen: self.generation,
                to_gen: self.generation,
                cert_rev: Some(rev),
                state_committed: true,
                delivered: Some(out),
            };
        }

        // Cannot RETAIN -> either REPAIR via provider or return UNKNOWN
        let Some(prov) = provider else {
            self.last_transition = TransitionKind::Unknown;
            self.last_reason = "Certificate insufficient and no lawful source provider available"
                .into();
            self.refresh_unresolved_and_deps();
            return TransitionRecord {
                kind: TransitionKind::Unknown,
                reason: self.last_reason.clone(),
                from_gen: self.generation,
                to_gen: self.generation,
                cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                state_committed: true,
                delivered: None,
            };
        };

        let mut obs = CoupledIntObserver {
            nodes: self.nodes.clone(),
            auth: self.auth.clone(),
            gen: self.generation,
            anchor_mode: self.anchor_mode,
            last_query: self.current_query.clone(),
            anchors: self.retained_anchors.clone(),
            structural: self.retained_structural.clone(),
            cached_root: self.task.root,
            cached_filter: self.task.relation_filter.clone(),
        };

        match obs.resolve_task(ObservationArm::CoupledEye, prov, &self.task) {
            Ok(out) => {
                self.retained_anchors = obs.anchors;
                self.retained_structural = obs.structural;
                let rev = self.next_cert_rev;
                self.next_cert_rev += 1;
                let qd = query_digest_i64(&self.current_query);
                self.certificate = Some(DeliveredCertificate {
                    cert_rev: rev,
                    generation: self.generation,
                    contract_digest: self.task.digest(&qd),
                    auth_digest: self.auth.digest(),
                    task: self.task.clone(),
                    ordered_ids: out.ordered_ids.clone(),
                    exact_scores: out.exact_scores.clone(),
                    witnesses: out.witnesses.clone(),
                    underfilled: out.underfilled,
                });
                let kind = if out.stats.structural_acquisitions == 0
                    && out.stats.score_acquisitions == 0
                {
                    TransitionKind::Retain
                } else {
                    TransitionKind::Repair
                };
                self.last_transition = kind;
                self.last_reason = if kind == TransitionKind::Retain {
                    "Retained after coupled interval evaluation".into()
                } else {
                    format!(
                        "Repaired certificate (struct_acq={}, score_acq={})",
                        out.stats.structural_acquisitions, out.stats.score_acquisitions
                    )
                };
                self.refresh_unresolved_and_deps();
                TransitionRecord {
                    kind,
                    reason: self.last_reason.clone(),
                    from_gen: self.generation,
                    to_gen: self.generation,
                    cert_rev: Some(rev),
                    state_committed: true,
                    delivered: Some(out),
                }
            }
            Err(err) => {
                let kind = match err {
                    ContractError::UnauthorizedNode(_)
                    | ContractError::UniverseOrAuthorityMismatch
                    | ContractError::ArithmeticOverflow
                    | ContractError::NonFiniteOrOutOfDomain
                    | ContractError::DimensionMismatch => TransitionKind::Refuse,
                    _ => TransitionKind::Unknown,
                };
                self.last_transition = kind;
                self.last_reason = format!("{:?}", err);
                self.refresh_unresolved_and_deps();
                TransitionRecord {
                    kind,
                    reason: self.last_reason.clone(),
                    from_gen: self.generation,
                    to_gen: self.generation,
                    cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                    state_committed: true,
                    delivered: None,
                }
            }
        }
    }

    fn refresh_unresolved_and_deps(&mut self) {
        let qd = query_digest_i64(&self.current_query);
        self.dependencies.bound_generation = self.generation;
        self.dependencies.bound_contract_digest = self.task.digest(&qd);
        self.dependencies.bound_auth_digest = self.auth.digest();
        self.dependencies.witness_edges_used.clear();
        self.dependencies.cut_boundary_nodes.clear();
        self.dependencies.anchored_nodes.clear();
        self.dependencies.excluded_tracked_nodes.clear();
        self.unresolved.clear();

        for (i, n) in self.nodes.iter().enumerate() {
            if !self.auth.is_authorized(n) {
                continue;
            }
            if self.retained_anchors[i].is_some() {
                self.dependencies.anchored_nodes.push(i);
            }
            match &self.retained_structural[i] {
                StructuralStatus::Established { path } => {
                    for e in path {
                        self.dependencies
                            .witness_edges_used
                            .insert((e.from, e.to, e.kind.clone()));
                    }
                }
                StructuralStatus::Excluded { closed_set } => {
                    self.dependencies.excluded_tracked_nodes.push(i);
                    for &u in closed_set {
                        self.dependencies.cut_boundary_nodes.insert(u);
                    }
                }
                StructuralStatus::Unresolved => {
                    self.unresolved
                        .push(UnresolvedObligation::StructuralUnknown { node: i });
                }
            }
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Le03Summary {
    pub reload_sequence_steps: usize,
    pub reload_oracle_mismatches: usize,
    pub retain_transitions: usize,
    pub repair_transitions: usize,
    pub unknown_transitions: usize,
    pub refuse_transitions: usize,
    pub failed_validation_atomic_preserved: bool,
    pub answer_only_cache_counterexample_caught: bool,
    pub dropped_excluded_anchor_counterexample_caught: bool,
    pub authority_revocation_refused: bool,
}

pub fn run_le03_suite() -> Result<Le03Summary, ContractError> {
    let nodes: Vec<NodeMeta> = vec![
        NodeMeta { id: "N0".into(), domain: "notebook".into(), tier: AccessTier::DomainShared },
        NodeMeta { id: "N1".into(), domain: "notebook".into(), tier: AccessTier::DomainShared },
        NodeMeta { id: "N2".into(), domain: "notebook".into(), tier: AccessTier::DomainShared },
        NodeMeta { id: "N3".into(), domain: "notebook".into(), tier: AccessTier::DomainShared },
        NodeMeta { id: "N4".into(), domain: "notebook".into(), tier: AccessTier::DomainShared },
        NodeMeta { id: "N5".into(), domain: "private_lab".into(), tier: AccessTier::Private },
    ];
    let auth = AuthorityScope::from_universe(
        &nodes,
        vec!["notebook".into()],
        vec![AccessTier::DomainShared],
    );
    let mut edges = vec![
        GraphEdge { from: 0, to: 1, kind: "link".into() },
        GraphEdge { from: 0, to: 2, kind: "link".into() },
        GraphEdge { from: 0, to: 3, kind: "link".into() },
        // N4 initially unreachable; N5 is unauthorized!
        GraphEdge { from: 0, to: 5, kind: "link".into() },
    ];
    let mut vecs = vec![
        vec![10, 0, 0, 0], // N0
        vec![30, 0, 0, 0], // N1
        vec![25, 0, 0, 0], // N2
        vec![20, 0, 0, 0], // N3
        vec![5, 0, 0, 0],  // N4
        vec![99, 0, 0, 0], // N5 (unauthorized)
    ];
    let mut query = vec![2i64, 0, 0, 0];
    let mut task = TaskContract {
        root: 0,
        k: 3,
        arithmetic: ArithmeticMode::ExactInteger,
        obligations: OutputObligations {
            membership_and_order: true,
            exact_scores: false,
            structural_witnesses: false,
        },
        relation_filter: None,
    };

    let mut state = LivingEyeIntState::new(
        nodes.clone(),
        auth.clone(),
        task.clone(),
        AnchorMode::Directional,
        query.clone(),
    );

    let mut summary = Le03Summary {
        reload_sequence_steps: 0,
        reload_oracle_mismatches: 0,
        retain_transitions: 0,
        repair_transitions: 0,
        unknown_transitions: 0,
        refuse_transitions: 0,
        failed_validation_atomic_preserved: false,
        answer_only_cache_counterexample_caught: false,
        dropped_excluded_anchor_counterexample_caught: false,
        authority_revocation_refused: false,
    };

    let count_transition = |t: &TransitionRecord,
                                state: &LivingEyeIntState,
                                edges: &[GraphEdge],
                                vecs: &[Vec<i64>],
                                query: &[i64],
                                task: &TaskContract,
                                auth: &AuthorityScope,
                                s: &mut Le03Summary|
     -> Result<(), ContractError> {
        s.reload_sequence_steps += 1;
        match t.kind {
            TransitionKind::Retain => s.retain_transitions += 1,
            TransitionKind::Repair => s.repair_transitions += 1,
            TransitionKind::Unknown => s.unknown_transitions += 1,
            TransitionKind::Refuse => s.refuse_transitions += 1,
        }
        if let Some(deliv) = &t.delivered {
            let oracle = exact_int_oracle(&state.nodes, edges, vecs, query, task, auth)?;
            if deliv.ordered_ids != oracle.ordered_ids || deliv.underfilled != oracle.underfilled {
                s.reload_oracle_mismatches += 1;
            }
            if let Some(es) = &deliv.exact_scores {
                if es != &oracle.exact_scores {
                    s.reload_oracle_mismatches += 1;
                }
            }
        }
        Ok(())
    };

    // Step 0: initial observe (REPAIR)
    {
        let mut prov = IntSourceProvider {
            nodes: &nodes,
            edges: &edges,
            vectors: &vecs,
            query: &query,
            auth: &auth,
            relation_filter: None,
            gen: state.generation,
            stats: AcquisitionStats::default(),
        };
        let t0 = state.observe(Some(&mut prov));
        count_transition(&t0, &state, &edges, &vecs, &query, &task, &auth, &mut summary)?;
    }

    // Serialize & reload after step 0
    let bytes0 = state.to_json_bytes()?;
    let mut state = LivingEyeIntState::from_json_bytes(&bytes0)?;

    // Offline UNKNOWN test: nudge query orthogonally slightly -> actually directional survives!
    // Change query along coord 1 (where x0[1] == 0!): must RETAIN without source provider!
    {
        query = vec![2, 5, 0, 0];
        let r = ChangeReceipt {
            from_gen: 0,
            to_gen: 1,
            universe_hash: auth.universe_hash.clone(),
            authority_hash: auth.digest(),
            op: ReceiptOp::QueryChange,
        };
        state.apply_receipt_atomic(&r, &query).unwrap();
        let t1 = state.observe(None);
        assert_eq!(t1.kind, TransitionKind::Retain);
        count_transition(&t1, &state, &edges, &vecs, &query, &task, &auth, &mut summary)?;
    }

    // Serialize & reload, test atomic failed validation (stale / duplicate receipt gen 0->1, skipped gen 1->3)
    let bytes1 = state.to_json_bytes()?;
    let mut state = LivingEyeIntState::from_json_bytes(&bytes1)?;
    {
        let stale = ChangeReceipt {
            from_gen: 0,
            to_gen: 1,
            universe_hash: auth.universe_hash.clone(),
            authority_hash: auth.digest(),
            op: ReceiptOp::QueryChange,
        };
        let res_stale = state.apply_receipt_atomic(&stale, &query);
        assert!(res_stale.is_err());
        let skipped = ChangeReceipt {
            from_gen: 1,
            to_gen: 3,
            universe_hash: auth.universe_hash.clone(),
            authority_hash: auth.digest(),
            op: ReceiptOp::QueryChange,
        };
        let res_skip = state.apply_receipt_atomic(&skipped, &query);
        assert!(res_skip.is_err());
        let after_bytes = state.to_json_bytes()?;
        summary.failed_validation_atomic_preserved = bytes1 == after_bytes;
    }

    // Escalate obligation to exact_scores while query shifted -> offline must say UNKNOWN, online REPAIR!
    {
        task.obligations.exact_scores = true;
        let r = ChangeReceipt {
            from_gen: 1,
            to_gen: 2,
            universe_hash: auth.universe_hash.clone(),
            authority_hash: auth.digest(),
            op: ReceiptOp::TaskChange { new_task: task.clone() },
        };
        state.apply_receipt_atomic(&r, &query).unwrap();
        let t_unk = state.observe(None);
        assert_eq!(t_unk.kind, TransitionKind::Unknown);
        count_transition(&t_unk, &state, &edges, &vecs, &query, &task, &auth, &mut summary)?;
        // Return query to [2, 0, 0, 0] -> anchored scores match again -> RETAIN!
        query = vec![2, 0, 0, 0];
        let r_ret = ChangeReceipt {
            from_gen: 2,
            to_gen: 3,
            universe_hash: auth.universe_hash.clone(),
            authority_hash: auth.digest(),
            op: ReceiptOp::QueryChange,
        };
        state.apply_receipt_atomic(&r_ret, &query).unwrap();
        let t_ret = state.observe(None);
        assert_eq!(t_ret.kind, TransitionKind::Retain);
        count_transition(&t_ret, &state, &edges, &vecs, &query, &task, &auth, &mut summary)?;
    }

    // Deferred multiple edits while serialized & reloaded, including edit to EXCLUDED node N4 (+100 on coord 0!), then edge inserting N0->N4!
    let bytes3 = state.to_json_bytes()?;
    let mut state = LivingEyeIntState::from_json_bytes(&bytes3)?;
    {
        // Edit excluded N4 by +50 on dim 0 (actual score jumps from 10 to 110!)
        vecs[4][0] += 50;
        let r_v = ChangeReceipt {
            from_gen: 3,
            to_gen: 4,
            universe_hash: auth.universe_hash.clone(),
            authority_hash: auth.digest(),
            op: ReceiptOp::VectorEditsInt { edits: vec![(4, vec![50, 0, 0, 0])] },
        };
        state.apply_receipt_atomic(&r_v, &query).unwrap();

        // Counterexample B check: clone BEFORE t_excl refreshes N4, and reset N4's cum_edit_l1 to 0
        // to simulate an observer that forgets edits on excluded/unselected candidates.
        let mut broken_naive = state.clone();
        if let Some(a4) = &mut broken_naive.retained_anchors[4] {
            a4.cum_edit_l1 = 0;
            let bad_iv = a4.evaluate_interval(AnchorMode::Directional, &query)?;
            summary.dropped_excluded_anchor_counterexample_caught = !bad_iv.contains(110i128);
        }

        // Still excluded -> observe retains [N1, N2, N3]!
        let mut prov = IntSourceProvider {
            nodes: &nodes,
            edges: &edges,
            vectors: &vecs,
            query: &query,
            auth: &auth,
            relation_filter: None,
            gen: state.generation,
            stats: AcquisitionStats::default(),
        };
        let t_excl = state.observe(Some(&mut prov));
        assert_eq!(t_excl.delivered.as_ref().unwrap().ordered_ids, vec!["N1", "N2", "N3"]);
        count_transition(&t_excl, &state, &edges, &vecs, &query, &task, &auth, &mut summary)?;

        // Insert N0->N4
        let e_new = GraphEdge { from: 0, to: 4, kind: "link".into() };
        edges.push(e_new.clone());
        let r_ins = ChangeReceipt {
            from_gen: 4,
            to_gen: 5,
            universe_hash: auth.universe_hash.clone(),
            authority_hash: auth.digest(),
            op: ReceiptOp::GraphEdgesInsert { edges: vec![e_new], complete: true },
        };
        state.apply_receipt_atomic(&r_ins, &query).unwrap();
        let mut prov2 = IntSourceProvider {
            nodes: &nodes,
            edges: &edges,
            vectors: &vecs,
            query: &query,
            auth: &auth,
            relation_filter: None,
            gen: state.generation,
            stats: AcquisitionStats::default(),
        };
        let t_rep = state.observe(Some(&mut prov2));
        assert_eq!(t_rep.kind, TransitionKind::Repair);
        assert_eq!(t_rep.delivered.as_ref().unwrap().ordered_ids, vec!["N4", "N1", "N2"]);
        count_transition(&t_rep, &state, &edges, &vecs, &query, &task, &auth, &mut summary)?;
    }

    // Counterexample A: AnswerOnlyCache fails when k changes (3 -> 4) or exact_scores/witnesses requested without state
    {
        let cached_answer = vec!["N4".to_string(), "N1".to_string(), "N2".to_string()];
        task.k = 4;
        task.obligations.structural_witnesses = true;
        let oracle_k4 = exact_int_oracle(&nodes, &edges, &vecs, &query, &task, &auth)?;
        // Answer-only cache lacks 4th winner N3 and witnesses!
        summary.answer_only_cache_counterexample_caught =
            cached_answer.len() < oracle_k4.ordered_ids.len();

        let r_k = ChangeReceipt {
            from_gen: 5,
            to_gen: 6,
            universe_hash: auth.universe_hash.clone(),
            authority_hash: auth.digest(),
            op: ReceiptOp::TaskChange { new_task: task.clone() },
        };
        state.apply_receipt_atomic(&r_k, &query).unwrap();
        let mut prov = IntSourceProvider {
            nodes: &nodes,
            edges: &edges,
            vectors: &vecs,
            query: &query,
            auth: &auth,
            relation_filter: None,
            gen: state.generation,
            stats: AcquisitionStats::default(),
        };
        let t_k4 = state.observe(Some(&mut prov));
        assert_eq!(t_k4.delivered.as_ref().unwrap().ordered_ids, oracle_k4.ordered_ids);
        count_transition(&t_k4, &state, &edges, &vecs, &query, &task, &auth, &mut summary)?;
    }

    // Authority revocation of domain "notebook" -> must REFUSE before reading any protected node!
    {
        let revoked_auth = AuthorityScope::from_universe(
            &nodes,
            vec!["other_only".into()],
            vec![AccessTier::DomainShared],
        );
        let r_auth = ChangeReceipt {
            from_gen: 6,
            to_gen: 7,
            universe_hash: auth.universe_hash.clone(),
            authority_hash: auth.digest(),
            op: ReceiptOp::AuthorityOrUniverseChange { new_auth: revoked_auth.clone() },
        };
        state.apply_receipt_atomic(&r_auth, &query).unwrap();
        let t_refuse = state.observe(None);
        summary.authority_revocation_refused = t_refuse.kind == TransitionKind::Refuse;
        summary.refuse_transitions += 1;
        summary.reload_sequence_steps += 1;
    }

    Ok(summary)
}
