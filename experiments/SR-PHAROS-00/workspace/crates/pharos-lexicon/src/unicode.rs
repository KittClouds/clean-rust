//! Normalization, coordinate mapping, boundary checks, and generalized surface admission (PH-03C).
//!
//! Preserves exact byte-for-byte parity with `dragonfly-alex` for `NormalizationPolicy::AlexV1`,
//! and provides `NormalizationPolicy::UnicodeV3` (scalar `char::to_lowercase()` for Unicode
//! alphanumeric characters, non-leading combining diacritical mark preservation, typographic
//! joiner normalization, and an exact ASCII fast path).

use crate::profile::{BoundaryPolicy, NormalizationPolicy};
use dragonfly_alex::{
    canonicalize_with_offsets as alex_canonicalize_with_offsets, is_stop_word, normalize_raw,
    EntityKind, Refusal, MAX_SURFACE_BYTES, TOK_SEP,
};

pub(crate) const STACK_CANON_CAP: usize = 4096;

/// Lookup table for pure-ASCII canonicalization matching `dragonfly_alex::canonicalize_with_offsets`
/// byte-for-byte. Entry value `0` means separator/whitespace; any non-zero value is the exact
/// emitted ASCII byte (lowercase alphanumeric or ASCII joiner).
const ASCII_CANON: [u8; 128] = {
    let mut table = [0u8; 128];
    let mut i = 0usize;
    while i < 128 {
        let b = i as u8;
        let out = if b.is_ascii_uppercase() {
            b + 32
        } else if b.is_ascii_lowercase()
            || b.is_ascii_digit()
            || matches!(b, b'\'' | b'-' | b'.' | b'_' | b'/' | b'#' | b'&')
        {
            b
        } else {
            0
        };
        table[i] = out;
        i += 1;
    }
    table
};

/// Fast stack-buffered ASCII canonicalization with `u32` offsets. Valid for BOTH `AlexV1` and
/// `UnicodeV3` whenever the input is pure ASCII (`<= 4096` bytes). Returns `None` if any
/// non-ASCII byte is seen or `bytes.len() > STACK_CANON_CAP`.
#[inline]
pub(crate) fn canonicalize_ascii_stack(
    bytes: &[u8],
    out: &mut [u8; STACK_CANON_CAP],
    offsets: &mut [u32; STACK_CANON_CAP + 1],
) -> Option<usize> {
    if bytes.len() > STACK_CANON_CAP {
        return None;
    }
    let mut len = 0usize;
    let mut last_was_space = true;
    for (idx, &b) in bytes.iter().enumerate() {
        if b >= 0x80 {
            return None;
        }
        let mapped = ASCII_CANON[b as usize];
        if mapped != 0 {
            out[len] = mapped;
            offsets[len] = idx as u32;
            len += 1;
            last_was_space = false;
        } else if !last_was_space {
            out[len] = b' ';
            offsets[len] = idx as u32;
            len += 1;
            last_was_space = true;
        }
    }
    if last_was_space && len > 0 {
        len -= 1;
    }
    offsets[len] = bytes.len() as u32;
    Some(len)
}

#[inline]
fn is_ascii_joiner_char(ch: char) -> bool {
    matches!(ch, '\'' | '-' | '.' | '_' | '/' | '#' | '&' | '\u{00B7}')
}

#[inline]
fn is_combining_mark(ch: char) -> bool {
    let cp = ch as u32;
    matches!(
        cp,
        0x0300..=0x036F
            | 0x1AB0..=0x1AFF
            | 0x1DC0..=0x1DFF
            | 0x20D0..=0x20FF
            | 0xFE20..=0xFE2F
    )
}

#[inline]
fn map_typographic(ch: char) -> char {
    match ch {
        '\u{2019}' | '\u{2018}' => '\'',
        '\u{2013}' | '\u{2014}' => '-',
        _ => ch,
    }
}

/// Unicode-preserving canonicalization (`pharos-unicode-v3`) with exact original byte offsets.
///
/// - Pure ASCII takes the identical lookup-table fast path.
/// - Non-ASCII `char::is_alphanumeric()` maps through scalar `char::to_lowercase()` (recording
///   the source byte offset for each emitted UTF-8 byte, including multi-scalar lowercase like `İ`).
/// - Non-leading combining diacritical marks (`U+0300..=U+036F`, etc.) are preserved inline.
/// - Typographic quotes (`\u{2018}`, `\u{2019}`), dashes (`\u{2013}`, `\u{2014}`), and `\u{00B7}`
///   map identically to `AlexV1`.
/// - All other separators collapse to single ASCII spaces; leading/trailing spaces are stripped.
pub fn canonicalize_unicode_v3_with_offsets(text: &str) -> (String, Vec<usize>) {
    let bytes = text.as_bytes();
    let mut output: Vec<u8> = Vec::with_capacity(bytes.len());
    let mut offsets: Vec<usize> = Vec::with_capacity(bytes.len() + 1);
    let mut last_was_space = true;

    for (idx, &b) in bytes.iter().enumerate() {
        if b >= 0x80 {
            // Switch cleanly to Unicode scalar traversal starting at `idx`.
            let mut tmp = [0u8; 4];
            for (rel_off, raw_ch) in text[idx..].char_indices() {
                let byte_offset = idx + rel_off;
                let ch = map_typographic(raw_ch);
                if ch.is_ascii() {
                    let mapped = ASCII_CANON[ch as usize];
                    if mapped != 0 {
                        output.push(mapped);
                        offsets.push(byte_offset);
                        last_was_space = false;
                    } else if !last_was_space {
                        output.push(b' ');
                        offsets.push(byte_offset);
                        last_was_space = true;
                    }
                } else if ch.is_alphanumeric() {
                    for lc in ch.to_lowercase() {
                        let encoded = lc.encode_utf8(&mut tmp);
                        output.extend_from_slice(encoded.as_bytes());
                        for _ in 0..encoded.len() {
                            offsets.push(byte_offset);
                        }
                    }
                    last_was_space = false;
                } else if is_ascii_joiner_char(ch) || (is_combining_mark(ch) && !last_was_space) {
                    let encoded = ch.encode_utf8(&mut tmp);
                    output.extend_from_slice(encoded.as_bytes());
                    for _ in 0..encoded.len() {
                        offsets.push(byte_offset);
                    }
                    last_was_space = false;
                } else if !last_was_space {
                    output.push(b' ');
                    offsets.push(byte_offset);
                    last_was_space = true;
                }
            }
            if last_was_space && !output.is_empty() {
                output.pop();
                offsets.pop();
            }
            offsets.push(bytes.len());
            let canonical =
                String::from_utf8(output).expect("Unicode V3 canonical output is valid UTF-8");
            return (canonical, offsets);
        }
        let mapped = ASCII_CANON[b as usize];
        if mapped != 0 {
            output.push(mapped);
            offsets.push(idx);
            last_was_space = false;
        } else if !last_was_space {
            output.push(b' ');
            offsets.push(idx);
            last_was_space = true;
        }
    }

    if last_was_space && !output.is_empty() {
        output.pop();
        offsets.pop();
    }
    offsets.push(bytes.len());
    let canonical = String::from_utf8(output).expect("ASCII canonical output is valid UTF-8");
    (canonical, offsets)
}

/// Fast path for `AlexV1` canonicalization with offsets.
pub(crate) fn canonicalize_alex_v1_with_offsets_fast(text: &str) -> (String, Vec<usize>) {
    let bytes = text.as_bytes();
    let mut output: Vec<u8> = Vec::with_capacity(bytes.len());
    let mut offsets: Vec<usize> = Vec::with_capacity(bytes.len() + 1);
    let mut last_was_space = true;

    for (idx, &b) in bytes.iter().enumerate() {
        if b >= 0x80 {
            return alex_canonicalize_with_offsets(text);
        }
        let mapped = ASCII_CANON[b as usize];
        if mapped != 0 {
            output.push(mapped);
            offsets.push(idx);
            last_was_space = false;
        } else if !last_was_space {
            output.push(b' ');
            offsets.push(idx);
            last_was_space = true;
        }
    }

    if last_was_space && !output.is_empty() {
        output.pop();
        offsets.pop();
    }
    offsets.push(bytes.len());
    let canonical = String::from_utf8(output).expect("ASCII canonical output is valid UTF-8");
    (canonical, offsets)
}

/// Canonicalizes `text` with original source offsets under `policy`.
#[inline]
pub(crate) fn canonicalize_with_offsets_for_policy(
    text: &str,
    policy: NormalizationPolicy,
) -> (String, Vec<usize>) {
    match policy {
        NormalizationPolicy::AlexV1 => canonicalize_alex_v1_with_offsets_fast(text),
        NormalizationPolicy::UnicodeV3 => canonicalize_unicode_v3_with_offsets(text),
    }
}

/// Fast normalization without offset allocation under `policy`.
pub(crate) fn normalize_raw_for_policy(text: &str, policy: NormalizationPolicy) -> String {
    let bytes = text.as_bytes();
    let mut output: Vec<u8> = Vec::with_capacity(bytes.len());
    let mut last_was_space = true;

    for &b in bytes {
        if b >= 0x80 {
            return match policy {
                NormalizationPolicy::AlexV1 => normalize_raw(text),
                NormalizationPolicy::UnicodeV3 => canonicalize_unicode_v3_with_offsets(text).0,
            };
        }
        let mapped = ASCII_CANON[b as usize];
        if mapped != 0 {
            output.push(mapped);
            last_was_space = false;
        } else if !last_was_space {
            output.push(b' ');
            last_was_space = true;
        }
    }

    if last_was_space && !output.is_empty() {
        output.pop();
    }
    String::from_utf8(output).expect("ASCII canonical output is valid UTF-8")
}

#[inline]
pub(crate) fn is_joiner_byte(byte: u8) -> bool {
    matches!(byte, b'\'' | b'-' | b'.' | b'_' | b'/' | b'#' | b'&')
}

#[inline]
fn char_before(canonical: &[u8], idx: usize) -> Option<char> {
    if idx == 0 {
        return None;
    }
    let b = canonical[idx - 1];
    if b < 0x80 {
        return Some(char::from(b));
    }
    let mut start = idx - 1;
    while start > 0 && (canonical[start] & 0xC0) == 0x80 {
        start -= 1;
    }
    core::str::from_utf8(&canonical[start..idx])
        .ok()
        .and_then(|s| s.chars().next())
}

#[inline]
fn char_at(canonical: &[u8], idx: usize) -> Option<char> {
    let &b = canonical.get(idx)?;
    if b < 0x80 {
        return Some(char::from(b));
    }
    let rest = &canonical[idx..canonical.len().min(idx + 4)];
    let s = core::str::from_utf8(rest)
        .ok()
        .or_else(|| core::str::from_utf8(&canonical[idx..]).ok())?;
    s.chars().next()
}

/// Evaluates word-boundary eligibility on canonical bytes under `policy`.
#[inline(always)]
pub(crate) fn boundary_ok(
    canonical: &[u8],
    start: usize,
    end: usize,
    policy: BoundaryPolicy,
) -> bool {
    match policy {
        BoundaryPolicy::None => true,
        BoundaryPolicy::TokenBoundary => {
            let before = if start == 0 {
                None
            } else {
                canonical.get(start - 1).copied()
            };
            let after = canonical.get(end).copied();
            !before.is_some_and(|x| x.is_ascii_alphanumeric())
                && !after.is_some_and(|x| x.is_ascii_alphanumeric())
        }
        BoundaryPolicy::StrictWord => {
            let before = if start == 0 {
                None
            } else {
                canonical.get(start - 1).copied()
            };
            let after = canonical.get(end).copied();
            let blocks =
                |b: Option<u8>| b.is_some_and(|x| x.is_ascii_alphanumeric() || is_joiner_byte(x));
            !blocks(before) && !blocks(after)
        }
        BoundaryPolicy::UnicodeWord => {
            let before_ok = if start == 0 {
                true
            } else {
                let b = canonical[start - 1];
                if b < 0x80 {
                    !b.is_ascii_alphanumeric()
                } else {
                    !char_before(canonical, start)
                        .is_some_and(|ch| ch.is_alphanumeric() || is_combining_mark(ch))
                }
            };
            if !before_ok {
                return false;
            }
            match canonical.get(end).copied() {
                None => true,
                Some(b) if b < 0x80 => !b.is_ascii_alphanumeric(),
                Some(_) => !char_at(canonical, end)
                    .is_some_and(|ch| ch.is_alphanumeric() || is_combining_mark(ch)),
            }
        }
        BoundaryPolicy::UnicodeStrictWord => {
            let blocks = |c: Option<char>| {
                c.is_some_and(|ch| {
                    ch.is_alphanumeric() || is_combining_mark(ch) || is_ascii_joiner_char(ch)
                })
            };
            !blocks(char_before(canonical, start)) && !blocks(char_at(canonical, end))
        }
    }
}

/// Whether an admitted literal surface is also eligible for bounded phrase/anchor views.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PhraseEligibility {
    Admitted { phrase_key: String },
    ExcludedOverTokenBound { tokens: usize, limit: usize },
}

/// Result of Pharos-owned generalized literal admission (`LexicalProfile::v3()`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct GeneralizedAdmitted {
    pub pattern: Vec<u8>,
    pub meaningful_tokens: usize,
    pub phrase: PhraseEligibility,
}

/// Admits any literal surface up to `key_bytes` (default 256) with at least one non-stopword
/// meaningful token, independent of the phrase-view token cap.
pub fn admit_generalized_surface(
    surface: &str,
    norm: NormalizationPolicy,
    key_bytes: usize,
    phrase_token_limit: usize,
) -> Result<GeneralizedAdmitted, Refusal> {
    let normalized = normalize_raw_for_policy(surface, norm);
    if normalized.is_empty() {
        return Err(Refusal::Empty);
    }
    if normalized.len() > key_bytes.min(MAX_SURFACE_BYTES) {
        return Err(Refusal::TooLong {
            bytes: normalized.len(),
        });
    }
    let meaningful: Vec<&str> = normalized
        .split_whitespace()
        .filter(|token| !token.is_empty() && !is_stop_word(token))
        .collect();
    if meaningful.is_empty() {
        return Err(Refusal::NoMeaningfulToken);
    }
    let meaningful_tokens = meaningful.len();
    let phrase = if meaningful_tokens <= phrase_token_limit {
        let mut key = String::with_capacity(normalized.len());
        for (idx, tok) in meaningful.iter().enumerate() {
            if idx > 0 {
                key.push(TOK_SEP);
            }
            key.push_str(tok);
        }
        PhraseEligibility::Admitted { phrase_key: key }
    } else {
        PhraseEligibility::ExcludedOverTokenBound {
            tokens: meaningful_tokens,
            limit: phrase_token_limit,
        }
    };
    Ok(GeneralizedAdmitted {
        pattern: normalized.into_bytes(),
        meaningful_tokens,
        phrase,
    })
}

/// Auto-alias generation matching `dragonfly_alex::generate_auto_aliases` rules over
/// `NormalizationPolicy::UnicodeV3` tokens.
pub fn generate_auto_aliases_for_policy(
    label: &str,
    kind: Option<EntityKind>,
    norm: NormalizationPolicy,
) -> Vec<String> {
    if norm == NormalizationPolicy::AlexV1 {
        return dragonfly_alex::generate_auto_aliases(label, kind);
    }
    let kind = kind.unwrap_or(EntityKind::Other);
    let normalized = normalize_raw_for_policy(label, norm);
    let tokens: Vec<&str> = normalized
        .split_whitespace()
        .filter(|token| !token.is_empty() && !is_stop_word(token))
        .collect();
    if tokens.len() <= 1 {
        return Vec::new();
    }

    let first = tokens[0];
    let last = tokens[tokens.len() - 1];
    let mut aliases = Vec::new();

    if matches!(kind, EntityKind::Character | EntityKind::Npc) {
        if last.len() >= 3 {
            aliases.push(last.to_owned());
        }
        if tokens.len() >= 3 && first != last {
            aliases.push(format!("{first} {last}"));
        }
        if first.len() >= 4 && first != last {
            aliases.push(first.to_owned());
        }
    }

    if matches!(kind, EntityKind::Faction | EntityKind::Organization) {
        let acronym: String = tokens
            .iter()
            .filter_map(|token| token.chars().next())
            .collect();
        let acronym_scalars = acronym.chars().count();
        if (2..=5).contains(&acronym_scalars) {
            aliases.push(acronym);
        }
        if last.len() >= 4 {
            aliases.push(last.to_owned());
        }
    }

    if matches!(kind, EntityKind::Location) && first.len() >= 4 {
        aliases.push(first.to_owned());
    }

    aliases.sort();
    aliases.dedup();
    aliases
}
