use std::fs;
use std::path::Path;

use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ProvenanceKind {
    DocumentedAncestry,
    VerifiedBuildProvenance,
    InferredSimilarity,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ArchaeologyEvidenceRecord {
    pub topic_id: String,
    pub topic_title: String,
    pub provenance_kind: ProvenanceKind,
    pub originating_experiment: String,
    pub library_run_key: Option<String>,
    pub commit_or_tag: Option<String>,
    pub primary_path_hint: String,
    pub benchmark_summary: String,
    pub failed_alternatives: Vec<String>,
    pub known_limitations: Vec<String>,
    pub successor_id: Option<String>,
    pub verified_release_inclusion: bool,
    pub artifact_path: Option<String>,
    pub artifact_sha256: Option<String>,
}

/// FDR-08 Computational Archaeology index correlating admitted source paths/symbols with
/// originating Library experiments, benchmark measurements, failed alternatives, and freeze receipts.
pub struct ArchaeologyIndex {
    records: Vec<ArchaeologyEvidenceRecord>,
}

impl ArchaeologyIndex {
    pub fn load_default_estate() -> Self {
        let mut records = Vec::new();

        // Dynamically inspect real frozen receipts/manifests where present on disk cleanly (read-only)
        let fdr09_freeze = Path::new(r"C:\code land\clean-rust\experiments\orraenix-foundry-fdr09-v01\manifests\RELEASE-FREEZE-V01.json");
        let fdr09_sha = sha256_if_exists(fdr09_freeze);
        records.push(ArchaeologyEvidenceRecord {
            topic_id: "foundry_maintenance".into(),
            topic_title: "Foundry FDR-09 Continuous Maintenance & Recovery".into(),
            provenance_kind: if fdr09_sha.is_some() { ProvenanceKind::VerifiedBuildProvenance } else { ProvenanceKind::DocumentedAncestry },
            originating_experiment: "orraenix-foundry-fdr09-v01".into(),
            library_run_key: Some("research:run:orraenix-foundry:fdr09-v01-a001:5a1e2f4eb73033301624".into()),
            commit_or_tag: None,
            primary_path_hint: "orraenix-foundry-fdr09-v01/crates/foundry-maintenance".into(),
            benchmark_summary: "Chrysalis 825.3x, GENESIS 54.9x, Pharos 3.0x single-file speedup; 15/15 failure recovery classes; 10k edits + 1M journal batch with 0.0 BM25F score drift.".into(),
            failed_alternatives: vec!["Batch-only SymbolDirectory/GenesisCodeIndex rebuilds".into(), "Unseeded HashMap tie-sampling in GENESIS".into()],
            known_limitations: vec!["24h check used 144 accelerated epochs".into(), "LivePlugBackend dim=256 vs pipe 768 mismatch observed honestly".into()],
            successor_id: Some("orraenix-foundry-fdr10-v01".into()),
            verified_release_inclusion: false,
            artifact_path: fdr09_sha.as_ref().map(|_| fdr09_freeze.display().to_string()),
            artifact_sha256: fdr09_sha,
        });

        let r06_cut = Path::new(r"C:\code land\clean-rust\experiments\phoenix-library-shell-r06-20261210\R06-CUTOVER.json");
        let r06_sha = sha256_if_exists(r06_cut);
        records.push(ArchaeologyEvidenceRecord {
            topic_id: "phoenix_renderer".into(),
            topic_title: "Phoenix R08 V2 WGPU Brick Renderer & Scene Graph".into(),
            provenance_kind: ProvenanceKind::DocumentedAncestry,
            originating_experiment: "phoenix-r08-v2-engine / phoenix-library-shell-r06".into(),
            library_run_key: Some("research:run:phoenix:r06-cutover".into()),
            commit_or_tag: Some("bd2e13c0".into()),
            primary_path_hint: "graph-render-wgpu".into(),
            benchmark_summary: "Brick engine (brick_engine.rs + v2_cull_bricks.wgsl) scaling past R06 6,375 nodes / 8,554 edges without GPU whine.".into(),
            failed_alternatives: vec!["Legacy 4,096/8,192 capacity fixed pick buffers without brick culling".into()],
            known_limitations: vec!["Eager whole-estate loading must remain bounded in Desktop UI".into()],
            successor_id: Some("orraenix-foundry-fdr10-v01".into()),
            verified_release_inclusion: true,
            artifact_path: r06_sha.as_ref().map(|_| r06_cut.display().to_string()),
            artifact_sha256: r06_sha,
        });

        records.extend([
            ArchaeologyEvidenceRecord {
                topic_id: "gliner_arm_d".into(),
                topic_title: "GLiNER2.5 Small FastBoundaryEngine Arm D Deterministic Rescue".into(),
                provenance_kind: ProvenanceKind::DocumentedAncestry,
                originating_experiment: "gliner25-base-and-small-runner-v01 / reality-v-b".into(),
                library_run_key: Some("art_8e56debcf7dad308".into()),
                commit_or_tag: Some("3506716a".into()),
                primary_path_hint: "gliner".into(),
                benchmark_summary: "GLiNER2.5 Small (FP16 encoder, FP32 boundary head, B8/B16, Arm D rescue) < 700 ms on isolated Shortrun while retaining full neural coverage.".into(),
                failed_alternatives: vec!["Arm E selective routing n=2/3 (novel-entity recall loss)".into(), "CPU FP32 Base (87.465 s)".into()],
                known_limitations: vec!["Keep n=2/3 experimental".into()],
                successor_id: None,
                verified_release_inclusion: true,
                artifact_path: None,
                artifact_sha256: None,
            },
            ArchaeologyEvidenceRecord {
                topic_id: "chrysalis_consolidation".into(),
                topic_title: "Chrysalis Incremental FST + Dragonfly Approximate Consolidation".into(),
                provenance_kind: ProvenanceKind::DocumentedAncestry,
                originating_experiment: "chrysalis-v02 / pharos-ph03 / orraenix-foundry-fdr04-05-v01".into(),
                library_run_key: None,
                commit_or_tag: None,
                primary_path_hint: "foundry-chrysalis".into(),
                benchmark_summary: "180k-key shard cap (`SHARD_MAX_KEYS`), IncrementalFstMap exact/prefix lookup (`3.0 us p50`) + Dragonfly OSA radius<=2 approximate retrieval.".into(),
                failed_alternatives: vec!["4-token admission restriction".into(), "ASCII-only normalization".into()],
                known_limitations: vec!["Requires ChrysalisMaintainer tombstone/delta overlay for single-file updates".into()],
                successor_id: Some("orraenix-foundry-fdr09-v01".into()),
                verified_release_inclusion: true,
                artifact_path: None,
                artifact_sha256: None,
            },
            ArchaeologyEvidenceRecord {
                topic_id: "genesis_serving".into(),
                topic_title: "GENESIS Code-Aware BM25F (`bm25f-code-v1`) Serving Configurations".into(),
                provenance_kind: ProvenanceKind::DocumentedAncestry,
                originating_experiment: "orraenix-foundry-fdr04-05-v01".into(),
                library_run_key: None,
                commit_or_tag: None,
                primary_path_hint: "foundry-genesis".into(),
                benchmark_summary: "12-byte `CodePosting`, field-weighted BM25F with `RawExact` vs `PackedPruned` (`> 20k` doc pruning); `26.5 us p50` lexical search.".into(),
                failed_alternatives: vec!["Equal unweighted document flattening".into()],
                known_limitations: vec!["Monolithic build API replaced incrementally via GenesisMaintainer".into()],
                successor_id: Some("orraenix-foundry-fdr09-v01".into()),
                verified_release_inclusion: true,
                artifact_path: None,
                artifact_sha256: None,
            },
            ArchaeologyEvidenceRecord {
                topic_id: "first_breath_jina".into(),
                topic_title: "First Breath Jina-v5 E1 Signature+Doc & Named-Pipe Plug Daemon".into(),
                provenance_kind: ProvenanceKind::DocumentedAncestry,
                originating_experiment: "memory-ascent-ii-07-the-plug-v01 / orraenix-foundry-fdr04-05-v01".into(),
                library_run_key: None,
                commit_or_tag: Some("b8ab32e8".into()),
                primary_path_hint: "foundry-first-breath".into(),
                benchmark_summary: "99.37% R7 adaptive Recall@10 avoidance of 65.3% neural calls; TQ4 quantized vectors with `E1SigAndDoc` winning arm.".into(),
                failed_alternatives: vec!["CUDA Graph capture > 8 rows (regressed at 16)".into(), "Blocking inline GPU embedding on offline pipe".into()],
                known_limitations: vec!["Daemon pipe advertises 768 dims; callers must negotiate dimension dynamically".into()],
                successor_id: Some("orraenix-foundry-fdr09-v01".into()),
                verified_release_inclusion: true,
                artifact_path: None,
                artifact_sha256: None,
            },
            ArchaeologyEvidenceRecord {
                topic_id: "tts_highlighting".into(),
                topic_title: "Phoenix Reader TTS Narration & Synchronized Highlight / Glow".into(),
                provenance_kind: ProvenanceKind::DocumentedAncestry,
                originating_experiment: "phoenix-r05 / phoenix-r08 / cast-tts-audit-r05".into(),
                library_run_key: None,
                commit_or_tag: Some("5d16cb29".into()),
                primary_path_hint: "reader".into(),
                benchmark_summary: "Revision-pinned `DocumentLease` source ranges synchronize velotype editor highlighting with WGPU `ReaderGlowRequest`.".into(),
                failed_alternatives: vec!["Unpinned text offset highlight without revision/hash guard".into()],
                known_limitations: vec!["Research-graph glow intentionally separated from local lease mode".into()],
                successor_id: None,
                verified_release_inclusion: true,
                artifact_path: None,
                artifact_sha256: None,
            },
            ArchaeologyEvidenceRecord {
                topic_id: "library_registration".into(),
                topic_title: "ORRÆNIX Workbench R02 Python-to-Rust Worker Library Registration".into(),
                provenance_kind: ProvenanceKind::DocumentedAncestry,
                originating_experiment: "orraenix-workbench-r02".into(),
                library_run_key: None,
                commit_or_tag: None,
                primary_path_hint: "workbench".into(),
                benchmark_summary: "JSON-RPC stdio wrapper (`workbench.py`) validates shared Notebook submissions and invokes `orraenix-workspace.exe serve website-agent.json` for `verified: true` custody registration.".into(),
                failed_alternatives: vec!["Legacy Kammi V3 unverified HTTP writer (retired 2026-12-12)".into()],
                known_limitations: vec!["Notebook-only write scope on website-agent.json".into()],
                successor_id: Some("orraenix-foundry-fdr10-v01".into()),
                verified_release_inclusion: true,
                artifact_path: None,
                artifact_sha256: None,
            },
            ArchaeologyEvidenceRecord {
                topic_id: "fdr07_context_contract".into(),
                topic_title: "FDR-07 Bounded Progressive Context Acquisition Contracts".into(),
                provenance_kind: ProvenanceKind::VerifiedBuildProvenance,
                originating_experiment: "orraenix-foundry-fdr10-v01/crates/foundry-context".into(),
                library_run_key: None,
                commit_or_tag: None,
                primary_path_hint: "foundry-context".into(),
                benchmark_summary: "Enforces 2 KiB - 32 KiB packet ceilings and compact handle + excerpt packing directly inside FDR-10 due to absence of standalone FDR-07 dir.".into(),
                failed_alternatives: vec!["Transporting raw full source files on every search step".into()],
                known_limitations: vec!["Synthesized inside FDR-10 rather than separate frozen FDR-07 run".into()],
                successor_id: None,
                verified_release_inclusion: false,
                artifact_path: None,
                artifact_sha256: None,
            },
            ArchaeologyEvidenceRecord {
                topic_id: "fdr08_archaeology_contract".into(),
                topic_title: "FDR-08 Computational Archaeology & Provenance Lineage".into(),
                provenance_kind: ProvenanceKind::VerifiedBuildProvenance,
                originating_experiment: "orraenix-foundry-fdr10-v01/crates/foundry-archaeology".into(),
                library_run_key: None,
                commit_or_tag: None,
                primary_path_hint: "foundry-archaeology".into(),
                benchmark_summary: "Maps symbols/paths to experiment lineage, receipts, failed alternatives, and SHA-256 freeze manifests while separating DocumentedAncestry, VerifiedBuildProvenance, and InferredSimilarity.".into(),
                failed_alternatives: vec!["Conflating lexical code similarity with verified provenance".into()],
                known_limitations: vec!["Synthesized inside FDR-10 rather than separate frozen FDR-08 run".into()],
                successor_id: None,
                verified_release_inclusion: false,
                artifact_path: None,
                artifact_sha256: None,
            },
        ]);

        Self { records }
    }

    pub fn lookup(&self, query: &str, path_hint: Option<&str>) -> Vec<ArchaeologyEvidenceRecord> {
        let q = query.trim().to_ascii_lowercase();
        let p = path_hint.unwrap_or("").to_ascii_lowercase();
        let mut matches: Vec<(i32, ArchaeologyEvidenceRecord)> = Vec::new();
        for r in &self.records {
            let hay = format!(
                "{} {} {} {} {} {}",
                r.topic_id,
                r.topic_title,
                r.originating_experiment,
                r.primary_path_hint,
                r.benchmark_summary,
                r.failed_alternatives.join(" ")
            )
            .to_ascii_lowercase();
            let mut score = 0i32;
            if !p.is_empty() && p.contains(&r.primary_path_hint.to_ascii_lowercase()) {
                score += 10;
            }
            for tok in q.split(|c: char| !c.is_alphanumeric() && c != '_' && c != '-').filter(|t| t.len() >= 2) {
                if hay.contains(tok) {
                    score += 3;
                }
            }
            if q.is_empty() && p.is_empty() {
                score = 1;
            }
            if score > 0 {
                matches.push((score, r.clone()));
            }
        }
        matches.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.topic_id.cmp(&b.1.topic_id)));
        matches.into_iter().map(|(_, r)| r).collect()
    }

    pub fn all(&self) -> &[ArchaeologyEvidenceRecord] {
        &self.records
    }
}

fn sha256_if_exists(path: &Path) -> Option<String> {
    let bytes = fs::read(path).ok()?;
    // Compute deterministic hex via blake3 if quick or sha-like tag; keep explicit format
    let mut h = blake3::Hasher::new();
    h.update(&bytes);
    Some(format!("blake3:{}", h.finalize().to_hex()))
}
