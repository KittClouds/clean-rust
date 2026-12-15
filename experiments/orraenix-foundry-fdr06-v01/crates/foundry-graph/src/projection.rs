use std::collections::{BTreeMap, BTreeSet, VecDeque};

use foundry_catalog::CatalogStore;
use foundry_contract::{ActorContext, GenerationId, SourceCatalog, SourceError, SpanRequest};
use foundry_resolution::{CodeEdgeKind, CodeNodeKind, ResolvedGraphNode, scope::EdgeCertainty};
use hashbrown::HashMap;
use serde::{Deserialize, Serialize};

use crate::adjacency::{CodeEdge, ComputationalGraph, EdgeWitness, certainty_permitted, kind_matches};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum TraversalCompleteness {
    Complete,
    BudgetTruncated,
    IncompleteUnresolved,
    CompleteEmpty,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GraphNeighbor {
    pub node_idx: u32,
    pub node_name: String,
    pub qualified_name: String,
    pub kind: CodeNodeKind,
    pub file_path: String,
    pub edge_kind: CodeEdgeKind,
    pub certainty: EdgeCertainty,
    pub witness_id: u32,
    pub hop_depth: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TraversalAnswer {
    pub generation: GenerationId,
    pub completeness: TraversalCompleteness,
    pub visited_nodes: usize,
    pub unresolved_omitted: usize,
    pub unauthorized_omitted: usize,
    pub neighbors: Vec<GraphNeighbor>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BoundedPathAnswer {
    pub generation: GenerationId,
    pub completeness: TraversalCompleteness,
    pub visited_nodes: usize,
    pub node_path: Vec<u32>,
    pub edge_witness_ids: Vec<u32>,
    pub node_names: Vec<String>,
    pub unauthorized_omitted: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GenerationDiffSummary {
    pub gen_a: GenerationId,
    pub gen_b: GenerationId,
    pub nodes_a: usize,
    pub nodes_b: usize,
    pub edges_a: usize,
    pub edges_b: usize,
    pub seal_changed: bool,
    pub stable_nodes_added: usize,
    pub stable_nodes_removed: usize,
}

/// Reusable scratch buffer eliminating per-query bitmap/BFS allocations (Pharos §8 invariant).
pub struct GraphScratch {
    pub stamp: u32,
    pub visited_stamp: Vec<u32>,
}

impl Default for GraphScratch {
    fn default() -> Self {
        Self::new()
    }
}

impl GraphScratch {
    pub fn new() -> Self {
        Self {
            stamp: 1,
            visited_stamp: Vec::new(),
        }
    }

    pub fn reset(&mut self, node_count: usize) {
        if self.visited_stamp.len() < node_count {
            self.visited_stamp.resize(node_count, 0);
        }
        self.stamp = self.stamp.wrapping_add(1);
        if self.stamp == 0 {
            self.visited_stamp.fill(0);
            self.stamp = 1;
        }
    }

    #[inline]
    pub fn mark_visited(&mut self, idx: u32) -> bool {
        let i = idx as usize;
        if i >= self.visited_stamp.len() {
            return false;
        }
        if self.visited_stamp[i] == self.stamp {
            return false;
        }
        self.visited_stamp[i] = self.stamp;
        true
    }
}

/// Live permission check overriding cached graph edges if ACL was revoked in FDR-02!
fn check_node_acl(
    node: &ResolvedGraphNode,
    actor: &ActorContext,
    catalog: Option<&CatalogStore>,
    cache: &mut HashMap<String, bool>,
) -> bool {
    if actor.tier == foundry_contract::PrincipalTier::Owner {
        return true;
    }
    let Some(cat) = catalog else {
        return true;
    };
    if let Some(&allowed) = cache.get(&node.worktree_id.0) {
        return allowed;
    }
    let ok = cat
        .read_span(SpanRequest {
            actor: actor.clone(),
            worktree: node.worktree_id.clone(),
            generation: None,
            path: if node.file_path == "<virtual>" {
                // Virtual external/process nodes derive ACL from the requesting/owning worktree check
                node.worktree_id.0.clone()
            } else {
                node.file_path.clone()
            },
            byte_start: Some(0),
            byte_end: Some(1),
            verify_content_integrity: false,
        })
        .is_ok();
    // Fallback worktree-level resolution check if virtual path didn't exist literally
    let allowed = if ok {
        true
    } else {
        cat.list_files(foundry_contract::FileQuery {
            actor: actor.clone(),
            worktree: node.worktree_id.clone(),
            generation: None,
            path_prefix: None,
            offset: 0,
            limit: 1,
        })
        .is_ok()
            && !matches!(
                cat.read_span(SpanRequest {
                    actor: actor.clone(),
                    worktree: node.worktree_id.clone(),
                    generation: None,
                    path: node.file_path.clone(),
                    byte_start: Some(0),
                    byte_end: Some(1),
                    verify_content_integrity: false,
                }),
                Err(SourceError::AccessDenied { .. } | SourceError::AccessRevoked { .. })
            )
    };
    cache.insert(node.worktree_id.0.clone(), allowed);
    allowed
}

impl ComputationalGraph {
    /// 1. `definition`: locates defining node indices matching `name_or_qualified`.
    pub fn definition(
        &self,
        name_or_qualified: &str,
        actor: &ActorContext,
        catalog: Option<&CatalogStore>,
    ) -> Vec<u32> {
        let mut acl_cache = HashMap::new();
        let cands = self
            .by_qualified
            .get(name_or_qualified)
            .or_else(|| self.by_name.get(name_or_qualified));
        cands
            .map(|v| {
                v.iter()
                    .copied()
                    .filter(|&ni| {
                        let n = &self.nodes[ni as usize];
                        !matches!(n.kind, CodeNodeKind::UnresolvedRef | CodeNodeKind::ExternalDep)
                            && check_node_acl(n, actor, catalog, &mut acl_cache)
                    })
                    .collect()
            })
            .unwrap_or_default()
    }

    /// 2. `implementations`: discovers `Impl` blocks implementing `trait_name` or methods on `type_name`.
    pub fn implementations(
        &self,
        trait_or_type: &str,
        actor: &ActorContext,
        catalog: Option<&CatalogStore>,
    ) -> Vec<u32> {
        let mut acl_cache = HashMap::new();
        let mut out = Vec::new();
        for n in self.nodes.iter() {
            if n.kind == CodeNodeKind::Impl
                && (n.name == trait_or_type || n.qualified_name.contains(trait_or_type))
                && check_node_acl(n, actor, catalog, &mut acl_cache)
            {
                out.push(n.node_idx);
            }
        }
        out
    }

    /// 3–7 & 10 & 12: Direct outgoing / incoming / impact / subgraph traversal with Pharos budgets!
    #[allow(clippy::too_many_arguments)]
    pub fn traverse(
        &self,
        start_node: u32,
        incoming: bool,
        max_hops: usize,
        max_visited: usize,
        edge_kinds: &[CodeEdgeKind],
        include_candidates: bool,
        actor: &ActorContext,
        catalog: Option<&CatalogStore>,
        scratch: &mut GraphScratch,
    ) -> TraversalAnswer {
        let max_hops = max_hops.clamp(1, 16);
        let max_visited = max_visited.clamp(8, 4096);
        let mut acl_cache = HashMap::new();

        let Some(root) = self.nodes.get(start_node as usize) else {
            return TraversalAnswer {
                generation: self.generation,
                completeness: TraversalCompleteness::CompleteEmpty,
                visited_nodes: 0,
                unresolved_omitted: 0,
                unauthorized_omitted: 0,
                neighbors: Vec::new(),
            };
        };
        if !check_node_acl(root, actor, catalog, &mut acl_cache) {
            return TraversalAnswer {
                generation: self.generation,
                completeness: TraversalCompleteness::CompleteEmpty,
                visited_nodes: 0,
                unresolved_omitted: 0,
                unauthorized_omitted: 1,
                neighbors: Vec::new(),
            };
        }

        scratch.reset(self.nodes.len());
        scratch.mark_visited(start_node);

        let mut q = VecDeque::new();
        q.push_back((start_node, 0usize));
        let mut neighbors = Vec::new();
        let mut unresolved_omitted = 0usize;
        let mut unauthorized_omitted = 0usize;
        let mut visited_count = 1usize;
        let mut truncated = false;

        while let Some((curr, depth)) = q.pop_front() {
            if depth >= max_hops {
                continue;
            }
            if incoming {
                for &eid in self.incoming_ids_slice(curr) {
                    let e: &CodeEdge = &self.outgoing_edges[eid as usize];
                    let src = self.edge_sources[eid as usize];
                    self.process_hop_edge(
                        src,
                        e,
                        depth,
                        max_visited,
                        edge_kinds,
                        include_candidates,
                        actor,
                        catalog,
                        &mut acl_cache,
                        scratch,
                        &mut q,
                        &mut neighbors,
                        &mut visited_count,
                        &mut unresolved_omitted,
                        &mut unauthorized_omitted,
                        &mut truncated,
                    );
                }
            } else {
                for e in self.outgoing_slice(curr) {
                    self.process_hop_edge(
                        e.target,
                        e,
                        depth,
                        max_visited,
                        edge_kinds,
                        include_candidates,
                        actor,
                        catalog,
                        &mut acl_cache,
                        scratch,
                        &mut q,
                        &mut neighbors,
                        &mut visited_count,
                        &mut unresolved_omitted,
                        &mut unauthorized_omitted,
                        &mut truncated,
                    );
                }
            }
        }

        let completeness = if truncated {
            TraversalCompleteness::BudgetTruncated
        } else if unresolved_omitted > 0 {
            TraversalCompleteness::IncompleteUnresolved
        } else if neighbors.is_empty() {
            TraversalCompleteness::CompleteEmpty
        } else {
            TraversalCompleteness::Complete
        };

        TraversalAnswer {
            generation: self.generation,
            completeness,
            visited_nodes: visited_count,
            unresolved_omitted,
            unauthorized_omitted,
            neighbors,
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn process_hop_edge(
        &self,
        next: u32,
        e: &CodeEdge,
        depth: usize,
        max_visited: usize,
        edge_kinds: &[CodeEdgeKind],
        include_candidates: bool,
        actor: &ActorContext,
        catalog: Option<&CatalogStore>,
        acl_cache: &mut HashMap<String, bool>,
        scratch: &mut GraphScratch,
        q: &mut VecDeque<(u32, usize)>,
        neighbors: &mut Vec<GraphNeighbor>,
        visited_count: &mut usize,
        unresolved_omitted: &mut usize,
        unauthorized_omitted: &mut usize,
        truncated: &mut bool,
    ) {
        if !kind_matches(e.kind, edge_kinds) {
            return;
        }
        let cert = EdgeCertainty::from_u8(e.resolution).unwrap_or(EdgeCertainty::Unresolved);
        if !certainty_permitted(cert, include_candidates) {
            *unresolved_omitted += 1;
            return;
        }
        let Some(next_node) = self.nodes.get(next as usize) else {
            return;
        };
        if !check_node_acl(next_node, actor, catalog, acl_cache) {
            *unauthorized_omitted += 1;
            return;
        }
        if *visited_count >= max_visited {
            *truncated = true;
            return;
        }
        let ek = CodeEdgeKind::from_u16(e.kind).unwrap_or(CodeEdgeKind::References);
        neighbors.push(GraphNeighbor {
            node_idx: next,
            node_name: next_node.name.clone(),
            qualified_name: next_node.qualified_name.clone(),
            kind: next_node.kind,
            file_path: next_node.file_path.clone(),
            edge_kind: ek,
            certainty: cert,
            witness_id: e.witness_id,
            hop_depth: depth + 1,
        });
        if scratch.mark_visited(next) {
            *visited_count += 1;
            q.push_back((next, depth + 1));
        }
    }

    /// 8. `bounded_paths`: Pharos BFS shortest-path discovery across outgoing edges (or bidirectional)
    /// enforcing intermediate ACL checks, certainty gates, and `[1..=16]` hop limits.
    #[allow(clippy::too_many_arguments)]
    pub fn bounded_paths(
        &self,
        from_node: u32,
        to_node: u32,
        max_hops: usize,
        max_visited: usize,
        edge_kinds: &[CodeEdgeKind],
        include_candidates: bool,
        actor: &ActorContext,
        catalog: Option<&CatalogStore>,
        scratch: &mut GraphScratch,
    ) -> BoundedPathAnswer {
        let max_hops = max_hops.clamp(1, 16);
        let max_visited = max_visited.clamp(8, 4096);
        let mut acl_cache = HashMap::new();

        for nid in [from_node, to_node] {
            let Some(n) = self.nodes.get(nid as usize) else {
                return BoundedPathAnswer {
                    generation: self.generation,
                    completeness: TraversalCompleteness::CompleteEmpty,
                    visited_nodes: 0,
                    node_path: Vec::new(),
                    edge_witness_ids: Vec::new(),
                    node_names: Vec::new(),
                    unauthorized_omitted: 0,
                };
            };
            if !check_node_acl(n, actor, catalog, &mut acl_cache) {
                return BoundedPathAnswer {
                    generation: self.generation,
                    completeness: TraversalCompleteness::CompleteEmpty,
                    visited_nodes: 0,
                    node_path: Vec::new(),
                    edge_witness_ids: Vec::new(),
                    node_names: Vec::new(),
                    unauthorized_omitted: 1,
                };
            }
        }

        if from_node == to_node {
            return BoundedPathAnswer {
                generation: self.generation,
                completeness: TraversalCompleteness::Complete,
                visited_nodes: 1,
                node_path: vec![from_node],
                edge_witness_ids: Vec::new(),
                node_names: vec![self.nodes[from_node as usize].qualified_name.clone()],
                unauthorized_omitted: 0,
            };
        }

        scratch.reset(self.nodes.len());
        scratch.mark_visited(from_node);
        let mut q = VecDeque::new();
        q.push_back((from_node, 0usize));
        let mut parent: BTreeMap<u32, (u32, u32)> = BTreeMap::new(); // child -> (parent, witness_id)
        let mut visited_count = 1usize;
        let mut truncated = false;
        let mut unauth = 0usize;

        while let Some((curr, depth)) = q.pop_front() {
            if depth >= max_hops {
                truncated = true;
                continue;
            }
            for e in self.outgoing_slice(curr) {
                if !kind_matches(e.kind, edge_kinds) {
                    continue;
                }
                let cert = EdgeCertainty::from_u8(e.resolution).unwrap_or(EdgeCertainty::Unresolved);
                if !certainty_permitted(cert, include_candidates) {
                    continue;
                }
                let next = e.target;
                let Some(next_node) = self.nodes.get(next as usize) else {
                    continue;
                };
                if !check_node_acl(next_node, actor, catalog, &mut acl_cache) {
                    unauth += 1;
                    continue;
                }
                if visited_count >= max_visited {
                    truncated = true;
                    break;
                }
                if !scratch.mark_visited(next) {
                    continue;
                }
                visited_count += 1;
                parent.insert(next, (curr, e.witness_id));
                if next == to_node {
                    let mut npath = vec![to_node];
                    let mut wids = Vec::new();
                    let mut walk = to_node;
                    while let Some(&(p, wid)) = parent.get(&walk) {
                        npath.push(p);
                        wids.push(wid);
                        walk = p;
                    }
                    npath.reverse();
                    wids.reverse();
                    let names = npath
                        .iter()
                        .map(|&ni| self.nodes[ni as usize].qualified_name.clone())
                        .collect();
                    return BoundedPathAnswer {
                        generation: self.generation,
                        completeness: TraversalCompleteness::Complete,
                        visited_nodes: visited_count,
                        node_path: npath,
                        edge_witness_ids: wids,
                        node_names: names,
                        unauthorized_omitted: unauth,
                    };
                }
                q.push_back((next, depth + 1));
            }
        }

        BoundedPathAnswer {
            generation: self.generation,
            completeness: if truncated {
                TraversalCompleteness::BudgetTruncated
            } else {
                TraversalCompleteness::CompleteEmpty
            },
            visited_nodes: visited_count,
            node_path: Vec::new(),
            edge_witness_ids: Vec::new(),
            node_names: Vec::new(),
            unauthorized_omitted: unauth,
        }
    }

    /// 9. `common_dependencies`: shared direct or 2-hop dependencies between `node_a` and `node_b`.
    pub fn common_dependencies(
        &self,
        node_a: u32,
        node_b: u32,
        include_candidates: bool,
        actor: &ActorContext,
        catalog: Option<&CatalogStore>,
    ) -> Vec<u32> {
        let mut s = GraphScratch::new();
        let ta = self.traverse(
            node_a,
            false,
            2,
            1024,
            &[],
            include_candidates,
            actor,
            catalog,
            &mut s,
        );
        let tb = self.traverse(
            node_b,
            false,
            2,
            1024,
            &[],
            include_candidates,
            actor,
            catalog,
            &mut s,
        );
        let sa: BTreeSet<u32> = ta.neighbors.iter().map(|n| n.node_idx).collect();
        tb.neighbors
            .iter()
            .map(|n| n.node_idx)
            .filter(|id| sa.contains(id))
            .collect::<BTreeSet<u32>>()
            .into_iter()
            .collect()
    }

    /// 11. `cycles`: detects bounded recursive dependency cycles reachable from `start_node`.
    pub fn detect_cycles(
        &self,
        start_node: u32,
        max_depth: usize,
        include_candidates: bool,
        actor: &ActorContext,
        catalog: Option<&CatalogStore>,
    ) -> Vec<Vec<u32>> {
        let mut cycles = Vec::new();
        let mut acl_cache = HashMap::new();
        let mut path = vec![start_node];
        let mut on_stack = BTreeSet::new();
        on_stack.insert(start_node);
        self.dfs_cycle(
            start_node,
            start_node,
            max_depth.clamp(1, 12),
            include_candidates,
            actor,
            catalog,
            &mut acl_cache,
            &mut path,
            &mut on_stack,
            &mut cycles,
        );
        cycles
    }

    #[allow(clippy::too_many_arguments)]
    fn dfs_cycle(
        &self,
        root: u32,
        curr: u32,
        rem_depth: usize,
        include_candidates: bool,
        actor: &ActorContext,
        catalog: Option<&CatalogStore>,
        acl_cache: &mut HashMap<String, bool>,
        path: &mut Vec<u32>,
        on_stack: &mut BTreeSet<u32>,
        out: &mut Vec<Vec<u32>>,
    ) {
        if out.len() >= 16 || rem_depth == 0 {
            return;
        }
        for e in self.outgoing_slice(curr) {
            if matches!(CodeEdgeKind::from_u16(e.kind), Some(CodeEdgeKind::Contains)) {
                continue;
            }
            let cert = EdgeCertainty::from_u8(e.resolution).unwrap_or(EdgeCertainty::Unresolved);
            if !certainty_permitted(cert, include_candidates) {
                continue;
            }
            if e.target == root {
                let mut cyc = path.clone();
                cyc.push(root);
                out.push(cyc);
                if out.len() >= 16 {
                    return;
                }
                continue;
            }
            if let Some(nn) = self.nodes.get(e.target as usize)
                && check_node_acl(nn, actor, catalog, acl_cache)
                && !on_stack.contains(&e.target)
            {
                on_stack.insert(e.target);
                path.push(e.target);
                self.dfs_cycle(
                    root,
                    e.target,
                    rem_depth - 1,
                    include_candidates,
                    actor,
                    catalog,
                    acl_cache,
                    path,
                    on_stack,
                    out,
                );
                path.pop();
                on_stack.remove(&e.target);
            }
        }
    }

    /// 13. `evidence`: resolves an `EdgeWitness` cleanly through FDR-02 `CatalogStore::read_span`.
    pub fn resolve_witness_evidence(
        &self,
        witness_id: u32,
        actor: &ActorContext,
        catalog: &CatalogStore,
    ) -> Result<Option<(EdgeWitness, String)>, SourceError> {
        let Some(w) = self.witnesses.get(witness_id as usize) else {
            return Ok(None);
        };
        if w.file_path == "<virtual>" || w.end_byte <= w.start_byte {
            return Ok(None);
        }
        let rcpt = catalog.read_span(SpanRequest {
            actor: actor.clone(),
            worktree: w.worktree_id.clone(),
            generation: None,
            path: w.file_path.clone(),
            byte_start: Some(u64::from(w.start_byte)),
            byte_end: Some(u64::from(w.end_byte)),
            verify_content_integrity: true,
        })?;
        Ok(Some((w.clone(), rcpt.text)))
    }

    /// 14. `compare_generations`: canonical diff between two sealed generations.
    pub fn compare_with(&self, other: &Self) -> GenerationDiffSummary {
        let sa: BTreeSet<&str> = self.nodes.iter().map(|n| n.stable_id.0.as_str()).collect();
        let sb: BTreeSet<&str> = other.nodes.iter().map(|n| n.stable_id.0.as_str()).collect();
        let added = sb.difference(&sa).count();
        let removed = sa.difference(&sb).count();
        GenerationDiffSummary {
            gen_a: self.generation,
            gen_b: other.generation,
            nodes_a: self.nodes.len(),
            nodes_b: other.nodes.len(),
            edges_a: self.outgoing_edges.len(),
            edges_b: other.outgoing_edges.len(),
            seal_changed: self.seal != other.seal,
            stable_nodes_added: added,
            stable_nodes_removed: removed,
        }
    }
}
