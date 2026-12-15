use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fmt;

type HmacSha256 = Hmac<Sha256>;

pub const CAPSULE_MAGIC: [u8; 8] = *b"AECAPV01";
pub const CAPSULE_FORMAT_VERSION: u32 = 1;
pub const FIXED_HEADER_LEN: usize = 120;
pub const TRAILER_LEN: usize = 64;
pub const MAX_ID_STR_LEN: usize = 256;
pub const MAX_EXEC_SEC_LEN: u64 = 64 * 1024 * 1024;
pub const MAX_DEV_SEC_LEN: u64 = 64 * 1024 * 1024;
pub const MAX_AUTH_SEC_LEN: u64 = 1024 * 1024;
pub const VERIFICATION_SCOPE_RESEARCH_HOLD: u32 = 0;
pub const REQUIRED_GENERATION_AUTHORITY: &str = "PROPOSED_RESEARCH_HOLD";

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CapsuleError {
    TooShort { actual: usize, minimum: usize },
    InvalidMagic([u8; 8]),
    UnsupportedVersion(u32),
    InvalidVerificationScope(u32),
    NonZeroHeaderReserved,
    HeaderStringTooLong { field: &'static str, len: u32 },
    SectionTooLarge { section: &'static str, len: u64 },
    LengthMismatch { expected: usize, actual: usize },
    LengthOverflow,
    Sha256Mismatch,
    HmacMismatch,
    InvalidUtf8(&'static str),
    InvalidJson { section: &'static str, err: String },
    NonFiniteFloat { section: &'static str, path: String },
    WrongParentGen { expected: String, actual: String },
    SchemaMismatch { expected: String, actual: String },
    InvalidAuthority(String),
}

impl fmt::Display for CapsuleError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            CapsuleError::TooShort { actual, minimum } => {
                write!(f, "capsule too short: {actual} < {minimum}")
            }
            CapsuleError::InvalidMagic(m) => write!(f, "invalid capsule magic: {m:?}"),
            CapsuleError::UnsupportedVersion(v) => write!(f, "unsupported capsule version: {v}"),
            CapsuleError::InvalidVerificationScope(s) => {
                write!(f, "invalid verification scope: {s}")
            }
            CapsuleError::NonZeroHeaderReserved => write!(f, "non-zero reserved header bytes"),
            CapsuleError::HeaderStringTooLong { field, len } => {
                write!(f, "header string `{field}` exceeds 256 bytes: {len}")
            }
            CapsuleError::SectionTooLarge { section, len } => {
                write!(f, "section `{section}` exceeds limit: {len}")
            }
            CapsuleError::LengthMismatch { expected, actual } => {
                write!(f, "capsule length mismatch: expected {expected}, got {actual}")
            }
            CapsuleError::LengthOverflow => write!(f, "capsule header length overflow"),
            CapsuleError::Sha256Mismatch => write!(f, "capsule payload SHA-256 mismatch"),
            CapsuleError::HmacMismatch => write!(f, "capsule HMAC-SHA256 verification failed"),
            CapsuleError::InvalidUtf8(field) => write!(f, "invalid UTF-8 in {field}"),
            CapsuleError::InvalidJson { section, err } => {
                write!(f, "invalid JSON in {section}: {err}")
            }
            CapsuleError::NonFiniteFloat { section, path } => {
                write!(f, "non-finite float detected in {section} at {path}")
            }
            CapsuleError::WrongParentGen { expected, actual } => {
                write!(f, "parent_gen mismatch: expected `{expected}`, got `{actual}`")
            }
            CapsuleError::SchemaMismatch { expected, actual } => {
                write!(f, "schema_id mismatch: expected `{expected}`, got `{actual}`")
            }
            CapsuleError::InvalidAuthority(msg) => write!(f, "invalid authority: {msg}"),
        }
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
    pub header: CapsuleHeaderMeta,
    pub execution: serde_json::Value,
    pub development: serde_json::Value,
    pub authority: AuthoritySection,
    pub payload_sha256: [u8; 32],
    pub trusted_hmac_sha256: [u8; 32],
}

fn read_u32_le(buf: &[u8], off: usize) -> u32 {
    u32::from_le_bytes(buf[off..off + 4].try_into().unwrap())
}

fn read_u64_le(buf: &[u8], off: usize) -> u64 {
    u64::from_le_bytes(buf[off..off + 8].try_into().unwrap())
}

fn is_non_finite_str(s: &str) -> bool {
    matches!(
        s.trim().to_ascii_lowercase().as_str(),
        "nan" | "+nan" | "-nan" | "inf" | "+inf" | "-inf" | "infinity" | "+infinity" | "-infinity"
    )
}

fn validate_json_finite(val: &serde_json::Value, section: &'static str, path: &str) -> Result<(), CapsuleError> {
    match val {
        serde_json::Value::Number(n) => {
            if let Some(f) = n.as_f64() {
                if !f.is_finite() {
                    return Err(CapsuleError::NonFiniteFloat {
                        section,
                        path: path.to_string(),
                    });
                }
            }
        }
        serde_json::Value::String(s) => {
            if is_non_finite_str(s) {
                return Err(CapsuleError::NonFiniteFloat {
                    section,
                    path: path.to_string(),
                });
            }
        }
        serde_json::Value::Array(arr) => {
            for (idx, item) in arr.iter().enumerate() {
                validate_json_finite(item, section, &format!("{path}[{idx}]"))?;
            }
        }
        serde_json::Value::Object(map) => {
            for (k, v) in map {
                validate_json_finite(v, section, &format!("{path}.{k}"))?;
            }
        }
        serde_json::Value::Null | serde_json::Value::Bool(_) => {}
    }
    Ok(())
}

/// Serialize a canonical `AE_CAPSULE_V1` byte buffer with SHA-256 and HMAC-SHA256 trailer.
pub fn serialize_capsule(
    header: &CapsuleHeaderMeta,
    execution: &serde_json::Value,
    development: &serde_json::Value,
    authority: &AuthoritySection,
    hmac_key: &[u8; 32],
) -> Result<Vec<u8>, CapsuleError> {
    if header.verification_scope != VERIFICATION_SCOPE_RESEARCH_HOLD {
        return Err(CapsuleError::InvalidVerificationScope(header.verification_scope));
    }
    validate_json_finite(execution, "EXECUTION", "$")?;
    validate_json_finite(development, "DEVELOPMENT", "$")?;
    if authority.generation_authority != REQUIRED_GENERATION_AUTHORITY {
        return Err(CapsuleError::InvalidAuthority(format!(
            "generation_authority must be {REQUIRED_GENERATION_AUTHORITY}"
        )));
    }

    let id_fields: [(&'static str, &[u8]); 6] = [
        ("capability_id", header.capability_id.as_bytes()),
        ("parent_gen", header.parent_gen.as_bytes()),
        ("schema_id", header.schema_id.as_bytes()),
        ("exec_op", header.exec_op.as_bytes()),
        ("upd_op", header.upd_op.as_bytes()),
        ("manifest_id", header.manifest_id.as_bytes()),
    ];
    for (name, bytes) in id_fields {
        if bytes.len() > MAX_ID_STR_LEN {
            return Err(CapsuleError::HeaderStringTooLong {
                field: name,
                len: bytes.len() as u32,
            });
        }
    }

    let exec_bytes = serde_json::to_vec(execution).map_err(|e| CapsuleError::InvalidJson {
        section: "EXECUTION",
        err: e.to_string(),
    })?;
    let dev_bytes = serde_json::to_vec(development).map_err(|e| CapsuleError::InvalidJson {
        section: "DEVELOPMENT",
        err: e.to_string(),
    })?;
    let auth_bytes = serde_json::to_vec(authority).map_err(|e| CapsuleError::InvalidJson {
        section: "AUTHORITY",
        err: e.to_string(),
    })?;

    if (exec_bytes.len() as u64) > MAX_EXEC_SEC_LEN {
        return Err(CapsuleError::SectionTooLarge {
            section: "EXECUTION",
            len: exec_bytes.len() as u64,
        });
    }
    if (dev_bytes.len() as u64) > MAX_DEV_SEC_LEN {
        return Err(CapsuleError::SectionTooLarge {
            section: "DEVELOPMENT",
            len: dev_bytes.len() as u64,
        });
    }
    if (auth_bytes.len() as u64) > MAX_AUTH_SEC_LEN {
        return Err(CapsuleError::SectionTooLarge {
            section: "AUTHORITY",
            len: auth_bytes.len() as u64,
        });
    }

    let str_total: usize = id_fields.iter().map(|(_, b)| b.len()).sum();
    let payload_len = FIXED_HEADER_LEN + str_total + exec_bytes.len() + dev_bytes.len() + auth_bytes.len();
    let mut buf = Vec::with_capacity(payload_len + TRAILER_LEN);

    buf.extend_from_slice(&CAPSULE_MAGIC);
    buf.extend_from_slice(&CAPSULE_FORMAT_VERSION.to_le_bytes());
    for (_, b) in id_fields {
        buf.extend_from_slice(&(b.len() as u32).to_le_bytes());
    }
    buf.extend_from_slice(&header.verification_scope.to_le_bytes());
    buf.extend_from_slice(&(exec_bytes.len() as u64).to_le_bytes());
    buf.extend_from_slice(&(dev_bytes.len() as u64).to_le_bytes());
    buf.extend_from_slice(&(auth_bytes.len() as u64).to_le_bytes());
    buf.extend_from_slice(&0u64.to_le_bytes()); // header_pad_reserved
    buf.extend_from_slice(&[0u8; 48]); // reserved extension up to 120 bytes
    debug_assert_eq!(buf.len(), FIXED_HEADER_LEN);

    for (_, b) in id_fields {
        buf.extend_from_slice(b);
    }
    buf.extend_from_slice(&exec_bytes);
    buf.extend_from_slice(&dev_bytes);
    buf.extend_from_slice(&auth_bytes);
    debug_assert_eq!(buf.len(), payload_len);

    let payload_sha: [u8; 32] = Sha256::digest(&buf).into();
    let mut mac = HmacSha256::new_from_slice(hmac_key).expect("HMAC key accepts 32 bytes");
    mac.update(&payload_sha);
    let hmac_bytes: [u8; 32] = mac.finalize().into_bytes().into();

    buf.extend_from_slice(&payload_sha);
    buf.extend_from_slice(&hmac_bytes);
    Ok(buf)
}

/// Fail-closed header/bounds/digest/HMAC/float/parent validator.
/// Performs all bounds and cryptographic checks BEFORE allocating or parsing payload sections.
pub fn verify_and_extract_sections(
    bytes: &[u8],
    hmac_key: &[u8; 32],
    expected_parent_gen: &str,
    expected_schema_id: &str,
) -> Result<VerifiedCapsule, CapsuleError> {
    let minimum = FIXED_HEADER_LEN + TRAILER_LEN;
    if bytes.len() < minimum {
        return Err(CapsuleError::TooShort {
            actual: bytes.len(),
            minimum,
        });
    }

    let magic: [u8; 8] = bytes[0..8].try_into().unwrap();
    if magic != CAPSULE_MAGIC {
        return Err(CapsuleError::InvalidMagic(magic));
    }

    let version = read_u32_le(bytes, 8);
    if version != CAPSULE_FORMAT_VERSION {
        return Err(CapsuleError::UnsupportedVersion(version));
    }

    let capability_id_len = read_u32_le(bytes, 12);
    let parent_gen_len = read_u32_le(bytes, 16);
    let schema_id_len = read_u32_le(bytes, 20);
    let exec_op_len = read_u32_le(bytes, 24);
    let upd_op_len = read_u32_le(bytes, 28);
    let manifest_id_len = read_u32_le(bytes, 32);
    let verification_scope = read_u32_le(bytes, 36);

    if verification_scope != VERIFICATION_SCOPE_RESEARCH_HOLD {
        return Err(CapsuleError::InvalidVerificationScope(verification_scope));
    }

    let exec_sec_len = read_u64_le(bytes, 40);
    let dev_sec_len = read_u64_le(bytes, 48);
    let auth_sec_len = read_u64_le(bytes, 56);
    let header_pad_reserved = read_u64_le(bytes, 64);

    if header_pad_reserved != 0 || bytes[72..120].iter().any(|&b| b != 0) {
        return Err(CapsuleError::NonZeroHeaderReserved);
    }

    let str_lens: [(&'static str, u32); 6] = [
        ("capability_id", capability_id_len),
        ("parent_gen", parent_gen_len),
        ("schema_id", schema_id_len),
        ("exec_op", exec_op_len),
        ("upd_op", upd_op_len),
        ("manifest_id", manifest_id_len),
    ];
    for (field, len) in str_lens {
        if (len as usize) > MAX_ID_STR_LEN {
            return Err(CapsuleError::HeaderStringTooLong { field, len });
        }
    }

    if exec_sec_len > MAX_EXEC_SEC_LEN {
        return Err(CapsuleError::SectionTooLarge {
            section: "EXECUTION",
            len: exec_sec_len,
        });
    }
    if dev_sec_len > MAX_DEV_SEC_LEN {
        return Err(CapsuleError::SectionTooLarge {
            section: "DEVELOPMENT",
            len: dev_sec_len,
        });
    }
    if auth_sec_len > MAX_AUTH_SEC_LEN {
        return Err(CapsuleError::SectionTooLarge {
            section: "AUTHORITY",
            len: auth_sec_len,
        });
    }

    let str_sum: usize = str_lens.iter().map(|(_, l)| *l as usize).sum();
    let payload_len = (FIXED_HEADER_LEN as u64)
        .checked_add(str_sum as u64)
        .and_then(|v| v.checked_add(exec_sec_len))
        .and_then(|v| v.checked_add(dev_sec_len))
        .and_then(|v| v.checked_add(auth_sec_len))
        .ok_or(CapsuleError::LengthOverflow)?;
    let total_len = payload_len
        .checked_add(TRAILER_LEN as u64)
        .ok_or(CapsuleError::LengthOverflow)?;

    let expected_total = usize::try_from(total_len).map_err(|_| CapsuleError::LengthOverflow)?;
    if bytes.len() != expected_total {
        return Err(CapsuleError::LengthMismatch {
            expected: expected_total,
            actual: bytes.len(),
        });
    }

    let payload_end = payload_len as usize;
    let payload = &bytes[..payload_end];
    let claimed_sha: [u8; 32] = bytes[payload_end..payload_end + 32].try_into().unwrap();
    let claimed_hmac: [u8; 32] = bytes[payload_end + 32..payload_end + 64].try_into().unwrap();

    let computed_sha: [u8; 32] = Sha256::digest(payload).into();
    if computed_sha != claimed_sha {
        return Err(CapsuleError::Sha256Mismatch);
    }

    let mut mac = HmacSha256::new_from_slice(hmac_key).expect("HMAC key accepts 32 bytes");
    mac.update(&computed_sha);
    mac.verify_slice(&claimed_hmac)
        .map_err(|_| CapsuleError::HmacMismatch)?;

    // Parse header string table.
    let mut cursor = FIXED_HEADER_LEN;
    let mut take_str = |field: &'static str, len: u32| -> Result<String, CapsuleError> {
        let end = cursor + (len as usize);
        let s = std::str::from_utf8(&bytes[cursor..end])
            .map_err(|_| CapsuleError::InvalidUtf8(field))?
            .to_string();
        cursor = end;
        Ok(s)
    };
    let capability_id = take_str("capability_id", capability_id_len)?;
    let parent_gen = take_str("parent_gen", parent_gen_len)?;
    let schema_id = take_str("schema_id", schema_id_len)?;
    let exec_op = take_str("exec_op", exec_op_len)?;
    let upd_op = take_str("upd_op", upd_op_len)?;
    let manifest_id = take_str("manifest_id", manifest_id_len)?;

    let exec_end = cursor + (exec_sec_len as usize);
    let dev_end = exec_end + (dev_sec_len as usize);
    let auth_end = dev_end + (auth_sec_len as usize);

    let execution: serde_json::Value =
        serde_json::from_slice(&bytes[cursor..exec_end]).map_err(|e| CapsuleError::InvalidJson {
            section: "EXECUTION",
            err: e.to_string(),
        })?;
    let development: serde_json::Value =
        serde_json::from_slice(&bytes[exec_end..dev_end]).map_err(|e| CapsuleError::InvalidJson {
            section: "DEVELOPMENT",
            err: e.to_string(),
        })?;
    let authority: AuthoritySection =
        serde_json::from_slice(&bytes[dev_end..auth_end]).map_err(|e| CapsuleError::InvalidJson {
            section: "AUTHORITY",
            err: e.to_string(),
        })?;

    validate_json_finite(&execution, "EXECUTION", "$")?;
    validate_json_finite(&development, "DEVELOPMENT", "$")?;

    if parent_gen != expected_parent_gen {
        return Err(CapsuleError::WrongParentGen {
            expected: expected_parent_gen.to_string(),
            actual: parent_gen,
        });
    }
    if authority.expected_parent_gen != expected_parent_gen {
        return Err(CapsuleError::WrongParentGen {
            expected: expected_parent_gen.to_string(),
            actual: authority.expected_parent_gen,
        });
    }
    if schema_id != expected_schema_id {
        return Err(CapsuleError::SchemaMismatch {
            expected: expected_schema_id.to_string(),
            actual: schema_id,
        });
    }
    if authority.generation_authority != REQUIRED_GENERATION_AUTHORITY {
        return Err(CapsuleError::InvalidAuthority(format!(
            "unexpected generation_authority `{}`",
            authority.generation_authority
        )));
    }

    Ok(VerifiedCapsule {
        header: CapsuleHeaderMeta {
            capability_id,
            parent_gen,
            schema_id,
            exec_op,
            upd_op,
            manifest_id,
            verification_scope,
        },
        execution,
        development,
        authority,
        payload_sha256: computed_sha,
        trusted_hmac_sha256: claimed_hmac,
    })
}

/// Atomically verify and apply a capsule to `target`; leaves `target` untouched if any check fails.
pub fn atomic_restore<T, F>(
    target: &mut T,
    bytes: &[u8],
    hmac_key: &[u8; 32],
    expected_parent_gen: &str,
    expected_schema_id: &str,
    applier: F,
) -> Result<VerifiedCapsule, CapsuleError>
where
    F: FnOnce(&mut T, &VerifiedCapsule) -> Result<(), CapsuleError>,
{
    let verified = verify_and_extract_sections(bytes, hmac_key, expected_parent_gen, expected_schema_id)?;
    applier(target, &verified)?;
    Ok(verified)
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

pub fn hex_decode_32(s: &str) -> Result<[u8; 32], String> {
    let s = s.trim();
    if s.len() != 64 {
        return Err(format!("expected 64 hex chars, got {}", s.len()));
    }
    let mut out = [0u8; 32];
    for i in 0..32 {
        out[i] = u8::from_str_radix(&s[i * 2..i * 2 + 2], 16)
            .map_err(|e| format!("invalid hex at byte {i}: {e}"))?;
    }
    Ok(out)
}
