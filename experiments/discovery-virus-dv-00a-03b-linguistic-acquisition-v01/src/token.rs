//! Shared token representation.
//!
//! `#[repr(C)]` with a 32-bit sentence id: DV-00A explicitly forbids silent
//! truncation at the `u16` sentence boundary, and a library-scale instrument
//! may exceed 65,535 sentences. The instrument reports the actual size, align
//! and maximum sentence id so the deviation from the illustrative `u16` layout
//! is visible rather than silent.

use std::collections::HashMap;

use crate::normalize;

pub const SHAPE_UPPER_START: u8 = 1 << 0;
pub const SHAPE_ALL_UPPER: u8 = 1 << 1;
pub const SHAPE_HAS_DIGIT: u8 = 1 << 2;
pub const SHAPE_MIXED_CASE: u8 = 1 << 3;
pub const SHAPE_HAS_LOWER: u8 = 1 << 4;

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct TokenSpan {
    pub start_byte: u32,
    pub end_byte: u32,
    pub norm_id: u32,
    pub shape: u8,
    pub sentence_id: u32,
}

/// Stable vocabulary: registry and pattern tokens are assigned ids first, so
/// compiled pattern ids remain valid. Document-local unknown tokens receive
/// fresh, collision-safe ids at or above `base_len`.
///
/// The frozen base is shared by `Arc`, and per-scan interning goes into a small
/// overlay. `fork` is therefore O(1), which matters because the timed boundary
/// includes interning but must not include copying the whole base dictionary.
pub struct Vocab {
    base_map: std::sync::Arc<HashMap<String, u32>>,
    base_strings: std::sync::Arc<Vec<String>>,
    extra_map: HashMap<String, u32>,
    extra_strings: Vec<String>,
    base_len: u32,
}

impl Vocab {
    pub fn from_tokens<I: IntoIterator<Item = String>>(tokens: I) -> Self {
        let mut strings: Vec<String> = tokens.into_iter().filter(|s| !s.is_empty()).collect();
        strings.sort();
        strings.dedup();
        let map = strings
            .iter()
            .enumerate()
            .map(|(i, s)| (s.clone(), i as u32))
            .collect();
        let base_len = strings.len() as u32;
        Self {
            base_map: std::sync::Arc::new(map),
            base_strings: std::sync::Arc::new(strings),
            extra_map: HashMap::new(),
            extra_strings: Vec::new(),
            base_len,
        }
    }

    pub fn base_len(&self) -> u32 {
        self.base_len
    }

    pub fn len(&self) -> usize {
        self.base_strings.len() + self.extra_strings.len()
    }

    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }

    pub fn id(&self, token: &str) -> Option<u32> {
        self.base_map
            .get(token)
            .or_else(|| self.extra_map.get(token))
            .copied()
    }

    pub fn intern(&mut self, token: &str) -> u32 {
        if let Some(id) = self.id(token) {
            return id;
        }
        let id = self.len() as u32;
        self.extra_strings.push(token.to_string());
        self.extra_map.insert(token.to_string(), id);
        id
    }

    pub fn token(&self, id: u32) -> Option<&str> {
        let base = self.base_strings.len();
        if (id as usize) < base {
            self.base_strings.get(id as usize).map(|s| s.as_str())
        } else {
            self.extra_strings
                .get(id as usize - base)
                .map(|s| s.as_str())
        }
    }

    /// Deterministic, O(1) copy of the frozen base. A1 forks this inside the
    /// timed boundary so document-local interning never leaks across scans.
    pub fn fork(&self) -> Self {
        Self {
            base_map: std::sync::Arc::clone(&self.base_map),
            base_strings: std::sync::Arc::clone(&self.base_strings),
            extra_map: HashMap::new(),
            extra_strings: Vec::new(),
            base_len: self.base_len,
        }
    }

    /// Seal the current vocabulary as the frozen base. Corpus analysis interns
    /// while tokenizing, then seals; later document-local interning starts past
    /// this length, so compiled pattern ids stay valid.
    pub fn seal_base(&mut self) {
        if !self.extra_strings.is_empty() {
            let old_base = self.base_strings.len();
            let mut strings = (*self.base_strings).clone();
            strings.append(&mut self.extra_strings);
            let mut map = (*self.base_map).clone();
            for (index, text) in strings.iter().enumerate().skip(old_base) {
                map.insert(text.clone(), index as u32);
            }
            self.base_map = std::sync::Arc::new(map);
            self.base_strings = std::sync::Arc::new(strings);
            self.extra_map.clear();
        }
        self.base_len = self.base_strings.len() as u32;
    }
}

pub fn shape_flags(surface: &str) -> u8 {
    let mut flags = 0u8;
    let mut has_alpha = false;
    let mut has_upper = false;
    let mut has_lower = false;
    let mut first_alnum_upper: Option<bool> = None;
    for ch in surface.chars() {
        if ch.is_alphabetic() {
            has_alpha = true;
            if ch.is_uppercase() {
                has_upper = true;
            }
            if ch.is_lowercase() {
                has_lower = true;
            }
        }
        if first_alnum_upper.is_none() && ch.is_alphanumeric() {
            first_alnum_upper = Some(ch.is_uppercase());
        }
        if ch.is_ascii_digit() {
            flags |= SHAPE_HAS_DIGIT;
        }
    }
    if first_alnum_upper == Some(true) {
        flags |= SHAPE_UPPER_START;
    }
    if has_alpha && has_upper && !has_lower {
        flags |= SHAPE_ALL_UPPER;
    }
    if has_lower {
        flags |= SHAPE_HAS_LOWER;
    }
    if has_upper && has_lower {
        flags |= SHAPE_MIXED_CASE;
    }
    flags
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SentencePolicy {
    /// Inherited DV-00A V02 rule: `.!?` optionally followed by ASCII `"' ) ]` + whitespace/EOF, plus blank lines.
    V02Ascii,
    /// Extends closing wrapper handling to UTF-8 right curly quotes `”` (`\u{201D}`), `’` (`\u{2019}`), `»`, `›`.
    UnicodeClosingQuotes,
}

impl SentencePolicy {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::V02Ascii => "v02_ascii",
            Self::UnicodeClosingQuotes => "unicode_closing_quotes",
        }
    }
}

/// Deterministic sentence ranges over the original text using V02 default policy.
pub fn sentence_ranges(text: &str) -> Vec<(u32, u32)> {
    sentence_ranges_with_policy(text, SentencePolicy::V02Ascii)
}

/// Deterministic sentence ranges under an explicit boundary policy.
pub fn sentence_ranges_with_policy(text: &str, policy: SentencePolicy) -> Vec<(u32, u32)> {
    let bytes = text.as_bytes();
    let mut ranges = Vec::new();
    let mut start = 0usize;
    let mut i = 0usize;
    while i < bytes.len() {
        let b = bytes[i];
        if matches!(b, b'.' | b'!' | b'?') {
            let mut j = i + 1;
            while j < bytes.len() && matches!(bytes[j], b'.' | b'!' | b'?') {
                j += 1;
            }
            loop {
                if j >= bytes.len() {
                    break;
                }
                if matches!(bytes[j], b'"' | b'\'' | b')' | b']') {
                    j += 1;
                    continue;
                }
                if policy == SentencePolicy::UnicodeClosingQuotes {
                    if let Some(ch) = text.get(j..).and_then(|s| s.chars().next()) {
                        if matches!(ch, '\u{201D}' | '\u{2019}' | '\u{00BB}' | '\u{203A}') {
                            j += ch.len_utf8();
                            continue;
                        }
                    }
                }
                break;
            }
            if j >= bytes.len() || bytes[j].is_ascii_whitespace() {
                let end = j;
                if end > start {
                    ranges.push((start as u32, end as u32));
                }
                start = end;
                i = j;
                continue;
            }
        }
        if b == b'\n' {
            // Blank-line paragraph break (two or more newlines with optional CR/spaces/tabs).
            let mut j = i + 1;
            let mut newlines = 1usize;
            while j < bytes.len() && matches!(bytes[j], b'\n' | b'\r' | b' ' | b'\t') {
                if bytes[j] == b'\n' {
                    newlines += 1;
                }
                j += 1;
            }
            if newlines >= 2 || j >= bytes.len() {
                let end = i;
                if end > start {
                    ranges.push((start as u32, end as u32));
                }
                start = j;
                i = j;
                continue;
            }
        }
        i += 1;
    }
    if start < text.len() {
        ranges.push((start as u32, text.len() as u32));
    }
    ranges
}

/// Tokenize the canonical stream, mapping each token to exact source bytes.
pub fn tokenize(text: &str, vocab: &mut Vocab) -> (Vec<TokenSpan>, Vec<(u32, u32)>) {
    tokenize_with_policy(text, vocab, SentencePolicy::V02Ascii)
}

/// Tokenize under an explicit sentence-boundary policy.
pub fn tokenize_with_policy(
    text: &str,
    vocab: &mut Vocab,
    policy: SentencePolicy,
) -> (Vec<TokenSpan>, Vec<(u32, u32)>) {
    let (canon, offsets) = normalize::canonicalize(text);
    tokenize_canonical_with_policy(text, &canon, &offsets, vocab, policy)
}

/// Tokenize from a pre-canonicalized `(canon, offsets)` pair using V02 policy.
pub fn tokenize_canonical(
    text: &str,
    canon: &str,
    offsets: &[u32],
    vocab: &mut Vocab,
) -> (Vec<TokenSpan>, Vec<(u32, u32)>) {
    tokenize_canonical_with_policy(text, canon, offsets, vocab, SentencePolicy::V02Ascii)
}

/// Tokenize from a pre-canonicalized `(canon, offsets)` pair under an explicit policy.
pub fn tokenize_canonical_with_policy(
    text: &str,
    canon: &str,
    offsets: &[u32],
    vocab: &mut Vocab,
    policy: SentencePolicy,
) -> (Vec<TokenSpan>, Vec<(u32, u32)>) {
    let ranges = sentence_ranges_with_policy(text, policy);
    let mut tokens = Vec::with_capacity(canon.len() / 5 + 16);
    let bytes = canon.as_bytes();
    let mut i = 0usize;
    // Tokens are produced in source order, so the sentence cursor only moves
    // forward; no per-token binary search.
    let mut sentence_cursor = 0usize;
    while i < bytes.len() {
        while i < bytes.len() && bytes[i] == b' ' {
            i += 1;
        }
        if i >= bytes.len() {
            break;
        }
        let start = i;
        while i < bytes.len() && bytes[i] != b' ' {
            i += 1;
        }
        let end = i;
        let raw = &canon[start..end];
        let source_start = offsets[start];
        while sentence_cursor + 1 < ranges.len() && ranges[sentence_cursor + 1].0 <= source_start {
            sentence_cursor += 1;
        }
        let sentence_id = sentence_cursor as u32;
        let full_source_end = normalize::source_char_end(text, offsets[end - 1]);
        let sentence_final = ranges
            .get(sentence_id as usize)
            .is_some_and(|&(_, range_end)| range_end == full_source_end);
        // Sentence-final punctuation is not lexical identity and gold spans
        // exclude it, so terminal punctuation is stripped when the token ends
        // its sentence. The simple splitter (documented) uses the same rule.
        let mut identity_end = end;
        if sentence_final {
            while identity_end > start
                && matches!(canon.as_bytes()[identity_end - 1], b'.' | b'!' | b'?')
            {
                identity_end -= 1;
            }
        }
        let identity = if identity_end > start {
            &canon[start..identity_end]
        } else {
            raw
        };
        let source_end = if identity_end > start {
            normalize::source_char_end(text, offsets[identity_end - 1])
        } else {
            full_source_end
        };
        let norm_id = vocab.intern(identity);
        let surface = text
            .get(source_start as usize..source_end as usize)
            .unwrap_or(identity);
        let shape = shape_flags(surface);
        tokens.push(TokenSpan {
            start_byte: source_start,
            end_byte: source_end,
            norm_id,
            shape,
            sentence_id,
        });
    }
    (tokens, ranges)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn token_offsets_are_source_exact() {
        let text = "Dr. Mercer met Ki-jung.";
        let mut vocab = Vocab::from_tokens(Vec::new());
        let (tokens, _) = tokenize(text, &mut vocab);
        let surfaces: Vec<&str> = tokens
            .iter()
            .map(|t| &text[t.start_byte as usize..t.end_byte as usize])
            .collect();
        // The simple sentence splitter treats a token-final dot as a sentence
        // boundary, so the terminal punctuation is excluded from every span.
        assert_eq!(surfaces, ["Dr", "Mercer", "met", "Ki-jung"]);
    }

    #[test]
    fn sentence_ids_do_not_truncate() {
        let text = "One. Two. Three.";
        let mut vocab = Vocab::from_tokens(Vec::new());
        let (tokens, ranges) = tokenize(text, &mut vocab);
        assert_eq!(ranges.len(), 3);
        assert_eq!(tokens.last().unwrap().sentence_id, 2);
    }
}
