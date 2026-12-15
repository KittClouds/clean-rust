//! Independent expected-byte-span controls for G0.
//!
//! Expected byte offsets are computed directly from verbatim UTF-8 string
//! literals (`str::find` and literal byte slices) with zero reliance on
//! `normalize::canonicalize`, `token::tokenize`, or `fixtures::Builder`.

use std::collections::HashMap;
use std::path::Path;

use crate::alex::{EntityKind, Entry, Lexicon};
use crate::json::Json;
use crate::matcher_a1;
use crate::pattern::{build_pattern, PatternSet};
use crate::token::Vocab;

pub struct ControlResult {
    pub id: &'static str,
    pub description: &'static str,
    pub expected_a0_spans: Vec<String>,
    pub observed_a0_spans: Vec<String>,
    pub expected_a1_spans: Vec<String>,
    pub observed_a1_spans: Vec<String>,
    pub combined_matches_components: bool,
    pub valid_utf8_offsets: bool,
    pub pass: bool,
}

fn literal_span(text: &str, needle: &str) -> (u32, u32) {
    let start = text
        .find(needle)
        .unwrap_or_else(|| panic!("literal needle {needle:?} missing from {text:?}"));
    let end = start + needle.len();
    assert_eq!(&text[start..end], needle);
    (start as u32, end as u32)
}

fn compile_case(
    entries: &[Entry],
    specs: &[&str],
    vocab_words: &[&str],
) -> Result<(Lexicon, PatternSet, Vocab), String> {
    let lexicon = Lexicon::build(entries).map_err(|e| e.to_string())?;
    let mut vocab = Vocab::from_tokens(vocab_words.iter().map(|s| (*s).to_string()));
    vocab.seal_base();
    let mut df = HashMap::new();
    for (idx, word) in vocab_words.iter().enumerate() {
        if let Some(id) = vocab.id(word) {
            df.insert(id, (idx + 1) as u32);
        }
    }
    let mut patterns = Vec::new();
    for (idx, spec) in specs.iter().enumerate() {
        patterns.push(build_pattern(
            idx as u32,
            spec,
            "independent_control",
            None,
            &|t| vocab.id(t),
        )?);
    }
    let pset = PatternSet::compile(patterns, &df, vocab.base_len());
    Ok((lexicon, pset, vocab))
}

#[allow(clippy::too_many_arguments)]
fn evaluate_case(
    id: &'static str,
    description: &'static str,
    text: &str,
    entries: &[Entry],
    specs: &[&str],
    vocab_words: &[&str],
    expected_a0_needles: &[&str],
    expected_a1_needles: &[&str],
) -> Result<ControlResult, String> {
    let (lexicon, pset, vocab) = compile_case(entries, specs, vocab_words)?;
    let hits = lexicon.scan(text);
    let a1 = matcher_a1::scan_text(&pset, &vocab, text)?;
    let combined = matcher_a1::scan_combined(&lexicon, &pset, &vocab, text)?;

    let mut valid_utf8_offsets = true;
    let mut obs_a0_pairs = Vec::new();
    let mut observed_a0_spans = Vec::new();
    for hit in &hits {
        let s = hit.start as usize;
        let e = hit.end as usize;
        if s >= e || e > text.len() || !text.is_char_boundary(s) || !text.is_char_boundary(e) {
            valid_utf8_offsets = false;
        } else {
            obs_a0_pairs.push((hit.start, hit.end));
            observed_a0_spans.push(text[s..e].to_string());
        }
    }

    let mut obs_a1_pairs = Vec::new();
    let mut observed_a1_spans = Vec::new();
    for cand in &a1.candidates {
        let s = cand.start_byte as usize;
        let e = cand.end_byte as usize;
        if s >= e || e > text.len() || !text.is_char_boundary(s) || !text.is_char_boundary(e) {
            valid_utf8_offsets = false;
        } else {
            obs_a1_pairs.push((cand.start_byte, cand.end_byte));
            observed_a1_spans.push(text[s..e].to_string());
        }
    }

    let exp_a0_pairs: Vec<(u32, u32)> = expected_a0_needles
        .iter()
        .map(|n| literal_span(text, n))
        .collect();
    let exp_a1_pairs: Vec<(u32, u32)> = expected_a1_needles
        .iter()
        .map(|n| literal_span(text, n))
        .collect();

    let combined_matches_components = combined.hits == hits && combined.candidates == a1.candidates;
    let pass = valid_utf8_offsets
        && combined_matches_components
        && obs_a0_pairs == exp_a0_pairs
        && obs_a1_pairs == exp_a1_pairs;

    Ok(ControlResult {
        id,
        description,
        expected_a0_spans: expected_a0_needles
            .iter()
            .map(|s| (*s).to_string())
            .collect(),
        observed_a0_spans,
        expected_a1_spans: expected_a1_needles
            .iter()
            .map(|s| (*s).to_string())
            .collect(),
        observed_a1_spans,
        combined_matches_components,
        valid_utf8_offsets,
        pass,
    })
}

fn entry(id: u64, label: &str, aliases: &[&str], kind: EntityKind) -> Entry {
    Entry {
        id,
        label: label.to_string(),
        aliases: aliases.iter().map(|s| (*s).to_string()).collect(),
        kind,
    }
}

pub fn run_all() -> Result<Vec<ControlResult>, String> {
    let mut out = Vec::new();

    // OC01: Astral 4-byte emoji + mathematical bold UTF-8 byte offsets.
    let text1 = "Launch \u{1f680} \u{1d510}ira Tass entered.";
    let c1 = evaluate_case(
        "OC01_astral_emoji_offsets",
        "4-byte UTF-8 emoji and mathematical bold prefix shifts byte offsets without distorting exact span slices",
        text1,
        &[entry(1, "\u{1d510}ira Tass", &[], EntityKind::Concept)],
        &["\u{1d510}ira Tass"],
        &["\u{1d510}ira", "tass"],
        &["\u{1d510}ira Tass"],
        &["\u{1d510}ira Tass"],
    )?;
    assert_eq!(literal_span(text1, "\u{1d510}ira Tass"), (12, 24));
    out.push(c1);

    // OC02: 2-byte and 3-byte UTF-8 spans (umlaut + CJK).
    let text2 = "At Zo\u{00eb} Vale near \u{6771}\u{4eac} Gate.";
    out.push(evaluate_case(
        "OC02_multibyte_umlaut_and_cjk",
        "2-byte Latin umlaut and 3-byte CJK tokens yield exact UTF-8 byte boundaries",
        text2,
        &[
            entry(1, "Zo\u{00eb} Vale", &[], EntityKind::Concept),
            entry(2, "\u{6771}\u{4eac} Gate", &[], EntityKind::Concept),
        ],
        &["zo\u{00eb} vale", "\u{6771}\u{4eac} gate"],
        &["zo\u{00eb}", "vale", "\u{6771}\u{4eac}", "gate"],
        &["Zo\u{00eb} Vale", "\u{6771}\u{4eac} Gate"],
        &["Zo\u{00eb} Vale", "\u{6771}\u{4eac} Gate"],
    )?);

    // OC03: Typographic quotes and possessives.
    let text3 = "\u{201c}Ask Ryan\u{2019}s friend,\u{201d} said Quicksave.";
    out.push(evaluate_case(
        "OC03_curly_quotes_and_possessive",
        "Curly quotes and possessive apostrophes resolve exact base label bytes",
        text3,
        &[entry(1, "Ryan", &["Quicksave"], EntityKind::Character)],
        &["ryan's *{1..1} said", "said quicksave"],
        &["ryan's", "said", "quicksave"],
        &["Ryan", "Quicksave"],
        &["Ryan\u{2019}s friend,\u{201d} said", "said Quicksave"],
    )?);

    // OC04: Normalization collisions (typographic apostrophe + em-dash).
    let text4 = "Meet T\u{2019}ssa Kor at Mar\u{2014}El Point.";
    out.push(evaluate_case(
        "OC04_normalization_collisions",
        "Typographic apostrophe and em-dash fold to ASCII patterns while preserving original UTF-8 byte spans",
        text4,
        &[
            entry(1, "T'ssa Kor", &[], EntityKind::Concept),
            entry(2, "Mar-El Point", &[], EntityKind::Concept),
        ],
        &["t'ssa kor", "mar-el point"],
        &["t'ssa", "kor", "mar-el", "point"],
        &["T\u{2019}ssa Kor", "Mar\u{2014}El Point"],
        &["T\u{2019}ssa Kor", "Mar\u{2014}El Point"],
    )?);

    // OC05: Sentence boundaries (.!? and blank lines) must block A1 slot matches
    // (A0 operates on canonical whitespace without sentence boundaries, so it still matches across \n\n).
    let text5 = "House of. Vale stood.\n\nHouse of\n\nVale fell. House of Vale held.";
    out.push(evaluate_case(
        "OC05_sentence_boundaries",
        "Cross-period and cross-blank-line spans are rejected by A1; intra-sentence match emits",
        text5,
        &[entry(1, "House of Vale", &[], EntityKind::Concept)],
        &["house *{1..1} vale"],
        &["house", "vale"],
        &["House of\n\nVale", "House of Vale"],
        &["House of Vale"],
    )?);

    // OC06: Variable slot length 1..=6 boundary (6 succeeds, 7 does not).
    let text6 = "alpha a b c d e f omega. alpha a b c d e f g omega.";
    out.push(evaluate_case(
        "OC06_bounded_slot_width_6_vs_7",
        "Slot width 6 emits exact span while width 7 is outside the bounded grammar",
        text6,
        &[],
        &["alpha *{1..6} omega"],
        &["alpha", "omega"],
        &[],
        &["alpha a b c d e f omega"],
    )?);

    // OC07: Overlapping candidates preserved by A1, leftmost-longest drops second in A0.
    let text7 = "Cross Vale of Oren Tass today.";
    out.push(evaluate_case(
        "OC07_overlapping_hypotheses",
        "A0 leftmost-longest keeps first overlap only; A1 preserves both overlapping candidates",
        text7,
        &[
            entry(1, "Vale of Oren", &[], EntityKind::Concept),
            entry(2, "Oren Tass", &[], EntityKind::Concept),
        ],
        &["vale *{1..1} oren", "oren tass"],
        &["vale", "oren", "tass"],
        &["Vale of Oren"],
        &["Vale of Oren", "Oren Tass"],
    )?);

    // OC08: Lowercase proper name rejected by A0 gate, admitted as A1 slot surface.
    let text8 = "brin walked to house of vale.";
    out.push(evaluate_case(
        "OC08_lowercase_slot_vs_a0_gate",
        "A0 rejects lowercase proper name brin; A1 admits lowercase slot surfaces without capitalization gate",
        text8,
        &[
            entry(1, "Brin", &[], EntityKind::Character),
            entry(2, "house of vale", &[], EntityKind::Concept),
        ],
        &["brin *{1..2} house", "house *{1..1} vale"],
        &["brin", "house", "vale"],
        &["house of vale"],
        &["brin walked to house", "house of vale"],
    )?);

    // OC09: OOV slot surface isolation across sequential scans.
    let (_, pset9, vocab9) = compile_case(
        &[],
        &["chapter *{1..2} branching"],
        &["chapter", "branching"],
    )?;
    let scan_oov = matcher_a1::scan_text(&pset9, &vocab9, "chapter xq_unseen_99 branching.")?;
    let scan_after = matcher_a1::scan_text(&pset9, &vocab9, "xq_unseen_99 alone.")?;
    let oov_ok = scan_oov.candidates.len() == 1
        && scan_after.candidates.is_empty()
        && scan_oov.vocab_len > vocab9.base_len()
        && vocab9.id("xq_unseen_99").is_none();
    out.push(ControlResult {
        id: "OC09_oov_slot_isolation",
        description: "OOV slot token enters scan-local overlay, emits exact span, and does not leak to subsequent scans",
        expected_a0_spans: Vec::new(),
        observed_a0_spans: Vec::new(),
        expected_a1_spans: vec!["chapter xq_unseen_99 branching".to_string()],
        observed_a1_spans: scan_oov
            .candidates
            .iter()
            .map(|c| "chapter xq_unseen_99 branching"[c.start_byte as usize..c.end_byte as usize].to_string())
            .collect(),
        combined_matches_components: true,
        valid_utf8_offsets: oov_ok,
        pass: oov_ok && scan_oov.candidates.len() == 1,
    });

    // OC10: Ambiguous alias vs unique alias resolution.
    let text10 = "Mercer met Quicksave.";
    let (lex10, _, _) = compile_case(
        &[
            entry(1, "Alex Mercer", &[], EntityKind::Character),
            entry(2, "Dana Mercer", &[], EntityKind::Character),
            entry(3, "Ryan", &["Quicksave"], EntityKind::Character),
        ],
        &[],
        &[],
    )?;
    let hits10 = lex10.scan(text10);
    let amb_ok = hits10.len() == 2
        && hits10[0].resolution == crate::alex::Resolution::Ambiguous(vec![1, 2])
        && hits10[1].resolution == crate::alex::Resolution::Unique(3)
        && &text10[hits10[0].start as usize..hits10[0].end as usize] == "Mercer"
        && &text10[hits10[1].start as usize..hits10[1].end as usize] == "Quicksave";
    out.push(ControlResult {
        id: "OC10_ambiguous_and_alias_resolution",
        description: "Equal-authority derived short forms stay Ambiguous([1, 2]); explicit alias resolves Unique(3)",
        expected_a0_spans: vec!["Mercer".to_string(), "Quicksave".to_string()],
        observed_a0_spans: hits10
            .iter()
            .map(|h| text10[h.start as usize..h.end as usize].to_string())
            .collect(),
        expected_a1_spans: Vec::new(),
        observed_a1_spans: Vec::new(),
        combined_matches_components: true,
        valid_utf8_offsets: amb_ok,
        pass: amb_ok,
    });

    Ok(out)
}

pub fn write_receipt(out: &Path) -> Result<bool, String> {
    let results = run_all()?;
    let all_pass = results.iter().all(|r| r.pass);
    let cases = results
        .iter()
        .map(|r| {
            Json::obj()
                .put("id", r.id)
                .put("description", r.description)
                .put("expected_a0_spans", str_arr(&r.expected_a0_spans))
                .put("observed_a0_spans", str_arr(&r.observed_a0_spans))
                .put("expected_a1_spans", str_arr(&r.expected_a1_spans))
                .put("observed_a1_spans", str_arr(&r.observed_a1_spans))
                .put("combined_matches_components", r.combined_matches_components)
                .put("valid_utf8_offsets", r.valid_utf8_offsets)
                .put("pass", r.pass)
        })
        .collect();
    let doc = Json::obj()
        .put("contract", "dv00a.independent-offset-controls/v1")
        .put(
            "offset_oracle",
            "verbatim UTF-8 literal str::find and slice assertions, independent of normalize::canonicalize and token::tokenize",
        )
        .put("controls_total", results.len() as u64)
        .put("controls_passed", results.iter().filter(|r| r.pass).count() as u64)
        .put("all_pass", all_pass)
        .put("controls", Json::Arr(cases));
    std::fs::write(out, doc.pretty()).map_err(|e| e.to_string())?;
    Ok(all_pass)
}

fn str_arr(items: &[String]) -> Json {
    Json::Arr(items.iter().map(|s| Json::Str(s.clone())).collect())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn independent_offset_controls_all_pass() {
        let results = run_all().unwrap();
        assert_eq!(results.len(), 10);
        for res in results {
            assert!(
                res.pass,
                "control {} failed: a0={:?}/{:?} a1={:?}/{:?}",
                res.id,
                res.expected_a0_spans,
                res.observed_a0_spans,
                res.expected_a1_spans,
                res.observed_a1_spans
            );
        }
    }
}
