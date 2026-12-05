//! Durable SQLite work queue, checkpoint store, fenced leases, and idempotency ledger.
//!
//! SQLite holds operational scheduling state only; Kammi Library V1 remains the
//! authoritative evidence and custody store.
//!
//! Phase A hardened invariants:
//! - Active unexpired leases are NEVER stolen by a competing controller.
//! - `REPAIRING -> COMPLETED` is forbidden at the DB transaction layer.
//! - `COMPLETED` run transition fails closed unless all DAG tasks are `COMPLETED`
//!   and all required authoritative `idempotency_commits` are acknowledged.
//! - `BLOCKED_EXTERNAL` requires a structured `ExternalBlocker`.
//! - Tracks lock/busy retry and transaction telemetry for Phase D profiling.

use crate::dag::ExecutionPlan;
use crate::model::{
    now_ms, sha256_hex, ExternalBlocker, FaultRecord, FinalDisposition, Lane, RunAuditEvent,
    RunRecord, RunState, TaskKind, TaskRecord, TaskState,
};
use rusqlite::{params, Connection, ErrorCode, OptionalExtension, TransactionBehavior};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum StoreError {
    #[error("sqlite error: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("serialization error: {0}")]
    Serde(#[from] serde_json::Error),
    #[error("run not found: {0}")]
    RunNotFound(String),
    #[error("task not found: {run_id}/{task_key}")]
    TaskNotFound { run_id: String, task_key: String },
    #[error("illegal run state transition: {from} -> {to}")]
    IllegalRunTransition { from: RunState, to: RunState },
    #[error("illegal task state transition on {task_key}: {from:?} -> {to:?}")]
    IllegalTaskTransition {
        task_key: String,
        from: TaskState,
        to: TaskState,
    },
    #[error("BLOCKED_EXTERNAL requires a structured ExternalBlocker")]
    MissingExternalBlocker,
    #[error("cannot mark run '{run_id}' COMPLETED without acknowledged evidence: {detail}")]
    UnacknowledgedEvidence { run_id: String, detail: String },
    #[error("fencing token mismatch on {task_key}: expected {expected}, got {actual}")]
    FencingMismatch {
        task_key: String,
        expected: u64,
        actual: u64,
    },
    #[error("invalid persisted enum value: {0}")]
    InvalidPersistedValue(String),
}

/// Active fenced lease acquired by a worker/controller for a single task attempt.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TaskLease {
    pub run_id: String,
    pub task_key: String,
    pub lease_owner: String,
    pub fencing_token: u64,
    pub expires_ms: i64,
}

/// Recorded idempotent commit mapping a local commit key to a Kammi Library V1 event/artifact.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct IdempotencyCommit {
    pub run_id: String,
    pub commit_key: String,
    pub request_id: String,
    pub library_event_id: String,
    pub artifact_id: Option<String>,
    pub payload_sha256: String,
}

/// Operational SQLite performance & contention metrics.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct StoreMetrics {
    pub total_transactions: u64,
    pub busy_retries: u64,
    pub total_tx_micros: u64,
}

#[derive(Default)]
struct StoreMetricsAtomic {
    total_transactions: AtomicU64,
    busy_retries: AtomicU64,
    total_tx_micros: AtomicU64,
}

/// Thread-safe handle to the durable SQLite execution store.
#[derive(Clone)]
pub struct ExecutionStore {
    conn: Arc<Mutex<Connection>>,
    metrics: Arc<StoreMetricsAtomic>,
}

impl ExecutionStore {
    pub fn open(path: impl AsRef<Path>) -> Result<Self, StoreError> {
        let conn = Connection::open(path)?;
        Self::configure_and_migrate(conn)
    }

    pub fn open_in_memory() -> Result<Self, StoreError> {
        let conn = Connection::open_in_memory()?;
        Self::configure_and_migrate(conn)
    }

    fn configure_and_migrate(conn: Connection) -> Result<Self, StoreError> {
        conn.execute_batch(
            "
            PRAGMA journal_mode = WAL;
            PRAGMA foreign_keys = ON;
            PRAGMA synchronous = FULL;
            PRAGMA busy_timeout = 5000;
            PRAGMA temp_store = MEMORY;
            PRAGMA cache_size = -16384;
            PRAGMA mmap_size = 67108864;

            CREATE TABLE IF NOT EXISTS runs (
                run_id TEXT PRIMARY KEY,
                contract_id TEXT NOT NULL,
                contract_sha256 TEXT NOT NULL,
                state TEXT NOT NULL,
                blocker_json TEXT,
                last_fault_json TEXT,
                disposition_json TEXT,
                created_ms INTEGER NOT NULL,
                updated_ms INTEGER NOT NULL
            );

            CREATE TABLE IF NOT EXISTS tasks (
                run_id TEXT NOT NULL,
                task_key TEXT NOT NULL,
                lane TEXT NOT NULL,
                kind_json TEXT NOT NULL,
                state TEXT NOT NULL,
                attempt_count INTEGER NOT NULL DEFAULT 0,
                max_attempts INTEGER NOT NULL,
                repair_count INTEGER NOT NULL DEFAULT 0,
                max_repairs INTEGER NOT NULL,
                fencing_token INTEGER NOT NULL DEFAULT 0,
                lease_owner TEXT,
                lease_expires_ms INTEGER,
                output_json TEXT,
                output_sha256 TEXT,
                last_fault_json TEXT,
                blocker_json TEXT,
                PRIMARY KEY (run_id, task_key),
                FOREIGN KEY (run_id) REFERENCES runs(run_id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS task_deps (
                run_id TEXT NOT NULL,
                task_key TEXT NOT NULL,
                depends_on_key TEXT NOT NULL,
                PRIMARY KEY (run_id, task_key, depends_on_key),
                FOREIGN KEY (run_id, task_key) REFERENCES tasks(run_id, task_key) ON DELETE CASCADE,
                FOREIGN KEY (run_id, depends_on_key) REFERENCES tasks(run_id, task_key) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS idempotency_commits (
                run_id TEXT NOT NULL,
                commit_key TEXT NOT NULL,
                request_id TEXT NOT NULL,
                library_event_id TEXT NOT NULL,
                artifact_id TEXT,
                payload_sha256 TEXT NOT NULL,
                committed_ms INTEGER NOT NULL,
                PRIMARY KEY (run_id, commit_key),
                FOREIGN KEY (run_id) REFERENCES runs(run_id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS run_events (
                seq INTEGER PRIMARY KEY AUTOINCREMENT,
                run_id TEXT NOT NULL,
                task_key TEXT,
                event_type TEXT NOT NULL,
                actor TEXT NOT NULL,
                detail_json TEXT NOT NULL,
                timestamp_ms INTEGER NOT NULL,
                FOREIGN KEY (run_id) REFERENCES runs(run_id) ON DELETE CASCADE
            );

            CREATE INDEX IF NOT EXISTS idx_tasks_run_state ON tasks(run_id, state);
            CREATE INDEX IF NOT EXISTS idx_task_deps_run_dep ON task_deps(run_id, depends_on_key);
            CREATE INDEX IF NOT EXISTS idx_run_events_run_seq ON run_events(run_id, seq);
            ",
        )?;
        Ok(Self {
            conn: Arc::new(Mutex::new(conn)),
            metrics: Arc::new(StoreMetricsAtomic::default()),
        })
    }

    pub fn metrics(&self) -> StoreMetrics {
        StoreMetrics {
            total_transactions: self.metrics.total_transactions.load(Ordering::Relaxed),
            busy_retries: self.metrics.busy_retries.load(Ordering::Relaxed),
            total_tx_micros: self.metrics.total_tx_micros.load(Ordering::Relaxed),
        }
    }

    /// Execute an immediate SQLite write transaction with explicit `SQLITE_BUSY` retry accounting.
    fn with_write_tx<T, F>(&self, mut f: F) -> Result<T, StoreError>
    where
        F: FnMut(&rusqlite::Transaction<'_>) -> Result<T, StoreError>,
    {
        let start = std::time::Instant::now();
        for attempt in 0..16 {
            let outcome: Result<Option<T>, StoreError> = {
                let mut conn = self.conn.lock().expect("store mutex poisoned");
                let r = match conn.transaction_with_behavior(TransactionBehavior::Immediate) {
                    Ok(tx) => {
                        let res = f(&tx);
                        match res {
                            Ok(val) => match tx.commit() {
                                Ok(()) => Ok(Some(val)),
                                Err(e) if is_busy(&e) && attempt < 15 => Ok(None),
                                Err(e) => Err(StoreError::Sqlite(e)),
                            },
                            Err(StoreError::Sqlite(ref e)) if is_busy(e) && attempt < 15 => {
                                Ok(None)
                            }
                            Err(err) => Err(err),
                        }
                    }
                    Err(e) if is_busy(&e) && attempt < 15 => Ok(None),
                    Err(e) => Err(StoreError::Sqlite(e)),
                };
                r
            };
            match outcome? {
                Some(val) => {
                    self.metrics
                        .total_transactions
                        .fetch_add(1, Ordering::Relaxed);
                    self.metrics
                        .total_tx_micros
                        .fetch_add(start.elapsed().as_micros() as u64, Ordering::Relaxed);
                    return Ok(val);
                }
                None => {
                    self.metrics.busy_retries.fetch_add(1, Ordering::Relaxed);
                    std::thread::sleep(std::time::Duration::from_millis(5));
                }
            }
        }
        Err(StoreError::Sqlite(rusqlite::Error::SqliteFailure(
            rusqlite::ffi::Error::new(rusqlite::ffi::SQLITE_BUSY),
            Some("SQLite busy retries exhausted".into()),
        )))
    }

    /// Persist a newly compiled `ExecutionPlan` with a durable `run_id`.
    /// Root tasks (zero dependencies) enter `READY`; downstream tasks enter `PENDING`.
    pub fn create_run(
        &self,
        run_id: &str,
        plan: &ExecutionPlan,
        actor: &str,
    ) -> Result<RunRecord, StoreError> {
        let ts = now_ms();
        self.with_write_tx(|tx| {
            tx.execute(
                "INSERT INTO runs (run_id, contract_id, contract_sha256, state, created_ms, updated_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![
                    run_id,
                    plan.contract_id,
                    plan.contract_sha256,
                    RunState::Ready.as_str(),
                    ts,
                    ts
                ],
            )?;

            for task in &plan.tasks {
                let initial_state = if task.depends_on.is_empty() {
                    TaskState::Ready
                } else {
                    TaskState::Pending
                };
                let kind_json = serde_json::to_string(&task.kind)?;
                tx.execute(
                    "INSERT INTO tasks (
                        run_id, task_key, lane, kind_json, state,
                        attempt_count, max_attempts, repair_count, max_repairs, fencing_token
                     ) VALUES (?1, ?2, ?3, ?4, ?5, 0, ?6, 0, ?7, 0)",
                    params![
                        run_id,
                        task.task_key,
                        task.lane.as_str(),
                        kind_json,
                        initial_state.as_str(),
                        task.max_attempts,
                        task.max_repairs
                    ],
                )?;
            }

            for task in &plan.tasks {
                for dep in &task.depends_on {
                    tx.execute(
                        "INSERT INTO task_deps (run_id, task_key, depends_on_key) VALUES (?1, ?2, ?3)",
                        params![run_id, task.task_key, dep],
                    )?;
                }
            }

            Self::append_event_tx(
                tx,
                run_id,
                None,
                "RUN_CREATED",
                actor,
                &serde_json::json!({
                    "contract_id": plan.contract_id,
                    "contract_sha256": plan.contract_sha256,
                    "task_count": plan.tasks.len(),
                }),
                ts,
            )?;
            Ok(())
        })?;
        self.get_run(run_id)
    }

    pub fn get_run(&self, run_id: &str) -> Result<RunRecord, StoreError> {
        let conn = self.conn.lock().expect("store mutex poisoned");
        let row = conn
            .query_row(
                "SELECT run_id, contract_id, contract_sha256, state, blocker_json, last_fault_json,
                        disposition_json, created_ms, updated_ms
                 FROM runs WHERE run_id = ?1",
                params![run_id],
                |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, String>(2)?,
                        r.get::<_, String>(3)?,
                        r.get::<_, Option<String>>(4)?,
                        r.get::<_, Option<String>>(5)?,
                        r.get::<_, Option<String>>(6)?,
                        r.get::<_, i64>(7)?,
                        r.get::<_, i64>(8)?,
                    ))
                },
            )
            .optional()?
            .ok_or_else(|| StoreError::RunNotFound(run_id.to_string()))?;

        let state = RunState::parse(&row.3).map_err(StoreError::InvalidPersistedValue)?;
        let blocker = row
            .4
            .as_deref()
            .map(serde_json::from_str::<ExternalBlocker>)
            .transpose()?;
        let last_fault = row
            .5
            .as_deref()
            .map(serde_json::from_str::<FaultRecord>)
            .transpose()?;
        let disposition = row
            .6
            .as_deref()
            .map(serde_json::from_str::<FinalDisposition>)
            .transpose()?;

        Ok(RunRecord {
            run_id: row.0,
            contract_id: row.1,
            contract_sha256: row.2,
            state,
            blocker,
            last_fault,
            disposition,
            created_ms: row.7,
            updated_ms: row.8,
        })
    }

    pub fn list_tasks(&self, run_id: &str) -> Result<Vec<TaskRecord>, StoreError> {
        let conn = self.conn.lock().expect("store mutex poisoned");
        let mut stmt = conn.prepare_cached(
            "SELECT run_id, task_key, lane, kind_json, state,
                    attempt_count, max_attempts, repair_count, max_repairs,
                    fencing_token, lease_owner, lease_expires_ms,
                    output_json, output_sha256, last_fault_json, blocker_json
             FROM tasks WHERE run_id = ?1 ORDER BY task_key",
        )?;
        let rows = stmt
            .query_map(params![run_id], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, u32>(5)?,
                    r.get::<_, u32>(6)?,
                    r.get::<_, u32>(7)?,
                    r.get::<_, u32>(8)?,
                    r.get::<_, u64>(9)?,
                    r.get::<_, Option<String>>(10)?,
                    r.get::<_, Option<i64>>(11)?,
                    r.get::<_, Option<String>>(12)?,
                    r.get::<_, Option<String>>(13)?,
                    r.get::<_, Option<String>>(14)?,
                    r.get::<_, Option<String>>(15)?,
                ))
            })?
            .collect::<Result<Vec<_>, _>>()?;

        // Single batch query for all dependencies of `run_id` (eliminates 1+N query pattern).
        let mut dep_map: std::collections::HashMap<String, Vec<String>> =
            std::collections::HashMap::with_capacity(rows.len());
        {
            let mut dep_stmt = conn.prepare_cached(
                "SELECT task_key, depends_on_key FROM task_deps WHERE run_id = ?1 ORDER BY task_key, depends_on_key",
            )?;
            let mut dep_rows = dep_stmt.query(params![run_id])?;
            while let Some(d) = dep_rows.next()? {
                let tk: String = d.get(0)?;
                let dep: String = d.get(1)?;
                dep_map.entry(tk).or_default().push(dep);
            }
        }

        let mut out = Vec::with_capacity(rows.len());
        for row in rows {
            let deps = dep_map.remove(&row.1).unwrap_or_default();
            let lane = Lane::parse(&row.2).map_err(StoreError::InvalidPersistedValue)?;
            let kind: TaskKind = serde_json::from_str(&row.3)?;
            let state = TaskState::parse(&row.4).map_err(StoreError::InvalidPersistedValue)?;
            let output_json = row
                .12
                .as_deref()
                .map(serde_json::from_str::<Value>)
                .transpose()?;
            let last_fault = row
                .14
                .as_deref()
                .map(serde_json::from_str::<FaultRecord>)
                .transpose()?;
            let blocker = row
                .15
                .as_deref()
                .map(serde_json::from_str::<ExternalBlocker>)
                .transpose()?;

            out.push(TaskRecord {
                run_id: row.0,
                task_key: row.1,
                lane,
                kind,
                state,
                depends_on: deps,
                attempt_count: row.5,
                max_attempts: row.6,
                repair_count: row.7,
                max_repairs: row.8,
                fencing_token: row.9,
                lease_owner: row.10,
                lease_expires_ms: row.11,
                output_json,
                output_sha256: row.13,
                last_fault,
                blocker,
            });
        }
        Ok(out)
    }

    pub fn get_task(&self, run_id: &str, task_key: &str) -> Result<TaskRecord, StoreError> {
        let conn = self.conn.lock().expect("store mutex poisoned");
        let mut stmt = conn.prepare_cached(
            "SELECT run_id, task_key, lane, kind_json, state,
                    attempt_count, max_attempts, repair_count, max_repairs,
                    fencing_token, lease_owner, lease_expires_ms,
                    output_json, output_sha256, last_fault_json, blocker_json
             FROM tasks WHERE run_id = ?1 AND task_key = ?2",
        )?;
        let row = stmt
            .query_row(params![run_id, task_key], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, u32>(5)?,
                    r.get::<_, u32>(6)?,
                    r.get::<_, u32>(7)?,
                    r.get::<_, u32>(8)?,
                    r.get::<_, u64>(9)?,
                    r.get::<_, Option<String>>(10)?,
                    r.get::<_, Option<i64>>(11)?,
                    r.get::<_, Option<String>>(12)?,
                    r.get::<_, Option<String>>(13)?,
                    r.get::<_, Option<String>>(14)?,
                    r.get::<_, Option<String>>(15)?,
                ))
            })
            .optional()?
            .ok_or_else(|| StoreError::TaskNotFound {
                run_id: run_id.to_string(),
                task_key: task_key.to_string(),
            })?;

        let mut dep_stmt = conn.prepare_cached(
            "SELECT depends_on_key FROM task_deps WHERE run_id = ?1 AND task_key = ?2 ORDER BY depends_on_key",
        )?;
        let deps = dep_stmt
            .query_map(params![run_id, task_key], |d| d.get::<_, String>(0))?
            .collect::<Result<Vec<_>, _>>()?;

        let lane = Lane::parse(&row.2).map_err(StoreError::InvalidPersistedValue)?;
        let kind: TaskKind = serde_json::from_str(&row.3)?;
        let state = TaskState::parse(&row.4).map_err(StoreError::InvalidPersistedValue)?;
        let output_json = row
            .12
            .as_deref()
            .map(serde_json::from_str::<Value>)
            .transpose()?;
        let last_fault = row
            .14
            .as_deref()
            .map(serde_json::from_str::<FaultRecord>)
            .transpose()?;
        let blocker = row
            .15
            .as_deref()
            .map(serde_json::from_str::<ExternalBlocker>)
            .transpose()?;

        Ok(TaskRecord {
            run_id: row.0,
            task_key: row.1,
            lane,
            kind,
            state,
            depends_on: deps,
            attempt_count: row.5,
            max_attempts: row.6,
            repair_count: row.7,
            max_repairs: row.8,
            fencing_token: row.9,
            lease_owner: row.10,
            lease_expires_ms: row.11,
            output_json,
            output_sha256: row.13,
            last_fault,
            blocker,
        })
    }

    /// Guarded run-level state transition.
    ///
    /// When `next == RunState::Completed`, enforces at the DB layer that:
    /// 1. Every task in `run_id` is in `COMPLETED` state,
    /// 2. Every commit key in `required_commit_keys` exists in `idempotency_commits`
    ///    with a non-empty `library_event_id`.
    pub fn transition_run_state(
        &self,
        run_id: &str,
        next: RunState,
        blocker: Option<&ExternalBlocker>,
        fault: Option<&FaultRecord>,
        disposition: Option<&FinalDisposition>,
        required_commit_keys: &[&str],
        actor: &str,
        reason: &str,
    ) -> Result<(), StoreError> {
        if next == RunState::BlockedExternal && blocker.is_none() {
            return Err(StoreError::MissingExternalBlocker);
        }
        let blocker_json = blocker.map(serde_json::to_string).transpose()?;
        let fault_json = fault.map(serde_json::to_string).transpose()?;
        let disp_json = disposition.map(serde_json::to_string).transpose()?;

        self.with_write_tx(|tx| {
            let cur_s: String = tx
                .query_row(
                    "SELECT state FROM runs WHERE run_id = ?1",
                    params![run_id],
                    |r| r.get(0),
                )
                .optional()?
                .ok_or_else(|| StoreError::RunNotFound(run_id.to_string()))?;
            let cur = RunState::parse(&cur_s).map_err(StoreError::InvalidPersistedValue)?;
            if !cur.can_transition_to(next) {
                return Err(StoreError::IllegalRunTransition { from: cur, to: next });
            }

            if next == RunState::Completed {
                let incomplete_count: i64 = tx.query_row(
                    "SELECT COUNT(*) FROM tasks WHERE run_id = ?1 AND state != 'COMPLETED'",
                    params![run_id],
                    |r| r.get(0),
                )?;
                if incomplete_count > 0 {
                    return Err(StoreError::UnacknowledgedEvidence {
                        run_id: run_id.to_string(),
                        detail: format!("{incomplete_count} tasks are not COMPLETED"),
                    });
                }
                for req_key in required_commit_keys {
                    let acked: Option<String> = tx
                        .query_row(
                            "SELECT library_event_id FROM idempotency_commits
                             WHERE run_id = ?1 AND commit_key = ?2",
                            params![run_id, req_key],
                            |r| r.get(0),
                        )
                        .optional()?;
                    if acked.as_deref().unwrap_or("").is_empty() {
                        return Err(StoreError::UnacknowledgedEvidence {
                            run_id: run_id.to_string(),
                            detail: format!("missing acknowledged Library commit '{req_key}'"),
                        });
                    }
                }
                if let Some(d) = disposition {
                    if d.library_result_seal.is_empty() {
                        return Err(StoreError::UnacknowledgedEvidence {
                            run_id: run_id.to_string(),
                            detail: "disposition missing library_result_seal".into(),
                        });
                    }
                }
            }

            let ts = now_ms();
            tx.execute(
                "UPDATE runs SET state = ?1, blocker_json = COALESCE(?2, blocker_json),
                 last_fault_json = COALESCE(?3, last_fault_json),
                 disposition_json = COALESCE(?4, disposition_json), updated_ms = ?5
                 WHERE run_id = ?6",
                params![
                    next.as_str(),
                    blocker_json,
                    fault_json,
                    disp_json,
                    ts,
                    run_id
                ],
            )?;
            Self::append_event_tx(
                tx,
                run_id,
                None,
                "RUN_STATE_TRANSITION",
                actor,
                &serde_json::json!({ "from": cur.as_str(), "to": next.as_str(), "reason": reason }),
                ts,
            )?;
            Ok(())
        })
    }

    /// Promote any `PENDING` tasks whose dependencies are all `COMPLETED` to `READY`.
    pub fn promote_runnable_tasks(
        &self,
        run_id: &str,
        actor: &str,
    ) -> Result<Vec<String>, StoreError> {
        let tasks = self.list_tasks(run_id)?;
        let runnable = crate::dag::newly_runnable_tasks(&tasks);
        if runnable.is_empty() {
            return Ok(runnable);
        }
        let ts = now_ms();
        self.with_write_tx(|tx| {
            let mut promoted = Vec::new();
            for key in &runnable {
                let changed = tx.execute(
                    "UPDATE tasks SET state = 'READY' WHERE run_id = ?1 AND task_key = ?2 AND state = 'PENDING'",
                    params![run_id, key],
                )?;
                if changed > 0 {
                    Self::append_event_tx(
                        tx,
                        run_id,
                        Some(key),
                        "TASK_READY",
                        actor,
                        &serde_json::json!({ "reason": "all_dependencies_completed" }),
                        ts,
                    )?;
                    promoted.push(key.clone());
                }
            }
            Ok(promoted)
        })
    }

    /// Acquire a fenced lease on a `READY` task, atomically incrementing `fencing_token`
    /// and `attempt_count` and moving the task to `RUNNING`.
    pub fn acquire_task_lease(
        &self,
        run_id: &str,
        task_key: &str,
        lease_owner: &str,
        lease_ttl_ms: i64,
    ) -> Result<TaskLease, StoreError> {
        self.with_write_tx(|tx| {
            let (cur_s, cur_fence): (String, u64) = tx
                .query_row(
                    "SELECT state, fencing_token FROM tasks WHERE run_id = ?1 AND task_key = ?2",
                    params![run_id, task_key],
                    |r| Ok((r.get(0)?, r.get(1)?)),
                )
                .optional()?
                .ok_or_else(|| StoreError::TaskNotFound {
                    run_id: run_id.to_string(),
                    task_key: task_key.to_string(),
                })?;
            let cur = TaskState::parse(&cur_s).map_err(StoreError::InvalidPersistedValue)?;
            if cur != TaskState::Ready {
                return Err(StoreError::IllegalTaskTransition {
                    task_key: task_key.to_string(),
                    from: cur,
                    to: TaskState::Running,
                });
            }
            let next_fence = cur_fence + 1;
            let ts = now_ms();
            let expires_ms = ts + lease_ttl_ms;
            tx.execute(
                "UPDATE tasks
                 SET state = 'RUNNING', attempt_count = attempt_count + 1,
                     fencing_token = ?1, lease_owner = ?2, lease_expires_ms = ?3
                 WHERE run_id = ?4 AND task_key = ?5",
                params![next_fence, lease_owner, expires_ms, run_id, task_key],
            )?;
            Self::append_event_tx(
                tx,
                run_id,
                Some(task_key),
                "TASK_LEASE_ACQUIRED",
                lease_owner,
                &serde_json::json!({ "fencing_token": next_fence, "expires_ms": expires_ms }),
                ts,
            )?;
            Ok(TaskLease {
                run_id: run_id.to_string(),
                task_key: task_key.to_string(),
                lease_owner: lease_owner.to_string(),
                fencing_token: next_fence,
                expires_ms,
            })
        })
    }

    /// Verify that a held lease is still the active fencing token in SQLite.
    pub fn verify_lease_current(&self, lease: &TaskLease) -> Result<(), StoreError> {
        let conn = self.conn.lock().expect("store mutex poisoned");
        let (cur_s, cur_fence, cur_owner): (String, u64, Option<String>) = conn
            .query_row(
                "SELECT state, fencing_token, lease_owner FROM tasks WHERE run_id = ?1 AND task_key = ?2",
                params![lease.run_id, lease.task_key],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()?
            .ok_or_else(|| StoreError::TaskNotFound {
                run_id: lease.run_id.clone(),
                task_key: lease.task_key.clone(),
            })?;
        let cur = TaskState::parse(&cur_s).map_err(StoreError::InvalidPersistedValue)?;
        if cur_fence != lease.fencing_token
            || cur != TaskState::Running
            || cur_owner.as_deref() != Some(lease.lease_owner.as_str())
        {
            return Err(StoreError::FencingMismatch {
                task_key: lease.task_key.clone(),
                expected: cur_fence,
                actual: lease.fencing_token,
            });
        }
        Ok(())
    }

    /// Renew an actively held `RUNNING` task lease with strict owner + fencing-token verification.
    ///
    /// Rejects stale owners or superseded fencing tokens with `StoreError::FencingMismatch`
    /// so a partitioned/stale worker can NEVER resurrect an expired or reclaimed lease.
    pub fn renew_task_lease(
        &self,
        lease: &TaskLease,
        extend_ttl_ms: i64,
    ) -> Result<i64, StoreError> {
        self.with_write_tx(|tx| {
            let (cur_s, cur_fence, cur_owner): (String, u64, Option<String>) = tx
                .query_row(
                    "SELECT state, fencing_token, lease_owner FROM tasks WHERE run_id = ?1 AND task_key = ?2",
                    params![lease.run_id, lease.task_key],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
                )
                .optional()?
                .ok_or_else(|| StoreError::TaskNotFound {
                    run_id: lease.run_id.clone(),
                    task_key: lease.task_key.clone(),
                })?;
            let cur = TaskState::parse(&cur_s).map_err(StoreError::InvalidPersistedValue)?;
            if cur != TaskState::Running
                || cur_fence != lease.fencing_token
                || cur_owner.as_deref() != Some(lease.lease_owner.as_str())
            {
                return Err(StoreError::FencingMismatch {
                    task_key: lease.task_key.clone(),
                    expected: cur_fence,
                    actual: lease.fencing_token,
                });
            }
            let new_expires = now_ms() + extend_ttl_ms;
            tx.execute(
                "UPDATE tasks SET lease_expires_ms = ?1 WHERE run_id = ?2 AND task_key = ?3",
                params![new_expires, lease.run_id, lease.task_key],
            )?;
            Ok(new_expires)
        })
    }

    /// Complete a `RUNNING` task with a verified fencing token and checkpoint output JSON.
    pub fn complete_task(&self, lease: &TaskLease, output: &Value) -> Result<String, StoreError> {
        let output_str = serde_json::to_string(output)?;
        let output_sha = sha256_hex(output_str.as_bytes());
        self.with_write_tx(|tx| {
            let (cur_s, cur_fence, cur_owner): (String, u64, Option<String>) = tx
                .query_row(
                    "SELECT state, fencing_token, lease_owner FROM tasks WHERE run_id = ?1 AND task_key = ?2",
                    params![lease.run_id, lease.task_key],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
                )
                .optional()?
                .ok_or_else(|| StoreError::TaskNotFound {
                    run_id: lease.run_id.clone(),
                    task_key: lease.task_key.clone(),
                })?;
            let cur = TaskState::parse(&cur_s).map_err(StoreError::InvalidPersistedValue)?;
            if !cur.can_transition_to(TaskState::Completed) {
                return Err(StoreError::IllegalTaskTransition {
                    task_key: lease.task_key.clone(),
                    from: cur,
                    to: TaskState::Completed,
                });
            }
            if cur_fence != lease.fencing_token
                || cur_owner.as_deref() != Some(lease.lease_owner.as_str())
            {
                return Err(StoreError::FencingMismatch {
                    task_key: lease.task_key.clone(),
                    expected: cur_fence,
                    actual: lease.fencing_token,
                });
            }

            let ts = now_ms();
            tx.execute(
                "UPDATE tasks
                 SET state = 'COMPLETED', output_json = ?1, output_sha256 = ?2,
                     lease_owner = NULL, lease_expires_ms = NULL, last_fault_json = NULL, blocker_json = NULL
                 WHERE run_id = ?3 AND task_key = ?4",
                params![output_str, output_sha, lease.run_id, lease.task_key],
            )?;
            Self::append_event_tx(
                tx,
                &lease.run_id,
                Some(&lease.task_key),
                "TASK_COMPLETED",
                &lease.lease_owner,
                &serde_json::json!({ "fencing_token": lease.fencing_token, "output_sha256": output_sha }),
                ts,
            )?;

            // Atomically promote any newly-unblocked PENDING dependents inside the SAME write tx,
            // eliminating redundant separate promotion transactions and fsyncs!
            let newly_ready: Vec<String> = {
                let mut stmt = tx.prepare_cached(
                    "SELECT d.task_key
                     FROM task_deps d
                     JOIN tasks t ON t.run_id = d.run_id AND t.task_key = d.task_key
                     WHERE d.run_id = ?1
                       AND d.depends_on_key = ?2
                       AND t.state = 'PENDING'
                       AND NOT EXISTS (
                           SELECT 1
                           FROM task_deps d2
                           JOIN tasks t2 ON t2.run_id = d2.run_id AND t2.task_key = d2.depends_on_key
                           WHERE d2.run_id = d.run_id
                             AND d2.task_key = d.task_key
                             AND t2.state != 'COMPLETED'
                       )
                     ORDER BY d.task_key",
                )?;
                let rows = stmt
                    .query_map(params![lease.run_id, lease.task_key], |r| r.get::<_, String>(0))?
                    .collect::<Result<Vec<_>, _>>()?;
                rows
            };
            for dep_key in newly_ready {
                let changed = tx.execute(
                    "UPDATE tasks SET state = 'READY' WHERE run_id = ?1 AND task_key = ?2 AND state = 'PENDING'",
                    params![lease.run_id, dep_key],
                )?;
                if changed > 0 {
                    Self::append_event_tx(
                        tx,
                        &lease.run_id,
                        Some(&dep_key),
                        "TASK_READY",
                        &lease.lease_owner,
                        &serde_json::json!({ "reason": "all_dependencies_completed" }),
                        ts,
                    )?;
                }
            }
            Ok(output_sha.clone())
        })
    }

    /// Guarded task transition (for entering `REPAIRING`, returning `REPAIRING -> READY`,
    /// entering `WAITING_DEPENDENCY`, `BLOCKED_EXTERNAL`, or `FAILED_TERMINAL`).
    ///
    /// Enforces `Repairing -> Completed` prohibition at the database layer.
    pub fn transition_task_state(
        &self,
        run_id: &str,
        task_key: &str,
        next: TaskState,
        expected_fence: Option<u64>,
        increment_repair: bool,
        fault: Option<&FaultRecord>,
        blocker: Option<&ExternalBlocker>,
        actor: &str,
        reason: &str,
    ) -> Result<(), StoreError> {
        if next == TaskState::BlockedExternal && blocker.is_none() {
            return Err(StoreError::MissingExternalBlocker);
        }
        let fault_json = fault.map(serde_json::to_string).transpose()?;
        let blocker_json = blocker.map(serde_json::to_string).transpose()?;
        let rep_inc: u32 = if increment_repair { 1 } else { 0 };

        self.with_write_tx(|tx| {
            let (cur_s, cur_fence): (String, u64) = tx
                .query_row(
                    "SELECT state, fencing_token FROM tasks WHERE run_id = ?1 AND task_key = ?2",
                    params![run_id, task_key],
                    |r| Ok((r.get(0)?, r.get(1)?)),
                )
                .optional()?
                .ok_or_else(|| StoreError::TaskNotFound {
                    run_id: run_id.to_string(),
                    task_key: task_key.to_string(),
                })?;
            let cur = TaskState::parse(&cur_s).map_err(StoreError::InvalidPersistedValue)?;
            if !cur.can_transition_to(next) {
                return Err(StoreError::IllegalTaskTransition {
                    task_key: task_key.to_string(),
                    from: cur,
                    to: next,
                });
            }
            if let Some(exp) = expected_fence {
                if cur_fence != exp {
                    return Err(StoreError::FencingMismatch {
                        task_key: task_key.to_string(),
                        expected: cur_fence,
                        actual: exp,
                    });
                }
            }
            let ts = now_ms();
            tx.execute(
                "UPDATE tasks
                 SET state = ?1,
                     repair_count = repair_count + ?2,
                     lease_owner = NULL,
                     lease_expires_ms = NULL,
                     last_fault_json = COALESCE(?3, last_fault_json),
                     blocker_json = ?4
                 WHERE run_id = ?5 AND task_key = ?6",
                params![next.as_str(), rep_inc, fault_json, blocker_json, run_id, task_key],
            )?;
            Self::append_event_tx(
                tx,
                run_id,
                Some(task_key),
                "TASK_STATE_TRANSITION",
                actor,
                &serde_json::json!({
                    "from": cur.as_str(),
                    "to": next.as_str(),
                    "reason": reason,
                    "increment_repair": increment_repair,
                }),
                ts,
            )?;
            Ok(())
        })
    }

    /// Reclaim ONLY expired (or unowned) leases — NEVER steals a live unexpired lease
    /// held by a competing healthy controller!
    ///
    /// Pass `force_dead_owner = Some(dead_id)` ONLY when an external process supervisor
    /// has confirmed that `dead_id` actually terminated (e.g., OS process exit/kill).
    pub fn recover_expired_leases(
        &self,
        run_id: &str,
        new_controller_id: &str,
        force_dead_owner: Option<&str>,
    ) -> Result<Vec<String>, StoreError> {
        // Fast indexed read-only pre-check: avoid opening a BEGIN IMMEDIATE write transaction
        // (and WAL fsync) when zero tasks are eligible for lease reclamation.
        {
            let ts = now_ms();
            let conn = self.conn.lock().expect("store mutex poisoned");
            let mut stmt = conn.prepare_cached(
                "SELECT EXISTS(
                    SELECT 1 FROM tasks
                    WHERE run_id = ?1
                      AND state IN ('RUNNING', 'REPAIRING')
                      AND (lease_owner IS NULL
                           OR lease_expires_ms <= ?2
                           OR (?3 IS NOT NULL AND lease_owner = ?3))
                )",
            )?;
            let has_expired: i64 = stmt.query_row(params![run_id, ts, force_dead_owner], |r| r.get(0))?;
            if has_expired == 0 {
                return Ok(Vec::new());
            }
        }

        self.with_write_tx(|tx| {
            let ts = now_ms();
            let interrupted: Vec<(String, String, u64)> = {
                let mut stmt = tx.prepare(
                    "SELECT task_key, state, fencing_token FROM tasks
                     WHERE run_id = ?1
                       AND state IN ('RUNNING', 'REPAIRING')
                       AND (lease_owner IS NULL
                            OR lease_expires_ms <= ?2
                            OR (?3 IS NOT NULL AND lease_owner = ?3))",
                )?;
                let rows = stmt
                    .query_map(params![run_id, ts, force_dead_owner], |r| {
                        Ok((r.get(0)?, r.get(1)?, r.get(2)?))
                    })?
                    .collect::<Result<Vec<_>, _>>()?;
                rows
            };

            let mut recovered = Vec::with_capacity(interrupted.len());
            for (key, prev_state, old_fence) in interrupted {
                let new_fence = old_fence + 1;
                tx.execute(
                    "UPDATE tasks
                     SET state = 'READY', fencing_token = ?1, lease_owner = NULL, lease_expires_ms = NULL
                     WHERE run_id = ?2 AND task_key = ?3",
                    params![new_fence, run_id, key],
                )?;
                Self::append_event_tx(
                    tx,
                    run_id,
                    Some(&key),
                    "CRASH_RECOVERY_RECLAIMED",
                    new_controller_id,
                    &serde_json::json!({
                        "previous_state": prev_state,
                        "old_fencing_token": old_fence,
                        "new_fencing_token": new_fence,
                    }),
                    ts,
                )?;
                recovered.push(key);
            }

            if !recovered.is_empty() {
                let run_state_s: String = tx
                    .query_row("SELECT state FROM runs WHERE run_id = ?1", params![run_id], |r| {
                        r.get(0)
                    })
                    .optional()?
                    .ok_or_else(|| StoreError::RunNotFound(run_id.to_string()))?;
                let run_state =
                    RunState::parse(&run_state_s).map_err(StoreError::InvalidPersistedValue)?;
                if matches!(run_state, RunState::Running | RunState::Repairing) {
                    tx.execute(
                        "UPDATE runs SET state = 'READY', updated_ms = ?1 WHERE run_id = ?2",
                        params![ts, run_id],
                    )?;
                    Self::append_event_tx(
                        tx,
                        run_id,
                        None,
                        "RUN_RECOVERED_AFTER_RESTART",
                        new_controller_id,
                        &serde_json::json!({ "recovered_tasks": recovered }),
                        ts,
                    )?;
                }
            }

            Ok(recovered)
        })
    }

    /// Force-expire all active leases for a run (test/admin utility simulating TTL expiry).
    pub fn force_expire_leases(&self, run_id: &str) -> Result<usize, StoreError> {
        self.with_write_tx(|tx| {
            let n = tx.execute(
                "UPDATE tasks SET lease_expires_ms = 0 WHERE run_id = ?1 AND state IN ('RUNNING', 'REPAIRING')",
                params![run_id],
            )?;
            Ok(n)
        })
    }

    pub fn lookup_commit(
        &self,
        run_id: &str,
        commit_key: &str,
    ) -> Result<Option<IdempotencyCommit>, StoreError> {
        let conn = self.conn.lock().expect("store mutex poisoned");
        let row = conn
            .query_row(
                "SELECT run_id, commit_key, request_id, library_event_id, artifact_id, payload_sha256
                 FROM idempotency_commits WHERE run_id = ?1 AND commit_key = ?2",
                params![run_id, commit_key],
                |r| {
                    Ok(IdempotencyCommit {
                        run_id: r.get(0)?,
                        commit_key: r.get(1)?,
                        request_id: r.get(2)?,
                        library_event_id: r.get(3)?,
                        artifact_id: r.get(4)?,
                        payload_sha256: r.get(5)?,
                    })
                },
            )
            .optional()?;
        Ok(row)
    }

    pub fn record_commit(&self, commit: &IdempotencyCommit) -> Result<(), StoreError> {
        let ts = now_ms();
        self.with_write_tx(|tx| {
            tx.execute(
                "INSERT OR IGNORE INTO idempotency_commits
                 (run_id, commit_key, request_id, library_event_id, artifact_id, payload_sha256, committed_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
                params![
                    commit.run_id,
                    commit.commit_key,
                    commit.request_id,
                    commit.library_event_id,
                    commit.artifact_id,
                    commit.payload_sha256,
                    ts
                ],
            )?;
            Ok(())
        })
    }

    /// Append a synthetic audit event (also used by Phase D large-history benchmarks).
    pub fn append_audit_event(
        &self,
        run_id: &str,
        task_key: Option<&str>,
        event_type: &str,
        actor: &str,
        detail: &Value,
    ) -> Result<(), StoreError> {
        let ts = now_ms();
        self.with_write_tx(|tx| Self::append_event_tx(tx, run_id, task_key, event_type, actor, detail, ts))
    }

    pub fn list_events(&self, run_id: &str) -> Result<Vec<RunAuditEvent>, StoreError> {
        let conn = self.conn.lock().expect("store mutex poisoned");
        let mut stmt = conn.prepare_cached(
            "SELECT seq, run_id, task_key, event_type, actor, detail_json, timestamp_ms
             FROM run_events WHERE run_id = ?1 ORDER BY seq ASC",
        )?;
        let rows = stmt
            .query_map(params![run_id], |r| {
                Ok((
                    r.get::<_, i64>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, Option<String>>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, String>(5)?,
                    r.get::<_, i64>(6)?,
                ))
            })?
            .collect::<Result<Vec<_>, _>>()?;

        let mut out = Vec::with_capacity(rows.len());
        for row in rows {
            out.push(RunAuditEvent {
                seq: row.0,
                run_id: row.1,
                task_key: row.2,
                event_type: row.3,
                actor: row.4,
                detail_json: serde_json::from_str(&row.5)?,
                timestamp_ms: row.6,
            });
        }
        Ok(out)
    }

    /// Compute scientific completion efficiency and autonomous recovery telemetry across
    /// all runs in this store (zero schema migration required).
    pub fn completion_efficiency_metrics(
        &self,
    ) -> Result<crate::model::CompletionEfficiencyMetrics, StoreError> {
        let conn = self.conn.lock().expect("store mutex poisoned");
        let mut experiments_submitted = 0u64;
        let mut experiments_completed = 0u64;
        let mut genuine_external_blocks = 0u64;
        let mut terminal_failures = 0u64;

        {
            let mut stmt = conn.prepare_cached("SELECT state, COUNT(*) FROM runs GROUP BY state")?;
            let mut rows = stmt.query([])?;
            while let Some(r) = rows.next()? {
                let st: String = r.get(0)?;
                let cnt: u64 = r.get(1)?;
                experiments_submitted += cnt;
                match st.as_str() {
                    "COMPLETED" => experiments_completed += cnt,
                    "BLOCKED_EXTERNAL" => genuine_external_blocks += cnt,
                    "FAILED_TERMINAL" => terminal_failures += cnt,
                    _ => {}
                }
            }
        }

        // Autonomous repairs resolved without owner intervention = sum of `repair_count` on tasks
        // that subsequently reached COMPLETED.
        let recoverable_failures_resolved_autonomously: u64 = conn.query_row(
            "SELECT COALESCE(SUM(repair_count), 0) FROM tasks WHERE state = 'COMPLETED'",
            [],
            |r| r.get(0),
        )?;

        // Measure both:
        // 1. `repair_decision_elapsed_ms`: time spent inside `REPAIRING` deciding & applying fixes.
        // 2. `total_recovery_wall_ms`: full wall time from first entry into `REPAIRING` until the
        //    repaired task completes (`TASK_COMPLETED`), including full evaluator reload/re-qualification.
        let mut repair_decision_elapsed_ms = 0u64;
        let mut total_recovery_wall_ms = 0u64;
        {
            let mut stmt = conn.prepare_cached(
                "SELECT run_id, task_key, event_type, detail_json, timestamp_ms
                 FROM run_events
                 WHERE event_type IN ('TASK_STATE_TRANSITION', 'TASK_COMPLETED')
                   AND task_key IS NOT NULL
                 ORDER BY seq ASC",
            )?;
            let mut active_repair_start: std::collections::HashMap<(String, String), i64> =
                std::collections::HashMap::new();
            let mut first_fault_recovery_start: std::collections::HashMap<(String, String), i64> =
                std::collections::HashMap::new();
            let mut rows = stmt.query([])?;
            while let Some(r) = rows.next()? {
                let run_id: String = r.get(0)?;
                let task_key: String = r.get(1)?;
                let event_type: String = r.get(2)?;
                let detail_s: String = r.get(3)?;
                let ts: i64 = r.get(4)?;
                let k = (run_id, task_key);
                if event_type == "TASK_STATE_TRANSITION" {
                    if let Ok(detail) = serde_json::from_str::<Value>(&detail_s) {
                        let from = detail["from"].as_str().unwrap_or("");
                        let to = detail["to"].as_str().unwrap_or("");
                        if to == "REPAIRING" {
                            active_repair_start.insert(k.clone(), ts);
                            first_fault_recovery_start.entry(k).or_insert(ts);
                        } else if from == "REPAIRING" {
                            if let Some(start_ts) = active_repair_start.remove(&k) {
                                repair_decision_elapsed_ms +=
                                    ts.saturating_sub(start_ts).max(0) as u64;
                            }
                        }
                    }
                } else if event_type == "TASK_COMPLETED" {
                    if let Some(recovery_start) = first_fault_recovery_start.remove(&k) {
                        total_recovery_wall_ms +=
                            ts.saturating_sub(recovery_start).max(0) as u64;
                    }
                }
            }
        }

        let completion_efficiency = if experiments_submitted > 0 {
            experiments_completed as f64 / experiments_submitted as f64
        } else {
            0.0
        };

        Ok(crate::model::CompletionEfficiencyMetrics {
            experiments_submitted,
            experiments_completed,
            completion_efficiency,
            recoverable_failures_resolved_autonomously,
            repair_decision_elapsed_ms,
            total_recovery_wall_ms,
            genuine_external_blocks,
            terminal_failures,
        })
    }

    fn append_event_tx(
        tx: &rusqlite::Transaction<'_>,
        run_id: &str,
        task_key: Option<&str>,
        event_type: &str,
        actor: &str,
        detail: &Value,
        ts: i64,
    ) -> Result<(), StoreError> {
        let detail_str = serde_json::to_string(detail)?;
        tx.execute(
            "INSERT INTO run_events (run_id, task_key, event_type, actor, detail_json, timestamp_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            params![run_id, task_key, event_type, actor, detail_str, ts],
        )?;
        Ok(())
    }
}

fn is_busy(e: &rusqlite::Error) -> bool {
    matches!(
        e,
        rusqlite::Error::SqliteFailure(err, _)
            if err.code == ErrorCode::DatabaseBusy || err.code == ErrorCode::DatabaseLocked
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::dag::TaskSpec;

    #[test]
    fn forbids_repairing_directly_to_completed() {
        let store = ExecutionStore::open_in_memory().unwrap();
        let plan = ExecutionPlan::build(
            "c1",
            "hash1",
            vec![TaskSpec {
                task_key: "t1".into(),
                lane: Lane::Evaluator,
                kind: TaskKind::QualifyEvaluator {
                    evaluator_id: "large".into(),
                },
                depends_on: vec![],
                max_attempts: 3,
                max_repairs: 2,
            }],
        )
        .unwrap();
        store.create_run("run-1", &plan, "test").unwrap();
        let lease = store.acquire_task_lease("run-1", "t1", "ctrl-1", 10_000).unwrap();
        store
            .transition_task_state(
                "run-1",
                "t1",
                TaskState::Repairing,
                Some(lease.fencing_token),
                true,
                None,
                None,
                "ctrl-1",
                "startup stall",
            )
            .unwrap();

        let err = store
            .complete_task(&lease, &serde_json::json!({"ok": true}))
            .unwrap_err();
        assert!(matches!(
            err,
            StoreError::IllegalTaskTransition {
                from: TaskState::Repairing,
                to: TaskState::Completed,
                ..
            }
        ));
    }

    #[test]
    fn active_unexpired_lease_is_never_stolen_by_competing_controller() {
        let store = ExecutionStore::open_in_memory().unwrap();
        let plan = ExecutionPlan::build(
            "c1",
            "hash1",
            vec![TaskSpec {
                task_key: "t1".into(),
                lane: Lane::Evaluator,
                kind: TaskKind::VerifyFrozenContract,
                depends_on: vec![],
                max_attempts: 3,
                max_repairs: 0,
            }],
        )
        .unwrap();
        store.create_run("run-1", &plan, "ctrl-a").unwrap();
        let lease_a = store
            .acquire_task_lease("run-1", "t1", "ctrl-a", 60_000)
            .unwrap();

        // Competing controller B runs recovery while A's lease is STILL unexpired!
        let stolen = store.recover_expired_leases("run-1", "ctrl-b", None).unwrap();
        assert!(stolen.is_empty(), "must NEVER steal an active unexpired lease!");
        assert!(store.verify_lease_current(&lease_a).is_ok());

        // Only after TTL expiry can B reclaim and fence A out!
        store.force_expire_leases("run-1").unwrap();
        let reclaimed = store.recover_expired_leases("run-1", "ctrl-b", None).unwrap();
        assert_eq!(reclaimed, vec!["t1"]);
        assert!(matches!(
            store.verify_lease_current(&lease_a),
            Err(StoreError::FencingMismatch { .. })
        ));
    }

    #[test]
    fn cannot_complete_run_without_acknowledged_authoritative_commits() {
        let store = ExecutionStore::open_in_memory().unwrap();
        let plan = ExecutionPlan::build(
            "c1",
            "hash1",
            vec![TaskSpec {
                task_key: "t1".into(),
                lane: Lane::ContractVerify,
                kind: TaskKind::VerifyFrozenContract,
                depends_on: vec![],
                max_attempts: 2,
                max_repairs: 0,
            }],
        )
        .unwrap();
        store.create_run("run-ack", &plan, "ctrl").unwrap();
        store
            .transition_run_state(
                "run-ack",
                RunState::Running,
                None,
                None,
                None,
                &[],
                "ctrl",
                "start",
            )
            .unwrap();
        let lease = store.acquire_task_lease("run-ack", "t1", "ctrl", 60_000).unwrap();
        store.complete_task(&lease, &serde_json::json!({"ok": true})).unwrap();

        let err = store
            .transition_run_state(
                "run-ack",
                RunState::Completed,
                None,
                None,
                None,
                &["protected_eval_result", "final_disposition"],
                "ctrl",
                "finish",
            )
            .unwrap_err();
        assert!(matches!(err, StoreError::UnacknowledgedEvidence { .. }));
    }
}
