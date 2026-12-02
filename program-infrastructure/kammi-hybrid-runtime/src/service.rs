use std::collections::HashSet;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Instant, SystemTime};

use anyhow::{Context, Result};
use chrono::Utc;
use kammi_core::{Embedder, Input};
use kammi_embed::PhoenixEmbedder;
use rusqlite::{params, Connection, OpenFlags};
use serde::{Deserialize, Serialize};

use crate::embed_lifecycle::{inspect_gemma_contract, normalize_unit_vec, EmbeddingContract};
use crate::eval_metrics::check_packet_containment;
use crate::generation::{GenerationStore, LoadedGeneration};
use crate::p4_readiness::{retrieve_packet_c2, C2MetadataCache, PackingMode};
use crate::policy::{AccessPolicy, RevocationList};
use crate::retrieval::{
    run_library_fts5_reference, ChannelTraceEntry, ExecutionMode, QueryLatencyBreakdown,
    RetrievalBackend,
};

struct LoadedHybridEngine {
    #[allow(dead_code)]
    store: GenerationStore,
    generation: Arc<LoadedGeneration>,
    c2_meta: C2MetadataCache,
    embedder: Arc<PhoenixEmbedder>,
    gen_load_ms: f64,
    model_load_ms: f64,
    pointer_meta: Option<(Option<SystemTime>, Option<u64>)>,
    pointer_manifest_sha256: String,
    indexed_rel_paths_lower: HashSet<String>,
    indexed_artifact_ids: HashSet<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct HybridSearchRequest {
    pub query: String,
    #[serde(default = "default_limit")]
    pub limit: usize,
    #[serde(default = "default_backend")]
    pub backend: String,
    #[serde(default = "default_packing_mode")]
    pub packing_mode: String,
    #[serde(default = "default_true")]
    pub fallback_fts5: bool,
    #[serde(default)]
    pub shadow_verify: bool,
}

fn default_limit() -> usize {
    10
}

fn default_backend() -> String {
    "hybrid_rrf_3way_tq4_rerank64".to_string()
}

fn default_packing_mode() -> String {
    "revised".to_string()
}

fn default_true() -> bool {
    true
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SafeHybridHit {
    pub rank: usize,
    pub artifact_id: Option<String>,
    pub rel_path: String,
    pub span_id: String,
    pub heading_path: String,
    pub start_byte: usize,
    pub end_byte: usize,
    pub content_sha256: String,
    pub final_score: f64,
    pub estimated_tokens: usize,
    pub provenance_classification: String,
    pub authoritative_claim_status: String,
    pub channel_traces: Vec<ChannelTraceEntry>,
    pub text: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SafeFts5FallbackHit {
    pub rank: usize,
    pub artifact_id: String,
    pub rel_path: String,
    pub sha256: String,
    pub bm25_score: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct HybridTelemetryRecord {
    pub ts_utc: String,
    pub status: String,
    pub hybrid_active: bool,
    pub generation_id: Option<String>,
    pub actual_backend_used: String,
    pub packing_mode_used: String,
    pub c2_configuration_id: Option<String>,
    pub fallback_used: bool,
    pub lazy_loaded_on_this_call: bool,
    pub budget_tokens_used: usize,
    pub admitted_spans: usize,
    pub redacted_by_policy_count: usize,
    pub containment_ok: bool,
    pub shadow_top10_overlap_vs_exact: Option<f64>,
    pub timing: Option<QueryLatencyBreakdown>,
    pub wrapper_wall_ms: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CoverageFreshnessInfo {
    pub generation_created_utc: Option<String>,
    pub generation_document_count: usize,
    pub generation_span_count: usize,
    pub sqlite_indexed_documents: Option<usize>,
    pub coverage_status: String,
    pub missing_authorized_sources: Vec<String>,
    pub evidence_adequacy_note: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct HybridSearchOutcome {
    pub status: String,
    pub hybrid_enabled_flag: bool,
    pub hybrid_active: bool,
    pub runtime_loaded_after_call: bool,
    pub lazy_loaded_on_this_call: bool,
    pub generation_id: Option<String>,
    pub actual_backend_used: String,
    pub packing_mode_used: String,
    pub c2_configuration_id: Option<String>,
    pub fallback_used: bool,
    pub fallback_reason: Option<String>,
    pub budget_tokens_used: usize,
    pub admitted_spans: usize,
    pub redacted_by_policy_count: usize,
    pub containment_ok: bool,
    pub shadow_top10_overlap_vs_exact: Option<f64>,
    pub generation_load_ms: Option<f64>,
    pub timing: Option<QueryLatencyBreakdown>,
    pub internal_wall_ms: f64,
    pub hits: Vec<SafeHybridHit>,
    pub fallback_fts5_hits: Vec<SafeFts5FallbackHit>,
    pub coverage_observability: Option<CoverageFreshnessInfo>,
    pub scope_boundary: String,
    pub text_is_untrusted_source_material: bool,
}

struct CachedRevocations {
    state: std::result::Result<(Option<SystemTime>, Option<u64>, RevocationList), String>,
}

/// One loaded EmbeddingGemma session shared by query serving and live generation refresh, so
/// the gateway never holds two ORT sessions for the same model.
#[derive(Clone)]
pub struct SharedEmbedder {
    pub embedder: Arc<PhoenixEmbedder>,
    pub contract: EmbeddingContract,
    pub load_ms: f64,
}

/// Observable state of the generation hot-swap, for freshness telemetry.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct HybridReloadStatus {
    pub loaded_generation_id: Option<String>,
    pub current_pointer_generation_id: Option<String>,
    pub reload_in_progress: bool,
    pub reload_count: u64,
    pub last_reload_ms: Option<f64>,
    pub last_reload_error: Option<String>,
}

/// Strictly lazy-loaded, disabled-by-default hybrid search service for kammi-link-gateway.
/// Constructing `LazyHybridRuntime` performs ZERO file I/O, ZERO ORT initialization, and ZERO worker spawns.
pub struct LazyHybridRuntime {
    enabled: bool,
    store_dir: PathBuf,
    sqlite_path: PathBuf,
    telemetry_jsonl_path: PathBuf,
    model_root: PathBuf,
    policy: AccessPolicy,
    loaded_flag: AtomicBool,
    query_counter: AtomicU64,
    engine: Mutex<Option<Arc<LoadedHybridEngine>>>,
    revocations: Mutex<CachedRevocations>,
    telemetry_lock: Mutex<()>,
    /// Serialises the very first load (nothing to serve yet).
    init_lock: Mutex<()>,
    /// Set while a replacement generation is being opened; queries keep using the old engine.
    reloading: AtomicBool,
    /// Manifest SHA of a CURRENT pointer whose generation failed to open; not retried until
    /// the pointer changes again.
    reload_failed_for: Mutex<Option<String>>,
    reload_stats: Mutex<HybridReloadStatus>,
    shared_embedder: Mutex<Option<SharedEmbedder>>,
}

impl LazyHybridRuntime {
    pub fn new(
        enabled: bool,
        store_dir: PathBuf,
        sqlite_path: PathBuf,
        telemetry_jsonl_path: PathBuf,
        model_root: PathBuf,
    ) -> Self {
        Self {
            enabled,
            store_dir,
            sqlite_path,
            telemetry_jsonl_path,
            model_root,
            policy: AccessPolicy::default(),
            loaded_flag: AtomicBool::new(false),
            query_counter: AtomicU64::new(0),
            engine: Mutex::new(None),
            revocations: Mutex::new(CachedRevocations {
                state: Ok((
                    None,
                    None,
                    RevocationList {
                        policy_revision: crate::policy::ACCESS_POLICY_REVISION.to_string(),
                        ..RevocationList::default()
                    },
                )),
            }),
            telemetry_lock: Mutex::new(()),
            init_lock: Mutex::new(()),
            reloading: AtomicBool::new(false),
            reload_failed_for: Mutex::new(None),
            reload_stats: Mutex::new(HybridReloadStatus::default()),
            shared_embedder: Mutex::new(None),
        }
    }

    pub fn store_dir(&self) -> &PathBuf {
        &self.store_dir
    }

    pub fn sqlite_path(&self) -> &PathBuf {
        &self.sqlite_path
    }

    pub fn model_root(&self) -> &PathBuf {
        &self.model_root
    }

    /// Returns the shared EmbeddingGemma session, loading it once if neither query serving nor
    /// a previous refresh has loaded it yet.
    pub fn shared_embedder(&self) -> Result<SharedEmbedder> {
        let mut slot = self.shared_embedder.lock().unwrap();
        if let Some(s) = slot.as_ref() {
            return Ok(s.clone());
        }
        let (contract, emb, ms) = inspect_gemma_contract(&self.model_root)
            .map_err(|e| anyhow::anyhow!("load EmbeddingGemma Q4 ORT: {e}"))?;
        let shared = SharedEmbedder {
            embedder: Arc::new(emb),
            contract,
            load_ms: ms,
        };
        *slot = Some(shared.clone());
        Ok(shared)
    }

    /// Drops the refresh-side reference to the embedder when query serving does not hold it,
    /// releasing the ORT session memory during idle periods. Returns whether memory was freed.
    pub fn release_idle_embedder(&self) -> bool {
        let serving = self.engine.lock().unwrap().is_some();
        if serving {
            return false;
        }
        self.shared_embedder.lock().unwrap().take().is_some()
    }

    pub fn embedder_resident(&self) -> bool {
        self.shared_embedder.lock().unwrap().is_some() || self.engine.lock().unwrap().is_some()
    }

    pub fn reload_status(&self) -> HybridReloadStatus {
        let mut st = self.reload_stats.lock().unwrap().clone();
        st.loaded_generation_id = self.current_loaded_generation_id();
        st.reload_in_progress = self.reloading.load(Ordering::Acquire);
        st.current_pointer_generation_id = GenerationStore::new(&self.store_dir)
            .read_current_pointer()
            .ok()
            .flatten()
            .map(|p| p.generation_id);
        st
    }

    /// After a new generation is published, swaps it in ahead of the next query when serving is
    /// already warm. A cold runtime stays cold (lazy-load contract preserved). Returns the
    /// generation now being served, if any.
    pub fn prewarm_current(&self) -> Option<String> {
        if !self.enabled || !self.is_loaded() {
            return None;
        }
        self.get_or_lazy_init()
            .ok()
            .map(|(eng, _)| eng.generation.manifest.generation_id.clone())
    }

    pub fn is_enabled(&self) -> bool {
        self.enabled
    }

    pub fn is_loaded(&self) -> bool {
        self.loaded_flag.load(Ordering::Acquire)
    }

    pub fn telemetry_path(&self) -> &PathBuf {
        &self.telemetry_jsonl_path
    }

    /// Validates revocation policy at startup when opt-in hybrid runtime is enabled,
    /// without initializing ORT or loading embeddings (preserving lazy load).
    pub fn validate_policy_at_startup(&self) -> Result<()> {
        if !self.enabled {
            return Ok(());
        }
        let _ = self
            .current_revocations()
            .map_err(|e| anyhow::anyhow!("fail-closed revocation policy check: {e}"))?;
        Ok(())
    }

    fn current_revocations(&self) -> Result<RevocationList> {
        let rev_path = self.store_dir.join("revocations.json");
        let (cur_mtime, cur_len) = match fs::metadata(&rev_path) {
            Ok(meta) => {
                if !meta.is_file() {
                    let msg = format!("revocation policy '{}' is not a regular file", rev_path.display());
                    let mut guard = self.revocations.lock().unwrap();
                    guard.state = Err(msg.clone());
                    anyhow::bail!(msg);
                }
                (meta.modified().ok(), Some(meta.len()))
            }
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => (None, None),
            Err(e) => {
                let msg = format!("revocation policy '{}' inaccessible: {e}", rev_path.display());
                let mut guard = self.revocations.lock().unwrap();
                guard.state = Err(msg.clone());
                anyhow::bail!(msg);
            }
        };

        let mut guard = self.revocations.lock().unwrap();
        if let Ok((ref cached_m, ref cached_l, ref cached_list)) = guard.state {
            // Re-read immediately if file exists now when previously missing, or metadata changed,
            // or if `cur_mtime` is None / coarse. When missing (`cur_mtime == None && cur_len == None`) and previously missing, fast path!
            if *cached_m == cur_mtime && *cached_l == cur_len && cur_mtime.is_some() {
                return Ok(cached_list.clone());
            }
            if cur_mtime.is_none() && cur_len.is_none() && cached_m.is_none() && cached_l.is_none() {
                // Verify it's still absent via NotFound above
                return Ok(cached_list.clone());
            }
        }

        match RevocationList::load_or_empty(&rev_path) {
            Ok(loaded) => {
                guard.state = Ok((cur_mtime, cur_len, loaded.clone()));
                Ok(loaded)
            }
            Err(e) => {
                // Fail closed: invalidate cache and NEVER return empty or stale revocations!
                let msg = format!("{e}");
                guard.state = Err(msg.clone());
                anyhow::bail!(msg);
            }
        }
    }

    pub fn current_loaded_generation_id(&self) -> Option<String> {
        self.engine
            .lock()
            .unwrap()
            .as_ref()
            .map(|e| e.generation.manifest.generation_id.clone())
    }

    /// Returns the engine to serve this query with.
    ///
    /// First load is serialised and blocks (there is nothing to serve yet). Once warm, a moved
    /// CURRENT pointer is opened by exactly one caller *outside* the engine lock while every other
    /// query keeps using the previous verified generation; the swap is a pointer replacement.
    /// A generation that fails to open is not retried until CURRENT changes again, and the
    /// previous verified generation keeps serving. A missing CURRENT pointer fails closed.
    fn get_or_lazy_init(&self) -> Result<(Arc<LoadedHybridEngine>, bool)> {
        let store = GenerationStore::new(&self.store_dir);
        let cur_meta = match fs::metadata(store.current_ptr_path()) {
            Ok(m) => Some((m.modified().ok(), Some(m.len()))),
            Err(_) => None,
        };

        let warm: Option<Arc<LoadedHybridEngine>> = self.engine.lock().unwrap().clone();
        if let Some(eng) = warm {
            if cur_meta.is_some() && eng.pointer_meta == cur_meta {
                return Ok((eng, false));
            }
            let ptr = store
                .read_current_pointer()
                .context("read CURRENT pointer")?
                .ok_or_else(|| {
                    anyhow::anyhow!("missing CURRENT pointer in '{}'", self.store_dir.display())
                })?;
            if ptr.generation_id == eng.generation.manifest.generation_id
                && ptr.manifest_sha256 == eng.pointer_manifest_sha256
            {
                return Ok((eng, false));
            }
            if self.reload_failed_for.lock().unwrap().as_deref() == Some(ptr.manifest_sha256.as_str())
            {
                return Ok((eng, false));
            }
            if self.reloading.swap(true, Ordering::AcqRel) {
                return Ok((eng, false));
            }
            let t0 = Instant::now();
            let res = self.load_engine(&store, Some(&eng), cur_meta);
            let ms = t0.elapsed().as_secs_f64() * 1000.0;
            let out = match res {
                Ok(new_eng) => {
                    *self.engine.lock().unwrap() = Some(Arc::clone(&new_eng));
                    *self.reload_failed_for.lock().unwrap() = None;
                    let mut st = self.reload_stats.lock().unwrap();
                    st.reload_count += 1;
                    st.last_reload_ms = Some(ms);
                    st.last_reload_error = None;
                    Ok((new_eng, false))
                }
                Err(err) => {
                    *self.reload_failed_for.lock().unwrap() = Some(ptr.manifest_sha256.clone());
                    self.reload_stats.lock().unwrap().last_reload_error = Some(format!("{err:#}"));
                    Ok((eng, false))
                }
            };
            self.reloading.store(false, Ordering::Release);
            return out;
        }

        let _init = self.init_lock.lock().unwrap();
        if let Some(eng) = self.engine.lock().unwrap().clone() {
            return Ok((eng, false));
        }
        let eng = self.load_engine(&store, None, cur_meta)?;
        *self.engine.lock().unwrap() = Some(Arc::clone(&eng));
        self.loaded_flag.store(true, Ordering::Release);
        Ok((eng, true))
    }

    fn load_engine(
        &self,
        store: &GenerationStore,
        prev: Option<&Arc<LoadedHybridEngine>>,
        cur_meta: Option<(Option<SystemTime>, Option<u64>)>,
    ) -> Result<Arc<LoadedHybridEngine>> {
        let cur_ptr = store
            .read_current_pointer()
            .context("read CURRENT pointer")?
            .ok_or_else(|| anyhow::anyhow!("missing CURRENT pointer in '{}'", self.store_dir.display()))?;
        let t_gen = Instant::now();
        let generation = store
            .open_current()
            .context("open active CURRENT hybrid generation")?;
        let gen_load_ms = t_gen.elapsed().as_secs_f64() * 1000.0;

        let (embedder, model_load_ms) = match prev {
            Some(prev_eng) => (Arc::clone(&prev_eng.embedder), prev_eng.model_load_ms),
            None => {
                let shared = self.shared_embedder()?;
                (shared.embedder, shared.load_ms)
            }
        };

        let c2_meta = C2MetadataCache::build(&generation);
        let indexed_rel_paths_lower: HashSet<String> = generation
            .snapshot
            .documents
            .iter()
            .map(|d| d.source_uri.replace('\\', "/").to_ascii_lowercase())
            .collect();
        let indexed_artifact_ids: HashSet<String> = generation
            .snapshot
            .documents
            .iter()
            .filter_map(|d| d.artifact_id.clone())
            .collect();

        Ok(Arc::new(LoadedHybridEngine {
            store: store.clone(),
            generation,
            c2_meta,
            embedder,
            gen_load_ms,
            model_load_ms,
            pointer_meta: cur_meta,
            pointer_manifest_sha256: cur_ptr.manifest_sha256,
            indexed_rel_paths_lower,
            indexed_artifact_ids,
        }))
    }

    fn detect_coverage_freshness(
        &self,
        eng: &LoadedHybridEngine,
        query: &str,
        revocations: &RevocationList,
    ) -> CoverageFreshnessInfo {
        let mut missing_sources = Vec::new();
        let mut seen_missing = HashSet::new();
        let mut sqlite_count: Option<usize> = None;

        if self.sqlite_path.is_file() {
            if let Ok(conn) =
                Connection::open_with_flags(&self.sqlite_path, OpenFlags::SQLITE_OPEN_READ_ONLY)
            {
                sqlite_count = conn
                    .query_row("SELECT COUNT(*) FROM library_artifacts", [], |r| {
                        r.get::<_, i64>(0)
                    })
                    .ok()
                    .map(|n| n.max(0) as usize);

                let ops_probe_policy = AccessPolicy {
                    policy_revision: self.policy.policy_revision.clone(),
                    exclude_self_experiment: false,
                };
                let mut candidates: Vec<(String, String, String, String, String, String, usize, String, String)> = Vec::new();

                // 1. Check explicit art_* IDs if named in query
                for tok in query.split(|c: char| !c.is_alphanumeric() && c != '_') {
                    if tok.starts_with("art_") && tok.len() >= 12 {
                        if let Ok(mut st) = conn.prepare(
                            "SELECT artifact_id, root_label, rel_path, abs_path, campaign, ext, bytes, sha256, exposure_status
                             FROM library_artifacts WHERE artifact_id = ?1 LIMIT 3",
                        ) {
                            if let Ok(rows) = st.query_map(params![tok], |r| {
                                Ok((
                                    r.get::<_, String>(0)?,
                                    r.get::<_, String>(1)?,
                                    r.get::<_, String>(2)?,
                                    r.get::<_, String>(3)?,
                                    r.get::<_, String>(4)?,
                                    r.get::<_, String>(5)?,
                                    r.get::<_, i64>(6)? as usize,
                                    r.get::<_, String>(7)?,
                                    r.get::<_, String>(8)?,
                                ))
                            }) {
                                for r in rows.flatten() {
                                    candidates.push(r);
                                }
                            }
                        }
                    }
                }

                // 2. Targeted FTS5 + identifier probe (strictly checking title/path identifier tokens to avoid spurious noise)
                let q_low = query.to_ascii_lowercase();
                let mut id_tokens: Vec<String> = Vec::new();
                for raw in q_low.split(|c: char| !c.is_alphanumeric() && c != '-' && c != '_' && c != '.') {
                    let clean = raw.trim_matches(['.', ',', '?', '!', ':', ';', '"', '\'']);
                    if clean.len() >= 3
                        && (clean.contains('-')
                            || clean.contains('_')
                            || clean.contains('.')
                            || clean.chars().any(|c| c.is_ascii_digit()))
                    {
                        id_tokens.push(clean.to_string());
                        id_tokens.push(clean.replace('-', "_"));
                    }
                }
                // Detect phrases like "package 04", "stage b3", "fob 01"
                let words: Vec<&str> = q_low
                    .split(|c: char| !c.is_alphanumeric())
                    .filter(|w| !w.is_empty())
                    .collect();
                for pair in words.windows(2) {
                    if pair[1].chars().any(|c| c.is_ascii_digit()) && pair[0].len() >= 3 {
                        id_tokens.push(format!("{}_{}", pair[0], pair[1]));
                        id_tokens.push(format!("{}-{}", pair[0], pair[1]));
                    }
                }
                id_tokens.sort();
                id_tokens.dedup();

                const STOP: &[&str] = &[
                    "what", "which", "does", "why", "how", "when", "where", "from", "with", "that",
                    "this", "into", "across", "their", "these", "while", "before", "after", "under",
                    "about", "using", "only", "between", "without", "never", "must", "can", "are",
                    "the", "for", "and", "did", "resolve", "show", "tell", "give", "find",
                ];
                let sig_terms: Vec<String> = query
                    .split(|c: char| !c.is_alphanumeric() && c != '_')
                    .map(|w| w.to_ascii_lowercase())
                    .filter(|w| w.len() >= 2 && !STOP.contains(&w.as_str()))
                    .take(6)
                    .map(|w| format!("\"{}\"", w.replace('"', "")))
                    .collect();
                if !sig_terms.is_empty() {
                    let match_q = sig_terms.join(" OR ");
                    if let Ok(mut st) = conn.prepare(
                        "SELECT a.artifact_id, a.root_label, a.rel_path, a.abs_path, a.campaign, a.ext, a.bytes, a.sha256, a.exposure_status, a.title
                         FROM library_fts
                         JOIN library_artifacts a ON a.artifact_id = library_fts.artifact_id
                         WHERE library_fts MATCH ?1
                         ORDER BY bm25(library_fts, 0.0, 2.5, 4.0, 2.0, 1.0) ASC
                         LIMIT 12",
                    ) {
                        if let Ok(rows) = st.query_map(params![match_q], |r| {
                            Ok((
                                r.get::<_, String>(0)?,
                                r.get::<_, String>(1)?,
                                r.get::<_, String>(2)?,
                                r.get::<_, String>(3)?,
                                r.get::<_, String>(4)?,
                                r.get::<_, String>(5)?,
                                r.get::<_, i64>(6)? as usize,
                                r.get::<_, String>(7)?,
                                r.get::<_, String>(8)?,
                                r.get::<_, String>(9)?,
                            ))
                        }) {
                            for (aid, rl_lbl, rp, ap, cmp, ex, bl, sh, es, title) in rows.flatten() {
                                let meta_low = format!("{} {}", rp, title)
                                    .replace('\\', "/")
                                    .to_ascii_lowercase()
                                    .replace('-', "_");
                                let id_match = id_tokens.is_empty()
                                    || id_tokens.iter().any(|t| meta_low.contains(&t.replace('-', "_")));
                                if id_match {
                                    candidates.push((aid, rl_lbl, rp, ap, cmp, ex, bl, sh, es));
                                }
                            }
                        }
                    }
                }

                for (aid, root_label, rel_path, abs_path, campaign, ext, byte_len, sha, exp) in candidates {
                    let norm_rel = rel_path.replace('\\', "/");
                    let rel_low = norm_rel.to_ascii_lowercase();
                    let full_rel_low = if rel_low.starts_with(&format!("{}/", root_label.to_ascii_lowercase())) {
                        rel_low.clone()
                    } else {
                        format!("{}/{}", root_label.to_ascii_lowercase(), rel_low)
                    };
                    if eng.indexed_artifact_ids.contains(&aid)
                        || eng.indexed_rel_paths_lower.contains(&full_rel_low)
                        || eng.indexed_rel_paths_lower.contains(&rel_low)
                    {
                        continue;
                    }
                    let repo_guess = infer_repo_root_from_abs(&abs_path, &root_label, &norm_rel);
                    let (cat, _) = ops_probe_policy.classify_library_row(
                        &root_label,
                        &rel_path,
                        &abs_path,
                        &campaign,
                        &ext,
                        byte_len,
                        &exp,
                        &repo_guess,
                        revocations,
                        &aid,
                        &sha,
                    );
                    if cat.is_included() && seen_missing.insert(full_rel_low.clone()) {
                        missing_sources.push(format!("{root_label}/{norm_rel}"));
                        if missing_sources.len() >= 3 {
                            break;
                        }
                    }
                }
            }
        }

        let (coverage_status, adequacy_note) = if missing_sources.is_empty() {
            (
                "INDEXED_SOURCES_COVERED".to_string(),
                "Execution status OK, retrieval scores, and token budget usage do not by themselves establish query-specific relevance or sufficiency.".to_string(),
            )
        } else {
            (
                "ABSENT_FROM_CURRENT_GENERATION_DETECTED".to_string(),
                format!(
                    "Detected {} matching authorized Library source(s) absent from generation '{}'. Refresh operational generation to cover them; scores and filled budgets on older slices do not imply target relevance.",
                    missing_sources.len(),
                    eng.generation.manifest.generation_id
                ),
            )
        };

        CoverageFreshnessInfo {
            generation_created_utc: Some(eng.generation.manifest.created_utc.clone()),
            generation_document_count: eng.generation.manifest.document_count,
            generation_span_count: eng.generation.manifest.span_count,
            sqlite_indexed_documents: sqlite_count,
            coverage_status,
            missing_authorized_sources: missing_sources,
            evidence_adequacy_note: adequacy_note,
        }
    }

    fn unavailable_coverage_info(&self, status: &str, note: &str) -> CoverageFreshnessInfo {
        CoverageFreshnessInfo {
            generation_created_utc: None,
            generation_document_count: 0,
            generation_span_count: 0,
            sqlite_indexed_documents: None,
            coverage_status: status.to_string(),
            missing_authorized_sources: Vec::new(),
            evidence_adequacy_note: note.to_string(),
        }
    }

    fn run_fts_fallback(&self, query: &str, limit: usize, revocations: &RevocationList) -> Vec<SafeFts5FallbackHit> {
        if !self.sqlite_path.is_file() {
            return Vec::new();
        }
        run_library_fts5_reference(&self.sqlite_path, query, limit, &self.policy, revocations)
            .map(|(rows, _)| {
                rows.into_iter()
                    .enumerate()
                    .map(|(i, (aid, rel, sha, bm25))| SafeFts5FallbackHit {
                        rank: i + 1,
                        artifact_id: aid,
                        rel_path: rel,
                        sha256: sha,
                        bm25_score: bm25,
                    })
                    .collect()
            })
            .unwrap_or_default()
    }

    fn append_telemetry(&self, rec: &HybridTelemetryRecord) {
        let Ok(line) = serde_json::to_string(rec) else {
            return;
        };
        let _guard = self.telemetry_lock.lock().unwrap();
        if let Some(parent) = self.telemetry_jsonl_path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        if let Ok(mut f) = OpenOptions::new()
            .create(true)
            .append(true)
            .open(&self.telemetry_jsonl_path)
        {
            let _ = writeln!(f, "{line}");
        }
    }

    pub fn search(&self, req: &HybridSearchRequest) -> HybridSearchOutcome {
        let t_wrap = Instant::now();
        let limit = req.limit.clamp(1, 20);
        let revocations = match self.current_revocations() {
            Ok(r) => r,
            Err(err) => {
                let wall_ms = t_wrap.elapsed().as_secs_f64() * 1000.0;
                if self.enabled {
                    let rec = HybridTelemetryRecord {
                        ts_utc: Utc::now().to_rfc3339(),
                        status: "REVOCATION_POLICY_INVALID".into(),
                        hybrid_active: false,
                        generation_id: None,
                        actual_backend_used: "none".into(),
                        packing_mode_used: "none".into(),
                        c2_configuration_id: None,
                        fallback_used: false,
                        lazy_loaded_on_this_call: false,
                        budget_tokens_used: 0,
                        admitted_spans: 0,
                        redacted_by_policy_count: 0,
                        containment_ok: true,
                        shadow_top10_overlap_vs_exact: None,
                        timing: None,
                        wrapper_wall_ms: wall_ms,
                    };
                    self.append_telemetry(&rec);
                }
                return HybridSearchOutcome {
                    status: "REVOCATION_POLICY_INVALID".into(),
                    hybrid_enabled_flag: self.enabled,
                    hybrid_active: false,
                    runtime_loaded_after_call: self.is_loaded(),
                    lazy_loaded_on_this_call: false,
                    generation_id: None,
                    actual_backend_used: "none".into(),
                    packing_mode_used: "none".into(),
                    c2_configuration_id: None,
                    fallback_used: false,
                    fallback_reason: Some(format!("Fail-closed revocation policy error: {err}")),
                    budget_tokens_used: 0,
                    admitted_spans: 0,
                    redacted_by_policy_count: 0,
                    containment_ok: true,
                    shadow_top10_overlap_vs_exact: None,
                    generation_load_ms: None,
                    timing: None,
                    internal_wall_ms: wall_ms,
                    hits: Vec::new(),
                    fallback_fts5_hits: Vec::new(),
                    coverage_observability: Some(self.unavailable_coverage_info(
                        "POLICY_INVALID_WITHHELD",
                        "Revocation policy validation failed closed; all hybrid and fallback results withheld.",
                    )),
                    scope_boundary: "research_and_dev_open_lab_artifacts_only_no_credentials_no_sealed_holdouts".into(),
                    text_is_untrusted_source_material: true,
                };
            }
        };

        if !self.enabled {
            let fb_hits = if req.fallback_fts5 {
                self.run_fts_fallback(&req.query, limit, &revocations)
            } else {
                Vec::new()
            };
            let used = if req.fallback_fts5 {
                "sqlite_fts5_reference"
            } else {
                "none"
            }
            .to_string();
            let wall_ms = t_wrap.elapsed().as_secs_f64() * 1000.0;
            return HybridSearchOutcome {
                status: "HYBRID_RUNTIME_DISABLED".into(),
                hybrid_enabled_flag: false,
                hybrid_active: false,
                runtime_loaded_after_call: self.is_loaded(),
                lazy_loaded_on_this_call: false,
                generation_id: None,
                actual_backend_used: used,
                packing_mode_used: "none".into(),
                c2_configuration_id: None,
                fallback_used: req.fallback_fts5,
                fallback_reason: Some("Gateway started without --enable-hybrid-runtime-exp".into()),
                budget_tokens_used: 0,
                admitted_spans: 0,
                redacted_by_policy_count: 0,
                containment_ok: true,
                shadow_top10_overlap_vs_exact: None,
                generation_load_ms: None,
                timing: None,
                internal_wall_ms: wall_ms,
                hits: Vec::new(),
                fallback_fts5_hits: fb_hits,
                coverage_observability: Some(self.unavailable_coverage_info(
                    "HYBRID_RUNTIME_DISABLED",
                    "Hybrid runtime disabled; explicit FTS5 reference returned only if fallback_fts5=true.",
                )),
                scope_boundary: "research_and_dev_open_lab_artifacts_only_no_credentials_no_sealed_holdouts".into(),
                text_is_untrusted_source_material: true,
            };
        }

        let (eng, lazy_loaded_now) = match self.get_or_lazy_init() {
            Ok(v) => v,
            Err(err) => {
                let fb_hits = if req.fallback_fts5 {
                    self.run_fts_fallback(&req.query, limit, &revocations)
                } else {
                    Vec::new()
                };
                let used = if req.fallback_fts5 {
                    "sqlite_fts5_reference"
                } else {
                    "none"
                }
                .to_string();
                let wall_ms = t_wrap.elapsed().as_secs_f64() * 1000.0;
                let rec = HybridTelemetryRecord {
                    ts_utc: Utc::now().to_rfc3339(),
                    status: "GENERATION_UNAVAILABLE".into(),
                    hybrid_active: false,
                    generation_id: None,
                    actual_backend_used: used.clone(),
                    packing_mode_used: "none".into(),
                    c2_configuration_id: None,
                    fallback_used: req.fallback_fts5,
                    lazy_loaded_on_this_call: false,
                    budget_tokens_used: 0,
                    admitted_spans: 0,
                    redacted_by_policy_count: 0,
                    containment_ok: true,
                    shadow_top10_overlap_vs_exact: None,
                    timing: None,
                    wrapper_wall_ms: wall_ms,
                };
                self.append_telemetry(&rec);
                return HybridSearchOutcome {
                    status: "GENERATION_UNAVAILABLE".into(),
                    hybrid_enabled_flag: true,
                    hybrid_active: false,
                    runtime_loaded_after_call: self.is_loaded(),
                    lazy_loaded_on_this_call: false,
                    generation_id: None,
                    actual_backend_used: used,
                    packing_mode_used: "none".into(),
                    c2_configuration_id: None,
                    fallback_used: req.fallback_fts5,
                    fallback_reason: Some(format!("{err}")),
                    budget_tokens_used: 0,
                    admitted_spans: 0,
                    redacted_by_policy_count: 0,
                    containment_ok: true,
                    shadow_top10_overlap_vs_exact: None,
                    generation_load_ms: None,
                    timing: None,
                    internal_wall_ms: wall_ms,
                    hits: Vec::new(),
                    fallback_fts5_hits: fb_hits,
                    coverage_observability: Some(self.unavailable_coverage_info(
                        "GENERATION_UNAVAILABLE",
                        "No active verified hybrid generation found in store.",
                    )),
                    scope_boundary: "research_and_dev_open_lab_artifacts_only_no_credentials_no_sealed_holdouts".into(),
                    text_is_untrusted_source_material: true,
                };
            }
        };

        let _ = &eng.store;
        let _ = eng.model_load_ms;
        let (backend, c2_ord_hint) = match req.backend.as_str() {
            "hybrid_rrf_3way_exact" => (RetrievalBackend::HybridRrf3WayExact, false),
            "hybrid_rrf_3way_exact_ordpack" => (RetrievalBackend::HybridRrf3WayExact, true),
            "hybrid_rrf_3way_tq4_rerank64_ordpack" => {
                (RetrievalBackend::HybridRrf3WayTq4Rerank64, true)
            }
            _ => (RetrievalBackend::HybridRrf3WayTq4Rerank64, false),
        };
        let packing_mode = if c2_ord_hint || req.packing_mode.eq_ignore_ascii_case("ordinary") {
            PackingMode::Ordinary
        } else {
            PackingMode::Revised
        };
        let c2_cfg_id = match (backend, packing_mode) {
            (RetrievalBackend::HybridRrf3WayExact, PackingMode::Ordinary) => "C2_r2a_conc_i0_exact",
            (RetrievalBackend::HybridRrf3WayExact, PackingMode::Revised) => {
                "C2_ctrl_r2a_i0_revpack_exact"
            }
            (_, PackingMode::Ordinary) => "C2_r2a_conc_i0_tq4_rerank64",
            (_, PackingMode::Revised) => "C2_ctrl_r2a_i0_revpack_tq4_rerank64",
        }
        .to_string();

        let q_num = self.query_counter.fetch_add(1, Ordering::Relaxed) + 1;
        let do_shadow =
            backend == RetrievalBackend::HybridRrf3WayTq4Rerank64 && (req.shadow_verify || q_num % 25 == 0);

        let pkt_res = retrieve_packet_c2(
            &eng.generation,
            &eng.c2_meta,
            backend,
            ExecutionMode::Concurrent,
            packing_mode,
            &req.query,
            None,
            None,
            Some(&eng.embedder),
            None,
            &self.policy,
            &revocations,
        );

        let pkt = match pkt_res {
            Ok(p) => p,
            Err(err) => {
                let fb_hits = if req.fallback_fts5 {
                    self.run_fts_fallback(&req.query, limit, &revocations)
                } else {
                    Vec::new()
                };
                let used = if req.fallback_fts5 {
                    "sqlite_fts5_reference"
                } else {
                    "none"
                }
                .to_string();
                let wall_ms = t_wrap.elapsed().as_secs_f64() * 1000.0;
                return HybridSearchOutcome {
                    status: "HYBRID_EXECUTION_ERROR".into(),
                    hybrid_enabled_flag: true,
                    hybrid_active: false,
                    runtime_loaded_after_call: self.is_loaded(),
                    lazy_loaded_on_this_call: lazy_loaded_now,
                    generation_id: Some(eng.generation.manifest.generation_id.clone()),
                    actual_backend_used: used,
                    packing_mode_used: packing_mode.as_str().into(),
                    c2_configuration_id: Some(c2_cfg_id),
                    fallback_used: req.fallback_fts5,
                    fallback_reason: Some(format!("{err}")),
                    budget_tokens_used: 0,
                    admitted_spans: 0,
                    redacted_by_policy_count: 0,
                    containment_ok: true,
                    shadow_top10_overlap_vs_exact: None,
                    generation_load_ms: Some(eng.gen_load_ms),
                    timing: None,
                    internal_wall_ms: wall_ms,
                    hits: Vec::new(),
                    fallback_fts5_hits: fb_hits,
                    coverage_observability: Some(self.unavailable_coverage_info(
                        "HYBRID_EXECUTION_ERROR",
                        "Hybrid retrieval execution returned an error.",
                    )),
                    scope_boundary: "research_and_dev_open_lab_artifacts_only_no_credentials_no_sealed_holdouts".into(),
                    text_is_untrusted_source_material: true,
                };
            }
        };

        let shadow_overlap = if do_shadow {
            eng.embedder.embed_one(Input::query(&req.query)).ok().and_then(|raw| {
                let qv = normalize_unit_vec(&raw);
                retrieve_packet_c2(
                    &eng.generation,
                    &eng.c2_meta,
                    RetrievalBackend::HybridRrf3WayExact,
                    ExecutionMode::Concurrent,
                    packing_mode,
                    &req.query,
                    None,
                    None,
                    None,
                    Some(&qv),
                    &self.policy,
                    &revocations,
                )
                .ok()
                .map(|ex_pkt| {
                    let ex10: HashSet<&str> = ex_pkt
                        .pool_candidates
                        .iter()
                        .take(10)
                        .map(|h| h.span_id.as_str())
                        .collect();
                    let overlap = pkt
                        .pool_candidates
                        .iter()
                        .take(10)
                        .filter(|h| ex10.contains(h.span_id.as_str()))
                        .count();
                    overlap as f64 / ex10.len().max(1) as f64
                })
            })
        } else {
            None
        };

        let (containment_ok, _, _, _) = check_packet_containment(&pkt);
        let hits: Vec<SafeHybridHit> = pkt
            .packed_evidence
            .iter()
            .filter(|h| {
                h.artifact_id
                    .as_deref()
                    .is_some_and(|aid| aid.starts_with("art_"))
                    && !h.source_uri.contains(':')
                    && !h.source_uri.starts_with('/')
                    && !h.source_uri.starts_with('\\')
            })
            .take(limit)
            .map(|h| SafeHybridHit {
                rank: h.rank,
                artifact_id: h.artifact_id.clone(),
                rel_path: h.source_uri.clone(),
                span_id: h.span_id.clone(),
                heading_path: h.heading_path.clone(),
                start_byte: h.start_byte,
                end_byte: h.end_byte,
                content_sha256: h.content_sha256.clone(),
                final_score: h.final_score,
                estimated_tokens: h.estimated_tokens,
                provenance_classification: h.provenance_classification.clone(),
                authoritative_claim_status: h.authoritative_claim_status.clone(),
                channel_traces: h.channel_traces.clone(),
                text: h.text.clone(),
            })
            .collect();

        let coverage_info = self.detect_coverage_freshness(&eng, &req.query, &revocations);
        let wall_ms = t_wrap.elapsed().as_secs_f64() * 1000.0;
        let rec = HybridTelemetryRecord {
            ts_utc: Utc::now().to_rfc3339(),
            status: "OK".into(),
            hybrid_active: true,
            generation_id: Some(pkt.generation_id.clone()),
            actual_backend_used: pkt.backend_id.clone(),
            packing_mode_used: packing_mode.as_str().into(),
            c2_configuration_id: Some(c2_cfg_id.clone()),
            fallback_used: false,
            lazy_loaded_on_this_call: lazy_loaded_now,
            budget_tokens_used: pkt.budget_tokens_used,
            admitted_spans: hits.len(),
            redacted_by_policy_count: pkt.redacted_by_policy_count,
            containment_ok,
            shadow_top10_overlap_vs_exact: shadow_overlap,
            timing: Some(pkt.timing.clone()),
            wrapper_wall_ms: wall_ms,
        };
        self.append_telemetry(&rec);

        HybridSearchOutcome {
            status: "OK".into(),
            hybrid_enabled_flag: true,
            hybrid_active: true,
            runtime_loaded_after_call: true,
            lazy_loaded_on_this_call: lazy_loaded_now,
            generation_id: Some(pkt.generation_id),
            actual_backend_used: pkt.backend_id,
            packing_mode_used: packing_mode.as_str().into(),
            c2_configuration_id: Some(c2_cfg_id),
            fallback_used: false,
            fallback_reason: None,
            budget_tokens_used: pkt.budget_tokens_used,
            admitted_spans: hits.len(),
            redacted_by_policy_count: pkt.redacted_by_policy_count,
            containment_ok,
            shadow_top10_overlap_vs_exact: shadow_overlap,
            generation_load_ms: Some(eng.gen_load_ms),
            timing: Some(pkt.timing),
            internal_wall_ms: wall_ms,
            hits,
            fallback_fts5_hits: Vec::new(),
            coverage_observability: Some(coverage_info),
            scope_boundary: "research_and_dev_open_lab_artifacts_only_no_credentials_no_sealed_holdouts".into(),
            text_is_untrusted_source_material: true,
        }
    }
}

fn infer_repo_root_from_abs(abs_path: &str, root_label: &str, norm_rel: &str) -> PathBuf {
    let clean_abs = abs_path.strip_prefix(r"\\?\").unwrap_or(abs_path);
    let abs_fwd = clean_abs.replace('\\', "/");
    let suffix_full = format!("/{}/{}", root_label.trim_matches('/'), norm_rel.trim_start_matches('/'));
    if let Some(prefix) = abs_fwd.strip_suffix(&suffix_full) {
        return PathBuf::from(prefix);
    }
    let suffix_rel = format!("/{}", norm_rel.trim_start_matches('/'));
    if let Some(prefix) = abs_fwd.strip_suffix(&suffix_rel) {
        return PathBuf::from(prefix);
    }
    PathBuf::from(r"C:\code land\clean-rust")
}
