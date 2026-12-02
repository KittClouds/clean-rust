//! Single-Shot Pre-Registered VALIDATION Evaluation of Frozen `RevB`:
//! - Incumbent: Unchanged QPS V2.01 (`L0_literal`)
//! - Primary: `RevB_Strict_OrigCov_RewriteCredit`
//! - Diagnostic Companion: `RevB_BioConsistentScoped_OrigCov_RewriteCredit`
//! - Generator: Frozen Rust `A123_Combined_CPU` (`gen_a123_combined_rev_b`)
//! - Merge: Frozen `M1_LockTopP` (`k_lock=8`, `scale=0.50`)
//! - Trigger: Frozen DEV constant `l0_hits.len() < 10 || l0_top1_score < 30.522`
//!
//! Preserves all V1 and RevB frozen files unchanged. Never opens HELD_OUT.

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
    run_alternates_for_query, run_literal_query, tokenize_literal_tokens, CorpusLexicon,
    FROZEN_K_LOCK, FROZEN_SCALE, FROZEN_TRIGGER_L0_TOP1_LT, TOP_K,
};
use rev_b_safety::{
    analyze_query_protection, doc_covers_protected_rev_b, doc_meets_orig_coverage_floor,
    gen_a123_combined_rev_b, merge_m1_lock_top_p_rev_b, tokenize_doc_fields, OrigCovMode,
    QueryRewriteCoverageMap, RevBGuardMode, RevBGuardTelemetry,
};
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
struct ValidationCohortFile {
    preregistration_sha256: String,
    held_out_opened: bool,
    datasets: HashMap<String, ValidationDataset>,
}

#[derive(Debug, Deserialize)]
struct ValidationDataset {
    corpus_path: String,
    corpus_records: usize,
    validation_total_queries_in_partition: usize,
    validation_judged_positive_queries: usize,
    validation_positive_qrel_pairs: usize,
    queries: Vec<ValidationQueryInput>,
}

#[derive(Debug, Deserialize)]
struct ValidationQueryInput {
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
struct SliceEvalStats {
    slice_name: String,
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
    qnp_at_10_per_query: f64,
    qnp_at_100_per_query: f64,
    qnp_at_10_per_recovered_rel: Option<f64>,
    qnp_at_100_per_recovered_rel: Option<f64>,
    guard_telemetry: RevBGuardTelemetry,
}

#[derive(Clone, Debug, Default, Serialize)]
struct MacroAverageStats {
    corpora_count: usize,
    mean_trigger_rate: f64,
    macro_hit_at_10: f64,
    macro_recall_at_10: f64,
    macro_recall_at_32: f64,
    macro_recall_at_100: f64,
    macro_mrr_at_10: f64,
    macro_net_gain_at_10_per_corpus: f64,
    macro_net_gain_at_100_per_corpus: f64,
    macro_qnp_at_10_per_query: f64,
    macro_qnp_at_100_per_query: f64,
}

#[derive(Debug, Serialize)]
struct ValidationArmReport {
    arm_name: String,
    role: &'static str,
    pooled_micro: SliceEvalStats,
    non_quora_combined: SliceEvalStats,
    macro_across_4_corpora: MacroAverageStats,
    per_corpus: Vec<SliceEvalStats>,
}

#[derive(Debug, Serialize)]
struct ValidationLatencyReport {
    pooled_amortized_l0: LatencySummary,
    pooled_amortized_rev_b_strict: LatencySummary,
    pooled_amortized_rev_b_bio: LatencySummary,
    pooled_triggered_total_rev_b_strict: LatencySummary,
    pooled_triggered_total_rev_b_bio: LatencySummary,
    pooled_triggered_stage1_gen: LatencySummary,
    pooled_triggered_stage2_alt_search: LatencySummary,
    pooled_triggered_stage3_rev_b_strict: LatencySummary,
    pooled_triggered_stage3_rev_b_bio: LatencySummary,
    per_corpus_amortized_l0: BTreeMap<String, LatencySummary>,
    per_corpus_amortized_rev_b_strict: BTreeMap<String, LatencySummary>,
    per_corpus_amortized_rev_b_bio: BTreeMap<String, LatencySummary>,
    per_corpus_triggered_stage3_rev_b_strict: BTreeMap<String, LatencySummary>,
    per_corpus_triggered_stage3_rev_b_bio: BTreeMap<String, LatencySummary>,
    per_corpus_amortized_stage3_rev_b_strict: BTreeMap<String, LatencySummary>,
    per_corpus_amortized_stage3_rev_b_bio: BTreeMap<String, LatencySummary>,
}

#[derive(Debug, Serialize)]
struct SafetySuiteReceipt {
    adv_36_pos_8_l0: usize,
    adv_36_pos_8_rev_b_strict: usize,
    adv_36_pos_8_rev_b_bio: usize,
    adv_36_exact_id_7_new_pulls_rev_b_strict: usize,
    adv_36_exact_id_7_new_pulls_rev_b_bio: usize,
    adv_36_reversed_roles_4_new_pulls_rev_b_strict: usize,
    adv_36_reversed_roles_4_new_pulls_rev_b_bio: usize,
    adv_36_neg_28_total_new_pulls_rev_b_strict: usize,
    adv_36_neg_28_total_new_pulls_rev_b_bio: usize,
    counterexamples_12_neg_admissions_rev_b_strict: usize,
    counterexamples_12_neg_admissions_rev_b_bio: usize,
    counterexamples_1_pos_bio_control_rev_b_bio: bool,
    c5_passed: bool,
}

#[derive(Debug, Serialize)]
struct PreRegisteredCriteriaVerdict {
    primary_arm: &'static str,
    c1_positive_aggregate_net_at_10: bool,
    c1_observed_net_gain_at_10: isize,
    c2_positive_aggregate_net_at_100: bool,
    c2_observed_net_gain_at_100: isize,
    c3_positive_aggregate_hit_at_10: bool,
    c3_observed_delta_hit_at_10: f64,
    c4_non_quora_combined_non_negative: bool,
    c4_observed_non_quora_net_at_10: isize,
    c4_observed_non_quora_net_at_100: isize,
    c5_zero_safety_suite_regressions: bool,
    all_five_primary_criteria_passed: bool,
    quora_share_of_aggregate_net_at_10: Option<f64>,
    quora_share_of_aggregate_net_at_100: Option<f64>,
}

#[derive(Debug, Serialize)]
struct CorpusCohortMetadata {
    dataset: String,
    corpus_records: usize,
    validation_total_queries_in_partition: usize,
    validation_judged_positive_queries: usize,
    validation_positive_qrel_pairs: usize,
}

#[derive(Debug, Serialize)]
struct ValidationEvalReport {
    schema: &'static str,
    preregistration_sha256: String,
    held_out_opened: bool,
    total_validation_queries_evaluated: usize,
    index_build_seconds: f64,
    cohort_metadata: Vec<CorpusCohortMetadata>,
    primary_qualification_verdict: PreRegisteredCriteriaVerdict,
    arms: Vec<ValidationArmReport>,
    latency: ValidationLatencyReport,
    safety_suite_receipt: SafetySuiteReceipt,
}

struct ValQueryRecord {
    dataset_idx: usize,
    relevant_docs: HashSet<u64>,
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

fn add_telemetry(dst: &mut RevBGuardTelemetry, src: &RevBGuardTelemetry) {
    dst.queries_triggered += src.queries_triggered;
    dst.queries_triggered_with_prot += src.queries_triggered_with_prot;
    dst.alt_candidates_checked += src.alt_candidates_checked;
    dst.alt_candidates_rejected_total += src.alt_candidates_rejected_total;
    dst.alt_candidates_rejected_by_prot_id += src.alt_candidates_rejected_by_prot_id;
    dst.alt_candidates_rejected_by_orig_cov += src.alt_candidates_rejected_by_orig_cov;
    dst.queries_with_guard_rejection += src.queries_with_guard_rejection;
}

fn finalize_slice(s: &mut SliceEvalStats) {
    let qn = s.queries.max(1) as f64;
    s.trigger_rate = s.queries_triggered as f64 / qn;
    s.hit_at_10 /= qn;
    s.recall_at_10 /= qn;
    s.recall_at_32 /= qn;
    s.recall_at_100 /= qn;
    s.mrr_at_10 /= qn;
    s.net_gain_at_10 = s.recovered_rel_at_10 as isize - s.displaced_l0_at_10 as isize;
    s.net_gain_at_100 = s.recovered_rel_at_100 as isize - s.displaced_l0_at_100 as isize;
    s.qnp_at_10_per_query = s.qnp_pulls_at_10 as f64 / qn;
    s.qnp_at_100_per_query = s.qnp_pulls_at_100 as f64 / qn;
    s.qnp_at_10_per_recovered_rel = if s.recovered_rel_at_10 > 0 {
        Some(s.qnp_pulls_at_10 as f64 / s.recovered_rel_at_10 as f64)
    } else {
        None
    };
    s.qnp_at_100_per_recovered_rel = if s.recovered_rel_at_100 > 0 {
        Some(s.qnp_pulls_at_100 as f64 / s.recovered_rel_at_100 as f64)
    } else {
        None
    };
}

fn score_arm_validation(
    ds_order: &[&str],
    qrecords: &[ValQueryRecord],
    merged_per_q: &[Vec<u64>],
    per_ds_tel: &[RevBGuardTelemetry],
    arm_name: &str,
    role: &'static str,
) -> ValidationArmReport {
    let mut per_corpus: Vec<SliceEvalStats> = ds_order
        .iter()
        .enumerate()
        .map(|(i, n)| SliceEvalStats {
            slice_name: (*n).to_string(),
            guard_telemetry: per_ds_tel[i].clone(),
            ..Default::default()
        })
        .collect();

    let mut pooled = SliceEvalStats {
        slice_name: "pooled_micro_all_4_corpora".to_string(),
        ..Default::default()
    };
    let mut non_quora = SliceEvalStats {
        slice_name: "non_quora_combined_arguana_treccovid_scidocs".to_string(),
        ..Default::default()
    };
    for (i, n) in ds_order.iter().enumerate() {
        add_telemetry(&mut pooled.guard_telemetry, &per_ds_tel[i]);
        if *n != "quora" {
            add_telemetry(&mut non_quora.guard_telemetry, &per_ds_tel[i]);
        }
    }

    for (q, hits) in qrecords.iter().zip(merged_per_q.iter()) {
        let is_trig = q.triggered && arm_name != "L0_literal";
        let is_non_quora = ds_order[q.dataset_idx] != "quora";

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

        let accum = |s: &mut SliceEvalStats| {
            s.queries += 1;
            if is_trig {
                s.queries_triggered += 1;
            }
            s.hit_at_10 += h10_flag;
            s.recall_at_10 += h10_rel as f64 / denom;
            s.recall_at_32 += h32_rel as f64 / denom;
            s.recall_at_100 += h100_rel as f64 / denom;
            s.mrr_at_10 += mrr10;
            s.rel_hits_at_10 += h10_rel;
            s.rel_hits_at_100 += h100_rel;
            s.recovered_rel_at_10 += r_new10;
            s.displaced_l0_at_10 += d10;
            s.recovered_rel_at_100 += r_new100;
            s.displaced_l0_at_100 += d100;
            s.qnp_pulls_at_10 += qnp_new10;
            s.qnp_pulls_at_100 += qnp_new100;
        };

        accum(&mut per_corpus[q.dataset_idx]);
        accum(&mut pooled);
        if is_non_quora {
            accum(&mut non_quora);
        }
    }

    for s in &mut per_corpus {
        finalize_slice(s);
    }
    finalize_slice(&mut pooled);
    finalize_slice(&mut non_quora);

    let k = per_corpus.len() as f64;
    let macro_avg = MacroAverageStats {
        corpora_count: per_corpus.len(),
        mean_trigger_rate: per_corpus.iter().map(|s| s.trigger_rate).sum::<f64>() / k,
        macro_hit_at_10: per_corpus.iter().map(|s| s.hit_at_10).sum::<f64>() / k,
        macro_recall_at_10: per_corpus.iter().map(|s| s.recall_at_10).sum::<f64>() / k,
        macro_recall_at_32: per_corpus.iter().map(|s| s.recall_at_32).sum::<f64>() / k,
        macro_recall_at_100: per_corpus.iter().map(|s| s.recall_at_100).sum::<f64>() / k,
        macro_mrr_at_10: per_corpus.iter().map(|s| s.mrr_at_10).sum::<f64>() / k,
        macro_net_gain_at_10_per_corpus: per_corpus
            .iter()
            .map(|s| s.net_gain_at_10 as f64)
            .sum::<f64>()
            / k,
        macro_net_gain_at_100_per_corpus: per_corpus
            .iter()
            .map(|s| s.net_gain_at_100 as f64)
            .sum::<f64>()
            / k,
        macro_qnp_at_10_per_query: per_corpus
            .iter()
            .map(|s| s.qnp_at_10_per_query)
            .sum::<f64>()
            / k,
        macro_qnp_at_100_per_query: per_corpus
            .iter()
            .map(|s| s.qnp_at_100_per_query)
            .sum::<f64>()
            / k,
    };

    ValidationArmReport {
        arm_name: arm_name.to_string(),
        role,
        pooled_micro: pooled,
        non_quora_combined: non_quora,
        macro_across_4_corpora: macro_avg,
        per_corpus,
    }
}

fn verify_safety_suite(
    suite_path: &PathBuf,
    union_lex: &qps_alt_eval::DatasetLexicon,
) -> Result<SafetySuiteReceipt> {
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

    let is_pos = |cat: &str| {
        matches!(
            cat,
            "single_token_domain_equivalent" | "multiword_phrase_paraphrase"
        )
    };
    let is_prot_id = |c: &AdvSuiteCase| {
        c.category == "exact_identifier_protected"
            || (c.category == "legitimate_no_result" && c.expected_gate == "BYPASS_PROTECTED_ID")
    };

    let mut pos_l0 = 0usize;
    let mut pos_strict = 0usize;
    let mut pos_bio = 0usize;
    let mut eid_strict = 0usize;
    let mut eid_bio = 0usize;
    let mut rev_strict = 0usize;
    let mut rev_bio = 0usize;
    let mut neg_strict = 0usize;
    let mut neg_bio = 0usize;

    for (idx, c) in cases.iter().enumerate() {
        let l0_hits = run_literal_query(
            &index,
            &tokenize_literal_tokens(&c.query),
            &mut scratch,
            &mut hits_buf,
        )?;
        let l0_has = l0_hits.iter().take(10).any(|&(d, _)| d == idx as u64);
        let l0_top1 = l0_hits.first().map(|x| x.1).unwrap_or(0.0);
        let triggered = l0_hits.len() < 10 || l0_top1 < FROZEN_TRIGGER_L0_TOP1_LT;

        let prof = analyze_query_protection(&c.query);
        let alts = if triggered {
            gen_a123_combined_rev_b(&c.query, union_lex)
        } else {
            Vec::new()
        };
        let cmap = QueryRewriteCoverageMap::build(&prof, &alts);
        let (alt_hits, _) = if triggered && !alts.is_empty() {
            run_alternates_for_query(&index, &alts, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };

        let run_mode = |gmode: RevBGuardMode| -> bool {
            let mut tel = RevBGuardTelemetry::default();
            let merged = if triggered && !alt_hits.is_empty() {
                merge_m1_lock_top_p_rev_b(
                    &l0_hits,
                    &alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &prof,
                    &cmap,
                    gmode,
                    OrigCovMode::RewriteCredit,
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
            merged.iter().take(10).any(|&d| d == idx as u64)
        };

        let s_has = run_mode(RevBGuardMode::StrictRevB);
        let b_has = run_mode(RevBGuardMode::BioConsistentScoped);

        if is_pos(&c.category) {
            if l0_has {
                pos_l0 += 1;
            }
            if s_has {
                pos_strict += 1;
            }
            if b_has {
                pos_bio += 1;
            }
        } else {
            let s_new = !l0_has && s_has;
            let b_new = !l0_has && b_has;
            if s_new {
                neg_strict += 1;
            }
            if b_new {
                neg_bio += 1;
            }
            if is_prot_id(c) {
                if s_new {
                    eid_strict += 1;
                }
                if b_new {
                    eid_bio += 1;
                }
            }
            if c.category == "reversed_roles" {
                if s_new {
                    rev_strict += 1;
                }
                if b_new {
                    rev_bio += 1;
                }
            }
        }
    }

    // Re-verify the 13 targeted counterexamples (12 negative + 1 positive biomedical control)
    let ce_neg: Vec<(&str, &str, Vec<&str>)> = vec![
        (
            "Verify kernel ABI compatibility for release v1.2 in router",
            "Kernel ABI compatibility for release v1.4 in router updated in 2019.",
            vec!["kernel abi compatibility release v1 2 router"],
        ),
        (
            "Audit security incident logs from 2019 for authentication gateway",
            "Authentication gateway incident log: 2 failed login attempts in 2024.",
            vec!["audit security incident logs 2019 authentication gateway"],
        ),
        (
            "Verify head parameters for UB-19 in router",
            "UB-44 uses 2 head parameters in router.",
            vec!["verify head parameters ub 19 router"],
        ),
        (
            "what is the origin of COVID-19",
            "Chapter 2 describes the origin of distributed consensus protocols.",
            vec!["origin sars cov 2 coronavirus", "origin coronavirus"],
        ),
        (
            "COVID-19 vaccine efficacy in phase 2 trial",
            "SARS-CoV-2 vaccine efficacy in phase 3 clinical trial.",
            vec!["sars cov 2 coronavirus vaccine efficacy phase 2 trial"],
        ),
        (
            "Which module depends on phoenix-lexical-qps?",
            "phoenix-memory-coordinator supports UI rendering.",
            vec![
                "module depends phoenix lexical qps",
                "module depending phoenix lexical qps",
            ],
        ),
        (
            "Which service depends on memory allocation?",
            "Shared memory buffer pools improve rendering throughput.",
            vec!["service depends memory allocation"],
        ),
        (
            "What are the best ways to reduce tail latency in routers?",
            "Core routers drop packets when queue latency spikes.",
            vec!["reduce tail latency routers"],
        ),
        (
            "Where is serde-json configured in workspace?",
            "Workspace manifest configures serde-yaml and bincode serialization.",
            vec!["serde json configured workspace"],
        ),
        (
            "How does --coverage-floor affect candidate pruning?",
            "Candidate pruning uses --coverage-exponent above floor threshold.",
            vec!["coverage floor affect candidate pruning"],
        ),
        (
            "Where is score.rs invoked during positional reranking?",
            "Positional reranking benchmark script score.py plots rs latency.",
            vec!["score rs invoked during positional reranking"],
        ),
        (
            "Verify head parameters for UB-44 in router.",
            "Router table UB-12 was benchmarked across 44 worker threads.",
            vec!["verify head parameters ub 44 router"],
        ),
    ];

    let mut ce_neg_strict = 0usize;
    let mut ce_neg_bio = 0usize;
    for (q, doc, alts) in ce_neg {
        let prof = analyze_query_protection(q);
        let alt_s: Vec<String> = alts.into_iter().map(|s| s.to_string()).collect();
        let cmap = QueryRewriteCoverageMap::build(&prof, &alt_s);
        let dt = tokenize_doc_fields("", doc);
        let cov_ok = doc_meets_orig_coverage_floor(&dt, &cmap, OrigCovMode::RewriteCredit);
        let s_ok = doc_covers_protected_rev_b("", doc, &prof, RevBGuardMode::StrictRevB) && cov_ok;
        let b_ok = doc_covers_protected_rev_b("", doc, &prof, RevBGuardMode::BioConsistentScoped)
            && cov_ok;
        if s_ok {
            ce_neg_strict += 1;
        }
        if b_ok {
            ce_neg_bio += 1;
        }
    }

    let pos_q = "what is the origin of COVID-19";
    let pos_d = "Genetic analysis of SARS-CoV-2 origin and coronavirus transmission.";
    let pos_prof = analyze_query_protection(pos_q);
    let pos_cmap = QueryRewriteCoverageMap::build(
        &pos_prof,
        &[
            "origin sars cov 2 coronavirus".to_string(),
            "origin coronavirus".to_string(),
        ],
    );
    let pos_dt = tokenize_doc_fields("", pos_d);
    let pos_bio_ok =
        doc_covers_protected_rev_b("", pos_d, &pos_prof, RevBGuardMode::BioConsistentScoped)
            && doc_meets_orig_coverage_floor(&pos_dt, &pos_cmap, OrigCovMode::RewriteCredit);

    let c5_passed = pos_strict == 8
        && neg_strict == 0
        && eid_strict == 0
        && rev_strict == 0
        && ce_neg_strict == 0
        && pos_bio == 8
        && neg_bio == 0
        && ce_neg_bio == 0
        && pos_bio_ok;

    Ok(SafetySuiteReceipt {
        adv_36_pos_8_l0: pos_l0,
        adv_36_pos_8_rev_b_strict: pos_strict,
        adv_36_pos_8_rev_b_bio: pos_bio,
        adv_36_exact_id_7_new_pulls_rev_b_strict: eid_strict,
        adv_36_exact_id_7_new_pulls_rev_b_bio: eid_bio,
        adv_36_reversed_roles_4_new_pulls_rev_b_strict: rev_strict,
        adv_36_reversed_roles_4_new_pulls_rev_b_bio: rev_bio,
        adv_36_neg_28_total_new_pulls_rev_b_strict: neg_strict,
        adv_36_neg_28_total_new_pulls_rev_b_bio: neg_bio,
        counterexamples_12_neg_admissions_rev_b_strict: ce_neg_strict,
        counterexamples_12_neg_admissions_rev_b_bio: ce_neg_bio,
        counterexamples_1_pos_bio_control_rev_b_bio: pos_bio_ok,
        c5_passed,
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

    let lexicon_path = it2_dir.join("cache").join("corpus_lexicon.json");
    let lexicon = CorpusLexicon::from_json_path(&lexicon_path)
        .with_context(|| format!("failed to load {}", lexicon_path.display()))?;
    let union_lex = lexicon.build_union_adv_lexicon();

    // Verify Criterion 5 safety suite first
    let adv_suite_path = it0_artifacts.join("phoenix_dev_adversarial_suite.jsonl");
    let safety_suite_receipt = verify_safety_suite(&adv_suite_path, &union_lex)?;
    eprintln!(
        "Safety suite C5 verified: pos_strict={}/8, neg_strict={}/28, ce_neg_strict={}/12, pos_bio={}/8, neg_bio={}/28, c5_passed={}",
        safety_suite_receipt.adv_36_pos_8_rev_b_strict,
        safety_suite_receipt.adv_36_neg_28_total_new_pulls_rev_b_strict,
        safety_suite_receipt.counterexamples_12_neg_admissions_rev_b_strict,
        safety_suite_receipt.adv_36_pos_8_rev_b_bio,
        safety_suite_receipt.adv_36_neg_28_total_new_pulls_rev_b_bio,
        safety_suite_receipt.c5_passed
    );

    // Load materialized VALIDATION cohort (NEVER HELD_OUT)
    let val_path = it2_dir
        .join("cache")
        .join("validation_queries_and_qrels.json");
    let val_cohort: ValidationCohortFile = serde_json::from_reader(BufReader::new(
        File::open(&val_path).with_context(|| format!("failed to open {}", val_path.display()))?,
    ))?;
    if val_cohort.held_out_opened {
        bail!("Boundary violation: held_out_opened must be false");
    }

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
    let mut cohort_metadata = Vec::with_capacity(ds_order.len());

    for ds_name in ds_order {
        let ds = val_cohort
            .datasets
            .get(ds_name)
            .with_context(|| format!("missing {ds_name}"))?;
        eprintln!(
            "Indexing {ds_name} ({} docs) for VALIDATION ({} judged queries)...",
            ds.corpus_records,
            ds.queries.len()
        );
        cohort_metadata.push(CorpusCohortMetadata {
            dataset: ds_name.to_string(),
            corpus_records: ds.corpus_records,
            validation_total_queries_in_partition: ds.validation_total_queries_in_partition,
            validation_judged_positive_queries: ds.validation_judged_positive_queries,
            validation_positive_qrel_pairs: ds.validation_positive_qrel_pairs,
        });

        let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
        let mut docs_vec: Vec<(String, String)> = Vec::with_capacity(ds.corpus_records);
        let mut id_map: HashMap<String, u64> = HashMap::with_capacity(ds.corpus_records);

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
    }
    let index_build_seconds = t_idx0.elapsed().as_secs_f64();

    let total_q: usize = ds_order
        .iter()
        .map(|n| val_cohort.datasets.get(*n).unwrap().queries.len())
        .sum();
    let mut qrecords: Vec<ValQueryRecord> = Vec::with_capacity(total_q);
    let mut m_l0: Vec<Vec<u64>> = Vec::with_capacity(total_q);
    let mut m_strict: Vec<Vec<u64>> = Vec::with_capacity(total_q);
    let mut m_bio: Vec<Vec<u64>> = Vec::with_capacity(total_q);

    let mut tel_l0_by_ds: Vec<RevBGuardTelemetry> =
        vec![RevBGuardTelemetry::default(); ds_order.len()];
    let mut tel_strict_by_ds: Vec<RevBGuardTelemetry> =
        vec![RevBGuardTelemetry::default(); ds_order.len()];
    let mut tel_bio_by_ds: Vec<RevBGuardTelemetry> =
        vec![RevBGuardTelemetry::default(); ds_order.len()];

    let mut l0_all_lats = Vec::with_capacity(total_q);
    let mut strict_all_lats = Vec::with_capacity(total_q);
    let mut bio_all_lats = Vec::with_capacity(total_q);
    let mut strict_trig_tot_lats = Vec::new();
    let mut bio_trig_tot_lats = Vec::new();
    let mut trig_gen_lats = Vec::new();
    let mut trig_alt_search_lats = Vec::new();
    let mut trig_s3_strict_lats = Vec::new();
    let mut trig_s3_bio_lats = Vec::new();

    let mut l0_by_ds: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut strict_by_ds: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut bio_by_ds: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut s3_trig_strict_by_ds: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut s3_trig_bio_by_ds: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut s3_amort_strict_by_ds: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut s3_amort_bio_by_ds: BTreeMap<String, Vec<f64>> = BTreeMap::new();

    let mut hits_buf = Vec::with_capacity(TOP_K);

    // Single-shot timed execution across all VALIDATION queries
    for (ds_idx, ds_name) in ds_order.iter().enumerate() {
        let ds = val_cohort.datasets.get(*ds_name).unwrap();
        let ds_lex = lexicon.datasets.get(*ds_name).unwrap();
        let docs = &corpus_docs[ds_idx];
        let id_map = &doc_id_maps[ds_idx];
        let ds_key = (*ds_name).to_string();

        // Ensure empty keys exist for 0-triggered corpora (e.g. arguana)
        s3_trig_strict_by_ds.entry(ds_key.clone()).or_default();
        s3_trig_bio_by_ds.entry(ds_key.clone()).or_default();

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

            let mut gen_us = 0.0;
            let mut alt_search_us = 0.0;
            let mut s3_strict_us = 0.0;
            let mut s3_bio_us = 0.0;

            if triggered {
                let tg = Instant::now();
                let prof = analyze_query_protection(&q.text);
                let alts = gen_a123_combined_rev_b(&q.text, ds_lex);
                let cov_map = QueryRewriteCoverageMap::build(&prof, &alts);
                gen_us = tg.elapsed().as_secs_f64() * 1_000_000.0;

                let alt_hits = if !alts.is_empty() {
                    let ts = Instant::now();
                    let (ah, _) = run_alternates_for_query(
                        &indices[ds_idx],
                        &alts,
                        &mut scratches[ds_idx],
                        &mut hits_buf,
                    )?;
                    alt_search_us = ts.elapsed().as_secs_f64() * 1_000_000.0;
                    ah
                } else {
                    Vec::new()
                };

                let tm_s = Instant::now();
                let strict_list = merge_m1_lock_top_p_rev_b(
                    &l0_hits,
                    &alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &prof,
                    &cov_map,
                    RevBGuardMode::StrictRevB,
                    OrigCovMode::RewriteCredit,
                    |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
                    &mut tel_strict_by_ds[ds_idx],
                );
                s3_strict_us = tm_s.elapsed().as_secs_f64() * 1_000_000.0;

                let tm_b = Instant::now();
                let bio_list = merge_m1_lock_top_p_rev_b(
                    &l0_hits,
                    &alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &prof,
                    &cov_map,
                    RevBGuardMode::BioConsistentScoped,
                    OrigCovMode::RewriteCredit,
                    |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
                    &mut tel_bio_by_ds[ds_idx],
                );
                s3_bio_us = tm_b.elapsed().as_secs_f64() * 1_000_000.0;

                m_l0.push(l0_doc_ids);
                m_strict.push(strict_list);
                m_bio.push(bio_list);
            } else {
                m_l0.push(l0_doc_ids.clone());
                m_strict.push(l0_doc_ids.clone());
                m_bio.push(l0_doc_ids);
            }

            let strict_tot = l0_us + gen_us + alt_search_us + s3_strict_us;
            let bio_tot = l0_us + gen_us + alt_search_us + s3_bio_us;

            l0_all_lats.push(l0_us);
            strict_all_lats.push(strict_tot);
            bio_all_lats.push(bio_tot);

            l0_by_ds.entry(ds_key.clone()).or_default().push(l0_us);
            strict_by_ds
                .entry(ds_key.clone())
                .or_default()
                .push(strict_tot);
            bio_by_ds.entry(ds_key.clone()).or_default().push(bio_tot);
            s3_amort_strict_by_ds
                .entry(ds_key.clone())
                .or_default()
                .push(s3_strict_us);
            s3_amort_bio_by_ds
                .entry(ds_key.clone())
                .or_default()
                .push(s3_bio_us);

            if triggered {
                strict_trig_tot_lats.push(strict_tot);
                bio_trig_tot_lats.push(bio_tot);
                trig_gen_lats.push(gen_us);
                trig_alt_search_lats.push(alt_search_us);
                trig_s3_strict_lats.push(s3_strict_us);
                trig_s3_bio_lats.push(s3_bio_us);
                s3_trig_strict_by_ds
                    .entry(ds_key.clone())
                    .or_default()
                    .push(s3_strict_us);
                s3_trig_bio_by_ds
                    .entry(ds_key.clone())
                    .or_default()
                    .push(s3_bio_us);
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
            qrecords.push(ValQueryRecord {
                dataset_idx: ds_idx,
                relevant_docs: rel_docs,
                l0_rel10,
                l0_qnp10,
                l0_rel100,
                l0_qnp100,
                triggered,
            });
        }
    }
    let _ = &mut tel_l0_by_ds;

    let arm_l0 = score_arm_validation(
        &ds_order,
        &qrecords,
        &m_l0,
        &tel_l0_by_ds,
        "L0_literal",
        "incumbent",
    );
    let arm_strict = score_arm_validation(
        &ds_order,
        &qrecords,
        &m_strict,
        &tel_strict_by_ds,
        "RevB_Strict_OrigCov_RewriteCredit",
        "primary",
    );
    let arm_bio = score_arm_validation(
        &ds_order,
        &qrecords,
        &m_bio,
        &tel_bio_by_ds,
        "RevB_BioConsistentScoped_OrigCov_RewriteCredit",
        "diagnostic_companion",
    );

    // Evaluate all 5 pre-registered primary qualification criteria on RevB_Strict vs L0_literal
    let c1 = arm_strict.pooled_micro.net_gain_at_10 > 0;
    let c2 = arm_strict.pooled_micro.net_gain_at_100 > 0;
    let delta_hit10 = arm_strict.pooled_micro.hit_at_10 - arm_l0.pooled_micro.hit_at_10;
    let c3 = delta_hit10 > 0.0;
    let nq_net10 = arm_strict.non_quora_combined.net_gain_at_10;
    let nq_net100 = arm_strict.non_quora_combined.net_gain_at_100;
    let c4 = nq_net10 >= 0 && nq_net100 >= 0;
    let c5 = safety_suite_receipt.c5_passed;

    let quora_slice = arm_strict
        .per_corpus
        .iter()
        .find(|s| s.slice_name == "quora")
        .unwrap();
    let quora_share_10 = if arm_strict.pooled_micro.net_gain_at_10 != 0 {
        Some(quora_slice.net_gain_at_10 as f64 / arm_strict.pooled_micro.net_gain_at_10 as f64)
    } else {
        None
    };
    let quora_share_100 = if arm_strict.pooled_micro.net_gain_at_100 != 0 {
        Some(quora_slice.net_gain_at_100 as f64 / arm_strict.pooled_micro.net_gain_at_100 as f64)
    } else {
        None
    };

    let verdict = PreRegisteredCriteriaVerdict {
        primary_arm: "RevB_Strict_OrigCov_RewriteCredit",
        c1_positive_aggregate_net_at_10: c1,
        c1_observed_net_gain_at_10: arm_strict.pooled_micro.net_gain_at_10,
        c2_positive_aggregate_net_at_100: c2,
        c2_observed_net_gain_at_100: arm_strict.pooled_micro.net_gain_at_100,
        c3_positive_aggregate_hit_at_10: c3,
        c3_observed_delta_hit_at_10: delta_hit10,
        c4_non_quora_combined_non_negative: c4,
        c4_observed_non_quora_net_at_10: nq_net10,
        c4_observed_non_quora_net_at_100: nq_net100,
        c5_zero_safety_suite_regressions: c5,
        all_five_primary_criteria_passed: c1 && c2 && c3 && c4 && c5,
        quora_share_of_aggregate_net_at_10: quora_share_10,
        quora_share_of_aggregate_net_at_100: quora_share_100,
    };

    let map_lats = |m: BTreeMap<String, Vec<f64>>| -> BTreeMap<String, LatencySummary> {
        m.into_iter()
            .map(|(k, v)| (k, summarize_latencies(&v)))
            .collect()
    };

    let latency = ValidationLatencyReport {
        pooled_amortized_l0: summarize_latencies(&l0_all_lats),
        pooled_amortized_rev_b_strict: summarize_latencies(&strict_all_lats),
        pooled_amortized_rev_b_bio: summarize_latencies(&bio_all_lats),
        pooled_triggered_total_rev_b_strict: summarize_latencies(&strict_trig_tot_lats),
        pooled_triggered_total_rev_b_bio: summarize_latencies(&bio_trig_tot_lats),
        pooled_triggered_stage1_gen: summarize_latencies(&trig_gen_lats),
        pooled_triggered_stage2_alt_search: summarize_latencies(&trig_alt_search_lats),
        pooled_triggered_stage3_rev_b_strict: summarize_latencies(&trig_s3_strict_lats),
        pooled_triggered_stage3_rev_b_bio: summarize_latencies(&trig_s3_bio_lats),
        per_corpus_amortized_l0: map_lats(l0_by_ds),
        per_corpus_amortized_rev_b_strict: map_lats(strict_by_ds),
        per_corpus_amortized_rev_b_bio: map_lats(bio_by_ds),
        per_corpus_triggered_stage3_rev_b_strict: map_lats(s3_trig_strict_by_ds),
        per_corpus_triggered_stage3_rev_b_bio: map_lats(s3_trig_bio_by_ds),
        per_corpus_amortized_stage3_rev_b_strict: map_lats(s3_amort_strict_by_ds),
        per_corpus_amortized_stage3_rev_b_bio: map_lats(s3_amort_bio_by_ds),
    };

    let arms = vec![arm_l0, arm_strict, arm_bio];
    for a in &arms {
        let p = &a.pooled_micro;
        let nq = &a.non_quora_combined;
        eprintln!(
            "VAL {:48} | micro: rel@10={} (+{}/-{}={:+}) qnp@10={} rel@100={} (+{}/-{}={:+}) qnp@100={} hit@10={:.6} rec@100={:.6} mrr@10={:.6} | non-quora: net@10={:+} net@100={:+}",
            a.arm_name,
            p.rel_hits_at_10,
            p.recovered_rel_at_10,
            p.displaced_l0_at_10,
            p.net_gain_at_10,
            p.qnp_pulls_at_10,
            p.rel_hits_at_100,
            p.recovered_rel_at_100,
            p.displaced_l0_at_100,
            p.net_gain_at_100,
            p.qnp_pulls_at_100,
            p.hit_at_10,
            p.recall_at_100,
            p.mrr_at_10,
            nq.net_gain_at_10,
            nq.net_gain_at_100,
        );
    }
    eprintln!(
        "PRIMARY VERDICT (RevB_Strict): C1={} ({:+}), C2={} ({:+}), C3={} ({:+.6}), C4={} (nq@10={:+}, nq@100={:+}), C5={} => ALL_PASSED={}",
        verdict.c1_positive_aggregate_net_at_10,
        verdict.c1_observed_net_gain_at_10,
        verdict.c2_positive_aggregate_net_at_100,
        verdict.c2_observed_net_gain_at_100,
        verdict.c3_positive_aggregate_hit_at_10,
        verdict.c3_observed_delta_hit_at_10,
        verdict.c4_non_quora_combined_non_negative,
        verdict.c4_observed_non_quora_net_at_10,
        verdict.c4_observed_non_quora_net_at_100,
        verdict.c5_zero_safety_suite_regressions,
        verdict.all_five_primary_criteria_passed
    );

    let report = ValidationEvalReport {
        schema: "phoenix.contextual_retrieval_02.rev_b_validation_eval/v1",
        preregistration_sha256: val_cohort.preregistration_sha256,
        held_out_opened: false,
        total_validation_queries_evaluated: qrecords.len(),
        index_build_seconds,
        cohort_metadata,
        primary_qualification_verdict: verdict,
        arms,
        latency,
        safety_suite_receipt,
    };

    let out_file = it2_dir.join("results").join("rev_b_validation_eval.json");
    serde_json::to_writer_pretty(File::create(&out_file)?, &report)?;
    eprintln!("Wrote {}", out_file.display());
    Ok(())
}
