//! Separate instrumented telemetry for tokenization economics and anchor
//! economics. Never runs inside the primary timed `bench` loop.

use std::collections::BTreeMap;
use std::path::Path;
use std::time::Instant;

use crate::alex::Lexicon;
use crate::alloc;
use crate::fixtures;
use crate::harness;
use crate::json::Json;
use crate::matcher_a1;
use crate::normalize;
use crate::pattern::{Candidate, Item, MatchStats, Pattern, PatternSet};
use crate::population::{self, Corpus};
use crate::token::{self, TokenSpan, Vocab};

pub fn run(source: &Path, registry: &Path, out_dir: &Path) -> Result<(), String> {
    std::fs::create_dir_all(out_dir).map_err(|e| e.to_string())?;
    let (bytes, text) = harness::load_source(source)?;
    let reg = harness::load_registry(registry)?;
    let corpus = population::analyze_corpus(&text);
    let fixture_set = fixtures::generate(6);

    let tok = build_tokenization_telemetry(&bytes, &text, &reg.entities, &corpus, &fixture_set)?;
    std::fs::write(out_dir.join("TOKENIZATION-TELEMETRY.json"), tok.pretty())
        .map_err(|e| e.to_string())?;

    let anchor = build_anchor_atlas(&text, &corpus, &fixture_set)?;
    std::fs::write(out_dir.join("ANCHOR-ATLAS.json"), anchor.pretty())
        .map_err(|e| e.to_string())?;

    Ok(())
}

fn build_tokenization_telemetry(
    bytes: &[u8],
    text: &str,
    entries: &[crate::alex::Entry],
    corpus: &Corpus,
    fixture_set: &fixtures::FixtureSet,
) -> Result<Json, String> {
    let (canon, _offsets) = normalize::canonicalize(text);
    let mut empty_vocab = Vocab::from_tokens(Vec::new());
    let (cold_tokens, cold_sentences) = token::tokenize(text, &mut empty_vocab);
    let max_sentence_shortrun = cold_tokens.iter().map(|t| t.sentence_id).max().unwrap_or(0);

    let mut max_sentence_fixtures = 0u32;
    for doc in &fixture_set.docs {
        let mut scratch = fixture_set.vocab.fork();
        let (ftoks, _) = token::tokenize(&doc.text, &mut scratch);
        if let Some(m) = ftoks.iter().map(|t| t.sentence_id).max() {
            max_sentence_fixtures = max_sentence_fixtures.max(m);
        }
    }

    // Instrumented A0 stage timing (5 warmups + 30 measured).
    let lexicon = Lexicon::build(entries).map_err(|e| e.to_string())?;
    let a0_stages = measure_a0_stages(&lexicon, text);

    // Instrumented A1 & A1_COMBINED stage timing + per-stage allocation on P16, P64, P256.
    let df = corpus.freq_map();
    let mut a1_cases = Vec::new();
    let mut a1_combined_cases = Vec::new();
    for (name, size) in [("P16", 16usize), ("P64", 64), ("P256", 256)] {
        let patterns = population::benchmark_population(corpus, size);
        let pset = PatternSet::compile(patterns, &df, corpus.vocab_len());
        let stage_json = measure_a1_stages(&pset, &corpus.vocab, text, name);
        a1_cases.push(stage_json);
        let comb_json = measure_a1_combined_stages(&lexicon, &pset, &corpus.vocab, text, name);
        a1_combined_cases.push(comb_json);
    }

    Ok(Json::obj()
        .put("contract", "dv00a.tokenization-telemetry/v1")
        .put(
            "token_span_layout",
            Json::obj()
                .put("size_bytes", std::mem::size_of::<TokenSpan>() as u64)
                .put("align_bytes", std::mem::align_of::<TokenSpan>() as u64)
                .put("sentence_id_bits", 32u64)
                .put("max_sentence_id_shortrun", max_sentence_shortrun as u64)
                .put("max_sentence_id_fixtures", max_sentence_fixtures as u64),
        )
        .put(
            "shortrun_summary",
            Json::obj()
                .put("raw_bytes", bytes.len() as u64)
                .put("canonical_bytes", canon.len() as u64)
                .put("whitespace_words", text.split_whitespace().count() as u64)
                .put("tokens", cold_tokens.len() as u64)
                .put("sentences", cold_sentences.len() as u64)
                .put("r05_structural_sentences", 2361u64)
                .put("base_vocab_len", corpus.vocab_len() as u64)
                .put("empty_base_interned_vocab_len", empty_vocab.len() as u64),
        )
        .put("a0_instrumented_stages", a0_stages)
        .put("a1_instrumented_stages", Json::Arr(a1_cases))
        .put(
            "a1_combined_instrumented_stages",
            Json::Arr(a1_combined_cases),
        ))
}

fn measure_a0_stages(lexicon: &Lexicon, text: &str) -> Json {
    let mut canon_ns = Vec::new();
    let mut scan_ns = Vec::new();
    let mut total_ns = Vec::new();
    for rep in 0..35 {
        let t0 = Instant::now();
        let (canon, _offsets) = normalize::canonicalize(text);
        std::hint::black_box(&canon);
        let t1 = Instant::now();
        let hits = lexicon.scan(text);
        std::hint::black_box(&hits);
        let t2 = Instant::now();
        if rep >= 5 {
            canon_ns.push((t1 - t0).as_nanos() as u64);
            scan_ns.push((t2 - t1).as_nanos() as u64);
            total_ns.push((t2 - t1).as_nanos() as u64);
        }
    }
    canon_ns.sort_unstable();
    scan_ns.sort_unstable();
    total_ns.sort_unstable();
    Json::obj()
        .put("warmups", 5u64)
        .put("measured", 30u64)
        .put(
            "canonicalize_alone_p50_ns",
            harness::percentile(&canon_ns, 50),
        )
        .put(
            "canonicalize_alone_p95_ns",
            harness::percentile(&canon_ns, 95),
        )
        .put("full_scan_p50_ns", harness::percentile(&scan_ns, 50))
        .put("full_scan_p95_ns", harness::percentile(&scan_ns, 95))
        .put("lexicon_compiled_bytes", lexicon.compiled_bytes() as u64)
}

fn measure_a1_stages(pset: &PatternSet, base: &Vocab, text: &str, name: &str) -> Json {
    let mut fork_ns = Vec::new();
    let mut tokenize_ns = Vec::new();
    let mut match_and_dedup_ns = Vec::new();
    let mut total_ns = Vec::new();
    let mut post_vocab_len = 0u64;

    for rep in 0..35 {
        let t0 = Instant::now();
        let mut vocab = base.fork();
        let t1 = Instant::now();
        let (tokens, sentences) = token::tokenize(text, &mut vocab);
        std::hint::black_box(&sentences);
        let t2 = Instant::now();
        let (candidates, _stats) = matcher_a1::scan_tokens(pset, &tokens);
        let mut per_pattern = vec![0u32; pset.len()];
        for c in &candidates {
            per_pattern[c.pattern_id as usize] += 1;
        }
        std::hint::black_box(&per_pattern);
        let t3 = Instant::now();
        post_vocab_len = vocab.len() as u64;
        if rep >= 5 {
            fork_ns.push((t1 - t0).as_nanos() as u64);
            tokenize_ns.push((t2 - t1).as_nanos() as u64);
            match_and_dedup_ns.push((t3 - t2).as_nanos() as u64);
            total_ns.push((t3 - t0).as_nanos() as u64);
        }
    }
    for v in [
        &mut fork_ns,
        &mut tokenize_ns,
        &mut match_and_dedup_ns,
        &mut total_ns,
    ] {
        v.sort_unstable();
    }

    // Separate per-stage allocation pass.
    alloc::reset();
    alloc::ENABLED.store(true, std::sync::atomic::Ordering::Relaxed);
    let mut tok_vocab = base.fork();
    let (tokens_for_alloc, sentences_for_alloc) = token::tokenize(text, &mut tok_vocab);
    alloc::ENABLED.store(false, std::sync::atomic::Ordering::Relaxed);
    let tok_alloc = alloc::snapshot();
    std::hint::black_box(&sentences_for_alloc);

    alloc::reset();
    alloc::ENABLED.store(true, std::sync::atomic::Ordering::Relaxed);
    let (cands_for_alloc, _) = matcher_a1::scan_tokens(pset, &tokens_for_alloc);
    let mut per_pat = vec![0u32; pset.len()];
    for c in &cands_for_alloc {
        per_pat[c.pattern_id as usize] += 1;
    }
    alloc::ENABLED.store(false, std::sync::atomic::Ordering::Relaxed);
    let match_alloc = alloc::snapshot();
    std::hint::black_box(&per_pat);

    Json::obj()
        .put("inventory", name)
        .put("warmups", 5u64)
        .put("measured", 30u64)
        .put("post_scan_vocab_len", post_vocab_len)
        .put("fork_p50_ns", harness::percentile(&fork_ns, 50))
        .put("tokenize_p50_ns", harness::percentile(&tokenize_ns, 50))
        .put("tokenize_p95_ns", harness::percentile(&tokenize_ns, 95))
        .put(
            "match_and_materialize_p50_ns",
            harness::percentile(&match_and_dedup_ns, 50),
        )
        .put(
            "match_and_materialize_p95_ns",
            harness::percentile(&match_and_dedup_ns, 95),
        )
        .put("total_p50_ns", harness::percentile(&total_ns, 50))
        .put("total_p95_ns", harness::percentile(&total_ns, 95))
        .put("tokenize_allocations", tok_alloc.allocations)
        .put("tokenize_allocated_bytes", tok_alloc.allocated_bytes)
        .put("match_allocations", match_alloc.allocations)
        .put("match_allocated_bytes", match_alloc.allocated_bytes)
}

fn measure_a1_combined_stages(
    lexicon: &Lexicon,
    pset: &PatternSet,
    base: &Vocab,
    text: &str,
    name: &str,
) -> Json {
    let mut canon_ns = Vec::new();
    let mut a0_ns = Vec::new();
    let mut tokenize_ns = Vec::new();
    let mut match_reconcile_ns = Vec::new();
    let mut total_ns = Vec::new();

    for rep in 0..35 {
        let t0 = Instant::now();
        let (canon, offsets) = normalize::canonicalize(text);
        let t1 = Instant::now();
        let mut a0_stats = crate::alex::ScanStats::default();
        let hits = lexicon.scan_canonical(text, &canon, &offsets, &mut a0_stats);
        let t2 = Instant::now();
        let mut vocab = base.fork();
        let (tokens, sentences) = token::tokenize_canonical(text, &canon, &offsets, &mut vocab);
        std::hint::black_box(&sentences);
        let t3 = Instant::now();
        let (candidates, _) = matcher_a1::scan_tokens(pset, &tokens);
        let mut per_pattern = vec![0u32; pset.len()];
        for c in &candidates {
            per_pattern[c.pattern_id as usize] += 1;
        }
        let reconciled = matcher_a1::reconcile_spans(&hits, &candidates);
        std::hint::black_box((&per_pattern, &reconciled));
        let t4 = Instant::now();
        if rep >= 5 {
            canon_ns.push((t1 - t0).as_nanos() as u64);
            a0_ns.push((t2 - t1).as_nanos() as u64);
            tokenize_ns.push((t3 - t2).as_nanos() as u64);
            match_reconcile_ns.push((t4 - t3).as_nanos() as u64);
            total_ns.push((t4 - t0).as_nanos() as u64);
        }
    }
    for v in [
        &mut canon_ns,
        &mut a0_ns,
        &mut tokenize_ns,
        &mut match_reconcile_ns,
        &mut total_ns,
    ] {
        v.sort_unstable();
    }
    Json::obj()
        .put("inventory", name)
        .put("warmups", 5u64)
        .put("measured", 30u64)
        .put("canonicalize_p50_ns", harness::percentile(&canon_ns, 50))
        .put("a0_lexical_p50_ns", harness::percentile(&a0_ns, 50))
        .put(
            "tokenize_only_p50_ns",
            harness::percentile(&tokenize_ns, 50),
        )
        .put(
            "match_and_reconcile_p50_ns",
            harness::percentile(&match_reconcile_ns, 50),
        )
        .put("total_p50_ns", harness::percentile(&total_ns, 50))
        .put("total_p95_ns", harness::percentile(&total_ns, 95))
}

fn build_anchor_atlas(
    text: &str,
    corpus: &Corpus,
    fixture_set: &fixtures::FixtureSet,
) -> Result<Json, String> {
    let df = corpus.freq_map();
    let mut inv_json = Vec::new();
    for (name, size) in [("P16", 16usize), ("P64", 64), ("P256", 256)] {
        let patterns = population::benchmark_population(corpus, size);
        let pset = PatternSet::compile(patterns.clone(), &df, corpus.vocab_len());
        let output = matcher_a1::scan_text(&pset, &corpus.vocab, text)?;
        let row_lens = nonempty_row_lengths(&pset);

        // Per-group exact attribution (re-compiling each group's subset with dense IDs).
        let mut group_rows = Vec::new();
        for group_name in ["rare", "common", "concentrated"] {
            let subset: Vec<Pattern> = patterns
                .iter()
                .filter(|p| p.group == group_name)
                .enumerate()
                .map(|(idx, p)| Pattern {
                    id: idx as u32,
                    spec: p.spec.clone(),
                    items: p.items.clone(),
                    anchor_item: p.anchor_item,
                    anchor_token: p.anchor_token,
                    group: p.group,
                    family: p.family.clone(),
                })
                .collect();
            let sub_pset = PatternSet::compile(subset, &df, corpus.vocab_len());
            let (sub_cands, sub_stats) = matcher_a1::scan_tokens(&sub_pset, &output.tokens);
            let mut freqs: Vec<u32> = sub_pset
                .patterns
                .iter()
                .map(|p| df.get(&p.anchor_token).copied().unwrap_or(0))
                .collect();
            freqs.sort_unstable();
            let pct_checks = if output.stats.triggered_checks == 0 {
                0.0
            } else {
                sub_stats.triggered_checks as f64 / output.stats.triggered_checks as f64
            };
            let pct_slots = if output.stats.slot_alternatives == 0 {
                0.0
            } else {
                sub_stats.slot_alternatives as f64 / output.stats.slot_alternatives as f64
            };
            group_rows.push(
                Json::obj()
                    .put("group", group_name)
                    .put("patterns", sub_pset.len() as u64)
                    .put("distinct_anchors", sub_pset.anchor_count() as u64)
                    .put(
                        "anchor_freq_min",
                        freqs.first().copied().unwrap_or(0) as u64,
                    )
                    .put(
                        "anchor_freq_p50",
                        freqs.get(freqs.len() / 2).copied().unwrap_or(0) as u64,
                    )
                    .put("anchor_freq_max", freqs.last().copied().unwrap_or(0) as u64)
                    .put("anchor_occurrences", sub_stats.anchor_occurrences)
                    .put("triggered_checks", sub_stats.triggered_checks)
                    .put("slot_alternatives", sub_stats.slot_alternatives)
                    .put("raw_candidates", sub_stats.raw_candidates)
                    .put("unique_candidates", sub_cands.len() as u64)
                    .put("unique_spans", sub_stats.unique_spans)
                    .put("sentence_rejected", sub_stats.sentence_rejected)
                    .put("share_of_triggered_checks", pct_checks)
                    .put("share_of_slot_alternatives", pct_slots),
            );
        }

        inv_json.push(
            Json::obj()
                .put("inventory", name)
                .put("workload", "shortrun")
                .put("patterns", pset.len() as u64)
                .put("distinct_anchors", pset.anchor_count() as u64)
                .put("compiled_bytes", pset.compiled_bytes() as u64)
                .put("csr_row_len_min", row_lens.first().copied().unwrap_or(0))
                .put("csr_row_len_p50", harness::percentile(&row_lens, 50))
                .put("csr_row_len_p95", harness::percentile(&row_lens, 95))
                .put("csr_row_len_max", row_lens.last().copied().unwrap_or(0))
                .put("anchor_occurrences", output.stats.anchor_occurrences)
                .put("triggered_checks", output.stats.triggered_checks)
                .put("slot_alternatives", output.stats.slot_alternatives)
                .put("raw_candidates", output.stats.raw_candidates)
                .put("unique_candidates", output.stats.unique_candidates)
                .put("unique_spans", output.stats.unique_spans)
                .put("sentence_rejected", output.stats.sentence_rejected)
                .put("groups", Json::Arr(group_rows)),
        );
    }

    // FX on fixtures.
    let base = harness::fixture_vocab(fixture_set);
    let f_freq = harness::fixture_freq(fixture_set);
    let fx_pset = PatternSet::compile(fixture_set.patterns.clone(), &f_freq, base.base_len());
    let fx_row_lens = nonempty_row_lengths(&fx_pset);
    let mut fx_stats = MatchStats::default();
    let mut fx_cands: Vec<Candidate> = Vec::new();
    for doc in &fixture_set.docs {
        let out = matcher_a1::scan_text(&fx_pset, &base, &doc.text)?;
        fx_stats.tokens += out.stats.tokens;
        fx_stats.sentences += out.stats.sentences;
        fx_stats.anchor_occurrences += out.stats.anchor_occurrences;
        fx_stats.triggered_checks += out.stats.triggered_checks;
        fx_stats.slot_alternatives += out.stats.slot_alternatives;
        fx_stats.raw_candidates += out.stats.raw_candidates;
        fx_stats.unique_candidates += out.stats.unique_candidates;
        fx_stats.unique_spans += out.stats.unique_spans;
        fx_stats.sentence_rejected += out.stats.sentence_rejected;
        fx_cands.extend(out.candidates);
    }
    let mut top_anchors: BTreeMap<u32, usize> = BTreeMap::new();
    for p in &fx_pset.patterns {
        if let Item::Literal(id) = p.items[p.anchor_item as usize] {
            *top_anchors.entry(id).or_insert(0) += 1;
        }
    }
    inv_json.push(
        Json::obj()
            .put("inventory", "FX")
            .put("workload", "fixtures")
            .put("patterns", fx_pset.len() as u64)
            .put("distinct_anchors", fx_pset.anchor_count() as u64)
            .put("compiled_bytes", fx_pset.compiled_bytes() as u64)
            .put("csr_row_len_min", fx_row_lens.first().copied().unwrap_or(0))
            .put("csr_row_len_p50", harness::percentile(&fx_row_lens, 50))
            .put("csr_row_len_p95", harness::percentile(&fx_row_lens, 95))
            .put("csr_row_len_max", fx_row_lens.last().copied().unwrap_or(0))
            .put("anchor_occurrences", fx_stats.anchor_occurrences)
            .put("triggered_checks", fx_stats.triggered_checks)
            .put("slot_alternatives", fx_stats.slot_alternatives)
            .put("raw_candidates", fx_stats.raw_candidates)
            .put("unique_candidates", fx_stats.unique_candidates)
            .put("unique_spans", fx_stats.unique_spans)
            .put("sentence_rejected", fx_stats.sentence_rejected)
            .put("groups", Json::Arr(Vec::new())),
    );

    Ok(Json::obj()
        .put("contract", "dv00a.anchor-atlas/v1")
        .put("inventories", Json::Arr(inv_json)))
}

fn nonempty_row_lengths(pset: &PatternSet) -> Vec<u64> {
    let mut lens: Vec<u64> = pset
        .anchor_offsets
        .windows(2)
        .filter_map(|w| {
            let d = (w[1] - w[0]) as u64;
            if d > 0 {
                Some(d)
            } else {
                None
            }
        })
        .collect();
    lens.sort_unstable();
    lens
}
