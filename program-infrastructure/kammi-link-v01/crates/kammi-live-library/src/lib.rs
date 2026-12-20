//! Kammi Live Library: a self-maintaining Library lifecycle hosted inside the permanent Kammi
//! Link gateway process.
//!
//! Pipeline (all in-process, no extra daemon, no scripts):
//!
//! ```text
//!  native FS notifications ─┐
//!  V3 registration commits ─┼─► durable coalescing queue ─► debounced targeted indexing ─► SQLite/FTS5
//!  admin notify / restart  ─┘        (SQLite, WAL)                (same admission rules)        │
//!  periodic reconciliation ───────────────────────────────────────► full incremental walk ──────┤
//!                                                                                               ▼
//!                                         batched FOB-01 hybrid refresh ─► staged generation ─► atomic CURRENT swap
//! ```
//!
//! Search freshness is not scientific authority: indexing makes an artifact discoverable; it
//! never verifies, promotes, or admits protected data. Every admission decision is made by the
//! existing `kammi-link-library` rules and the FOB-01 access policy.

pub mod queue;
pub mod sys;
mod watcher;

use std::collections::{HashMap, HashSet};
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use anyhow::Result;
use chrono::{TimeZone, Utc};
use kammi_hybrid_runtime::live_refresh::{
    refresh_live_generation, LiveRefreshConfig, LiveRefreshReport,
};
use kammi_hybrid_runtime::service::LazyHybridRuntime;
use kammi_link_library::{ChangeKind, EventTarget, LabLibrary};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tokio::sync::{mpsc, watch, Notify};
use tokio::task::JoinHandle;

pub use queue::{
    normalize_key, DurableQueue, EnqueueRequest, FreshnessRow, LatencyStats, PendingItem,
};
pub use watcher::TargetStatus;

const ST_RECONCILE_REQUESTED: &str = "reconcile_requested";
const ST_LAST_RECONCILE_MS: &str = "last_reconcile_ms";
const ST_HYBRID_DIRTY_SINCE: &str = "hybrid_dirty_since_ms";
const ST_V3_REVISION: &str = "v3_last_revision";
const ST_V3_WATERMARK: &str = "v3_watermark_updated_ms";
const TELEMETRY_ROTATE_BYTES: u64 = 16 * 1024 * 1024;

/// Live Library tuning. Defaults match the owner-selected configuration:
/// lexical after 2 s of file stability, hybrid batched every 60 s, reconciliation every 15 min.
#[derive(Clone, Debug)]
pub struct LiveLibraryConfig {
    pub queue_db_path: PathBuf,
    pub telemetry_jsonl: PathBuf,
    pub debounce: Duration,
    /// Upper bound on how long continuous rewrites can defer processing of one path.
    pub max_coalesce_wait: Duration,
    pub hybrid_batch_interval: Duration,
    pub reconcile_interval: Duration,
    pub v3_poll_interval: Option<Duration>,
    pub max_paths_per_batch: usize,
    pub max_pending_paths: i64,
    pub event_channel_capacity: usize,
    pub reconcile_on_start: bool,
    pub embedder_idle_unload: Duration,
    pub min_free_disk_bytes: u64,
    pub background_priority: bool,
    pub watcher_retry_interval: Duration,
    pub hybrid_failure_backoff_max: Duration,
}

impl LiveLibraryConfig {
    pub fn with_defaults(data_dir: &Path) -> Self {
        Self {
            queue_db_path: data_dir.join("live_library.sqlite"),
            telemetry_jsonl: data_dir.join("live_library_telemetry.jsonl"),
            debounce: Duration::from_secs(2),
            max_coalesce_wait: Duration::from_secs(30),
            hybrid_batch_interval: Duration::from_secs(60),
            reconcile_interval: Duration::from_secs(15 * 60),
            v3_poll_interval: Some(Duration::from_secs(15)),
            max_paths_per_batch: 256,
            max_pending_paths: 50_000,
            event_channel_capacity: 65_536,
            reconcile_on_start: true,
            embedder_idle_unload: Duration::from_secs(10 * 60),
            min_free_disk_bytes: 2 * 1024 * 1024 * 1024,
            background_priority: true,
            watcher_retry_interval: Duration::from_secs(30),
            hybrid_failure_backoff_max: Duration::from_secs(30 * 60),
        }
    }
}

/// Batched FOB-01 hybrid generation refresh. Absent ⇒ lexical maintenance only.
#[derive(Clone)]
pub struct HybridRefreshSettings {
    pub runtime: Arc<LazyHybridRuntime>,
    pub refresh: LiveRefreshConfig,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
struct LexicalCounters {
    batches: u64,
    paths_processed: u64,
    created: u64,
    modified: u64,
    removed: u64,
    excluded: u64,
    transient_errors: u64,
    failed_batches: u64,
    last_batch_utc: Option<String>,
    last_batch_ms: Option<f64>,
    last_batch_paths: usize,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
struct ReconcileCounters {
    runs: u64,
    failures: u64,
    total_corrections: u64,
    missed_event_corrections: u64,
    last_utc: Option<String>,
    last_ms: Option<f64>,
    last_trigger: Option<String>,
    last_corrections: usize,
    last_missed_event_corrections: usize,
    last_indexed_files: usize,
    last_error: Option<String>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
struct HybridCounters {
    in_progress: bool,
    current_build_started_utc: Option<String>,
    builds: u64,
    published: u64,
    no_semantic_change: u64,
    skipped_disk_floor: u64,
    failures: u64,
    consecutive_failures: u32,
    next_attempt_ms: i64,
    last_utc: Option<String>,
    last_wall_ms: Option<f64>,
    last_cpu_ms: Option<u64>,
    last_peak_working_set_bytes: Option<u64>,
    last_report: Option<LiveRefreshReport>,
    last_error: Option<String>,
    last_trigger: Option<String>,
    embedder_unloads: u64,
    last_build_finished_ms: i64,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
struct V3Counters {
    polls: u64,
    revision_changes: u64,
    registrations_seen: u64,
    paths_enqueued: u64,
    unresolved_uris: u64,
    errors: u64,
    last_revision: Option<u64>,
    last_poll_utc: Option<String>,
    last_error: Option<String>,
}

#[derive(Default)]
struct Counters {
    lexical: LexicalCounters,
    reconcile: ReconcileCounters,
    hybrid: HybridCounters,
    v3: V3Counters,
    replayed_on_start: i64,
    admin_notifications: u64,
    queue_overflow_resets: u64,
}

struct Inner {
    cfg: LiveLibraryConfig,
    hybrid: Option<HybridRefreshSettings>,
    library: LabLibrary,
    queue: DurableQueue,
    paused: AtomicBool,
    watcher_suspended: AtomicBool,
    wake: Arc<Notify>,
    hybrid_wake: Notify,
    hybrid_force: AtomicBool,
    dirty_epoch: AtomicU64,
    shutdown_tx: watch::Sender<bool>,
    watch_counters: Arc<watcher::WatchCounters>,
    watch_set: Mutex<Option<watcher::WatchSet>>,
    counters: Mutex<Counters>,
    telemetry_lock: Mutex<()>,
    tasks: Mutex<Vec<JoinHandle<()>>>,
    started_ms: i64,
}

/// Handle to the running Live Library maintainer. Cheap to clone.
#[derive(Clone)]
pub struct LiveLibrary {
    inner: Arc<Inner>,
}

/// Result of an administrative notification.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct NotifyOutcome {
    pub accepted: usize,
    pub rejected: usize,
}

fn now_ms() -> i64 {
    Utc::now().timestamp_millis()
}

fn utc_of(ms: i64) -> Option<String> {
    Utc.timestamp_millis_opt(ms)
        .single()
        .map(|t| t.to_rfc3339())
}

fn change_label(c: ChangeKind) -> &'static str {
    match c {
        ChangeKind::Created => "created",
        ChangeKind::Modified => "modified",
        ChangeKind::Removed => "removed",
    }
}

impl LiveLibrary {
    /// Starts watchers and maintenance tasks on the current Tokio runtime.
    pub fn start(
        library: LabLibrary,
        cfg: LiveLibraryConfig,
        hybrid: Option<HybridRefreshSettings>,
    ) -> Result<Self> {
        let queue = DurableQueue::open(&cfg.queue_db_path)?
            .with_max_wait_ms(cfg.max_coalesce_wait.as_millis() as i64);
        #[cfg(windows)]
        let retired_registration_paths =
            queue.retire_invalid_registration_paths(ST_RECONCILE_REQUESTED)?;
        #[cfg(not(windows))]
        let retired_registration_paths = 0;
        let replayed = queue.counts()?.pending;
        if cfg.reconcile_on_start && queue.get_state(ST_RECONCILE_REQUESTED)?.is_none() {
            queue.set_state(ST_RECONCILE_REQUESTED, "startup")?;
        }
        let (shutdown_tx, _) = watch::channel(false);
        let inner = Arc::new(Inner {
            cfg,
            hybrid,
            library,
            queue,
            paused: AtomicBool::new(false),
            watcher_suspended: AtomicBool::new(false),
            wake: Arc::new(Notify::new()),
            hybrid_wake: Notify::new(),
            hybrid_force: AtomicBool::new(false),
            dirty_epoch: AtomicU64::new(0),
            shutdown_tx,
            watch_counters: Arc::new(watcher::WatchCounters::default()),
            watch_set: Mutex::new(None),
            counters: Mutex::new(Counters {
                replayed_on_start: replayed,
                ..Default::default()
            }),
            telemetry_lock: Mutex::new(()),
            tasks: Mutex::new(Vec::new()),
            started_ms: now_ms(),
        });
        if retired_registration_paths > 0 {
            inner.telemetry(json!({
                "event": "registration_path_repair",
                "retired_invalid_paths": retired_registration_paths,
            }));
        }

        let (tx, rx) = mpsc::channel::<watcher::RawEvent>(inner.cfg.event_channel_capacity.max(64));
        let set = watcher::WatchSet::start(
            inner.library.clone(),
            inner.library.watch_targets(),
            tx,
            Arc::clone(&inner.watch_counters),
            Arc::clone(&inner.wake),
        );
        *inner.watch_set.lock().unwrap() = Some(set);

        let mut tasks = Vec::new();
        tasks.push(tokio::spawn(ingest_loop(Arc::clone(&inner), rx)));
        tasks.push(tokio::spawn(processor_loop(Arc::clone(&inner))));
        tasks.push(tokio::spawn(watcher_supervisor(Arc::clone(&inner))));
        if inner.hybrid.is_some() {
            tasks.push(tokio::spawn(hybrid_loop(Arc::clone(&inner))));
        }
        if inner.library.has_v3_bridge() && inner.cfg.v3_poll_interval.is_some() {
            tasks.push(tokio::spawn(v3_loop(Arc::clone(&inner))));
        }
        *inner.tasks.lock().unwrap() = tasks;
        inner.telemetry(json!({
            "event": "live_library_started",
            "replayed_pending": replayed,
            "watch_targets": inner.watch_statuses().len(),
            "hybrid_refresh": inner.hybrid.is_some(),
        }));
        Ok(Self { inner })
    }

    pub fn library(&self) -> &LabLibrary {
        &self.inner.library
    }

    pub fn request_reconcile(&self, reason: &str) {
        let _ = self.inner.queue.set_state(ST_RECONCILE_REQUESTED, reason);
        self.inner.wake.notify_one();
    }

    pub fn request_hybrid_refresh(&self, reason: &str) {
        self.inner.hybrid_force.store(true, Ordering::Release);
        self.inner.counters.lock().unwrap().hybrid.last_trigger = Some(reason.to_string());
        self.inner.hybrid_wake.notify_one();
    }

    pub fn set_paused(&self, paused: bool) {
        self.inner.paused.store(paused, Ordering::SeqCst);
        if !paused {
            self.inner.wake.notify_one();
            self.inner.hybrid_wake.notify_one();
        }
    }

    pub fn is_paused(&self) -> bool {
        self.inner.paused.load(Ordering::SeqCst)
    }

    /// Qualification/maintenance control: stop or resume native watching. While suspended,
    /// changes are recovered only by reconciliation (the missed-event path).
    pub fn set_watcher_suspended(&self, suspended: bool) {
        self.inner
            .watcher_suspended
            .store(suspended, Ordering::SeqCst);
        self.inner
            .watch_counters
            .suspended
            .store(suspended, Ordering::Release);
        if let Some(set) = self.inner.watch_set.lock().unwrap().as_ref() {
            if suspended {
                set.suspend_all();
            } else {
                set.ensure_watching();
            }
        }
    }

    /// Enqueue explicit paths (e.g. from a registration hook). Only paths that pass the
    /// Library's pre-filter are accepted; the indexer still applies every admission rule.
    pub fn notify_paths(
        &self,
        paths: &[PathBuf],
        source: &str,
        actor: Option<&str>,
    ) -> NotifyOutcome {
        let now = now_ms();
        let mut out = NotifyOutcome::default();
        let mut reqs = Vec::new();
        for p in paths {
            match self.inner.library.classify_event_path(p) {
                Some(EventTarget::LabPath { .. }) => {
                    reqs.push(EnqueueRequest {
                        key: normalize_key(p),
                        path: p.to_string_lossy().to_string(),
                        kind: "notify".into(),
                        source: source.to_string(),
                        actor: actor.map(str::to_string),
                        at_ms: now,
                    });
                    out.accepted += 1;
                }
                _ => out.rejected += 1,
            }
        }
        if !reqs.is_empty() && self.inner.queue.enqueue_many(&reqs).is_ok() {
            self.inner.counters.lock().unwrap().admin_notifications += reqs.len() as u64;
            self.inner.wake.notify_one();
        }
        out
    }

    /// Per-artifact freshness (latest event → lexical → hybrid record), if tracked.
    pub fn freshness_for(&self, artifact_id: &str) -> Option<Value> {
        self.inner.queue.freshness_for(artifact_id).ok().flatten()
    }

    /// Compact, path-free summary suitable for the unauthenticated `/health` endpoint.
    pub fn health_summary(&self) -> Value {
        let i = &self.inner;
        let now = now_ms();
        let q = i.queue.counts().unwrap_or_default();
        let dirty_since = i.hybrid_dirty_since();
        let c = i.counters.lock().unwrap();
        json!({
            "enabled": true,
            "paused": self.is_paused(),
            "watch_targets_active": i.watch_active(),
            "watch_targets_total": i.watch_statuses().len(),
            "queue_pending": q.pending,
            "oldest_pending_age_ms": q.oldest_first_event_ms.map(|t| (now - t).max(0)),
            "last_reconcile_utc": c.reconcile.last_utc,
            "hybrid_refresh_enabled": i.hybrid.is_some(),
            "hybrid_dirty": dirty_since.is_some(),
            "hybrid_staleness_ms": dirty_since.map(|t| (now - t).max(0)),
            "hybrid_generation_id": i.hybrid.as_ref().and_then(|h| h.runtime.reload_status().current_pointer_generation_id),
        })
    }

    /// Full observability snapshot for the authenticated administrative interface.
    pub fn status(&self) -> Value {
        let i = &self.inner;
        let now = now_ms();
        let q = i.queue.counts().unwrap_or_default();
        let lex_lat = i.queue.lexical_latency(500).unwrap_or_default();
        let hyb_lat = i.queue.hybrid_latency(500).unwrap_or_default();
        let unresolved = i.queue.unresolved_hybrid_count().unwrap_or(0);
        let jobs = i.queue.recent_jobs(25).unwrap_or_default();
        let dirty_since = i.hybrid_dirty_since();
        let (lib_files, lib_bytes) = i.library.stats().unwrap_or((0, 0));
        let res = sys::process_resources();
        let wc = &i.watch_counters;
        let last_reconcile_ms = i
            .queue
            .get_state(ST_LAST_RECONCILE_MS)
            .ok()
            .flatten()
            .and_then(|s| s.parse::<i64>().ok());
        let c = i.counters.lock().unwrap();
        let hybrid_block = i.hybrid.as_ref().map(|h| {
            json!({
                "enabled": true,
                "store_dir": h.refresh.store_dir,
                "dirty": dirty_since.is_some(),
                "dirty_since_utc": dirty_since.and_then(utc_of),
                "staleness_ms": dirty_since.map(|t| (now - t).max(0)),
                "next_batch_in_ms": dirty_since.map(|t| (t + i.cfg.hybrid_batch_interval.as_millis() as i64 - now).max(0)),
                "unresolved_lexical_changes": unresolved,
                "counters": c.hybrid,
                "reload": h.runtime.reload_status(),
                "embedder_resident": h.runtime.embedder_resident(),
            })
        });
        json!({
            "schema": "kammi-live-library.status/v1",
            "enabled": true,
            "paused": self.is_paused(),
            "started_utc": utc_of(i.started_ms),
            "uptime_s": (now - i.started_ms) / 1000,
            "config": {
                "debounce_ms": i.cfg.debounce.as_millis() as u64,
                "max_coalesce_wait_ms": i.cfg.max_coalesce_wait.as_millis() as u64,
                "hybrid_batch_ms": i.cfg.hybrid_batch_interval.as_millis() as u64,
                "reconcile_interval_ms": i.cfg.reconcile_interval.as_millis() as u64,
                "v3_poll_ms": i.cfg.v3_poll_interval.map(|d| d.as_millis() as u64),
                "max_paths_per_batch": i.cfg.max_paths_per_batch,
                "max_pending_paths": i.cfg.max_pending_paths,
                "embedder_idle_unload_ms": i.cfg.embedder_idle_unload.as_millis() as u64,
                "min_free_disk_bytes": i.cfg.min_free_disk_bytes,
                "background_priority": i.cfg.background_priority,
                "hybrid_refresh": i.hybrid.is_some(),
            },
            "watcher": {
                "suspended": i.watcher_suspended.load(Ordering::SeqCst),
                "targets": i.watch_statuses(),
                "raw_events": wc.raw_events.load(Ordering::Relaxed),
                "accepted_paths": wc.accepted_paths.load(Ordering::Relaxed),
                "filtered_paths": wc.filtered_paths.load(Ordering::Relaxed),
                "channel_overflows": wc.channel_overflows.load(Ordering::Relaxed),
                "os_rescans": wc.os_rescans.load(Ordering::Relaxed),
                "errors": wc.errors.load(Ordering::Relaxed),
                "dropped_while_suspended": wc.dropped_while_suspended.load(Ordering::Relaxed),
            },
            "queue": {
                "pending": q.pending,
                "retrying": q.retrying,
                "parked": q.parked,
                "oldest_pending_age_ms": q.oldest_first_event_ms.map(|t| (now - t).max(0)),
                "replayed_on_start": c.replayed_on_start,
                "admin_notifications": c.admin_notifications,
                "overflow_resets": c.queue_overflow_resets,
            },
            "lexical": c.lexical,
            "reconcile": {
                "counters": c.reconcile,
                "last_reconcile_utc": last_reconcile_ms.and_then(utc_of),
                "next_due_in_ms": last_reconcile_ms.map(|t| (t + i.cfg.reconcile_interval.as_millis() as i64 - now).max(0)),
            },
            "hybrid": hybrid_block,
            "v3_registration": c.v3,
            "freshness": {
                "event_to_lexical_searchable": lex_lat,
                "event_to_hybrid_searchable": hyb_lat,
            },
            "library": { "indexed_files": lib_files, "indexed_bytes": lib_bytes },
            "resources": res,
            "recent_jobs": jobs,
            "authority_boundary": "Indexing makes artifacts discoverable only; it never verifies, promotes, grants authority, or admits protected data.",
        })
    }

    /// Stops all tasks and watchers. Pending work stays in the durable queue for the next start.
    pub async fn shutdown(&self) {
        let _ = self.inner.shutdown_tx.send(true);
        self.inner.wake.notify_waiters();
        self.inner.hybrid_wake.notify_waiters();
        *self.inner.watch_set.lock().unwrap() = None;
        let tasks: Vec<JoinHandle<()>> = std::mem::take(&mut *self.inner.tasks.lock().unwrap());
        for t in tasks {
            let _ = tokio::time::timeout(Duration::from_secs(20), t).await;
        }
        self.inner
            .telemetry(json!({ "event": "live_library_stopped" }));
    }
}

impl Inner {
    fn shutting_down(&self) -> bool {
        *self.shutdown_tx.borrow()
    }

    fn watch_statuses(&self) -> Vec<TargetStatus> {
        self.watch_set
            .lock()
            .unwrap()
            .as_ref()
            .map(|s| s.statuses())
            .unwrap_or_default()
    }

    fn watch_active(&self) -> usize {
        self.watch_set
            .lock()
            .unwrap()
            .as_ref()
            .map(|s| s.active_count())
            .unwrap_or(0)
    }

    fn hybrid_dirty_since(&self) -> Option<i64> {
        self.queue
            .get_state(ST_HYBRID_DIRTY_SINCE)
            .ok()
            .flatten()
            .and_then(|s| s.parse().ok())
    }

    fn mark_hybrid_dirty(&self, at_ms: i64) {
        if self.hybrid.is_none() {
            return;
        }
        self.dirty_epoch.fetch_add(1, Ordering::AcqRel);
        if self.hybrid_dirty_since().is_none() {
            let _ = self
                .queue
                .set_state(ST_HYBRID_DIRTY_SINCE, &at_ms.to_string());
        }
        self.hybrid_wake.notify_one();
    }

    fn telemetry(&self, mut rec: Value) {
        if let Some(obj) = rec.as_object_mut() {
            obj.insert("ts_utc".into(), json!(Utc::now().to_rfc3339()));
        }
        let Ok(line) = serde_json::to_string(&rec) else {
            return;
        };
        let _g = self.telemetry_lock.lock().unwrap();
        let path = &self.cfg.telemetry_jsonl;
        if let Some(parent) = path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        if fs::metadata(path)
            .map(|m| m.len() > TELEMETRY_ROTATE_BYTES)
            .unwrap_or(false)
        {
            let rotated = path.with_extension("jsonl.1");
            let _ = fs::remove_file(&rotated);
            let _ = fs::rename(path, &rotated);
        }
        if let Ok(mut f) = OpenOptions::new().create(true).append(true).open(path) {
            let _ = writeln!(f, "{line}");
        }
    }

    fn root_path_for(&self, label: &str) -> Option<PathBuf> {
        self.library
            .roots()
            .iter()
            .find(|r| r.label == label)
            .map(|r| r.path.clone())
    }
}

async fn wait_or_shutdown(inner: &Inner, notify: &Notify, dur: Duration) -> bool {
    let mut rx = inner.shutdown_tx.subscribe();
    if *rx.borrow() {
        return true;
    }
    tokio::select! {
        _ = notify.notified() => {}
        _ = tokio::time::sleep(dur) => {}
        _ = rx.changed() => {}
    }
    inner.shutting_down()
}

/// Moves accepted OS events into the durable queue in small transactions.
async fn ingest_loop(inner: Arc<Inner>, mut rx: mpsc::Receiver<watcher::RawEvent>) {
    let mut shutdown = inner.shutdown_tx.subscribe();
    loop {
        let first = tokio::select! {
            ev = rx.recv() => ev,
            _ = shutdown.changed() => None,
        };
        let Some(first) = first else { break };
        let mut buf = vec![first];
        let deadline = Instant::now() + Duration::from_millis(50);
        while buf.len() < 2048 {
            match tokio::time::timeout_at(deadline.into(), rx.recv()).await {
                Ok(Some(ev)) => buf.push(ev),
                _ => break,
            }
        }
        let mut reqs: HashMap<String, EnqueueRequest> = HashMap::new();
        for ev in buf {
            let (key, path) = match &ev.target {
                EventTarget::LabPath { .. } => (
                    normalize_key(&ev.path),
                    ev.path.to_string_lossy().to_string(),
                ),
                EventTarget::PhoenixVault { label } => (
                    format!("{}{label}", queue::VAULT_KEY_PREFIX),
                    format!("{}{label}", queue::VAULT_KEY_PREFIX),
                ),
            };
            let entry = reqs.entry(key.clone()).or_insert_with(|| EnqueueRequest {
                key,
                path,
                kind: ev.kind.to_string(),
                source: "fs_watch".into(),
                actor: None,
                at_ms: ev.at_ms,
            });
            entry.at_ms = entry.at_ms.max(ev.at_ms);
            entry.kind = ev.kind.to_string();
        }
        let reqs: Vec<EnqueueRequest> = reqs.into_values().collect();
        let q = inner.queue.clone();
        let res = tokio::task::spawn_blocking(move || q.enqueue_many(&reqs)).await;
        if !matches!(res, Ok(Ok(_))) {
            inner
                .watch_counters
                .rescan_requested
                .store(true, Ordering::Release);
        }
        if let Ok(c) = inner.queue.counts() {
            if c.pending > inner.cfg.max_pending_paths {
                let _ = inner.queue.clear_pending_paths();
                let _ = inner
                    .queue
                    .set_state(ST_RECONCILE_REQUESTED, "queue_overflow");
                inner.counters.lock().unwrap().queue_overflow_resets += 1;
            }
        }
        inner.wake.notify_one();
    }
}

/// Re-arms watches on roots that appear, disappear, or error.
async fn watcher_supervisor(inner: Arc<Inner>) {
    loop {
        if wait_or_shutdown(&inner, &Notify::new(), inner.cfg.watcher_retry_interval).await {
            break;
        }
        if inner.watcher_suspended.load(Ordering::SeqCst) {
            continue;
        }
        let armed = inner
            .watch_set
            .lock()
            .unwrap()
            .as_ref()
            .map(|s| s.ensure_watching())
            .unwrap_or(0);
        if armed > 0 {
            // Anything written while a root was unwatched is recovered by reconciliation.
            let _ = inner
                .queue
                .set_state(ST_RECONCILE_REQUESTED, "watch_rearmed");
            inner.wake.notify_one();
        }
    }
}

/// Single writer for lexical maintenance: debounced targeted batches and reconciliation.
async fn processor_loop(inner: Arc<Inner>) {
    let debounce_ms = inner.cfg.debounce.as_millis() as i64;
    loop {
        let now = now_ms();
        let sleep_ms = match inner.queue.next_due_ms(debounce_ms) {
            Ok(Some(due)) => (due - now).clamp(20, 1000),
            _ => 1000,
        };
        if wait_or_shutdown(&inner, &inner.wake, Duration::from_millis(sleep_ms as u64)).await {
            break;
        }
        if inner.paused.load(Ordering::SeqCst) {
            continue;
        }
        if inner
            .watch_counters
            .rescan_requested
            .swap(false, Ordering::AcqRel)
        {
            let _ = inner
                .queue
                .set_state(ST_RECONCILE_REQUESTED, "watcher_overflow_or_error");
        }
        let now = now_ms();
        let requested = inner.queue.get_state(ST_RECONCILE_REQUESTED).ok().flatten();
        let last = inner
            .queue
            .get_state(ST_LAST_RECONCILE_MS)
            .ok()
            .flatten()
            .and_then(|s| s.parse::<i64>().ok());
        let interval_due = last
            .map(|t| now - t >= inner.cfg.reconcile_interval.as_millis() as i64)
            .unwrap_or(true);
        if let Some(reason) = requested.or_else(|| interval_due.then(|| "interval".to_string())) {
            run_reconcile(&inner, &reason).await;
            continue;
        }
        match inner
            .queue
            .take_due(now, debounce_ms, inner.cfg.max_paths_per_batch)
        {
            Ok(due) if !due.is_empty() => run_batch(&inner, due).await,
            _ => {}
        }
    }
}

async fn run_batch(inner: &Arc<Inner>, due: Vec<PendingItem>) {
    let started = now_ms();
    let t0 = Instant::now();
    let (vault_items, lab_items): (Vec<PendingItem>, Vec<PendingItem>) =
        due.into_iter().partition(|d| d.is_vault());
    let paths: Vec<PathBuf> = lab_items.iter().map(|d| d.path_buf()).collect();
    let lib = inner.library.clone();
    let do_vault = !vault_items.is_empty();
    let res = tokio::task::spawn_blocking(move || -> Result<_> {
        let rep = lib.apply_path_changes(&paths)?;
        let vault = if do_vault {
            lib.rescan_phoenix_vaults()?
        } else {
            Vec::new()
        };
        Ok((rep, vault))
    })
    .await;
    let finished = now_ms();
    let wall_ms = t0.elapsed().as_secs_f64() * 1000.0;
    match res {
        Ok(Ok((rep, vault_changes))) => {
            let transient: HashMap<usize, String> = rep.transient_errors.iter().cloned().collect();
            let mut done = Vec::new();
            for (idx, item) in lab_items.iter().enumerate() {
                if let Some(err) = transient.get(&idx) {
                    let _ = inner.queue.retry_later(item, finished, err);
                } else {
                    done.push(item.clone());
                }
            }
            done.extend(vault_items.iter().cloned());
            let _ = inner.queue.complete(&done, started);
            let mut fresh = Vec::new();
            for (idx, c) in &rep.changes {
                let item = &lab_items[*idx];
                fresh.push(FreshnessRow {
                    artifact_id: c.artifact_id.clone(),
                    root_label: c.root_label.clone(),
                    rel_path: c.rel_path.clone(),
                    change: change_label(c.change).into(),
                    source: item.source.clone(),
                    actor: item.actor.clone(),
                    first_event_ms: item.first_event_ms,
                    lexical_ms: finished,
                });
            }
            if let Some(v) = vault_items.first() {
                for c in &vault_changes {
                    fresh.push(FreshnessRow {
                        artifact_id: c.artifact_id.clone(),
                        root_label: c.root_label.clone(),
                        rel_path: c.rel_path.clone(),
                        change: change_label(c.change).into(),
                        source: v.source.clone(),
                        actor: v.actor.clone(),
                        first_event_ms: v.first_event_ms,
                        lexical_ms: finished,
                    });
                }
            }
            let _ = inner.queue.record_freshness(&fresh);
            if !fresh.is_empty() {
                inner.mark_hybrid_dirty(finished);
            }
            let (mut cr, mut md, mut rm) = (0u64, 0u64, 0u64);
            for f in &fresh {
                match f.change.as_str() {
                    "created" => cr += 1,
                    "modified" => md += 1,
                    _ => rm += 1,
                }
            }
            let detail = json!({
                "paths": lab_items.len(),
                "vault_rescans": vault_items.len(),
                "created": cr, "modified": md, "removed": rm,
                "unchanged": rep.unchanged, "excluded": rep.excluded,
                "ignored_outside_roots": rep.ignored_outside_roots,
                "dirs_rescanned": rep.dirs_rescanned,
                "transient_errors": rep.transient_errors.len(),
                "wall_ms": wall_ms,
                "max_event_to_searchable_ms": lab_items.iter().map(|i| finished - i.first_event_ms).max(),
            });
            {
                let mut c = inner.counters.lock().unwrap();
                let l = &mut c.lexical;
                l.batches += 1;
                l.paths_processed += lab_items.len() as u64;
                l.created += cr;
                l.modified += md;
                l.removed += rm;
                l.excluded += rep.excluded as u64;
                l.transient_errors += rep.transient_errors.len() as u64;
                l.last_batch_utc = utc_of(finished);
                l.last_batch_ms = Some(wall_ms);
                l.last_batch_paths = lab_items.len();
            }
            if !fresh.is_empty() || !rep.transient_errors.is_empty() {
                let _ = inner.queue.record_job(
                    "lexical_batch",
                    "events",
                    started,
                    finished,
                    "ok",
                    &detail,
                );
                inner.telemetry(json!({ "event": "lexical_batch", "detail": detail }));
            }
        }
        other => {
            let err = match other {
                Ok(Err(e)) => format!("{e:#}"),
                Err(e) => format!("join: {e}"),
                Ok(Ok(_)) => unreachable!(),
            };
            for item in lab_items.iter().chain(vault_items.iter()) {
                let _ = inner.queue.retry_later(item, finished, &err);
            }
            inner.counters.lock().unwrap().lexical.failed_batches += 1;
            let detail = json!({ "paths": lab_items.len(), "error": err });
            let _ = inner.queue.record_job(
                "lexical_batch",
                "events",
                started,
                finished,
                "failed",
                &detail,
            );
            inner.telemetry(json!({ "event": "lexical_batch_failed", "detail": detail }));
        }
    }
}

async fn run_reconcile(inner: &Arc<Inner>, reason: &str) {
    let started = now_ms();
    let t0 = Instant::now();
    // Paths with an event still in the queue are not "missed"; record them before walking.
    let pending_keys: HashSet<String> = inner
        .queue
        .take_due(i64::MAX / 4, 0, 1_000_000)
        .unwrap_or_default()
        .into_iter()
        .map(|p| p.key)
        .collect();
    let lib = inner.library.clone();
    let res = tokio::task::spawn_blocking(move || lib.rebuild_index_detailed()).await;
    let finished = now_ms();
    let wall_ms = t0.elapsed().as_secs_f64() * 1000.0;
    let _ = inner.queue.delete_state(ST_RECONCILE_REQUESTED);
    let _ = inner
        .queue
        .set_state(ST_LAST_RECONCILE_MS, &finished.to_string());
    match res {
        Ok(Ok((report, changes))) => {
            let mut missed = 0usize;
            let mut fresh = Vec::new();
            for c in &changes {
                let key = inner
                    .root_path_for(&c.root_label)
                    .map(|root| normalize_key(&root.join(c.rel_path.replace('/', "\\"))));
                let had_event = key.map(|k| pending_keys.contains(&k)).unwrap_or(false);
                if !had_event {
                    missed += 1;
                }
                fresh.push(FreshnessRow {
                    artifact_id: c.artifact_id.clone(),
                    root_label: c.root_label.clone(),
                    rel_path: c.rel_path.clone(),
                    change: change_label(c.change).into(),
                    source: if had_event {
                        "reconcile_preempt".into()
                    } else {
                        "reconcile".into()
                    },
                    actor: Some(format!("reconcile:{reason}")),
                    first_event_ms: started,
                    lexical_ms: finished,
                });
            }
            let _ = inner.queue.record_freshness(&fresh);
            if !changes.is_empty() {
                inner.mark_hybrid_dirty(finished);
            }
            let detail = json!({
                "trigger": reason,
                "corrections": changes.len(),
                "missed_event_corrections": missed,
                "indexed_files": report.total_indexed_files,
                "added_or_updated": report.added_or_updated,
                "removed_stale": report.removed_stale,
                "unchanged_skipped": report.unchanged_skipped,
                "excluded_blocked_path": report.excluded_blocked_path,
                "excluded_credential_pattern": report.excluded_credential_pattern,
                "roots_scanned": report.roots_scanned,
                "wall_ms": wall_ms,
            });
            {
                let mut c = inner.counters.lock().unwrap();
                let r = &mut c.reconcile;
                r.runs += 1;
                r.total_corrections += changes.len() as u64;
                r.missed_event_corrections += missed as u64;
                r.last_utc = utc_of(finished);
                r.last_ms = Some(wall_ms);
                r.last_trigger = Some(reason.to_string());
                r.last_corrections = changes.len();
                r.last_missed_event_corrections = missed;
                r.last_indexed_files = report.total_indexed_files;
                r.last_error = None;
            }
            let _ = inner
                .queue
                .record_job("reconcile", reason, started, finished, "ok", &detail);
            inner.telemetry(json!({ "event": "reconcile", "detail": detail }));
        }
        other => {
            let err = match other {
                Ok(Err(e)) => e.to_string(),
                Err(e) => format!("join: {e}"),
                Ok(Ok(_)) => unreachable!(),
            };
            {
                let mut c = inner.counters.lock().unwrap();
                c.reconcile.failures += 1;
                c.reconcile.last_error = Some(err.clone());
            }
            let detail = json!({ "trigger": reason, "error": err });
            let _ =
                inner
                    .queue
                    .record_job("reconcile", reason, started, finished, "failed", &detail);
            inner.telemetry(json!({ "event": "reconcile_failed", "detail": detail }));
        }
    }
}

/// Batched FOB-01 hybrid refresh: at most one build per batch interval, only when dirty.
async fn hybrid_loop(inner: Arc<Inner>) {
    let Some(h) = inner.hybrid.clone() else {
        return;
    };
    let batch_ms = inner.cfg.hybrid_batch_interval.as_millis() as i64;
    loop {
        if wait_or_shutdown(&inner, &inner.hybrid_wake, Duration::from_secs(1)).await {
            break;
        }
        if inner.paused.load(Ordering::SeqCst) {
            continue;
        }
        let now = now_ms();
        let force = inner.hybrid_force.swap(false, Ordering::AcqRel);
        let dirty_since = inner.hybrid_dirty_since();
        let (next_attempt, last_finished) = {
            let c = inner.counters.lock().unwrap();
            (c.hybrid.next_attempt_ms, c.hybrid.last_build_finished_ms)
        };
        let due = force
            || (dirty_since.map(|t| now - t >= batch_ms).unwrap_or(false) && now >= next_attempt);
        if !due {
            if dirty_since.is_none()
                && last_finished > 0
                && now - last_finished >= inner.cfg.embedder_idle_unload.as_millis() as i64
                && h.runtime.release_idle_embedder()
            {
                inner.counters.lock().unwrap().hybrid.embedder_unloads += 1;
                inner.telemetry(json!({ "event": "embedder_idle_unloaded" }));
            }
            continue;
        }
        let epoch = inner.dirty_epoch.load(Ordering::Acquire);
        let trigger = if force { "forced" } else { "batch" }.to_string();
        let build_start = now_ms();
        {
            let mut c = inner.counters.lock().unwrap();
            c.hybrid.in_progress = true;
            c.hybrid.current_build_started_utc = utc_of(build_start);
        }
        let res_before = sys::process_resources();
        let runtime = Arc::clone(&h.runtime);
        let refresh = h.refresh.clone();
        let bg = inner.cfg.background_priority;
        let min_free = inner.cfg.min_free_disk_bytes;
        let peak_probe = Arc::new(AtomicU64::new(res_before.working_set_bytes));
        let peak_flag = Arc::new(AtomicBool::new(true));
        let probe_task = {
            let peak = Arc::clone(&peak_probe);
            let flag = Arc::clone(&peak_flag);
            tokio::spawn(async move {
                while flag.load(Ordering::Acquire) {
                    let ws = sys::process_resources().working_set_bytes;
                    peak.fetch_max(ws, Ordering::AcqRel);
                    tokio::time::sleep(Duration::from_millis(100)).await;
                }
            })
        };
        let res = tokio::task::spawn_blocking(
            move || -> Result<(Option<LiveRefreshReport>, Option<String>, bool)> {
                if let Some(free) = sys::free_disk_bytes(&refresh.store_dir) {
                    if free < min_free {
                        return Ok((None, None, true));
                    }
                }
                let guard = bg.then(sys::BackgroundGuard::enter);
                let shared = runtime.shared_embedder()?;
                let rep = refresh_live_generation(
                    &refresh,
                    &shared.contract,
                    &shared.embedder,
                    shared.load_ms,
                )?;
                drop(guard);
                let served = runtime.prewarm_current();
                Ok((Some(rep), served, false))
            },
        )
        .await;
        peak_flag.store(false, Ordering::Release);
        let _ = probe_task.await;
        {
            let mut c = inner.counters.lock().unwrap();
            c.hybrid.in_progress = false;
            c.hybrid.current_build_started_utc = None;
        }
        let resolved = now_ms();
        let res_after = sys::process_resources();
        let cpu_ms = res_after
            .cpu_total_ms()
            .saturating_sub(res_before.cpu_total_ms());
        let peak_ws = peak_probe.load(Ordering::Acquire);
        let wall_ms = (resolved - build_start) as f64;
        match res {
            Ok(Ok((None, _, true))) => {
                let mut c = inner.counters.lock().unwrap();
                c.hybrid.skipped_disk_floor += 1;
                c.hybrid.next_attempt_ms = resolved + batch_ms;
                c.hybrid.last_error =
                    Some("free disk below configured floor; build deferred".into());
                drop(c);
                inner.telemetry(json!({ "event": "hybrid_skipped_disk_floor" }));
            }
            Ok(Ok((Some(rep), served, _))) => {
                if inner.dirty_epoch.load(Ordering::Acquire) == epoch {
                    let _ = inner.queue.delete_state(ST_HYBRID_DIRTY_SINCE);
                } else {
                    let _ = inner
                        .queue
                        .set_state(ST_HYBRID_DIRTY_SINCE, &build_start.to_string());
                }
                let included: HashSet<String> = rep.included_artifact_ids.iter().cloned().collect();
                let resolved_rows = inner
                    .queue
                    .resolve_hybrid(
                        build_start,
                        resolved,
                        rep.generation_id.as_deref(),
                        &rep.status,
                        &included,
                    )
                    .unwrap_or(0);
                let mut summary = rep.clone();
                summary.included_artifact_ids = Vec::new();
                let detail = json!({
                    "trigger": trigger,
                    "status": rep.status,
                    "generation_id": rep.generation_id,
                    "previous_generation_id": rep.previous_generation_id,
                    "served_generation_id": served,
                    "document_count": rep.document_count,
                    "span_count": rep.span_count,
                    "reused_spans": rep.reused_spans,
                    "newly_embedded_spans": rep.newly_embedded_spans,
                    "snapshot_ms": rep.snapshot_ms,
                    "build_ms": rep.build_ms,
                    "wall_ms": wall_ms,
                    "cpu_ms": cpu_ms,
                    "peak_working_set_bytes": peak_ws,
                    "generation_disk_bytes": rep.generation_disk_bytes,
                    "pruned_generations": rep.pruned_generations,
                    "cleaned_staging_dirs": rep.cleaned_staging_dirs,
                    "resolved_freshness_rows": resolved_rows,
                });
                {
                    let mut c = inner.counters.lock().unwrap();
                    let hc = &mut c.hybrid;
                    hc.builds += 1;
                    if rep.status == "PUBLISHED" {
                        hc.published += 1;
                    } else {
                        hc.no_semantic_change += 1;
                    }
                    hc.consecutive_failures = 0;
                    hc.next_attempt_ms = 0;
                    hc.last_utc = utc_of(resolved);
                    hc.last_wall_ms = Some(wall_ms);
                    hc.last_cpu_ms = Some(cpu_ms);
                    hc.last_peak_working_set_bytes = Some(peak_ws);
                    hc.last_report = Some(summary);
                    hc.last_error = None;
                    hc.last_trigger = Some(trigger.clone());
                    hc.last_build_finished_ms = resolved;
                }
                let _ = inner.queue.record_job(
                    "hybrid_refresh",
                    &trigger,
                    build_start,
                    resolved,
                    &rep.status,
                    &detail,
                );
                inner.telemetry(json!({ "event": "hybrid_refresh", "detail": detail }));
            }
            other => {
                let err = match other {
                    Ok(Err(e)) => format!("{e:#}"),
                    Err(e) => format!("join: {e}"),
                    Ok(Ok(_)) => "unexpected refresh state".to_string(),
                };
                let backoff = {
                    let mut c = inner.counters.lock().unwrap();
                    let hc = &mut c.hybrid;
                    hc.failures += 1;
                    hc.consecutive_failures += 1;
                    let backoff = (batch_ms.max(1000) << (hc.consecutive_failures - 1).min(10))
                        .min(inner.cfg.hybrid_failure_backoff_max.as_millis() as i64);
                    hc.next_attempt_ms = resolved + backoff;
                    hc.last_error = Some(err.clone());
                    hc.last_build_finished_ms = resolved;
                    backoff
                };
                let detail = json!({ "trigger": trigger, "error": err, "retry_in_ms": backoff, "wall_ms": wall_ms });
                let _ = inner.queue.record_job(
                    "hybrid_refresh",
                    &trigger,
                    build_start,
                    resolved,
                    "failed",
                    &detail,
                );
                inner.telemetry(json!({ "event": "hybrid_refresh_failed", "detail": detail }));
            }
        }
    }
}

/// Registration-triggered indexing: when the V3 graph revision moves, artifacts referenced by
/// newly written `research:` nodes are queued for indexing (read-only V3 access).
async fn v3_loop(inner: Arc<Inner>) {
    let Some(poll) = inner.cfg.v3_poll_interval else {
        return;
    };
    loop {
        if wait_or_shutdown(&inner, &Notify::new(), poll).await {
            break;
        }
        if inner.paused.load(Ordering::SeqCst) {
            continue;
        }
        let last_rev = inner
            .queue
            .get_state(ST_V3_REVISION)
            .ok()
            .flatten()
            .and_then(|s| s.parse::<u64>().ok());
        let rev = match inner.library.v3_graph_revision().await {
            Ok(r) => r,
            Err(e) => {
                let mut c = inner.counters.lock().unwrap();
                c.v3.errors += 1;
                c.v3.last_error = Some(e.to_string());
                continue;
            }
        };
        {
            let mut c = inner.counters.lock().unwrap();
            c.v3.polls += 1;
            c.v3.last_revision = Some(rev);
            c.v3.last_poll_utc = Some(Utc::now().to_rfc3339());
            c.v3.last_error = None;
        }
        if last_rev == Some(rev) {
            continue;
        }
        let refs = match inner.library.v3_recent_research_refs(200).await {
            Ok(r) => r,
            Err(e) => {
                let mut c = inner.counters.lock().unwrap();
                c.v3.errors += 1;
                c.v3.last_error = Some(e.to_string());
                continue;
            }
        };
        let watermark = inner
            .queue
            .get_state(ST_V3_WATERMARK)
            .ok()
            .flatten()
            .and_then(|s| s.parse::<u64>().ok());
        let newest = refs.iter().map(|r| r.updated_ms).max().unwrap_or(0);
        let mut reqs = Vec::new();
        let mut seen = 0u64;
        let mut unresolved = 0u64;
        if let Some(wm) = watermark {
            let now = now_ms();
            for r in refs.iter().filter(|r| r.updated_ms > wm) {
                seen += 1;
                for uri in &r.source_uris {
                    match inner.library.resolve_registered_uri(uri) {
                        Some(p) => reqs.push(EnqueueRequest {
                            key: normalize_key(&p),
                            path: p.to_string_lossy().to_string(),
                            kind: "v3_registration".into(),
                            source: "v3_registration".into(),
                            actor: Some(match &r.written_by {
                                Some(w) => format!("{} by {w}", r.key),
                                None => r.key.clone(),
                            }),
                            at_ms: now,
                        }),
                        None => unresolved += 1,
                    }
                }
            }
        }
        let enqueued = reqs.len() as u64;
        if !reqs.is_empty() {
            let _ = inner.queue.enqueue_many(&reqs);
            inner.wake.notify_one();
        }
        let _ = inner.queue.set_state(ST_V3_REVISION, &rev.to_string());
        let _ = inner.queue.set_state(
            ST_V3_WATERMARK,
            &newest.max(watermark.unwrap_or(0)).to_string(),
        );
        {
            let mut c = inner.counters.lock().unwrap();
            c.v3.revision_changes += 1;
            c.v3.registrations_seen += seen;
            c.v3.paths_enqueued += enqueued;
            c.v3.unresolved_uris += unresolved;
        }
        if enqueued > 0 {
            inner.telemetry(json!({
                "event": "v3_registration_trigger",
                "revision": rev,
                "registrations": seen,
                "paths_enqueued": enqueued,
            }));
        }
    }
}
