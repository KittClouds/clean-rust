//! Authority Broker & Reusable Capability Relay over frozen Kammi Library V1.
//!
//! Phase A hardened security invariants:
//! - Workers receive ONLY short-lived, run-bound, panel-scoped `ScopedCapability` tokens,
//!   NEVER the Library's master credential.
//! - Capability signatures bind ALL fields INCLUDING `evidence_bindings`.
//! - Monotonic per-run `fencing_token` is enforced at the protected Library boundary so
//!   a stale worker whose lease was reclaimed CANNOT open panels or commit results.
//! - Idempotent commits verify `payload_sha256` on `request_id` replay: identical payloads
//!   reconcile cleanly (incrementing `duplicate_reconciled_count`); conflicting payloads
//!   fail closed with `IdempotencyPayloadConflict`.
//! - Persistence errors propagate cleanly (never silently discarded).

use crate::model::{now_ms, sha256_hex, EvidenceBinding, FaultClass, FaultRecord};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use thiserror::Error;

#[derive(Debug, Error, Clone, PartialEq, Eq)]
pub enum AuthorityError {
    #[error("relay or Library V1 substrate temporarily unavailable: {0}")]
    RelayUnavailable(String),
    #[error("master credentials are forbidden inside worker capabilities")]
    MasterCredentialForbidden,
    #[error("panel '{panel_id}' is outside the approved capability allowlist")]
    PanelNotAllowed { panel_id: String },
    #[error("capability expired at {expires_ms} (now={now_ms})")]
    CapabilityExpired { expires_ms: i64, now_ms: i64 },
    #[error("capability principal mismatch: expected '{expected}', got '{actual}'")]
    PrincipalMismatch { expected: String, actual: String },
    #[error("capability run mismatch: expected '{expected}', got '{actual}'")]
    RunMismatch { expected: String, actual: String },
    #[error("capability signature verification failed")]
    InvalidCapabilitySignature,
    #[error("grant '{grant_id}' is missing, revoked, or expired at point of execution")]
    GrantInvalidOrExpired { grant_id: String },
    #[error("missing required independent approval for role '{role}': {detail}")]
    MissingIndependentApproval { role: String, detail: String },
    #[error("stale fencing token for scope '{scope}': presented {presented}, active fence is {active}")]
    StaleFencingToken {
        scope: String,
        presented: u64,
        active: u64,
    },
    #[error("idempotency payload conflict for request_id '{request_id}': existing sha256 {existing_sha256} != incoming {incoming_sha256}")]
    IdempotencyPayloadConflict {
        request_id: String,
        existing_sha256: String,
        incoming_sha256: String,
    },
    #[error("storage or persistence failure: {0}")]
    StorageFailure(String),
    #[error("panel not found in Library V1: {0}")]
    PanelNotFound(String),
    #[error("malformed Library protocol response: {0}")]
    MalformedResponse(String),
}

impl AuthorityError {
    pub fn to_fault_record(&self) -> FaultRecord {
        let mut details = BTreeMap::new();
        let class = match self {
            AuthorityError::RelayUnavailable(msg) | AuthorityError::MalformedResponse(msg) => {
                details.insert("detail".into(), msg.clone());
                FaultClass::RelayUnavailable
            }
            AuthorityError::CapabilityExpired { .. }
            | AuthorityError::GrantInvalidOrExpired { .. } => FaultClass::GrantExpired,
            AuthorityError::MissingIndependentApproval { role, detail } => {
                details.insert("role".into(), role.clone());
                details.insert("detail".into(), detail.clone());
                FaultClass::MissingIndependentApproval
            }
            AuthorityError::StaleFencingToken {
                scope,
                presented,
                active,
            } => {
                details.insert("scope".into(), scope.clone());
                details.insert("presented".into(), presented.to_string());
                details.insert("active".into(), active.to_string());
                FaultClass::StaleFencingToken
            }
            AuthorityError::IdempotencyPayloadConflict { request_id, .. } => {
                details.insert("request_id".into(), request_id.clone());
                FaultClass::IdempotencyConflict
            }
            AuthorityError::StorageFailure(msg) => {
                details.insert("detail".into(), msg.clone());
                FaultClass::StoragePersistenceFailure
            }
            _ => FaultClass::AuthorityDenied,
        };
        FaultRecord {
            class,
            message: self.to_string(),
            details,
        }
    }
}

/// Narrow, short-lived, run-bound capability minted by the Authority Broker for a worker.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScopedCapability {
    pub capability_id: String,
    pub principal_id: String,
    pub run_id: String,
    pub stage_id: String,
    pub operation: String,
    pub grant_id: String,
    pub fencing_token: u64,
    pub allowed_panel_ids: BTreeSet<String>,
    pub evidence_bindings: Vec<EvidenceBinding>,
    pub issued_ms: i64,
    pub expires_ms: i64,
    pub signature: String,
}

/// Active grant registered in Kammi Library V1.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LibraryGrant {
    pub grant_id: String,
    pub actor_id: String,
    pub run_id: String,
    pub stage_id: String,
    pub allowed_panel_ids: BTreeSet<String>,
    pub expires_ms: i64,
    pub revoked: bool,
}

/// Independent approval record (e.g., leakage clearance, writer appointment, evaluator review).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct IndependentApproval {
    pub role: String,
    pub approver: String,
    pub seal_root: String,
    pub artifact_sha256: String,
    pub disposition: String,
}

/// Immutable journal entry committed into Kammi Library V1.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LibraryJournalEvent {
    pub seq: u64,
    pub request_id: String,
    pub event_id: String,
    pub kind: String,
    pub actor: String,
    pub artifact_id: String,
    pub payload_sha256: String,
    pub seal_root: Option<String>,
}

/// Panel bytes returned through the protected relay.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProtectedPanelPayload {
    pub panel_id: String,
    pub sha256: String,
    pub body: Vec<u8>,
}

/// Telemetry metrics tracked by a `LibrarySubstrate` implementation.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct LibraryMetrics {
    pub total_requests: u64,
    pub duplicate_commits_reconciled: u64,
    pub stale_fence_rejections: u64,
    pub unauthorized_rejections: u64,
}

/// Narrow substrate interface to frozen Kammi Library V1.
pub trait LibrarySubstrate: Send + Sync {
    fn check_health(&self) -> Result<(), AuthorityError>;
    /// Advance or verify the monotonic active fencing token for a protected scope.
    /// Returns the active fence if `token >= active`; rejects with `StaleFencingToken` if `token < active`.
    fn advance_fence(&self, fence_scope: &str, fencing_token: u64) -> Result<u64, AuthorityError>;
    fn verify_grant(
        &self,
        grant_id: &str,
        actor_id: &str,
        run_id: &str,
        stage_id: &str,
    ) -> Result<LibraryGrant, AuthorityError>;
    fn verify_approval(
        &self,
        role: &str,
        required_disposition: &str,
    ) -> Result<IndependentApproval, AuthorityError>;
    fn open_protected_panel(
        &self,
        panel_id: &str,
        actor_id: &str,
        fence_scope: &str,
        fencing_token: u64,
        request_id: &str,
    ) -> Result<ProtectedPanelPayload, AuthorityError>;
    /// Idempotent artifact + seal commit deduplicated by `request_id` with payload-hash verification
    /// and monotonic fencing enforcement at the Library boundary.
    fn commit_evidence_idempotent(
        &self,
        request_id: &str,
        kind: &str,
        actor: &str,
        fence_scope: &str,
        fencing_token: u64,
        payload_bytes: &[u8],
        parent_seals: &[String],
    ) -> Result<LibraryJournalEvent, AuthorityError>;
    /// Look up an already-committed event by `request_id` (enables crash-recovery reconciliation
    /// before repeating an external side effect).
    fn lookup_event_by_request_id(
        &self,
        request_id: &str,
    ) -> Result<Option<LibraryJournalEvent>, AuthorityError>;
    fn journal_events(&self) -> Vec<LibraryJournalEvent>;
    fn metrics(&self) -> LibraryMetrics {
        LibraryMetrics::default()
    }
}

/// Compute canonical capability signature binding ALL fields including `evidence_bindings`.
pub fn sign_capability(signing_secret: &str, cap: &ScopedCapability) -> String {
    let panels: Vec<&str> = cap.allowed_panel_ids.iter().map(String::as_str).collect();
    let mut bindings: Vec<String> = cap
        .evidence_bindings
        .iter()
        .map(|b| format!("{}:{}:{}", b.name, b.kind, b.sha256))
        .collect();
    bindings.sort();
    let canonical = format!(
        "{}|{}|{}|{}|{}|{}|{}|{}|{}|{}|{}|{}",
        signing_secret,
        cap.capability_id,
        cap.principal_id,
        cap.run_id,
        cap.stage_id,
        cap.operation,
        cap.grant_id,
        cap.fencing_token,
        cap.issued_ms,
        cap.expires_ms,
        panels.join(","),
        bindings.join(";"),
    );
    sha256_hex(canonical.as_bytes())
}

/// Reusable Authority Broker mediating all worker access to Kammi Library V1.
pub struct AuthorityBroker {
    substrate: Arc<dyn LibrarySubstrate>,
    signing_secret: String,
}

impl AuthorityBroker {
    pub fn new(substrate: Arc<dyn LibrarySubstrate>, signing_secret: impl Into<String>) -> Self {
        Self {
            substrate,
            signing_secret: signing_secret.into(),
        }
    }

    pub fn substrate(&self) -> &Arc<dyn LibrarySubstrate> {
        &self.substrate
    }

    /// Mint a short-lived, run-bound capability ONLY after verifying:
    /// - Library substrate health,
    /// - Not a master credential principal,
    /// - All required independent approvals exist in the Library (broker never mints missing approvals),
    /// - Live grant exists, is unexpired, is not revoked, and covers the exact requested panels,
    /// - Fencing token is monotonic at the Library boundary.
    pub fn mint_capability(
        &self,
        principal_id: &str,
        run_id: &str,
        stage_id: &str,
        operation: &str,
        grant_id: &str,
        fence_scope: &str,
        fencing_token: u64,
        requested_panels: &BTreeSet<String>,
        required_approvals: &[(String, String)],
        evidence_bindings: Vec<EvidenceBinding>,
        ttl_ms: i64,
    ) -> Result<ScopedCapability, AuthorityError> {
        if principal_id.eq_ignore_ascii_case("master") || principal_id.contains("master.secret") {
            return Err(AuthorityError::MasterCredentialForbidden);
        }

        self.substrate.check_health()?;

        for (role, required_disp) in required_approvals {
            let _ = self.substrate.verify_approval(role, required_disp)?;
        }

        let grant = self
            .substrate
            .verify_grant(grant_id, principal_id, run_id, stage_id)?;
        let now = now_ms();
        if grant.revoked || grant.expires_ms <= now {
            return Err(AuthorityError::GrantInvalidOrExpired {
                grant_id: grant_id.to_string(),
            });
        }
        for p in requested_panels {
            if !grant.allowed_panel_ids.contains(p) {
                return Err(AuthorityError::PanelNotAllowed {
                    panel_id: p.clone(),
                });
            }
        }

        let _ = self.substrate.advance_fence(fence_scope, fencing_token)?;

        let expires_ms = (now + ttl_ms).min(grant.expires_ms);
        let mut cap = ScopedCapability {
            capability_id: format!("cap-{}", uuid::Uuid::new_v4()),
            principal_id: principal_id.to_string(),
            run_id: run_id.to_string(),
            stage_id: stage_id.to_string(),
            operation: operation.to_string(),
            grant_id: grant_id.to_string(),
            fencing_token,
            allowed_panel_ids: requested_panels.clone(),
            evidence_bindings,
            issued_ms: now,
            expires_ms,
            signature: String::new(),
        };
        cap.signature = sign_capability(&self.signing_secret, &cap);
        Ok(cap)
    }

    /// Revalidate a capability, its signature (including evidence bindings), expiry,
    /// live Library V1 grant, and monotonic fence at the exact point of execution.
    pub fn revalidate_capability(
        &self,
        cap: &ScopedCapability,
        expected_principal: &str,
        expected_run_id: &str,
        fence_scope: &str,
    ) -> Result<(), AuthorityError> {
        if cap.principal_id.eq_ignore_ascii_case("master") {
            return Err(AuthorityError::MasterCredentialForbidden);
        }
        if cap.principal_id != expected_principal {
            return Err(AuthorityError::PrincipalMismatch {
                expected: expected_principal.to_string(),
                actual: cap.principal_id.clone(),
            });
        }
        if cap.run_id != expected_run_id {
            return Err(AuthorityError::RunMismatch {
                expected: expected_run_id.to_string(),
                actual: cap.run_id.clone(),
            });
        }
        if sign_capability(&self.signing_secret, cap) != cap.signature {
            return Err(AuthorityError::InvalidCapabilitySignature);
        }
        let now = now_ms();
        if cap.expires_ms <= now {
            return Err(AuthorityError::CapabilityExpired {
                expires_ms: cap.expires_ms,
                now_ms: now,
            });
        }
        let grant = self.substrate.verify_grant(
            &cap.grant_id,
            &cap.principal_id,
            &cap.run_id,
            &cap.stage_id,
        )?;
        if grant.revoked || grant.expires_ms <= now {
            return Err(AuthorityError::GrantInvalidOrExpired {
                grant_id: cap.grant_id.clone(),
            });
        }
        let _ = self.substrate.advance_fence(fence_scope, cap.fencing_token)?;
        Ok(())
    }

    /// Open a single protected panel strictly through a verified, fenced `ScopedCapability`.
    pub fn open_panel(
        &self,
        cap: &ScopedCapability,
        caller_principal: &str,
        expected_run_id: &str,
        fence_scope: &str,
        panel_id: &str,
    ) -> Result<ProtectedPanelPayload, AuthorityError> {
        self.revalidate_capability(cap, caller_principal, expected_run_id, fence_scope)?;
        if !cap.allowed_panel_ids.contains(panel_id) {
            return Err(AuthorityError::PanelNotAllowed {
                panel_id: panel_id.to_string(),
            });
        }
        let req_id = format!("open:{}:{}:{}", cap.run_id, cap.capability_id, panel_id);
        self.substrate.open_protected_panel(
            panel_id,
            &cap.principal_id,
            fence_scope,
            cap.fencing_token,
            &req_id,
        )
    }

    /// Submit protected result bytes through the broker with deterministic idempotent `request_id`
    /// and active fencing token verification.
    pub fn commit_protected_result(
        &self,
        cap: &ScopedCapability,
        caller_principal: &str,
        expected_run_id: &str,
        fence_scope: &str,
        request_id: &str,
        kind: &str,
        payload_bytes: &[u8],
        parent_seals: &[String],
    ) -> Result<LibraryJournalEvent, AuthorityError> {
        self.revalidate_capability(cap, caller_principal, expected_run_id, fence_scope)?;
        self.substrate.commit_evidence_idempotent(
            request_id,
            kind,
            &cap.principal_id,
            fence_scope,
            cap.fencing_token,
            payload_bytes,
            parent_seals,
        )
    }
}

/// Persistent file-backed (or in-memory) Library V1 test substrate with injectable outages,
/// storage failures, monotonic fencing, grant revocation, and strict `request_id` deduplication.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
struct MockLibraryState {
    unavailable_remaining: u32,
    simulate_disk_full: bool,
    fences: BTreeMap<String, u64>,
    grants: BTreeMap<String, LibraryGrant>,
    approvals: BTreeMap<String, IndependentApproval>,
    panels: BTreeMap<String, ProtectedPanelPayload>,
    journal: Vec<LibraryJournalEvent>,
}

pub struct PersistentMockLibrary {
    backing_file: Option<PathBuf>,
    state: Mutex<MockLibraryState>,
    total_requests: AtomicU64,
    duplicate_reconciled: AtomicU64,
    stale_fence_rejections: AtomicU64,
    unauthorized_rejections: AtomicU64,
}

impl PersistentMockLibrary {
    pub fn in_memory() -> Self {
        Self {
            backing_file: None,
            state: Mutex::new(MockLibraryState::default()),
            total_requests: AtomicU64::new(0),
            duplicate_reconciled: AtomicU64::new(0),
            stale_fence_rejections: AtomicU64::new(0),
            unauthorized_rejections: AtomicU64::new(0),
        }
    }

    pub fn open_file(path: impl AsRef<Path>) -> Result<Self, std::io::Error> {
        let p = path.as_ref().to_path_buf();
        let state = if p.exists() {
            let bytes = fs::read(&p)?;
            serde_json::from_slice(&bytes).map_err(|e| {
                std::io::Error::new(std::io::ErrorKind::InvalidData, e.to_string())
            })?
        } else {
            MockLibraryState::default()
        };
        Ok(Self {
            backing_file: Some(p),
            state: Mutex::new(state),
            total_requests: AtomicU64::new(0),
            duplicate_reconciled: AtomicU64::new(0),
            stale_fence_rejections: AtomicU64::new(0),
            unauthorized_rejections: AtomicU64::new(0),
        })
    }

    fn persist_locked(&self, state: &MockLibraryState) -> Result<(), AuthorityError> {
        if state.simulate_disk_full {
            return Err(AuthorityError::StorageFailure(
                "simulated storage exhaustion (ENOSPC)".into(),
            ));
        }
        if let Some(ref p) = self.backing_file {
            if let Some(parent) = p.parent() {
                fs::create_dir_all(parent)
                    .map_err(|e| AuthorityError::StorageFailure(e.to_string()))?;
            }
            let tmp = p.with_extension(format!("tmp.{}", uuid::Uuid::new_v4()));
            let bytes = serde_json::to_vec_pretty(state)
                .map_err(|e| AuthorityError::StorageFailure(e.to_string()))?;
            fs::write(&tmp, bytes).map_err(|e| AuthorityError::StorageFailure(e.to_string()))?;
            if let Err(e) = fs::rename(&tmp, p) {
                // Windows rename over existing target can return AlreadyExists/PermissionDenied;
                // fall back to remove+rename safely while propagating real I/O failures.
                if p.exists() {
                    let _ = fs::remove_file(p);
                }
                if let Err(e2) = fs::rename(&tmp, p) {
                    let _ = fs::remove_file(&tmp);
                    return Err(AuthorityError::StorageFailure(format!("{e}; retry: {e2}")));
                }
            }
        }
        Ok(())
    }

    pub fn set_transient_outages(&self, count: u32) {
        let mut st = self.state.lock().unwrap();
        st.unavailable_remaining = count;
        let _ = self.persist_locked(&st);
    }

    pub fn set_simulate_disk_full(&self, full: bool) {
        let mut st = self.state.lock().unwrap();
        st.simulate_disk_full = full;
    }

    pub fn add_grant(&self, grant: LibraryGrant) {
        let mut st = self.state.lock().unwrap();
        st.grants.insert(grant.grant_id.clone(), grant);
        let _ = self.persist_locked(&st);
    }

    pub fn revoke_or_expire_grant(&self, grant_id: &str) {
        let mut st = self.state.lock().unwrap();
        if let Some(g) = st.grants.get_mut(grant_id) {
            g.revoked = true;
            g.expires_ms = 0;
        }
        let _ = self.persist_locked(&st);
    }

    pub fn add_approval(&self, approval: IndependentApproval) {
        let mut st = self.state.lock().unwrap();
        st.approvals.insert(approval.role.clone(), approval);
        let _ = self.persist_locked(&st);
    }

    pub fn add_panel(&self, panel_id: impl Into<String>, body: Vec<u8>) {
        let mut st = self.state.lock().unwrap();
        let id = panel_id.into();
        let sha = sha256_hex(&body);
        st.panels.insert(
            id.clone(),
            ProtectedPanelPayload {
                panel_id: id,
                sha256: sha,
                body,
            },
        );
        let _ = self.persist_locked(&st);
    }

    fn check_and_advance_fence_locked(
        &self,
        st: &mut MockLibraryState,
        fence_scope: &str,
        token: u64,
    ) -> Result<u64, AuthorityError> {
        let active = st.fences.get(fence_scope).copied().unwrap_or(0);
        if token < active {
            self.stale_fence_rejections.fetch_add(1, Ordering::Relaxed);
            return Err(AuthorityError::StaleFencingToken {
                scope: fence_scope.to_string(),
                presented: token,
                active,
            });
        }
        if token > active {
            st.fences.insert(fence_scope.to_string(), token);
        }
        Ok(token)
    }
}

impl LibrarySubstrate for PersistentMockLibrary {
    fn check_health(&self) -> Result<(), AuthorityError> {
        self.total_requests.fetch_add(1, Ordering::Relaxed);
        let mut st = self.state.lock().unwrap();
        if st.unavailable_remaining > 0 {
            st.unavailable_remaining -= 1;
            let _ = self.persist_locked(&st);
            return Err(AuthorityError::RelayUnavailable(
                "simulated Library/relay outage".into(),
            ));
        }
        Ok(())
    }

    fn advance_fence(&self, fence_scope: &str, fencing_token: u64) -> Result<u64, AuthorityError> {
        self.total_requests.fetch_add(1, Ordering::Relaxed);
        let mut st = self.state.lock().unwrap();
        let active = self.check_and_advance_fence_locked(&mut st, fence_scope, fencing_token)?;
        self.persist_locked(&st)?;
        Ok(active)
    }

    fn verify_grant(
        &self,
        grant_id: &str,
        actor_id: &str,
        run_id: &str,
        stage_id: &str,
    ) -> Result<LibraryGrant, AuthorityError> {
        self.total_requests.fetch_add(1, Ordering::Relaxed);
        let st = self.state.lock().unwrap();
        let g = st.grants.get(grant_id).ok_or_else(|| {
            self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
            AuthorityError::GrantInvalidOrExpired {
                grant_id: grant_id.to_string(),
            }
        })?;
        if g.actor_id != actor_id || g.run_id != run_id || g.stage_id != stage_id {
            self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
            return Err(AuthorityError::GrantInvalidOrExpired {
                grant_id: grant_id.to_string(),
            });
        }
        Ok(g.clone())
    }

    fn verify_approval(
        &self,
        role: &str,
        required_disposition: &str,
    ) -> Result<IndependentApproval, AuthorityError> {
        self.total_requests.fetch_add(1, Ordering::Relaxed);
        let st = self.state.lock().unwrap();
        let app = st.approvals.get(role).ok_or_else(|| {
            self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
            AuthorityError::MissingIndependentApproval {
                role: role.to_string(),
                detail: "no approval seal registered in Library V1".into(),
            }
        })?;
        if app.disposition != required_disposition {
            self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
            return Err(AuthorityError::MissingIndependentApproval {
                role: role.to_string(),
                detail: format!(
                    "expected disposition '{required_disposition}', found '{}'",
                    app.disposition
                ),
            });
        }
        Ok(app.clone())
    }

    fn open_protected_panel(
        &self,
        panel_id: &str,
        actor_id: &str,
        fence_scope: &str,
        fencing_token: u64,
        _request_id: &str,
    ) -> Result<ProtectedPanelPayload, AuthorityError> {
        self.total_requests.fetch_add(1, Ordering::Relaxed);
        if actor_id.eq_ignore_ascii_case("master") || actor_id.contains("master.secret") {
            self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
            return Err(AuthorityError::MasterCredentialForbidden);
        }
        let mut st = self.state.lock().unwrap();
        let now = now_ms();
        let authorized = st.grants.values().any(|g| {
            g.actor_id == actor_id
                && !g.revoked
                && g.expires_ms > now
                && g.allowed_panel_ids.contains(panel_id)
        });
        if !authorized {
            self.unauthorized_rejections.fetch_add(1, Ordering::Relaxed);
            return Err(AuthorityError::PanelNotAllowed {
                panel_id: panel_id.to_string(),
            });
        }
        self.check_and_advance_fence_locked(&mut st, fence_scope, fencing_token)?;
        st.panels
            .get(panel_id)
            .cloned()
            .ok_or_else(|| AuthorityError::PanelNotFound(panel_id.to_string()))
    }

    fn commit_evidence_idempotent(
        &self,
        request_id: &str,
        kind: &str,
        actor: &str,
        fence_scope: &str,
        fencing_token: u64,
        payload_bytes: &[u8],
        parent_seals: &[String],
    ) -> Result<LibraryJournalEvent, AuthorityError> {
        self.total_requests.fetch_add(1, Ordering::Relaxed);
        let mut st = self.state.lock().unwrap();
        self.check_and_advance_fence_locked(&mut st, fence_scope, fencing_token)?;

        let payload_sha = sha256_hex(payload_bytes);
        if let Some(existing) = st.journal.iter().find(|e| e.request_id == request_id) {
            if existing.payload_sha256 != payload_sha {
                return Err(AuthorityError::IdempotencyPayloadConflict {
                    request_id: request_id.to_string(),
                    existing_sha256: existing.payload_sha256.clone(),
                    incoming_sha256: payload_sha,
                });
            }
            self.duplicate_reconciled.fetch_add(1, Ordering::Relaxed);
            return Ok(existing.clone());
        }

        let seq = (st.journal.len() as u64) + 1;
        let artifact_id = format!("sha256:{payload_sha}");
        let seal_input = format!("{artifact_id}|{}", parent_seals.join(","));
        let seal_root = format!("sha256:{}", sha256_hex(seal_input.as_bytes()));
        let event_id = format!("evt-{seq:06}-{}", &payload_sha[..12]);
        let ev = LibraryJournalEvent {
            seq,
            request_id: request_id.to_string(),
            event_id,
            kind: kind.to_string(),
            actor: actor.to_string(),
            artifact_id,
            payload_sha256: payload_sha,
            seal_root: Some(seal_root),
        };
        st.journal.push(ev.clone());
        if let Err(err) = self.persist_locked(&st) {
            // Roll back in-memory push if persistence failed so memory & disk never diverge!
            st.journal.pop();
            return Err(err);
        }
        Ok(ev)
    }

    fn lookup_event_by_request_id(
        &self,
        request_id: &str,
    ) -> Result<Option<LibraryJournalEvent>, AuthorityError> {
        self.total_requests.fetch_add(1, Ordering::Relaxed);
        let st = self.state.lock().unwrap();
        Ok(st
            .journal
            .iter()
            .find(|e| e.request_id == request_id)
            .cloned())
    }

    fn journal_events(&self) -> Vec<LibraryJournalEvent> {
        self.state.lock().unwrap().journal.clone()
    }

    fn metrics(&self) -> LibraryMetrics {
        LibraryMetrics {
            total_requests: self.total_requests.load(Ordering::Relaxed),
            duplicate_commits_reconciled: self.duplicate_reconciled.load(Ordering::Relaxed),
            stale_fence_rejections: self.stale_fence_rejections.load(Ordering::Relaxed),
            unauthorized_rejections: self.unauthorized_rejections.load(Ordering::Relaxed),
        }
    }
}
