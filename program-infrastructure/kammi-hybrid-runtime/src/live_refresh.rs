//! Live operational-generation refresh for the Kammi Live Library.
//!
//! This is the `publish-ops-generation` lifecycle packaged as a library call so the permanent
//! Kammi Link gateway can run it in-process:
//!
//! 1. fail-closed revocation load from the operational store;
//! 2. authorized corpus snapshot from the Library SQLite catalog (same `AccessPolicy` as ops);
//! 3. B3 revision repair;
//! 4. FOB-01 embedding reuse from verified generations (CURRENT, PREVIOUS, bootstrap dirs);
//! 5. staging build, BLAKE3/SHA-256 manifest, atomic rename and CURRENT/PREVIOUS pointer swap.
//!
//! It never writes outside the configured operational store, never modifies an existing
//! generation, and prunes only generations it created itself (`live-` prefix) that are neither
//! CURRENT nor PREVIOUS. Reference generations (FOB-01 `gen-*`, P4, B-series) are immutable here.

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, Context, Result};
use chrono::Utc;
use kammi_embed::PhoenixEmbedder;
use serde::{Deserialize, Serialize};

use crate::b3_intelligence::apply_b3_revision_repair;
use crate::corpus::{build_snapshot_from_sqlite, sha256_hex, AuthorizedCorpusSnapshot};
use crate::embed_lifecycle::{EmbeddingContract, ReusePool};
use crate::generation::GenerationStore;
use crate::policy::{AccessPolicy, RevocationList, ACCESS_POLICY_REVISION};

pub const LIVE_GENERATION_PREFIX: &str = "live-";
pub const LIVE_STATE_FILE: &str = "LIVE_STATE.json";
const SPANS_PHXE1: &str = "gemma300_q4.spans.phxe1";

#[derive(Clone, Debug)]
pub struct LiveRefreshConfig {
    /// Library catalog (`library_index.sqlite`), opened read-only.
    pub sqlite_path: PathBuf,
    /// Repository root used by the access policy's inside-repo check.
    pub repo_root: PathBuf,
    /// Operational generation store (the one the gateway serves from).
    pub store_dir: PathBuf,
    /// Additional verified generation directories used only as read-only embedding reuse
    /// sources (for example the FOB-01 P4 reference generation).
    pub bootstrap_generation_dirs: Vec<PathBuf>,
    /// Number of superseded `live-` generations retained in addition to CURRENT and PREVIOUS.
    pub keep_live_generations: usize,
    /// Qualification hook: abort after staging, before publication.
    pub simulate_interrupt_before_publish: bool,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct LiveRefreshReport {
    /// `PUBLISHED`, `NO_SEMANTIC_CHANGE`.
    pub status: String,
    pub generation_id: Option<String>,
    pub previous_generation_id: Option<String>,
    pub source_fingerprint: String,
    pub manifest_sha256: Option<String>,
    pub sqlite_rows_scanned: usize,
    pub document_count: usize,
    pub span_count: usize,
    pub reused_spans: usize,
    pub newly_embedded_spans: usize,
    pub reuse_vectors_loaded: usize,
    pub snapshot_ms: f64,
    pub build_ms: f64,
    pub total_ms: f64,
    pub generation_disk_bytes: u64,
    pub included_artifact_ids: Vec<String>,
    pub cleaned_staging_dirs: Vec<String>,
    pub pruned_generations: Vec<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct LiveState {
    schema: String,
    generation_id: String,
    source_fingerprint: String,
    updated_utc: String,
}

/// Content fingerprint of what the hybrid generation would be built from. Two snapshots with
/// the same fingerprint produce the same spans, so republishing would only churn generations.
pub fn snapshot_fingerprint(
    snap: &AuthorizedCorpusSnapshot,
    contract: &EmbeddingContract,
) -> String {
    let mut rows: Vec<String> = snap
        .documents
        .iter()
        .map(|d| {
            format!(
                "{}\u{1f}{}\u{1f}{}\u{1f}{}",
                d.source_uri,
                d.source_sha256,
                d.artifact_id.as_deref().unwrap_or(""),
                d.alias_uris.join("\u{1e}")
            )
        })
        .collect();
    rows.sort();
    let mut material = format!(
        "kammi-live-library.snapshot-fingerprint.v1\n{}\n{}\n{}\n{}\n{}\n",
        snap.policy_revision,
        snap.ast_chunker_version,
        contract.model_identity,
        contract.model_onnx_sha256,
        snap.spans.len()
    );
    for r in rows {
        material.push_str(&r);
        material.push('\n');
    }
    sha256_hex(material.as_bytes())
}

fn write_json_atomic<T: Serialize>(path: &Path, val: &T) -> Result<()> {
    let tmp = path.with_extension(format!("tmp.{}", std::process::id()));
    fs::write(&tmp, serde_json::to_vec_pretty(val)?)?;
    if path.exists() {
        fs::remove_file(path)?;
    }
    fs::rename(&tmp, path)?;
    Ok(())
}

fn read_live_state(store_dir: &Path) -> Option<LiveState> {
    let raw = fs::read(store_dir.join(LIVE_STATE_FILE)).ok()?;
    serde_json::from_slice(&raw).ok()
}

/// Fingerprint of an already-published generation, computed from its own corpus snapshot.
fn fingerprint_of_generation(gen_dir: &Path, contract: &EmbeddingContract) -> Option<String> {
    let raw = fs::read(gen_dir.join("corpus_snapshot.json")).ok()?;
    let snap: AuthorizedCorpusSnapshot = serde_json::from_slice(&raw).ok()?;
    let manifest: serde_json::Value =
        serde_json::from_slice(&fs::read(gen_dir.join("manifest.json")).ok()?).ok()?;
    let gen_contract: EmbeddingContract =
        serde_json::from_value(manifest.get("embedding_contract")?.clone()).ok()?;
    if &gen_contract != contract {
        return None;
    }
    Some(snapshot_fingerprint(&snap, contract))
}

fn fresh_generation_id(store: &GenerationStore) -> String {
    let base = format!(
        "{LIVE_GENERATION_PREFIX}{}",
        Utc::now().format("%Y%m%dT%H%M%S%3fZ")
    );
    let mut id = base.clone();
    let mut n = 1;
    while store.generations_dir().join(&id).exists()
        || store
            .generations_dir()
            .join(format!("{id}.staging"))
            .exists()
    {
        id = format!("{base}-{n}");
        n += 1;
    }
    id
}

fn is_plain_dir(p: &Path) -> bool {
    fs::symlink_metadata(p)
        .map(|m| m.is_dir() && !m.file_type().is_symlink())
        .unwrap_or(false)
}

/// Removes superseded `live-` generations beyond `keep`, never CURRENT/PREVIOUS, never any
/// generation without the `live-` prefix, and never a link/junction.
pub fn prune_live_generations(store: &GenerationStore, keep: usize) -> Result<Vec<String>> {
    let gdir = store.generations_dir();
    if !gdir.is_dir() {
        return Ok(Vec::new());
    }
    let mut protected = BTreeSet::new();
    if let Ok(Some(p)) = store.read_current_pointer() {
        protected.insert(p.generation_id);
    }
    if let Ok(Some(p)) = store.read_previous_pointer() {
        protected.insert(p.generation_id);
    }
    let mut candidates: Vec<String> = Vec::new();
    for entry in fs::read_dir(&gdir)? {
        let entry = entry?;
        let name = entry.file_name().to_string_lossy().to_string();
        if !name.starts_with(LIVE_GENERATION_PREFIX)
            || name.ends_with(".staging")
            || protected.contains(&name)
            || !is_plain_dir(&entry.path())
        {
            continue;
        }
        candidates.push(name);
    }
    candidates.sort();
    let excess = candidates.len().saturating_sub(keep);
    let mut removed = Vec::new();
    for name in candidates.into_iter().take(excess) {
        let p = gdir.join(&name);
        if is_plain_dir(&p) {
            fs::remove_dir_all(&p).with_context(|| format!("prune {}", p.display()))?;
            removed.push(name);
        }
    }
    Ok(removed)
}

#[cfg(test)]
mod prune_tests {
    use super::*;
    use crate::generation::GenerationPointer;

    fn ptr(id: &str) -> GenerationPointer {
        GenerationPointer {
            schema: "kammi-hybrid-runtime.pointer/v1".into(),
            generation_id: id.into(),
            manifest_sha256: "0".repeat(64),
            policy_revision: ACCESS_POLICY_REVISION.into(),
            updated_utc: "2026-11-29T00:00:00Z".into(),
        }
    }

    #[test]
    fn prune_touches_only_superseded_live_generations() {
        let tmp = tempfile::tempdir().unwrap();
        let store = GenerationStore::new(tmp.path());
        let g = store.generations_dir();
        for name in [
            "gen-0006-ops-c2",
            "live-20261129T000001000Z",
            "live-20261129T000002000Z",
            "live-20261129T000003000Z",
            "live-20261129T000004000Z",
            "live-20261129T000005000Z.staging",
        ] {
            fs::create_dir_all(g.join(name)).unwrap();
        }
        write_json_atomic(&store.current_ptr_path(), &ptr("live-20261129T000004000Z")).unwrap();
        write_json_atomic(&store.previous_ptr_path(), &ptr("live-20261129T000001000Z")).unwrap();
        let removed = prune_live_generations(&store, 1).unwrap();
        assert_eq!(removed, vec!["live-20261129T000002000Z".to_string()]);
        for kept in [
            "gen-0006-ops-c2",
            "live-20261129T000001000Z",
            "live-20261129T000003000Z",
            "live-20261129T000004000Z",
            "live-20261129T000005000Z.staging",
        ] {
            assert!(g.join(kept).is_dir(), "{kept} must survive");
        }
        assert!(prune_live_generations(&store, 1).unwrap().is_empty());
    }
}

/// Builds and atomically publishes a new operational generation when, and only when, the
/// authorized corpus changed. Retrieval keeps serving the previous CURRENT throughout.
pub fn refresh_live_generation(
    cfg: &LiveRefreshConfig,
    contract: &EmbeddingContract,
    embedder: &PhoenixEmbedder,
    model_load_ms: f64,
) -> Result<LiveRefreshReport> {
    let t_total = Instant::now();
    if !cfg.sqlite_path.is_file() {
        bail!("library catalog '{}' not found", cfg.sqlite_path.display());
    }
    fs::create_dir_all(&cfg.store_dir)?;
    let store = GenerationStore::new(&cfg.store_dir);
    let mut report = LiveRefreshReport {
        cleaned_staging_dirs: store.cleanup_stale_staging_dirs()?,
        ..Default::default()
    };

    let ops_policy = AccessPolicy {
        policy_revision: ACCESS_POLICY_REVISION.to_string(),
        exclude_self_experiment: false,
    };
    let revocations = RevocationList::load_or_empty(&store.revocations_path())
        .context("fail-closed revocation policy check before live generation build")?;

    let t_snap = Instant::now();
    let (raw_snap, excl) =
        build_snapshot_from_sqlite(&cfg.sqlite_path, &cfg.repo_root, &ops_policy, &revocations)?;
    let (snap, _rev_audit) = apply_b3_revision_repair(&raw_snap, &BTreeMap::new());
    report.snapshot_ms = t_snap.elapsed().as_secs_f64() * 1000.0;
    report.sqlite_rows_scanned = excl.total_sqlite_rows_scanned;
    report.document_count = snap.documents.len();
    report.span_count = snap.spans.len();
    report.included_artifact_ids = snap
        .documents
        .iter()
        .filter_map(|d| d.artifact_id.clone())
        .collect();
    report.source_fingerprint = snapshot_fingerprint(&snap, contract);

    let current = store.read_current_pointer().ok().flatten();
    report.previous_generation_id = current.as_ref().map(|p| p.generation_id.clone());
    if let Some(cur) = current.as_ref() {
        let cur_fp = match read_live_state(&cfg.store_dir) {
            Some(st) if st.generation_id == cur.generation_id => Some(st.source_fingerprint),
            _ => fingerprint_of_generation(
                &store.generations_dir().join(&cur.generation_id),
                contract,
            ),
        };
        if cur_fp.as_deref() == Some(report.source_fingerprint.as_str()) {
            report.status = "NO_SEMANTIC_CHANGE".into();
            report.generation_id = Some(cur.generation_id.clone());
            report.manifest_sha256 = Some(cur.manifest_sha256.clone());
            report.total_ms = t_total.elapsed().as_secs_f64() * 1000.0;
            return Ok(report);
        }
    }

    // FOB-01 reuse: every verified generation we can see contributes vectors keyed by the exact
    // embedding contract and span input bytes. Sources are opened read-only.
    let mut pool = ReusePool::default();
    let mut sources: Vec<PathBuf> = Vec::new();
    if let Some(cur) = current.as_ref() {
        sources.push(store.generations_dir().join(&cur.generation_id));
    }
    if let Ok(Some(prev)) = store.read_previous_pointer() {
        sources.push(store.generations_dir().join(&prev.generation_id));
    }
    sources.extend(cfg.bootstrap_generation_dirs.iter().cloned());
    for dir in sources {
        if dir.is_dir() {
            if let Ok(n) = pool.insert_from_verified_generation(&dir, contract, SPANS_PHXE1, None) {
                report.reuse_vectors_loaded += n;
            }
        }
    }

    let generation_id = fresh_generation_id(&store);
    let t_build = Instant::now();
    let manifest = store.build_and_publish_generation(
        &generation_id,
        &snap,
        &excl,
        contract,
        Some(embedder),
        model_load_ms,
        &pool,
        cfg.simulate_interrupt_before_publish,
    )?;
    report.build_ms = t_build.elapsed().as_secs_f64() * 1000.0;
    report.status = "PUBLISHED".into();
    report.generation_id = Some(manifest.generation_id.clone());
    report.reused_spans = manifest.embed_lifecycle.reused_spans;
    report.newly_embedded_spans = manifest.embed_lifecycle.newly_embedded_spans;
    report.generation_disk_bytes = manifest.derived_metrics.total_generation_disk_bytes;
    report.manifest_sha256 = store
        .read_current_pointer()
        .ok()
        .flatten()
        .map(|p| p.manifest_sha256);

    write_json_atomic(
        &cfg.store_dir.join(LIVE_STATE_FILE),
        &LiveState {
            schema: "kammi-live-library.live-state/v1".into(),
            generation_id: manifest.generation_id.clone(),
            source_fingerprint: report.source_fingerprint.clone(),
            updated_utc: Utc::now().to_rfc3339(),
        },
    )?;
    report.pruned_generations = prune_live_generations(&store, cfg.keep_live_generations)?;
    report.total_ms = t_total.elapsed().as_secs_f64() * 1000.0;
    Ok(report)
}
