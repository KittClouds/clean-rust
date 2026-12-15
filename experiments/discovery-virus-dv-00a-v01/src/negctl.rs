//! Negative controls: inputs on which a recognizer must emit nothing.
//!
//! These are built from the pinned registry's own surfaces and from
//! out-of-vocabulary text, so they cannot be satisfied by an empty recognizer
//! that happens to pass the positive fixtures. Each kind has an explicit
//! expectation. A kind whose expectation is "information only" is reported
//! but not scored as pass or fail: the design of the arm, not a defect, sets
//! the expectation.
//!
//! * NC1 embedded surfaces: every registry label glued into a longer word.
//!   Whole-word boundaries must reject it (A0), and no pattern literal can
//!   match a glued token (A1). Expected: zero for both.
//! * NC2 lowercase proper-name surfaces: each capital-gated label written in
//!   lowercase. A0's proper-name gate must reject it. A1 records capitalization
//!   and does not gate on it by design, so its count is information only.
//! * NC3 out-of-vocabulary text: nonsense words that occur nowhere in the
//!   corpus vocabulary. Expected: zero for both arms, every inventory.

use crate::alex::{Entry, Lexicon};
use crate::json::Json;
use crate::matcher_a1;
use crate::pattern::{Item, PatternSet};
use crate::population;
use crate::token::Vocab;

pub struct Outcome {
    pub kind: &'static str,
    pub documents: usize,
    pub a0_hits: usize,
    pub a0_positive_control_hits: usize,
    pub a1_candidates: Vec<(&'static str, usize)>,
    pub a1_positive_control_candidates: Vec<(&'static str, usize)>,
    pub a1_matched_positive_detail: &'static str,
    pub positive_control_verified: bool,
    pub expectation: &'static str,
    pub pass: bool,
    pub examples: Vec<String>,
}

fn nc1_positive_documents(entries: &[Entry]) -> Vec<String> {
    entries
        .iter()
        .filter(|e| !e.label.trim().is_empty())
        .map(|e| format!("{}.", e.label))
        .collect()
}

fn nc1_documents(entries: &[Entry]) -> Vec<String> {
    let mut docs = Vec::new();
    for entry in entries {
        let words: Vec<&str> = entry.label.split_whitespace().collect();
        if words.is_empty() {
            continue;
        }
        let mut glued: Vec<String> = words.iter().map(|w| w.to_string()).collect();
        glued[0] = format!("xq{}", glued[0]);
        let last = glued.len() - 1;
        glued[last] = format!("{}zz", glued[last]);
        docs.push(format!("{}.", glued.join(" ")));
    }
    docs
}

/// Materialize matched positive (unglued) and negative (glued-literal) pairs
/// balanced across `rare`, `concentrated`, and `common` groups, verifying that
/// every positive pair activates its target pattern before counting zero on the
/// glued perturbation.
fn a1_nc1_paired(pset: &PatternSet, base: &Vocab) -> (Vec<String>, Vec<String>) {
    let mut picked = Vec::new();
    for group in ["rare", "concentrated", "common"] {
        for pattern in pset.patterns.iter().filter(|p| p.group == group).take(4) {
            picked.push(pattern);
        }
    }
    let mut pos = Vec::new();
    let mut neg = Vec::new();
    for pattern in picked {
        let mut pos_words = Vec::new();
        let mut neg_words = Vec::new();
        for item in &pattern.items {
            match *item {
                Item::Literal(id) => {
                    let word = base.token(id).unwrap_or("token");
                    pos_words.push(word.to_string());
                    neg_words.push(format!("xq{word}zz"));
                }
                Item::Slot { min, .. } => {
                    for _ in 0..min {
                        pos_words.push("stone".to_string());
                        neg_words.push("stone".to_string());
                    }
                }
            }
        }
        pos.push(format!("{}.", pos_words.join(" ")));
        neg.push(format!("{}.", neg_words.join(" ")));
    }
    (pos, neg)
}

/// Matched positive lowercase-slot documents for A1: uses real patterns from
/// each inventory with lowercase surface words (from NC2 proper-name surfaces)
/// placed in the slot, verifying A1 admits lowercase slot candidates.
fn a1_lowercase_slot_positives(pset: &PatternSet, base: &Vocab) -> Vec<String> {
    let slot_fillers = ["ryan", "mercer", "wyvern", "renesco", "quicksave"];
    let mut docs = Vec::new();
    for (idx, pattern) in pset.patterns.iter().take(4).enumerate() {
        let mut words = Vec::new();
        for item in &pattern.items {
            match *item {
                Item::Literal(id) => {
                    words.push(base.token(id).unwrap_or("token").to_string());
                }
                Item::Slot { min, .. } => {
                    for j in 0..min {
                        words.push(
                            slot_fillers[(idx + j as usize) % slot_fillers.len()].to_string(),
                        );
                    }
                }
            }
        }
        docs.push(format!("{}.", words.join(" ")));
    }
    docs
}

/// Matched positive OOV-slot documents for A1: places verified-OOV tokens into
/// active pattern slots, verifying A1 admits unseen OOV slot candidates while
/// A0 and missing-anchor OOV negatives stay zero.
fn a1_oov_slot_positives(pset: &PatternSet, base: &Vocab, oov_words: &[&str]) -> Vec<String> {
    let mut docs = Vec::new();
    for (idx, pattern) in pset.patterns.iter().take(4).enumerate() {
        let mut words = Vec::new();
        for item in &pattern.items {
            match *item {
                Item::Literal(id) => {
                    words.push(base.token(id).unwrap_or("token").to_string());
                }
                Item::Slot { min, .. } => {
                    for j in 0..min {
                        words.push(oov_words[(idx + j as usize) % oov_words.len()].to_string());
                    }
                }
            }
        }
        docs.push(format!("{}.", words.join(" ")));
    }
    docs
}

fn nc2_positive_documents(lexicon: &Lexicon) -> Vec<String> {
    let mut docs = Vec::new();
    for index in 0..lexicon.surface_count() {
        let (surface, _, _, needs_capital) = lexicon.surface_meta(index);
        if needs_capital && !surface.is_empty() {
            let mut chars = surface.chars();
            if let Some(first) = chars.next() {
                let capitalized: String = first.to_uppercase().chain(chars).collect();
                docs.push(format!("{capitalized}."));
            }
        }
    }
    docs
}

fn nc2_documents(lexicon: &Lexicon) -> Vec<String> {
    let mut docs = Vec::new();
    for index in 0..lexicon.surface_count() {
        let (surface, _, _, needs_capital) = lexicon.surface_meta(index);
        if needs_capital && !surface.is_empty() {
            docs.push(format!("{}.", surface.to_lowercase()));
        }
    }
    docs
}

const NC3_OOV_WORDS: [&str; 6] = ["qzvx", "wkpjr", "mrtyl", "xyloz", "bnvqw", "pzrfk"];

/// Nonsense words, checked against the corpus vocabulary before use.
fn nc3_documents(base: &Vocab) -> Result<Vec<String>, String> {
    for word in NC3_OOV_WORDS {
        if base.id(word).is_some() {
            return Err(format!(
                "negative control word {word:?} occurs in the corpus vocabulary"
            ));
        }
    }
    let mut docs = Vec::new();
    for chunk in NC3_OOV_WORDS.chunks(3) {
        docs.push(format!("{}.", chunk.join(" ")));
    }
    Ok(docs)
}

fn a1_count(
    documents: &[String],
    patterns_by_inventory: &[(&'static str, PatternSet)],
    base: &Vocab,
) -> Result<Vec<(&'static str, usize)>, String> {
    let mut out = Vec::new();
    for (name, pset) in patterns_by_inventory {
        let mut total = 0usize;
        for doc in documents {
            total += matcher_a1::scan_text(pset, base, doc)?.candidates.len();
        }
        out.push((*name, total));
    }
    Ok(out)
}

/// Runs every negative-control kind against the lexicon built from `entries`,
/// and the A1 inventories built from `corpus_text` exactly as the timed child
/// builds them.
pub fn run(entries: &[Entry], corpus_text: &str) -> Result<Vec<Outcome>, String> {
    let lexicon = Lexicon::build(entries).map_err(|e| e.to_string())?;
    let corpus = population::analyze_corpus(corpus_text);
    let base = corpus.vocab.fork();
    let df = corpus.freq_map();
    let mut inventories: Vec<(&'static str, PatternSet)> = Vec::new();
    for (name, size) in [("P16", 16usize), ("P64", 64), ("P256", 256)] {
        let patterns = population::benchmark_population(&corpus, size);
        let pset = PatternSet::compile(patterns, &df, corpus.vocab_len());
        inventories.push((name, pset));
    }

    let mut outcomes = Vec::new();

    // NC1: embedded surfaces (paired trigger-positive + glued-negative for A0 and A1).
    let nc1_pos_docs = nc1_positive_documents(entries);
    let mut nc1_a0_pos = 0usize;
    for doc in &nc1_pos_docs {
        nc1_a0_pos += lexicon.scan(doc).len();
    }
    let nc1 = nc1_documents(entries);
    let mut nc1_a0 = 0usize;
    let mut nc1_examples = Vec::new();
    for doc in &nc1 {
        let mut stats = crate::alex::ScanStats::default();
        let hits = lexicon.scan_with_stats(doc, &mut stats);
        nc1_a0 += hits.len();
        if !hits.is_empty() && nc1_examples.len() < 5 {
            nc1_examples.push(doc.clone());
        }
    }
    let mut nc1_a1 = Vec::new();
    let mut nc1_a1_pos = Vec::new();
    for (name, pset) in &inventories {
        let (pos_docs, glued_docs) = a1_nc1_paired(pset, &base);
        let mut pos_hits = 0usize;
        let mut every_pair_activated = true;
        for doc in &pos_docs {
            let count = matcher_a1::scan_text(pset, &base, doc)?.candidates.len();
            if count == 0 {
                every_pair_activated = false;
            }
            pos_hits += count;
        }
        let mut neg_hits = 0usize;
        for doc in &nc1 {
            neg_hits += matcher_a1::scan_text(pset, &base, doc)?.candidates.len();
        }
        for doc in &glued_docs {
            neg_hits += matcher_a1::scan_text(pset, &base, doc)?.candidates.len();
        }
        if !every_pair_activated {
            return Err(format!("NC1 positive control failed to activate in {name}"));
        }
        nc1_a1_pos.push((*name, pos_hits));
        nc1_a1.push((*name, neg_hits));
    }
    let nc1_pos_ok = nc1_a0_pos > 0 && nc1_a1_pos.iter().all(|(_, n)| *n > 0);
    let nc1_pass = nc1_pos_ok && nc1_a0 == 0 && nc1_a1.iter().all(|(_, n)| *n == 0);
    outcomes.push(Outcome {
        kind: "NC1_embedded_surfaces",
        documents: nc1.len(),
        a0_hits: nc1_a0,
        a0_positive_control_hits: nc1_a0_pos,
        a1_candidates: nc1_a1,
        a1_positive_control_candidates: nc1_a1_pos,
        a1_matched_positive_detail: "12 paired patterns across rare/concentrated/common groups; every unglued pair verified >0 before gluing",
        positive_control_verified: nc1_pos_ok,
        expectation: "positive control emits (>0); glued/embedded surfaces emit zero (A0 and A1)",
        pass: nc1_pass,
        examples: nc1_examples,
    });

    // NC2: lowercase proper-name surfaces (A0 capitalized positive vs lowercase negative;
    // A1 lowercase slot positive verifying lowercase candidates are admitted).
    let nc2_pos_docs = nc2_positive_documents(&lexicon);
    let mut nc2_a0_pos = 0usize;
    for doc in &nc2_pos_docs {
        nc2_a0_pos += lexicon.scan(doc).len();
    }
    let nc2 = nc2_documents(&lexicon);
    let mut nc2_a0 = 0usize;
    let mut nc2_examples = Vec::new();
    for doc in &nc2 {
        let mut stats = crate::alex::ScanStats::default();
        let hits = lexicon.scan_with_stats(doc, &mut stats);
        nc2_a0 += hits.len();
        if !hits.is_empty() && nc2_examples.len() < 5 {
            nc2_examples.push(doc.clone());
        }
    }
    let nc2_a1 = a1_count(&nc2, &inventories, &base)?;
    let mut nc2_a1_pos = Vec::new();
    for (name, pset) in &inventories {
        let pos_docs = a1_lowercase_slot_positives(pset, &base);
        let mut pos_hits = 0usize;
        for doc in &pos_docs {
            pos_hits += matcher_a1::scan_text(pset, &base, doc)?.candidates.len();
        }
        nc2_a1_pos.push((*name, pos_hits));
    }
    let nc2_pos_ok = nc2_a0_pos > 0 && nc2_a1_pos.iter().all(|(_, n)| *n > 0);
    outcomes.push(Outcome {
        kind: "NC2_lowercase_proper_names",
        documents: nc2.len(),
        a0_hits: nc2_a0,
        a0_positive_control_hits: nc2_a0_pos,
        a1_candidates: nc2_a1,
        a1_positive_control_candidates: nc2_a1_pos,
        a1_matched_positive_detail: "lowercase surfaces inside active A1 pattern slots emit >0 (no capitalization admission gate)",
        positive_control_verified: nc2_pos_ok,
        expectation: "A0 capitalized positive >0 & lowercase 0; A1 lowercase slot positive >0",
        pass: nc2_pos_ok && nc2_a0 == 0,
        examples: nc2_examples,
    });

    // NC3: out-of-vocabulary slot positive (A1 admits unseen OOV token in slot; A0=0)
    // vs missing-anchor OOV negative (A0=0, A1=0).
    let nc3 = nc3_documents(&base)?;
    let mut nc3_a0 = 0usize;
    for doc in &nc3 {
        let mut stats = crate::alex::ScanStats::default();
        nc3_a0 += lexicon.scan_with_stats(doc, &mut stats).len();
    }
    let nc3_a1 = a1_count(&nc3, &inventories, &base)?;
    let mut nc3_a1_pos = Vec::new();
    for (name, pset) in &inventories {
        let pos_docs = a1_oov_slot_positives(pset, &base, &NC3_OOV_WORDS);
        let mut pos_hits = 0usize;
        for doc in &pos_docs {
            // Confirm A0 still emits 0 on A1's OOV-slot positive sentences.
            nc3_a0 += lexicon.scan(doc).len();
            pos_hits += matcher_a1::scan_text(pset, &base, doc)?.candidates.len();
        }
        nc3_a1_pos.push((*name, pos_hits));
    }
    let nc3_pos_ok = nc3_a1_pos.iter().all(|(_, n)| *n > 0);
    let nc3_pass = nc3_pos_ok && nc3_a0 == 0 && nc3_a1.iter().all(|(_, n)| *n == 0);
    outcomes.push(Outcome {
        kind: "NC3_out_of_vocabulary",
        documents: nc3.len(),
        a0_hits: nc3_a0,
        a0_positive_control_hits: 0,
        a1_candidates: nc3_a1,
        a1_positive_control_candidates: nc3_a1_pos,
        a1_matched_positive_detail: "OOV tokens inside active A1 pattern slots emit >0 (scan-local Vocab overlay), while missing-anchor OOV sentences emit 0",
        positive_control_verified: nc3_pos_ok,
        expectation: "A1 OOV-slot positive >0; missing-anchor OOV negative zero (A0 and A1)",
        pass: nc3_pass,
        examples: Vec::new(),
    });

    Ok(outcomes)
}

/// Loads the pinned source and registry, runs the controls, and writes the
/// receipt. Returns whether every scored kind passed. The receipt is written
/// even on failure: a failing control is evidence, not a reason to delete it.
pub fn write_receipt(
    source: &std::path::Path,
    registry: &std::path::Path,
    out: &std::path::Path,
) -> Result<bool, String> {
    let (_bytes, text) = crate::harness::load_source(source)?;
    let reg = crate::harness::load_registry(registry)?;
    let outcomes = run(&reg.entities, &text)?;
    let receipt = to_json(&outcomes);
    std::fs::write(out, receipt.pretty()).map_err(|e| e.to_string())?;
    for o in &outcomes {
        println!(
            "{} documents={} a0_pos={} a0_hits={} a1_pos={:?} a1={:?} pass={}",
            o.kind,
            o.documents,
            o.a0_positive_control_hits,
            o.a0_hits,
            o.a1_positive_control_candidates,
            o.a1_candidates,
            o.pass
        );
    }
    Ok(outcomes.iter().all(|o| o.pass))
}

pub fn proposed_failure_mode_families() -> Json {
    let rows = [
        ("FM01_novel_names", "OUT_OF_SCOPE", "Requires corpus-native discovery/typing (A2-A4); covered structurally by A1 slot-grammar fixtures F05/F07."),
        ("FM02_polysemy", "OUT_OF_SCOPE", "Requires contextual sense induction (A2-A5); deferred beyond DV-00A.1."),
        ("FM03_homonyms_ambiguous_aliases", "EXERCISED_PARTIAL", "Ambiguous registry surfaces exercised in F08 and A0 Shortrun; contextual resolution deferred."),
        ("FM04_mixed_domain", "OUT_OF_SCOPE", "Requires cross-domain contextual signatures (A3-A5); deferred beyond DV-00A.1."),
        ("FM05_case_variation", "EXERCISED", "Exercised in F07_lowercase_surfaces and NC2_lowercase_proper_names."),
        ("FM06_boundaries_and_offsets", "EXERCISED", "Exercised in F01_unicode_decoding, F02_source_byte_offsets, F04_sentence_boundaries, and NC1_embedded_surfaces."),
        ("FM07_singleton_entities", "OUT_OF_SCOPE", "Requires statistical/contextual singleton abstention (A2-A5); deferred beyond DV-00A.1."),
        ("FM08_ordinary_slot_fillers", "EXERCISED_PARTIAL", "Slot-filler acquisition mechanics exercised in F10-F12; nonentity discrimination deferred to A2-A5."),
        ("FM09_wrong_seed", "OUT_OF_SCOPE", "Requires provenance-tracked seed invalidation/retraction (DV-00B/00C); not run."),
        ("FM10_duplicate_and_cycles", "OUT_OF_SCOPE", "Requires evidence DAG cycle/duplicate deduplication (DV-00C); duplicate equal-authority lexicon entries exercised in F08."),
        ("FM11_context_shift", "OUT_OF_SCOPE", "Requires contextual prototype drift handling (A3-A5); not run."),
        ("FM12_revision_and_order", "EXERCISED_PARTIAL", "Scan-order determinism exercised in F09_deterministic_ordering; mutable-ledger revision/retraction deferred to DV-00C."),
    ];
    Json::Arr(
        rows.iter()
            .map(|(family, status, note)| {
                Json::obj()
                    .put("family", *family)
                    .put("status", *status)
                    .put("note", *note)
            })
            .collect(),
    )
}

pub fn to_json(outcomes: &[Outcome]) -> Json {
    let cases = outcomes.iter().map(|o| {
        let mut arm = Json::obj();
        for (name, n) in &o.a1_candidates {
            arm = arm.put(name, *n as u64);
        }
        let mut pos_arm = Json::obj();
        for (name, n) in &o.a1_positive_control_candidates {
            pos_arm = pos_arm.put(name, *n as u64);
        }
        Json::obj()
            .put("kind", o.kind)
            .put("documents", o.documents as u64)
            .put("positive_control_verified", o.positive_control_verified)
            .put(
                "a0_positive_control_hits",
                o.a0_positive_control_hits as u64,
            )
            .put("a0_hits", o.a0_hits as u64)
            .put("a1_positive_control_candidates", pos_arm)
            .put("a1_candidates", arm)
            .put("a1_matched_positive_detail", o.a1_matched_positive_detail)
            .put("expectation", o.expectation)
            .put("pass", o.pass)
            .put(
                "violation_examples",
                Json::Arr(o.examples.iter().map(|e| Json::from(e.as_str())).collect()),
            )
    });
    Json::obj()
        .put("contract", "dv00a.negative-controls/v1")
        .put("all_scored_kinds_pass", outcomes.iter().all(|o| o.pass))
        .put("cases", Json::Arr(cases.collect()))
        .put(
            "proposed_failure_mode_families",
            proposed_failure_mode_families(),
        )
}
