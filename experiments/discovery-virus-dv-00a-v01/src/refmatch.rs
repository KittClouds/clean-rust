//! Independent reference matchers for parity and replay.
//!
//! These are deliberately *not* the optimized implementations:
//! * surfaces are matched by direct byte comparison at each start position,
//!   choosing the longest surface there (no automaton, no CSR);
//! * patterns are matched by full recursive enumeration at every token start
//!   (no anchor selection, no index).
//!
//! If the optimized paths and these references agree on identical inputs and
//! inventories, the optimized compilation has not changed the language.

use crate::alex::{Hit, Lexicon, Resolution};
use crate::normalize::canonicalize;
use crate::pattern::{Candidate, Item, PatternSet};
use crate::token::TokenSpan;

pub struct Parity<T> {
    pub optimized: usize,
    pub reference: usize,
    pub mismatches: usize,
    pub examples: Vec<String>,
    pub optimized_hash: String,
    pub reference_hash: String,
    pub _marker: std::marker::PhantomData<T>,
}

fn hash_lines<T>(items: &[T], mut line: impl FnMut(&T) -> String) -> String {
    let mut canonical = String::new();
    for item in items {
        canonical.push_str(&line(item));
        canonical.push('\n');
    }
    crate::sha256::hex(&crate::sha256::digest(canonical.as_bytes()))
}

pub fn surface_hash(hits: &[Hit]) -> String {
    hash_lines(hits, |hit| {
        format!(
            "{}\t{}\t{}\t{}",
            hit.start,
            hit.end,
            hit.source.as_str(),
            match &hit.resolution {
                Resolution::Unique(id) => format!("u{id}"),
                Resolution::Ambiguous(ids) => format!(
                    "a{}",
                    ids.iter()
                        .map(|id| id.to_string())
                        .collect::<Vec<_>>()
                        .join(",")
                ),
            }
        )
    })
}

pub fn candidate_hash(candidates: &[Candidate]) -> String {
    hash_lines(candidates, |c| {
        format!(
            "{}\t{}\t{}\t{}",
            c.start_byte, c.end_byte, c.sentence_id, c.pattern_id
        )
    })
}

pub fn combined_hash(reconciled: &[crate::matcher_a1::ReconciledSpan]) -> String {
    hash_lines(reconciled, |r| {
        format!(
            "{}\t{}\t{}\t{}",
            r.start_byte, r.end_byte, r.lexical_hits, r.slot_candidates
        )
    })
}

/// Direct byte-comparison reference for A0, with the same boundary and
/// capitalization rules as the lexical reference.
pub fn reference_surface_hits(lexicon: &Lexicon, text: &str) -> Vec<Hit> {
    let (canon, offsets) = canonicalize(text);
    let bytes = canon.as_bytes();
    let mut out = Vec::new();
    let mut pos = 0usize;
    while pos < bytes.len() {
        let mut best: Option<(usize, usize)> = None;
        for index in 0..lexicon.surface_count() {
            let pattern = lexicon.surface_at(index).as_bytes();
            if pattern.is_empty() || !bytes[pos..].starts_with(pattern) {
                continue;
            }
            if best.is_none_or(|(len, _)| pattern.len() > len) {
                best = Some((pattern.len(), index));
            }
        }
        let Some((len, index)) = best else {
            pos += 1;
            continue;
        };
        let end = pos + len;
        let (_, resolution, source, needs_capital) = lexicon.surface_meta(index);
        let source_start = offsets[pos];
        let source_end = crate::normalize::source_char_end(text, offsets[end - 1]);
        let left_ok = pos == 0 || bytes[pos - 1] == b' ';
        let right_ok = reference_right_boundary(bytes, end);
        let capital_ok = !needs_capital
            || text[source_start as usize..]
                .chars()
                .next()
                .is_some_and(char::is_uppercase);
        if left_ok && right_ok && capital_ok {
            out.push(Hit {
                start: source_start,
                end: source_end,
                resolution: resolution.clone(),
                source,
            });
        }
        // Reference advances past the selected surface exactly as the
        // leftmost-longest contract does.
        pos = end;
    }
    out
}

fn reference_right_boundary(bytes: &[u8], end: usize) -> bool {
    match bytes.get(end) {
        None | Some(b' ') => true,
        Some(b'.') => matches!(bytes.get(end + 1), None | Some(b' ')),
        Some(b'\'') => match bytes.get(end + 1) {
            None | Some(b' ') => true,
            Some(b's') => matches!(bytes.get(end + 2), None | Some(b' ') | Some(b'.')),
            _ => false,
        },
        _ => false,
    }
}

/// Full enumeration for A1: every token start, every pattern, recursive slots.
pub fn reference_candidates(pset: &PatternSet, tokens: &[TokenSpan]) -> Vec<Candidate> {
    let mut out = Vec::new();
    for start in 0..tokens.len() {
        for pattern in &pset.patterns {
            let mut ends = Vec::new();
            reference_match(&pattern.items, 0, start, tokens, &mut ends);
            for end in ends {
                if end <= start || end > tokens.len() {
                    continue;
                }
                if tokens[start].sentence_id != tokens[end - 1].sentence_id {
                    continue;
                }
                out.push(Candidate {
                    start_byte: tokens[start].start_byte,
                    end_byte: tokens[end - 1].end_byte,
                    sentence_id: tokens[start].sentence_id,
                    pattern_id: pattern.id,
                });
            }
        }
    }
    out.sort_unstable();
    out.dedup();
    out
}

fn reference_match(
    items: &[Item],
    item_pos: usize,
    token_pos: usize,
    tokens: &[TokenSpan],
    ends: &mut Vec<usize>,
) {
    if item_pos == items.len() {
        ends.push(token_pos);
        return;
    }
    match items[item_pos] {
        Item::Literal(id) => {
            if token_pos < tokens.len() && tokens[token_pos].norm_id == id {
                reference_match(items, item_pos + 1, token_pos + 1, tokens, ends);
            }
        }
        Item::Slot { min, max } => {
            for len in min..=max {
                let len = len as usize;
                if token_pos + len <= tokens.len() {
                    reference_match(items, item_pos + 1, token_pos + len, tokens, ends);
                }
            }
        }
    }
}

pub fn surface_parity(lexicon: &Lexicon, text: &str) -> Parity<Hit> {
    let optimized = lexicon.scan(text);
    let reference = reference_surface_hits(lexicon, text);
    let mut mismatches = 0;
    let mut examples = Vec::new();
    let limit = optimized.len().max(reference.len());
    for index in 0..limit {
        let a = optimized.get(index);
        let b = reference.get(index);
        let same = match (a, b) {
            (Some(a), Some(b)) => {
                a.start == b.start
                    && a.end == b.end
                    && a.source == b.source
                    && a.resolution == b.resolution
            }
            _ => false,
        };
        if !same {
            mismatches += 1;
            if examples.len() < 5 {
                examples.push(format!(
                    "index {index}: optimized={:?} reference={:?}",
                    a.map(|h| (h.start, h.end, h.source.as_str())),
                    b.map(|h| (h.start, h.end, h.source.as_str()))
                ));
            }
        }
    }
    Parity {
        optimized: optimized.len(),
        reference: reference.len(),
        mismatches,
        examples,
        optimized_hash: surface_hash(&optimized),
        reference_hash: surface_hash(&reference),
        _marker: std::marker::PhantomData,
    }
}

pub fn candidate_parity(
    pset: &PatternSet,
    tokens: &[TokenSpan],
    optimized: &[Candidate],
) -> Parity<Candidate> {
    let reference = reference_candidates(pset, tokens);
    let mismatches = optimized
        .iter()
        .zip(reference.iter())
        .filter(|(a, b)| a != b)
        .count()
        + optimized.len().abs_diff(reference.len());
    let mut examples = Vec::new();
    for index in 0..optimized.len().max(reference.len()) {
        if optimized.get(index) != reference.get(index) && examples.len() < 5 {
            examples.push(format!(
                "index {index}: optimized={:?} reference={:?}",
                optimized.get(index),
                reference.get(index)
            ));
        }
    }
    Parity {
        optimized: optimized.len(),
        reference: reference.len(),
        mismatches,
        examples,
        optimized_hash: candidate_hash(optimized),
        reference_hash: candidate_hash(&reference),
        _marker: std::marker::PhantomData,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::alex::{EntityKind, Entry};
    use crate::pattern::{build_pattern, PatternSet};
    use crate::token::Vocab;

    #[test]
    fn surface_reference_matches_optimized() {
        let lexicon = Lexicon::build(&[Entry {
            id: 1,
            label: "Ryan".into(),
            aliases: vec!["Quicksave".into()],
            kind: EntityKind::Character,
        }])
        .unwrap();
        let text = "Quicksave waved. Ryan\u{2019}s grin widened.";
        let parity = surface_parity(&lexicon, text);
        assert_eq!(parity.mismatches, 0, "{:?}", parity.examples);
        assert_eq!(parity.optimized, 2);
    }

    #[test]
    fn candidate_reference_matches_optimized() {
        let mut vocab = Vocab::from_tokens(
            ["house", "of", "vale", "the", "old"]
                .iter()
                .map(|s| s.to_string()),
        );
        let mut freq = std::collections::HashMap::new();
        for id in 0..vocab.len() as u32 {
            freq.insert(id, 10);
        }
        let pattern =
            build_pattern(0, "house *{1..2} vale", "fixture", None, &|t| vocab.id(t)).unwrap();
        let pset = PatternSet::compile(vec![pattern], &freq, vocab.len() as u32);
        let text = "the house of the old vale and house of vale";
        let output = crate::matcher_a1::scan_text(&pset, &vocab, text).unwrap();
        let parity = candidate_parity(&pset, &output.tokens, &output.candidates);
        assert_eq!(parity.mismatches, 0, "{:?}", parity.examples);
        let _ = &mut vocab;
    }
}
