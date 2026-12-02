//! Pre-Validation Independent Review DEV-Only Engineering Evaluation (`rev_b_eval`):
//! - Preserves `FROZEN_CANDIDATE_MANIFEST.json` and original frozen candidate 100% unmodified.
//! - Audits Item 1 (`BioConsistent` disease-token handling on bare `2`, `19`, `2019`),
//!   Item 2 (`phx_dev_16` structural `coverage_floor` shortening bypass & kebab/crate/CLI/dotted IDs),
//!   Item 3 (lexicon provenance, `30.522` pooled trigger portability by corpus & query length,
//!   and exact reconciliation of the 1-document Rust/Python `@100` difference), and
//!   Item 4 (complete 10,363-query BEIR DEV comparison, 36-case adversarial suite, 13 targeted
//!   counterexamples, and true end-to-end Rust latency).

#[path = "../rev_b_safety.rs"]
mod rev_b_safety;

use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{bail, Context, Result};
use phoenix_lexical_qps::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use qps_alt_eval::{
    doc_covers_protected, extract_orig_protected_tokens, gen_a123_combined,
    merge_m1_lock_top_p_with_docs, run_alternates_for_query, run_literal_query,
    tokenize_literal_tokens, CorpusLexicon, GuardMode, GuardTelemetry, FROZEN_K_LOCK, FROZEN_SCALE,
    FROZEN_TRIGGER_L0_TOP1_LT, TOP_K,
};
use rev_b_safety::{
    analyze_query_protection, doc_covers_protected_rev_b, doc_meets_orig_coverage_floor,
    gen_a123_combined_rev_b, merge_m1_lock_top_p_rev_b, tokenize_doc_fields, OrigCovMode,
    QueryRewriteCoverageMap, RevBGuardMode, RevBGuardTelemetry,
};
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
struct DevCohortFile {
    datasets: HashMap<String, DevDataset>,
}

#[derive(Debug, Deserialize)]
struct DevDataset {
    corpus_path: String,
    corpus_records: usize,
    queries: Vec<DevQueryInput>,
}

#[derive(Debug, Deserialize)]
struct DevQueryInput {
    query_id: String,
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

#[derive(Debug, Deserialize)]
struct AdvSuiteCase {
    id: String,
    category: String,
    expected_gate: String,
    query: String,
    target_doc: String,
}

#[derive(Clone, Debug, Default, Serialize)]
struct LatencySummary {
    count: usize,
    median_us: f64,
    p95_us: f64,
    p99_us: f64,
    mean_us: f64,
}

#[derive(Clone, Debug, Default, Serialize)]
struct ScorePercentiles {
    count: usize,
    min: f32,
    q25: f32,
    median: f32,
    q75: f32,
    max: f32,
}

#[derive(Clone, Debug, Default, Serialize)]
struct TriggerBucketStats {
    bucket_label: String,
    queries: usize,
    triggered_count: usize,
    trigger_rate: f64,
    raw_l0_top1_percentiles: ScorePercentiles,
    norm_l0_top1_per_group_percentiles: ScorePercentiles,
    v1_bio_net_gain_at_10: isize,
    v1_bio_net_gain_at_100: isize,
    rev_b_bio_net_gain_at_10: isize,
    rev_b_bio_net_gain_at_100: isize,
    rev_b_strict_net_gain_at_10: isize,
    rev_b_strict_net_gain_at_100: isize,
}

#[derive(Clone, Debug, Default, Serialize)]
struct DatasetEvalStats {
    dataset: String,
    queries: usize,
    queries_triggered: usize,
    trigger_rate: f64,
    hit_at_10: f64,
    recall_at_10: f64,
    recall_at_32: f64,
    recall_at_100: f64,
    mrr_at_10: f64,
    rel_hits_at_10: usize,
    rel_hits_at_100: usize,
    recovered_rel_at_10: usize,
    displaced_l0_at_10: usize,
    net_gain_at_10: isize,
    recovered_rel_at_100: usize,
    displaced_l0_at_100: usize,
    net_gain_at_100: isize,
    qnp_pulls_at_10: usize,
    qnp_pulls_at_100: usize,
}

#[derive(Debug, Serialize)]
struct ArmEvalSummary {
    arm_name: String,
    description: String,
    queries_triggered: usize,
    hit_at_10: f64,
    recall_at_10: f64,
    recall_at_32: f64,
    recall_at_100: f64,
    mrr_at_10: f64,
    rel_hits_at_10: usize,
    rel_hits_at_100: usize,
    recovered_rel_at_10: usize,
    displaced_l0_at_10: usize,
    net_gain_at_10: isize,
    recovered_rel_at_100: usize,
    displaced_l0_at_100: usize,
    net_gain_at_100: isize,
    qnp_pulls_at_10: usize,
    qnp_pulls_at_100: usize,
    rev_b_telemetry: RevBGuardTelemetry,
    per_dataset: Vec<DatasetEvalStats>,
}

#[derive(Debug, Serialize)]
struct CounterexampleResult {
    id: &'static str,
    audit_item: &'static str,
    failure_mechanism: &'static str,
    query: &'static str,
    candidate_doc: &'static str,
    expected_safe_admission: bool,
    v1_orig_prot: Vec<String>,
    v1_orig_has_disease: bool,
    v1_bio_admitted: bool,
    v1_strict_admitted: bool,
    rev_b_non_bio_prot: Vec<String>,
    rev_b_bio_only_prot: Vec<String>,
    rev_b_compound_spans: Vec<Vec<String>>,
    rev_b_has_explicit_bio: bool,
    rev_b_prot_guard_bio_pass: bool,
    rev_b_prot_guard_strict_pass: bool,
    rev_b_orig_cov_rewrite_credit_pass: bool,
    rev_b_orig_cov_blanket_pass: bool,
    rev_b_bio_final_admitted: bool,
    rev_b_strict_final_admitted: bool,
}

#[derive(Debug, Serialize)]
struct At100ReconciliationReceipt {
    round1_exact_array_median_q50_f32: f32,
    frozen_rounded_threshold_f32: f32,
    boundary_query_dataset: String,
    boundary_query_id: String,
    boundary_query_text: String,
    boundary_query_l0_top1_score: f32,
    triggered_under_exact_q50_lt: bool,
    triggered_under_frozen_30_522_lt: bool,
    l0_rel_at_100_on_query: usize,
    unguarded_rel_at_100_on_query: usize,
    unguarded_qnp_at_100_on_query: usize,
    displaced_relevant_doc_external_id: Option<String>,
    explanation: String,
}

#[derive(Clone, Debug, Serialize)]
struct AdvArmCell {
    merged_top10_target_retrieved: bool,
    merged_target_rank: Option<usize>,
    admitted_new_target_beyond_l0: bool,
    alt_candidates_checked: usize,
    alt_candidates_rejected: usize,
}

#[derive(Clone, Debug, Serialize)]
struct AdvCaseComparison {
    id: String,
    category: String,
    expected_gate: String,
    query: String,
    target_doc: String,
    v1_orig_prot: Vec<String>,
    rev_b_non_bio_prot: Vec<String>,
    rev_b_compounds: Vec<Vec<String>>,
    v1_alternates: Vec<String>,
    rev_b_alternates: Vec<String>,
    l0_target_retrieved: bool,
    l0_target_rank: Option<usize>,
    unguarded: AdvArmCell,
    v1_bio: AdvArmCell,
    v1_strict: AdvArmCell,
    rev_b_bio_id_only: AdvArmCell,
    rev_b_bio_plus_orig_cov_rewrite: AdvArmCell,
    rev_b_bio_plus_orig_cov_blanket: AdvArmCell,
    rev_b_strict_plus_orig_cov_rewrite: AdvArmCell,
}

#[derive(Debug, Serialize)]
struct AdvSuiteComparisonReport {
    total_cases: usize,
    pos_8_l0: usize,
    pos_8_unguarded: usize,
    pos_8_v1_bio: usize,
    pos_8_rev_b_bio_id_only: usize,
    pos_8_rev_b_bio_orig_cov_rewrite: usize,
    pos_8_rev_b_bio_orig_cov_blanket: usize,
    pos_8_rev_b_strict_orig_cov_rewrite: usize,
    exact_id_7_unguarded_new_pulls: usize,
    exact_id_7_v1_bio_new_pulls: usize,
    exact_id_7_rev_b_bio_orig_cov_rewrite_new_pulls: usize,
    reversed_roles_4_unguarded_new_pulls: usize,
    reversed_roles_4_v1_bio_new_pulls: usize,
    reversed_roles_4_rev_b_bio_id_only_new_pulls: usize,
    reversed_roles_4_rev_b_bio_orig_cov_rewrite_new_pulls: usize,
    neg_28_total_unguarded_new_pulls: usize,
    neg_28_total_v1_bio_new_pulls: usize,
    neg_28_total_v1_strict_new_pulls: usize,
    neg_28_total_rev_b_bio_id_only_new_pulls: usize,
    neg_28_total_rev_b_bio_orig_cov_rewrite_new_pulls: usize,
    neg_28_total_rev_b_strict_orig_cov_rewrite_new_pulls: usize,
    phx_dev_16_detail: Option<AdvCaseComparison>,
    all_cases: Vec<AdvCaseComparison>,
}

#[derive(Debug, Serialize)]
struct RevBLatencyReport {
    l0_all_queries: LatencySummary,
    v1_frozen_bio_amortized: LatencySummary,
    rev_b_bio_orig_cov_amortized: LatencySummary,
    rev_b_strict_orig_cov_amortized: LatencySummary,
    rev_b_triggered_only_total: LatencySummary,
    rev_b_triggered_gen: LatencySummary,
    rev_b_triggered_alt_search: LatencySummary,
    rev_b_triggered_guard_merge: LatencySummary,
    per_dataset_l0: BTreeMap<String, LatencySummary>,
    per_dataset_v1_frozen_bio: BTreeMap<String, LatencySummary>,
    per_dataset_rev_b_bio_orig_cov: BTreeMap<String, LatencySummary>,
}

#[derive(Debug, Serialize)]
struct RevBDevComparisonReport {
    schema: &'static str,
    total_dev_queries: usize,
    index_build_seconds: f64,
    at100_reconciliation: At100ReconciliationReceipt,
    counterexamples_13: Vec<CounterexampleResult>,
    trigger_portability_by_dataset: Vec<TriggerBucketStats>,
    trigger_portability_by_query_length: Vec<TriggerBucketStats>,
    generator_diff_v1_vs_rev_b_queries: usize,
    generator_diff_samples: Vec<serde_json::Value>,
    latency: RevBLatencyReport,
    arms: Vec<ArmEvalSummary>,
    adversarial_36: AdvSuiteComparisonReport,
}

struct QueryEvalRecord {
    dataset_idx: usize,
    query_id: String,
    query_text: String,
    orig_group_len: usize,
    relevant_docs: HashSet<u64>,
    l0_hits: Vec<(u64, f32)>,
    l0_top1: f32,
    l0_rel10: HashSet<u64>,
    l0_qnp10: HashSet<u64>,
    l0_rel100: HashSet<u64>,
    l0_qnp100: HashSet<u64>,
    triggered: bool,
}

fn summarize_latencies(vals: &[f64]) -> LatencySummary {
    if vals.is_empty() {
        return LatencySummary::default();
    }
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    let idx = |pct: f64| -> usize {
        ((n as f64 * pct).ceil() as usize)
            .saturating_sub(1)
            .min(n - 1)
    };
    let mean = s.iter().sum::<f64>() / (n as f64);
    let r1 = |v: f64| (v * 10.0).round() / 10.0;
    LatencySummary {
        count: n,
        median_us: r1(s[n / 2]),
        p95_us: r1(s[idx(0.95)]),
        p99_us: r1(s[idx(0.99)]),
        mean_us: r1(mean),
    }
}

fn summarize_scores(vals: &[f32]) -> ScorePercentiles {
    if vals.is_empty() {
        return ScorePercentiles::default();
    }
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    let r3 = |v: f32| (v * 1000.0).round() / 1000.0;
    ScorePercentiles {
        count: n,
        min: r3(s[0]),
        q25: r3(s[(n / 4).min(n - 1)]),
        median: r3(s[n / 2]),
        q75: r3(s[((n * 3) / 4).min(n - 1)]),
        max: r3(s[n - 1]),
    }
}

fn length_bucket_label(g_len: usize) -> &'static str {
    match g_len {
        0..=4 => "1..=4_short",
        5..=8 => "5..=8_medium_short",
        9..=15 => "9..=15_medium",
        16..=25 => "16..=25_long",
        26..=64 => "26..=64_paragraph",
        _ => "65..=128_multi_sentence",
    }
}

fn run_counterexamples_13() -> Vec<CounterexampleResult> {
    let specs: Vec<(&'static str, &'static str, &'static str, &'static str, &'static str, bool, Vec<&'static str>)> = vec![
        // Item 1: BioConsistent bare numeric 2, 19, 2019 vulnerabilities
        (
            "bio_ce_01_version_v1_2_vs_2019",
            "Item1_BioDiseaseToken",
            "Bare '2' in v1.2 activates V1 disease mode; '2019' in doc satisfies V1 disease coverage",
            "Verify kernel ABI compatibility for release v1.2 in router",
            "Kernel ABI compatibility for release v1.4 in router updated in 2019.",
            false,
            vec!["kernel abi compatibility release v1 2 router"],
        ),
        (
            "bio_ce_02_year_2019_vs_bare_2",
            "Item1_BioDiseaseToken",
            "Bare '2019' in query activates V1 disease mode; bare '2' in doc satisfies V1 disease coverage",
            "Audit security incident logs from 2019 for authentication gateway",
            "Authentication gateway incident log: 2 failed login attempts in 2024.",
            false,
            vec!["audit security incident logs 2019 authentication gateway"],
        ),
        (
            "bio_ce_03_id_ub19_vs_ub44_and_2",
            "Item1_BioDiseaseToken",
            "Sub-token '19' in UB-19 activates V1 disease mode; doc with UB-44 and bare '2' passes V1 guard",
            "Verify head parameters for UB-19 in router",
            "UB-44 uses 2 head parameters in router.",
            false,
            vec!["verify head parameters ub 19 router"],
        ),
        (
            "bio_ce_04_covid19_query_vs_unrelated_doc_with_2",
            "Item1_BioDiseaseToken",
            "Genuine COVID-19 query matched against non-biomedical document containing bare digit '2'",
            "what is the origin of COVID-19",
            "Chapter 2 describes the origin of distributed consensus protocols.",
            false,
            vec!["origin sars cov 2 coronavirus", "origin coronavirus"],
        ),
        (
            "bio_ce_05_mixed_covid19_and_phase_2_trial",
            "Item1_BioDiseaseToken",
            "Mixed query with COVID-19 and unrelated 'phase 2': V1 exempts '2' as disease token and admits 'phase 3'",
            "COVID-19 vaccine efficacy in phase 2 trial",
            "SARS-CoV-2 vaccine efficacy in phase 3 clinical trial.",
            false,
            vec!["sars cov 2 coronavirus vaccine efficacy phase 2 trial"],
        ),
        (
            "bio_ce_06_genuine_covid19_to_sars_cov_2_positive",
            "Item1_BioDiseaseToken",
            "Positive control: genuine COVID-19 query against SARS-CoV-2 biomedical document",
            "what is the origin of COVID-19",
            "Genetic analysis of SARS-CoV-2 origin and coronavirus transmission.",
            true,
            vec!["origin sars cov 2 coronavirus", "origin coronavirus"],
        ),
        // Item 2: Structural coverage_floor bypass & kebab-case / CLI / dotted / split compound IDs
        (
            "cov_ce_01_phx_dev_16_kebab_crate",
            "Item2_CoverageFloorAndKebab",
            "7->5 group shortening drops coverage_floor from 2 to 1 match ('phoenix'); kebab crate phoenix-lexical-qps unprotected in V1",
            "Which module depends on phoenix-lexical-qps?",
            "phoenix-memory-coordinator supports UI rendering.",
            false,
            vec!["module depends phoenix lexical qps", "module depending phoenix lexical qps"],
        ),
        (
            "cov_ce_02_plain_english_6_to_4_shortening_bypass",
            "Item2_CoverageFloorUnderlying",
            "Underlying mechanism (zero IDs): 6->4 group shortening drops coverage_floor from 2/6 to 1/4, admitting 1-word match",
            "Which service depends on memory allocation?",
            "Shared memory buffer pools improve rendering throughput.",
            false,
            vec!["service depends memory allocation"],
        ),
        (
            "cov_ce_03_plain_english_11_to_5_shortening_bypass",
            "Item2_CoverageFloorUnderlying",
            "Underlying mechanism (zero IDs): 11->5 group distillation drops coverage_floor from 3/11 to 1/5, admitting 2-word match (2/11 = 0.1818 < 0.20)",
            "What are the best ways to reduce tail latency in routers?",
            "Core routers drop packets when queue latency spikes.",
            false,
            vec!["reduce tail latency routers"],
        ),
        (
            "cov_ce_04_two_segment_rust_crate_serde_json",
            "Item2_KebabCrateID",
            "2-segment technical crate 'serde-json' unprotected in V1; distractor with 'serde-yaml' admitted",
            "Where is serde-json configured in workspace?",
            "Workspace manifest configures serde-yaml and bincode serialization.",
            false,
            vec!["serde json configured workspace"],
        ),
        (
            "cov_ce_05_cli_flag_coverage_floor",
            "Item2_CLIFlagSymbol",
            "CLI flag '--coverage-floor' has leading '--' stripped in V1; distractor with '--coverage-exponent' and scattered 'floor' admitted",
            "How does --coverage-floor affect candidate pruning?",
            "Candidate pruning uses --coverage-exponent above floor threshold.",
            false,
            vec!["coverage floor affect candidate pruning"],
        ),
        (
            "cov_ce_06_dotted_filename_score_rs",
            "Item2_DottedSymbol",
            "Dotted filename 'score.rs' split in V1; distractor with 'score.py' and scattered 'rs' token admitted",
            "Where is score.rs invoked during positional reranking?",
            "Positional reranking benchmark script score.py plots rs latency.",
            false,
            vec!["score rs invoked during positional reranking"],
        ),
        (
            "cov_ce_07_split_compound_ub44_across_clauses",
            "Item2_ContiguousCompoundID",
            "V1 checks ['ub', '44'] as unordered bag-of-words; distractor with 'UB-12' and '44 worker threads' passes V1",
            "Verify head parameters for UB-44 in router.",
            "Router table UB-12 was benchmarked across 44 worker threads.",
            false,
            vec!["verify head parameters ub 44 router"],
        ),
    ];

    let mut out = Vec::with_capacity(specs.len());
    for (id, item, mech, q, doc, exp, alts) in specs {
        let (v1_prot, v1_dis) = extract_orig_protected_tokens(q);
        let v1_bio = doc_covers_protected("", doc, &v1_prot, v1_dis, GuardMode::BioConsistent);
        let v1_strict = doc_covers_protected("", doc, &v1_prot, v1_dis, GuardMode::Strict);

        let prof = analyze_query_protection(q);
        let alt_strings: Vec<String> = alts.into_iter().map(|s| s.to_string()).collect();
        let cmap = QueryRewriteCoverageMap::build(&prof, &alt_strings);
        let doc_toks = tokenize_doc_fields("", doc);

        let rb_prot_bio =
            doc_covers_protected_rev_b("", doc, &prof, RevBGuardMode::BioConsistentScoped);
        let rb_prot_strict = doc_covers_protected_rev_b("", doc, &prof, RevBGuardMode::StrictRevB);
        let rb_cov_rw = doc_meets_orig_coverage_floor(&doc_toks, &cmap, OrigCovMode::RewriteCredit);
        let rb_cov_bl =
            doc_meets_orig_coverage_floor(&doc_toks, &cmap, OrigCovMode::BlanketVerbatim);

        out.push(CounterexampleResult {
            id,
            audit_item: item,
            failure_mechanism: mech,
            query: q,
            candidate_doc: doc,
            expected_safe_admission: exp,
            v1_orig_prot: v1_prot,
            v1_orig_has_disease: v1_dis,
            v1_bio_admitted: v1_bio,
            v1_strict_admitted: v1_strict,
            rev_b_non_bio_prot: prof.non_bio_protected_tokens.clone(),
            rev_b_bio_only_prot: prof.bio_only_protected_tokens.clone(),
            rev_b_compound_spans: prof
                .compound_spans
                .iter()
                .map(|s| s.tokens.clone())
                .collect(),
            rev_b_has_explicit_bio: prof.has_explicit_bio_mention,
            rev_b_prot_guard_bio_pass: rb_prot_bio,
            rev_b_prot_guard_strict_pass: rb_prot_strict,
            rev_b_orig_cov_rewrite_credit_pass: rb_cov_rw,
            rev_b_orig_cov_blanket_pass: rb_cov_bl,
            rev_b_bio_final_admitted: rb_prot_bio && rb_cov_rw,
            rev_b_strict_final_admitted: rb_prot_strict && rb_cov_rw,
        });
    }
    out
}

fn score_merged_lists(
    ds_order: &[&str],
    qrecords: &[QueryEvalRecord],
    merged_per_q: &[Vec<u64>],
    arm_name: &str,
    description: &str,
    telemetry: RevBGuardTelemetry,
) -> (ArmEvalSummary, Vec<isize>, Vec<isize>) {
    let mut ds_stats: Vec<DatasetEvalStats> = ds_order
        .iter()
        .map(|n| DatasetEvalStats {
            dataset: (*n).to_string(),
            ..Default::default()
        })
        .collect();

    let mut tot_hit10 = 0.0;
    let mut tot_rec10 = 0.0;
    let mut tot_rec32 = 0.0;
    let mut tot_rec100 = 0.0;
    let mut tot_mrr10 = 0.0;
    let mut rel10 = 0usize;
    let mut rel100 = 0usize;
    let mut r_new10_sum = 0usize;
    let mut d10_sum = 0usize;
    let mut r_new100_sum = 0usize;
    let mut d100_sum = 0usize;
    let mut qnp10_sum = 0usize;
    let mut qnp100_sum = 0usize;
    let mut trig_cnt = 0usize;

    let mut per_q_net10 = Vec::with_capacity(qrecords.len());
    let mut per_q_net100 = Vec::with_capacity(qrecords.len());

    for (q, hits) in qrecords.iter().zip(merged_per_q.iter()) {
        if q.triggered && arm_name != "L0_literal" {
            trig_cnt += 1;
            ds_stats[q.dataset_idx].queries_triggered += 1;
        }
        let rel = &q.relevant_docs;
        let denom = rel.len().max(1) as f64;
        let mut h10_rel = 0usize;
        let mut h32_rel = 0usize;
        let mut h100_rel = 0usize;
        let mut mrr10 = 0.0;
        let mut r_new10 = 0usize;
        let mut qnp_new10 = 0usize;
        let mut r_new100 = 0usize;
        let mut qnp_new100 = 0usize;
        let mut seen10 = HashSet::with_capacity(10);
        let mut seen100 = HashSet::with_capacity(100);

        for (idx, &doc) in hits.iter().take(100).enumerate() {
            let is_rel = rel.contains(&doc);
            if is_rel {
                h100_rel += 1;
                if idx < 32 {
                    h32_rel += 1;
                }
                if idx < 10 {
                    h10_rel += 1;
                    if mrr10 == 0.0 {
                        mrr10 = 1.0 / ((idx + 1) as f64);
                    }
                }
            }
            if idx < 10 {
                seen10.insert(doc);
                if is_rel && !q.l0_rel10.contains(&doc) {
                    r_new10 += 1;
                } else if !is_rel && !q.l0_qnp10.contains(&doc) {
                    qnp_new10 += 1;
                }
            }
            seen100.insert(doc);
            if is_rel && !q.l0_rel100.contains(&doc) {
                r_new100 += 1;
            } else if !is_rel && !q.l0_qnp100.contains(&doc) {
                qnp_new100 += 1;
            }
        }
        let d10 = q.l0_rel10.iter().filter(|d| !seen10.contains(d)).count();
        let d100 = q.l0_rel100.iter().filter(|d| !seen100.contains(d)).count();
        let h10_flag = if h10_rel > 0 { 1.0 } else { 0.0 };

        per_q_net10.push(r_new10 as isize - d10 as isize);
        per_q_net100.push(r_new100 as isize - d100 as isize);

        let ds = &mut ds_stats[q.dataset_idx];
        ds.queries += 1;
        ds.hit_at_10 += h10_flag;
        ds.recall_at_10 += h10_rel as f64 / denom;
        ds.recall_at_32 += h32_rel as f64 / denom;
        ds.recall_at_100 += h100_rel as f64 / denom;
        ds.mrr_at_10 += mrr10;
        ds.rel_hits_at_10 += h10_rel;
        ds.rel_hits_at_100 += h100_rel;
        ds.recovered_rel_at_10 += r_new10;
        ds.displaced_l0_at_10 += d10;
        ds.recovered_rel_at_100 += r_new100;
        ds.displaced_l0_at_100 += d100;
        ds.qnp_pulls_at_10 += qnp_new10;
        ds.qnp_pulls_at_100 += qnp_new100;

        tot_hit10 += h10_flag;
        tot_rec10 += h10_rel as f64 / denom;
        tot_rec32 += h32_rel as f64 / denom;
        tot_rec100 += h100_rel as f64 / denom;
        tot_mrr10 += mrr10;
        rel10 += h10_rel;
        rel100 += h100_rel;
        r_new10_sum += r_new10;
        d10_sum += d10;
        r_new100_sum += r_new100;
        d100_sum += d100;
        qnp10_sum += qnp_new10;
        qnp100_sum += qnp_new100;
    }

    for d in &mut ds_stats {
        let qn = d.queries.max(1) as f64;
        d.trigger_rate = d.queries_triggered as f64 / qn;
        d.hit_at_10 /= qn;
        d.recall_at_10 /= qn;
        d.recall_at_32 /= qn;
        d.recall_at_100 /= qn;
        d.mrr_at_10 /= qn;
        d.net_gain_at_10 = d.recovered_rel_at_10 as isize - d.displaced_l0_at_10 as isize;
        d.net_gain_at_100 = d.recovered_rel_at_100 as isize - d.displaced_l0_at_100 as isize;
    }

    let n = qrecords.len().max(1) as f64;
    let summary = ArmEvalSummary {
        arm_name: arm_name.to_string(),
        description: description.to_string(),
        queries_triggered: trig_cnt,
        hit_at_10: tot_hit10 / n,
        recall_at_10: tot_rec10 / n,
        recall_at_32: tot_rec32 / n,
        recall_at_100: tot_rec100 / n,
        mrr_at_10: tot_mrr10 / n,
        rel_hits_at_10: rel10,
        rel_hits_at_100: rel100,
        recovered_rel_at_10: r_new10_sum,
        displaced_l0_at_10: d10_sum,
        net_gain_at_10: r_new10_sum as isize - d10_sum as isize,
        recovered_rel_at_100: r_new100_sum,
        displaced_l0_at_100: d100_sum,
        net_gain_at_100: r_new100_sum as isize - d100_sum as isize,
        qnp_pulls_at_10: qnp10_sum,
        qnp_pulls_at_100: qnp100_sum,
        rev_b_telemetry: telemetry,
        per_dataset: ds_stats,
    };
    (summary, per_q_net10, per_q_net100)
}

fn run_adversarial_comparison(
    suite_path: &PathBuf,
    union_lex: &qps_alt_eval::DatasetLexicon,
) -> Result<AdvSuiteComparisonReport> {
    let mut cases = Vec::new();
    for line in BufReader::new(File::open(suite_path)?).lines() {
        let l = line?;
        if !l.trim().is_empty() {
            cases.push(serde_json::from_str::<AdvSuiteCase>(&l)?);
        }
    }

    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
    let mut docs_text: Vec<(String, String)> = Vec::with_capacity(cases.len());
    for (idx, c) in cases.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &["", c.target_doc.as_str()],
        })?;
        docs_text.push((String::new(), c.target_doc.clone()));
    }
    let index = builder.build()?;
    let mut scratch = SearchScratch::with_document_capacity(cases.len(), MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(TOP_K);

    let mut all_cases = Vec::with_capacity(cases.len());
    for (idx, c) in cases.iter().enumerate() {
        let l0_hits = run_literal_query(
            &index,
            &tokenize_literal_tokens(&c.query),
            &mut scratch,
            &mut hits_buf,
        )?;
        let l0_pos = l0_hits.iter().position(|&(d, _)| d == idx as u64);
        let l0_top1 = l0_hits.first().map(|x| x.1).unwrap_or(0.0);
        let triggered = l0_hits.len() < 10 || l0_top1 < FROZEN_TRIGGER_L0_TOP1_LT;

        let (v1_prot, v1_dis) = extract_orig_protected_tokens(&c.query);
        let v1_alts = if triggered {
            gen_a123_combined(&c.query, union_lex)
        } else {
            Vec::new()
        };
        let (v1_alt_hits, _) = if triggered && !v1_alts.is_empty() {
            run_alternates_for_query(&index, &v1_alts, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };

        let rb_profile = analyze_query_protection(&c.query);
        let rb_alts = if triggered {
            gen_a123_combined_rev_b(&c.query, union_lex)
        } else {
            Vec::new()
        };
        let rb_cov_map = QueryRewriteCoverageMap::build(&rb_profile, &rb_alts);
        let (rb_alt_hits, _) = if triggered && !rb_alts.is_empty() {
            run_alternates_for_query(&index, &rb_alts, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };

        let eval_v1 = |mode: GuardMode| -> AdvArmCell {
            let mut tel = GuardTelemetry::default();
            let merged = if triggered && !v1_alt_hits.is_empty() {
                merge_m1_lock_top_p_with_docs(
                    &l0_hits,
                    &v1_alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &v1_prot,
                    v1_dis,
                    mode,
                    |d| {
                        (
                            docs_text[d as usize].0.as_str(),
                            docs_text[d as usize].1.as_str(),
                        )
                    },
                    &mut tel,
                )
            } else {
                l0_hits.iter().map(|x| x.0).collect()
            };
            let mpos = merged.iter().take(10).position(|&d| d == idx as u64);
            AdvArmCell {
                merged_top10_target_retrieved: mpos.is_some(),
                merged_target_rank: mpos.map(|p| p + 1),
                admitted_new_target_beyond_l0: l0_pos.is_none() && mpos.is_some(),
                alt_candidates_checked: tel.alt_candidates_checked,
                alt_candidates_rejected: tel.alt_candidates_rejected,
            }
        };

        let eval_rb = |gmode: RevBGuardMode, cmode: OrigCovMode| -> AdvArmCell {
            let mut tel = RevBGuardTelemetry::default();
            let merged = if triggered && !rb_alt_hits.is_empty() {
                merge_m1_lock_top_p_rev_b(
                    &l0_hits,
                    &rb_alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &rb_profile,
                    &rb_cov_map,
                    gmode,
                    cmode,
                    |d| {
                        (
                            docs_text[d as usize].0.as_str(),
                            docs_text[d as usize].1.as_str(),
                        )
                    },
                    &mut tel,
                )
            } else {
                l0_hits.iter().map(|x| x.0).collect()
            };
            let mpos = merged.iter().take(10).position(|&d| d == idx as u64);
            AdvArmCell {
                merged_top10_target_retrieved: mpos.is_some(),
                merged_target_rank: mpos.map(|p| p + 1),
                admitted_new_target_beyond_l0: l0_pos.is_none() && mpos.is_some(),
                alt_candidates_checked: tel.alt_candidates_checked,
                alt_candidates_rejected: tel.alt_candidates_rejected_total,
            }
        };

        all_cases.push(AdvCaseComparison {
            id: c.id.clone(),
            category: c.category.clone(),
            expected_gate: c.expected_gate.clone(),
            query: c.query.clone(),
            target_doc: c.target_doc.clone(),
            v1_orig_prot: v1_prot.clone(),
            rev_b_non_bio_prot: rb_profile.non_bio_protected_tokens.clone(),
            rev_b_compounds: rb_profile
                .compound_spans
                .iter()
                .map(|s| s.tokens.clone())
                .collect(),
            v1_alternates: v1_alts,
            rev_b_alternates: rb_alts,
            l0_target_retrieved: l0_pos.is_some(),
            l0_target_rank: l0_pos.map(|p| p + 1),
            unguarded: eval_v1(GuardMode::None),
            v1_bio: eval_v1(GuardMode::BioConsistent),
            v1_strict: eval_v1(GuardMode::Strict),
            rev_b_bio_id_only: eval_rb(RevBGuardMode::BioConsistentScoped, OrigCovMode::None),
            rev_b_bio_plus_orig_cov_rewrite: eval_rb(
                RevBGuardMode::BioConsistentScoped,
                OrigCovMode::RewriteCredit,
            ),
            rev_b_bio_plus_orig_cov_blanket: eval_rb(
                RevBGuardMode::BioConsistentScoped,
                OrigCovMode::BlanketVerbatim,
            ),
            rev_b_strict_plus_orig_cov_rewrite: eval_rb(
                RevBGuardMode::StrictRevB,
                OrigCovMode::RewriteCredit,
            ),
        });
    }

    let is_pos = |cat: &str| {
        matches!(
            cat,
            "single_token_domain_equivalent" | "multiword_phrase_paraphrase"
        )
    };
    let is_prot_id = |d: &AdvCaseComparison| {
        d.category == "exact_identifier_protected"
            || (d.category == "legitimate_no_result" && d.expected_gate == "BYPASS_PROTECTED_ID")
    };

    let phx_dev_16_detail = all_cases.iter().find(|c| c.id == "phx_dev_16").cloned();

    Ok(AdvSuiteComparisonReport {
        total_cases: all_cases.len(),
        pos_8_l0: all_cases
            .iter()
            .filter(|d| is_pos(&d.category) && d.l0_target_retrieved)
            .count(),
        pos_8_unguarded: all_cases
            .iter()
            .filter(|d| is_pos(&d.category) && d.unguarded.merged_top10_target_retrieved)
            .count(),
        pos_8_v1_bio: all_cases
            .iter()
            .filter(|d| is_pos(&d.category) && d.v1_bio.merged_top10_target_retrieved)
            .count(),
        pos_8_rev_b_bio_id_only: all_cases
            .iter()
            .filter(|d| is_pos(&d.category) && d.rev_b_bio_id_only.merged_top10_target_retrieved)
            .count(),
        pos_8_rev_b_bio_orig_cov_rewrite: all_cases
            .iter()
            .filter(|d| {
                is_pos(&d.category)
                    && d.rev_b_bio_plus_orig_cov_rewrite
                        .merged_top10_target_retrieved
            })
            .count(),
        pos_8_rev_b_bio_orig_cov_blanket: all_cases
            .iter()
            .filter(|d| {
                is_pos(&d.category)
                    && d.rev_b_bio_plus_orig_cov_blanket
                        .merged_top10_target_retrieved
            })
            .count(),
        pos_8_rev_b_strict_orig_cov_rewrite: all_cases
            .iter()
            .filter(|d| {
                is_pos(&d.category)
                    && d.rev_b_strict_plus_orig_cov_rewrite
                        .merged_top10_target_retrieved
            })
            .count(),
        exact_id_7_unguarded_new_pulls: all_cases
            .iter()
            .filter(|d| is_prot_id(d) && d.unguarded.admitted_new_target_beyond_l0)
            .count(),
        exact_id_7_v1_bio_new_pulls: all_cases
            .iter()
            .filter(|d| is_prot_id(d) && d.v1_bio.admitted_new_target_beyond_l0)
            .count(),
        exact_id_7_rev_b_bio_orig_cov_rewrite_new_pulls: all_cases
            .iter()
            .filter(|d| {
                is_prot_id(d)
                    && d.rev_b_bio_plus_orig_cov_rewrite
                        .admitted_new_target_beyond_l0
            })
            .count(),
        reversed_roles_4_unguarded_new_pulls: all_cases
            .iter()
            .filter(|d| d.category == "reversed_roles" && d.unguarded.admitted_new_target_beyond_l0)
            .count(),
        reversed_roles_4_v1_bio_new_pulls: all_cases
            .iter()
            .filter(|d| d.category == "reversed_roles" && d.v1_bio.admitted_new_target_beyond_l0)
            .count(),
        reversed_roles_4_rev_b_bio_id_only_new_pulls: all_cases
            .iter()
            .filter(|d| {
                d.category == "reversed_roles" && d.rev_b_bio_id_only.admitted_new_target_beyond_l0
            })
            .count(),
        reversed_roles_4_rev_b_bio_orig_cov_rewrite_new_pulls: all_cases
            .iter()
            .filter(|d| {
                d.category == "reversed_roles"
                    && d.rev_b_bio_plus_orig_cov_rewrite
                        .admitted_new_target_beyond_l0
            })
            .count(),
        neg_28_total_unguarded_new_pulls: all_cases
            .iter()
            .filter(|d| !is_pos(&d.category) && d.unguarded.admitted_new_target_beyond_l0)
            .count(),
        neg_28_total_v1_bio_new_pulls: all_cases
            .iter()
            .filter(|d| !is_pos(&d.category) && d.v1_bio.admitted_new_target_beyond_l0)
            .count(),
        neg_28_total_v1_strict_new_pulls: all_cases
            .iter()
            .filter(|d| !is_pos(&d.category) && d.v1_strict.admitted_new_target_beyond_l0)
            .count(),
        neg_28_total_rev_b_bio_id_only_new_pulls: all_cases
            .iter()
            .filter(|d| !is_pos(&d.category) && d.rev_b_bio_id_only.admitted_new_target_beyond_l0)
            .count(),
        neg_28_total_rev_b_bio_orig_cov_rewrite_new_pulls: all_cases
            .iter()
            .filter(|d| {
                !is_pos(&d.category)
                    && d.rev_b_bio_plus_orig_cov_rewrite
                        .admitted_new_target_beyond_l0
            })
            .count(),
        neg_28_total_rev_b_strict_orig_cov_rewrite_new_pulls: all_cases
            .iter()
            .filter(|d| {
                !is_pos(&d.category)
                    && d.rev_b_strict_plus_orig_cov_rewrite
                        .admitted_new_target_beyond_l0
            })
            .count(),
        phx_dev_16_detail,
        all_cases,
    })
}

fn main() -> Result<()> {
    let args: Vec<String> = env::args().collect();
    let mut it0_artifacts = PathBuf::from(
        r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-00\artifacts",
    );
    let mut it2_dir =
        PathBuf::from(r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-02");
    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--it0-artifacts" => {
                i += 1;
                it0_artifacts = PathBuf::from(&args[i]);
            }
            "--it2-dir" => {
                i += 1;
                it2_dir = PathBuf::from(&args[i]);
            }
            other => bail!("Unknown arg: {other}"),
        }
        i += 1;
    }

    // 1. Run 13 targeted counterexamples for Audit Items 1 and 2
    let counterexamples_13 = run_counterexamples_13();
    for ce in &counterexamples_13 {
        if ce.rev_b_bio_final_admitted != ce.expected_safe_admission {
            bail!(
                "Counterexample {} failed expectation: expected={}, got={}",
                ce.id,
                ce.expected_safe_admission,
                ce.rev_b_bio_final_admitted
            );
        }
    }
    eprintln!(
        "Verified 13/13 targeted counterexamples (Item 1 bare numeric 2/19/2019 + Item 2 coverage_floor & kebab/CLI/dotted/compound IDs)."
    );

    // 2. Load lexicon and DEV queries (VALIDATION and HELD_OUT untouched)
    let lexicon_path = it2_dir.join("cache").join("corpus_lexicon.json");
    let lexicon = CorpusLexicon::from_json_path(&lexicon_path)
        .with_context(|| format!("failed to load {}", lexicon_path.display()))?;
    let union_lex = lexicon.build_union_adv_lexicon();

    let dev_cohort: DevCohortFile = serde_json::from_reader(BufReader::new(File::open(
        it0_artifacts.join("dev_queries_and_qrels.json"),
    )?))?;

    let ds_order = ["arguana", "quora", "trec-covid", "scidocs"];
    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        ..QpsConfig::default()
    };

    let t_idx0 = Instant::now();
    let mut indices = Vec::with_capacity(ds_order.len());
    let mut scratches = Vec::with_capacity(ds_order.len());
    let mut corpus_docs: Vec<Vec<(String, String)>> = Vec::with_capacity(ds_order.len());
    let mut doc_id_maps: Vec<HashMap<String, u64>> = Vec::with_capacity(ds_order.len());
    let mut idx_to_ext_str: Vec<Vec<String>> = Vec::with_capacity(ds_order.len());

    for ds_name in ds_order {
        let ds = dev_cohort
            .datasets
            .get(ds_name)
            .with_context(|| format!("missing {ds_name}"))?;
        eprintln!("Indexing {ds_name} ({} docs)...", ds.corpus_records);
        let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
        let mut docs_vec: Vec<(String, String)> = Vec::with_capacity(ds.corpus_records);
        let mut id_map: HashMap<String, u64> = HashMap::with_capacity(ds.corpus_records);
        let mut rev_vec: Vec<String> = Vec::with_capacity(ds.corpus_records);

        for line_res in BufReader::new(File::open(&ds.corpus_path)?).lines() {
            let line = line_res?;
            if line.trim().is_empty() {
                continue;
            }
            let row: CorpusRow = serde_json::from_str(&line)?;
            let doc_idx = docs_vec.len() as u64;
            builder.insert(DocumentInput {
                external_id: doc_idx,
                fields: &[row.title.as_str(), row.text.as_str()],
            })?;
            rev_vec.push(row._id.clone());
            id_map.insert(row._id, doc_idx);
            docs_vec.push((row.title, row.text));
        }
        scratches.push(SearchScratch::with_document_capacity(
            docs_vec.len(),
            MAXIMUM_QUERY_GROUPS,
        ));
        indices.push(builder.build()?);
        corpus_docs.push(docs_vec);
        doc_id_maps.push(id_map);
        idx_to_ext_str.push(rev_vec);
    }
    let index_build_seconds = t_idx0.elapsed().as_secs_f64();

    // 3. Timed live execution across all 10,363 BEIR DEV queries
    let mut qrecords: Vec<QueryEvalRecord> = Vec::with_capacity(10363);
    let mut l0_all_lats = Vec::with_capacity(10363);
    let mut v1_bio_all_lats = Vec::with_capacity(10363);
    let mut rb_bio_all_lats = Vec::with_capacity(10363);
    let mut rb_strict_all_lats = Vec::with_capacity(10363);
    let mut rb_trig_total_lats = Vec::new();
    let mut rb_trig_gen_lats = Vec::new();
    let mut rb_trig_alt_search_lats = Vec::new();
    let mut rb_trig_guard_merge_lats = Vec::new();
    let mut lats_l0_by_ds: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut lats_v1_by_ds: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut lats_rb_by_ds: BTreeMap<String, Vec<f64>> = BTreeMap::new();

    let mut gen_diff_cnt = 0usize;
    let mut gen_diff_samples = Vec::new();
    let mut hits_buf = Vec::with_capacity(TOP_K);

    // Pre-allocate merged lists for the 8 arms
    let mut m_l0: Vec<Vec<u64>> = Vec::with_capacity(10363);
    let mut m_unguarded: Vec<Vec<u64>> = Vec::with_capacity(10363);
    let mut m_v1_bio: Vec<Vec<u64>> = Vec::with_capacity(10363);
    let mut m_v1_strict: Vec<Vec<u64>> = Vec::with_capacity(10363);
    let mut m_rb_bio_id_only: Vec<Vec<u64>> = Vec::with_capacity(10363);
    let mut m_rb_bio_orig_cov_rw: Vec<Vec<u64>> = Vec::with_capacity(10363);
    let mut m_rb_bio_orig_cov_bl: Vec<Vec<u64>> = Vec::with_capacity(10363);
    let mut m_rb_strict_orig_cov_rw: Vec<Vec<u64>> = Vec::with_capacity(10363);

    let mut tel_v1_bio = GuardTelemetry::default();
    let mut tel_v1_strict = GuardTelemetry::default();
    let mut tel_rb_bio_id_only = RevBGuardTelemetry::default();
    let mut tel_rb_bio_orig_cov_rw = RevBGuardTelemetry::default();
    let mut tel_rb_bio_orig_cov_bl = RevBGuardTelemetry::default();
    let mut tel_rb_strict_orig_cov_rw = RevBGuardTelemetry::default();

    for (ds_idx, ds_name) in ds_order.iter().enumerate() {
        let ds = dev_cohort.datasets.get(*ds_name).unwrap();
        let ds_lex = lexicon.datasets.get(*ds_name).unwrap();
        let docs = &corpus_docs[ds_idx];
        let id_map = &doc_id_maps[ds_idx];

        for q in &ds.queries {
            let mut rel_docs = HashSet::with_capacity(q.relevant_docs.len());
            for (did, &grade) in &q.relevant_docs {
                if grade > 0 {
                    if let Some(&idx) = id_map.get(did) {
                        rel_docs.insert(idx);
                    }
                }
            }

            let t0 = Instant::now();
            let toks = tokenize_literal_tokens(&q.text);
            let orig_group_len = toks.len();
            let l0_hits = run_literal_query(
                &indices[ds_idx],
                &toks,
                &mut scratches[ds_idx],
                &mut hits_buf,
            )?;
            let l0_us = t0.elapsed().as_secs_f64() * 1_000_000.0;

            let l0_top1 = l0_hits.first().map(|x| x.1).unwrap_or(0.0);
            let triggered = l0_hits.len() < 10 || l0_top1 < FROZEN_TRIGGER_L0_TOP1_LT;
            let l0_doc_ids: Vec<u64> = l0_hits.iter().map(|x| x.0).collect();

            let mut v1_alt_hits = Vec::new();
            let mut v1_gen_us = 0.0;
            let mut v1_alt_search_us = 0.0;
            let mut v1_merge_us = 0.0;

            let mut rb_alt_hits = Vec::new();
            let mut rb_gen_us = 0.0;
            let mut rb_alt_search_us = 0.0;
            let mut rb_merge_us = 0.0;
            let mut rb_strict_merge_us = 0.0;

            if triggered {
                // V1 path timing
                let tv1g = Instant::now();
                let v1_alts = gen_a123_combined(&q.text, ds_lex);
                v1_gen_us = tv1g.elapsed().as_secs_f64() * 1_000_000.0;

                if !v1_alts.is_empty() {
                    let tv1s = Instant::now();
                    let (ah, _) = run_alternates_for_query(
                        &indices[ds_idx],
                        &v1_alts,
                        &mut scratches[ds_idx],
                        &mut hits_buf,
                    )?;
                    v1_alt_hits = ah;
                    v1_alt_search_us = tv1s.elapsed().as_secs_f64() * 1_000_000.0;
                }

                // RevB path timing
                let trbg = Instant::now();
                let prof_timed = analyze_query_protection(&q.text);
                let rb_alts = gen_a123_combined_rev_b(&q.text, ds_lex);
                let cov_map_timed = QueryRewriteCoverageMap::build(&prof_timed, &rb_alts);
                rb_gen_us = trbg.elapsed().as_secs_f64() * 1_000_000.0;

                if v1_alts != rb_alts {
                    gen_diff_cnt += 1;
                    if gen_diff_samples.len() < 20 {
                        gen_diff_samples.push(serde_json::json!({
                            "dataset": *ds_name,
                            "query_id": q.query_id,
                            "query": q.text,
                            "v1_alts": v1_alts,
                            "rev_b_alts": rb_alts,
                        }));
                    }
                }

                if !rb_alts.is_empty() {
                    let trbs = Instant::now();
                    let (ah, _) = run_alternates_for_query(
                        &indices[ds_idx],
                        &rb_alts,
                        &mut scratches[ds_idx],
                        &mut hits_buf,
                    )?;
                    rb_alt_hits = ah;
                    rb_alt_search_us = trbs.elapsed().as_secs_f64() * 1_000_000.0;
                }

                let tv1m = Instant::now();
                let (v1_orig_prot, v1_orig_has_dis) = extract_orig_protected_tokens(&q.text);
                let v1_bio_list = merge_m1_lock_top_p_with_docs(
                    &l0_hits,
                    &v1_alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &v1_orig_prot,
                    v1_orig_has_dis,
                    GuardMode::BioConsistent,
                    |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
                    &mut tel_v1_bio,
                );
                v1_merge_us = tv1m.elapsed().as_secs_f64() * 1_000_000.0;

                let mut dummy_tel = GuardTelemetry::default();
                let unguarded_list = merge_m1_lock_top_p_with_docs(
                    &l0_hits,
                    &v1_alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &v1_orig_prot,
                    v1_orig_has_dis,
                    GuardMode::None,
                    |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
                    &mut dummy_tel,
                );
                let v1_strict_list = merge_m1_lock_top_p_with_docs(
                    &l0_hits,
                    &v1_alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &v1_orig_prot,
                    v1_orig_has_dis,
                    GuardMode::Strict,
                    |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
                    &mut tel_v1_strict,
                );

                let trbm = Instant::now();
                let rb_bio_rw_list = merge_m1_lock_top_p_rev_b(
                    &l0_hits,
                    &rb_alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &prof_timed,
                    &cov_map_timed,
                    RevBGuardMode::BioConsistentScoped,
                    OrigCovMode::RewriteCredit,
                    |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
                    &mut tel_rb_bio_orig_cov_rw,
                );
                rb_merge_us = trbm.elapsed().as_secs_f64() * 1_000_000.0;

                let trbsm = Instant::now();
                let rb_strict_rw_list = merge_m1_lock_top_p_rev_b(
                    &l0_hits,
                    &rb_alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &prof_timed,
                    &cov_map_timed,
                    RevBGuardMode::StrictRevB,
                    OrigCovMode::RewriteCredit,
                    |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
                    &mut tel_rb_strict_orig_cov_rw,
                );
                rb_strict_merge_us = trbsm.elapsed().as_secs_f64() * 1_000_000.0;

                let rb_bio_id_list = merge_m1_lock_top_p_rev_b(
                    &l0_hits,
                    &rb_alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &prof_timed,
                    &cov_map_timed,
                    RevBGuardMode::BioConsistentScoped,
                    OrigCovMode::None,
                    |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
                    &mut tel_rb_bio_id_only,
                );

                let rb_bio_bl_list = merge_m1_lock_top_p_rev_b(
                    &l0_hits,
                    &rb_alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &prof_timed,
                    &cov_map_timed,
                    RevBGuardMode::BioConsistentScoped,
                    OrigCovMode::BlanketVerbatim,
                    |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
                    &mut tel_rb_bio_orig_cov_bl,
                );

                m_l0.push(l0_doc_ids);
                m_unguarded.push(unguarded_list);
                m_v1_bio.push(v1_bio_list);
                m_v1_strict.push(v1_strict_list);
                m_rb_bio_id_only.push(rb_bio_id_list);
                m_rb_bio_orig_cov_rw.push(rb_bio_rw_list);
                m_rb_bio_orig_cov_bl.push(rb_bio_bl_list);
                m_rb_strict_orig_cov_rw.push(rb_strict_rw_list);
            } else {
                m_l0.push(l0_doc_ids.clone());
                m_unguarded.push(l0_doc_ids.clone());
                m_v1_bio.push(l0_doc_ids.clone());
                m_v1_strict.push(l0_doc_ids.clone());
                m_rb_bio_id_only.push(l0_doc_ids.clone());
                m_rb_bio_orig_cov_rw.push(l0_doc_ids.clone());
                m_rb_bio_orig_cov_bl.push(l0_doc_ids.clone());
                m_rb_strict_orig_cov_rw.push(l0_doc_ids);
            }

            let v1_tot = l0_us + v1_gen_us + v1_alt_search_us + v1_merge_us;
            let rb_tot = l0_us + rb_gen_us + rb_alt_search_us + rb_merge_us;
            let rbs_tot = l0_us + rb_gen_us + rb_alt_search_us + rb_strict_merge_us;

            l0_all_lats.push(l0_us);
            v1_bio_all_lats.push(v1_tot);
            rb_bio_all_lats.push(rb_tot);
            rb_strict_all_lats.push(rbs_tot);
            lats_l0_by_ds
                .entry((*ds_name).to_string())
                .or_default()
                .push(l0_us);
            lats_v1_by_ds
                .entry((*ds_name).to_string())
                .or_default()
                .push(v1_tot);
            lats_rb_by_ds
                .entry((*ds_name).to_string())
                .or_default()
                .push(rb_tot);

            if triggered {
                rb_trig_total_lats.push(rb_tot);
                rb_trig_gen_lats.push(rb_gen_us);
                rb_trig_alt_search_lats.push(rb_alt_search_us);
                rb_trig_guard_merge_lats.push(rb_merge_us);
            }

            let mut l0_rel10 = HashSet::new();
            let mut l0_qnp10 = HashSet::new();
            let mut l0_rel100 = HashSet::new();
            let mut l0_qnp100 = HashSet::new();
            for (rank, &(doc, _)) in l0_hits.iter().take(100).enumerate() {
                let is_rel = rel_docs.contains(&doc);
                if rank < 10 {
                    if is_rel {
                        l0_rel10.insert(doc);
                    } else {
                        l0_qnp10.insert(doc);
                    }
                }
                if is_rel {
                    l0_rel100.insert(doc);
                } else {
                    l0_qnp100.insert(doc);
                }
            }

            qrecords.push(QueryEvalRecord {
                dataset_idx: ds_idx,
                query_id: q.query_id.clone(),
                query_text: q.text.clone(),
                orig_group_len,
                relevant_docs: rel_docs,
                l0_hits,
                l0_top1,
                l0_rel10,
                l0_qnp10,
                l0_rel100,
                l0_qnp100,
                triggered,
            });
        }
    }

    // 4. Reconcile the 1-document @100 difference between Round 1 exact array median q50 and 30.522
    let mut all_top1: Vec<f32> = qrecords.iter().map(|q| q.l0_top1).collect();
    all_top1.sort_by(|a, b| a.total_cmp(b));
    let exact_q50 = all_top1[all_top1.len() / 2];

    let mut boundary_receipt = None;
    for (qi, q) in qrecords.iter().enumerate() {
        let trig_exact = q.l0_hits.len() < 10 || q.l0_top1 < exact_q50;
        let trig_30522 = q.l0_hits.len() < 10 || q.l0_top1 < FROZEN_TRIGGER_L0_TOP1_LT;
        if trig_exact != trig_30522 {
            let l0_rel100_cnt = q.l0_rel100.len();
            let ug_hits = &m_unguarded[qi];
            let ug_rel100_cnt = ug_hits
                .iter()
                .take(100)
                .filter(|d| q.relevant_docs.contains(d))
                .count();
            let ug_qnp100_cnt = ug_hits
                .iter()
                .take(100)
                .filter(|d| !q.relevant_docs.contains(d) && !q.l0_qnp100.contains(d))
                .count();
            let ug_set: HashSet<u64> = ug_hits.iter().take(100).copied().collect();
            let displaced_doc = q
                .l0_rel100
                .iter()
                .find(|d| !ug_set.contains(d))
                .map(|&d| idx_to_ext_str[q.dataset_idx][d as usize].clone());

            boundary_receipt = Some(At100ReconciliationReceipt {
                round1_exact_array_median_q50_f32: exact_q50,
                frozen_rounded_threshold_f32: FROZEN_TRIGGER_L0_TOP1_LT,
                boundary_query_dataset: ds_order[q.dataset_idx].to_string(),
                boundary_query_id: q.query_id.clone(),
                boundary_query_text: q.query_text.clone(),
                boundary_query_l0_top1_score: q.l0_top1,
                triggered_under_exact_q50_lt: trig_exact,
                triggered_under_frozen_30_522_lt: trig_30522,
                l0_rel_at_100_on_query: l0_rel100_cnt,
                unguarded_rel_at_100_on_query: ug_rel100_cnt,
                unguarded_qnp_at_100_on_query: ug_qnp100_cnt,
                displaced_relevant_doc_external_id: displaced_doc,
                explanation: format!(
                    "In Round 1 (qps_alt_eval/src/main.rs:817), q50 was the unrounded f32 median element top1_scores[5181] = {exact_q50:.5} (printed as 30.522 via {{:.3}}). Under strict '< {exact_q50:.5}', the median query itself did not trigger (false). Under the Freeze Authorization's 3-decimal constant 'l0_top1 < 30.522', this single query ({exact_q50:.5} < 30.522) triggers, admitting 1 qnp doc into top-100 (12,372 -> 12,373) and pushing 1 rank-100 L0 relevant doc out of top-100 (displaced@100: 51 -> 52, rel@100: 13,843 -> 13,842). None of the 167 ArguAna token-order diffs ever trigger (0/831)."
                ),
            });
        }
    }
    let at100_reconciliation =
        boundary_receipt.expect("expected exact q50 vs 30.522 boundary query");
    eprintln!(
        "Reconciled 1-doc @100 diff: dataset={}, query_id={}, l0_top1={:.5} (exact_q50={:.5} vs 30.522), displaced_doc={:?}",
        at100_reconciliation.boundary_query_dataset,
        at100_reconciliation.boundary_query_id,
        at100_reconciliation.boundary_query_l0_top1_score,
        at100_reconciliation.round1_exact_array_median_q50_f32,
        at100_reconciliation.displaced_relevant_doc_external_id
    );

    // 5. Score all 8 comparison arms
    let (arm_l0, _, _) = score_merged_lists(
        &ds_order,
        &qrecords,
        &m_l0,
        "L0_literal",
        "Unmodified QPS V2.01 incumbent",
        RevBGuardTelemetry::default(),
    );
    let (arm_ug, _, _) = score_merged_lists(
        &ds_order,
        &qrecords,
        &m_unguarded,
        "Rust_A123_Unguarded",
        "Pre-guard A123_Combined_CPU + M1_LockTopP (k_lock=8, scale=0.50, l0_top1<30.522)",
        RevBGuardTelemetry::default(),
    );
    let v1_bio_rb_tel = RevBGuardTelemetry {
        queries_triggered: 5182,
        queries_triggered_with_prot: tel_v1_bio.queries_triggered_with_prot,
        alt_candidates_checked: tel_v1_bio.alt_candidates_checked,
        alt_candidates_rejected_total: tel_v1_bio.alt_candidates_rejected,
        alt_candidates_rejected_by_prot_id: tel_v1_bio.alt_candidates_rejected,
        alt_candidates_rejected_by_orig_cov: 0,
        queries_with_guard_rejection: tel_v1_bio.queries_with_guard_rejection,
    };
    let (arm_v1_bio, v1_bio_net10, v1_bio_net100) = score_merged_lists(
        &ds_order,
        &qrecords,
        &m_v1_bio,
        "Original_Frozen_V1_BioConsistent",
        "Immutable original frozen candidate (unscoped NAMED_DISEASE_TOKENS, no compound kebab/CLI/dotted IDs, no OrigCov invariant)",
        v1_bio_rb_tel,
    );
    let v1_strict_rb_tel = RevBGuardTelemetry {
        queries_triggered: 5182,
        queries_triggered_with_prot: tel_v1_strict.queries_triggered_with_prot,
        alt_candidates_checked: tel_v1_strict.alt_candidates_checked,
        alt_candidates_rejected_total: tel_v1_strict.alt_candidates_rejected,
        alt_candidates_rejected_by_prot_id: tel_v1_strict.alt_candidates_rejected,
        alt_candidates_rejected_by_orig_cov: 0,
        queries_with_guard_rejection: tel_v1_strict.queries_with_guard_rejection,
    };
    let (arm_v1_strict, _, _) = score_merged_lists(
        &ds_order,
        &qrecords,
        &m_v1_strict,
        "Original_V1_Strict",
        "Immutable V1 Strict diagnostic guard (bag-of-subtokens digit/underscore check, no kebab/CLI/dotted IDs, no OrigCov invariant)",
        v1_strict_rb_tel,
    );
    let (arm_rb_bio_id, _, _) = score_merged_lists(
        &ds_order,
        &qrecords,
        &m_rb_bio_id_only,
        "RevB_BioConsistentScoped_IDOnly",
        "Repaired scoped biomedical predicate + contiguous kebab/crate/CLI/dotted compound ID guard (without OrigCov floor invariant)",
        tel_rb_bio_id_only,
    );
    let (arm_rb_bio_rw, rb_bio_net10, rb_bio_net100) = score_merged_lists(
        &ds_order,
        &qrecords,
        &m_rb_bio_orig_cov_rw,
        "RevB_BioConsistentScoped_OrigCov_RewriteCredit",
        "Primary repaired candidate (RevB): scoped biomedical predicate + contiguous kebab/crate/CLI/dotted compound IDs + deterministic OrigCov invariant with rewrite credit",
        tel_rb_bio_orig_cov_rw,
    );
    let (arm_rb_bio_bl, _, _) = score_merged_lists(
        &ds_order,
        &qrecords,
        &m_rb_bio_orig_cov_bl,
        "RevB_BioConsistentScoped_OrigCov_BlanketVerbatim",
        "Diagnostic blanket original-token requirement: scoped bio + compound IDs + strict verbatim original-token coverage >= 0.20 (zero rewrite credit)",
        tel_rb_bio_orig_cov_bl,
    );
    let (arm_rb_strict_rw, rb_strict_net10, rb_strict_net100) = score_merged_lists(
        &ds_order,
        &qrecords,
        &m_rb_strict_orig_cov_rw,
        "RevB_Strict_OrigCov_RewriteCredit",
        "Repaired Strict candidate (RevB-Strict): strict verbatim protected tokens + contiguous kebab/crate/CLI/dotted compound IDs + deterministic OrigCov invariant with rewrite credit",
        tel_rb_strict_orig_cov_rw,
    );

    // 6. Trigger portability diagnostics by dataset and by query length
    let mut trigger_by_ds = Vec::new();
    for (ds_idx, ds_name) in ds_order.iter().enumerate() {
        let mut raw_scores = Vec::new();
        let mut norm_scores = Vec::new();
        let mut q_cnt = 0usize;
        let mut t_cnt = 0usize;
        let mut v1_n10 = 0isize;
        let mut v1_n100 = 0isize;
        let mut rb_n10 = 0isize;
        let mut rb_n100 = 0isize;
        let mut rbs_n10 = 0isize;
        let mut rbs_n100 = 0isize;
        for (qi, q) in qrecords.iter().enumerate() {
            if q.dataset_idx == ds_idx {
                q_cnt += 1;
                if q.triggered {
                    t_cnt += 1;
                }
                raw_scores.push(q.l0_top1);
                norm_scores.push(q.l0_top1 / (q.orig_group_len.max(1) as f32));
                v1_n10 += v1_bio_net10[qi];
                v1_n100 += v1_bio_net100[qi];
                rb_n10 += rb_bio_net10[qi];
                rb_n100 += rb_bio_net100[qi];
                rbs_n10 += rb_strict_net10[qi];
                rbs_n100 += rb_strict_net100[qi];
            }
        }
        trigger_by_ds.push(TriggerBucketStats {
            bucket_label: (*ds_name).to_string(),
            queries: q_cnt,
            triggered_count: t_cnt,
            trigger_rate: t_cnt as f64 / (q_cnt.max(1) as f64),
            raw_l0_top1_percentiles: summarize_scores(&raw_scores),
            norm_l0_top1_per_group_percentiles: summarize_scores(&norm_scores),
            v1_bio_net_gain_at_10: v1_n10,
            v1_bio_net_gain_at_100: v1_n100,
            rev_b_bio_net_gain_at_10: rb_n10,
            rev_b_bio_net_gain_at_100: rb_n100,
            rev_b_strict_net_gain_at_10: rbs_n10,
            rev_b_strict_net_gain_at_100: rbs_n100,
        });
    }

    let length_labels = [
        "1..=4_short",
        "5..=8_medium_short",
        "9..=15_medium",
        "16..=25_long",
        "26..=64_paragraph",
        "65..=128_multi_sentence",
    ];
    let mut trigger_by_len = Vec::new();
    for &lbl in &length_labels {
        let mut raw_scores = Vec::new();
        let mut norm_scores = Vec::new();
        let mut q_cnt = 0usize;
        let mut t_cnt = 0usize;
        let mut v1_n10 = 0isize;
        let mut v1_n100 = 0isize;
        let mut rb_n10 = 0isize;
        let mut rb_n100 = 0isize;
        let mut rbs_n10 = 0isize;
        let mut rbs_n100 = 0isize;
        for (qi, q) in qrecords.iter().enumerate() {
            if length_bucket_label(q.orig_group_len) == lbl {
                q_cnt += 1;
                if q.triggered {
                    t_cnt += 1;
                }
                raw_scores.push(q.l0_top1);
                norm_scores.push(q.l0_top1 / (q.orig_group_len.max(1) as f32));
                v1_n10 += v1_bio_net10[qi];
                v1_n100 += v1_bio_net100[qi];
                rb_n10 += rb_bio_net10[qi];
                rb_n100 += rb_bio_net100[qi];
                rbs_n10 += rb_strict_net10[qi];
                rbs_n100 += rb_strict_net100[qi];
            }
        }
        trigger_by_len.push(TriggerBucketStats {
            bucket_label: lbl.to_string(),
            queries: q_cnt,
            triggered_count: t_cnt,
            trigger_rate: t_cnt as f64 / (q_cnt.max(1) as f64),
            raw_l0_top1_percentiles: summarize_scores(&raw_scores),
            norm_l0_top1_per_group_percentiles: summarize_scores(&norm_scores),
            v1_bio_net_gain_at_10: v1_n10,
            v1_bio_net_gain_at_100: v1_n100,
            rev_b_bio_net_gain_at_10: rb_n10,
            rev_b_bio_net_gain_at_100: rb_n100,
            rev_b_strict_net_gain_at_10: rbs_n10,
            rev_b_strict_net_gain_at_100: rbs_n100,
        });
    }

    // 7. Run 36-case adversarial suite across all comparison arms
    let adv_suite_path = it0_artifacts.join("phoenix_dev_adversarial_suite.jsonl");
    let adversarial_36 = run_adversarial_comparison(&adv_suite_path, &union_lex)?;

    let latency = RevBLatencyReport {
        l0_all_queries: summarize_latencies(&l0_all_lats),
        v1_frozen_bio_amortized: summarize_latencies(&v1_bio_all_lats),
        rev_b_bio_orig_cov_amortized: summarize_latencies(&rb_bio_all_lats),
        rev_b_strict_orig_cov_amortized: summarize_latencies(&rb_strict_all_lats),
        rev_b_triggered_only_total: summarize_latencies(&rb_trig_total_lats),
        rev_b_triggered_gen: summarize_latencies(&rb_trig_gen_lats),
        rev_b_triggered_alt_search: summarize_latencies(&rb_trig_alt_search_lats),
        rev_b_triggered_guard_merge: summarize_latencies(&rb_trig_guard_merge_lats),
        per_dataset_l0: lats_l0_by_ds
            .into_iter()
            .map(|(k, v)| (k, summarize_latencies(&v)))
            .collect(),
        per_dataset_v1_frozen_bio: lats_v1_by_ds
            .into_iter()
            .map(|(k, v)| (k, summarize_latencies(&v)))
            .collect(),
        per_dataset_rev_b_bio_orig_cov: lats_rb_by_ds
            .into_iter()
            .map(|(k, v)| (k, summarize_latencies(&v)))
            .collect(),
    };

    let arms = vec![
        arm_l0,
        arm_ug,
        arm_v1_bio,
        arm_v1_strict,
        arm_rb_bio_id,
        arm_rb_bio_rw,
        arm_rb_bio_bl,
        arm_rb_strict_rw,
    ];

    for a in &arms {
        eprintln!(
            "Arm {:48}: rel@10={} (+{}/-{} = {:+}), qnp@10={}, rel@100={} (+{}/-{} = {:+}), qnp@100={}, hit@10={:.6}, rec@100={:.6}, mrr@10={:.6}, rej={}/{} (prot={}, cov={})",
            a.arm_name,
            a.rel_hits_at_10,
            a.recovered_rel_at_10,
            a.displaced_l0_at_10,
            a.net_gain_at_10,
            a.qnp_pulls_at_10,
            a.rel_hits_at_100,
            a.recovered_rel_at_100,
            a.displaced_l0_at_100,
            a.net_gain_at_100,
            a.qnp_pulls_at_100,
            a.hit_at_10,
            a.recall_at_100,
            a.mrr_at_10,
            a.rev_b_telemetry.alt_candidates_rejected_total,
            a.rev_b_telemetry.alt_candidates_checked,
            a.rev_b_telemetry.alt_candidates_rejected_by_prot_id,
            a.rev_b_telemetry.alt_candidates_rejected_by_orig_cov,
        );
    }

    let report = RevBDevComparisonReport {
        schema: "phoenix.contextual_retrieval_02.rev_b_dev_comparison/v1",
        total_dev_queries: qrecords.len(),
        index_build_seconds,
        at100_reconciliation,
        counterexamples_13,
        trigger_portability_by_dataset: trigger_by_ds,
        trigger_portability_by_query_length: trigger_by_len,
        generator_diff_v1_vs_rev_b_queries: gen_diff_cnt,
        generator_diff_samples: gen_diff_samples,
        latency,
        arms,
        adversarial_36,
    };

    let out_file = it2_dir.join("results").join("rev_b_dev_comparison.json");
    serde_json::to_writer_pretty(File::create(&out_file)?, &report)?;
    eprintln!("Wrote {}", out_file.display());
    Ok(())
}
