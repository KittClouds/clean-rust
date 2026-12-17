//! A1: compiled variable-slot recognition over one shared token pass.
//!
//! Properties the instrument must actually demonstrate, not assume:
//! - one tokenization/normalization pass per scan, shared by all patterns;
//! - Unicode-safe original-source byte offsets on every candidate;
//! - normalized lexical identities and orthographic flags per token;
//! - sentence boundaries represented and respected (no cross-sentence match);
//! - flat rare-anchor CSR indexing (no per-token pattern scan);
//! - bounded slot alternatives (no backtracking, no exhaustive fallback);
//! - capitalization is recorded, never used as an admission gate;
//! - overlapping hypotheses are preserved; only exact duplicates collapse.

use crate::alex::{Hit, Lexicon, ScanStats};
use crate::pattern::{Candidate, Item, MatchStats, PatternSet};
use crate::token::{TokenSpan, Vocab};

/// Unified materialized hypothesis produced by `A1_COMBINED`, reconciling
/// `A0` Alex-equivalent lexical hits and `A1` variable-slot candidates on exact
/// source byte spans without discarding overlapping hypotheses.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ReconciledSpan {
    pub start_byte: u32,
    pub end_byte: u32,
    pub lexical_hits: u32,
    pub slot_candidates: u32,
}

pub struct CombinedOutput {
    pub hits: Vec<Hit>,
    pub a0_stats: ScanStats,
    pub candidates: Vec<Candidate>,
    pub a1_stats: MatchStats,
    pub per_pattern: Vec<u32>,
    pub reconciled: Vec<ReconciledSpan>,
    pub tokens: Vec<TokenSpan>,
    pub sentences: Vec<(u32, u32)>,
    pub vocab_len: u32,
}

pub struct A1Output {
    pub candidates: Vec<Candidate>,
    pub stats: MatchStats,
    /// Unique candidates attributed to each pattern id.
    pub per_pattern: Vec<u32>,
    pub tokens: Vec<TokenSpan>,
    pub sentences: Vec<(u32, u32)>,
    pub vocab_len: u32,
}

/// Full timed boundary: raw UTF-8 `text` in, materialized candidates out.
///
/// `base` is the frozen pattern vocabulary. It is forked inside the timed
/// boundary so no input-derived interning state survives between scans.
pub fn scan_text(pset: &PatternSet, base: &Vocab, text: &str) -> Result<A1Output, String> {
    // Validate UTF-8 exactly as received. `&str` guarantees validity already,
    // but the bench receives bytes and calls `from_utf8` before this point;
    // this check keeps the contract explicit for library callers.
    if std::str::from_utf8(text.as_bytes()).is_err() {
        return Err("input is not valid UTF-8".to_string());
    }
    let mut vocab = base.fork();
    let (tokens, sentences) = crate::token::tokenize(text, &mut vocab);
    let mut stats = MatchStats {
        tokens: tokens.len() as u64,
        sentences: sentences.len() as u64,
        ..MatchStats::default()
    };
    let mut candidates = Vec::new();
    run(pset, &tokens, &mut candidates, &mut stats);
    let mut per_pattern = vec![0u32; pset.len()];
    for candidate in &candidates {
        per_pattern[candidate.pattern_id as usize] += 1;
    }
    Ok(A1Output {
        candidates,
        stats,
        per_pattern,
        tokens,
        sentences,
        vocab_len: vocab.len() as u32,
    })
}

/// Full `A1_COMBINED` timed boundary: raw UTF-8 `text` in -> single shared
/// canonicalization pass -> `A0` lexical recognition + `A1` shared tokenization
/// + `A1` CSR variable-slot matching -> deduplicated, reconciled output.
pub fn scan_combined(
    lexicon: &Lexicon,
    pset: &PatternSet,
    base: &Vocab,
    text: &str,
) -> Result<CombinedOutput, String> {
    if std::str::from_utf8(text.as_bytes()).is_err() {
        return Err("input is not valid UTF-8".to_string());
    }
    let (canon, offsets) = crate::normalize::canonicalize(text);
    let mut a0_stats = ScanStats::default();
    let hits = lexicon.scan_canonical(text, &canon, &offsets, &mut a0_stats);

    let mut vocab = base.fork();
    let (tokens, sentences) = crate::token::tokenize_canonical(text, &canon, &offsets, &mut vocab);
    let mut a1_stats = MatchStats {
        tokens: tokens.len() as u64,
        sentences: sentences.len() as u64,
        ..MatchStats::default()
    };
    let mut candidates = Vec::new();
    run(pset, &tokens, &mut candidates, &mut a1_stats);
    let mut per_pattern = vec![0u32; pset.len()];
    for candidate in &candidates {
        per_pattern[candidate.pattern_id as usize] += 1;
    }
    let reconciled = reconcile_spans(&hits, &candidates);
    Ok(CombinedOutput {
        hits,
        a0_stats,
        candidates,
        a1_stats,
        per_pattern,
        reconciled,
        tokens,
        sentences,
        vocab_len: vocab.len() as u32,
    })
}

/// Deterministically merge and reconcile `A0` lexical hits and `A1` slot
/// candidates by `(start_byte, end_byte)` while keeping every hypothesis count.
pub fn reconcile_spans(hits: &[Hit], candidates: &[Candidate]) -> Vec<ReconciledSpan> {
    let mut entries: Vec<(u32, u32, bool)> = Vec::with_capacity(hits.len() + candidates.len());
    for hit in hits {
        entries.push((hit.start, hit.end, false));
    }
    for cand in candidates {
        entries.push((cand.start_byte, cand.end_byte, true));
    }
    entries.sort_unstable();
    let mut out: Vec<ReconciledSpan> = Vec::with_capacity(entries.len());
    for (start_byte, end_byte, is_slot) in entries {
        if let Some(last) = out.last_mut() {
            if last.start_byte == start_byte && last.end_byte == end_byte {
                if is_slot {
                    last.slot_candidates += 1;
                } else {
                    last.lexical_hits += 1;
                }
                continue;
            }
        }
        out.push(ReconciledSpan {
            start_byte,
            end_byte,
            lexical_hits: u32::from(!is_slot),
            slot_candidates: u32::from(is_slot),
        });
    }
    out
}

/// Match against an existing token stream (used by parity/replay paths).
pub fn scan_tokens(pset: &PatternSet, tokens: &[TokenSpan]) -> (Vec<Candidate>, MatchStats) {
    let mut stats = MatchStats {
        tokens: tokens.len() as u64,
        ..MatchStats::default()
    };
    let mut candidates = Vec::new();
    run(pset, tokens, &mut candidates, &mut stats);
    (candidates, stats)
}

fn run(
    pset: &PatternSet,
    tokens: &[TokenSpan],
    candidates: &mut Vec<Candidate>,
    stats: &mut MatchStats,
) {
    let mut starts: Vec<usize> = Vec::with_capacity(8);
    let mut ends: Vec<usize> = Vec::with_capacity(8);
    for (position, token) in tokens.iter().enumerate() {
        let row = pset.row(token.norm_id);
        if row.is_empty() {
            continue;
        }
        stats.anchor_occurrences += 1;
        for &pattern_id in row {
            let pattern = &pset.patterns[pattern_id as usize];
            stats.triggered_checks += 1;
            let anchor_item = pattern.anchor_item as usize;
            // Anchor itself must agree; the CSR row is keyed by token id, but
            // a row can contain patterns whose anchor item index differs.
            match pattern.items[anchor_item] {
                Item::Literal(id) if id == token.norm_id => {}
                _ => continue,
            }
            starts.clear();
            ends.clear();
            collect_backward(
                &pattern.items[..anchor_item],
                position,
                tokens,
                &mut starts,
                stats,
            );
            collect_forward(
                &pattern.items[anchor_item + 1..],
                position + 1,
                tokens,
                &mut ends,
                stats,
            );
            for &start in &starts {
                for &end in &ends {
                    if end <= start || end > tokens.len() {
                        continue;
                    }
                    stats.raw_candidates += 1;
                    if tokens[start].sentence_id != tokens[end - 1].sentence_id {
                        stats.sentence_rejected += 1;
                        continue;
                    }
                    candidates.push(Candidate {
                        start_byte: tokens[start].start_byte,
                        end_byte: tokens[end - 1].end_byte,
                        sentence_id: tokens[start].sentence_id,
                        pattern_id,
                    });
                }
            }
        }
    }
    candidates.sort_unstable();
    candidates.dedup();
    stats.unique_candidates = candidates.len() as u64;
    let mut spans = 0u64;
    let mut previous: Option<(u32, u32)> = None;
    for candidate in candidates.iter() {
        let span = (candidate.start_byte, candidate.end_byte);
        if previous != Some(span) {
            spans += 1;
            previous = Some(span);
        }
    }
    stats.unique_spans = spans;
}

fn collect_backward(
    items: &[Item],
    position: usize,
    tokens: &[TokenSpan],
    out: &mut Vec<usize>,
    stats: &mut MatchStats,
) {
    let Some((last, rest)) = items.split_last() else {
        out.push(position);
        return;
    };
    match *last {
        Item::Literal(id) => {
            if position > 0 && tokens[position - 1].norm_id == id {
                collect_backward(rest, position - 1, tokens, out, stats);
            }
        }
        Item::Slot { min, max } => {
            for len in min..=max {
                stats.slot_alternatives += 1;
                let len = len as usize;
                if position >= len {
                    collect_backward(rest, position - len, tokens, out, stats);
                }
            }
        }
    }
}

fn collect_forward(
    items: &[Item],
    position: usize,
    tokens: &[TokenSpan],
    out: &mut Vec<usize>,
    stats: &mut MatchStats,
) {
    let Some((first, rest)) = items.split_first() else {
        out.push(position);
        return;
    };
    match *first {
        Item::Literal(id) => {
            if position < tokens.len() && tokens[position].norm_id == id {
                collect_forward(rest, position + 1, tokens, out, stats);
            }
        }
        Item::Slot { min, max } => {
            for len in min..=max {
                stats.slot_alternatives += 1;
                let len = len as usize;
                if position + len <= tokens.len() {
                    collect_forward(rest, position + len, tokens, out, stats);
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::pattern::{build_pattern, PatternSet};
    use std::collections::HashMap;

    fn vocab_and_df(tokens: &[&str]) -> (Vocab, HashMap<u32, u32>) {
        let mut vocab = Vocab::from_tokens(tokens.iter().map(|s| s.to_string()));
        let mut df = HashMap::new();
        for token in tokens {
            let id = vocab.intern(token);
            *df.entry(id).or_insert(0) += 1;
        }
        (vocab, df)
    }

    #[test]
    fn bounded_slots_recover_full_span() {
        let (vocab, df) =
            vocab_and_df(&["house", "of", "vale", "the", "old", "tower", "said", "mira"]);
        let pattern =
            build_pattern(0, "house *{1..2} vale", "fixture", None, &|t| vocab.id(t)).unwrap();
        let pset = PatternSet::compile(vec![pattern], &df, vocab.len() as u32);
        let text = "The House of Vale stood. Mira said the House of the Vale fell.";
        let output = scan_text(&pset, &vocab, text).unwrap();
        assert_eq!(output.candidates.len(), 2);
        assert_eq!(
            &text[output.candidates[0].start_byte as usize..output.candidates[0].end_byte as usize],
            "House of Vale"
        );
        assert!(output.stats.slot_alternatives >= 2);
    }

    #[test]
    fn does_not_cross_sentence_boundaries() {
        let (vocab, df) = vocab_and_df(&["house", "of", "vale", "said"]);
        let pattern =
            build_pattern(0, "house *{1..2} vale", "fixture", None, &|t| vocab.id(t)).unwrap();
        let pset = PatternSet::compile(vec![pattern], &df, vocab.len() as u32);
        let output = scan_text(&pset, &vocab, "House of. Vale stood.").unwrap();
        assert!(output.candidates.is_empty());
        assert_eq!(output.stats.sentence_rejected, 1);
    }

    #[test]
    fn lowercase_is_not_an_admission_gate() {
        let (vocab, df) = vocab_and_df(&["house", "of", "vale"]);
        let pattern =
            build_pattern(0, "house *{1..1} vale", "fixture", None, &|t| vocab.id(t)).unwrap();
        let pset = PatternSet::compile(vec![pattern], &df, vocab.len() as u32);
        let output = scan_text(&pset, &vocab, "the house of vale").unwrap();
        assert_eq!(output.candidates.len(), 1);
    }

    #[test]
    fn combined_path_matches_standalone_a0_and_a1() {
        use crate::alex::{EntityKind, Entry};
        let lexicon = Lexicon::build(&[
            Entry {
                id: 1,
                label: "House of Vale".into(),
                aliases: vec![],
                kind: EntityKind::Concept,
            },
            Entry {
                id: 2,
                label: "Mira".into(),
                aliases: vec![],
                kind: EntityKind::Character,
            },
        ])
        .unwrap();
        let (vocab, df) = vocab_and_df(&["house", "of", "vale", "stood", "mira"]);
        let pattern =
            build_pattern(0, "house *{1..1} vale", "fixture", None, &|t| vocab.id(t)).unwrap();
        let pset = PatternSet::compile(vec![pattern], &df, vocab.len() as u32);
        let text = "Mira saw the House of Vale.";
        let standalone_hits = lexicon.scan(text);
        let standalone_a1 = scan_text(&pset, &vocab, text).unwrap();
        let combined = scan_combined(&lexicon, &pset, &vocab, text).unwrap();
        assert_eq!(combined.hits, standalone_hits);
        assert_eq!(combined.candidates, standalone_a1.candidates);
        assert_eq!(combined.reconciled.len(), 2);
        assert_eq!(combined.reconciled[0].lexical_hits, 1);
        assert_eq!(combined.reconciled[1].lexical_hits, 1);
        assert_eq!(combined.reconciled[1].slot_candidates, 1);
    }
}
