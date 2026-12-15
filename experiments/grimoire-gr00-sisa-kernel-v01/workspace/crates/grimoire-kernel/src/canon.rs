//! Canonical digests. Contract: `GR00-CANONICALIZATION-CONTRACT-V01.md` section 4.

use sha2::{Digest, Sha256};

pub const FORMULA_DOMAIN: &str = "grimoire.formula.v1\n";

/// Lowercase hex SHA-256.
pub fn sha256_hex(bytes: &[u8]) -> String {
    Sha256::digest(bytes)
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

/// `SHA-256("grimoire.formula.v1\n" || canonical)`.
pub fn formula_digest(canonical: &str) -> String {
    let mut bytes = Vec::with_capacity(FORMULA_DOMAIN.len() + canonical.len());
    bytes.extend_from_slice(FORMULA_DOMAIN.as_bytes());
    bytes.extend_from_slice(canonical.as_bytes());
    sha256_hex(&bytes)
}
