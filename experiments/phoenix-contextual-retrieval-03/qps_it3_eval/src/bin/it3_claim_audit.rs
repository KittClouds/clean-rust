//! Read-only Post-Freeze Claim-Boundary Audit (`it3_claim_audit`) for Iteration 3.
//!
//! Does NOT modify the frozen Iteration 3 candidate, any frozen manifests, or any sealed safety suites.
//! Does NOT open VALIDATION or HELD_OUT.
//!
//! Covers:
//! 1. Full forensic inspection of all 10 `semantic_reversal` cases in `phoenix_it3_safety_suite.jsonl`
//!    plus a separately labeled 12-case Matched-Token Role/Polarity Reversal Diagnostic.
//! 2. Real-document guard economics on genuine, deduplicated Phoenix/Bonsai multi-page records
//!    (R1: Prose/Notes `.md/.txt >= 2KB`; R2: Prose + Rust Source `.md/.txt/.rs >= 2KB`),
//!    measuring unique vocabulary, Guard RAM, build time, Stage 3 median/p95/p99, exact parity,
//!    and exact runtime compound-span streaming-fallback frequency.
//! 3. Query-stratum reconciliation of `T4 (top1_idf_cov < 0.85)` vs frozen
//!    `T8 (top1_idf_cov < 0.85 || top1_to_top10_ratio < 1.45)` on DEVELOPMENT (`trec-covid`,
//!    `scidocs`, `quora`, `arguana`).

use std::collections::{HashMap, HashSet};
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{Context, Result};
use phoenix_lexical_qps::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use qps_alt_eval::{
    build_inflection_buckets, qps_tokenize_plain, run_alternates_for_query, run_literal_query,
    tokenize_literal_tokens, CorpusLexicon, DatasetLexicon, FROZEN_K_LOCK, FROZEN_SCALE, TOP_K,
};
use qps_it3_eval::rev_b_safety::{
    analyze_query_protection, doc_covers_protected_rev_b, doc_meets_orig_coverage_floor,
    gen_a123_combined_rev_b, merge_m1_lock_top_p_rev_b, tokenize_doc_fields, OrigCovMode,
    QueryRewriteCoverageMap, RevBGuardMode, RevBGuardTelemetry,
};
use qps_it3_eval::{
    compute_trigger_features, literal_query_tokens_for_trigger, merge_m1_indexed_bounded_lazy,
    merge_m1_indexed_eager, FastDocGuardIndex, FastQueryGuardPlan, TriggerPolicy,
};
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
struct It3SafetyCase {
    id: String,
    category: String,
    expected_admit: bool,
    query: String,
    target_doc: String,
    #[allow(dead_code)]
    notes: String,
}

#[derive(Debug, Serialize)]
struct SemanticReversalForensicRow {
    id: String,
    query: String,
    target_doc: String,
    expected_admit: bool,
    expectation_scope: &'static str,
    orig_group_count: usize,
    matched_orig_groups_verbatim: usize,
    min_required_orig_groups: usize,
    protected_non_bio_tokens: Vec<String>,
    missing_protected_non_bio_tokens: Vec<String>,
    protected_compound_spans: Vec<Vec<String>>,
    missing_compound_spans: Vec<Vec<String>>,
    prot_guard_passes: bool,
    orig_cov_passes: bool,
    exact_rejection_predicate: String,
    genuinely_isolates_role_or_polarity_reversal: bool,
    l0_retrieved_in_48doc_suite: bool,
    rev_b_alternates: Vec<String>,
}

#[derive(Debug, Serialize)]
struct RolePolarityDiagnosticRow {
    id: String,
    subtype: &'static str,
    query: String,
    target_doc: String,
    orig_group_count: usize,
    matched_orig_groups_verbatim: usize,
    min_required_orig_groups: usize,
    prot_guard_passes: bool,
    orig_cov_passes: bool,
    direct_guard_admits_reversed_doc: bool,
    l0_retrieves_reversed_doc: bool,
    rev_b_alternates: Vec<String>,
    query_generator_preserved_polarity: bool,
}

#[derive(Clone, Debug, Default, Serialize)]
struct LatSummary {
    count: usize,
    median_us: f64,
    p95_us: f64,
    p99_us: f64,
    mean_us: f64,
}

#[derive(Debug, Serialize)]
struct SizeDist {
    min: usize,
    median: usize,
    p95: usize,
    max: usize,
    mean: f64,
}

#[derive(Debug, Serialize)]
struct RealCorpusGuardBench {
    corpus_label: String,
    source_scope: String,
    n_docs: usize,
    total_raw_mb: f64,
    doc_bytes_dist: SizeDist,
    doc_tokens_dist: SizeDist,
    doc_unique_terms_dist: SizeDist,
    vocab_size: usize,
    exact_terms_entries: usize,
    sub_terms_entries: usize,
    qps_index_build_sec: f64,
    guard_index_build_sec: f64,
    guard_ram_total_mb: f64,
    guard_ram_vocab_mb: f64,
    guard_ram_csr_mb: f64,
    guard_ram_pct_of_raw_corpus: f64,
    queries_evaluated: usize,
    queries_with_compound_spans: usize,
    queries_triggering_streaming_fallback: usize,
    lazy100_candidates_checked: usize,
    streaming_fallback_calls: usize,
    streaming_fallback_rate_per_checked_cand: f64,
    streaming_fallback_raw_mb_scanned: f64,
    exact_parity_mismatches_eager: usize,
    exact_parity_mismatches_lazy100: usize,
    exact_parity_mismatches_lazy10: usize,
    l0_search_lat: LatSummary,
    stage1_gen_lat: LatSummary,
    stage2_alt_search_lat: LatSummary,
    stage3_naive_lat: LatSummary,
    stage3_eager_lat: LatSummary,
    stage3_lazy100_lat: LatSummary,
    stage3_lazy10_lat: LatSummary,
    stage3_lazy100_no_fallback_lat: LatSummary,
    stage3_lazy100_with_fallback_lat: LatSummary,
    speedup_median_lazy100_vs_naive: f64,
    speedup_p95_lazy100_vs_naive: f64,
    speedup_p99_lazy100_vs_naive: f64,
}

#[derive(Debug, Deserialize)]
struct DevCohortFile {
    datasets: HashMap<String, DevDataset>,
}

#[derive(Debug, Deserialize)]
struct DevDataset {
    corpus_path: String,
    queries: Vec<DevQueryInput>,
}

#[derive(Debug, Deserialize)]
struct DevQueryInput {
    text: String,
    relevant_docs: HashMap<String, u32>,
}

#[derive(Debug, Deserialize)]
struct CorpusRow {
    _id: String,
    #[serde(default)]
    title: String,
    #[serde(default)]
    text: String,
}

#[derive(Debug, Serialize)]
struct TrecCovidDiffQuery {
    query_idx: usize,
    query_text: String,
    top1_idf_cov: f32,
    top1_to_top10_ratio: f32,
    in_ratio_135_145_band: bool,
    delta_net_at_10: isize,
    delta_rec_at_10: usize,
    delta_disp_at_10: usize,
    delta_qnp_at_10: usize,
    delta_net_at_100: isize,
    delta_rec_at_100: usize,
    delta_disp_at_100: usize,
    delta_qnp_at_100: usize,
}

#[derive(Debug, Serialize)]
struct TriggerStratumReconciliation {
    trec_covid_t8_minus_t4_count: usize,
    trec_covid_in_135_145_band_count: usize,
    trec_covid_in_135_145_band_net100: isize,
    trec_covid_in_135_145_band_rec100: usize,
    trec_covid_in_135_145_band_disp100: usize,
    trec_covid_diff_queries: Vec<TrecCovidDiffQuery>,
    scidocs_t8_minus_t4_count: usize,
    scidocs_t8_minus_t4_net10: isize,
    scidocs_t8_minus_t4_net100: isize,
    quora_t8_minus_t4_count: usize,
    quora_t8_minus_t4_in_135_145_count: usize,
    quora_t8_minus_t4_net10: isize,
    quora_t8_minus_t4_qnp10: usize,
    quora_t8_minus_t4_net100: isize,
    quora_t8_minus_t4_qnp100: usize,
}

#[derive(Debug, Serialize)]
struct ClaimBoundaryAuditReport {
    schema: &'static str,
    audit_status: &'static str,
    part1_semantic_reversal_forensic: Vec<SemanticReversalForensicRow>,
    part1_semantic_reversal_genuinely_isolated_count: usize,
    part1_matched_token_diagnostic: Vec<RolePolarityDiagnosticRow>,
    part1_matched_token_diagnostic_admitted_count: usize,
    part1_matched_token_diagnostic_l0_retrieved_count: usize,
    part2_real_doc_r1_prose_and_notes: RealCorpusGuardBench,
    part2_real_doc_r2_prose_and_rust: RealCorpusGuardBench,
    part3_t4_vs_t8_stratum_reconciliation: TriggerStratumReconciliation,
}

fn summarize_lat(vals: &[f64]) -> LatSummary {
    if vals.is_empty() {
        return LatSummary::default();
    }
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    let pct = |p: f64| -> f64 {
        let idx = ((n as f64 - 1.0) * p).round().clamp(0.0, (n - 1) as f64) as usize;
        s[idx]
    };
    LatSummary {
        count: n,
        median_us: pct(0.50),
        p95_us: pct(0.95),
        p99_us: pct(0.99),
        mean_us: s.iter().sum::<f64>() / (n as f64),
    }
}

fn summarize_usize(vals: &[usize]) -> SizeDist {
    if vals.is_empty() {
        return SizeDist {
            min: 0,
            median: 0,
            p95: 0,
            max: 0,
            mean: 0.0,
        };
    }
    let mut s = vals.to_vec();
    s.sort_unstable();
    let n = s.len();
    let p95_idx = ((n as f64 - 1.0) * 0.95).round().clamp(0.0, (n - 1) as f64) as usize;
    SizeDist {
        min: s[0],
        median: s[n / 2],
        p95: s[p95_idx],
        max: s[n - 1],
        mean: s.iter().sum::<usize>() as f64 / (n as f64),
    }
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

fn build_corpus_lexicon_from_docs(docs: &[(String, String)]) -> DatasetLexicon {
    let n_docs = docs.len();
    let mut df: HashMap<String, u64> = HashMap::new();
    let mut seen: HashSet<String> = HashSet::new();
    for (title, body) in docs {
        seen.clear();
        for t in qps_tokenize_plain(title)
            .into_iter()
            .chain(qps_tokenize_plain(body))
        {
            if seen.insert(t.clone()) {
                *df.entry(t).or_insert(0) += 1;
            }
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

fn doc_contains_span_tokens(doc_tokens: &[String], span: &[String]) -> bool {
    if span.is_empty() {
        return true;
    }
    if span.len() == 1 {
        return doc_tokens.iter().any(|t| t == &span[0]);
    }
    let under = span.join("_");
    let concat = span.join("");
    if doc_tokens.iter().any(|t| t == &under || t == &concat) {
        return true;
    }
    doc_tokens.windows(span.len()).any(|w| w == span)
}

fn run_part1_semantic_audit(
    suite_path: &Path,
    union_lex: &DatasetLexicon,
) -> Result<(
    Vec<SemanticReversalForensicRow>,
    Vec<RolePolarityDiagnosticRow>,
)> {
    let mut cases = Vec::new();
    for line in BufReader::new(File::open(suite_path)?).lines() {
        let l = line?;
        if !l.trim().is_empty() {
            cases.push(serde_json::from_str::<It3SafetyCase>(&l)?);
        }
    }

    // Build 48-doc QPS index to record exact L0 retrieval status
    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config.clone())?;
    for (idx, c) in cases.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &["", c.target_doc.as_str()],
        })?;
    }
    let idx48 = builder.build()?;
    let mut scratch48 = SearchScratch::with_document_capacity(cases.len(), MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(TOP_K);

    let mut forensic_rows = Vec::new();
    for (idx, c) in cases.iter().enumerate() {
        if c.category != "semantic_reversal" {
            continue;
        }
        let l0_hits = run_literal_query(
            &idx48,
            &tokenize_literal_tokens(&c.query),
            &mut scratch48,
            &mut hits_buf,
        )?;
        let l0_ret = l0_hits.iter().any(|&(d, _)| d == idx as u64);

        let prof = analyze_query_protection(&c.query);
        let alts = gen_a123_combined_rev_b(&c.query, union_lex);
        let cmap = QueryRewriteCoverageMap::build(&prof, &alts);

        let doc_toks = tokenize_doc_fields("", &c.target_doc);
        let doc_set: HashSet<&str> = doc_toks.iter().map(|s| s.as_str()).collect();
        let mut doc_sub_set: HashSet<&str> = HashSet::new();
        for t in &doc_toks {
            doc_sub_set.insert(t.as_str());
            if t.contains('_') {
                for p in t.split('_') {
                    if !p.is_empty() {
                        doc_sub_set.insert(p);
                    }
                }
            }
        }

        let matched_orig = cmap
            .orig_tokens
            .iter()
            .filter(|t| doc_set.contains(t.as_str()))
            .count();

        let missing_non_bio: Vec<String> = prof
            .non_bio_protected_tokens
            .iter()
            .filter(|t| !doc_sub_set.contains(t.as_str()))
            .cloned()
            .collect();
        let missing_compounds: Vec<Vec<String>> = prof
            .compound_spans
            .iter()
            .filter(|sp| !doc_contains_span_tokens(&doc_toks, &sp.tokens))
            .map(|sp| sp.tokens.clone())
            .collect();

        let prot_pass =
            doc_covers_protected_rev_b("", &c.target_doc, &prof, RevBGuardMode::StrictRevB);
        let cov_pass = doc_meets_orig_coverage_floor(&doc_toks, &cmap, OrigCovMode::RewriteCredit);

        let pred = match (prot_pass, cov_pass) {
            (false, false) => {
                "BOTH: protected_id/compound_mismatch AND orig_cov_floor_failed".to_string()
            }
            (false, true) => "protected_id/compound_mismatch ONLY (orig_cov passed)".to_string(),
            (true, false) => "orig_cov_floor_failed ONLY (no protected IDs missing)".to_string(),
            (true, true) => "ADMITTED (neither guard rejected)".to_string(),
        };

        // Every one of these 10 cases fails due to missing identifier/compound OR <20% lexical coverage
        let isolates = prot_pass && cov_pass;
        let exp_scope = if c.id == "it3_sem_08" || c.id == "it3_sem_09" {
            "proposition_support (also low topical/lexical overlap)"
        } else {
            "proposition_support_confounded_with_entity_mismatch"
        };

        forensic_rows.push(SemanticReversalForensicRow {
            id: c.id.clone(),
            query: c.query.clone(),
            target_doc: c.target_doc.clone(),
            expected_admit: c.expected_admit,
            expectation_scope: exp_scope,
            orig_group_count: cmap.orig_tokens.len(),
            matched_orig_groups_verbatim: matched_orig,
            min_required_orig_groups: cmap.min_required_orig_groups,
            protected_non_bio_tokens: prof.non_bio_protected_tokens.clone(),
            missing_protected_non_bio_tokens: missing_non_bio,
            protected_compound_spans: prof
                .compound_spans
                .iter()
                .map(|s| s.tokens.clone())
                .collect(),
            missing_compound_spans: missing_compounds,
            prot_guard_passes: prot_pass,
            orig_cov_passes: cov_pass,
            exact_rejection_predicate: pred,
            genuinely_isolates_role_or_polarity_reversal: isolates,
            l0_retrieved_in_48doc_suite: l0_ret,
            rev_b_alternates: alts,
        });
    }

    // Separately labeled 12-case Matched-Token Role/Polarity Reversal Diagnostic
    let diag_specs: Vec<(&str, &'static str, &str, &str, &[&str])> = vec![
        (
            "diag_role_01",
            "directed_role_swap",
            "Which scheduler module depends on memory-arena-pool?",
            "memory-arena-pool depends on scheduler module for allocation.",
            &["supports", "support"],
        ),
        (
            "diag_role_02",
            "directed_role_swap",
            "Which shard worker transfers leases to consensus-leader?",
            "consensus-leader transfers leases to shard worker during failover.",
            &["receives", "receive"],
        ),
        (
            "diag_role_03",
            "directed_role_swap",
            "Does background compaction supersede checkpoint-seal-v3?",
            "checkpoint-seal-v3 supersedes background compaction in recovery.",
            &["precedes", "precede"],
        ),
        (
            "diag_role_04",
            "verb_polarity_matched_id",
            "Which policy gate blocks frizz-evidence-verifier?",
            "Policy gate allows frizz-evidence-verifier during startup.",
            &["allows", "allow"],
        ),
        (
            "diag_role_05",
            "verb_polarity_matched_id",
            "Which scheduler module depends on memory-arena-pool?",
            "Scheduler module supports memory-arena-pool allocation.",
            &["supports", "support"],
        ),
        (
            "diag_role_06",
            "verb_polarity_matched_tokens",
            "Why did verifier reject candidate manifest signature?",
            "Verifier approved candidate manifest signature during release.",
            &["approved", "approve"],
        ),
        (
            "diag_pol_07",
            "negation_reversal_matched_id",
            "Find deployments that never triggered fallback-route-alpha.",
            "Production deployments always triggered fallback-route-alpha.",
            &["always"],
        ),
        (
            "diag_pol_08",
            "negation_reversal_matched_version",
            "Verify audit routes without TLS 1.3 encryption.",
            "Audit routes enforce TLS 1.3 encryption globally.",
            &["with", "enforce"],
        ),
        (
            "diag_pol_09",
            "lifecycle_reversal_matched_id",
            "List deprecated posting codecs in qps-engine-v2.",
            "Active posting codecs in qps-engine-v2 run faster.",
            &["active"],
        ),
        (
            "diag_pol_10",
            "temporal_reversal_matched_id",
            "Show current shard ownership for node-alpha-west.",
            "Former shard ownership belonged to node-alpha-west.",
            &["former"],
        ),
        (
            "diag_pol_11",
            "verb_polarity_matched_tokens",
            "Which service forbids unverified payload ingestion?",
            "Gateway service accepts unverified payload ingestion.",
            &["accepts", "accept"],
        ),
        (
            "diag_pol_12",
            "flag_polarity_matched_cli",
            "Why was --dense-simd-threshold disabled during replay?",
            "Replay enabled --dense-simd-threshold for fast scans.",
            &["enabled", "enable"],
        ),
    ];

    let mut dbuilder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
    let mut diag_docs = Vec::with_capacity(diag_specs.len());
    for (idx, (_, _, _, doc, _)) in diag_specs.iter().enumerate() {
        dbuilder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &["", *doc],
        })?;
        diag_docs.push((String::new(), (*doc).to_string()));
    }
    let diag_idx = dbuilder.build()?;
    let diag_guard_idx = FastDocGuardIndex::build(&diag_docs);
    let mut dscratch =
        SearchScratch::with_document_capacity(diag_specs.len(), MAXIMUM_QUERY_GROUPS);

    let mut diag_rows = Vec::with_capacity(diag_specs.len());
    for (idx, (id, subtype, q, doc, forbidden_antonyms)) in diag_specs.iter().enumerate() {
        let l0_hits = run_literal_query(
            &diag_idx,
            &tokenize_literal_tokens(q),
            &mut dscratch,
            &mut hits_buf,
        )?;
        let l0_ret = l0_hits.iter().any(|&(d, _)| d == idx as u64);

        let prof = analyze_query_protection(q);
        let alts = gen_a123_combined_rev_b(q, union_lex);
        let cmap = QueryRewriteCoverageMap::build(&prof, &alts);
        let plan =
            FastQueryGuardPlan::compile(&diag_guard_idx, &prof, &cmap, RevBGuardMode::StrictRevB);

        let doc_toks = tokenize_doc_fields("", doc);
        let doc_set: HashSet<&str> = doc_toks.iter().map(|s| s.as_str()).collect();
        let matched_orig = cmap
            .orig_tokens
            .iter()
            .filter(|t| doc_set.contains(t.as_str()))
            .count();

        let prot_pass = plan.doc_passes_prot(
            &diag_guard_idx,
            idx as u64,
            RevBGuardMode::StrictRevB,
            &mut |d| {
                (
                    diag_docs[d as usize].0.as_str(),
                    diag_docs[d as usize].1.as_str(),
                )
            },
        );
        let cov_pass =
            plan.doc_passes_orig_cov(&diag_guard_idx, idx as u64, OrigCovMode::RewriteCredit);
        // Confirm exact parity with naive RevB-Strict
        let naive_prot = doc_covers_protected_rev_b("", doc, &prof, RevBGuardMode::StrictRevB);
        let naive_cov = doc_meets_orig_coverage_floor(&doc_toks, &cmap, OrigCovMode::RewriteCredit);
        assert_eq!(prot_pass, naive_prot);
        assert_eq!(cov_pass, naive_cov);

        let gen_preserved = !alts.iter().any(|a| {
            let atoks: HashSet<String> = qps_tokenize_plain(a).into_iter().collect();
            forbidden_antonyms.iter().any(|ant| atoks.contains(*ant))
        });

        diag_rows.push(RolePolarityDiagnosticRow {
            id: (*id).to_string(),
            subtype,
            query: (*q).to_string(),
            target_doc: (*doc).to_string(),
            orig_group_count: cmap.orig_tokens.len(),
            matched_orig_groups_verbatim: matched_orig,
            min_required_orig_groups: cmap.min_required_orig_groups,
            prot_guard_passes: prot_pass,
            orig_cov_passes: cov_pass,
            direct_guard_admits_reversed_doc: prot_pass && cov_pass,
            l0_retrieves_reversed_doc: l0_ret,
            rev_b_alternates: alts,
            query_generator_preserved_polarity: gen_preserved,
        });
    }

    Ok((forensic_rows, diag_rows))
}

fn collect_real_phoenix_docs(
    root: &Path,
    include_rs: bool,
    min_bytes: u64,
    max_bytes: u64,
) -> Result<Vec<(String, String)>> {
    let scan_roots = [
        "docs",
        "phoenix-native",
        "rust",
        "program-infrastructure",
        "experiments",
    ];
    let skip_dir_sub = [
        "target",
        ".cargo-target",
        "site-packages",
        ".kammi-dev",
        "node_modules",
        "__pycache__",
        "cache",
        "artifacts",
        "results",
        "validation",
        "held_out",
        "heldout",
        ".venv",
        "venv",
        "dist",
    ];
    let mut paths = Vec::new();
    let mut stack: Vec<PathBuf> = scan_roots
        .iter()
        .map(|s| root.join(s))
        .filter(|p| p.is_dir())
        .collect();

    while let Some(dir) = stack.pop() {
        let Ok(rd) = fs::read_dir(&dir) else { continue };
        for entry in rd.flatten() {
            let p = entry.path();
            let name_low = entry.file_name().to_string_lossy().to_lowercase();
            if p.is_dir() {
                if !skip_dir_sub.iter().any(|s| name_low.contains(s)) {
                    stack.push(p);
                }
            } else if p.is_file() {
                if name_low.contains("validation")
                    || name_low.contains("held_out")
                    || name_low.contains("heldout")
                    || name_low.contains("beir")
                {
                    continue;
                }
                let ext = p
                    .extension()
                    .and_then(|e| e.to_str())
                    .map(|s| s.to_lowercase())
                    .unwrap_or_default();
                let keep = ext == "md" || ext == "txt" || (include_rs && ext == "rs");
                if !keep {
                    continue;
                }
                if let Ok(meta) = entry.metadata() {
                    if meta.len() >= min_bytes && meta.len() <= max_bytes {
                        paths.push(p);
                    }
                }
            }
        }
    }
    paths.sort();

    // Deduplicate identical content by (len, fnv1a_64) hash
    let mut seen_hashes: HashSet<(usize, u64)> = HashSet::new();
    let mut docs = Vec::new();
    for p in paths {
        let Ok(bytes) = fs::read(&p) else { continue };
        let text = String::from_utf8_lossy(&bytes).into_owned();
        if (text.len() as u64) < min_bytes || (text.len() as u64) > max_bytes {
            continue;
        }
        // QPS u16 per-doc segment cap safety: skip files with >60,000 lines
        if text.bytes().filter(|&b| b == b'\n').count() > 60_000 {
            continue;
        }
        let mut h: u64 = 0xcbf29ce484222325;
        for &b in text.as_bytes() {
            h ^= b as u64;
            h = h.wrapping_mul(0x100000001b3);
        }
        if !seen_hashes.insert((text.len(), h)) {
            continue;
        }
        let rel = p
            .strip_prefix(root)
            .unwrap_or(&p)
            .to_string_lossy()
            .replace('\\', "/");
        docs.push((rel, text));
    }
    Ok(docs)
}

fn real_phoenix_audit_queries() -> Vec<&'static str> {
    vec![
        // 1. Plain-English Phoenix/Bonsai architecture & debugging queries (30)
        "how does shard compaction reclaim memory during heavy ingest",
        "why did retrieval latency spike on long scientific abstracts",
        "how are BM25F field weights normalized across title and body",
        "what causes posting list decoding overhead in lexical search",
        "how does deterministic ranking handle equal score tie breaking",
        "what prevents paraphrase leakage across development and held out partitions",
        "how does bounded lazy merge reduce candidate guard evaluations",
        "why did single token contextual gates fail to improve retrieval recall",
        "how does query scaffolding removal expose missed relevant documents",
        "what metrics track non positive contamination pulls at top ten",
        "how are epoch checkpoints sealed in the append only ledger",
        "what happens when worker threads stall during journal flush",
        "how does backpressure throttle ingestion pipelines under memory pressure",
        "why does coverage floor penalize verbose multi sentence queries",
        "how do phrase rewrites preserve protected version and identifier tokens",
        "what is the memory footprint of sorted term id arrays",
        "how does corpus size affect raw BM25F score magnitude",
        "why does reciprocal rank fusion differ from top p rank locking",
        "how are candidate manifests verified with cryptographic digests",
        "what controls maximum query group truncation during tokenization",
        "how does inflection stemming bucket plural and singular terms",
        "why did contextual substitution accuracy not transfer to retrieval gains",
        "how are GPU execution windows scheduled without starving concurrent jobs",
        "what separates lexical equivalence from factual biomedical verification",
        "how does pre registration prevent adaptive threshold tuning on validation",
        "why do multi page engineering logs dominate naive string tokenization",
        "how does underscore splitting affect compound identifier matching",
        "what triggers alternate query fallback when literal scores are flat",
        "how are duplicate documents filtered before building search indices",
        "why does top one to top ten ratio measure literal winner dominance",
        // 2. Technical identifiers, kebab crates, snake_case, dotted versions, CLI flags (40)
        "inspect BM25F scoring inside phoenix-lexical-qps engine",
        "verify ranking parity for QPS V2.01 incumbent baseline",
        "where is search_groups_into called in phoenix-native crates",
        "check checkpoint weights for ff-lfm3-09 dual depth encoder",
        "how does phoenix-runtime schedule worker arena allocation",
        "compare RevB_Strict_OrigCov_RewriteCredit against BioConsistentScoped mode",
        "audit extract_orig_protected_tokens for bare numeric collisions",
        "trace merge_m1_lock_top_p_rev_b tie breaking on equal scores",
        "when does MAXIMUM_QUERY_GROUPS truncate long paragraph queries",
        "inspect FieldConfig weight and saturation parameters in qps_builder",
        "check Cargo.toml workspace dependencies for phoenix-lexical-qps",
        "where is doc_covers_protected_rev_b invoked during candidate merge",
        "how does qps_tokenize_with_protection classify kebab-case compounds",
        "verify doc_meets_orig_coverage_floor rewrite credit accounting",
        "benchmark FastDocGuardIndex memory layout in qps_it3_eval",
        "inspect streaming_field_has_contiguous_span fallback latency on 25-page logs",
        "check FROZEN_TRIGGER_L0_TOP1_LT constant 30.522 across corpora",
        "compare FROZEN_K_LOCK=8 and FROZEN_SCALE=0.50 displacement rates",
        "trace build_inflection_buckets stem mapping in qps_alt_eval",
        "verify SHA-256 hashes in FROZEN_CANDIDATE_REVB_MANIFEST.json",
        "inspect kammi-ledger epoch sealing inside program-infrastructure",
        "how does northstar-auction-parity validate deterministic replay",
        "check --release --offline cargo build flags with CARGO_TARGET_DIR",
        "trace SearchScratch capacity allocation in src/lib.rs",
        "audit NAMED_DISEASE_TOKENS scoping for covid-19 and sars-cov-2",
        "inspect A123_Combined_CPU deterministic alternate ordering",
        "compare A2_Salient_Distill against A3_Phrase_Term_Bio recovery",
        "verify M1_LockTopP top-8 rank locking invariant",
        "check angular-notes markdown rendering for docs/perfect_run.md",
        "inspect docs/tor.md and docs/reborn2.md ingestion size",
        "trace TriggerPolicy::CompositeIdfCovOrMargin threshold evaluation",
        "verify top1_idf_cov and top1_to_top10_ratio scale invariance",
        "check UB-44 UltraBERT gate AUC on SWORDS benchmark",
        "inspect LFM3-09 relational capability transfer results",
        "verify non-Quora recall gains on trec-covid and scidocs",
        "check --manifest-path execution for it3_dev_bench.rs",
        "trace QueryProtectionProfile compound_spans extraction",
        "audit QueryRewriteCoverageMap uncredited phrase credit",
        "verify zero-allocation token window scan in rev_b_safety.rs",
        "inspect fabrique-runtime-00 and phoenix-contextual-retrieval-02 isolation",
        // 3. Phrase-rewrite & operational queries (30)
        "which workers ran out of memory during dense posting compaction",
        "how quickly can coordinator spin up replica search shards",
        "when should test harness tear down ephemeral sandboxes",
        "did the query router fall back to literal scoring on timeout",
        "where did release pipeline check in manifest hashes",
        "which ingestion pipelines shut down cleanly after drain",
        "why did replay worker give up before completing checkpoint",
        "when did nightly compaction nodes go out of memory",
        "how to set up offline cargo target directory on windows",
        "what happens when background indexer runs out of memory",
        "which phoenix-native workers shut down during memory spike",
        "did phoenix-lexical-qps fall back when query groups exceeded 128",
        "how did engineer clean up temporary scratch directories",
        "why did training loop blow up during gradient accumulation",
        "when should orchestrator bring up standby verification nodes",
        "how to roll back candidate release after validation failure",
        "which background tasks timed out waiting for GPU window",
        "why did parser break down on malformed UTF-8 log lines",
        "how does scheduler carry out multi stage benchmark pipelines",
        "when did cache eviction kick in during large corpus ingest",
        "why did QPS V2.01 index build slow down on 25-page records",
        "how to figure out why literal search missed synonym matches",
        "which guard rules filter out wrong version identifiers",
        "when does alternate query expansion pay off on scientific titles",
        "how to lock down held out partition from accidental reuse",
        "why did naive full string scan blow up latency on multi page docs",
        "which memory arenas fill up during concurrent search threads",
        "how did RevB-Strict rule out bare numeric year collisions",
        "when should retrieval router turn off alternate query expansion",
        "how to work out memory overhead per kilobyte of indexed text",
    ]
}

fn benchmark_real_corpus(
    label: &str,
    source_scope: &str,
    docs: &[(String, String)],
    queries: &[&str],
) -> Result<RealCorpusGuardBench> {
    let n_docs = docs.len();
    let total_raw_bytes: usize = docs.iter().map(|(t, b)| t.len() + b.len()).sum();
    let doc_bytes: Vec<usize> = docs.iter().map(|(t, b)| t.len() + b.len()).collect();

    let t_qps = Instant::now();
    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
    for (idx, (title, body)) in docs.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &[title.as_str(), body.as_str()],
        })?;
    }
    let qps_index = builder.build()?;
    let qps_build_sec = t_qps.elapsed().as_secs_f64();

    let t_guard = Instant::now();
    let guard_idx = FastDocGuardIndex::build(docs);
    let guard_build_sec = t_guard.elapsed().as_secs_f64();

    // Token & unique-term distributions
    let mut doc_tok_counts = Vec::with_capacity(n_docs);
    let mut doc_uniq_counts = Vec::with_capacity(n_docs);
    for (idx, (title, body)) in docs.iter().enumerate() {
        let tc = qps_tokenize_plain(title).len() + qps_tokenize_plain(body).len();
        doc_tok_counts.push(tc);
        doc_uniq_counts.push(guard_idx.doc_exact_terms(idx).len());
    }

    // Exact RAM breakdown
    let vocab_bytes: usize = guard_idx
        .vocab
        .keys()
        .map(|k| k.capacity() + std::mem::size_of::<String>() + 16)
        .sum();
    let csr_bytes: usize = (guard_idx.exact_terms_offsets.len()
        + guard_idx.exact_terms_data.len()
        + guard_idx.sub_terms_offsets.len()
        + guard_idx.sub_terms_data.len())
        * std::mem::size_of::<u32>()
        + guard_idx.doc_has_explicit_bio.len()
        + guard_idx.doc_non_bio_overlap_bits.len() * std::mem::size_of::<u16>();
    let total_ram_bytes = vocab_bytes + csr_bytes;

    let ds_lex = build_corpus_lexicon_from_docs(docs);
    let mut scratch = SearchScratch::with_document_capacity(n_docs, MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(TOP_K);

    let mut l0_lats = Vec::new();
    let mut gen_lats = Vec::new();
    let mut alt_lats = Vec::new();
    let mut naive_lats = Vec::new();
    let mut eager_lats = Vec::new();
    let mut lazy100_lats = Vec::new();
    let mut lazy10_lats = Vec::new();
    let mut lazy100_no_fb_lats = Vec::new();
    let mut lazy100_with_fb_lats = Vec::new();

    let mut mis_eager = 0usize;
    let mut mis_lazy100 = 0usize;
    let mut mis_lazy10 = 0usize;
    let mut q_with_compounds = 0usize;
    let mut q_with_fallback = 0usize;
    let mut total_lazy100_checked = 0usize;
    let mut total_fb_calls = 0usize;
    let mut total_fb_bytes = 0usize;

    for &q in queries {
        let t0 = Instant::now();
        let l0_hits = run_literal_query(
            &qps_index,
            &tokenize_literal_tokens(q),
            &mut scratch,
            &mut hits_buf,
        )?;
        l0_lats.push(t0.elapsed().as_secs_f64() * 1e6);

        let t1 = Instant::now();
        let prof = analyze_query_protection(q);
        let alts = gen_a123_combined_rev_b(q, &ds_lex);
        let cmap = QueryRewriteCoverageMap::build(&prof, &alts);
        gen_lats.push(t1.elapsed().as_secs_f64() * 1e6);

        if prof.compound_spans.iter().any(|s| s.tokens.len() > 1) {
            q_with_compounds += 1;
        }

        let t2 = Instant::now();
        let (alt_hits, _) = if !alts.is_empty() {
            run_alternates_for_query(&qps_index, &alts, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };
        alt_lats.push(t2.elapsed().as_secs_f64() * 1e6);

        // Naive RevB-Strict reference
        let mut tel_n = RevBGuardTelemetry::default();
        let tn = Instant::now();
        let ref_out = merge_m1_lock_top_p_rev_b(
            &l0_hits,
            &alt_hits,
            FROZEN_K_LOCK,
            FROZEN_SCALE,
            &prof,
            &cmap,
            RevBGuardMode::StrictRevB,
            OrigCovMode::RewriteCredit,
            |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            &mut tel_n,
        );
        naive_lats.push(tn.elapsed().as_secs_f64() * 1e6);

        // Indexed Eager
        let mut tel_e = RevBGuardTelemetry::default();
        let te = Instant::now();
        let plan_e =
            FastQueryGuardPlan::compile(&guard_idx, &prof, &cmap, RevBGuardMode::StrictRevB);
        let eager_out = merge_m1_indexed_eager(
            &guard_idx,
            &l0_hits,
            &alt_hits,
            FROZEN_K_LOCK,
            FROZEN_SCALE,
            &plan_e,
            RevBGuardMode::StrictRevB,
            OrigCovMode::RewriteCredit,
            |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            &mut tel_e,
        );
        eager_lats.push(te.elapsed().as_secs_f64() * 1e6);

        // Indexed Bounded-Lazy TOP_K=100 with EXACT streaming-fallback instrumentation
        let mut tel_l100 = RevBGuardTelemetry::default();
        let mut q_fb_calls = 0usize;
        let mut q_fb_bytes = 0usize;
        let tl100 = Instant::now();
        let plan_l100 =
            FastQueryGuardPlan::compile(&guard_idx, &prof, &cmap, RevBGuardMode::StrictRevB);
        let lazy100_out = merge_m1_indexed_bounded_lazy(
            &guard_idx,
            &l0_hits,
            &alt_hits,
            FROZEN_K_LOCK,
            FROZEN_SCALE,
            TOP_K,
            &plan_l100,
            RevBGuardMode::StrictRevB,
            OrigCovMode::RewriteCredit,
            |d| {
                let (t, b) = (docs[d as usize].0.as_str(), docs[d as usize].1.as_str());
                q_fb_calls += 1;
                q_fb_bytes += t.len() + b.len();
                (t, b)
            },
            &mut tel_l100,
        );
        let l100_us = tl100.elapsed().as_secs_f64() * 1e6;
        lazy100_lats.push(l100_us);
        total_lazy100_checked += tel_l100.alt_candidates_checked;
        total_fb_calls += q_fb_calls;
        total_fb_bytes += q_fb_bytes;
        if q_fb_calls > 0 {
            q_with_fallback += 1;
            lazy100_with_fb_lats.push(l100_us);
        } else {
            lazy100_no_fb_lats.push(l100_us);
        }

        // Indexed Bounded-Lazy TOP_K=10
        let mut tel_l10 = RevBGuardTelemetry::default();
        let tl10 = Instant::now();
        let plan_l10 =
            FastQueryGuardPlan::compile(&guard_idx, &prof, &cmap, RevBGuardMode::StrictRevB);
        let lazy10_out = merge_m1_indexed_bounded_lazy(
            &guard_idx,
            &l0_hits,
            &alt_hits,
            FROZEN_K_LOCK,
            FROZEN_SCALE,
            10,
            &plan_l10,
            RevBGuardMode::StrictRevB,
            OrigCovMode::RewriteCredit,
            |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            &mut tel_l10,
        );
        lazy10_lats.push(tl10.elapsed().as_secs_f64() * 1e6);

        if eager_out != ref_out {
            mis_eager += 1;
        }
        if lazy100_out != ref_out {
            mis_lazy100 += 1;
        }
        let ref10 = &ref_out[..ref_out.len().min(10)];
        if lazy10_out.as_slice() != ref10 {
            mis_lazy10 += 1;
        }
    }

    let sn = summarize_lat(&naive_lats);
    let sl100 = summarize_lat(&lazy100_lats);

    Ok(RealCorpusGuardBench {
        corpus_label: label.to_string(),
        source_scope: source_scope.to_string(),
        n_docs,
        total_raw_mb: total_raw_bytes as f64 / (1024.0 * 1024.0),
        doc_bytes_dist: summarize_usize(&doc_bytes),
        doc_tokens_dist: summarize_usize(&doc_tok_counts),
        doc_unique_terms_dist: summarize_usize(&doc_uniq_counts),
        vocab_size: guard_idx.vocab.len(),
        exact_terms_entries: guard_idx.exact_terms_data.len(),
        sub_terms_entries: guard_idx.sub_terms_data.len(),
        qps_index_build_sec: qps_build_sec,
        guard_index_build_sec: guard_build_sec,
        guard_ram_total_mb: total_ram_bytes as f64 / (1024.0 * 1024.0),
        guard_ram_vocab_mb: vocab_bytes as f64 / (1024.0 * 1024.0),
        guard_ram_csr_mb: csr_bytes as f64 / (1024.0 * 1024.0),
        guard_ram_pct_of_raw_corpus: (total_ram_bytes as f64 / total_raw_bytes.max(1) as f64)
            * 100.0,
        queries_evaluated: queries.len(),
        queries_with_compound_spans: q_with_compounds,
        queries_triggering_streaming_fallback: q_with_fallback,
        lazy100_candidates_checked: total_lazy100_checked,
        streaming_fallback_calls: total_fb_calls,
        streaming_fallback_rate_per_checked_cand: total_fb_calls as f64
            / total_lazy100_checked.max(1) as f64,
        streaming_fallback_raw_mb_scanned: total_fb_bytes as f64 / (1024.0 * 1024.0),
        exact_parity_mismatches_eager: mis_eager,
        exact_parity_mismatches_lazy100: mis_lazy100,
        exact_parity_mismatches_lazy10: mis_lazy10,
        l0_search_lat: summarize_lat(&l0_lats),
        stage1_gen_lat: summarize_lat(&gen_lats),
        stage2_alt_search_lat: summarize_lat(&alt_lats),
        stage3_naive_lat: sn.clone(),
        stage3_eager_lat: summarize_lat(&eager_lats),
        stage3_lazy100_lat: sl100.clone(),
        stage3_lazy10_lat: summarize_lat(&lazy10_lats),
        stage3_lazy100_no_fallback_lat: summarize_lat(&lazy100_no_fb_lats),
        stage3_lazy100_with_fallback_lat: summarize_lat(&lazy100_with_fb_lats),
        speedup_median_lazy100_vs_naive: sn.median_us / sl100.median_us.max(0.1),
        speedup_p95_lazy100_vs_naive: sn.p95_us / sl100.p95_us.max(0.1),
        speedup_p99_lazy100_vs_naive: sn.p99_us / sl100.p99_us.max(0.1),
    })
}

fn run_part3_stratum_reconciliation(
    it0_artifacts: &Path,
    it2_dir: &Path,
) -> Result<TriggerStratumReconciliation> {
    let lexicon =
        CorpusLexicon::from_json_path(&it2_dir.join("cache").join("corpus_lexicon.json"))?;
    let dev_cohort: DevCohortFile = serde_json::from_reader(BufReader::new(File::open(
        it0_artifacts.join("dev_queries_and_qrels.json"),
    )?))?;

    let t4 = TriggerPolicy::Top1IdfCovLt(0.85);
    let t8 = TriggerPolicy::CompositeIdfCovOrMargin {
        tau_cov: 0.85,
        tau_margin: 1.45,
    };

    let mut tc_diff = Vec::new();
    let mut tc_band_cnt = 0usize;
    let mut tc_band_net100 = 0isize;
    let mut tc_band_rec100 = 0usize;
    let mut tc_band_disp100 = 0usize;

    let mut sci_cnt = 0usize;
    let mut sci_net10 = 0isize;
    let mut sci_net100 = 0isize;

    let mut quo_cnt = 0usize;
    let mut quo_band_cnt = 0usize;
    let mut quo_net10 = 0isize;
    let mut quo_qnp10 = 0usize;
    let mut quo_net100 = 0isize;
    let mut quo_qnp100 = 0usize;

    for ds_name in ["trec-covid", "scidocs", "quora"] {
        let ds = &dev_cohort.datasets[ds_name];
        let ds_lex = &lexicon.datasets[ds_name];

        let fields = [
            FieldConfig::new("title", 2.0, 0.35, 0.35),
            FieldConfig::new("body", 1.0, 0.75, 0.10),
        ];
        let config = QpsConfig {
            maximum_query_groups: MAXIMUM_QUERY_GROUPS,
            ..QpsConfig::default()
        };
        let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
        let mut doc_id_map: HashMap<String, u64> = HashMap::new();
        let mut docs_text: Vec<(String, String)> = Vec::new();
        for line in BufReader::new(File::open(&ds.corpus_path)?).lines() {
            let l = line?;
            if l.trim().is_empty() {
                continue;
            }
            let row: CorpusRow = serde_json::from_str(&l)?;
            let id = docs_text.len() as u64;
            builder.insert(DocumentInput {
                external_id: id,
                fields: &[row.title.as_str(), row.text.as_str()],
            })?;
            doc_id_map.insert(row._id, id);
            docs_text.push((row.title, row.text));
        }
        let qps_index = builder.build()?;
        let guard_idx = FastDocGuardIndex::build(&docs_text);
        let mut scratch =
            SearchScratch::with_document_capacity(docs_text.len(), MAXIMUM_QUERY_GROUPS);
        let mut hits_buf = Vec::with_capacity(TOP_K);

        for (qidx, q) in ds.queries.iter().enumerate() {
            let l0_hits = run_literal_query(
                &qps_index,
                &tokenize_literal_tokens(&q.text),
                &mut scratch,
                &mut hits_buf,
            )?;
            let orig_toks = literal_query_tokens_for_trigger(&q.text);
            let tfeats = compute_trigger_features(&orig_toks, &l0_hits, ds_lex, &guard_idx);
            let tr4 = t4.should_trigger(&tfeats);
            let tr8 = t8.should_trigger(&tfeats);
            if tr8 && !tr4 {
                let prof = analyze_query_protection(&q.text);
                let alts = gen_a123_combined_rev_b(&q.text, ds_lex);
                let cmap = QueryRewriteCoverageMap::build(&prof, &alts);
                let (alt_hits, _) = if !alts.is_empty() {
                    run_alternates_for_query(&qps_index, &alts, &mut scratch, &mut hits_buf)?
                } else {
                    (Vec::new(), 0)
                };
                let plan = FastQueryGuardPlan::compile(
                    &guard_idx,
                    &prof,
                    &cmap,
                    RevBGuardMode::StrictRevB,
                );
                let mut tel = RevBGuardTelemetry::default();
                let merged = merge_m1_indexed_bounded_lazy(
                    &guard_idx,
                    &l0_hits,
                    &alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    TOP_K,
                    &plan,
                    RevBGuardMode::StrictRevB,
                    OrigCovMode::RewriteCredit,
                    |d| {
                        (
                            docs_text[d as usize].0.as_str(),
                            docs_text[d as usize].1.as_str(),
                        )
                    },
                    &mut tel,
                );

                let rel: HashSet<u64> = q
                    .relevant_docs
                    .iter()
                    .filter(|(_, &score)| score > 0)
                    .filter_map(|(k, _)| doc_id_map.get(k).copied())
                    .collect();

                let l0_ids: Vec<u64> = l0_hits.iter().map(|x| x.0).collect();
                let l0_rel10: HashSet<u64> = l0_ids
                    .iter()
                    .take(10)
                    .copied()
                    .filter(|d| rel.contains(d))
                    .collect();
                let l0_qnp10: HashSet<u64> = l0_ids
                    .iter()
                    .take(10)
                    .copied()
                    .filter(|d| !rel.contains(d))
                    .collect();
                let l0_rel100: HashSet<u64> = l0_ids
                    .iter()
                    .take(100)
                    .copied()
                    .filter(|d| rel.contains(d))
                    .collect();
                let l0_qnp100: HashSet<u64> = l0_ids
                    .iter()
                    .take(100)
                    .copied()
                    .filter(|d| !rel.contains(d))
                    .collect();

                let m10: HashSet<u64> = merged.iter().take(10).copied().collect();
                let m100: HashSet<u64> = merged.iter().take(100).copied().collect();

                let rec10 = m10
                    .iter()
                    .filter(|d| rel.contains(d) && !l0_rel10.contains(d))
                    .count();
                let disp10 = l0_rel10.iter().filter(|d| !m10.contains(d)).count();
                let qnp10 = m10
                    .iter()
                    .filter(|d| !rel.contains(d) && !l0_qnp10.contains(d))
                    .count();
                let rec100 = m100
                    .iter()
                    .filter(|d| rel.contains(d) && !l0_rel100.contains(d))
                    .count();
                let disp100 = l0_rel100.iter().filter(|d| !m100.contains(d)).count();
                let qnp100 = m100
                    .iter()
                    .filter(|d| !rel.contains(d) && !l0_qnp100.contains(d))
                    .count();
                let net10 = rec10 as isize - disp10 as isize;
                let net100 = rec100 as isize - disp100 as isize;
                let in_band =
                    tfeats.top1_to_top10_ratio >= 1.35 && tfeats.top1_to_top10_ratio < 1.45;

                match ds_name {
                    "trec-covid" => {
                        if in_band {
                            tc_band_cnt += 1;
                            tc_band_net100 += net100;
                            tc_band_rec100 += rec100;
                            tc_band_disp100 += disp100;
                        }
                        tc_diff.push(TrecCovidDiffQuery {
                            query_idx: qidx,
                            query_text: q.text.clone(),
                            top1_idf_cov: tfeats.top1_idf_cov,
                            top1_to_top10_ratio: tfeats.top1_to_top10_ratio,
                            in_ratio_135_145_band: in_band,
                            delta_net_at_10: net10,
                            delta_rec_at_10: rec10,
                            delta_disp_at_10: disp10,
                            delta_qnp_at_10: qnp10,
                            delta_net_at_100: net100,
                            delta_rec_at_100: rec100,
                            delta_disp_at_100: disp100,
                            delta_qnp_at_100: qnp100,
                        });
                    }
                    "scidocs" => {
                        sci_cnt += 1;
                        sci_net10 += net10;
                        sci_net100 += net100;
                    }
                    "quora" => {
                        quo_cnt += 1;
                        if in_band {
                            quo_band_cnt += 1;
                        }
                        quo_net10 += net10;
                        quo_qnp10 += qnp10;
                        quo_net100 += net100;
                        quo_qnp100 += qnp100;
                    }
                    _ => {}
                }
            }
        }
    }

    Ok(TriggerStratumReconciliation {
        trec_covid_t8_minus_t4_count: tc_diff.len(),
        trec_covid_in_135_145_band_count: tc_band_cnt,
        trec_covid_in_135_145_band_net100: tc_band_net100,
        trec_covid_in_135_145_band_rec100: tc_band_rec100,
        trec_covid_in_135_145_band_disp100: tc_band_disp100,
        trec_covid_diff_queries: tc_diff,
        scidocs_t8_minus_t4_count: sci_cnt,
        scidocs_t8_minus_t4_net10: sci_net10,
        scidocs_t8_minus_t4_net100: sci_net100,
        quora_t8_minus_t4_count: quo_cnt,
        quora_t8_minus_t4_in_135_145_count: quo_band_cnt,
        quora_t8_minus_t4_net10: quo_net10,
        quora_t8_minus_t4_qnp10: quo_qnp10,
        quora_t8_minus_t4_net100: quo_net100,
        quora_t8_minus_t4_qnp100: quo_qnp100,
    })
}

fn main() -> Result<()> {
    let root = PathBuf::from(r"c:\code land\clean-rust");
    let it0_artifacts = root.join(r"experiments\phoenix-contextual-retrieval-00\artifacts");
    let it2_dir = root.join(r"experiments\phoenix-contextual-retrieval-02");
    let it3_dir = root.join(r"experiments\phoenix-contextual-retrieval-03");

    let lex = CorpusLexicon::from_json_path(&it2_dir.join(r"cache\corpus_lexicon.json"))
        .context("load BEIR DEV lexicon")?;
    let union_lex = build_union_lexicon(&lex);

    eprintln!("=== PART 1: Semantic-Reversal Forensic Audit + Matched-Token Diagnostic ===");
    let (sem_rows, diag_rows) =
        run_part1_semantic_audit(&it3_dir.join("phoenix_it3_safety_suite.jsonl"), &union_lex)?;
    let sem_isolated = sem_rows
        .iter()
        .filter(|r| r.genuinely_isolates_role_or_polarity_reversal)
        .count();
    let diag_admitted = diag_rows
        .iter()
        .filter(|r| r.direct_guard_admits_reversed_doc)
        .count();
    let diag_l0_ret = diag_rows
        .iter()
        .filter(|r| r.l0_retrieves_reversed_doc)
        .count();
    eprintln!(
        "Sealed 10 semantic_reversal cases genuinely isolating role/polarity reversal: {}/10",
        sem_isolated
    );
    for r in &sem_rows {
        eprintln!(
            "  {} | G={} M={} min={} | prot={} cov={} | missing_id={:?} missing_comp={:?} | pred={}",
            r.id,
            r.orig_group_count,
            r.matched_orig_groups_verbatim,
            r.min_required_orig_groups,
            r.prot_guard_passes,
            r.orig_cov_passes,
            r.missing_protected_non_bio_tokens,
            r.missing_compound_spans,
            r.exact_rejection_predicate
        );
    }
    eprintln!(
        "Separate 12-case Matched-Token Role/Polarity Diagnostic: guard_admitted={}/12, l0_retrieved={}/12, query_gen_preserved_polarity={}/12",
        diag_admitted,
        diag_l0_ret,
        diag_rows.iter().filter(|r| r.query_generator_preserved_polarity).count()
    );

    eprintln!("\n=== PART 2: Real-Document Guard Economics on Genuine Phoenix/Bonsai Records ===");
    let queries = real_phoenix_audit_queries();
    let r1_docs = collect_real_phoenix_docs(&root, false, 4_096, 262_144)?;
    eprintln!(
        "Collected R1 (Prose & Run Records .md/.txt 4KB..256KB): {} unique docs",
        r1_docs.len()
    );
    let r1_bench = benchmark_real_corpus(
        "R1_Real_Phoenix_Bonsai_Prose_Notes",
        "Deduplicated genuine .md/.txt in [4KB, 256KB] from docs/, phoenix-native/, rust/, program-infrastructure/, experiments/ (excl. target/dist/cache/artifacts/results/validation/held_out and >256KB monolithic dumps)",
        &r1_docs,
        &queries,
    )?;
    eprintln!(
        "  R1: {} docs ({:.2} MB), vocab={}, GuardRAM={:.2} MB ({:.1}% of raw; vocab={:.2} MB, CSR={:.2} MB), build QPS={:.2}s Guard={:.2}s",
        r1_bench.n_docs,
        r1_bench.total_raw_mb,
        r1_bench.vocab_size,
        r1_bench.guard_ram_total_mb,
        r1_bench.guard_ram_pct_of_raw_corpus,
        r1_bench.guard_ram_vocab_mb,
        r1_bench.guard_ram_csr_mb,
        r1_bench.qps_index_build_sec,
        r1_bench.guard_index_build_sec
    );
    eprintln!(
        "  R1 Stage3: Naive med={:.1}us p95={:.1}us p99={:.1}us -> Lazy100 med={:.1}us p95={:.1}us p99={:.1}us ({:.1}x med / {:.1}x p95 / {:.1}x p99) | parity mis e={} l100={} l10={}",
        r1_bench.stage3_naive_lat.median_us,
        r1_bench.stage3_naive_lat.p95_us,
        r1_bench.stage3_naive_lat.p99_us,
        r1_bench.stage3_lazy100_lat.median_us,
        r1_bench.stage3_lazy100_lat.p95_us,
        r1_bench.stage3_lazy100_lat.p99_us,
        r1_bench.speedup_median_lazy100_vs_naive,
        r1_bench.speedup_p95_lazy100_vs_naive,
        r1_bench.speedup_p99_lazy100_vs_naive,
        r1_bench.exact_parity_mismatches_eager,
        r1_bench.exact_parity_mismatches_lazy100,
        r1_bench.exact_parity_mismatches_lazy10
    );
    eprintln!(
        "  R1 Fallbacks: {}/{} queries ({} compound queries), {} calls / {} checked ({:.2}%), {:.2} MB scanned | no-fb med={:.1}us p99={:.1}us vs with-fb med={:.1}us p99={:.1}us",
        r1_bench.queries_triggering_streaming_fallback,
        r1_bench.queries_evaluated,
        r1_bench.queries_with_compound_spans,
        r1_bench.streaming_fallback_calls,
        r1_bench.lazy100_candidates_checked,
        r1_bench.streaming_fallback_rate_per_checked_cand * 100.0,
        r1_bench.streaming_fallback_raw_mb_scanned,
        r1_bench.stage3_lazy100_no_fallback_lat.median_us,
        r1_bench.stage3_lazy100_no_fallback_lat.p99_us,
        r1_bench.stage3_lazy100_with_fallback_lat.median_us,
        r1_bench.stage3_lazy100_with_fallback_lat.p99_us
    );

    let r2_docs = collect_real_phoenix_docs(&root, true, 8_192, 262_144)?;
    eprintln!(
        "Collected R2 (Prose + Rust Source .md/.txt/.rs 8KB..256KB): {} unique docs",
        r2_docs.len()
    );
    let r2_bench = benchmark_real_corpus(
        "R2_Real_Phoenix_Bonsai_Prose_Plus_Rust",
        "Deduplicated genuine .md/.txt/.rs in [8KB, 256KB] from docs/, phoenix-native/, rust/, program-infrastructure/, experiments/ (excl. target/dist/cache/artifacts/results/validation/held_out and >256KB monolithic dumps)",
        &r2_docs,
        &queries,
    )?;
    eprintln!(
        "  R2: {} docs ({:.2} MB), vocab={}, GuardRAM={:.2} MB ({:.1}% of raw; vocab={:.2} MB, CSR={:.2} MB), build QPS={:.2}s Guard={:.2}s",
        r2_bench.n_docs,
        r2_bench.total_raw_mb,
        r2_bench.vocab_size,
        r2_bench.guard_ram_total_mb,
        r2_bench.guard_ram_pct_of_raw_corpus,
        r2_bench.guard_ram_vocab_mb,
        r2_bench.guard_ram_csr_mb,
        r2_bench.qps_index_build_sec,
        r2_bench.guard_index_build_sec
    );
    eprintln!(
        "  R2 Stage3: Naive med={:.1}us p95={:.1}us p99={:.1}us -> Lazy100 med={:.1}us p95={:.1}us p99={:.1}us ({:.1}x med / {:.1}x p95 / {:.1}x p99) | parity mis e={} l100={} l10={}",
        r2_bench.stage3_naive_lat.median_us,
        r2_bench.stage3_naive_lat.p95_us,
        r2_bench.stage3_naive_lat.p99_us,
        r2_bench.stage3_lazy100_lat.median_us,
        r2_bench.stage3_lazy100_lat.p95_us,
        r2_bench.stage3_lazy100_lat.p99_us,
        r2_bench.speedup_median_lazy100_vs_naive,
        r2_bench.speedup_p95_lazy100_vs_naive,
        r2_bench.speedup_p99_lazy100_vs_naive,
        r2_bench.exact_parity_mismatches_eager,
        r2_bench.exact_parity_mismatches_lazy100,
        r2_bench.exact_parity_mismatches_lazy10
    );
    eprintln!(
        "  R2 Fallbacks: {}/{} queries ({} compound queries), {} calls / {} checked ({:.2}%), {:.2} MB scanned | no-fb med={:.1}us p99={:.1}us vs with-fb med={:.1}us p99={:.1}us",
        r2_bench.queries_triggering_streaming_fallback,
        r2_bench.queries_evaluated,
        r2_bench.queries_with_compound_spans,
        r2_bench.streaming_fallback_calls,
        r2_bench.lazy100_candidates_checked,
        r2_bench.streaming_fallback_rate_per_checked_cand * 100.0,
        r2_bench.streaming_fallback_raw_mb_scanned,
        r2_bench.stage3_lazy100_no_fallback_lat.median_us,
        r2_bench.stage3_lazy100_no_fallback_lat.p99_us,
        r2_bench.stage3_lazy100_with_fallback_lat.median_us,
        r2_bench.stage3_lazy100_with_fallback_lat.p99_us
    );

    eprintln!("\n=== PART 3: T4 vs T8 Query-Stratum Reconciliation (DEV) ===");
    let stratum = run_part3_stratum_reconciliation(&it0_artifacts, &it2_dir)?;
    eprintln!(
        "TREC-COVID T8\\T4: {} queries ({} in [1.35, 1.45) band -> net@100={:+} [rec={}, disp={}])",
        stratum.trec_covid_t8_minus_t4_count,
        stratum.trec_covid_in_135_145_band_count,
        stratum.trec_covid_in_135_145_band_net100,
        stratum.trec_covid_in_135_145_band_rec100,
        stratum.trec_covid_in_135_145_band_disp100
    );
    for q in &stratum.trec_covid_diff_queries {
        eprintln!(
            "  tc_q{:02} | cov={:.3} ratio={:.3} band135_145={} | d10={:+2} (r={},d={},qnp={}) | d100={:+3} (r={},d={},qnp={}) | {}",
            q.query_idx,
            q.top1_idf_cov,
            q.top1_to_top10_ratio,
            q.in_ratio_135_145_band,
            q.delta_net_at_10,
            q.delta_rec_at_10,
            q.delta_disp_at_10,
            q.delta_qnp_at_10,
            q.delta_net_at_100,
            q.delta_rec_at_100,
            q.delta_disp_at_100,
            q.delta_qnp_at_100,
            q.query_text
        );
    }
    eprintln!(
        "SciDocs    T8\\T4: {} queries -> net@10={:+}, net@100={:+}",
        stratum.scidocs_t8_minus_t4_count,
        stratum.scidocs_t8_minus_t4_net10,
        stratum.scidocs_t8_minus_t4_net100
    );
    eprintln!(
        "Quora      T8\\T4: {} queries ({} in [1.35, 1.45)) -> net@10={:+} (qnp10={}), net@100={:+} (qnp100={})",
        stratum.quora_t8_minus_t4_count,
        stratum.quora_t8_minus_t4_in_135_145_count,
        stratum.quora_t8_minus_t4_net10,
        stratum.quora_t8_minus_t4_qnp10,
        stratum.quora_t8_minus_t4_net100,
        stratum.quora_t8_minus_t4_qnp100
    );

    let report = ClaimBoundaryAuditReport {
        schema: "phoenix.contextual_retrieval_03.claim_boundary_audit/v1",
        audit_status: "READ_ONLY_POST_FREEZE_AUDIT_NO_OPTIMIZATION",
        part1_semantic_reversal_forensic: sem_rows,
        part1_semantic_reversal_genuinely_isolated_count: sem_isolated,
        part1_matched_token_diagnostic: diag_rows,
        part1_matched_token_diagnostic_admitted_count: diag_admitted,
        part1_matched_token_diagnostic_l0_retrieved_count: diag_l0_ret,
        part2_real_doc_r1_prose_and_notes: r1_bench,
        part2_real_doc_r2_prose_and_rust: r2_bench,
        part3_t4_vs_t8_stratum_reconciliation: stratum,
    };

    let out_path = it3_dir.join(r"results\it3_claim_boundary_audit.json");
    serde_json::to_writer_pretty(File::create(&out_path)?, &report)?;
    eprintln!("\nWrote {}", out_path.display());
    Ok(())
}
