use std::collections::{BTreeSet, VecDeque};

use serde::{Deserialize, Serialize};

use crate::le01_contract::{
    checked_dot_i128, checked_l1_i128, exact_bfs_reachable, exact_int_oracle, exact_real_dot_f32,
    gamma64, next_down, next_up, AccessTier, ArithmeticMode, AuthorityScope, ChangeReceipt,
    ContractError, ExactIntInterval, GraphEdge, NodeMeta, OutputObligations, RealInterval,
    ReceiptOp, TaskContract,
};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum AnchorMode {
    Rolling,
    Anchored,
    Directional,
    BrokenLatestEditOnly,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct IntNumericalAnchor {
    pub q0: Vec<i64>,
    pub s0: i128,
    pub x0_abs: Vec<i64>,
    pub x0_l1: i128,
    pub cum_edit_l1: i128,
    pub latest_edit_l1: i128,
    pub rolling_interval: ExactIntInterval,
    pub anchor_gen: u64,
    pub is_exact_at_current: bool,
}

impl IntNumericalAnchor {
    pub fn from_exact(q: &[i64], x: &[i64], gen: u64) -> Result<Self, ContractError> {
        let s0 = checked_dot_i128(q, x)?;
        let x0_l1 = checked_l1_i128(x)?;
        let mut x0_abs = Vec::with_capacity(x.len());
        for &v in x {
            let av = v.checked_abs().ok_or(ContractError::ArithmeticOverflow)?;
            x0_abs.push(av);
        }
        Ok(Self {
            q0: q.to_vec(),
            s0,
            x0_abs,
            x0_l1,
            cum_edit_l1: 0,
            latest_edit_l1: 0,
            rolling_interval: ExactIntInterval::exact(s0),
            anchor_gen: gen,
            is_exact_at_current: true,
        })
    }

    pub fn apply_vector_edit(&mut self, delta_x: &[i64]) -> Result<(), ContractError> {
        let dl1 = checked_l1_i128(delta_x)?;
        self.cum_edit_l1 = self
            .cum_edit_l1
            .checked_add(dl1)
            .ok_or(ContractError::ArithmeticOverflow)?;
        self.latest_edit_l1 = dl1;
        if dl1 > 0 {
            self.is_exact_at_current = false;
        }
        Ok(())
    }

    pub fn step_rolling(&mut self, prev_q: &[i64], new_q: &[i64], step_edit_l1: i128) -> Result<(), ContractError> {
        if prev_q.len() != new_q.len() {
            return Err(ContractError::DimensionMismatch);
        }
        let mut dq_inf: i128 = 0;
        let mut q_inf: i128 = 0;
        for (&pq, &nq) in prev_q.iter().zip(new_q) {
            let diff = (nq as i128)
                .checked_sub(pq as i128)
                .and_then(|d| d.checked_abs())
                .ok_or(ContractError::ArithmeticOverflow)?;
            if diff > dq_inf {
                dq_inf = diff;
            }
            let aq = (nq as i128).checked_abs().ok_or(ContractError::ArithmeticOverflow)?;
            if aq > q_inf {
                q_inf = aq;
            }
        }
        let max_norm = self
            .x0_l1
            .checked_add(self.cum_edit_l1)
            .ok_or(ContractError::ArithmeticOverflow)?;
        let term1 = dq_inf
            .checked_mul(max_norm)
            .ok_or(ContractError::ArithmeticOverflow)?;
        let term2 = q_inf
            .checked_mul(step_edit_l1)
            .ok_or(ContractError::ArithmeticOverflow)?;
        let eps = term1
            .checked_add(term2)
            .ok_or(ContractError::ArithmeticOverflow)?;
        self.rolling_interval = ExactIntInterval {
            lower: self
                .rolling_interval
                .lower
                .checked_sub(eps)
                .ok_or(ContractError::ArithmeticOverflow)?,
            upper: self
                .rolling_interval
                .upper
                .checked_add(eps)
                .ok_or(ContractError::ArithmeticOverflow)?,
        };
        if eps > 0 {
            self.is_exact_at_current = false;
        }
        Ok(())
    }

    pub fn evaluate_interval(&self, mode: AnchorMode, q: &[i64]) -> Result<ExactIntInterval, ContractError> {
        if q.len() != self.q0.len() {
            return Err(ContractError::DimensionMismatch);
        }
        if mode == AnchorMode::Rolling {
            return Ok(self.rolling_interval);
        }
        let mut q_inf: i128 = 0;
        let mut dq_inf: i128 = 0;
        let mut dir_term: i128 = 0;
        for j in 0..q.len() {
            let aq = (q[j] as i128)
                .checked_abs()
                .ok_or(ContractError::ArithmeticOverflow)?;
            if aq > q_inf {
                q_inf = aq;
            }
            let dq = (q[j] as i128)
                .checked_sub(self.q0[j] as i128)
                .and_then(|d| d.checked_abs())
                .ok_or(ContractError::ArithmeticOverflow)?;
            if dq > dq_inf {
                dq_inf = dq;
            }
            let p = dq
                .checked_mul(self.x0_abs[j] as i128)
                .ok_or(ContractError::ArithmeticOverflow)?;
            dir_term = dir_term
                .checked_add(p)
                .ok_or(ContractError::ArithmeticOverflow)?;
        }
        let q_term = match mode {
            AnchorMode::Directional => dir_term,
            AnchorMode::Anchored | AnchorMode::BrokenLatestEditOnly => dq_inf
                .checked_mul(self.x0_l1)
                .ok_or(ContractError::ArithmeticOverflow)?,
            AnchorMode::Rolling => unreachable!(),
        };
        let e_bound = match mode {
            AnchorMode::BrokenLatestEditOnly => self.latest_edit_l1,
            _ => self.cum_edit_l1,
        };
        let mut_term = q_inf
            .checked_mul(e_bound)
            .ok_or(ContractError::ArithmeticOverflow)?;
        let eps = q_term
            .checked_add(mut_term)
            .ok_or(ContractError::ArithmeticOverflow)?;
        Ok(ExactIntInterval {
            lower: self
                .s0
                .checked_sub(eps)
                .ok_or(ContractError::ArithmeticOverflow)?,
            upper: self
                .s0
                .checked_add(eps)
                .ok_or(ContractError::ArithmeticOverflow)?,
        })
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct RealNumericalAnchor {
    pub q0: Vec<f32>,
    pub s0_lo: f64,
    pub s0_hi: f64,
    pub x0_abs: Vec<f32>,
    pub x0_l1_hi: f64,
    pub cum_edit_l1_hi: f64,
    pub anchor_gen: u64,
    pub is_exact_at_current: bool,
}

impl RealNumericalAnchor {
    pub fn from_exact(q: &[f32], x: &[f32], gen: u64) -> Result<Self, ContractError> {
        if q.len() != x.len() {
            return Err(ContractError::DimensionMismatch);
        }
        let s0 = exact_real_dot_f32(q, x)?;
        let mut l1_sum = 0.0f64;
        let mut x0_abs = Vec::with_capacity(x.len());
        for &v in x {
            if !v.is_finite() {
                return Err(ContractError::NonFiniteOrOutOfDomain);
            }
            let av = v.abs();
            x0_abs.push(av);
            l1_sum = next_up(l1_sum + f64::from(av));
        }
        // exact_real_dot_f32 sums an exact Shewchuk expansion; outward-round by 2 ULPs to enclose exact real value
        let s0_lo = next_down(next_down(s0));
        let s0_hi = next_up(next_up(s0));
        Ok(Self {
            q0: q.to_vec(),
            s0_lo,
            s0_hi,
            x0_abs,
            x0_l1_hi: next_up(l1_sum * (1.0 + gamma64(x.len() + 2))),
            cum_edit_l1_hi: 0.0,
            anchor_gen: gen,
            is_exact_at_current: true,
        })
    }

    pub fn apply_vector_edit_bound(&mut self, delta_l1_hi: f64) -> Result<(), ContractError> {
        if !delta_l1_hi.is_finite() || delta_l1_hi < 0.0 {
            return Err(ContractError::NonFiniteOrOutOfDomain);
        }
        if delta_l1_hi > 0.0 {
            self.cum_edit_l1_hi = next_up(self.cum_edit_l1_hi + delta_l1_hi);
            self.is_exact_at_current = false;
        }
        Ok(())
    }

    pub fn evaluate_interval(&self, directional: bool, q: &[f32]) -> Result<RealInterval, ContractError> {
        if q.len() != self.q0.len() {
            return Err(ContractError::DimensionMismatch);
        }
        if self.is_exact_at_current && q == self.q0.as_slice() && self.cum_edit_l1_hi == 0.0 {
            return Ok(RealInterval {
                lower: self.s0_lo,
                upper: self.s0_hi,
            });
        }
        let d = q.len();
        let mut q_inf = 0.0f64;
        let mut dq_inf = 0.0f64;
        let mut dir_sum = 0.0f64;
        for j in 0..d {
            if !q[j].is_finite() {
                return Err(ContractError::NonFiniteOrOutOfDomain);
            }
            let qj = f64::from(q[j]);
            let q0j = f64::from(self.q0[j]);
            let aq = qj.abs();
            if aq > q_inf {
                q_inf = aq;
            }
            let dq = next_up((qj - q0j).abs());
            if dq > dq_inf {
                dq_inf = dq;
            }
            let term = next_up(dq * f64::from(self.x0_abs[j]));
            dir_sum = next_up(dir_sum + term);
        }
        let q_err = if directional {
            next_up(dir_sum * (1.0 + gamma64(2 * d + 4)))
        } else {
            next_up(dq_inf * self.x0_l1_hi)
        };
        let mut_err = next_up(q_inf * self.cum_edit_l1_hi);
        let total_err = next_up(q_err + mut_err);
        Ok(RealInterval {
            lower: next_down(self.s0_lo - total_err),
            upper: next_up(self.s0_hi + total_err),
        })
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum StructuralStatus {
    Established { path: Vec<GraphEdge> },
    Excluded { closed_set: BTreeSet<usize> },
    Unresolved,
}

impl StructuralStatus {
    pub fn apply_graph_delete(
        &mut self,
        deleted_edges: &[GraphEdge],
        complete: bool,
        auth: &AuthorityScope,
        nodes: &[NodeMeta],
        root: usize,
        relation_filter: Option<&str>,
    ) {
        if !complete {
            // Incomplete deletion receipt cannot certify path survival, nor can it invalidate closed sets.
            if matches!(self, StructuralStatus::Established { .. }) {
                *self = StructuralStatus::Unresolved;
            }
            return;
        }
        if let StructuralStatus::Established { path } = self {
            let broken = path.iter().any(|pe| {
                !auth.is_authorized(&nodes[pe.from])
                    || !auth.is_authorized(&nodes[pe.to])
                    || relation_filter.map(|rf| rf != pe.kind).unwrap_or(false)
                    || deleted_edges.contains(pe)
            });
            if broken || !auth.is_authorized(&nodes[root]) {
                *self = StructuralStatus::Unresolved;
            }
        }
    }

    pub fn apply_graph_insert(
        &mut self,
        inserted_edges: &[GraphEdge],
        complete: bool,
        auth: &AuthorityScope,
        nodes: &[NodeMeta],
        root: usize,
        relation_filter: Option<&str>,
    ) {
        if !complete {
            if matches!(self, StructuralStatus::Excluded { .. }) {
                *self = StructuralStatus::Unresolved;
            }
            return;
        }
        if let StructuralStatus::Excluded { closed_set } = self {
            if !auth.is_authorized(&nodes[root]) || !closed_set.contains(&root) {
                *self = StructuralStatus::Unresolved;
                return;
            }
            let crossed = inserted_edges.iter().any(|e| {
                let kind_ok = relation_filter.map(|rf| rf == e.kind).unwrap_or(true);
                kind_ok
                    && auth.is_authorized(&nodes[e.from])
                    && auth.is_authorized(&nodes[e.to])
                    && closed_set.contains(&e.from)
                    && !closed_set.contains(&e.to)
            });
            if crossed {
                *self = StructuralStatus::Unresolved;
            }
        }
    }
}

#[derive(Clone, Debug, Default, Eq, PartialEq, Serialize, Deserialize)]
pub struct AcquisitionStats {
    pub structural_acquisitions: usize,
    pub score_acquisitions: usize,
    pub exact_completions_without_new_acq: usize,
}

/// Admitted source provider simulating/enforcing lawful access with explicit acquisition counting.
pub struct IntSourceProvider<'a> {
    pub nodes: &'a [NodeMeta],
    pub edges: &'a [GraphEdge],
    pub vectors: &'a [Vec<i64>],
    pub query: &'a [i64],
    pub auth: &'a AuthorityScope,
    pub relation_filter: Option<&'a str>,
    pub gen: u64,
    pub stats: AcquisitionStats,
}

impl<'a> IntSourceProvider<'a> {
    pub fn acquire_score(&mut self, row: usize) -> Result<IntNumericalAnchor, ContractError> {
        if row >= self.nodes.len() || !self.auth.is_authorized(&self.nodes[row]) {
            return Err(ContractError::UnauthorizedNode(
                self.nodes.get(row).map(|m| m.id.clone()).unwrap_or_default(),
            ));
        }
        self.stats.score_acquisitions += 1;
        IntNumericalAnchor::from_exact(self.query, &self.vectors[row], self.gen)
    }

    pub fn acquire_structural_witness(
        &mut self,
        root: usize,
        target: usize,
    ) -> Result<StructuralStatus, ContractError> {
        if root >= self.nodes.len()
            || target >= self.nodes.len()
            || !self.auth.is_authorized(&self.nodes[root])
            || !self.auth.is_authorized(&self.nodes[target])
        {
            return Err(ContractError::UnauthorizedNode(
                self.nodes
                    .get(target)
                    .map(|m| m.id.clone())
                    .unwrap_or_default(),
            ));
        }
        self.stats.structural_acquisitions += 1;
        if root == target {
            return Ok(StructuralStatus::Established { path: Vec::new() });
        }
        let n = self.nodes.len();
        let mut parent: Vec<Option<(usize, GraphEdge)>> = vec![None; n];
        let mut vis = vec![false; n];
        let mut q = VecDeque::new();
        vis[root] = true;
        q.push_back(root);
        let mut closed_set = BTreeSet::new();
        closed_set.insert(root);
        while let Some(u) = q.pop_front() {
            if u == target {
                let mut path = Vec::new();
                let mut cur = target;
                while cur != root {
                    let (p, edge) = parent[cur].clone().unwrap();
                    path.push(edge);
                    cur = p;
                }
                path.reverse();
                return Ok(StructuralStatus::Established { path });
            }
            for e in self.edges {
                if e.from != u {
                    continue;
                }
                if let Some(rf) = self.relation_filter {
                    if e.kind != rf {
                        continue;
                    }
                }
                if !self.auth.is_authorized(&self.nodes[e.to]) {
                    continue;
                }
                if !vis[e.to] {
                    vis[e.to] = true;
                    closed_set.insert(e.to);
                    parent[e.to] = Some((u, e.clone()));
                    q.push_back(e.to);
                }
            }
        }
        Ok(StructuralStatus::Excluded { closed_set })
    }
}

#[inline]
pub fn int_interval_strictly_beats(
    a_iv: ExactIntInterval,
    a_id: &str,
    b_iv: ExactIntInterval,
    b_id: &str,
) -> bool {
    a_iv.lower > b_iv.upper || (a_iv.lower == b_iv.upper && a_id < b_id)
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum ObservationArm {
    FreshExact,
    StructuralFirst,
    CoupledEye,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct DeliveredIntOutput {
    pub ordered_ids: Vec<String>,
    pub exact_scores: Option<Vec<(String, i128)>>,
    pub witnesses: Option<Vec<(String, Vec<GraphEdge>)>>,
    pub underfilled: bool,
    pub resolved_structural_count: usize,
    pub unresolved_structural_count: usize,
    pub stats: AcquisitionStats,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CoupledIntObserver {
    pub nodes: Vec<NodeMeta>,
    pub auth: AuthorityScope,
    pub gen: u64,
    pub anchor_mode: AnchorMode,
    pub last_query: Vec<i64>,
    pub anchors: Vec<Option<IntNumericalAnchor>>,
    pub structural: Vec<StructuralStatus>,
    pub cached_root: usize,
    pub cached_filter: Option<String>,
}

impl CoupledIntObserver {
    pub fn new(
        nodes: Vec<NodeMeta>,
        auth: AuthorityScope,
        gen: u64,
        anchor_mode: AnchorMode,
        query: Vec<i64>,
        root: usize,
        relation_filter: Option<String>,
    ) -> Self {
        let n = nodes.len();
        Self {
            nodes,
            auth,
            gen,
            anchor_mode,
            last_query: query,
            anchors: vec![None; n],
            structural: vec![StructuralStatus::Unresolved; n],
            cached_root: root,
            cached_filter: relation_filter,
        }
    }

    pub fn apply_receipt(
        &mut self,
        receipt: &ChangeReceipt,
        new_query: &[i64],
    ) -> Result<(), ContractError> {
        if receipt.from_gen != self.gen || receipt.to_gen != self.gen + 1 {
            return Err(ContractError::MixedOrSkippedGeneration {
                expected: self.gen,
                got_from: receipt.from_gen,
                got_to: receipt.to_gen,
            });
        }
        if receipt.universe_hash != self.auth.universe_hash
            || receipt.authority_hash != self.auth.digest()
        {
            return Err(ContractError::UniverseOrAuthorityMismatch);
        }
        let mut step_edit_l1 = vec![0i128; self.nodes.len()];
        match &receipt.op {
            ReceiptOp::QueryChange => {}
            ReceiptOp::VectorEditsInt { edits } => {
                for (row, delta) in edits {
                    if *row >= self.nodes.len() {
                        return Err(ContractError::DimensionMismatch);
                    }
                    let dl1 = checked_l1_i128(delta)?;
                    step_edit_l1[*row] = step_edit_l1[*row]
                        .checked_add(dl1)
                        .ok_or(ContractError::ArithmeticOverflow)?;
                    // Crucial: apply mutation allowance EVEN IF row is Excluded or Unresolved
                    if let Some(anchor) = &mut self.anchors[*row] {
                        anchor.apply_vector_edit(delta)?;
                    }
                }
            }
            ReceiptOp::GraphEdgesDelete { edges, complete } => {
                for s in &mut self.structural {
                    s.apply_graph_delete(
                        edges,
                        *complete,
                        &self.auth,
                        &self.nodes,
                        self.cached_root,
                        self.cached_filter.as_deref(),
                    );
                }
            }
            ReceiptOp::GraphEdgesInsert { edges, complete } => {
                for s in &mut self.structural {
                    s.apply_graph_insert(
                        edges,
                        *complete,
                        &self.auth,
                        &self.nodes,
                        self.cached_root,
                        self.cached_filter.as_deref(),
                    );
                }
            }
            ReceiptOp::TaskChange { new_task } => {
                if new_task.root != self.cached_root
                    || new_task.relation_filter != self.cached_filter
                {
                    self.cached_root = new_task.root;
                    self.cached_filter = new_task.relation_filter.clone();
                    for s in &mut self.structural {
                        *s = StructuralStatus::Unresolved;
                    }
                }
            }
            ReceiptOp::AuthorityOrUniverseChange { new_auth } => {
                self.auth = new_auth.clone();
                for (i, n) in self.nodes.iter().enumerate() {
                    if !self.auth.is_authorized(n) {
                        self.anchors[i] = None;
                        self.structural[i] = StructuralStatus::Unresolved;
                    }
                }
                for s in &mut self.structural {
                    // Scope changed; re-validate all structural witnesses conservatively
                    *s = StructuralStatus::Unresolved;
                }
            }
            ReceiptOp::VectorEditsReal { .. } => {
                return Err(ContractError::NonFiniteOrOutOfDomain);
            }
        }
        if self.anchor_mode == AnchorMode::Rolling {
            for (i, opt_a) in self.anchors.iter_mut().enumerate() {
                if let Some(a) = opt_a {
                    a.step_rolling(&self.last_query, new_query, step_edit_l1[i])?;
                }
            }
        } else if new_query != self.last_query.as_slice() {
            for opt_a in &mut self.anchors {
                if let Some(a) = opt_a {
                    if a.q0 != new_query {
                        a.is_exact_at_current = false;
                    }
                }
            }
        }
        self.last_query = new_query.to_vec();
        self.gen = receipt.to_gen;
        Ok(())
    }

    pub fn resolve_task(
        &mut self,
        arm: ObservationArm,
        provider: &mut IntSourceProvider<'_>,
        task: &TaskContract,
    ) -> Result<DeliveredIntOutput, ContractError> {
        let before_stats = provider.stats.clone();
        if task.root >= self.nodes.len() || !self.auth.is_authorized(&self.nodes[task.root]) {
            return Err(ContractError::UnauthorizedNode(
                self.nodes
                    .get(task.root)
                    .map(|m| m.id.clone())
                    .unwrap_or_default(),
            ));
        }
        if task.root != self.cached_root || task.relation_filter != self.cached_filter {
            self.cached_root = task.root;
            self.cached_filter = task.relation_filter.clone();
            for s in &mut self.structural {
                *s = StructuralStatus::Unresolved;
            }
        }

        if arm == ObservationArm::FreshExact {
            let n = self.nodes.len();
            let mut m_list = Vec::new();
            for i in 0..n {
                if !self.auth.is_authorized(&self.nodes[i]) {
                    continue;
                }
                let st = provider.acquire_structural_witness(task.root, i)?;
                self.structural[i] = st.clone();
                if matches!(st, StructuralStatus::Established { .. }) {
                    let a = provider.acquire_score(i)?;
                    self.anchors[i] = Some(a);
                    m_list.push(i);
                }
            }
            m_list.sort_by(|&a, &b| {
                let sa = self.anchors[a].as_ref().unwrap().s0;
                let sb = self.anchors[b].as_ref().unwrap().s0;
                sb.cmp(&sa)
                    .then_with(|| self.nodes[a].id.cmp(&self.nodes[b].id))
            });
            m_list.truncate(task.k);
            return self.finalize_certified(m_list, task, &before_stats, &provider.stats);
        }

        if arm == ObservationArm::StructuralFirst {
            for i in 0..self.nodes.len() {
                if !self.auth.is_authorized(&self.nodes[i]) {
                    continue;
                }
                if matches!(self.structural[i], StructuralStatus::Unresolved) {
                    self.structural[i] = provider.acquire_structural_witness(task.root, i)?;
                }
            }
        }

        // Initial score acquisition only for nodes with no anchor yet:
        // StructuralFirst acquires anchors for Established (or all non-Excluded);
        // CoupledEye acquires anchors for P (Established or Unresolved) so it has initial intervals.
        for i in 0..self.nodes.len() {
            if !self.auth.is_authorized(&self.nodes[i]) {
                continue;
            }
            let in_p = !matches!(self.structural[i], StructuralStatus::Excluded { .. });
            let need_anchor = match arm {
                ObservationArm::StructuralFirst => {
                    matches!(self.structural[i], StructuralStatus::Established { .. })
                        && self.anchors[i].is_none()
                }
                ObservationArm::CoupledEye => in_p && self.anchors[i].is_none(),
                ObservationArm::FreshExact => false,
            };
            if need_anchor {
                self.anchors[i] = Some(provider.acquire_score(i)?);
            }
        }

        loop {
            let mut intervals: Vec<ExactIntInterval> =
                vec![ExactIntInterval::exact(0); self.nodes.len()];
            let mut m_nodes = Vec::new();
            let mut p_nodes = Vec::new();
            for i in 0..self.nodes.len() {
                if !self.auth.is_authorized(&self.nodes[i]) {
                    continue;
                }
                match &self.structural[i] {
                    StructuralStatus::Excluded { .. } => {}
                    StructuralStatus::Established { .. } => {
                        if self.anchors[i].is_none() {
                            self.anchors[i] = Some(provider.acquire_score(i)?);
                        }
                        intervals[i] = self.anchors[i]
                            .as_ref()
                            .unwrap()
                            .evaluate_interval(self.anchor_mode, provider.query)?;
                        m_nodes.push(i);
                        p_nodes.push(i);
                    }
                    StructuralStatus::Unresolved => {
                        if arm == ObservationArm::StructuralFirst {
                            self.structural[i] =
                                provider.acquire_structural_witness(task.root, i)?;
                            continue;
                        }
                        if self.anchors[i].is_none() {
                            self.anchors[i] = Some(provider.acquire_score(i)?);
                        }
                        intervals[i] = self.anchors[i]
                            .as_ref()
                            .unwrap()
                            .evaluate_interval(self.anchor_mode, provider.query)?;
                        p_nodes.push(i);
                    }
                }
            }

            // Sort M by pessimistic lower key desc, id asc
            m_nodes.sort_by(|&a, &b| {
                intervals[b]
                    .lower
                    .cmp(&intervals[a].lower)
                    .then_with(|| self.nodes[a].id.cmp(&self.nodes[b].id))
            });

            if task.k == 0 {
                return self.finalize_certified(Vec::new(), task, &before_stats, &provider.stats);
            }

            // Case 1: Underfilled possible population |P| < k
            if p_nodes.len() < task.k {
                if m_nodes.len() < p_nodes.len() {
                    // Must resolve an Unresolved node in P to verify M == P for underfill!
                    let unresolved_node = *p_nodes
                        .iter()
                        .find(|&&i| matches!(self.structural[i], StructuralStatus::Unresolved))
                        .unwrap();
                    self.structural[unresolved_node] =
                        provider.acquire_structural_witness(task.root, unresolved_node)?;
                    continue;
                }
                // Verify pairwise strict ordering within W = M
                let mut internal_ambig = None;
                for w in m_nodes.windows(2) {
                    if !int_interval_strictly_beats(
                        intervals[w[0]],
                        &self.nodes[w[0]].id,
                        intervals[w[1]],
                        &self.nodes[w[1]].id,
                    ) {
                        internal_ambig = Some((w[0], w[1]));
                        break;
                    }
                }
                if let Some((a, b)) = internal_ambig {
                    let a_exact = self.anchor_is_exact(a, provider.query);
                    let b_exact = self.anchor_is_exact(b, provider.query);
                    if !a_exact || !b_exact {
                        let pick = if !a_exact
                            && (b_exact
                                || (intervals[a].upper - intervals[a].lower)
                                    >= (intervals[b].upper - intervals[b].lower))
                        {
                            a
                        } else {
                            b
                        };
                        self.anchors[pick] = Some(provider.acquire_score(pick)?);
                        continue;
                    }
                    // Both exact and still not strictly beating => impossible unless exact equality breaks id tie,
                    // which strictly_beats handles; if reversed order, re-sort/refresh both to make intervals exact.
                }
                if task.obligations.exact_scores {
                    if let Some(&need_exact) = m_nodes
                        .iter()
                        .find(|&&w| !self.anchor_is_exact(w, provider.query))
                    {
                        self.anchors[need_exact] = Some(provider.acquire_score(need_exact)?);
                        continue;
                    }
                }
                return self.finalize_certified(m_nodes, task, &before_stats, &provider.stats);
            }

            // Case 2: Need at least k definite winners in M
            if m_nodes.len() < task.k {
                // Pick Unresolved node in P with highest upper bound
                let target = p_nodes
                    .iter()
                    .copied()
                    .filter(|&i| matches!(self.structural[i], StructuralStatus::Unresolved))
                    .max_by(|&a, &b| {
                        intervals[a]
                            .upper
                            .cmp(&intervals[b].upper)
                            .then_with(|| self.nodes[b].id.cmp(&self.nodes[a].id))
                    })
                    .unwrap();
                self.structural[target] = provider.acquire_structural_witness(task.root, target)?;
                continue;
            }

            let w_slice: Vec<usize> = m_nodes[..task.k].to_vec();
            let in_w = |idx: usize| w_slice.contains(&idx);

            // Find all blockers in P \ W that W[k-1] does NOT strictly beat
            let k_last = w_slice[task.k - 1];
            let mut blockers: Vec<usize> = p_nodes
                .iter()
                .copied()
                .filter(|&j| {
                    !in_w(j)
                        && !int_interval_strictly_beats(
                            intervals[k_last],
                            &self.nodes[k_last].id,
                            intervals[j],
                            &self.nodes[j].id,
                        )
                })
                .collect();

            // Check internal ambiguity within W
            let mut internal_ambig = None;
            for win in w_slice.windows(2) {
                if !int_interval_strictly_beats(
                    intervals[win[0]],
                    &self.nodes[win[0]].id,
                    intervals[win[1]],
                    &self.nodes[win[1]].id,
                ) {
                    internal_ambig = Some((win[0], win[1]));
                    break;
                }
            }

            if blockers.is_empty() && internal_ambig.is_none() {
                if task.obligations.exact_scores {
                    if let Some(&need_exact) = w_slice
                        .iter()
                        .find(|&&w| !self.anchor_is_exact(w, provider.query))
                    {
                        self.anchors[need_exact] = Some(provider.acquire_score(need_exact)?);
                        continue;
                    }
                }
                return self.finalize_certified(w_slice, task, &before_stats, &provider.stats);
            }

            // Pick next acquisition step to resolve blockers or internal ambiguity:
            if !blockers.is_empty() {
                blockers.sort_by(|&a, &b| {
                    intervals[b]
                        .upper
                        .cmp(&intervals[a].upper)
                        .then_with(|| self.nodes[a].id.cmp(&self.nodes[b].id))
                });
                let top_b = blockers[0];
                let k_exact = self.anchor_is_exact(k_last, provider.query);
                let b_exact = self.anchor_is_exact(top_b, provider.query);
                let b_is_unresolved = matches!(self.structural[top_b], StructuralStatus::Unresolved);

                if b_is_unresolved && b_exact {
                    // Score is already exact and genuinely threatens top-k => must resolve structure!
                    self.structural[top_b] = provider.acquire_structural_witness(task.root, top_b)?;
                    continue;
                }
                if !k_exact
                    && (intervals[k_last].upper - intervals[k_last].lower)
                        >= (intervals[top_b].upper - intervals[top_b].lower)
                {
                    self.anchors[k_last] = Some(provider.acquire_score(k_last)?);
                    continue;
                }
                if !b_exact {
                    self.anchors[top_b] = Some(provider.acquire_score(top_b)?);
                    continue;
                }
                if b_is_unresolved {
                    self.structural[top_b] = provider.acquire_structural_witness(task.root, top_b)?;
                    continue;
                }
                if !k_exact {
                    self.anchors[k_last] = Some(provider.acquire_score(k_last)?);
                    continue;
                }
                return Err(ContractError::UnresolvedTieOrMargin);
            }

            if let Some((a, b)) = internal_ambig {
                let a_exact = self.anchor_is_exact(a, provider.query);
                let b_exact = self.anchor_is_exact(b, provider.query);
                if !a_exact
                    && (b_exact
                        || (intervals[a].upper - intervals[a].lower)
                            >= (intervals[b].upper - intervals[b].lower))
                {
                    self.anchors[a] = Some(provider.acquire_score(a)?);
                    continue;
                }
                if !b_exact {
                    self.anchors[b] = Some(provider.acquire_score(b)?);
                    continue;
                }
                return Err(ContractError::UnresolvedTieOrMargin);
            }
        }
    }

    fn anchor_is_exact(&self, row: usize, query: &[i64]) -> bool {
        if let Some(a) = &self.anchors[row] {
            match self.anchor_mode {
                AnchorMode::Rolling => a.rolling_interval.is_exact(),
                AnchorMode::Anchored | AnchorMode::Directional => {
                    a.cum_edit_l1 == 0 && a.q0.as_slice() == query
                }
                AnchorMode::BrokenLatestEditOnly => a.latest_edit_l1 == 0 && a.q0.as_slice() == query,
            }
        } else {
            false
        }
    }

    fn finalize_certified(
        &self,
        winners: Vec<usize>,
        task: &TaskContract,
        before_stats: &AcquisitionStats,
        after_stats: &AcquisitionStats,
    ) -> Result<DeliveredIntOutput, ContractError> {
        let ordered_ids: Vec<String> = winners.iter().map(|&i| self.nodes[i].id.clone()).collect();
        let exact_scores = if task.obligations.exact_scores {
            let mut out = Vec::with_capacity(winners.len());
            for &w in &winners {
                let a = self.anchors[w]
                    .as_ref()
                    .ok_or(ContractError::UnresolvedTieOrMargin)?;
                out.push((self.nodes[w].id.clone(), a.s0));
            }
            Some(out)
        } else {
            None
        };
        let witnesses = if task.obligations.structural_witnesses {
            let mut out = Vec::with_capacity(winners.len());
            for &w in &winners {
                match &self.structural[w] {
                    StructuralStatus::Established { path } => {
                        out.push((self.nodes[w].id.clone(), path.clone()));
                    }
                    _ => return Err(ContractError::InvalidWitness("Missing established path".into())),
                }
            }
            Some(out)
        } else {
            None
        };

        let mut resolved_structural_count = 0usize;
        let mut unresolved_structural_count = 0usize;
        for (i, n) in self.nodes.iter().enumerate() {
            if !self.auth.is_authorized(n) {
                continue;
            }
            match self.structural[i] {
                StructuralStatus::Established { .. } | StructuralStatus::Excluded { .. } => {
                    resolved_structural_count += 1;
                }
                StructuralStatus::Unresolved => unresolved_structural_count += 1,
            }
        }

        let delta_struct = after_stats.structural_acquisitions - before_stats.structural_acquisitions;
        let delta_score = after_stats.score_acquisitions - before_stats.score_acquisitions;
        let zero_new = if delta_struct == 0 && delta_score == 0 { 1 } else { 0 };

        Ok(DeliveredIntOutput {
            ordered_ids,
            exact_scores,
            witnesses,
            underfilled: winners.len() < task.k,
            resolved_structural_count,
            unresolved_structural_count,
            stats: AcquisitionStats {
                structural_acquisitions: delta_struct,
                score_acquisitions: delta_score,
                exact_completions_without_new_acq: zero_new,
            },
        })
    }
}

/// Deterministic SplitMix64 RNG so Pass II / Pass III synthetic studies are byte-reproducible.
#[derive(Clone, Debug)]
pub struct DetRng(pub u64);

impl DetRng {
    pub fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e37_79b9_7f4a_7c15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
        z ^ (z >> 31)
    }

    pub fn gen_range_i64(&mut self, lo: i64, hi_incl: i64) -> i64 {
        let span = (hi_incl - lo + 1) as u64;
        lo + (self.next_u64() % span) as i64
    }

    pub fn gen_usize(&mut self, upper_excl: usize) -> usize {
        (self.next_u64() % upper_excl as u64) as usize
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Le02Summary {
    pub pass2_numerical_checks: usize,
    pub pass2_numerical_mismatches: usize,
    pub pass2_broken_control_violations: usize,
    pub pass2_structural_checks: usize,
    pub pass2_structural_mismatches: usize,
    pub pass2_structural_repairs_total: usize,
    pub pass2_structural_repairs_answer_changed: usize,
    pub pass2_structural_repairs_answer_remained_true: usize,
    pub pass2_structural_repairs_answer_remained_false: usize,
    pub pass2_structural_repairs_false_to_true: usize,
    pub pass2_structural_repairs_true_to_false: usize,
    pub pass3_coupled_tasks: usize,
    pub pass3_ordered_mismatches: usize,
    pub pass3_underfilled_tasks: usize,
    pub pass3_fresh_struct_acq: usize,
    pub pass3_fresh_score_acq: usize,
    pub pass3_sf_struct_acq: usize,
    pub pass3_sf_score_acq: usize,
    pub pass3_coupled_struct_acq: usize,
    pub pass3_coupled_score_acq: usize,
    pub pass3_coupled_unresolved_remaining: usize,
    pub pass3_coupled_zero_acq_tasks: usize,
    pub high_score_entrant_control_passed: bool,
    pub low_score_entrant_control_passed: bool,
    pub underfilled_control_passed: bool,
}

pub fn run_le02_suite() -> Result<Le02Summary, ContractError> {
    let mut summary = Le02Summary {
        pass2_numerical_checks: 0,
        pass2_numerical_mismatches: 0,
        pass2_broken_control_violations: 0,
        pass2_structural_checks: 0,
        pass2_structural_mismatches: 0,
        pass2_structural_repairs_total: 0,
        pass2_structural_repairs_answer_changed: 0,
        pass2_structural_repairs_answer_remained_true: 0,
        pass2_structural_repairs_answer_remained_false: 0,
        pass2_structural_repairs_false_to_true: 0,
        pass2_structural_repairs_true_to_false: 0,
        pass3_coupled_tasks: 0,
        pass3_ordered_mismatches: 0,
        pass3_underfilled_tasks: 0,
        pass3_fresh_struct_acq: 0,
        pass3_fresh_score_acq: 0,
        pass3_sf_struct_acq: 0,
        pass3_sf_score_acq: 0,
        pass3_coupled_struct_acq: 0,
        pass3_coupled_score_acq: 0,
        pass3_coupled_unresolved_remaining: 0,
        pass3_coupled_zero_acq_tasks: 0,
        high_score_entrant_control_passed: false,
        low_score_entrant_control_passed: false,
        underfilled_control_passed: false,
    };

    // 1. Pass II Numerical Anchor Suite (6 families x 8 traces x 32 steps, n=48, d=8, k=4)
    let mut rng = DetRng(2026_1213_0201);
    let families = ["moving", "returning", "sparse", "mixed", "tie_stress", "directional_sep"];
    let n_num = 48usize;
    let d_num = 8usize;
    let _k_num = 4usize;

    let _nodes_num: Vec<NodeMeta> = (0..n_num)
        .map(|i| NodeMeta {
            id: format!("vec-{i:03}"),
            domain: "notebook".into(),
            tier: AccessTier::DomainShared,
        })
        .collect();
    let _auth_num = AuthorityScope::from_universe(
        &_nodes_num,
        vec!["notebook".into()],
        vec![AccessTier::DomainShared],
    );

    for &fam in &families {
        for _trace in 0..8 {
            let mut q: Vec<i64> = if fam == "directional_sep" {
                vec![20, 0, 0, 0, 0, 0, 0, 0]
            } else {
                (0..d_num).map(|_| rng.gen_range_i64(-10, 10)).collect()
            };
            let mut vecs: Vec<Vec<i64>> = (0..n_num)
                .map(|r| {
                    if fam == "directional_sep" {
                        vec![
                            (r as i64 * 10) - 240,
                            rng.gen_range_i64(-2, 2),
                            rng.gen_range_i64(-2, 2),
                            rng.gen_range_i64(-2, 2),
                            rng.gen_range_i64(-2, 2),
                            rng.gen_range_i64(-2, 2),
                            rng.gen_range_i64(-2, 2),
                            rng.gen_range_i64(-2, 2),
                        ]
                    } else if fam == "tie_stress" {
                        (0..d_num).map(|_| rng.gen_range_i64(-3, 3)).collect()
                    } else {
                        (0..d_num).map(|_| rng.gen_range_i64(-15, 15)).collect()
                    }
                })
                .collect();

            let q0 = q.clone();
            let mut rolling: Vec<IntNumericalAnchor> = vecs
                .iter()
                .map(|v| IntNumericalAnchor::from_exact(&q, v, 0))
                .collect::<Result<Vec<_>, _>>()?;
            let mut anchored = rolling.clone();
            let mut directional = rolling.clone();
            let mut broken = rolling.clone();

            for step in 0..32usize {
                let prev_q = q.clone();
                match fam {
                    "moving" => {
                        for j in 0..d_num {
                            q[j] += rng.gen_range_i64(-2, 2);
                        }
                    }
                    "returning" => {
                        if step % 4 == 3 {
                            q = q0.clone();
                        } else {
                            for j in 0..d_num {
                                q[j] += rng.gen_range_i64(-2, 2);
                            }
                        }
                    }
                    "sparse" => {
                        // query static, mutate 2 rows
                    }
                    "mixed" | "tie_stress" => {
                        for j in 0..d_num {
                            q[j] += rng.gen_range_i64(-1, 1);
                        }
                    }
                    "directional_sep" => {
                        // Only orthogonal coordinates change; first coordinate stays fixed
                        for j in 1..d_num {
                            q[j] = rng.gen_range_i64(-2, 2);
                        }
                    }
                    _ => {}
                }

                let mut step_dl1 = vec![0i128; n_num];
                if fam == "sparse" || fam == "mixed" || fam == "tie_stress" {
                    let num_edits = if fam == "sparse" { 2 } else { 3 };
                    for _ in 0..num_edits {
                        let r = rng.gen_usize(n_num);
                        let coord = rng.gen_usize(d_num);
                        let delta_val = if fam == "tie_stress" { 1 } else { rng.gen_range_i64(-2, 2) };
                        let mut dx = vec![0i64; d_num];
                        dx[coord] = delta_val;
                        vecs[r][coord] += delta_val;
                        let dl1 = checked_l1_i128(&dx)?;
                        step_dl1[r] += dl1;
                        rolling[r].apply_vector_edit(&dx)?;
                        anchored[r].apply_vector_edit(&dx)?;
                        directional[r].apply_vector_edit(&dx)?;
                        broken[r].apply_vector_edit(&dx)?;
                    }
                }
                for r in 0..n_num {
                    rolling[r].step_rolling(&prev_q, &q, step_dl1[r])?;
                    let exact = checked_dot_i128(&q, &vecs[r])?;
                    for (mode, a) in [
                        (AnchorMode::Rolling, &rolling[r]),
                        (AnchorMode::Anchored, &anchored[r]),
                        (AnchorMode::Directional, &directional[r]),
                    ] {
                        let iv = a.evaluate_interval(mode, &q)?;
                        summary.pass2_numerical_checks += 1;
                        if !iv.contains(exact) {
                            summary.pass2_numerical_mismatches += 1;
                        }
                    }
                    let brok_iv = broken[r].evaluate_interval(AnchorMode::BrokenLatestEditOnly, &q)?;
                    if !brok_iv.contains(exact) {
                        summary.pass2_broken_control_violations += 1;
                    }
                }
            }
        }
    }

    // Also run explicit broken LatestEditOnly control counterexample (two consecutive +1 edits)
    let q_ctrl = vec![1i64];
    let x_ctrl = vec![0i64];
    let mut ctrl_broken = IntNumericalAnchor::from_exact(&q_ctrl, &x_ctrl, 0)?;
    ctrl_broken.apply_vector_edit(&[1])?;
    ctrl_broken.apply_vector_edit(&[1])?;
    let bad_iv = ctrl_broken.evaluate_interval(AnchorMode::BrokenLatestEditOnly, &q_ctrl)?;
    let true_s = checked_dot_i128(&q_ctrl, &[2])?;
    assert!(!bad_iv.contains(true_s), "BrokenLatestEditOnly must fail on repeated +1 edits");
    summary.pass2_broken_control_violations += 1;

    // 2. Pass II Structural Mutation Suite (3 graph families x 24 traces x 48 mutations)
    let g_nodes: Vec<NodeMeta> = (0..16)
        .map(|i| NodeMeta {
            id: format!("g-{i:02}"),
            domain: "notebook".into(),
            tier: AccessTier::DomainShared,
        })
        .collect();
    let g_auth = AuthorityScope::from_universe(
        &g_nodes,
        vec!["notebook".into()],
        vec![AccessTier::DomainShared],
    );
    for density in [20usize, 50, 12] {
        for _trace in 0..24 {
            let mut edges: Vec<GraphEdge> = Vec::new();
            for _ in 0..density {
                let u = rng.gen_usize(16);
                let v = rng.gen_usize(16);
                if u != v {
                    let e = GraphEdge { from: u, to: v, kind: "link".into() };
                    if !edges.contains(&e) {
                        edges.push(e);
                    }
                }
            }
            if density == 12 {
                // chain-seeded
                for u in 0..10 {
                    let e = GraphEdge { from: u, to: u + 1, kind: "link".into() };
                    if !edges.contains(&e) {
                        edges.push(e);
                    }
                }
            }
            let target = 10usize;
            let mut witness = {
                let mut prov = IntSourceProvider {
                    nodes: &g_nodes,
                    edges: &edges,
                    vectors: &vec![vec![0i64; 1]; 16],
                    query: &[0i64],
                    auth: &g_auth,
                    relation_filter: None,
                    gen: 0,
                    stats: AcquisitionStats::default(),
                };
                prov.acquire_structural_witness(0, target)?
            };
            let mut prev_answer = matches!(witness, StructuralStatus::Established { .. });
            for _step in 0..48 {
                let do_insert = edges.is_empty() || (rng.next_u64() % 2 == 0);
                if do_insert {
                    let u = rng.gen_usize(16);
                    let v = rng.gen_usize(16);
                    let e = GraphEdge { from: u, to: v, kind: "link".into() };
                    if u != v && !edges.contains(&e) {
                        edges.push(e.clone());
                        witness.apply_graph_insert(&[e], true, &g_auth, &g_nodes, 0, None);
                    }
                } else {
                    let idx = rng.gen_usize(edges.len());
                    let e = edges.remove(idx);
                    witness.apply_graph_delete(&[e], true, &g_auth, &g_nodes, 0, None);
                }
                let bfs = exact_bfs_reachable(16, &edges, 0, None, &g_auth, &g_nodes)?;
                let oracle_ans = bfs[target];
                summary.pass2_structural_checks += 1;
                match &witness {
                    StructuralStatus::Established { .. } => {
                        if !oracle_ans {
                            summary.pass2_structural_mismatches += 1;
                        }
                    }
                    StructuralStatus::Excluded { .. } => {
                        if oracle_ans {
                            summary.pass2_structural_mismatches += 1;
                        }
                    }
                    StructuralStatus::Unresolved => {
                        summary.pass2_structural_repairs_total += 1;
                        if oracle_ans != prev_answer {
                            summary.pass2_structural_repairs_answer_changed += 1;
                            if oracle_ans {
                                summary.pass2_structural_repairs_false_to_true += 1;
                            } else {
                                summary.pass2_structural_repairs_true_to_false += 1;
                            }
                        } else if oracle_ans {
                            summary.pass2_structural_repairs_answer_remained_true += 1;
                        } else {
                            summary.pass2_structural_repairs_answer_remained_false += 1;
                        }
                        let mut prov = IntSourceProvider {
                            nodes: &g_nodes,
                            edges: &edges,
                            vectors: &vec![vec![0i64; 1]; 16],
                            query: &[0i64],
                            auth: &g_auth,
                            relation_filter: None,
                            gen: 0,
                            stats: AcquisitionStats::default(),
                        };
                        witness = prov.acquire_structural_witness(0, target)?;
                        let repaired_ans = matches!(witness, StructuralStatus::Established { .. });
                        if repaired_ans != oracle_ans {
                            summary.pass2_structural_mismatches += 1;
                        }
                        prev_answer = repaired_ans;
                    }
                }
            }
        }
    }

    // 3. Pass III Coupled Eye Suite (n=24, d=8, k=4, 4 families x 12 traces x 24 steps)
    let n_c = 24usize;
    let d_c = 8usize;
    let nodes_c: Vec<NodeMeta> = (0..n_c)
        .map(|i| NodeMeta {
            id: format!("c-{i:02}"),
            domain: "notebook".into(),
            tier: AccessTier::DomainShared,
        })
        .collect();
    let auth_c = AuthorityScope::from_universe(
        &nodes_c,
        vec!["notebook".into()],
        vec![AccessTier::DomainShared],
    );
    let task_c = TaskContract {
        root: 0,
        k: 4,
        arithmetic: ArithmeticMode::ExactInteger,
        obligations: OutputObligations {
            membership_and_order: true,
            exact_scores: false,
            structural_witnesses: false,
        },
        relation_filter: None,
    };

    for fam in ["sparse", "dense", "gate", "ties"] {
        for _trace in 0..12 {
            let mut q: Vec<i64> = (0..d_c).map(|_| rng.gen_range_i64(-8, 8)).collect();
            let mut vecs: Vec<Vec<i64>> = (0..n_c)
                .map(|_| {
                    (0..d_c)
                        .map(|_| if fam == "ties" { rng.gen_range_i64(-2, 2) } else { rng.gen_range_i64(-10, 10) })
                        .collect()
                })
                .collect();
            let mut edges: Vec<GraphEdge> = Vec::new();
            let init_edges = match fam {
                "dense" => 70,
                "gate" => 26,
                _ => 38,
            };
            for _ in 0..init_edges {
                let u = rng.gen_usize(n_c);
                let v = rng.gen_usize(n_c);
                if u != v {
                    let e = GraphEdge { from: u, to: v, kind: "link".into() };
                    if !edges.contains(&e) {
                        edges.push(e);
                    }
                }
            }

            let mut obs_sf = CoupledIntObserver::new(
                nodes_c.clone(),
                auth_c.clone(),
                0,
                AnchorMode::Directional,
                q.clone(),
                0,
                None,
            );
            let mut obs_cp = CoupledIntObserver::new(
                nodes_c.clone(),
                auth_c.clone(),
                0,
                AnchorMode::Directional,
                q.clone(),
                0,
                None,
            );
            let mut obs_fresh = CoupledIntObserver::new(
                nodes_c.clone(),
                auth_c.clone(),
                0,
                AnchorMode::Directional,
                q.clone(),
                0,
                None,
            );
            let mut stats_fresh = AcquisitionStats::default();
            let mut stats_sf = AcquisitionStats::default();
            let mut stats_cp = AcquisitionStats::default();

            for step in 0..24u64 {
                if step > 0 {
                    // Mutate query slightly
                    let c = rng.gen_usize(d_c);
                    q[c] += rng.gen_range_i64(-1, 1);
                    let r_q = ChangeReceipt {
                        from_gen: obs_cp.gen,
                        to_gen: obs_cp.gen + 1,
                        universe_hash: auth_c.universe_hash.clone(),
                        authority_hash: auth_c.digest(),
                        op: ReceiptOp::QueryChange,
                    };
                    obs_sf.apply_receipt(&r_q, &q)?;
                    obs_cp.apply_receipt(&r_q, &q)?;

                    // Mutate 1 vector
                    let row = rng.gen_usize(n_c);
                    let coord = rng.gen_usize(d_c);
                    let dv = rng.gen_range_i64(-2, 2);
                    vecs[row][coord] += dv;
                    let mut dx = vec![0i64; d_c];
                    dx[coord] = dv;
                    let r_v = ChangeReceipt {
                        from_gen: obs_cp.gen,
                        to_gen: obs_cp.gen + 1,
                        universe_hash: auth_c.universe_hash.clone(),
                        authority_hash: auth_c.digest(),
                        op: ReceiptOp::VectorEditsInt { edits: vec![(row, dx)] },
                    };
                    obs_sf.apply_receipt(&r_v, &q)?;
                    obs_cp.apply_receipt(&r_v, &q)?;

                    // Edge mutation
                    let r_g = if !edges.is_empty() && rng.next_u64() % 2 == 0 {
                        let e = edges.remove(rng.gen_usize(edges.len()));
                        ChangeReceipt {
                            from_gen: obs_cp.gen,
                            to_gen: obs_cp.gen + 1,
                            universe_hash: auth_c.universe_hash.clone(),
                            authority_hash: auth_c.digest(),
                            op: ReceiptOp::GraphEdgesDelete {
                                edges: vec![e],
                                complete: true,
                            },
                        }
                    } else {
                        let u = rng.gen_usize(n_c);
                        let v = rng.gen_usize(n_c);
                        let ins = if u != v {
                            let e = GraphEdge { from: u, to: v, kind: "link".into() };
                            if !edges.contains(&e) {
                                edges.push(e.clone());
                                vec![e]
                            } else {
                                Vec::new()
                            }
                        } else {
                            Vec::new()
                        };
                        ChangeReceipt {
                            from_gen: obs_cp.gen,
                            to_gen: obs_cp.gen + 1,
                            universe_hash: auth_c.universe_hash.clone(),
                            authority_hash: auth_c.digest(),
                            op: ReceiptOp::GraphEdgesInsert {
                                edges: ins,
                                complete: true,
                            },
                        }
                    };
                    obs_sf.apply_receipt(&r_g, &q)?;
                    obs_cp.apply_receipt(&r_g, &q)?;
                }

                let oracle = exact_int_oracle(&nodes_c, &edges, &vecs, &q, &task_c, &auth_c)?;
                let mut pf = IntSourceProvider {
                    nodes: &nodes_c,
                    edges: &edges,
                    vectors: &vecs,
                    query: &q,
                    auth: &auth_c,
                    relation_filter: None,
                    gen: obs_cp.gen,
                    stats: stats_fresh.clone(),
                };
                let out_fresh = obs_fresh.resolve_task(ObservationArm::FreshExact, &mut pf, &task_c)?;
                stats_fresh = pf.stats;

                let mut psf = IntSourceProvider {
                    nodes: &nodes_c,
                    edges: &edges,
                    vectors: &vecs,
                    query: &q,
                    auth: &auth_c,
                    relation_filter: None,
                    gen: obs_sf.gen,
                    stats: stats_sf.clone(),
                };
                let out_sf = obs_sf.resolve_task(ObservationArm::StructuralFirst, &mut psf, &task_c)?;
                stats_sf = psf.stats;

                let mut pcp = IntSourceProvider {
                    nodes: &nodes_c,
                    edges: &edges,
                    vectors: &vecs,
                    query: &q,
                    auth: &auth_c,
                    relation_filter: None,
                    gen: obs_cp.gen,
                    stats: stats_cp.clone(),
                };
                let out_cp = obs_cp.resolve_task(ObservationArm::CoupledEye, &mut pcp, &task_c)?;
                stats_cp = pcp.stats;

                summary.pass3_coupled_tasks += 1;
                if oracle.underfilled {
                    summary.pass3_underfilled_tasks += 1;
                }
                if out_fresh.ordered_ids != oracle.ordered_ids
                    || out_sf.ordered_ids != oracle.ordered_ids
                    || out_cp.ordered_ids != oracle.ordered_ids
                    || out_cp.underfilled != oracle.underfilled
                {
                    summary.pass3_ordered_mismatches += 1;
                }
                summary.pass3_coupled_unresolved_remaining += out_cp.unresolved_structural_count;
                summary.pass3_coupled_zero_acq_tasks += out_cp.stats.exact_completions_without_new_acq;
            }
            summary.pass3_fresh_struct_acq += stats_fresh.structural_acquisitions;
            summary.pass3_fresh_score_acq += stats_fresh.score_acquisitions;
            summary.pass3_sf_struct_acq += stats_sf.structural_acquisitions;
            summary.pass3_sf_score_acq += stats_sf.score_acquisitions;
            summary.pass3_coupled_struct_acq += stats_cp.structural_acquisitions;
            summary.pass3_coupled_score_acq += stats_cp.score_acquisitions;
        }
    }

    // 4. Explicit diagnostic controls:
    // Control A & B: High-score vs low-score possible entrant
    let ctrl_nodes: Vec<NodeMeta> = ["A", "B", "C", "D", "E"]
        .iter()
        .map(|s| NodeMeta {
            id: (*s).into(),
            domain: "notebook".into(),
            tier: AccessTier::DomainShared,
        })
        .collect();
    let ctrl_auth = AuthorityScope::from_universe(
        &ctrl_nodes,
        vec!["notebook".into()],
        vec![AccessTier::DomainShared],
    );
    let ctrl_q = vec![1i64];
    let ctrl_task = TaskContract {
        root: 0,
        k: 4,
        arithmetic: ArithmeticMode::ExactInteger,
        obligations: OutputObligations::default(),
        relation_filter: None,
    };

    // Low-score entrant E=45 (equal tie or lower): stays Unresolved without touching E's structure!
    {
        let vecs = vec![vec![100], vec![90], vec![80], vec![70], vec![45]];
        let edges = vec![
            GraphEdge { from: 0, to: 1, kind: "link".into() },
            GraphEdge { from: 0, to: 2, kind: "link".into() },
            GraphEdge { from: 0, to: 3, kind: "link".into() },
        ];
        let mut obs = CoupledIntObserver::new(
            ctrl_nodes.clone(),
            ctrl_auth.clone(),
            0,
            AnchorMode::Directional,
            ctrl_q.clone(),
            0,
            None,
        );
        obs.structural[0] = StructuralStatus::Established { path: vec![] };
        obs.structural[1] = StructuralStatus::Established { path: vec![edges[0].clone()] };
        obs.structural[2] = StructuralStatus::Established { path: vec![edges[1].clone()] };
        obs.structural[3] = StructuralStatus::Established { path: vec![edges[2].clone()] };
        // E is Unresolved!
        let mut prov = IntSourceProvider {
            nodes: &ctrl_nodes,
            edges: &edges,
            vectors: &vecs,
            query: &ctrl_q,
            auth: &ctrl_auth,
            relation_filter: None,
            gen: 0,
            stats: AcquisitionStats::default(),
        };
        let res = obs.resolve_task(ObservationArm::CoupledEye, &mut prov, &ctrl_task)?;
        summary.low_score_entrant_control_passed = res.ordered_ids == vec!["A", "B", "C", "D"]
            && res.stats.structural_acquisitions == 0
            && matches!(obs.structural[4], StructuralStatus::Unresolved);
    }

    // High-score possible entrant E=95: forces structural resolution of E!
    {
        let vecs = vec![vec![100], vec![90], vec![80], vec![70], vec![95]];
        let edges = vec![
            GraphEdge { from: 0, to: 1, kind: "link".into() },
            GraphEdge { from: 0, to: 2, kind: "link".into() },
            GraphEdge { from: 0, to: 3, kind: "link".into() },
            GraphEdge { from: 0, to: 4, kind: "link".into() },
        ];
        let mut obs = CoupledIntObserver::new(
            ctrl_nodes.clone(),
            ctrl_auth.clone(),
            0,
            AnchorMode::Directional,
            ctrl_q.clone(),
            0,
            None,
        );
        obs.structural[0] = StructuralStatus::Established { path: vec![] };
        obs.structural[1] = StructuralStatus::Established { path: vec![edges[0].clone()] };
        obs.structural[2] = StructuralStatus::Established { path: vec![edges[1].clone()] };
        obs.structural[3] = StructuralStatus::Established { path: vec![edges[2].clone()] };
        let mut prov = IntSourceProvider {
            nodes: &ctrl_nodes,
            edges: &edges,
            vectors: &vecs,
            query: &ctrl_q,
            auth: &ctrl_auth,
            relation_filter: None,
            gen: 0,
            stats: AcquisitionStats::default(),
        };
        let res = obs.resolve_task(ObservationArm::CoupledEye, &mut prov, &ctrl_task)?;
        summary.high_score_entrant_control_passed = res.ordered_ids == vec!["A", "E", "B", "C"]
            && res.stats.structural_acquisitions == 1
            && matches!(obs.structural[4], StructuralStatus::Established { .. });
    }

    // Underfill control: only A, B reachable; C..E excluded => must resolve M == P!
    {
        let vecs = vec![vec![100], vec![90], vec![80], vec![70], vec![45]];
        let edges = vec![GraphEdge { from: 0, to: 1, kind: "link".into() }];
        let mut obs = CoupledIntObserver::new(
            ctrl_nodes.clone(),
            ctrl_auth.clone(),
            0,
            AnchorMode::Directional,
            ctrl_q.clone(),
            0,
            None,
        );
        let mut prov = IntSourceProvider {
            nodes: &ctrl_nodes,
            edges: &edges,
            vectors: &vecs,
            query: &ctrl_q,
            auth: &ctrl_auth,
            relation_filter: None,
            gen: 0,
            stats: AcquisitionStats::default(),
        };
        let res = obs.resolve_task(ObservationArm::CoupledEye, &mut prov, &ctrl_task)?;
        summary.underfilled_control_passed = res.underfilled
            && res.ordered_ids == vec!["A", "B"]
            && res.unresolved_structural_count == 0;
    }

    Ok(summary)
}
