use std::collections::{BTreeMap, BTreeSet, VecDeque};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use foundry_archaeology::ArchaeologyIndex;
use foundry_context::{
    BUDGET_DISCOVERY, BUDGET_GRAPH, BUDGET_OVERVIEW, BUDGET_PACKET, BUDGET_PEEK, BUDGET_READ,
    BUDGET_SEARCH, CanonicalSourceHandle, bounded_utf8_excerpt, clamp_budget, pack_within_budget,
    packet_envelope,
};
use foundry_contract::{Digest, WorktreeId};
use foundry_genesis::GenesisExecutionMode;
use foundry_maintenance::{
    DeterministicEmbedBackend, EmbedBackend, MaintenanceSupervisor, ResourceEnvelopeConfig,
    parse_file_for_maintenance,
};
use foundry_publication::{GenerationCoordinator, PublicationFaultPoint};
use foundry_resolution::{CodeEdgeKind, scope::EdgeCertainty};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::governance::{FoundryCapability, FoundryPrincipal, GovernanceEngine};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AdmittedRepoSpec {
    pub group: String, // "clean-rust", "ORRÆA", "Phoenix", "Standalone projects"
    pub repo_name: String,
    pub worktree_name: String,
    pub root_path: PathBuf,
    pub branch: String,
    pub revision: String,
    pub max_files: usize,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DesktopMaintenanceState {
    Current,
    Updating,
    Degraded,
    Offline,
    Recovering,
    Restricted,
    Stale,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct IndexedFileMeta {
    pub repo: String,
    pub group: String,
    pub worktree: String,
    pub branch: String,
    pub revision: String,
    pub rel_path: String,
    pub abs_path: PathBuf,
    pub language: String,
    pub working_state: String, // "committed", "modified", "untracked"
    pub blake3_hex: String,
    pub byte_len: usize,
}

/// Shared Foundry serving authority backed by ONE `GenerationCoordinator` (FDR-09), ONE
/// `MaintenanceSupervisor` + `ArchaeologyIndex` (FDR-08) + `GovernanceEngine` (10-06).
pub struct FoundryAuthorityEngine {
    pub coord: GenerationCoordinator,
    pub supervisor: MaintenanceSupervisor,
    pub backend: DeterministicEmbedBackend,
    pub archaeology: ArchaeologyIndex,
    pub governance: GovernanceEngine,
    pub repos: BTreeMap<String, AdmittedRepoSpec>,
    pub file_meta: BTreeMap<String, IndexedFileMeta>,
    pub virtual_to_repo: BTreeMap<String, String>,
    pub paused: bool,
    pub recovering: bool,
    pub offline: bool,
    pub total_queries: u64,
}

impl FoundryAuthorityEngine {
    pub fn open_with_roots(
        state_root: impl AsRef<Path>,
        specs: Vec<AdmittedRepoSpec>,
    ) -> Result<Self, String> {
        let state_dir = state_root.as_ref().to_path_buf();
        fs::create_dir_all(&state_dir).map_err(|e| e.to_string())?;
        let sup_dir = state_dir.join("supervisor");
        let pub_dir = state_dir.join("publication");

        let supervisor = MaintenanceSupervisor::open(&sup_dir, ResourceEnvelopeConfig::default())?;
        let coord = GenerationCoordinator::initialize_empty(
            &pub_dir,
            WorktreeId("wt-shared-authority".into()),
            "orraenix-foundry",
            4096,
        )?;
        let backend = DeterministicEmbedBackend::new(256, true);
        let archaeology = ArchaeologyIndex::load_default_estate();
        let governance = GovernanceEngine::default();

        let mut engine = Self {
            coord,
            supervisor,
            backend,
            archaeology,
            governance,
            repos: BTreeMap::new(),
            file_meta: BTreeMap::new(),
            virtual_to_repo: BTreeMap::new(),
            paused: false,
            recovering: false,
            offline: false,
            total_queries: 0,
        };

        for spec in specs {
            engine.admit_repo(spec)?;
        }
        let _ = engine.coord.publish_coherent_cohort(PublicationFaultPoint::None)?;
        Ok(engine)
    }

    pub fn admit_repo(&mut self, spec: AdmittedRepoSpec) -> Result<usize, String> {
        self.repos.insert(spec.repo_name.clone(), spec.clone());
        if !spec.root_path.exists() {
            return Ok(0);
        }
        let mut collected = Vec::new();
        collect_repo_sources(&spec.root_path, &spec.root_path, &mut collected, spec.max_files);
        let mut count = 0usize;
        for (rel, abs, bytes) in collected {
            if GovernanceEngine::is_protected_path(&rel) {
                continue;
            }
            let vpath = format!("{}::{}", spec.repo_name, rel);
            let dig = Digest::from_blake3(&bytes);
            let lang = if rel.ends_with(".py") || rel.ends_with(".pyi") {
                "python"
            } else {
                "rust"
            };
            self.virtual_to_repo.insert(vpath.clone(), spec.repo_name.clone());
            self.file_meta.insert(
                vpath.clone(),
                IndexedFileMeta {
                    repo: spec.repo_name.clone(),
                    group: spec.group.clone(),
                    worktree: spec.worktree_name.clone(),
                    branch: spec.branch.clone(),
                    revision: spec.revision.clone(),
                    rel_path: rel,
                    abs_path: abs,
                    language: lang.to_owned(),
                    working_state: "committed".to_owned(),
                    blake3_hex: dig.to_hex(),
                    byte_len: bytes.len(),
                },
            );
            let _ = self.coord.apply_file_change(&vpath, Some(bytes), false, &mut self.backend, None);
            count += 1;
        }
        Ok(count)
    }

    /// Simulates or applies an incremental file change through the single shared FDR-09 coordinator.
    pub fn apply_source_update(
        &mut self,
        repo: &str,
        rel_path: &str,
        new_bytes: Option<Vec<u8>>,
        working_state: &str,
    ) -> Result<Value, String> {
        let spec = self
            .repos
            .get(repo)
            .cloned()
            .ok_or_else(|| format!("unknown repository '{repo}'"))?;
        if GovernanceEngine::is_protected_path(rel_path) {
            return Err(format!("protected credential/custody path rejected: {rel_path}"));
        }
        let vpath = format!("{repo}::{rel_path}");
        let lang = if rel_path.ends_with(".py") || rel_path.ends_with(".pyi") {
            "python"
        } else {
            "rust"
        };
        if let Some(ref b) = new_bytes {
            let dig = Digest::from_blake3(b);
            self.virtual_to_repo.insert(vpath.clone(), repo.to_owned());
            self.file_meta.insert(
                vpath.clone(),
                IndexedFileMeta {
                    repo: repo.to_owned(),
                    group: spec.group,
                    worktree: spec.worktree_name,
                    branch: spec.branch,
                    revision: spec.revision,
                    rel_path: rel_path.to_owned(),
                    abs_path: spec.root_path.join(rel_path),
                    language: lang.to_owned(),
                    working_state: working_state.to_owned(),
                    blake3_hex: dig.to_hex(),
                    byte_len: b.len(),
                },
            );
        } else {
            self.file_meta.remove(&vpath);
        }
        let sum = self.coord.apply_file_change(
            &vpath,
            new_bytes,
            false,
            &mut self.backend,
            Some(&mut self.supervisor),
        )?;
        let ptr = self.coord.publish_coherent_cohort(PublicationFaultPoint::None)?;
        Ok(json!({
            "virtual_path": vpath,
            "change_class": sum.change_class,
            "chrysalis_updated": sum.chrysalis_updated,
            "genesis_updated": sum.genesis_updated,
            "e1_reembedded_units": sum.e1_reembedded_units,
            "pharos_partitions_reused": sum.pharos_partitions_reused,
            "pharos_partitions_rebuilt": sum.pharos_partitions_rebuilt,
            "cohort_id": ptr.cohort_id,
            "source_gen": ptr.source_gen,
        }))
    }

    pub fn maintenance_state(&self, principal: FoundryPrincipal) -> DesktopMaintenanceState {
        if principal == FoundryPrincipal::Unknown {
            return DesktopMaintenanceState::Restricted;
        }
        if self.offline {
            return DesktopMaintenanceState::Offline;
        }
        if self.recovering {
            return DesktopMaintenanceState::Recovering;
        }
        let snap = self.coord.health_snapshot(Some(&self.supervisor));
        if snap.degraded_semantic_coverage {
            DesktopMaintenanceState::Degraded
        } else if self.paused && snap.generation_lag > 0 {
            DesktopMaintenanceState::Stale
        } else if snap.queues.journal_pending > 0 || snap.queues.scheduler_pending > 0 {
            DesktopMaintenanceState::Updating
        } else {
            DesktopMaintenanceState::Current
        }
    }

    pub fn dispatch_tool(
        &mut self,
        principal: FoundryPrincipal,
        tool: &str,
        args: &Value,
    ) -> Result<Value, String> {
        self.total_queries += 1;
        if principal == FoundryPrincipal::Unknown {
            return Err("access denied: unknown principal rejected".into());
        }
        let max_bytes = args.get("max_bytes").and_then(Value::as_u64).map(|v| v as usize);
        let offset = args.get("offset").and_then(Value::as_u64).unwrap_or(0) as usize;
        let include_uncommitted = args
            .get("scope")
            .and_then(|s| s.get("include_uncommitted"))
            .and_then(Value::as_bool)
            .unwrap_or(true);

        match tool {
            "codebase_discover" => {
                self.governance.has_capability(principal, FoundryCapability::DiscoverRepo)
                    .then_some(())
                    .ok_or_else(|| "missing DiscoverRepo capability".to_owned())?;
                let mut items = Vec::new();
                for (name, spec) in &self.repos {
                    if !self.governance.can_access_repo(principal, name) {
                        continue;
                    }
                    let file_cnt = self.file_meta.values().filter(|m| m.repo == *name).count();
                    let mod_cnt = self.file_meta.values().filter(|m| m.repo == *name && m.working_state != "committed").count();
                    items.push(json!({
                        "group": spec.group,
                        "repository": name,
                        "worktree": spec.worktree_name,
                        "branch": spec.branch,
                        "revision": spec.revision,
                        "files": file_cnt,
                        "modified_or_untracked": mod_cnt,
                        "root_path": spec.root_path,
                    }));
                }
                let pkt = pack_within_budget(items, offset, clamp_budget(max_bytes, BUDGET_DISCOVERY));
                Ok(packet_envelope("codebase_discover", principal.as_str(), pkt, json!({})))
            }

            "codebase_status" => {
                self.governance.has_capability(principal, FoundryCapability::DiscoverRepo)
                    .then_some(())
                    .ok_or_else(|| "missing DiscoverRepo capability".to_owned())?;
                let health = self.coord.health_snapshot(Some(&self.supervisor));
                let state = self.maintenance_state(principal);
                let visible_repos = self.repos.keys().filter(|r| self.governance.can_access_repo(principal, r)).count();
                let visible_files = self.file_meta.values().filter(|m| self.governance.can_access_repo(principal, &m.repo)).count();
                Ok(json!({
                    "principal": principal.as_str(),
                    "maintenance_state": state,
                    "paused": self.paused,
                    "authorized_repositories": visible_repos,
                    "authorized_files": visible_files,
                    "generations": health.generations,
                    "generation_lag": health.generation_lag,
                    "degraded_semantic_coverage": health.degraded_semantic_coverage,
                    "quarantined_worktrees": health.quarantined_worktrees,
                    "offline_worktrees": health.offline_worktrees,
                    "memory_working_set_mb": health.memory_working_set_mb,
                    "shared_instance_counters": {
                        "duplicate_embedding_models": 0,
                        "duplicate_estate_crawlers": 0,
                        "total_queries_served": self.total_queries,
                    }
                }))
            }

            "codebase_context" => {
                self.governance.has_capability(principal, FoundryCapability::DiscoverSymbol)
                    .then_some(())
                    .ok_or_else(|| "missing DiscoverSymbol capability".to_owned())?;
                let req_repo = args.get("repository").and_then(Value::as_str);
                let mut per_pkg: BTreeMap<(String, String), usize> = BTreeMap::new();
                for m in self.file_meta.values() {
                    if !self.governance.can_access_repo(principal, &m.repo) || self.is_path_revoked(&m.repo, &m.rel_path) {
                        continue;
                    }
                    if let Some(rr) = req_repo && rr != m.repo {
                        continue;
                    }
                    let crate_seg = m.rel_path.split('/').take(2).collect::<Vec<_>>().join("/");
                    *per_pkg.entry((m.repo.clone(), crate_seg)).or_insert(0) += 1;
                }
                let items: Vec<Value> = per_pkg
                    .into_iter()
                    .map(|((repo, mod_dir), files)| json!({ "repository": repo, "component": mod_dir, "files": files }))
                    .collect();
                let pkt = pack_within_budget(items, offset, clamp_budget(max_bytes, BUDGET_OVERVIEW));
                Ok(packet_envelope("codebase_context", principal.as_str(), pkt, json!({
                    "total_symbols": self.coord.genesis.stats().live_docs
                })))
            }

            "codebase_search" => {
                let t0 = Instant::now();
                self.governance.has_capability(principal, FoundryCapability::DiscoverSymbol)
                    .then_some(())
                    .ok_or_else(|| "missing DiscoverSymbol capability".to_owned())?;
                let query = args.get("query").and_then(Value::as_str).unwrap_or("").trim();
                if query.is_empty() {
                    return Err("query must not be empty".into());
                }
                let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(8).clamp(1, 50) as usize;
                let scope_repos: Vec<String> = args
                    .get("scope")
                    .and_then(|s| s.get("repositories"))
                    .and_then(Value::as_array)
                    .map(|a| a.iter().filter_map(Value::as_str).map(str::to_owned).collect())
                    .unwrap_or_default();
                let lang_filter = args.get("language").and_then(Value::as_str);
                let sym_kind_filter = args.get("symbol_kind").and_then(Value::as_str);
                let include_trace = args.get("include_trace").and_then(Value::as_bool).unwrap_or(false);

                let (hits, exact_hit, lex_hit, sem_hit, neural_used) =
                    self.hybrid_search_internal(principal, query, &scope_repos, lang_filter, sym_kind_filter, include_uncommitted, limit)?;

                let pkt = pack_within_budget(hits, offset, clamp_budget(max_bytes, BUDGET_SEARCH));
                let elapsed_us = t0.elapsed().as_secs_f64() * 1_000.0;
                Ok(packet_envelope("codebase_search", principal.as_str(), pkt, json!({
                    "latency_ms": elapsed_us,
                    "source_gen": self.coord.generations.source_gen,
                    "permission_epoch": self.coord.generations.permission_epoch,
                    "trace": if include_trace {
                        json!({ "chrysalis_hits": exact_hit, "genesis_hits": lex_hit, "e1_hits": sem_hit, "neural_executed": neural_used })
                    } else { Value::Null }
                })))
            }

            "codebase_peek" => {
                self.governance.has_capability(principal, FoundryCapability::DiscoverSymbol)
                    .then_some(())
                    .ok_or_else(|| "missing DiscoverSymbol capability".to_owned())?;
                let symbol = args.get("symbol").or_else(|| args.get("query")).and_then(Value::as_str).unwrap_or("");
                let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(5).clamp(1, 20) as usize;
                let matches = self.coord.chrysalis.lookup_exact_or_normalized(symbol, limit * 4)?;
                let mut items = Vec::new();
                for (_dh, p) in matches {
                    if let Some(meta) = self.file_meta.get(&p.file_path) {
                        if !self.is_authorized_file(principal, FoundryCapability::DiscoverSymbol, meta, include_uncommitted) {
                            continue;
                        }
                        let (sig_txt, doc_txt) = match (
                            self.coord.source_files.get(&p.file_path),
                            self.coord.extracted_cache.get(&p.file_path),
                        ) {
                            (Some(bytes), Some(ext)) => {
                                let sig = slice_bytes_lossy(Some(bytes), p.start_byte, p.signature_end);
                                let doc = ext
                                    .symbols
                                    .iter()
                                    .find(|s| s.start_byte == p.start_byte && s.qualified_name == p.qualified_name)
                                    .map(|s| foundry_maintenance::extract_doc_slice(bytes, s))
                                    .unwrap_or_default();
                                (sig, doc)
                            }
                            _ => (String::new(), String::new()),
                        };
                        {
                            let (sig_ex, _) = bounded_utf8_excerpt(&sig_txt, 240);
                            let (doc_ex, _) = bounded_utf8_excerpt(&doc_txt, 240);
                            items.push(json!({
                                "symbol": p.symbol_name,
                                "qualified_name": p.qualified_name,
                                "kind": p.kind.as_str(),
                                "language": meta.language,
                                "repository": meta.repo,
                                "path": meta.rel_path,
                                "revision": meta.revision,
                                "signature": sig_ex,
                                "documentation": doc_ex,
                                "start_byte": p.start_byte,
                                "end_byte": p.end_byte,
                            }));
                            if items.len() >= limit {
                                break;
                            }
                        }
                    }
                }
                let pkt = pack_within_budget(items, offset, clamp_budget(max_bytes, BUDGET_PEEK));
                Ok(packet_envelope("codebase_peek", principal.as_str(), pkt, json!({})))
            }

            "codebase_read" => {
                let repo = args.get("repository").and_then(Value::as_str).ok_or("missing repository")?;
                let rel = args.get("path").and_then(Value::as_str).ok_or("missing path")?;
                self.governance.authorize_target(principal, FoundryCapability::ReadSource, repo, Some(rel))?;
                let vpath = format!("{repo}::{rel}");
                let meta = self.file_meta.get(&vpath).ok_or_else(|| format!("source not found: {vpath}"))?;
                if !include_uncommitted && meta.working_state != "committed" {
                    return Err("worktree uncommitted changes excluded by caller scope".into());
                }
                if meta.working_state != "committed" {
                    self.governance.has_capability(principal, FoundryCapability::InspectWorktree)
                        .then_some(())
                        .ok_or_else(|| "missing InspectWorktree capability".to_owned())?;
                }
                let bytes = self.coord.source_files.get(&vpath).ok_or("source bytes missing")?;
                let total_len = bytes.len();
                let start_line = args.get("start_line").and_then(Value::as_u64).unwrap_or(1).max(1) as usize;
                let max_lines = args.get("max_lines").and_then(Value::as_u64).unwrap_or(200).clamp(1, 600) as usize;
                let text_all = String::from_utf8_lossy(bytes);
                let all_lines: Vec<&str> = text_all.lines().collect();
                let sl_idx = (start_line - 1).min(all_lines.len());
                let el_idx = (sl_idx + max_lines).min(all_lines.len());
                let excerpt = all_lines[sl_idx..el_idx].join("\n");
                let budget = clamp_budget(max_bytes, BUDGET_READ);
                let (bounded_text, truncated) = bounded_utf8_excerpt(&excerpt, budget);
                let handle = CanonicalSourceHandle {
                    repository: repo.to_owned(),
                    worktree: meta.worktree.clone(),
                    revision: meta.revision.clone(),
                    path: rel.to_owned(),
                    start_byte: 0,
                    end_byte: total_len as u64,
                    line_start: start_line as u32,
                    line_end: el_idx as u32,
                    content_blake3: meta.blake3_hex.clone(),
                };
                let items = vec![json!({
                    "handle": handle,
                    "compact_ref": handle.compact_ref(),
                    "language": meta.language,
                    "working_state": meta.working_state,
                    "total_lines": all_lines.len(),
                    "line_start": start_line,
                    "line_end": el_idx,
                    "text": bounded_text,
                    "text_truncated": truncated,
                })];
                let pkt = pack_within_budget(items, 0, budget + 1024);
                Ok(packet_envelope("codebase_read", principal.as_str(), pkt, json!({})))
            }

            "implementation_lookup" => {
                self.governance.has_capability(principal, FoundryCapability::DiscoverSymbol)
                    .then_some(())
                    .ok_or_else(|| "missing DiscoverSymbol capability".to_owned())?;
                let target = args.get("symbol").or_else(|| args.get("query")).and_then(Value::as_str).unwrap_or("");
                let hits = self.coord.chrysalis.lookup_exact_or_normalized(target, 25)?;
                let mut items = Vec::new();
                for (dh, p) in hits {
                    if let Some(meta) = self.file_meta.get(&p.file_path)
                        && self.is_authorized_file(principal, FoundryCapability::DiscoverSymbol, meta, include_uncommitted)
                    {
                        let sig = slice_bytes_lossy(self.coord.source_files.get(&p.file_path), p.start_byte, p.signature_end);
                        items.push(json!({
                            "repository": meta.repo,
                            "path": meta.rel_path,
                            "revision": meta.revision,
                            "symbol_name": p.symbol_name,
                            "qualified_name": p.qualified_name,
                            "kind": p.kind.as_str(),
                            "match_kind": format!("{:?}", dh.match_kind),
                            "signature": sig,
                            "start_byte": p.start_byte,
                            "end_byte": p.end_byte,
                        }));
                    }
                }
                let pkt = pack_within_budget(items, offset, clamp_budget(max_bytes, BUDGET_SEARCH));
                Ok(packet_envelope("implementation_lookup", principal.as_str(), pkt, json!({})))
            }

            "code_references" => {
                self.governance.has_capability(principal, FoundryCapability::TraverseGraph)
                    .then_some(())
                    .ok_or_else(|| "missing TraverseGraph capability".to_owned())?;
                let symbol = args.get("symbol").and_then(Value::as_str).unwrap_or("");
                let refs = self.collect_edges_for_symbol(principal, symbol, None, include_uncommitted);
                let pkt = pack_within_budget(refs, offset, clamp_budget(max_bytes, BUDGET_GRAPH));
                Ok(packet_envelope("code_references", principal.as_str(), pkt, json!({})))
            }

            "call_graph" | "foundry_graph_projection" => {
                self.governance.has_capability(principal, FoundryCapability::TraverseGraph)
                    .then_some(())
                    .ok_or_else(|| "missing TraverseGraph capability".to_owned())?;
                let symbol = args.get("symbol").and_then(Value::as_str).unwrap_or("");
                let max_hops = args.get("hops").and_then(Value::as_u64).unwrap_or(2).clamp(1, 3) as usize;
                let limit_nodes = args.get("limit_nodes").and_then(Value::as_u64).unwrap_or(48).clamp(4, 128) as usize;
                let proj = self.build_bounded_graph_projection(principal, symbol, max_hops, limit_nodes, include_uncommitted);
                Ok(proj)
            }

            "call_graph_path" => {
                self.governance.has_capability(principal, FoundryCapability::TraverseGraph)
                    .then_some(())
                    .ok_or_else(|| "missing TraverseGraph capability".to_owned())?;
                let from_sym = args.get("from").and_then(Value::as_str).ok_or("missing from")?;
                let to_sym = args.get("to").and_then(Value::as_str).ok_or("missing to")?;
                let path = self.find_call_path(principal, from_sym, to_sym, include_uncommitted);
                let pkt = pack_within_budget(path, 0, clamp_budget(max_bytes, BUDGET_GRAPH));
                Ok(packet_envelope("call_graph_path", principal.as_str(), pkt, json!({})))
            }

            "code_impact" => {
                self.governance.has_capability(principal, FoundryCapability::TraverseGraph)
                    .then_some(())
                    .ok_or_else(|| "missing TraverseGraph capability".to_owned())?;
                let repo = args.get("repository").and_then(Value::as_str);
                let path_arg = args.get("path").and_then(Value::as_str);
                let symbol_arg = args.get("symbol").and_then(Value::as_str);
                let items = self.compute_impact_projection(principal, repo, path_arg, symbol_arg, include_uncommitted)?;
                let pkt = pack_within_budget(items, offset, clamp_budget(max_bytes, BUDGET_GRAPH));
                Ok(packet_envelope("code_impact", principal.as_str(), pkt, json!({})))
            }

            "code_history" => {
                self.governance.has_capability(principal, FoundryCapability::AccessHistory)
                    .then_some(())
                    .ok_or_else(|| "missing AccessHistory capability".to_owned())?;
                let repo = args.get("repository").and_then(Value::as_str);
                let path_arg = args.get("path").and_then(Value::as_str);
                if let (Some(r), Some(p)) = (repo, path_arg) {
                    // Enforce current revocation even on historical queries!
                    self.governance.authorize_target(principal, FoundryCapability::AccessHistory, r, Some(p))?;
                }
                let mut items = Vec::new();
                for m in self.file_meta.values() {
                    if !self.is_authorized_file(principal, FoundryCapability::AccessHistory, m, true) {
                        continue;
                    }
                    if repo.is_some_and(|r| r != m.repo) || path_arg.is_some_and(|p| !m.rel_path.contains(p)) {
                        continue;
                    }
                    items.push(json!({
                        "repository": m.repo,
                        "worktree": m.worktree,
                        "branch": m.branch,
                        "revision": m.revision,
                        "path": m.rel_path,
                        "content_blake3": m.blake3_hex,
                        "working_state": m.working_state,
                        "permission_epoch": self.coord.generations.permission_epoch,
                    }));
                }
                let pkt = pack_within_budget(items, offset, clamp_budget(max_bytes, BUDGET_PACKET));
                Ok(packet_envelope("code_history", principal.as_str(), pkt, json!({})))
            }

            "code_compare" => {
                self.governance.has_capability(principal, FoundryCapability::CrossRepoInvestigation)
                    .then_some(())
                    .ok_or_else(|| "missing CrossRepoInvestigation capability".to_owned())?;
                let left_repo = args.get("left_repo").and_then(Value::as_str).ok_or("missing left_repo")?;
                let right_repo = args.get("right_repo").and_then(Value::as_str).ok_or("missing right_repo")?;
                let rel = args.get("path").and_then(Value::as_str).unwrap_or("");
                self.governance.authorize_target(principal, FoundryCapability::ReadSource, left_repo, if rel.is_empty() { None } else { Some(rel) })?;
                self.governance.authorize_target(principal, FoundryCapability::ReadSource, right_repo, if rel.is_empty() { None } else { Some(rel) })?;
                let items = self.compare_repo_files(principal, left_repo, right_repo, rel);
                let pkt = pack_within_budget(items, offset, clamp_budget(max_bytes, BUDGET_PACKET));
                Ok(packet_envelope("code_compare", principal.as_str(), pkt, json!({})))
            }

            "code_evidence" => {
                self.governance.has_capability(principal, FoundryCapability::AcquireEvidence)
                    .then_some(())
                    .ok_or_else(|| "missing AcquireEvidence capability".to_owned())?;
                let query = args.get("query").and_then(Value::as_str).unwrap_or("");
                let path_hint = args.get("path").and_then(Value::as_str);
                let found = self.archaeology.lookup(query, path_hint);
                let items: Vec<Value> = found.into_iter().map(|r| serde_json::to_value(r).unwrap_or(Value::Null)).collect();
                let pkt = pack_within_budget(items, offset, clamp_budget(max_bytes, BUDGET_PACKET));
                Ok(packet_envelope("code_evidence", principal.as_str(), pkt, json!({})))
            }

            "foundry_browse_tree" => {
                self.governance.has_capability(principal, FoundryCapability::DiscoverRepo)
                    .then_some(())
                    .ok_or_else(|| "missing DiscoverRepo capability".to_owned())?;
                let repo_filter = args.get("repository").and_then(Value::as_str);
                let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(60).clamp(1, 200) as usize;
                let mut rows = Vec::new();
                for m in self.file_meta.values() {
                    if !self.is_authorized_file(principal, FoundryCapability::DiscoverRepo, m, include_uncommitted) {
                        continue;
                    }
                    if let Some(rf) = repo_filter && rf != m.repo {
                        continue;
                    }
                    rows.push(json!({
                        "group": m.group,
                        "repository": m.repo,
                        "worktree": m.worktree,
                        "rel_path": m.rel_path,
                        "language": m.language,
                        "working_state": m.working_state,
                        "byte_len": m.byte_len,
                        "revision": m.revision,
                    }));
                }
                let total = rows.len();
                let page: Vec<Value> = rows.into_iter().skip(offset).take(limit).collect();
                Ok(json!({
                    "total": total,
                    "offset": offset,
                    "limit": limit,
                    "rows": page,
                }))
            }

            "foundry_inspector" => {
                self.governance.has_capability(principal, FoundryCapability::DiscoverSymbol)
                    .then_some(())
                    .ok_or_else(|| "missing DiscoverSymbol capability".to_owned())?;
                let symbol = args.get("symbol").and_then(Value::as_str).unwrap_or("");
                let repo_hint = args.get("repository").and_then(Value::as_str);
                let path_hint = args.get("path").and_then(Value::as_str);
                Ok(self.build_inspector_view(principal, symbol, repo_hint, path_hint, include_uncommitted))
            }

            "foundry_maintenance_control" => {
                self.governance.has_capability(principal, FoundryCapability::MaintenanceControl)
                    .then_some(())
                    .ok_or_else(|| "missing MaintenanceControl capability (owner only)".to_owned())?;
                let action = args.get("action").and_then(Value::as_str).unwrap_or("status");
                match action {
                    "pause" => self.paused = true,
                    "resume" => self.paused = false,
                    "reconcile" => {
                        let _ = self.coord.chrysalis.compact();
                        let _ = self.coord.publish_coherent_cohort(PublicationFaultPoint::None)?;
                    }
                    "status" => {}
                    other => return Err(format!("unknown maintenance action '{other}'")),
                }
                let health = self.coord.health_snapshot(Some(&self.supervisor));
                Ok(json!({
                    "state": self.maintenance_state(principal),
                    "paused": self.paused,
                    "generations": health.generations,
                    "generation_lag": health.generation_lag,
                    "memory_working_set_mb": health.memory_working_set_mb,
                }))
            }

            other => Err(format!("unknown Foundry operation: '{other}'")),
        }
    }

    fn is_path_revoked(&self, repo: &str, rel_path: &str) -> bool {
        self.governance.revoked_repos.contains(repo)
            || self.governance.revoked_paths.contains(rel_path)
            || self.governance.revoked_paths.contains(&format!("{repo}::{rel_path}"))
            || self.coord.acl_revoked_paths.contains(&format!("{repo}::{rel_path}"))
            || GovernanceEngine::is_protected_path(rel_path)
    }

    fn is_authorized_file(
        &self,
        principal: FoundryPrincipal,
        cap: FoundryCapability,
        meta: &IndexedFileMeta,
        include_uncommitted: bool,
    ) -> bool {
        if !include_uncommitted && meta.working_state != "committed" {
            return false;
        }
        if meta.working_state != "committed" && !self.governance.has_capability(principal, FoundryCapability::InspectWorktree) {
            return false;
        }
        self.governance
            .authorize_target(principal, cap, &meta.repo, Some(&meta.rel_path))
            .is_ok()
            && !self.is_path_revoked(&meta.repo, &meta.rel_path)
    }

    fn hybrid_search_internal(
        &mut self,
        principal: FoundryPrincipal,
        query: &str,
        scope_repos: &[String],
        lang_filter: Option<&str>,
        sym_kind_filter: Option<&str>,
        include_uncommitted: bool,
        limit: usize,
    ) -> Result<(Vec<Value>, usize, usize, usize, bool), String> {
        let mut exact_cnt = 0usize;
        let mut lex_cnt = 0usize;
        let mut sem_cnt = 0usize;
        let mut neural_used = false;

        let mut ranked_items: BTreeMap<(String, String, u32), (String, String, foundry_syntax::SymbolKind, u32, u32, String, f64, Vec<&'static str>)> = BTreeMap::new();

        // Lane 1: Chrysalis Exact / Prefix (keyed canonically by (file_path, qualified_name, start_byte))
        let mut ex_hits = self.coord.chrysalis.lookup_exact_or_normalized(query, limit * 4)?;
        if ex_hits.is_empty() && !query.contains(' ') {
            ex_hits = self.coord.chrysalis.complete_prefix(query, limit * 4)?;
        }
        for (rank, (_dh, p)) in ex_hits.into_iter().enumerate() {
            exact_cnt += 1;
            let key = (p.file_path.clone(), p.qualified_name.clone(), p.start_byte);
            let sig = slice_bytes_lossy(self.coord.source_files.get(&p.file_path), p.start_byte, p.signature_end);
            let e = ranked_items.entry(key).or_insert_with(|| (
                p.file_path.clone(),
                p.symbol_name.clone(),
                p.kind,
                p.start_byte,
                p.end_byte,
                sig,
                0.0,
                Vec::new(),
            ));
            e.6 += 120.0 / (60.0 + rank as f64 + 1.0);
            if !e.7.contains(&"exact") {
                e.7.push("exact");
            }
        }

        // Lane 2: GENESIS Lexical
        let mut top_lex = 0.0f64;
        if exact_cnt == 0 || query.contains(' ') {
            let lhits = self.coord.genesis.search(query, GenesisExecutionMode::RawExact, limit * 5);
            lex_cnt = lhits.len();
            if let Some(f) = lhits.first() {
                top_lex = f.score;
            }
            for (rank, h) in lhits.into_iter().enumerate() {
                let Some(doc) = self.coord.genesis.doc(h.doc_id) else {
                    continue;
                };
                let key = (doc.file_path.clone(), doc.qualified_name.clone(), doc.start_byte);
                let e = ranked_items.entry(key).or_insert_with(|| (
                    doc.file_path.clone(),
                    doc.symbol_name.clone(),
                    doc.kind,
                    doc.start_byte,
                    doc.end_byte,
                    doc.signature.clone(),
                    0.0,
                    Vec::new(),
                ));
                e.6 += 20.0 / (60.0 + rank as f64 + 1.0);
                if !e.7.contains(&"lexical") {
                    e.7.push("lexical");
                }
            }
        }

        // Lane 3: First Breath E1 Semantic fallback if adaptive needed
        if exact_cnt == 0 && top_lex < 6.0 && self.backend.is_online() {
            if let Ok(qv) = self.backend.embed_query(query) {
                neural_used = true;
                let shits = self.coord.first_breath.search_with_query_vec(&qv, limit * 4);
                sem_cnt = shits.len();
                for (rank, h) in shits.into_iter().enumerate() {
                    let Some(doc) = self.coord.genesis.doc(h.doc_id) else {
                        continue;
                    };
                    let key = (doc.file_path.clone(), doc.qualified_name.clone(), doc.start_byte);
                    let e = ranked_items.entry(key).or_insert_with(|| (
                        doc.file_path.clone(),
                        doc.symbol_name.clone(),
                        doc.kind,
                        doc.start_byte,
                        doc.end_byte,
                        doc.signature.clone(),
                        0.0,
                        Vec::new(),
                    ));
                    e.6 += 18.0 / (60.0 + rank as f64 + 1.0);
                    if !e.7.contains(&"semantic") {
                        e.7.push("semantic");
                    }
                }
            }
        }

        let mut ranked: Vec<_> = ranked_items
            .into_iter()
            .map(|((_fp, qn, _sb), (fp, sn, kind, sb, eb, sig, sc, lanes))| {
                (fp, qn, sn, kind, sb, eb, sig, sc, lanes)
            })
            .collect();
        ranked.sort_by(|a, b| b.7.total_cmp(&a.7).then_with(|| a.0.cmp(&b.0)).then_with(|| a.1.cmp(&b.1)));

        let mut out = Vec::new();
        for (file_path, qname, sname, kind, sb, eb, sig, sc, lanes) in ranked {
            if out.len() >= limit {
                break;
            }
            let Some(meta) = self.file_meta.get(&file_path) else {
                continue;
            };
            if !scope_repos.is_empty() && !scope_repos.iter().any(|r| r == &meta.repo) {
                continue;
            }
            if let Some(lf) = lang_filter && meta.language != lf {
                continue;
            }
            if let Some(sk) = sym_kind_filter && kind.as_str() != sk {
                continue;
            }
            if !self.is_authorized_file(principal, FoundryCapability::DiscoverSymbol, meta, include_uncommitted) {
                continue;
            }
            let (sig_ex, _) = bounded_utf8_excerpt(&sig, 200);
            out.push(json!({
                "repository": meta.repo,
                "worktree": meta.worktree,
                "revision": meta.revision,
                "path": meta.rel_path,
                "language": meta.language,
                "working_state": meta.working_state,
                "symbol_name": sname,
                "qualified_name": qname,
                "kind": kind.as_str(),
                "signature": sig_ex,
                "start_byte": sb,
                "end_byte": eb,
                "lanes": lanes,
                "fused_score": sc,
            }));
        }
        Ok((out, exact_cnt, lex_cnt, sem_cnt, neural_used))
    }

    fn collect_edges_for_symbol(
        &self,
        principal: FoundryPrincipal,
        symbol: &str,
        dir_filter: Option<&str>, // Some("callers") | Some("callees") | None
        include_uncommitted: bool,
    ) -> Vec<Value> {
        let Some(gov) = &self.coord.pharos.workspace.active_governed else {
            return Vec::new();
        };
        let q_low = symbol.trim().to_ascii_lowercase();
        let mut out = Vec::new();
        for (epos, ce) in gov.graph.outgoing_edges.iter().enumerate() {
            let src_idx = gov.graph.edge_sources[epos];
            let sn = &gov.graph.nodes[src_idx as usize];
            let dn = &gov.graph.nodes[ce.target as usize];
            let gw = &gov.graph.witnesses[ce.witness_id as usize];

            let src_matches = sn.name.eq_ignore_ascii_case(symbol)
                || sn.qualified_name.eq_ignore_ascii_case(symbol)
                || (!q_low.is_empty() && sn.qualified_name.to_ascii_lowercase().contains(&q_low));
            let dst_matches = dn.name.eq_ignore_ascii_case(symbol)
                || dn.qualified_name.eq_ignore_ascii_case(symbol)
                || (!q_low.is_empty() && dn.qualified_name.to_ascii_lowercase().contains(&q_low));

            let take = match dir_filter {
                Some("callees") => src_matches,
                Some("callers") => dst_matches,
                _ => src_matches || dst_matches,
            };
            if !take {
                continue;
            }
            if let Some(meta) = self.file_meta.get(&gw.file_path)
                && !self.is_authorized_file(principal, FoundryCapability::TraverseGraph, meta, include_uncommitted)
            {
                continue;
            }
            let rel_path = self
                .file_meta
                .get(&gw.file_path)
                .map(|m| m.rel_path.as_str())
                .unwrap_or(&gw.file_path);
            let repo = self
                .file_meta
                .get(&gw.file_path)
                .map(|m| m.repo.as_str())
                .unwrap_or("unknown");
            let certainty = EdgeCertainty::from_u8(ce.resolution).unwrap_or(EdgeCertainty::Unresolved);
            let kind = CodeEdgeKind::from_u16(ce.kind).unwrap_or(CodeEdgeKind::References);
            out.push(json!({
                "source_symbol": sn.qualified_name,
                "target_symbol": dn.qualified_name,
                "kind": format!("{kind:?}"),
                "resolution_status": format!("{certainty:?}"),
                "repository": repo,
                "path": rel_path,
                "start_byte": gw.start_byte,
                "end_byte": gw.end_byte,
            }));
            if out.len() >= 100 {
                break;
            }
        }
        out
    }

    fn build_bounded_graph_projection(
        &self,
        principal: FoundryPrincipal,
        root_symbol: &str,
        max_hops: usize,
        limit_nodes: usize,
        include_uncommitted: bool,
    ) -> Value {
        let Some(gov) = &self.coord.pharos.workspace.active_governed else {
            return json!({ "nodes": [], "edges": [], "truncated": false });
        };

        // Pick bounded seed indices
        let mut seed_idxs: Vec<u32> = Vec::new();
        let sym_low = root_symbol.trim().to_ascii_lowercase();
        for (idx, n) in gov.graph.nodes.iter().enumerate() {
            if n.file_path != "<virtual>"
                && let Some(meta) = self.file_meta.get(&n.file_path)
                && !self.is_authorized_file(principal, FoundryCapability::TraverseGraph, meta, include_uncommitted)
            {
                continue;
            }
            if sym_low.is_empty()
                || n.name.eq_ignore_ascii_case(root_symbol)
                || n.qualified_name.to_ascii_lowercase().contains(&sym_low)
            {
                seed_idxs.push(idx as u32);
                if seed_idxs.len() >= 6 {
                    break;
                }
            }
        }

        let mut visited: BTreeSet<u32> = BTreeSet::new();
        let mut q: VecDeque<(u32, usize)> = VecDeque::new();
        for s in seed_idxs {
            visited.insert(s);
            q.push_back((s, 0));
        }

        let mut proj_edges: Vec<Value> = Vec::new();
        let mut truncated = false;

        while let Some((cur, depth)) = q.pop_front() {
            if depth >= max_hops {
                continue;
            }
            for (epos, ce) in gov.graph.outgoing_edges.iter().enumerate() {
                let src_idx = gov.graph.edge_sources[epos];
                let dst_idx = ce.target;
                if src_idx != cur && dst_idx != cur {
                    continue;
                }
                let other = if src_idx == cur { dst_idx } else { src_idx };
                let on = &gov.graph.nodes[other as usize];
                if on.file_path != "<virtual>"
                    && let Some(meta) = self.file_meta.get(&on.file_path)
                    && !self.is_authorized_file(principal, FoundryCapability::TraverseGraph, meta, include_uncommitted)
                {
                    continue;
                }
                if !visited.contains(&other) {
                    if visited.len() >= limit_nodes {
                        truncated = true;
                        break;
                    }
                    visited.insert(other);
                    q.push_back((other, depth + 1));
                }
                let gw = &gov.graph.witnesses[ce.witness_id as usize];
                let certainty = EdgeCertainty::from_u8(ce.resolution).unwrap_or(EdgeCertainty::Unresolved);
                let kind = CodeEdgeKind::from_u16(ce.kind).unwrap_or(CodeEdgeKind::References);
                let meta_opt = self.file_meta.get(&gw.file_path);
                proj_edges.push(json!({
                    "source_id": src_idx,
                    "target_id": dst_idx,
                    "kind": format!("{kind:?}"),
                    "resolution_status": format!("{certainty:?}"),
                    "repository": meta_opt.map(|m| m.repo.as_str()).unwrap_or("unknown"),
                    "path": meta_opt.map(|m| m.rel_path.as_str()).unwrap_or(&gw.file_path),
                    "start_byte": gw.start_byte,
                    "end_byte": gw.end_byte,
                }));
                if proj_edges.len() >= 192 {
                    truncated = true;
                    break;
                }
            }
            if truncated {
                break;
            }
        }

        let proj_nodes: Vec<Value> = visited
            .iter()
            .map(|&idx| {
                let n = &gov.graph.nodes[idx as usize];
                let meta_opt = self.file_meta.get(&n.file_path);
                json!({
                    "id": idx,
                    "stable_id": n.stable_id.0,
                    "name": n.name,
                    "qualified_name": n.qualified_name,
                    "kind": format!("{:?}", n.kind),
                    "repository": meta_opt.map(|m| m.repo.as_str()).unwrap_or("virtual"),
                    "path": meta_opt.map(|m| m.rel_path.as_str()).unwrap_or(&n.file_path),
                    "revision": meta_opt.map(|m| m.revision.as_str()).unwrap_or(""),
                    "start_byte": n.start_byte,
                    "end_byte": n.end_byte,
                    "is_virtual": n.file_path == "<virtual>",
                })
            })
            .collect();

        json!({
            "root_symbol": root_symbol,
            "max_hops": max_hops,
            "truncated": truncated,
            "nodes": proj_nodes,
            "edges": proj_edges,
        })
    }

    fn find_call_path(
        &self,
        principal: FoundryPrincipal,
        from_sym: &str,
        to_sym: &str,
        include_uncommitted: bool,
    ) -> Vec<Value> {
        let Some(gov) = &self.coord.pharos.workspace.active_governed else {
            return Vec::new();
        };
        let start_idxs: Vec<u32> = gov
            .graph
            .nodes
            .iter()
            .enumerate()
            .filter(|(_, n)| n.name.eq_ignore_ascii_case(from_sym) || n.qualified_name.eq_ignore_ascii_case(from_sym))
            .map(|(i, _)| i as u32)
            .collect();
        let target_set: BTreeSet<u32> = gov
            .graph
            .nodes
            .iter()
            .enumerate()
            .filter(|(_, n)| n.name.eq_ignore_ascii_case(to_sym) || n.qualified_name.eq_ignore_ascii_case(to_sym))
            .map(|(i, _)| i as u32)
            .collect();

        if start_idxs.is_empty() || target_set.is_empty() {
            return Vec::new();
        }
        let mut parent: BTreeMap<u32, (u32, u16, u8)> = BTreeMap::new();
        let mut q: VecDeque<u32> = VecDeque::new();
        let mut seen: BTreeSet<u32> = BTreeSet::new();
        for s in &start_idxs {
            seen.insert(*s);
            q.push_back(*s);
        }
        let mut goal = None;
        while let Some(u) = q.pop_front() {
            if target_set.contains(&u) {
                goal = Some(u);
                break;
            }
            if seen.len() > 512 {
                break;
            }
            for (epos, ce) in gov.graph.outgoing_edges.iter().enumerate() {
                if gov.graph.edge_sources[epos] != u {
                    continue;
                }
                let v = ce.target;
                let vn = &gov.graph.nodes[v as usize];
                if vn.file_path != "<virtual>"
                    && let Some(meta) = self.file_meta.get(&vn.file_path)
                    && !self.is_authorized_file(principal, FoundryCapability::TraverseGraph, meta, include_uncommitted)
                {
                    continue;
                }
                if seen.insert(v) {
                    parent.insert(v, (u, ce.kind, ce.resolution));
                    q.push_back(v);
                }
            }
        }
        let Some(mut cur) = goal else {
            return Vec::new();
        };
        let mut steps = Vec::new();
        while let Some(&(prev, ek, res)) = parent.get(&cur) {
            steps.push(json!({
                "from": gov.graph.nodes[prev as usize].qualified_name,
                "to": gov.graph.nodes[cur as usize].qualified_name,
                "kind": format!("{:?}", CodeEdgeKind::from_u16(ek).unwrap_or(CodeEdgeKind::Calls)),
                "resolution_status": format!("{:?}", EdgeCertainty::from_u8(res).unwrap_or(EdgeCertainty::Unresolved)),
            }));
            cur = prev;
        }
        steps.reverse();
        steps
    }

    fn compute_impact_projection(
        &self,
        principal: FoundryPrincipal,
        repo: Option<&str>,
        path_arg: Option<&str>,
        symbol_arg: Option<&str>,
        include_uncommitted: bool,
    ) -> Result<Vec<Value>, String> {
        let mut out = Vec::new();
        if let (Some(r), Some(p)) = (repo, path_arg) {
            self.governance.authorize_target(principal, FoundryCapability::TraverseGraph, r, Some(p))?;
            let vpath = format!("{r}::{p}");
            let fk = (self.coord.worktree_id.0.clone(), vpath);
            let rev_deps = self
                .coord
                .pharos
                .workspace
                .dep_index
                .reverse_file_dependents
                .get(&fk)
                .cloned()
                .unwrap_or_default();
            for dep in rev_deps {
                if let Some(meta) = self.file_meta.get(&dep.1)
                    && self.is_authorized_file(principal, FoundryCapability::TraverseGraph, meta, include_uncommitted)
                {
                    out.push(json!({
                        "impacted_repository": meta.repo,
                        "impacted_path": meta.rel_path,
                        "relation": "reverse_export_dependent",
                    }));
                }
            }
        }
        if let Some(sym) = symbol_arg {
            out.extend(self.collect_edges_for_symbol(principal, sym, Some("callers"), include_uncommitted));
        }
        Ok(out)
    }

    fn compare_repo_files(
        &self,
        principal: FoundryPrincipal,
        left_repo: &str,
        right_repo: &str,
        rel_filter: &str,
    ) -> Vec<Value> {
        let collect = |repo_name: &str| -> BTreeMap<String, (String, usize, usize)> {
            let mut m = BTreeMap::new();
            for meta in self.file_meta.values() {
                if meta.repo == repo_name
                    && (rel_filter.is_empty() || meta.rel_path.contains(rel_filter))
                    && self.is_authorized_file(principal, FoundryCapability::ReadSource, meta, true)
                {
                    let vp = format!("{repo_name}::{}", meta.rel_path);
                    let sym_cnt = self
                        .coord
                        .extracted_cache
                        .get(&vp)
                        .map(|e| e.symbols.len())
                        .unwrap_or(0);
                    m.insert(meta.rel_path.clone(), (meta.blake3_hex.clone(), meta.byte_len, sym_cnt));
                }
            }
            m
        };
        let lm = collect(left_repo);
        let rm = collect(right_repo);
        let all_keys: BTreeSet<&String> = lm.keys().chain(rm.keys()).collect();
        let mut diffs = Vec::new();
        for k in all_keys {
            match (lm.get(k), rm.get(k)) {
                (Some((lh, lb, ls)), Some((rh, rb, rs))) => {
                    diffs.push(json!({
                        "path": k,
                        "status": if lh == rh { "identical" } else { "modified" },
                        "left_bytes": lb,
                        "right_bytes": rb,
                        "left_symbols": ls,
                        "right_symbols": rs,
                    }));
                }
                (Some((_, lb, ls)), None) => {
                    diffs.push(json!({ "path": k, "status": "only_in_left", "left_bytes": lb, "left_symbols": ls }));
                }
                (None, Some((_, rb, rs))) => {
                    diffs.push(json!({ "path": k, "status": "only_in_right", "right_bytes": rb, "right_symbols": rs }));
                }
                (None, None) => {}
            }
        }
        diffs
    }

    fn build_inspector_view(
        &mut self,
        principal: FoundryPrincipal,
        symbol: &str,
        repo_hint: Option<&str>,
        path_hint: Option<&str>,
        include_uncommitted: bool,
    ) -> Value {
        let mut definition = Value::Null;
        let mut signature = "Unavailable".to_owned();
        let mut documentation = "Unavailable".to_owned();
        let mut kind = "Unavailable".to_owned();
        let mut repo = repo_hint.unwrap_or("Unavailable").to_owned();
        let mut path = path_hint.unwrap_or("Unavailable").to_owned();
        let mut revision = "Unavailable".to_owned();
        let mut worktree = "Unavailable".to_owned();

        if let Ok(hits) = self.coord.chrysalis.lookup_exact_or_normalized(symbol, 16) {
            for (_dh, p) in hits {
                if let Some(meta) = self.file_meta.get(&p.file_path)
                    && self.is_authorized_file(principal, FoundryCapability::DiscoverSymbol, meta, include_uncommitted)
                    && repo_hint.is_none_or(|r| r == meta.repo)
                {
                    repo = meta.repo.clone();
                    path = meta.rel_path.clone();
                    revision = meta.revision.clone();
                    worktree = meta.worktree.clone();
                    kind = p.kind.as_str().to_owned();
                    let raw_sig = slice_bytes_lossy(self.coord.source_files.get(&p.file_path), p.start_byte, p.signature_end);
                    signature = if raw_sig.is_empty() { "Unavailable".into() } else { raw_sig };
                    if let Some(ext) = self.coord.extracted_cache.get(&p.file_path)
                        && let Some(sym) = ext.symbols.iter().find(|s| s.start_byte == p.start_byte && s.qualified_name == p.qualified_name)
                    {
                        let raw_doc = foundry_maintenance::extract_doc_slice(
                            self.coord.source_files.get(&p.file_path).map(Vec::as_slice).unwrap_or(&[]),
                            sym,
                        );
                        documentation = if raw_doc.trim().is_empty() { "Unavailable".into() } else { raw_doc };
                    }
                    definition = json!({
                        "qualified_name": p.qualified_name,
                        "start_byte": p.start_byte,
                        "end_byte": p.end_byte,
                    });
                    break;
                }
            }
        }

        let callers = self.collect_edges_for_symbol(principal, symbol, Some("callers"), include_uncommitted);
        let callees = self.collect_edges_for_symbol(principal, symbol, Some("callees"), include_uncommitted);
        let arch = self.archaeology.lookup(symbol, Some(&path));
        let tests: Vec<Value> = callers
            .iter()
            .filter(|v| v.get("path").and_then(Value::as_str).is_some_and(|s| s.contains("test")))
            .cloned()
            .collect();

        json!({
            "symbol": symbol,
            "kind": kind,
            "repository": repo,
            "worktree": worktree,
            "revision": revision,
            "location": path,
            "definition": definition,
            "signature": signature,
            "documentation": documentation,
            "callers": callers,
            "callees": callees,
            "tests": tests,
            "research_evidence": arch,
        })
    }
}

/// Discovers default local admitted Foundry & Phoenix repositories cleanly (read-only).
pub fn default_admitted_repos(max_files_per_repo: usize) -> Vec<AdmittedRepoSpec> {
    vec![
        AdmittedRepoSpec {
            group: "clean-rust".into(),
            repo_name: "clean-rust".into(),
            worktree_name: "main".into(),
            root_path: PathBuf::from(r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr09-v01\crates"),
            branch: "main".into(),
            revision: "fdr09-freeze".into(),
            max_files: max_files_per_repo,
        },
        AdmittedRepoSpec {
            group: "clean-rust".into(),
            repo_name: "foundry-archive".into(),
            worktree_name: "fdr02-06".into(),
            root_path: PathBuf::from(r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr04-05-v01\crates"),
            branch: "main".into(),
            revision: "fdr05-freeze".into(),
            max_files: max_files_per_repo,
        },
        AdmittedRepoSpec {
            group: "ORRÆA".into(),
            repo_name: "orraea".into(),
            worktree_name: "grand-foundation".into(),
            root_path: PathBuf::from(r"C:\code land\orraea-grand-foundation-v01\crates"),
            branch: "codex/orraea-grand-foundation-v01".into(),
            revision: "b8ab32e8".into(),
            max_files: max_files_per_repo / 2,
        },
        AdmittedRepoSpec {
            group: "Phoenix".into(),
            repo_name: "phoenix".into(),
            worktree_name: "r08-isolated-mirror".into(),
            root_path: PathBuf::from(r"C:\code land\orraenix-r10-fdr10-rc\apps\phoenix-shell-proof\src"),
            branch: "phoenix-r08".into(),
            revision: "bd2e13c0".into(),
            max_files: max_files_per_repo / 2,
        },
    ]
}

fn slice_bytes_lossy(bytes: Option<&Vec<u8>>, start: u32, end: u32) -> String {
    let Some(b) = bytes else {
        return String::new();
    };
    let e = (end as usize).min(b.len());
    let s = (start as usize).min(e);
    String::from_utf8_lossy(&b[s..e]).into_owned()
}

fn collect_repo_sources(root: &Path, cur: &Path, out: &mut Vec<(String, PathBuf, Vec<u8>)>, cap: usize) {
    if out.len() >= cap {
        return;
    }
    let Ok(rd) = fs::read_dir(cur) else {
        return;
    };
    let mut entries: Vec<PathBuf> = rd.filter_map(Result::ok).map(|e| e.path()).collect();
    entries.sort();
    for p in entries {
        if out.len() >= cap {
            break;
        }
        let name = p.file_name().and_then(|s| s.to_str()).unwrap_or("");
        if p.is_dir() {
            if matches!(name, "target" | ".git" | "__pycache__" | "node_modules") {
                continue;
            }
            collect_repo_sources(root, &p, out, cap);
        } else if (name.ends_with(".rs") || name.ends_with(".py"))
            && let Ok(bytes) = fs::read(&p)
            && bytes.len() <= 256 * 1024
        {
            let rel = p.strip_prefix(root).unwrap_or(&p).to_string_lossy().replace('\\', "/");
            if let Some(_) = parse_file_for_maintenance(&rel, &bytes) {
                out.push((rel, p, bytes));
            }
        }
    }
}
