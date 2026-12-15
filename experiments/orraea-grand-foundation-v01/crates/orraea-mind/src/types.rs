use std::time::{SystemTime, UNIX_EPOCH};

use orraea_foundation::DatabaseError;
use orraea_recall::RecallError;
use sha2::{Digest, Sha256};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum MindError {
    #[error("foundation error: {0}")]
    Foundation(#[from] DatabaseError),
    #[error("recall error: {0}")]
    Recall(#[from] RecallError),
    #[error("invalid living mind input: {0}")]
    InvalidInput(String),
    #[error("justification dependency cycle detected: {0}")]
    JustificationCycle(String),
    #[error("capability or maintenance operation denied: {0}")]
    Unauthorized(String),
    #[error("stale dependency or CAS mismatch: {0}")]
    StaleConflict(String),
    #[error("requested capability unavailable or incompatible: {0}")]
    CapabilityUnavailable(String),
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut out = String::with_capacity(64);
    for b in digest {
        use std::fmt::Write;
        let _ = write!(&mut out, "{b:02x}");
    }
    out
}

pub fn now_unix_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}
