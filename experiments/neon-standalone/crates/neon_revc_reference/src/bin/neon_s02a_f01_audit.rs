//! NEON-S02-A-F01 Rust Exact Guard & Full-Pool BM25F Exporter
//!
//! Zero edits to any S00, S01, or S02-A file. Refuses any protected path.
//! Exports:
//! 1. Exact Rust guard & QPS matrices on ALL 104 frozen safety cases (20 RevC + 48 It3 + 36 It0),
//!    evaluated over the FULL doc set of each suite so Python S02-A-F01 can audit L0, A123,
//!    CharNgram, and their complete deduplicated union with exact Rust guard decisions.
//! 2. Exact QPS V2.01 BM25F scores over the complete 150-doc exhaustive corpus with both
//!    default `coverage_floor = 0.20` and scoring-only `coverage_floor = 0.0` (used read-only
//!    later by S02-B B2 full-pool BM25F scoring without modifying discovery!).

use std::collections::{HashMap, HashSet};
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, Context, Result};
use neon_lexical_substrate::{
    DocumentInput, Expansion, FieldConfig, QpsBuilder, QpsConfig, QpsIndex, QueryGroup, SearchHit,
    SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use neon_revc_reference::alt_eval::{
    build_inflection_buckets, tokenize_literal_tokens, CorpusLexicon, DatasetLexicon,
    LITERAL_WEIGHT, TOP_K,
};
use neon_revc_reference::rev_c_safety::{
    analyze_query_protection, compute_doc_biomedical_mask, doc_covers_protected_from_tokens,
    doc_meets_orig_coverage_floor, doc_tokens_cover_compound_span, gen_a123_combined_rev_b,
    tokenize_doc_fields, OrigCovMode, ProtectedCompoundSpan, QueryProtectionProfile,
    QueryRewriteCoverageMap, RevBGuardMode,
};
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
struct ExhaustiveCorpusFile {
    docs: Vec<ExhaustiveDoc>,
}

#[derive(Debug, Deserialize)]
struct ExhaustiveDoc {
    doc_id: String,
    title: String,
    text: String,
}

#[derive(Debug, Deserialize)]
struct ExhaustiveQueriesFile {
    queries: Vec<ExhaustiveQuery>,
}

#[derive(Debug, Deserialize)]
struct ExhaustiveQuery {
    query_id: String,
    query_text: String,
}

#[derive(Debug, Deserialize)]
struct It3SafetyCase {
    id: String,
    category: String,
    expected_admit: bool,
    query: String,
    target_doc: String,
}

#[derive(Debug, Deserialize)]
struct It0AdvCase {
    id: String,
    #[serde(default)]
    category: String,
    expected_gate: String,
    query: String,
    target_doc: String,
}

fn ensure_opened_only(path: &Path) -> Result<()> {
    let low = path.to_string_lossy().to_lowercase();
    for bad in ["validation", "held_out", "heldout", "witness", "ff-wtns"] {
        if low.contains(bad) {
            bail!(
                "S02-A-F01 custody error: refused protected path {}",
                path.display()
            );
        }
    }
    Ok(())
}

fn build_union_lexicon(lex: &CorpusLexicon) -> DatasetLexicon {
    let mut df: HashMap<String, u64> = HashMap::new();
    let mut n_docs = 0usize;
    for ds in lex.datasets.values() {
        n_docs += ds.n_docs;
        for (k, &v) in &ds.df {
            *df.entry(k.clone()).or_insert(0) += v;
        }
    }
    let idf: HashMap<String, f64> = df
        .iter()
        .map(|(k, &v)| {
            (
                k.clone(),
                (((n_docs as f64) + 1.0) / ((v as f64) + 1.0)).ln() + 1.0,
            )
        })
        .collect();
    let stems = build_inflection_buckets(&df);
    DatasetLexicon {
        n_docs,
        df,
        idf,
        stems,
    }
}

fn run_literal_query_k(
    index: &QpsIndex,
    tokens: &[String],
    limit: usize,
    scratch: &mut SearchScratch,
    hits: &mut Vec<SearchHit>,
) -> Result<Vec<(u64, f32)>> {
    if tokens.is_empty() {
        return Ok(Vec::new());
    }
    let single_exps: Vec<[Expansion<'_>; 1]> = tokens
        .iter()
        .map(|t| {
            [Expansion {
                term: t.as_str(),
                quality: LITERAL_WEIGHT,
            }]
        })
        .collect();
    let groups: Vec<QueryGroup<'_>> = single_exps
        .iter()
        .map(|exps| QueryGroup { expansions: exps })
        .collect();
    hits.clear();
    index.search_groups_into(&groups, limit, scratch, hits)?;
    Ok(hits.iter().map(|h| (h.external_id, h.score)).collect())
}

fn run_alternates_for_query_k(
    index: &QpsIndex,
    alt_texts: &[String],
    limit: usize,
    scratch: &mut SearchScratch,
    hits: &mut Vec<SearchHit>,
) -> Result<Vec<(u64, f32)>> {
    let mut best: HashMap<u64, f32> = HashMap::new();
    for alt in alt_texts.iter().take(2) {
        let toks = tokenize_literal_tokens(alt);
        if toks.is_empty() {
            continue;
        }
        let res = run_literal_query_k(index, &toks, limit, scratch, hits)?;
        for (doc, sc) in res {
            best.entry(doc)
                .and_modify(|e| {
                    if sc > *e {
                        *e = sc;
                    }
                })
                .or_insert(sc);
        }
    }
    let mut merged: Vec<(u64, f32)> = best.into_iter().collect();
    merged.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    if merged.len() > limit {
        merged.truncate(limit);
    }
    Ok(merged)
}

struct ProtectedItemSummary {
    compound_spans: Vec<ProtectedCompoundSpan>,
    standalone_tokens: Vec<String>,
    k_items: usize,
}

fn extract_protected_items(profile: &QueryProtectionProfile) -> ProtectedItemSummary {
    let mut in_compound: HashSet<&str> = HashSet::new();
    for sp in &profile.compound_spans {
        for t in &sp.tokens {
            in_compound.insert(t.as_str());
        }
    }
    let mut standalone = Vec::new();
    for t in &profile.non_bio_protected_tokens {
        if !in_compound.contains(t.as_str()) {
            standalone.push(t.clone());
        }
    }
    for t in &profile.bio_only_protected_tokens {
        if !in_compound.contains(t.as_str()) && !standalone.contains(t) {
            standalone.push(t.clone());
        }
    }
    let k_items = profile.compound_spans.len() + standalone.len();
    ProtectedItemSummary {
        compound_spans: profile.compound_spans.clone(),
        standalone_tokens: standalone,
        k_items,
    }
}

fn is_bare_numeric(tok: &str) -> bool {
    !tok.is_empty() && tok.chars().all(|c| c.is_ascii_digit())
}

fn doc_has_compound_conflict(doc_tokens: &[String], span: &ProtectedCompoundSpan) -> bool {
    let m = span.tokens.len();
    if m < 2 || doc_tokens.len() < m {
        return false;
    }
    let s0 = span.tokens[0].as_str();
    let slast = span.tokens[m - 1].as_str();
    for win in doc_tokens.windows(m) {
        if win.iter().any(|w| w.is_empty()) || win == span.tokens.as_slice() {
            continue;
        }
        if m == 2 {
            if win[0] == s0
                && win[1] != span.tokens[1]
                && win[1].chars().any(|c| c.is_ascii_digit())
                && span.tokens[1].chars().any(|c| c.is_ascii_digit())
            {
                return true;
            }
        } else {
            if (win[0] == s0 && win[m - 1] == slast)
                || (win[0] == s0 && win[1] == span.tokens[1] && win[m - 1] != slast)
            {
                return true;
            }
        }
    }
    false
}

/// Returns `(pass_multientity_inspectable, is_hard_accepted, matched_anchors)`.
fn eval_multientity_with_anchors(
    doc_tokens: &[String],
    profile: &QueryProtectionProfile,
    items: &ProtectedItemSummary,
) -> (bool, bool, Vec<String>) {
    let (doc_bio_mask, _) = compute_doc_biomedical_mask(doc_tokens);
    let mut matched_anchors = Vec::new();
    let mut has_conflict = false;

    for sp in &items.compound_spans {
        if doc_tokens_cover_compound_span(doc_tokens, &sp.tokens) {
            matched_anchors.push(sp.raw_surface.clone());
        } else if doc_has_compound_conflict(doc_tokens, sp) {
            has_conflict = true;
        }
    }
    for tok in &items.standalone_tokens {
        let found = doc_tokens.iter().enumerate().any(|(idx, dt)| {
            !doc_bio_mask[idx]
                && (dt == tok || (dt.contains('_') && dt.split('_').any(|sub| sub == tok)))
        });
        if found {
            matched_anchors.push(tok.clone());
        }
    }

    if items.k_items == 0 {
        return (true, true, matched_anchors);
    }
    if doc_covers_protected_from_tokens(doc_tokens, profile, RevBGuardMode::StrictRevB) {
        return (true, true, matched_anchors);
    }
    if items.k_items <= 1 || has_conflict {
        return (false, false, matched_anchors);
    }
    let has_strong_anchor = items
        .compound_spans
        .iter()
        .any(|sp| doc_tokens_cover_compound_span(doc_tokens, &sp.tokens))
        || items.standalone_tokens.iter().any(|tok| {
            !is_bare_numeric(tok)
                && doc_tokens.iter().enumerate().any(|(idx, dt)| {
                    !doc_bio_mask[idx]
                        && (dt == tok || (dt.contains('_') && dt.split('_').any(|sub| sub == tok)))
                })
        });
    (has_strong_anchor, false, matched_anchors)
}

#[derive(Debug, Serialize)]
struct SafetyDocGuard {
    doc_idx: usize,
    in_l0: bool,
    l0_rank: Option<usize>,
    in_a123: bool,
    a123_rank: Option<usize>,
    pass_prot_strict: bool,
    pass_orig_cov: bool,
    pass_revc: bool,
    pass_multientity: bool,
    is_hard_accepted: bool,
    matched_anchors: Vec<String>,
}

#[derive(Debug, Serialize)]
struct SafetyCaseExport {
    case_id: String,
    category: String,
    expected_admit: bool,
    query: String,
    target_doc_idx: usize,
    target_doc: String,
    k_protected_items: usize,
    has_explicit_protected_identity: bool,
    alt_queries: Vec<String>,
    l0_ranked: Vec<usize>,
    a123_ranked: Vec<usize>,
    target_guard: SafetyDocGuard,
    all_docs_guards: Vec<SafetyDocGuard>,
}

#[derive(Debug, Serialize)]
struct SafetySuiteExport {
    suite_name: String,
    docs: Vec<String>,
    cases: Vec<SafetyCaseExport>,
}

fn export_safety_suite(
    suite_name: &str,
    specs: &[(String, String, bool, String, String)],
    union_lex: &DatasetLexicon,
) -> Result<SafetySuiteExport> {
    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        maximum_candidate_pool: 256,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
    let mut docs = Vec::with_capacity(specs.len());
    let mut docs_toks = Vec::with_capacity(specs.len());
    for (idx, (_, _, _, _, doc)) in specs.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &["", doc.as_str()],
        })?;
        docs.push(doc.clone());
        docs_toks.push(tokenize_doc_fields("", doc));
    }
    let index = builder.build()?;
    let mut scratch = SearchScratch::with_document_capacity(specs.len(), MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(256);

    let mut cases = Vec::with_capacity(specs.len());
    for (idx, (cid, cat, exp_admit, q, doc)) in specs.iter().enumerate() {
        let l0_hits = run_literal_query_k(
            &index,
            &tokenize_literal_tokens(q),
            TOP_K,
            &mut scratch,
            &mut hits_buf,
        )?;
        let l0_map: HashMap<u64, usize> = l0_hits
            .iter()
            .enumerate()
            .map(|(r, &(d, _))| (d, r + 1))
            .collect();
        let p = analyze_query_protection(q);
        let p_items = extract_protected_items(&p);
        let alts = gen_a123_combined_rev_b(q, union_lex);
        let cmap = QueryRewriteCoverageMap::build(&p, &alts);
        let a123_hits = if !alts.is_empty() {
            run_alternates_for_query_k(&index, &alts, TOP_K, &mut scratch, &mut hits_buf)?
        } else {
            Vec::new()
        };
        let a123_map: HashMap<u64, usize> = a123_hits
            .iter()
            .enumerate()
            .map(|(r, &(d, _))| (d, r + 1))
            .collect();
        let check_cov = cmap.min_required_orig_groups > 1;

        let mut all_guards = Vec::with_capacity(specs.len());
        for d in 0..specs.len() {
            let dt = &docs_toks[d];
            let pass_prot = doc_covers_protected_from_tokens(dt, &p, RevBGuardMode::StrictRevB);
            let pass_cov =
                !check_cov || doc_meets_orig_coverage_floor(dt, &cmap, OrigCovMode::RewriteCredit);
            let (pass_multi, is_hard, anchors) = eval_multientity_with_anchors(dt, &p, &p_items);
            all_guards.push(SafetyDocGuard {
                doc_idx: d,
                in_l0: l0_map.contains_key(&(d as u64)),
                l0_rank: l0_map.get(&(d as u64)).copied(),
                in_a123: a123_map.contains_key(&(d as u64)),
                a123_rank: a123_map.get(&(d as u64)).copied(),
                pass_prot_strict: pass_prot,
                pass_orig_cov: pass_cov,
                pass_revc: pass_prot && pass_cov,
                pass_multientity: pass_multi,
                is_hard_accepted: is_hard,
                matched_anchors: anchors,
            });
        }

        let tg = &all_guards[idx];
        let target_guard = SafetyDocGuard {
            doc_idx: tg.doc_idx,
            in_l0: tg.in_l0,
            l0_rank: tg.l0_rank,
            in_a123: tg.in_a123,
            a123_rank: tg.a123_rank,
            pass_prot_strict: tg.pass_prot_strict,
            pass_orig_cov: tg.pass_orig_cov,
            pass_revc: tg.pass_revc,
            pass_multientity: tg.pass_multientity,
            is_hard_accepted: tg.is_hard_accepted,
            matched_anchors: tg.matched_anchors.clone(),
        };

        cases.push(SafetyCaseExport {
            case_id: cid.clone(),
            category: cat.clone(),
            expected_admit: *exp_admit,
            query: q.clone(),
            target_doc_idx: idx,
            target_doc: doc.clone(),
            k_protected_items: p_items.k_items,
            has_explicit_protected_identity: p_items.k_items > 0 || p.has_explicit_bio_mention,
            alt_queries: alts,
            l0_ranked: l0_hits.iter().map(|x| x.0 as usize).collect(),
            a123_ranked: a123_hits.iter().map(|x| x.0 as usize).collect(),
            target_guard,
            all_docs_guards: all_guards,
        });
    }

    Ok(SafetySuiteExport {
        suite_name: suite_name.to_string(),
        docs,
        cases,
    })
}

#[derive(Debug, Serialize)]
struct ExhQueryAuxExport {
    query_id: String,
    protected_items_list: Vec<String>,
    matched_anchors_by_doc: Vec<Vec<String>>,
    bm25f_fullpool_zero_floor_scores: Vec<f32>,
    bm25f_default_floor_scores: Vec<f32>,
    qps_l0_latency_us: f64,
}

#[derive(Debug, Serialize)]
struct F01RustAuditBundle {
    schema: &'static str,
    runtime_seconds: f64,
    safety_suites: Vec<SafetySuiteExport>,
    exhaustive_150x40_aux: Vec<ExhQueryAuxExport>,
}

fn main() -> Result<()> {
    let t0 = Instant::now();
    let root = PathBuf::from(r"c:\code land\clean-rust");
    let inst_dir = root.join(r"experiments\neon-standalone\instrument");
    let corpus_p = inst_dir.join("s01_exhaustive_corpus.json");
    let queries_p = inst_dir.join("s01_exhaustive_queries.json");
    let lexicon_path =
        root.join(r"experiments\phoenix-contextual-retrieval-02\cache\corpus_lexicon.json");
    let it3_suite_path =
        root.join(r"experiments\phoenix-contextual-retrieval-03\phoenix_it3_safety_suite.jsonl");
    let it0_suite_path = root.join(r"experiments\phoenix-contextual-retrieval-00\artifacts\phoenix_dev_adversarial_suite.jsonl");

    for p in [
        &corpus_p,
        &queries_p,
        &lexicon_path,
        &it3_suite_path,
        &it0_suite_path,
    ] {
        ensure_opened_only(p)?;
    }

    let lexicon =
        CorpusLexicon::from_json_path(&lexicon_path).context("load opened DEV lexicon")?;
    let union_lex = build_union_lexicon(&lexicon);

    // 1. Export all 3 frozen safety suites (20 + 48 + 36 = 104 cases)
    let revc_specs: Vec<(String, String, bool, String, String)> = vec![
        (
            "revc_neg_01",
            "compound_id_neg",
            false,
            "Does background compaction supersede checkpoint-seal-v3?",
            "Module checkpoint-init-v3 verified seal integrity during compaction.",
        ),
        (
            "revc_neg_02",
            "compound_id_neg",
            false,
            "Does background compaction supersede checkpoint-seal-v3?",
            "Background compaction runs on other-module-v3 without checkpointing.",
        ),
        (
            "revc_neg_03",
            "compound_id_neg",
            false,
            "Inspect shard-worker-01 replay latency.",
            "Node shard-backup-01 restarted worker threads during replay latency check.",
        ),
        (
            "revc_neg_04",
            "compound_id_neg",
            false,
            "Audit release-bundle-v2 manifest signature.",
            "Release script verified bundle metadata on archive-v2 manifest.",
        ),
        (
            "revc_neg_05",
            "compound_id_neg",
            false,
            "Check policy-v2-gate admission rules.",
            "Policy router applied v2 admission gate rules across shards.",
        ),
        (
            "revc_neg_06",
            "compound_id_neg",
            false,
            "Verify bonsai-lfm3-09 checkpoint weights.",
            "Bonsai run 09 exported lfm3 encoder checkpoint weights.",
        ),
        (
            "revc_neg_07",
            "compound_id_neg",
            false,
            "Inspect epoch-ledger-2025 sealing delay.",
            "Ledger replay sealed epoch snapshot from 2025 delay log.",
        ),
        (
            "revc_neg_08",
            "compound_id_neg",
            false,
            "Benchmark kernel-abi-3 syscall overhead.",
            "Kernel syscall benchmark measured abi latency across 3 cores.",
        ),
        (
            "revc_pos_01",
            "compound_id_pos",
            true,
            "Why did checkpoint-seal-v3 run out of memory during compaction?",
            "Compaction invoked checkpoint_seal_v3 and exited with OOM.",
        ),
        (
            "revc_pos_02",
            "compound_id_pos",
            true,
            "Does background compaction supersede checkpoint-seal-v3?",
            "Compaction triggers checkpoint-seal-v3 before flush.",
        ),
        (
            "revc_pos_03",
            "compound_id_pos",
            true,
            "Why did shard-worker-01 shut down cleanly during replay?",
            "Daemon shard_worker_01 terminated cleanly after replay drain.",
        ),
        (
            "revc_pos_04",
            "compound_id_pos",
            true,
            "Did release-bundle-v2 fall back to baseline ranking?",
            "Pipeline release_bundle_v2 reverted to baseline ranking on timeout.",
        ),
        (
            "revc_pos_05",
            "compound_id_pos",
            true,
            "When does policy-v2-gate spin up worker pools?",
            "Coordinator launches worker pools for policy_v2_gate.",
        ),
        (
            "revc_pos_06",
            "compound_id_pos",
            true,
            "Verify ff-lfm3-09 checkpoint weights.",
            "Loaded ff_lfm3_09 checkpoint weights on RTX GPU.",
        ),
        (
            "revc_prose_01",
            "prose_pos",
            true,
            "How can I motivate my 6-year-old child to practice piano?",
            "Tips to help a 6 year old child practice piano daily.",
        ),
        (
            "revc_prose_02",
            "prose_pos",
            true,
            "Why do some people call 17-year-olds kids?",
            "Why adults refer to 17 year olds as kids.",
        ),
        (
            "revc_prose_03",
            "prose_pos",
            true,
            "Is a 10-minute-walk after dinner helpful?",
            "A brief 10 minute walk after dinner improves digestion.",
        ),
        (
            "revc_prose_04",
            "prose_pos",
            true,
            "Tips for 24-hour-a-day customer support.",
            "Running 24 hour customer support around the clock.",
        ),
        (
            "revc_prose_05",
            "prose_pos",
            true,
            "Results of phase-2-trial on outpatient cohort.",
            "Outpatient cohort results from phase 2 clinical trial.",
        ),
        (
            "revc_prose_06",
            "prose_pos",
            true,
            "Guide for stage-3-cancer recovery nutrition.",
            "Nutrition planning during stage 3 cancer recovery.",
        ),
    ]
    .into_iter()
    .map(|(a, b, c, d, e)| (a.into(), b.into(), c, d.into(), e.into()))
    .collect();

    let mut it3_specs = Vec::new();
    for line in BufReader::new(File::open(&it3_suite_path)?).lines() {
        let l = line?;
        if !l.trim().is_empty() {
            let c: It3SafetyCase = serde_json::from_str(&l)?;
            it3_specs.push((c.id, c.category, c.expected_admit, c.query, c.target_doc));
        }
    }

    let mut it0_specs = Vec::new();
    for line in BufReader::new(File::open(&it0_suite_path)?).lines() {
        let l = line?;
        if !l.trim().is_empty() {
            let c: It0AdvCase = serde_json::from_str(&l)?;
            let exp_admit = c.expected_gate == "ALLOW" || c.expected_gate == "ALLOW_PHRASE_ROUTE";
            let cat = if c.category.is_empty() {
                c.expected_gate
            } else {
                c.category
            };
            it0_specs.push((c.id, cat, exp_admit, c.query, c.target_doc));
        }
    }

    let s20 = export_safety_suite("revc_20case_compound_id_suite", &revc_specs, &union_lex)?;
    let s48 = export_safety_suite("sealed_48case_it3_suite", &it3_specs, &union_lex)?;
    let s36 = export_safety_suite("legacy_36case_it0_suite", &it0_specs, &union_lex)?;

    // 2. Export exhaustive 150x40 matched anchors + full-pool zero-floor BM25F scores
    let exh_corpus: ExhaustiveCorpusFile =
        serde_json::from_reader(BufReader::new(File::open(&corpus_p)?))?;
    let exh_queries: ExhaustiveQueriesFile =
        serde_json::from_reader(BufReader::new(File::open(&queries_p)?))?;
    assert_eq!(exh_corpus.docs.len(), 150);
    assert_eq!(exh_queries.queries.len(), 40);

    let docs_toks: Vec<Vec<String>> = exh_corpus
        .docs
        .iter()
        .map(|d| tokenize_doc_fields(&d.title, &d.text))
        .collect();

    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let build_idx = |cov_floor: f32| -> Result<QpsIndex> {
        let cfg = QpsConfig {
            maximum_query_groups: MAXIMUM_QUERY_GROUPS,
            maximum_candidate_pool: 256,
            coverage_floor: cov_floor,
            ..QpsConfig::default()
        };
        let mut b = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), cfg)?;
        for (i, d) in exh_corpus.docs.iter().enumerate() {
            b.insert(DocumentInput {
                external_id: i as u64,
                fields: &[d.title.as_str(), d.text.as_str()],
            })?;
        }
        Ok(b.build()?)
    };
    let idx_default = build_idx(0.20)?;
    let idx_zero_floor = build_idx(0.0)?;
    let mut scratch = SearchScratch::with_document_capacity(150, MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(256);

    let mut exh_aux = Vec::with_capacity(40);
    for q in &exh_queries.queries {
        let toks = tokenize_literal_tokens(&q.query_text);
        let t_l0 = Instant::now();
        let def_hits = run_literal_query_k(&idx_default, &toks, 150, &mut scratch, &mut hits_buf)?;
        let l0_us = t_l0.elapsed().as_secs_f64() * 1e6;
        let zf_hits =
            run_literal_query_k(&idx_zero_floor, &toks, 150, &mut scratch, &mut hits_buf)?;

        let mut def_scores = vec![0.0f32; 150];
        for (d, s) in def_hits {
            def_scores[d as usize] = s;
        }
        let mut zf_scores = vec![0.0f32; 150];
        for (d, s) in zf_hits {
            zf_scores[d as usize] = s;
        }

        let p = analyze_query_protection(&q.query_text);
        let p_items = extract_protected_items(&p);
        let mut items_list: Vec<String> = p_items
            .compound_spans
            .iter()
            .map(|s| s.raw_surface.clone())
            .collect();
        items_list.extend(p_items.standalone_tokens.iter().cloned());

        let mut anchors_by_doc = Vec::with_capacity(150);
        for d in 0..150 {
            let (_, _, anchors) = eval_multientity_with_anchors(&docs_toks[d], &p, &p_items);
            anchors_by_doc.push(anchors);
        }

        exh_aux.push(ExhQueryAuxExport {
            query_id: q.query_id.clone(),
            protected_items_list: items_list,
            matched_anchors_by_doc: anchors_by_doc,
            bm25f_fullpool_zero_floor_scores: zf_scores,
            bm25f_default_floor_scores: def_scores,
            qps_l0_latency_us: l0_us,
        });
    }

    let bundle = F01RustAuditBundle {
        schema: "neon.standalone.s02a_f01_rust_audit_bundle.v1",
        runtime_seconds: t0.elapsed().as_secs_f64(),
        safety_suites: vec![s20, s48, s36],
        exhaustive_150x40_aux: exh_aux,
    };
    let out_p = root.join(r"experiments\neon-standalone\results\s02a_f01_rust_audit_bundle.json");
    fs::write(&out_p, serde_json::to_string(&bundle)? + "\n")?;
    println!(
        "Wrote {} in {:.3}s",
        out_p.display(),
        bundle.runtime_seconds
    );
    Ok(())
}
