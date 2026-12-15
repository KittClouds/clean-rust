//! Identifiers and declared resource limits (contract sections 4, 10).

use crate::error::{Class, Error};

pub const MAX_IDENT_BYTES: usize = 64;
pub const MAX_LITERAL_BYTES: usize = 256;
pub const MAX_ARITY: usize = 32;
pub const MAX_NODES: usize = 4096;
pub const MAX_DEPTH: usize = 128;
pub const MAX_BINDER_DEPTH: usize = 32;
pub const MAX_DOMAIN: usize = 4096;
pub const MAX_RESULTS: usize = 4096;
pub const MAX_CANONICAL_BYTES: usize = 65536;
pub const DEFAULT_BUDGET: u64 = 1_000_000;

/// Surface heads reserved for later kernels (contract section 8).
pub const RESERVED_HEADS: &[&str] = &[
    "event",
    "at",
    "during",
    "before",
    "after",
    "believes",
    "knows",
    "knows_answer",
    "reports",
    "possible",
    "necessary",
    "hypothesize",
    "add",
    "remove",
    "replace",
    "sequence",
    "let",
    "if",
    "request",
    "implies",
    "count",
    "causes",
    "permitted",
    "resolve",
    "property",
];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IdentProblem {
    /// Empty, or a character outside the identifier alphabet.
    Malformed,
    /// Longer than `MAX_IDENT_BYTES`.
    TooLong,
}

/// First byte in `[A-Za-z0-9_]`, the rest in `[A-Za-z0-9_.:-]`, 1 to 64 bytes.
pub fn identifier_problem(s: &str) -> Option<IdentProblem> {
    let b = s.as_bytes();
    let first_ok = b
        .first()
        .is_some_and(|c| c.is_ascii_alphanumeric() || *c == b'_');
    let rest_ok = b
        .iter()
        .skip(1)
        .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'_' | b'.' | b':' | b'-'));
    if !first_ok || !rest_ok {
        return Some(IdentProblem::Malformed);
    }
    if b.len() > MAX_IDENT_BYTES {
        return Some(IdentProblem::TooLong);
    }
    None
}

/// Identifier check for expressions and statements.
pub fn check_identifier(s: &str) -> Result<(), Error> {
    match identifier_problem(s) {
        None => Ok(()),
        Some(IdentProblem::Malformed) => {
            Err(Error::new(Class::InvalidExpression, "BAD_IDENTIFIER"))
        }
        Some(IdentProblem::TooLong) => Err(Error::new(Class::ResourceLimit, "IDENTIFIER")),
    }
}

/// Canonical non-negative decimal: `0`, or digits without a leading zero.
pub fn canonical_unsigned(text: &str) -> bool {
    !text.is_empty()
        && text.bytes().all(|b| b.is_ascii_digit())
        && (text == "0" || !text.starts_with('0'))
}

/// Trim ASCII whitespace from both ends (contract section 7, source identity).
pub fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c: char| c.is_ascii_whitespace())
}
