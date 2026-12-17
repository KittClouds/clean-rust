use std::cmp::Ordering;
use std::collections::VecDeque;

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

pub const FLOAT_U64: f64 = f64::EPSILON / 2.0;

#[inline]
pub fn gamma64(n: usize) -> f64 {
    let x = n as f64 * FLOAT_U64;
    x / (1.0 - x)
}

#[inline]
pub fn next_up(x: f64) -> f64 {
    if x.is_nan() || x == f64::INFINITY {
        return x;
    }
    if x == 0.0 {
        return f64::from_bits(1);
    }
    let b = x.to_bits();
    f64::from_bits(if x > 0.0 { b + 1 } else { b - 1 })
}

#[inline]
pub fn next_down(x: f64) -> f64 {
    if x.is_nan() || x == f64::NEG_INFINITY {
        return x;
    }
    if x == 0.0 {
        return -f64::from_bits(1);
    }
    let b = x.to_bits();
    f64::from_bits(if x > 0.0 { b - 1 } else { b + 1 })
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum AccessTier {
    DomainShared,
    Private,
    Sealed,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct NodeMeta {
    pub id: String,
    pub domain: String,
    pub tier: AccessTier,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct AuthorityScope {
    pub allowed_domains: Vec<String>,
    pub allowed_tiers: Vec<AccessTier>,
    pub universe_hash: String,
}

impl AuthorityScope {
    pub fn from_universe(
        nodes: &[NodeMeta],
        allowed_domains: Vec<String>,
        allowed_tiers: Vec<AccessTier>,
    ) -> Self {
        let mut h = Sha256::new();
        h.update(b"ABYSS-LE01/universe/v1\0");
        h.update(&(nodes.len() as u64).to_le_bytes());
        for n in nodes {
            h.update(n.id.as_bytes());
            h.update([0]);
            h.update(n.domain.as_bytes());
            h.update([0, n.tier as u8]);
        }
        let universe_hash = format!("{:x}", h.finalize());
        Self {
            allowed_domains,
            allowed_tiers,
            universe_hash,
        }
    }

    pub fn is_authorized(&self, node: &NodeMeta) -> bool {
        self.allowed_tiers.contains(&node.tier) && self.allowed_domains.contains(&node.domain)
    }

    pub fn digest(&self) -> String {
        let mut h = Sha256::new();
        h.update(self.universe_hash.as_bytes());
        for d in &self.allowed_domains {
            h.update(b"|d:");
            h.update(d.as_bytes());
        }
        for t in &self.allowed_tiers {
            h.update([b'|', *t as u8]);
        }
        format!("{:x}", h.finalize())
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct OutputObligations {
    pub membership_and_order: bool,
    pub exact_scores: bool,
    pub structural_witnesses: bool,
}

impl Default for OutputObligations {
    fn default() -> Self {
        Self {
            membership_and_order: true,
            exact_scores: false,
            structural_witnesses: false,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum ArithmeticMode {
    ExactInteger,
    FiniteReal,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct TaskContract {
    pub root: usize,
    pub k: usize,
    pub arithmetic: ArithmeticMode,
    pub obligations: OutputObligations,
    pub relation_filter: Option<String>,
}

impl TaskContract {
    pub fn digest(&self, query_digest: &str) -> String {
        let mut h = Sha256::new();
        h.update(&(self.root as u64).to_le_bytes());
        h.update(&(self.k as u64).to_le_bytes());
        h.update([self.arithmetic as u8]);
        h.update([
            self.obligations.membership_and_order as u8,
            self.obligations.exact_scores as u8,
            self.obligations.structural_witnesses as u8,
        ]);
        if let Some(rf) = &self.relation_filter {
            h.update(rf.as_bytes());
        }
        h.update(query_digest.as_bytes());
        format!("{:x}", h.finalize())
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ExactIntInterval {
    pub lower: i128,
    pub upper: i128,
}

impl ExactIntInterval {
    #[inline]
    pub fn exact(v: i128) -> Self {
        Self { lower: v, upper: v }
    }
    #[inline]
    pub fn is_exact(&self) -> bool {
        self.lower == self.upper
    }
    #[inline]
    pub fn contains(&self, v: i128) -> bool {
        self.lower <= v && v <= self.upper
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct RealInterval {
    pub lower: f64,
    pub upper: f64,
}

impl RealInterval {
    #[inline]
    pub fn contains(&self, v: f64) -> bool {
        self.lower <= v && v <= self.upper
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum ContractError {
    ArithmeticOverflow,
    NonFiniteOrOutOfDomain,
    DimensionMismatch,
    UnauthorizedNode(String),
    MixedOrSkippedGeneration { expected: u64, got_from: u64, got_to: u64 },
    DuplicateReceipt(u64),
    UniverseOrAuthorityMismatch,
    UnresolvedTieOrMargin,
    InvalidWitness(String),
}

impl std::fmt::Display for ContractError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}

impl std::error::Error for ContractError {}

/// Checked exact integer dot product (i128).
pub fn checked_dot_i128(a: &[i64], b: &[i64]) -> Result<i128, ContractError> {
    if a.len() != b.len() {
        return Err(ContractError::DimensionMismatch);
    }
    let mut acc: i128 = 0;
    for (&x, &y) in a.iter().zip(b) {
        let prod = (x as i128)
            .checked_mul(y as i128)
            .ok_or(ContractError::ArithmeticOverflow)?;
        acc = acc
            .checked_add(prod)
            .ok_or(ContractError::ArithmeticOverflow)?;
    }
    Ok(acc)
}

/// Checked L1 norm in i128.
pub fn checked_l1_i128(v: &[i64]) -> Result<i128, ContractError> {
    let mut acc: i128 = 0;
    for &x in v {
        let ax = (x as i128)
            .checked_abs()
            .ok_or(ContractError::ArithmeticOverflow)?;
        acc = acc.checked_add(ax).ok_or(ContractError::ArithmeticOverflow)?;
    }
    Ok(acc)
}

/// Exact Shewchuk adaptive expansion dot product over stored binary32 vectors.
/// Every product f64::from(a_f32) * f64::from(b_f32) is exact in IEEE-754 binary64.
pub fn exact_real_dot_f32(q: &[f32], x: &[f32]) -> Result<f64, ContractError> {
    if q.len() != x.len() {
        return Err(ContractError::DimensionMismatch);
    }
    let exp = exact_real_expansion(q, x)?;
    Ok(exp.iter().copied().sum())
}

pub fn exact_real_expansion(q: &[f32], x: &[f32]) -> Result<Vec<f64>, ContractError> {
    let mut exp: Vec<f64> = Vec::with_capacity(8);
    for (&qf, &xf) in q.iter().zip(x) {
        if !qf.is_finite() || !xf.is_finite() || qf.abs() > 1e6 || xf.abs() > 1e6 {
            return Err(ContractError::NonFiniteOrOutOfDomain);
        }
        let p = f64::from(qf) * f64::from(xf);
        if p != 0.0 {
            grow_expansion(&mut exp, p);
        }
    }
    Ok(exp)
}

fn grow_expansion(e: &mut Vec<f64>, mut b: f64) {
    let mut write = 0usize;
    for i in 0..e.len() {
        let a = e[i];
        let q = b + a;
        // corrected TwoSum (Knuth): av_ = virtual `a`, bv_ = virtual `b`
        let av_ = q - b;
        let bv_ = q - av_;
        let h = (a - av_) + (b - bv_);
        if h != 0.0 {
            e[write] = h;
            write += 1;
        }
        b = q;
    }
    e.truncate(write);
    if b != 0.0 {
        e.push(b);
    }
}

pub fn cmp_exact_real_dots(q: &[f32], a: &[f32], b: &[f32]) -> Result<Ordering, ContractError> {
    let ea = exact_real_expansion(q, a)?;
    let eb = exact_real_expansion(q, b)?;
    let mut diff = ea;
    for &x in &eb {
        grow_expansion(&mut diff, -x);
    }
    if diff.is_empty() {
        Ok(Ordering::Equal)
    } else {
        let top = *diff.last().unwrap();
        Ok(if top > 0.0 {
            Ordering::Greater
        } else if top < 0.0 {
            Ordering::Less
        } else {
            Ordering::Equal
        })
    }
}

/// Certified binary64 dot product with outward error bound gamma(6d+4)*abs_sum.
pub fn compensated_dot_f64(a: &[f64], b: &[f64]) -> (f64, f64) {
    let mut sum = 0.0;
    let mut corr = 0.0;
    let mut abs_sum = 0.0;
    for (&x, &y) in a.iter().zip(b) {
        let p = x * y;
        abs_sum += p.abs();
        let t = sum + p;
        if sum.abs() >= p.abs() {
            corr += (sum - t) + p;
        } else {
            corr += (p - t) + sum;
        }
        sum = t;
    }
    let s = sum + corr;
    let err = next_up(gamma64(6 * a.len() + 4) * abs_sum);
    (s, err)
}

#[derive(Clone, Debug, Eq, PartialEq, Hash, Serialize, Deserialize)]
pub struct GraphEdge {
    pub from: usize,
    pub to: usize,
    pub kind: String,
}

/// Separate exact structural BFS oracle (never shares code with Living Eye witnesses).
pub fn exact_bfs_reachable(
    n: usize,
    edges: &[GraphEdge],
    root: usize,
    relation_filter: Option<&str>,
    auth: &AuthorityScope,
    nodes: &[NodeMeta],
) -> Result<Vec<bool>, ContractError> {
    if root >= n || !auth.is_authorized(&nodes[root]) {
        return Err(ContractError::UnauthorizedNode(
            nodes.get(root).map(|m| m.id.clone()).unwrap_or_default(),
        ));
    }
    let mut adj: Vec<Vec<usize>> = vec![Vec::new(); n];
    for e in edges {
        if let Some(rf) = relation_filter {
            if e.kind != rf {
                continue;
            }
        }
        if auth.is_authorized(&nodes[e.from]) && auth.is_authorized(&nodes[e.to]) {
            adj[e.from].push(e.to);
        }
    }
    let mut vis = vec![false; n];
    let mut q = VecDeque::new();
    vis[root] = true;
    q.push_back(root);
    while let Some(u) = q.pop_front() {
        for &v in &adj[u] {
            if !vis[v] {
                vis[v] = true;
                q.push_back(v);
            }
        }
    }
    Ok(vis)
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct OracleIntResult {
    pub eligible_count: usize,
    pub ordered_ids: Vec<String>,
    pub exact_scores: Vec<(String, i128)>,
    pub underfilled: bool,
}

/// Exhaustive exact-integer reference oracle (LE01).
pub fn exact_int_oracle(
    nodes: &[NodeMeta],
    edges: &[GraphEdge],
    vectors: &[Vec<i64>],
    query: &[i64],
    task: &TaskContract,
    auth: &AuthorityScope,
) -> Result<OracleIntResult, ContractError> {
    let reach = exact_bfs_reachable(
        nodes.len(),
        edges,
        task.root,
        task.relation_filter.as_deref(),
        auth,
        nodes,
    )?;
    let mut scored: Vec<(usize, i128)> = Vec::new();
    for (idx, &elig) in reach.iter().enumerate() {
        if elig {
            let s = checked_dot_i128(query, &vectors[idx])?;
            scored.push((idx, s));
        }
    }
    scored.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| nodes[a.0].id.cmp(&nodes[b.0].id)));
    let take_n = task.k.min(scored.len());
    let underfilled = scored.len() < task.k;
    let ordered_ids = scored[..take_n]
        .iter()
        .map(|(i, _)| nodes[*i].id.clone())
        .collect();
    let exact_scores = scored[..take_n]
        .iter()
        .map(|(i, s)| (nodes[*i].id.clone(), *s))
        .collect();
    Ok(OracleIntResult {
        eligible_count: scored.len(),
        ordered_ids,
        exact_scores,
        underfilled,
    })
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct OracleRealResult {
    pub eligible_count: usize,
    pub ordered_ids: Vec<String>,
    pub exact_scores: Vec<(String, f64)>,
    pub underfilled: bool,
    pub has_exact_tie_on_boundary: bool,
}

/// Exhaustive exact-real Shewchuk reference oracle (LE01 / LE05).
pub fn exact_real_oracle(
    nodes: &[NodeMeta],
    edges: &[GraphEdge],
    vectors: &[&[f32]],
    query: &[f32],
    task: &TaskContract,
    auth: &AuthorityScope,
) -> Result<OracleRealResult, ContractError> {
    let reach = exact_bfs_reachable(
        nodes.len(),
        edges,
        task.root,
        task.relation_filter.as_deref(),
        auth,
        nodes,
    )?;
    let mut scored: Vec<(usize, f64)> = Vec::new();
    for (idx, &elig) in reach.iter().enumerate() {
        if elig {
            let s = exact_real_dot_f32(query, vectors[idx])?;
            scored.push((idx, s));
        }
    }
    // Sort using exact expansion comparison on equal/near-equal floats
    let mut err: Option<ContractError> = None;
    scored.sort_by(|a, b| {
        if err.is_some() {
            return Ordering::Equal;
        }
        if (a.1 - b.1).abs() > 1e-11 {
            b.1.partial_cmp(&a.1).unwrap_or(Ordering::Equal)
        } else {
            match cmp_exact_real_dots(query, vectors[b.0], vectors[a.0]) {
                Ok(Ordering::Equal) => nodes[a.0].id.cmp(&nodes[b.0].id),
                Ok(ord) => ord,
                Err(e) => {
                    err = Some(e);
                    Ordering::Equal
                }
            }
        }
    });
    if let Some(e) = err {
        return Err(e);
    }

    let take_n = task.k.min(scored.len());
    let mut has_tie = false;
    for w in scored[..take_n].windows(2) {
        if cmp_exact_real_dots(query, vectors[w[0].0], vectors[w[1].0])? == Ordering::Equal {
            has_tie = true;
        }
    }
    if take_n > 0 && scored.len() > take_n {
        let kth = scored[take_n - 1].0;
        for &(other, _) in &scored[take_n..] {
            if cmp_exact_real_dots(query, vectors[kth], vectors[other])? == Ordering::Equal {
                has_tie = true;
            }
        }
    }

    Ok(OracleRealResult {
        eligible_count: scored.len(),
        ordered_ids: scored[..take_n].iter().map(|(i, _)| nodes[*i].id.clone()).collect(),
        exact_scores: scored[..take_n].iter().map(|(i, s)| (nodes[*i].id.clone(), *s)).collect(),
        underfilled: scored.len() < task.k,
        has_exact_tie_on_boundary: has_tie,
    })
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub enum ReceiptOp {
    QueryChange,
    VectorEditsInt { edits: Vec<(usize, Vec<i64>)> }, // (row, delta_x)
    VectorEditsReal { edits: Vec<(usize, Vec<f32>)> }, // (row, new_vector) with delta bound
    GraphEdgesInsert { edges: Vec<GraphEdge>, complete: bool },
    GraphEdgesDelete { edges: Vec<GraphEdge>, complete: bool },
    TaskChange { new_task: TaskContract },
    AuthorityOrUniverseChange { new_auth: AuthorityScope },
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ChangeReceipt {
    pub from_gen: u64,
    pub to_gen: u64,
    pub universe_hash: String,
    pub authority_hash: String,
    pub op: ReceiptOp,
}
