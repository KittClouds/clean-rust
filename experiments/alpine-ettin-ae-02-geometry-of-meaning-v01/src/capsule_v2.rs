//! Reconciled AE_CAPSULE_V1 (`HMAC-SHA256(key, payload_sha256)`) and domain-separated AE_CAPSULE_V2 codec.

use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fmt;

type HmacSha256 = Hmac<Sha256>;

pub const CAPSULE_MAGIC_V1: [u8; 8] = *b"AECAPV01";
pub const CAPSULE_MAGIC_V2: [u8; 8] = *b"AECAPV02";
pub const V2_HMAC_DOMAIN_TAG: &[u8] = b"AECAPV02-PAYLOAD-V1\0";
pub const FIXED_HEADER_LEN: usize = 120;
pub const TRAILER_LEN: usize = 64;
pub const MAX_ID_STR_LEN: usize = 256;
pub const MAX_EXEC_SEC_LEN: u64 = 64 * 1024 * 1024;
pub const MAX_DEV_SEC_LEN: u64 = 64 * 1024 * 1024;
pub const MAX_AUTH_SEC_LEN: u64 = 1024 * 1024;
pub const REQUIRED_GENERATION_AUTHORITY: &str = "PROPOSED_RESEARCH_HOLD";

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CapsuleError {
    TooShort,
    InvalidMagic,
    UnsupportedVersion(u32),
    InvalidScope(u32),
    NonZeroHeaderReserved,
    HeaderStringTooLong,
    SectionTooLarge,
    LengthMismatch,
    Sha256Mismatch,
    HmacMismatch,
    InvalidUtf8,
    InvalidJson(String),
    NonFiniteFloat,
    WrongParentGen,
    SchemaMismatch,
    InvalidAuthority,
}

impl fmt::Display for CapsuleError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{self:?}")
    }
}

impl std::error::Error for CapsuleError {}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CapsuleHeaderMeta {
    pub capability_id: String,
    pub parent_gen: String,
    pub schema_id: String,
    pub exec_op: String,
    pub upd_op: String,
    pub manifest_id: String,
    pub verification_scope: u32,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AuthoritySection {
    pub evidence_manifest_identity: String,
    pub permitted_operation_contract: String,
    pub expected_parent_gen: String,
    pub generation_authority: String,
    pub state_only_verified: bool,
}

#[derive(Debug, Clone, PartialEq)]
pub struct VerifiedCapsule {
    pub format_version: u32,
    pub header: CapsuleHeaderMeta,
    pub execution: serde_json::Value,
    pub development: serde_json::Value,
    pub authority: AuthoritySection,
    pub payload_sha256: [u8; 32],
}

fn validate_finite(val: &serde_json::Value) -> Result<(), CapsuleError> {
    match val {
        serde_json::Value::Number(n) => {
            if let Some(f) = n.as_f64() {
                if !f.is_finite() {
                    return Err(CapsuleError::NonFiniteFloat);
                }
            }
        }
        serde_json::Value::String(s) => {
            if matches!(s.trim().to_ascii_lowercase().as_str(), "nan" | "+nan" | "-nan" | "inf" | "+inf" | "-inf" | "infinity") {
                return Err(CapsuleError::NonFiniteFloat);
            }
        }
        serde_json::Value::Array(a) => {
            for x in a {
                validate_finite(x)?;
            }
        }
        serde_json::Value::Object(m) => {
            for v in m.values() {
                validate_finite(v)?;
            }
        }
        _ => {}
    }
    Ok(())
}

pub fn serialize_capsule_versioned(
    format_version: u32,
    header: &CapsuleHeaderMeta,
    execution: &serde_json::Value,
    development: &serde_json::Value,
    authority: &AuthoritySection,
    hmac_key: &[u8; 32],
) -> Result<Vec<u8>, CapsuleError> {
    if !matches!(format_version, 1 | 2) {
        return Err(CapsuleError::UnsupportedVersion(format_version));
    }
    if header.verification_scope != 0 {
        return Err(CapsuleError::InvalidScope(header.verification_scope));
    }
    if authority.generation_authority != REQUIRED_GENERATION_AUTHORITY {
        return Err(CapsuleError::InvalidAuthority);
    }
    validate_finite(execution)?;
    validate_finite(development)?;

    let strs = [
        header.capability_id.as_bytes(),
        header.parent_gen.as_bytes(),
        header.schema_id.as_bytes(),
        header.exec_op.as_bytes(),
        header.upd_op.as_bytes(),
        header.manifest_id.as_bytes(),
    ];
    if strs.iter().any(|b| b.len() > MAX_ID_STR_LEN) {
        return Err(CapsuleError::HeaderStringTooLong);
    }
    let exec_b = serde_json::to_vec(execution).map_err(|e| CapsuleError::InvalidJson(e.to_string()))?;
    let dev_b = serde_json::to_vec(development).map_err(|e| CapsuleError::InvalidJson(e.to_string()))?;
    let auth_b = serde_json::to_vec(authority).map_err(|e| CapsuleError::InvalidJson(e.to_string()))?;
    if (exec_b.len() as u64) > MAX_EXEC_SEC_LEN || (dev_b.len() as u64) > MAX_DEV_SEC_LEN || (auth_b.len() as u64) > MAX_AUTH_SEC_LEN {
        return Err(CapsuleError::SectionTooLarge);
    }

    let magic = if format_version == 1 { CAPSULE_MAGIC_V1 } else { CAPSULE_MAGIC_V2 };
    let mut buf = Vec::with_capacity(FIXED_HEADER_LEN + strs.iter().map(|s| s.len()).sum::<usize>() + exec_b.len() + dev_b.len() + auth_b.len() + TRAILER_LEN);
    buf.extend_from_slice(&magic);
    buf.extend_from_slice(&format_version.to_le_bytes());
    for s in strs {
        buf.extend_from_slice(&(s.len() as u32).to_le_bytes());
    }
    buf.extend_from_slice(&header.verification_scope.to_le_bytes());
    buf.extend_from_slice(&(exec_b.len() as u64).to_le_bytes());
    buf.extend_from_slice(&(dev_b.len() as u64).to_le_bytes());
    buf.extend_from_slice(&(auth_b.len() as u64).to_le_bytes());
    buf.extend_from_slice(&0u64.to_le_bytes());
    buf.extend_from_slice(&[0u8; 48]);
    for s in strs {
        buf.extend_from_slice(s);
    }
    buf.extend_from_slice(&exec_b);
    buf.extend_from_slice(&dev_b);
    buf.extend_from_slice(&auth_b);

    let sha: [u8; 32] = Sha256::digest(&buf).into();
    let mut mac = HmacSha256::new_from_slice(hmac_key).unwrap();
    if format_version == 1 {
        // Reconciled AE-01 v1 domain: HMAC(key, payload_sha256)
        mac.update(&sha);
    } else {
        // AE-02 v2 explicit ASCII domain tag + digest + payload length
        mac.update(V2_HMAC_DOMAIN_TAG);
        mac.update(&sha);
        mac.update(&(buf.len() as u64).to_le_bytes());
    }
    let tag: [u8; 32] = mac.finalize().into_bytes().into();
    buf.extend_from_slice(&sha);
    buf.extend_from_slice(&tag);
    Ok(buf)
}

pub fn verify_capsule_versioned(
    bytes: &[u8],
    hmac_key: &[u8; 32],
    expected_parent_gen: &str,
    expected_schema_id: &str,
) -> Result<VerifiedCapsule, CapsuleError> {
    if bytes.len() < FIXED_HEADER_LEN + TRAILER_LEN {
        return Err(CapsuleError::TooShort);
    }
    let ver = u32::from_le_bytes(bytes[8..12].try_into().unwrap());
    let magic_ok = (ver == 1 && bytes[0..8] == CAPSULE_MAGIC_V1) || (ver == 2 && bytes[0..8] == CAPSULE_MAGIC_V2);
    if !magic_ok {
        return Err(CapsuleError::InvalidMagic);
    }
    let scope = u32::from_le_bytes(bytes[36..40].try_into().unwrap());
    if scope != 0 {
        return Err(CapsuleError::InvalidScope(scope));
    }
    let str_lens: Vec<usize> = (0..6)
        .map(|i| u32::from_le_bytes(bytes[12 + i * 4..16 + i * 4].try_into().unwrap()) as usize)
        .collect();
    if str_lens.iter().any(|&l| l > MAX_ID_STR_LEN) {
        return Err(CapsuleError::HeaderStringTooLong);
    }
    let exec_len = u64::from_le_bytes(bytes[40..48].try_into().unwrap());
    let dev_len = u64::from_le_bytes(bytes[48..56].try_into().unwrap());
    let auth_len = u64::from_le_bytes(bytes[56..64].try_into().unwrap());
    if exec_len > MAX_EXEC_SEC_LEN || dev_len > MAX_DEV_SEC_LEN || auth_len > MAX_AUTH_SEC_LEN {
        return Err(CapsuleError::SectionTooLarge);
    }
    if bytes[64..120].iter().any(|&b| b != 0) {
        return Err(CapsuleError::NonZeroHeaderReserved);
    }
    let payload_len = FIXED_HEADER_LEN + str_lens.iter().sum::<usize>() + exec_len as usize + dev_len as usize + auth_len as usize;
    if payload_len + TRAILER_LEN != bytes.len() {
        return Err(CapsuleError::LengthMismatch);
    }

    let body = &bytes[..payload_len];
    let stored_sha: [u8; 32] = bytes[payload_len..payload_len + 32].try_into().unwrap();
    let stored_mac: [u8; 32] = bytes[payload_len + 32..].try_into().unwrap();
    let comp_sha: [u8; 32] = Sha256::digest(body).into();
    if comp_sha != stored_sha {
        return Err(CapsuleError::Sha256Mismatch);
    }
    let mut mac = HmacSha256::new_from_slice(hmac_key).unwrap();
    if ver == 1 {
        mac.update(&comp_sha);
    } else {
        mac.update(V2_HMAC_DOMAIN_TAG);
        mac.update(&comp_sha);
        mac.update(&(body.len() as u64).to_le_bytes());
    }
    if mac.verify_slice(&stored_mac).is_err() {
        return Err(CapsuleError::HmacMismatch);
    }

    let mut cur = FIXED_HEADER_LEN;
    let mut sfields = Vec::with_capacity(6);
    for len in str_lens {
        let s = std::str::from_utf8(&bytes[cur..cur + len]).map_err(|_| CapsuleError::InvalidUtf8)?;
        sfields.push(s.to_string());
        cur += len;
    }
    let header = CapsuleHeaderMeta {
        capability_id: sfields[0].clone(),
        parent_gen: sfields[1].clone(),
        schema_id: sfields[2].clone(),
        exec_op: sfields[3].clone(),
        upd_op: sfields[4].clone(),
        manifest_id: sfields[5].clone(),
        verification_scope: scope,
    };
    if header.parent_gen != expected_parent_gen {
        return Err(CapsuleError::WrongParentGen);
    }
    if header.schema_id != expected_schema_id {
        return Err(CapsuleError::SchemaMismatch);
    }

    let execution: serde_json::Value = serde_json::from_slice(&bytes[cur..cur + exec_len as usize]).map_err(|e| CapsuleError::InvalidJson(e.to_string()))?;
    cur += exec_len as usize;
    let development: serde_json::Value = serde_json::from_slice(&bytes[cur..cur + dev_len as usize]).map_err(|e| CapsuleError::InvalidJson(e.to_string()))?;
    cur += dev_len as usize;
    let authority: AuthoritySection = serde_json::from_slice(&bytes[cur..cur + auth_len as usize]).map_err(|e| CapsuleError::InvalidJson(e.to_string()))?;
    validate_finite(&execution)?;
    validate_finite(&development)?;
    if authority.generation_authority != REQUIRED_GENERATION_AUTHORITY || authority.expected_parent_gen != expected_parent_gen {
        return Err(CapsuleError::InvalidAuthority);
    }

    Ok(VerifiedCapsule {
        format_version: ver,
        header,
        execution,
        development,
        authority,
        payload_sha256: comp_sha,
    })
}
