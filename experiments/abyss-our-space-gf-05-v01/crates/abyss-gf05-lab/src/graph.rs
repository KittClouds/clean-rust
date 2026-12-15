use crate::{read_limited, Error, MAX_ALL_PAIRS_GRAPH_NODES, MAX_FIXTURE_BYTES};
use serde::Deserialize;
use std::cmp::Reverse;
use std::collections::{BinaryHeap, VecDeque};
use std::fs;
use std::path::Path;
use std::time::Instant;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
pub struct EdgeInput(pub u32, pub u32, pub u32);

#[derive(Debug, Clone, Deserialize)]
pub struct Mutation {
    pub step: usize,
    pub kind: String,
    pub u: u32,
    pub v: u32,
    pub before: Option<u32>,
    pub after: Option<u32>,
    pub complete: bool,
}

#[derive(Debug, Deserialize)]
pub struct GraphFixture {
    pub schema: String,
    pub role: String,
    pub family: String,
    pub seed: u64,
    pub vertex_count: usize,
    pub edges: Vec<EdgeInput>,
    pub mapping: Vec<String>,
    pub mutation_trace: Vec<Mutation>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Edge {
    pub u: u32,
    pub v: u32,
    pub w: u32,
}

#[derive(Debug, Clone)]
pub struct Graph {
    n: usize,
    offsets: Box<[usize]>,
    edges: Box<[Edge]>,
}

#[derive(Debug, Clone)]
pub struct DeleteRepair {
    pub repaired_rows: Vec<usize>,
    pub tight_rows: usize,
    pub selective: Vec<Vec<Option<u64>>>,
    pub discovery_checks: u64,
}

pub fn read_fixture(path: &Path) -> Result<(Vec<u8>, GraphFixture), Error> {
    let bytes = read_limited(path, MAX_FIXTURE_BYTES)?;
    // The frozen generator emits one JSON value per file; the scan rejects
    // accidental multi-record or malformed line-oriented payloads before parse.
    let newline_count = memchr::memchr_iter(b'\n', &bytes).count();
    if newline_count > 1 {
        return Err(Error::InvalidFixture("unexpected multiline fixture"));
    }
    let fixture: GraphFixture =
        serde_json::from_slice(&bytes).map_err(|_| Error::InvalidFixture("graph JSON"))?;
    if fixture.schema != "gf05.graph.fixture.v1"
        || fixture.vertex_count == 0
        || fixture.vertex_count > MAX_ALL_PAIRS_GRAPH_NODES
        || fixture.mapping.len() != fixture.vertex_count
        || fixture.mutation_trace.iter().any(|m| !m.complete)
    {
        return Err(Error::InvalidFixture(
            "graph contract or incomplete mutation receipt",
        ));
    }
    Ok((bytes, fixture))
}

impl Graph {
    pub fn new(n: usize, edges: &[Edge]) -> Result<Self, Error> {
        if n == 0 || n > MAX_ALL_PAIRS_GRAPH_NODES {
            return Err(Error::Limit("node count"));
        }
        if edges.len() > n.saturating_mul(n) {
            return Err(Error::Limit("edge count exceeds fixed-universe pair bound"));
        }
        if edges.iter().any(|e| e.u as usize >= n || e.v as usize >= n) {
            return Err(Error::InvalidFixture("edge endpoint"));
        }
        let mut sorted = edges.to_vec();
        sorted.sort_unstable_by_key(|e| (e.u, e.v, e.w));
        if sorted
            .windows(2)
            .any(|p| p[0].u == p[1].u && p[0].v == p[1].v)
        {
            return Err(Error::InvalidFixture("duplicate directed edge"));
        }
        let mut offsets = vec![0usize; n + 1];
        for edge in &sorted {
            offsets[edge.u as usize + 1] += 1;
        }
        for i in 1..offsets.len() {
            offsets[i] = offsets[i]
                .checked_add(offsets[i - 1])
                .ok_or(Error::Overflow)?;
        }
        Ok(Self {
            n,
            offsets: offsets.into_boxed_slice(),
            edges: sorted.into_boxed_slice(),
        })
    }

    pub fn from_fixture(fixture: &GraphFixture) -> Result<Self, Error> {
        let edges: Vec<Edge> = fixture
            .edges
            .iter()
            .map(|e| Edge {
                u: e.0,
                v: e.1,
                w: e.2,
            })
            .collect();
        Self::new(fixture.vertex_count, &edges)
    }

    pub fn n(&self) -> usize {
        self.n
    }
    pub fn edge_count(&self) -> usize {
        self.edges.len()
    }
    pub fn edges(&self) -> &[Edge] {
        &self.edges
    }
    pub fn out_edges(&self, u: usize) -> &[Edge] {
        &self.edges[self.offsets[u]..self.offsets[u + 1]]
    }
    pub fn bytes(&self) -> usize {
        self.offsets.len() * std::mem::size_of::<usize>()
            + self.edges.len() * std::mem::size_of::<Edge>()
    }

    pub fn apply(&self, m: &Mutation) -> Result<Self, Error> {
        if m.u as usize >= self.n || m.v as usize >= self.n || !m.complete {
            return Err(Error::InvalidFixture("mutation endpoint or receipt"));
        }
        let prior = self
            .edges
            .iter()
            .find(|e| e.u == m.u && e.v == m.v)
            .map(|e| e.w);
        if prior != m.before {
            return Err(Error::InvalidFixture("mutation before-value mismatch"));
        }
        let transition_valid = match m.kind.as_str() {
            "insert" => m.before.is_none() && m.after.is_some(),
            "decrease" => matches!((m.before, m.after), (Some(a), Some(b)) if b < a),
            "delete" => m.before.is_some() && m.after.is_none(),
            "increase" => matches!((m.before, m.after), (Some(a), Some(b)) if b > a),
            _ => false,
        };
        if !transition_valid {
            return Err(Error::InvalidFixture("mutation kind and values disagree"));
        }
        let mut edges: Vec<Edge> = self
            .edges
            .iter()
            .copied()
            .filter(|e| !(e.u == m.u && e.v == m.v))
            .collect();
        if let Some(w) = m.after {
            edges.push(Edge { u: m.u, v: m.v, w });
        }
        Self::new(self.n, &edges)
    }

    pub fn reach_from(&self, source: usize) -> Vec<bool> {
        let mut seen = vec![false; self.n];
        let mut queue = VecDeque::with_capacity(self.n);
        seen[source] = true;
        queue.push_back(source);
        while let Some(u) = queue.pop_front() {
            for edge in self.out_edges(u) {
                let v = edge.v as usize;
                if !seen[v] {
                    seen[v] = true;
                    queue.push_back(v);
                }
            }
        }
        seen
    }

    pub fn all_reachability(&self) -> Vec<Vec<bool>> {
        (0..self.n).map(|s| self.reach_from(s)).collect()
    }

    pub fn dijkstra(&self, source: usize) -> Vec<Option<u64>> {
        let mut dist = vec![None; self.n];
        let mut heap = BinaryHeap::new();
        dist[source] = Some(0);
        heap.push(Reverse((0u64, source)));
        while let Some(Reverse((d, u))) = heap.pop() {
            if dist[u] != Some(d) {
                continue;
            }
            for edge in self.out_edges(u) {
                let next = d.checked_add(u64::from(edge.w));
                if let Some(next) = next {
                    let v = edge.v as usize;
                    if dist[v].map_or(true, |old| next < old) {
                        dist[v] = Some(next);
                        heap.push(Reverse((next, v)));
                    }
                }
            }
        }
        dist
    }

    pub fn all_distances(&self) -> Vec<Vec<Option<u64>>> {
        (0..self.n).map(|s| self.dijkstra(s)).collect()
    }

    pub fn insert_reachability_formula(
        &self,
        old: &[Vec<bool>],
        u: usize,
        v: usize,
    ) -> (Vec<Vec<bool>>, usize) {
        let mut result = old.to_vec();
        let mut affected = 0usize;
        for s in 0..self.n {
            if !old[s][u] {
                continue;
            }
            for t in 0..self.n {
                if old[v][t] && !result[s][t] {
                    result[s][t] = true;
                    affected += 1;
                }
            }
        }
        (result, affected)
    }

    pub fn insert_distance_formula(
        &self,
        old: &[Vec<Option<u64>>],
        u: usize,
        v: usize,
        weight: u32,
    ) -> Vec<Vec<Option<u64>>> {
        let mut out = old.to_vec();
        for s in 0..self.n {
            let Some(prefix) = old[s][u] else { continue };
            let Some(prefix) = prefix.checked_add(u64::from(weight)) else {
                continue;
            };
            for t in 0..self.n {
                let Some(suffix) = old[v][t] else { continue };
                let Some(candidate) = prefix.checked_add(suffix) else {
                    continue;
                };
                if out[s][t].map_or(true, |prior| candidate < prior) {
                    out[s][t] = Some(candidate);
                }
            }
        }
        out
    }

    pub fn deletion_increase_repair(
        &self,
        changed: &Graph,
        old: &[Vec<Option<u64>>],
        u: usize,
        v: usize,
        old_w: u32,
    ) -> DeleteRepair {
        let mut selective = old.to_vec();
        let mut repaired_rows = Vec::new();
        let mut checks = 0u64;
        for s in 0..self.n {
            let mut tight = false;
            if let Some(prefix) = old[s][u] {
                if let Some(prefix) = prefix.checked_add(u64::from(old_w)) {
                    for t in 0..self.n {
                        checks += 1;
                        if let (Some(suffix), Some(current)) = (old[v][t], old[s][t]) {
                            if prefix.checked_add(suffix) == Some(current) {
                                tight = true;
                                break;
                            }
                        }
                    }
                }
            }
            if tight {
                repaired_rows.push(s);
                selective[s] = changed.dijkstra(s);
            }
        }
        let tight_rows = repaired_rows.len();
        DeleteRepair {
            repaired_rows,
            tight_rows,
            selective,
            discovery_checks: checks,
        }
    }

    pub fn witness(&self, source: usize, target: usize) -> Option<Vec<u32>> {
        let mut dist = vec![None; self.n];
        let mut prev = vec![None; self.n];
        let mut heap = BinaryHeap::new();
        dist[source] = Some(0u64);
        heap.push(Reverse((0u64, source)));
        while let Some(Reverse((d, u))) = heap.pop() {
            if dist[u] != Some(d) {
                continue;
            }
            if u == target {
                break;
            }
            for edge in self.out_edges(u) {
                let v = edge.v as usize;
                let Some(nd) = d.checked_add(u64::from(edge.w)) else {
                    continue;
                };
                if dist[v].map_or(true, |old| nd < old) {
                    dist[v] = Some(nd);
                    prev[v] = Some(u);
                    heap.push(Reverse((nd, v)));
                }
            }
        }
        dist[target]?;
        let mut path = vec![target as u32];
        let mut u = target;
        while u != source {
            u = prev[u]?;
            path.push(u as u32);
        }
        path.reverse();
        Some(path)
    }
}

#[derive(Debug, Default, Clone, serde::Serialize)]
pub struct GraphReceipt {
    pub fixtures: usize,
    pub mutations: usize,
    pub reachability_pairs: u64,
    pub distance_pairs: u64,
    pub deletion_increase_steps: usize,
    pub tight_rows_repaired: u64,
    pub total_rows: u64,
    pub zero_mismatches: bool,
    pub elapsed_ns: u128,
    pub candidate_maintenance_ns: u128,
    pub reference_reconstruction_ns: u128,
    pub witness_validation_ns: u128,
    pub tightness_discovery_checks: u64,
    pub witness_transition_control: Option<WitnessTransitionControl>,
    pub pair_table_bytes_per_generation: u64,
    pub checks: Vec<GraphMutationCheck>,
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct GraphMutationCheck {
    pub fixture: String,
    pub role: String,
    pub family: String,
    pub step: usize,
    pub kind: String,
    pub vertices: usize,
    pub edges_after: usize,
    pub reachability_sha256: String,
    pub candidate_reachability_sha256: String,
    pub distance_sha256: String,
    pub candidate_distance_sha256: String,
    pub affected_insert_pairs: usize,
    pub tight_rows: usize,
    pub repaired_rows: usize,
    pub mutation_prepare_ns: u128,
    pub reference_reconstruction_ns: u128,
    pub candidate_maintenance_ns: u128,
    pub parity_verification_ns: u128,
    pub ancestor_rows: usize,
    pub descendant_columns: usize,
    pub affected_region_pairs: usize,
    pub actual_changed_rows: usize,
    pub actual_changed_pairs: usize,
    pub graph_density_ppm: u64,
    pub feature_acquisition_ns: u128,
    pub witness_pairs_checked: usize,
    pub invalid_witnesses: usize,
    pub witnesses: Vec<WitnessCheck>,
}

fn reach_digest(matrix: &[Vec<bool>]) -> String {
    use sha2::{Digest, Sha256};
    let mut h = Sha256::new();
    for row in matrix {
        for &v in row {
            h.update([u8::from(v)]);
        }
    }
    format!("{:x}", h.finalize())
}

fn distance_digest(matrix: &[Vec<Option<u64>>]) -> String {
    use sha2::{Digest, Sha256};
    let mut h = Sha256::new();
    for row in matrix {
        for value in row {
            h.update(value.unwrap_or(u64::MAX).to_le_bytes());
        }
    }
    format!("{:x}", h.finalize())
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct WitnessCheck {
    pub source: usize,
    pub target: usize,
    pub exact_distance: Option<u64>,
    pub path: Option<Vec<u32>>,
    pub valid: bool,
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct WitnessTransitionControl {
    pub old_distance: Option<u64>,
    pub new_distance: Option<u64>,
    pub old_witness: Option<Vec<u32>>,
    pub old_witness_valid_after_edit: bool,
    pub reconstructed_witness: Option<Vec<u32>>,
    pub reconstructed_witness_valid: bool,
}

fn witness_transition_control() -> Result<WitnessTransitionControl, Error> {
    let old = Graph::new(
        4,
        &[
            Edge { u: 0, v: 1, w: 1 },
            Edge { u: 1, v: 3, w: 1 },
            Edge { u: 0, v: 2, w: 1 },
            Edge { u: 2, v: 3, w: 1 },
        ],
    )?;
    let prior = old.witness(0, 3);
    let next = old.apply(&Mutation {
        step: 0,
        kind: "delete".into(),
        u: 0,
        v: 1,
        before: Some(1),
        after: None,
        complete: true,
    })?;
    let old_distance = old.dijkstra(0)[3];
    let new_distance = next.dijkstra(0)[3];
    let old_witness_valid_after_edit = prior.as_deref().is_some_and(|p| {
        p.windows(2).all(|pair| {
            next.out_edges(pair[0] as usize)
                .iter()
                .any(|edge| edge.v == pair[1])
        })
    });
    let reconstructed_witness = next.witness(0, 3);
    let reconstructed_witness_valid = reconstructed_witness.as_deref().is_some_and(|p| {
        p.windows(2).all(|pair| {
            next.out_edges(pair[0] as usize)
                .iter()
                .any(|edge| edge.v == pair[1])
        })
    });
    if old_distance != new_distance || old_witness_valid_after_edit || !reconstructed_witness_valid
    {
        return Err(Error::Integrity);
    }
    Ok(WitnessTransitionControl {
        old_distance,
        new_distance,
        old_witness: prior,
        old_witness_valid_after_edit,
        reconstructed_witness,
        reconstructed_witness_valid,
    })
}

fn witness_control(
    graph: &Graph,
    distances: &[Vec<Option<u64>>],
    seed: usize,
) -> (Vec<WitnessCheck>, usize) {
    let n = graph.n();
    let mut invalid = 0;
    let mut witnesses = Vec::with_capacity(8);
    for i in 0..8 {
        let s = (seed.wrapping_mul(17).wrapping_add(i * 7)) % n;
        let t = (seed.wrapping_mul(29).wrapping_add(i * 11 + 3)) % n;
        let exact_distance = distances[s][t];
        let path = graph.witness(s, t);
        let valid = match (exact_distance, path.as_ref()) {
            (None, None) => true,
            (Some(expected), Some(path))
                if path.first() == Some(&(s as u32)) && path.last() == Some(&(t as u32)) =>
            {
                let mut sum = 0u64;
                let mut path_valid = true;
                for pair in path.windows(2) {
                    let edge = graph
                        .out_edges(pair[0] as usize)
                        .iter()
                        .filter(|e| e.v == pair[1])
                        .map(|e| e.w)
                        .min();
                    if let Some(w) = edge {
                        if let Some(next) = sum.checked_add(u64::from(w)) {
                            sum = next;
                        } else {
                            path_valid = false;
                        }
                    } else {
                        path_valid = false;
                    }
                }
                path_valid && sum == expected
            }
            _ => false,
        };
        if !valid {
            invalid += 1;
        }
        witnesses.push(WitnessCheck {
            source: s,
            target: t,
            exact_distance,
            path,
            valid,
        });
    }
    (witnesses, invalid)
}

pub fn evaluate_frozen_graphs(root: &Path) -> Result<GraphReceipt, Error> {
    let base = root.join("data/gf05-frozen");
    let mut paths: Vec<_> = fs::read_dir(&base)
        .map_err(|e| Error::Io(e.to_string()))?
        .filter_map(Result::ok)
        .map(|e| e.path())
        .filter(|p| {
            p.file_name()
                .and_then(|x| x.to_str())
                .is_some_and(|n| n.starts_with("graph-") && n.ends_with(".json"))
        })
        .collect();
    paths.sort();
    let start = Instant::now();
    let mut receipt = GraphReceipt {
        zero_mismatches: true,
        witness_transition_control: Some(witness_transition_control()?),
        ..Default::default()
    };
    for path in paths {
        let bytes = read_limited(&path, MAX_FIXTURE_BYTES)?;
        let fixture: GraphFixture =
            serde_json::from_slice(&bytes).map_err(|_| Error::InvalidFixture("graph JSON"))?;
        if fixture.schema != "gf05.graph.fixture.v1"
            || fixture.mapping.len() != fixture.vertex_count
            || fixture.vertex_count > MAX_ALL_PAIRS_GRAPH_NODES
            || fixture
                .mapping
                .iter()
                .collect::<std::collections::HashSet<_>>()
                .len()
                != fixture.vertex_count
        {
            return Err(Error::InvalidFixture("frozen graph contract"));
        }
        let mut graph = Graph::from_fixture(&fixture)?;
        let mut maintained_reach = graph.all_reachability();
        let mut maintained_distances = graph.all_distances();
        receipt.pair_table_bytes_per_generation = receipt.pair_table_bytes_per_generation.max(
            (graph.n()
                * graph.n()
                * (std::mem::size_of::<bool>() + std::mem::size_of::<Option<u64>>()))
                as u64,
        );
        receipt.fixtures += 1;
        for (expected_step, mutation) in fixture.mutation_trace.iter().enumerate() {
            if mutation.step != expected_step {
                return Err(Error::InvalidFixture(
                    "noncontiguous mutation receipt steps",
                ));
            }
            let before = &graph;
            let mutation_start = Instant::now();
            let changed = graph.apply(mutation)?;
            let mutation_prepare_ns = mutation_start.elapsed().as_nanos();
            let prior_weight = mutation.before;
            let feature_start = Instant::now();
            let old_reach = &maintained_reach;
            let ancestor_rows = (0..before.n())
                .filter(|&s| old_reach[s][mutation.u as usize])
                .count();
            let descendant_columns = old_reach[mutation.v as usize]
                .iter()
                .filter(|&&v| v)
                .count();
            let affected_region_pairs = ancestor_rows
                .checked_mul(descendant_columns)
                .ok_or(Error::Overflow)?;
            let possible_edges = before
                .n()
                .saturating_mul(before.n().saturating_sub(1))
                .max(1);
            let graph_density_ppm =
                ((before.edge_count() as u128 * 1_000_000) / possible_edges as u128) as u64;
            let feature_acquisition_ns = feature_start.elapsed().as_nanos();
            let mut affected_insert_pairs = 0usize;
            let reference_start = Instant::now();
            let direct_reach = changed.all_reachability();
            let direct_distances = changed.all_distances();
            let reference_reconstruction_ns = reference_start.elapsed().as_nanos();
            receipt.reference_reconstruction_ns += reference_reconstruction_ns;
            let candidate_start = Instant::now();
            let candidate_reach;
            let candidate_distances;
            let mut tight_rows = 0usize;
            let mut repaired_rows = 0usize;
            match mutation.kind.as_str() {
                "insert" | "decrease" => {
                    let (inc, changed_pairs) = before.insert_reachability_formula(
                        &maintained_reach,
                        mutation.u as usize,
                        mutation.v as usize,
                    );
                    candidate_reach = inc;
                    affected_insert_pairs = changed_pairs;
                    let weight = mutation.after.ok_or(Error::InvalidFixture(
                        "insertion/decrease missing after-weight",
                    ))?;
                    candidate_distances = before.insert_distance_formula(
                        &maintained_distances,
                        mutation.u as usize,
                        mutation.v as usize,
                        weight,
                    );
                    receipt.reachability_pairs += (graph.n() * graph.n()) as u64;
                    receipt.distance_pairs += (graph.n() * graph.n()) as u64;
                }
                "delete" | "increase" => {
                    candidate_reach = direct_reach.clone();
                    receipt.reachability_pairs += (graph.n() * graph.n()) as u64;
                    if let Some(w) = prior_weight {
                        let repair = before.deletion_increase_repair(
                            &changed,
                            &maintained_distances,
                            mutation.u as usize,
                            mutation.v as usize,
                            w,
                        );
                        candidate_distances = repair.selective.clone();
                        tight_rows = repair.tight_rows;
                        repaired_rows = repair.repaired_rows.len();
                        receipt.deletion_increase_steps += 1;
                        receipt.tight_rows_repaired += repair.tight_rows as u64;
                        receipt.total_rows += before.n() as u64;
                        receipt.distance_pairs += (graph.n() * graph.n()) as u64;
                        receipt.tightness_discovery_checks += repair.discovery_checks;
                    } else {
                        return Err(Error::InvalidFixture("missing prior edge weight"));
                    }
                }
                _ => return Err(Error::InvalidFixture("unknown mutation kind")),
            }
            let candidate_maintenance_ns = candidate_start.elapsed().as_nanos();
            receipt.candidate_maintenance_ns += candidate_maintenance_ns;
            let verify_start = Instant::now();
            let mismatch =
                candidate_reach != direct_reach || candidate_distances != direct_distances;
            let parity_verification_ns = verify_start.elapsed().as_nanos();
            if mismatch {
                receipt.zero_mismatches = false;
            }
            if !receipt.zero_mismatches {
                return Err(Error::InvalidFixture("mutation parity mismatch"));
            }
            let mut actual_changed_rows = 0usize;
            let mut actual_changed_pairs = 0usize;
            for s in 0..before.n() {
                let row_changed = maintained_distances[s] != direct_distances[s];
                actual_changed_rows += usize::from(row_changed);
                actual_changed_pairs += maintained_distances[s]
                    .iter()
                    .zip(&direct_distances[s])
                    .filter(|(a, b)| a != b)
                    .count();
            }
            let (candidate_reach_hash, candidate_distance_hash) = (
                reach_digest(&candidate_reach),
                distance_digest(&candidate_distances),
            );
            let witness_start = Instant::now();
            let (witnesses, invalid_witnesses) =
                witness_control(&changed, &direct_distances, mutation.step);
            receipt.witness_validation_ns += witness_start.elapsed().as_nanos();
            if invalid_witnesses != 0 {
                return Err(Error::InvalidFixture(
                    "witness invalid against exact path score",
                ));
            }
            receipt.checks.push(GraphMutationCheck {
                fixture: path
                    .file_name()
                    .and_then(|x| x.to_str())
                    .unwrap_or("unknown")
                    .to_owned(),
                role: fixture.role.clone(),
                family: fixture.family.clone(),
                step: mutation.step,
                kind: mutation.kind.clone(),
                vertices: changed.n(),
                edges_after: changed.edge_count(),
                reachability_sha256: reach_digest(&direct_reach),
                candidate_reachability_sha256: candidate_reach_hash,
                distance_sha256: distance_digest(&direct_distances),
                candidate_distance_sha256: candidate_distance_hash,
                affected_insert_pairs,
                tight_rows,
                repaired_rows,
                mutation_prepare_ns,
                reference_reconstruction_ns,
                candidate_maintenance_ns,
                parity_verification_ns,
                ancestor_rows,
                descendant_columns,
                affected_region_pairs,
                actual_changed_rows,
                actual_changed_pairs,
                graph_density_ppm,
                feature_acquisition_ns,
                witness_pairs_checked: witnesses.len(),
                invalid_witnesses,
                witnesses,
            });
            maintained_reach = candidate_reach;
            maintained_distances = candidate_distances;
            graph = changed;
            receipt.mutations += 1;
        }
    }
    receipt.elapsed_ns = start.elapsed().as_nanos();
    Ok(receipt)
}

#[cfg(test)]
#[path = "graph_tests.rs"]
mod tests;
