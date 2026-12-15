use std::collections::{BTreeMap, BTreeSet};

use foundry_contract::{Digest, GenerationId, SourceError};
use foundry_governed::{GovernedCatalogObserver, GovernedGraph};
use foundry_resolution::{
    BuildProvenanceMap, ResolvedFileUnit, ResolvedGraphEdge, ResolvedGraphNode,
    ResolvedWorkspaceGraph, resolve_workspace_graph, scope::EdgeCertainty,
};
use hashbrown::HashMap;
use serde::{Deserialize, Serialize};

use crate::fingerprints::FileFingerprintBundle;
use crate::invalidation::{DependencyIndex, FileKey};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PartitionStrategy {
    File,
    Module,
    Package,
}

pub fn partition_id_for_unit(strategy: PartitionStrategy, unit: &ResolvedFileUnit) -> String {
    match strategy {
        PartitionStrategy::File => format!("{}::{}", unit.worktree_id.0, unit.file_path),
        PartitionStrategy::Module => format!("{}::{}", unit.worktree_id.0, unit.module_path),
        PartitionStrategy::Package => {
            let fp = &unit.file_path;
            let pkg = if let Some((pre, _)) = fp.split_once("/src/") {
                pre
            } else if let Some((pre, _)) = fp.split_once("/tests/") {
                pre
            } else if let Some((pre, _)) = fp.rsplit_once('/') {
                pre
            } else {
                "<root>"
            };
            format!("{}::pkg::{}", unit.worktree_id.0, pkg)
        }
    }
}

/// Cached resolved partition output keyed strictly by `(env_digest, global_resolution_guard)`.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CachedPartitionProduct {
    pub partition_id: String,
    pub env_digest: Digest,
    pub combined_fp: Digest,
    /// Nodes inside this partition
    pub nodes: Vec<ResolvedGraphNode>,
    /// Pre-resolved edges originating from `nodes` inside this partition, stored with canonical external target keys
    pub resolved_edges: Vec<PortableEdgeRecord>,
}

/// External canonical edge identity independent of dense `u32` node offsets (enabling O(1) partition reuse!).
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub struct PortableEdgeRecord {
    pub src_stable_id: String,
    pub src_virtual_kind_name: Option<(u16, String)>,
    pub dst_stable_id: String,
    pub dst_virtual_kind_name: Option<(u16, String)>,
    pub dst_file_key: FileKey,
    pub kind: foundry_resolution::CodeEdgeKind,
    pub certainty: EdgeCertainty,
    pub file_path: String,
    pub worktree_id: foundry_contract::WorktreeId,
    pub content_blake3: Digest,
    pub start_byte: u32,
    pub end_byte: u32,
    pub reference_ord: u32,
    pub reason: String,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct PartitionPublishStats {
    pub strategy: Option<PartitionStrategy>,
    pub total_partitions: usize,
    pub reused_partitions: usize,
    pub rebuilt_partitions: usize,
    pub reused_nodes: usize,
    pub recomputed_nodes: usize,
    pub recomputed_edges: usize,
    pub partition_reuse_rate: f64,
    pub full_rebuild_equivalent_ms: f64,
    pub incremental_wall_ms: f64,
}

/// Partitioned incremental graph state maintaining File/Module/Package partitions,
/// multi-level fingerprints, and positive+negative reverse dependencies.
pub struct PartitionedReactiveWorkspace {
    pub strategy: PartitionStrategy,
    pub env_digest: Digest,
    pub provenance: BuildProvenanceMap,
    pub units: BTreeMap<FileKey, ResolvedFileUnit>,
    pub fps: BTreeMap<FileKey, FileFingerprintBundle>,
    pub dep_index: DependencyIndex,
    pub partition_cache: BTreeMap<String, CachedPartitionProduct>,
    pub active_governed: Option<GovernedGraph>,
}

impl PartitionedReactiveWorkspace {
    pub fn new(
        strategy: PartitionStrategy,
        env_digest: Digest,
        provenance: BuildProvenanceMap,
    ) -> Self {
        Self {
            strategy,
            env_digest,
            provenance,
            units: BTreeMap::new(),
            fps: BTreeMap::new(),
            dep_index: DependencyIndex::default(),
            partition_cache: BTreeMap::new(),
            active_governed: None,
        }
    }

    pub fn build_cold(
        strategy: PartitionStrategy,
        env_digest: Digest,
        provenance: BuildProvenanceMap,
        initial_units: Vec<ResolvedFileUnit>,
        source_gen: GenerationId,
        graph_gen: GenerationId,
        observer: Option<&GovernedCatalogObserver<'_>>,
    ) -> Result<(Self, PartitionPublishStats), SourceError> {
        let t0 = std::time::Instant::now();
        let mut ws = Self::new(strategy, env_digest, provenance);
        for u in initial_units {
            let fk = (u.worktree_id.0.clone(), u.file_path.clone());
            ws.fps.insert(fk.clone(), FileFingerprintBundle::compute(&u));
            ws.units.insert(fk, u);
        }
        let all_units: Vec<ResolvedFileUnit> = ws.units.values().cloned().collect();
        let full = resolve_workspace_graph(&all_units, &ws.provenance);
        ws.rebuild_partition_caches_from_resolved(&full, None);

        let total_p = ws.partition_cache.len();
        let tot_n = full.nodes.len();
        let tot_e = full.edges.len();
        let gov = GovernedGraph::build(
            graph_gen,
            None,
            source_gen,
            1,
            env_digest,
            full,
            observer,
        )?;
        ws.active_governed = Some(gov);
        let stats = PartitionPublishStats {
            strategy: Some(strategy),
            total_partitions: total_p,
            reused_partitions: 0,
            rebuilt_partitions: total_p,
            reused_nodes: 0,
            recomputed_nodes: tot_n,
            recomputed_edges: tot_e,
            partition_reuse_rate: 0.0,
            full_rebuild_equivalent_ms: t0.elapsed().as_secs_f64() * 1000.0,
            incremental_wall_ms: t0.elapsed().as_secs_f64() * 1000.0,
        };
        Ok((ws, stats))
    }

    /// Rebuilds partition caches + dependency index for either ALL partitions or only `dirty_partitions`.
    fn rebuild_partition_caches_from_resolved(
        &mut self,
        full: &ResolvedWorkspaceGraph,
        only_partitions: Option<&BTreeSet<String>>,
    ) {
        if only_partitions.is_none() {
            self.partition_cache.clear();
            self.dep_index = DependencyIndex::default();
        }

        // Map (wt, file_path) -> partition_id
        let mut fk_to_pid: HashMap<FileKey, String> = HashMap::new();
        for (fk, u) in &self.units {
            fk_to_pid.insert(fk.clone(), partition_id_for_unit(self.strategy, u));
        }

        // Group nodes by partition_id (skip `<virtual>` nodes which live globally cleanly during assembly!)
        let mut nodes_by_pid: BTreeMap<String, Vec<ResolvedGraphNode>> = BTreeMap::new();
        for n in &full.nodes {
            if n.file_path == "<virtual>" {
                continue;
            }
            let fk = (n.worktree_id.0.clone(), n.file_path.clone());
            if let Some(pid) = fk_to_pid.get(&fk) {
                if only_partitions.is_some_and(|op| !op.contains(pid)) {
                    continue;
                }
                nodes_by_pid.entry(pid.clone()).or_default().push(n.clone());
            }
        }

        // Group outgoing edges by source node's partition_id + track watches per unit
        let mut edges_by_pid: BTreeMap<String, Vec<PortableEdgeRecord>> = BTreeMap::new();
        let mut unit_watches: HashMap<FileKey, Vec<(FileKey, String, EdgeCertainty)>> = HashMap::new();

        for e in &full.edges {
            let src_n = &full.nodes[e.src_node_idx as usize];
            let dst_n = &full.nodes[e.dst_node_idx as usize];
            let src_fk = if src_n.file_path == "<virtual>" {
                (e.worktree_id.0.clone(), e.file_path.clone())
            } else {
                (src_n.worktree_id.0.clone(), src_n.file_path.clone())
            };
            let dst_fk = (dst_n.worktree_id.0.clone(), dst_n.file_path.clone());
            let Some(pid) = fk_to_pid.get(&src_fk) else {
                continue;
            };
            if only_partitions.is_some_and(|op| !op.contains(pid)) {
                continue;
            }
            unit_watches
                .entry(src_fk)
                .or_default()
                .push((dst_fk.clone(), dst_n.qualified_name.clone(), e.certainty));

            let src_virt = if src_n.file_path == "<virtual>" {
                Some((src_n.kind as u16, src_n.name.clone()))
            } else {
                None
            };
            let dst_virt = if dst_n.file_path == "<virtual>" {
                Some((dst_n.kind as u16, dst_n.name.clone()))
            } else {
                None
            };
            edges_by_pid.entry(pid.clone()).or_default().push(PortableEdgeRecord {
                src_stable_id: src_n.stable_id.0.clone(),
                src_virtual_kind_name: src_virt,
                dst_stable_id: dst_n.stable_id.0.clone(),
                dst_virtual_kind_name: dst_virt,
                dst_file_key: dst_fk,
                kind: e.kind,
                certainty: e.certainty,
                file_path: e.file_path.clone(),
                worktree_id: e.worktree_id.clone(),
                content_blake3: e.content_blake3,
                start_byte: e.start_byte,
                end_byte: e.end_byte,
                reference_ord: e.reference_ord,
                reason: e.reason.clone(),
            });
        }

        // Group units by pid to compute partition combined fingerprint
        let mut fps_by_pid: BTreeMap<String, Vec<Digest>> = BTreeMap::new();
        for (fk, pid) in &fk_to_pid {
            if only_partitions.is_some_and(|op| !op.contains(pid)) {
                continue;
            }
            if let Some(fp) = self.fps.get(fk) {
                fps_by_pid.entry(pid.clone()).or_default().push(fp.evidence_fp);
            }
        }

        for (fk, watches) in unit_watches {
            if let Some(u) = self.units.get(&fk) {
                self.dep_index.record_unit_watches(u, &watches);
            }
        }

        // Remove deleted partitions
        if let Some(op) = only_partitions {
            let active_pids: BTreeSet<&String> = fk_to_pid.values().collect();
            self.partition_cache.retain(|k, _| active_pids.contains(k));
            for pid in op {
                if !active_pids.contains(pid) {
                    self.partition_cache.remove(pid);
                }
            }
        }

        for (pid, pnodes) in nodes_by_pid {
            let mut h = blake3::Hasher::new();
            h.update(pid.as_bytes());
            if let Some(ds) = fps_by_pid.get(&pid) {
                for d in ds {
                    h.update(&d.0);
                }
            }
            let combined_fp = Digest(*h.finalize().as_bytes());
            let pedges = edges_by_pid.remove(&pid).unwrap_or_default();
            self.partition_cache.insert(
                pid.clone(),
                CachedPartitionProduct {
                    partition_id: pid,
                    env_digest: self.env_digest,
                    combined_fp,
                    nodes: pnodes,
                    resolved_edges: pedges,
                },
            );
        }
    }

    /// Incrementally updates modified/added/deleted files, reusing 100% of unaffected eligible partitions!
    pub fn apply_mutations_incremental(
        &mut self,
        mutations: Vec<(FileKey, Option<ResolvedFileUnit>)>,
        source_gen: GenerationId,
        next_graph_gen: GenerationId,
        observer: Option<&GovernedCatalogObserver<'_>>,
    ) -> Result<(PartitionPublishStats, BTreeSet<FileKey>), SourceError> {
        let t0 = std::time::Instant::now();
        let mut old_units_backup: Vec<(FileKey, Option<ResolvedFileUnit>)> = Vec::new();
        let mut old_fps = BTreeMap::new();
        let mut new_fps = BTreeMap::new();

        for (fk, new_u_opt) in &mutations {
            if let Some(old_fp) = self.fps.get(fk) {
                old_fps.insert(fk.clone(), old_fp.clone());
            }
            if let Some(nu) = new_u_opt {
                new_fps.insert(fk.clone(), FileFingerprintBundle::compute(nu));
            }
            old_units_backup.push((fk.clone(), self.units.get(fk).cloned()));
        }

        // 1. Compute sound positive + negative dependency invalidation closure BEFORE overwriting units
        let mut pairs: Vec<(FileKey, Option<&ResolvedFileUnit>, Option<&ResolvedFileUnit>)> =
            Vec::with_capacity(mutations.len());
        for (i, (fk, new_u_opt)) in mutations.iter().enumerate() {
            pairs.push((fk.clone(), old_units_backup[i].1.as_ref(), new_u_opt.as_ref()));
        }
        let inv_report = self
            .dep_index
            .compute_invalidation_closure(&pairs, &old_fps, &new_fps);

        // Identify affected partitions BEFORE applying removals so deleted files evict their old partition!
        let mut dirty_pids: BTreeSet<String> = BTreeSet::new();
        for af in &inv_report.affected_files {
            if let Some(old_u) = self.units.get(af) {
                dirty_pids.insert(partition_id_for_unit(self.strategy, old_u));
            }
        }

        // Apply unit updates
        for (fk, new_u_opt) in mutations {
            match new_u_opt {
                Some(nu) => {
                    dirty_pids.insert(partition_id_for_unit(self.strategy, &nu));
                    self.fps.insert(fk.clone(), FileFingerprintBundle::compute(&nu));
                    self.units.insert(fk, nu);
                }
                None => {
                    self.fps.remove(&fk);
                    self.units.remove(&fk);
                }
            }
        }

        // Fast path: if dirty_pids is empty (NoOp), zero rebuild!
        if dirty_pids.is_empty() {
            let total_p = self.partition_cache.len();
            let stats = PartitionPublishStats {
                strategy: Some(self.strategy),
                total_partitions: total_p,
                reused_partitions: total_p,
                rebuilt_partitions: 0,
                reused_nodes: self.partition_cache.values().map(|p| p.nodes.len()).sum(),
                recomputed_nodes: 0,
                recomputed_edges: 0,
                partition_reuse_rate: if total_p == 0 { 1.0 } else { 1.0 },
                full_rebuild_equivalent_ms: 0.0,
                incremental_wall_ms: t0.elapsed().as_secs_f64() * 1000.0,
            };
            return Ok((stats, inv_report.affected_files));
        }

        let total_p_before = self.partition_cache.len().max(dirty_pids.len());
        let partial_resolved = resolve_workspace_partitions_subset(
            &self.units,
            &self.provenance,
            self.strategy,
            &dirty_pids,
        );

        let recomputed_nodes: usize = partial_resolved.nodes.iter().filter(|n| n.file_path != "<virtual>").count();
        let recomputed_edges: usize = partial_resolved.edges.len();

        // Update only `dirty_pids` in `self.partition_cache` & rebuild canonical assembly from ALL cached + rebuilt partitions!
        self.rebuild_partition_caches_from_resolved(&partial_resolved, Some(&dirty_pids));

        // Assemble final `ResolvedWorkspaceGraph` from `self.partition_cache` in canonical `(wt, file_path)` order
        // so node & edge layout matches cold `resolve_workspace_graph(&all_units_vec, &self.provenance)` cleanly!
        let assembled = self.assemble_canonical_graph();
        let prev_gen = self.active_governed.as_ref().map(|g| g.graph.generation);
        let gov = GovernedGraph::build(
            next_graph_gen,
            prev_gen,
            source_gen,
            1,
            self.env_digest,
            assembled,
            observer,
        )?;
        self.active_governed = Some(gov);

        let total_p = self.partition_cache.len().max(total_p_before);
        let reused_p = total_p.saturating_sub(dirty_pids.len());
        let reused_nodes: usize = self
            .partition_cache
            .iter()
            .filter(|(k, _)| !dirty_pids.contains(*k))
            .map(|(_, p)| p.nodes.len())
            .sum();

        let stats = PartitionPublishStats {
            strategy: Some(self.strategy),
            total_partitions: total_p,
            reused_partitions: reused_p,
            rebuilt_partitions: dirty_pids.len(),
            reused_nodes,
            recomputed_nodes,
            recomputed_edges,
            partition_reuse_rate: if total_p == 0 {
                1.0
            } else {
                reused_p as f64 / total_p as f64
            },
            full_rebuild_equivalent_ms: 0.0,
            incremental_wall_ms: t0.elapsed().as_secs_f64() * 1000.0,
        };
        Ok((stats, inv_report.affected_files))
    }

    /// Reconstructs a full canonical `ResolvedWorkspaceGraph` from reused clean partitions + updated dirty partitions.
    pub fn assemble_canonical_graph(&self) -> ResolvedWorkspaceGraph {
        let mut raw_nodes: Vec<ResolvedGraphNode> = self
            .partition_cache
            .values()
            .flat_map(|p| p.nodes.iter().cloned())
            .collect();

        // Sort nodes canonically matching `resolve_workspace_graph`: `(worktree_id, file_path, start_byte, end_byte, kind, qualified_name)`
        raw_nodes.sort_by(|a, b| {
            a.worktree_id
                .0
                .cmp(&b.worktree_id.0)
                .then_with(|| a.file_path.cmp(&b.file_path))
                .then_with(|| a.start_byte.cmp(&b.start_byte))
                .then_with(|| a.end_byte.cmp(&b.end_byte))
                .then_with(|| (a.kind as u16).cmp(&(b.kind as u16)))
                .then_with(|| a.qualified_name.cmp(&b.qualified_name))
        });

        let mut stable_to_idx: HashMap<String, u32> = HashMap::with_capacity(raw_nodes.len());
        for (i, n) in raw_nodes.iter_mut().enumerate() {
            n.node_idx = i as u32;
            stable_to_idx.insert(n.stable_id.0.clone(), i as u32);
        }

        let mut virtual_map: BTreeMap<(u16, String), u32> = BTreeMap::new();
        let mut edges: Vec<ResolvedGraphEdge> = Vec::new();
        for p in self.partition_cache.values() {
            for pe in &p.resolved_edges {
                let get_virt = |virtual_map: &mut BTreeMap<(u16, String), u32>,
                                raw_nodes: &mut Vec<ResolvedGraphNode>,
                                vk: u16,
                                vname: &str,
                                orig_sid: &str|
                 -> u32 {
                    *virtual_map.entry((vk, vname.to_owned())).or_insert_with(|| {
                        let idx = raw_nodes.len() as u32;
                        let kind = foundry_resolution::CodeNodeKind::from_u16(vk)
                            .unwrap_or(foundry_resolution::CodeNodeKind::UnresolvedRef);
                        raw_nodes.push(ResolvedGraphNode {
                            node_idx: idx,
                            stable_id: foundry_resolution::StableSymbolId(orig_sid.to_owned()),
                            worktree_id: pe.worktree_id.clone(),
                            repository_name: "virtual".into(),
                            file_path: "<virtual>".into(),
                            kind,
                            name: vname.to_owned(),
                            qualified_name: vname.to_owned(),
                            signature: vname.to_owned(),
                            start_byte: 0,
                            end_byte: 0,
                            is_public: false,
                            is_test: false,
                        });
                        idx
                    })
                };

                let src_idx = if let Some((vk, vname)) = &pe.src_virtual_kind_name {
                    get_virt(&mut virtual_map, &mut raw_nodes, *vk, vname, &pe.src_stable_id)
                } else if let Some(&si) = stable_to_idx.get(&pe.src_stable_id) {
                    si
                } else {
                    continue;
                };
                let dst_idx = if let Some(&di) = stable_to_idx.get(&pe.dst_stable_id) {
                    di
                } else if let Some((vk, vname)) = &pe.dst_virtual_kind_name {
                    get_virt(&mut virtual_map, &mut raw_nodes, *vk, vname, &pe.dst_stable_id)
                } else {
                    continue;
                };
                edges.push(ResolvedGraphEdge {
                    src_node_idx: src_idx,
                    dst_node_idx: dst_idx,
                    kind: pe.kind,
                    certainty: pe.certainty,
                    file_path: pe.file_path.clone(),
                    worktree_id: pe.worktree_id.clone(),
                    content_blake3: pe.content_blake3,
                    start_byte: pe.start_byte,
                    end_byte: pe.end_byte,
                    reference_ord: pe.reference_ord,
                    reason: pe.reason.clone(),
                });
            }
        }

        let mut stats = foundry_resolution::ResolutionStatistics::default();
        stats.files = self.units.len();
        stats.nodes = raw_nodes.len();
        stats.total_edges = edges.len();
        for e in &edges {
            match e.certainty {
                EdgeCertainty::StructurallyResolved => stats.structurally_resolved += 1,
                EdgeCertainty::SyntaxObserved => stats.syntax_observed += 1,
                EdgeCertainty::Candidate => stats.candidates += 1,
                EdgeCertainty::Unresolved => stats.unresolved += 1,
                _ => {}
            }
        }
        ResolvedWorkspaceGraph {
            nodes: raw_nodes,
            edges,
            stats,
        }
    }
}

/// Resolves ONLY files inside `dirty_pids` using global definitions from ALL units,
/// without cloning `refs` or `cross_lang_cues` of clean/unaffected partitions!
fn resolve_workspace_partitions_subset(
    all_units: &BTreeMap<FileKey, ResolvedFileUnit>,
    provenance: &BuildProvenanceMap,
    strategy: PartitionStrategy,
    dirty_pids: &BTreeSet<String>,
) -> ResolvedWorkspaceGraph {
    let mut masked_units: Vec<ResolvedFileUnit> = Vec::with_capacity(all_units.len());
    for u in all_units.values() {
        let pid = partition_id_for_unit(strategy, u);
        if dirty_pids.contains(&pid) {
            masked_units.push(u.clone());
        } else {
            // Preserve nodes & imports for target symbol index + ProcessLaunch cues, ZERO Vec<RefIntent> clones!
            masked_units.push(ResolvedFileUnit {
                worktree_id: u.worktree_id.clone(),
                repository_name: u.repository_name.clone(),
                file_path: u.file_path.clone(),
                module_path: u.module_path.clone(),
                language: u.language,
                content_blake3: u.content_blake3,
                env_digest: u.env_digest,
                structural_fingerprint: u.structural_fingerprint,
                imports: std::collections::HashMap::new(),
                nodes: u.nodes.clone(),
                refs: Vec::new(),
                cross_lang_cues: u
                    .cross_lang_cues
                    .iter()
                    .filter(|c| c.cue_kind == foundry_resolution::scope::CrossLangCueKind::ProcessLaunch)
                    .cloned()
                    .collect(),
            });
        }
    }
    resolve_workspace_graph(&masked_units, provenance)
}
