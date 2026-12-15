use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Instant;

use anyhow::{bail, Context, Result};
use chrono::Utc;
use kammi_embed::PhoenixEmbedder;
use phoenix_lexical_qps::{DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsIndex};
use phoenix_memory_embeddings::{
    compute_artifact_hash, EmbeddingPageExpectation, EmbeddingPageWriteAuthority,
    VerifiedEmbeddingPagesV1,
};
use phoenix_turboquant::{write_quantized_artifact_new, ArtifactAuthority, VerifiedQuantizedIndex};
use phoenix_wild_02::discourse::{analyze_discourse, DiscourseAnalysis};
use phoenix_wild_02::proof_graph::TypedGraphIndex;
use phoenix_wild_02::schema::{Facts, Locator, Passage};
use serde::{Deserialize, Serialize};

use crate::binary_persist::{
    load_wild02_binary, read_versioned_bin, write_versioned_bin, PersistedQpsFeedV1,
    PersistedWild02V1, Wild02RuntimeState, BIN_FORMAT_VERSION, CORPUS_BIN_FILE, MAGIC_CORPUS,
    MAGIC_QPS_FEED, MAGIC_WILD02, QPS_FEED_BIN_FILE, WILD02_BIN_FILE,
};
use crate::corpus::{
    sha256_hex, AuthorizedCorpusSnapshot, ExclusionManifest, SnapshotSpan,
};
use crate::embed_lifecycle::{
    blake3_file_hex, compute_generation_authority, materialize_phxe1_incremental,
    EmbedLifecycleStats, EmbeddingContract, ReusePool,
};
use crate::policy::{AccessPolicy, RevocationList};

pub const RUNTIME_VERSION: &str = env!("CARGO_PKG_VERSION");

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ComponentIdentities {
    pub runtime_crate: String,
    pub runtime_version: String,
    pub qps_crate: String,
    pub wild02_crate: String,
    pub in_process_qps_wild02_linked: bool,
    pub ipc_overhead_ms: f64,
    pub kammi_embed_crate: String,
    pub turboquant_crate: String,
    pub memory_embeddings_crate: String,
    pub link_library_crate: String,
}

impl Default for ComponentIdentities {
    fn default() -> Self {
        Self {
            runtime_crate: "kammi-hybrid-runtime".into(),
            runtime_version: RUNTIME_VERSION.into(),
            qps_crate: "phoenix-lexical-qps (experiments/phoenix-wild-02 shim -> phoenix-native/crates/phoenix-lexical-qps)".into(),
            wild02_crate: "phoenix-wild-02 (experiments/phoenix-wild-02)".into(),
            in_process_qps_wild02_linked: true,
            ipc_overhead_ms: 0.0,
            kammi_embed_crate: "kammi-embed (program-infrastructure/kammi-ledger-rs/crates/kammi-embed)".into(),
            turboquant_crate: "phoenix-turboquant (rust-native/phoenix-spikes/phoenix-turboquant)".into(),
            memory_embeddings_crate: "phoenix-memory-embeddings (phoenix-native/crates/phoenix-memory-embeddings)".into(),
            link_library_crate: "kammi-link-library (program-infrastructure/kammi-link-v01/crates/kammi-link-library)".into(),
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DerivedBuildMetrics {
    pub phxe1_build_ms: f64,
    pub tq4_build_ms: f64,
    pub tq2_build_ms: f64,
    pub qps_build_ms: f64,
    pub wild02_build_ms: f64,
    pub total_generation_build_ms: f64,
    pub phxe1_bytes: u64,
    pub tq4_phxq1_bytes: u64,
    pub tq2_phxq1_bytes: u64,
    pub qps_vocab_terms: usize,
    pub qps_estimated_bytes: usize,
    pub wild02_node_count: usize,
    pub wild02_all_edges_evaluated: usize,
    pub wild02_accepted_edges: usize,
    pub wild02_rejected_edges: usize,
    pub wild02_rejected_reasons: BTreeMap<String, usize>,
    pub wild02_estimated_bytes: usize,
    pub total_generation_disk_bytes: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct HybridGenerationManifest {
    pub schema: String,
    pub generation_id: String,
    pub created_utc: String,
    pub policy_revision: String,
    pub corpus_snapshot_sha256: String,
    pub corpus_snapshot_blake3: String,
    pub exclusions_sha256: String,
    pub document_count: usize,
    pub section_count: usize,
    pub span_count: usize,
    pub ast_hierarchy_violations: usize,
    pub dedup_alias_count: usize,
    pub revision_group_count: usize,
    pub components: ComponentIdentities,
    pub embedding_contract: EmbeddingContract,
    pub embed_lifecycle: EmbedLifecycleStats,
    pub derived_metrics: DerivedBuildMetrics,
    pub file_hashes: BTreeMap<String, ArtifactDigestEntry>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ArtifactDigestEntry {
    pub bytes: u64,
    pub sha256: String,
    pub blake3: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GenerationPointer {
    pub schema: String,
    pub generation_id: String,
    pub manifest_sha256: String,
    pub policy_revision: String,
    pub updated_utc: String,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct GenerationOpenTimings {
    pub used_binary_persistence: bool,
    pub manifest_verify_ms: f64,
    pub snapshot_load_ms: f64,
    pub phxe1_tq_open_ms: f64,
    pub qps_load_ms: f64,
    pub wild02_load_ms: f64,
    pub total_open_ms: f64,
}

pub struct LoadedGeneration {
    pub root_dir: PathBuf,
    pub manifest: HybridGenerationManifest,
    pub snapshot: AuthorizedCorpusSnapshot,
    pub by_numeric_id: HashMap<u64, usize>,
    pub by_span_id: HashMap<String, usize>,
    pub spans_phxe1: VerifiedEmbeddingPagesV1,
    pub spans_authority: EmbeddingPageWriteAuthority,
    pub tq4_index: VerifiedQuantizedIndex,
    pub tq2_index: VerifiedQuantizedIndex,
    pub qps_index: QpsIndex,
    pub wild02_passages: Vec<Passage>,
    pub wild02_lower_texts: HashMap<u64, String>,
    pub wild02_discourse: HashMap<u64, DiscourseAnalysis>,
    pub wild02_idf: HashMap<String, f64>,
    pub wild02_graph: TypedGraphIndex,
    pub open_timings: GenerationOpenTimings,
}

#[derive(Clone, Debug)]
pub struct GenerationStore {
    pub base_dir: PathBuf,
}

pub fn tokenize_lower_wild(s: &str) -> Vec<String> {
    const STOP: &[&str] = &[
        "what", "which", "does", "why", "how", "when", "where", "from", "with", "that", "this",
        "into", "across", "their", "these", "while", "before", "after", "under", "about", "using",
        "only", "between", "without", "never", "must", "can", "are", "the", "for", "and",
    ];
    let mut out = Vec::new();
    for raw in s.split(|c: char| !c.is_alphanumeric() && c != '-' && c != '_') {
        let tok = raw.trim_matches(['-', '_']).to_ascii_lowercase();
        if tok.len() >= 2 && !STOP.contains(&tok.as_str()) {
            out.push(tok);
        }
    }
    out
}

pub fn build_qps_from_feed(docs: &[(u64, String, String)]) -> Result<(QpsIndex, f64)> {
    let lex_fields = [
        FieldConfig::new("title", 2.0, 0.50, 0.25),
        FieldConfig::new("body", 1.0, 0.75, 0.0),
    ];
    let t0 = Instant::now();
    let mut b = QpsBuilder::new(lex_fields, QpsConfig::default())?;
    for (ext_id, title, body) in docs {
        let fields_arr = [title.as_str(), body.as_str()];
        b.insert(DocumentInput {
            external_id: *ext_id,
            fields: &fields_arr,
        })?;
    }
    let idx = b.build()?;
    Ok((idx, t0.elapsed().as_secs_f64() * 1000.0))
}

fn prepare_qps_feed(spans: &[SnapshotSpan]) -> Vec<(u64, String, String)> {
    spans
        .iter()
        .enumerate()
        .map(|(idx, sp)| {
            let title = format!("{} | {}", sp.doc_title, sp.heading_path);
            (idx as u64, title, sp.text.clone())
        })
        .collect()
}

fn build_qps_from_snapshot(spans: &[SnapshotSpan]) -> Result<(QpsIndex, Vec<(u64, String, String)>, f64)> {
    let docs = prepare_qps_feed(spans);
    let (idx, ms) = build_qps_from_feed(&docs)?;
    Ok((idx, docs, ms))
}

struct Wild02Built {
    passages: Vec<Passage>,
    lower_texts: HashMap<u64, String>,
    discourse: HashMap<u64, DiscourseAnalysis>,
    idf: HashMap<String, f64>,
    graph: TypedGraphIndex,
    build_ms: f64,
}

fn build_wild02_from_snapshot(spans: &[SnapshotSpan]) -> Wild02Built {
    let mut passages = Vec::with_capacity(spans.len());
    let mut lower_texts = HashMap::with_capacity(spans.len());
    let mut df: HashMap<String, usize> = HashMap::new();

    for sp in spans {
        let mapped_src = if sp.authority_status == "verified" || sp.authority_status == "verified_doc"
        {
            format!("org-kammi/ledger/{}", sp.source_uri)
        } else {
            format!("org-kammi/agent/{}", sp.source_uri)
        };
        let combined_text = format!("[{} | {}]\n{}", sp.namespace, sp.heading_path, sp.text);
        let lower = combined_text.to_ascii_lowercase();
        let uniq: HashSet<String> = tokenize_lower_wild(&lower).into_iter().collect();
        for tok in uniq {
            *df.entry(tok).or_insert(0) += 1;
        }
        lower_texts.insert(sp.numeric_id, lower);
        passages.push(Passage {
            id: sp.numeric_id,
            locator: Locator {
                source: mapped_src,
                version: "b1".into(),
                session: None,
                start_byte: sp.start_byte as u64,
            },
            text: combined_text,
            attachment_bytes: 0,
            runtime: Facts::default(),
            development: Facts::default(),
        });
    }
    let n_docs = spans.len().max(1) as f64;
    let idf: HashMap<String, f64> = df
        .into_iter()
        .map(|(k, v)| (k, ((n_docs + 1.0) / (v as f64 + 1.0)).ln() + 1.0))
        .collect();

    let t0 = Instant::now();
    let graph = TypedGraphIndex::build(&passages);
    let discourse: HashMap<u64, DiscourseAnalysis> =
        passages.iter().map(|p| (p.id, analyze_discourse(p))).collect();
    let build_ms = t0.elapsed().as_secs_f64() * 1000.0;

    Wild02Built {
        passages,
        lower_texts,
        discourse,
        idf,
        graph,
        build_ms,
    }
}

fn decode_hex_32(s: &str) -> Result<[u8; 32]> {
    let trimmed = s.trim();
    if trimmed.len() != 64 {
        bail!("Expected 64 hex chars, got {}", trimmed.len());
    }
    let mut out = [0u8; 32];
    for i in 0..32 {
        out[i] = u8::from_str_radix(&trimmed[i * 2..i * 2 + 2], 16)
            .with_context(|| format!("invalid hex at byte {i}"))?;
    }
    Ok(out)
}

fn digest_entry(path: &Path) -> Result<ArtifactDigestEntry> {
    let bytes = fs::read(path).with_context(|| format!("hash {}", path.display()))?;
    let mut b3 = String::with_capacity(64);
    for byte in blake3::hash(&bytes).as_bytes() {
        use std::fmt::Write;
        let _ = write!(&mut b3, "{byte:02x}");
    }
    Ok(ArtifactDigestEntry {
        bytes: bytes.len() as u64,
        sha256: sha256_hex(&bytes),
        blake3: b3,
    })
}

fn write_json_atomic<T: Serialize>(path: &Path, val: &T) -> Result<()> {
    let tmp = path.with_extension(format!("tmp.{}", std::process::id()));
    let bytes = serde_json::to_vec_pretty(val)?;
    fs::write(&tmp, bytes)?;
    if path.exists() {
        fs::remove_file(path)?;
    }
    fs::rename(&tmp, path)?;
    Ok(())
}

impl GenerationStore {
    pub fn new(base_dir: impl Into<PathBuf>) -> Self {
        Self {
            base_dir: base_dir.into(),
        }
    }

    pub fn generations_dir(&self) -> PathBuf {
        self.base_dir.join("generations")
    }

    pub fn current_ptr_path(&self) -> PathBuf {
        self.base_dir.join("CURRENT.json")
    }

    pub fn previous_ptr_path(&self) -> PathBuf {
        self.base_dir.join("PREVIOUS.json")
    }

    pub fn revocations_path(&self) -> PathBuf {
        self.base_dir.join("revocations.json")
    }

    pub fn load_revocations(&self) -> Result<RevocationList> {
        RevocationList::load_or_empty(&self.revocations_path())
    }

    pub fn cleanup_stale_staging_dirs(&self) -> Result<Vec<String>> {
        let gdir = self.generations_dir();
        if !gdir.is_dir() {
            return Ok(Vec::new());
        }
        let mut cleaned = Vec::new();
        for entry in fs::read_dir(&gdir)? {
            let entry = entry?;
            let name = entry.file_name().to_string_lossy().to_string();
            if entry.file_type()?.is_dir() && name.ends_with(".staging") {
                fs::remove_dir_all(entry.path())?;
                cleaned.push(name);
            }
        }
        Ok(cleaned)
    }

    pub fn read_current_pointer(&self) -> Result<Option<GenerationPointer>> {
        let p = self.current_ptr_path();
        if !p.is_file() {
            return Ok(None);
        }
        Ok(Some(serde_json::from_slice(&fs::read(&p)?)?))
    }

    pub fn read_previous_pointer(&self) -> Result<Option<GenerationPointer>> {
        let p = self.previous_ptr_path();
        if !p.is_file() {
            return Ok(None);
        }
        Ok(Some(serde_json::from_slice(&fs::read(&p)?)?))
    }

    #[allow(clippy::too_many_arguments)]
    pub fn build_and_publish_generation(
        &self,
        generation_id: &str,
        snapshot: &AuthorizedCorpusSnapshot,
        exclusions: &ExclusionManifest,
        contract: &EmbeddingContract,
        embedder: Option<&PhoenixEmbedder>,
        model_load_ms: f64,
        reuse_pool: &ReusePool,
        simulate_interrupt_before_publish: bool,
    ) -> Result<HybridGenerationManifest> {
        let t_total = Instant::now();
        fs::create_dir_all(self.generations_dir())?;
        let final_dir = self.generations_dir().join(generation_id);
        let staging_dir = self.generations_dir().join(format!("{generation_id}.staging"));
        if staging_dir.exists() {
            fs::remove_dir_all(&staging_dir)?;
        }
        if final_dir.exists() {
            fs::remove_dir_all(&final_dir)?;
        }
        fs::create_dir_all(&staging_dir)?;

        let mut sorted_snap = snapshot.clone();
        sorted_snap.spans.sort_by_key(|s| s.numeric_id);

        let snap_path = staging_dir.join("corpus_snapshot.json");
        let excl_path = staging_dir.join("exclusions.json");
        write_json_atomic(&snap_path, &sorted_snap)?;
        write_json_atomic(&excl_path, exclusions)?;

        let snap_bytes = fs::read(&snap_path)?;
        let snapshot_blake3 = *blake3::hash(&snap_bytes).as_bytes();
        let (_, snapshot_b3_hex) = blake3_file_hex(&snap_path)?;
        let snapshot_sha = sha256_hex(&snap_bytes);
        let excl_sha = sha256_hex(&fs::read(&excl_path)?);

        // 1. Incremental .phxe1 build
        let phxe1_path = staging_dir.join("gemma300_q4.spans.phxe1");
        let (spans_page, span_auth, embed_stats, reuse_keys) = materialize_phxe1_incremental(
            &sorted_snap,
            snapshot_blake3,
            contract,
            embedder,
            model_load_ms,
            reuse_pool,
            &phxe1_path,
        )?;
        let reuse_idx_path = staging_dir.join("embed_reuse_index.json");
        write_json_atomic(&reuse_idx_path, &reuse_keys)?;

        if simulate_interrupt_before_publish {
            drop(spans_page);
            // Simulate interrupted build leaving staging incomplete and CURRENT untouched
            let _ = fs::remove_dir_all(&staging_dir);
            bail!("simulated_build_interruption_before_publication");
        }

        // 2. Derived TurboQuant .phxq1 (4-bit and 2-bit) built cleanly from new .phxe1
        let vectors_flat = spans_page.vectors()?;
        let subj_ids: Vec<u64> = sorted_snap.spans.iter().map(|s| s.numeric_id).collect();
        let source_hash = compute_artifact_hash(spans_page.header());
        let tq_auth = ArtifactAuthority {
            source_artifact_hash: source_hash,
            generation_hash: span_auth.generation_hash,
            source_set_hash: span_auth.source_set_hash,
            model_identity_hash: span_auth.model_identity_hash,
            model_asset_hash: span_auth.model_asset_hash,
            embedding_config_hash: span_auth.config_hash,
        };

        let tq4_path = staging_dir.join("gemma300_q4.b4.phxq1");
        let t_q4 = Instant::now();
        write_quantized_artifact_new(&tq4_path, tq_auth, &subj_ids, vectors_flat, contract.dims, 4)?;
        let tq4_build_ms = t_q4.elapsed().as_secs_f64() * 1000.0;
        let _ = VerifiedQuantizedIndex::open_expected(&tq4_path, Some(tq_auth))
            .context("verify staging tq4 phxq1")?;

        let tq2_path = staging_dir.join("gemma300_q4.b2.phxq1");
        let t_q2 = Instant::now();
        write_quantized_artifact_new(&tq2_path, tq_auth, &subj_ids, vectors_flat, contract.dims, 2)?;
        let tq2_build_ms = t_q2.elapsed().as_secs_f64() * 1000.0;
        let _ = VerifiedQuantizedIndex::open_expected(&tq2_path, Some(tq_auth))
            .context("verify staging tq2 phxq1")?;
        drop(spans_page);

        // 3. Derived QPS lexical & WILD-02 typed-graph builds (verified cleanly)
        let (qps_idx, qps_feed, qps_build_ms) = build_qps_from_snapshot(&sorted_snap.spans)?;
        let qps_stats = qps_idx.stats();

        let w2_built = build_wild02_from_snapshot(&sorted_snap.spans);
        let mut accepted = 0usize;
        let mut rejected = 0usize;
        let mut rej_reasons: BTreeMap<String, usize> = BTreeMap::new();
        for e in &w2_built.graph.all_edges {
            if e.accepted {
                accepted += 1;
            } else {
                rejected += 1;
                for r in &e.reject_reasons {
                    *rej_reasons.entry((*r).to_string()).or_insert(0) += 1;
                }
            }
        }

        // Persist versioned, BLAKE3-verified binary artifacts for corpus, QPS feed, and WILD-02 graph
        write_versioned_bin(
            &staging_dir.join(CORPUS_BIN_FILE),
            MAGIC_CORPUS,
            BIN_FORMAT_VERSION,
            &sorted_snap,
        )?;
        let qps_bin_payload = PersistedQpsFeedV1 {
            expected_documents: qps_stats.documents,
            expected_terms: qps_stats.terms,
            expected_estimated_bytes: qps_stats.estimated_bytes,
            docs: qps_feed,
        };
        write_versioned_bin(
            &staging_dir.join(QPS_FEED_BIN_FILE),
            MAGIC_QPS_FEED,
            BIN_FORMAT_VERSION,
            &qps_bin_payload,
        )?;
        let wild02_bin_payload = PersistedWild02V1::from_runtime(&Wild02RuntimeState {
            passages: w2_built.passages,
            lower_texts: w2_built.lower_texts,
            discourse: w2_built.discourse,
            idf: w2_built.idf,
            graph: w2_built.graph,
        });
        write_versioned_bin(
            &staging_dir.join(WILD02_BIN_FILE),
            MAGIC_WILD02,
            BIN_FORMAT_VERSION,
            &wild02_bin_payload,
        )?;
        let wild02_rt_recovered = wild02_bin_payload.into_runtime();

        let wild_summary_path = staging_dir.join("wild02_index_summary.json");
        write_json_atomic(
            &wild_summary_path,
            &serde_json::json!({
                "node_count": wild02_rt_recovered.graph.nodes.len(),
                "all_edges_evaluated": wild02_rt_recovered.graph.all_edges.len(),
                "accepted_edges": accepted,
                "rejected_edges": rejected,
                "rejected_reasons": rej_reasons,
                "estimated_memory_bytes": wild02_rt_recovered.graph.estimated_memory_bytes,
                "qps_documents": qps_stats.documents,
                "qps_terms": qps_stats.terms,
                "qps_estimated_bytes": qps_stats.estimated_bytes,
            }),
        )?;

        let mut file_hashes = BTreeMap::new();
        for fname in [
            "corpus_snapshot.json",
            CORPUS_BIN_FILE,
            "exclusions.json",
            "embed_reuse_index.json",
            "gemma300_q4.spans.phxe1",
            "gemma300_q4.b4.phxq1",
            "gemma300_q4.b2.phxq1",
            QPS_FEED_BIN_FILE,
            WILD02_BIN_FILE,
            "wild02_index_summary.json",
        ] {
            file_hashes.insert(fname.to_string(), digest_entry(&staging_dir.join(fname))?);
        }
        let total_disk_bytes: u64 = file_hashes.values().map(|e| e.bytes).sum();

        let manifest = HybridGenerationManifest {
            schema: "kammi-hybrid-runtime.generation-manifest/v1".into(),
            generation_id: generation_id.to_string(),
            created_utc: Utc::now().to_rfc3339(),
            policy_revision: sorted_snap.policy_revision.clone(),
            corpus_snapshot_sha256: snapshot_sha,
            corpus_snapshot_blake3: snapshot_b3_hex,
            exclusions_sha256: excl_sha,
            document_count: sorted_snap.documents.len(),
            section_count: sorted_snap.sections.len(),
            span_count: sorted_snap.spans.len(),
            ast_hierarchy_violations: sorted_snap.ast_hierarchy_violations,
            dedup_alias_count: sorted_snap.dedup_alias_count,
            revision_group_count: sorted_snap.revision_group_count,
            components: ComponentIdentities::default(),
            embedding_contract: contract.clone(),
            embed_lifecycle: embed_stats.clone(),
            derived_metrics: DerivedBuildMetrics {
                phxe1_build_ms: embed_stats.total_stage_ms,
                tq4_build_ms,
                tq2_build_ms,
                qps_build_ms,
                wild02_build_ms: w2_built.build_ms,
                total_generation_build_ms: t_total.elapsed().as_secs_f64() * 1000.0,
                phxe1_bytes: file_hashes["gemma300_q4.spans.phxe1"].bytes,
                tq4_phxq1_bytes: file_hashes["gemma300_q4.b4.phxq1"].bytes,
                tq2_phxq1_bytes: file_hashes["gemma300_q4.b2.phxq1"].bytes,
                qps_vocab_terms: qps_stats.terms,
                qps_estimated_bytes: qps_stats.estimated_bytes,
                wild02_node_count: wild02_rt_recovered.graph.nodes.len(),
                wild02_all_edges_evaluated: wild02_rt_recovered.graph.all_edges.len(),
                wild02_accepted_edges: accepted,
                wild02_rejected_edges: rejected,
                wild02_rejected_reasons: rej_reasons,
                wild02_estimated_bytes: wild02_rt_recovered.graph.estimated_memory_bytes,
                total_generation_disk_bytes: total_disk_bytes,
            },
            file_hashes,
        };
        let manifest_path = staging_dir.join("manifest.json");
        write_json_atomic(&manifest_path, &manifest)?;
        let manifest_sha = sha256_hex(&fs::read(&manifest_path)?);

        // Atomic rename staging -> final directory, then update PREVIOUS -> CURRENT pointers
        fs::rename(&staging_dir, &final_dir)?;
        if let Some(prev_cur) = self.read_current_pointer()? {
            if prev_cur.generation_id != generation_id {
                write_json_atomic(&self.previous_ptr_path(), &prev_cur)?;
            }
        }
        let new_ptr = GenerationPointer {
            schema: "kammi-hybrid-runtime.pointer/v1".into(),
            generation_id: generation_id.to_string(),
            manifest_sha256: manifest_sha,
            policy_revision: manifest.policy_revision.clone(),
            updated_utc: Utc::now().to_rfc3339(),
        };
        write_json_atomic(&self.current_ptr_path(), &new_ptr)?;
        Ok(manifest)
    }

    pub fn open_generation(&self, generation_id: &str) -> Result<Arc<LoadedGeneration>> {
        let t_open_all = Instant::now();
        let gen_dir = self.generations_dir().join(generation_id);
        let manifest_path = gen_dir.join("manifest.json");
        let manifest: HybridGenerationManifest =
            serde_json::from_slice(&fs::read(&manifest_path).with_context(|| {
                format!("read manifest for generation '{generation_id}'")
            })?)?;
        if manifest.generation_id != generation_id {
            bail!(
                "Generation directory '{}' != manifest generation_id '{}'",
                generation_id,
                manifest.generation_id
            );
        }
        // Verify all registered artifact hashes cleanly before exposing generation to readers
        let t_ver = Instant::now();
        for (fname, expected) in &manifest.file_hashes {
            let actual = digest_entry(&gen_dir.join(fname))?;
            if actual.sha256 != expected.sha256 || actual.blake3 != expected.blake3 {
                bail!("Generation '{generation_id}' integrity mismatch on '{fname}'");
            }
        }
        let manifest_verify_ms = t_ver.elapsed().as_secs_f64() * 1000.0;

        let has_binary_artifacts = manifest.file_hashes.contains_key(CORPUS_BIN_FILE)
            && manifest.file_hashes.contains_key(WILD02_BIN_FILE)
            && manifest.file_hashes.contains_key(QPS_FEED_BIN_FILE);

        let t_snap = Instant::now();
        let snapshot: AuthorizedCorpusSnapshot = if has_binary_artifacts {
            read_versioned_bin(
                &gen_dir.join(CORPUS_BIN_FILE),
                MAGIC_CORPUS,
                BIN_FORMAT_VERSION,
            )?
        } else {
            serde_json::from_slice(&fs::read(gen_dir.join("corpus_snapshot.json"))?)?
        };
        let snapshot_load_ms = t_snap.elapsed().as_secs_f64() * 1000.0;

        let snapshot_blake3 = decode_hex_32(&manifest.corpus_snapshot_blake3)?;
        let span_auth = compute_generation_authority(snapshot_blake3, &manifest.embedding_contract);

        let (
            (spans_phxe1, tq4_index, tq2_index, phxe1_tq_open_ms),
            (qps_index, qps_load_ms),
            (w2_state, wild02_load_ms),
        ) = if has_binary_artifacts {
            std::thread::scope(|s| -> Result<_> {
                let h_emb = s.spawn(|| -> Result<_> {
                    let t0 = Instant::now();
                    let phxe1 = VerifiedEmbeddingPagesV1::open_expected(
                        &gen_dir.join("gemma300_q4.spans.phxe1"),
                        EmbeddingPageExpectation {
                            generation_hash: Some(span_auth.generation_hash),
                            source_set_hash: Some(span_auth.source_set_hash),
                            model_identity_hash: Some(span_auth.model_identity_hash),
                            config_hash: Some(span_auth.config_hash),
                        },
                    )?;
                    let source_hash = compute_artifact_hash(phxe1.header());
                    let tq_auth = ArtifactAuthority {
                        source_artifact_hash: source_hash,
                        generation_hash: span_auth.generation_hash,
                        source_set_hash: span_auth.source_set_hash,
                        model_identity_hash: span_auth.model_identity_hash,
                        model_asset_hash: span_auth.model_asset_hash,
                        embedding_config_hash: span_auth.config_hash,
                    };
                    let tq4 = VerifiedQuantizedIndex::open_expected(
                        &gen_dir.join("gemma300_q4.b4.phxq1"),
                        Some(tq_auth),
                    )?;
                    let tq2 = VerifiedQuantizedIndex::open_expected(
                        &gen_dir.join("gemma300_q4.b2.phxq1"),
                        Some(tq_auth),
                    )?;
                    Ok((phxe1, tq4, tq2, t0.elapsed().as_secs_f64() * 1000.0))
                });
                let h_qps = s.spawn(|| -> Result<_> {
                    let t0 = Instant::now();
                    let feed: PersistedQpsFeedV1 = read_versioned_bin(
                        &gen_dir.join(QPS_FEED_BIN_FILE),
                        MAGIC_QPS_FEED,
                        BIN_FORMAT_VERSION,
                    )?;
                    let (idx, _) = build_qps_from_feed(&feed.docs)?;
                    let st = idx.stats();
                    if st.documents != feed.expected_documents
                        || st.terms != feed.expected_terms
                        || st.estimated_bytes != feed.expected_estimated_bytes
                    {
                        bail!(
                            "QPS binary feed stats mismatch on '{generation_id}': ({},{},{}) vs expected ({},{},{})",
                            st.documents,
                            st.terms,
                            st.estimated_bytes,
                            feed.expected_documents,
                            feed.expected_terms,
                            feed.expected_estimated_bytes
                        );
                    }
                    Ok((idx, t0.elapsed().as_secs_f64() * 1000.0))
                });
                let h_w2 = s.spawn(|| load_wild02_binary(&gen_dir.join(WILD02_BIN_FILE)));
                Ok((
                    h_emb.join().map_err(|_| anyhow::anyhow!("emb loader panic"))??,
                    h_qps.join().map_err(|_| anyhow::anyhow!("qps loader panic"))??,
                    h_w2.join().map_err(|_| anyhow::anyhow!("wild02 loader panic"))??,
                ))
            })?
        } else {
            let t0 = Instant::now();
            let phxe1 = VerifiedEmbeddingPagesV1::open_expected(
                &gen_dir.join("gemma300_q4.spans.phxe1"),
                EmbeddingPageExpectation {
                    generation_hash: Some(span_auth.generation_hash),
                    source_set_hash: Some(span_auth.source_set_hash),
                    model_identity_hash: Some(span_auth.model_identity_hash),
                    config_hash: Some(span_auth.config_hash),
                },
            )?;
            let source_hash = compute_artifact_hash(phxe1.header());
            let tq_auth = ArtifactAuthority {
                source_artifact_hash: source_hash,
                generation_hash: span_auth.generation_hash,
                source_set_hash: span_auth.source_set_hash,
                model_identity_hash: span_auth.model_identity_hash,
                model_asset_hash: span_auth.model_asset_hash,
                embedding_config_hash: span_auth.config_hash,
            };
            let tq4 = VerifiedQuantizedIndex::open_expected(
                &gen_dir.join("gemma300_q4.b4.phxq1"),
                Some(tq_auth),
            )?;
            let tq2 = VerifiedQuantizedIndex::open_expected(
                &gen_dir.join("gemma300_q4.b2.phxq1"),
                Some(tq_auth),
            )?;
            let emb_ms = t0.elapsed().as_secs_f64() * 1000.0;
            let (qps_idx, _, qps_ms) = build_qps_from_snapshot(&snapshot.spans)?;
            let tw0 = Instant::now();
            let w2b = build_wild02_from_snapshot(&snapshot.spans);
            let w2_ms = tw0.elapsed().as_secs_f64() * 1000.0;
            (
                (phxe1, tq4, tq2, emb_ms),
                (qps_idx, qps_ms),
                (
                    Wild02RuntimeState {
                        passages: w2b.passages,
                        lower_texts: w2b.lower_texts,
                        discourse: w2b.discourse,
                        idf: w2b.idf,
                        graph: w2b.graph,
                    },
                    w2_ms,
                ),
            )
        };

        let mut by_numeric_id = HashMap::with_capacity(snapshot.spans.len());
        let mut by_span_id = HashMap::with_capacity(snapshot.spans.len());
        for (idx, sp) in snapshot.spans.iter().enumerate() {
            by_numeric_id.insert(sp.numeric_id, idx);
            by_span_id.insert(sp.span_id.clone(), idx);
        }
        let total_open_ms = t_open_all.elapsed().as_secs_f64() * 1000.0;

        Ok(Arc::new(LoadedGeneration {
            root_dir: gen_dir,
            manifest,
            snapshot,
            by_numeric_id,
            by_span_id,
            spans_phxe1,
            spans_authority: span_auth,
            tq4_index,
            tq2_index,
            qps_index,
            wild02_passages: w2_state.passages,
            wild02_lower_texts: w2_state.lower_texts,
            wild02_discourse: w2_state.discourse,
            wild02_idf: w2_state.idf,
            wild02_graph: w2_state.graph,
            open_timings: GenerationOpenTimings {
                used_binary_persistence: has_binary_artifacts,
                manifest_verify_ms,
                snapshot_load_ms,
                phxe1_tq_open_ms,
                qps_load_ms,
                wild02_load_ms,
                total_open_ms,
            },
        }))
    }

    pub fn open_current(&self) -> Result<Arc<LoadedGeneration>> {
        let ptr = self
            .read_current_pointer()?
            .context("no CURRENT generation published")?;
        let manifest_path = self
            .generations_dir()
            .join(&ptr.generation_id)
            .join("manifest.json");
        let actual_sha = sha256_hex(&fs::read(&manifest_path)?);
        if actual_sha != ptr.manifest_sha256 {
            bail!(
                "CURRENT pointer manifest_sha256 mismatch for '{}'",
                ptr.generation_id
            );
        }
        self.open_generation(&ptr.generation_id)
    }

    pub fn rollback_to_previous(&self) -> Result<GenerationPointer> {
        let prev = self
            .read_previous_pointer()?
            .context("no PREVIOUS generation available for rollback")?;
        // Verify target generation integrity before swapping CURRENT
        let loaded = self.open_generation(&prev.generation_id)?;
        let manifest_sha = sha256_hex(&fs::read(loaded.root_dir.join("manifest.json"))?);
        if manifest_sha != prev.manifest_sha256 {
            bail!("PREVIOUS pointer manifest hash mismatch on rollback");
        }
        if let Some(cur) = self.read_current_pointer()? {
            if cur.generation_id != prev.generation_id {
                write_json_atomic(&self.previous_ptr_path(), &cur)?;
            }
        }
        let restored = GenerationPointer {
            schema: "kammi-hybrid-runtime.pointer/v1".into(),
            generation_id: prev.generation_id,
            manifest_sha256: manifest_sha,
            policy_revision: loaded.manifest.policy_revision.clone(),
            updated_utc: Utc::now().to_rfc3339(),
        };
        write_json_atomic(&self.current_ptr_path(), &restored)?;
        Ok(restored)
    }

    #[allow(dead_code)]
    fn _assert_policy_type(_: &AccessPolicy) {}
}
