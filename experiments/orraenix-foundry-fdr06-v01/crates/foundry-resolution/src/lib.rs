pub mod cross_lang;
pub mod environment;
pub mod python;
pub mod rust;
pub mod scope;

use std::collections::BTreeMap;

use foundry_contract::{Digest, WorktreeId};
use foundry_syntax::{ExtractedFile, LanguageId};
use hashbrown::HashMap;
use serde::{Deserialize, Serialize};

pub use cross_lang::BuildProvenanceMap;
pub use environment::{ComputeEnvironmentKey, StableSymbolId, derive_stable_symbol_id};
pub use python::extract_python_resolution_unit;
pub use rust::extract_rust_resolution_unit;
pub use scope::{
    CodeEdgeKind, CodeNodeKind, CrossLangCue, CrossLangCueKind, RefIntent, ResolvedFileUnit,
    ResolvedNodeSpec, derive_module_path,
};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ResolvedGraphEdge {
    pub src_node_idx: u32,
    pub dst_node_idx: u32,
    pub kind: CodeEdgeKind,
    pub certainty: scope::EdgeCertainty,
    pub file_path: String,
    pub worktree_id: WorktreeId,
    pub content_blake3: Digest,
    pub start_byte: u32,
    pub end_byte: u32,
    pub reference_ord: u32,
    pub reason: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ResolvedGraphNode {
    pub node_idx: u32,
    pub stable_id: StableSymbolId,
    pub worktree_id: WorktreeId,
    pub repository_name: String,
    pub file_path: String,
    pub kind: CodeNodeKind,
    pub name: String,
    pub qualified_name: String,
    pub signature: String,
    pub start_byte: u32,
    pub end_byte: u32,
    pub is_public: bool,
    pub is_test: bool,
}

#[derive(Clone, Debug, Default)]
pub struct ResolutionStatistics {
    pub files: usize,
    pub nodes: usize,
    pub total_edges: usize,
    pub structurally_resolved: usize,
    pub syntax_observed: usize,
    pub candidates: usize,
    pub unresolved: usize,
    pub cross_language_edges: usize,
}

pub struct ResolvedWorkspaceGraph {
    pub nodes: Vec<ResolvedGraphNode>,
    pub edges: Vec<ResolvedGraphEdge>,
    pub stats: ResolutionStatistics,
}

pub fn extract_file_resolution_unit(
    worktree_id: &WorktreeId,
    repository_name: &str,
    file_path: &str,
    bytes: &[u8],
    ext: &ExtractedFile,
    content_blake3: Digest,
    env_digest: Digest,
) -> ResolvedFileUnit {
    match ext.language {
        LanguageId::Rust => extract_rust_resolution_unit(
            worktree_id,
            repository_name,
            file_path,
            bytes,
            ext,
            content_blake3,
            env_digest,
        ),
        LanguageId::Python => extract_python_resolution_unit(
            worktree_id,
            repository_name,
            file_path,
            bytes,
            ext,
            content_blake3,
            env_digest,
        ),
    }
}

/// Progressively resolves all references across `units` into typed graph nodes, edges, and witnesses.
pub fn resolve_workspace_graph(
    units: &[ResolvedFileUnit],
    build_provenance: &BuildProvenanceMap,
) -> ResolvedWorkspaceGraph {
    let mut ordered_indices: Vec<usize> = (0..units.len()).collect();
    ordered_indices.sort_by(|&a, &b| {
        units[a]
            .worktree_id
            .0
            .cmp(&units[b].worktree_id.0)
            .then_with(|| units[a].file_path.cmp(&units[b].file_path))
            .then_with(|| units[a].content_blake3.0.cmp(&units[b].content_blake3.0))
    });
    let units: Vec<&ResolvedFileUnit> = ordered_indices.iter().map(|&i| &units[i]).collect();

    let mut nodes = Vec::with_capacity(units.iter().map(|u| u.nodes.len()).sum::<usize>() + 64);
    let mut file_node_offsets: Vec<u32> = Vec::with_capacity(units.len());

    // Global symbol lookup indexes
    let mut by_qualified: HashMap<String, Vec<u32>> = HashMap::new();
    let mut by_type_method: HashMap<(String, String), Vec<u32>> = HashMap::new();
    let mut by_file_and_name: HashMap<(usize, String), u32> = HashMap::new();
    let mut by_short_name: HashMap<String, Vec<u32>> = HashMap::new();
    let mut by_trait_impl_methods: HashMap<(String, String), Vec<u32>> = HashMap::new();
    let mut class_bases: HashMap<String, Vec<String>> = HashMap::new();

    for (u_idx, u) in units.iter().enumerate() {
        let base_off = nodes.len() as u32;
        file_node_offsets.push(base_off);
        for spec in &u.nodes {
            let gidx = base_off + spec.local_idx;
            nodes.push(ResolvedGraphNode {
                node_idx: gidx,
                stable_id: spec.stable_id.clone(),
                worktree_id: u.worktree_id.clone(),
                repository_name: u.repository_name.clone(),
                file_path: u.file_path.clone(),
                kind: spec.kind,
                name: spec.name.clone(),
                qualified_name: spec.qualified_name.clone(),
                signature: spec.signature.clone(),
                start_byte: spec.start_byte,
                end_byte: spec.end_byte,
                is_public: spec.is_public,
                is_test: spec.is_test,
            });

            if spec.kind != CodeNodeKind::File {
                by_qualified
                    .entry(spec.qualified_name.clone())
                    .or_default()
                    .push(gidx);
                by_file_and_name.insert((u_idx, spec.name.clone()), gidx);
                by_short_name.entry(spec.name.clone()).or_default().push(gidx);
                if let Some(ct) = &spec.container_type {
                    by_type_method
                        .entry((ct.clone(), spec.name.clone()))
                        .or_default()
                        .push(gidx);
                }
                if spec.kind == CodeNodeKind::Class && !spec.base_classes.is_empty() {
                    class_bases.insert(spec.name.clone(), spec.base_classes.clone());
                }
            }
        }
        // Index trait impl methods (`impl Trait for Type` -> method name -> gidx)
        for spec in &u.nodes {
            if spec.kind == CodeNodeKind::Method
                && let Some(parent_l) = spec.parent_local_idx
                && let Some(parent_spec) = u.nodes.get(parent_l as usize)
                && let Some(tr) = &parent_spec.implemented_trait
            {
                let tr_short = tr.split('<').next().unwrap_or(tr).trim().to_owned();
                by_trait_impl_methods
                    .entry((tr_short, spec.name.clone()))
                    .or_default()
                    .push(base_off + spec.local_idx);
            }
        }
    }

    // Helper for virtual external / unresolved / binary / table nodes
    let mut virtual_nodes: BTreeMap<(u16, String), u32> = BTreeMap::new();
    let get_or_add_virtual = |nodes: &mut Vec<ResolvedGraphNode>,
                              map: &mut BTreeMap<(u16, String), u32>,
                              kind: CodeNodeKind,
                              name: &str,
                              wt: &WorktreeId,
                              repo: &str,
                              env_d: &Digest|
     -> u32 {
        let key = (kind as u16, name.to_owned());
        if let Some(&idx) = map.get(&key) {
            return idx;
        }
        let idx = nodes.len() as u32;
        nodes.push(ResolvedGraphNode {
            node_idx: idx,
            stable_id: crate::environment::derive_stable_symbol_id(
                wt,
                env_d,
                "<virtual>",
                name,
                kind as u16,
                name,
            ),
            worktree_id: wt.clone(),
            repository_name: repo.to_owned(),
            file_path: "<virtual>".into(),
            kind,
            name: name.to_owned(),
            qualified_name: name.to_owned(),
            signature: name.to_owned(),
            start_byte: 0,
            end_byte: 0,
            is_public: false,
            is_test: false,
        });
        map.insert(key, idx);
        idx
    };

    let mut edges = Vec::with_capacity(units.iter().map(|u| u.refs.len()).sum::<usize>() + 32);
    let mut stats = ResolutionStatistics::default();
    stats.files = units.len();

    // Collect CLI dispatches across files for verified binary provenance links (`drain.py` -> `orraenix-workspace.exe` -> `main.rs`)
    let mut cli_dispatch_targets: HashMap<(String, String), Vec<(u32, String, WorktreeId, Digest, u32, u32)>> = HashMap::new();
    for (u_idx, u) in units.iter().enumerate() {
        let base_off = file_node_offsets[u_idx];
        for cue in &u.cross_lang_cues {
            if cue.cue_kind == CrossLangCueKind::CliDispatch {
                let src_g = base_off + cue.src_local_idx;
                let crate_key = u.repository_name.to_ascii_lowercase();
                cli_dispatch_targets
                    .entry((crate_key, cue.target_name.clone()))
                    .or_default()
                    .push((
                        src_g,
                        u.file_path.clone(),
                        u.worktree_id.clone(),
                        u.content_blake3,
                        cue.start_byte,
                        cue.end_byte,
                    ));
                // Also register under `"*"` wildcard key if exact binary->crate check matches filename/path
                cli_dispatch_targets
                    .entry(("*".into(), cue.target_name.clone()))
                    .or_default()
                    .push((
                        src_g,
                        u.file_path.clone(),
                        u.worktree_id.clone(),
                        u.content_blake3,
                        cue.start_byte,
                        cue.end_byte,
                    ));
            }
        }
    }

    for (u_idx, u) in units.iter().enumerate() {
        let base_off = file_node_offsets[u_idx];
        for rf in &u.refs {
            let src_g = base_off + rf.src_local_idx;

            // Direct structural parent -> child containment
            if rf.edge_kind == CodeEdgeKind::Contains
                && let Some(local_str) = &rf.receiver_type_hint
                && let Ok(child_l) = local_str.parse::<u32>()
            {
                edges.push(ResolvedGraphEdge {
                    src_node_idx: src_g,
                    dst_node_idx: base_off + child_l,
                    kind: CodeEdgeKind::Contains,
                    certainty: scope::EdgeCertainty::StructurallyResolved,
                    file_path: u.file_path.clone(),
                    worktree_id: u.worktree_id.clone(),
                    content_blake3: u.content_blake3,
                    start_byte: rf.start_byte,
                    end_byte: rf.end_byte,
                    reference_ord: rf.occurrence_ord,
                    reason: "ast_containment".into(),
                });
                continue;
            }

            // Progressive call / type / import / inheritance resolution pipeline!
            let mut resolved_targets: Vec<(u32, CodeEdgeKind, scope::EdgeCertainty, &str)> = Vec::new();

            // 1. Inferred receiver type method (`engine.publish` or `self.validate` or `Session.drain` or Python MRO)
            if rf.edge_kind == CodeEdgeKind::Calls
                && let Some(rtype) = &rf.receiver_type_hint
            {
                let bare_rtype = rtype.split("::").last().unwrap_or(rtype).trim();
                if let Some(raw_cands) = by_type_method.get(&(bare_rtype.to_owned(), rf.target_name.clone())) {
                    let cands = narrow_candidates(raw_cands, &nodes, &u.worktree_id, &u.file_path);
                    if cands.len() == 1 {
                        resolved_targets.push((cands[0], CodeEdgeKind::Calls, scope::EdgeCertainty::StructurallyResolved, "receiver_type_unique"));
                    } else {
                        for &c in cands.iter().take(6) {
                            resolved_targets.push((c, CodeEdgeKind::MayCall, scope::EdgeCertainty::Candidate, "receiver_type_multi"));
                        }
                    }
                } else if u.language == LanguageId::Python {
                    // Traverse Python declared superclasses (MRO approximation)
                    if let Some(bases) = class_bases.get(bare_rtype) {
                        for base in bases {
                            if let Some(raw_cands) = by_type_method.get(&(base.clone(), rf.target_name.clone())) {
                                let cands = narrow_candidates(raw_cands, &nodes, &u.worktree_id, &u.file_path);
                                for &c in cands.iter().take(4) {
                                    resolved_targets.push((c, CodeEdgeKind::MayCall, scope::EdgeCertainty::StructurallyResolved, "python_base_class_mro"));
                                }
                            }
                        }
                    }
                }
            }

            // 2. Qualified path or `use` import alias lookup (`Session::open` or `alias(args)`)
            if resolved_targets.is_empty() {
                let mut q_variants = Vec::new();
                if let Some(re) = &rf.receiver_expr
                    && !re.is_empty()
                    && re != "self"
                    && re != "Self"
                {
                    q_variants.push(format!("{re}::{}", rf.target_name));
                    q_variants.push(format!("{re}.{}", rf.target_name));
                }
                if let Some(imported) = u.imports.get(&rf.target_name) {
                    q_variants.push(imported.clone());
                }
                q_variants.push(rf.target_name.clone());

                for qv in q_variants {
                    if let Some(raw_cands) = by_qualified.get(&qv) {
                        let cands = narrow_candidates(raw_cands, &nodes, &u.worktree_id, &u.file_path);
                        if cands.len() == 1 {
                            resolved_targets.push((cands[0], rf.edge_kind, scope::EdgeCertainty::StructurallyResolved, "qualified_exact"));
                            break;
                        } else {
                            let ek = if rf.edge_kind == CodeEdgeKind::Calls { CodeEdgeKind::MayCall } else { rf.edge_kind };
                            for &c in cands.iter().take(6) {
                                resolved_targets.push((c, ek, scope::EdgeCertainty::Candidate, "qualified_multi"));
                            }
                            break;
                        }
                    }
                }
            }

            // 3. Same-file lexical definition (`validate()` / helper in same file)
            if resolved_targets.is_empty()
                && let Some(&same_file_g) = by_file_and_name.get(&(u_idx, rf.target_name.clone()))
            {
                resolved_targets.push((same_file_g, rf.edge_kind, scope::EdgeCertainty::StructurallyResolved, "same_file_scope"));
            }

            // 4. Trait implementation candidates (`trait_method`) or unique workspace short-name fallback
            if resolved_targets.is_empty() {
                if let Some(raw_cands) = by_short_name.get(&rf.target_name) {
                    let cands = narrow_candidates(raw_cands, &nodes, &u.worktree_id, &u.file_path);
                    if cands.len() == 1 {
                        resolved_targets.push((cands[0], rf.edge_kind, scope::EdgeCertainty::StructurallyResolved, "workspace_unique_name"));
                    } else if cands.len() <= 6 {
                        let ek = if rf.edge_kind == CodeEdgeKind::Calls { CodeEdgeKind::MayCall } else { rf.edge_kind };
                        for c in cands {
                            resolved_targets.push((c, ek, scope::EdgeCertainty::Candidate, "short_name_candidates"));
                        }
                    }
                }
            }

            // 5. Explicitly preserve unresolved or external dependency references without fabricating resolution!
            if resolved_targets.is_empty() {
                let (vkind, cert, reason) = if rf.edge_kind == CodeEdgeKind::Imports {
                    (CodeNodeKind::ExternalDep, scope::EdgeCertainty::SyntaxObserved, "external_import")
                } else {
                    (CodeNodeKind::UnresolvedRef, scope::EdgeCertainty::Unresolved, "unresolved_reference")
                };
                let vid = get_or_add_virtual(
                    &mut nodes,
                    &mut virtual_nodes,
                    vkind,
                    &rf.target_name,
                    &u.worktree_id,
                    &u.repository_name,
                    &u.env_digest,
                );
                resolved_targets.push((vid, rf.edge_kind, cert, reason));
            }

            for (dst_g, ek, cert, reason) in resolved_targets {
                edges.push(ResolvedGraphEdge {
                    src_node_idx: src_g,
                    dst_node_idx: dst_g,
                    kind: ek,
                    certainty: cert,
                    file_path: u.file_path.clone(),
                    worktree_id: u.worktree_id.clone(),
                    content_blake3: u.content_blake3,
                    start_byte: rf.start_byte,
                    end_byte: rf.end_byte,
                    reference_ord: rf.occurrence_ord,
                    reason: reason.to_owned(),
                });
            }
        }

        // Process Cross-Language cues (Process launches & SQLite/Store table accesses)
        for (c_ord, cue) in u.cross_lang_cues.iter().enumerate() {
            let src_g = base_off + cue.src_local_idx;
            match cue.cue_kind {
                CrossLangCueKind::ProcessLaunch => {
                    let bin_id = get_or_add_virtual(
                        &mut nodes,
                        &mut virtual_nodes,
                        CodeNodeKind::ProcessBinary,
                        &cue.target_name,
                        &u.worktree_id,
                        &u.repository_name,
                        &u.env_digest,
                    );
                    edges.push(ResolvedGraphEdge {
                        src_node_idx: src_g,
                        dst_node_idx: bin_id,
                        kind: CodeEdgeKind::Launches,
                        certainty: scope::EdgeCertainty::SyntaxObserved,
                        file_path: u.file_path.clone(),
                        worktree_id: u.worktree_id.clone(),
                        content_blake3: u.content_blake3,
                        start_byte: cue.start_byte,
                        end_byte: cue.end_byte,
                        reference_ord: 900_000 + c_ord as u32,
                        reason: "subprocess_launch".into(),
                    });
                    stats.cross_language_edges += 1;

                    // Connect ProcessBinary -> CLI Rust dispatcher ONLY when build provenance justifies it (else Candidate!)
                    if let Some(sub) = &cue.subcommand {
                        let bin_low = cue.target_name.to_ascii_lowercase();
                        let (verified_crate, cert, reason) = if let Some(crate_hint) = build_provenance.binary_to_crate.get(&bin_low) {
                            (crate_hint.to_ascii_lowercase(), scope::EdgeCertainty::StructurallyResolved, "verified_build_manifest_cli_dispatch")
                        } else {
                            ("*".to_owned(), scope::EdgeCertainty::Candidate, "build_provenance_required_for_binary")
                        };
                        let disp_opt = cli_dispatch_targets
                            .get(&(verified_crate, sub.clone()))
                            .or_else(|| cli_dispatch_targets.get(&("*".into(), sub.clone())));
                        if let Some(disps) = disp_opt {
                            for (dst_cli_g, dst_fp, dst_wt, dst_b3, dsb, deb) in disps {
                                edges.push(ResolvedGraphEdge {
                                    src_node_idx: bin_id,
                                    dst_node_idx: *dst_cli_g,
                                    kind: CodeEdgeKind::Calls,
                                    certainty: cert,
                                    file_path: dst_fp.clone(),
                                    worktree_id: dst_wt.clone(),
                                    content_blake3: *dst_b3,
                                    start_byte: *dsb,
                                    end_byte: *deb,
                                    reference_ord: 950_000 + c_ord as u32,
                                    reason: reason.to_owned(),
                                });
                                stats.cross_language_edges += 1;
                            }
                        }
                    }
                }
                CrossLangCueKind::StoreTableAccess => {
                    let tbl_id = get_or_add_virtual(
                        &mut nodes,
                        &mut virtual_nodes,
                        CodeNodeKind::DatabaseTable,
                        &cue.target_name,
                        &u.worktree_id,
                        &u.repository_name,
                        &u.env_digest,
                    );
                    edges.push(ResolvedGraphEdge {
                        src_node_idx: src_g,
                        dst_node_idx: tbl_id,
                        kind: CodeEdgeKind::AccessesStore,
                        certainty: scope::EdgeCertainty::SyntaxObserved,
                        file_path: u.file_path.clone(),
                        worktree_id: u.worktree_id.clone(),
                        content_blake3: u.content_blake3,
                        start_byte: cue.start_byte,
                        end_byte: cue.end_byte,
                        reference_ord: 980_000 + c_ord as u32,
                        reason: "sqlite_table_access".into(),
                    });
                    stats.cross_language_edges += 1;
                }
                CrossLangCueKind::CliDispatch => {}
            }
        }
    }

    stats.nodes = nodes.len();
    stats.total_edges = edges.len();
    for e in &edges {
        match e.certainty {
            scope::EdgeCertainty::StructurallyResolved => stats.structurally_resolved += 1,
            scope::EdgeCertainty::SyntaxObserved => stats.syntax_observed += 1,
            scope::EdgeCertainty::Candidate => stats.candidates += 1,
            scope::EdgeCertainty::Unresolved => stats.unresolved += 1,
            _ => {}
        }
    }

    ResolvedWorkspaceGraph { nodes, edges, stats }
}

fn crate_prefix(fp: &str) -> &str {
    if let Some((pre, _)) = fp.split_once("/src/") {
        pre
    } else if let Some((pre, _)) = fp.split_once("/tests/") {
        pre
    } else if let Some((pre, _)) = fp.rsplit_once('/') {
        pre
    } else {
        ""
    }
}

fn narrow_candidates(
    raw: &[u32],
    nodes: &[ResolvedGraphNode],
    caller_wt: &WorktreeId,
    caller_fp: &str,
) -> Vec<u32> {
    if raw.len() <= 1 {
        return raw.to_vec();
    }
    let caller_pkg = crate_prefix(caller_fp);
    let same_pkg: Vec<u32> = raw
        .iter()
        .copied()
        .filter(|&nid| {
            let n = &nodes[nid as usize];
            n.worktree_id == *caller_wt && crate_prefix(&n.file_path) == caller_pkg
        })
        .collect();
    if !same_pkg.is_empty() {
        return same_pkg;
    }
    let same_wt: Vec<u32> = raw
        .iter()
        .copied()
        .filter(|&nid| nodes[nid as usize].worktree_id == *caller_wt)
        .collect();
    if !same_wt.is_empty() {
        same_wt
    } else {
        raw.to_vec()
    }
}
