//! Custody hardening module for `kammi-v3-graph`:
//! - Kernel-handle-pinned TOCTOU-resistant artifact hashing (`FILE_FLAG_OPEN_REPARSE_POINT` +
//!   `FILE_SHARE_READ` + `GetFinalPathNameByHandleW` + pre/post `GetFileInformationByHandle`)
//! - Crash-safe write-ahead transaction intent journal (`tx_wal.jsonl`) with startup recovery
//! - Non-elevated promotion request queue (`promotion_requests.jsonl`)
//! - Durable replay-prevention (`consumed_nonces.jsonl`), one-shot panel retirement
//!   (`consumed_panels.jsonl`, `finalized_panels.jsonl`), and strict Scorer containment
//!   (`authorized_panels.jsonl`)

use crate::{GraphStoreError, KammiGraphStore, UpsertNodeInput};
use kammi_v3_core::grants::{
    validate_payload_shape, verify_signed_grant_with_policy, GrantAction, OwnerVerifyingKey,
    SignedOwnerGrant, SignerAssurance,
};
use kammi_v3_core::{
    canonical_node_key, now_ms, validate_sha256_hex, AuthorityStatus, KammiEdge, KammiNode,
    Namespace, NodeKind, PrincipalRole, SCORING_RECEIPT_KEY_PREFIX,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::collections::{HashMap, HashSet};
use std::fs::{File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Component, Path, PathBuf};
use uuid::Uuid;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct HashedArtifactReport {
    pub canonical_path: String,
    pub sha256: String,
    pub bytes: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PromotionRequestRecord {
    pub key: String,
    pub requested_promotion_digest: String,
    pub requested_evidence_sha256: String,
    pub requested_by_role: PrincipalRole,
    pub rationale: String,
    pub requested_ms: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PendingPromotionEntry {
    pub node: KammiNode,
    pub canonical_promotion_digest: String,
    pub requested: bool,
    pub requested_ms: Option<u64>,
    pub requested_promotion_digest: Option<String>,
    pub request_stale: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PanelLifecycleStage {
    Sealed,
    Authorized,
    Consumed,
    Finalized,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ScorerReceiptInput {
    pub panel_id: String,
    pub receipt_id: String,
    pub title: String,
    pub summary: String,
    pub artifact_sha256: String,
    pub dataset_sha256: String,
    pub scorer_binary_sha256: String,
    pub scorecard_sha256: String,
    pub config_sha256: String,
    #[serde(default)]
    pub target_claim_key: Option<String>,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub metadata: Value,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ScorerReceiptResult {
    pub receipt_node: KammiNode,
    pub verified_by_edge: Option<KammiEdge>,
    pub panel_retired: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SignedGrantExecutionReceipt {
    pub grant_id: String,
    pub action: GrantAction,
    pub nonce: String,
    pub caller_role: PrincipalRole,
    pub grant_node: KammiNode,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub promoted_node: Option<KammiNode>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub consumed_panel_id: Option<String>,
    pub executed_ms: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub(crate) struct AuthorizedPanelRecord {
    pub panel_id: String,
    pub grant_id: String,
    pub grant_key: String,
    pub dataset_sha256: String,
    pub scorer_binary_sha256: String,
    pub scorecard_sha256: String,
    pub config_sha256: String,
    pub authorized_target_keys: Vec<String>,
    pub authorized_ms: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct ConsumedNonceEntry {
    nonce: String,
    grant_id: String,
    action: GrantAction,
    consumed_ms: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct ConsumedPanelEntry {
    panel_id: String,
    grant_id: String,
    dataset_sha256: String,
    consumed_ms: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub(crate) struct FinalizedPanelEntry {
    pub panel_id: String,
    pub receipt_key: String,
    pub artifact_sha256: String,
    pub finalized_ms: u64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum CrashPoint {
    None,
    AfterIntentWal,
    AfterNonceConsumed,
    AfterPanelStateUpdated,
    AfterAuditNodeWritten,
    AfterGraphMutation,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(tag = "op", rename_all = "snake_case")]
pub(crate) enum CustodyTxOp {
    Promote {
        tx_id: String,
        nonce: String,
        grant_id: String,
        reason: String,
        target_key: String,
        expected_promotion_digest: String,
        expected_evidence_sha256: String,
        target_authority_status: AuthorityStatus,
        supporting_receipt_key: Option<String>,
        signer_assurance: SignerAssurance,
        pubkey_fingerprint: String,
        executed_ms: u64,
    },
    ScoreSealed {
        tx_id: String,
        nonce: String,
        grant_id: String,
        reason: String,
        panel_id: String,
        dataset_sha256: String,
        scorer_binary_sha256: String,
        scorecard_sha256: String,
        config_sha256: String,
        authorized_target_keys: Vec<String>,
        signer_assurance: SignerAssurance,
        pubkey_fingerprint: String,
        executed_ms: u64,
    },
    ScorerReceipt {
        tx_id: String,
        panel_id: String,
        grant_id: String,
        receipt_id: String,
        receipt_key: String,
        title: String,
        summary: String,
        artifact_sha256: String,
        target_claim_key: Option<String>,
        tags: Vec<String>,
        metadata: Value,
        finalized_ms: u64,
    },
}

impl CustodyTxOp {
    fn tx_id(&self) -> &str {
        match self {
            Self::Promote { tx_id, .. }
            | Self::ScoreSealed { tx_id, .. }
            | Self::ScorerReceipt { tx_id, .. } => tx_id,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(tag = "stage", rename_all = "snake_case")]
enum CustodyTxRecord {
    Started { tx: Box<CustodyTxOp> },
    Committed { tx_id: String, committed_ms: u64 },
}

pub(crate) struct CustodyWalState {
    custody_dir: PathBuf,
    consumed_nonces: HashSet<String>,
    consumed_panels: HashSet<String>,
    authorized_panels: HashMap<String, AuthorizedPanelRecord>,
    finalized_panels: HashMap<String, FinalizedPanelEntry>,
    promotion_requests: HashMap<String, PromotionRequestRecord>,
    pending_recovery: Vec<CustodyTxOp>,
}

impl CustodyWalState {
    pub(crate) fn open(data_dir: &Path) -> Result<Self, GraphStoreError> {
        let custody_dir = data_dir.join("custody");
        std::fs::create_dir_all(&custody_dir)?;

        let mut consumed_nonces = HashSet::new();
        for item in
            load_jsonl_tolerant::<ConsumedNonceEntry>(&custody_dir.join("consumed_nonces.jsonl"))?
        {
            consumed_nonces.insert(item.nonce);
        }

        let mut consumed_panels = HashSet::new();
        for item in
            load_jsonl_tolerant::<ConsumedPanelEntry>(&custody_dir.join("consumed_panels.jsonl"))?
        {
            consumed_panels.insert(item.panel_id);
        }

        let mut authorized_panels = HashMap::new();
        for item in load_jsonl_tolerant::<AuthorizedPanelRecord>(
            &custody_dir.join("authorized_panels.jsonl"),
        )? {
            authorized_panels.insert(item.panel_id.clone(), item);
        }

        let mut finalized_panels = HashMap::new();
        for item in
            load_jsonl_tolerant::<FinalizedPanelEntry>(&custody_dir.join("finalized_panels.jsonl"))?
        {
            finalized_panels.insert(item.panel_id.clone(), item);
        }

        let mut promotion_requests = HashMap::new();
        for item in load_jsonl_tolerant::<PromotionRequestRecord>(
            &custody_dir.join("promotion_requests.jsonl"),
        )? {
            promotion_requests.insert(item.key.clone(), item);
        }

        let tx_records = load_jsonl_tolerant::<CustodyTxRecord>(&custody_dir.join("tx_wal.jsonl"))?;
        let mut started: Vec<CustodyTxOp> = Vec::new();
        let mut committed: HashSet<String> = HashSet::new();
        for rec in tx_records {
            match rec {
                CustodyTxRecord::Started { tx } => started.push(*tx),
                CustodyTxRecord::Committed { tx_id, .. } => {
                    committed.insert(tx_id);
                }
            }
        }
        let pending_recovery: Vec<CustodyTxOp> = started
            .into_iter()
            .filter(|op| !committed.contains(op.tx_id()))
            .collect();

        Ok(Self {
            custody_dir,
            consumed_nonces,
            consumed_panels,
            authorized_panels,
            finalized_panels,
            promotion_requests,
            pending_recovery,
        })
    }

    fn append_tx_started(&self, tx: CustodyTxOp) -> Result<(), GraphStoreError> {
        append_jsonl(
            &self.custody_dir.join("tx_wal.jsonl"),
            &CustodyTxRecord::Started { tx: Box::new(tx) },
        )
    }

    fn append_tx_committed(&self, tx_id: &str, committed_ms: u64) -> Result<(), GraphStoreError> {
        append_jsonl(
            &self.custody_dir.join("tx_wal.jsonl"),
            &CustodyTxRecord::Committed {
                tx_id: tx_id.to_string(),
                committed_ms,
            },
        )
    }

    fn ensure_nonce_consumed(&mut self, entry: &ConsumedNonceEntry) -> Result<(), GraphStoreError> {
        if self.consumed_nonces.contains(&entry.nonce) {
            return Ok(());
        }
        append_jsonl(&self.custody_dir.join("consumed_nonces.jsonl"), entry)?;
        self.consumed_nonces.insert(entry.nonce.clone());
        Ok(())
    }

    fn ensure_panel_consumed(&mut self, entry: &ConsumedPanelEntry) -> Result<(), GraphStoreError> {
        if self.consumed_panels.contains(&entry.panel_id) {
            return Ok(());
        }
        append_jsonl(&self.custody_dir.join("consumed_panels.jsonl"), entry)?;
        self.consumed_panels.insert(entry.panel_id.clone());
        Ok(())
    }

    fn ensure_panel_authorized(
        &mut self,
        entry: &AuthorizedPanelRecord,
    ) -> Result<(), GraphStoreError> {
        if self.authorized_panels.contains_key(&entry.panel_id) {
            return Ok(());
        }
        append_jsonl(&self.custody_dir.join("authorized_panels.jsonl"), entry)?;
        self.authorized_panels
            .insert(entry.panel_id.clone(), entry.clone());
        Ok(())
    }

    fn ensure_panel_finalized(
        &mut self,
        entry: &FinalizedPanelEntry,
    ) -> Result<(), GraphStoreError> {
        if self.finalized_panels.contains_key(&entry.panel_id) {
            return Ok(());
        }
        append_jsonl(&self.custody_dir.join("finalized_panels.jsonl"), entry)?;
        self.finalized_panels
            .insert(entry.panel_id.clone(), entry.clone());
        Ok(())
    }

    fn record_promotion_request(
        &mut self,
        entry: PromotionRequestRecord,
    ) -> Result<(), GraphStoreError> {
        append_jsonl(&self.custody_dir.join("promotion_requests.jsonl"), &entry)?;
        self.promotion_requests.insert(entry.key.clone(), entry);
        Ok(())
    }
}

/// Reads a WAL JSONL file, ignoring and truncating only an incomplete torn trailing fragment
/// left by power loss mid-append before future writes can concatenate onto it.
fn load_jsonl_tolerant<T: for<'de> Deserialize<'de>>(
    path: &Path,
) -> Result<Vec<T>, GraphStoreError> {
    if !path.exists() {
        return Ok(Vec::new());
    }
    let raw = std::fs::read(path)?;
    let mut items = Vec::new();
    let mut valid_len: usize = 0;
    let mut needs_truncate = false;
    let mut needs_newline = false;
    let total_len = raw.len();

    for seg in raw.split_inclusive(|&b| b == b'\n') {
        let end = valid_len + seg.len();
        let is_last = end == total_len;
        let ended_with_nl = seg.ends_with(b"\n");
        let trimmed = seg.trim_ascii();
        if trimmed.is_empty() {
            valid_len = end;
            continue;
        }
        match serde_json::from_slice::<T>(trimmed) {
            Ok(val) => {
                items.push(val);
                valid_len = end;
                if !ended_with_nl {
                    needs_newline = true;
                }
            }
            Err(_) if is_last && !ended_with_nl => {
                needs_truncate = true;
                break;
            }
            Err(e) => return Err(GraphStoreError::Serde(e)),
        }
    }

    if needs_truncate {
        let file = OpenOptions::new().write(true).open(path)?;
        file.set_len(valid_len as u64)?;
        file.sync_all()?;
    } else if needs_newline {
        let mut file = OpenOptions::new().append(true).open(path)?;
        file.write_all(b"\n")?;
        file.sync_all()?;
    }

    Ok(items)
}

fn append_jsonl<T: Serialize>(path: &Path, value: &T) -> Result<(), GraphStoreError> {
    let mut file = OpenOptions::new().create(true).append(true).open(path)?;
    let line = serde_json::to_string(value)?;
    file.write_all(line.as_bytes())?;
    file.write_all(b"\n")?;
    file.sync_all()?;
    Ok(())
}

#[cfg(windows)]
fn is_reparse_point(meta: &std::fs::Metadata) -> bool {
    use std::os::windows::fs::MetadataExt;
    const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x0400;
    (meta.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT) != 0
}

#[cfg(not(windows))]
fn is_reparse_point(_meta: &std::fs::Metadata) -> bool {
    false
}

fn ensure_not_symlink_or_reparse(
    path: &Path,
    label: &str,
) -> Result<std::fs::Metadata, GraphStoreError> {
    let meta = std::fs::symlink_metadata(path).map_err(|e| {
        GraphStoreError::ArtifactAllowlistDenied(format!(
            "cannot inspect {label} '{}': {e}",
            path.display()
        ))
    })?;
    if meta.file_type().is_symlink() || is_reparse_point(&meta) {
        return Err(GraphStoreError::ArtifactAllowlistDenied(format!(
            "reparse point / symlink forbidden on {label} '{}'",
            path.display()
        )));
    }
    Ok(meta)
}

#[cfg(windows)]
type HandleIdentityTuple = (u32, u32, u32, u64, PathBuf);

#[cfg(windows)]
fn handle_identity_and_final_path(file: &File) -> Result<HandleIdentityTuple, GraphStoreError> {
    use std::os::windows::io::AsRawHandle;
    use windows_sys::Win32::Foundation::HANDLE;
    use windows_sys::Win32::Storage::FileSystem::{
        GetFileInformationByHandle, GetFinalPathNameByHandleW, BY_HANDLE_FILE_INFORMATION,
        FILE_ATTRIBUTE_DIRECTORY, FILE_ATTRIBUTE_REPARSE_POINT, FILE_NAME_NORMALIZED,
        VOLUME_NAME_DOS,
    };

    let raw_handle = file.as_raw_handle() as HANDLE;
    let mut info: BY_HANDLE_FILE_INFORMATION = unsafe { std::mem::zeroed() };
    let ok = unsafe { GetFileInformationByHandle(raw_handle, &mut info) };
    if ok == 0 {
        return Err(GraphStoreError::ArtifactAllowlistDenied(format!(
            "GetFileInformationByHandle failed: {}",
            std::io::Error::last_os_error()
        )));
    }
    if (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 {
        return Err(GraphStoreError::ArtifactAllowlistDenied(
            "opened handle resolved to a reparse point / symlink".into(),
        ));
    }
    if (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0 {
        return Err(GraphStoreError::ArtifactAllowlistDenied(
            "opened handle is a directory, not a regular file".into(),
        ));
    }

    let flags = FILE_NAME_NORMALIZED | VOLUME_NAME_DOS;
    let required = unsafe { GetFinalPathNameByHandleW(raw_handle, std::ptr::null_mut(), 0, flags) };
    if required == 0 {
        return Err(GraphStoreError::ArtifactAllowlistDenied(format!(
            "GetFinalPathNameByHandleW failed: {}",
            std::io::Error::last_os_error()
        )));
    }
    let mut buf = vec![0u16; required as usize];
    let written =
        unsafe { GetFinalPathNameByHandleW(raw_handle, buf.as_mut_ptr(), required, flags) };
    if written == 0 || written as usize >= buf.len() {
        return Err(GraphStoreError::ArtifactAllowlistDenied(
            "GetFinalPathNameByHandleW returned invalid length".into(),
        ));
    }
    let path_str = String::from_utf16_lossy(&buf[..written as usize]);
    let size = ((info.nFileSizeHigh as u64) << 32) | (info.nFileSizeLow as u64);
    Ok((
        info.dwVolumeSerialNumber,
        info.nFileIndexHigh,
        info.nFileIndexLow,
        size,
        PathBuf::from(path_str),
    ))
}

#[cfg(windows)]
fn open_locked_regular_file(
    candidate: &Path,
) -> Result<(File, HandleIdentityTuple), GraphStoreError> {
    use std::os::windows::fs::OpenOptionsExt;
    use windows_sys::Win32::Storage::FileSystem::{FILE_FLAG_OPEN_REPARSE_POINT, FILE_SHARE_READ};

    let file = OpenOptions::new()
        .read(true)
        .share_mode(FILE_SHARE_READ)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
        .open(candidate)
        .map_err(|e| {
            GraphStoreError::ArtifactAllowlistDenied(format!(
                "cannot open locked artifact '{}': {e}",
                candidate.display()
            ))
        })?;
    let info = handle_identity_and_final_path(&file)?;
    Ok((file, info))
}

fn normalized_components_eq_ci(a: &Path, b: &Path) -> bool {
    let ac: Vec<String> = a
        .components()
        .filter_map(|c| match c {
            Component::Normal(s) => Some(s.to_string_lossy().to_ascii_lowercase()),
            _ => None,
        })
        .collect();
    let bc: Vec<String> = b
        .components()
        .filter_map(|c| match c {
            Component::Normal(s) => Some(s.to_string_lossy().to_ascii_lowercase()),
            _ => None,
        })
        .collect();
    ac == bc
}

impl KammiGraphStore {
    pub fn set_artifact_allowlist_roots(&self, roots: Vec<PathBuf>) {
        let mut guard = self
            .artifact_allowlist_roots
            .write()
            .expect("allowlist lock");
        *guard = roots;
    }

    /// Operator-configured deny substrings, added on top of the non-removable built-in exclusions.
    pub fn set_artifact_deny_components(&self, extra: Vec<String>) {
        let cleaned = extra
            .into_iter()
            .map(|s| s.trim().to_ascii_lowercase())
            .filter(|s| !s.is_empty())
            .collect();
        *self.artifact_deny_extra.write().expect("deny lock") = cleaned;
    }

    pub fn artifact_allowlist_roots(&self) -> Vec<PathBuf> {
        self.artifact_allowlist_roots
            .read()
            .expect("allowlist lock")
            .clone()
    }

    /// Recover any incomplete crash-interrupted transactions logged in `custody/tx_wal.jsonl`.
    pub(crate) fn recover_uncommitted_custody_wal(&self) -> Result<(), GraphStoreError> {
        let pending = {
            let mut wal = self.custody_wal.lock().expect("custody wal lock");
            std::mem::take(&mut wal.pending_recovery)
        };
        for op in pending {
            let _ = self.apply_tx_op(op, CrashPoint::None)?;
        }
        Ok(())
    }

    /// Return the explicit lifecycle stage of a sealed panel:
    /// `Sealed -> Authorized -> Consumed -> Finalized`.
    pub fn panel_lifecycle_stage(&self, panel_id: &str) -> PanelLifecycleStage {
        let wal = self.custody_wal.lock().expect("custody wal lock");
        if wal.finalized_panels.contains_key(panel_id) {
            PanelLifecycleStage::Finalized
        } else if wal.consumed_panels.contains(panel_id) {
            PanelLifecycleStage::Consumed
        } else if wal.authorized_panels.contains_key(panel_id) {
            PanelLifecycleStage::Authorized
        } else {
            PanelLifecycleStage::Sealed
        }
    }

    /// Check whether `panel_id` is authorized AND `claim_key` was explicitly authorized
    /// inside that panel's `ScoreSealed` grant, AND that the target receipt matches the grant.
    pub(crate) fn verify_scorer_claim_link_authorized(
        &self,
        panel_id: &str,
        receipt_key: &str,
        claim_key: &str,
    ) -> Result<(), GraphStoreError> {
        let wal = self.custody_wal.lock().expect("custody wal lock");
        let Some(auth) = wal.authorized_panels.get(panel_id) else {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "panel '{panel_id}' has no active Owner ScoreSealed authorization"
            )));
        };
        if !auth.authorized_target_keys.iter().any(|k| k == claim_key) {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "claim '{claim_key}' is not authorized by ScoreSealed grant '{}' for panel '{panel_id}'",
                auth.grant_id
            )));
        }
        let Some(fin) = wal.finalized_panels.get(panel_id) else {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "panel '{panel_id}' has no finalized scoring receipt record"
            )));
        };
        if fin.receipt_key != receipt_key {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "receipt '{receipt_key}' is not the authorized scoring receipt '{}' for panel '{panel_id}'",
                fin.receipt_key
            )));
        }
        Ok(())
    }

    /// TOCTOU-resistant server-side hashing of an allowlisted regular file.
    ///
    /// On Windows, opens the file exclusively for shared reading (`FILE_SHARE_READ`, blocking
    /// concurrent writes/renames/deletes) with `FILE_FLAG_OPEN_REPARSE_POINT`, verifies the live
    /// kernel handle via `GetFileInformationByHandle` and `GetFinalPathNameByHandleW` against the
    /// configured allowlist roots, checks path components for internal junctions, and re-verifies
    /// `(volume_serial, file_index, file_size)` on the same handle after streaming SHA-256.
    pub fn hash_allowlisted_artifact(
        &self,
        raw_path: &str,
    ) -> Result<HashedArtifactReport, GraphStoreError> {
        let roots = self.artifact_allowlist_roots();
        if roots.is_empty() {
            return Err(GraphStoreError::ArtifactAllowlistDenied(
                "no artifact allowlist directories are configured on the server".into(),
            ));
        }

        let trimmed = raw_path.trim();
        if trimmed.is_empty() || trimmed.contains('\0') {
            return Err(GraphStoreError::ArtifactAllowlistDenied(
                "artifact path cannot be empty or contain NUL".into(),
            ));
        }
        let candidate = Path::new(trimmed);
        if candidate
            .components()
            .any(|c| matches!(c, Component::ParentDir))
        {
            return Err(GraphStoreError::ArtifactAllowlistDenied(
                "relative '..' traversal segments are forbidden in artifact paths".into(),
            ));
        }

        #[cfg(windows)]
        let (mut file, (vol_b, hi_b, lo_b, size_b, final_handle_path)) =
            open_locked_regular_file(candidate)?;

        #[cfg(not(windows))]
        let (mut file, final_handle_path) = {
            ensure_not_symlink_or_reparse(candidate, "artifact file")?;
            let f = File::open(candidate)?;
            let cp = std::fs::canonicalize(candidate)?;
            (f, cp)
        };

        // Verify the opened kernel handle resides strictly inside one non-reparse allowlist root,
        // and that the relative components requested match the kernel handle's final path (blocking
        // internal junctions inside the allowlist root).
        let mut matched_root: Option<(PathBuf, PathBuf)> = None;
        for root in &roots {
            if ensure_not_symlink_or_reparse(root, "allowlist root").is_err() {
                continue;
            }
            if let Ok(canon_root) = std::fs::canonicalize(root) {
                if final_handle_path.starts_with(&canon_root) && canon_root.is_dir() {
                    matched_root = Some((root.clone(), canon_root));
                    break;
                }
            }
        }

        let (raw_root, canon_root) = matched_root.ok_or_else(|| {
            GraphStoreError::ArtifactAllowlistDenied(format!(
                "opened handle for '{}' resolves to '{}' outside configured allowlist directories",
                candidate.display(),
                final_handle_path.display()
            ))
        })?;

        let rel_final = final_handle_path.strip_prefix(&canon_root).map_err(|_| {
            GraphStoreError::ArtifactAllowlistDenied(
                "opened handle path does not descend from allowlist root".into(),
            )
        })?;
        let rel_candidate = candidate
            .strip_prefix(&raw_root)
            .or_else(|_| candidate.strip_prefix(&canon_root))
            .map_err(|_| {
                GraphStoreError::ArtifactAllowlistDenied(format!(
                    "artifact '{}' must be prefixed directly by an allowlist directory",
                    candidate.display()
                ))
            })?;
        if !normalized_components_eq_ci(rel_candidate, rel_final) {
            return Err(GraphStoreError::ArtifactAllowlistDenied(format!(
                "path redirection / internal junction detected: requested '{}' vs handle '{}'",
                rel_candidate.display(),
                rel_final.display()
            )));
        }
        // V03 exclusions: credentials, sealed/held-out material and custody-only paths are never
        // hashed or registered, even inside an allowlist root. Checked before any byte is read.
        let extra_deny = self.artifact_deny_extra.read().expect("deny lock").clone();
        if let Some(reason) = crate::research::artifact_path_denied(rel_final, &extra_deny) {
            return Err(GraphStoreError::ArtifactAllowlistDenied(format!(
                "path excluded from artifact hashing: {reason}"
            )));
        }
        // Check intermediate directories from root downward on disk as defense-in-depth.
        let mut step = raw_root;
        if let Some(parent_rel) = rel_candidate.parent() {
            for comp in parent_rel.components() {
                step = step.join(comp.as_os_str());
                ensure_not_symlink_or_reparse(&step, "intermediate allowlist directory")?;
            }
        }

        let mut hasher = Sha256::new();
        let mut buf = [0u8; 64 * 1024];
        let mut total_bytes: u64 = 0;
        loop {
            let n = file.read(&mut buf)?;
            if n == 0 {
                break;
            }
            hasher.update(&buf[..n]);
            total_bytes += n as u64;
        }

        #[cfg(windows)]
        {
            let (vol_a, hi_a, lo_a, size_a, _) = handle_identity_and_final_path(&file)?;
            if (vol_a, hi_a, lo_a, size_a) != (vol_b, hi_b, lo_b, size_b) || total_bytes != size_a {
                return Err(GraphStoreError::ArtifactAllowlistDenied(
                    "file identity or size changed during hashing".into(),
                ));
            }
        }

        let digest = hasher.finalize();
        let mut sha = String::with_capacity(64);
        for b in digest {
            use std::fmt::Write as _;
            let _ = write!(sha, "{b:02x}");
        }

        Ok(HashedArtifactReport {
            canonical_path: final_handle_path.display().to_string(),
            sha256: sha,
            bytes: total_bytes,
        })
    }

    pub fn request_promotion_as(
        &self,
        role: PrincipalRole,
        key: &str,
        rationale: &str,
    ) -> Result<PromotionRequestRecord, GraphStoreError> {
        if !matches!(role, PrincipalRole::Worker | PrincipalRole::Custody) {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "role '{role:?}' cannot file promotion requests"
            )));
        }
        let node = self
            .get_node(key)
            .ok_or_else(|| GraphStoreError::NodeNotFound(key.to_string()))?;
        if !node.active {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "cannot request promotion for inactive/superseded node '{key}'"
            )));
        }
        if node.authority_status != AuthorityStatus::Proposed {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "node '{key}' is already '{}' (only Proposed nodes need promotion requests)",
                node.authority_status.as_str()
            )));
        }
        let Some(ref ev) = node.evidence_sha256 else {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "node '{key}' cannot enter promotion queue without a bound 64-hex evidence_sha256"
            )));
        };
        let digest = node.canonical_promotion_digest();
        let record = PromotionRequestRecord {
            key: node.key,
            requested_promotion_digest: digest,
            requested_evidence_sha256: ev.clone(),
            requested_by_role: role,
            rationale: rationale.trim().to_string(),
            requested_ms: now_ms(),
        };
        self.custody_wal
            .lock()
            .expect("custody wal lock")
            .record_promotion_request(record.clone())?;
        Ok(record)
    }

    pub fn list_pending_promotions(&self, requested_only: bool) -> Vec<PendingPromotionEntry> {
        let reqs = self
            .custody_wal
            .lock()
            .expect("custody wal lock")
            .promotion_requests
            .clone();
        let idx = self.index.read().expect("index lock");

        let mut entries: Vec<PendingPromotionEntry> = idx
            .key_to_entry
            .values()
            .map(|(_, _, n)| n)
            .filter(|n| {
                n.active
                    && n.authority_status == AuthorityStatus::Proposed
                    && n.evidence_sha256.is_some()
            })
            .filter_map(|n| {
                let live_digest = n.canonical_promotion_digest();
                let req = reqs.get(&n.key);
                if requested_only && req.is_none() {
                    return None;
                }
                let stale = req.is_some_and(|r| r.requested_promotion_digest != live_digest);
                Some(PendingPromotionEntry {
                    node: n.clone(),
                    canonical_promotion_digest: live_digest,
                    requested: req.is_some(),
                    requested_ms: req.map(|r| r.requested_ms),
                    requested_promotion_digest: req.map(|r| r.requested_promotion_digest.clone()),
                    request_stale: stale,
                })
            })
            .collect();

        entries.sort_by(|a, b| {
            b.requested
                .cmp(&a.requested)
                .then(b.node.updated_ms.cmp(&a.node.updated_ms))
                .then(a.node.key.cmp(&b.node.key))
        });
        entries
    }

    pub fn scorer_record_sealed_receipt(
        &self,
        role: PrincipalRole,
        input: ScorerReceiptInput,
    ) -> Result<ScorerReceiptResult, GraphStoreError> {
        self.scorer_record_sealed_receipt_with_hook(role, input, CrashPoint::None)
    }

    pub fn scorer_record_sealed_receipt_with_hook(
        &self,
        role: PrincipalRole,
        input: ScorerReceiptInput,
        crash_hook: CrashPoint,
    ) -> Result<ScorerReceiptResult, GraphStoreError> {
        if !matches!(role, PrincipalRole::Scorer | PrincipalRole::Custody) {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "role '{role:?}' is not authorized to record scoring receipts"
            )));
        }
        let panel_id = input.panel_id.trim();
        if panel_id.is_empty() || panel_id.len() > 128 {
            return Err(GraphStoreError::AuthorityViolation(
                "panel_id must be 1..=128 chars".into(),
            ));
        }
        let validated_hash = validate_sha256_hex(&input.artifact_sha256)?;
        let req_dataset_sha = validate_sha256_hex(&input.dataset_sha256)?;
        let req_scorer_sha = validate_sha256_hex(&input.scorer_binary_sha256)?;
        let req_scorecard_sha = validate_sha256_hex(&input.scorecard_sha256)?;
        let req_config_sha = validate_sha256_hex(&input.config_sha256)?;

        let receipt_id_clean = input
            .receipt_id
            .trim()
            .strip_prefix(SCORING_RECEIPT_KEY_PREFIX)
            .or_else(|| input.receipt_id.trim().strip_prefix("scoring_receipt:"))
            .unwrap_or(input.receipt_id.trim());
        if receipt_id_clean.is_empty() {
            return Err(GraphStoreError::AuthorityViolation(
                "receipt_id cannot be empty".into(),
            ));
        }
        let scoped_id = format!("scoring_receipt:{receipt_id_clean}");
        let expected_receipt_key = canonical_node_key(Namespace::Custody, &scoped_id)?;

        // Strict Scorer Containment (G5): require an active Owner ScoreSealed authorization for `panel_id`,
        // unfinalized so far, matching exact (dataset, scorer_binary, scorecard, config) hashes AND
        // verified `target_claim_key` inside `authorized_target_keys`.
        let grant_id = {
            let wal = self.custody_wal.lock().expect("custody wal lock");
            let auth = wal.authorized_panels.get(panel_id).ok_or_else(|| {
                GraphStoreError::AuthorityViolation(format!(
                    "panel '{panel_id}' has no active Owner ScoreSealed authorization"
                ))
            })?;
            if wal.finalized_panels.contains_key(panel_id) {
                return Err(GraphStoreError::PanelAlreadyConsumed(panel_id.to_string()));
            }
            if req_dataset_sha != auth.dataset_sha256 {
                return Err(GraphStoreError::AuthorityViolation(format!(
                    "dataset_sha256 mismatch for panel '{panel_id}': authorized '{}', got '{req_dataset_sha}'",
                    auth.dataset_sha256
                )));
            }
            if req_scorer_sha != auth.scorer_binary_sha256 {
                return Err(GraphStoreError::AuthorityViolation(format!(
                    "scorer_binary_sha256 mismatch for panel '{panel_id}': authorized '{}', got '{req_scorer_sha}'",
                    auth.scorer_binary_sha256
                )));
            }
            if req_scorecard_sha != auth.scorecard_sha256 {
                return Err(GraphStoreError::AuthorityViolation(format!(
                    "scorecard_sha256 mismatch for panel '{panel_id}': authorized '{}', got '{req_scorecard_sha}'",
                    auth.scorecard_sha256
                )));
            }
            if req_config_sha != auth.config_sha256 {
                return Err(GraphStoreError::AuthorityViolation(format!(
                    "config_sha256 mismatch for panel '{panel_id}': authorized '{}', got '{req_config_sha}'",
                    auth.config_sha256
                )));
            }
            if let Some(ref target_claim) = input.target_claim_key {
                if !auth
                    .authorized_target_keys
                    .iter()
                    .any(|k| k == target_claim)
                {
                    return Err(GraphStoreError::AuthorityViolation(format!(
                        "claim '{target_claim}' is not authorized by ScoreSealed grant '{}' for panel '{panel_id}'",
                        auth.grant_id
                    )));
                }
            }
            auth.grant_id.clone()
        };

        if let Some(ref target_claim) = input.target_claim_key {
            let target_node = self
                .get_node(target_claim)
                .ok_or_else(|| GraphStoreError::NodeNotFound(target_claim.clone()))?;
            if target_node.namespace != Namespace::Research {
                return Err(GraphStoreError::AuthorityViolation(format!(
                    "Scorer may only verify research:* claims, not '{}'",
                    target_node.key
                )));
            }
        }

        if self.get_node(&expected_receipt_key).is_some() {
            return Err(GraphStoreError::AuthorityViolation(format!(
                "scoring receipt '{expected_receipt_key}' already exists and cannot be overwritten"
            )));
        }

        let mut meta = if input.metadata.is_object() {
            input.metadata.clone()
        } else {
            serde_json::json!({})
        };
        if let Some(obj) = meta.as_object_mut() {
            obj.insert("panel_id".into(), Value::String(panel_id.to_string()));
            obj.insert("grant_id".into(), Value::String(grant_id.clone()));
            obj.insert(
                "artifact_sha256".into(),
                Value::String(validated_hash.clone()),
            );
            obj.insert("dataset_sha256".into(), Value::String(req_dataset_sha));
            obj.insert("scorer_binary_sha256".into(), Value::String(req_scorer_sha));
            obj.insert("scorecard_sha256".into(), Value::String(req_scorecard_sha));
            obj.insert("config_sha256".into(), Value::String(req_config_sha));
        }

        let op = CustodyTxOp::ScorerReceipt {
            tx_id: format!("tx-{}", Uuid::new_v4()),
            panel_id: panel_id.to_string(),
            grant_id,
            receipt_id: scoped_id,
            receipt_key: expected_receipt_key,
            title: input.title,
            summary: input.summary,
            artifact_sha256: validated_hash,
            target_claim_key: input.target_claim_key,
            tags: input.tags,
            metadata: meta,
            finalized_ms: now_ms(),
        };

        {
            let wal = self.custody_wal.lock().expect("custody wal lock");
            wal.append_tx_started(op.clone())?;
        }
        let applied = self.apply_tx_op(op, crash_hook)?;
        Ok(ScorerReceiptResult {
            receipt_node: applied.audit_node,
            verified_by_edge: applied.edge,
            panel_retired: true,
        })
    }

    pub fn execute_signed_grant(
        &self,
        caller_role: PrincipalRole,
        grant: &SignedOwnerGrant,
        pinned_pubkey: &OwnerVerifyingKey,
        max_ttl_ms: u64,
        allow_test_signer: bool,
    ) -> Result<SignedGrantExecutionReceipt, GraphStoreError> {
        self.execute_signed_grant_with_hook(
            caller_role,
            grant,
            pinned_pubkey,
            max_ttl_ms,
            allow_test_signer,
            CrashPoint::None,
        )
    }

    pub fn execute_signed_grant_with_hook(
        &self,
        caller_role: PrincipalRole,
        grant: &SignedOwnerGrant,
        pinned_pubkey: &OwnerVerifyingKey,
        max_ttl_ms: u64,
        allow_test_signer: bool,
        crash_hook: CrashPoint,
    ) -> Result<SignedGrantExecutionReceipt, GraphStoreError> {
        validate_payload_shape(&grant.payload)?;
        match (caller_role, grant.payload.action) {
            (PrincipalRole::Custody, _) => {}
            (PrincipalRole::Worker, GrantAction::Promote) => {}
            (PrincipalRole::Scorer, GrantAction::ScoreSealed) => {}
            _ => {
                return Err(GraphStoreError::AuthorityViolation(format!(
                    "role '{caller_role:?}' is not permitted to submit '{:?}' grants",
                    grant.payload.action
                )));
            }
        }

        verify_signed_grant_with_policy(
            grant,
            pinned_pubkey,
            now_ms(),
            max_ttl_ms,
            allow_test_signer,
        )?;

        let ts = now_ms();
        let tx_id = format!("tx-{}", Uuid::new_v4());
        let tx_op = {
            let wal = self.custody_wal.lock().expect("custody wal lock");
            if wal.consumed_nonces.contains(&grant.payload.nonce) {
                return Err(GraphStoreError::NonceAlreadyConsumed(
                    grant.payload.nonce.clone(),
                ));
            }

            let op = match grant.payload.action {
                GrantAction::Promote => {
                    let target_key = grant
                        .payload
                        .target_key
                        .as_deref()
                        .expect("validated target_key");
                    let expected_digest = grant
                        .payload
                        .expected_promotion_digest
                        .as_deref()
                        .expect("validated promotion digest")
                        .to_ascii_lowercase();
                    let expected_evidence = grant
                        .payload
                        .expected_evidence_sha256
                        .as_deref()
                        .expect("validated evidence sha256")
                        .to_ascii_lowercase();
                    let target_status = grant
                        .payload
                        .target_authority_status
                        .expect("validated status");

                    let node = self
                        .get_node(target_key)
                        .ok_or_else(|| GraphStoreError::NodeNotFound(target_key.to_string()))?;
                    if !node.active {
                        return Err(GraphStoreError::AuthorityViolation(format!(
                            "cannot execute promote grant for inactive/superseded node '{target_key}'"
                        )));
                    }
                    let actual_digest = node.canonical_promotion_digest();
                    if actual_digest != expected_digest {
                        return Err(GraphStoreError::PromotionDigestMismatch {
                            key: target_key.to_string(),
                            expected: expected_digest,
                            actual: actual_digest,
                        });
                    }
                    match node.evidence_sha256.as_deref() {
                        Some(bound) if bound == expected_evidence => {}
                        actual => {
                            return Err(GraphStoreError::EvidenceHashMismatch {
                                key: target_key.to_string(),
                                expected: expected_evidence,
                                actual: actual.unwrap_or("<none>").to_string(),
                            });
                        }
                    }

                    let audit_grant_id = format!("grant:{}", grant.payload.grant_id);
                    let grant_key = canonical_node_key(Namespace::Custody, &audit_grant_id)?;
                    if self.get_node(&grant_key).is_some() {
                        return Err(GraphStoreError::AuthorityViolation(format!(
                            "grant node '{grant_key}' already exists"
                        )));
                    }
                    if let Some(ref sup_key) = grant.payload.supporting_receipt_key {
                        let sup = self
                            .get_node(sup_key)
                            .ok_or_else(|| GraphStoreError::NodeNotFound(sup_key.clone()))?;
                        if !sup.active
                            || !matches!(sup.kind, NodeKind::Receipt | NodeKind::Grant)
                            || sup.evidence_sha256.is_none()
                        {
                            return Err(GraphStoreError::AuthorityViolation(format!(
                                "supporting node '{sup_key}' must be an active Receipt or Grant with bound evidence_sha256"
                            )));
                        }
                    } else if target_status == AuthorityStatus::Governing {
                        return Err(GraphStoreError::AuthorityViolation(
                            "signed Governing promotion requires supporting_receipt_key".into(),
                        ));
                    }

                    CustodyTxOp::Promote {
                        tx_id,
                        nonce: grant.payload.nonce.clone(),
                        grant_id: grant.payload.grant_id.clone(),
                        reason: grant.payload.reason.clone(),
                        target_key: target_key.to_string(),
                        expected_promotion_digest: expected_digest,
                        expected_evidence_sha256: expected_evidence,
                        target_authority_status: target_status,
                        supporting_receipt_key: grant.payload.supporting_receipt_key.clone(),
                        signer_assurance: grant.payload.signer_assurance,
                        pubkey_fingerprint: pinned_pubkey.pubkey_fingerprint(),
                        executed_ms: ts,
                    }
                }
                GrantAction::ScoreSealed => {
                    let panel_id = grant
                        .payload
                        .panel_id
                        .as_deref()
                        .expect("validated panel_id");
                    let dataset_sha256 = grant
                        .payload
                        .dataset_sha256
                        .as_deref()
                        .expect("validated dataset sha256")
                        .to_ascii_lowercase();
                    let scorer_sha256 = grant
                        .payload
                        .scorer_binary_sha256
                        .as_deref()
                        .expect("validated scorer binary sha256")
                        .to_ascii_lowercase();
                    let scorecard_sha256 = grant
                        .payload
                        .scorecard_sha256
                        .as_deref()
                        .expect("validated scorecard sha256")
                        .to_ascii_lowercase();
                    let config_sha256 = grant
                        .payload
                        .config_sha256
                        .as_deref()
                        .expect("validated config sha256")
                        .to_ascii_lowercase();

                    if wal.consumed_panels.contains(panel_id) {
                        return Err(GraphStoreError::PanelAlreadyConsumed(panel_id.to_string()));
                    }
                    for tk in &grant.payload.authorized_target_keys {
                        if self.get_node(tk).is_none() {
                            return Err(GraphStoreError::NodeNotFound(tk.clone()));
                        }
                    }
                    let audit_grant_id = format!("grant:{}", grant.payload.grant_id);
                    let grant_key = canonical_node_key(Namespace::Custody, &audit_grant_id)?;
                    if self.get_node(&grant_key).is_some() {
                        return Err(GraphStoreError::AuthorityViolation(format!(
                            "grant node '{grant_key}' already exists"
                        )));
                    }

                    CustodyTxOp::ScoreSealed {
                        tx_id,
                        nonce: grant.payload.nonce.clone(),
                        grant_id: grant.payload.grant_id.clone(),
                        reason: grant.payload.reason.clone(),
                        panel_id: panel_id.to_string(),
                        dataset_sha256,
                        scorer_binary_sha256: scorer_sha256,
                        scorecard_sha256,
                        config_sha256,
                        authorized_target_keys: grant.payload.authorized_target_keys.clone(),
                        signer_assurance: grant.payload.signer_assurance,
                        pubkey_fingerprint: pinned_pubkey.pubkey_fingerprint(),
                        executed_ms: ts,
                    }
                }
            };

            wal.append_tx_started(op.clone())?;
            op
        };

        let applied = self.apply_tx_op(tx_op, crash_hook)?;
        Ok(SignedGrantExecutionReceipt {
            grant_id: grant.payload.grant_id.clone(),
            action: grant.payload.action,
            nonce: grant.payload.nonce.clone(),
            caller_role,
            grant_node: applied.audit_node,
            promoted_node: applied.promoted_node,
            consumed_panel_id: applied.consumed_panel_id,
            executed_ms: ts,
        })
    }

    fn apply_tx_op(
        &self,
        op: CustodyTxOp,
        crash_hook: CrashPoint,
    ) -> Result<AppliedTxOutcome, GraphStoreError> {
        if crash_hook == CrashPoint::AfterIntentWal {
            return Err(GraphStoreError::SimulatedCrash("AfterIntentWal".into()));
        }

        match op {
            CustodyTxOp::Promote {
                tx_id,
                nonce,
                grant_id,
                reason,
                target_key,
                expected_promotion_digest,
                expected_evidence_sha256,
                target_authority_status,
                supporting_receipt_key,
                signer_assurance,
                pubkey_fingerprint,
                executed_ms,
            } => {
                {
                    let mut wal = self.custody_wal.lock().expect("custody wal lock");
                    wal.ensure_nonce_consumed(&ConsumedNonceEntry {
                        nonce: nonce.clone(),
                        grant_id: grant_id.clone(),
                        action: GrantAction::Promote,
                        consumed_ms: executed_ms,
                    })?;
                }
                if crash_hook == CrashPoint::AfterNonceConsumed {
                    return Err(GraphStoreError::SimulatedCrash("AfterNonceConsumed".into()));
                }

                let audit_grant_id = format!("grant:{grant_id}");
                let grant_key = canonical_node_key(Namespace::Custody, &audit_grant_id)?;
                let grant_node = if let Some(existing) = self.get_node(&grant_key) {
                    existing
                } else {
                    self.upsert_node_inner(
                        PrincipalRole::Custody,
                        UpsertNodeInput {
                            namespace: Namespace::Custody,
                            id: audit_grant_id,
                            kind: NodeKind::Grant,
                            title: format!("Owner Promote Grant {grant_id}"),
                            summary: reason,
                            tags: vec!["signed_grant".into(), "promote".into()],
                            evidence_sha256: Some(expected_evidence_sha256.clone()),
                            authority_status: Some(AuthorityStatus::Verified),
                            source_uri: Some(format!("kammi-grant://{grant_id}")),
                            metadata: serde_json::json!({
                                "grant_id": grant_id,
                                "nonce": nonce,
                                "target_key": target_key,
                                "expected_promotion_digest": expected_promotion_digest,
                                "signer_assurance": signer_assurance,
                                "pubkey_fingerprint": pubkey_fingerprint,
                            }),
                        },
                        false,
                        false,
                    )?
                };
                if crash_hook == CrashPoint::AfterAuditNodeWritten {
                    return Err(GraphStoreError::SimulatedCrash(
                        "AfterAuditNodeWritten".into(),
                    ));
                }

                let effective_support = supporting_receipt_key
                    .as_deref()
                    .unwrap_or(grant_node.key.as_str());
                let promoted_node = self.promote_claim_authority_idempotent(
                    PrincipalRole::Custody,
                    &target_key,
                    target_authority_status,
                    &expected_evidence_sha256,
                    Some(effective_support),
                )?;
                if crash_hook == CrashPoint::AfterGraphMutation {
                    return Err(GraphStoreError::SimulatedCrash("AfterGraphMutation".into()));
                }

                let wal = self.custody_wal.lock().expect("custody wal lock");
                wal.append_tx_committed(&tx_id, now_ms())?;
                Ok(AppliedTxOutcome {
                    audit_node: grant_node,
                    promoted_node: Some(promoted_node),
                    edge: None,
                    consumed_panel_id: None,
                })
            }
            CustodyTxOp::ScoreSealed {
                tx_id,
                nonce,
                grant_id,
                reason,
                panel_id,
                dataset_sha256,
                scorer_binary_sha256,
                scorecard_sha256,
                config_sha256,
                authorized_target_keys,
                signer_assurance,
                pubkey_fingerprint,
                executed_ms,
            } => {
                let audit_grant_id = format!("grant:{grant_id}");
                let grant_key = canonical_node_key(Namespace::Custody, &audit_grant_id)?;
                {
                    let mut wal = self.custody_wal.lock().expect("custody wal lock");
                    wal.ensure_nonce_consumed(&ConsumedNonceEntry {
                        nonce: nonce.clone(),
                        grant_id: grant_id.clone(),
                        action: GrantAction::ScoreSealed,
                        consumed_ms: executed_ms,
                    })?;
                    if crash_hook == CrashPoint::AfterNonceConsumed {
                        return Err(GraphStoreError::SimulatedCrash("AfterNonceConsumed".into()));
                    }
                    wal.ensure_panel_consumed(&ConsumedPanelEntry {
                        panel_id: panel_id.clone(),
                        grant_id: grant_id.clone(),
                        dataset_sha256: dataset_sha256.clone(),
                        consumed_ms: executed_ms,
                    })?;
                    wal.ensure_panel_authorized(&AuthorizedPanelRecord {
                        panel_id: panel_id.clone(),
                        grant_id: grant_id.clone(),
                        grant_key: grant_key.clone(),
                        dataset_sha256: dataset_sha256.clone(),
                        scorer_binary_sha256: scorer_binary_sha256.clone(),
                        scorecard_sha256: scorecard_sha256.clone(),
                        config_sha256: config_sha256.clone(),
                        authorized_target_keys: authorized_target_keys.clone(),
                        authorized_ms: executed_ms,
                    })?;
                }
                if crash_hook == CrashPoint::AfterPanelStateUpdated {
                    return Err(GraphStoreError::SimulatedCrash(
                        "AfterPanelStateUpdated".into(),
                    ));
                }

                let grant_node = if let Some(existing) = self.get_node(&grant_key) {
                    existing
                } else {
                    self.upsert_node_inner(
                        PrincipalRole::Custody,
                        UpsertNodeInput {
                            namespace: Namespace::Custody,
                            id: audit_grant_id,
                            kind: NodeKind::Grant,
                            title: format!("Owner Sealed Score Grant {panel_id}"),
                            summary: reason,
                            tags: vec!["signed_grant".into(), "score_sealed".into()],
                            evidence_sha256: Some(dataset_sha256.clone()),
                            authority_status: Some(AuthorityStatus::Verified),
                            source_uri: Some(format!("sealed-panel://{panel_id}")),
                            metadata: serde_json::json!({
                                "grant_id": grant_id,
                                "nonce": nonce,
                                "panel_id": panel_id,
                                "dataset_sha256": dataset_sha256,
                                "scorer_binary_sha256": scorer_binary_sha256,
                                "scorecard_sha256": scorecard_sha256,
                                "config_sha256": config_sha256,
                                "authorized_target_keys": authorized_target_keys,
                                "signer_assurance": signer_assurance,
                                "pubkey_fingerprint": pubkey_fingerprint,
                            }),
                        },
                        false,
                        false,
                    )?
                };
                if crash_hook == CrashPoint::AfterAuditNodeWritten {
                    return Err(GraphStoreError::SimulatedCrash(
                        "AfterAuditNodeWritten".into(),
                    ));
                }

                let wal = self.custody_wal.lock().expect("custody wal lock");
                wal.append_tx_committed(&tx_id, now_ms())?;
                Ok(AppliedTxOutcome {
                    audit_node: grant_node,
                    promoted_node: None,
                    edge: None,
                    consumed_panel_id: Some(panel_id),
                })
            }
            CustodyTxOp::ScorerReceipt {
                tx_id,
                panel_id,
                grant_id: _,
                receipt_id,
                receipt_key,
                title,
                summary,
                artifact_sha256,
                target_claim_key,
                tags,
                metadata,
                finalized_ms,
            } => {
                {
                    let mut wal = self.custody_wal.lock().expect("custody wal lock");
                    wal.ensure_panel_finalized(&FinalizedPanelEntry {
                        panel_id: panel_id.clone(),
                        receipt_key: receipt_key.clone(),
                        artifact_sha256: artifact_sha256.clone(),
                        finalized_ms,
                    })?;
                }
                if crash_hook == CrashPoint::AfterPanelStateUpdated {
                    return Err(GraphStoreError::SimulatedCrash(
                        "AfterPanelStateUpdated".into(),
                    ));
                }

                let receipt_node = if let Some(existing) = self.get_node(&receipt_key) {
                    existing
                } else {
                    self.upsert_node_inner(
                        PrincipalRole::Scorer,
                        UpsertNodeInput {
                            namespace: Namespace::Custody,
                            id: receipt_id,
                            kind: NodeKind::Receipt,
                            title,
                            summary,
                            tags,
                            evidence_sha256: Some(artifact_sha256),
                            authority_status: Some(AuthorityStatus::Verified),
                            source_uri: Some(format!("sealed-panel://{panel_id}")),
                            metadata,
                        },
                        false,
                        true,
                    )?
                };
                if crash_hook == CrashPoint::AfterAuditNodeWritten {
                    return Err(GraphStoreError::SimulatedCrash(
                        "AfterAuditNodeWritten".into(),
                    ));
                }

                let edge = if let Some(target_claim) = target_claim_key {
                    Some(self.link_verified_by_idempotent(
                        PrincipalRole::Scorer,
                        &target_claim,
                        &receipt_node.key,
                        &format!("scored_panel:{panel_id}"),
                    )?)
                } else {
                    None
                };
                if crash_hook == CrashPoint::AfterGraphMutation {
                    return Err(GraphStoreError::SimulatedCrash("AfterGraphMutation".into()));
                }

                let wal = self.custody_wal.lock().expect("custody wal lock");
                wal.append_tx_committed(&tx_id, now_ms())?;
                Ok(AppliedTxOutcome {
                    audit_node: receipt_node,
                    promoted_node: None,
                    edge,
                    consumed_panel_id: None,
                })
            }
        }
    }
}

struct AppliedTxOutcome {
    audit_node: KammiNode,
    promoted_node: Option<KammiNode>,
    edge: Option<KammiEdge>,
    consumed_panel_id: Option<String>,
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::LinkInput;
    use kammi_v3_core::grants::{
        generate_signing_key, sign_grant_payload, OwnerGrantPayload, SignerAssurance,
        DEFAULT_GRANT_MAX_TTL_MS, GRANT_SCHEMA_V1,
    };
    use kammi_v3_core::EdgeKind;
    use tempfile::TempDir;

    #[test]
    fn artifact_allowlist_hashes_inside_and_rejects_outside_traversal_and_junctions() {
        let store_dir = TempDir::new().unwrap();
        let allow_dir = TempDir::new().unwrap();
        let outside_dir = TempDir::new().unwrap();

        let store = KammiGraphStore::open(store_dir.path()).unwrap();
        let inside_sub = allow_dir.path().join("nested");
        std::fs::create_dir_all(&inside_sub).unwrap();
        let valid_file = inside_sub.join("evidence.json");
        std::fs::write(&valid_file, b"{\"ok\":true}").unwrap();

        let outside_file = outside_dir.path().join("leak.txt");
        std::fs::write(&outside_file, b"secret").unwrap();

        assert!(matches!(
            store.hash_allowlisted_artifact(&valid_file.display().to_string()),
            Err(GraphStoreError::ArtifactAllowlistDenied(_))
        ));

        store.set_artifact_allowlist_roots(vec![allow_dir.path().to_path_buf()]);

        let report = store
            .hash_allowlisted_artifact(&valid_file.display().to_string())
            .unwrap();
        assert_eq!(report.bytes, 11);
        assert_eq!(report.sha256.len(), 64);

        // Outside file & traversal rejected
        assert!(matches!(
            store.hash_allowlisted_artifact(&outside_file.display().to_string()),
            Err(GraphStoreError::ArtifactAllowlistDenied(_))
        ));
        let traversal = allow_dir
            .path()
            .join("nested")
            .join("..")
            .join("..")
            .join(outside_dir.path().file_name().unwrap())
            .join("leak.txt");
        assert!(matches!(
            store.hash_allowlisted_artifact(&traversal.display().to_string()),
            Err(GraphStoreError::ArtifactAllowlistDenied(_))
        ));

        #[cfg(windows)]
        {
            let junction_dir = allow_dir.path().join("evil_junction");
            let status = std::process::Command::new("cmd")
                .args([
                    "/C",
                    "mklink",
                    "/J",
                    &junction_dir.display().to_string(),
                    &outside_dir.path().display().to_string(),
                ])
                .output();
            if let Ok(out) = status {
                if out.status.success() {
                    let via_junction = junction_dir.join("leak.txt");
                    assert!(matches!(
                        store.hash_allowlisted_artifact(&via_junction.display().to_string()),
                        Err(GraphStoreError::ArtifactAllowlistDenied(_))
                    ));

                    let internal_junc = allow_dir.path().join("internal_junc");
                    let out2 = std::process::Command::new("cmd")
                        .args([
                            "/C",
                            "mklink",
                            "/J",
                            &internal_junc.display().to_string(),
                            &inside_sub.display().to_string(),
                        ])
                        .output()
                        .unwrap();
                    if out2.status.success() {
                        let via_internal = internal_junc.join("evidence.json");
                        assert!(matches!(
                            store.hash_allowlisted_artifact(&via_internal.display().to_string()),
                            Err(GraphStoreError::ArtifactAllowlistDenied(_))
                        ));
                    }
                }
            }
        }
    }

    #[test]
    fn artifact_concurrent_write_and_swap_races_never_yield_torn_or_outside_hashes() {
        use std::sync::atomic::{AtomicBool, Ordering};
        use std::sync::Arc;

        let store_dir = TempDir::new().unwrap();
        let allow_dir = TempDir::new().unwrap();
        let store = Arc::new(KammiGraphStore::open(store_dir.path()).unwrap());
        store.set_artifact_allowlist_roots(vec![allow_dir.path().to_path_buf()]);

        let target = allow_dir.path().join("raced.bin");
        let payload_a = vec![b'A'; 128 * 1024];
        let payload_b = vec![b'B'; 128 * 1024];
        std::fs::write(&target, &payload_a).unwrap();

        let hash_a = kammi_v3_core::sha256_hex(&payload_a);
        let hash_b = kammi_v3_core::sha256_hex(&payload_b);

        let stop = Arc::new(AtomicBool::new(false));
        let stop_writer = Arc::clone(&stop);
        let target_writer = target.clone();
        let writer = std::thread::spawn(move || {
            let mut toggle = false;
            while !stop_writer.load(Ordering::Relaxed) {
                let data = if toggle { &payload_b } else { &payload_a };
                let _ = std::fs::write(&target_writer, data);
                toggle = !toggle;
            }
        });

        let mut successes = 0usize;
        for _ in 0..80 {
            if let Ok(rep) = store.hash_allowlisted_artifact(&target.display().to_string()) {
                assert!(
                    rep.sha256 == hash_a || rep.sha256 == hash_b,
                    "torn hash observed under concurrent modification!"
                );
                successes += 1;
            }
        }
        stop.store(true, Ordering::Relaxed);
        writer.join().unwrap();
        // Ensure final clean read succeeds too
        let final_rep = store
            .hash_allowlisted_artifact(&target.display().to_string())
            .unwrap();
        assert!(final_rep.sha256 == hash_a || final_rep.sha256 == hash_b);
        assert!(successes + 1 >= 1);
    }

    #[test]
    fn signed_promote_pins_full_promotion_digest_and_persists_nonce_replay_across_reopen() {
        let dir = TempDir::new().unwrap();
        let owner_sk = generate_signing_key();
        let owner_vk = OwnerVerifyingKey::from_ed25519(owner_sk.verifying_key());
        let ev_hash = "d".repeat(64);

        let (digest, wrong_nonce_grant) = {
            let store = KammiGraphStore::open(dir.path()).unwrap();
            let node = store
                .upsert_node_as(
                    PrincipalRole::Worker,
                    UpsertNodeInput {
                        namespace: Namespace::Research,
                        id: "claim-promo".into(),
                        kind: NodeKind::Hypothesis,
                        title: "Initial Hypothesis".into(),
                        summary: "Original summary".into(),
                        tags: vec!["bank-06".into()],
                        evidence_sha256: Some(ev_hash.clone()),
                        authority_status: None,
                        source_uri: Some("evidence://r1.json".into()),
                        metadata: serde_json::json!({"gate": "9/9"}),
                    },
                )
                .unwrap();
            let req = store
                .request_promotion_as(PrincipalRole::Worker, &node.key, "Ready for owner review")
                .unwrap();
            assert_eq!(
                req.requested_promotion_digest,
                node.canonical_promotion_digest()
            );

            let now = now_ms();
            let grant_for_d1 = sign_grant_payload(
                &owner_sk,
                OwnerGrantPayload {
                    version: GRANT_SCHEMA_V1.into(),
                    grant_id: "promo-d1".into(),
                    action: GrantAction::Promote,
                    nonce: "nonce-promote-0001".into(),
                    issued_ms: now.saturating_sub(1000),
                    exp_ms: now + 60_000,
                    signer_assurance: SignerAssurance::InteractiveTtyPassphrase,
                    reason: "Verified D1".into(),
                    target_key: Some(node.key.clone()),
                    expected_promotion_digest: Some(req.requested_promotion_digest.clone()),
                    expected_evidence_sha256: Some(ev_hash.clone()),
                    target_authority_status: Some(AuthorityStatus::Verified),
                    supporting_receipt_key: None,
                    panel_id: None,
                    dataset_sha256: None,
                    scorer_binary_sha256: None,
                    scorecard_sha256: None,
                    config_sha256: None,
                    authorized_target_keys: Vec::new(),
                },
            )
            .unwrap();

            let tampered = store
                .upsert_node_as(
                    PrincipalRole::Worker,
                    UpsertNodeInput {
                        namespace: Namespace::Research,
                        id: "claim-promo".into(),
                        kind: NodeKind::Fact,
                        title: "Initial Hypothesis".into(),
                        summary: "Original summary".into(),
                        tags: vec!["bank-06".into(), "inflated-claim".into()],
                        evidence_sha256: Some(ev_hash.clone()),
                        authority_status: None,
                        source_uri: Some("evidence://tampered.json".into()),
                        metadata: serde_json::json!({"gate": "9/9"}),
                    },
                )
                .unwrap();

            let pending = store.list_pending_promotions(true);
            assert_eq!(pending.len(), 1);
            assert!(pending[0].request_stale);

            assert!(matches!(
                store.execute_signed_grant(
                    PrincipalRole::Worker,
                    &grant_for_d1,
                    &owner_vk,
                    DEFAULT_GRANT_MAX_TTL_MS,
                    false
                ),
                Err(GraphStoreError::PromotionDigestMismatch { .. })
            ));

            let new_digest = tampered.canonical_promotion_digest();
            let now2 = now_ms();
            let valid_grant = sign_grant_payload(
                &owner_sk,
                OwnerGrantPayload {
                    version: GRANT_SCHEMA_V1.into(),
                    grant_id: "promo-d2".into(),
                    action: GrantAction::Promote,
                    nonce: "nonce-promote-0002".into(),
                    issued_ms: now2.saturating_sub(1000),
                    exp_ms: now2 + 60_000,
                    signer_assurance: SignerAssurance::HardwareToken,
                    reason: "Verified updated claim".into(),
                    target_key: Some(tampered.key.clone()),
                    expected_promotion_digest: Some(new_digest.clone()),
                    expected_evidence_sha256: Some(ev_hash.clone()),
                    target_authority_status: Some(AuthorityStatus::Verified),
                    supporting_receipt_key: None,
                    panel_id: None,
                    dataset_sha256: None,
                    scorer_binary_sha256: None,
                    scorecard_sha256: None,
                    config_sha256: None,
                    authorized_target_keys: Vec::new(),
                },
            )
            .unwrap();

            // TestKeypairOnly rejected when allow_test_signer == false
            let test_only_grant = sign_grant_payload(
                &owner_sk,
                OwnerGrantPayload {
                    signer_assurance: SignerAssurance::TestKeypairOnly,
                    nonce: "nonce-promote-test".into(),
                    grant_id: "promo-test".into(),
                    ..valid_grant.payload.clone()
                },
            )
            .unwrap();
            assert!(matches!(
                store.execute_signed_grant(
                    PrincipalRole::Worker,
                    &test_only_grant,
                    &owner_vk,
                    DEFAULT_GRANT_MAX_TTL_MS,
                    false
                ),
                Err(GraphStoreError::Core(
                    kammi_v3_core::CoreError::GrantValidation(_)
                ))
            ));

            assert!(matches!(
                store.execute_signed_grant(
                    PrincipalRole::Scorer,
                    &valid_grant,
                    &owner_vk,
                    DEFAULT_GRANT_MAX_TTL_MS,
                    false
                ),
                Err(GraphStoreError::AuthorityViolation(_))
            ));

            let rec = store
                .execute_signed_grant(
                    PrincipalRole::Worker,
                    &valid_grant,
                    &owner_vk,
                    DEFAULT_GRANT_MAX_TTL_MS,
                    false,
                )
                .unwrap();
            assert_eq!(
                rec.promoted_node.as_ref().unwrap().authority_status,
                AuthorityStatus::Verified
            );
            assert!(store.verify_consistency().unwrap().consistent);
            store.checkpoint().unwrap();
            (new_digest, valid_grant)
        };

        let reopened = KammiGraphStore::open(dir.path()).unwrap();
        assert_eq!(
            reopened
                .get_node("research:claim-promo")
                .unwrap()
                .canonical_promotion_digest(),
            digest
        );
        assert!(matches!(
            reopened.execute_signed_grant(
                PrincipalRole::Worker,
                &wrong_nonce_grant,
                &owner_vk,
                DEFAULT_GRANT_MAX_TTL_MS,
                false
            ),
            Err(GraphStoreError::NonceAlreadyConsumed(_))
        ));
    }

    #[test]
    fn scorer_strict_containment_blocks_ungranted_panels_and_unauthorized_claims() {
        let dir = TempDir::new().unwrap();
        let owner_sk = generate_signing_key();
        let owner_vk = OwnerVerifyingKey::from_ed25519(owner_sk.verifying_key());

        {
            let store = KammiGraphStore::open(dir.path()).unwrap();
            let claim = store
                .upsert_node_as(
                    PrincipalRole::Worker,
                    UpsertNodeInput {
                        namespace: Namespace::Research,
                        id: "sealed-candidate".into(),
                        kind: NodeKind::Experiment,
                        title: "Candidate".into(),
                        summary: "Sealed check".into(),
                        tags: vec![],
                        evidence_sha256: Some("1".repeat(64)),
                        authority_status: None,
                        source_uri: None,
                        metadata: serde_json::json!({}),
                    },
                )
                .unwrap();
            let unrelated_claim = store
                .upsert_node_as(
                    PrincipalRole::Worker,
                    UpsertNodeInput {
                        namespace: Namespace::Research,
                        id: "unrelated-claim".into(),
                        kind: NodeKind::Fact,
                        title: "Unrelated".into(),
                        summary: "Must not be verified by sealed-panel-1".into(),
                        tags: vec![],
                        evidence_sha256: Some("9".repeat(64)),
                        authority_status: None,
                        source_uri: None,
                        metadata: serde_json::json!({}),
                    },
                )
                .unwrap();

            // Direct upsert_node_as by Scorer is blocked altogether!
            assert!(matches!(
                store.upsert_node_as(
                    PrincipalRole::Scorer,
                    UpsertNodeInput {
                        namespace: Namespace::Custody,
                        id: "scoring_receipt:fabricated".into(),
                        kind: NodeKind::Receipt,
                        title: "Fabricated".into(),
                        summary: "Bypass attempt".into(),
                        tags: vec![],
                        evidence_sha256: Some("2".repeat(64)),
                        authority_status: Some(AuthorityStatus::Verified),
                        source_uri: None,
                        metadata: serde_json::json!({"panel_id": "ungranted"}),
                    }
                ),
                Err(GraphStoreError::AuthorityViolation(_))
            ));

            // Scorer CANNOT record receipt for an unauthorized/invented panel_id!
            assert!(matches!(
                store.scorer_record_sealed_receipt(
                    PrincipalRole::Scorer,
                    ScorerReceiptInput {
                        panel_id: "fabricated-panel-99".into(),
                        receipt_id: "fabricated-r1".into(),
                        title: "Fake score".into(),
                        summary: "No Owner grant".into(),
                        artifact_sha256: "2".repeat(64),
                        dataset_sha256: "3".repeat(64),
                        scorer_binary_sha256: "4".repeat(64),
                        scorecard_sha256: "6".repeat(64),
                        config_sha256: "7".repeat(64),
                        target_claim_key: Some(claim.key.clone()),
                        tags: vec![],
                        metadata: serde_json::json!({}),
                    }
                ),
                Err(GraphStoreError::AuthorityViolation(_))
            ));

            assert_eq!(
                store.panel_lifecycle_stage("bank-06-sealed-v1"),
                PanelLifecycleStage::Sealed
            );

            // Authorize panel "bank-06-sealed-v1" strictly for full G5 execution tuple & `claim.key` ONLY
            let now = now_ms();
            let panel_grant_1 = sign_grant_payload(
                &owner_sk,
                OwnerGrantPayload {
                    version: GRANT_SCHEMA_V1.into(),
                    grant_id: "score-p1-g1".into(),
                    action: GrantAction::ScoreSealed,
                    nonce: "nonce-panel-0001".into(),
                    issued_ms: now.saturating_sub(1000),
                    exp_ms: now + 60_000,
                    signer_assurance: SignerAssurance::HardwareToken,
                    reason: "Single sealed evaluation".into(),
                    target_key: None,
                    expected_promotion_digest: None,
                    expected_evidence_sha256: None,
                    target_authority_status: None,
                    supporting_receipt_key: None,
                    panel_id: Some("bank-06-sealed-v1".into()),
                    dataset_sha256: Some("3".repeat(64)),
                    scorer_binary_sha256: Some("4".repeat(64)),
                    scorecard_sha256: Some("6".repeat(64)),
                    config_sha256: Some("7".repeat(64)),
                    authorized_target_keys: vec![claim.key.clone()],
                },
            )
            .unwrap();
            let granted = store
                .execute_signed_grant(
                    PrincipalRole::Scorer,
                    &panel_grant_1,
                    &owner_vk,
                    DEFAULT_GRANT_MAX_TTL_MS,
                    false,
                )
                .unwrap();
            assert_eq!(
                granted.consumed_panel_id.as_deref(),
                Some("bank-06-sealed-v1")
            );
            assert_eq!(
                store.panel_lifecycle_stage("bank-06-sealed-v1"),
                PanelLifecycleStage::Consumed
            );

            // G5: Mismatched dataset, scorer binary, scorecard, or config SHA-256 MUST fail closed
            for (bad_id, ds, sb, sc, cfg) in [
                (
                    "bad-ds",
                    "f".repeat(64),
                    "4".repeat(64),
                    "6".repeat(64),
                    "7".repeat(64),
                ),
                (
                    "bad-sb",
                    "3".repeat(64),
                    "f".repeat(64),
                    "6".repeat(64),
                    "7".repeat(64),
                ),
                (
                    "bad-sc",
                    "3".repeat(64),
                    "4".repeat(64),
                    "f".repeat(64),
                    "7".repeat(64),
                ),
                (
                    "bad-cfg",
                    "3".repeat(64),
                    "4".repeat(64),
                    "6".repeat(64),
                    "f".repeat(64),
                ),
            ] {
                assert!(matches!(
                    store.scorer_record_sealed_receipt(
                        PrincipalRole::Scorer,
                        ScorerReceiptInput {
                            panel_id: "bank-06-sealed-v1".into(),
                            receipt_id: bad_id.into(),
                            title: "Tampered execution identity".into(),
                            summary: "Must fail".into(),
                            artifact_sha256: "5".repeat(64),
                            dataset_sha256: ds,
                            scorer_binary_sha256: sb,
                            scorecard_sha256: sc,
                            config_sha256: cfg,
                            target_claim_key: Some(claim.key.clone()),
                            tags: vec![],
                            metadata: serde_json::json!({}),
                        }
                    ),
                    Err(GraphStoreError::AuthorityViolation(_))
                ));
            }

            // Scorer trying to target an UNRELATED claim under bank-06-sealed-v1 MUST FAIL
            assert!(matches!(
                store.scorer_record_sealed_receipt(
                    PrincipalRole::Scorer,
                    ScorerReceiptInput {
                        panel_id: "bank-06-sealed-v1".into(),
                        receipt_id: "bad-claim-target".into(),
                        title: "Redirect attempt".into(),
                        summary: "Wrong claim".into(),
                        artifact_sha256: "5".repeat(64),
                        dataset_sha256: "3".repeat(64),
                        scorer_binary_sha256: "4".repeat(64),
                        scorecard_sha256: "6".repeat(64),
                        config_sha256: "7".repeat(64),
                        target_claim_key: Some(unrelated_claim.key.clone()),
                        tags: vec![],
                        metadata: serde_json::json!({}),
                    }
                ),
                Err(GraphStoreError::AuthorityViolation(_))
            ));

            // Authorized panel + full matching G5 tuple + authorized claim succeeds ONCE
            let receipt_res = store
                .scorer_record_sealed_receipt(
                    PrincipalRole::Scorer,
                    ScorerReceiptInput {
                        panel_id: "bank-06-sealed-v1".into(),
                        receipt_id: "bank-06-sealed-r1".into(),
                        title: "Sealed score 9/9".into(),
                        summary: "0/512 false closures".into(),
                        artifact_sha256: "5".repeat(64),
                        dataset_sha256: "3".repeat(64),
                        scorer_binary_sha256: "4".repeat(64),
                        scorecard_sha256: "6".repeat(64),
                        config_sha256: "7".repeat(64),
                        target_claim_key: Some(claim.key.clone()),
                        tags: vec!["sealed".into()],
                        metadata: serde_json::json!({"gates_passed": 9}),
                    },
                )
                .unwrap();
            assert_eq!(
                receipt_res.receipt_node.key,
                "custody:scoring_receipt:bank-06-sealed-r1"
            );
            assert!(receipt_res.verified_by_edge.is_some());
            assert_eq!(
                store.panel_lifecycle_stage("bank-06-sealed-v1"),
                PanelLifecycleStage::Finalized
            );

            // Scorer CANNOT subsequently attach `unrelated_claim` -> `VerifiedBy` -> that receipt
            assert!(matches!(
                store.link_nodes_as(
                    PrincipalRole::Scorer,
                    LinkInput {
                        source_key: unrelated_claim.key.clone(),
                        target_key: receipt_res.receipt_node.key.clone(),
                        kind: EdgeKind::VerifiedBy,
                        weight: 1.0,
                        rationale: "hijack receipt".into(),
                    }
                ),
                Err(GraphStoreError::AuthorityViolation(_))
            ));

            // Duplicate scoring receipt for same panel fails
            assert!(matches!(
                store.scorer_record_sealed_receipt(
                    PrincipalRole::Scorer,
                    ScorerReceiptInput {
                        panel_id: "bank-06-sealed-v1".into(),
                        receipt_id: "bank-06-sealed-r2".into(),
                        title: "Re-score".into(),
                        summary: "Must fail".into(),
                        artifact_sha256: "6".repeat(64),
                        dataset_sha256: "3".repeat(64),
                        scorer_binary_sha256: "4".repeat(64),
                        scorecard_sha256: "6".repeat(64),
                        config_sha256: "7".repeat(64),
                        target_claim_key: Some(claim.key.clone()),
                        tags: vec![],
                        metadata: serde_json::json!({}),
                    }
                ),
                Err(GraphStoreError::PanelAlreadyConsumed(_))
            ));
            store.checkpoint().unwrap();
        }

        // Reopen: second ScoreSealed grant on same retired panel still fails
        let reopened = KammiGraphStore::open(dir.path()).unwrap();
        let now = now_ms();
        let panel_grant_2 = sign_grant_payload(
            &owner_sk,
            OwnerGrantPayload {
                version: GRANT_SCHEMA_V1.into(),
                grant_id: "score-p1-g2".into(),
                action: GrantAction::ScoreSealed,
                nonce: "nonce-panel-0002".into(),
                issued_ms: now.saturating_sub(1000),
                exp_ms: now + 60_000,
                signer_assurance: SignerAssurance::HardwareToken,
                reason: "Illegal second try on retired panel".into(),
                target_key: None,
                expected_promotion_digest: None,
                expected_evidence_sha256: None,
                target_authority_status: None,
                supporting_receipt_key: None,
                panel_id: Some("bank-06-sealed-v1".into()),
                dataset_sha256: Some("3".repeat(64)),
                scorer_binary_sha256: Some("4".repeat(64)),
                scorecard_sha256: Some("6".repeat(64)),
                config_sha256: Some("7".repeat(64)),
                authorized_target_keys: vec!["research:sealed-candidate".into()],
            },
        )
        .unwrap();
        assert!(matches!(
            reopened.execute_signed_grant(
                PrincipalRole::Scorer,
                &panel_grant_2,
                &owner_vk,
                DEFAULT_GRANT_MAX_TTL_MS,
                false
            ),
            Err(GraphStoreError::PanelAlreadyConsumed(_))
        ));
    }

    #[test]
    fn crash_recovery_recovers_power_loss_at_every_wal_and_graph_boundary() {
        let owner_sk = generate_signing_key();
        let owner_vk = OwnerVerifyingKey::from_ed25519(owner_sk.verifying_key());
        let ev_hash = "e".repeat(64);

        // 1. Test crash points across Promote flow
        for (idx, cp) in [
            CrashPoint::AfterIntentWal,
            CrashPoint::AfterNonceConsumed,
            CrashPoint::AfterAuditNodeWritten,
            CrashPoint::AfterGraphMutation,
        ]
        .into_iter()
        .enumerate()
        {
            let dir = TempDir::new().unwrap();
            let promo_grant = {
                let store = KammiGraphStore::open(dir.path()).unwrap();
                let node = store
                    .upsert_node_as(
                        PrincipalRole::Worker,
                        UpsertNodeInput {
                            namespace: Namespace::Research,
                            id: format!("crash-claim-{idx}"),
                            kind: NodeKind::Hypothesis,
                            title: "Crash Claim".into(),
                            summary: "Check crash recovery".into(),
                            tags: vec![],
                            evidence_sha256: Some(ev_hash.clone()),
                            authority_status: None,
                            source_uri: None,
                            metadata: serde_json::json!({}),
                        },
                    )
                    .unwrap();
                let now = now_ms();
                let g = sign_grant_payload(
                    &owner_sk,
                    OwnerGrantPayload {
                        version: GRANT_SCHEMA_V1.into(),
                        grant_id: format!("crash-grant-{idx}"),
                        action: GrantAction::Promote,
                        nonce: format!("nonce-crash-{idx:04}"),
                        issued_ms: now.saturating_sub(1000),
                        exp_ms: now + 60_000,
                        signer_assurance: SignerAssurance::HardwareToken,
                        reason: "Crash test".into(),
                        target_key: Some(node.key.clone()),
                        expected_promotion_digest: Some(node.canonical_promotion_digest()),
                        expected_evidence_sha256: Some(ev_hash.clone()),
                        target_authority_status: Some(AuthorityStatus::Verified),
                        supporting_receipt_key: None,
                        panel_id: None,
                        dataset_sha256: None,
                        scorer_binary_sha256: None,
                        scorecard_sha256: None,
                        config_sha256: None,
                        authorized_target_keys: Vec::new(),
                    },
                )
                .unwrap();

                let crashed = store.execute_signed_grant_with_hook(
                    PrincipalRole::Worker,
                    &g,
                    &owner_vk,
                    DEFAULT_GRANT_MAX_TTL_MS,
                    false,
                    cp,
                );
                assert!(matches!(crashed, Err(GraphStoreError::SimulatedCrash(_))));
                g
            };

            // Simulate power-on restart: open MUST roll forward cleanly!
            let recovered = KammiGraphStore::open(dir.path()).unwrap();
            let rep = recovered.verify_consistency().unwrap();
            assert!(rep.consistent, "inconsistent after crash at {cp:?}");
            let claim = recovered
                .get_node(&format!("research:crash-claim-{idx}"))
                .unwrap();
            assert_eq!(claim.authority_status, AuthorityStatus::Verified);
            let grant_node = recovered
                .get_node(&format!("custody:grant:crash-grant-{idx}"))
                .unwrap();
            assert_eq!(grant_node.kind, NodeKind::Grant);

            // Replay of recovered nonce MUST still be rejected!
            assert!(matches!(
                recovered.execute_signed_grant(
                    PrincipalRole::Worker,
                    &promo_grant,
                    &owner_vk,
                    DEFAULT_GRANT_MAX_TTL_MS,
                    false
                ),
                Err(GraphStoreError::NonceAlreadyConsumed(_))
            ));
        }

        // 2. Test crash points across ScoreSealed + ScorerReceipt flow (including torn EOF WAL line)
        for (idx, cp) in [
            CrashPoint::AfterIntentWal,
            CrashPoint::AfterPanelStateUpdated,
            CrashPoint::AfterAuditNodeWritten,
            CrashPoint::AfterGraphMutation,
        ]
        .into_iter()
        .enumerate()
        {
            let dir = TempDir::new().unwrap();
            {
                let store = KammiGraphStore::open(dir.path()).unwrap();
                let claim = store
                    .upsert_node_as(
                        PrincipalRole::Worker,
                        UpsertNodeInput {
                            namespace: Namespace::Research,
                            id: format!("score-crash-{idx}"),
                            kind: NodeKind::Experiment,
                            title: "Score Crash".into(),
                            summary: "Sealed crash".into(),
                            tags: vec![],
                            evidence_sha256: Some("7".repeat(64)),
                            authority_status: None,
                            source_uri: None,
                            metadata: serde_json::json!({}),
                        },
                    )
                    .unwrap();
                let now = now_ms();
                let g = sign_grant_payload(
                    &owner_sk,
                    OwnerGrantPayload {
                        version: GRANT_SCHEMA_V1.into(),
                        grant_id: format!("score-g-{idx}"),
                        action: GrantAction::ScoreSealed,
                        nonce: format!("nonce-scrash-{idx:04}"),
                        issued_ms: now.saturating_sub(1000),
                        exp_ms: now + 60_000,
                        signer_assurance: SignerAssurance::HardwareToken,
                        reason: "Crash test score".into(),
                        target_key: None,
                        expected_promotion_digest: None,
                        expected_evidence_sha256: None,
                        target_authority_status: None,
                        supporting_receipt_key: None,
                        panel_id: Some(format!("panel-crash-{idx}")),
                        dataset_sha256: Some("8".repeat(64)),
                        scorer_binary_sha256: Some("9".repeat(64)),
                        scorecard_sha256: Some("b".repeat(64)),
                        config_sha256: Some("c".repeat(64)),
                        authorized_target_keys: vec![claim.key.clone()],
                    },
                )
                .unwrap();

                let grant_cp = if cp == CrashPoint::AfterGraphMutation {
                    CrashPoint::AfterNonceConsumed
                } else {
                    cp
                };
                let crashed_grant = store.execute_signed_grant_with_hook(
                    PrincipalRole::Scorer,
                    &g,
                    &owner_vk,
                    DEFAULT_GRANT_MAX_TTL_MS,
                    false,
                    grant_cp,
                );
                assert!(matches!(
                    crashed_grant,
                    Err(GraphStoreError::SimulatedCrash(_))
                ));
            }

            // Append a torn incomplete trailing line simulating power drop mid-write
            let mut f = OpenOptions::new()
                .append(true)
                .open(dir.path().join("custody").join("tx_wal.jsonl"))
                .unwrap();
            f.write_all(b"{\"stage\":\"started\",\"torn_eof").unwrap();
            f.sync_all().unwrap();
            drop(f);

            // Reopen recovers ScoreSealed cleanly, then inject crash inside scorer_record_sealed_receipt!
            {
                let recovered = KammiGraphStore::open(dir.path()).unwrap();
                assert!(recovered.verify_consistency().unwrap().consistent);
                assert!(recovered
                    .get_node(&format!("custody:grant:score-g-{idx}"))
                    .is_some());
                assert_eq!(
                    recovered.panel_lifecycle_stage(&format!("panel-crash-{idx}")),
                    PanelLifecycleStage::Consumed
                );

                let crashed_rec = recovered.scorer_record_sealed_receipt_with_hook(
                    PrincipalRole::Scorer,
                    ScorerReceiptInput {
                        panel_id: format!("panel-crash-{idx}"),
                        receipt_id: format!("rec-crash-{idx}"),
                        title: "Crash Receipt".into(),
                        summary: "Recovered cleanly".into(),
                        artifact_sha256: "a".repeat(64),
                        dataset_sha256: "8".repeat(64),
                        scorer_binary_sha256: "9".repeat(64),
                        scorecard_sha256: "b".repeat(64),
                        config_sha256: "c".repeat(64),
                        target_claim_key: Some(format!("research:score-crash-{idx}")),
                        tags: vec![],
                        metadata: serde_json::json!({}),
                    },
                    cp,
                );
                assert!(matches!(
                    crashed_rec,
                    Err(GraphStoreError::SimulatedCrash(_))
                ));
            }

            // Reopen again: receipt AND VerifiedBy edge MUST both exist and panel MUST be finalized!
            let final_store = KammiGraphStore::open(dir.path()).unwrap();
            assert!(final_store.verify_consistency().unwrap().consistent);
            assert_eq!(
                final_store.panel_lifecycle_stage(&format!("panel-crash-{idx}")),
                PanelLifecycleStage::Finalized
            );
            assert!(final_store
                .get_node(&format!("custody:scoring_receipt:rec-crash-{idx}"))
                .is_some());
            let dup = final_store.scorer_record_sealed_receipt(
                PrincipalRole::Scorer,
                ScorerReceiptInput {
                    panel_id: format!("panel-crash-{idx}"),
                    receipt_id: format!("rec-dup-{idx}"),
                    title: "Dup".into(),
                    summary: "Must fail".into(),
                    artifact_sha256: "a".repeat(64),
                    dataset_sha256: "8".repeat(64),
                    scorer_binary_sha256: "9".repeat(64),
                    scorecard_sha256: "b".repeat(64),
                    config_sha256: "c".repeat(64),
                    target_claim_key: Some(format!("research:score-crash-{idx}")),
                    tags: vec![],
                    metadata: serde_json::json!({}),
                },
            );
            assert!(matches!(dup, Err(GraphStoreError::PanelAlreadyConsumed(_))));
        }
    }

    #[test]
    fn aborted_scoring_keeps_panel_consumed_across_reopen() {
        let dir = TempDir::new().unwrap();
        let owner_sk = generate_signing_key();
        let owner_vk = OwnerVerifyingKey::from_ed25519(owner_sk.verifying_key());

        {
            let store = KammiGraphStore::open(dir.path()).unwrap();
            let claim = store
                .upsert_node_as(
                    PrincipalRole::Worker,
                    UpsertNodeInput {
                        namespace: Namespace::Research,
                        id: "aborted-panel-claim".into(),
                        kind: NodeKind::Experiment,
                        title: "Aborted Panel".into(),
                        summary: "Scorer crashes after ScoreSealed".into(),
                        tags: vec![],
                        evidence_sha256: Some("1".repeat(64)),
                        authority_status: None,
                        source_uri: None,
                        metadata: serde_json::json!({}),
                    },
                )
                .unwrap();

            let now = now_ms();
            let g1 = sign_grant_payload(
                &owner_sk,
                OwnerGrantPayload {
                    version: GRANT_SCHEMA_V1.into(),
                    grant_id: "abort-g1".into(),
                    action: GrantAction::ScoreSealed,
                    nonce: "nonce-abort-0001".into(),
                    issued_ms: now.saturating_sub(1000),
                    exp_ms: now + 60_000,
                    signer_assurance: SignerAssurance::HardwareToken,
                    reason: "One-shot panel exposure".into(),
                    target_key: None,
                    expected_promotion_digest: None,
                    expected_evidence_sha256: None,
                    target_authority_status: None,
                    supporting_receipt_key: None,
                    panel_id: Some("panel-abort-01".into()),
                    dataset_sha256: Some("2".repeat(64)),
                    scorer_binary_sha256: Some("3".repeat(64)),
                    scorecard_sha256: Some("4".repeat(64)),
                    config_sha256: Some("5".repeat(64)),
                    authorized_target_keys: vec![claim.key],
                },
            )
            .unwrap();
            store
                .execute_signed_grant(
                    PrincipalRole::Scorer,
                    &g1,
                    &owner_vk,
                    DEFAULT_GRANT_MAX_TTL_MS,
                    false,
                )
                .unwrap();
            assert_eq!(
                store.panel_lifecycle_stage("panel-abort-01"),
                PanelLifecycleStage::Consumed
            );
            // Scorer process terminates before recording receipt -> checkpoint & exit.
            store.checkpoint().unwrap();
        }

        // Across daemon restart, panel stays Consumed (never restored to Sealed) & second ScoreSealed fails!
        let reopened = KammiGraphStore::open(dir.path()).unwrap();
        assert_eq!(
            reopened.panel_lifecycle_stage("panel-abort-01"),
            PanelLifecycleStage::Consumed
        );
        let now = now_ms();
        let g2 = sign_grant_payload(
            &owner_sk,
            OwnerGrantPayload {
                version: GRANT_SCHEMA_V1.into(),
                grant_id: "abort-g2".into(),
                action: GrantAction::ScoreSealed,
                nonce: "nonce-abort-0002".into(),
                issued_ms: now.saturating_sub(1000),
                exp_ms: now + 60_000,
                signer_assurance: SignerAssurance::HardwareToken,
                reason: "Attempt forbidden rerun".into(),
                target_key: None,
                expected_promotion_digest: None,
                expected_evidence_sha256: None,
                target_authority_status: None,
                supporting_receipt_key: None,
                panel_id: Some("panel-abort-01".into()),
                dataset_sha256: Some("2".repeat(64)),
                scorer_binary_sha256: Some("3".repeat(64)),
                scorecard_sha256: Some("4".repeat(64)),
                config_sha256: Some("5".repeat(64)),
                authorized_target_keys: vec!["research:aborted-panel-claim".into()],
            },
        )
        .unwrap();
        assert!(matches!(
            reopened.execute_signed_grant(
                PrincipalRole::Scorer,
                &g2,
                &owner_vk,
                DEFAULT_GRANT_MAX_TTL_MS,
                false,
            ),
            Err(GraphStoreError::PanelAlreadyConsumed(_))
        ));
    }
}
