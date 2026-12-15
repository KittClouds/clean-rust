//! Durable, coalescing work queue for Live Library maintenance (SQLite, WAL).
//!
//! - One pending row per normalised path: bursts of events coalesce, and debounce is measured
//!   from the *last* event so a file is processed only after writes settle.
//! - A row is completed only if no newer event arrived while it was processed
//!   (`last_event_ms` compare-and-delete), so concurrent writers can never be lost.
//! - Transient failures back off exponentially; rows are never silently dropped.
//! - Small key/value state (hybrid dirtiness, reconcile requests, V3 watermark) survives restart.
//! - Freshness rows record event → lexical → hybrid availability per artifact (metadata only).

use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use anyhow::{Context, Result};
use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};

pub const VAULT_KEY_PREFIX: &str = "vault:";
const MAX_ATTEMPTS_BEFORE_PARK: i64 = 8;
const PARK_MS: i64 = 60 * 60 * 1000;
const MAX_BACKOFF_MS: i64 = 5 * 60 * 1000;
const KEEP_FRESHNESS_ROWS: i64 = 20_000;
const KEEP_JOB_ROWS: i64 = 5_000;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PendingItem {
    pub key: String,
    pub path: String,
    pub kind: String,
    pub source: String,
    pub actor: Option<String>,
    pub first_event_ms: i64,
    pub last_event_ms: i64,
    pub event_count: i64,
    pub attempts: i64,
}

impl PendingItem {
    pub fn is_vault(&self) -> bool {
        self.key.starts_with(VAULT_KEY_PREFIX)
    }
    pub fn path_buf(&self) -> PathBuf {
        PathBuf::from(&self.path)
    }
}

#[derive(Clone, Debug)]
pub struct EnqueueRequest {
    pub key: String,
    pub path: String,
    pub kind: String,
    pub source: String,
    pub actor: Option<String>,
    pub at_ms: i64,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct QueueCounts {
    pub pending: i64,
    pub retrying: i64,
    pub parked: i64,
    pub oldest_first_event_ms: Option<i64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct FreshnessRow {
    pub artifact_id: String,
    pub root_label: String,
    pub rel_path: String,
    pub change: String,
    pub source: String,
    pub actor: Option<String>,
    pub first_event_ms: i64,
    pub lexical_ms: i64,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct LatencyStats {
    pub samples: usize,
    pub p50_ms: Option<i64>,
    pub p95_ms: Option<i64>,
    pub max_ms: Option<i64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct JobRow {
    pub job_id: i64,
    pub kind: String,
    pub trigger: String,
    pub started_ms: i64,
    pub finished_ms: i64,
    pub status: String,
    pub detail: serde_json::Value,
}

/// Default bound on how long continuous rewrites of one path can defer its processing.
pub const DEFAULT_MAX_WAIT_MS: i64 = 30_000;

#[derive(Clone)]
pub struct DurableQueue {
    conn: Arc<Mutex<Connection>>,
    max_wait_ms: i64,
}

pub fn normalize_key(path: &Path) -> String {
    let s = path.to_string_lossy();
    let s = s.strip_prefix(r"\\?\").unwrap_or(&s);
    s.replace('/', "\\")
        .trim_end_matches('\\')
        .to_ascii_lowercase()
}

fn percentile(sorted: &[i64], p: f64) -> Option<i64> {
    if sorted.is_empty() {
        return None;
    }
    let idx = ((sorted.len() as f64 - 1.0) * p).round() as usize;
    sorted.get(idx.min(sorted.len() - 1)).copied()
}

pub fn latency_stats(mut v: Vec<i64>) -> LatencyStats {
    v.sort_unstable();
    LatencyStats {
        samples: v.len(),
        p50_ms: percentile(&v, 0.50),
        p95_ms: percentile(&v, 0.95),
        max_ms: v.last().copied(),
    }
}

impl DurableQueue {
    pub fn open(path: &Path) -> Result<Self> {
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)?;
            }
        }
        let conn = Connection::open(path).with_context(|| format!("open {}", path.display()))?;
        Self::init(conn)
    }

    pub fn open_in_memory() -> Result<Self> {
        Self::init(Connection::open_in_memory()?)
    }

    fn init(conn: Connection) -> Result<Self> {
        conn.execute_batch(
            "
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;
            PRAGMA busy_timeout = 5000;

            CREATE TABLE IF NOT EXISTS ll_pending (
                key TEXT PRIMARY KEY,
                path TEXT NOT NULL,
                kind TEXT NOT NULL,
                source TEXT NOT NULL,
                actor TEXT,
                first_event_ms INTEGER NOT NULL,
                last_event_ms INTEGER NOT NULL,
                not_before_ms INTEGER NOT NULL DEFAULT 0,
                event_count INTEGER NOT NULL DEFAULT 1,
                attempts INTEGER NOT NULL DEFAULT 0,
                last_error TEXT
            );
            CREATE INDEX IF NOT EXISTS idx_ll_pending_due ON ll_pending(last_event_ms, not_before_ms);

            CREATE TABLE IF NOT EXISTS ll_state (
                k TEXT PRIMARY KEY,
                v TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS ll_jobs (
                job_id INTEGER PRIMARY KEY AUTOINCREMENT,
                kind TEXT NOT NULL,
                trigger TEXT NOT NULL,
                started_ms INTEGER NOT NULL,
                finished_ms INTEGER NOT NULL,
                status TEXT NOT NULL,
                detail_json TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS ll_freshness (
                seq INTEGER PRIMARY KEY AUTOINCREMENT,
                artifact_id TEXT NOT NULL,
                root_label TEXT NOT NULL,
                rel_path TEXT NOT NULL,
                change TEXT NOT NULL,
                source TEXT NOT NULL,
                actor TEXT,
                first_event_ms INTEGER NOT NULL,
                lexical_ms INTEGER NOT NULL,
                hybrid_ms INTEGER,
                hybrid_status TEXT,
                generation_id TEXT
            );
            CREATE INDEX IF NOT EXISTS idx_ll_fresh_pending ON ll_freshness(hybrid_status, lexical_ms);
            CREATE INDEX IF NOT EXISTS idx_ll_fresh_artifact ON ll_freshness(artifact_id, seq);
            ",
        )?;
        Ok(Self {
            conn: Arc::new(Mutex::new(conn)),
            max_wait_ms: DEFAULT_MAX_WAIT_MS,
        })
    }

    /// Coalescing upsert of many events in one transaction. Returns rows touched.
    pub fn enqueue_many(&self, reqs: &[EnqueueRequest]) -> Result<usize> {
        if reqs.is_empty() {
            return Ok(0);
        }
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction()?;
        {
            let mut stmt = tx.prepare_cached(
                "INSERT INTO ll_pending (key, path, kind, source, actor, first_event_ms, last_event_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?6)
                 ON CONFLICT(key) DO UPDATE SET
                    path = excluded.path,
                    kind = excluded.kind,
                    source = excluded.source,
                    actor = COALESCE(excluded.actor, ll_pending.actor),
                    first_event_ms = MIN(ll_pending.first_event_ms, excluded.first_event_ms),
                    last_event_ms = MAX(ll_pending.last_event_ms, excluded.last_event_ms),
                    event_count = ll_pending.event_count + 1,
                    attempts = 0,
                    not_before_ms = 0,
                    last_error = NULL",
            )?;
            for r in reqs {
                stmt.execute(params![r.key, r.path, r.kind, r.source, r.actor, r.at_ms])?;
            }
        }
        tx.commit()?;
        Ok(reqs.len())
    }

    /// Rows whose last event is at least `debounce_ms` old and not backing off.
    pub fn take_due(
        &self,
        now_ms: i64,
        debounce_ms: i64,
        limit: usize,
    ) -> Result<Vec<PendingItem>> {
        let conn = self.conn.lock().unwrap();
        // Trailing debounce, bounded by `max_wait_ms` from the first unprocessed event so a path
        // that is rewritten more often than the debounce is still indexed periodically.
        let mut stmt = conn.prepare_cached(
            "SELECT key, path, kind, source, actor, first_event_ms, last_event_ms, event_count, attempts
             FROM ll_pending
             WHERE (last_event_ms <= ?1 OR first_event_ms <= ?4) AND not_before_ms <= ?2
             ORDER BY first_event_ms ASC
             LIMIT ?3",
        )?;
        let max_wait_cutoff = now_ms.saturating_sub(self.max_wait_ms);
        let rows = stmt.query_map(
            params![now_ms - debounce_ms, now_ms, limit as i64, max_wait_cutoff],
            |r| {
                Ok(PendingItem {
                    key: r.get(0)?,
                    path: r.get(1)?,
                    kind: r.get(2)?,
                    source: r.get(3)?,
                    actor: r.get(4)?,
                    first_event_ms: r.get(5)?,
                    last_event_ms: r.get(6)?,
                    event_count: r.get(7)?,
                    attempts: r.get(8)?,
                })
            },
        )?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    /// Earliest time (ms) any pending row becomes due, for precise sleeping.
    pub fn next_due_ms(&self, debounce_ms: i64) -> Result<Option<i64>> {
        let conn = self.conn.lock().unwrap();
        Ok(conn.query_row(
            "SELECT MIN(MAX(MIN(last_event_ms + ?1, first_event_ms + ?2), not_before_ms)) FROM ll_pending",
            params![debounce_ms, self.max_wait_ms],
            |r| r.get::<_, Option<i64>>(0),
        )?)
    }

    /// Bounds how long continuous writes can defer processing of one path.
    pub fn with_max_wait_ms(mut self, max_wait_ms: i64) -> Self {
        self.max_wait_ms = max_wait_ms.max(1);
        self
    }

    /// Retire legacy V3 references that were prefixed with a lab root despite
    /// containing URI separators in a filename. Normalized keys omit the verbatim prefix.
    /// Set the reconcile request in the same transaction so recovery survives a crash.
    #[cfg(windows)]
    pub(crate) fn retire_invalid_registration_paths(&self, reconcile_key: &str) -> Result<usize> {
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction()?;
        let retired = tx.execute(
            "DELETE FROM ll_pending WHERE source = 'v3_registration'
             AND kind = 'v3_registration' AND instr(substr(key, 3), ':') > 0",
            [],
        )?;
        if retired > 0 {
            tx.execute(
                "INSERT INTO ll_state(k, v) VALUES (?1, 'registration_path_repair')
                 ON CONFLICT(k) DO UPDATE SET v = excluded.v",
                [reconcile_key],
            )?;
        }
        tx.commit()?;
        Ok(retired)
    }

    /// Deletes processed rows unless a newer event arrived meanwhile. Rows that did change while
    /// being processed stay queued, and their max-wait window restarts at `processing_started_ms`
    /// (the earliest moment an unprocessed change can have happened).
    pub fn complete(&self, items: &[PendingItem], processing_started_ms: i64) -> Result<usize> {
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction()?;
        let mut n = 0;
        {
            let mut del =
                tx.prepare_cached("DELETE FROM ll_pending WHERE key = ?1 AND last_event_ms = ?2")?;
            let mut restart = tx.prepare_cached(
                "UPDATE ll_pending SET first_event_ms = MAX(first_event_ms, ?3)
                 WHERE key = ?1 AND last_event_ms <> ?2",
            )?;
            for it in items {
                let deleted = del.execute(params![it.key, it.last_event_ms])?;
                if deleted == 0 {
                    restart.execute(params![it.key, it.last_event_ms, processing_started_ms])?;
                }
                n += deleted;
            }
        }
        tx.commit()?;
        Ok(n)
    }

    /// Schedules a retry with exponential backoff; parks after repeated failure (reconciliation
    /// still covers parked paths).
    pub fn retry_later(&self, item: &PendingItem, now_ms: i64, error: &str) -> Result<()> {
        let attempts = item.attempts + 1;
        let delay = if attempts >= MAX_ATTEMPTS_BEFORE_PARK {
            PARK_MS
        } else {
            (1000i64 << attempts.min(20)).min(MAX_BACKOFF_MS)
        };
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "UPDATE ll_pending SET attempts = ?3, not_before_ms = ?4, last_error = ?5
             WHERE key = ?1 AND last_event_ms = ?2",
            params![
                item.key,
                item.last_event_ms,
                attempts,
                now_ms + delay,
                error
            ],
        )?;
        Ok(())
    }

    /// Drops every pending path (used when a full reconciliation supersedes them).
    pub fn clear_pending_paths(&self) -> Result<usize> {
        let conn = self.conn.lock().unwrap();
        Ok(conn.execute(
            "DELETE FROM ll_pending WHERE substr(key, 1, length(?1)) <> ?1",
            params![VAULT_KEY_PREFIX],
        )?)
    }

    pub fn counts(&self) -> Result<QueueCounts> {
        let conn = self.conn.lock().unwrap();
        Ok(conn.query_row(
            "SELECT COUNT(*),
                    COALESCE(SUM(CASE WHEN attempts > 0 AND attempts < ?1 THEN 1 ELSE 0 END), 0),
                    COALESCE(SUM(CASE WHEN attempts >= ?1 THEN 1 ELSE 0 END), 0),
                    MIN(first_event_ms)
             FROM ll_pending",
            params![MAX_ATTEMPTS_BEFORE_PARK],
            |r| {
                Ok(QueueCounts {
                    pending: r.get(0)?,
                    retrying: r.get(1)?,
                    parked: r.get(2)?,
                    oldest_first_event_ms: r.get(3)?,
                })
            },
        )?)
    }

    pub fn get_state(&self, k: &str) -> Result<Option<String>> {
        let conn = self.conn.lock().unwrap();
        Ok(conn
            .query_row("SELECT v FROM ll_state WHERE k = ?1", params![k], |r| {
                r.get(0)
            })
            .optional()?)
    }

    pub fn set_state(&self, k: &str, v: &str) -> Result<()> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "INSERT INTO ll_state (k, v) VALUES (?1, ?2) ON CONFLICT(k) DO UPDATE SET v = excluded.v",
            params![k, v],
        )?;
        Ok(())
    }

    pub fn delete_state(&self, k: &str) -> Result<()> {
        let conn = self.conn.lock().unwrap();
        conn.execute("DELETE FROM ll_state WHERE k = ?1", params![k])?;
        Ok(())
    }

    pub fn record_job(
        &self,
        kind: &str,
        trigger: &str,
        started_ms: i64,
        finished_ms: i64,
        status: &str,
        detail: &serde_json::Value,
    ) -> Result<i64> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "INSERT INTO ll_jobs (kind, trigger, started_ms, finished_ms, status, detail_json)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            params![
                kind,
                trigger,
                started_ms,
                finished_ms,
                status,
                detail.to_string()
            ],
        )?;
        let id = conn.last_insert_rowid();
        if id % 256 == 0 {
            conn.execute(
                "DELETE FROM ll_jobs WHERE job_id <= ?1",
                params![id - KEEP_JOB_ROWS],
            )?;
        }
        Ok(id)
    }

    pub fn recent_jobs(&self, limit: usize) -> Result<Vec<JobRow>> {
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT job_id, kind, trigger, started_ms, finished_ms, status, detail_json
             FROM ll_jobs ORDER BY job_id DESC LIMIT ?1",
        )?;
        let rows = stmt.query_map(params![limit as i64], |r| {
            let detail: String = r.get(6)?;
            Ok(JobRow {
                job_id: r.get(0)?,
                kind: r.get(1)?,
                trigger: r.get(2)?,
                started_ms: r.get(3)?,
                finished_ms: r.get(4)?,
                status: r.get(5)?,
                detail: serde_json::from_str(&detail).unwrap_or(serde_json::Value::Null),
            })
        })?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    pub fn record_freshness(&self, rows: &[FreshnessRow]) -> Result<()> {
        if rows.is_empty() {
            return Ok(());
        }
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction()?;
        {
            let mut stmt = tx.prepare_cached(
                "INSERT INTO ll_freshness (artifact_id, root_label, rel_path, change, source, actor, first_event_ms, lexical_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            )?;
            for r in rows {
                stmt.execute(params![
                    r.artifact_id,
                    r.root_label,
                    r.rel_path,
                    r.change,
                    r.source,
                    r.actor,
                    r.first_event_ms,
                    r.lexical_ms
                ])?;
            }
        }
        let last: i64 =
            tx.query_row("SELECT COALESCE(MAX(seq), 0) FROM ll_freshness", [], |r| {
                r.get(0)
            })?;
        tx.execute(
            "DELETE FROM ll_freshness WHERE seq <= ?1",
            params![last - KEEP_FRESHNESS_ROWS],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Marks every lexically-indexed change up to `cutoff_ms` as resolved by a hybrid build.
    /// `included` decides between `included` / `not_semantic_eligible` (or `removed`).
    pub fn resolve_hybrid(
        &self,
        cutoff_ms: i64,
        resolved_ms: i64,
        generation_id: Option<&str>,
        build_status: &str,
        included: &std::collections::HashSet<String>,
    ) -> Result<usize> {
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction()?;
        let pending: Vec<(i64, String, String)> = {
            let mut stmt = tx.prepare(
                "SELECT seq, artifact_id, change FROM ll_freshness
                 WHERE hybrid_status IS NULL AND lexical_ms <= ?1",
            )?;
            let rows = stmt.query_map(params![cutoff_ms], |r| {
                Ok((r.get(0)?, r.get(1)?, r.get(2)?))
            })?;
            let mut v = Vec::new();
            for r in rows {
                v.push(r?);
            }
            v
        };
        {
            let mut up = tx.prepare_cached(
                "UPDATE ll_freshness SET hybrid_ms = ?2, hybrid_status = ?3, generation_id = ?4 WHERE seq = ?1",
            )?;
            for (seq, aid, change) in &pending {
                let in_gen = included.contains(aid);
                let status = match (change.as_str(), in_gen, build_status) {
                    ("removed", false, _) => "removed",
                    ("removed", true, _) => "removed_but_still_present",
                    (_, true, "PUBLISHED") => "included",
                    (_, true, _) => "included_unchanged",
                    (_, false, _) => "not_semantic_eligible",
                };
                up.execute(params![seq, resolved_ms, status, generation_id])?;
            }
        }
        tx.commit()?;
        Ok(pending.len())
    }

    pub fn lexical_latency(&self, last_n: usize) -> Result<LatencyStats> {
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT lexical_ms - first_event_ms FROM ll_freshness
             WHERE source <> 'reconcile' ORDER BY seq DESC LIMIT ?1",
        )?;
        let rows = stmt.query_map(params![last_n as i64], |r| r.get::<_, i64>(0))?;
        let mut v = Vec::new();
        for r in rows {
            v.push(r?);
        }
        Ok(latency_stats(v))
    }

    pub fn hybrid_latency(&self, last_n: usize) -> Result<LatencyStats> {
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT hybrid_ms - first_event_ms FROM ll_freshness
             WHERE hybrid_status = 'included' AND source <> 'reconcile'
             ORDER BY seq DESC LIMIT ?1",
        )?;
        let rows = stmt.query_map(params![last_n as i64], |r| r.get::<_, i64>(0))?;
        let mut v = Vec::new();
        for r in rows {
            v.push(r?);
        }
        Ok(latency_stats(v))
    }

    pub fn freshness_for(&self, artifact_id: &str) -> Result<Option<serde_json::Value>> {
        let conn = self.conn.lock().unwrap();
        Ok(conn
            .query_row(
                "SELECT change, source, actor, first_event_ms, lexical_ms, hybrid_ms, hybrid_status, generation_id, rel_path
                 FROM ll_freshness WHERE artifact_id = ?1 ORDER BY seq DESC LIMIT 1",
                params![artifact_id],
                |r| {
                    Ok(serde_json::json!({
                        "artifact_id": artifact_id,
                        "rel_path": r.get::<_, String>(8)?,
                        "change": r.get::<_, String>(0)?,
                        "source": r.get::<_, String>(1)?,
                        "actor": r.get::<_, Option<String>>(2)?,
                        "first_event_ms": r.get::<_, i64>(3)?,
                        "lexical_ms": r.get::<_, i64>(4)?,
                        "hybrid_ms": r.get::<_, Option<i64>>(5)?,
                        "hybrid_status": r.get::<_, Option<String>>(6)?,
                        "generation_id": r.get::<_, Option<String>>(7)?,
                    }))
                },
            )
            .optional()?)
    }

    pub fn unresolved_hybrid_count(&self) -> Result<i64> {
        let conn = self.conn.lock().unwrap();
        Ok(conn.query_row(
            "SELECT COUNT(*) FROM ll_freshness WHERE hybrid_status IS NULL",
            [],
            |r| r.get(0),
        )?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn req(key: &str, at: i64) -> EnqueueRequest {
        EnqueueRequest {
            key: key.into(),
            path: key.into(),
            kind: "modify".into(),
            source: "fs_watch".into(),
            actor: None,
            at_ms: at,
        }
    }

    #[cfg(windows)]
    #[test]
    fn legacy_registration_cleanup_preserves_valid_and_unrelated_work() {
        let q = DurableQueue::open_in_memory().unwrap();
        let mut bad = req(r"c:\lab\docs\repo:experiments\report.md", 1000);
        bad.kind = "v3_registration".into();
        bad.source = "v3_registration".into();
        let good = EnqueueRequest {
            key: r"c:\lab\experiments\report.md".into(),
            path: r"\\?\C:\lab\experiments\report.md".into(),
            ..bad.clone()
        };
        q.enqueue_many(&[bad, good, req("vault:policy", 1000)])
            .unwrap();
        assert_eq!(q.retire_invalid_registration_paths("reconcile").unwrap(), 1);
        assert_eq!(q.counts().unwrap().pending, 2);
        assert_eq!(
            q.get_state("reconcile").unwrap().as_deref(),
            Some("registration_path_repair")
        );
        assert_eq!(q.retire_invalid_registration_paths("reconcile").unwrap(), 0);
    }

    #[test]
    fn coalesces_debounces_and_never_loses_a_concurrent_event() {
        let q = DurableQueue::open_in_memory().unwrap();
        q.enqueue_many(&[req("a", 1000), req("a", 1500), req("b", 1200)])
            .unwrap();
        assert_eq!(q.counts().unwrap().pending, 2);
        // debounce 2000ms at t=3300 (cutoff 1300): 'b' (last 1200) is due, 'a' (last 1500) is not
        let due = q.take_due(3300, 2000, 10).unwrap();
        assert_eq!(
            due.iter().map(|d| d.key.as_str()).collect::<Vec<_>>(),
            vec!["b"]
        );
        let due = q.take_due(3600, 2000, 10).unwrap();
        assert_eq!(due.len(), 2);
        let a = due.iter().find(|d| d.key == "a").unwrap().clone();
        assert_eq!(a.first_event_ms, 1000);
        assert_eq!(a.event_count, 2);
        // a new event lands on 'a' while it is being processed
        q.enqueue_many(&[req("a", 3700)]).unwrap();
        assert_eq!(
            q.complete(&due, 3600).unwrap(),
            1,
            "only 'b' may be completed"
        );
        let left = q.take_due(10_000, 2000, 10).unwrap();
        assert_eq!(left.len(), 1);
        assert_eq!(left[0].key, "a");
        // its max-wait window restarted at the processing start, not the original first event
        assert_eq!(left[0].first_event_ms, 3600);
    }

    #[test]
    fn continuous_rewrites_cannot_starve_a_path() {
        let q = DurableQueue::open_in_memory()
            .unwrap()
            .with_max_wait_ms(30_000);
        // an event every second for 40 s: trailing debounce alone would never fire
        let mut processed_at = None;
        for t in (0..40_000i64).step_by(1000) {
            q.enqueue_many(&[req("hot.log", t)]).unwrap();
            if processed_at.is_none() && !q.take_due(t, 2000, 10).unwrap().is_empty() {
                processed_at = Some(t);
            }
        }
        assert_eq!(processed_at, Some(30_000));
        assert_eq!(q.next_due_ms(2000).unwrap(), Some(30_000));
    }

    #[test]
    fn retries_back_off_and_state_persists_across_reopen() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("q.sqlite");
        {
            let q = DurableQueue::open(&path).unwrap();
            q.enqueue_many(&[req("x", 0)]).unwrap();
            let due = q.take_due(5000, 2000, 10).unwrap();
            q.retry_later(&due[0], 5000, "sharing violation").unwrap();
            assert!(q.take_due(5500, 2000, 10).unwrap().is_empty());
            q.set_state("hybrid_dirty_since_ms", "123").unwrap();
        }
        let q = DurableQueue::open(&path).unwrap();
        assert_eq!(q.counts().unwrap().retrying, 1);
        assert_eq!(q.take_due(8000, 2000, 10).unwrap().len(), 1);
        assert_eq!(
            q.get_state("hybrid_dirty_since_ms").unwrap().as_deref(),
            Some("123")
        );
    }
}
