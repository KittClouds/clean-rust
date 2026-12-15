//! K0 types and literals (contract sections 1 and 2). No implicit coercion exists.

use crate::error::{Class, Error};
use crate::ident::{canonical_unsigned, MAX_LITERAL_BYTES};

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Type {
    Entity,
    Bool,
    I64,
    U64,
    Str,
}

impl Type {
    pub const fn name(self) -> &'static str {
        match self {
            Type::Entity => "entity",
            Type::Bool => "bool",
            Type::I64 => "i64",
            Type::U64 => "u64",
            Type::Str => "str",
        }
    }

    pub fn parse(s: &str) -> Option<Type> {
        Some(match s {
            "entity" => Type::Entity,
            "bool" => Type::Bool,
            "i64" => Type::I64,
            "u64" => Type::U64,
            "str" => Type::Str,
            _ => return None,
        })
    }
}

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub enum Literal {
    Bool(bool),
    I64(i64),
    U64(u64),
    /// UTF-8 text, possibly empty, at most `MAX_LITERAL_BYTES` bytes. The empty string is a valid
    /// value (GR-00 hardening amendment 02, section 1: canonical payload `empty`).
    Str(String),
}

impl Literal {
    pub fn ty(&self) -> Type {
        match self {
            Literal::Bool(_) => Type::Bool,
            Literal::I64(_) => Type::I64,
            Literal::U64(_) => Type::U64,
            Literal::Str(_) => Type::Str,
        }
    }

    /// Canonical literal encoding (contract section 6).
    pub fn canonical(&self) -> String {
        match self {
            Literal::Bool(b) => format!("(value bool {})", if *b { "true" } else { "false" }),
            Literal::I64(n) => format!("(value i64 {n})"),
            Literal::U64(n) => format!("(value u64 {n})"),
            Literal::Str(s) => format!("(value str {})", str_payload(s)),
        }
    }

    /// Fixture member token form: `bool:true`, `i64:-5`, `u64:7`, `str:<hex>` or `str:empty`.
    pub fn token(&self) -> String {
        match self {
            Literal::Bool(b) => format!("bool:{}", if *b { "true" } else { "false" }),
            Literal::I64(n) => format!("i64:{n}"),
            Literal::U64(n) => format!("u64:{n}"),
            Literal::Str(s) => format!("str:{}", str_payload(s)),
        }
    }

    /// Parse a literal from its kind and textual value. Errors are `InvalidExpression(BAD_LITERAL)`
    /// or `ResourceLimit(LITERAL)`.
    pub fn parse(kind: &str, text: &str) -> Result<Literal, Error> {
        let bad = || Error::new(Class::InvalidExpression, "BAD_LITERAL");
        match kind {
            "bool" => match text {
                "true" => Ok(Literal::Bool(true)),
                "false" => Ok(Literal::Bool(false)),
                _ => Err(bad()),
            },
            "i64" => {
                if !canonical_signed(text) {
                    return Err(bad());
                }
                text.parse::<i64>().map(Literal::I64).map_err(|_| bad())
            }
            "u64" => {
                if !canonical_unsigned(text) {
                    return Err(bad());
                }
                text.parse::<u64>().map(Literal::U64).map_err(|_| bad())
            }
            "str" => {
                if text == EMPTY_STR_PAYLOAD {
                    return Ok(Literal::Str(String::new()));
                }
                let bytes = hex_decode(text).ok_or_else(bad)?;
                if bytes.len() > MAX_LITERAL_BYTES {
                    return Err(Error::new(Class::ResourceLimit, "LITERAL"));
                }
                String::from_utf8(bytes)
                    .map(Literal::Str)
                    .map_err(|_| Error::new(Class::InvalidExpression, "BAD_UTF8"))
            }
            _ => Err(bad()),
        }
    }
}

/// Canonical signed decimal: optional single leading `-` on a canonical non-zero magnitude,
/// or `0` alone. `-0` is rejected.
fn canonical_signed(text: &str) -> bool {
    match text.strip_prefix('-') {
        Some(mag) => canonical_unsigned(mag) && mag != "0",
        None => canonical_unsigned(text),
    }
}

/// Canonical payload for the empty string (grammar `grimoire.canonical.v3`). It is not hexadecimal,
/// so it cannot collide with any non-empty string's payload.
pub const EMPTY_STR_PAYLOAD: &str = "empty";

/// Payload of a `str` literal: `empty` for the zero-byte string, otherwise lowercase hex.
fn str_payload(s: &str) -> String {
    if s.is_empty() {
        EMPTY_STR_PAYLOAD.to_string()
    } else {
        hex_encode(s.as_bytes())
    }
}

pub fn hex_encode(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        out.push_str(&format!("{b:02x}"));
    }
    out
}

/// Lowercase hex only, even length, at least one byte.
pub fn hex_decode(text: &str) -> Option<Vec<u8>> {
    if text.is_empty() || !text.len().is_multiple_of(2) {
        return None;
    }
    if !text
        .bytes()
        .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    {
        return None;
    }
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len() / 2);
    for pair in bytes.chunks(2) {
        let hi = nibble(pair[0])?;
        let lo = nibble(pair[1])?;
        out.push(hi * 16 + lo);
    }
    Some(out)
}

fn nibble(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        _ => None,
    }
}
