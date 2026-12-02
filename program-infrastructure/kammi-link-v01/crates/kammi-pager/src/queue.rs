use chrono::{Duration, Utc};
use kammi_link_core::{sha256_hex, AuthenticatedCaller};
use rusqlite::{params, Connection, OptionalExtension, TransactionBehavior};
use serde::{Deserialize, Serialize};
use std::sync::{Arc, Mutex};
use thiserror::Error;
use uuid::Uuid;

use crate::{
    DEFAULT_TARGET_WORKER, OPERATION_CLASS, SCOPE_PAGER_CANCEL, SCOPE_PAGER_READ,
    SCOPE_PAGER_REQUEST, SCOPE_PAGER_WORKER,
};

const MAX_QUESTION_BYTES: usize = 10_000;
const MAX_EVIDENCE_ITEMS: usize = 20;
const MAX_EVIDENCE_BYTES: usize = 500;
const MAX_RECEIPT_BYTES: usize = 512 * 1024;
const MAX_FINDINGS_BYTES: usize = 64 * 1024;
const MAX_ATTEMPTS: i64 = 2;
const DEFAULT_TASK_TTL_HOURS: i64 = 24;
const DEFAULT_LEASE_SECONDS: i64 = 900;

#[derive(Debug, Error)]
pub enum PagerError {
    #[error("database error: {0}")]
    Sql(#[from] rusqlite::Error),
    #[error("invalid request: {0}")]
    Invalid(String),
    #[error("capability denied: {0}")]
    Forbidden(String),
    #[error("investigation not found")]
    NotFound,
    #[error("investigation state conflict: {0}")]
    Conflict(String),
    #[error("receipt does not match the claimed request")]
    ReceiptMismatch,
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum InvestigationStatus {
    Queued,
    Claimed,
    Running,
    CancelRequested,
    Completed,
    Failed,
    Cancelled,
    Expired,
}

impl InvestigationStatus {
    fn as_str(&self) -> &'static str {
        match self {
            Self::Queued => "queued",
            Self::Claimed => "claimed",
            Self::Running => "running",
            Self::CancelRequested => "cancel_requested",
            Self::Completed => "completed",
            Self::Failed => "failed",
            Self::Cancelled => "cancelled",
            Self::Expired => "expired",
        }
    }

    fn parse(raw: &str) -> Result<Self, PagerError> {
        match raw {
            "queued" => Ok(Self::Queued),
            "claimed" => Ok(Self::Claimed),
            "running" => Ok(Self::Running),
            "cancel_requested" => Ok(Self::CancelRequested),
            "completed" => Ok(Self::Completed),
            "failed" => Ok(Self::Failed),
            "cancelled" => Ok(Self::Cancelled),
            "expired" => Ok(Self::Expired),
            _ => Err(PagerError::Invalid(format!("unknown stored state '{raw}'"))),
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub struct InvestigationDraft {
    pub source_scope_id: String,
    pub question: String,
    pub required_evidence: Vec<String>,
    pub idempotency_key: String,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub struct InvestigationRequest {
    pub request_id: String,
    pub requester_agent_id: String,
    pub requester_connection_id: String,
    pub target_worker_agent_id: String,
    pub source_scope_id: String,
    pub source_scope_binding_sha256: String,
    pub operation_class: String,
    pub question: String,
    pub required_evidence: Vec<String>,
    pub idempotency_key: String,
    pub created_at_utc: String,
    pub expires_at_utc: String,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub struct SourceEvidence {
    pub relative_path: String,
    pub sha256: String,
    pub bytes: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub struct InvestigationReceipt {
    pub request_id: String,
    pub request_sha256: String,
    pub investigator_agent_id: String,
    pub execution_identity: String,
    pub started_at_utc: String,
    pub completed_at_utc: String,
    pub source_scope_id: String,
    pub source_revision: Option<String>,
    pub source_dirty: Option<bool>,
    pub execution_exit_code: i32,
    pub codex_cli_version: String,
    pub source_manifest_sha256: String,
    pub execution_log_sha256: String,
    pub execution_log_bytes: u64,
    pub stderr_sha256: String,
    pub stderr_bytes: u64,
    pub actual_operations: Vec<String>,
    pub source_evidence: Vec<SourceEvidence>,
    pub findings: String,
    pub unresolved: Vec<String>,
    pub evidence_level: String,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub struct InvestigationRecord {
    pub request: InvestigationRequest,
    pub status: InvestigationStatus,
    pub attempts: u32,
    pub request_sha256: String,
    pub receipt: Option<InvestigationReceipt>,
    pub receipt_sha256: Option<String>,
    pub last_error: Option<String>,
    pub created_at_utc: String,
    pub updated_at_utc: String,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub struct TaskLease {
    pub record: InvestigationRecord,
    pub lease_token: String,
    pub lease_expires_epoch: i64,
}

#[derive(Clone)]
pub struct PagerStore {
    conn: Arc<Mutex<Connection>>,
}

impl PagerStore {
    pub fn open(path: impl AsRef<std::path::Path>) -> Result<Self, PagerError> {
        let conn = Connection::open(path)?;
        Self::from_connection(conn)
    }

    pub fn open_in_memory() -> Result<Self, PagerError> {
        Self::from_connection(Connection::open_in_memory()?)
    }

    fn from_connection(conn: Connection) -> Result<Self, PagerError> {
        conn.execute_batch(
            "PRAGMA journal_mode=WAL;
             PRAGMA synchronous=FULL;
             PRAGMA foreign_keys=ON;
             PRAGMA busy_timeout=5000;
             CREATE TABLE IF NOT EXISTS investigations (
                 request_id TEXT PRIMARY KEY,
                 requester_agent_id TEXT NOT NULL,
                 requester_connection_id TEXT NOT NULL,
                 target_worker_agent_id TEXT NOT NULL,
                 source_scope_id TEXT NOT NULL,
                 expires_at_utc TEXT NOT NULL,
                 status TEXT NOT NULL,
                 request_json TEXT NOT NULL,
                 request_sha256 TEXT NOT NULL,
                 idempotency_key TEXT NOT NULL,
                 attempts INTEGER NOT NULL DEFAULT 0,
                 lease_owner TEXT,
                 lease_token_sha256 TEXT,
                 lease_expires_epoch INTEGER,
                 receipt_json TEXT,
                 receipt_sha256 TEXT,
                 last_error TEXT,
                 created_at_utc TEXT NOT NULL,
                 updated_at_utc TEXT NOT NULL,
                 UNIQUE(requester_agent_id, idempotency_key)
             );
             CREATE INDEX IF NOT EXISTS idx_investigations_owner
                 ON investigations(requester_connection_id, created_at_utc DESC);
             CREATE INDEX IF NOT EXISTS idx_investigations_worker
                 ON investigations(status, target_worker_agent_id, created_at_utc);",
        )?;
        Ok(Self {
            conn: Arc::new(Mutex::new(conn)),
        })
    }

    pub fn submit(
        &self,
        caller: &AuthenticatedCaller,
        draft: InvestigationDraft,
        source_scope_bindings: &std::collections::HashMap<String, String>,
    ) -> Result<InvestigationRecord, PagerError> {
        require_scope(caller, SCOPE_PAGER_REQUEST)?;
        validate_draft(&draft)?;
        let scope_binding = source_scope_bindings
            .get(&draft.source_scope_id)
            .ok_or_else(|| {
                PagerError::Forbidden("source scope is not owner-configured for Pager".into())
            })?;
        if !is_sha256(scope_binding) {
            return Err(PagerError::Invalid(
                "configured source-scope binding is not a SHA-256 digest".into(),
            ));
        }
        let conn = self.conn.lock().unwrap();
        if let Some(existing) = conn
            .query_row(
                "SELECT request_id, request_json, status, request_sha256, attempts, receipt_json,
                        receipt_sha256, last_error, created_at_utc, updated_at_utc
                 FROM investigations WHERE requester_agent_id=?1 AND idempotency_key=?2",
                params![caller.agent_id, draft.idempotency_key],
                row_to_record_by_id,
            )
            .optional()?
        {
            let same_intent = existing.request.source_scope_id == draft.source_scope_id.trim()
                && existing.request.question == draft.question.trim()
                && existing.request.required_evidence == draft.required_evidence
                && existing.request.idempotency_key == draft.idempotency_key.trim();
            if !same_intent {
                return Err(PagerError::Conflict(
                    "idempotency key was already used for a different request".into(),
                ));
            }
            return Ok(existing);
        }
        let now = Utc::now();
        let expiry = now + Duration::hours(DEFAULT_TASK_TTL_HOURS);
        let request = InvestigationRequest {
            request_id: format!("inv_{}", Uuid::new_v4().simple()),
            requester_agent_id: caller.agent_id.clone(),
            requester_connection_id: caller.connection_id.clone(),
            target_worker_agent_id: DEFAULT_TARGET_WORKER.into(),
            source_scope_id: draft.source_scope_id,
            source_scope_binding_sha256: scope_binding.clone(),
            operation_class: OPERATION_CLASS.into(),
            question: draft.question.trim().to_string(),
            required_evidence: draft.required_evidence,
            idempotency_key: draft.idempotency_key.trim().to_string(),
            created_at_utc: now.to_rfc3339(),
            expires_at_utc: expiry.to_rfc3339(),
        };
        let request_json = serde_json::to_string(&request)
            .map_err(|e| PagerError::Invalid(format!("request serialization failed: {e}")))?;
        let request_sha256 = sha256_hex(request_json.as_bytes());
        conn.execute(
            "INSERT INTO investigations
             (request_id, requester_agent_id, requester_connection_id, target_worker_agent_id,
              source_scope_id, expires_at_utc, status, request_json, request_sha256, idempotency_key,
              created_at_utc, updated_at_utc)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, 'queued', ?7, ?8, ?9, ?10, ?10)",
            params![request.request_id, request.requester_agent_id, request.requester_connection_id,
                request.target_worker_agent_id, request.source_scope_id, request.expires_at_utc, request_json,
                request_sha256, request.idempotency_key, request.created_at_utc],
        )?;
        fetch_by_id(&conn, &request.request_id)?.ok_or(PagerError::NotFound)
    }

    pub fn query_owned(
        &self,
        caller: &AuthenticatedCaller,
        limit: usize,
    ) -> Result<Vec<InvestigationRecord>, PagerError> {
        require_scope(caller, SCOPE_PAGER_READ)?;
        let conn = self.conn.lock().unwrap();
        expire_queued(&conn)?;
        let mut stmt = conn.prepare(
            "SELECT request_id, request_json, status, request_sha256, attempts, receipt_json,
                    receipt_sha256, last_error, created_at_utc, updated_at_utc
             FROM investigations WHERE requester_agent_id=?1
             ORDER BY created_at_utc DESC LIMIT ?2",
        )?;
        let rows = stmt.query_map(
            params![caller.agent_id, limit.clamp(1, 50) as i64],
            row_to_record_by_id,
        )?;
        rows.collect::<Result<Vec<_>, _>>()
            .map_err(PagerError::from)
    }

    pub fn read_owned(
        &self,
        caller: &AuthenticatedCaller,
        request_id: &str,
    ) -> Result<InvestigationRecord, PagerError> {
        require_scope(caller, SCOPE_PAGER_READ)?;
        let conn = self.conn.lock().unwrap();
        expire_queued(&conn)?;
        let record = conn
            .query_row(
                "SELECT request_id, request_json, status, request_sha256, attempts, receipt_json,
                    receipt_sha256, last_error, created_at_utc, updated_at_utc
             FROM investigations WHERE request_id=?1 AND requester_agent_id=?2",
                params![request_id, caller.agent_id],
                row_to_record_by_id,
            )
            .optional()?
            .ok_or(PagerError::NotFound)?;
        Ok(record)
    }

    pub fn cancel_owned(
        &self,
        caller: &AuthenticatedCaller,
        request_id: &str,
    ) -> Result<InvestigationStatus, PagerError> {
        require_scope(caller, SCOPE_PAGER_CANCEL)?;
        let conn = self.conn.lock().unwrap();
        expire_queued(&conn)?;
        let tx = conn.unchecked_transaction()?;
        let state: String = tx
            .query_row(
                "SELECT status FROM investigations WHERE request_id=?1 AND requester_agent_id=?2",
                params![request_id, caller.agent_id],
                |r| r.get(0),
            )
            .optional()?
            .ok_or(PagerError::NotFound)?;
        let parsed = InvestigationStatus::parse(&state)?;
        let next = match parsed {
            InvestigationStatus::Queued => InvestigationStatus::Cancelled,
            InvestigationStatus::Claimed | InvestigationStatus::Running => {
                InvestigationStatus::CancelRequested
            }
            other => other,
        };
        if next != parsed {
            tx.execute(
                "UPDATE investigations SET status=?2, updated_at_utc=?3 WHERE request_id=?1",
                params![request_id, next.as_str(), Utc::now().to_rfc3339()],
            )?;
        }
        tx.commit()?;
        Ok(next)
    }

    pub fn claim_next(
        &self,
        caller: &AuthenticatedCaller,
    ) -> Result<Option<TaskLease>, PagerError> {
        require_worker(caller)?;
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        recover_expired_leases(&tx)?;
        let request_id = tx
            .query_row(
                "SELECT request_id FROM investigations
             WHERE status='queued' AND target_worker_agent_id=?1
             ORDER BY created_at_utc ASC LIMIT 1",
                params![caller.agent_id],
                |r| r.get::<_, String>(0),
            )
            .optional()?;
        let Some(request_id) = request_id else {
            tx.commit()?;
            return Ok(None);
        };
        let token = format!("lease_{}", Uuid::new_v4().simple());
        let token_hash = sha256_hex(token.as_bytes());
        let expires = Utc::now().timestamp() + DEFAULT_LEASE_SECONDS;
        tx.execute(
            "UPDATE investigations SET status='claimed', attempts=attempts+1,
             lease_owner=?2, lease_token_sha256=?3, lease_expires_epoch=?4, updated_at_utc=?5
             WHERE request_id=?1 AND status='queued'",
            params![
                request_id,
                caller.agent_id,
                token_hash,
                expires,
                Utc::now().to_rfc3339()
            ],
        )?;
        let record = fetch_by_id_tx(&tx, &request_id)?.ok_or(PagerError::NotFound)?;
        tx.commit()?;
        Ok(Some(TaskLease {
            record,
            lease_token: token,
            lease_expires_epoch: expires,
        }))
    }

    pub fn heartbeat(
        &self,
        caller: &AuthenticatedCaller,
        request_id: &str,
        token: &str,
    ) -> Result<InvestigationStatus, PagerError> {
        require_worker(caller)?;
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let (status, owner, stored_hash, lease_expiry): (String, Option<String>, Option<String>, Option<i64>) = tx.query_row(
            "SELECT status, lease_owner, lease_token_sha256, lease_expires_epoch FROM investigations WHERE request_id=?1",
            params![request_id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
        ).optional()?.ok_or(PagerError::NotFound)?;
        verify_lease(
            caller,
            token,
            owner.as_deref(),
            stored_hash.as_deref(),
            lease_expiry,
        )?;
        let current = InvestigationStatus::parse(&status)?;
        if current == InvestigationStatus::CancelRequested {
            tx.commit()?;
            return Ok(current);
        }
        if current != InvestigationStatus::Claimed && current != InvestigationStatus::Running {
            return Err(PagerError::Conflict("task is no longer active".into()));
        }
        let next = InvestigationStatus::Running;
        tx.execute("UPDATE investigations SET status='running', lease_expires_epoch=?2, updated_at_utc=?3 WHERE request_id=?1",
            params![request_id, Utc::now().timestamp() + DEFAULT_LEASE_SECONDS, Utc::now().to_rfc3339()])?;
        tx.commit()?;
        Ok(next)
    }

    pub fn complete(
        &self,
        caller: &AuthenticatedCaller,
        request_id: &str,
        token: &str,
        receipt: InvestigationReceipt,
    ) -> Result<InvestigationRecord, PagerError> {
        require_worker(caller)?;
        let receipt_json = serde_json::to_string(&receipt)
            .map_err(|e| PagerError::Invalid(format!("receipt serialization failed: {e}")))?;
        if receipt_json.len() > MAX_RECEIPT_BYTES {
            return Err(PagerError::Invalid("receipt exceeds 512 KiB".into()));
        }
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let (status, owner, token_hash, lease_expiry, request_hash, request_json): (String, Option<String>, Option<String>, Option<i64>, String, String) = tx.query_row(
            "SELECT status, lease_owner, lease_token_sha256, lease_expires_epoch, request_sha256, request_json
             FROM investigations WHERE request_id=?1",
            params![request_id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?)),
        ).optional()?.ok_or(PagerError::NotFound)?;
        verify_lease(
            caller,
            token,
            owner.as_deref(),
            token_hash.as_deref(),
            lease_expiry,
        )?;
        let current = InvestigationStatus::parse(&status)?;
        if current == InvestigationStatus::CancelRequested {
            return Err(PagerError::Conflict(
                "cancellation was requested; worker must confirm termination".into(),
            ));
        }
        if current != InvestigationStatus::Claimed && current != InvestigationStatus::Running {
            return Err(PagerError::Conflict("task is no longer active".into()));
        }
        let request: InvestigationRequest = serde_json::from_str(&request_json)
            .map_err(|e| PagerError::Invalid(format!("stored request is invalid: {e}")))?;
        if receipt.request_id != request_id
            || receipt.request_sha256 != request_hash
            || receipt.investigator_agent_id != caller.agent_id
            || receipt.source_scope_id != request.source_scope_id
            || receipt.execution_identity.trim().is_empty()
            || receipt.started_at_utc.trim().is_empty()
            || receipt.completed_at_utc.trim().is_empty()
            || receipt.findings.len() > MAX_FINDINGS_BYTES
            || receipt.execution_exit_code != 0
            || !is_sha256(&receipt.source_manifest_sha256)
            || !is_sha256(&receipt.execution_log_sha256)
            || !is_sha256(&receipt.stderr_sha256)
            || receipt.codex_cli_version.trim().is_empty()
            || receipt.actual_operations.len() > 64
            || receipt.source_evidence.len() > 512
            || receipt.unresolved.len() > 256
            || receipt
                .actual_operations
                .iter()
                .any(|item| item.len() > 1000 || item.contains('\0'))
            || receipt
                .unresolved
                .iter()
                .any(|item| item.len() > 1000 || item.contains('\0'))
        {
            return Err(PagerError::ReceiptMismatch);
        }
        let mut evidence_paths =
            std::collections::HashSet::with_capacity(receipt.source_evidence.len());
        if receipt.source_evidence.iter().any(|e| {
            e.relative_path.len() > 512
                || !safe_relative_evidence_path(&e.relative_path)
                || !is_sha256(&e.sha256)
                || !evidence_paths.insert(e.relative_path.as_str())
        }) {
            return Err(PagerError::Invalid(
                "receipt source manifest contains an unsafe path or digest".into(),
            ));
        }
        let receipt_sha256 = sha256_hex(receipt_json.as_bytes());
        let now = Utc::now().to_rfc3339();
        tx.execute(
            "UPDATE investigations SET status='completed', receipt_json=?2, receipt_sha256=?3,
             lease_owner=NULL, lease_token_sha256=NULL, lease_expires_epoch=NULL, updated_at_utc=?4
             WHERE request_id=?1",
            params![request_id, receipt_json, receipt_sha256, now],
        )?;
        let result = fetch_by_id_tx(&tx, request_id)?.ok_or(PagerError::NotFound)?;
        tx.commit()?;
        Ok(result)
    }

    pub fn confirm_cancelled(
        &self,
        caller: &AuthenticatedCaller,
        request_id: &str,
        token: &str,
    ) -> Result<(), PagerError> {
        require_worker(caller)?;
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let (status, owner, token_hash, lease_expiry): (String, Option<String>, Option<String>, Option<i64>) = tx.query_row(
            "SELECT status, lease_owner, lease_token_sha256, lease_expires_epoch FROM investigations WHERE request_id=?1",
            params![request_id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
        ).optional()?.ok_or(PagerError::NotFound)?;
        verify_lease(
            caller,
            token,
            owner.as_deref(),
            token_hash.as_deref(),
            lease_expiry,
        )?;
        if status != "cancel_requested" {
            return Err(PagerError::Conflict(
                "cancellation was not requested".into(),
            ));
        }
        tx.execute(
            "UPDATE investigations SET status='cancelled', lease_owner=NULL, lease_token_sha256=NULL,
             lease_expires_epoch=NULL, updated_at_utc=?2 WHERE request_id=?1",
            params![request_id, Utc::now().to_rfc3339()],
        )?;
        tx.commit()?;
        Ok(())
    }

    pub fn fail(
        &self,
        caller: &AuthenticatedCaller,
        request_id: &str,
        token: &str,
        error: &str,
    ) -> Result<InvestigationStatus, PagerError> {
        require_worker(caller)?;
        let safe_error = error.chars().take(2000).collect::<String>();
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let (status, owner, token_hash, lease_expiry, attempts): (String, Option<String>, Option<String>, Option<i64>, i64) = tx.query_row(
            "SELECT status, lease_owner, lease_token_sha256, lease_expires_epoch, attempts FROM investigations WHERE request_id=?1",
            params![request_id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
        ).optional()?.ok_or(PagerError::NotFound)?;
        verify_lease(
            caller,
            token,
            owner.as_deref(),
            token_hash.as_deref(),
            lease_expiry,
        )?;
        if status == "cancel_requested" {
            tx.execute("UPDATE investigations SET status='cancelled', lease_owner=NULL, lease_token_sha256=NULL,
                lease_expires_epoch=NULL, last_error=?2, updated_at_utc=?3 WHERE request_id=?1",
                params![request_id, safe_error, Utc::now().to_rfc3339()])?;
            tx.commit()?;
            return Ok(InvestigationStatus::Cancelled);
        }
        if status != "claimed" && status != "running" {
            return Err(PagerError::Conflict("task is no longer active".into()));
        }
        let next = if attempts < MAX_ATTEMPTS {
            "queued"
        } else {
            "failed"
        };
        tx.execute(
            "UPDATE investigations SET status=?2, lease_owner=NULL, lease_token_sha256=NULL,
             lease_expires_epoch=NULL, last_error=?3, updated_at_utc=?4 WHERE request_id=?1",
            params![request_id, next, safe_error, Utc::now().to_rfc3339()],
        )?;
        tx.commit()?;
        InvestigationStatus::parse(next)
    }
}

fn validate_draft(draft: &InvestigationDraft) -> Result<(), PagerError> {
    let id = draft.source_scope_id.trim();
    if id.is_empty()
        || id.len() > 96
        || !id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_' || b == b'.')
    {
        return Err(PagerError::Invalid(
            "source_scope_id must be a short configured identifier".into(),
        ));
    }
    let question = draft.question.trim();
    if question.is_empty()
        || question.len() > MAX_QUESTION_BYTES
        || question.chars().any(|c| c == '\0')
    {
        return Err(PagerError::Invalid(
            "question must contain 1..=10000 non-NUL bytes".into(),
        ));
    }
    if draft.idempotency_key.len() < 8
        || draft.idempotency_key.len() > 128
        || !draft
            .idempotency_key
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_' || b == b'.')
    {
        return Err(PagerError::Invalid(
            "idempotency_key must be 8..=128 safe ASCII characters".into(),
        ));
    }
    if draft.required_evidence.len() > MAX_EVIDENCE_ITEMS
        || draft
            .required_evidence
            .iter()
            .any(|v| v.trim().is_empty() || v.len() > MAX_EVIDENCE_BYTES || v.contains('\0'))
    {
        return Err(PagerError::Invalid(
            "required_evidence must contain at most 20 nonempty items of at most 500 bytes".into(),
        ));
    }
    Ok(())
}

fn require_scope(caller: &AuthenticatedCaller, scope: &str) -> Result<(), PagerError> {
    caller
        .has_scope(scope)
        .then_some(())
        .ok_or_else(|| PagerError::Forbidden(format!("missing scope '{scope}'")))
}

fn require_worker(caller: &AuthenticatedCaller) -> Result<(), PagerError> {
    require_scope(caller, SCOPE_PAGER_WORKER)?;
    if caller.agent_id != DEFAULT_TARGET_WORKER {
        return Err(PagerError::Forbidden(
            "worker identity is not the configured Codex Pager worker".into(),
        ));
    }
    Ok(())
}

fn verify_lease(
    caller: &AuthenticatedCaller,
    token: &str,
    owner: Option<&str>,
    stored_hash: Option<&str>,
    expires: Option<i64>,
) -> Result<(), PagerError> {
    let expected = sha256_hex(token.as_bytes());
    if owner == Some(caller.agent_id.as_str())
        && stored_hash == Some(expected.as_str())
        && expires.is_some_and(|epoch| epoch > Utc::now().timestamp())
    {
        Ok(())
    } else {
        Err(PagerError::Forbidden("invalid or stale task lease".into()))
    }
}

fn recover_expired_leases(tx: &rusqlite::Transaction<'_>) -> Result<(), PagerError> {
    let now = Utc::now().timestamp();
    tx.execute(
        "UPDATE investigations SET status='queued', lease_owner=NULL, lease_token_sha256=NULL,
         lease_expires_epoch=NULL, updated_at_utc=?2
         WHERE status IN ('claimed','running') AND lease_expires_epoch < ?1 AND attempts < ?3",
        params![now, Utc::now().to_rfc3339(), MAX_ATTEMPTS],
    )?;
    tx.execute(
        "UPDATE investigations SET status='failed', lease_owner=NULL, lease_token_sha256=NULL,
         lease_expires_epoch=NULL, last_error='worker lease expired after retry limit', updated_at_utc=?2
         WHERE status IN ('claimed','running') AND lease_expires_epoch < ?1 AND attempts >= ?3",
        params![now, Utc::now().to_rfc3339(), MAX_ATTEMPTS],
    )?;
    tx.execute(
        "UPDATE investigations SET status='expired', updated_at_utc=?1
         WHERE status='queued' AND expires_at_utc <= ?1",
        params![Utc::now().to_rfc3339()],
    )?;
    Ok(())
}

fn expire_queued(conn: &Connection) -> Result<(), PagerError> {
    conn.execute(
        "UPDATE investigations SET status='expired', updated_at_utc=?1
         WHERE status='queued' AND expires_at_utc <= ?1",
        params![Utc::now().to_rfc3339()],
    )?;
    Ok(())
}

fn fetch_by_id(conn: &Connection, id: &str) -> Result<Option<InvestigationRecord>, PagerError> {
    conn.query_row(
        "SELECT request_id, request_json, status, request_sha256, attempts, receipt_json,
                receipt_sha256, last_error, created_at_utc, updated_at_utc
         FROM investigations WHERE request_id=?1",
        params![id],
        row_to_record_by_id,
    )
    .optional()
    .map_err(PagerError::from)
}

fn fetch_by_id_tx(
    tx: &rusqlite::Transaction<'_>,
    id: &str,
) -> Result<Option<InvestigationRecord>, PagerError> {
    tx.query_row(
        "SELECT request_id, request_json, status, request_sha256, attempts, receipt_json,
                receipt_sha256, last_error, created_at_utc, updated_at_utc
         FROM investigations WHERE request_id=?1",
        params![id],
        row_to_record_by_id,
    )
    .optional()
    .map_err(PagerError::from)
}

fn row_to_record_by_id(row: &rusqlite::Row<'_>) -> rusqlite::Result<InvestigationRecord> {
    let request_json: String = row.get(1)?;
    let request: InvestigationRequest = serde_json::from_str(&request_json).map_err(|e| {
        rusqlite::Error::FromSqlConversionFailure(1, rusqlite::types::Type::Text, Box::new(e))
    })?;
    let status_raw: String = row.get(2)?;
    let status = InvestigationStatus::parse(&status_raw).map_err(|e| {
        rusqlite::Error::FromSqlConversionFailure(2, rusqlite::types::Type::Text, Box::new(e))
    })?;
    let receipt_json: Option<String> = row.get(5)?;
    let receipt = receipt_json
        .map(|raw| {
            serde_json::from_str(&raw).map_err(|e| {
                rusqlite::Error::FromSqlConversionFailure(
                    5,
                    rusqlite::types::Type::Text,
                    Box::new(e),
                )
            })
        })
        .transpose()?;
    Ok(InvestigationRecord {
        request,
        status,
        attempts: row.get::<_, i64>(4)?.max(0) as u32,
        request_sha256: row.get(3)?,
        receipt,
        receipt_sha256: row.get(6)?,
        last_error: row.get(7)?,
        created_at_utc: row.get(8)?,
        updated_at_utc: row.get(9)?,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use kammi_link_core::{AgentRole, ProviderSurface};

    fn caller(id: &str, connection: &str, scopes: &[&str]) -> AuthenticatedCaller {
        AuthenticatedCaller {
            connection_id: connection.into(),
            agent_id: id.into(),
            display_name: id.into(),
            role: if id == DEFAULT_TARGET_WORKER {
                AgentRole::Engineer
            } else {
                AgentRole::Scientist
            },
            provider: if id == DEFAULT_TARGET_WORKER {
                ProviderSurface::Codex
            } else {
                ProviderSurface::ChatGpt
            },
            scopes: scopes.iter().map(|s| (*s).into()).collect(),
            model_identity: "test".into(),
            transport: "test".into(),
        }
    }

    fn draft(key: &str) -> InvestigationDraft {
        InvestigationDraft {
            source_scope_id: "fixture-readonly".into(),
            question: "Inspect the fixture source and cite exact lines.".into(),
            required_evidence: vec!["source path and line range".into()],
            idempotency_key: key.into(),
        }
    }

    fn bindings() -> std::collections::HashMap<String, String> {
        std::collections::HashMap::from([("fixture-readonly".into(), "e".repeat(64))])
    }

    #[test]
    fn scoped_request_claim_receipt_and_ownership_round_trip() {
        let store = PagerStore::open_in_memory().unwrap();
        let scientist = caller(
            "scientist-one",
            "scientist-conn",
            &[SCOPE_PAGER_REQUEST, SCOPE_PAGER_READ, SCOPE_PAGER_CANCEL],
        );
        let worker = caller(DEFAULT_TARGET_WORKER, "worker-conn", &[SCOPE_PAGER_WORKER]);
        let denied = caller("scientist-two", "other-conn", &[SCOPE_PAGER_READ]);
        let created = store
            .submit(&scientist, draft("fixture-key-0001"), &bindings())
            .unwrap();
        assert_eq!(created.status, InvestigationStatus::Queued);
        assert_eq!(created.request.source_scope_binding_sha256, "e".repeat(64));
        assert!(matches!(
            store.submit(
                &scientist,
                draft("fixture-key-0002"),
                &std::collections::HashMap::new()
            ),
            Err(PagerError::Forbidden(_))
        ));
        assert!(matches!(
            store.read_owned(&denied, &created.request.request_id),
            Err(PagerError::NotFound)
        ));
        assert_eq!(
            store
                .submit(&scientist, draft("fixture-key-0001"), &bindings())
                .unwrap()
                .request
                .request_id,
            created.request.request_id
        );

        let lease = store.claim_next(&worker).unwrap().unwrap();
        assert_eq!(lease.record.request.requester_agent_id, scientist.agent_id);
        assert_eq!(
            store
                .heartbeat(&worker, &created.request.request_id, &lease.lease_token)
                .unwrap(),
            InvestigationStatus::Running
        );
        let receipt = InvestigationReceipt {
            request_id: created.request.request_id.clone(),
            request_sha256: created.request_sha256.clone(),
            investigator_agent_id: worker.agent_id.clone(),
            execution_identity: "fake-codex-fixture".into(),
            started_at_utc: Utc::now().to_rfc3339(),
            completed_at_utc: Utc::now().to_rfc3339(),
            source_scope_id: "fixture-readonly".into(),
            source_revision: Some("abc123".into()),
            source_dirty: Some(false),
            execution_exit_code: 0,
            codex_cli_version: "fake-codex 0.1".into(),
            source_manifest_sha256: "b".repeat(64),
            execution_log_sha256: "c".repeat(64),
            execution_log_bytes: 0,
            stderr_sha256: "d".repeat(64),
            stderr_bytes: 0,
            actual_operations: vec![
                "copied configured source fixture".into(),
                "ran fake Codex executable".into(),
            ],
            source_evidence: vec![SourceEvidence {
                relative_path: "src/lib.rs".into(),
                sha256: "a".repeat(64),
                bytes: 120,
            }],
            findings: "Finding backed by fixture line 3.".into(),
            unresolved: vec![],
            evidence_level: "V0_reported_with_primary_manifest".into(),
        };
        let completed = store
            .complete(
                &worker,
                &created.request.request_id,
                &lease.lease_token,
                receipt,
            )
            .unwrap();
        assert_eq!(completed.status, InvestigationStatus::Completed);
        assert!(completed.receipt_sha256.is_some());
        assert_eq!(
            store
                .read_owned(&scientist, &created.request.request_id)
                .unwrap()
                .receipt
                .unwrap()
                .investigator_agent_id,
            worker.agent_id
        );
        assert!(matches!(
            store.read_owned(&denied, &created.request.request_id),
            Err(PagerError::NotFound)
        ));
    }

    #[test]
    fn idempotency_scope_and_worker_identity_fail_closed() {
        let store = PagerStore::open_in_memory().unwrap();
        let scientist = caller("scientist-one", "scientist-conn", &[SCOPE_PAGER_REQUEST]);
        let other = caller("scientist-two", "other-conn", &[SCOPE_PAGER_REQUEST]);
        let stranger_worker = caller("codex", "bad-worker", &[SCOPE_PAGER_WORKER]);
        let allowed = bindings();
        store
            .submit(&scientist, draft("same-key-0001"), &allowed)
            .unwrap();
        let mut changed = draft("same-key-0001");
        changed.question.push_str(" changed");
        assert!(matches!(
            store.submit(&scientist, changed, &allowed),
            Err(PagerError::Conflict(_))
        ));
        assert!(store
            .submit(&other, draft("same-key-0001"), &allowed)
            .is_ok());
        assert!(matches!(
            store.claim_next(&stranger_worker),
            Err(PagerError::Forbidden(_))
        ));
    }

    #[test]
    fn owner_continuity_uses_authenticated_agent_not_connection_id() {
        let store = PagerStore::open_in_memory().unwrap();
        let first_connection = caller(
            "scientist-one",
            "connection-before-restart",
            &[SCOPE_PAGER_REQUEST, SCOPE_PAGER_READ],
        );
        let resumed_connection = caller(
            "scientist-one",
            "connection-after-reauth",
            &[SCOPE_PAGER_READ],
        );
        let record = store
            .submit(&first_connection, draft("resume-key-0001"), &bindings())
            .unwrap();

        let listed = store.query_owned(&resumed_connection, 10).unwrap();
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].request.request_id, record.request.request_id);
        assert_eq!(
            store
                .read_owned(&resumed_connection, &record.request.request_id)
                .unwrap()
                .status,
            InvestigationStatus::Queued
        );
    }

    #[test]
    fn running_cancel_requires_worker_confirmation() {
        let store = PagerStore::open_in_memory().unwrap();
        let scientist = caller(
            "scientist-one",
            "scientist-conn",
            &[SCOPE_PAGER_REQUEST, SCOPE_PAGER_READ, SCOPE_PAGER_CANCEL],
        );
        let worker = caller(DEFAULT_TARGET_WORKER, "worker-conn", &[SCOPE_PAGER_WORKER]);
        let record = store
            .submit(&scientist, draft("cancel-key-0001"), &bindings())
            .unwrap();
        let lease = store.claim_next(&worker).unwrap().unwrap();
        assert_eq!(
            store
                .heartbeat(&worker, &record.request.request_id, &lease.lease_token)
                .unwrap(),
            InvestigationStatus::Running
        );
        assert_eq!(
            store
                .cancel_owned(&scientist, &record.request.request_id)
                .unwrap(),
            InvestigationStatus::CancelRequested
        );
        assert_eq!(
            store
                .heartbeat(&worker, &record.request.request_id, &lease.lease_token)
                .unwrap(),
            InvestigationStatus::CancelRequested
        );
        store
            .confirm_cancelled(&worker, &record.request.request_id, &lease.lease_token)
            .unwrap();
        assert_eq!(
            store
                .read_owned(&scientist, &record.request.request_id)
                .unwrap()
                .status,
            InvestigationStatus::Cancelled
        );
    }
}

fn is_sha256(value: &str) -> bool {
    value.len() == 64 && value.bytes().all(|b| b.is_ascii_hexdigit())
}

fn safe_relative_evidence_path(value: &str) -> bool {
    !value.is_empty()
        && !value.chars().any(char::is_control)
        && !value.starts_with('/')
        && !value.contains('\\')
        && !value.contains(':')
        && value
            .split('/')
            .all(|part| !part.is_empty() && part != "." && part != "..")
}
