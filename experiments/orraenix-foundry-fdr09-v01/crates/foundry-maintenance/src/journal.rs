use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

use foundry_contract::{Digest, WorktreeId};
use rusqlite::{Connection, OptionalExtension, params};
use serde::{Deserialize, Serialize};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum JournalError {
    #[error("sqlite error: {0}")]
    Sqlite(String),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("lock held by active writer: {0}")]
    WriterLockHeld(String),
    #[error("journal corruption detected: {0}")]
    Corruption(String),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum OrganKind {
    Source = 0,
    Structure = 1,
    Chrysalis = 2,
    Genesis = 3,
    FirstBreath = 4,
    Pharos = 5,
    Permission = 6,
}

impl OrganKind {
    pub const ALL: [OrganKind; 7] = [
        Self::Source,
        Self::Structure,
        Self::Chrysalis,
        Self::Genesis,
        Self::FirstBreath,
        Self::Pharos,
        Self::Permission,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Source => "source",
            Self::Structure => "structure",
            Self::Chrysalis => "chrysalis",
            Self::Genesis => "genesis",
            Self::FirstBreath => "first_breath",
            Self::Pharos => "pharos",
            Self::Permission => "permission",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum JournalEventState {
    Pending = 0,
    Processed = 1,
    Deduplicated = 2,
    Failed = 3,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct JournalEventRecord {
    pub seq: u64,
    pub worktree_id: WorktreeId,
    pub rel_path: String,
    pub event_kind: String,
    pub change_class: String,
    pub dedup_key: String,
    pub source_generation: u64,
    pub permission_epoch: u64,
    pub content_blake3: String,
    pub state: JournalEventState,
    pub created_ms: u64,
    pub acked_organs_mask: u8,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct JournalWatermarkState {
    pub last_source_seq: u64,
    pub last_source_generation: u64,
    pub permission_epoch: u64,
    pub organ_generations: [u64; 7],
    pub total_events_recorded: u64,
    pub total_duplicates_collapsed: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct IngestOutcome {
    pub seq: u64,
    pub deduplicated: bool,
    pub history_gap_detected: bool,
}

/// Advisory single-writer lockfile guard stored inside the maintenance root (outside watched repos).
pub struct SingleWriterLock {
    path: PathBuf,
    _file: std::fs::File,
}

impl SingleWriterLock {
    pub fn acquire(maintenance_root: &Path) -> Result<Self, JournalError> {
        fs::create_dir_all(maintenance_root)?;
        let lock_path = maintenance_root.join("foundry-maintenance.writer.lock");
        let mut opts = OpenOptions::new();
        opts.write(true).create_new(true);
        let mut f = match opts.open(&lock_path) {
            Ok(f) => f,
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {
                // Check if stale by inspecting existing lock text
                return Err(JournalError::WriterLockHeld(lock_path.display().to_string()));
            }
            Err(e) => return Err(JournalError::Io(e)),
        };
        let pid = std::process::id();
        let ts = now_millis();
        let _ = writeln!(f, "pid={pid} acquired_ms={ts}");
        let _ = f.sync_all();
        Ok(Self {
            path: lock_path,
            _file: f,
        })
    }
}

impl Drop for SingleWriterLock {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.path);
    }
}

const JOURNAL_SCHEMA_SQL: &str = r#"
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA busy_timeout = 5000;

CREATE TABLE IF NOT EXISTS journal_events (
    seq INTEGER PRIMARY KEY AUTOINCREMENT,
    worktree_id TEXT NOT NULL,
    rel_path TEXT NOT NULL,
    event_kind TEXT NOT NULL,
    change_class TEXT NOT NULL,
    dedup_key TEXT NOT NULL,
    source_generation INTEGER NOT NULL,
    permission_epoch INTEGER NOT NULL,
    content_blake3 TEXT NOT NULL,
    state INTEGER NOT NULL,
    created_ms INTEGER NOT NULL,
    acked_organs_mask INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS idx_journal_state ON journal_events(state, seq);
CREATE INDEX IF NOT EXISTS idx_journal_dedup ON journal_events(dedup_key, state);

CREATE TABLE IF NOT EXISTS journal_watermarks (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    last_source_seq INTEGER NOT NULL,
    last_source_generation INTEGER NOT NULL,
    permission_epoch INTEGER NOT NULL,
    gen_source INTEGER NOT NULL,
    gen_structure INTEGER NOT NULL,
    gen_chrysalis INTEGER NOT NULL,
    gen_genesis INTEGER NOT NULL,
    gen_first_breath INTEGER NOT NULL,
    gen_pharos INTEGER NOT NULL,
    gen_permission INTEGER NOT NULL,
    total_events_recorded INTEGER NOT NULL,
    total_duplicates_collapsed INTEGER NOT NULL
);

INSERT OR IGNORE INTO journal_watermarks (
    id, last_source_seq, last_source_generation, permission_epoch,
    gen_source, gen_structure, gen_chrysalis, gen_genesis, gen_first_breath, gen_pharos, gen_permission,
    total_events_recorded, total_duplicates_collapsed
) VALUES (1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 1, 0, 0);
"#;

/// Durable SQLite maintenance journal tracking every event, duplicate collapse, gap, and per-organ ACK.
pub struct MaintenanceJournal {
    db_path: PathBuf,
    conn: Mutex<Connection>,
}

impl MaintenanceJournal {
    pub fn open(maintenance_root: &Path) -> Result<Self, JournalError> {
        fs::create_dir_all(maintenance_root)?;
        let db_path = maintenance_root.join("maintenance-journal.sqlite");
        let conn = Connection::open(&db_path).map_err(|e| JournalError::Sqlite(e.to_string()))?;
        conn.execute_batch(JOURNAL_SCHEMA_SQL)
            .map_err(|e| JournalError::Sqlite(e.to_string()))?;
        Ok(Self {
            db_path,
            conn: Mutex::new(conn),
        })
    }

    /// Verifies SQLite quick_check and resets corrupt DB cleanly if damaged.
    pub fn verify_or_recreate(maintenance_root: &Path) -> Result<(Self, bool), JournalError> {
        let db_path = maintenance_root.join("maintenance-journal.sqlite");
        if db_path.exists() {
            if let Ok(conn) = Connection::open(&db_path) {
                let integrity: Result<String, _> =
                    conn.query_row("PRAGMA quick_check(1)", [], |r| r.get(0));
                if let Ok(val) = integrity
                    && val.eq_ignore_ascii_case("ok")
                {
                    drop(conn);
                    return Ok((Self::open(maintenance_root)?, false));
                }
            }
            let backup = maintenance_root.join(format!("maintenance-journal.corrupt.{}.bak", now_millis()));
            let _ = fs::rename(&db_path, backup);
            let _ = fs::remove_file(maintenance_root.join("maintenance-journal.sqlite-wal"));
            let _ = fs::remove_file(maintenance_root.join("maintenance-journal.sqlite-shm"));
            return Ok((Self::open(maintenance_root)?, true));
        }
        Ok((Self::open(maintenance_root)?, false))
    }

    pub fn db_path(&self) -> &Path {
        &self.db_path
    }

    /// Computes canonical deduplication key `(worktree, rel_path, event_kind, content_blake3, permission_epoch)`.
    pub fn dedup_key(
        worktree_id: &WorktreeId,
        rel_path: &str,
        event_kind: &str,
        content_blake3: &Digest,
        permission_epoch: u64,
    ) -> String {
        let mut h = blake3::Hasher::new();
        h.update(worktree_id.0.as_bytes());
        h.update(b"|");
        h.update(rel_path.as_bytes());
        h.update(b"|");
        h.update(event_kind.as_bytes());
        h.update(b"|");
        h.update(&content_blake3.0);
        h.update(&permission_epoch.to_le_bytes());
        Digest(*h.finalize().as_bytes()).short_hex()
    }

    /// Records a single incoming event or collapses an identical already-pending/already-applied duplicate.
    pub fn ingest_event(
        &self,
        worktree_id: &WorktreeId,
        rel_path: &str,
        event_kind: &str,
        change_class: &str,
        source_generation: u64,
        permission_epoch: u64,
        content_blake3: Digest,
    ) -> Result<IngestOutcome, JournalError> {
        let mut conn = self.conn.lock().expect("poisoned journal mutex");
        let tx = conn.transaction().map_err(|e| JournalError::Sqlite(e.to_string()))?;

        let (prev_gen,): (u64,) = tx
            .query_row(
                "SELECT last_source_generation FROM journal_watermarks WHERE id = 1",
                [],
                |r| Ok((r.get::<_, i64>(0)? as u64,)),
            )
            .map_err(|e| JournalError::Sqlite(e.to_string()))?;
        let gap = prev_gen > 0 && source_generation > prev_gen.saturating_add(1) && event_kind == "source_gen";

        let dkey = Self::dedup_key(worktree_id, rel_path, event_kind, &content_blake3, permission_epoch);
        let existing_seq: Option<i64> = tx
            .query_row(
                "SELECT seq FROM journal_events WHERE dedup_key = ?1 ORDER BY seq DESC LIMIT 1",
                params![dkey],
                |r| r.get(0),
            )
            .optional()
            .map_err(|e| JournalError::Sqlite(e.to_string()))?;

        if let Some(seq) = existing_seq {
            tx.execute(
                "UPDATE journal_watermarks SET total_duplicates_collapsed = total_duplicates_collapsed + 1 WHERE id = 1",
                [],
            )
            .map_err(|e| JournalError::Sqlite(e.to_string()))?;
            tx.commit().map_err(|e| JournalError::Sqlite(e.to_string()))?;
            return Ok(IngestOutcome {
                seq: seq as u64,
                deduplicated: true,
                history_gap_detected: gap,
            });
        }

        let hex = content_blake3.to_hex();
        tx.execute(
            "INSERT INTO journal_events (worktree_id, rel_path, event_kind, change_class, dedup_key, source_generation, permission_epoch, content_blake3, state, created_ms, acked_organs_mask)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, 0, ?9, 0)",
            params![
                worktree_id.0,
                rel_path,
                event_kind,
                change_class,
                dkey,
                source_generation as i64,
                permission_epoch as i64,
                hex,
                now_millis() as i64
            ],
        )
        .map_err(|e| JournalError::Sqlite(e.to_string()))?;
        let seq = tx.last_insert_rowid() as u64;

        tx.execute(
            "UPDATE journal_watermarks
             SET last_source_seq = MAX(last_source_seq, ?1),
                 last_source_generation = MAX(last_source_generation, ?2),
                 permission_epoch = MAX(permission_epoch, ?3),
                 total_events_recorded = total_events_recorded + 1
             WHERE id = 1",
            params![seq as i64, source_generation as i64, permission_epoch as i64],
        )
        .map_err(|e| JournalError::Sqlite(e.to_string()))?;

        tx.commit().map_err(|e| JournalError::Sqlite(e.to_string()))?;
        Ok(IngestOutcome {
            seq,
            deduplicated: false,
            history_gap_detected: gap,
        })
    }

    /// Batched high-throughput ingestion used for million-event endurance harnesses inside one SQLite tx.
    pub fn ingest_batch_fast(
        &self,
        items: &[(WorktreeId, String, String, String, u64, u64, Digest)],
    ) -> Result<(usize, usize), JournalError> {
        let mut conn = self.conn.lock().expect("poisoned journal mutex");
        let tx = conn.transaction().map_err(|e| JournalError::Sqlite(e.to_string()))?;
        let mut inserted = 0usize;
        let mut dupes = 0usize;
        let ts = now_millis() as i64;
        let mut seen_local = hashbrown::HashSet::with_capacity(items.len());
        {
            let mut stmt_check = tx
                .prepare_cached("SELECT 1 FROM journal_events WHERE dedup_key = ?1 LIMIT 1")
                .map_err(|e| JournalError::Sqlite(e.to_string()))?;
            let mut stmt_ins = tx
                .prepare_cached(
                    "INSERT INTO journal_events (worktree_id, rel_path, event_kind, change_class, dedup_key, source_generation, permission_epoch, content_blake3, state, created_ms, acked_organs_mask)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, 0, ?9, 0)",
                )
                .map_err(|e| JournalError::Sqlite(e.to_string()))?;

            for (wt, path, ek, cc, sg, pe, dig) in items {
                let dkey = Self::dedup_key(wt, path, ek, dig, *pe);
                if !seen_local.insert(dkey.clone()) {
                    dupes += 1;
                    continue;
                }
                let exists: Option<i64> = stmt_check
                    .query_row(params![&dkey], |r| r.get(0))
                    .optional()
                    .map_err(|e| JournalError::Sqlite(e.to_string()))?;
                if exists.is_some() {
                    dupes += 1;
                    continue;
                }
                stmt_ins
                    .execute(params![
                        wt.0,
                        path,
                        ek,
                        cc,
                        dkey,
                        *sg as i64,
                        *pe as i64,
                        dig.to_hex(),
                        ts
                    ])
                    .map_err(|e| JournalError::Sqlite(e.to_string()))?;
                inserted += 1;
            }
        }
        tx.execute(
            "UPDATE journal_watermarks
             SET total_events_recorded = total_events_recorded + ?1,
                 total_duplicates_collapsed = total_duplicates_collapsed + ?2
             WHERE id = 1",
            params![inserted as i64, dupes as i64],
        )
        .map_err(|e| JournalError::Sqlite(e.to_string()))?;
        tx.commit().map_err(|e| JournalError::Sqlite(e.to_string()))?;
        Ok((inserted, dupes))
    }

    pub fn pending_events(&self, limit: usize) -> Result<Vec<JournalEventRecord>, JournalError> {
        let conn = self.conn.lock().expect("poisoned journal mutex");
        let mut stmt = conn
            .prepare(
                "SELECT seq, worktree_id, rel_path, event_kind, change_class, dedup_key, source_generation, permission_epoch, content_blake3, state, created_ms, acked_organs_mask
                 FROM journal_events WHERE state = 0 ORDER BY seq ASC LIMIT ?1",
            )
            .map_err(|e| JournalError::Sqlite(e.to_string()))?;
        let rows = stmt
            .query_map(params![limit as i64], |r| {
                let st_i: i64 = r.get(9)?;
                let st = match st_i {
                    1 => JournalEventState::Processed,
                    2 => JournalEventState::Deduplicated,
                    3 => JournalEventState::Failed,
                    _ => JournalEventState::Pending,
                };
                Ok(JournalEventRecord {
                    seq: r.get::<_, i64>(0)? as u64,
                    worktree_id: WorktreeId(r.get(1)?),
                    rel_path: r.get(2)?,
                    event_kind: r.get(3)?,
                    change_class: r.get(4)?,
                    dedup_key: r.get(5)?,
                    source_generation: r.get::<_, i64>(6)? as u64,
                    permission_epoch: r.get::<_, i64>(7)? as u64,
                    content_blake3: r.get(8)?,
                    state: st,
                    created_ms: r.get::<_, i64>(10)? as u64,
                    acked_organs_mask: r.get::<_, i64>(11)? as u8,
                })
            })
            .map_err(|e| JournalError::Sqlite(e.to_string()))?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row.map_err(|e| JournalError::Sqlite(e.to_string()))?);
        }
        Ok(out)
    }

    pub fn pending_count(&self) -> Result<usize, JournalError> {
        let conn = self.conn.lock().expect("poisoned journal mutex");
        let c: i64 = conn
            .query_row("SELECT COUNT(*) FROM journal_events WHERE state = 0", [], |r| r.get(0))
            .map_err(|e| JournalError::Sqlite(e.to_string()))?;
        Ok(c.max(0) as usize)
    }

    pub fn mark_processed(&self, seqs: &[u64], organ_mask: u8) -> Result<(), JournalError> {
        if seqs.is_empty() {
            return Ok(());
        }
        let mut conn = self.conn.lock().expect("poisoned journal mutex");
        let tx = conn.transaction().map_err(|e| JournalError::Sqlite(e.to_string()))?;
        {
            let mut stmt = tx
                .prepare_cached("UPDATE journal_events SET state = 1, acked_organs_mask = acked_organs_mask | ?1 WHERE seq = ?2")
                .map_err(|e| JournalError::Sqlite(e.to_string()))?;
            for &s in seqs {
                stmt.execute(params![organ_mask as i64, s as i64])
                    .map_err(|e| JournalError::Sqlite(e.to_string()))?;
            }
        }
        tx.commit().map_err(|e| JournalError::Sqlite(e.to_string()))?;
        Ok(())
    }

    pub fn update_organ_generations(&self, gens: &[u64; 7], source_seq: u64, source_gen: u64, perm_epoch: u64) -> Result<(), JournalError> {
        let conn = self.conn.lock().expect("poisoned journal mutex");
        conn.execute(
            "UPDATE journal_watermarks
             SET last_source_seq = MAX(last_source_seq, ?1),
                 last_source_generation = MAX(last_source_generation, ?2),
                 permission_epoch = MAX(permission_epoch, ?3),
                 gen_source = ?4,
                 gen_structure = ?5,
                 gen_chrysalis = ?6,
                 gen_genesis = ?7,
                 gen_first_breath = ?8,
                 gen_pharos = ?9,
                 gen_permission = ?10
             WHERE id = 1",
            params![
                source_seq as i64,
                source_gen as i64,
                perm_epoch as i64,
                gens[0] as i64,
                gens[1] as i64,
                gens[2] as i64,
                gens[3] as i64,
                gens[4] as i64,
                gens[5] as i64,
                gens[6] as i64,
            ],
        )
        .map_err(|e| JournalError::Sqlite(e.to_string()))?;
        Ok(())
    }

    pub fn watermarks(&self) -> Result<JournalWatermarkState, JournalError> {
        let conn = self.conn.lock().expect("poisoned journal mutex");
        conn.query_row(
            "SELECT last_source_seq, last_source_generation, permission_epoch,
                    gen_source, gen_structure, gen_chrysalis, gen_genesis, gen_first_breath, gen_pharos, gen_permission,
                    total_events_recorded, total_duplicates_collapsed
             FROM journal_watermarks WHERE id = 1",
            [],
            |r| {
                Ok(JournalWatermarkState {
                    last_source_seq: r.get::<_, i64>(0)? as u64,
                    last_source_generation: r.get::<_, i64>(1)? as u64,
                    permission_epoch: r.get::<_, i64>(2)? as u64,
                    organ_generations: [
                        r.get::<_, i64>(3)? as u64,
                        r.get::<_, i64>(4)? as u64,
                        r.get::<_, i64>(5)? as u64,
                        r.get::<_, i64>(6)? as u64,
                        r.get::<_, i64>(7)? as u64,
                        r.get::<_, i64>(8)? as u64,
                        r.get::<_, i64>(9)? as u64,
                    ],
                    total_events_recorded: r.get::<_, i64>(10)? as u64,
                    total_duplicates_collapsed: r.get::<_, i64>(11)? as u64,
                })
            },
        )
        .map_err(|e| JournalError::Sqlite(e.to_string()))
    }
}

pub fn now_millis() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}
