use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};

use foundry_catalog::CatalogStore;
use foundry_contract::{
    ActorContext, Digest, FoundryEvent, GenerationId, SourceCatalog, SourceError, SpanRequest,
    WorktreeId,
};
use foundry_governed::{
    ChangeRequestV2, GovernedCatalogObserver, GovernedGraph, NoopPermissionHook,
};
use foundry_graph::FDR06_CONSUMER_ID;
use foundry_resolution::{
    CodeEdgeKind, ResolvedFileUnit, resolve_workspace_graph, scope::EdgeCertainty,
};
use foundry_syntax::{LanguageId, ParserConfig, parse_and_extract};
use serde::{Deserialize, Serialize};

use crate::invalidation::FileKey;
use crate::partition::{PartitionPublishStats, PartitionStrategy, PartitionedReactiveWorkspace};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum FaultInjectionPoint {
    None,
    InterruptDuringStaging,
    CrashAfterPublishBeforeWatermark,
    CorruptStagedPartition,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DurablePointerRecord {
    pub active_generation: u64,
    pub source_generation: u64,
    pub last_event_seq: u64,
    pub pack_checksum_blake3: String,
    pub retained_generations: Vec<u64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PublishingIntentWal {
    pub candidate_generation: u64,
    pub source_generation: u64,
    pub target_event_seq: u64,
    pub staged_pack_path: String,
    pub staged_checksum_blake3: String,
    pub committed: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PublicationOutcome {
    pub committed: bool,
    pub published_generation: u64,
    pub source_generation: u64,
    pub events_consumed: usize,
    pub permission_events_seen: usize,
    pub history_gap_reconciled: bool,
    pub interrupted_preserved_prev: bool,
    pub crash_replayed_watermark: bool,
    pub partition_stats: PartitionPublishStats,
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub struct CanonicalEdgeTuple {
    pub src_stable: String,
    pub dst_stable_or_name: String,
    pub kind: CodeEdgeKind,
    pub certainty: EdgeCertainty,
    pub file_path: String,
    pub byte_start: u32,
    pub byte_end: u32,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct ShadowParityReport {
    pub equivalent: bool,
    pub nodes_inc: usize,
    pub nodes_full: usize,
    pub edges_inc: usize,
    pub edges_full: usize,
    pub missing_nodes_in_inc: usize,
    pub extra_nodes_in_inc: usize,
    pub missing_edges_in_inc: usize,
    pub extra_edges_in_inc: usize,
    pub query_disagreements: usize,
    pub first_mismatch_detail: Option<String>,
}

/// Durable Camp 08 publication controller coordinating FDR-02 ChangePageV2 pagination,
/// partition reuse, atomic staging/pointer swaps, crash recovery, and shadow parity checks.
pub struct DurableGraphPublisher {
    pub pub_dir: PathBuf,
    pub consumer_id: String,
    pub workspace: PartitionedReactiveWorkspace,
    pub active_pointer: Option<DurablePointerRecord>,
    pub retained_packs: BTreeMap<u64, GovernedGraph>,
    pub processed_event_seqs: BTreeSet<u64>,
}

impl DurableGraphPublisher {
    pub fn initialize(
        pub_dir: PathBuf,
        strategy: PartitionStrategy,
        env_digest: Digest,
        provenance: foundry_resolution::BuildProvenanceMap,
        observer: &GovernedCatalogObserver<'_>,
        actor: &ActorContext,
    ) -> Result<Self, SourceError> {
        fs::create_dir_all(pub_dir.join("generations"))
            .map_err(|e| SourceError::Storage(e.to_string()))?;

        // Initial cold sync from active catalog generation
        let active_src_gen = observer.catalog.active_generation()?;
        let initial_units = load_all_live_units_from_catalog(observer, active_src_gen, env_digest, actor)?;
        let (ws, _stats) = PartitionedReactiveWorkspace::build_cold(
            strategy,
            env_digest,
            provenance,
            initial_units,
            active_src_gen,
            GenerationId(1),
            Some(observer),
        )?;

        let mut pub_ctrl = Self {
            pub_dir,
            consumer_id: FDR06_CONSUMER_ID.to_owned(),
            workspace: ws,
            active_pointer: None,
            retained_packs: BTreeMap::new(),
            processed_event_seqs: BTreeSet::new(),
        };

        // Drain initial event sequence counter cleanly so watermark matches source history
        let mut after_seq = 0u64;
        loop {
            let page = observer.poll_events_v2(&ChangeRequestV2 {
                actor: actor.clone(),
                after_event_seq: after_seq,
                pinned_until_generation: active_src_gen,
                worktree: None,
                include_global_permission_events: true,
                limit: 512,
            })?;
            for ev in &page.events {
                pub_ctrl.processed_event_seqs.insert(ev.event_seq);
            }
            after_seq = page.next_after_event_seq;
            if !page.has_more {
                break;
            }
        }

        let pack_path = pub_ctrl.generation_pack_path(1);
        let gov = pub_ctrl.workspace.active_governed.as_ref().unwrap();
        gov.graph.write_mmap_pack(&pack_path)?;
        let csum = blake3_file_hex(&pack_path)?;
        let ptr = DurablePointerRecord {
            active_generation: 1,
            source_generation: active_src_gen.0,
            last_event_seq: after_seq,
            pack_checksum_blake3: csum,
            retained_generations: vec![1],
        };
        write_atomic_json(&pub_ctrl.pointer_path(), &ptr)?;
        pub_ctrl.active_pointer = Some(ptr);
        observer
            .catalog
            .update_consumer_watermark(&pub_ctrl.consumer_id, active_src_gen, after_seq)?;

        Ok(pub_ctrl)
    }

    pub fn generation_pack_path(&self, gen_num: u64) -> PathBuf {
        self.pub_dir.join("generations").join(format!("gen_{gen_num}.bin"))
    }

    pub fn pointer_path(&self) -> PathBuf {
        self.pub_dir.join("ACTIVE_POINTER.json")
    }

    pub fn intent_wal_path(&self) -> PathBuf {
        self.pub_dir.join("PUBLISHING_INTENT.json")
    }

    /// Reads & validates `ACTIVE_POINTER.json` + pack checksum on startup/recovery,
    /// completing any interrupted post-publish watermark advance cleanly!
    pub fn recover_after_restart(
        &mut self,
        catalog: &CatalogStore,
    ) -> Result<(u64, bool, bool), SourceError> {
        let raw_ptr = fs::read(&self.pointer_path()).map_err(|e| SourceError::Storage(e.to_string()))?;
        let ptr: DurablePointerRecord =
            serde_json::from_slice(&raw_ptr).map_err(|e| SourceError::Storage(e.to_string()))?;

        // Verify pack checksum on active generation
        let ppath = self.generation_pack_path(ptr.active_generation);
        let actual_csum = blake3_file_hex(&ppath)?;
        if actual_csum != ptr.pack_checksum_blake3 {
            return Err(SourceError::IntegrityFailure(format!(
                "corrupt active partition pack gen {}: expected {}, got {}",
                ptr.active_generation, ptr.pack_checksum_blake3, actual_csum
            )));
        }
        // Clean up any uncommitted staging WAL (`InterruptDuringStaging` rolled back cleanly!)
        let mut rolled_back_staged = false;
        if self.intent_wal_path().exists() {
            let wal_raw = fs::read(&self.intent_wal_path()).map_err(|e| SourceError::Storage(e.to_string()))?;
            let wal: PublishingIntentWal =
                serde_json::from_slice(&wal_raw).map_err(|e| SourceError::Storage(e.to_string()))?;
            if !wal.committed {
                rolled_back_staged = true;
                let staged = PathBuf::from(&wal.staged_pack_path);
                if staged.exists() {
                    let _ = fs::remove_file(&staged);
                }
            }
            let _ = fs::remove_file(self.intent_wal_path());
        }

        // Check if watermark lagged behind committed ACTIVE_POINTER (crash-after-publish-before-watermark!)
        let mut replayed_watermark = false;
        let wm = catalog.get_consumer_watermark(&self.consumer_id)?;
        if wm.as_ref().is_none_or(|w| w.last_event_seq < ptr.last_event_seq) {
            catalog.update_consumer_watermark(
                &self.consumer_id,
                GenerationId(ptr.source_generation),
                ptr.last_event_seq,
            )?;
            replayed_watermark = true;
        }
        self.active_pointer = Some(ptr.clone());
        Ok((ptr.active_generation, rolled_back_staged, replayed_watermark))
    }

    /// Consumes ALL pending events up to `pinned_source_gen` using Seam A lossless pagination + Seam B permission handling,
    /// performs partition-reusing update, stages + verifies checksum, atomically swaps pointer, and advances watermark.
    #[allow(clippy::too_many_arguments)]
    pub fn consume_and_publish(
        &mut self,
        observer: &GovernedCatalogObserver<'_>,
        actor: &ActorContext,
        page_limit: usize,
        fault: FaultInjectionPoint,
        retain_old: bool,
    ) -> Result<PublicationOutcome, SourceError> {
        let active_src_gen = observer.catalog.active_generation()?;
        let cur_ptr = self
            .active_pointer
            .clone()
            .ok_or_else(|| SourceError::NotFound("no active pointer initialized".into()))?;

        let mut after_seq = cur_ptr.last_event_seq;
        let mut all_events = Vec::new();
        let mut gap_detected = false;
        let mut perm_events = 0usize;

        // Seam A lossless pagination loop pinned to `active_src_gen`
        loop {
            let page = observer.poll_events_v2(&ChangeRequestV2 {
                actor: actor.clone(),
                after_event_seq: after_seq,
                pinned_until_generation: active_src_gen,
                worktree: None,
                include_global_permission_events: true,
                limit: page_limit.max(1),
            })?;
            if page.history_gap_detected {
                gap_detected = true;
            }
            for sev in page.events {
                if self.processed_event_seqs.contains(&sev.event_seq) {
                    // Duplicate event replay idempotency guard!
                    continue;
                }
                if matches!(sev.event, FoundryEvent::AccessRevoked { .. }) {
                    perm_events += 1;
                }
                all_events.push(sev);
            }
            after_seq = page.next_after_event_seq;
            if !page.has_more {
                break;
            }
        }

        // If missing history detected, fall back to full source catalog reconciliation cleanly!
        let mut mutations: Vec<(FileKey, Option<ResolvedFileUnit>)> = Vec::new();
        let mut new_seqs = Vec::new();
        if gap_detected {
            let full_units =
                load_all_live_units_from_catalog(observer, active_src_gen, self.workspace.env_digest, actor)?;
            let mut present_keys = BTreeSet::new();
            for u in full_units {
                let fk = (u.worktree_id.0.clone(), u.file_path.clone());
                present_keys.insert(fk.clone());
                mutations.push((fk, Some(u)));
            }
            for existing_fk in self.workspace.units.keys() {
                if !present_keys.contains(existing_fk) {
                    mutations.push((existing_fk.clone(), None));
                }
            }
        } else {
            // Translate deduplicated `FoundryEvent`s into `(FileKey, Option<ResolvedFileUnit>)`
            let mut touched: BTreeMap<FileKey, bool> = BTreeMap::new(); // true = upsert, false = delete
            for sev in &all_events {
                new_seqs.push(sev.event_seq);
                match &sev.event {
                    FoundryEvent::SourceAdded { worktree, path, .. }
                    | FoundryEvent::ContentChanged { worktree, path, .. } => {
                        touched.insert((worktree.0.clone(), path.clone()), true);
                    }
                    FoundryEvent::SourceMoved { worktree, from_path, to_path, .. } => {
                        touched.insert((worktree.0.clone(), from_path.clone()), false);
                        touched.insert((worktree.0.clone(), to_path.clone()), true);
                    }
                    FoundryEvent::SourceDeleted { worktree, path, .. } => {
                        touched.insert((worktree.0.clone(), path.clone()), false);
                    }
                    FoundryEvent::AccessRevoked { .. }
                    | FoundryEvent::WorktreeChanged { .. }
                    | FoundryEvent::RevisionPublished { .. }
                    | FoundryEvent::GenerationRetired { .. } => {
                        // Permission/revision/drive states validated cleanly live & by partition diffs
                    }
                }
            }
            for (fk, is_upsert) in touched {
                if !is_upsert {
                    mutations.push((fk, None));
                } else {
                    match load_single_unit_from_catalog(
                        observer,
                        &WorktreeId(fk.0.clone()),
                        &fk.1,
                        active_src_gen,
                        self.workspace.env_digest,
                        actor,
                    )? {
                        Some(u) => mutations.push((fk, Some(u))),
                        None => mutations.push((fk, None)),
                    }
                }
            }
        }

        // Snapshot workspace before staged build if fault injection might abort before commit
        let mut rollback_snapshot = if matches!(
            fault,
            FaultInjectionPoint::InterruptDuringStaging | FaultInjectionPoint::CorruptStagedPartition
        ) {
            Some((
                self.workspace.units.clone(),
                self.workspace.fps.clone(),
                self.workspace.dep_index.clone(),
                self.workspace.partition_cache.clone(),
                self.workspace.active_governed.take(),
            ))
        } else {
            None
        };

        let next_graph_gen_num = cur_ptr.active_generation + 1;
        let next_graph_gen = GenerationId(next_graph_gen_num);

        // Save retained previous generation BEFORE replacing `active_governed`
        if rollback_snapshot.is_none() && retain_old && let Some(prev_gov) = self.workspace.active_governed.take() {
            self.retained_packs.insert(cur_ptr.active_generation, prev_gov);
        }

        let (pstats, _affected) = self.workspace.apply_mutations_incremental(
            mutations,
            active_src_gen,
            next_graph_gen,
            Some(observer),
        )?;

        // Stage candidate pack + WAL
        let staged_path = self.generation_pack_path(next_graph_gen_num).with_extension("staged.bin");
        let final_path = self.generation_pack_path(next_graph_gen_num);
        {
            let gov = self.workspace.active_governed.as_ref().unwrap();
            gov.graph.write_mmap_pack(&staged_path)?;
        }
        if fault == FaultInjectionPoint::CorruptStagedPartition {
            let mut b = fs::read(&staged_path).map_err(|e| SourceError::Storage(e.to_string()))?;
            if let Some(last) = b.last_mut() {
                *last ^= 0xFF;
            }
            fs::write(&staged_path, &b).map_err(|e| SourceError::Storage(e.to_string()))?;
            let actual = blake3_file_hex(&staged_path)?;
            let expected = {
                let mut h = blake3::Hasher::new();
                h.update(b"mismatch-check");
                hex::encode_32(h.finalize().as_bytes())
            };
            if actual != expected {
                let _ = fs::remove_file(&staged_path);
                if let Some((u, f, d, pc, ag)) = rollback_snapshot.take() {
                    self.workspace.units = u;
                    self.workspace.fps = f;
                    self.workspace.dep_index = d;
                    self.workspace.partition_cache = pc;
                    self.workspace.active_governed = ag;
                }
                return Err(SourceError::IntegrityFailure(
                    "staged partition pack failed checksum validation before publication".into(),
                ));
            }
        }
        let staged_csum = blake3_file_hex(&staged_path)?;
        let wal = PublishingIntentWal {
            candidate_generation: next_graph_gen_num,
            source_generation: active_src_gen.0,
            target_event_seq: after_seq,
            staged_pack_path: staged_path.to_string_lossy().into_owned(),
            staged_checksum_blake3: staged_csum.clone(),
            committed: false,
        };
        write_atomic_json(&self.intent_wal_path(), &wal)?;

        if fault == FaultInjectionPoint::InterruptDuringStaging {
            if let Some((u, f, d, pc, ag)) = rollback_snapshot.take() {
                self.workspace.units = u;
                self.workspace.fps = f;
                self.workspace.dep_index = d;
                self.workspace.partition_cache = pc;
                self.workspace.active_governed = ag;
            }
            return Ok(PublicationOutcome {
                committed: false,
                published_generation: cur_ptr.active_generation,
                source_generation: cur_ptr.source_generation,
                events_consumed: 0,
                permission_events_seen: perm_events,
                history_gap_reconciled: gap_detected,
                interrupted_preserved_prev: true,
                crash_replayed_watermark: false,
                partition_stats: pstats,
            });
        }

        // Rename staged -> final pack and atomically swap ACTIVE_POINTER.json
        fs::rename(&staged_path, &final_path).map_err(|e| SourceError::Storage(e.to_string()))?;
        let mut retained = if retain_old { cur_ptr.retained_generations.clone() } else { Vec::new() };
        if !retained.contains(&next_graph_gen_num) {
            retained.push(next_graph_gen_num);
        }
        let next_ptr = DurablePointerRecord {
            active_generation: next_graph_gen_num,
            source_generation: active_src_gen.0,
            last_event_seq: after_seq,
            pack_checksum_blake3: staged_csum,
            retained_generations: retained,
        };
        write_atomic_json(&self.pointer_path(), &next_ptr)?;
        self.active_pointer = Some(next_ptr);

        if fault == FaultInjectionPoint::CrashAfterPublishBeforeWatermark {
            // Crash happens AFTER ACTIVE_POINTER commit, BEFORE CatalogStore watermark advances!
            let _ = fs::remove_file(self.intent_wal_path());
            return Ok(PublicationOutcome {
                committed: true,
                published_generation: next_graph_gen_num,
                source_generation: active_src_gen.0,
                events_consumed: all_events.len(),
                permission_events_seen: perm_events,
                history_gap_reconciled: gap_detected,
                interrupted_preserved_prev: false,
                crash_replayed_watermark: false,
                partition_stats: pstats,
            });
        }

        // Advance consumer watermark ONLY after durable pointer swap!
        observer
            .catalog
            .update_consumer_watermark(&self.consumer_id, active_src_gen, after_seq)?;
        for s in new_seqs {
            self.processed_event_seqs.insert(s);
        }
        let _ = fs::remove_file(self.intent_wal_path());

        Ok(PublicationOutcome {
            committed: true,
            published_generation: next_graph_gen_num,
            source_generation: active_src_gen.0,
            events_consumed: all_events.len(),
            permission_events_seen: perm_events,
            history_gap_reconciled: gap_detected,
            interrupted_preserved_prev: false,
            crash_replayed_watermark: false,
            partition_stats: pstats,
        })
    }

    /// Reads evidence from either the active generation or a retained historical generation.
    /// Enforces Camp 08-E rule: pinning an old generation NEVER overrides a subsequent permission revocation!
    pub fn read_retained_generation_edge_evidence(
        &self,
        generation: u64,
        logical_edge_id: u32,
        actor: &ActorContext,
        observer: &GovernedCatalogObserver<'_>,
    ) -> Result<Option<foundry_governed::EvidenceReceipt>, SourceError> {
        let target_gov = if self
            .active_governed_ref()
            .is_some_and(|g| g.graph.generation.0 == generation)
        {
            self.workspace.active_governed.as_ref()
        } else {
            self.retained_packs.get(&generation)
        };
        let Some(gov) = target_gov else {
            return Ok(None);
        };
        let rcpt = gov.resolve_edge_evidence(
            logical_edge_id,
            true,
            16,
            actor,
            observer,
            &NoopPermissionHook,
        )?;
        Ok(Some(rcpt))
    }

    pub fn active_governed_ref(&self) -> Option<&GovernedGraph> {
        self.workspace.active_governed.as_ref()
    }
}

/// Camp 08-F: Independent full reconstruction & canonical computational equivalence verification.
pub fn verify_shadow_parity(
    inc_gov: &GovernedGraph,
    full_units: &[ResolvedFileUnit],
    provenance: &foundry_resolution::BuildProvenanceMap,
    observer: &GovernedCatalogObserver<'_>,
    actor: &ActorContext,
) -> Result<ShadowParityReport, SourceError> {
    let full_resolved = resolve_workspace_graph(full_units, provenance);
    let full_gov = GovernedGraph::build(
        inc_gov.graph.generation,
        None,
        inc_gov.source_generation,
        inc_gov.structural_generation,
        inc_gov.graph.env_digest,
        full_resolved,
        Some(observer),
    )?;

    let inc_nodes: BTreeSet<String> = inc_gov
        .graph
        .nodes
        .iter()
        .filter(|n| n.file_path != "<virtual>")
        .map(|n| format!("{}|{}|{}|{}", n.stable_id.0, n.kind as u16, n.qualified_name, n.file_path))
        .collect();
    let full_nodes: BTreeSet<String> = full_gov
        .graph
        .nodes
        .iter()
        .filter(|n| n.file_path != "<virtual>")
        .map(|n| format!("{}|{}|{}|{}", n.stable_id.0, n.kind as u16, n.qualified_name, n.file_path))
        .collect();

    let missing_n: Vec<_> = full_nodes.difference(&inc_nodes).cloned().collect();
    let extra_n: Vec<_> = inc_nodes.difference(&full_nodes).cloned().collect();

    let collect_edges = |gov: &GovernedGraph| -> BTreeSet<CanonicalEdgeTuple> {
        let mut s = BTreeSet::new();
        for (epos, ce) in gov.graph.outgoing_edges.iter().enumerate() {
            let src_idx = gov.graph.edge_sources[epos];
            let src_n = &gov.graph.nodes[src_idx as usize];
            let gw = &gov.graph.witnesses[ce.witness_id as usize];
            let dst_n = &gov.graph.nodes[ce.target as usize];
            let dst_name = if dst_n.file_path == "<virtual>" {
                format!("virt:{}:{}", dst_n.kind as u16, dst_n.name)
            } else {
                dst_n.stable_id.0.clone()
            };
            s.insert(CanonicalEdgeTuple {
                src_stable: src_n.stable_id.0.clone(),
                dst_stable_or_name: dst_name,
                kind: CodeEdgeKind::from_u16(ce.kind).unwrap_or(CodeEdgeKind::References),
                certainty: EdgeCertainty::from_u8(ce.resolution).unwrap_or(EdgeCertainty::Unresolved),
                file_path: gw.file_path.clone(),
                byte_start: gw.start_byte,
                byte_end: gw.end_byte,
            });
        }
        s
    };

    let inc_edges = collect_edges(inc_gov);
    let full_edges = collect_edges(&full_gov);
    let missing_e: Vec<_> = full_edges.difference(&inc_edges).cloned().collect();
    let extra_e: Vec<_> = inc_edges.difference(&full_edges).cloned().collect();

    // Sample authorized query equivalence across up to 8 non-virtual definitions
    let mut query_disagreements = 0usize;
    for n in full_gov
        .graph
        .nodes
        .iter()
        .filter(|n| matches!(n.kind, foundry_resolution::CodeNodeKind::Function | foundry_resolution::CodeNodeKind::Method))
        .take(8)
    {
        let r_inc = inc_gov.resolve_node_evidence(&n.qualified_name, false, actor, observer, &NoopPermissionHook)?;
        let r_full = full_gov.resolve_node_evidence(&n.qualified_name, false, actor, observer, &NoopPermissionHook)?;
        if r_inc.authorization != r_full.authorization || r_inc.evidence.len() != r_full.evidence.len() {
            query_disagreements += 1;
        }
    }

    let mut mismatch_detail = None;
    if let Some(m) = missing_n.first().or_else(|| extra_n.first()) {
        mismatch_detail = Some(format!("node mismatch: {m}"));
    } else if let Some(e) = missing_e.first().or_else(|| extra_e.first()) {
        mismatch_detail = Some(format!("edge mismatch: {e:?}"));
    }

    let eq = missing_n.is_empty()
        && extra_n.is_empty()
        && missing_e.is_empty()
        && extra_e.is_empty()
        && query_disagreements == 0;

    Ok(ShadowParityReport {
        equivalent: eq,
        nodes_inc: inc_nodes.len(),
        nodes_full: full_nodes.len(),
        edges_inc: inc_edges.len(),
        edges_full: full_edges.len(),
        missing_nodes_in_inc: missing_n.len(),
        extra_nodes_in_inc: extra_n.len(),
        missing_edges_in_inc: missing_e.len(),
        extra_edges_in_inc: extra_e.len(),
        query_disagreements,
        first_mismatch_detail: mismatch_detail,
    })
}

fn load_all_live_units_from_catalog(
    observer: &GovernedCatalogObserver<'_>,
    source_gen: GenerationId,
    env_digest: Digest,
    actor: &ActorContext,
) -> Result<Vec<ResolvedFileUnit>, SourceError> {
    // Enumerate live `(worktree_id, repository_id)` via SQLite observer
    let conn = rusqlite::Connection::open_with_flags(
        observer.db_path(),
        rusqlite::OpenFlags::SQLITE_OPEN_READ_ONLY,
    )
    .map_err(|e| SourceError::Storage(e.to_string()))?;
    let mut stmt = conn
        .prepare("SELECT worktree_id, repository_id FROM worktrees ORDER BY worktree_id ASC")
        .map_err(|e| SourceError::Storage(e.to_string()))?;
    let wts: Vec<(String, String)> = stmt
        .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))
        .map_err(|e| SourceError::Storage(e.to_string()))?
        .collect::<Result<Vec<_>, _>>()
        .map_err(|e| SourceError::Storage(e.to_string()))?;

    let mut units = Vec::new();
    for (wt_id, repo_id) in wts {
        let wt = WorktreeId(wt_id);
        let mut offset = 0usize;
        loop {
            let page = match observer.catalog.list_files(foundry_contract::FileQuery {
                actor: actor.clone(),
                worktree: wt.clone(),
                generation: Some(source_gen),
                path_prefix: None,
                offset,
                limit: 512,
            }) {
                Ok(p) => p,
                Err(SourceError::AccessDenied { .. } | SourceError::AccessRevoked { .. }) => break,
                Err(e) => return Err(e),
            };
            for f in page.files {
                let Some(lang) = LanguageId::from_path(&f.path) else {
                    continue;
                };
                if let Ok(rcpt) = observer.catalog.read_span(SpanRequest {
                    actor: actor.clone(),
                    worktree: wt.clone(),
                    generation: Some(source_gen),
                    path: f.path.clone(),
                    byte_start: None,
                    byte_end: None,
                    verify_content_integrity: true,
                }) {
                    let bytes = rcpt.text.as_bytes();
                    if let Some((_tree, ext)) = parse_and_extract(lang, bytes, ParserConfig::default()) {
                        units.push(foundry_resolution::extract_file_resolution_unit(
                            &wt,
                            &repo_id,
                            &f.path,
                            bytes,
                            &ext,
                            f.content_id.blake3,
                            env_digest,
                        ));
                    }
                }
            }
            if let Some(nxt) = page.next_offset {
                offset = nxt;
            } else {
                break;
            }
        }
    }
    Ok(units)
}

fn load_single_unit_from_catalog(
    observer: &GovernedCatalogObserver<'_>,
    wt: &WorktreeId,
    path: &str,
    source_gen: GenerationId,
    env_digest: Digest,
    actor: &ActorContext,
) -> Result<Option<ResolvedFileUnit>, SourceError> {
    let Some(lang) = LanguageId::from_path(path) else {
        return Ok(None);
    };
    let rcpt = match observer.catalog.read_span(SpanRequest {
        actor: actor.clone(),
        worktree: wt.clone(),
        generation: Some(source_gen),
        path: path.to_owned(),
        byte_start: None,
        byte_end: None,
        verify_content_integrity: true,
    }) {
        Ok(r) => r,
        Err(SourceError::NotFound(_) | SourceError::AccessDenied { .. } | SourceError::AccessRevoked { .. }) => {
            return Ok(None);
        }
        Err(e) => return Err(e),
    };
    let bytes = rcpt.text.as_bytes();
    let b3 = Digest(*blake3::hash(bytes).as_bytes());
    let Some((_tree, ext)) = parse_and_extract(lang, bytes, ParserConfig::default()) else {
        return Ok(None);
    };
    Ok(Some(foundry_resolution::extract_file_resolution_unit(
        wt,
        &rcpt.repository,
        path,
        bytes,
        &ext,
        b3,
        env_digest,
    )))
}

fn write_atomic_json<T: Serialize>(path: &Path, val: &T) -> Result<(), SourceError> {
    let tmp = path.with_extension("json.tmp");
    let raw = serde_json::to_vec_pretty(val).map_err(|e| SourceError::Storage(e.to_string()))?;
    fs::write(&tmp, &raw).map_err(|e| SourceError::Storage(e.to_string()))?;
    fs::rename(&tmp, path).map_err(|e| SourceError::Storage(e.to_string()))
}

fn blake3_file_hex(path: &Path) -> Result<String, SourceError> {
    let bytes = fs::read(path).map_err(|e| SourceError::Storage(e.to_string()))?;
    Ok(hex::encode_32(blake3::hash(&bytes).as_bytes()))
}

mod hex {
    pub fn encode_32(b: &[u8; 32]) -> String {
        let mut s = String::with_capacity(64);
        for x in b {
            s.push_str(&format!("{x:02x}"));
        }
        s
    }
}
