use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};

use foundry_chrysalis::SymbolPosting;
use foundry_contract::{Digest, GenerationId, WorktreeId};
use foundry_first_breath::EmbeddingUnitInput;
use foundry_genesis::{Bm25FieldWeights, CodeIndexDocument};
use foundry_maintenance::{
    ChangeClass, ChangeClassificationReport, ChrysalisMaintainer, EmbedBackend,
    FileMaintenanceFingerprint, FirstBreathMaintainer, GenesisMaintainer,
    MaintenanceHealthSnapshot, MaintenanceJournal, MaintenancePriority,
    MaintenanceSupervisor, OrganGenerationReport, OrganKind, OrganQueueDepths, PharosMaintainer,
    classify_file_change, compute_maintenance_fingerprint, current_process_memory_mb,
    extract_doc_slice, now_millis, parse_file_for_maintenance,
};
use foundry_reactive_pub::{FileKey, PartitionStrategy};
use foundry_resolution::{BuildProvenanceMap, ResolvedFileUnit, extract_file_resolution_unit};
use foundry_syntax::ExtractedFile;
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ConsistencyPolicy {
    StrictCurrent,
    LatestCoherent,
    AvailableLanes,
    PinnedRevision(u64),
    Historical(u64),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PublicationFaultPoint {
    None,
    AbortStagingBeforePointerSwap,
    CrashAfterCommitBeforeWatermark,
    CorruptStagedManifest,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CoherentCohortPointer {
    pub cohort_id: u64,
    pub source_gen: u64,
    pub structure_gen: u64,
    pub chrysalis_gen: u64,
    pub genesis_gen: u64,
    pub first_breath_gen: u64,
    pub pharos_gen: u64,
    pub permission_epoch: u64,
    pub manifest_blake3: String,
    pub published_ms: u64,
    pub degraded_semantic: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GenerationViewResolution {
    pub admissible: bool,
    pub policy: ConsistencyPolicy,
    pub cohort_id: u64,
    pub source_gen: u64,
    pub available_lanes: Vec<OrganKind>,
    pub degraded_semantic: bool,
    pub reason: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DifferentialApplySummary {
    pub change_class: ChangeClass,
    pub parsed: bool,
    pub chrysalis_updated: bool,
    pub genesis_updated: bool,
    pub e1_reembedded_units: usize,
    pub pharos_updated: bool,
    pub pharos_partitions_reused: usize,
    pub pharos_partitions_rebuilt: usize,
    pub ignored_duplicate_or_noop: bool,
}

/// Coordinates independent organ generations, differential change routing, ACL epochs,
/// pinned cohorts, and atomic manifest pointer publication (Camp 09-07).
pub struct GenerationCoordinator {
    pub pub_dir: PathBuf,
    pub worktree_id: WorktreeId,
    pub repository_name: String,
    pub env_digest: Digest,
    pub weights: Bm25FieldWeights,
    pub generations: OrganGenerationReport,
    pub source_files: BTreeMap<String, Vec<u8>>,
    pub extracted_cache: BTreeMap<String, ExtractedFile>,
    pub fingerprints: BTreeMap<String, FileMaintenanceFingerprint>,
    pub resolved_units: BTreeMap<String, ResolvedFileUnit>,
    pub acl_revoked_paths: BTreeSet<String>,
    pub chrysalis: ChrysalisMaintainer,
    pub genesis: GenesisMaintainer,
    pub first_breath: FirstBreathMaintainer,
    pub pharos: PharosMaintainer,
    pub active_pointer: Option<CoherentCohortPointer>,
    pub historical_cohorts: BTreeMap<u64, CoherentCohortPointer>,
    pub pinned_cohorts: BTreeSet<u64>,
    pub last_full_parity_ok: bool,
    pub last_full_parity_ms: Option<u64>,
    next_doc_id: u32,
}

impl GenerationCoordinator {
    pub fn initialize_empty(
        pub_dir: impl AsRef<Path>,
        worktree_id: WorktreeId,
        repository_name: &str,
        compaction_threshold: usize,
    ) -> Result<Self, String> {
        let dir = pub_dir.as_ref().to_path_buf();
        fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
        let env_digest = Digest::from_blake3(b"fdr09-living-index-env-v1");
        let provenance = BuildProvenanceMap::default();
        let (pharos, _) = PharosMaintainer::build_cold(
            PartitionStrategy::File,
            env_digest,
            provenance,
            Vec::new(),
            GenerationId(0),
            None,
        )
        .map_err(|e| format!("{e}"))?;
        let first_breath = FirstBreathMaintainer::open(&dir.join("e1-vector-cache.sqlite"))
            .map_err(|e| format!("{e}"))?;

        Ok(Self {
            pub_dir: dir,
            worktree_id,
            repository_name: repository_name.to_owned(),
            env_digest,
            weights: Bm25FieldWeights::default(),
            generations: OrganGenerationReport {
                source_gen: 0,
                structure_gen: 0,
                chrysalis_gen: 0,
                genesis_gen: 0,
                first_breath_gen: 0,
                pharos_gen: 0,
                permission_epoch: 1,
            },
            source_files: BTreeMap::new(),
            extracted_cache: BTreeMap::new(),
            fingerprints: BTreeMap::new(),
            resolved_units: BTreeMap::new(),
            acl_revoked_paths: BTreeSet::new(),
            chrysalis: ChrysalisMaintainer::new(compaction_threshold),
            genesis: GenesisMaintainer::new(Bm25FieldWeights::default()),
            first_breath,
            pharos,
            active_pointer: None,
            historical_cohorts: BTreeMap::new(),
            pinned_cohorts: BTreeSet::new(),
            last_full_parity_ok: true,
            last_full_parity_ms: Some(now_millis()),
            next_doc_id: 1,
        })
    }

    pub fn update_permission_acl(&mut self, revoked_paths: BTreeSet<String>, journal: Option<&MaintenanceJournal>) -> u64 {
        self.generations.permission_epoch += 1;
        self.acl_revoked_paths = revoked_paths;
        if let Some(j) = journal {
            let _ = j.ingest_event(
                &self.worktree_id,
                "<acl>",
                "acl_transition",
                "permission_or_acl_change",
                self.generations.source_gen,
                self.generations.permission_epoch,
                Digest::from_blake3(&self.generations.permission_epoch.to_le_bytes()),
            );
            let gens = [
                self.generations.source_gen,
                self.generations.structure_gen,
                self.generations.chrysalis_gen,
                self.generations.genesis_gen,
                self.generations.first_breath_gen,
                self.generations.pharos_gen,
                self.generations.permission_epoch,
            ];
            let _ = j.update_organ_generations(
                &gens,
                self.generations.source_gen,
                self.generations.source_gen,
                self.generations.permission_epoch,
            );
        }
        self.generations.permission_epoch
    }

    /// Processes a single file upsert or delete differentially across all Foundry organs,
    /// obeying the Section 5 Change-Economy Contract (zero wasted work for unchanged lanes).
    pub fn apply_file_change(
        &mut self,
        rel_path: &str,
        new_bytes: Option<Vec<u8>>,
        is_branch_switch: bool,
        backend: &mut dyn EmbedBackend,
        supervisor: Option<&mut MaintenanceSupervisor>,
    ) -> Result<DifferentialApplySummary, String> {
        let prev_fp = self.fingerprints.get(rel_path);
        let new_dig = new_bytes
            .as_ref()
            .map(|b| Digest::from_blake3(b))
            .unwrap_or(Digest::ZERO);

        if let Some(prev) = prev_fp
            && let Some(_) = &new_bytes
            && prev.content_blake3 == new_dig
        {
            return Ok(DifferentialApplySummary {
                change_class: ChangeClass::IdenticalCopyOrReplay,
                parsed: false,
                chrysalis_updated: false,
                genesis_updated: false,
                e1_reembedded_units: 0,
                pharos_updated: false,
                pharos_partitions_reused: self.pharos.workspace.partition_cache.len(),
                pharos_partitions_rebuilt: 0,
                ignored_duplicate_or_noop: true,
            });
        }

        self.generations.source_gen += 1;

        let (next_extracted, next_fp, report): (
            Option<ExtractedFile>,
            Option<FileMaintenanceFingerprint>,
            ChangeClassificationReport,
        ) = match &new_bytes {
            Some(bytes) => {
                let ext = parse_file_for_maintenance(rel_path, bytes)
                    .ok_or_else(|| format!("unsupported file language: {rel_path}"))?;
                let fp = compute_maintenance_fingerprint(rel_path, bytes, &ext);
                let rep = classify_file_change(prev_fp, Some(&fp), is_branch_switch, false);
                (Some(ext), Some(fp), rep)
            }
            None => {
                let rep = classify_file_change(prev_fp, None, is_branch_switch, false);
                (None, None, rep)
            }
        };

        let mut summary = DifferentialApplySummary {
            change_class: report.class,
            parsed: new_bytes.is_some(),
            chrysalis_updated: false,
            genesis_updated: false,
            e1_reembedded_units: 0,
            pharos_updated: false,
            pharos_partitions_reused: self.pharos.workspace.partition_cache.len(),
            pharos_partitions_rebuilt: 0,
            ignored_duplicate_or_noop: false,
        };

        // Short-circuit pure formatting changes cleanly while updating raw source digest
        if report.class == ChangeClass::WhitespaceOrFormattingOnly {
            if let (Some(bytes), Some(fp)) = (new_bytes, next_fp) {
                self.source_files.insert(rel_path.to_owned(), bytes);
                self.fingerprints.insert(rel_path.to_owned(), fp);
            }
            return Ok(summary);
        }

        if let (Some(bytes), Some(ext), Some(fp)) = (&new_bytes, &next_extracted, &next_fp) {
            self.generations.structure_gen += 1;
            self.source_files.insert(rel_path.to_owned(), bytes.clone());
            self.extracted_cache.insert(rel_path.to_owned(), ext.clone());
            self.fingerprints.insert(rel_path.to_owned(), fp.clone());

            let (postings, gen_docs, e1_units) =
                self.build_symbol_records(rel_path, bytes, ext, fp.content_blake3);

            if report.chrysalis_dirty {
                self.chrysalis.upsert_file_postings(rel_path, postings)?;
                self.generations.chrysalis_gen += 1;
                summary.chrysalis_updated = true;
            }
            if report.genesis_dirty {
                self.genesis.upsert_file_docs(rel_path, gen_docs);
                self.generations.genesis_gen += 1;
                summary.genesis_updated = true;
            }
            if report.e1_dirty || report.class == ChangeClass::DocCommentOnly {
                let embedded = self
                    .first_breath
                    .upsert_file_units(rel_path, &e1_units, backend)
                    .map_err(|e| format!("{e}"))?;
                self.generations.first_breath_gen += 1;
                summary.e1_reembedded_units = embedded;
            }
            if report.pharos_dirty {
                let res_unit = extract_file_resolution_unit(
                    &self.worktree_id,
                    &self.repository_name,
                    rel_path,
                    bytes,
                    ext,
                    fp.content_blake3,
                    self.env_digest,
                );
                self.resolved_units.insert(rel_path.to_owned(), res_unit.clone());
                let fk: FileKey = (self.worktree_id.0.clone(), rel_path.to_owned());
                let (pstats, _) = self
                    .pharos
                    .apply_incremental(
                        vec![(fk, Some(res_unit))],
                        GenerationId(self.generations.source_gen),
                        None,
                        1,
                    )
                    .map_err(|e| format!("{e}"))?;
                self.generations.pharos_gen = self.pharos.graph_generation;
                summary.pharos_updated = true;
                summary.pharos_partitions_reused = pstats.reused_partitions;
                summary.pharos_partitions_rebuilt = pstats.rebuilt_partitions;
            }
        } else {
            // File deleted
            self.generations.structure_gen += 1;
            self.source_files.remove(rel_path);
            self.extracted_cache.remove(rel_path);
            self.fingerprints.remove(rel_path);
            self.resolved_units.remove(rel_path);

            self.chrysalis.upsert_file_postings(rel_path, Vec::new())?;
            self.generations.chrysalis_gen += 1;
            summary.chrysalis_updated = true;

            self.genesis.upsert_file_docs(rel_path, Vec::new());
            self.generations.genesis_gen += 1;
            summary.genesis_updated = true;

            self.first_breath
                .upsert_file_units(rel_path, &[], backend)
                .map_err(|e| format!("{e}"))?;
            self.generations.first_breath_gen += 1;

            let fk: FileKey = (self.worktree_id.0.clone(), rel_path.to_owned());
            let (pstats, _) = self
                .pharos
                .apply_incremental(vec![(fk, None)], GenerationId(self.generations.source_gen), None, 0)
                .map_err(|e| format!("{e}"))?;
            self.generations.pharos_gen = self.pharos.graph_generation;
            summary.pharos_updated = true;
            summary.pharos_partitions_reused = pstats.reused_partitions;
            summary.pharos_partitions_rebuilt = pstats.rebuilt_partitions;
        }

        if let Some(sup) = supervisor {
            let outcome = sup
                .journal
                .ingest_event(
                    &self.worktree_id,
                    rel_path,
                    "file_change",
                    report.class.as_str(),
                    self.generations.source_gen,
                    self.generations.permission_epoch,
                    new_dig,
                )
                .map_err(|e| format!("{e}"))?;
            let _ = sup.journal.mark_processed(&[outcome.seq], 0b0111_1111);
            let gens = [
                self.generations.source_gen,
                self.generations.structure_gen,
                self.generations.chrysalis_gen,
                self.generations.genesis_gen,
                self.generations.first_breath_gen,
                self.generations.pharos_gen,
                self.generations.permission_epoch,
            ];
            let _ = sup.journal.update_organ_generations(
                &gens,
                outcome.seq,
                self.generations.source_gen,
                self.generations.permission_epoch,
            );
            sup.scheduler.enqueue(
                MaintenancePriority::P2ActiveWorktreeSourceAndStructure,
                self.worktree_id.clone(),
                rel_path.to_owned(),
                1,
            );
            let _ = sup.scheduler.pop_next_eligible();
        }

        Ok(summary)
    }

    fn build_symbol_records(
        &mut self,
        rel_path: &str,
        bytes: &[u8],
        ext: &ExtractedFile,
        content_blake3: Digest,
    ) -> (Vec<SymbolPosting>, Vec<CodeIndexDocument>, Vec<EmbeddingUnitInput>) {
        let mut postings = Vec::new();
        let mut docs = Vec::new();
        let mut units = Vec::new();

        for sym in &ext.symbols {
            if sym.kind == foundry_syntax::SymbolKind::Import {
                continue;
            }
            let doc_id = self.next_doc_id;
            self.next_doc_id += 1;

            let s = (sym.start_byte as usize).min(bytes.len());
            let e = (sym.end_byte as usize).min(bytes.len()).max(s);
            let sig_e = (sym.signature_end as usize).min(e).max(s);
            let sig = String::from_utf8_lossy(&bytes[s..sig_e]).into_owned();
            let doc_txt = extract_doc_slice(bytes, sym);
            let body_txt = String::from_utf8_lossy(&bytes[s..e]).into_owned();

            postings.push(SymbolPosting {
                doc_id,
                worktree_idx: 0,
                language: ext.language,
                kind: sym.kind,
                flags: 0,
                start_byte: sym.start_byte,
                end_byte: sym.end_byte,
                signature_end: sym.signature_end,
                content_blake3,
                symbol_name: sym.name.clone(),
                qualified_name: sym.qualified_name.clone(),
                file_path: rel_path.to_owned(),
            });
            docs.push(CodeIndexDocument {
                doc_id,
                worktree_idx: 0,
                language: ext.language,
                kind: sym.kind,
                flags: 0,
                start_byte: sym.start_byte,
                end_byte: sym.end_byte,
                signature_end: sym.signature_end,
                content_blake3,
                qualified_name: sym.qualified_name.clone(),
                symbol_name: sym.name.clone(),
                signature: sig.clone(),
                documentation: doc_txt.clone(),
                file_path: rel_path.to_owned(),
                body_text: body_txt.clone(),
            });
            units.push(EmbeddingUnitInput {
                doc_id,
                language: ext.language,
                kind: sym.kind,
                file_path: rel_path.to_owned(),
                qualified_name: sym.qualified_name.clone(),
                symbol_name: sym.name.clone(),
                container: sym.qualified_name.rsplit_once("::").map(|(c, _)| c).unwrap_or("").to_owned(),
                signature: sig,
                documentation: doc_txt,
                source_body: body_txt,
            });
        }
        (postings, docs, units)
    }

    /// Atomically publishes a coherent multi-organ cohort pointer (or simulates fault injection for Camp 09-08).
    pub fn publish_coherent_cohort(&mut self, fault: PublicationFaultPoint) -> Result<CoherentCohortPointer, String> {
        let next_cohort = self.active_pointer.as_ref().map(|p| p.cohort_id + 1).unwrap_or(1);
        let fb_stats = self.first_breath.stats();
        let mut h = blake3::Hasher::new();
        h.update(&next_cohort.to_le_bytes());
        h.update(&self.generations.source_gen.to_le_bytes());
        h.update(&self.generations.chrysalis_gen.to_le_bytes());
        h.update(&self.generations.genesis_gen.to_le_bytes());
        h.update(&self.generations.pharos_gen.to_le_bytes());
        h.update(&self.generations.permission_epoch.to_le_bytes());
        let pointer = CoherentCohortPointer {
            cohort_id: next_cohort,
            source_gen: self.generations.source_gen,
            structure_gen: self.generations.structure_gen,
            chrysalis_gen: self.generations.chrysalis_gen,
            genesis_gen: self.generations.genesis_gen,
            first_breath_gen: self.generations.first_breath_gen,
            pharos_gen: self.generations.pharos_gen,
            permission_epoch: self.generations.permission_epoch,
            manifest_blake3: Digest(*h.finalize().as_bytes()).to_hex(),
            published_ms: now_millis(),
            degraded_semantic: fb_stats.degraded_semantic_coverage,
        };

        let staging_path = self.pub_dir.join(format!("cohort-{next_cohort}.staged.json"));
        let ptr_path = self.pub_dir.join("active-cohort-pointer.json");

        let mut json_bytes = serde_json::to_vec_pretty(&pointer).map_err(|e| e.to_string())?;
        if fault == PublicationFaultPoint::CorruptStagedManifest {
            json_bytes = b"{CORRUPT_STAGED_MANIFEST".to_vec();
        }
        fs::write(&staging_path, &json_bytes).map_err(|e| e.to_string())?;

        if fault == PublicationFaultPoint::AbortStagingBeforePointerSwap {
            return Err("fault injected: aborted during staging before pointer swap".into());
        }
        // Validate staged JSON checksum before pointer swap
        let parsed: CoherentCohortPointer = serde_json::from_slice(
            &fs::read(&staging_path).map_err(|e| e.to_string())?,
        )
        .map_err(|e| format!("staged manifest validation failed: {e}"))?;

        let tmp_ptr = self.pub_dir.join("active-cohort-pointer.json.tmp");
        fs::write(&tmp_ptr, serde_json::to_vec_pretty(&parsed).map_err(|e| e.to_string())?)
            .map_err(|e| e.to_string())?;
        fs::rename(&tmp_ptr, &ptr_path).map_err(|e| e.to_string())?;
        let _ = fs::remove_file(&staging_path);

        self.active_pointer = Some(parsed.clone());
        self.historical_cohorts.insert(next_cohort, parsed.clone());

        if fault == PublicationFaultPoint::CrashAfterCommitBeforeWatermark {
            return Err("fault injected: crash after pointer commit before caller watermark ack".into());
        }
        Ok(parsed)
    }

    pub fn pin_cohort(&mut self, cohort_id: u64) {
        self.pinned_cohorts.insert(cohort_id);
    }

    pub fn retire_unpinned_before(&mut self, keep_cohort_id: u64) -> usize {
        let mut removed = 0usize;
        let keys: Vec<u64> = self
            .historical_cohorts
            .keys()
            .copied()
            .filter(|k| *k < keep_cohort_id && !self.pinned_cohorts.contains(k))
            .collect();
        for k in keys {
            self.historical_cohorts.remove(&k);
            removed += 1;
        }
        removed
    }

    /// Resolves which organ cohort answers a consumer query under Camp 09-07 consistency policy.
    pub fn resolve_query_view(&self, policy: ConsistencyPolicy) -> GenerationViewResolution {
        let fb_degraded = self.first_breath.stats().degraded_semantic_coverage;
        let mut lanes = vec![
            OrganKind::Source,
            OrganKind::Structure,
            OrganKind::Chrysalis,
            OrganKind::Genesis,
            OrganKind::Pharos,
            OrganKind::Permission,
        ];
        if !fb_degraded {
            lanes.push(OrganKind::FirstBreath);
        }

        match policy {
            ConsistencyPolicy::StrictCurrent => {
                let aligned = self.active_pointer.as_ref().is_some_and(|p| p.source_gen == self.generations.source_gen);
                if aligned && !fb_degraded {
                    GenerationViewResolution {
                        admissible: true,
                        policy,
                        cohort_id: self.active_pointer.as_ref().unwrap().cohort_id,
                        source_gen: self.generations.source_gen,
                        available_lanes: lanes,
                        degraded_semantic: false,
                        reason: "strict_current_aligned".into(),
                    }
                } else {
                    GenerationViewResolution {
                        admissible: false,
                        policy,
                        cohort_id: self.active_pointer.as_ref().map(|p| p.cohort_id).unwrap_or(0),
                        source_gen: self.generations.source_gen,
                        available_lanes: lanes,
                        degraded_semantic: fb_degraded,
                        reason: if fb_degraded {
                            "strict_current_rejected_semantic_offline".into()
                        } else {
                            "strict_current_rejected_unpublished_lag".into()
                        },
                    }
                }
            }
            ConsistencyPolicy::LatestCoherent => match &self.active_pointer {
                Some(p) => GenerationViewResolution {
                    admissible: true,
                    policy,
                    cohort_id: p.cohort_id,
                    source_gen: p.source_gen,
                    available_lanes: lanes,
                    degraded_semantic: p.degraded_semantic,
                    reason: "latest_coherent_cohort".into(),
                },
                None => GenerationViewResolution {
                    admissible: false,
                    policy,
                    cohort_id: 0,
                    source_gen: 0,
                    available_lanes: Vec::new(),
                    degraded_semantic: fb_degraded,
                    reason: "no_coherent_cohort_published".into(),
                },
            },
            ConsistencyPolicy::AvailableLanes => GenerationViewResolution {
                admissible: true,
                policy,
                cohort_id: self.active_pointer.as_ref().map(|p| p.cohort_id).unwrap_or(0),
                source_gen: self.generations.source_gen,
                available_lanes: lanes,
                degraded_semantic: fb_degraded,
                reason: if fb_degraded {
                    "serving_available_non_neural_lanes".into()
                } else {
                    "serving_all_lanes".into()
                },
            },
            ConsistencyPolicy::PinnedRevision(c) | ConsistencyPolicy::Historical(c) => {
                match self.historical_cohorts.get(&c) {
                    Some(p) => GenerationViewResolution {
                        admissible: true,
                        policy,
                        cohort_id: p.cohort_id,
                        source_gen: p.source_gen,
                        available_lanes: lanes,
                        degraded_semantic: p.degraded_semantic,
                        reason: "resolved_pinned_or_historical_cohort".into(),
                    },
                    None => GenerationViewResolution {
                        admissible: false,
                        policy,
                        cohort_id: c,
                        source_gen: 0,
                        available_lanes: Vec::new(),
                        degraded_semantic: fb_degraded,
                        reason: "requested_cohort_retired_or_missing".into(),
                    },
                }
            }
        }
    }

    pub fn health_snapshot(&self, supervisor: Option<&MaintenanceSupervisor>) -> MaintenanceHealthSnapshot {
        let fb = self.first_breath.stats();
        let active_src = self.active_pointer.as_ref().map(|p| p.source_gen).unwrap_or(0);
        let lag = self.generations.source_gen.saturating_sub(active_src);
        let (j_pending, s_pending, coal, filt, quar, off, bp) = match supervisor {
            Some(sup) => {
                let mut q = Vec::new();
                let mut o = Vec::new();
                for (id, m) in &sup.mounts {
                    match m.mount_state {
                        foundry_maintenance::RootMountState::VolumeMismatchQuarantined => q.push(id.0.clone()),
                        foundry_maintenance::RootMountState::OfflineDisconnected => o.push(id.0.clone()),
                        _ => {}
                    }
                }
                (
                    sup.journal.pending_count().unwrap_or(0),
                    sup.scheduler.pending_len(),
                    sup.scheduler.coalescing_ratio(),
                    sup.filtered_self_events,
                    q,
                    o,
                    sup.scheduler.mode(),
                )
            }
            None => (
                0,
                0,
                1.0,
                0,
                Vec::new(),
                Vec::new(),
                foundry_maintenance::BackpressureMode::Normal,
            ),
        };

        MaintenanceHealthSnapshot {
            schema_version: "fdr09-health-v1".into(),
            captured_ms: now_millis(),
            generations: self.generations.clone(),
            generation_lag: lag,
            queues: OrganQueueDepths {
                journal_pending: j_pending,
                scheduler_pending: s_pending,
                first_breath_offline_queue: fb.pending_offline_queue,
            },
            coalescing_ratio: coal,
            memory_working_set_mb: current_process_memory_mb(),
            backpressure_mode: bp,
            degraded_semantic_coverage: fb.degraded_semantic_coverage,
            filtered_self_events: filt,
            quarantined_worktrees: quar,
            offline_worktrees: off,
            last_full_parity_ok: self.last_full_parity_ok,
            last_full_parity_ms: self.last_full_parity_ms,
        }
    }
}
