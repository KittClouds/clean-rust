use std::collections::{BTreeSet, VecDeque};
use std::sync::Arc;

use foundry_governed::GovernedGraph;
use foundry_graph::CodeEdge;
use foundry_resolution::{CodeEdgeKind, ResolvedGraphNode};
use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

/// Stage 11-04 Treatment 1: CSR-indexed Pharos graph wrapper with O(1) seed lookup,
/// O(deg(v)) outgoing/incoming traversal, exact `edges_visited` telemetry, and
/// strict pre-traversal authorization on every seed, intermediate hop, and endpoint.
pub struct PharosV11 {
    pub gov: Arc<GovernedGraph>,
    pub by_name_lower: HashMap<String, Vec<u32>>,
    pub by_qual_lower: HashMap<String, Vec<u32>>,
    pub by_file: HashMap<String, Vec<u32>>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GraphEdgeViewV11 {
    pub src_idx: u32,
    pub dst_idx: u32,
    pub src_name: String,
    pub src_qualified: String,
    pub src_file: String,
    pub src_repo: String,
    pub dst_name: String,
    pub dst_qualified: String,
    pub dst_file: String,
    pub dst_repo: String,
    pub relation: String,
    pub resolution: String,
    pub witness_id: u32,
    pub witness_file: String,
    pub witness_start_byte: u32,
    pub witness_end_byte: u32,
    pub witness_reason: String,
    pub depth: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GraphTraversalResultV11 {
    pub seeds: Vec<u32>,
    pub edges: Vec<GraphEdgeViewV11>,
    pub edges_visited: usize,
    pub nodes_visited: usize,
    pub truncated: bool,
    pub traversal_engine: &'static str,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GraphPathResultV11 {
    pub found: bool,
    pub hops: Vec<GraphEdgeViewV11>,
    pub edges_visited: usize,
    pub nodes_visited: usize,
    pub blocked_intermediate_count: usize,
}

impl PharosV11 {
    pub fn from_governed(gov: Arc<GovernedGraph>) -> Self {
        let n = gov.graph.nodes.len();
        let mut by_name_lower: HashMap<String, Vec<u32>> = HashMap::with_capacity(n);
        let mut by_qual_lower: HashMap<String, Vec<u32>> = HashMap::with_capacity(n);
        let mut by_file: HashMap<String, Vec<u32>> = HashMap::new();

        for (i, node) in gov.graph.nodes.iter().enumerate() {
            let idx = i as u32;
            by_name_lower
                .entry(node.name.to_ascii_lowercase())
                .or_default()
                .push(idx);
            by_qual_lower
                .entry(node.qualified_name.to_ascii_lowercase())
                .or_default()
                .push(idx);
            if node.file_path != "<virtual>" {
                by_file
                    .entry(format!("{}::{}", node.repository_name, node.file_path))
                    .or_default()
                    .push(idx);
            }
        }
        Self {
            gov,
            by_name_lower,
            by_qual_lower,
            by_file,
        }
    }

    pub fn node_count(&self) -> usize {
        self.gov.graph.nodes.len()
    }

    pub fn edge_count(&self) -> usize {
        self.gov.graph.outgoing_edges.len()
    }

    /// O(1) exact/qualified seed lookup with pre-traversal authorization filter.
    pub fn resolve_seeds_authorized(
        &self,
        symbol_query: &str,
        is_node_authorized: &impl Fn(&ResolvedGraphNode) -> bool,
    ) -> Vec<u32> {
        let q = symbol_query.trim().to_ascii_lowercase();
        if q.is_empty() {
            return Vec::new();
        }
        let mut out = BTreeSet::new();
        if let Some(v) = self.by_qual_lower.get(&q) {
            for &idx in v {
                if is_node_authorized(&self.gov.graph.nodes[idx as usize]) {
                    out.insert(idx);
                }
            }
        }
        if let Some(v) = self.by_name_lower.get(&q) {
            for &idx in v {
                if is_node_authorized(&self.gov.graph.nodes[idx as usize]) {
                    out.insert(idx);
                }
            }
        }
        // Fallback suffix match (e.g. `Struct::method`) only if exact buckets empty
        if out.is_empty() {
            for (k, v) in &self.by_qual_lower {
                if k.ends_with(&format!("::{q}")) || k.ends_with(&format!(".{q}")) {
                    for &idx in v {
                        if is_node_authorized(&self.gov.graph.nodes[idx as usize]) {
                            out.insert(idx);
                        }
                    }
                }
            }
        }
        out.into_iter().collect()
    }

    fn format_edge(&self, src_idx: u32, ce: &CodeEdge, depth: usize) -> GraphEdgeViewV11 {
        let src = &self.gov.graph.nodes[src_idx as usize];
        let dst = &self.gov.graph.nodes[ce.target as usize];
        let (wf, ws, we, wr) = if let Some(w) = self.gov.graph.witnesses.get(ce.witness_id as usize) {
            (w.file_path.clone(), w.start_byte, w.end_byte, w.reason.clone())
        } else {
            (src.file_path.clone(), src.start_byte, src.end_byte, String::new())
        };
        GraphEdgeViewV11 {
            src_idx,
            dst_idx: ce.target,
            src_name: src.name.clone(),
            src_qualified: src.qualified_name.clone(),
            src_file: src.file_path.clone(),
            src_repo: src.repository_name.clone(),
            dst_name: dst.name.clone(),
            dst_qualified: dst.qualified_name.clone(),
            dst_file: dst.file_path.clone(),
            dst_repo: dst.repository_name.clone(),
            relation: edge_kind_label(ce.kind),
            resolution: certainty_label(ce.resolution),
            witness_id: ce.witness_id,
            witness_file: wf,
            witness_start_byte: ws,
            witness_end_byte: we,
            witness_reason: wr,
            depth,
        }
    }

    /// Treatment 1: CSR-indexed `call_graph` using `outgoing_slice` and `incoming_ids_slice`.
    pub fn call_graph_csr(
        &self,
        symbol: &str,
        direction: &str,
        max_depth: usize,
        limit: usize,
        is_node_authorized: &impl Fn(&ResolvedGraphNode) -> bool,
    ) -> GraphTraversalResultV11 {
        let seeds = self.resolve_seeds_authorized(symbol, is_node_authorized);
        let max_depth = max_depth.clamp(1, 6);
        let limit = limit.clamp(1, 500);
        let dir = direction.to_ascii_lowercase();
        let do_out = dir == "outgoing" || dir == "both" || dir == "callees";
        let do_in = dir == "incoming" || dir == "both" || dir == "callers";

        let mut visited: HashSet<u32> = HashSet::new();
        let mut queue: VecDeque<(u32, usize)> = VecDeque::new();
        for &s in &seeds {
            if visited.insert(s) {
                queue.push_back((s, 0));
            }
        }

        let mut edges = Vec::new();
        let mut seen_edges: HashSet<(u32, u32, u16, u32)> = HashSet::new();
        let mut edges_visited = 0usize;
        let mut nodes_visited = 0usize;
        let mut truncated = false;

        while let Some((u, depth)) = queue.pop_front() {
            nodes_visited += 1;
            if depth >= max_depth {
                continue;
            }
            if do_out {
                for ce in self.gov.graph.outgoing_slice(u) {
                    edges_visited += 1;
                    let dst = &self.gov.graph.nodes[ce.target as usize];
                    if !is_node_authorized(dst) {
                        continue;
                    }
                    if seen_edges.insert((u, ce.target, ce.kind, ce.witness_id)) {
                        if edges.len() >= limit {
                            truncated = true;
                            break;
                        }
                        edges.push(self.format_edge(u, ce, depth + 1));
                    }
                    if visited.insert(ce.target) {
                        queue.push_back((ce.target, depth + 1));
                    }
                }
            }
            if truncated {
                break;
            }
            if do_in {
                for &eid in self.gov.graph.incoming_ids_slice(u) {
                    edges_visited += 1;
                    let src_idx = self.gov.graph.edge_sources[eid as usize];
                    let ce = &self.gov.graph.outgoing_edges[eid as usize];
                    let src = &self.gov.graph.nodes[src_idx as usize];
                    if !is_node_authorized(src) {
                        continue;
                    }
                    if seen_edges.insert((src_idx, u, ce.kind, ce.witness_id)) {
                        if edges.len() >= limit {
                            truncated = true;
                            break;
                        }
                        edges.push(self.format_edge(src_idx, ce, depth + 1));
                    }
                    if visited.insert(src_idx) {
                        queue.push_back((src_idx, depth + 1));
                    }
                }
            }
            if truncated {
                break;
            }
        }

        GraphTraversalResultV11 {
            seeds,
            edges,
            edges_visited,
            nodes_visited,
            truncated,
            traversal_engine: "pharos_v11_csr_adjacency",
        }
    }

    /// Treatment 1: CSR-indexed shortest authorized path enforcing pre-traversal ACL on EVERY hop.
    /// If `A -> Restricted B -> C` exists, `B` is never expanded; only authorized paths (e.g., `A -> D -> C`) can succeed.
    pub fn call_graph_path_csr(
        &self,
        from_symbol: &str,
        to_symbol: &str,
        max_depth: usize,
        is_node_authorized: &impl Fn(&ResolvedGraphNode) -> bool,
    ) -> GraphPathResultV11 {
        let starts = self.resolve_seeds_authorized(from_symbol, is_node_authorized);
        let targets: HashSet<u32> = self
            .resolve_seeds_authorized(to_symbol, is_node_authorized)
            .into_iter()
            .collect();
        if starts.is_empty() || targets.is_empty() {
            return GraphPathResultV11 {
                found: false,
                hops: Vec::new(),
                edges_visited: 0,
                nodes_visited: 0,
                blocked_intermediate_count: 0,
            };
        }

        let max_depth = max_depth.clamp(1, 8);
        let mut parent: HashMap<u32, (u32, CodeEdge)> = HashMap::new();
        let mut visited: HashSet<u32> = HashSet::new();
        let mut queue: VecDeque<(u32, usize)> = VecDeque::new();
        for &s in &starts {
            if visited.insert(s) {
                queue.push_back((s, 0));
            }
        }

        let mut edges_visited = 0usize;
        let mut nodes_visited = 0usize;
        let mut blocked_intermediate_count = 0usize;
        let mut found_target: Option<u32> = None;

        'bfs: while let Some((u, depth)) = queue.pop_front() {
            nodes_visited += 1;
            if depth >= max_depth {
                continue;
            }
            for ce in self.gov.graph.outgoing_slice(u) {
                edges_visited += 1;
                let dst = &self.gov.graph.nodes[ce.target as usize];
                if !is_node_authorized(dst) {
                    blocked_intermediate_count += 1;
                    continue;
                }
                if visited.insert(ce.target) {
                    parent.insert(ce.target, (u, *ce));
                    if targets.contains(&ce.target) {
                        found_target = Some(ce.target);
                        break 'bfs;
                    }
                    queue.push_back((ce.target, depth + 1));
                }
            }
        }

        if let Some(mut cur) = found_target {
            let mut rev = Vec::new();
            while let Some((prev, ce)) = parent.get(&cur) {
                rev.push((*prev, *ce));
                cur = *prev;
            }
            rev.reverse();
            let hops: Vec<GraphEdgeViewV11> = rev
                .into_iter()
                .enumerate()
                .map(|(i, (src_idx, ce))| self.format_edge(src_idx, &ce, i + 1))
                .collect();
            GraphPathResultV11 {
                found: true,
                hops,
                edges_visited,
                nodes_visited,
                blocked_intermediate_count,
            }
        } else {
            GraphPathResultV11 {
                found: false,
                hops: Vec::new(),
                edges_visited,
                nodes_visited,
                blocked_intermediate_count,
            }
        }
    }

    /// Treatment 1: CSR-indexed `code_references` (incoming + outgoing neighbors of seed in O(deg)).
    pub fn references_csr(
        &self,
        symbol: &str,
        limit: usize,
        is_node_authorized: &impl Fn(&ResolvedGraphNode) -> bool,
    ) -> GraphTraversalResultV11 {
        self.call_graph_csr(symbol, "incoming", 1, limit, is_node_authorized)
    }

    /// Treatment 1: CSR-indexed `code_impact` (reverse dependency closure over incoming CSR slices).
    pub fn impact_csr(
        &self,
        symbol: &str,
        max_depth: usize,
        limit: usize,
        is_node_authorized: &impl Fn(&ResolvedGraphNode) -> bool,
    ) -> GraphTraversalResultV11 {
        self.call_graph_csr(symbol, "incoming", max_depth.clamp(1, 5), limit, is_node_authorized)
    }

    /// Naive `O(|E|)` full-edge scan baseline preserved EXCLUSIVELY for Stage 11-04 Treatment 1 ablation!
    pub fn call_graph_naive_full_scan(
        &self,
        symbol: &str,
        direction: &str,
        max_depth: usize,
        limit: usize,
        is_node_authorized: &impl Fn(&ResolvedGraphNode) -> bool,
    ) -> GraphTraversalResultV11 {
        let q = symbol.trim().to_ascii_lowercase();
        let mut seeds = Vec::new();
        for (i, n) in self.gov.graph.nodes.iter().enumerate() {
            if (n.name.to_ascii_lowercase() == q || n.qualified_name.to_ascii_lowercase() == q)
                && is_node_authorized(n)
            {
                seeds.push(i as u32);
            }
        }
        let max_depth = max_depth.clamp(1, 6);
        let limit = limit.clamp(1, 500);
        let dir = direction.to_ascii_lowercase();
        let do_out = dir == "outgoing" || dir == "both" || dir == "callees";
        let do_in = dir == "incoming" || dir == "both" || dir == "callers";

        let mut visited: HashSet<u32> = seeds.iter().copied().collect();
        let mut frontier: Vec<u32> = seeds.clone();
        let mut edges = Vec::new();
        let mut seen_edges: HashSet<(u32, u32, u16, u32)> = HashSet::new();
        let mut edges_visited = 0usize;
        let mut nodes_visited = 0usize;
        let mut truncated = false;

        for depth in 0..max_depth {
            if frontier.is_empty() || truncated {
                break;
            }
            let frontier_set: HashSet<u32> = frontier.iter().copied().collect();
            nodes_visited += frontier.len();
            let mut next_frontier = Vec::new();

            // Deliberately reproduces FDR-10's naive full-edge scan over ALL outgoing_edges!
            for (eid, ce) in self.gov.graph.outgoing_edges.iter().enumerate() {
                edges_visited += 1;
                let src_idx = self.gov.graph.edge_sources[eid];
                if do_out && frontier_set.contains(&src_idx) {
                    let dst = &self.gov.graph.nodes[ce.target as usize];
                    if is_node_authorized(dst)
                        && seen_edges.insert((src_idx, ce.target, ce.kind, ce.witness_id))
                    {
                        if edges.len() >= limit {
                            truncated = true;
                            break;
                        }
                        edges.push(self.format_edge(src_idx, ce, depth + 1));
                        if visited.insert(ce.target) {
                            next_frontier.push(ce.target);
                        }
                    }
                }
                if do_in && frontier_set.contains(&ce.target) {
                    let src = &self.gov.graph.nodes[src_idx as usize];
                    if is_node_authorized(src)
                        && seen_edges.insert((src_idx, ce.target, ce.kind, ce.witness_id))
                    {
                        if edges.len() >= limit {
                            truncated = true;
                            break;
                        }
                        edges.push(self.format_edge(src_idx, ce, depth + 1));
                        if visited.insert(src_idx) {
                            next_frontier.push(src_idx);
                        }
                    }
                }
            }
            frontier = next_frontier;
        }

        GraphTraversalResultV11 {
            seeds,
            edges,
            edges_visited,
            nodes_visited,
            truncated,
            traversal_engine: "fdr10_naive_full_edge_scan",
        }
    }
}

pub fn edge_kind_label(raw: u16) -> String {
    match CodeEdgeKind::from_u16(raw) {
        Some(CodeEdgeKind::Contains) => "contains".into(),
        Some(CodeEdgeKind::Defines) => "defines".into(),
        Some(CodeEdgeKind::Calls) => "calls".into(),
        Some(CodeEdgeKind::MayCall) => "may_call".into(),
        Some(CodeEdgeKind::Implements) => "implements".into(),
        Some(CodeEdgeKind::Inherits) => "inherits".into(),
        Some(CodeEdgeKind::Imports) => "imports".into(),
        Some(CodeEdgeKind::Reexports) => "reexports".into(),
        Some(CodeEdgeKind::References) => "references".into(),
        Some(CodeEdgeKind::DependsOn) => "depends_on".into(),
        Some(CodeEdgeKind::UsesType) => "uses_type".into(),
        Some(CodeEdgeKind::ReturnsType) => "returns_type".into(),
        Some(CodeEdgeKind::HasField) => "has_field".into(),
        Some(CodeEdgeKind::HasVariant) => "has_variant".into(),
        Some(CodeEdgeKind::InvokesMacro) => "invokes_macro".into(),
        Some(CodeEdgeKind::DecoratedBy) => "decorated_by".into(),
        Some(CodeEdgeKind::TestedBy) => "tested_by".into(),
        Some(CodeEdgeKind::Launches) => "launches".into(),
        Some(CodeEdgeKind::AccessesStore) => "accesses_store".into(),
        None => format!("edge_kind_{raw}"),
    }
}

pub fn certainty_label(raw: u8) -> String {
    match raw {
        0 => "syntax_observed".into(),
        1 => "structurally_resolved".into(),
        2 => "candidate".into(),
        3 => "compiler_resolved".into(),
        4 => "runtime_observed".into(),
        5 => "agent_proposed".into(),
        _ => "unresolved".into(),
    }
}
