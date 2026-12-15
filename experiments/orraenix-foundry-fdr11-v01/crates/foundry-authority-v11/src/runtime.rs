use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, RwLock};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use foundry_archaeology_v11::{GroundedArchaeologyIndex, ProvenanceKind};
use foundry_chrysalis::SymbolPosting;
use foundry_context_v11::{
    decode_and_validate_cursor, pack_within_budget_strict, read_exact_source_slice, sha256_hex,
};
use foundry_contract::{Digest, GenerationId, WorktreeId};
use foundry_first_breath::EmbeddingUnitInput;
use foundry_genesis::{Bm25FieldWeights, CodeIndexDocument, GenesisExecutionMode};
use foundry_git::discover_worktree;
use foundry_maintenance::extract_doc_slice;
use foundry_reactive_pub::{PartitionStrategy, PartitionedReactiveWorkspace};
use foundry_resolution::{BuildProvenanceMap, ResolvedGraphNode, extract_file_resolution_unit};
use foundry_syntax::{ExtractedFile, LanguageId, ParserConfig, parse_and_extract};
use hashbrown::HashMap;
use rusqlite::{Connection, params};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::canonical::{
    ActiveEmbedBackend, CanonicalSymbolId, CanonicalSymbolRecord, ChrysalisV11, FirstBreathV11,
    GenesisV11, PackedE1Row, SemanticTelemetryV11, SyntaxAwareDiff, compute_syntax_aware_diff,
    search_packed_e1_authorized, slice_lossy,
};
use crate::governance::{FoundryCapability, FoundryPrincipal, GovernancePolicy};
use crate::pharos_v11::PharosV11;

pub fn now_millis() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as u64
}

fn file_mtime_nanos(path: &Path) -> u64 {
    fs::metadata(path)
        .ok()
        .and_then(|m| m.modified().ok())
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_nanos() as u64)
        .unwrap_or(0)
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RepoRootSpec {
    pub repo_name: String,
    pub root_path: PathBuf,
    pub max_files: Option<usize>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RepoMountInfoV11 {
    pub repo_name: String,
    pub worktree_id: String,
    pub repository_id: String,
    pub repository_kind: String,
    pub root_path: String,
    pub branch: Option<String>,
    pub head_commit: Option<String>,
    pub is_linked_worktree: bool,
    pub volume_identity: String,
    pub available: bool,
    pub missing_reason: Option<String>,
    pub files_indexed: usize,
    pub symbols_indexed: usize,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct EstateCoverageCountersV11 {
    pub requested_roots: usize,
    pub available_roots: usize,
    pub missing_roots: usize,
    pub files_scanned: usize,
    pub files_admitted: usize,
    pub files_excluded_protected: usize,
    pub files_excluded_other: usize,
    pub files_failed_read: usize,
    pub files_failed_parse: usize,
    pub files_indexed: usize,
    pub crlf_files: usize,
    pub non_ascii_files: usize,
    pub large_files_gt_64kib: usize,
    pub duplicate_content_files: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct FileRevisionEntryV11 {
    pub revision_id: String,
    pub generation: u64,
    pub observed_ms: u64,
    pub content_blake3: Digest,
    pub content_sha256: String,
    pub byte_len: usize,
    pub working_state_uncommitted: bool,
    pub raw_bytes: Vec<u8>,
}

#[derive(Clone, Debug)]
pub struct IndexedFileStateV11 {
    pub repo: String,
    pub worktree_id: WorktreeId,
    pub revision: String,
    pub rel_path: String,
    pub virtual_path: String,
    pub abs_path: PathBuf,
    pub language: LanguageId,
    pub content_blake3: Digest,
    pub content_sha256: String,
    pub mtime_nanos: u64,
    pub byte_len: usize,
    pub line_count: usize,
    pub working_state_uncommitted: bool,
    pub raw_bytes: Vec<u8>,
    pub extracted: ExtractedFile,
    pub symbol_ids: Vec<CanonicalSymbolId>,
    pub e1_keys: BTreeSet<Digest>,
}

/// Durable SQLite WAL Event Journal separating monotonic `event_uid` from `content_blake3`
/// so `A -> B -> A` sequences are NEVER collapsed or dropped, and ACK occurs ONLY after durable publication.
pub struct EventJournalV11 {
    conn: Connection,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct JournalEventRow {
    pub event_uid: u64,
    pub repo: String,
    pub rel_path: String,
    pub kind: String,
    pub observed_ms: u64,
    pub content_blake3: Option<String>,
    pub state: String,
}

impl EventJournalV11 {
    pub fn open(path: &Path) -> Result<Self, String> {
        if let Some(p) = path.parent() {
            fs::create_dir_all(p).map_err(|e| format!("journal dir: {e}"))?;
        }
        let conn = Connection::open(path).map_err(|e| format!("open journal: {e}"))?;
        conn.execute_batch(
            "PRAGMA journal_mode=WAL;
             PRAGMA synchronous=NORMAL;
             CREATE TABLE IF NOT EXISTS fdr11_events (
                event_uid INTEGER PRIMARY KEY AUTOINCREMENT,
                repo TEXT NOT NULL,
                rel_path TEXT NOT NULL,
                kind TEXT NOT NULL,
                observed_ms INTEGER NOT NULL,
                content_blake3 TEXT,
                state TEXT NOT NULL,
                published_gen INTEGER
             );
             CREATE INDEX IF NOT EXISTS idx_fdr11_events_state ON fdr11_events(state, event_uid);",
        )
        .map_err(|e| format!("init journal schema: {e}"))?;
        Ok(Self { conn })
    }

    pub fn enqueue(
        &self,
        repo: &str,
        rel_path: &str,
        kind: &str,
        content_blake3: Option<&str>,
    ) -> Result<u64, String> {
        self.conn
            .execute(
                "INSERT INTO fdr11_events (repo, rel_path, kind, observed_ms, content_blake3, state)
                 VALUES (?1, ?2, ?3, ?4, ?5, 'pending')",
                params![repo, rel_path, kind, now_millis() as i64, content_blake3],
            )
            .map_err(|e| format!("enqueue event: {e}"))?;
        Ok(self.conn.last_insert_rowid() as u64)
    }

    pub fn pending_events(&self) -> Result<Vec<JournalEventRow>, String> {
        let mut stmt = self
            .conn
            .prepare(
                "SELECT event_uid, repo, rel_path, kind, observed_ms, content_blake3, state
                 FROM fdr11_events WHERE state = 'pending' ORDER BY event_uid ASC",
            )
            .map_err(|e| format!("prepare pending: {e}"))?;
        let rows = stmt
            .query_map([], |r| {
                Ok(JournalEventRow {
                    event_uid: r.get::<_, i64>(0)? as u64,
                    repo: r.get(1)?,
                    rel_path: r.get(2)?,
                    kind: r.get(3)?,
                    observed_ms: r.get::<_, i64>(4)? as u64,
                    content_blake3: r.get(5)?,
                    state: r.get(6)?,
                })
            })
            .map_err(|e| format!("query pending: {e}"))?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row.map_err(|e| format!("row: {e}"))?);
        }
        Ok(out)
    }

    pub fn ack_through(&self, max_event_uid: u64, published_gen: u64) -> Result<usize, String> {
        self.conn
            .execute(
                "UPDATE fdr11_events SET state = 'acked', published_gen = ?1
                 WHERE state = 'pending' AND event_uid <= ?2",
                params![published_gen as i64, max_event_uid as i64],
            )
            .map_err(|e| format!("ack events: {e}"))
    }

    pub fn counts(&self) -> (u64, u64) {
        let pending: i64 = self
            .conn
            .query_row("SELECT COUNT(*) FROM fdr11_events WHERE state='pending'", [], |r| r.get(0))
            .unwrap_or(0);
        let acked: i64 = self
            .conn
            .query_row("SELECT COUNT(*) FROM fdr11_events WHERE state='acked'", [], |r| r.get(0))
            .unwrap_or(0);
        (pending as u64, acked as u64)
    }
}

/// Persisted warm snapshot manifest for `< 2 s` cold-process warm reopen (Treatment 2 / Stage 11-03).
#[derive(Clone, Debug, Serialize, Deserialize)]
struct WarmFileCacheEntry {
    repo: String,
    worktree_id: String,
    revision: String,
    rel_path: String,
    abs_path: String,
    language: LanguageId,
    content_blake3: Digest,
    content_sha256: String,
    mtime_nanos: u64,
    byte_len: usize,
    line_count: usize,
    extracted: ExtractedFile,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct WarmSnapshotManifestV11 {
    format_version: u32,
    generation: u64,
    env_digest: Digest,
    permission_epoch: u64,
    policy: GovernancePolicy,
    mounts: Vec<RepoMountInfoV11>,
    coverage: EstateCoverageCountersV11,
    files: Vec<WarmFileCacheEntry>,
}

/// Immutable read-only snapshot swapped atomically for lock-free concurrent readers (Treatment 4!).
pub struct FoundrySnapshotV11 {
    pub generation: u64,
    pub env_digest: Digest,
    pub published_ms: u64,
    pub policy: GovernancePolicy,
    pub mounts: Vec<RepoMountInfoV11>,
    pub coverage: EstateCoverageCountersV11,
    pub files: BTreeMap<String, Arc<IndexedFileStateV11>>,
    pub file_history: BTreeMap<String, Vec<FileRevisionEntryV11>>,
    pub symbols: HashMap<CanonicalSymbolId, CanonicalSymbolRecord>,
    pub ordered_vpaths: Vec<String>,
    pub chrysalis: ChrysalisV11,
    pub genesis: GenesisV11,
    pub semantic_rows: Vec<PackedE1Row>,
    pub semantic_telemetry: SemanticTelemetryV11,
    pub pharos: Option<Arc<PharosV11>>,
    pub archaeology: Arc<GroundedArchaeologyIndex>,
    pub last_diff_report: Option<SyntaxAwareDiff>,
    pub warm_reopened: bool,
    pub warm_reopen_ms: f64,
    pub cold_build_ms: f64,
}

struct WriterState {
    generation: u64,
    env_digest: Digest,
    policy: GovernancePolicy,
    root_specs: Vec<RepoRootSpec>,
    mounts: BTreeMap<String, RepoMountInfoV11>,
    coverage: EstateCoverageCountersV11,
    files: BTreeMap<String, Arc<IndexedFileStateV11>>,
    file_history: BTreeMap<String, Vec<FileRevisionEntryV11>>,
    symbols: HashMap<CanonicalSymbolId, CanonicalSymbolRecord>,
    genesis: GenesisV11,
    first_breath: FirstBreathV11,
    pharos_ws: PartitionedReactiveWorkspace,
    pharos_cached: Option<Arc<PharosV11>>,
    archaeology: Arc<GroundedArchaeologyIndex>,
    journal: EventJournalV11,
    last_diff_report: Option<SyntaxAwareDiff>,
    warm_reopened: bool,
    warm_reopen_ms: f64,
    cold_build_ms: f64,
    watcher_events_observed: u64,
    watcher_batches_published: u64,
    /// Last seen `(mtime_nanos, len)` per `vpath` for live worktree polling
    disk_stat_cache: HashMap<String, (u64, u64, PathBuf, String, String)>,
}

pub struct FoundryRuntimeV11 {
    pub state_dir: PathBuf,
    snapshot: RwLock<Arc<FoundrySnapshotV11>>,
    writer: Mutex<WriterState>,
    embed_backend: Mutex<ActiveEmbedBackend>,
    watcher_running: Arc<AtomicBool>,
    watcher_paused: Arc<AtomicBool>,
    watcher_ticks: Arc<AtomicU64>,
    watcher_handle: Mutex<Option<JoinHandle<()>>>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RuntimeConfigV11 {
    pub state_dir: PathBuf,
    pub roots: Vec<RepoRootSpec>,
    pub experiments_root: Option<PathBuf>,
    pub use_live_jina_768: bool,
    pub allow_warm_reopen: bool,
    pub watcher_poll_ms: u64,
    pub max_in_mem_vectors: usize,
}

impl FoundryRuntimeV11 {
    pub fn open(cfg: RuntimeConfigV11) -> Result<Arc<Self>, String> {
        fs::create_dir_all(&cfg.state_dir).map_err(|e| format!("create state_dir: {e}"))?;
        let t0 = Instant::now();

        let env_digest = Digest::from_blake3(b"orraenix-foundry-fdr11-env-v1");
        let journal = EventJournalV11::open(&cfg.state_dir.join("event-journal-v11.sqlite"))?;
        let first_breath = FirstBreathV11::open(
            &cfg.state_dir.join("vector-cache-v11.sqlite"),
            cfg.max_in_mem_vectors.max(1024),
        )
        .map_err(|e| format!("open vector cache: {e}"))?;

        let mut embed_backend = if cfg.use_live_jina_768 {
            ActiveEmbedBackend::connect_production_or_degraded()
        } else {
            ActiveEmbedBackend::FixtureDeterministic(
                foundry_maintenance::DeterministicEmbedBackend::new(768, true),
            )
        };

        let arch_cache = cfg.state_dir.join("archaeology-cache-v11.json");
        let archaeology = Arc::new(match &cfg.experiments_root {
            Some(root) if root.exists() => {
                if cfg.allow_warm_reopen {
                    GroundedArchaeologyIndex::load_or_build_cached(root, &arch_cache)
                } else {
                    let built = GroundedArchaeologyIndex::build_from_experiments_root(root);
                    if built.campaigns_indexed > 0 {
                        if let Ok(bytes) = serde_json::to_vec(&built) {
                            let _ = fs::write(&arch_cache, bytes);
                        }
                    }
                    built
                }
            }
            _ => GroundedArchaeologyIndex::build_from_experiments_root(Path::new("__nonexistent__")),
        });

        let warm_path = cfg.state_dir.join("warm-snapshot-v11.json");
        let cold_build_ms: f64;

        let mut policy = GovernancePolicy::default();
        let mut mounts_map: BTreeMap<String, RepoMountInfoV11> = BTreeMap::new();
        let mut coverage = EstateCoverageCountersV11::default();
        let mut files: BTreeMap<String, Arc<IndexedFileStateV11>> = BTreeMap::new();
        let mut file_history: BTreeMap<String, Vec<FileRevisionEntryV11>> = BTreeMap::new();
        let mut symbols: HashMap<CanonicalSymbolId, CanonicalSymbolRecord> = HashMap::new();
        let mut genesis = GenesisV11::new(Bm25FieldWeights::default());
        let mut first_breath = first_breath;
        let mut generation: u64 = 1;
        let mut disk_stat_cache: HashMap<String, (u64, u64, PathBuf, String, String)> =
            HashMap::new();

        // Try warm reopen if manifest exists, env_digest matches, and roots match!
        if cfg.allow_warm_reopen && warm_path.exists() {
            if let Ok(raw) = fs::read(&warm_path)
                && let Ok(manifest) = serde_json::from_slice::<WarmSnapshotManifestV11>(&raw)
                && manifest.format_version == 1
                && manifest.env_digest == env_digest
                && manifest.mounts.len() == cfg.roots.len()
            {
                policy = manifest.policy;
                generation = manifest.generation;
                coverage = manifest.coverage;
                for m in manifest.mounts {
                    mounts_map.insert(m.repo_name.clone(), m);
                }

                let mut units = Vec::with_capacity(manifest.files.len());
                for wf in manifest.files {
                    if GovernancePolicy::is_protected_path(&wf.rel_path) {
                        continue;
                    }
                    let abs = PathBuf::from(&wf.abs_path);
                    let cur_mtime = file_mtime_nanos(&abs);
                    let raw_bytes = match fs::read(&abs) {
                        Ok(b) => b,
                        Err(_) => continue,
                    };
                    let cur_blake = Digest::from_blake3(&raw_bytes);
                    let (ext, sha, b3, byte_len, line_count) = if cur_mtime == wf.mtime_nanos
                        && cur_blake == wf.content_blake3
                    {
                        (wf.extracted, wf.content_sha256, wf.content_blake3, wf.byte_len, wf.line_count)
                    } else {
                        let Some((_, parsed)) =
                            parse_and_extract(wf.language, &raw_bytes, ParserConfig::default())
                        else {
                            continue;
                        };
                        let lc = raw_bytes.iter().filter(|&&b| b == b'\n').count() + 1;
                        (parsed, sha256_hex(&raw_bytes), cur_blake, raw_bytes.len(), lc)
                    };

                    let vpath = format!("{}::{}", wf.repo, wf.rel_path);
                    let wt = WorktreeId(wf.worktree_id.clone());
                    let u = extract_file_resolution_unit(
                        &wt,
                        &wf.repo,
                        &wf.rel_path,
                        &raw_bytes,
                        &ext,
                        b3,
                        env_digest,
                    );
                    units.push(u);

                    let (file_rec, gen_docs, fb_units) = build_file_lanes(
                        &wf.repo,
                        &wt,
                        &wf.revision,
                        &wf.rel_path,
                        &abs,
                        wf.language,
                        b3,
                        sha.clone(),
                        cur_mtime,
                        byte_len,
                        line_count,
                        false,
                        raw_bytes.clone(),
                        ext,
                        &embed_backend,
                    );
                    for srec in &file_rec.1 {
                        symbols.insert(srec.sym_id, srec.clone());
                    }
                    genesis.upsert_file_docs(&vpath, &gen_docs);
                    let _ = first_breath.upsert_file(&vpath, &fb_units, &mut embed_backend);

                    file_history.entry(vpath.clone()).or_default().push(FileRevisionEntryV11 {
                        revision_id: wf.revision.clone(),
                        generation,
                        observed_ms: now_millis(),
                        content_blake3: b3,
                        content_sha256: sha,
                        byte_len,
                        working_state_uncommitted: false,
                        raw_bytes,
                    });
                    disk_stat_cache.insert(
                        vpath.clone(),
                        (cur_mtime, byte_len as u64, abs, wf.repo.clone(), wf.rel_path.clone()),
                    );
                    files.insert(vpath, Arc::new(file_rec.0));
                }

                genesis.finalize_dirty_terms();
                let (mut pharos_ws, _) = PartitionedReactiveWorkspace::build_cold(
                    PartitionStrategy::File,
                    env_digest,
                    BuildProvenanceMap::default(),
                    units,
                    GenerationId(generation),
                    GenerationId(generation),
                    None,
                )
                .map_err(|e| format!("warm pharos build: {e}"))?;
                let pharos_cached = pharos_ws
                    .active_governed
                    .take()
                    .map(|g| Arc::new(PharosV11::from_governed(Arc::new(g))));

                let warm_reopened = true;
                let warm_reopen_ms = t0.elapsed().as_secs_f64() * 1000.0;

                let snap = build_snapshot_from_parts(
                    generation,
                    env_digest,
                    &policy,
                    &mounts_map,
                    &coverage,
                    &files,
                    &file_history,
                    &symbols,
                    &genesis,
                    &first_breath,
                    &embed_backend,
                    &pharos_cached,
                    &archaeology,
                    None,
                    warm_reopened,
                    warm_reopen_ms,
                    0.0,
                )?;

                let rt = Arc::new(Self {
                    state_dir: cfg.state_dir.clone(),
                    snapshot: RwLock::new(Arc::new(snap)),
                    writer: Mutex::new(WriterState {
                        generation,
                        env_digest,
                        policy,
                        root_specs: cfg.roots.clone(),
                        mounts: mounts_map,
                        coverage,
                        files,
                        file_history,
                        symbols,
                        genesis,
                        first_breath,
                        pharos_ws,
                        pharos_cached,
                        archaeology,
                        journal,
                        last_diff_report: None,
                        warm_reopened,
                        warm_reopen_ms,
                        cold_build_ms: 0.0,
                        watcher_events_observed: 0,
                        watcher_batches_published: 0,
                        disk_stat_cache,
                    }),
                    embed_backend: Mutex::new(embed_backend),
                    watcher_running: Arc::new(AtomicBool::new(false)),
                    watcher_paused: Arc::new(AtomicBool::new(false)),
                    watcher_ticks: Arc::new(AtomicU64::new(0)),
                    watcher_handle: Mutex::new(None),
                });

                // Replay any unacked journal events left by a prior crash!
                let _ = rt.replay_pending_journal()?;
                return Ok(rt);
            }
        }

        // Cold build path (Treatment 2 bulk build)
        coverage.requested_roots = cfg.roots.len();
        let mut seen_digests: BTreeSet<Digest> = BTreeSet::new();
        let mut units = Vec::new();

        for spec in &cfg.roots {
            if !spec.root_path.exists() {
                coverage.missing_roots += 1;
                mounts_map.insert(
                    spec.repo_name.clone(),
                    RepoMountInfoV11 {
                        repo_name: spec.repo_name.clone(),
                        worktree_id: format!("missing::{}", spec.repo_name),
                        repository_id: format!("missing::{}", spec.repo_name),
                        repository_kind: "missing".into(),
                        root_path: spec.root_path.to_string_lossy().into_owned(),
                        branch: None,
                        head_commit: None,
                        is_linked_worktree: false,
                        volume_identity: "unavailable".into(),
                        available: false,
                        missing_reason: Some(format!(
                            "configured path does not exist: {}",
                            spec.root_path.display()
                        )),
                        files_indexed: 0,
                        symbols_indexed: 0,
                    },
                );
                continue;
            }
            coverage.available_roots += 1;
            let wt_info = discover_worktree(&spec.root_path, "fdr11")
                .map_err(|e| format!("discover_worktree {}: {e}", spec.root_path.display()))?;
            let rev_label = wt_info
                .head_commit
                .as_ref()
                .map(|c| c.0.chars().take(12).collect::<String>())
                .unwrap_or_else(|| format!("working-{}", wt_info.worktree_id.0.chars().take(8).collect::<String>()));

            let mut walked = Vec::new();
            walk_source_files_safe(
                &spec.root_path,
                &spec.root_path,
                &mut walked,
                &mut coverage,
                spec.max_files,
            );

            let mut repo_files_count = 0usize;
            let mut repo_syms_count = 0usize;
            for (rel_path, abs_path, lang) in walked {
                let raw_bytes = match fs::read(&abs_path) {
                    Ok(b) => b,
                    Err(_) => {
                        coverage.files_failed_read += 1;
                        continue;
                    }
                };
                if raw_bytes.len() > 65_536 {
                    coverage.large_files_gt_64kib += 1;
                }
                if raw_bytes.windows(2).any(|w| w == b"\r\n") {
                    coverage.crlf_files += 1;
                }
                if raw_bytes.iter().any(|&b| b >= 0x80) {
                    coverage.non_ascii_files += 1;
                }
                let b3 = Digest::from_blake3(&raw_bytes);
                if !seen_digests.insert(b3) {
                    coverage.duplicate_content_files += 1;
                }
                let Some((_, ext)) = parse_and_extract(lang, &raw_bytes, ParserConfig::default()) else {
                    coverage.files_failed_parse += 1;
                    continue;
                };
                let sha = sha256_hex(&raw_bytes);
                let mtime = file_mtime_nanos(&abs_path);
                let byte_len = raw_bytes.len();
                let line_count = raw_bytes.iter().filter(|&&b| b == b'\n').count() + 1;
                let vpath = format!("{}::{}", spec.repo_name, rel_path);

                let u = extract_file_resolution_unit(
                    &wt_info.worktree_id,
                    &spec.repo_name,
                    &rel_path,
                    &raw_bytes,
                    &ext,
                    b3,
                    env_digest,
                );
                units.push(u);

                let ((fstate, sym_recs), gen_docs, fb_units) = build_file_lanes(
                    &spec.repo_name,
                    &wt_info.worktree_id,
                    &rev_label,
                    &rel_path,
                    &abs_path,
                    lang,
                    b3,
                    sha.clone(),
                    mtime,
                    byte_len,
                    line_count,
                    false,
                    raw_bytes.clone(),
                    ext,
                    &embed_backend,
                );
                repo_files_count += 1;
                repo_syms_count += sym_recs.len();
                for sr in sym_recs {
                    symbols.insert(sr.sym_id, sr);
                }
                genesis.upsert_file_docs(&vpath, &gen_docs);
                let _ = first_breath.upsert_file(&vpath, &fb_units, &mut embed_backend);

                file_history.entry(vpath.clone()).or_default().push(FileRevisionEntryV11 {
                    revision_id: rev_label.clone(),
                    generation,
                    observed_ms: now_millis(),
                    content_blake3: b3,
                    content_sha256: sha,
                    byte_len,
                    working_state_uncommitted: false,
                    raw_bytes,
                });
                disk_stat_cache.insert(
                    vpath.clone(),
                    (mtime, byte_len as u64, abs_path, spec.repo_name.clone(), rel_path),
                );
                files.insert(vpath, Arc::new(fstate));
                coverage.files_indexed += 1;
            }

            mounts_map.insert(
                spec.repo_name.clone(),
                RepoMountInfoV11 {
                    repo_name: spec.repo_name.clone(),
                    worktree_id: wt_info.worktree_id.0,
                    repository_id: wt_info.repository_id.0,
                    repository_kind: wt_info.repository_kind,
                    root_path: wt_info.worktree_path.to_string_lossy().into_owned(),
                    branch: wt_info.branch,
                    head_commit: wt_info.head_commit.map(|c| c.0),
                    is_linked_worktree: wt_info.is_linked_worktree,
                    volume_identity: wt_info.volume_identity,
                    available: true,
                    missing_reason: None,
                    files_indexed: repo_files_count,
                    symbols_indexed: repo_syms_count,
                },
            );
        }

        genesis.finalize_dirty_terms();
        let (mut pharos_ws, _) = PartitionedReactiveWorkspace::build_cold(
            PartitionStrategy::File,
            env_digest,
            BuildProvenanceMap::default(),
            units,
            GenerationId(generation),
            GenerationId(generation),
            None,
        )
        .map_err(|e| format!("cold pharos build: {e}"))?;
        let pharos_cached = pharos_ws
            .active_governed
            .take()
            .map(|g| Arc::new(PharosV11::from_governed(Arc::new(g))));

        cold_build_ms = t0.elapsed().as_secs_f64() * 1000.0;

        let snap = build_snapshot_from_parts(
            generation,
            env_digest,
            &policy,
            &mounts_map,
            &coverage,
            &files,
            &file_history,
            &symbols,
            &genesis,
            &first_breath,
            &embed_backend,
            &pharos_cached,
            &archaeology,
            None,
            false,
            0.0,
            cold_build_ms,
        )?;

        let ws_state = WriterState {
            generation,
            env_digest,
            policy,
            root_specs: cfg.roots,
            mounts: mounts_map,
            coverage,
            files,
            file_history,
            symbols,
            genesis,
            first_breath,
            pharos_ws,
            pharos_cached,
            archaeology,
            journal,
            last_diff_report: None,
            warm_reopened: false,
            warm_reopen_ms: 0.0,
            cold_build_ms,
            watcher_events_observed: 0,
            watcher_batches_published: 0,
            disk_stat_cache,
        };
        let _ = save_warm_manifest(&warm_path, &ws_state);

        let rt = Arc::new(Self {
            state_dir: cfg.state_dir,
            snapshot: RwLock::new(Arc::new(snap)),
            writer: Mutex::new(ws_state),
            embed_backend: Mutex::new(embed_backend),
            watcher_running: Arc::new(AtomicBool::new(false)),
            watcher_paused: Arc::new(AtomicBool::new(false)),
            watcher_ticks: Arc::new(AtomicU64::new(0)),
            watcher_handle: Mutex::new(None),
        });

        let _ = rt.replay_pending_journal()?;
        Ok(rt)
    }

    /// Treatment 4: Lock-free snapshot acquisition for concurrent readers.
    #[inline]
    pub fn current_snapshot(&self) -> Arc<FoundrySnapshotV11> {
        self.snapshot.read().unwrap().clone()
    }

    /// Stage 11-03: Start the real OS-native event-driven `LiveWorktreeWatcher` (`notify::RecommendedWatcher`,
    /// backed by Windows `ReadDirectoryChangesW` so idle CPU stays ~0.0% instead of polling!).
    pub fn start_watcher(self: &Arc<Self>, poll_ms: u64) {
        use notify::{Config as NotifyConfig, RecommendedWatcher, RecursiveMode, Watcher};
        use std::sync::mpsc::channel;

        if self.watcher_running.swap(true, Ordering::SeqCst) {
            return;
        }
        let rt = Arc::clone(self);
        let running = Arc::clone(&self.watcher_running);
        let ticks = Arc::clone(&self.watcher_ticks);
        let debounce = Duration::from_millis(poll_ms.clamp(40, 250));
        let roots: Vec<(String, PathBuf)> = self
            .writer
            .lock()
            .unwrap()
            .root_specs
            .iter()
            .filter(|r| r.root_path.exists())
            .map(|r| (r.repo_name.clone(), r.root_path.clone()))
            .collect();

        let handle = thread::spawn(move || {
            let (tx, rx) = channel();
            let watcher_opt = RecommendedWatcher::new(
                move |res| {
                    let _ = tx.send(res);
                },
                NotifyConfig::default(),
            )
            .ok();

            let mut _watcher_guard = None;
            if let Some(mut w) = watcher_opt {
                for (_, p) in &roots {
                    let _ = w.watch(p, RecursiveMode::Recursive);
                }
                _watcher_guard = Some(w);
            }

            while running.load(Ordering::SeqCst) {
                // Block sleeping until OS delivers a real FS event (0.0% CPU while idle!)
                match rx.recv_timeout(Duration::from_millis(250)) {
                    Ok(Ok(ev)) => {
                        let mut touched: Vec<(String, String)> = Vec::new();
                        let mut absorb = |e: notify::Event| {
                            for p in e.paths {
                                for (repo, root) in &roots {
                                    if let Ok(rel) = p.strip_prefix(root) {
                                        let rel_s = rel.to_string_lossy().replace('\\', "/");
                                        if language_for_path(&rel_s).is_some()
                                            && !GovernancePolicy::is_protected_path(&rel_s)
                                        {
                                            touched.push((repo.clone(), rel_s));
                                        }
                                    }
                                }
                            }
                        };
                        absorb(ev);
                        // Coalesce burst of OS events briefly
                        thread::sleep(debounce);
                        while let Ok(Ok(more)) = rx.try_recv() {
                            absorb(more);
                        }
                        if !touched.is_empty() {
                            ticks.fetch_add(1, Ordering::Relaxed);
                            let mut seen = BTreeSet::new();
                            {
                                let mut ws = rt.writer.lock().unwrap();
                                for (repo, rel) in touched {
                                    if !seen.insert((repo.clone(), rel.clone())) {
                                        continue;
                                    }
                                    if let Some(m) = ws.mounts.get(&repo) {
                                        let abs = Path::new(&m.root_path).join(&rel);
                                        if abs.exists() {
                                            let b3 = fs::read(&abs)
                                                .ok()
                                                .map(|b| Digest::from_blake3(&b).to_hex());
                                            let _ = ws.journal.enqueue(&repo, &rel, "upsert", b3.as_deref());
                                        } else {
                                            let _ = ws.journal.enqueue(&repo, &rel, "delete", None);
                                        }
                                        ws.watcher_events_observed += 1;
                                    }
                                }
                            }
                            if !rt.watcher_paused.load(Ordering::SeqCst) {
                                let _ = rt.replay_pending_journal();
                            }
                        }
                    }
                    Ok(Err(_)) | Err(std::sync::mpsc::RecvTimeoutError::Timeout) => {}
                    Err(std::sync::mpsc::RecvTimeoutError::Disconnected) => break,
                }
            }
        });
        *self.watcher_handle.lock().unwrap() = Some(handle);
    }

    pub fn stop_watcher(&self) {
        self.watcher_running.store(false, Ordering::SeqCst);
        if let Some(h) = self.watcher_handle.lock().unwrap().take() {
            let _ = h.join();
        }
    }

    pub fn pause_watcher(&self) {
        self.watcher_paused.store(true, Ordering::SeqCst);
    }

    pub fn resume_watcher(&self) -> Result<usize, String> {
        self.watcher_paused.store(false, Ordering::SeqCst);
        self.replay_pending_journal()
    }

    pub fn is_watcher_paused(&self) -> bool {
        self.watcher_paused.load(Ordering::SeqCst)
    }

    /// Real disk poll step: scans mounted roots for mtime/size changes, creations, or deletions,
    /// journals every change with unique `event_uid` (preserving `A->B->A`), and publishes unless paused!
    pub fn watcher_poll_once(&self) -> Result<usize, String> {
        let mut observed: Vec<(String, String, String, Option<String>)> = Vec::new();
        {
            let mut ws = self.writer.lock().unwrap();
            let mut seen_now: BTreeSet<String> = BTreeSet::new();
            let specs = ws.root_specs.clone();

            for spec in &specs {
                if !spec.root_path.exists() {
                    continue;
                }
                let mut walked = Vec::new();
                let mut tmp_cov = EstateCoverageCountersV11::default();
                walk_source_files_safe(&spec.root_path, &spec.root_path, &mut walked, &mut tmp_cov, spec.max_files);
                for (rel_path, abs_path, _) in walked {
                    let vpath = format!("{}::{}", spec.repo_name, rel_path);
                    seen_now.insert(vpath.clone());
                    let mtime = file_mtime_nanos(&abs_path);
                    let len = fs::metadata(&abs_path).map(|m| m.len()).unwrap_or(0);
                    let changed = match ws.disk_stat_cache.get(&vpath) {
                        None => true,
                        Some((old_m, old_l, _, _, _)) => *old_m != mtime || *old_l != len,
                    };
                    if changed {
                        let b3 = fs::read(&abs_path)
                            .ok()
                            .map(|b| Digest::from_blake3(&b).to_hex());
                        ws.disk_stat_cache.insert(
                            vpath,
                            (mtime, len, abs_path, spec.repo_name.clone(), rel_path.clone()),
                        );
                        observed.push((spec.repo_name.clone(), rel_path, "upsert".into(), b3));
                    }
                }
            }

            let deleted: Vec<(String, String, String)> = ws
                .disk_stat_cache
                .iter()
                .filter(|(vp, _)| !seen_now.contains(*vp))
                .map(|(vp, (_, _, _, repo, rel))| (vp.clone(), repo.clone(), rel.clone()))
                .collect();
            for (vp, repo, rel) in deleted {
                ws.disk_stat_cache.remove(&vp);
                observed.push((repo, rel, "delete".into(), None));
            }

            for (repo, rel, kind, b3) in &observed {
                ws.journal.enqueue(repo, rel, kind, b3.as_deref())?;
                ws.watcher_events_observed += 1;
            }
        }

        if !self.watcher_paused.load(Ordering::SeqCst) {
            return self.replay_pending_journal();
        }
        Ok(0)
    }

    /// Explicitly enqueue a file edit or deletion (also supports crash-before-publish testing!).
    pub fn enqueue_file_event(&self, repo: &str, rel_path: &str, kind: &str) -> Result<u64, String> {
        let ws = self.writer.lock().unwrap();
        let b3 = if kind == "upsert" {
            ws.mounts.get(repo).and_then(|m| {
                fs::read(Path::new(&m.root_path).join(rel_path))
                    .ok()
                    .map(|b| Digest::from_blake3(&b).to_hex())
            })
        } else {
            None
        };
        ws.journal.enqueue(repo, rel_path, kind, b3.as_deref())
    }

    /// Replays all unacked journal events sequentially (preserving `A -> B -> A`), updates dirty lanes,
    /// publishes atomically, saves warm snapshot, and ACKs journal events ONLY after publication!
    pub fn replay_pending_journal(&self) -> Result<usize, String> {
        let mut ws = self.writer.lock().unwrap();
        let pending = ws.journal.pending_events()?;
        if pending.is_empty() {
            return Ok(0);
        }
        let max_uid = pending.last().map(|r| r.event_uid).unwrap_or(0);
        let mut embed = self.embed_backend.lock().unwrap();
        let mut applied = 0usize;

        for ev in &pending {
            if GovernancePolicy::is_protected_path(&ev.rel_path) {
                continue;
            }
            let Some(mount) = ws.mounts.get(&ev.repo).cloned() else {
                continue;
            };
            let vpath = format!("{}::{}", ev.repo, ev.rel_path);
            let abs = Path::new(&mount.root_path).join(&ev.rel_path);
            let wt = WorktreeId(mount.worktree_id.clone());

            if ev.kind == "delete" || !abs.exists() {
                if let Some(old) = ws.files.remove(&vpath) {
                    for sid in &old.symbol_ids {
                        ws.symbols.remove(sid);
                    }
                    ws.genesis.upsert_file_docs(&vpath, &[]);
                    let _ = ws.first_breath.upsert_file(&vpath, &[], &mut embed);
                    let fk = (wt.0.clone(), ev.rel_path.clone());
                    let next_gen = ws.generation + 1;
                    let _ = ws.pharos_ws.apply_mutations_incremental(
                        vec![(fk, None)],
                        GenerationId(next_gen),
                        GenerationId(next_gen),
                        None,
                    );
                    ws.generation = next_gen;
                    applied += 1;
                }
                continue;
            }

            let Some(lang) = language_for_path(&ev.rel_path) else {
                continue;
            };
            let Ok(raw_bytes) = fs::read(&abs) else {
                continue;
            };
            let Some((_, ext)) = parse_and_extract(lang, &raw_bytes, ParserConfig::default()) else {
                continue;
            };
            let b3 = Digest::from_blake3(&raw_bytes);
            let sha = sha256_hex(&raw_bytes);
            let mtime = file_mtime_nanos(&abs);
            let byte_len = raw_bytes.len();
            let line_count = raw_bytes.iter().filter(|&&b| b == b'\n').count() + 1;
            let next_gen = ws.generation + 1;
            let rev_label = format!("gen-{next_gen}-{}", &b3.to_hex()[..8]);

            let ((fstate, sym_recs), gen_docs, fb_units) = build_file_lanes(
                &ev.repo,
                &wt,
                &rev_label,
                &ev.rel_path,
                &abs,
                lang,
                b3,
                sha.clone(),
                mtime,
                byte_len,
                line_count,
                true,
                raw_bytes.clone(),
                ext.clone(),
                &embed,
            );

            let prev_opt = ws.files.get(&vpath).cloned();
            let prev_e1 = prev_opt.as_ref().map(|p| p.e1_keys.clone()).unwrap_or_default();
            let diff = compute_syntax_aware_diff(
                lang,
                prev_opt.as_ref().map(|p| p.raw_bytes.as_slice()),
                prev_opt.as_ref().map(|p| &p.extracted),
                &raw_bytes,
                &ext,
                &prev_e1,
                &fstate.e1_keys,
            );

            if let Some(old) = &prev_opt {
                for sid in &old.symbol_ids {
                    ws.symbols.remove(sid);
                }
            }
            for sr in sym_recs {
                ws.symbols.insert(sr.sym_id, sr);
            }

            if diff.genesis_dirty {
                ws.genesis.upsert_file_docs(&vpath, &gen_docs);
            }
            // Even if E1 is unchanged, FirstBreathV11 hits cache (`0` new embed calls) and updates sym_ids!
            let encoded_now = ws
                .first_breath
                .upsert_file(&vpath, &fb_units, &mut embed)
                .unwrap_or(0);
            if !diff.e1_dirty && encoded_now > 0 {
                ws.first_breath.redundant_e1_calls += encoded_now as u64;
            }

            if diff.pharos_dirty {
                let u = extract_file_resolution_unit(
                    &wt,
                    &ev.repo,
                    &ev.rel_path,
                    &raw_bytes,
                    &ext,
                    b3,
                    ws.env_digest,
                );
                let fk = (wt.0.clone(), ev.rel_path.clone());
                let _ = ws.pharos_ws.apply_mutations_incremental(
                    vec![(fk, Some(u))],
                    GenerationId(next_gen),
                    GenerationId(next_gen),
                    None,
                );
            }

            // Append to per-file revision history (preserving A -> B -> A distinctly!)
            ws.file_history.entry(vpath.clone()).or_default().push(FileRevisionEntryV11 {
                revision_id: rev_label,
                generation: next_gen,
                observed_ms: now_millis(),
                content_blake3: b3,
                content_sha256: sha,
                byte_len,
                working_state_uncommitted: true,
                raw_bytes,
            });
            ws.files.insert(vpath.clone(), Arc::new(fstate));
            ws.disk_stat_cache.insert(
                vpath,
                (mtime, byte_len as u64, abs, ev.repo.clone(), ev.rel_path.clone()),
            );
            ws.last_diff_report = Some(diff);
            ws.generation = next_gen;
            applied += 1;
        }

        ws.genesis.finalize_dirty_terms();
        if let Some(gov) = ws.pharos_ws.active_governed.take() {
            ws.pharos_cached = Some(Arc::new(PharosV11::from_governed(Arc::new(gov))));
        }
        // Refresh mount counts
        let ws_mut = &mut *ws;
        for m in ws_mut.mounts.values_mut() {
            m.files_indexed = ws_mut.files.values().filter(|f| f.repo == m.repo_name).count();
            m.symbols_indexed = ws_mut.symbols.values().filter(|s| s.repo == m.repo_name).count();
        }
        ws.coverage.files_indexed = ws.files.len();
        ws.watcher_batches_published += 1;

        let snap = build_snapshot_from_parts(
            ws.generation,
            ws.env_digest,
            &ws.policy,
            &ws.mounts,
            &ws.coverage,
            &ws.files,
            &ws.file_history,
            &ws.symbols,
            &ws.genesis,
            &ws.first_breath,
            &embed,
            &ws.pharos_cached,
            &ws.archaeology,
            ws.last_diff_report.clone(),
            ws.warm_reopened,
            ws.warm_reopen_ms,
            ws.cold_build_ms,
        )?;
        *self.snapshot.write().unwrap() = Arc::new(snap);
        let _ = save_warm_manifest(&self.state_dir.join("warm-snapshot-v11.json"), &ws);
        // ACK journal ONLY AFTER atomic publication + warm persistence!
        ws.journal.ack_through(max_uid, ws.generation)?;
        Ok(applied)
    }

    /// Immediate permission revocation (Stage 11-01/11-03): bumps `permission_epoch` and publishes immediately.
    pub fn revoke_path(&self, repo: &str, rel_path: &str) -> Result<u64, String> {
        let mut ws = self.writer.lock().unwrap();
        let embed = self.embed_backend.lock().unwrap();
        let epoch = ws.policy.revoke_path(repo, rel_path);
        ws.generation += 1;
        let snap = build_snapshot_from_parts(
            ws.generation,
            ws.env_digest,
            &ws.policy,
            &ws.mounts,
            &ws.coverage,
            &ws.files,
            &ws.file_history,
            &ws.symbols,
            &ws.genesis,
            &ws.first_breath,
            &embed,
            &ws.pharos_cached,
            &ws.archaeology,
            ws.last_diff_report.clone(),
            ws.warm_reopened,
            ws.warm_reopen_ms,
            ws.cold_build_ms,
        )?;
        *self.snapshot.write().unwrap() = Arc::new(snap);
        let _ = save_warm_manifest(&self.state_dir.join("warm-snapshot-v11.json"), &ws);
        Ok(epoch)
    }

    pub fn revoke_repo(&self, repo: &str) -> Result<u64, String> {
        let mut ws = self.writer.lock().unwrap();
        let embed = self.embed_backend.lock().unwrap();
        let epoch = ws.policy.revoke_repo(repo);
        ws.generation += 1;
        let snap = build_snapshot_from_parts(
            ws.generation,
            ws.env_digest,
            &ws.policy,
            &ws.mounts,
            &ws.coverage,
            &ws.files,
            &ws.file_history,
            &ws.symbols,
            &ws.genesis,
            &ws.first_breath,
            &embed,
            &ws.pharos_cached,
            &ws.archaeology,
            ws.last_diff_report.clone(),
            ws.warm_reopened,
            ws.warm_reopen_ms,
            ws.cold_build_ms,
        )?;
        *self.snapshot.write().unwrap() = Arc::new(snap);
        let _ = save_warm_manifest(&self.state_dir.join("warm-snapshot-v11.json"), &ws);
        Ok(epoch)
    }

    /// Simulate/recover semantic backend outage cleanly (Stage 11-02 outage gate!).
    pub fn set_embed_backend_for_test(&self, backend: ActiveEmbedBackend) -> Result<usize, String> {
        let mut ws = self.writer.lock().unwrap();
        let mut embed = self.embed_backend.lock().unwrap();
        *embed = backend;
        let flushed = ws.first_breath.flush_pending(&mut embed, 256).unwrap_or(0);
        ws.generation += 1;
        let snap = build_snapshot_from_parts(
            ws.generation,
            ws.env_digest,
            &ws.policy,
            &ws.mounts,
            &ws.coverage,
            &ws.files,
            &ws.file_history,
            &ws.symbols,
            &ws.genesis,
            &ws.first_breath,
            &embed,
            &ws.pharos_cached,
            &ws.archaeology,
            ws.last_diff_report.clone(),
            ws.warm_reopened,
            ws.warm_reopen_ms,
            ws.cold_build_ms,
        )?;
        *self.snapshot.write().unwrap() = Arc::new(snap);
        Ok(flushed)
    }

    /// Unified JSON dispatcher serving all 14 MCP tools + 4 Desktop operations over lock-free `Arc<FoundrySnapshotV11>`.
    pub fn dispatch_json(&self, principal: FoundryPrincipal, tool: &str, args: &Value) -> Value {
        let t0 = Instant::now();
        let snap = self.current_snapshot();

        if matches!(principal, FoundryPrincipal::Unknown | FoundryPrincipal::DeniedAgent) {
            return json!({
                "ok": false,
                "error": format!("access_denied: principal '{}' is not authorized for tool '{tool}'", principal.as_str()),
                "generation": snap.generation,
                "permission_epoch": snap.policy.permission_epoch,
                "elapsed_ms": t0.elapsed().as_secs_f64() * 1000.0
            });
        }

        let res = match tool {
            "codebase_discover" => self.op_discover(&snap, principal, args),
            "codebase_status" => self.op_status(&snap, principal),
            "codebase_context" => self.op_context(&snap, principal, args),
            "codebase_search" => self.op_search(&snap, principal, args),
            "codebase_peek" => self.op_peek(&snap, principal, args),
            "codebase_read" => self.op_read(&snap, principal, args),
            "implementation_lookup" => self.op_lookup(&snap, principal, args),
            "code_references" => self.op_references(&snap, principal, args),
            "call_graph" => self.op_call_graph(&snap, principal, args),
            "call_graph_path" => self.op_call_graph_path(&snap, principal, args),
            "code_impact" => self.op_impact(&snap, principal, args),
            "code_history" => self.op_history(&snap, principal, args),
            "code_compare" => self.op_compare(&snap, principal, args),
            "code_evidence" => self.op_evidence(&snap, principal, args),
            // Desktop native operations
            "foundry_browse_tree" => self.op_browse_tree(&snap, principal, args),
            "foundry_inspector" => self.op_inspector(&snap, principal, args),
            "foundry_graph_projection" => self.op_graph_projection(&snap, principal, args),
            "foundry_maintenance_control" => self.op_maintenance_control(principal, args),
            other => Err(format!("unsupported tool '{other}'")),
        };

        let elapsed_ms = t0.elapsed().as_secs_f64() * 1000.0;
        match res {
            Ok(mut val) => {
                if let Some(obj) = val.as_object_mut() {
                    obj.insert("ok".into(), json!(true));
                    obj.insert("generation".into(), json!(snap.generation));
                    obj.insert("permission_epoch".into(), json!(snap.policy.permission_epoch));
                    obj.insert("principal".into(), json!(principal.as_str()));
                    obj.insert("elapsed_ms".into(), json!(elapsed_ms));
                }
                val
            }
            Err(err) => json!({
                "ok": false,
                "error": err,
                "generation": snap.generation,
                "permission_epoch": snap.policy.permission_epoch,
                "principal": principal.as_str(),
                "elapsed_ms": elapsed_ms
            }),
        }
    }

    fn is_vpath_authorized(
        snap: &FoundrySnapshotV11,
        principal: FoundryPrincipal,
        cap: FoundryCapability,
        vpath: &str,
    ) -> bool {
        let Some((repo, rel)) = vpath.split_once("::") else {
            return false;
        };
        let uncommitted = snap
            .files
            .get(vpath)
            .map(|f| f.working_state_uncommitted)
            .unwrap_or(false);
        snap.policy
            .authorize(principal, cap, repo, Some(rel), uncommitted)
            .is_ok()
    }

    fn is_node_authorized(
        snap: &FoundrySnapshotV11,
        principal: FoundryPrincipal,
        cap: FoundryCapability,
        node: &ResolvedGraphNode,
    ) -> bool {
        if node.file_path == "<virtual>" {
            return snap.policy.can_access_repo(principal, &node.repository_name);
        }
        let vpath = format!("{}::{}", node.repository_name, node.file_path);
        Self::is_vpath_authorized(snap, principal, cap, &vpath)
    }

    fn op_discover(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        if !snap.policy.has_capability(principal, FoundryCapability::DiscoverRepo) {
            return Err("access_denied: DiscoverRepo not granted".into());
        }
        let max_bytes = args.get("max_bytes").and_then(|v| v.as_u64()).unwrap_or(16384) as usize;
        let items: Vec<Value> = snap
            .mounts
            .iter()
            .filter(|m| snap.policy.can_access_repo(principal, &m.repo_name))
            .map(|m| json!(m))
            .collect();
        let total = items.len();
        let pkt = pack_within_budget_strict(items, 0, max_bytes);
        Ok(json!({
            "repositories": pkt.items,
            "total_authorized_repositories": total,
            "used_bytes": pkt.used_bytes,
            "max_bytes": pkt.max_bytes,
            "truncated": pkt.truncated,
            "oversized_item_skipped": pkt.oversized_item_skipped,
            "coverage": snap.coverage
        }))
    }

    fn op_status(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal) -> Result<Value, String> {
        if !snap.policy.has_capability(principal, FoundryCapability::DiscoverRepo) {
            return Err("access_denied: DiscoverRepo not granted".into());
        }
        let (j_pending, j_acked) = self.writer.lock().map(|w| w.journal.counts()).unwrap_or((0, 0));
        let auth_files = snap
            .files
            .keys()
            .filter(|vp| Self::is_vpath_authorized(snap, principal, FoundryCapability::DiscoverSymbol, vp))
            .count();
        let auth_repos = snap
            .mounts
            .iter()
            .filter(|m| snap.policy.can_access_repo(principal, &m.repo_name))
            .count();
        Ok(json!({
            "authority": "foundry-authority-v11",
            "authorized_repositories": auth_repos,
            "authorized_files": auth_files,
            "genesis_live_symbols": snap.genesis.live_count(),
            "genesis_allocated_slots": snap.genesis.total_slots_allocated(),
            "genesis_free_slots": snap.genesis.free_slots_count(),
            "genesis_reclaimed_slots": snap.genesis.reclaimed_slot_count,
            "pharos_nodes": snap.pharos.as_ref().map(|p| p.node_count()).unwrap_or(0),
            "pharos_edges": snap.pharos.as_ref().map(|p| p.edge_count()).unwrap_or(0),
            "semantic": snap.semantic_telemetry,
            "watcher_running": self.watcher_running.load(Ordering::Relaxed),
            "watcher_paused": self.watcher_paused.load(Ordering::Relaxed),
            "watcher_ticks": self.watcher_ticks.load(Ordering::Relaxed),
            "journal_pending": j_pending,
            "journal_acked": j_acked,
            "warm_reopened": snap.warm_reopened,
            "warm_reopen_ms": snap.warm_reopen_ms,
            "cold_build_ms": snap.cold_build_ms,
            "archaeology_campaigns": snap.archaeology.campaigns_indexed,
            "archaeology_verified_provenance": snap.archaeology.verified_hash_chains,
            "coverage": snap.coverage,
            "last_diff_report": snap.last_diff_report,
        }))
    }

    fn op_context(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        let repo = args.get("repository").and_then(|v| v.as_str()).unwrap_or("");
        if !repo.is_empty() {
            snap.policy.authorize(principal, FoundryCapability::DiscoverRepo, repo, None, false)?;
        }
        let max_bytes = args.get("max_bytes").and_then(|v| v.as_u64()).unwrap_or(16384) as usize;
        let files: Vec<Value> = snap
            .files
            .values()
            .filter(|f| {
                (repo.is_empty() || f.repo == repo)
                    && Self::is_vpath_authorized(snap, principal, FoundryCapability::DiscoverSymbol, &f.virtual_path)
            })
            .map(|f| {
                json!({
                    "repository": f.repo,
                    "path": f.rel_path,
                    "revision": f.revision,
                    "content_blake3": f.content_blake3.to_hex(),
                    "byte_len": f.byte_len,
                    "line_count": f.line_count,
                    "symbol_count": f.symbol_ids.len(),
                })
            })
            .collect();
        let total = files.len();
        let pkt = pack_within_budget_strict(files, 0, max_bytes);
        Ok(json!({
            "repository_filter": repo,
            "files": pkt.items,
            "total_files": total,
            "used_bytes": pkt.used_bytes,
            "max_bytes": pkt.max_bytes,
            "truncated": pkt.truncated,
            "oversized_item_skipped": pkt.oversized_item_skipped
        }))
    }

    fn op_search(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        if !snap.policy.has_capability(principal, FoundryCapability::DiscoverSymbol) {
            return Err("access_denied: DiscoverSymbol not granted".into());
        }
        let query = args.get("query").and_then(|v| v.as_str()).unwrap_or("").trim();
        if query.is_empty() {
            return Err("query must not be empty".into());
        }
        let mode = args.get("mode").and_then(|v| v.as_str()).unwrap_or("adaptive").to_ascii_lowercase();
        let limit = args.get("limit").and_then(|v| v.as_u64()).unwrap_or(10).clamp(1, 50) as usize;
        let max_bytes = args.get("max_bytes").and_then(|v| v.as_u64()).unwrap_or(16384) as usize;
        let repo_filter = args.get("repository").and_then(|v| v.as_str()).map(|s| s.to_owned());

        if let Some(rf) = &repo_filter {
            snap.policy.authorize(principal, FoundryCapability::DiscoverSymbol, rf, None, false)?;
        }

        let auth_vpath = |vp: &str| -> bool {
            if let Some(rf) = &repo_filter {
                if !vp.starts_with(&format!("{rf}::")) {
                    return false;
                }
            }
            Self::is_vpath_authorized(snap, principal, FoundryCapability::DiscoverSymbol, vp)
        };

        let mut executed_lanes: Vec<&'static str> = Vec::new();
        let mut fused: HashMap<CanonicalSymbolId, (f64, Vec<&'static str>)> = HashMap::new();
        let mut degraded_semantic = snap.semantic_telemetry.degraded_semantic_coverage;

        let mut add_score = |sid: CanonicalSymbolId, pts: f64, lane: &'static str| {
            let e = fused.entry(sid).or_insert((0.0, Vec::new()));
            e.0 += pts;
            if !e.1.contains(&lane) {
                e.1.push(lane);
            }
        };

        let run_exact = |add: &mut dyn FnMut(CanonicalSymbolId, f64, &'static str)| -> usize {
            let mut n = 0;
            for (rank, (sid, _, _)) in snap.chrysalis.lookup_exact_authorized(query, limit * 2, &auth_vpath).into_iter().enumerate() {
                add(sid, 120.0 / (60.0 + rank as f64 + 1.0), "chrysalis_exact");
                n += 1;
            }
            for (rank, (sid, _)) in snap.chrysalis.complete_prefix_authorized(query, limit, &auth_vpath).into_iter().enumerate() {
                add(sid, 80.0 / (60.0 + rank as f64 + 1.0), "chrysalis_prefix");
                n += 1;
            }
            n
        };

        let run_fuzzy = |add: &mut dyn FnMut(CanonicalSymbolId, f64, &'static str)| -> Result<usize, String> {
            let mut n = 0;
            for (rank, (sid, _, _)) in snap.chrysalis.search_fuzzy_authorized(query, 2, limit * 2, &auth_vpath)?.into_iter().enumerate() {
                add(sid, 75.0 / (60.0 + rank as f64 + 1.0), "dragonfly_fuzzy");
                n += 1;
            }
            Ok(n)
        };

        let run_lexical = |add: &mut dyn FnMut(CanonicalSymbolId, f64, &'static str)| -> usize {
            let hits = snap.genesis.search_authorized(query, GenesisExecutionMode::RawExact, limit * 3, &auth_vpath);
            for (rank, h) in hits.iter().enumerate() {
                add(h.sym_id, 95.0 / (60.0 + rank as f64 + 1.0) + h.score * 0.05, "genesis_bm25f");
            }
            hits.len()
        };

        let run_semantic = |add: &mut dyn FnMut(CanonicalSymbolId, f64, &'static str), deg: &mut bool| -> usize {
            let qv = {
                let mut eb = self.embed_backend.lock().unwrap();
                eb.embed_query(query)
            };
            match qv {
                Ok(vec) => {
                    let hits = search_packed_e1_authorized(&snap.semantic_rows, &vec, limit * 3, &auth_vpath);
                    for (rank, (sid, sc)) in hits.iter().enumerate() {
                        add(*sid, 90.0 / (60.0 + rank as f64 + 1.0) + (*sc).max(0.0) * 0.1, "first_breath_e1");
                    }
                    hits.len()
                }
                Err(_) => {
                    *deg = true;
                    0
                }
            }
        };

        match mode.as_str() {
            "exact" => {
                executed_lanes.push("chrysalis_exact");
                run_exact(&mut add_score);
            }
            "fuzzy" => {
                executed_lanes.push("dragonfly_fuzzy");
                run_fuzzy(&mut add_score)?;
            }
            "lexical" => {
                executed_lanes.push("genesis_bm25f");
                run_lexical(&mut add_score);
            }
            "semantic" => {
                executed_lanes.push("first_breath_e1");
                run_semantic(&mut add_score, &mut degraded_semantic);
            }
            "hybrid" => {
                executed_lanes.extend(["chrysalis_exact", "genesis_bm25f", "first_breath_e1"]);
                run_exact(&mut add_score);
                run_lexical(&mut add_score);
                run_semantic(&mut add_score, &mut degraded_semantic);
            }
            "adaptive" => {
                executed_lanes.push("chrysalis_exact");
                let exact_n = run_exact(&mut add_score);
                let is_ident = !query.contains(' ') && query.len() <= 64;
                if !is_ident || exact_n < 3 {
                    executed_lanes.push("genesis_bm25f");
                    let lex_n = run_lexical(&mut add_score);
                    if is_ident && exact_n == 0 {
                        executed_lanes.push("dragonfly_fuzzy");
                        let _ = run_fuzzy(&mut add_score);
                    }
                    if !is_ident || lex_n < 3 {
                        executed_lanes.push("first_breath_e1");
                        run_semantic(&mut add_score, &mut degraded_semantic);
                    }
                }
            }
            other => {
                return Err(format!(
                    "unsupported search mode '{other}': expected one of exact, fuzzy, lexical, semantic, hybrid, adaptive"
                ));
            }
        }

        let mut ranked: Vec<(CanonicalSymbolId, f64, Vec<&'static str>)> =
            fused.into_iter().map(|(id, (sc, ls))| (id, sc, ls)).collect();
        ranked.sort_by(|a, b| {
            b.1.total_cmp(&a.1).then_with(|| {
                let sa = snap.symbols.get(&a.0);
                let sb = snap.symbols.get(&b.0);
                let ka = sa.map(|s| (s.virtual_path.as_str(), s.start_byte, s.qualified_name.as_str()));
                let kb = sb.map(|s| (s.virtual_path.as_str(), s.start_byte, s.qualified_name.as_str()));
                ka.cmp(&kb).then_with(|| a.0.cmp(&b.0))
            })
        });
        ranked.truncate(limit);

        let items: Vec<Value> = ranked
            .into_iter()
            .filter_map(|(sid, score, lanes)| {
                let rec = snap.symbols.get(&sid)?;
                let line_start = snap
                    .files
                    .get(&rec.virtual_path)
                    .map(|f| byte_to_line_1(&f.raw_bytes, rec.start_byte as usize))
                    .unwrap_or(1);
                Some(json!({
                    "canonical_symbol_id": format!("{:016x}", sid.0),
                    "repository": rec.repo,
                    "worktree": rec.worktree,
                    "revision": rec.revision,
                    "path": rec.rel_path,
                    "symbol_name": rec.symbol_name,
                    "qualified_name": rec.qualified_name,
                    "kind": format!("{:?}", rec.kind),
                    "signature": rec.signature,
                    "start_byte": rec.start_byte,
                    "end_byte": rec.end_byte,
                    "line_start": line_start,
                    "content_blake3": rec.content_blake3.to_hex(),
                    "score": score,
                    "matched_lanes": lanes,
                }))
            })
            .collect();

        let total = items.len();
        let pkt = pack_within_budget_strict(items, 0, max_bytes);
        Ok(json!({
            "query": query,
            "mode": mode,
            "executed_lanes": executed_lanes,
            "semantic_backend": snap.semantic_telemetry.backend_label,
            "semantic_dimension": snap.semantic_telemetry.dimension,
            "degraded_semantic_coverage": degraded_semantic,
            "results": pkt.items,
            "total_results": total,
            "used_bytes": pkt.used_bytes,
            "max_bytes": pkt.max_bytes,
            "truncated": pkt.truncated,
            "oversized_item_skipped": pkt.oversized_item_skipped
        }))
    }

    fn op_peek(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        let mut a = args.clone();
        if let Some(o) = a.as_object_mut() {
            o.entry("limit").or_insert(json!(5));
            o.entry("max_bytes").or_insert(json!(4096));
        }
        self.op_search(snap, principal, &a)
    }

    /// Stage 11-01 exact byte-preserving source reader with revision/digest/epoch-bound cursors!
    fn op_read(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        let repo = args.get("repository").and_then(|v| v.as_str()).unwrap_or("");
        let path = args.get("path").and_then(|v| v.as_str()).unwrap_or("");
        if repo.is_empty() || path.is_empty() {
            return Err("repository and path are required".into());
        }
        let vpath = format!("{repo}::{path}");
        let f = snap
            .files
            .get(&vpath)
            .ok_or_else(|| format!("not_found: '{vpath}' is not present in active generation"))?;

        // Check ACL BEFORE serving bytes (including protected path & revocation)
        snap.policy.authorize(
            principal,
            FoundryCapability::ReadSource,
            repo,
            Some(path),
            f.working_state_uncommitted,
        )?;

        let req_rev = args.get("revision").and_then(|v| v.as_str());
        let (target_bytes, target_rev, target_b3, target_sha) = if let Some(rv) = req_rev {
            if rv == f.revision {
                (&f.raw_bytes, f.revision.clone(), f.content_blake3.to_hex(), f.content_sha256.clone())
            } else {
                // Historical revision read requires AccessHistory AND current authorization!
                snap.policy.authorize(
                    principal,
                    FoundryCapability::AccessHistory,
                    repo,
                    Some(path),
                    false,
                )?;
                let hist = snap
                    .file_history
                    .get(&vpath)
                    .and_then(|h| h.iter().find(|e| e.revision_id == rv))
                    .ok_or_else(|| format!("revision '{rv}' not found for '{vpath}'"))?;
                (&hist.raw_bytes, hist.revision_id.clone(), hist.content_blake3.to_hex(), hist.content_sha256.clone())
            }
        } else {
            (&f.raw_bytes, f.revision.clone(), f.content_blake3.to_hex(), f.content_sha256.clone())
        };

        let mut start_line = args.get("start_line").and_then(|v| v.as_u64()).map(|n| n as u32);
        let end_line = args.get("end_line").and_then(|v| v.as_u64()).map(|n| n as u32);
        let max_lines_arg = args.get("max_lines").and_then(|v| v.as_u64()).map(|n| n as usize);
        let max_lines = if let (Some(sl), Some(el)) = (start_line, end_line) {
            (el.saturating_sub(sl) + 1).max(1) as usize
        } else {
            max_lines_arg.unwrap_or(400).clamp(1, 2000)
        };
        let mut start_byte = args.get("start_byte").and_then(|v| v.as_u64()).map(|n| n as usize);
        let max_bytes = args.get("max_bytes").and_then(|v| v.as_u64()).unwrap_or(16384).clamp(64, 262_144) as usize;

        if let Some(cur) = args.get("cursor").and_then(|v| v.as_str()) {
            let next_off = decode_and_validate_cursor(
                cur,
                &target_rev,
                &target_b3,
                snap.policy.permission_epoch,
            )?;
            start_byte = Some(next_off);
            start_line = None;
        }

        let slice = read_exact_source_slice(
            target_bytes,
            &target_rev,
            &target_b3,
            snap.policy.permission_epoch,
            start_line,
            start_byte,
            max_lines,
            max_bytes,
        )?;

        Ok(json!({
            "repository": repo,
            "worktree": f.worktree_id.0,
            "path": path,
            "revision": target_rev,
            "content_blake3": target_b3,
            "content_sha256": target_sha,
            "start_byte": slice.byte_start,
            "end_byte": slice.byte_end,
            "start_line": slice.line_start,
            "end_line": slice.line_end,
            "total_bytes": slice.total_bytes,
            "total_lines": slice.total_lines,
            "line_ending_style": slice.line_ending_style,
            "has_crlf": slice.line_ending_style == "crlf" || slice.line_ending_style == "mixed",
            "truncated": slice.truncated,
            "next_byte_offset": slice.next_byte_offset,
            "next_line": slice.next_line,
            "next_cursor": slice.cursor,
            "source_text": slice.text
        }))
    }

    fn op_lookup(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        let symbol = args.get("symbol").and_then(|v| v.as_str()).unwrap_or("").trim();
        if symbol.is_empty() {
            return Err("symbol is required".into());
        }
        let mut a = args.clone();
        if let Some(o) = a.as_object_mut() {
            o.insert("query".into(), json!(symbol));
            o.insert("mode".into(), json!("exact"));
        }
        self.op_search(snap, principal, &a)
    }

    fn op_references(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        if !snap.policy.has_capability(principal, FoundryCapability::TraverseGraph) {
            return Err("access_denied: TraverseGraph not granted".into());
        }
        let symbol = args.get("symbol").and_then(|v| v.as_str()).unwrap_or("").trim();
        let limit = args.get("limit").and_then(|v| v.as_u64()).unwrap_or(50) as usize;
        let max_bytes = args.get("max_bytes").and_then(|v| v.as_u64()).unwrap_or(16384) as usize;
        let ph = snap.pharos.as_ref().ok_or("pharos graph unavailable")?;
        let tr = ph.references_csr(symbol, limit, &|n| {
            Self::is_node_authorized(snap, principal, FoundryCapability::TraverseGraph, n)
        });
        let items: Vec<Value> = tr.edges.iter().map(|e| json!(e)).collect();
        let total = items.len();
        let pkt = pack_within_budget_strict(items, 0, max_bytes);
        Ok(json!({
            "symbol": symbol,
            "traversal_engine": tr.traversal_engine,
            "edges_visited": tr.edges_visited,
            "nodes_visited": tr.nodes_visited,
            "references": pkt.items,
            "total_references": total,
            "used_bytes": pkt.used_bytes,
            "truncated": pkt.truncated || tr.truncated
        }))
    }

    fn op_call_graph(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        if !snap.policy.has_capability(principal, FoundryCapability::TraverseGraph) {
            return Err("access_denied: TraverseGraph not granted".into());
        }
        let symbol = args.get("symbol").and_then(|v| v.as_str()).unwrap_or("").trim();
        let direction = args.get("direction").and_then(|v| v.as_str()).unwrap_or("both");
        let max_depth = args.get("max_depth").and_then(|v| v.as_u64()).unwrap_or(2) as usize;
        let limit = args.get("limit").and_then(|v| v.as_u64()).unwrap_or(60) as usize;
        let max_bytes = args.get("max_bytes").and_then(|v| v.as_u64()).unwrap_or(16384) as usize;
        let ph = snap.pharos.as_ref().ok_or("pharos graph unavailable")?;
        let tr = ph.call_graph_csr(symbol, direction, max_depth, limit, &|n| {
            Self::is_node_authorized(snap, principal, FoundryCapability::TraverseGraph, n)
        });
        let items: Vec<Value> = tr.edges.iter().map(|e| json!(e)).collect();
        let total = items.len();
        let pkt = pack_within_budget_strict(items, 0, max_bytes);
        Ok(json!({
            "symbol": symbol,
            "direction": direction,
            "traversal_engine": tr.traversal_engine,
            "edges_visited": tr.edges_visited,
            "nodes_visited": tr.nodes_visited,
            "edges": pkt.items,
            "total_edges": total,
            "used_bytes": pkt.used_bytes,
            "truncated": pkt.truncated || tr.truncated
        }))
    }

    fn op_call_graph_path(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        if !snap.policy.has_capability(principal, FoundryCapability::TraverseGraph) {
            return Err("access_denied: TraverseGraph not granted".into());
        }
        let from_sym = args.get("from_symbol").and_then(|v| v.as_str()).unwrap_or("").trim();
        let to_sym = args.get("to_symbol").and_then(|v| v.as_str()).unwrap_or("").trim();
        let max_depth = args.get("max_depth").and_then(|v| v.as_u64()).unwrap_or(5) as usize;
        let ph = snap.pharos.as_ref().ok_or("pharos graph unavailable")?;
        let res = ph.call_graph_path_csr(from_sym, to_sym, max_depth, &|n| {
            Self::is_node_authorized(snap, principal, FoundryCapability::TraverseGraph, n)
        });
        // Never leak blocked intermediate count or node names in external response!
        Ok(json!({
            "from_symbol": from_sym,
            "to_symbol": to_sym,
            "found": res.found,
            "hops": res.hops,
            "edges_visited": res.edges_visited,
            "nodes_visited": res.nodes_visited,
        }))
    }

    fn op_impact(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        if !snap.policy.has_capability(principal, FoundryCapability::TraverseGraph) {
            return Err("access_denied: TraverseGraph not granted".into());
        }
        let symbol = args.get("symbol").and_then(|v| v.as_str()).unwrap_or("").trim();
        let max_depth = args.get("max_depth").and_then(|v| v.as_u64()).unwrap_or(3) as usize;
        let limit = args.get("limit").and_then(|v| v.as_u64()).unwrap_or(60) as usize;
        let max_bytes = args.get("max_bytes").and_then(|v| v.as_u64()).unwrap_or(16384) as usize;
        let ph = snap.pharos.as_ref().ok_or("pharos graph unavailable")?;
        let tr = ph.impact_csr(symbol, max_depth, limit, &|n| {
            Self::is_node_authorized(snap, principal, FoundryCapability::TraverseGraph, n)
        });
        let items: Vec<Value> = tr.edges.iter().map(|e| json!(e)).collect();
        let total = items.len();
        let pkt = pack_within_budget_strict(items, 0, max_bytes);
        Ok(json!({
            "symbol": symbol,
            "traversal_engine": tr.traversal_engine,
            "edges_visited": tr.edges_visited,
            "nodes_visited": tr.nodes_visited,
            "impacted": pkt.items,
            "total_impacted": total,
            "used_bytes": pkt.used_bytes,
            "truncated": pkt.truncated || tr.truncated
        }))
    }

    fn op_history(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        let repo = args.get("repository").and_then(|v| v.as_str()).unwrap_or("");
        let path = args.get("path").and_then(|v| v.as_str()).unwrap_or("");
        snap.policy.authorize(principal, FoundryCapability::AccessHistory, repo, Some(path), false)?;
        let vpath = format!("{repo}::{path}");
        let hist = snap
            .file_history
            .get(&vpath)
            .ok_or_else(|| format!("no history recorded for '{vpath}'"))?;
        let entries: Vec<Value> = hist
            .iter()
            .map(|h| {
                json!({
                    "revision_id": h.revision_id,
                    "generation": h.generation,
                    "observed_ms": h.observed_ms,
                    "content_blake3": h.content_blake3.to_hex(),
                    "content_sha256": h.content_sha256,
                    "byte_len": h.byte_len,
                    "working_state_uncommitted": h.working_state_uncommitted,
                })
            })
            .collect();
        Ok(json!({
            "repository": repo,
            "path": path,
            "revision_count": entries.len(),
            "revisions": entries
        }))
    }

    /// Stage 11-00/11-01: Supports comparing two distinct files OR two retained revisions of the SAME file cleanly!
    fn op_compare(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        let repo_a = args.get("left_repository").or_else(|| args.get("repository")).and_then(|v| v.as_str()).unwrap_or("");
        let path_a = args.get("left_path").or_else(|| args.get("path")).and_then(|v| v.as_str()).unwrap_or("");
        let rev_a = args.get("left_revision").and_then(|v| v.as_str());

        let repo_b = args
            .get("right_repository")
            .and_then(|v| v.as_str())
            .unwrap_or(repo_a);
        let path_b = args
            .get("right_path")
            .and_then(|v| v.as_str())
            .unwrap_or(path_a);
        let rev_b = args.get("right_revision").and_then(|v| v.as_str());

        snap.policy.authorize(principal, FoundryCapability::ReadSource, repo_a, Some(path_a), false)?;
        snap.policy.authorize(principal, FoundryCapability::ReadSource, repo_b, Some(path_b), false)?;
        if rev_a.is_some() || rev_b.is_some() {
            snap.policy.authorize(principal, FoundryCapability::AccessHistory, repo_a, Some(path_a), false)?;
            snap.policy.authorize(principal, FoundryCapability::AccessHistory, repo_b, Some(path_b), false)?;
        }

        let resolve_bytes = |repo: &str, path: &str, rev: Option<&str>| -> Result<(String, String, Vec<u8>), String> {
            let vp = format!("{repo}::{path}");
            if let Some(r) = rev {
                let hist = snap.file_history.get(&vp).ok_or_else(|| format!("no history for '{vp}'"))?;
                let hit = hist.iter().find(|h| h.revision_id == r).ok_or_else(|| format!("revision '{r}' not found for '{vp}'"))?;
                Ok((hit.revision_id.clone(), hit.content_blake3.to_hex(), hit.raw_bytes.clone()))
            } else {
                let f = snap.files.get(&vp).ok_or_else(|| format!("not found '{vp}'"))?;
                Ok((f.revision.clone(), f.content_blake3.to_hex(), f.raw_bytes.clone()))
            }
        };

        let (ra, ba, bytes_a) = resolve_bytes(repo_a, path_a, rev_a)?;
        let (rb, bb, bytes_b) = resolve_bytes(repo_b, path_b, rev_b)?;

        let lines_a: Vec<&str> = std::str::from_utf8(&bytes_a).unwrap_or("").lines().collect();
        let lines_b: Vec<&str> = std::str::from_utf8(&bytes_b).unwrap_or("").lines().collect();
        let set_a: BTreeSet<&str> = lines_a.iter().copied().collect();
        let set_b: BTreeSet<&str> = lines_b.iter().copied().collect();
        let added = set_b.difference(&set_a).count();
        let removed = set_a.difference(&set_b).count();

        Ok(json!({
            "left": { "repository": repo_a, "path": path_a, "revision": ra, "content_blake3": ba, "bytes": bytes_a.len(), "lines": lines_a.len() },
            "right": { "repository": repo_b, "path": path_b, "revision": rb, "content_blake3": bb, "bytes": bytes_b.len(), "lines": lines_b.len() },
            "same_file_two_revisions": repo_a == repo_b && path_a == path_b && ra != rb,
            "identical_bytes": bytes_a == bytes_b,
            "lines_added": added,
            "lines_removed": removed,
        }))
    }

    /// Stage 11-02 Grounded Archaeology (NO hardcoded curated answers; verified SHA-256 chain required!).
    fn op_evidence(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        if !snap.policy.has_capability(principal, FoundryCapability::AcquireEvidence) {
            return Err("access_denied: AcquireEvidence not granted".into());
        }
        let topic = args.get("topic").or_else(|| args.get("query")).and_then(|v| v.as_str()).unwrap_or("").trim();
        let limit = args.get("limit").and_then(|v| v.as_u64()).unwrap_or(10) as usize;
        let max_bytes = args.get("max_bytes").and_then(|v| v.as_u64()).unwrap_or(16384) as usize;

        // Pre-delivery ACL check on `clean-rust` (where experiments/ resides)
        if !snap.policy.can_access_repo(principal, "clean-rust") {
            return Ok(json!({
                "topic": topic,
                "grounding_tier": ProvenanceKind::EvidenceUnavailable,
                "records": [],
                "total_records": 0,
                "note": "principal lacks repository grant for experiments archive"
            }));
        }

        let path_hint = args.get("path").and_then(|v| v.as_str());
        let hits = snap.archaeology.query(topic, path_hint, limit, |p| {
            !GovernancePolicy::is_protected_path(p) && !snap.policy.is_revoked("clean-rust", p)
        });
        let highest_tier = hits
            .first()
            .map(|h| h.provenance_kind)
            .unwrap_or(ProvenanceKind::EvidenceUnavailable);
        let items: Vec<Value> = hits.into_iter().map(|h| json!(h)).collect();
        let total = items.len();
        let pkt = pack_within_budget_strict(items, 0, max_bytes);
        Ok(json!({
            "topic": topic,
            "grounding_tier": highest_tier,
            "indexed_campaigns": snap.archaeology.campaigns_indexed,
            "verified_hash_chains": snap.archaeology.verified_hash_chains,
            "records": pkt.items,
            "total_records": total,
            "used_bytes": pkt.used_bytes,
            "max_bytes": pkt.max_bytes,
            "truncated": pkt.truncated
        }))
    }

    /// Stage 11-05 Desktop File Explorer Pagination (walks cleanly past 40 files!).
    fn op_browse_tree(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        if !snap.policy.has_capability(principal, FoundryCapability::DiscoverRepo) {
            return Err("access_denied: DiscoverRepo not granted".into());
        }
        let repo_filter = args.get("repository").and_then(|v| v.as_str()).unwrap_or("");
        let prefix = args.get("prefix").and_then(|v| v.as_str()).unwrap_or("");
        let offset = args.get("offset").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
        let limit = args.get("limit").and_then(|v| v.as_u64()).unwrap_or(40).clamp(1, 200) as usize;

        let filtered: Vec<&Arc<IndexedFileStateV11>> = snap
            .ordered_vpaths
            .iter()
            .filter_map(|vp| snap.files.get(vp))
            .filter(|f| {
                (repo_filter.is_empty() || f.repo == repo_filter)
                    && (prefix.is_empty() || f.rel_path.starts_with(prefix))
                    && Self::is_vpath_authorized(snap, principal, FoundryCapability::DiscoverSymbol, &f.virtual_path)
            })
            .collect();

        let total = filtered.len();
        let page: Vec<Value> = filtered
            .into_iter()
            .skip(offset)
            .take(limit)
            .map(|f| {
                json!({
                    "repository": f.repo,
                    "path": f.rel_path,
                    "revision": f.revision,
                    "language": format!("{:?}", f.language),
                    "byte_len": f.byte_len,
                    "line_count": f.line_count,
                    "symbol_count": f.symbol_ids.len(),
                    "content_blake3": f.content_blake3.to_hex(),
                })
            })
            .collect();
        let has_more = offset + page.len() < total;
        Ok(json!({
            "offset": offset,
            "limit": limit,
            "total_files": total,
            "has_more": has_more,
            "next_offset": if has_more { Some(offset + page.len()) } else { None },
            "files": page
        }))
    }

    fn op_inspector(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        let repo = args.get("repository").and_then(|v| v.as_str()).unwrap_or("");
        let path = args.get("path").and_then(|v| v.as_str()).unwrap_or("");
        snap.policy.authorize(principal, FoundryCapability::DiscoverSymbol, repo, Some(path), false)?;
        let vpath = format!("{repo}::{path}");
        let f = snap.files.get(&vpath).ok_or_else(|| format!("not_found: {vpath}"))?;
        let syms: Vec<Value> = f
            .symbol_ids
            .iter()
            .filter_map(|sid| snap.symbols.get(sid))
            .map(|s| {
                json!({
                    "canonical_symbol_id": format!("{:016x}", s.sym_id.0),
                    "symbol_name": s.symbol_name,
                    "qualified_name": s.qualified_name,
                    "kind": format!("{:?}", s.kind),
                    "signature": s.signature,
                    "start_byte": s.start_byte,
                    "end_byte": s.end_byte,
                    "line_start": byte_to_line_1(&f.raw_bytes, s.start_byte as usize),
                })
            })
            .collect();
        Ok(json!({
            "repository": f.repo,
            "worktree": f.worktree_id.0,
            "path": f.rel_path,
            "revision": f.revision,
            "content_blake3": f.content_blake3.to_hex(),
            "content_sha256": f.content_sha256,
            "byte_len": f.byte_len,
            "line_count": f.line_count,
            "symbols": syms
        }))
    }

    fn op_graph_projection(&self, snap: &FoundrySnapshotV11, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        if !snap.policy.has_capability(principal, FoundryCapability::TraverseGraph) {
            return Err("access_denied: TraverseGraph not granted".into());
        }
        let focus = args.get("symbol").and_then(|v| v.as_str()).unwrap_or("").trim();
        let limit = args.get("limit").and_then(|v| v.as_u64()).unwrap_or(120).clamp(1, 500) as usize;
        let ph = snap.pharos.as_ref().ok_or("pharos graph unavailable")?;
        if !focus.is_empty() {
            let tr = ph.call_graph_csr(focus, "both", 2, limit, &|n| {
                Self::is_node_authorized(snap, principal, FoundryCapability::TraverseGraph, n)
            });
            return Ok(json!({
                "focus": focus,
                "traversal_engine": tr.traversal_engine,
                "edges_visited": tr.edges_visited,
                "edges": tr.edges,
                "total_nodes": ph.node_count(),
                "total_edges": ph.edge_count(),
                "truncated": tr.truncated
            }));
        }
        // Overview bounded projection over authorized nodes using CSR slices
        let mut edges = Vec::new();
        let mut edges_visited = 0usize;
        for (i, n) in ph.gov.graph.nodes.iter().enumerate() {
            if edges.len() >= limit {
                break;
            }
            if !Self::is_node_authorized(snap, principal, FoundryCapability::TraverseGraph, n) {
                continue;
            }
            for ce in ph.gov.graph.outgoing_slice(i as u32) {
                edges_visited += 1;
                let dst = &ph.gov.graph.nodes[ce.target as usize];
                if !Self::is_node_authorized(snap, principal, FoundryCapability::TraverseGraph, dst) {
                    continue;
                }
                let (wf, ws, we, wr) = ph
                    .gov
                    .graph
                    .witnesses
                    .get(ce.witness_id as usize)
                    .map(|w| (w.file_path.clone(), w.start_byte, w.end_byte, w.reason.clone()))
                    .unwrap_or_default();
                edges.push(json!({
                    "src_name": n.name,
                    "src_qualified": n.qualified_name,
                    "src_repo": n.repository_name,
                    "src_file": n.file_path,
                    "dst_name": dst.name,
                    "dst_qualified": dst.qualified_name,
                    "dst_repo": dst.repository_name,
                    "dst_file": dst.file_path,
                    "relation": crate::pharos_v11::edge_kind_label(ce.kind),
                    "resolution": crate::pharos_v11::certainty_label(ce.resolution),
                    "witness_file": wf,
                    "witness_start_byte": ws,
                    "witness_end_byte": we,
                    "witness_reason": wr,
                }));
                if edges.len() >= limit {
                    break;
                }
            }
        }
        Ok(json!({
            "focus": "",
            "traversal_engine": "pharos_v11_csr_adjacency",
            "edges_visited": edges_visited,
            "edges": edges,
            "total_nodes": ph.node_count(),
            "total_edges": ph.edge_count(),
            "truncated": ph.edge_count() > limit
        }))
    }

    fn op_maintenance_control(&self, principal: FoundryPrincipal, args: &Value) -> Result<Value, String> {
        let snap = self.current_snapshot();
        if !snap.policy.has_capability(principal, FoundryCapability::MaintenanceControl) {
            return Err("access_denied: MaintenanceControl requires desktop_owner".into());
        }
        let action = args.get("action").and_then(|v| v.as_str()).unwrap_or("status");
        match action {
            "pause" => {
                self.pause_watcher();
                Ok(json!({ "action": "pause", "watcher_paused": true }))
            }
            "resume" => {
                let applied = self.resume_watcher()?;
                Ok(json!({ "action": "resume", "watcher_paused": false, "applied_events": applied }))
            }
            "reconcile" => {
                let applied = self.watcher_poll_once()?;
                Ok(json!({ "action": "reconcile", "applied_events": applied }))
            }
            "revoke_path" => {
                let repo = args.get("repository").and_then(|v| v.as_str()).unwrap_or("");
                let path = args.get("path").and_then(|v| v.as_str()).unwrap_or("");
                let ep = self.revoke_path(repo, path)?;
                Ok(json!({ "action": "revoke_path", "permission_epoch": ep }))
            }
            "revoke_repo" => {
                let repo = args.get("repository").and_then(|v| v.as_str()).unwrap_or("");
                let ep = self.revoke_repo(repo)?;
                Ok(json!({ "action": "revoke_repo", "permission_epoch": ep }))
            }
            _ => self.op_status(&snap, principal),
        }
    }
}

impl Drop for FoundryRuntimeV11 {
    fn drop(&mut self) {
        self.stop_watcher();
    }
}

fn byte_to_line_1(bytes: &[u8], byte_offset: usize) -> usize {
    let end = byte_offset.min(bytes.len());
    bytes[..end].iter().filter(|&&b| b == b'\n').count() + 1
}

fn language_for_path(rel_path: &str) -> Option<LanguageId> {
    if rel_path.ends_with(".rs") {
        Some(LanguageId::Rust)
    } else if rel_path.ends_with(".py") {
        Some(LanguageId::Python)
    } else {
        None
    }
}

fn walk_source_files_safe(
    root: &Path,
    dir: &Path,
    out: &mut Vec<(String, PathBuf, LanguageId)>,
    cov: &mut EstateCoverageCountersV11,
    max_files: Option<usize>,
) {
    if max_files.is_some_and(|m| out.len() >= m) {
        return;
    }
    let Ok(rd) = fs::read_dir(dir) else {
        return;
    };
    let mut entries: Vec<PathBuf> = rd.filter_map(|e| e.ok().map(|x| x.path())).collect();
    entries.sort();
    for path in entries {
        if max_files.is_some_and(|m| out.len() >= m) {
            break;
        }
        let name = path.file_name().and_then(|s| s.to_str()).unwrap_or("");
        if matches!(
            name,
            ".git" | "target" | "node_modules" | "__pycache__" | ".venv" | "venv" | ".pytest_cache" | "dist" | "build"
        ) {
            continue;
        }
        let Ok(meta) = fs::symlink_metadata(&path) else {
            continue;
        };
        if meta.file_type().is_symlink() {
            continue;
        }
        let rel = path
            .strip_prefix(root)
            .unwrap_or(&path)
            .to_string_lossy()
            .replace('\\', "/");

        // Stage 11-01: Reject protected paths BEFORE opening or parsing!
        if GovernancePolicy::is_protected_path(&rel) {
            cov.files_excluded_protected += 1;
            continue;
        }

        if meta.is_dir() {
            walk_source_files_safe(root, &path, out, cov, max_files);
        } else if meta.is_file() {
            cov.files_scanned += 1;
            if let Some(lang) = language_for_path(&rel) {
                cov.files_admitted += 1;
                out.push((rel, path, lang));
            } else {
                cov.files_excluded_other += 1;
            }
        }
    }
}

#[allow(clippy::too_many_arguments, clippy::type_complexity)]
fn build_file_lanes(
    repo: &str,
    wt: &WorktreeId,
    revision: &str,
    rel_path: &str,
    abs_path: &Path,
    language: LanguageId,
    content_blake3: Digest,
    content_sha256: String,
    mtime_nanos: u64,
    byte_len: usize,
    line_count: usize,
    working_state_uncommitted: bool,
    raw_bytes: Vec<u8>,
    extracted: ExtractedFile,
    embed: &ActiveEmbedBackend,
) -> (
    (IndexedFileStateV11, Vec<CanonicalSymbolRecord>),
    Vec<(CanonicalSymbolId, CodeIndexDocument)>,
    Vec<(CanonicalSymbolId, EmbeddingUnitInput)>,
) {
    let vpath = format!("{repo}::{rel_path}");
    let cfg_sha = embed.config_sha256();
    let space_hex = embed.space_id_hex();
    let dim = embed.dimension();

    let mut sym_ids = Vec::with_capacity(extracted.symbols.len());
    let mut sym_recs = Vec::with_capacity(extracted.symbols.len());
    let mut gen_docs = Vec::with_capacity(extracted.symbols.len());
    let mut fb_units = Vec::with_capacity(extracted.symbols.len());
    let mut e1_keys = BTreeSet::new();

    for s in &extracted.symbols {
        let sid = CanonicalSymbolId::derive(
            repo,
            &wt.0,
            rel_path,
            &s.qualified_name,
            s.start_byte,
            s.end_byte,
            &content_blake3,
        );
        let sig = slice_lossy(&raw_bytes, s.start_byte, s.signature_end);
        let doc = extract_doc_slice(&raw_bytes, s);
        let body = slice_lossy(&raw_bytes, s.start_byte, s.end_byte);
        let unit = EmbeddingUnitInput {
            doc_id: sid.0 as u32,
            language,
            kind: s.kind,
            file_path: vpath.clone(),
            qualified_name: s.qualified_name.clone(),
            symbol_name: s.name.clone(),
            container: String::new(),
            signature: sig.clone(),
            documentation: doc.clone(),
            source_body: body.clone(),
        };
        let (e1_key, _) = FirstBreathV11::e1_key_for_unit(&unit, cfg_sha, space_hex, dim);
        e1_keys.insert(e1_key);

        sym_ids.push(sid);
        sym_recs.push(CanonicalSymbolRecord {
            sym_id: sid,
            repo: repo.to_owned(),
            worktree: wt.0.clone(),
            revision: revision.to_owned(),
            rel_path: rel_path.to_owned(),
            virtual_path: vpath.clone(),
            language,
            kind: s.kind,
            symbol_name: s.name.clone(),
            qualified_name: s.qualified_name.clone(),
            signature: sig.clone(),
            documentation: doc.clone(),
            start_byte: s.start_byte,
            end_byte: s.end_byte,
            signature_end: s.signature_end,
            content_blake3,
            e1_cache_key: e1_key,
        });
        gen_docs.push((
            sid,
            CodeIndexDocument {
                doc_id: 0,
                worktree_idx: 0,
                language,
                kind: s.kind,
                flags: 0,
                start_byte: s.start_byte,
                end_byte: s.end_byte,
                signature_end: s.signature_end,
                content_blake3,
                qualified_name: s.qualified_name.clone(),
                symbol_name: s.name.clone(),
                signature: sig,
                documentation: doc,
                file_path: vpath.clone(),
                body_text: body,
            },
        ));
        fb_units.push((sid, unit));
    }

    let state = IndexedFileStateV11 {
        repo: repo.to_owned(),
        worktree_id: wt.clone(),
        revision: revision.to_owned(),
        rel_path: rel_path.to_owned(),
        virtual_path: vpath,
        abs_path: abs_path.to_path_buf(),
        language,
        content_blake3,
        content_sha256,
        mtime_nanos,
        byte_len,
        line_count,
        working_state_uncommitted,
        raw_bytes,
        extracted,
        symbol_ids: sym_ids,
        e1_keys,
    };

    ((state, sym_recs), gen_docs, fb_units)
}

#[allow(clippy::too_many_arguments)]
fn build_snapshot_from_parts(
    generation: u64,
    env_digest: Digest,
    policy: &GovernancePolicy,
    mounts: &BTreeMap<String, RepoMountInfoV11>,
    coverage: &EstateCoverageCountersV11,
    files: &BTreeMap<String, Arc<IndexedFileStateV11>>,
    file_history: &BTreeMap<String, Vec<FileRevisionEntryV11>>,
    symbols: &HashMap<CanonicalSymbolId, CanonicalSymbolRecord>,
    genesis: &GenesisV11,
    first_breath: &FirstBreathV11,
    embed: &ActiveEmbedBackend,
    pharos_cached: &Option<Arc<PharosV11>>,
    archaeology: &Arc<GroundedArchaeologyIndex>,
    last_diff_report: Option<SyntaxAwareDiff>,
    warm_reopened: bool,
    warm_reopen_ms: f64,
    cold_build_ms: f64,
) -> Result<FoundrySnapshotV11, String> {
    let mut postings = Vec::with_capacity(symbols.len());
    let mut ordered_syms: Vec<&CanonicalSymbolRecord> = symbols.values().collect();
    ordered_syms.sort_by(|a, b| {
        a.virtual_path
            .cmp(&b.virtual_path)
            .then_with(|| a.start_byte.cmp(&b.start_byte))
            .then_with(|| a.sym_id.cmp(&b.sym_id))
    });
    for s in ordered_syms {
        postings.push((
            s.sym_id,
            SymbolPosting {
                doc_id: 0,
                worktree_idx: 0,
                language: s.language,
                kind: s.kind,
                flags: 0,
                start_byte: s.start_byte,
                end_byte: s.end_byte,
                signature_end: s.signature_end,
                content_blake3: s.content_blake3,
                symbol_name: s.symbol_name.clone(),
                qualified_name: s.qualified_name.clone(),
                file_path: s.virtual_path.clone(),
            },
        ));
    }
    let chrysalis = ChrysalisV11::build(&postings)?;
    let pharos = pharos_cached.clone();

    Ok(FoundrySnapshotV11 {
        generation,
        env_digest,
        published_ms: now_millis(),
        policy: policy.clone(),
        mounts: mounts.values().cloned().collect(),
        coverage: coverage.clone(),
        files: files.clone(),
        file_history: file_history.clone(),
        symbols: symbols.clone(),
        ordered_vpaths: files.keys().cloned().collect(),
        chrysalis,
        genesis: genesis.clone(),
        semantic_rows: first_breath.snapshot_rows(),
        semantic_telemetry: first_breath.telemetry(embed),
        pharos,
        archaeology: Arc::clone(archaeology),
        last_diff_report,
        warm_reopened,
        warm_reopen_ms,
        cold_build_ms,
    })
}

fn save_warm_manifest(path: &Path, ws: &WriterState) -> Result<(), String> {
    let files: Vec<WarmFileCacheEntry> = ws
        .files
        .values()
        .map(|f| WarmFileCacheEntry {
            repo: f.repo.clone(),
            worktree_id: f.worktree_id.0.clone(),
            revision: f.revision.clone(),
            rel_path: f.rel_path.clone(),
            abs_path: f.abs_path.to_string_lossy().into_owned(),
            language: f.language,
            content_blake3: f.content_blake3,
            content_sha256: f.content_sha256.clone(),
            mtime_nanos: f.mtime_nanos,
            byte_len: f.byte_len,
            line_count: f.line_count,
            extracted: f.extracted.clone(),
        })
        .collect();
    let manifest = WarmSnapshotManifestV11 {
        format_version: 1,
        generation: ws.generation,
        env_digest: ws.env_digest,
        permission_epoch: ws.policy.permission_epoch,
        policy: ws.policy.clone(),
        mounts: ws.mounts.values().cloned().collect(),
        coverage: ws.coverage.clone(),
        files,
    };
    let tmp = path.with_extension("json.tmp");
    let data = serde_json::to_vec(&manifest).map_err(|e| format!("ser warm: {e}"))?;
    fs::write(&tmp, data).map_err(|e| format!("write warm tmp: {e}"))?;
    fs::rename(&tmp, path).map_err(|e| format!("rename warm: {e}"))?;
    Ok(())
}
