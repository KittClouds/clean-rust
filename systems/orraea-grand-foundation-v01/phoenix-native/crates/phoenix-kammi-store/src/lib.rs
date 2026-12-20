//! Durable SQLite WAL + FTS5 operational store for Phoenix Native's Kammi plane.
//!
//! Owns:
//! - Unlimited revision-aware conversation threads and messages (`messages_fts` Porter BM25)
//! - MCP tool execution receipts (SHA-256 args/result hashes, latency, status — zero raw secrets)
//! - Typed human-reviewed proposals (`research_note`, `board_dispatch`, `document_insert`, `fact_pin`)
//! - Explicit vault-level access policies (private/blocked by default so creative prose never bleeds)
//! - Lossless one-time migration from legacy `workspace-v1.json.kammi-v1.json`
//! - Pluggable [`SemanticMemoryBackend`] trait for cognitive graph engines

pub mod memory_trait;

pub use memory_trait::{
    BeliefDelta, MemoryEdgeKind, MemoryEdgeRecord, MemoryFact, SemanticMemoryBackend,
    SqliteMemoryBackend,
};

use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};
use thiserror::Error;
use uuid::Uuid;

const DB_FILE_NAME: &str = "workspace-v1.kammi-v2.sqlite";
const LEGACY_V1_FILE_NAME: &str = "workspace-v1.json.kammi-v1.json";

#[derive(Debug, Error)]
pub enum StoreError {
    #[error("sqlite error: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("json error: {0}")]
    Json(#[from] serde_json::Error),
    #[error("store lock poisoned")]
    LockPoisoned,
    #[error("invalid input: {0}")]
    InvalidInput(String),
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct StoredMessage {
    pub id: u64,
    pub role: String,
    pub content: String,
    pub model: Option<String>,
    pub state: String,
    #[serde(default)]
    pub doc_entry_id: Option<u64>,
    #[serde(default)]
    pub doc_revision: Option<u64>,
    #[serde(default)]
    pub doc_content_hash: Option<String>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct StoredThread {
    pub id: u64,
    pub title: String,
    pub created_at: u64,
    #[serde(default)]
    pub pinned_entry_id: Option<u64>,
    pub messages: Vec<StoredMessage>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ThreadSearchHit {
    pub thread_id: u64,
    pub thread_title: String,
    pub message_id: u64,
    pub role: String,
    pub doc_entry_id: Option<u64>,
    pub doc_revision: Option<u64>,
    pub snippet: String,
    pub score: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct McpToolReceipt {
    pub receipt_id: String,
    pub thread_id: Option<u64>,
    pub message_id: Option<u64>,
    pub server_id: String,
    pub tool_name: String,
    pub args_json: String,
    pub args_sha256: String,
    pub result_sha256: Option<String>,
    pub allowed: bool,
    pub ok: bool,
    pub error_text: Option<String>,
    pub latency_ms: u64,
    pub created_at_ms: i64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ProposalKind {
    ResearchNote,
    BoardDispatch,
    DocumentInsert,
    FactPin,
}

impl ProposalKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::ResearchNote => "research_note",
            Self::BoardDispatch => "board_dispatch",
            Self::DocumentInsert => "document_insert",
            Self::FactPin => "fact_pin",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "research_note" => Some(Self::ResearchNote),
            "board_dispatch" => Some(Self::BoardDispatch),
            "document_insert" => Some(Self::DocumentInsert),
            "fact_pin" => Some(Self::FactPin),
            _ => None,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ProposalStatus {
    Draft,
    Approved,
    Dispatched,
    Rejected,
}

impl ProposalStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Draft => "draft",
            Self::Approved => "approved",
            Self::Dispatched => "dispatched",
            Self::Rejected => "rejected",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "draft" => Some(Self::Draft),
            "approved" => Some(Self::Approved),
            "dispatched" => Some(Self::Dispatched),
            "rejected" => Some(Self::Rejected),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TypedProposal {
    pub proposal_id: String,
    pub kind: ProposalKind,
    pub status: ProposalStatus,
    pub target_ref: String,
    pub payload_json: String,
    pub payload_sha256: String,
    pub created_at_ms: i64,
    pub decided_at_ms: Option<i64>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum VaultClassification {
    Private,
    Creative,
    Notes,
    Research,
}

impl VaultClassification {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Private => "private",
            Self::Creative => "creative",
            Self::Notes => "notes",
            Self::Research => "research",
        }
    }

    pub fn parse(raw: &str) -> Self {
        match raw.trim().to_ascii_lowercase().as_str() {
            "creative" => Self::Creative,
            "notes" => Self::Notes,
            "research" => Self::Research,
            _ => Self::Private,
        }
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct VaultPolicy {
    pub folder_prefix: String,
    pub classification: VaultClassification,
    pub allow_lab_search: bool,
    pub allow_remote_projection: bool,
    pub updated_at_ms: i64,
}

#[derive(Clone, Debug)]
pub struct LoadedSnapshot {
    pub settings_json: Option<String>,
    pub active_thread: Option<StoredThread>,
    pub history_threads: Vec<StoredThread>,
    pub migrated_from_v1: bool,
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut out = String::with_capacity(64);
    for b in digest {
        use std::fmt::Write as _;
        let _ = write!(&mut out, "{b:02x}");
    }
    out
}

pub fn now_unix_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

#[derive(Clone)]
pub struct KammiThreadStore {
    conn: Arc<Mutex<Connection>>,
    db_path: Option<PathBuf>,
}

impl KammiThreadStore {
    pub fn db_path_for_workspace(workspace_manifest_path: &Path) -> PathBuf {
        workspace_manifest_path.with_file_name(DB_FILE_NAME)
    }

    pub fn legacy_v1_path_for_workspace(workspace_manifest_path: &Path) -> PathBuf {
        workspace_manifest_path.with_file_name(LEGACY_V1_FILE_NAME)
    }

    pub fn open_for_workspace(workspace_manifest_path: &Path) -> Result<Self, StoreError> {
        let db_path = Self::db_path_for_workspace(workspace_manifest_path);
        if let Some(parent) = db_path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)?;
            }
        }
        let conn = Connection::open(&db_path)?;
        init_schema(&conn)?;
        let store = Self {
            conn: Arc::new(Mutex::new(conn)),
            db_path: Some(db_path),
        };
        let legacy = Self::legacy_v1_path_for_workspace(workspace_manifest_path);
        if legacy.exists() {
            let _ = store.migrate_from_v1_json_if_needed(&legacy)?;
        }
        Ok(store)
    }

    pub fn open_in_memory() -> Result<Self, StoreError> {
        let conn = Connection::open_in_memory()?;
        init_schema(&conn)?;
        Ok(Self {
            conn: Arc::new(Mutex::new(conn)),
            db_path: None,
        })
    }

    pub fn db_path(&self) -> Option<&Path> {
        self.db_path.as_deref()
    }

    pub fn memory_backend(&self) -> SqliteMemoryBackend {
        SqliteMemoryBackend::new(Arc::clone(&self.conn))
    }

    pub fn integrity_check(&self) -> Result<bool, StoreError> {
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let res: String = conn.query_row("PRAGMA integrity_check", [], |r| r.get(0))?;
        Ok(res.eq_ignore_ascii_case("ok"))
    }

    /// Losslessly imports a legacy `workspace-v1.json.kammi-v1.json` file once, preserving
    /// the original file as `.migrated-bak` and verifying exact message counts.
    pub fn migrate_from_v1_json_if_needed(
        &self,
        legacy_json_path: &Path,
    ) -> Result<bool, StoreError> {
        if !legacy_json_path.exists() {
            return Ok(false);
        }
        {
            let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
            let already: Option<String> = conn
                .query_row(
                    "SELECT value FROM meta WHERE key = 'migrated_from_v1_ms'",
                    [],
                    |r| r.get(0),
                )
                .optional()?;
            if already.is_some() {
                return Ok(false);
            }
            let existing_threads: i64 =
                conn.query_row("SELECT COUNT(*) FROM threads", [], |r| r.get(0))?;
            if existing_threads > 0 {
                return Ok(false);
            }
        }

        let raw = fs::read_to_string(legacy_json_path)?;
        let parsed: serde_json::Value = serde_json::from_str(&raw)?;
        let settings_json = parsed
            .get("settings")
            .map(serde_json::to_string)
            .transpose()?;
        let selected_id = parsed.get("selected_session").and_then(|v| v.as_u64());
        let sessions_arr = parsed
            .get("sessions")
            .and_then(|v| v.as_array())
            .cloned()
            .unwrap_or_default();

        let mut threads = Vec::with_capacity(sessions_arr.len());
        let mut expected_messages = 0usize;
        for s in sessions_arr {
            let id = s.get("id").and_then(|v| v.as_u64()).unwrap_or(1);
            let title = s
                .get("title")
                .and_then(|v| v.as_str())
                .unwrap_or("New Session")
                .to_string();
            let created_at = s.get("created_at").and_then(|v| v.as_u64()).unwrap_or(0);
            let msgs_arr = s
                .get("messages")
                .and_then(|v| v.as_array())
                .cloned()
                .unwrap_or_default();
            let mut messages = Vec::with_capacity(msgs_arr.len());
            for m in msgs_arr {
                let mid = m.get("id").and_then(|v| v.as_u64()).unwrap_or(0);
                let role = m
                    .get("role")
                    .and_then(|v| v.as_str())
                    .unwrap_or("user")
                    .to_string();
                let content = m
                    .get("content")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_string();
                let model = m
                    .get("model")
                    .and_then(|v| v.as_str())
                    .map(ToString::to_string);
                let state = m
                    .get("state")
                    .and_then(|v| v.as_str())
                    .unwrap_or("complete")
                    .to_string();
                messages.push(StoredMessage {
                    id: mid,
                    role,
                    content,
                    model,
                    state,
                    doc_entry_id: None,
                    doc_revision: None,
                    doc_content_hash: None,
                });
            }
            expected_messages += messages.len();
            threads.push(StoredThread {
                id,
                title,
                created_at,
                pinned_entry_id: None,
                messages,
            });
        }

        let active_idx = selected_id
            .and_then(|sel| threads.iter().position(|t| t.id == sel))
            .unwrap_or(0);
        let active = if threads.is_empty() {
            None
        } else {
            Some(threads.remove(active_idx))
        };

        let mut conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let tx = conn.transaction()?;
        if let Some(ref sj) = settings_json {
            tx.execute(
                "INSERT INTO settings_kv (key, value) VALUES ('kammi_settings_json', ?1)
                 ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                params![sj],
            )?;
        }
        if let Some(ref act) = active {
            upsert_thread_tx(&tx, act, true)?;
        }
        for hist in &threads {
            upsert_thread_tx(&tx, hist, false)?;
        }
        let imported_msgs: i64 = tx.query_row("SELECT COUNT(*) FROM messages", [], |r| r.get(0))?;
        if imported_msgs as usize != expected_messages {
            return Err(StoreError::InvalidInput(format!(
                "v1 migration verification mismatch: expected {expected_messages}, got {imported_msgs}"
            )));
        }
        tx.execute(
            "INSERT INTO meta (key, value) VALUES ('migrated_from_v1_ms', ?1)
             ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            params![now_unix_ms().to_string()],
        )?;
        tx.commit()?;
        drop(conn);

        // Preserve original file as a backup alongside the workspace without deleting it.
        let mut bak_os = legacy_json_path.as_os_str().to_os_string();
        bak_os.push(".migrated-bak");
        let bak_path = PathBuf::from(bak_os);
        if !bak_path.exists() {
            let _ = fs::copy(legacy_json_path, &bak_path);
        }
        Ok(true)
    }

    pub fn save_snapshot(
        &self,
        settings_json: &str,
        active_thread: &StoredThread,
        history_threads: &[StoredThread],
    ) -> Result<(), StoreError> {
        let mut conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let tx = conn.transaction()?;
        tx.execute(
            "INSERT INTO settings_kv (key, value) VALUES ('kammi_settings_json', ?1)
             ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            params![settings_json],
        )?;
        tx.execute("UPDATE threads SET is_active = 0", [])?;
        upsert_thread_tx(&tx, active_thread, true)?;
        for hist in history_threads {
            if hist.id != active_thread.id {
                upsert_thread_tx(&tx, hist, false)?;
            }
        }
        tx.commit()?;
        Ok(())
    }

    pub fn delete_thread(&self, thread_id: u64) -> Result<bool, StoreError> {
        let mut conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let tx = conn.transaction()?;
        tx.execute(
            "DELETE FROM messages_fts WHERE thread_id = ?1",
            params![thread_id as i64],
        )?;
        let deleted = tx.execute(
            "DELETE FROM threads WHERE id = ?1",
            params![thread_id as i64],
        )?;
        tx.commit()?;
        Ok(deleted > 0)
    }

    pub fn load_snapshot(&self) -> Result<LoadedSnapshot, StoreError> {
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let settings_json: Option<String> = conn
            .query_row(
                "SELECT value FROM settings_kv WHERE key = 'kammi_settings_json'",
                [],
                |r| r.get(0),
            )
            .optional()?;
        let migrated_from_v1: bool = conn
            .query_row(
                "SELECT value FROM meta WHERE key = 'migrated_from_v1_ms'",
                [],
                |r| r.get::<_, String>(0),
            )
            .optional()?
            .is_some();

        let mut t_stmt = conn.prepare(
            "SELECT id, title, created_at, pinned_entry_id, is_active
             FROM threads
             ORDER BY is_active DESC, updated_at_ms DESC, id DESC",
        )?;
        let thread_rows: Vec<(u64, String, u64, Option<u64>, bool)> = t_stmt
            .query_map([], |r| {
                Ok((
                    r.get::<_, i64>(0)? as u64,
                    r.get(1)?,
                    r.get::<_, i64>(2)? as u64,
                    r.get::<_, Option<i64>>(3)?.map(|v| v as u64),
                    r.get::<_, i64>(4)? != 0,
                ))
            })?
            .collect::<Result<Vec<_>, _>>()?;

        let mut m_stmt = conn.prepare(
            "SELECT id, role, content, model, state, doc_entry_id, doc_revision, doc_content_hash
             FROM messages
             WHERE thread_id = ?1
             ORDER BY seq ASC",
        )?;

        let mut active_thread = None;
        let mut history_threads = Vec::new();
        for (tid, title, created_at, pinned_entry_id, is_active) in thread_rows {
            let messages: Vec<StoredMessage> = m_stmt
                .query_map(params![tid as i64], |r| {
                    Ok(StoredMessage {
                        id: r.get::<_, i64>(0)? as u64,
                        role: r.get(1)?,
                        content: r.get(2)?,
                        model: r.get(3)?,
                        state: r.get(4)?,
                        doc_entry_id: r.get::<_, Option<i64>>(5)?.map(|v| v as u64),
                        doc_revision: r.get::<_, Option<i64>>(6)?.map(|v| v as u64),
                        doc_content_hash: r.get(7)?,
                    })
                })?
                .collect::<Result<Vec<_>, _>>()?;
            let thread = StoredThread {
                id: tid,
                title,
                created_at,
                pinned_entry_id,
                messages,
            };
            if is_active && active_thread.is_none() {
                active_thread = Some(thread);
            } else {
                history_threads.push(thread);
            }
        }

        Ok(LoadedSnapshot {
            settings_json,
            active_thread,
            history_threads,
            migrated_from_v1,
        })
    }

    pub fn thread_count(&self) -> Result<usize, StoreError> {
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let c: i64 = conn.query_row("SELECT COUNT(*) FROM threads", [], |r| r.get(0))?;
        Ok(c.max(0) as usize)
    }

    pub fn search_messages(
        &self,
        query: &str,
        limit: usize,
    ) -> Result<Vec<ThreadSearchHit>, StoreError> {
        let fts_query = build_safe_fts_query(query);
        if fts_query.is_empty() {
            return Ok(Vec::new());
        }
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let lim = limit.clamp(1, 50) as i64;
        let mut stmt = conn.prepare(
            "SELECT m.thread_id, t.title, m.id, m.role, m.doc_entry_id, m.doc_revision,
                    snippet(messages_fts, 2, '[', ']', '...', 18) AS snip,
                    bm25(messages_fts) AS rank
             FROM messages_fts
             JOIN messages m ON m.id = messages_fts.message_id AND m.thread_id = messages_fts.thread_id
             JOIN threads t ON t.id = m.thread_id
             WHERE messages_fts MATCH ?1
             ORDER BY rank ASC
             LIMIT ?2",
        )?;
        let rows = stmt
            .query_map(params![fts_query, lim], |r| {
                Ok(ThreadSearchHit {
                    thread_id: r.get::<_, i64>(0)? as u64,
                    thread_title: r.get(1)?,
                    message_id: r.get::<_, i64>(2)? as u64,
                    role: r.get(3)?,
                    doc_entry_id: r.get::<_, Option<i64>>(4)?.map(|v| v as u64),
                    doc_revision: r.get::<_, Option<i64>>(5)?.map(|v| v as u64),
                    snippet: r.get(6)?,
                    score: r.get(7)?,
                })
            })?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    pub fn record_mcp_receipt(&self, receipt: &McpToolReceipt) -> Result<(), StoreError> {
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        conn.execute(
            "INSERT INTO mcp_tool_receipts
                (receipt_id, thread_id, message_id, server_id, tool_name, args_json, args_sha256,
                 result_sha256, allowed, ok, error_text, latency_ms, created_at_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13)",
            params![
                receipt.receipt_id,
                receipt.thread_id.map(|v| v as i64),
                receipt.message_id.map(|v| v as i64),
                receipt.server_id,
                receipt.tool_name,
                receipt.args_json,
                receipt.args_sha256,
                receipt.result_sha256,
                i64::from(receipt.allowed),
                i64::from(receipt.ok),
                receipt.error_text,
                receipt.latency_ms as i64,
                receipt.created_at_ms,
            ],
        )?;
        Ok(())
    }

    pub fn recent_mcp_receipts(
        &self,
        thread_id: Option<u64>,
        limit: usize,
    ) -> Result<Vec<McpToolReceipt>, StoreError> {
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let lim = limit.clamp(1, 200) as i64;
        let map_row = |r: &rusqlite::Row<'_>| -> rusqlite::Result<McpToolReceipt> {
            Ok(McpToolReceipt {
                receipt_id: r.get(0)?,
                thread_id: r.get::<_, Option<i64>>(1)?.map(|v| v as u64),
                message_id: r.get::<_, Option<i64>>(2)?.map(|v| v as u64),
                server_id: r.get(3)?,
                tool_name: r.get(4)?,
                args_json: r.get(5)?,
                args_sha256: r.get(6)?,
                result_sha256: r.get(7)?,
                allowed: r.get::<_, i64>(8)? != 0,
                ok: r.get::<_, i64>(9)? != 0,
                error_text: r.get(10)?,
                latency_ms: r.get::<_, i64>(11)? as u64,
                created_at_ms: r.get(12)?,
            })
        };
        if let Some(tid) = thread_id {
            let mut stmt = conn.prepare(
                "SELECT receipt_id, thread_id, message_id, server_id, tool_name, args_json,
                        args_sha256, result_sha256, allowed, ok, error_text, latency_ms, created_at_ms
                 FROM mcp_tool_receipts
                 WHERE thread_id = ?1
                 ORDER BY created_at_ms DESC
                 LIMIT ?2",
            )?;
            let rows = stmt
                .query_map(params![tid as i64, lim], map_row)?
                .collect::<Result<Vec<_>, _>>()?;
            Ok(rows)
        } else {
            let mut stmt = conn.prepare(
                "SELECT receipt_id, thread_id, message_id, server_id, tool_name, args_json,
                        args_sha256, result_sha256, allowed, ok, error_text, latency_ms, created_at_ms
                 FROM mcp_tool_receipts
                 ORDER BY created_at_ms DESC
                 LIMIT ?1",
            )?;
            let rows = stmt
                .query_map(params![lim], map_row)?
                .collect::<Result<Vec<_>, _>>()?;
            Ok(rows)
        }
    }

    pub fn create_proposal(
        &self,
        kind: ProposalKind,
        target_ref: &str,
        payload_json: &str,
    ) -> Result<TypedProposal, StoreError> {
        let proposal = TypedProposal {
            proposal_id: format!("prop_{}", Uuid::new_v4().simple()),
            kind,
            status: ProposalStatus::Draft,
            target_ref: target_ref.trim().to_string(),
            payload_json: payload_json.to_string(),
            payload_sha256: sha256_hex(payload_json.as_bytes()),
            created_at_ms: now_unix_ms(),
            decided_at_ms: None,
        };
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        conn.execute(
            "INSERT INTO typed_proposals
                (proposal_id, kind, status, target_ref, payload_json, payload_sha256, created_at_ms, decided_at_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            params![
                proposal.proposal_id,
                proposal.kind.as_str(),
                proposal.status.as_str(),
                proposal.target_ref,
                proposal.payload_json,
                proposal.payload_sha256,
                proposal.created_at_ms,
                proposal.decided_at_ms,
            ],
        )?;
        Ok(proposal)
    }

    pub fn decide_proposal(
        &self,
        proposal_id: &str,
        status: ProposalStatus,
    ) -> Result<bool, StoreError> {
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let updated = conn.execute(
            "UPDATE typed_proposals SET status = ?1, decided_at_ms = ?2 WHERE proposal_id = ?3",
            params![status.as_str(), now_unix_ms(), proposal_id],
        )?;
        Ok(updated > 0)
    }

    pub fn list_proposals(
        &self,
        status: Option<ProposalStatus>,
        limit: usize,
    ) -> Result<Vec<TypedProposal>, StoreError> {
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let lim = limit.clamp(1, 200) as i64;
        let map_row = |r: &rusqlite::Row<'_>| -> rusqlite::Result<TypedProposal> {
            let k: String = r.get(1)?;
            let s: String = r.get(2)?;
            Ok(TypedProposal {
                proposal_id: r.get(0)?,
                kind: ProposalKind::parse(&k).unwrap_or(ProposalKind::ResearchNote),
                status: ProposalStatus::parse(&s).unwrap_or(ProposalStatus::Draft),
                target_ref: r.get(3)?,
                payload_json: r.get(4)?,
                payload_sha256: r.get(5)?,
                created_at_ms: r.get(6)?,
                decided_at_ms: r.get(7)?,
            })
        };
        if let Some(st) = status {
            let mut stmt = conn.prepare(
                "SELECT proposal_id, kind, status, target_ref, payload_json, payload_sha256, created_at_ms, decided_at_ms
                 FROM typed_proposals WHERE status = ?1 ORDER BY created_at_ms DESC LIMIT ?2",
            )?;
            let rows = stmt
                .query_map(params![st.as_str(), lim], map_row)?
                .collect::<Result<Vec<_>, _>>()?;
            Ok(rows)
        } else {
            let mut stmt = conn.prepare(
                "SELECT proposal_id, kind, status, target_ref, payload_json, payload_sha256, created_at_ms, decided_at_ms
                 FROM typed_proposals ORDER BY created_at_ms DESC LIMIT ?1",
            )?;
            let rows = stmt
                .query_map(params![lim], map_row)?
                .collect::<Result<Vec<_>, _>>()?;
            Ok(rows)
        }
    }

    /// Returns the explicit vault policy for `folder_prefix`, defaulting to
    /// `Private` (`allow_lab_search = false`, `allow_remote_projection = false`) so
    /// creative/personal folders never bleed into scientific lab queries by accident.
    pub fn get_or_default_vault_policy(
        &self,
        folder_prefix: &str,
    ) -> Result<VaultPolicy, StoreError> {
        let norm = normalize_folder_prefix(folder_prefix);
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let existing: Option<VaultPolicy> = conn
            .query_row(
                "SELECT folder_prefix, classification, allow_lab_search, allow_remote_projection, updated_at_ms
                 FROM vault_policies WHERE folder_prefix = ?1",
                params![norm],
                |r| {
                    let cls: String = r.get(1)?;
                    Ok(VaultPolicy {
                        folder_prefix: r.get(0)?,
                        classification: VaultClassification::parse(&cls),
                        allow_lab_search: r.get::<_, i64>(2)? != 0,
                        allow_remote_projection: r.get::<_, i64>(3)? != 0,
                        updated_at_ms: r.get(4)?,
                    })
                },
            )
            .optional()?;
        Ok(existing.unwrap_or(VaultPolicy {
            folder_prefix: norm,
            classification: VaultClassification::Private,
            allow_lab_search: false,
            allow_remote_projection: false,
            updated_at_ms: 0,
        }))
    }

    pub fn list_vault_policies(&self) -> Result<Vec<VaultPolicy>, StoreError> {
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        let mut stmt = conn.prepare(
            "SELECT folder_prefix, classification, allow_lab_search, allow_remote_projection, updated_at_ms
             FROM vault_policies
             ORDER BY folder_prefix ASC",
        )?;
        let rows = stmt
            .query_map([], |r| {
                let cls: String = r.get(1)?;
                Ok(VaultPolicy {
                    folder_prefix: r.get(0)?,
                    classification: VaultClassification::parse(&cls),
                    allow_lab_search: r.get::<_, i64>(2)? != 0,
                    allow_remote_projection: r.get::<_, i64>(3)? != 0,
                    updated_at_ms: r.get(4)?,
                })
            })?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    pub fn set_vault_policy(&self, policy: &VaultPolicy) -> Result<(), StoreError> {
        let norm = normalize_folder_prefix(&policy.folder_prefix);
        if norm.is_empty() {
            return Err(StoreError::InvalidInput(
                "folder_prefix cannot be empty".into(),
            ));
        }
        let conn = self.conn.lock().map_err(|_| StoreError::LockPoisoned)?;
        conn.execute(
            "INSERT INTO vault_policies (folder_prefix, classification, allow_lab_search, allow_remote_projection, updated_at_ms)
             VALUES (?1, ?2, ?3, ?4, ?5)
             ON CONFLICT(folder_prefix) DO UPDATE SET
                classification = excluded.classification,
                allow_lab_search = excluded.allow_lab_search,
                allow_remote_projection = excluded.allow_remote_projection,
                updated_at_ms = excluded.updated_at_ms",
            params![
                norm,
                policy.classification.as_str(),
                i64::from(policy.allow_lab_search),
                i64::from(policy.allow_remote_projection),
                now_unix_ms(),
            ],
        )?;
        Ok(())
    }
}

fn normalize_folder_prefix(raw: &str) -> String {
    raw.trim().replace('\\', "/").trim_matches('/').to_string()
}

fn build_safe_fts_query(raw: &str) -> String {
    let tokens: Vec<String> = raw
        .split_whitespace()
        .filter_map(|tok| {
            let cleaned: String = tok
                .chars()
                .filter(|c| c.is_alphanumeric() || matches!(c, '-' | '_' | ':'))
                .collect();
            if cleaned.is_empty() {
                None
            } else {
                Some(format!("\"{cleaned}\""))
            }
        })
        .take(12)
        .collect();
    tokens.join(" AND ")
}

fn upsert_thread_tx(
    tx: &rusqlite::Transaction<'_>,
    thread: &StoredThread,
    is_active: bool,
) -> Result<(), StoreError> {
    let now = now_unix_ms();
    tx.execute(
        "INSERT INTO threads (id, title, created_at, updated_at_ms, pinned_entry_id, is_active)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6)
         ON CONFLICT(id) DO UPDATE SET
            title = excluded.title,
            updated_at_ms = excluded.updated_at_ms,
            pinned_entry_id = excluded.pinned_entry_id,
            is_active = excluded.is_active",
        params![
            thread.id as i64,
            thread.title,
            thread.created_at as i64,
            now,
            thread.pinned_entry_id.map(|v| v as i64),
            i64::from(is_active),
        ],
    )?;

    tx.execute(
        "DELETE FROM messages_fts WHERE thread_id = ?1",
        params![thread.id as i64],
    )?;
    tx.execute(
        "DELETE FROM messages WHERE thread_id = ?1",
        params![thread.id as i64],
    )?;

    let mut m_stmt = tx.prepare(
        "INSERT INTO messages
            (id, thread_id, seq, role, content, model, state, doc_entry_id, doc_revision, doc_content_hash, created_at_ms)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
    )?;
    let mut f_stmt = tx
        .prepare("INSERT INTO messages_fts (message_id, thread_id, content) VALUES (?1, ?2, ?3)")?;
    for (idx, msg) in thread.messages.iter().enumerate() {
        m_stmt.execute(params![
            msg.id as i64,
            thread.id as i64,
            idx as i64,
            msg.role,
            msg.content,
            msg.model,
            msg.state,
            msg.doc_entry_id.map(|v| v as i64),
            msg.doc_revision.map(|v| v as i64),
            msg.doc_content_hash,
            now,
        ])?;
        if !msg.content.trim().is_empty() {
            f_stmt.execute(params![msg.id as i64, thread.id as i64, msg.content])?;
        }
    }
    Ok(())
}

fn init_schema(conn: &Connection) -> Result<(), StoreError> {
    conn.execute_batch(
        "
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
        PRAGMA foreign_keys = ON;
        PRAGMA busy_timeout = 5000;
        PRAGMA cache_size = -16384;

        CREATE TABLE IF NOT EXISTS meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS settings_kv (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS vault_policies (
            folder_prefix TEXT PRIMARY KEY,
            classification TEXT NOT NULL,
            allow_lab_search INTEGER NOT NULL DEFAULT 0,
            allow_remote_projection INTEGER NOT NULL DEFAULT 0,
            updated_at_ms INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS threads (
            id INTEGER PRIMARY KEY,
            title TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL,
            pinned_entry_id INTEGER,
            is_active INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS messages (
            id INTEGER NOT NULL,
            thread_id INTEGER NOT NULL REFERENCES threads(id) ON DELETE CASCADE,
            seq INTEGER NOT NULL,
            role TEXT NOT NULL,
            content TEXT NOT NULL,
            model TEXT,
            state TEXT NOT NULL,
            doc_entry_id INTEGER,
            doc_revision INTEGER,
            doc_content_hash TEXT,
            created_at_ms INTEGER NOT NULL,
            PRIMARY KEY (thread_id, id)
        );

        CREATE INDEX IF NOT EXISTS idx_messages_thread_seq ON messages(thread_id, seq);

        CREATE VIRTUAL TABLE IF NOT EXISTS messages_fts USING fts5(
            message_id UNINDEXED,
            thread_id UNINDEXED,
            content,
            tokenize = 'porter unicode61'
        );

        CREATE TABLE IF NOT EXISTS mcp_tool_receipts (
            receipt_id TEXT PRIMARY KEY,
            thread_id INTEGER,
            message_id INTEGER,
            server_id TEXT NOT NULL,
            tool_name TEXT NOT NULL,
            args_json TEXT NOT NULL,
            args_sha256 TEXT NOT NULL,
            result_sha256 TEXT,
            allowed INTEGER NOT NULL,
            ok INTEGER NOT NULL,
            error_text TEXT,
            latency_ms INTEGER NOT NULL,
            created_at_ms INTEGER NOT NULL
        );

        CREATE INDEX IF NOT EXISTS idx_mcp_receipts_thread ON mcp_tool_receipts(thread_id, created_at_ms DESC);

        CREATE TABLE IF NOT EXISTS typed_proposals (
            proposal_id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            status TEXT NOT NULL,
            target_ref TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            payload_sha256 TEXT NOT NULL,
            created_at_ms INTEGER NOT NULL,
            decided_at_ms INTEGER
        );

        CREATE TABLE IF NOT EXISTS memory_facts (
            id TEXT PRIMARY KEY,
            scope TEXT NOT NULL,
            content TEXT NOT NULL,
            confidence REAL NOT NULL,
            valid_until_ms INTEGER,
            source_ref TEXT
        );

        CREATE TABLE IF NOT EXISTS memory_edges (
            src_id TEXT NOT NULL,
            dst_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            weight REAL NOT NULL,
            PRIMARY KEY (src_id, kind, dst_id)
        );
        CREATE INDEX IF NOT EXISTS idx_mem_edges_dst ON memory_edges(dst_id, kind, src_id);
        ",
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn unlimited_threads_fts5_search_and_revision_provenance() {
        let store = KammiThreadStore::open_in_memory().unwrap();
        let active = StoredThread {
            id: 100,
            title: "BANK-07-P0 audit".into(),
            created_at: 1_700_000_100,
            pinned_entry_id: Some(2),
            messages: vec![StoredMessage {
                id: 101,
                role: "user".into(),
                content: "Verify BANK-07-P0 counterfactual retrieval calibration.".into(),
                model: None,
                state: "complete".into(),
                doc_entry_id: Some(2),
                doc_revision: Some(7),
                doc_content_hash: Some("abcdef01".into()),
            }],
        };
        let mut history = Vec::new();
        for i in 1..=50u64 {
            history.push(StoredThread {
                id: i,
                title: format!("Historical thread #{i}"),
                created_at: 1_700_000_000 + i,
                pinned_entry_id: None,
                messages: vec![StoredMessage {
                    id: 1000 + i,
                    role: "assistant".into(),
                    content: format!("Archived note about experiment #{i} and Gate C NO-GO."),
                    model: Some("openai/gpt-4o".into()),
                    state: "complete".into(),
                    doc_entry_id: None,
                    doc_revision: None,
                    doc_content_hash: None,
                }],
            });
        }
        store
            .save_snapshot(r#"{"backend":"open_router"}"#, &active, &history)
            .unwrap();
        assert_eq!(store.thread_count().unwrap(), 51);
        assert!(store.integrity_check().unwrap());

        let loaded = store.load_snapshot().unwrap();
        let loaded_active = loaded.active_thread.unwrap();
        assert_eq!(loaded_active.id, 100);
        assert_eq!(loaded_active.messages[0].doc_revision, Some(7));
        assert_eq!(loaded.history_threads.len(), 50);

        let hits = store.search_messages("BANK-07-P0 calibration", 10).unwrap();
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].thread_id, 100);
        assert_eq!(hits[0].doc_revision, Some(7));
    }

    #[test]
    fn lossless_migration_from_v1_json_preserves_backup() {
        let dir = tempdir().unwrap();
        let ws_path = dir.path().join("workspace-v1.json");
        fs::write(&ws_path, b"{}").unwrap();
        let legacy_path = KammiThreadStore::legacy_v1_path_for_workspace(&ws_path);
        let legacy_payload = serde_json::json!({
            "format": "kammi-v1",
            "settings": { "model": "google/gemini-2.5-flash" },
            "selected_session": 7,
            "sessions": [
                {
                    "id": 7,
                    "title": "QPS closeout check",
                    "created_at": 1700000001,
                    "messages": [
                        { "id": 10, "role": "user", "content": "Check QPS Gate C hash", "model": null, "state": "complete" },
                        { "id": 11, "role": "assistant", "content": "DisabledIncumbentL0 retained", "model": "google/gemini-2.5-flash", "state": "complete" }
                    ]
                },
                {
                    "id": 3,
                    "title": "Earlier chat",
                    "created_at": 1700000000,
                    "messages": [
                        { "id": 4, "role": "user", "content": "Hello Phoenix", "model": null, "state": "complete" }
                    ]
                }
            ]
        });
        fs::write(
            &legacy_path,
            serde_json::to_string_pretty(&legacy_payload).unwrap(),
        )
        .unwrap();

        let store = KammiThreadStore::open_for_workspace(&ws_path).unwrap();
        let loaded = store.load_snapshot().unwrap();
        assert!(loaded.migrated_from_v1);
        assert_eq!(loaded.active_thread.as_ref().unwrap().id, 7);
        assert_eq!(loaded.active_thread.as_ref().unwrap().messages.len(), 2);
        assert_eq!(loaded.history_threads.len(), 1);
        assert!(legacy_path.exists());
        assert!(dir
            .path()
            .join("workspace-v1.json.kammi-v1.json.migrated-bak")
            .exists());

        let hits = store.search_messages("DisabledIncumbentL0", 5).unwrap();
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].thread_id, 7);
    }

    #[test]
    fn vault_policies_default_private_and_receipts_and_proposals_roundtrip() {
        let store = KammiThreadStore::open_in_memory().unwrap();
        let def = store.get_or_default_vault_policy("Notes/Welcome").unwrap();
        assert_eq!(def.classification, VaultClassification::Private);
        assert!(!def.allow_lab_search);
        assert!(!def.allow_remote_projection);

        store
            .set_vault_policy(&VaultPolicy {
                folder_prefix: "Research".into(),
                classification: VaultClassification::Research,
                allow_lab_search: true,
                allow_remote_projection: false,
                updated_at_ms: 0,
            })
            .unwrap();
        let res = store.get_or_default_vault_policy("/Research/").unwrap();
        assert!(res.allow_lab_search);
        assert!(!res.allow_remote_projection);
        let listed = store.list_vault_policies().unwrap();
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].folder_prefix, "Research");

        store
            .record_mcp_receipt(&McpToolReceipt {
                receipt_id: "rcpt_1".into(),
                thread_id: Some(7),
                message_id: Some(11),
                server_id: "kammi-link-local".into(),
                tool_name: "library_search".into(),
                args_json: r#"{"query":"QPS"}"#.into(),
                args_sha256: sha256_hex(b"{}"),
                result_sha256: Some(sha256_hex(b"ok")),
                allowed: true,
                ok: true,
                error_text: None,
                latency_ms: 12,
                created_at_ms: now_unix_ms(),
            })
            .unwrap();
        assert_eq!(store.recent_mcp_receipts(Some(7), 10).unwrap().len(), 1);

        let prop = store
            .create_proposal(
                ProposalKind::ResearchNote,
                "research:phoenix-hybrid-01",
                r#"{"summary":"Stage H1 note"}"#,
            )
            .unwrap();
        assert_eq!(prop.status, ProposalStatus::Draft);
        assert!(store
            .decide_proposal(&prop.proposal_id, ProposalStatus::Approved)
            .unwrap());
        assert_eq!(
            store
                .list_proposals(Some(ProposalStatus::Approved), 10)
                .unwrap()
                .len(),
            1
        );

        let mem = store.memory_backend();
        mem.ingest_fact(&MemoryFact {
            id: "f1".into(),
            scope: "research".into(),
            content: "Prior claim".into(),
            confidence: 0.9,
            valid_until_ms: None,
            source_ref: None,
        })
        .unwrap();
        mem.ingest_fact(&MemoryFact {
            id: "f2".into(),
            scope: "research".into(),
            content: "Replacement claim".into(),
            confidence: 0.95,
            valid_until_ms: None,
            source_ref: None,
        })
        .unwrap();
        mem.link_edge(&MemoryEdgeRecord {
            src_id: "f2".into(),
            dst_id: "f1".into(),
            kind: MemoryEdgeKind::Supersedes,
            weight: 1.0,
        })
        .unwrap();
        assert_eq!(mem.find_superseded("f2").unwrap(), vec!["f1".to_string()]);
    }
}
