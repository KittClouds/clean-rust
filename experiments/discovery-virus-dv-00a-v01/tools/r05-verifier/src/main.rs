use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;

use dv00a::alex::{EntityKind as DvKind, Entry as DvEntry, Resolution as DvRes, SurfaceSource as DvSrc};
use dv00a::fixtures;
use dv00a::harness;
use dv00a::json::Json;
use dv00a::matcher_a1;
use dv00a::pattern::PatternSet;
use dv00a::population;
use dv00a::token;
use phoenix_alex::{Entry as R05Entry, Lexicon as R05Lexicon, Resolution as R05Res, SurfaceSource as R05Src};
use phoenix_analysis_contract::open_structural_artifact;
use phoenix_scene_contract::EntityKind as R05Kind;

fn map_kind(kind: DvKind) -> R05Kind {
    match kind {
        DvKind::Character => R05Kind::Character,
        DvKind::Location => R05Kind::Location,
        DvKind::Npc => R05Kind::Npc,
        DvKind::Faction => R05Kind::Faction,
        DvKind::Event => R05Kind::Event,
        DvKind::Concept => R05Kind::Concept,
        DvKind::Network => R05Kind::Network,
        DvKind::Creature => R05Kind::Creature,
        DvKind::Custom => R05Kind::Custom,
    }
}

fn to_r05_entries(entries: &[DvEntry]) -> Vec<R05Entry> {
    entries
        .iter()
        .map(|e| R05Entry {
            id: e.id,
            label: e.label.clone(),
            aliases: e.aliases.clone(),
            kind: map_kind(e.kind),
        })
        .collect()
}

fn src_str(s: DvSrc) -> &'static str {
    s.as_str()
}

fn r05_src_str(s: R05Src) -> &'static str {
    match s {
        R05Src::Label => "label",
        R05Src::Alias => "alias",
        R05Src::Derived => "derived",
    }
}

fn dv_res_key(r: &DvRes) -> String {
    match r {
        DvRes::Unique(id) => format!("u:{id}"),
        DvRes::Ambiguous(ids) => format!(
            "a:{}",
            ids.iter().map(|i| i.to_string()).collect::<Vec<_>>().join(",")
        ),
    }
}

fn r05_res_key(r: &R05Res) -> String {
    match r {
        R05Res::Unique(id) => format!("u:{id}"),
        R05Res::Ambiguous(ids) => format!(
            "a:{}",
            ids.iter().map(|i| i.to_string()).collect::<Vec<_>>().join(",")
        ),
    }
}

fn diff_hits(
    label: &str,
    text: &str,
    dv_lex: &dv00a::alex::Lexicon,
    r05_lex: &R05Lexicon,
) -> (usize, usize, usize, Vec<String>) {
    let dv_hits = dv_lex.scan(text);
    let r05_hits = r05_lex.scan(text);
    let mut mismatches = 0usize;
    let mut examples = Vec::new();
    let max_len = dv_hits.len().max(r05_hits.len());
    for i in 0..max_len {
        let a = dv_hits.get(i);
        let b = r05_hits.get(i);
        let same = match (a, b) {
            (Some(a), Some(b)) => {
                a.start == b.start
                    && a.end == b.end
                    && src_str(a.source) == r05_src_str(b.source)
                    && dv_res_key(&a.resolution) == r05_res_key(&b.resolution)
            }
            _ => false,
        };
        if !same {
            mismatches += 1;
            if examples.len() < 8 {
                examples.push(format!(
                    "{label}[{i}]: dv={:?} r05={:?}",
                    a.map(|h| (h.start, h.end, src_str(h.source), dv_res_key(&h.resolution))),
                    b.map(|h| (h.start, h.end, r05_src_str(h.source), r05_res_key(&h.resolution))),
                ));
            }
        }
    }
    (dv_hits.len(), r05_hits.len(), mismatches, examples)
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.len() != 4 {
        return Err("usage: dv00a-r05-verifier <shortrun.md> <registry.json> <structural.pnss> <out_dir>".into());
    }
    let source_path = Path::new(&args[0]);
    let registry_path = Path::new(&args[1]);
    let structural_path = Path::new(&args[2]);
    let out_dir = Path::new(&args[3]);
    std::fs::create_dir_all(out_dir)?;

    let (_, text) = harness::load_source(source_path)?;
    let reg = harness::load_registry(registry_path)?;

    // 1. Exact R05 Behavioral Diff (hit-by-hit on Shortrun and all 72 fixture docs).
    let dv_lex = dv00a::alex::Lexicon::build(&reg.entities)?;
    let r05_entries = to_r05_entries(&reg.entities);
    let r05_lex = R05Lexicon::build(&r05_entries)?;

    let (sr_dv_n, sr_r05_n, sr_mis, sr_ex) = diff_hits("shortrun", &text, &dv_lex, &r05_lex);

    let fixture_set = fixtures::generate(6);
    let dv_fix_lex = dv00a::alex::Lexicon::build(&fixture_set.entries)?;
    let r05_fix_lex = R05Lexicon::build(&to_r05_entries(&fixture_set.entries))?;
    let mut fix_dv_n = 0usize;
    let mut fix_r05_n = 0usize;
    let mut fix_mis = 0usize;
    let mut fix_ex = Vec::new();
    for doc in &fixture_set.docs {
        let (dn, rn, m, ex) = diff_hits(&doc.doc_id, &doc.text, &dv_fix_lex, &r05_fix_lex);
        fix_dv_n += dn;
        fix_r05_n += rn;
        fix_mis += m;
        for e in ex {
            if fix_ex.len() < 8 {
                fix_ex.push(e);
            }
        }
    }

    let diff_report = Json::obj()
        .put("contract", "dv00a.r05-behavioral-diff/v1")
        .put(
            "r05_crate_path",
            "C:/code land/phoenix-library-shell-integrated-20261203/crates/phoenix-alex",
        )
        .put("exact_hit_by_hit_parity", sr_mis == 0 && fix_mis == 0)
        .put(
            "shortrun",
            Json::obj()
                .put("dv00a_surfaces", dv_lex.surface_count() as u64)
                .put("r05_surfaces", r05_lex.surface_count() as u64)
                .put("dv00a_hits", sr_dv_n as u64)
                .put("r05_hits", sr_r05_n as u64)
                .put("hit_mismatches", sr_mis as u64)
                .put("examples", Json::Arr(sr_ex.into_iter().map(Json::Str).collect())),
        )
        .put(
            "fixtures",
            Json::obj()
                .put("documents", fixture_set.docs.len() as u64)
                .put("dv00a_surfaces", dv_fix_lex.surface_count() as u64)
                .put("r05_surfaces", r05_fix_lex.surface_count() as u64)
                .put("dv00a_hits", fix_dv_n as u64)
                .put("r05_hits", fix_r05_n as u64)
                .put("hit_mismatches", fix_mis as u64)
                .put("examples", Json::Arr(fix_ex.into_iter().map(Json::Str).collect())),
        );
    std::fs::write(out_dir.join("R05-ALEX-BEHAVIORAL-DIFF.json"), diff_report.pretty())?;

    // 2. Exact Sentence Geometry Reconciliation (1,728 DV-00A vs 2,361 R05).
    let artifact = open_structural_artifact(structural_path)?;
    let structural = artifact.structural();
    let r05_sentences: Vec<(u32, u32)> = structural
        .sentences
        .iter()
        .map(|s| (s.start, s.end))
        .collect();
    let dv_sentences = token::sentence_ranges(&text);

    // Compare boundary split points (trimmed end offsets, normalized to non-empty sentence boundaries).
    let mut r05_trimmed: Vec<(u32, u32)> = Vec::with_capacity(r05_sentences.len());
    for &(s, e) in &r05_sentences {
        let slice = &text[s as usize..e as usize];
        let lead = slice.len() - slice.trim_start().len();
        let trail = slice.len() - slice.trim_end().len();
        let ts = s + lead as u32;
        let te = e - trail as u32;
        if ts < te {
            r05_trimmed.push((ts, te));
        }
    }
    let mut dv_trimmed: Vec<(u32, u32)> = Vec::with_capacity(dv_sentences.len());
    for &(s, e) in &dv_sentences {
        let slice = &text[s as usize..e as usize];
        let lead = slice.len() - slice.trim_start().len();
        let trail = slice.len() - slice.trim_end().len();
        let ts = s + lead as u32;
        let te = e - trail as u32;
        if ts < te {
            dv_trimmed.push((ts, te));
        }
    }

    let dv_ends: BTreeSet<u32> = dv_trimmed.iter().map(|&(_, e)| e).collect();
    let r05_ends: BTreeSet<u32> = r05_trimmed.iter().map(|&(_, e)| e).collect();

    let mut r05_only_cats: BTreeMap<&'static str, u64> = BTreeMap::new();
    let mut r05_only_examples: BTreeMap<&'static str, Vec<String>> = BTreeMap::new();
    for &(s, e) in &r05_trimmed {
        if dv_ends.contains(&e) {
            continue;
        }
        let slice = &text[s as usize..e as usize];
        let tail: String = slice.chars().rev().take(24).collect::<String>().chars().rev().collect();
        let after = &text[e as usize..];
        let next_non_ws = after.chars().find(|c| !c.is_whitespace());
        let starts_with_nl_after = after.starts_with('\n') || after.starts_with("\r\n");
        let cat = if slice.ends_with('\u{201d}') || slice.ends_with('\u{2019}') {
            if slice.contains('\u{2026}') {
                "closing_quote_after_ellipsis"
            } else {
                "closing_curly_quote_after_punct"
            }
        } else if slice.ends_with('\u{2026}') {
            "unicode_ellipsis_without_ascii_punct"
        } else if starts_with_nl_after && !slice.ends_with(['.', '!', '?']) {
            if slice.starts_with('#') || slice.starts_with("Chapter ") {
                "heading_or_title_single_newline"
            } else {
                "single_newline_break_without_terminal_punct"
            }
        } else if slice.ends_with(['.', '!', '?']) && next_non_ws.is_some() {
            "punct_before_non_ascii_or_unsplit_token"
        } else {
            "other_r05_boundary"
        };
        *r05_only_cats.entry(cat).or_insert(0) += 1;
        let exs = r05_only_examples.entry(cat).or_default();
        if exs.len() < 3 {
            exs.push(format!("[{s}..{e}] ...{tail:?}"));
        }
    }

    let mut dv_only_cats: BTreeMap<&'static str, u64> = BTreeMap::new();
    let mut dv_only_examples: BTreeMap<&'static str, Vec<String>> = BTreeMap::new();
    for &(s, e) in &dv_trimmed {
        if r05_ends.contains(&e) {
            continue;
        }
        let slice = &text[s as usize..e as usize];
        let tail: String = slice.chars().rev().take(24).collect::<String>().chars().rev().collect();
        let cat = if slice.ends_with("Mr.")
            || slice.ends_with("Mrs.")
            || slice.ends_with("Ms.")
            || slice.ends_with("Dr.")
            || slice.ends_with("St.")
        {
            "abbreviation_period_split_by_dv00a"
        } else if slice.ends_with('.') && slice.matches('.').count() >= 2 && slice.ends_with("...") {
            "ascii_ellipsis_or_abbrev"
        } else {
            "other_dv00a_only_boundary"
        };
        *dv_only_cats.entry(cat).or_insert(0) += 1;
        let exs = dv_only_examples.entry(cat).or_default();
        if exs.len() < 3 {
            exs.push(format!("[{s}..{e}] ...{tail:?}"));
        }
    }

    // Measure downstream A1 impact: re-tag the exact token stream with R05 sentence IDs
    // (without changing DV-00A's own sentence policy) and compare P16/P64/P256 candidates!
    let corpus = population::analyze_corpus(&text);
    let df = corpus.freq_map();
    let mut r05_tokens = corpus.tokens.clone();
    let mut cursor = 0usize;
    for tok in &mut r05_tokens {
        while cursor + 1 < r05_sentences.len() && r05_sentences[cursor + 1].0 <= tok.start_byte {
            cursor += 1;
        }
        tok.sentence_id = cursor as u32;
    }

    let mut impact_rows = Vec::new();
    for (name, size) in [("P16", 16usize), ("P64", 64), ("P256", 256)] {
        let patterns = population::benchmark_population(&corpus, size);
        let pset = PatternSet::compile(patterns, &df, corpus.vocab_len());
        let (dv_cands, dv_stats) = matcher_a1::scan_tokens(&pset, &corpus.tokens);
        let (r05_cands, r05_stats) = matcher_a1::scan_tokens(&pset, &r05_tokens);

        let dv_spans: BTreeSet<(u32, u32, u32)> = dv_cands
            .iter()
            .map(|c| (c.start_byte, c.end_byte, c.pattern_id))
            .collect();
        let r05_spans: BTreeSet<(u32, u32, u32)> = r05_cands
            .iter()
            .map(|c| (c.start_byte, c.end_byte, c.pattern_id))
            .collect();
        let in_dv_only: Vec<_> = dv_spans.difference(&r05_spans).take(5).map(|&(s, e, p)| {
            format!("pat={p} [{s}..{e}] {:?}", &text[s as usize..e as usize])
        }).collect();
        let in_r05_only: Vec<_> = r05_spans.difference(&dv_spans).take(5).map(|&(s, e, p)| {
            format!("pat={p} [{s}..{e}] {:?}", &text[s as usize..e as usize])
        }).collect();

        impact_rows.push(
            Json::obj()
                .put("inventory", name)
                .put("dv00a_unique_candidates", dv_cands.len() as u64)
                .put("r05_boundary_unique_candidates", r05_cands.len() as u64)
                .put("dv00a_sentence_rejected", dv_stats.sentence_rejected)
                .put("r05_boundary_sentence_rejected", r05_stats.sentence_rejected)
                .put(
                    "candidates_in_dv_only_count",
                    dv_spans.difference(&r05_spans).count() as u64,
                )
                .put(
                    "candidates_in_r05_only_count",
                    r05_spans.difference(&dv_spans).count() as u64,
                )
                .put("dv_only_examples", Json::Arr(in_dv_only.into_iter().map(Json::Str).collect()))
                .put("r05_only_examples", Json::Arr(in_r05_only.into_iter().map(Json::Str).collect())),
        );
    }

    let r05_cat_json = r05_only_cats.into_iter().fold(Json::obj(), |acc, (k, v)| {
        let exs = r05_only_examples.remove(k).unwrap_or_default();
        acc.put(
            k,
            Json::obj()
                .put("count", v)
                .put("examples", Json::Arr(exs.into_iter().map(Json::Str).collect())),
        )
    });
    let dv_cat_json = dv_only_cats.into_iter().fold(Json::obj(), |acc, (k, v)| {
        let exs = dv_only_examples.remove(k).unwrap_or_default();
        acc.put(
            k,
            Json::obj()
                .put("count", v)
                .put("examples", Json::Arr(exs.into_iter().map(Json::Str).collect())),
        )
    });

    let recon = Json::obj()
        .put("contract", "dv00a.sentence-geometry-reconciliation/v1")
        .put("dv00a_sentence_count", dv_sentences.len() as u64)
        .put("r05_sentence_count", r05_sentences.len() as u64)
        .put("dv00a_trimmed_nonempty", dv_trimmed.len() as u64)
        .put("r05_trimmed_nonempty", r05_trimmed.len() as u64)
        .put(
            "shared_trimmed_end_boundaries",
            dv_ends.intersection(&r05_ends).count() as u64,
        )
        .put("r05_only_boundaries", r05_cat_json)
        .put("dv00a_only_boundaries", dv_cat_json)
        .put("a1_candidate_impact", Json::Arr(impact_rows));
    std::fs::write(out_dir.join("SENTENCE-GEOMETRY-RECONCILIATION.json"), recon.pretty())?;

    println!(
        "R05 diff: shortrun mismatches={sr_mis}, fixtures mismatches={fix_mis}; sentences dv={} r05={}",
        dv_sentences.len(),
        r05_sentences.len()
    );
    Ok(())
}
