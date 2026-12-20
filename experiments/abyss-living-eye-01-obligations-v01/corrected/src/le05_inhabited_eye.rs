use std::collections::{BTreeSet, HashMap, VecDeque};
use std::fs;
use std::path::Path;
use std::time::Instant;

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::le01_contract::{
    exact_real_dot_f32, exact_real_oracle, next_up, AccessTier, ArithmeticMode, AuthorityScope,
    ChangeReceipt, ContractError, GraphEdge, NodeMeta, OutputObligations, RealInterval, ReceiptOp,
    TaskContract,
};
use crate::le02_memory_of_distinction::{
    AcquisitionStats, ObservationArm, RealNumericalAnchor, StructuralStatus,
};
use crate::le03_closed_eye::{TransitionKind, TypedDependencyLedger, UnresolvedObligation};

pub const WILD_BODY_BUNDLE_DIR: &str = r"C:\orraenix-data\research-bundles\wild-body-admission-v01";

#[derive(Deserialize)]
struct ManifestEntry {
    bytes: usize,
    sha256: String,
}

#[derive(Deserialize)]
struct ShaManifest {
    files: HashMap<String, ManifestEntry>,
}

#[derive(Deserialize)]
struct ObjectRow {
    resource_id: String,
    domain_id: String,
    access_tier: String,
}

#[derive(Deserialize)]
struct VectorManifestRow {
    domain_id: String,
    local_id: String,
    row_index: usize,
}

#[derive(Deserialize)]
struct RelEndpoint {
    resource_id: String,
}

#[derive(Deserialize)]
struct RelRow {
    relation_kind: String,
    from: RelEndpoint,
    to: RelEndpoint,
}

pub struct WildBodyCohort {
    pub generation_id: String,
    pub space_id: String,
    pub rows: usize,
    pub dim: usize,
    pub nodes: Vec<NodeMeta>,
    pub auth: AuthorityScope,
    pub edges: Vec<GraphEdge>,
    pub vectors: Vec<Vec<f32>>,
    pub w1_queries: Vec<Vec<f32>>,
    pub rel_task_roots: Vec<(String, usize)>,
    pub load_and_verify_ns: u128,
}

fn sha256_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    format!("{:x}", h.finalize())
}

pub fn load_wild_body_cohort(bundle_dir: &Path) -> Result<WildBodyCohort, ContractError> {
    let t0 = Instant::now();
    let auth_manifest_bytes = fs::read(bundle_dir.join("AUTHORITY-AND-COMPLETENESS-MANIFEST.json"))
        .map_err(|e| ContractError::InvalidWitness(e.to_string()))?;
    let auth_json: serde_json::Value = serde_json::from_slice(&auth_manifest_bytes)
        .map_err(|e| ContractError::InvalidWitness(e.to_string()))?;
    if auth_json["bundle_id"].as_str() != Some("wild-body-admission-v01") {
        return Err(ContractError::UniverseOrAuthorityMismatch);
    }

    let manifest_bytes = fs::read(bundle_dir.join("SHA256-MANIFEST.json"))
        .map_err(|e| ContractError::InvalidWitness(e.to_string()))?;
    let sha_manifest: ShaManifest = serde_json::from_slice(&manifest_bytes)
        .map_err(|e| ContractError::InvalidWitness(e.to_string()))?;

    let verify_file = |rel: &str| -> Result<Vec<u8>, ContractError> {
        let data = fs::read(bundle_dir.join(rel))
            .map_err(|e| ContractError::InvalidWitness(format!("{rel}: {e}")))?;
        let exp = sha_manifest
            .files
            .get(rel)
            .ok_or_else(|| ContractError::InvalidWitness(format!("missing manifest entry {rel}")))?;
        if data.len() != exp.bytes || sha256_hex(&data) != exp.sha256 {
            return Err(ContractError::InvalidWitness(format!(
                "sha256/size mismatch on {rel}"
            )));
        }
        Ok(data)
    };

    let passport_bytes = verify_file("vectors/generation_passport.json")?;
    let passport: serde_json::Value = serde_json::from_slice(&passport_bytes)
        .map_err(|e| ContractError::InvalidWitness(e.to_string()))?;
    let rows = passport["rows"]
        .as_u64()
        .ok_or(ContractError::DimensionMismatch)? as usize;
    let dim = passport["dimension"]
        .as_u64()
        .ok_or(ContractError::DimensionMismatch)? as usize;
    let generation_id = passport["generation_id"]
        .as_str()
        .unwrap_or_default()
        .to_string();
    let space_id = passport["space_id"]
        .as_str()
        .unwrap_or_default()
        .to_string();

    let vec_bytes = verify_file("vectors/vectors_f32.bin")?;
    let _tq_bytes = verify_file("vectors/vectors_tq4.bin")?;
    let q_bytes = verify_file("vectors/w1_query_vectors_f32.bin")?;
    let vm_bytes = verify_file("vectors/vectors_manifest.jsonl")?;
    let obj_bytes = verify_file("objects.jsonl")?;
    let rel_bytes = verify_file("relationships.jsonl")?;
    let tasks_bytes = verify_file("tasks_w1.json")?;

    let vec_slice: &[f32] = bytemuck::try_cast_slice(&vec_bytes)
        .map_err(|_| ContractError::DimensionMismatch)?;
    let q_slice: &[f32] = bytemuck::try_cast_slice(&q_bytes)
        .map_err(|_| ContractError::DimensionMismatch)?;
    if vec_slice.len() != rows * dim || q_slice.len() % dim != 0 {
        return Err(ContractError::DimensionMismatch);
    }
    if vec_slice.iter().chain(q_slice).any(|x| !x.is_finite()) {
        return Err(ContractError::NonFiniteOrOutOfDomain);
    }

    let mut vectors = Vec::with_capacity(rows);
    for r in 0..rows {
        vectors.push(vec_slice[r * dim..(r + 1) * dim].to_vec());
    }
    let mut w1_queries = Vec::new();
    for c in q_slice.chunks_exact(dim) {
        w1_queries.push(c.to_vec());
    }

    let mut obj_tiers: HashMap<String, (String, AccessTier)> = HashMap::with_capacity(rows);
    for line in std::str::from_utf8(&obj_bytes)
        .map_err(|e| ContractError::InvalidWitness(e.to_string()))?
        .lines()
    {
        if line.trim().is_empty() {
            continue;
        }
        let o: ObjectRow =
            serde_json::from_str(line).map_err(|e| ContractError::InvalidWitness(e.to_string()))?;
        let tier = match o.access_tier.as_str() {
            "domain_shared" => AccessTier::DomainShared,
            "private" => AccessTier::Private,
            _ => AccessTier::Sealed,
        };
        if tier != AccessTier::DomainShared {
            return Err(ContractError::UnauthorizedNode(o.resource_id));
        }
        obj_tiers.insert(o.resource_id, (o.domain_id, tier));
    }

    let mut nodes = vec![
        NodeMeta {
            id: String::new(),
            domain: String::new(),
            tier: AccessTier::Sealed
        };
        rows
    ];
    let mut id_to_idx: HashMap<String, usize> = HashMap::with_capacity(rows);
    for line in std::str::from_utf8(&vm_bytes)
        .map_err(|e| ContractError::InvalidWitness(e.to_string()))?
        .lines()
    {
        if line.trim().is_empty() {
            continue;
        }
        let v: VectorManifestRow =
            serde_json::from_str(line).map_err(|e| ContractError::InvalidWitness(e.to_string()))?;
        let rid = format!("{}::{}", v.domain_id, v.local_id);
        let (dom, tier) = obj_tiers
            .get(&rid)
            .cloned()
            .unwrap_or((v.domain_id.clone(), AccessTier::DomainShared));
        nodes[v.row_index] = NodeMeta {
            id: rid.clone(),
            domain: dom,
            tier,
        };
        id_to_idx.insert(rid, v.row_index);
    }

    let auth = AuthorityScope::from_universe(
        &nodes,
        vec!["notebook".into(), "library".into()],
        vec![AccessTier::DomainShared],
    );

    let mut edges = Vec::new();
    for line in std::str::from_utf8(&rel_bytes)
        .map_err(|e| ContractError::InvalidWitness(e.to_string()))?
        .lines()
    {
        if line.trim().is_empty() {
            continue;
        }
        let r: RelRow =
            serde_json::from_str(line).map_err(|e| ContractError::InvalidWitness(e.to_string()))?;
        if let (Some(&u), Some(&v)) = (
            id_to_idx.get(&r.from.resource_id),
            id_to_idx.get(&r.to.resource_id),
        ) {
            edges.push(GraphEdge {
                from: u,
                to: v,
                kind: r.relation_kind,
            });
        }
    }

    let tasks_val: serde_json::Value = serde_json::from_slice(&tasks_bytes)
        .map_err(|e| ContractError::InvalidWitness(e.to_string()))?;
    let mut rel_task_roots = Vec::new();
    if let Some(arr) = tasks_val["relationship_filtered"].as_array() {
        for item in arr {
            let tid = item["task_id"].as_str().unwrap_or_default().to_string();
            let seed = item["seed_resource_id"]
                .as_str()
                .unwrap_or_default()
                .to_string();
            if let Some(&idx) = id_to_idx.get(&seed) {
                rel_task_roots.push((tid, idx));
            }
        }
    }

    Ok(WildBodyCohort {
        generation_id,
        space_id,
        rows,
        dim,
        nodes,
        auth,
        edges,
        vectors,
        w1_queries,
        rel_task_roots,
        load_and_verify_ns: t0.elapsed().as_nanos(),
    })
}

pub struct RealSourceProvider<'a> {
    pub nodes: &'a [NodeMeta],
    pub edges: &'a [GraphEdge],
    pub vectors: &'a [Vec<f32>],
    pub query: &'a [f32],
    pub auth: &'a AuthorityScope,
    pub relation_filter: Option<&'a str>,
    pub gen: u64,
    pub stats: AcquisitionStats,
}

impl<'a> RealSourceProvider<'a> {
    pub fn acquire_score(&mut self, row: usize) -> Result<RealNumericalAnchor, ContractError> {
        if row >= self.nodes.len() || !self.auth.is_authorized(&self.nodes[row]) {
            return Err(ContractError::UnauthorizedNode(
                self.nodes
                    .get(row)
                    .map(|m| m.id.clone())
                    .unwrap_or_default(),
            ));
        }
        self.stats.score_acquisitions += 1;
        RealNumericalAnchor::from_exact(self.query, &self.vectors[row], self.gen)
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
pub fn real_interval_strictly_beats(
    a_iv: RealInterval,
    a_id: &str,
    b_iv: RealInterval,
    b_id: &str,
) -> bool {
    a_iv.lower > b_iv.upper || (a_iv.lower == b_iv.upper && a_id < b_id)
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct DeliveredRealOutput {
    pub ordered_ids: Vec<String>,
    pub exact_scores: Option<Vec<(String, f64)>>,
    pub witnesses: Option<Vec<(String, Vec<GraphEdge>)>>,
    pub underfilled: bool,
    pub resolved_structural_count: usize,
    pub unresolved_structural_count: usize,
    pub stats: AcquisitionStats,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct DeliveredRealCertificate {
    pub cert_rev: u64,
    pub generation: u64,
    pub contract_digest: String,
    pub auth_digest: String,
    pub task: TaskContract,
    pub ordered_ids: Vec<String>,
    pub exact_scores: Option<Vec<(String, f64)>>,
    pub witnesses: Option<Vec<(String, Vec<GraphEdge>)>>,
    pub underfilled: bool,
}

pub fn query_digest_f32(q: &[f32]) -> String {
    let mut h = Sha256::new();
    h.update(b"ABYSS-LE05/query_f32/v1\0");
    h.update(&(q.len() as u64).to_le_bytes());
    for &x in q {
        h.update(&x.to_bits().to_le_bytes());
    }
    format!("{:x}", h.finalize())
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct LivingEyeRealState {
    pub generation: u64,
    pub auth: AuthorityScope,
    pub task: TaskContract,
    pub directional: bool,
    pub current_query: Vec<f32>,
    pub nodes: Vec<NodeMeta>,
    pub retained_anchors: Vec<Option<RealNumericalAnchor>>,
    pub retained_structural: Vec<StructuralStatus>,
    pub certificate: Option<DeliveredRealCertificate>,
    pub dependencies: TypedDependencyLedger,
    pub unresolved: Vec<UnresolvedObligation>,
    pub next_cert_rev: u64,
    pub last_transition: TransitionKind,
    pub last_reason: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct RealTransitionRecord {
    pub kind: TransitionKind,
    pub reason: String,
    pub from_gen: u64,
    pub to_gen: u64,
    pub cert_rev: Option<u64>,
    pub delivered: Option<DeliveredRealOutput>,
}

impl LivingEyeRealState {
    pub fn new(
        nodes: Vec<NodeMeta>,
        auth: AuthorityScope,
        task: TaskContract,
        directional: bool,
        query: Vec<f32>,
    ) -> Self {
        let n = nodes.len();
        let qd = query_digest_f32(&query);
        let cd = task.digest(&qd);
        let ad = auth.digest();
        Self {
            generation: 0,
            auth,
            task,
            directional,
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
            last_reason: "Initial uncertified real state".into(),
        }
    }

    pub fn to_json_bytes(&self) -> Result<Vec<u8>, ContractError> {
        serde_json::to_vec(self).map_err(|e| ContractError::InvalidWitness(e.to_string()))
    }

    pub fn from_json_bytes(bytes: &[u8]) -> Result<Self, ContractError> {
        serde_json::from_slice(bytes).map_err(|e| ContractError::InvalidWitness(e.to_string()))
    }

    pub fn apply_receipt_atomic(
        &mut self,
        receipt: &ChangeReceipt,
        new_query: &[f32],
    ) -> Result<(), RealTransitionRecord> {
        let from_gen = self.generation;
        if new_query.len() != self.current_query.len()
            || new_query.iter().any(|x| !x.is_finite())
        {
            return Err(RealTransitionRecord {
                kind: TransitionKind::Refuse,
                reason: "InvalidOrMismatchedRealQuery".into(),
                from_gen,
                to_gen: receipt.to_gen,
                cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                delivered: None,
            });
        }
        if receipt.from_gen != from_gen || receipt.to_gen != from_gen + 1 {
            return Err(RealTransitionRecord {
                kind: TransitionKind::Refuse,
                reason: format!(
                    "SkippedStaleOrMixedGeneration(expected={}, got={}->{})",
                    from_gen, receipt.from_gen, receipt.to_gen
                ),
                from_gen,
                to_gen: receipt.to_gen,
                cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                delivered: None,
            });
        }
        if receipt.universe_hash != self.auth.universe_hash
            || receipt.authority_hash != self.auth.digest()
        {
            return Err(RealTransitionRecord {
                kind: TransitionKind::Refuse,
                reason: "UniverseOrAuthorityMismatch".into(),
                from_gen,
                to_gen: receipt.to_gen,
                cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                delivered: None,
            });
        }

        let mut staged = self.clone();
        match &receipt.op {
            ReceiptOp::QueryChange => {}
            ReceiptOp::VectorEditsReal { edits } => {
                // edits carry (row, delta_x_f32_upper) where we apply outward-rounded L1 norm of delta
                for (row, delta_x) in edits {
                    if *row >= staged.nodes.len() || delta_x.iter().any(|v| !v.is_finite()) {
                        return Err(RealTransitionRecord {
                            kind: TransitionKind::Refuse,
                            reason: "InvalidVectorEditReal".into(),
                            from_gen,
                            to_gen: receipt.to_gen,
                            cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                            delivered: None,
                        });
                    }
                    let mut dl1 = 0.0f64;
                    for &d in delta_x {
                        dl1 = next_up(dl1 + f64::from(d.abs()));
                    }
                    if let Some(a) = &mut staged.retained_anchors[*row] {
                        if a.apply_vector_edit_bound(dl1).is_err() {
                            return Err(RealTransitionRecord {
                                kind: TransitionKind::Refuse,
                                reason: "AnchorEditBoundError".into(),
                                from_gen,
                                to_gen: receipt.to_gen,
                                cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                                delivered: None,
                            });
                        }
                    }
                }
            }
            ReceiptOp::GraphEdgesDelete { edges, complete } => {
                for s in &mut staged.retained_structural {
                    s.apply_graph_delete(
                        edges,
                        *complete,
                        &staged.auth,
                        &staged.nodes,
                        staged.task.root,
                        staged.task.relation_filter.as_deref(),
                    );
                }
            }
            ReceiptOp::GraphEdgesInsert { edges, complete } => {
                for s in &mut staged.retained_structural {
                    s.apply_graph_insert(
                        edges,
                        *complete,
                        &staged.auth,
                        &staged.nodes,
                        staged.task.root,
                        staged.task.relation_filter.as_deref(),
                    );
                }
            }
            ReceiptOp::TaskChange { new_task } => {
                if new_task.root != staged.task.root
                    || new_task.relation_filter != staged.task.relation_filter
                {
                    for s in &mut staged.retained_structural {
                        *s = StructuralStatus::Unresolved;
                    }
                }
                staged.task = new_task.clone();
            }
            ReceiptOp::AuthorityOrUniverseChange { new_auth } => {
                staged.auth = new_auth.clone();
                for (i, n) in staged.nodes.iter().enumerate() {
                    if !staged.auth.is_authorized(n) {
                        staged.retained_anchors[i] = None;
                    }
                }
                for s in &mut staged.retained_structural {
                    *s = StructuralStatus::Unresolved;
                }
            }
            ReceiptOp::VectorEditsInt { .. } => {
                return Err(RealTransitionRecord {
                    kind: TransitionKind::Refuse,
                    reason: "IntEditAppliedToRealState".into(),
                    from_gen,
                    to_gen: receipt.to_gen,
                    cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                    delivered: None,
                });
            }
        }
        if new_query != staged.current_query.as_slice() {
            for a in staged.retained_anchors.iter_mut().flatten() {
                if a.q0.as_slice() != new_query {
                    a.is_exact_at_current = false;
                }
            }
        }
        staged.current_query = new_query.to_vec();
        staged.generation = receipt.to_gen;
        *self = staged;
        Ok(())
    }

    pub fn observe(
        &mut self,
        arm: ObservationArm,
        provider: Option<&mut RealSourceProvider<'_>>,
    ) -> RealTransitionRecord {
        if self.task.root >= self.nodes.len()
            || !self.auth.is_authorized(&self.nodes[self.task.root])
        {
            self.last_transition = TransitionKind::Refuse;
            self.last_reason = "UnauthorizedOrInvalidRoot".into();
            return RealTransitionRecord {
                kind: TransitionKind::Refuse,
                reason: self.last_reason.clone(),
                from_gen: self.generation,
                to_gen: self.generation,
                cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                delivered: None,
            };
        }

        // First try zero-acquisition RETAIN if all needed anchors and structural witnesses already prove current task
        if arm != ObservationArm::FreshExact {
            if let Some(out) = self.try_certify_zero_acq() {
                let rev = self.next_cert_rev;
                self.next_cert_rev += 1;
                let qd = query_digest_f32(&self.current_query);
                self.certificate = Some(DeliveredRealCertificate {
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
                self.last_reason = "Retained certificate with zero source acquisitions".into();
                return RealTransitionRecord {
                    kind: TransitionKind::Retain,
                    reason: self.last_reason.clone(),
                    from_gen: self.generation,
                    to_gen: self.generation,
                    cert_rev: Some(rev),
                    delivered: Some(out),
                };
            }
        }

        let Some(prov) = provider else {
            self.last_transition = TransitionKind::Unknown;
            self.last_reason = "Retained state insufficient without source provider".into();
            return RealTransitionRecord {
                kind: TransitionKind::Unknown,
                reason: self.last_reason.clone(),
                from_gen: self.generation,
                to_gen: self.generation,
                cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                delivered: None,
            };
        };

        let before = prov.stats.clone();
        match self.repair_with_provider(arm, prov, &before) {
            Ok(out) => {
                let rev = self.next_cert_rev;
                self.next_cert_rev += 1;
                let qd = query_digest_f32(&self.current_query);
                self.certificate = Some(DeliveredRealCertificate {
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
                self.last_transition = TransitionKind::Repair;
                self.last_reason = format!(
                    "Repaired real state (struct_acq={}, score_acq={})",
                    out.stats.structural_acquisitions, out.stats.score_acquisitions
                );
                RealTransitionRecord {
                    kind: TransitionKind::Repair,
                    reason: self.last_reason.clone(),
                    from_gen: self.generation,
                    to_gen: self.generation,
                    cert_rev: Some(rev),
                    delivered: Some(out),
                }
            }
            Err(err) => {
                self.last_transition = TransitionKind::Refuse;
                self.last_reason = format!("{:?}", err);
                RealTransitionRecord {
                    kind: TransitionKind::Refuse,
                    reason: self.last_reason.clone(),
                    from_gen: self.generation,
                    to_gen: self.generation,
                    cert_rev: self.certificate.as_ref().map(|c| c.cert_rev),
                    delivered: None,
                }
            }
        }
    }

    fn anchor_is_exact(&self, row: usize) -> bool {
        if let Some(a) = &self.retained_anchors[row] {
            a.cum_edit_l1_hi == 0.0 && a.q0.as_slice() == self.current_query.as_slice()
        } else {
            false
        }
    }

    fn try_certify_zero_acq(&self) -> Option<DeliveredRealOutput> {
        let cert = self.certificate.as_ref()?;
        if cert.auth_digest != self.auth.digest()
            || cert.task.root != self.task.root
            || cert.task.relation_filter != self.task.relation_filter
        {
            return None;
        }
        let n = self.nodes.len();
        let mut intervals = vec![
            RealInterval {
                lower: 0.0,
                upper: 0.0
            };
            n
        ];
        let mut m_nodes = Vec::new();
        let mut p_nodes = Vec::new();
        for i in 0..n {
            if !self.auth.is_authorized(&self.nodes[i]) {
                continue;
            }
            match &self.retained_structural[i] {
                StructuralStatus::Excluded { .. } => {}
                StructuralStatus::Established { .. } => {
                    let a = self.retained_anchors[i].as_ref()?;
                    intervals[i] = a.evaluate_interval(self.directional, &self.current_query).ok()?;
                    m_nodes.push(i);
                    p_nodes.push(i);
                }
                StructuralStatus::Unresolved => {
                    let a = self.retained_anchors[i].as_ref()?;
                    intervals[i] = a.evaluate_interval(self.directional, &self.current_query).ok()?;
                    p_nodes.push(i);
                }
            }
        }
        m_nodes.sort_by(|&a, &b| {
            intervals[b]
                .lower
                .partial_cmp(&intervals[a].lower)
                .unwrap_or(std::cmp::Ordering::Equal)
                .then_with(|| self.nodes[a].id.cmp(&self.nodes[b].id))
        });
        if p_nodes.len() < self.task.k {
            if m_nodes.len() != p_nodes.len() {
                return None;
            }
            for win in m_nodes.windows(2) {
                if !real_interval_strictly_beats(
                    intervals[win[0]],
                    &self.nodes[win[0]].id,
                    intervals[win[1]],
                    &self.nodes[win[1]].id,
                ) {
                    return None;
                }
            }
            if self.task.obligations.exact_scores
                && m_nodes.iter().any(|&w| !self.anchor_is_exact(w))
            {
                return None;
            }
            return Some(self.package_real_output(m_nodes, 0, 0, 1));
        }
        if m_nodes.len() < self.task.k {
            return None;
        }
        let w_slice = m_nodes[..self.task.k].to_vec();
        for win in w_slice.windows(2) {
            if !real_interval_strictly_beats(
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
                && !real_interval_strictly_beats(
                    intervals[k_last],
                    &self.nodes[k_last].id,
                    intervals[j],
                    &self.nodes[j].id,
                )
            {
                return None;
            }
        }
        if self.task.obligations.exact_scores && w_slice.iter().any(|&w| !self.anchor_is_exact(w)) {
            return None;
        }
        Some(self.package_real_output(w_slice, 0, 0, 1))
    }

    fn repair_with_provider(
        &mut self,
        arm: ObservationArm,
        prov: &mut RealSourceProvider<'_>,
        before: &AcquisitionStats,
    ) -> Result<DeliveredRealOutput, ContractError> {
        let n = self.nodes.len();
        if arm == ObservationArm::FreshExact {
            let mut m_nodes = Vec::new();
            for i in 0..n {
                if !self.auth.is_authorized(&self.nodes[i]) {
                    continue;
                }
                let st = prov.acquire_structural_witness(self.task.root, i)?;
                self.retained_structural[i] = st.clone();
                if matches!(st, StructuralStatus::Established { .. }) {
                    self.retained_anchors[i] = Some(prov.acquire_score(i)?);
                    m_nodes.push(i);
                }
            }
            let mut scored: Vec<(usize, f64)> = Vec::with_capacity(m_nodes.len());
            for &i in &m_nodes {
                let s = exact_real_dot_f32(&self.current_query, &prov.vectors[i])?;
                scored.push((i, s));
            }
            scored.sort_by(|a, b| {
                if (a.1 - b.1).abs() > 1e-11 {
                    b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal)
                } else {
                    crate::le01_contract::cmp_exact_real_dots(
                        &self.current_query,
                        &prov.vectors[b.0],
                        &prov.vectors[a.0],
                    )
                    .unwrap_or(std::cmp::Ordering::Equal)
                    .then_with(|| self.nodes[a.0].id.cmp(&self.nodes[b.0].id))
                }
            });
            let take = self.task.k.min(scored.len());
            let winners = scored[..take].iter().map(|(i, _)| *i).collect();
            return Ok(self.package_real_output(
                winners,
                prov.stats.structural_acquisitions - before.structural_acquisitions,
                prov.stats.score_acquisitions - before.score_acquisitions,
                0,
            ));
        }

        if arm == ObservationArm::StructuralFirst {
            for i in 0..n {
                if !self.auth.is_authorized(&self.nodes[i]) {
                    continue;
                }
                if matches!(self.retained_structural[i], StructuralStatus::Unresolved) {
                    self.retained_structural[i] =
                        prov.acquire_structural_witness(self.task.root, i)?;
                }
            }
        }

        // Initial score anchors only when absent for eligible / unresolved nodes
        for i in 0..n {
            if !self.auth.is_authorized(&self.nodes[i]) {
                continue;
            }
            let need = match arm {
                ObservationArm::StructuralFirst => {
                    matches!(self.retained_structural[i], StructuralStatus::Established { .. })
                        && self.retained_anchors[i].is_none()
                }
                ObservationArm::CoupledEye => {
                    !matches!(self.retained_structural[i], StructuralStatus::Excluded { .. })
                        && self.retained_anchors[i].is_none()
                }
                ObservationArm::FreshExact => false,
            };
            if need {
                self.retained_anchors[i] = Some(prov.acquire_score(i)?);
            }
        }

        loop {
            let mut intervals = vec![
                RealInterval {
                    lower: 0.0,
                    upper: 0.0
                };
                n
            ];
            let mut m_nodes = Vec::new();
            let mut p_nodes = Vec::new();
            for i in 0..n {
                if !self.auth.is_authorized(&self.nodes[i]) {
                    continue;
                }
                match &self.retained_structural[i] {
                    StructuralStatus::Excluded { .. } => {}
                    StructuralStatus::Established { .. } => {
                        if self.retained_anchors[i].is_none() {
                            self.retained_anchors[i] = Some(prov.acquire_score(i)?);
                        }
                        intervals[i] = self.retained_anchors[i]
                            .as_ref()
                            .unwrap()
                            .evaluate_interval(self.directional, &self.current_query)?;
                        m_nodes.push(i);
                        p_nodes.push(i);
                    }
                    StructuralStatus::Unresolved => {
                        if arm == ObservationArm::StructuralFirst {
                            self.retained_structural[i] =
                                prov.acquire_structural_witness(self.task.root, i)?;
                            continue;
                        }
                        if self.retained_anchors[i].is_none() {
                            self.retained_anchors[i] = Some(prov.acquire_score(i)?);
                        }
                        intervals[i] = self.retained_anchors[i]
                            .as_ref()
                            .unwrap()
                            .evaluate_interval(self.directional, &self.current_query)?;
                        p_nodes.push(i);
                    }
                }
            }

            m_nodes.sort_by(|&a, &b| {
                intervals[b]
                    .lower
                    .partial_cmp(&intervals[a].lower)
                    .unwrap_or(std::cmp::Ordering::Equal)
                    .then_with(|| self.nodes[a].id.cmp(&self.nodes[b].id))
            });

            if p_nodes.len() < self.task.k {
                if m_nodes.len() < p_nodes.len() {
                    let target = p_nodes
                        .iter()
                        .copied()
                        .find(|&i| matches!(self.retained_structural[i], StructuralStatus::Unresolved))
                        .unwrap();
                    self.retained_structural[target] =
                        prov.acquire_structural_witness(self.task.root, target)?;
                    continue;
                }
                let mut internal_ambig = None;
                for win in m_nodes.windows(2) {
                    if !real_interval_strictly_beats(
                        intervals[win[0]],
                        &self.nodes[win[0]].id,
                        intervals[win[1]],
                        &self.nodes[win[1]].id,
                    ) {
                        internal_ambig = Some((win[0], win[1]));
                        break;
                    }
                }
                if let Some((a, b)) = internal_ambig {
                    let a_ex = self.anchor_is_exact(a);
                    let b_ex = self.anchor_is_exact(b);
                    if !a_ex || !b_ex {
                        let pick = if !a_ex
                            && (b_ex
                                || (intervals[a].upper - intervals[a].lower)
                                    >= (intervals[b].upper - intervals[b].lower))
                        {
                            a
                        } else {
                            b
                        };
                        self.retained_anchors[pick] = Some(prov.acquire_score(pick)?);
                        continue;
                    }
                    // If exact anchors still have outward rounding overlap at identical/near scores, compare exact Shewchuk!
                    let ord = crate::le01_contract::cmp_exact_real_dots(
                        &self.current_query,
                        &prov.vectors[a],
                        &prov.vectors[b],
                    )?;
                    if ord == std::cmp::Ordering::Greater
                        || (ord == std::cmp::Ordering::Equal
                            && self.nodes[a].id < self.nodes[b].id)
                    {
                        // verified pairwise in exact real arithmetic
                    } else {
                        let pa = m_nodes.iter().position(|&x| x == a).unwrap();
                        let pb = m_nodes.iter().position(|&x| x == b).unwrap();
                        m_nodes.swap(pa, pb);
                        continue;
                    }
                }
                if self.task.obligations.exact_scores {
                    if let Some(&need_ex) = m_nodes.iter().find(|&&w| !self.anchor_is_exact(w)) {
                        self.retained_anchors[need_ex] = Some(prov.acquire_score(need_ex)?);
                        continue;
                    }
                }
                let ds = prov.stats.structural_acquisitions - before.structural_acquisitions;
                let dq = prov.stats.score_acquisitions - before.score_acquisitions;
                return Ok(self.package_real_output(m_nodes, ds, dq, if ds == 0 && dq == 0 { 1 } else { 0 }));
            }

            if m_nodes.len() < self.task.k {
                let target = p_nodes
                    .iter()
                    .copied()
                    .filter(|&i| matches!(self.retained_structural[i], StructuralStatus::Unresolved))
                    .max_by(|&a, &b| {
                        intervals[a]
                            .upper
                            .partial_cmp(&intervals[b].upper)
                            .unwrap_or(std::cmp::Ordering::Equal)
                            .then_with(|| self.nodes[b].id.cmp(&self.nodes[a].id))
                    })
                    .unwrap();
                self.retained_structural[target] =
                    prov.acquire_structural_witness(self.task.root, target)?;
                continue;
            }

            let w_slice = m_nodes[..self.task.k].to_vec();
            let k_last = w_slice[self.task.k - 1];
            let mut blockers: Vec<usize> = p_nodes
                .iter()
                .copied()
                .filter(|&j| {
                    !w_slice.contains(&j)
                        && !real_interval_strictly_beats(
                            intervals[k_last],
                            &self.nodes[k_last].id,
                            intervals[j],
                            &self.nodes[j].id,
                        )
                })
                .collect();

            if !blockers.is_empty() {
                blockers.sort_by(|&a, &b| {
                    intervals[b]
                        .upper
                        .partial_cmp(&intervals[a].upper)
                        .unwrap_or(std::cmp::Ordering::Equal)
                        .then_with(|| self.nodes[a].id.cmp(&self.nodes[b].id))
                });
                let top_b = blockers[0];
                let k_ex = self.anchor_is_exact(k_last);
                let b_ex = self.anchor_is_exact(top_b);
                let b_unres = matches!(self.retained_structural[top_b], StructuralStatus::Unresolved);
                if b_unres && b_ex {
                    self.retained_structural[top_b] =
                        prov.acquire_structural_witness(self.task.root, top_b)?;
                    continue;
                }
                if !k_ex
                    && (intervals[k_last].upper - intervals[k_last].lower)
                        >= (intervals[top_b].upper - intervals[top_b].lower)
                {
                    self.retained_anchors[k_last] = Some(prov.acquire_score(k_last)?);
                    continue;
                }
                if !b_ex {
                    self.retained_anchors[top_b] = Some(prov.acquire_score(top_b)?);
                    continue;
                }
                if b_unres {
                    self.retained_structural[top_b] =
                        prov.acquire_structural_witness(self.task.root, top_b)?;
                    continue;
                }
                // Both in M and both exact at current query: compare exact Shewchuk!
                let ord = crate::le01_contract::cmp_exact_real_dots(
                    &self.current_query,
                    &prov.vectors[top_b],
                    &prov.vectors[k_last],
                )?;
                if ord == std::cmp::Ordering::Greater
                    || (ord == std::cmp::Ordering::Equal && self.nodes[top_b].id < self.nodes[k_last].id)
                {
                    // top_b beat k_last within 2-ULP outward tie; verify remaining M/P cleanly
                    let mut exact_m = m_nodes.clone();
                    for &mx in &exact_m {
                        if !self.anchor_is_exact(mx) {
                            self.retained_anchors[mx] = Some(prov.acquire_score(mx)?);
                        }
                    }
                    exact_m.sort_by(|&a, &b| {
                        crate::le01_contract::cmp_exact_real_dots(
                            &self.current_query,
                            &prov.vectors[b],
                            &prov.vectors[a],
                        )
                        .unwrap_or(std::cmp::Ordering::Equal)
                        .then_with(|| self.nodes[a].id.cmp(&self.nodes[b].id))
                    });
                    let w_ex = exact_m[..self.task.k].to_vec();
                    let new_k_last = w_ex[self.task.k - 1];
                    if let Some(&target) = p_nodes.iter().find(|&&j| {
                        !w_ex.contains(&j)
                            && matches!(self.retained_structural[j], StructuralStatus::Unresolved)
                            && !real_interval_strictly_beats(
                                intervals[new_k_last],
                                &self.nodes[new_k_last].id,
                                intervals[j],
                                &self.nodes[j].id,
                            )
                    }) {
                        self.retained_structural[target] =
                            prov.acquire_structural_witness(self.task.root, target)?;
                        continue;
                    }
                    let ds = prov.stats.structural_acquisitions - before.structural_acquisitions;
                    let dq = prov.stats.score_acquisitions - before.score_acquisitions;
                    return Ok(self.package_real_output(w_ex, ds, dq, if ds == 0 && dq == 0 { 1 } else { 0 }));
                }
                // k_last genuinely beats top_b; acquire exact anchors on remaining blockers if needed
                let mut resolved_extra = false;
                for &b in &blockers[1..] {
                    if !self.anchor_is_exact(b) {
                        self.retained_anchors[b] = Some(prov.acquire_score(b)?);
                        resolved_extra = true;
                        break;
                    } else if matches!(self.retained_structural[b], StructuralStatus::Unresolved) {
                        self.retained_structural[b] =
                            prov.acquire_structural_witness(self.task.root, b)?;
                        resolved_extra = true;
                        break;
                    }
                }
                if resolved_extra {
                    continue;
                }
                // Fall through if only ULP-exact ties remain in blockers (handled by exact Shewchuk below)
                let mut exact_m = m_nodes.clone();
                exact_m.sort_by(|&a, &b| {
                    crate::le01_contract::cmp_exact_real_dots(
                        &self.current_query,
                        &prov.vectors[b],
                        &prov.vectors[a],
                    )
                    .unwrap_or(std::cmp::Ordering::Equal)
                    .then_with(|| self.nodes[a].id.cmp(&self.nodes[b].id))
                });
                let w_ex = exact_m[..self.task.k].to_vec();
                if self.task.obligations.exact_scores {
                    if let Some(&w) = w_ex.iter().find(|&&x| !self.anchor_is_exact(x)) {
                        self.retained_anchors[w] = Some(prov.acquire_score(w)?);
                        continue;
                    }
                }
                let ds = prov.stats.structural_acquisitions - before.structural_acquisitions;
                let dq = prov.stats.score_acquisitions - before.score_acquisitions;
                return Ok(self.package_real_output(w_ex, ds, dq, if ds == 0 && dq == 0 { 1 } else { 0 }));
            }

            // Verify internal ordering inside w_slice
            let mut resolved_exact_w = w_slice.clone();
            let mut need_refresh = None;
            for &w in &resolved_exact_w {
                if !self.anchor_is_exact(w) {
                    need_refresh = Some(w);
                    break;
                }
            }
            if let Some(w) = need_refresh {
                // Only refresh if pairwise intervals actually overlap
                let has_internal_overlap = resolved_exact_w.windows(2).any(|win| {
                    !real_interval_strictly_beats(
                        intervals[win[0]],
                        &self.nodes[win[0]].id,
                        intervals[win[1]],
                        &self.nodes[win[1]].id,
                    )
                });
                if has_internal_overlap {
                    self.retained_anchors[w] = Some(prov.acquire_score(w)?);
                    continue;
                }
            }
            if self.task.obligations.exact_scores {
                if let Some(&w) = resolved_exact_w.iter().find(|&&x| !self.anchor_is_exact(x)) {
                    self.retained_anchors[w] = Some(prov.acquire_score(w)?);
                    continue;
                }
            }
            // If all winners exact and outward ULPs overlapped slightly, sort canonically via exact Shewchuk!
            if resolved_exact_w.windows(2).any(|win| {
                !real_interval_strictly_beats(
                    intervals[win[0]],
                    &self.nodes[win[0]].id,
                    intervals[win[1]],
                    &self.nodes[win[1]].id,
                )
            }) {
                resolved_exact_w.sort_by(|&a, &b| {
                    crate::le01_contract::cmp_exact_real_dots(
                        &self.current_query,
                        &prov.vectors[b],
                        &prov.vectors[a],
                    )
                    .unwrap_or(std::cmp::Ordering::Equal)
                    .then_with(|| self.nodes[a].id.cmp(&self.nodes[b].id))
                });
            }
            let ds = prov.stats.structural_acquisitions - before.structural_acquisitions;
            let dq = prov.stats.score_acquisitions - before.score_acquisitions;
            return Ok(self.package_real_output(
                resolved_exact_w,
                ds,
                dq,
                if ds == 0 && dq == 0 { 1 } else { 0 },
            ));
        }
    }

    fn package_real_output(
        &self,
        winners: Vec<usize>,
        ds: usize,
        dq: usize,
        zero_new: usize,
    ) -> DeliveredRealOutput {
        let ordered_ids = winners.iter().map(|&i| self.nodes[i].id.clone()).collect();
        let exact_scores = if self.task.obligations.exact_scores {
            Some(
                winners
                    .iter()
                    .map(|&w| {
                        let a = self.retained_anchors[w].as_ref().unwrap();
                        (self.nodes[w].id.clone(), 0.5 * (a.s0_lo + a.s0_hi))
                    })
                    .collect(),
            )
        } else {
            None
        };
        let witnesses = if self.task.obligations.structural_witnesses {
            Some(
                winners
                    .iter()
                    .map(|&w| match &self.retained_structural[w] {
                        StructuralStatus::Established { path } => {
                            (self.nodes[w].id.clone(), path.clone())
                        }
                        _ => (self.nodes[w].id.clone(), Vec::new()),
                    })
                    .collect(),
            )
        } else {
            None
        };
        let mut resolved = 0usize;
        let mut unresolved = 0usize;
        for (i, n) in self.nodes.iter().enumerate() {
            if !self.auth.is_authorized(n) {
                continue;
            }
            match self.retained_structural[i] {
                StructuralStatus::Established { .. } | StructuralStatus::Excluded { .. } => {
                    resolved += 1;
                }
                StructuralStatus::Unresolved => unresolved += 1,
            }
        }
        DeliveredRealOutput {
            ordered_ids,
            exact_scores,
            witnesses,
            underfilled: winners.len() < self.task.k,
            resolved_structural_count: resolved,
            unresolved_structural_count: unresolved,
            stats: AcquisitionStats {
                structural_acquisitions: ds,
                score_acquisitions: dq,
                exact_completions_without_new_acq: zero_new,
            },
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Le05StepTrace {
    pub step: usize,
    pub classification: String,
    pub transition: TransitionKind,
    pub transition_reason: String,
    pub oracle_underfilled: bool,
    pub oracle_top_ids: Vec<String>,
    pub delivered_top_ids: Option<Vec<String>>,
    pub fresh_struct_acq: usize,
    pub fresh_score_acq: usize,
    pub sf_struct_acq: usize,
    pub sf_score_acq: usize,
    pub coupled_struct_acq: usize,
    pub coupled_score_acq: usize,
    pub coupled_unresolved_remaining: usize,
    pub parity_ok: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Le05Summary {
    pub cohort_generation_id: String,
    pub cohort_space_id: String,
    pub rows: usize,
    pub dim: usize,
    pub edges_count: usize,
    pub w1_queries_count: usize,
    pub load_and_verify_ns: u128,
    pub serialized_state_bytes: usize,
    pub steps_executed: usize,
    pub parity_mismatches: usize,
    pub retain_count: usize,
    pub repair_count: usize,
    pub unknown_count: usize,
    pub refuse_count: usize,
    pub reload_succeeded: bool,
    pub invalid_receipt_refused_atomically: bool,
    pub underfilled_root_verified: bool,
    pub total_fresh_struct_acq: usize,
    pub total_fresh_score_acq: usize,
    pub total_sf_struct_acq: usize,
    pub total_sf_score_acq: usize,
    pub total_coupled_struct_acq: usize,
    pub total_coupled_score_acq: usize,
    pub logical_exact_vector_bytes_per_row: usize,
    pub coupled_logical_vector_bytes_total: usize,
    pub fresh_logical_vector_bytes_total: usize,
    pub traces: Vec<Le05StepTrace>,
}

pub fn run_le05_suite() -> Result<Le05Summary, ContractError> {
    let cohort = load_wild_body_cohort(Path::new(WILD_BODY_BUNDLE_DIR))?;
    let root_main = cohort
        .rel_task_roots
        .first()
        .map(|x| x.1)
        .unwrap_or(0);

    // Find an underfilled root (reachable count between 1 and 3) on real graph
    let mut underfill_root = root_main;
    for r in 0..cohort.rows {
        let reach = crate::le01_contract::exact_bfs_reachable(
            cohort.rows,
            &cohort.edges,
            r,
            None,
            &cohort.auth,
            &cohort.nodes,
        )?;
        let cnt = reach.iter().filter(|&&b| b).count();
        if (2..=4).contains(&cnt) {
            underfill_root = r;
            break;
        }
    }

    let mut edges = cohort.edges.clone();
    let mut vecs = cohort.vectors.clone();
    let mut query = cohort.w1_queries[0].clone();
    let q_init = query.clone();
    let mut task = TaskContract {
        root: root_main,
        k: 5,
        arithmetic: ArithmeticMode::FiniteReal,
        obligations: OutputObligations {
            membership_and_order: true,
            exact_scores: false,
            structural_witnesses: false,
        },
        relation_filter: None,
    };

    let mut state_cp = LivingEyeRealState::new(
        cohort.nodes.clone(),
        cohort.auth.clone(),
        task.clone(),
        true,
        query.clone(),
    );
    let mut state_sf = LivingEyeRealState::new(
        cohort.nodes.clone(),
        cohort.auth.clone(),
        task.clone(),
        true,
        query.clone(),
    );
    let mut state_fr = LivingEyeRealState::new(
        cohort.nodes.clone(),
        cohort.auth.clone(),
        task.clone(),
        true,
        query.clone(),
    );

    let mut summary = Le05Summary {
        cohort_generation_id: cohort.generation_id.clone(),
        cohort_space_id: cohort.space_id.clone(),
        rows: cohort.rows,
        dim: cohort.dim,
        edges_count: cohort.edges.len(),
        w1_queries_count: cohort.w1_queries.len(),
        load_and_verify_ns: cohort.load_and_verify_ns,
        serialized_state_bytes: 0,
        steps_executed: 0,
        parity_mismatches: 0,
        retain_count: 0,
        repair_count: 0,
        unknown_count: 0,
        refuse_count: 0,
        reload_succeeded: false,
        invalid_receipt_refused_atomically: false,
        underfilled_root_verified: false,
        total_fresh_struct_acq: 0,
        total_fresh_score_acq: 0,
        total_sf_struct_acq: 0,
        total_sf_score_acq: 0,
        total_coupled_struct_acq: 0,
        total_coupled_score_acq: 0,
        logical_exact_vector_bytes_per_row: cohort.dim * 4,
        coupled_logical_vector_bytes_total: 0,
        fresh_logical_vector_bytes_total: 0,
        traces: Vec::new(),
    };

    let run_step = |step: usize,
                        classification: &str,
                        state_cp: &mut LivingEyeRealState,
                        state_sf: &mut LivingEyeRealState,
                        state_fr: &mut LivingEyeRealState,
                        edges: &[GraphEdge],
                        vecs: &[Vec<f32>],
                        query: &[f32],
                        task: &TaskContract,
                        s: &mut Le05Summary|
     -> Result<(), ContractError> {
        let vec_refs: Vec<&[f32]> = vecs.iter().map(|v| v.as_slice()).collect();
        let oracle = exact_real_oracle(
            &cohort.nodes,
            edges,
            &vec_refs,
            query,
            task,
            &cohort.auth,
        )?;

        let mut p_cp = RealSourceProvider {
            nodes: &cohort.nodes,
            edges,
            vectors: vecs,
            query,
            auth: &cohort.auth,
            relation_filter: task.relation_filter.as_deref(),
            gen: state_cp.generation,
            stats: AcquisitionStats::default(),
        };
        let t_cp = state_cp.observe(ObservationArm::CoupledEye, Some(&mut p_cp));

        let mut p_sf = RealSourceProvider {
            nodes: &cohort.nodes,
            edges,
            vectors: vecs,
            query,
            auth: &cohort.auth,
            relation_filter: task.relation_filter.as_deref(),
            gen: state_sf.generation,
            stats: AcquisitionStats::default(),
        };
        let t_sf = state_sf.observe(ObservationArm::StructuralFirst, Some(&mut p_sf));

        let mut p_fr = RealSourceProvider {
            nodes: &cohort.nodes,
            edges,
            vectors: vecs,
            query,
            auth: &cohort.auth,
            relation_filter: task.relation_filter.as_deref(),
            gen: state_fr.generation,
            stats: AcquisitionStats::default(),
        };
        let t_fr = state_fr.observe(ObservationArm::FreshExact, Some(&mut p_fr));

        let d_cp = t_cp.delivered.as_ref().unwrap();
        let d_sf = t_sf.delivered.as_ref().unwrap();
        let d_fr = t_fr.delivered.as_ref().unwrap();

        let parity_ok = d_cp.ordered_ids == oracle.ordered_ids
            && d_cp.underfilled == oracle.underfilled
            && d_sf.ordered_ids == oracle.ordered_ids
            && d_fr.ordered_ids == oracle.ordered_ids;
        if !parity_ok {
            s.parity_mismatches += 1;
        }
        s.steps_executed += 1;
        match t_cp.kind {
            TransitionKind::Retain => s.retain_count += 1,
            TransitionKind::Repair => s.repair_count += 1,
            TransitionKind::Unknown => s.unknown_count += 1,
            TransitionKind::Refuse => s.refuse_count += 1,
        }
        s.total_fresh_struct_acq += d_fr.stats.structural_acquisitions;
        s.total_fresh_score_acq += d_fr.stats.score_acquisitions;
        s.total_sf_struct_acq += d_sf.stats.structural_acquisitions;
        s.total_sf_score_acq += d_sf.stats.score_acquisitions;
        s.total_coupled_struct_acq += d_cp.stats.structural_acquisitions;
        s.total_coupled_score_acq += d_cp.stats.score_acquisitions;

        s.traces.push(Le05StepTrace {
            step,
            classification: classification.into(),
            transition: t_cp.kind,
            transition_reason: t_cp.reason,
            oracle_underfilled: oracle.underfilled,
            oracle_top_ids: oracle.ordered_ids,
            delivered_top_ids: Some(d_cp.ordered_ids.clone()),
            fresh_struct_acq: d_fr.stats.structural_acquisitions,
            fresh_score_acq: d_fr.stats.score_acquisitions,
            sf_struct_acq: d_sf.stats.structural_acquisitions,
            sf_score_acq: d_sf.stats.score_acquisitions,
            coupled_struct_acq: d_cp.stats.structural_acquisitions,
            coupled_score_acq: d_cp.stats.score_acquisitions,
            coupled_unresolved_remaining: d_cp.unresolved_structural_count,
            parity_ok,
        });
        Ok(())
    };

    // Step 0: Untouched real snapshot W1-REL-01 + W1 query 0
    run_step(
        0,
        "historical_w1_rel01_baseline",
        &mut state_cp,
        &mut state_sf,
        &mut state_fr,
        &edges,
        &vecs,
        &query,
        &task,
        &mut summary,
    )?;

    // Step 1: Tiny query displacement (controlled perturbation)
    for j in 0..8 {
        query[j] += 1e-4;
    }
    let r1 = ChangeReceipt {
        from_gen: state_cp.generation,
        to_gen: state_cp.generation + 1,
        universe_hash: cohort.auth.universe_hash.clone(),
        authority_hash: cohort.auth.digest(),
        op: ReceiptOp::QueryChange,
    };
    state_cp.apply_receipt_atomic(&r1, &query).unwrap();
    state_sf.apply_receipt_atomic(&r1, &query).unwrap();
    state_fr.apply_receipt_atomic(&r1, &query).unwrap();
    run_step(
        1,
        "controlled_small_query_displacement",
        &mut state_cp,
        &mut state_sf,
        &mut state_fr,
        &edges,
        &vecs,
        &query,
        &task,
        &mut summary,
    )?;

    // Serialize & Reload Coupled Eye mid-trace!
    let ser_bytes = state_cp.to_json_bytes()?;
    summary.serialized_state_bytes = ser_bytes.len();
    let mut state_cp = LivingEyeRealState::from_json_bytes(&ser_bytes)?;
    summary.reload_succeeded = state_cp.generation == 1;

    // Test negative skipped generation receipt atomic refusal
    {
        let before_bad = state_cp.to_json_bytes()?;
        let bad = ChangeReceipt {
            from_gen: 1,
            to_gen: 3,
            universe_hash: cohort.auth.universe_hash.clone(),
            authority_hash: cohort.auth.digest(),
            op: ReceiptOp::QueryChange,
        };
        let res = state_cp.apply_receipt_atomic(&bad, &query);
        let after = state_cp.to_json_bytes()?;
        summary.invalid_receipt_refused_atomically = res.is_err() && after == before_bad;
        if summary.invalid_receipt_refused_atomically {
            summary.refuse_count += 1;
        }
    }

    // Step 2: Return to exact W1 query 0
    query = q_init;
    let r2 = ChangeReceipt {
        from_gen: state_cp.generation,
        to_gen: state_cp.generation + 1,
        universe_hash: cohort.auth.universe_hash.clone(),
        authority_hash: cohort.auth.digest(),
        op: ReceiptOp::QueryChange,
    };
    state_cp.apply_receipt_atomic(&r2, &query).unwrap();
    state_sf.apply_receipt_atomic(&r2, &query).unwrap();
    state_fr.apply_receipt_atomic(&r2, &query).unwrap();
    run_step(
        2,
        "controlled_returning_w1_query",
        &mut state_cp,
        &mut state_sf,
        &mut state_fr,
        &edges,
        &vecs,
        &query,
        &task,
        &mut summary,
    )?;

    // Step 3: Controlled snapshot-copy vector edit on 2 reachable nodes + 1 unreachable node
    let mut edit_vec_delta = vec![0.0f32; cohort.dim];
    edit_vec_delta[0] = 0.05;
    let mut mod_rows = Vec::new();
    let reach_now = crate::le01_contract::exact_bfs_reachable(
        cohort.rows,
        &edges,
        task.root,
        None,
        &cohort.auth,
        &cohort.nodes,
    )?;
    if let Some(unreach) = reach_now.iter().position(|&b| !b) {
        for j in 0..cohort.dim {
            vecs[unreach][j] += edit_vec_delta[j];
        }
        mod_rows.push((unreach, edit_vec_delta.clone()));
    }
    let mut boost_delta = vec![0.0f32; cohort.dim];
    for j in 0..16 {
        boost_delta[j] = 0.02 * query[j];
    }
    if let Some(r_pos) = reach_now.iter().rposition(|&b| b && reach_now[task.root]) {
        for j in 0..cohort.dim {
            vecs[r_pos][j] += boost_delta[j];
        }
        mod_rows.push((r_pos, boost_delta));
    }
    let r3 = ChangeReceipt {
        from_gen: state_cp.generation,
        to_gen: state_cp.generation + 1,
        universe_hash: cohort.auth.universe_hash.clone(),
        authority_hash: cohort.auth.digest(),
        op: ReceiptOp::VectorEditsReal { edits: mod_rows },
    };
    state_cp.apply_receipt_atomic(&r3, &query).unwrap();
    state_sf.apply_receipt_atomic(&r3, &query).unwrap();
    state_fr.apply_receipt_atomic(&r3, &query).unwrap();
    run_step(
        3,
        "controlled_snapshot_copy_vector_edits",
        &mut state_cp,
        &mut state_sf,
        &mut state_fr,
        &edges,
        &vecs,
        &query,
        &task,
        &mut summary,
    )?;

    // Step 4: Real graph edge deletion + insertion + task contract escalation (exact_scores + witnesses)
    if let Some(pos) = edges.iter().position(|e| e.from == task.root) {
        let removed = edges.remove(pos);
        let r4 = ChangeReceipt {
            from_gen: state_cp.generation,
            to_gen: state_cp.generation + 1,
            universe_hash: cohort.auth.universe_hash.clone(),
            authority_hash: cohort.auth.digest(),
            op: ReceiptOp::GraphEdgesDelete {
                edges: vec![removed],
                complete: true,
            },
        };
        state_cp.apply_receipt_atomic(&r4, &query).unwrap();
        state_sf.apply_receipt_atomic(&r4, &query).unwrap();
        state_fr.apply_receipt_atomic(&r4, &query).unwrap();
        run_step(
            4,
            "controlled_graph_edge_deletion",
            &mut state_cp,
            &mut state_sf,
            &mut state_fr,
            &edges,
            &vecs,
            &query,
            &task,
            &mut summary,
        )?;
    }

    // Step 5: Change root to underfilled real cohort root + request exact_scores & structural_witnesses!
    task.root = underfill_root;
    task.k = 6;
    task.obligations.exact_scores = true;
    task.obligations.structural_witnesses = true;
    let r5 = ChangeReceipt {
        from_gen: state_cp.generation,
        to_gen: state_cp.generation + 1,
        universe_hash: cohort.auth.universe_hash.clone(),
        authority_hash: cohort.auth.digest(),
        op: ReceiptOp::TaskChange {
            new_task: task.clone(),
        },
    };
    state_cp.apply_receipt_atomic(&r5, &query).unwrap();
    state_sf.apply_receipt_atomic(&r5, &query).unwrap();
    state_fr.apply_receipt_atomic(&r5, &query).unwrap();
    run_step(
        5,
        "historical_underfilled_real_root_and_witness_obligation",
        &mut state_cp,
        &mut state_sf,
        &mut state_fr,
        &edges,
        &vecs,
        &query,
        &task,
        &mut summary,
    )?;
    summary.underfilled_root_verified = summary
        .traces
        .last()
        .map(|t| t.oracle_underfilled && t.parity_ok)
        .unwrap_or(false);

    summary.coupled_logical_vector_bytes_total =
        summary.total_coupled_score_acq * summary.logical_exact_vector_bytes_per_row;
    summary.fresh_logical_vector_bytes_total =
        summary.total_fresh_score_acq * summary.logical_exact_vector_bytes_per_row;

    Ok(summary)
}
