//! Hardened, read-only Kinetic Kammi Lab Library Index & Live V3 Research Bridge.
//!
//! Security guarantees:
//! - Indexes ONLY regular, non-symlink text/report files inside explicitly allowlisted lab roots.
//! - Hard-excludes all credential/secret paths AND all sealed/confirmatory scientific evaluation
//!   partitions (128 sealed JEV histories, Stage B, R3, holdouts, custody).
//! - Content-scans every candidate file before indexing AND on read; quarantines any file
//!   matching credential/token/key patterns without exposing its contents.
//! - Exposes opaque `artifact_id` handles (never arbitrary filesystem paths) with bounded UTF-8
//!   chunked reads (`<= 32 KiB`).
//! - Queries live Kammi V3 (`127.0.0.1:4193`) strictly read-only on `research:*` and scientific
//!   `agent:pain:*` signals; hard-blocks `custody:*` records and all mutating RPCs.

use chrono::Utc;
use kammi_link_core::sha256_hex;
use rusqlite::{params, Connection, OpenFlags, OptionalExtension};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Component, Path, PathBuf};
use std::sync::{Arc, Mutex};
use thiserror::Error;

pub const MAX_INDEXED_FILE_BYTES: u64 = 2 * 1024 * 1024; // 2 MiB
pub const MAX_CSV_INDEX_BYTES: u64 = 256 * 1024; // 256 KiB cap for CSV tables
pub const MAX_FTS_CONTENT_BYTES: usize = 64 * 1024; // 64 KiB indexed into FTS5 for prose (.md/.txt)
pub const MAX_FTS_JSON_BYTES: usize = 16 * 1024; // 16 KiB indexed into FTS5 for .json (full file up to 2 MiB still readable)
pub const MAX_JSON_FILES_PER_LEAF_DIR: usize = 40; // Avoid indexing thousands of raw per-sample JSON shards in one folder
pub const DEFAULT_READ_CHUNK_BYTES: usize = 12 * 1024;
pub const MAX_READ_CHUNK_BYTES: usize = 32 * 1024;

const ALLOWED_EXTENSIONS: &[&str] = &["md", "json", "txt", "yaml", "yml", "csv", "toml"];
const BLOCKED_FILENAMES: &[&str] = &[
    "cargo.lock",
    "package-lock.json",
    "pnpm-lock.yaml",
    "yarn.lock",
    "tokens.json",
    "auth.json",
    "owner-hello-public.json",
    "settings.dpapi",
];

/// Path/directory substrings that must NEVER enter the lab library index.
const BLOCKED_PATH_TOKENS: &[&str] = &[
    // Credentials, tokens, and host security state
    "secrets",
    "secret",
    "credential",
    "password",
    "private_key",
    "private-key",
    "id_rsa",
    "keystore",
    "cookies",
    ".dpapi",
    ".pem",
    ".key",
    ".env",
    "owner-hello",
    "tokens.json",
    "custody.token",
    "scorer.token",
    "worker.token",
    "reader.token",
    // Sealed / confirmatory scientific evaluation & custody boundaries
    "sealed",
    "confirmatory",
    "holdout",
    "stage-b",
    "stage_b",
    "stageb",
    "r3-",
    "r3_",
    "r3-selectivity",
    "synthetic-sealed-panel",
    "custody-v01",
    "custody-v02",
    "custody_v01",
    "custody_v02",
    "phase1-5-custody",
    "custody-cutover",
    "128-jev",
    "blind-key",
    "blind_key",
    "unblind",
    "protected-label",
    "protected_label",
    // Build artifacts, dependencies, and raw model weights
    "node_modules",
    "__pycache__",
    ".pytest_cache",
    ".git",
    ".venv",
    ".cargo",
    ".codex",
    "checkpoints",
    "weights",
    "blobs",
];

/// Exact directory segment names skipped during traversal.
const BLOCKED_DIR_EXACT: &[&str] = &[
    "target",
    "dist",
    "build",
    "cache",
    "tmp",
    "models",
    "bin",
    "activations",
    "embeddings",
    "tensors",
    "shards",
    "logs",
    "geometry",
    "development-geometry",
    "a story",
];

#[derive(Debug, Error)]
pub enum LibraryError {
    #[error("sqlite error: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("invalid input: {0}")]
    InvalidInput(String),
    #[error("not found: {0}")]
    NotFound(String),
    #[error("forbidden: {0}")]
    Forbidden(String),
    #[error("upstream error: {0}")]
    Upstream(String),
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct LibraryRoot {
    pub label: String,
    pub path: PathBuf,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PhoenixVaultSource {
    pub label: String,
    pub workspace_manifest: PathBuf,
}

#[derive(Clone, Debug)]
pub struct V3BridgeConfig {
    pub endpoint: String,
    pub token_file: PathBuf,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct IndexReport {
    pub indexed_utc: String,
    pub total_indexed_files: usize,
    pub total_indexed_bytes: u64,
    pub added_or_updated: usize,
    pub unchanged_skipped: usize,
    pub removed_stale: usize,
    pub excluded_blocked_path: usize,
    pub excluded_credential_pattern: usize,
    pub excluded_too_large_or_ext: usize,
    pub excluded_non_utf8: usize,
    pub excluded_symlink: usize,
    pub roots_scanned: Vec<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ArtifactHit {
    pub artifact_id: String,
    pub root_label: String,
    pub campaign: String,
    pub title: String,
    pub rel_path: String,
    pub ext: String,
    pub bytes: u64,
    pub sha256: String,
    pub exposure_status: String,
    pub snippet: String,
    pub score: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CampaignSummary {
    pub root_label: String,
    pub campaign: String,
    pub file_count: usize,
    pub total_bytes: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ArtifactSlice {
    pub artifact_id: String,
    pub root_label: String,
    pub campaign: String,
    pub title: String,
    pub rel_path: String,
    pub sha256: String,
    pub total_bytes: u64,
    pub offset: u64,
    pub returned_bytes: usize,
    pub has_more: bool,
    pub next_offset: Option<u64>,
    pub exposure_status: String,
    pub text_is_untrusted_source_material: bool,
    pub content: String,
}

/// How a filesystem change was reflected in the Library catalog.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ChangeKind {
    Created,
    Modified,
    Removed,
}

/// One catalog row created, modified or removed by maintenance. Metadata only (no content).
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ChangedArtifact {
    pub artifact_id: String,
    pub root_label: String,
    pub rel_path: String,
    pub sha256: Option<String>,
    pub bytes: u64,
    pub change: ChangeKind,
}

/// Result of [`LabLibrary::apply_path_changes`]. `changes` and `transient_errors` carry the
/// index of the input path they came from.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct PathChangeReport {
    pub changes: Vec<(usize, ChangedArtifact)>,
    pub unchanged: usize,
    pub excluded: usize,
    pub ignored_outside_roots: usize,
    pub dirs_rescanned: usize,
    pub transient_errors: Vec<(usize, String)>,
    pub total_indexed_files: usize,
    pub total_indexed_bytes: u64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum WatchKind {
    LabRoot,
    PhoenixVault,
}

/// A directory the live maintainer watches for changes.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WatchTarget {
    pub label: String,
    pub path: PathBuf,
    pub recursive: bool,
    pub kind: WatchKind,
}

/// What a filesystem event refers to, after the I/O-free pre-filter.
#[derive(Clone, Debug, Eq, PartialEq)]
pub enum EventTarget {
    LabPath { root_label: String },
    PhoenixVault { label: String },
}

/// A `research:` node reduced to what is needed to find registered artifact files.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct V3ResearchRef {
    pub key: String,
    pub updated_ms: u64,
    pub written_by: Option<String>,
    pub source_uris: Vec<String>,
}

#[derive(Clone, Debug)]
struct MatchPrefix {
    label: String,
    norm: String,
    vault: bool,
    /// Lower-cased manifest file name for vault prefixes.
    vault_manifest: String,
}

/// Phoenix vault workspace files whose change can alter what the vault projects. SQLite `-shm`
/// is deliberately excluded: any *reader* of the policy database (including this gateway's own
/// rescan) rewrites it, which would otherwise create a self-sustaining rescan loop.
fn is_relevant_vault_file(rest_lower: &str, manifest_lower: &str) -> bool {
    const POLICY_DB: &str = "workspace-v1.kammi-v2.sqlite";
    if rest_lower == manifest_lower || rest_lower == "documents-v1" {
        return true;
    }
    if let Some(suffix) = rest_lower.strip_prefix(POLICY_DB) {
        return matches!(suffix, "" | "-wal" | "-journal");
    }
    if let Some(doc) = rest_lower.strip_prefix("documents-v1\\") {
        return !doc.contains('\\') && doc.ends_with(".phxdoc");
    }
    false
}

fn strip_verbatim_str(s: &str) -> String {
    if let Some(rest) = s.strip_prefix(r"\\?\UNC\") {
        format!(r"\\{rest}")
    } else if let Some(rest) = s.strip_prefix(r"\\?\") {
        rest.to_string()
    } else {
        s.to_string()
    }
}

fn strip_verbatim(p: &Path) -> PathBuf {
    PathBuf::from(strip_verbatim_str(&p.to_string_lossy()))
}

/// Lower-cased, `\`-separated, verbatim-prefix-free form used for prefix comparisons.
fn normalize_for_compare(p: &Path) -> String {
    let s = strip_verbatim_str(&p.to_string_lossy()).replace('/', "\\");
    s.trim_end_matches('\\').to_ascii_lowercase()
}

/// `Some(rest)` when `norm` equals `prefix` (rest empty) or lies beneath it.
fn strip_norm_prefix<'a>(norm: &'a str, prefix: &str) -> Option<&'a str> {
    if prefix.is_empty() {
        return None;
    }
    if norm == prefix {
        return Some("");
    }
    norm.strip_prefix(prefix)?.strip_prefix('\\')
}

fn build_match_prefixes(
    roots: &[LibraryRoot],
    vaults: &[PhoenixVaultSource],
) -> Vec<MatchPrefix> {
    let mut out = Vec::new();
    for root in roots {
        let given = normalize_for_compare(&root.path);
        if let Ok(c) = fs::canonicalize(&root.path) {
            let canon = normalize_for_compare(&c);
            if canon != given {
                out.push(MatchPrefix {
                    label: root.label.clone(),
                    norm: canon,
                    vault: false,
                    vault_manifest: String::new(),
                });
            }
        }
        out.push(MatchPrefix {
            label: root.label.clone(),
            norm: given,
            vault: false,
            vault_manifest: String::new(),
        });
    }
    for vault in vaults {
        if let Some(ws) = vault.workspace_manifest.parent() {
            let norm = fs::canonicalize(ws)
                .map(|c| normalize_for_compare(&c))
                .unwrap_or_else(|_| normalize_for_compare(ws));
            let vault_manifest = vault
                .workspace_manifest
                .file_name()
                .map(|n| n.to_string_lossy().to_ascii_lowercase())
                .unwrap_or_default();
            out.push(MatchPrefix {
                label: vault.label.clone(),
                norm,
                vault: true,
                vault_manifest,
            });
        }
    }
    out
}

#[derive(Clone)]
pub struct LabLibrary {
    conn: Arc<Mutex<Connection>>,
    roots: Vec<LibraryRoot>,
    phoenix_vaults: Vec<PhoenixVaultSource>,
    v3: Option<V3BridgeConfig>,
    http: reqwest::Client,
    /// Serialises full reconciliation and targeted maintenance so their stale-row logic never
    /// interleaves. Readers are unaffected (WAL + per-statement connection lock).
    maintenance_lock: Arc<Mutex<()>>,
    match_prefixes: Arc<Vec<MatchPrefix>>,
}

impl LabLibrary {
    pub fn open(
        db_path: &Path,
        roots: Vec<LibraryRoot>,
        v3: Option<V3BridgeConfig>,
    ) -> Result<Self, LibraryError> {
        if let Some(parent) = db_path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)?;
            }
        }
        let conn = Connection::open(db_path)?;
        init_schema(&conn)?;
        Self::from_connection(conn, roots, v3)
    }

    pub fn open_in_memory(
        roots: Vec<LibraryRoot>,
        v3: Option<V3BridgeConfig>,
    ) -> Result<Self, LibraryError> {
        let conn = Connection::open_in_memory()?;
        init_schema(&conn)?;
        Self::from_connection(conn, roots, v3)
    }

    fn from_connection(
        conn: Connection,
        roots: Vec<LibraryRoot>,
        v3: Option<V3BridgeConfig>,
    ) -> Result<Self, LibraryError> {
        let http = reqwest::Client::builder()
            .timeout(std::time::Duration::from_secs(10))
            .build()
            .map_err(|e| LibraryError::Upstream(e.to_string()))?;
        let match_prefixes = Arc::new(build_match_prefixes(&roots, &[]));
        Ok(Self {
            conn: Arc::new(Mutex::new(conn)),
            roots,
            phoenix_vaults: Vec::new(),
            v3,
            http,
            maintenance_lock: Arc::new(Mutex::new(())),
            match_prefixes,
        })
    }

    pub fn with_phoenix_vaults(mut self, phoenix_vaults: Vec<PhoenixVaultSource>) -> Self {
        self.phoenix_vaults = phoenix_vaults;
        self.match_prefixes = Arc::new(build_match_prefixes(&self.roots, &self.phoenix_vaults));
        self
    }

    /// Whether a read-only Kammi V3 bridge is configured.
    pub fn has_v3_bridge(&self) -> bool {
        self.v3.is_some()
    }

    pub fn phoenix_vaults(&self) -> &[PhoenixVaultSource] {
        &self.phoenix_vaults
    }

    /// Incrementally scans allowlisted lab roots, quarantines secret/sealed files, and updates FTS5.
    pub fn rebuild_index(&self) -> Result<IndexReport, LibraryError> {
        self.rebuild_index_detailed().map(|(report, _)| report)
    }

    /// Full reconciliation pass. Identical admission and stale-removal semantics to
    /// [`LabLibrary::rebuild_index`], additionally returning every artifact it created, modified
    /// or removed so the live maintainer can count missed filesystem events.
    pub fn rebuild_index_detailed(
        &self,
    ) -> Result<(IndexReport, Vec<ChangedArtifact>), LibraryError> {
        let _maintenance = self.maintenance_lock.lock().unwrap();
        let mut report = IndexReport {
            indexed_utc: Utc::now().to_rfc3339(),
            ..Default::default()
        };
        let mut changes: Vec<ChangedArtifact> = Vec::new();

        // Load existing (artifact_id -> (mtime_secs, bytes)) so unchanged files are skipped.
        let existing: HashMap<String, (i64, i64)> = self.load_existing_rows(None)?;

        let mut seen_ids: HashSet<String> = HashSet::new();
        let mut batch: Vec<IndexedEntry> = Vec::with_capacity(128);

        for root in &self.roots {
            if !root.path.exists() {
                continue;
            }
            let Ok(canon_root) = fs::canonicalize(&root.path) else {
                continue;
            };
            report.roots_scanned.push(root.label.clone());
            walk_lab_root(
                &self.conn,
                &root.label,
                &canon_root,
                &canon_root,
                0,
                &existing,
                &mut seen_ids,
                &mut batch,
                &mut report,
                Some(&mut changes),
            )?;
        }
        for vault in &self.phoenix_vaults {
            walk_phoenix_vault(
                &self.conn,
                vault,
                &existing,
                &mut seen_ids,
                &mut batch,
                &mut report,
                Some(&mut changes),
            )?;
        }
        flush_batch(&self.conn, &mut batch, &mut report, Some(&mut changes), &existing)?;

        let stale_ids: Vec<String> = existing
            .keys()
            .filter(|id| !seen_ids.contains(*id))
            .cloned()
            .collect();
        report.removed_stale = stale_ids.len();
        changes.extend(self.delete_artifacts(&stale_ids)?);
        self.fill_totals(&mut report)?;
        Ok((report, changes))
    }

    fn load_existing_rows(
        &self,
        root_label: Option<&str>,
    ) -> Result<HashMap<String, (i64, i64)>, LibraryError> {
        let conn = self.conn.lock().unwrap();
        let mut m = HashMap::new();
        let mut stmt = conn.prepare(
            "SELECT artifact_id, mtime_secs, bytes FROM library_artifacts
             WHERE (?1 IS NULL OR root_label = ?1)",
        )?;
        let rows = stmt.query_map(params![root_label], |r| {
            Ok((r.get::<_, String>(0)?, (r.get::<_, i64>(1)?, r.get::<_, i64>(2)?)))
        })?;
        for row in rows {
            let (k, v) = row?;
            m.insert(k, v);
        }
        Ok(m)
    }

    fn fill_totals(&self, report: &mut IndexReport) -> Result<(), LibraryError> {
        let conn = self.conn.lock().unwrap();
        let (cnt, sum_bytes): (i64, i64) = conn.query_row(
            "SELECT COUNT(*), COALESCE(SUM(bytes), 0) FROM library_artifacts",
            [],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        report.total_indexed_files = cnt as usize;
        report.total_indexed_bytes = sum_bytes as u64;
        Ok(())
    }

    /// Deletes rows (catalog + FTS) in one transaction, returning what was removed.
    fn delete_artifacts(&self, ids: &[String]) -> Result<Vec<ChangedArtifact>, LibraryError> {
        if ids.is_empty() {
            return Ok(Vec::new());
        }
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction()?;
        let mut removed = Vec::with_capacity(ids.len());
        for sid in ids {
            let row: Option<(String, String, i64)> = tx
                .query_row(
                    "SELECT root_label, rel_path, bytes FROM library_artifacts WHERE artifact_id = ?1",
                    params![sid],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
                )
                .optional()?;
            tx.execute("DELETE FROM library_artifacts WHERE artifact_id = ?1", params![sid])?;
            tx.execute("DELETE FROM library_fts WHERE artifact_id = ?1", params![sid])?;
            if let Some((root_label, rel_path, bytes)) = row {
                removed.push(ChangedArtifact {
                    artifact_id: sid.clone(),
                    root_label,
                    rel_path,
                    sha256: None,
                    bytes: bytes.max(0) as u64,
                    change: ChangeKind::Removed,
                });
            }
        }
        tx.commit()?;
        Ok(removed)
    }

    /// Allowlisted roots, as configured.
    pub fn roots(&self) -> &[LibraryRoot] {
        &self.roots
    }

    /// Directories the live maintainer must watch: every lab root recursively, and for each
    /// opted-in Phoenix vault its workspace directory and `documents-v1` (non-recursive).
    pub fn watch_targets(&self) -> Vec<WatchTarget> {
        let mut out = Vec::new();
        for root in &self.roots {
            if let Ok(canon) = fs::canonicalize(&root.path) {
                out.push(WatchTarget {
                    label: root.label.clone(),
                    path: strip_verbatim(&canon),
                    recursive: true,
                    kind: WatchKind::LabRoot,
                });
            }
        }
        for vault in &self.phoenix_vaults {
            if let Some(ws) = vault.workspace_manifest.parent() {
                if let Ok(canon_ws) = fs::canonicalize(ws) {
                    let ws_plain = strip_verbatim(&canon_ws);
                    out.push(WatchTarget {
                        label: vault.label.clone(),
                        path: ws_plain.clone(),
                        recursive: false,
                        kind: WatchKind::PhoenixVault,
                    });
                    let docs = ws_plain.join("documents-v1");
                    if docs.is_dir() {
                        out.push(WatchTarget {
                            label: vault.label.clone(),
                            path: docs,
                            recursive: false,
                            kind: WatchKind::PhoenixVault,
                        });
                    }
                }
            }
        }
        out
    }

    /// Cheap, I/O-free pre-filter for filesystem events. Returns `None` for events the live
    /// maintainer can drop (outside every root, under a blocked/sealed/credential segment, or a
    /// file extension the Library never indexes). Extensionless paths are kept because they may
    /// be directories (rename/delete of a folder).
    pub fn classify_event_path(&self, path: &Path) -> Option<EventTarget> {
        let norm = normalize_for_compare(path);
        for prefix in self.match_prefixes.iter() {
            let Some(rest) = strip_norm_prefix(&norm, &prefix.norm) else {
                continue;
            };
            if prefix.vault {
                if !is_relevant_vault_file(rest, &prefix.vault_manifest) {
                    return None;
                }
                return Some(EventTarget::PhoenixVault {
                    label: prefix.label.clone(),
                });
            }
            if rest.is_empty() {
                return None;
            }
            let rel_path = Path::new(rest);
            if is_blocked_path(rel_path) {
                return None;
            }
            if let Some(ext) = rel_path
                .extension()
                .and_then(|e| e.to_str())
                .map(str::to_ascii_lowercase)
            {
                if !ALLOWED_EXTENSIONS.contains(&ext.as_str()) {
                    return None;
                }
            }
            return Some(EventTarget::LabPath {
                root_label: prefix.label.clone(),
            });
        }
        None
    }

    /// Targeted incremental maintenance for a set of changed paths (files or directories,
    /// existing or deleted). Uses exactly the same admission rules as the full walker:
    /// - existing file: admitted, upserted, left unchanged, or removed if it is now excluded;
    /// - existing directory: its subtree is re-walked and stale rows beneath it are removed;
    /// - missing path: its row and every row beneath it (directory delete/rename) are removed.
    ///
    /// Paths outside every allowlisted root are ignored. Transient read errors are reported
    /// per path so the caller can retry them; they never delete an existing row.
    pub fn apply_path_changes(&self, paths: &[PathBuf]) -> Result<PathChangeReport, LibraryError> {
        let _maintenance = self.maintenance_lock.lock().unwrap();
        let canon_roots: Vec<(LibraryRoot, PathBuf, String)> = self
            .roots
            .iter()
            .filter_map(|r| {
                fs::canonicalize(&r.path)
                    .ok()
                    .map(|c| (r.clone(), c.clone(), normalize_for_compare(&c)))
            })
            .collect();
        let mut out = PathChangeReport::default();
        let mut index_report = IndexReport::default();
        for (input_index, raw) in paths.iter().enumerate() {
            let norm = normalize_for_compare(raw);
            let Some((root, canon_root, rest)) = canon_roots.iter().find_map(|(r, c, n)| {
                strip_norm_prefix(&norm, n).map(|rest| (r, c, rest.to_string()))
            }) else {
                out.ignored_outside_roots += 1;
                continue;
            };
            if rest.is_empty() {
                out.ignored_outside_roots += 1;
                continue;
            }
            // `rest` is the lower-cased, separator-normalised root-relative path. It is used only
            // for case-insensitive row lookups; disk access always uses the caller's real path.
            let rel_lower = rest.replace('\\', "/");
            let disk_path = PathBuf::from(strip_verbatim_str(&raw.to_string_lossy()));
            match fs::symlink_metadata(&disk_path) {
                Ok(meta) if meta.is_dir() && !meta.file_type().is_symlink() => {
                    out.dirs_rescanned += 1;
                    let changed = self.rescan_subtree(
                        &root.label,
                        canon_root,
                        &disk_path,
                        &rel_lower,
                        &mut index_report,
                    )?;
                    for c in changed {
                        out.changes.push((input_index, c));
                    }
                }
                Ok(meta) if meta.is_file() || meta.file_type().is_symlink() => {
                    let rel_guess = rel_lower.clone();
                    let prev_row = self.find_row_by_rel(&root.label, &rel_guess)?;
                    let prev = prev_row.as_ref().map(|r| (r.1, r.2));
                    let parent_rel = rel_guess
                        .rsplit_once('/')
                        .map(|(p, _)| p.to_string())
                        .unwrap_or_default();
                    // A file in a directory at walk depth d has d + 1 path components.
                    let depth_ok = rel_guess.split('/').count() <= MAX_WALK_DEPTH + 1;
                    let already_indexed = prev_row.is_some();
                    let mut json_slot = || {
                        already_indexed
                            || self
                                .count_non_priority_json_siblings(&root.label, &parent_rel)
                                .map(|n| n < MAX_JSON_FILES_PER_LEAF_DIR)
                                .unwrap_or(false)
                    };
                    let admission = if !depth_ok {
                        Admission::Excluded(ExclusionKind::BlockedPath)
                    } else {
                        admit_lab_file(
                            &root.label,
                            canon_root,
                            &disk_path,
                            &meta,
                            prev,
                            &mut json_slot,
                        )
                    };
                    match admission {
                        Admission::Unchanged(_) => out.unchanged += 1,
                        Admission::Indexed(item) => {
                            let mut batch = vec![*item];
                            let mut existing = HashMap::new();
                            if let Some((id, m, b)) = prev_row.clone() {
                                existing.insert(id, (m, b));
                            }
                            let mut changed = Vec::new();
                            flush_batch(
                                &self.conn,
                                &mut batch,
                                &mut index_report,
                                Some(&mut changed),
                                &existing,
                            )?;
                            for c in changed {
                                out.changes.push((input_index, c));
                            }
                        }
                        Admission::Excluded(kind) => {
                            out.excluded += 1;
                            count_exclusion(&mut index_report, kind);
                            if let Some((id, _, _)) = prev_row {
                                for c in self.delete_artifacts(&[id])? {
                                    out.changes.push((input_index, c));
                                }
                            }
                        }
                        Admission::Transient(err) => {
                            out.transient_errors.push((input_index, err));
                        }
                    }
                }
                Ok(_) => out.ignored_outside_roots += 1,
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
                    let ids = self.find_ids_at_or_below(&root.label, &rel_lower)?;
                    for c in self.delete_artifacts(&ids)? {
                        out.changes.push((input_index, c));
                    }
                }
                Err(e) => out.transient_errors.push((input_index, format!("stat: {e}"))),
            }
        }
        self.fill_totals(&mut index_report)?;
        out.total_indexed_files = index_report.total_indexed_files;
        out.total_indexed_bytes = index_report.total_indexed_bytes;
        Ok(out)
    }

    /// Re-walks one directory beneath a root and removes stale rows under it.
    fn rescan_subtree(
        &self,
        root_label: &str,
        canon_root: &Path,
        dir: &Path,
        rel_dir: &str,
        report: &mut IndexReport,
    ) -> Result<Vec<ChangedArtifact>, LibraryError> {
        let depth = rel_dir.split('/').filter(|s| !s.is_empty()).count();
        let canon_dir = match fs::canonicalize(dir) {
            Ok(c) if c.starts_with(canon_root) => c,
            _ => return Ok(Vec::new()),
        };
        if is_blocked_path(&canon_dir) {
            let ids = self.find_ids_at_or_below(root_label, rel_dir)?;
            return self.delete_artifacts(&ids);
        }
        let under: Vec<String> = self.find_ids_at_or_below(root_label, rel_dir)?;
        let all_existing = self.load_existing_rows(Some(root_label))?;
        let existing: HashMap<String, (i64, i64)> = under
            .iter()
            .filter_map(|id| all_existing.get(id).map(|v| (id.clone(), *v)))
            .collect();
        let mut seen: HashSet<String> = HashSet::new();
        let mut batch = Vec::with_capacity(128);
        let mut changes = Vec::new();
        walk_lab_root(
            &self.conn,
            root_label,
            canon_root,
            &canon_dir,
            depth,
            &existing,
            &mut seen,
            &mut batch,
            report,
            Some(&mut changes),
        )?;
        flush_batch(&self.conn, &mut batch, report, Some(&mut changes), &existing)?;
        let stale: Vec<String> = existing
            .keys()
            .filter(|id| !seen.contains(*id))
            .cloned()
            .collect();
        changes.extend(self.delete_artifacts(&stale)?);
        Ok(changes)
    }

    /// Re-projects every opted-in Phoenix vault (policy edits, note writes, revocations) and
    /// removes vault rows that are no longer opted in.
    pub fn rescan_phoenix_vaults(&self) -> Result<Vec<ChangedArtifact>, LibraryError> {
        let _maintenance = self.maintenance_lock.lock().unwrap();
        let mut report = IndexReport::default();
        let mut changes = Vec::new();
        for vault in &self.phoenix_vaults {
            let existing = self.load_existing_rows(Some(&vault.label))?;
            let mut seen = HashSet::new();
            let mut batch = Vec::with_capacity(128);
            walk_phoenix_vault(
                &self.conn,
                vault,
                &existing,
                &mut seen,
                &mut batch,
                &mut report,
                Some(&mut changes),
            )?;
            flush_batch(&self.conn, &mut batch, &mut report, Some(&mut changes), &existing)?;
            let stale: Vec<String> = existing
                .keys()
                .filter(|id| !seen.contains(*id))
                .cloned()
                .collect();
            changes.extend(self.delete_artifacts(&stale)?);
        }
        Ok(changes)
    }

    fn find_row_by_rel(
        &self,
        root_label: &str,
        rel_lower: &str,
    ) -> Result<Option<(String, i64, i64)>, LibraryError> {
        let conn = self.conn.lock().unwrap();
        let direct = make_artifact_id(root_label, rel_lower);
        let hit = conn
            .query_row(
                "SELECT artifact_id, mtime_secs, bytes FROM library_artifacts
                 WHERE artifact_id = ?1 OR (root_label = ?2 AND LOWER(rel_path) = LOWER(?3))
                 LIMIT 1",
                params![direct, root_label, rel_lower],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()?;
        Ok(hit)
    }

    fn find_ids_at_or_below(
        &self,
        root_label: &str,
        rel: &str,
    ) -> Result<Vec<String>, LibraryError> {
        let rel_lower = rel.trim_matches('/').to_ascii_lowercase();
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT artifact_id FROM library_artifacts
             WHERE root_label = ?1
               AND (LOWER(rel_path) = ?2 OR substr(LOWER(rel_path), 1, length(?3)) = ?3)",
        )?;
        let prefix = format!("{rel_lower}/");
        let rows = stmt.query_map(params![root_label, rel_lower, prefix], |r| {
            r.get::<_, String>(0)
        })?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    fn count_non_priority_json_siblings(
        &self,
        root_label: &str,
        parent_rel: &str,
    ) -> Result<usize, LibraryError> {
        let parent_lower = parent_rel.trim_matches('/').to_ascii_lowercase();
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT rel_path FROM library_artifacts WHERE root_label = ?1 AND ext = 'json'
               AND (?2 = '' OR substr(LOWER(rel_path), 1, length(?2) + 1) = ?2 || '/')",
        )?;
        let rows = stmt.query_map(params![root_label, parent_lower], |r| r.get::<_, String>(0))?;
        let mut n = 0usize;
        for r in rows {
            let rel = r?.to_ascii_lowercase();
            let (parent, name) = rel.rsplit_once('/').unwrap_or(("", rel.as_str()));
            if parent == parent_lower && !is_priority_json_name(name) {
                n += 1;
            }
        }
        Ok(n)
    }

    /// Current Kammi V3 graph revision (read-only `graph_stats`).
    pub async fn v3_graph_revision(&self) -> Result<u64, LibraryError> {
        let sc = self.call_v3_readonly("graph_stats", json!({})).await?;
        sc.get("revision")
            .and_then(Value::as_u64)
            .ok_or_else(|| LibraryError::Upstream("graph_stats returned no revision".into()))
    }

    /// Most recently updated `research:` nodes, newest first, reduced to the fields the live
    /// maintainer needs to find registered artifacts. Read-only.
    pub async fn v3_recent_research_refs(
        &self,
        limit: usize,
    ) -> Result<Vec<V3ResearchRef>, LibraryError> {
        let sc = self
            .call_v3_readonly(
                "graph_search_nodes",
                json!({
                    "namespace": "research",
                    "active_only": false,
                    "limit": limit.clamp(1, 500)
                }),
            )
            .await?;
        let mut out = Vec::new();
        if let Some(nodes) = sc.get("nodes").and_then(Value::as_array) {
            for n in nodes {
                if n.get("namespace").and_then(Value::as_str) != Some("research") {
                    continue;
                }
                let key = n.get("key").and_then(Value::as_str).unwrap_or("").to_string();
                if !key.starts_with("research:") {
                    continue;
                }
                let mut uris = Vec::new();
                if let Some(s) = n.get("source_uri").and_then(Value::as_str) {
                    if !s.trim().is_empty() {
                        uris.push(s.trim().to_string());
                    }
                }
                if let Some(meta) = n.get("metadata") {
                    for field in ["source_uri", "source_path", "path", "location", "rel_path"] {
                        if let Some(s) = meta.get(field).and_then(Value::as_str) {
                            if !s.trim().is_empty() {
                                uris.push(s.trim().to_string());
                            }
                        }
                    }
                }
                uris.sort();
                uris.dedup();
                out.push(V3ResearchRef {
                    key,
                    updated_ms: n.get("updated_ms").and_then(Value::as_u64).unwrap_or(0),
                    written_by: n
                        .get("metadata")
                        .and_then(|m| m.get("written_by"))
                        .and_then(Value::as_str)
                        .map(str::to_string),
                    source_uris: uris,
                });
            }
        }
        Ok(out)
    }

    /// Resolves live file references inside the lab roots. Historical Git refs and
    /// logical record identifiers have no corresponding live file.
    pub fn resolve_registered_uri(&self, uri: &str) -> Option<PathBuf> {
        let uri = uri.trim();
        let (path, required_absolute, required_relative) =
            if uri.get(..5).is_some_and(|s| s.eq_ignore_ascii_case("file:")) {
                let url = reqwest::Url::parse(uri).ok()?;
                if url.host_str().is_some() || url.query().is_some() || url.fragment().is_some() {
                    return None;
                }
                (url.to_file_path().ok()?, true, false)
            } else if let Some(path) = uri.strip_prefix("local-path:") {
                (PathBuf::from(path), true, false)
            } else if let Some(path) = uri.strip_prefix("repo:") {
                (PathBuf::from(path), false, true)
            } else {
                (PathBuf::from(uri), false, false)
            };
        let path = strip_verbatim(&path);
        let absolute = path.is_absolute();
        if path.as_os_str().is_empty()
            || (required_absolute && !absolute)
            || (required_relative && absolute)
            || (!absolute && path.has_root())
            || path.components().any(|part| match part {
                Component::ParentDir => true,
                Component::Prefix(_) => !absolute,
                Component::Normal(name) => name
                    .to_string_lossy()
                    .chars()
                    .any(|c| c == ':' || c.is_control() || (cfg!(windows) && "<>\"|?*".contains(c))),
                _ => false,
            })
        {
            return None;
        }
        let allowed = |p: &Path| {
            matches!(self.classify_event_path(p), Some(EventTarget::LabPath { .. }))
        };
        if absolute {
            return allowed(&path).then_some(path);
        }
        // Try repository-relative paths across all roots before looking up an
        // unqualified name inside an individual root.
        let repo_path = self
            .roots
            .iter()
            .filter_map(|r| r.path.parent())
            .map(|parent| parent.join(&path))
            .find(|p| allowed(p));
        repo_path.or_else(|| {
            if required_relative {
                return None;
            }
            self.roots
                .iter()
                .map(|root| root.path.join(&path))
                .find(|p| allowed(p) && p.is_file())
        })
    }

    pub fn stats(&self) -> Result<(usize, u64), LibraryError> {
        let conn = self.conn.lock().unwrap();
        let (cnt, sum_bytes): (i64, i64) = conn.query_row(
            "SELECT COUNT(*), COALESCE(SUM(bytes), 0) FROM library_artifacts",
            [],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        Ok((cnt as usize, sum_bytes as u64))
    }

    pub fn list_campaigns(
        &self,
        filter: Option<&str>,
        limit: usize,
    ) -> Result<Vec<CampaignSummary>, LibraryError> {
        let clamped = limit.clamp(1, 200) as i64;
        let conn = self.conn.lock().unwrap();
        let mut out = Vec::new();
        if let Some(f) = filter.map(str::trim).filter(|s| !s.is_empty()) {
            let pat = format!("%{}%", f.to_ascii_lowercase());
            let mut stmt = conn.prepare(
                "SELECT root_label, campaign, COUNT(*), COALESCE(SUM(bytes), 0)
                 FROM library_artifacts
                 WHERE LOWER(campaign) LIKE ?1 OR LOWER(root_label) LIKE ?1
                 GROUP BY root_label, campaign
                 ORDER BY COUNT(*) DESC, campaign ASC
                 LIMIT ?2",
            )?;
            let rows = stmt.query_map(params![pat, clamped], |r| {
                Ok(CampaignSummary {
                    root_label: r.get(0)?,
                    campaign: r.get(1)?,
                    file_count: r.get::<_, i64>(2)? as usize,
                    total_bytes: r.get::<_, i64>(3)? as u64,
                })
            })?;
            for row in rows {
                out.push(row?);
            }
        } else {
            let mut stmt = conn.prepare(
                "SELECT root_label, campaign, COUNT(*), COALESCE(SUM(bytes), 0)
                 FROM library_artifacts
                 GROUP BY root_label, campaign
                 ORDER BY COUNT(*) DESC, campaign ASC
                 LIMIT ?1",
            )?;
            let rows = stmt.query_map(params![clamped], |r| {
                Ok(CampaignSummary {
                    root_label: r.get(0)?,
                    campaign: r.get(1)?,
                    file_count: r.get::<_, i64>(2)? as usize,
                    total_bytes: r.get::<_, i64>(3)? as u64,
                })
            })?;
            for row in rows {
                out.push(row?);
            }
        }
        Ok(out)
    }

    pub fn search_artifacts(
        &self,
        query: &str,
        campaign: Option<&str>,
        limit: usize,
    ) -> Result<Vec<ArtifactHit>, LibraryError> {
        self.search_artifacts_by_root(query, campaign, None, limit)
    }

    pub fn search_artifacts_by_root(
        &self,
        query: &str,
        campaign: Option<&str>,
        root_filter: Option<&str>,
        limit: usize,
    ) -> Result<Vec<ArtifactHit>, LibraryError> {
        let fts_q = sanitize_fts_query(query)?;
        let clamped = limit.clamp(1, 50) as i64;
        let conn = self.conn.lock().unwrap();
        let camp_pat = campaign
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(|c| format!("%{}%", c.to_ascii_lowercase()));
        let root_norm = root_filter
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(|r| r.to_ascii_lowercase());
        let mut stmt = conn.prepare(
            "SELECT a.artifact_id, a.root_label, a.campaign, a.title, a.rel_path, a.ext, a.bytes, a.sha256, a.exposure_status,
                    snippet(library_fts, 4, '[', ']', ' ... ', 24),
                    bm25(library_fts, 0.0, 2.5, 4.0, 2.0, 1.0)
             FROM library_fts
             JOIN library_artifacts a ON a.artifact_id = library_fts.artifact_id
             WHERE library_fts MATCH ?1
               AND (?2 IS NULL OR LOWER(a.campaign) LIKE ?2)
               AND (?3 IS NULL OR LOWER(a.root_label) = ?3)
             ORDER BY bm25(library_fts, 0.0, 2.5, 4.0, 2.0, 1.0) ASC
             LIMIT ?4",
        )?;
        let rows = stmt.query_map(params![fts_q, camp_pat, root_norm, clamped], row_to_artifact_hit)?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row?);
        }
        Ok(out)
    }

    pub fn lookup_artifact_by_rel_or_abs(&self, raw_path: &str) -> Option<String> {
        let norm = raw_path.trim().replace('\\', "/").to_ascii_lowercase();
        if norm.is_empty() {
            return None;
        }
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn
            .prepare("SELECT artifact_id, rel_path, abs_path FROM library_artifacts")
            .ok()?;
        let rows = stmt
            .query_map([], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                ))
            })
            .ok()?;
        for row in rows.flatten() {
            let rel_n = row.1.replace('\\', "/").to_ascii_lowercase();
            let abs_n = row.2.replace('\\', "/").to_ascii_lowercase();
            if rel_n == norm || abs_n == norm || abs_n.ends_with(&format!("/{norm}")) {
                return Some(row.0);
            }
        }
        None
    }

    pub fn read_artifact_slice(
        &self,
        artifact_id: &str,
        offset: u64,
        length: Option<usize>,
    ) -> Result<ArtifactSlice, LibraryError> {
        let id = artifact_id.trim();
        if !id.starts_with("art_") || id.len() > 64 {
            return Err(LibraryError::InvalidInput(
                "artifact_id must be an opaque 'art_*' identifier returned by library_search or library_get_record".into(),
            ));
        }
        let (root_label, rel_path, abs_path, campaign, title, exposure_status): (
            String,
            String,
            String,
            String,
            String,
            String,
        ) = {
            let conn = self.conn.lock().unwrap();
            conn.query_row(
                "SELECT root_label, rel_path, abs_path, campaign, title, exposure_status
                 FROM library_artifacts WHERE artifact_id = ?1",
                params![id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?)),
            )
            .optional()?
            .ok_or_else(|| LibraryError::NotFound(format!("unknown artifact_id '{id}'")))?
        };

        if exposure_status != "DEV_OPEN" {
            return Err(LibraryError::Forbidden(format!(
                "artifact exposure_status '{exposure_status}' is not readable"
            )));
        }
        let path = PathBuf::from(&abs_path);
        let meta = fs::symlink_metadata(&path)?;
        if meta.file_type().is_symlink() || !meta.is_file() {
            return Err(LibraryError::Forbidden("artifact path is not a regular file".into()));
        }
        if is_blocked_path(&path) {
            return Err(LibraryError::Forbidden("artifact path falls under a blocked security/sealed boundary".into()));
        }
        // Re-verify canonical path remains strictly inside an allowlisted root or opted-in Phoenix vault.
        let canon = fs::canonicalize(&path)?;
        let inside_lab_root = self.roots.iter().any(|r| {
            fs::canonicalize(&r.path)
                .map(|cr| canon.starts_with(&cr))
                .unwrap_or(false)
        });
        let matching_vault = if !inside_lab_root {
            self.phoenix_vaults.iter().find(|v| {
                v.workspace_manifest
                    .parent()
                    .and_then(|dir| fs::canonicalize(dir.join("documents-v1")).ok())
                    .map(|docs_dir| canon.starts_with(&docs_dir))
                    .unwrap_or(false)
            })
        } else {
            None
        };
        if !inside_lab_root && matching_vault.is_none() {
            return Err(LibraryError::Forbidden("artifact path escaped allowlisted lab roots".into()));
        }

        let full_bytes = fs::read(&canon)?;
        if full_bytes.len() as u64 > MAX_INDEXED_FILE_BYTES {
            return Err(LibraryError::Forbidden("artifact exceeds 2 MiB safety cap".into()));
        }
        let decoded_text_owned: String;
        let full_text: &str = if let Some(vault) = matching_vault {
            let entry_id = parse_phxdoc_entry_id_from_path(&canon).ok_or_else(|| {
                LibraryError::Forbidden("phoenix note filename is not a canonical phxdocpack entry".into())
            })?;
            verify_phoenix_entry_still_opted_in(vault, entry_id)?;
            let text = decode_phxdocpack_utf8(&full_bytes, Some(entry_id))?;
            decoded_text_owned = text.to_string();
            &decoded_text_owned
        } else {
            std::str::from_utf8(&full_bytes)
                .map_err(|_| LibraryError::Forbidden("artifact is not valid UTF-8 text".into()))?
        };
        if let Some(reason) = contains_credential_material(full_text) {
            return Err(LibraryError::Forbidden(format!(
                "artifact blocked by live secret scanner ({reason})"
            )));
        }

        let text_bytes = full_text.as_bytes();
        let live_sha = sha256_hex(text_bytes);
        let total_bytes = text_bytes.len() as u64;
        let max_len = length
            .unwrap_or(DEFAULT_READ_CHUNK_BYTES)
            .clamp(256, MAX_READ_CHUNK_BYTES);

        let start = (offset as usize).min(text_bytes.len());
        let raw_end = (start + max_len).min(text_bytes.len());

        // Adjust to valid UTF-8 char boundaries cleanly.
        let mut adj_start = start;
        while adj_start < text_bytes.len() && !full_text.is_char_boundary(adj_start) {
            adj_start += 1;
        }
        let mut adj_end = raw_end;
        while adj_end > adj_start && !full_text.is_char_boundary(adj_end) {
            adj_end -= 1;
        }
        let slice = &full_text[adj_start..adj_end];
        let has_more = adj_end < text_bytes.len();
        let next_offset = if has_more { Some(adj_end as u64) } else { None };

        Ok(ArtifactSlice {
            artifact_id: id.to_string(),
            root_label,
            campaign,
            title,
            rel_path,
            sha256: live_sha,
            total_bytes,
            offset: adj_start as u64,
            returned_bytes: slice.len(),
            has_more,
            next_offset,
            exposure_status,
            text_is_untrusted_source_material: true,
            content: slice.to_string(),
        })
    }

    async fn call_v3_readonly(&self, tool_name: &str, arguments: Value) -> Result<Value, LibraryError> {
        let Some(ref cfg) = self.v3 else {
            return Err(LibraryError::Upstream("Kammi V3 read-only bridge is not configured".into()));
        };
        if !matches!(
            tool_name,
            "graph_search_nodes"
                | "graph_get_node"
                | "graph_query_pain"
                | "graph_traverse"
                | "graph_stats"
        ) {
            return Err(LibraryError::Forbidden(format!(
                "tool '{tool_name}' is not permitted on the read-only library bridge"
            )));
        }
        let tok = fs::read_to_string(&cfg.token_file)
            .map_err(|e| LibraryError::Upstream(format!("read V3 token file: {e}")))?
            .trim()
            .to_string();
        if tok.is_empty() {
            return Err(LibraryError::Upstream("V3 token file is empty".into()));
        }
        let resp: Value = self
            .http
            .post(&cfg.endpoint)
            .bearer_auth(&tok)
            .json(&json!({
                "jsonrpc": "2.0",
                "id": 1,
                "method": "tools/call",
                "params": { "name": tool_name, "arguments": arguments }
            }))
            .send()
            .await
            .map_err(|e| LibraryError::Upstream(format!("V3 request failed: {e}")))?
            .json()
            .await
            .map_err(|e| LibraryError::Upstream(format!("V3 parse failed: {e}")))?;

        if let Some(err) = resp.get("error") {
            return Err(LibraryError::Upstream(format!("V3 RPC error: {err}")));
        }
        if resp["result"]["isError"].as_bool() == Some(true) {
            let msg = resp["result"]["content"][0]["text"]
                .as_str()
                .unwrap_or("V3 tool error");
            return Err(LibraryError::NotFound(msg.to_string()));
        }
        Ok(resp["result"]["structuredContent"].clone())
    }

    fn sanitize_v3_research_node(&self, node: &Value) -> Value {
        let raw_src = node.get("source_uri").and_then(Value::as_str).unwrap_or("");
        let linked_artifact_id = if raw_src.is_empty() {
            None
        } else {
            self.lookup_artifact_by_rel_or_abs(raw_src)
        };
        let meta = node.get("metadata");
        let record_role = meta
            .and_then(|m| m.get("record_role"))
            .and_then(Value::as_str);
        let execution_authorized = meta
            .and_then(|m| m.get("execution_authorized"))
            .and_then(Value::as_bool);
        let design_disposition = meta
            .and_then(|m| m.get("design_disposition"))
            .and_then(Value::as_str);
        let design_only = record_role == Some("design_commission")
            || execution_authorized == Some(false);
        let mut out = json!({
            "key": node.get("key"),
            "namespace": node.get("namespace"),
            "kind": node.get("kind"),
            "title": node.get("title"),
            "summary": node.get("summary"),
            "authority_status": node.get("authority_status"),
            "tags": node.get("tags"),
            "evidence_sha256": node.get("evidence_sha256"),
            "content_sha256": node.get("content_sha256"),
            "active": node.get("active"),
            "superseded_by": node.get("superseded_by"),
            "metadata": meta,
            "linked_artifact_id": linked_artifact_id,
            "design_only": design_only,
            "created_ms": node.get("created_ms"),
            "updated_ms": node.get("updated_ms"),
        });
        if let Some(obj) = out.as_object_mut() {
            if let Some(role) = record_role {
                obj.insert("record_role".into(), json!(role));
            }
            if let Some(exec_auth) = execution_authorized {
                obj.insert("execution_authorized".into(), json!(exec_auth));
            }
            if let Some(disp) = design_disposition {
                obj.insert("design_disposition".into(), json!(disp));
            }
        }
        out
    }

    pub async fn search_v3_research(
        &self,
        query: &str,
        kind: Option<&str>,
        limit: usize,
    ) -> Result<Vec<Value>, LibraryError> {
        let mut args = json!({
            "namespace": "research",
            "query": query.trim(),
            "active_only": false,
            "limit": limit.clamp(1, 50)
        });
        if let Some(k) = kind.map(str::trim).filter(|s| !s.is_empty()) {
            args["kind"] = Value::String(k.to_string());
        }
        let sc = self.call_v3_readonly("graph_search_nodes", args).await?;
        let mut out = Vec::new();
        if let Some(nodes) = sc.get("nodes").and_then(Value::as_array) {
            for n in nodes {
                if n.get("namespace").and_then(Value::as_str) == Some("research") {
                    out.push(self.sanitize_v3_research_node(n));
                }
            }
        }
        Ok(out)
    }

    pub async fn get_v3_research_record(&self, key: &str) -> Result<Value, LibraryError> {
        let trimmed = key.trim();
        if !trimmed.starts_with("research:") {
            return Err(LibraryError::Forbidden(
                "library_get_record is restricted strictly to the 'research:' namespace; custody records are excluded".into(),
            ));
        }
        let sc = self
            .call_v3_readonly("graph_get_node", json!({ "key": trimmed }))
            .await?;
        if sc.get("namespace").and_then(Value::as_str) != Some("research") {
            return Err(LibraryError::Forbidden(
                "record is outside the approved 'research' namespace".into(),
            ));
        }
        Ok(self.sanitize_v3_research_node(&sc))
    }

    pub async fn find_pain_signals(
        &self,
        query: Option<&str>,
        limit: usize,
    ) -> Result<Vec<Value>, LibraryError> {
        let mut args = json!({ "limit": limit.clamp(1, 50) });
        if let Some(q) = query.map(str::trim).filter(|s| !s.is_empty()) {
            args["query"] = Value::String(q.to_string());
        }
        let sc = self.call_v3_readonly("graph_query_pain", args).await?;
        let mut out = Vec::new();
        if let Some(items) = sc.get("pain_signals").and_then(Value::as_array) {
            for n in items {
                out.push(self.sanitize_v3_research_node(n));
            }
        }
        Ok(out)
    }

    pub async fn trace_research_lineage(
        &self,
        key: &str,
        max_depth: usize,
    ) -> Result<Value, LibraryError> {
        let trimmed = key.trim();
        if !trimmed.starts_with("research:") {
            return Err(LibraryError::Forbidden(
                "library_trace_lineage is restricted strictly to 'research:' nodes".into(),
            ));
        }
        let sc = self
            .call_v3_readonly(
                "graph_traverse",
                json!({
                    "start_key": trimmed,
                    "max_depth": max_depth.clamp(1, 3)
                }),
            )
            .await?;
        let mut safe_hits = Vec::new();
        if let Some(hits) = sc.get("hits").and_then(Value::as_array) {
            for h in hits {
                if let Some(node) = h.get("node") {
                    if node.get("namespace").and_then(Value::as_str) == Some("research") {
                        safe_hits.push(json!({
                            "depth": h.get("depth"),
                            "via_edge": h.get("via_edge"),
                            "node": self.sanitize_v3_research_node(node),
                        }));
                    }
                }
            }
        }
        Ok(json!({
            "start_key": trimmed,
            "count": safe_hits.len(),
            "hits": safe_hits,
            "namespace_scope": "research"
        }))
    }
}

struct IndexedEntry {
    artifact_id: String,
    root_label: String,
    rel_path: String,
    abs_path: String,
    campaign: String,
    title: String,
    ext: String,
    bytes: u64,
    sha256: String,
    mtime_secs: i64,
    content: String,
}

fn init_schema(conn: &Connection) -> Result<(), LibraryError> {
    conn.execute_batch(
        "
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
        PRAGMA busy_timeout = 5000;

        CREATE TABLE IF NOT EXISTS library_artifacts (
            artifact_id TEXT PRIMARY KEY,
            root_label TEXT NOT NULL,
            rel_path TEXT NOT NULL,
            abs_path TEXT NOT NULL,
            campaign TEXT NOT NULL,
            title TEXT NOT NULL,
            ext TEXT NOT NULL,
            bytes INTEGER NOT NULL,
            sha256 TEXT NOT NULL,
            mtime_secs INTEGER NOT NULL,
            exposure_status TEXT NOT NULL,
            indexed_at_utc TEXT NOT NULL
        );

        CREATE INDEX IF NOT EXISTS idx_lib_campaign ON library_artifacts(root_label, campaign);

        CREATE VIRTUAL TABLE IF NOT EXISTS library_fts USING fts5(
            artifact_id UNINDEXED,
            campaign,
            title,
            rel_path,
            content,
            tokenize = 'porter unicode61'
        );
        ",
    )?;
    Ok(())
}

fn flush_batch(
    conn_arc: &Arc<Mutex<Connection>>,
    batch: &mut Vec<IndexedEntry>,
    report: &mut IndexReport,
    changes: Option<&mut Vec<ChangedArtifact>>,
    existing: &HashMap<String, (i64, i64)>,
) -> Result<(), LibraryError> {
    if batch.is_empty() {
        return Ok(());
    }
    if let Some(out) = changes {
        for item in batch.iter() {
            out.push(ChangedArtifact {
                artifact_id: item.artifact_id.clone(),
                root_label: item.root_label.clone(),
                rel_path: item.rel_path.clone(),
                sha256: Some(item.sha256.clone()),
                bytes: item.bytes,
                change: if existing.contains_key(&item.artifact_id) {
                    ChangeKind::Modified
                } else {
                    ChangeKind::Created
                },
            });
        }
    }
    let now_utc = Utc::now().to_rfc3339();
    let mut conn = conn_arc.lock().unwrap();
    let tx = conn.transaction()?;
    for item in batch.iter() {
        tx.execute(
            "INSERT INTO library_artifacts (artifact_id, root_label, rel_path, abs_path, campaign, title, ext, bytes, sha256, mtime_secs, exposure_status, indexed_at_utc)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, 'DEV_OPEN', ?11)
             ON CONFLICT(artifact_id) DO UPDATE SET
                root_label = excluded.root_label,
                rel_path = excluded.rel_path,
                abs_path = excluded.abs_path,
                campaign = excluded.campaign,
                title = excluded.title,
                ext = excluded.ext,
                bytes = excluded.bytes,
                sha256 = excluded.sha256,
                mtime_secs = excluded.mtime_secs,
                indexed_at_utc = excluded.indexed_at_utc",
            params![
                item.artifact_id,
                item.root_label,
                item.rel_path,
                item.abs_path,
                item.campaign,
                item.title,
                item.ext,
                item.bytes as i64,
                item.sha256,
                item.mtime_secs,
                now_utc,
            ],
        )?;
        tx.execute(
            "DELETE FROM library_fts WHERE artifact_id = ?1",
            params![item.artifact_id],
        )?;
        tx.execute(
            "INSERT INTO library_fts (artifact_id, campaign, title, rel_path, content)
             VALUES (?1, ?2, ?3, ?4, ?5)",
            params![
                item.artifact_id,
                item.campaign,
                item.title,
                item.rel_path,
                item.content,
            ],
        )?;
    }
    tx.commit()?;
    report.added_or_updated += batch.len();
    batch.clear();
    Ok(())
}

/// Maximum directory depth (root = 0) the lab walker descends into. A file is therefore admitted
/// only when its root-relative path has at most `MAX_WALK_DEPTH + 1` directory components plus
/// the file name. Targeted (live) admission applies the identical limit.
const MAX_WALK_DEPTH: usize = 7;

/// Why a candidate file was not admitted. Mirrors the `IndexReport` exclusion counters.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum ExclusionKind {
    BlockedPath,
    TooLargeOrExt,
    NonUtf8,
    Credential,
    Symlink,
}

/// Outcome of applying the canonical admission rules to one regular file.
enum Admission {
    /// Same mtime and byte length as the indexed row; nothing to do.
    Unchanged(String),
    /// Admitted with fresh content; must be upserted.
    Indexed(Box<IndexedEntry>),
    /// Rejected by a security, size, format or content rule.
    Excluded(ExclusionKind),
    /// Transient I/O failure (canonicalize/read). The caller may retry.
    Transient(String),
}

fn count_exclusion(report: &mut IndexReport, kind: ExclusionKind) {
    match kind {
        ExclusionKind::BlockedPath => report.excluded_blocked_path += 1,
        ExclusionKind::TooLargeOrExt => report.excluded_too_large_or_ext += 1,
        ExclusionKind::NonUtf8 => report.excluded_non_utf8 += 1,
        ExclusionKind::Credential => report.excluded_credential_pattern += 1,
        ExclusionKind::Symlink => report.excluded_symlink += 1,
    }
}

fn is_priority_json_name(name_lower: &str) -> bool {
    name_lower.contains("manifest")
        || name_lower.contains("closeout")
        || name_lower.contains("summary")
        || name_lower.contains("report")
        || name_lower.contains("result")
        || name_lower.contains("audit")
        || name_lower.contains("receipt")
        || name_lower.contains("registry")
        || name_lower.contains("atlas")
        || name_lower.contains("index")
}

/// The single admission routine shared by the full walker and the live targeted indexer.
///
/// `json_slot_available` is consulted only for non-priority `.json` files; the walker counts
/// siblings as it goes, the targeted indexer counts already-indexed siblings in SQLite.
fn admit_lab_file(
    root_label: &str,
    canon_root: &Path,
    path: &Path,
    meta: &fs::Metadata,
    prev: Option<(i64, i64)>,
    json_slot_available: &mut dyn FnMut() -> bool,
) -> Admission {
    if meta.file_type().is_symlink() {
        return Admission::Excluded(ExclusionKind::Symlink);
    }
    if is_blocked_path(path) {
        return Admission::Excluded(ExclusionKind::BlockedPath);
    }
    let name_lower = path
        .file_name()
        .map(|n| n.to_string_lossy().to_ascii_lowercase())
        .unwrap_or_default();
    let ext = path
        .extension()
        .and_then(|s| s.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    let max_for_ext = if ext == "csv" {
        MAX_CSV_INDEX_BYTES
    } else {
        MAX_INDEXED_FILE_BYTES
    };
    if !ALLOWED_EXTENSIONS.contains(&ext.as_str())
        || BLOCKED_FILENAMES.contains(&name_lower.as_str())
        || meta.len() == 0
        || meta.len() > max_for_ext
    {
        return Admission::Excluded(ExclusionKind::TooLargeOrExt);
    }
    if ext == "json" && !is_priority_json_name(&name_lower) && !json_slot_available() {
        return Admission::Excluded(ExclusionKind::TooLargeOrExt);
    }
    let canon_file = match fs::canonicalize(path) {
        Ok(c) => c,
        Err(e) => return Admission::Transient(format!("canonicalize: {e}")),
    };
    if !canon_file.starts_with(canon_root) {
        return Admission::Excluded(ExclusionKind::Symlink);
    }
    let rel = canon_file
        .strip_prefix(canon_root)
        .unwrap_or(&canon_file)
        .to_string_lossy()
        .replace('\\', "/");
    let artifact_id = make_artifact_id(root_label, &rel);
    let mtime_secs = meta
        .modified()
        .ok()
        .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);
    let bytes = meta.len();

    if let Some((prev_mtime, prev_bytes)) = prev {
        if prev_mtime == mtime_secs && prev_bytes == bytes as i64 {
            return Admission::Unchanged(artifact_id);
        }
    }

    let raw_bytes = match fs::read(&canon_file) {
        Ok(b) => b,
        Err(e) => return Admission::Transient(format!("read: {e}")),
    };
    let Ok(text) = std::str::from_utf8(&raw_bytes) else {
        return Admission::Excluded(ExclusionKind::NonUtf8);
    };
    if text.bytes().any(|b| b == 0) {
        return Admission::Excluded(ExclusionKind::NonUtf8);
    }
    if contains_credential_material(text).is_some() {
        return Admission::Excluded(ExclusionKind::Credential);
    }

    let fts_cap = if ext == "json" {
        MAX_FTS_JSON_BYTES
    } else {
        MAX_FTS_CONTENT_BYTES
    };
    let mut fts_end = text.len().min(fts_cap);
    while fts_end > 0 && !text.is_char_boundary(fts_end) {
        fts_end -= 1;
    }
    let fts_content = text[..fts_end].to_string();

    let campaign = derive_campaign(root_label, &rel);
    let title = derive_title(path, text);
    let sha256 = sha256_hex(&raw_bytes);
    Admission::Indexed(Box::new(IndexedEntry {
        artifact_id,
        root_label: root_label.to_string(),
        rel_path: rel,
        abs_path: canon_file.to_string_lossy().to_string(),
        campaign,
        title,
        ext,
        bytes,
        sha256,
        mtime_secs,
        content: fts_content,
    }))
}

#[allow(clippy::too_many_arguments)]
fn walk_lab_root(
    conn_arc: &Arc<Mutex<Connection>>,
    root_label: &str,
    canon_root: &Path,
    dir: &Path,
    depth: usize,
    existing: &HashMap<String, (i64, i64)>,
    seen_ids: &mut HashSet<String>,
    batch: &mut Vec<IndexedEntry>,
    report: &mut IndexReport,
    mut changes: Option<&mut Vec<ChangedArtifact>>,
) -> Result<(), LibraryError> {
    if depth > MAX_WALK_DEPTH {
        return Ok(());
    }
    let Ok(entries) = fs::read_dir(dir) else {
        return Ok(());
    };
    let mut json_seen_in_dir: usize = 0;
    for entry in entries.flatten() {
        let path = entry.path();
        let Ok(meta) = fs::symlink_metadata(&path) else {
            continue;
        };
        if meta.file_type().is_symlink() {
            report.excluded_symlink += 1;
            continue;
        }
        let name_lower = entry.file_name().to_string_lossy().to_ascii_lowercase();
        if meta.is_dir() {
            if is_blocked_dir_name(&name_lower) {
                report.excluded_blocked_path += 1;
                continue;
            }
            walk_lab_root(
                conn_arc,
                root_label,
                canon_root,
                &path,
                depth + 1,
                existing,
                seen_ids,
                batch,
                report,
                changes.as_deref_mut(),
            )?;
            continue;
        }
        if !meta.is_file() {
            continue;
        }
        let rel_guess = path
            .strip_prefix(canon_root)
            .map(|r| r.to_string_lossy().replace('\\', "/"))
            .unwrap_or_default();
        let prev = existing
            .get(&make_artifact_id(root_label, &rel_guess))
            .copied();
        let mut json_slot = || {
            json_seen_in_dir += 1;
            json_seen_in_dir <= MAX_JSON_FILES_PER_LEAF_DIR
        };
        match admit_lab_file(root_label, canon_root, &path, &meta, prev, &mut json_slot) {
            Admission::Unchanged(id) => {
                seen_ids.insert(id);
                report.unchanged_skipped += 1;
            }
            Admission::Indexed(item) => {
                seen_ids.insert(item.artifact_id.clone());
                batch.push(*item);
                if batch.len() >= 128 {
                    flush_batch(conn_arc, batch, report, changes.as_deref_mut(), existing)?;
                }
            }
            Admission::Excluded(kind) => count_exclusion(report, kind),
            Admission::Transient(_) => {
                // Preserve the previous row rather than deleting it on a transient read error;
                // the next event or reconciliation pass re-reads the file.
                if prev.is_some() {
                    seen_ids.insert(make_artifact_id(root_label, &rel_guess));
                }
            }
        }
    }
    Ok(())
}

pub fn make_artifact_id(root_label: &str, rel_path: &str) -> String {
    let digest = sha256_hex(format!("{root_label}::{rel_path}").as_bytes());
    format!("art_{}", &digest[..16])
}

const PHXDOC_MAGIC: &[u8; 16] = b"PHXDOCPACKV1\0\0\0\0";
const PHXDOC_HEADER_BYTES: usize = 80;

#[derive(Debug, Deserialize)]
struct PhoenixWorkspaceDocJson {
    #[serde(default)]
    entries: Vec<PhoenixWorkspaceEntryJson>,
}

#[derive(Debug, Deserialize)]
struct PhoenixWorkspaceEntryJson {
    id: u64,
    parent: Option<u64>,
    kind: String,
    name: String,
}

#[derive(Clone, Debug)]
struct PhoenixPolicyRow {
    classification: String,
    allow_lab_search: bool,
}

fn normalize_vault_prefix(raw: &str) -> String {
    raw.trim()
        .replace('\\', "/")
        .trim_matches('/')
        .to_ascii_lowercase()
}

fn parse_phxdoc_entry_id_from_path(path: &Path) -> Option<u64> {
    if path.extension().and_then(|e| e.to_str()) != Some("phxdoc") {
        return None;
    }
    let stem = path.file_stem()?.to_str()?;
    u64::from_str_radix(stem, 16).ok()
}

pub fn decode_phxdocpack_utf8(
    raw_bytes: &[u8],
    expected_entry_id: Option<u64>,
) -> Result<&str, LibraryError> {
    if raw_bytes.len() < PHXDOC_HEADER_BYTES {
        return Err(LibraryError::Forbidden("phxdoc header truncated".into()));
    }
    if &raw_bytes[..16] != PHXDOC_MAGIC {
        return Err(LibraryError::Forbidden("invalid phxdoc magic".into()));
    }
    let version = u32::from_le_bytes(raw_bytes[16..20].try_into().unwrap());
    let header_len = u32::from_le_bytes(raw_bytes[20..24].try_into().unwrap()) as usize;
    if version != 1 || header_len != PHXDOC_HEADER_BYTES {
        return Err(LibraryError::Forbidden("unsupported phxdoc header version".into()));
    }
    let entry_id = u64::from_le_bytes(raw_bytes[24..32].try_into().unwrap());
    if let Some(expected) = expected_entry_id {
        if entry_id != expected {
            return Err(LibraryError::Forbidden("phxdoc entry_id mismatch".into()));
        }
    }
    let content_len = u64::from_le_bytes(raw_bytes[40..48].try_into().unwrap()) as usize;
    let payload_end = PHXDOC_HEADER_BYTES
        .checked_add(content_len)
        .ok_or_else(|| LibraryError::Forbidden("phxdoc content length overflow".into()))?;
    if raw_bytes.len() < payload_end {
        return Err(LibraryError::Forbidden("phxdoc payload truncated".into()));
    }
    let body = &raw_bytes[PHXDOC_HEADER_BYTES..payload_end];
    if body.contains(&0) {
        return Err(LibraryError::Forbidden("phxdoc payload contains NUL bytes".into()));
    }
    std::str::from_utf8(body)
        .map_err(|_| LibraryError::Forbidden("phxdoc payload is not valid UTF-8".into()))
}

fn load_phoenix_vault_policies(workspace_dir: &Path) -> HashMap<String, PhoenixPolicyRow> {
    let sqlite_path = workspace_dir.join("workspace-v1.kammi-v2.sqlite");
    if !sqlite_path.is_file() {
        return HashMap::new();
    }
    let Ok(conn) = Connection::open_with_flags(&sqlite_path, OpenFlags::SQLITE_OPEN_READ_ONLY) else {
        return HashMap::new();
    };
    let Ok(mut stmt) = conn.prepare(
        "SELECT folder_prefix, classification, allow_lab_search FROM vault_policies",
    ) else {
        return HashMap::new();
    };
    let Ok(rows) = stmt.query_map([], |r| {
        Ok((
            r.get::<_, String>(0)?,
            r.get::<_, String>(1)?,
            r.get::<_, i64>(2)? != 0,
        ))
    }) else {
        return HashMap::new();
    };
    let mut map = HashMap::new();
    for (prefix, classification, allow_lab_search) in rows.flatten() {
        let norm = normalize_vault_prefix(&prefix);
        if !norm.is_empty() {
            map.insert(
                norm,
                PhoenixPolicyRow {
                    classification: classification.trim().to_ascii_lowercase(),
                    allow_lab_search,
                },
            );
        }
    }
    map
}

/// Walks parent folders from root down to the note's direct parent, returning
/// `(segments_without_workspace_root, deepest_first_policy_candidates)`.
fn phoenix_folder_chain(
    by_id: &HashMap<u64, &PhoenixWorkspaceEntryJson>,
    note: &PhoenixWorkspaceEntryJson,
) -> (Vec<String>, Vec<String>) {
    let mut rev_segments: Vec<String> = Vec::new();
    let mut cur = note.parent;
    let mut guard = 0usize;
    while let Some(pid) = cur {
        guard += 1;
        if guard > 64 {
            break;
        }
        let Some(parent_entry) = by_id.get(&pid) else {
            break;
        };
        rev_segments.push(parent_entry.name.clone());
        cur = parent_entry.parent;
    }
    rev_segments.reverse();
    // Skip synthetic root node ("Phoenix") when building user-facing relative folder prefixes,
    // while still checking both stripped and unstripped prefixes against `vault_policies`.
    let rel_segments: Vec<String> = if rev_segments.len() > 1 {
        rev_segments[1..].to_vec()
    } else {
        rev_segments.clone()
    };
    let mut deepest_first = Vec::new();
    for end in (1..=rel_segments.len()).rev() {
        deepest_first.push(rel_segments[..end].join("/"));
    }
    for end in (1..=rev_segments.len()).rev() {
        let full = rev_segments[..end].join("/");
        if !deepest_first.iter().any(|existing| existing == &full) {
            deepest_first.push(full);
        }
    }
    (rel_segments, deepest_first)
}

fn resolve_phoenix_opt_in_campaign(
    policies: &HashMap<String, PhoenixPolicyRow>,
    folder_segments: &[String],
    candidates_deepest_first: &[String],
) -> Option<String> {
    if folder_segments
        .iter()
        .any(|seg| is_blocked_dir_name(&seg.to_ascii_lowercase()))
    {
        return None;
    }
    for cand in candidates_deepest_first {
        let norm = normalize_vault_prefix(cand);
        if let Some(row) = policies.get(&norm) {
            if row.allow_lab_search && row.classification != "private" {
                return Some(cand.clone());
            }
            // Explicit private/disallowed folder policy blocks inherited parent opt-in.
            return None;
        }
    }
    None
}

fn verify_phoenix_entry_still_opted_in(
    vault: &PhoenixVaultSource,
    entry_id: u64,
) -> Result<(), LibraryError> {
    let Some(workspace_dir) = vault.workspace_manifest.parent() else {
        return Err(LibraryError::Forbidden("invalid phoenix workspace manifest path".into()));
    };
    let manifest_raw = fs::read_to_string(&vault.workspace_manifest)?;
    let doc: PhoenixWorkspaceDocJson = serde_json::from_str(&manifest_raw)
        .map_err(|_| LibraryError::Forbidden("unreadable phoenix workspace manifest".into()))?;
    let by_id: HashMap<u64, &PhoenixWorkspaceEntryJson> =
        doc.entries.iter().map(|e| (e.id, e)).collect();
    let Some(entry) = by_id.get(&entry_id).copied() else {
        return Err(LibraryError::Forbidden("phoenix note entry no longer exists".into()));
    };
    if entry.kind != "note" {
        return Err(LibraryError::Forbidden("phoenix entry is not a note".into()));
    }
    let policies = load_phoenix_vault_policies(workspace_dir);
    let (segments, candidates) = phoenix_folder_chain(&by_id, entry);
    if resolve_phoenix_opt_in_campaign(&policies, &segments, &candidates).is_none() {
        return Err(LibraryError::Forbidden(
            "phoenix vault folder is private or not opted into lab search".into(),
        ));
    }
    Ok(())
}

fn walk_phoenix_vault(
    conn_arc: &Arc<Mutex<Connection>>,
    vault: &PhoenixVaultSource,
    existing: &HashMap<String, (i64, i64)>,
    seen_ids: &mut HashSet<String>,
    batch: &mut Vec<IndexedEntry>,
    report: &mut IndexReport,
    mut changes: Option<&mut Vec<ChangedArtifact>>,
) -> Result<(), LibraryError> {
    if !vault.workspace_manifest.is_file() {
        return Ok(());
    }
    let Some(workspace_dir) = vault.workspace_manifest.parent() else {
        return Ok(());
    };
    let docs_dir = workspace_dir.join("documents-v1");
    if !docs_dir.is_dir() {
        return Ok(());
    }
    let Ok(canon_docs_dir) = fs::canonicalize(&docs_dir) else {
        return Ok(());
    };
    let manifest_bytes = fs::read(&vault.workspace_manifest)?;
    let Ok(doc) = serde_json::from_slice::<PhoenixWorkspaceDocJson>(&manifest_bytes) else {
        return Ok(());
    };
    let policies = load_phoenix_vault_policies(workspace_dir);
    if policies.is_empty() {
        report.roots_scanned.push(vault.label.clone());
        return Ok(());
    }

    report.roots_scanned.push(vault.label.clone());
    let by_id: HashMap<u64, &PhoenixWorkspaceEntryJson> =
        doc.entries.iter().map(|e| (e.id, e)).collect();

    for entry in &doc.entries {
        if entry.kind != "note" {
            continue;
        }
        let (segments, candidates) = phoenix_folder_chain(&by_id, entry);
        let Some(campaign) = resolve_phoenix_opt_in_campaign(&policies, &segments, &candidates)
        else {
            report.excluded_blocked_path += 1;
            continue;
        };

        let doc_path = canon_docs_dir.join(format!("{:016x}.phxdoc", entry.id));
        let Ok(meta) = fs::symlink_metadata(&doc_path) else {
            continue;
        };
        if meta.file_type().is_symlink() || !meta.is_file() {
            report.excluded_symlink += 1;
            continue;
        }
        let Ok(canon_doc) = fs::canonicalize(&doc_path) else {
            continue;
        };
        if !canon_doc.starts_with(&canon_docs_dir) {
            report.excluded_symlink += 1;
            continue;
        }
        if meta.len() > MAX_INDEXED_FILE_BYTES {
            report.excluded_too_large_or_ext += 1;
            continue;
        }

        let folder_rel = if segments.is_empty() {
            "Phoenix".to_string()
        } else {
            segments.join("/")
        };
        let safe_name = entry.name.replace(['\\', '/'], "_");
        let rel_path = format!("{folder_rel}/{safe_name} ({:016x}.phxdoc)", entry.id);
        let artifact_id = make_artifact_id(&vault.label, &rel_path);
        let mtime_secs = meta
            .modified()
            .ok()
            .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
            .map(|d| d.as_secs() as i64)
            .unwrap_or(0);
        let bytes_on_disk = meta.len();

        if let Some(&(prev_mtime, prev_bytes)) = existing.get(&artifact_id) {
            if prev_mtime == mtime_secs && prev_bytes == bytes_on_disk as i64 {
                seen_ids.insert(artifact_id);
                report.unchanged_skipped += 1;
                continue;
            }
        }

        let Ok(raw_bytes) = fs::read(&canon_doc) else {
            continue;
        };
        let Ok(text) = decode_phxdocpack_utf8(&raw_bytes, Some(entry.id)) else {
            report.excluded_non_utf8 += 1;
            continue;
        };
        if contains_credential_material(text).is_some() {
            report.excluded_credential_pattern += 1;
            continue;
        }

        let mut fts_end = text.len().min(MAX_FTS_CONTENT_BYTES);
        while fts_end > 0 && !text.is_char_boundary(fts_end) {
            fts_end -= 1;
        }
        let fts_content = text[..fts_end].to_string();
        let sha256 = sha256_hex(text.as_bytes());
        seen_ids.insert(artifact_id.clone());
        batch.push(IndexedEntry {
            artifact_id,
            root_label: vault.label.clone(),
            rel_path,
            abs_path: canon_doc.to_string_lossy().to_string(),
            campaign,
            title: entry.name.clone(),
            ext: "phxdoc".to_string(),
            bytes: text.len() as u64,
            sha256,
            mtime_secs,
            content: fts_content,
        });
        if batch.len() >= 128 {
            flush_batch(conn_arc, batch, report, changes.as_deref_mut(), existing)?;
        }
    }
    Ok(())
}

pub fn is_blocked_dir_name(name_lower: &str) -> bool {
    if BLOCKED_DIR_EXACT.contains(&name_lower) {
        return true;
    }
    BLOCKED_PATH_TOKENS.iter().any(|tok| name_lower.contains(tok))
}

pub fn is_blocked_path(path: &Path) -> bool {
    for comp in path.components() {
        let seg = comp.as_os_str().to_string_lossy().to_ascii_lowercase();
        if BLOCKED_FILENAMES.contains(&seg.as_str()) || BLOCKED_DIR_EXACT.contains(&seg.as_str()) {
            return true;
        }
        if BLOCKED_PATH_TOKENS.iter().any(|tok| seg.contains(tok)) {
            return true;
        }
    }
    false
}

/// Scans UTF-8 content for credential, private-key, or secret-token patterns.
pub fn contains_credential_material(text: &str) -> Option<&'static str> {
    if text.contains("-----BEGIN ") && text.contains("PRIVATE KEY-----") {
        return Some("pem_private_key");
    }
    for prefix in [
        "sk-proj-",
        "sk-ant-",
        "ghp_",
        "gho_",
        "glpat-",
        "AIzaSy",
        "kltok_",
        "klat_",
        "klrt_",
        "klpin_",
        "xoxb-",
        "xoxp-",
        "AKIA",
    ] {
        if let Some(pos) = text.find(prefix) {
            let tail = &text[pos + prefix.len()..];
            let token_len = tail
                .bytes()
                .take_while(|b| b.is_ascii_alphanumeric() || *b == b'_' || *b == b'-')
                .count();
            if token_len >= 16 {
                return Some("known_token_prefix");
            }
        }
    }

    // Fast-path check: only run line-by-line lowercase scan if any secret indicator byte sequence could exist.
    let might_have_bearer = text.contains("Bearer ");
    let lower_scan_needed = might_have_bearer
        || text.contains("token")
        || text.contains("TOKEN")
        || text.contains("secret")
        || text.contains("SECRET")
        || text.contains("password")
        || text.contains("PASSWORD")
        || text.contains("api_key")
        || text.contains("API_KEY")
        || text.contains("private_key")
        || text.contains("PRIVATE_KEY")
        || text.contains("siteBearer")
        || text.contains("relayKey")
        || text.contains("owner_pin");
    if !lower_scan_needed {
        return None;
    }

    // Check line-by-line for Bearer headers or secret JSON/TOML/ENV assignments.
    for line in text.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        if might_have_bearer {
            if let Some(idx) = trimmed.find("Bearer ") {
                let cand: String = trimmed[idx + 7..]
                    .chars()
                    .take_while(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-' | '+' | '/' | '='))
                    .collect();
                if is_real_secret_value(&cand) && cand.len() >= 24 {
                    return Some("bearer_token");
                }
            }
        }
        if !trimmed.contains(':') && !trimmed.contains('=') {
            continue;
        }
        let lower = trimmed.to_ascii_lowercase();
        for key in [
            "custody_token",
            "scorer_token",
            "worker_token",
            "reader_token",
            "client_secret",
            "access_token",
            "refresh_token",
            "api_key",
            "private_key",
            "sitebearer",
            "relaykey",
            "qps_relay_key",
            "owner_pin",
            "password",
        ] {
            if let Some(pos) = lower.find(key) {
                let after = &trimmed[pos + key.len()..];
                if let Some(val) = extract_assigned_value(after) {
                    if is_real_secret_value(&val) && val.len() >= 16 {
                        return Some("assigned_secret_field");
                    }
                }
            }
        }
    }
    None
}

fn extract_assigned_value(after_key: &str) -> Option<String> {
    let rest = after_key.trim_start_matches(['"', '\'', ' ', '\t']);
    let rest = rest.strip_prefix(':').or_else(|| rest.strip_prefix('='))?;
    let rest = rest.trim_start();
    if let Some(quoted) = rest.strip_prefix('"') {
        let end = quoted.find('"')?;
        return Some(quoted[..end].to_string());
    }
    if let Some(quoted) = rest.strip_prefix('\'') {
        let end = quoted.find('\'')?;
        return Some(quoted[..end].to_string());
    }
    let bare: String = rest
        .chars()
        .take_while(|c| !c.is_whitespace() && !matches!(c, ',' | ';' | '}' | ']'))
        .collect();
    if bare.is_empty() { None } else { Some(bare) }
}

fn is_real_secret_value(val: &str) -> bool {
    let lower = val.to_ascii_lowercase();
    if lower.contains("redacted")
        || lower.contains("placeholder")
        || lower.contains("example")
        || lower.contains("your_")
        || lower.contains("dummy")
        || lower.contains("omitted")
        || lower.starts_with('<')
        || lower.starts_with('$')
        || lower.starts_with('%')
        || lower.contains('\\')
        || lower.contains('/')
        || lower.ends_with(".token")
        || lower.ends_with(".json")
        || lower.ends_with(".txt")
        || lower.ends_with(".pin")
    {
        return false;
    }
    // Reject obvious repeated-character test vectors like "aaaaaaaaaaaa..." or "00000000..."
    let unique_chars: HashSet<u8> = val.bytes().collect();
    unique_chars.len() >= 6
}

fn derive_campaign(root_label: &str, rel_path: &str) -> String {
    match rel_path.split('/').next() {
        Some(first) if rel_path.contains('/') && !first.is_empty() => first.to_string(),
        _ => root_label.to_string(),
    }
}

fn derive_title(path: &Path, text: &str) -> String {
    for line in text.lines().take(20) {
        let t = line.trim();
        if let Some(h) = t.strip_prefix("# ") {
            let clean = h.trim();
            if !clean.is_empty() {
                return clean.chars().take(120).collect();
            }
        }
    }
    path.file_name()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "artifact".into())
}

pub fn sanitize_fts_query(raw: &str) -> Result<String, LibraryError> {
    let mut terms = Vec::new();
    for piece in raw.split(|c: char| !c.is_alphanumeric() && c != '_') {
        let t = piece.trim();
        if !t.is_empty() {
            terms.push(format!("\"{}\"", t.replace('"', "")));
        }
    }
    if terms.is_empty() {
        return Err(LibraryError::InvalidInput(
            "query must contain at least one alphanumeric search term".into(),
        ));
    }
    Ok(terms.join(" AND "))
}

fn row_to_artifact_hit(r: &rusqlite::Row<'_>) -> rusqlite::Result<ArtifactHit> {
    Ok(ArtifactHit {
        artifact_id: r.get(0)?,
        root_label: r.get(1)?,
        campaign: r.get(2)?,
        title: r.get(3)?,
        rel_path: r.get(4)?,
        ext: r.get(5)?,
        bytes: r.get::<_, i64>(6)? as u64,
        sha256: r.get(7)?,
        exposure_status: r.get(8)?,
        snippet: r.get(9)?,
        score: r.get(10)?,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn registered_references_only_resolve_live_allowlisted_files() {
        let tmp = tempfile::tempdir().unwrap();
        let docs = tmp.path().join("docs");
        let experiments = tmp.path().join("experiments");
        fs::create_dir_all(&docs).unwrap();
        fs::create_dir_all(&experiments).unwrap();
        let report = experiments.join("a # report.md");
        fs::write(&report, "synthetic").unwrap();
        let lib = LabLibrary::open_in_memory(
            vec![
                LibraryRoot { label: "docs".into(), path: docs },
                LibraryRoot { label: "experiments".into(), path: experiments },
            ],
            None,
        ).unwrap();
        for uri in [
            "repo:experiments/a # report.md".into(),
            "experiments/a # report.md".into(),
            "a # report.md".into(),
            format!("local-path:{}", report.display()),
            reqwest::Url::from_file_path(&report).unwrap().to_string(),
        ] {
            assert_eq!(lib.resolve_registered_uri(&uri), Some(report.clone()), "{uri}");
        }
        for uri in [
            "git:abc:experiments/a.md", "kammi-worker:research:run",
            "https://example.com/a.md", "repo:experiments/../outside.md",
            "repo:experiments/secrets/a.md", "local-path:relative.md",
            "file://server/share/a.md",
        ] {
            assert!(lib.resolve_registered_uri(uri).is_none(), "{uri}");
        }
    }

    #[test]
    fn indexes_safe_lab_artifacts_and_blocks_secrets_and_sealed_dirs() {
        let tmp = tempfile::tempdir().unwrap();
        let exp_dir = tmp.path().join("experiments");
        let safe_dir = exp_dir.join("bank-07-p0");
        let sealed_dir = exp_dir.join("jev-l1-stage-b-prep");
        let r3_dir = exp_dir.join("jev-v08q-r3-selectivity");
        let sec_dir = exp_dir.join("secrets");
        fs::create_dir_all(&safe_dir).unwrap();
        fs::create_dir_all(&sealed_dir).unwrap();
        fs::create_dir_all(&r3_dir).unwrap();
        fs::create_dir_all(&sec_dir).unwrap();

        fs::write(
            safe_dir.join("closeout.md"),
            "# BANK-07-P0 Interference Atlas\nGate C was NO-GO with evidence_sha256 32455ad7ec495b05aff938c3009fb7f10c964971b37d5997e866cecdc147acfd.",
        )
        .unwrap();
        fs::write(
            safe_dir.join("leaked-cred.json"),
            r#"{"custody_token": "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789"}"#,
        )
        .unwrap();
        fs::write(sealed_dir.join("labels.json"), r#"{"sealed_label": 1}"#).unwrap();
        fs::write(r3_dir.join("eval.md"), "# R3 Selectivity").unwrap();
        fs::write(sec_dir.join("notes.txt"), "top secret").unwrap();

        let lib = LabLibrary::open_in_memory(
            vec![LibraryRoot {
                label: "experiments".into(),
                path: exp_dir,
            }],
            None,
        )
        .unwrap();
        let rep = lib.rebuild_index().unwrap();
        assert_eq!(rep.total_indexed_files, 1);
        assert_eq!(rep.excluded_credential_pattern, 1);
        assert!(rep.excluded_blocked_path >= 3);

        let hits = lib.search_artifacts("bank-07-p0 Gate C", None, 10).unwrap();
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].campaign, "bank-07-p0");

        // Sealed & credential terms return zero hits
        assert!(lib.search_artifacts("sealed_label", None, 10).unwrap().is_empty());
        assert!(lib.search_artifacts("AbCdEfGhIjKlMnOpQrStUvWxYz0123456789", None, 10).unwrap().is_empty());

        let slice = lib.read_artifact_slice(&hits[0].artifact_id, 0, Some(256)).unwrap();
        assert!(slice.content.contains("BANK-07-P0"));
        assert!(slice.text_is_untrusted_source_material);
    }

    #[test]
    fn secret_scanner_distinguishes_real_tokens_from_hashes_and_paths() {
        assert!(contains_credential_material(r#"{"evidence_sha256": "32455ad7ec495b05aff938c3009fb7f10c964971b37d5997e866cecdc147acfd"}"#).is_none());
        assert!(contains_credential_material(r#"--token-file C:\Users\shuga\AppData\Local\KammiV3\worker.token"#).is_none());
        assert!(contains_credential_material(r#"Authorization: Bearer <REDACTED_TOKEN_PLACEHOLDER>"#).is_none());
        assert!(contains_credential_material("-----BEGIN RSA PRIVATE KEY-----\nMIIEowIBAAKCAQEA...\n-----END RSA PRIVATE KEY-----").is_some());
        assert!(contains_credential_material("Authorization: Bearer kltok_9f8e7d6c5b4a3210fedcba9876543210").is_some());
    }

    #[test]
    fn sanitize_v3_research_node_marks_design_only_commissions() {
        let lib = LabLibrary::open_in_memory(vec![], None).unwrap();
        let node = json!({
            "key": "research:genesis-gen-00-design-commission",
            "namespace": "research",
            "kind": "note",
            "title": "GEN-00 Design Commission",
            "summary": "Design-only protocol.",
            "authority_status": "proposed",
            "tags": ["design-only"],
            "metadata": {
                "record_role": "design_commission",
                "design_disposition": "GEN_00_BASELINE_ATLAS_DESIGNED_READY_FOR_OWNER_REVIEW",
                "execution_authorized": false
            }
        });
        let sanitized = lib.sanitize_v3_research_node(&node);
        assert_eq!(sanitized["design_only"], true);
        assert_eq!(sanitized["execution_authorized"], false);
        assert_eq!(sanitized["record_role"], "design_commission");
        assert_eq!(
            sanitized["design_disposition"],
            "GEN_00_BASELINE_ATLAS_DESIGNED_READY_FOR_OWNER_REVIEW"
        );
    }

    fn lab_with_root(dir: &Path) -> LabLibrary {
        LabLibrary::open_in_memory(
            vec![LibraryRoot {
                label: "experiments".into(),
                path: dir.to_path_buf(),
            }],
            None,
        )
        .unwrap()
    }

    fn ids_of(lib: &LabLibrary, q: &str) -> Vec<String> {
        lib.search_artifacts(q, None, 50)
            .unwrap()
            .into_iter()
            .map(|h| h.rel_path)
            .collect()
    }

    #[test]
    fn targeted_changes_cover_create_modify_delete_rename_and_exclusion() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().join("experiments");
        let camp = root.join("live-camp");
        fs::create_dir_all(&camp).unwrap();
        let lib = lab_with_root(&root);
        assert_eq!(lib.rebuild_index().unwrap().total_indexed_files, 0);

        // create
        let a = camp.join("report.md");
        fs::write(&a, "# Live Report\nquokkaalpha first draft").unwrap();
        let rep = lib.apply_path_changes(std::slice::from_ref(&a)).unwrap();
        assert_eq!(rep.changes.len(), 1);
        assert_eq!(rep.changes[0].1.change, ChangeKind::Created);
        assert_eq!(ids_of(&lib, "quokkaalpha"), vec!["live-camp/report.md"]);

        // unchanged re-apply is a no-op
        let rep = lib.apply_path_changes(std::slice::from_ref(&a)).unwrap();
        assert!(rep.changes.is_empty());
        assert_eq!(rep.unchanged, 1);

        // modify (size change defeats the mtime+size fast path deterministically)
        fs::write(&a, "# Live Report\nquokkabeta revised with more words").unwrap();
        let rep = lib.apply_path_changes(std::slice::from_ref(&a)).unwrap();
        assert_eq!(rep.changes[0].1.change, ChangeKind::Modified);
        assert!(ids_of(&lib, "quokkaalpha").is_empty());
        assert_eq!(ids_of(&lib, "quokkabeta").len(), 1);

        // file rename: old path removed, new path created
        let b = camp.join("renamed.md");
        fs::rename(&a, &b).unwrap();
        let rep = lib.apply_path_changes(&[a.clone(), b.clone()]).unwrap();
        let kinds: Vec<ChangeKind> = rep.changes.iter().map(|c| c.1.change).collect();
        assert_eq!(kinds, vec![ChangeKind::Removed, ChangeKind::Created]);
        assert_eq!(ids_of(&lib, "quokkabeta"), vec!["live-camp/renamed.md"]);

        // content turning into a credential removes the row without exposing it
        fs::write(&b, r#"worker_token = "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789""#).unwrap();
        let rep = lib.apply_path_changes(std::slice::from_ref(&b)).unwrap();
        assert_eq!(rep.excluded, 1);
        assert_eq!(rep.changes[0].1.change, ChangeKind::Removed);
        assert_eq!(lib.stats().unwrap().0, 0);

        // directory rename: everything beneath the old name is removed, new subtree indexed
        let sub = camp.join("phase-1");
        fs::create_dir_all(&sub).unwrap();
        fs::write(sub.join("one.md"), "# One\nwombatgamma one").unwrap();
        fs::write(sub.join("two.txt"), "wombatgamma two").unwrap();
        lib.apply_path_changes(std::slice::from_ref(&sub)).unwrap();
        assert_eq!(ids_of(&lib, "wombatgamma").len(), 2);
        let sub2 = camp.join("phase-2");
        fs::rename(&sub, &sub2).unwrap();
        lib.apply_path_changes(&[sub.clone(), sub2.clone()]).unwrap();
        let mut got = ids_of(&lib, "wombatgamma");
        got.sort();
        assert_eq!(got, vec!["live-camp/phase-2/one.md", "live-camp/phase-2/two.txt"]);

        // directory delete
        fs::remove_dir_all(&sub2).unwrap();
        lib.apply_path_changes(std::slice::from_ref(&sub2)).unwrap();
        assert!(ids_of(&lib, "wombatgamma").is_empty());

        // blocked and out-of-root paths are never admitted
        let sealed = camp.join("sealed-panel");
        fs::create_dir_all(&sealed).unwrap();
        fs::write(sealed.join("labels.md"), "numbatdelta sealed").unwrap();
        let outside = tmp.path().join("elsewhere.md");
        fs::write(&outside, "numbatdelta outside").unwrap();
        let rep = lib
            .apply_path_changes(&[sealed.join("labels.md"), outside.clone()])
            .unwrap();
        assert_eq!(rep.ignored_outside_roots, 1);
        assert!(ids_of(&lib, "numbatdelta").is_empty());

        // a full reconcile agrees with the targeted state
        let (_, corrections) = lib.rebuild_index_detailed().unwrap();
        assert!(corrections.is_empty(), "targeted maintenance diverged: {corrections:?}");
    }

    #[test]
    fn reconcile_reports_missed_changes_and_event_filter_is_io_free_and_strict() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().join("experiments");
        fs::create_dir_all(root.join("c1")).unwrap();
        let lib = lab_with_root(&root);
        fs::write(root.join("c1").join("missed.md"), "# Missed\nkiwiepsilon").unwrap();
        let (rep, changes) = lib.rebuild_index_detailed().unwrap();
        assert_eq!(rep.total_indexed_files, 1);
        assert_eq!(changes.len(), 1);
        assert_eq!(changes[0].change, ChangeKind::Created);

        assert!(matches!(
            lib.classify_event_path(&root.join("c1").join("x.md")),
            Some(EventTarget::LabPath { .. })
        ));
        assert!(lib.classify_event_path(&root.join("c1").join("x.rs")).is_none());
        assert!(lib
            .classify_event_path(&root.join("c1").join("target").join("x.md"))
            .is_none());
        assert!(lib
            .classify_event_path(&root.join("secrets").join("x.md"))
            .is_none());
        assert!(lib.classify_event_path(&tmp.path().join("x.md")).is_none());
        // extensionless paths may be directories and are kept for the stat-based processor
        assert!(lib.classify_event_path(&root.join("c1").join("newdir")).is_some());
    }

    #[test]
    fn targeted_json_cap_and_depth_match_the_walker() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().join("experiments");
        let shard_dir = root.join("c2").join("shards-x");
        fs::create_dir_all(&shard_dir).unwrap();
        for i in 0..(MAX_JSON_FILES_PER_LEAF_DIR + 5) {
            fs::write(shard_dir.join(format!("s{i:03}.json")), format!("{{\"v\": {i}}}")).unwrap();
        }
        let lib = lab_with_root(&root);
        let full = lib.rebuild_index().unwrap().total_indexed_files;
        assert_eq!(full, MAX_JSON_FILES_PER_LEAF_DIR);
        let extra = shard_dir.join("s999.json");
        fs::write(&extra, "{\"v\": 999}").unwrap();
        lib.apply_path_changes(std::slice::from_ref(&extra)).unwrap();
        assert_eq!(lib.stats().unwrap().0, MAX_JSON_FILES_PER_LEAF_DIR);
        let prio = shard_dir.join("run-summary.json");
        fs::write(&prio, "{\"summary\": true}").unwrap();
        lib.apply_path_changes(std::slice::from_ref(&prio)).unwrap();
        assert_eq!(lib.stats().unwrap().0, MAX_JSON_FILES_PER_LEAF_DIR + 1);

        let mut deep = root.join("c3");
        for d in 0..9 {
            deep = deep.join(format!("d{d}"));
        }
        fs::create_dir_all(&deep).unwrap();
        let too_deep = deep.join("deep.md");
        fs::write(&too_deep, "# Deep\nbilbyzeta").unwrap();
        lib.apply_path_changes(std::slice::from_ref(&too_deep)).unwrap();
        assert!(ids_of(&lib, "bilbyzeta").is_empty());
        lib.rebuild_index().unwrap();
        assert!(ids_of(&lib, "bilbyzeta").is_empty());
    }

    #[test]
    fn vault_events_ignore_reader_side_sqlite_files() {
        let tmp = tempfile::tempdir().unwrap();
        let ws = tmp.path().join("ws");
        fs::create_dir_all(ws.join("documents-v1")).unwrap();
        let manifest = ws.join("workspace-v1.json");
        fs::write(&manifest, "{\"entries\":[]}").unwrap();
        let lib = LabLibrary::open_in_memory(vec![], None)
            .unwrap()
            .with_phoenix_vaults(vec![PhoenixVaultSource {
                label: "phoenix".into(),
                workspace_manifest: manifest.clone(),
            }]);
        let vault = |p: &Path| matches!(lib.classify_event_path(p), Some(EventTarget::PhoenixVault { .. }));
        assert!(vault(&manifest));
        assert!(vault(&ws.join("workspace-v1.kammi-v2.sqlite")));
        assert!(vault(&ws.join("workspace-v1.kammi-v2.sqlite-wal")));
        assert!(vault(&ws.join("documents-v1").join("0000000000000005.phxdoc")));
        assert!(vault(&ws.join("documents-v1")));
        // written by every reader (including our own rescan): must never trigger a rescan
        assert!(lib.classify_event_path(&ws.join("workspace-v1.kammi-v2.sqlite-shm")).is_none());
        assert!(lib.classify_event_path(&ws.join("autosave.tmp")).is_none());
        assert!(lib.classify_event_path(&ws.join("documents-v1").join("x.tmp")).is_none());
    }

    fn make_test_phxdoc_bytes(entry_id: u64, body: &str) -> Vec<u8> {
        let mut out = Vec::with_capacity(80 + body.len());
        out.extend_from_slice(PHXDOC_MAGIC);
        out.extend_from_slice(&1u32.to_le_bytes());
        out.extend_from_slice(&(PHXDOC_HEADER_BYTES as u32).to_le_bytes());
        out.extend_from_slice(&entry_id.to_le_bytes());
        out.extend_from_slice(&1u64.to_le_bytes()); // revision
        out.extend_from_slice(&(body.len() as u64).to_le_bytes());
        out.extend_from_slice(&[0xAAu8; 32]); // digest placeholder (unused by library decoder)
        out.extend_from_slice(body.as_bytes());
        out
    }

    #[test]
    fn phoenix_vault_projects_only_opted_in_research_folders_and_revokes_live() {
        let tmp = tempfile::tempdir().unwrap();
        let docs_dir = tmp.path().join("documents-v1");
        fs::create_dir_all(&docs_dir).unwrap();

        let manifest = json!({
            "format": "phoenix.native.workspace/v1",
            "revision": 1,
            "next_id": 7,
            "active_entry": 3,
            "entries": [
                { "id": 1, "parent": null, "kind": "folder", "name": "Phoenix" },
                { "id": 2, "parent": 1, "kind": "folder", "name": "Notes" },
                { "id": 3, "parent": 2, "kind": "note", "name": "Creative Draft" },
                { "id": 4, "parent": 1, "kind": "folder", "name": "Research" },
                { "id": 5, "parent": 4, "kind": "note", "name": "Graph Manifold Notes" },
                { "id": 6, "parent": 4, "kind": "note", "name": "Accidental Secret" }
            ]
        });
        let manifest_path = tmp.path().join("workspace-v1.json");
        fs::write(&manifest_path, serde_json::to_string_pretty(&manifest).unwrap()).unwrap();

        fs::write(
            docs_dir.join(format!("{:016x}.phxdoc", 3u64)),
            make_test_phxdoc_bytes(3, "PRIVATE CREATIVE PROSE DO NOT EXPOSE Quicksilver99"),
        )
        .unwrap();
        fs::write(
            docs_dir.join(format!("{:016x}.phxdoc", 5u64)),
            make_test_phxdoc_bytes(5, "# Native WGPU Research\nOrthogonal manifold switch target 60fps"),
        )
        .unwrap();
        fs::write(
            docs_dir.join(format!("{:016x}.phxdoc", 6u64)),
            make_test_phxdoc_bytes(6, "worker_token = \"AbCdEfGhIjKlMnOpQrStUvWxYz0123456789\""),
        )
        .unwrap();

        let sqlite_path = tmp.path().join("workspace-v1.kammi-v2.sqlite");
        {
            let conn = Connection::open(&sqlite_path).unwrap();
            conn.execute_batch(
                "CREATE TABLE vault_policies (
                    folder_prefix TEXT PRIMARY KEY,
                    classification TEXT NOT NULL,
                    allow_lab_search INTEGER NOT NULL,
                    allow_remote_projection INTEGER NOT NULL,
                    updated_at_ms INTEGER NOT NULL
                );",
            )
            .unwrap();
            conn.execute(
                "INSERT INTO vault_policies VALUES ('Research', 'research', 1, 0, 100)",
                [],
            )
            .unwrap();
        }

        let lib = LabLibrary::open_in_memory(vec![], None)
            .unwrap()
            .with_phoenix_vaults(vec![PhoenixVaultSource {
                label: "phoenix".into(),
                workspace_manifest: manifest_path.clone(),
            }]);

        let rep = lib.rebuild_index().unwrap();
        assert_eq!(rep.total_indexed_files, 1);
        assert_eq!(rep.excluded_credential_pattern, 1);

        // Creative note must never appear
        assert!(lib
            .search_artifacts_by_root("Quicksilver99", None, None, 10)
            .unwrap()
            .is_empty());

        // Opted-in Research note must appear under root_label "phoenix"
        let hits = lib
            .search_artifacts_by_root("Orthogonal manifold", None, Some("phoenix"), 10)
            .unwrap();
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].root_label, "phoenix");
        assert_eq!(hits[0].title, "Graph Manifold Notes");

        let slice = lib
            .read_artifact_slice(&hits[0].artifact_id, 0, Some(256))
            .unwrap();
        assert!(slice.content.starts_with("# Native WGPU Research"));
        assert!(!slice.content.contains("PHXDOCPACKV1"));

        // Revoke opt-in live: subsequent read must be rejected immediately even before re-index
        {
            let conn = Connection::open(&sqlite_path).unwrap();
            conn.execute(
                "UPDATE vault_policies SET allow_lab_search = 0 WHERE folder_prefix = 'Research'",
                [],
            )
            .unwrap();
        }
        let err = lib
            .read_artifact_slice(&hits[0].artifact_id, 0, Some(256))
            .unwrap_err();
        assert!(matches!(err, LibraryError::Forbidden(_)));
    }
}
