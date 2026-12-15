use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::BTreeSet;
use std::fmt;
use std::fs;
use std::path::{Path, PathBuf};

type HmacSha256 = Hmac<Sha256>;

pub const CAPSULE_MAGIC: [u8; 8] = *b"AECAPV01";
pub const CAPSULE_FORMAT_VERSION: u32 = 1;
pub const FIXED_HEADER_LEN: usize = 120;
pub const TRAILER_LEN: usize = 64;
pub const AE01_EXPOSED_CONFIRM_SHA256: &str =
    "8df5dc8bdc28f6c74e8c1904d4ace5401251fc57b01768e423a8731ac1a39e70";

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum GateError {
    Io(String),
    Json(String),
    CustodyViolation(String),
    AbiViolation(String),
}

impl fmt::Display for GateError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            GateError::Io(m) => write!(f, "IO error: {m}"),
            GateError::Json(m) => write!(f, "JSON error: {m}"),
            GateError::CustodyViolation(m) => write!(f, "CUSTODY VIOLATION: {m}"),
            GateError::AbiViolation(m) => write!(f, "ABI VIOLATION: {m}"),
        }
    }
}

impl std::error::Error for GateError {}

pub fn sha256_bytes(data: &[u8]) -> [u8; 32] {
    Sha256::digest(data).into()
}

pub fn sha256_file_hex(path: &Path) -> Result<String, GateError> {
    let bytes = fs::read(path).map_err(|e| GateError::Io(format!("{}: {e}", path.display())))?;
    Ok(hex_encode(&sha256_bytes(&bytes)))
}

pub fn hex_encode(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut s = String::with_capacity(bytes.len() * 2);
    for &b in bytes {
        s.push(HEX[(b >> 4) as usize] as char);
        s.push(HEX[(b & 0x0f) as usize] as char);
    }
    s
}

pub fn hmac_sha256(key: &[u8; 32], msg: &[u8]) -> [u8; 32] {
    let mut mac = HmacSha256::new_from_slice(key).expect("HMAC key accepts 32 bytes");
    mac.update(msg);
    mac.finalize().into_bytes().into()
}

#[derive(Debug, Serialize)]
pub struct CapsuleHmacDomainAudit {
    pub total_bytes: usize,
    pub payload_bytes: usize,
    pub reserved_bytes_72_to_120_all_zero: bool,
    pub stored_sha256_hex: String,
    pub computed_sha256_hex: String,
    pub stored_hmac_hex: String,
    pub hmac_over_sha256_digest_hex: String,
    pub hmac_over_raw_body_hex: String,
    pub matches_sha256_digest_domain: bool,
    pub matches_raw_body_domain: bool,
}

/// Independently audit an AE_CAPSULE_V1 buffer's reserved header bytes and HMAC message domain.
pub fn audit_capsule_hmac_domain(
    blob: &[u8],
    hmac_key: &[u8; 32],
) -> Result<CapsuleHmacDomainAudit, GateError> {
    if blob.len() < FIXED_HEADER_LEN + TRAILER_LEN {
        return Err(GateError::AbiViolation(format!(
            "capsule too short: {} < {}",
            blob.len(),
            FIXED_HEADER_LEN + TRAILER_LEN
        )));
    }
    if blob[0..8] != CAPSULE_MAGIC {
        return Err(GateError::AbiViolation("invalid magic".into()));
    }
    let version = u32::from_le_bytes(blob[8..12].try_into().unwrap());
    if version != CAPSULE_FORMAT_VERSION {
        return Err(GateError::AbiViolation(format!("unsupported version {version}")));
    }
    let str_sum: usize = (0..6)
        .map(|i| u32::from_le_bytes(blob[12 + i * 4..16 + i * 4].try_into().unwrap()) as usize)
        .sum();
    let exec_len = u64::from_le_bytes(blob[40..48].try_into().unwrap()) as usize;
    let dev_len = u64::from_le_bytes(blob[48..56].try_into().unwrap()) as usize;
    let auth_len = u64::from_le_bytes(blob[56..64].try_into().unwrap()) as usize;
    let pad_res = u64::from_le_bytes(blob[64..72].try_into().unwrap());
    let tail_zero = blob[72..120].iter().all(|&b| b == 0) && pad_res == 0;
    let expected_total = FIXED_HEADER_LEN + str_sum + exec_len + dev_len + auth_len + TRAILER_LEN;
    if expected_total != blob.len() {
        return Err(GateError::AbiViolation(format!(
            "length mismatch: expected {expected_total}, got {}",
            blob.len()
        )));
    }

    let body_end = blob.len() - TRAILER_LEN;
    let body = &blob[..body_end];
    let stored_sha: [u8; 32] = blob[body_end..body_end + 32].try_into().unwrap();
    let stored_hmac: [u8; 32] = blob[body_end + 32..].try_into().unwrap();

    let comp_sha = sha256_bytes(body);
    let mac_digest = hmac_sha256(hmac_key, &comp_sha);
    let mac_raw = hmac_sha256(hmac_key, body);

    Ok(CapsuleHmacDomainAudit {
        total_bytes: blob.len(),
        payload_bytes: body_end,
        reserved_bytes_72_to_120_all_zero: tail_zero,
        stored_sha256_hex: hex_encode(&stored_sha),
        computed_sha256_hex: hex_encode(&comp_sha),
        stored_hmac_hex: hex_encode(&stored_hmac),
        hmac_over_sha256_digest_hex: hex_encode(&mac_digest),
        hmac_over_raw_body_hex: hex_encode(&mac_raw),
        matches_sha256_digest_domain: comp_sha == stored_sha && mac_digest == stored_hmac,
        matches_raw_body_domain: comp_sha == stored_sha && mac_raw == stored_hmac,
    })
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PrecommitmentDoc {
    pub schema: String,
    pub locked_before_confirm: bool,
    pub bootstrap_resamples: usize,
    pub planned_comparisons: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FrozenArtifactRef {
    pub run_id: String,
    pub artifact_path: String,
    pub sha256: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SpecimenFreezeDoc {
    pub schema: String,
    pub frozen_artifacts: Vec<FrozenArtifactRef>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OpenExclusionManifest {
    pub schema: String,
    pub ae01_exposed_confirm_sha256: String,
    pub excluded_vocab_tokens: Vec<String>,
    pub excluded_nonce_verbs: Vec<String>,
    pub excluded_skeleton_ids: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CustodyVaultPolicy {
    pub schema: String,
    pub stage: String,
    pub ae02_confirm_status: String,
    pub pre_freeze_nonexistence_required: bool,
    pub ae01_confirm_classification: String,
    pub ae01_confirm_sha256: String,
    pub required_verifier_seed_min_bytes: usize,
}

#[derive(Debug, Serialize)]
pub struct PreFreezeAuditReport {
    pub schema: String,
    pub custody_dir: String,
    pub policy_present: bool,
    pub confirm_artifacts_found: Vec<String>,
    pub ae01_exposed_confirm_verified: bool,
    pub ae01_confirm_sha256: String,
    pub isolation_status: String,
}

/// Fail-closed pre-freeze audit: succeeds ONLY if NO plaintext AE-02 confirmation dataset exists inside `custody_dir`
/// and `CUSTODY-VAULT-POLICY.json` is valid while AE-01 exposed confirm remains untouched.
pub fn audit_pre_freeze_custody(
    ae02_custody_dir: &Path,
    ae01_exposed_confirm_path: &Path,
) -> Result<PreFreezeAuditReport, GateError> {
    if !ae02_custody_dir.exists() {
        return Err(GateError::CustodyViolation(format!(
            "custody dir missing: {}",
            ae02_custody_dir.display()
        )));
    }
    let policy_path = ae02_custody_dir.join("CUSTODY-VAULT-POLICY.json");
    if !policy_path.exists() {
        return Err(GateError::CustodyViolation(
            "CUSTODY-VAULT-POLICY.json missing from confirm_custody".into(),
        ));
    }
    let policy_raw = fs::read_to_string(&policy_path).map_err(|e| GateError::Io(e.to_string()))?;
    let policy: CustodyVaultPolicy =
        serde_json::from_str(&policy_raw).map_err(|e| GateError::Json(e.to_string()))?;
    if !policy.pre_freeze_nonexistence_required {
        return Err(GateError::CustodyViolation(
            "policy must enforce pre_freeze_nonexistence_required=true".into(),
        ));
    }

    let mut leaked_files: Vec<String> = Vec::new();
    for entry in fs::read_dir(ae02_custody_dir).map_err(|e| GateError::Io(e.to_string()))? {
        let ent = entry.map_err(|e| GateError::Io(e.to_string()))?;
        let name = ent.file_name().to_string_lossy().to_string();
        if name == "CUSTODY-VAULT-POLICY.json" || name == "CONFIRM-PASS-LOCKED.json" {
            continue;
        }
        let low = name.to_ascii_lowercase();
        if low.ends_with(".jsonl")
            || low.ends_with(".parquet")
            || low.contains("confirm")
            || low.contains("episode")
        {
            leaked_files.push(name);
        }
    }
    if !leaked_files.is_empty() {
        return Err(GateError::CustodyViolation(format!(
            "PRE-FREEZE CONFIRMATION LEAK DETECTED: {leaked_files:?}"
        )));
    }

    let ae01_sha = sha256_file_hex(ae01_exposed_confirm_path)?;
    if ae01_sha != AE01_EXPOSED_CONFIRM_SHA256 {
        return Err(GateError::CustodyViolation(format!(
            "AE-01 exposed regression confirm tampered: expected {AE01_EXPOSED_CONFIRM_SHA256}, got {ae01_sha}"
        )));
    }

    Ok(PreFreezeAuditReport {
        schema: "ae02a.pre_freeze_custody_audit/1".into(),
        custody_dir: ae02_custody_dir.to_string_lossy().to_string(),
        policy_present: true,
        confirm_artifacts_found: vec![],
        ae01_exposed_confirm_verified: true,
        ae01_confirm_sha256: ae01_sha,
        isolation_status: "PRE_FREEZE_BLIND_CUSTODY_VERIFIED".into(),
    })
}

/// Fail-closed multi-lock unlock verifier for future AE-02 confirmation runs.
pub fn verify_confirm_unlock(
    ae02_custody_dir: &Path,
    precommit_path: &Path,
    freeze_path: &Path,
    exclusion_path: &Path,
    verifier_seed: &str,
    pass_nonce: &str,
) -> Result<String, GateError> {
    if ae02_custody_dir.join("CONFIRM-PASS-LOCKED.json").exists() {
        return Err(GateError::CustodyViolation(
            "Single-pass AE-02 confirmation already consumed (CONFIRM-PASS-LOCKED.json exists)".into(),
        ));
    }
    if verifier_seed.trim().len() < 16 {
        return Err(GateError::CustodyViolation(
            "AE02_CONFIRM_VERIFIER_SEED must be >= 16 non-whitespace chars".into(),
        ));
    }
    if pass_nonce.trim().is_empty() {
        return Err(GateError::CustodyViolation("pass_nonce must be non-empty".into()));
    }

    let pre_raw = fs::read_to_string(precommit_path)
        .map_err(|_| GateError::CustodyViolation("STATISTICAL-PRECOMMITMENT missing".into()))?;
    let pre: PrecommitmentDoc =
        serde_json::from_str(&pre_raw).map_err(|e| GateError::Json(e.to_string()))?;
    if !pre.locked_before_confirm || pre.bootstrap_resamples < 2000 || pre.planned_comparisons.is_empty() {
        return Err(GateError::CustodyViolation(
            "Statistical precommitment incomplete or unlocked".into(),
        ));
    }

    let frz_raw = fs::read_to_string(freeze_path)
        .map_err(|_| GateError::CustodyViolation("SPECIMEN-FREEZE-MANIFEST missing".into()))?;
    let frz: SpecimenFreezeDoc =
        serde_json::from_str(&frz_raw).map_err(|e| GateError::Json(e.to_string()))?;
    if frz.frozen_artifacts.is_empty() {
        return Err(GateError::CustodyViolation("Frozen artifacts list empty".into()));
    }
    for art in &frz.frozen_artifacts {
        let p = PathBuf::from(&art.artifact_path);
        let actual_sha = sha256_file_hex(&p).map_err(|_| {
            GateError::CustodyViolation(format!("Frozen artifact missing: {}", art.artifact_path))
        })?;
        if actual_sha != art.sha256 {
            return Err(GateError::CustodyViolation(format!(
                "Frozen artifact {} SHA mismatch: expected {}, got {actual_sha}",
                art.run_id, art.sha256
            )));
        }
    }

    let ex_raw = fs::read_to_string(exclusion_path)
        .map_err(|_| GateError::CustodyViolation("OPEN-EXCLUSION-MANIFEST missing".into()))?;
    let ex: OpenExclusionManifest =
        serde_json::from_str(&ex_raw).map_err(|e| GateError::Json(e.to_string()))?;
    if ex.ae01_exposed_confirm_sha256 != AE01_EXPOSED_CONFIRM_SHA256 {
        return Err(GateError::CustodyViolation(
            "Open exclusion manifest does not pin AE-01 exposed confirm SHA-256".into(),
        ));
    }
    let unique_verbs: BTreeSet<&String> = ex.excluded_nonce_verbs.iter().collect();
    if unique_verbs.is_empty() {
        return Err(GateError::CustodyViolation(
            "Open exclusion manifest has empty excluded_nonce_verbs".into(),
        ));
    }

    let pre_sha = sha256_file_hex(precommit_path)?;
    let frz_sha = sha256_file_hex(freeze_path)?;
    let ex_sha = sha256_file_hex(exclusion_path)?;
    let mut hasher = Sha256::new();
    hasher.update(pre_sha.as_bytes());
    hasher.update(frz_sha.as_bytes());
    hasher.update(ex_sha.as_bytes());
    hasher.update(verifier_seed.as_bytes());
    hasher.update(pass_nonce.as_bytes());
    let lock_digest = hex_encode(&hasher.finalize());
    Ok(lock_digest)
}
