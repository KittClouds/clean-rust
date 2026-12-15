//! Iteration 3 RevC (`It3_RevC`) DEVELOPMENT Attribution Ablation & Regression Suite.
//!
//! Strictly DEVELOPMENT only. Preserves frozen Iteration 3 T8 and all Iteration 0/1/2 receipts
//! untouched. Does NOT open VALIDATION or HELD_OUT. Does NOT modify `phoenix-native/`.
//!
//! Produces:
//! 1. 2x2 Explanatory Ablation on all 10,363 BEIR DEV queries:
//!    - T4 (`l0_len < 10 || top1_idf_cov < 0.85`) x Existing Guard (`RevB`)
//!    - T4 (`l0_len < 10 || top1_idf_cov < 0.85`) x Repaired Guard (`RevC` — Primary Candidate)
//!    - T8 (`l0_len < 10 || top1_idf_cov < 0.85 || top1_to_top10_ratio < 1.45`) x Existing Guard (`RevB`)
//!    - T8 (`l0_len < 10 || top1_idf_cov < 0.85 || top1_to_top10_ratio < 1.45`) x Repaired Guard (`RevC`)
//!    plus `L0_literal` and `T0_Ref` (`< 30.522` + `RevB`).
//! 2. Exact Fast-vs-Naive parity verification under repaired `RevC` semantics AND explicit
//!    itemization of EVERY intentional difference between Old `RevB` and Repaired `RevC`.
//! 3. Dedicated 20-case RevC Compound-Identifier Repair Regression Suite (negative collisions,
//!    positive equivalent forms + phrase rewrites, and ordinary hyphenated prose non-protection).
//! 4. Read-only regression checks on the sealed 48-case It3 suite and 36-case It0 suite.
//! 5. Real Phoenix/Bonsai Multi-Page Records check (R1 892 docs + R2 1,396 docs) verifying
//!    exact Fast-vs-Naive RevC parity, fallback rate, and itemized RevB->RevC query diffs.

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
    tokenize_literal_tokens, CorpusLexicon, DatasetLexicon, FROZEN_K_LOCK, FROZEN_SCALE,
    FROZEN_TRIGGER_L0_TOP1_LT, TOP_K,
};
use qps_it3_eval::rev_b_safety as old_guard;
use qps_it3_revc::rev_c_safety as new_guard;
use qps_it3_revc::{
    compute_trigger_features, literal_query_tokens_for_trigger, merge_m1_indexed_bounded_lazy,
    merge_m1_indexed_eager, FastDocGuardIndex, FastQueryGuardPlan, TriggerFeatures, TriggerPolicy,
    REVC_PRIMARY_TRIGGER,
};
use serde::{Deserialize, Serialize};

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
    #[allow(dead_code)]
    id: String,
    expected_gate: String,
    query: String,
    target_doc: String,
}

#[derive(Clone, Debug, Default, Serialize)]
struct LatSummary {
    count: usize,
    median_us: f64,
    p95_us: f64,
    p99_us: f64,
    mean_us: f64,
}

#[derive(Clone, Debug, Default, Serialize)]
struct SliceStats {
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
    amortized_total_lat: LatSummary,
}

#[derive(Debug, Serialize)]
struct ArmEvalReport {
    arm_name: String,
    trigger_label: String,
    guard_label: String,
    pooled_micro: SliceStats,
    non_quora_combined: SliceStats,
    macro_hit_at_10: f64,
    macro_recall_at_100: f64,
    macro_mrr_at_10: f64,
    per_corpus: Vec<SliceStats>,
}

#[derive(Debug, Serialize)]
struct IntentionalGuardDiffItem {
    scope: String,
    query_id: String,
    query_text: String,
    old_revb_compounds: Vec<Vec<String>>,
    new_revc_compounds: Vec<Vec<String>>,
    old_revb_prot_tokens: Vec<String>,
    new_revc_prot_tokens: Vec<String>,
    alternates_differ: bool,
    merged_top100_differs: bool,
}

#[derive(Debug, Serialize)]
struct ParityCorpusRow {
    corpus: String,
    queries: usize,
    revc_fast_vs_naive_eager_mismatches: usize,
    revc_fast_vs_naive_lazy100_mismatches: usize,
    revc_fast_vs_naive_lazy10_mismatches: usize,
    revc_stage3_naive_lat: LatSummary,
    revc_stage3_lazy100_lat: LatSummary,
    revc_speedup_median: f64,
    revc_speedup_p99: f64,
    intentional_revb_vs_revc_profile_diffs: usize,
    intentional_revb_vs_revc_merged_diffs: usize,
}

#[derive(Debug, Serialize)]
struct RepairCaseOutcome {
    id: String,
    group: &'static str,
    query: String,
    target_doc: String,
    expected_admit: bool,
    expected_compound_protected: bool,
    old_revb_compounds: Vec<Vec<String>>,
    new_revc_compounds: Vec<Vec<String>>,
    old_revb_admits: bool,
    new_revc_naive_admits: bool,
    new_revc_fast_admits: bool,
    revc_parity_ok: bool,
    revc_matches_expected: bool,
}

#[derive(Debug, Serialize)]
struct ExistingSuiteRegression {
    suite_name: String,
    total_cases: usize,
    revc_fast_vs_naive_parity_mismatches: usize,
    old_revb_unauthorized_beyond_l0: usize,
    new_revc_t4_unauthorized_beyond_l0: usize,
    old_revb_positive_retrieved: usize,
    new_revc_t4_positive_retrieved: usize,
    intentional_profile_diffs: Vec<IntentionalGuardDiffItem>,
}

#[derive(Debug, Serialize)]
struct RealDocRevCCheck {
    corpus_label: String,
    n_docs: usize,
    raw_mb: f64,
    vocab_size: usize,
    guard_ram_mb: f64,
    queries: usize,
    revc_fast_vs_naive_eager_mismatches: usize,
    revc_fast_vs_naive_lazy100_mismatches: usize,
    revc_fast_vs_naive_lazy10_mismatches: usize,
    revc_stage3_naive_lat: LatSummary,
    revc_stage3_lazy100_lat: LatSummary,
    revc_speedup_median: f64,
    revc_speedup_p99: f64,
    revc_fallback_queries: usize,
    revc_fallback_calls: usize,
    revc_checked_cands: usize,
    revc_fallback_rate_pct: f64,
    intentional_revb_vs_revc_diffs: Vec<IntentionalGuardDiffItem>,
}

#[derive(Debug, Serialize)]
struct It3RevCAblationReport {
    schema: &'static str,
    candidate_id: &'static str,
    primary_trigger_formula: &'static str,
    primary_trigger_property: &'static str,
    total_beir_dev_queries: usize,
    all_10363_revc_fast_vs_naive_parity_ok: bool,
    beir_dev_parity_and_stage3: Vec<ParityCorpusRow>,
    beir_dev_intentional_revb_vs_revc_diffs: Vec<IntentionalGuardDiffItem>,
    beir_dev_2x2_ablation_arms: Vec<ArmEvalReport>,
    revc_20case_repair_suite_pass_count: usize,
    revc_20case_repair_suite_parity_mismatches: usize,
    revc_20case_repair_suite_old_revb_failures: usize,
    revc_20case_repair_suite_details: Vec<RepairCaseOutcome>,
    sealed_48case_it3_regression: ExistingSuiteRegression,
    legacy_36case_it0_regression: ExistingSuiteRegression,
    real_doc_r1_revc_check: RealDocRevCCheck,
    real_doc_r2_revc_check: RealDocRevCCheck,
}

struct CachedDevRow {
    dataset_idx: usize,
    relevant_docs: HashSet<u64>,
    l0_doc_ids: Vec<u64>,
    l0_rel10: HashSet<u64>,
    l0_qnp10: HashSet<u64>,
    l0_rel100: HashSet<u64>,
    l0_qnp100: HashSet<u64>,
    merged_old_revb: Vec<u64>,
    merged_new_revc: Vec<u64>,
    tfeats: TriggerFeatures,
    l0_us: f64,
    gen_old_us: f64,
    alt_old_us: f64,
    s3_old_us: f64,
    gen_new_us: f64,
    alt_new_us: f64,
    s3_new_us: f64,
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

fn evaluate_arm(
    ds_order: &[&str],
    rows: &[CachedDevRow],
    arm_name: &str,
    trigger_label: &str,
    guard_label: &str,
    policy: Option<TriggerPolicy>,
    use_repaired_guard: bool,
) -> ArmEvalReport {
    let mut per_corpus: Vec<SliceStats> = ds_order
        .iter()
        .map(|n| SliceStats {
            slice_name: (*n).to_string(),
            ..Default::default()
        })
        .collect();
    let mut pooled = SliceStats {
        slice_name: "pooled_micro_all_4_corpora".to_string(),
        ..Default::default()
    };
    let mut non_quora = SliceStats {
        slice_name: "non_quora_combined_arguana_treccovid_scidocs".to_string(),
        ..Default::default()
    };

    let mut lats_pooled = Vec::with_capacity(rows.len());
    let mut lats_nq = Vec::new();
    let mut lats_by_ds: Vec<Vec<f64>> = vec![Vec::new(); ds_order.len()];

    for q in rows {
        let trig = policy.map(|p| p.should_trigger(&q.tfeats)).unwrap_or(false);
        let hits: &[u64] = if trig {
            if use_repaired_guard {
                &q.merged_new_revc
            } else {
                &q.merged_old_revb
            }
        } else {
            &q.l0_doc_ids
        };
        let lat_us = if trig {
            if use_repaired_guard {
                q.l0_us + q.gen_new_us + q.alt_new_us + q.s3_new_us
            } else {
                q.l0_us + q.gen_old_us + q.alt_old_us + q.s3_old_us
            }
        } else {
            q.l0_us
        };

        let is_nq = ds_order[q.dataset_idx] != "quora";
        lats_pooled.push(lat_us);
        lats_by_ds[q.dataset_idx].push(lat_us);
        if is_nq {
            lats_nq.push(lat_us);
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

        let accum = |s: &mut SliceStats| {
            s.queries += 1;
            if trig {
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
        if is_nq {
            accum(&mut non_quora);
        }
    }

    let finalize = |s: &mut SliceStats, lats: &[f64]| {
        let qn = s.queries.max(1) as f64;
        s.trigger_rate = s.queries_triggered as f64 / qn;
        s.hit_at_10 /= qn;
        s.recall_at_10 /= qn;
        s.recall_at_32 /= qn;
        s.recall_at_100 /= qn;
        s.mrr_at_10 /= qn;
        s.net_gain_at_10 = s.recovered_rel_at_10 as isize - s.displaced_l0_at_10 as isize;
        s.net_gain_at_100 = s.recovered_rel_at_100 as isize - s.displaced_l0_at_100 as isize;
        s.amortized_total_lat = summarize_lat(lats);
    };
    for (i, s) in per_corpus.iter_mut().enumerate() {
        finalize(s, &lats_by_ds[i]);
    }
    finalize(&mut pooled, &lats_pooled);
    finalize(&mut non_quora, &lats_nq);
    let k = per_corpus.len() as f64;

    ArmEvalReport {
        arm_name: arm_name.to_string(),
        trigger_label: trigger_label.to_string(),
        guard_label: guard_label.to_string(),
        macro_hit_at_10: per_corpus.iter().map(|s| s.hit_at_10).sum::<f64>() / k,
        macro_recall_at_100: per_corpus.iter().map(|s| s.recall_at_100).sum::<f64>() / k,
        macro_mrr_at_10: per_corpus.iter().map(|s| s.mrr_at_10).sum::<f64>() / k,
        pooled_micro: pooled,
        non_quora_combined: non_quora,
        per_corpus,
    }
}

fn run_20case_revc_repair_suite(
    union_lex: &DatasetLexicon,
) -> (usize, usize, usize, Vec<RepairCaseOutcome>) {
    let specs: Vec<(&str, &'static str, &str, &str, bool, bool)> = vec![
        // 8 Negative collision traps (old RevB failed to require contiguous compound!)
        (
            "revc_neg_01",
            "negative_collision",
            "Does background compaction supersede checkpoint-seal-v3?",
            "Module checkpoint-init-v3 verified seal integrity during compaction.",
            false,
            true,
        ),
        (
            "revc_neg_02",
            "negative_collision",
            "Does background compaction supersede checkpoint-seal-v3?",
            "Background compaction runs on other-module-v3 without checkpointing.",
            false,
            true,
        ),
        (
            "revc_neg_03",
            "negative_collision",
            "Inspect shard-worker-01 replay latency.",
            "Node shard-backup-01 restarted worker threads during replay latency check.",
            false,
            true,
        ),
        (
            "revc_neg_04",
            "negative_collision",
            "Audit release-bundle-v2 manifest signature.",
            "Release script verified bundle metadata on archive-v2 manifest.",
            false,
            true,
        ),
        (
            "revc_neg_05",
            "negative_collision",
            "Check policy-v2-gate admission rules.",
            "Policy router applied v2 admission gate rules across shards.",
            false,
            true,
        ),
        (
            "revc_neg_06",
            "negative_collision",
            "Verify bonsai-lfm3-09 checkpoint weights.",
            "Bonsai run 09 exported lfm3 encoder checkpoint weights.",
            false,
            true,
        ),
        (
            "revc_neg_07",
            "negative_collision",
            "Inspect epoch-ledger-2025 sealing delay.",
            "Ledger replay sealed epoch snapshot from 2025 delay log.",
            false,
            true,
        ),
        (
            "revc_neg_08",
            "negative_collision",
            "Benchmark kernel-abi-3 syscall overhead.",
            "Kernel syscall benchmark measured abi latency across 3 cores.",
            false,
            true,
        ),
        // 6 Positive equivalent-form + phrase-rewrite controls
        (
            "revc_pos_01",
            "positive_equiv_form",
            "Why did checkpoint-seal-v3 run out of memory during compaction?",
            "Compaction invoked checkpoint_seal_v3 and exited with OOM.",
            true,
            true,
        ),
        (
            "revc_pos_02",
            "positive_equiv_form",
            "Does background compaction supersede checkpoint-seal-v3?",
            "Compaction triggers checkpoint-seal-v3 before flush.",
            true,
            true,
        ),
        (
            "revc_pos_03",
            "positive_equiv_form",
            "Why did shard-worker-01 shut down cleanly during replay?",
            "Daemon shard_worker_01 terminated cleanly after replay drain.",
            true,
            true,
        ),
        (
            "revc_pos_04",
            "positive_equiv_form",
            "Did release-bundle-v2 fall back to baseline ranking?",
            "Pipeline release_bundle_v2 reverted to baseline ranking on timeout.",
            true,
            true,
        ),
        (
            "revc_pos_05",
            "positive_equiv_form",
            "When does policy-v2-gate spin up worker pools?",
            "Coordinator launches worker pools for policy_v2_gate.",
            true,
            true,
        ),
        (
            "revc_pos_06",
            "positive_equiv_form",
            "Verify ff-lfm3-09 checkpoint weights.",
            "Loaded ff_lfm3_09 checkpoint weights on RTX GPU.",
            true,
            true,
        ),
        // 6 Ordinary hyphenated prose non-protection controls
        (
            "revc_prose_01",
            "ordinary_prose_control",
            "How can I motivate my 6-year-old child to practice piano?",
            "Tips to help a 6 year old child practice piano daily.",
            true,
            false,
        ),
        (
            "revc_prose_02",
            "ordinary_prose_control",
            "Why do some people call 17-year-olds kids?",
            "Why adults refer to 17 year olds as kids.",
            true,
            false,
        ),
        (
            "revc_prose_03",
            "ordinary_prose_control",
            "Is a 10-minute-walk after dinner helpful?",
            "A brief 10 minute walk after dinner improves digestion.",
            true,
            false,
        ),
        (
            "revc_prose_04",
            "ordinary_prose_control",
            "Tips for 24-hour-a-day customer support.",
            "Running 24 hour customer support around the clock.",
            true,
            false,
        ),
        (
            "revc_prose_05",
            "ordinary_prose_control",
            "Results of phase-2-trial on outpatient cohort.",
            "Outpatient cohort results from phase 2 clinical trial.",
            true,
            false,
        ),
        (
            "revc_prose_06",
            "ordinary_prose_control",
            "Guide for stage-3-cancer recovery nutrition.",
            "Nutrition planning during stage 3 cancer recovery.",
            true,
            false,
        ),
    ];

    let docs: Vec<(String, String)> = specs
        .iter()
        .map(|s| (String::new(), s.3.to_string()))
        .collect();
    let guard_idx = FastDocGuardIndex::build(&docs);

    let mut pass_cnt = 0usize;
    let mut parity_mis = 0usize;
    let mut old_fail_cnt = 0usize;
    let mut out = Vec::with_capacity(specs.len());

    for (idx, (id, group, q, doc, exp_admit, exp_comp)) in specs.iter().enumerate() {
        let doc_toks = new_guard::tokenize_doc_fields("", doc);

        let p_old = old_guard::analyze_query_protection(q);
        let alts_old = old_guard::gen_a123_combined_rev_b(q, union_lex);
        let cmap_old = old_guard::QueryRewriteCoverageMap::build(&p_old, &alts_old);
        let old_admit = old_guard::doc_covers_protected_rev_b(
            "",
            doc,
            &p_old,
            old_guard::RevBGuardMode::StrictRevB,
        ) && old_guard::doc_meets_orig_coverage_floor(
            &doc_toks,
            &cmap_old,
            old_guard::OrigCovMode::RewriteCredit,
        );
        let old_comps: Vec<Vec<String>> = p_old
            .compound_spans
            .iter()
            .map(|s| s.tokens.clone())
            .collect();

        let p_new = new_guard::analyze_query_protection(q);
        let alts_new = new_guard::gen_a123_combined_rev_b(q, union_lex);
        let cmap_new = new_guard::QueryRewriteCoverageMap::build(&p_new, &alts_new);
        let new_naive = new_guard::doc_covers_protected_rev_b(
            "",
            doc,
            &p_new,
            new_guard::RevBGuardMode::StrictRevB,
        ) && new_guard::doc_meets_orig_coverage_floor(
            &doc_toks,
            &cmap_new,
            new_guard::OrigCovMode::RewriteCredit,
        );
        let plan_new = FastQueryGuardPlan::compile(
            &guard_idx,
            &p_new,
            &cmap_new,
            new_guard::RevBGuardMode::StrictRevB,
        );
        let new_fast = plan_new.doc_passes_prot(
            &guard_idx,
            idx as u64,
            new_guard::RevBGuardMode::StrictRevB,
            &mut |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
        ) && plan_new.doc_passes_orig_cov(
            &guard_idx,
            idx as u64,
            new_guard::OrigCovMode::RewriteCredit,
        );
        let new_comps: Vec<Vec<String>> = p_new
            .compound_spans
            .iter()
            .map(|s| s.tokens.clone())
            .collect();

        let par_ok = new_naive == new_fast;
        if !par_ok {
            parity_mis += 1;
        }
        let comp_ok = (!new_comps.is_empty()) == *exp_comp;
        let matches_exp = new_fast == *exp_admit && comp_ok;
        if matches_exp {
            pass_cnt += 1;
        }
        if old_admit != *exp_admit || ((!old_comps.is_empty()) != *exp_comp) {
            old_fail_cnt += 1;
        }

        out.push(RepairCaseOutcome {
            id: (*id).to_string(),
            group,
            query: (*q).to_string(),
            target_doc: (*doc).to_string(),
            expected_admit: *exp_admit,
            expected_compound_protected: *exp_comp,
            old_revb_compounds: old_comps,
            new_revc_compounds: new_comps,
            old_revb_admits: old_admit,
            new_revc_naive_admits: new_naive,
            new_revc_fast_admits: new_fast,
            revc_parity_ok: par_ok,
            revc_matches_expected: matches_exp,
        });
    }

    (pass_cnt, parity_mis, old_fail_cnt, out)
}

fn run_existing_suite_regression(
    suite_name: &str,
    items: &[(String, String, String, bool)], // (id, query, doc, expected_admit)
    union_lex: &DatasetLexicon,
) -> Result<ExistingSuiteRegression> {
    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
    let mut docs_text = Vec::with_capacity(items.len());
    for (idx, (_, _, doc, _)) in items.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &["", doc.as_str()],
        })?;
        docs_text.push((String::new(), doc.clone()));
    }
    let qps_index = builder.build()?;
    let guard_idx = FastDocGuardIndex::build(&docs_text);
    let mut scratch = SearchScratch::with_document_capacity(items.len(), MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(TOP_K);

    let mut parity_mis = 0usize;
    let mut old_unauth = 0usize;
    let mut new_unauth = 0usize;
    let mut old_pos = 0usize;
    let mut new_pos = 0usize;
    let mut diffs = Vec::new();

    for (idx, (id, q, _, exp_admit)) in items.iter().enumerate() {
        let l0_hits = run_literal_query(
            &qps_index,
            &tokenize_literal_tokens(q),
            &mut scratch,
            &mut hits_buf,
        )?;
        let l0_has = l0_hits.iter().take(10).any(|&(d, _)| d == idx as u64);
        let tfeats = compute_trigger_features(
            &literal_query_tokens_for_trigger(q),
            &l0_hits,
            union_lex,
            &guard_idx,
        );
        let trig_t4 = REVC_PRIMARY_TRIGGER.should_trigger(&tfeats);

        let p_old = old_guard::analyze_query_protection(q);
        let alts_old = old_guard::gen_a123_combined_rev_b(q, union_lex);
        let cmap_old = old_guard::QueryRewriteCoverageMap::build(&p_old, &alts_old);
        let (alt_hits_old, _) = if !alts_old.is_empty() {
            run_alternates_for_query(&qps_index, &alts_old, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };
        let mut t_old = old_guard::RevBGuardTelemetry::default();
        let out_old = if trig_t4 && !alt_hits_old.is_empty() {
            old_guard::merge_m1_lock_top_p_rev_b(
                &l0_hits,
                &alt_hits_old,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                &p_old,
                &cmap_old,
                old_guard::RevBGuardMode::StrictRevB,
                old_guard::OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut t_old,
            )
        } else {
            l0_hits.iter().map(|x| x.0).collect()
        };

        let p_new = new_guard::analyze_query_protection(q);
        let alts_new = new_guard::gen_a123_combined_rev_b(q, union_lex);
        let cmap_new = new_guard::QueryRewriteCoverageMap::build(&p_new, &alts_new);
        let (alt_hits_new, _) = if !alts_new.is_empty() {
            run_alternates_for_query(&qps_index, &alts_new, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };
        let mut t_new_n = new_guard::RevBGuardTelemetry::default();
        let out_new_naive = if trig_t4 && !alt_hits_new.is_empty() {
            new_guard::merge_m1_lock_top_p_rev_b(
                &l0_hits,
                &alt_hits_new,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                &p_new,
                &cmap_new,
                new_guard::RevBGuardMode::StrictRevB,
                new_guard::OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut t_new_n,
            )
        } else {
            l0_hits.iter().map(|x| x.0).collect()
        };

        let plan_new = FastQueryGuardPlan::compile(
            &guard_idx,
            &p_new,
            &cmap_new,
            new_guard::RevBGuardMode::StrictRevB,
        );
        let mut t_new_f = new_guard::RevBGuardTelemetry::default();
        let out_new_fast = if trig_t4 && !alt_hits_new.is_empty() {
            merge_m1_indexed_bounded_lazy(
                &guard_idx,
                &l0_hits,
                &alt_hits_new,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                TOP_K,
                &plan_new,
                new_guard::RevBGuardMode::StrictRevB,
                new_guard::OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut t_new_f,
            )
        } else {
            l0_hits.iter().map(|x| x.0).collect()
        };

        if out_new_naive != out_new_fast {
            parity_mis += 1;
        }

        let old_comps: Vec<Vec<String>> = p_old
            .compound_spans
            .iter()
            .map(|s| s.tokens.clone())
            .collect();
        let new_comps: Vec<Vec<String>> = p_new
            .compound_spans
            .iter()
            .map(|s| s.tokens.clone())
            .collect();
        if old_comps != new_comps
            || p_old.non_bio_protected_tokens != p_new.non_bio_protected_tokens
            || out_old != out_new_fast
        {
            diffs.push(IntentionalGuardDiffItem {
                scope: suite_name.to_string(),
                query_id: id.clone(),
                query_text: q.clone(),
                old_revb_compounds: old_comps,
                new_revc_compounds: new_comps,
                old_revb_prot_tokens: p_old.non_bio_protected_tokens.clone(),
                new_revc_prot_tokens: p_new.non_bio_protected_tokens.clone(),
                alternates_differ: alts_old != alts_new,
                merged_top100_differs: out_old != out_new_fast,
            });
        }

        let old_in10 = out_old.iter().take(10).any(|&d| d == idx as u64);
        let new_in10 = out_new_fast.iter().take(10).any(|&d| d == idx as u64);
        if *exp_admit {
            if old_in10 {
                old_pos += 1;
            }
            if new_in10 {
                new_pos += 1;
            }
        } else {
            if !l0_has && old_in10 {
                old_unauth += 1;
            }
            if !l0_has && new_in10 {
                new_unauth += 1;
            }
        }
    }

    Ok(ExistingSuiteRegression {
        suite_name: suite_name.to_string(),
        total_cases: items.len(),
        revc_fast_vs_naive_parity_mismatches: parity_mis,
        old_revb_unauthorized_beyond_l0: old_unauth,
        new_revc_t4_unauthorized_beyond_l0: new_unauth,
        old_revb_positive_retrieved: old_pos,
        new_revc_t4_positive_retrieved: new_pos,
        intentional_profile_diffs: diffs,
    })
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
        "rev_c",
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
                if !(ext == "md" || ext == "txt" || (include_rs && ext == "rs")) {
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
    let mut seen_hashes: HashSet<(usize, u64)> = HashSet::new();
    let mut docs = Vec::new();
    for p in paths {
        let Ok(bytes) = fs::read(&p) else { continue };
        let text = String::from_utf8_lossy(&bytes).into_owned();
        if (text.len() as u64) < min_bytes
            || (text.len() as u64) > max_bytes
            || text.bytes().filter(|&b| b == b'\n').count() > 60_000
        {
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

fn real_doc_revc_check(
    label: &str,
    docs: &[(String, String)],
    queries: &[&str],
) -> Result<RealDocRevCCheck> {
    let n_docs = docs.len();
    let total_raw_bytes: usize = docs.iter().map(|(t, b)| t.len() + b.len()).sum();
    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
    for (idx, (t, b)) in docs.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &[t.as_str(), b.as_str()],
        })?;
    }
    let qps_index = builder.build()?;
    let guard_idx = FastDocGuardIndex::build(docs);
    let ds_lex = build_corpus_lexicon_from_docs(docs);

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

    let mut scratch = SearchScratch::with_document_capacity(n_docs, MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(TOP_K);
    let mut naive_lats = Vec::with_capacity(queries.len());
    let mut lazy100_lats = Vec::with_capacity(queries.len());
    let mut mis_e = 0usize;
    let mut mis_l100 = 0usize;
    let mut mis_l10 = 0usize;
    let mut fb_queries = 0usize;
    let mut fb_calls = 0usize;
    let mut checked_cands = 0usize;
    let mut diffs = Vec::new();

    for (qi, &q) in queries.iter().enumerate() {
        let l0_hits = run_literal_query(
            &qps_index,
            &tokenize_literal_tokens(q),
            &mut scratch,
            &mut hits_buf,
        )?;

        let p_old = old_guard::analyze_query_protection(q);
        let alts_old = old_guard::gen_a123_combined_rev_b(q, &ds_lex);
        let cmap_old = old_guard::QueryRewriteCoverageMap::build(&p_old, &alts_old);
        let (alt_hits_old, _) = if !alts_old.is_empty() {
            run_alternates_for_query(&qps_index, &alts_old, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };
        let mut tel_old = old_guard::RevBGuardTelemetry::default();
        let out_old = old_guard::merge_m1_lock_top_p_rev_b(
            &l0_hits,
            &alt_hits_old,
            FROZEN_K_LOCK,
            FROZEN_SCALE,
            &p_old,
            &cmap_old,
            old_guard::RevBGuardMode::StrictRevB,
            old_guard::OrigCovMode::RewriteCredit,
            |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            &mut tel_old,
        );

        let p_new = new_guard::analyze_query_protection(q);
        let alts_new = new_guard::gen_a123_combined_rev_b(q, &ds_lex);
        let cmap_new = new_guard::QueryRewriteCoverageMap::build(&p_new, &alts_new);
        let (alt_hits_new, _) = if !alts_new.is_empty() {
            run_alternates_for_query(&qps_index, &alts_new, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };

        let mut tel_n = new_guard::RevBGuardTelemetry::default();
        let tn = Instant::now();
        let out_naive = new_guard::merge_m1_lock_top_p_rev_b(
            &l0_hits,
            &alt_hits_new,
            FROZEN_K_LOCK,
            FROZEN_SCALE,
            &p_new,
            &cmap_new,
            new_guard::RevBGuardMode::StrictRevB,
            new_guard::OrigCovMode::RewriteCredit,
            |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            &mut tel_n,
        );
        naive_lats.push(tn.elapsed().as_secs_f64() * 1e6);

        let plan = FastQueryGuardPlan::compile(
            &guard_idx,
            &p_new,
            &cmap_new,
            new_guard::RevBGuardMode::StrictRevB,
        );
        let mut tel_e = new_guard::RevBGuardTelemetry::default();
        let out_e = merge_m1_indexed_eager(
            &guard_idx,
            &l0_hits,
            &alt_hits_new,
            FROZEN_K_LOCK,
            FROZEN_SCALE,
            &plan,
            new_guard::RevBGuardMode::StrictRevB,
            new_guard::OrigCovMode::RewriteCredit,
            |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            &mut tel_e,
        );

        let mut tel_l100 = new_guard::RevBGuardTelemetry::default();
        let mut q_fb = 0usize;
        let tl = Instant::now();
        let plan_l = FastQueryGuardPlan::compile(
            &guard_idx,
            &p_new,
            &cmap_new,
            new_guard::RevBGuardMode::StrictRevB,
        );
        let out_l100 = merge_m1_indexed_bounded_lazy(
            &guard_idx,
            &l0_hits,
            &alt_hits_new,
            FROZEN_K_LOCK,
            FROZEN_SCALE,
            TOP_K,
            &plan_l,
            new_guard::RevBGuardMode::StrictRevB,
            new_guard::OrigCovMode::RewriteCredit,
            |d| {
                q_fb += 1;
                (docs[d as usize].0.as_str(), docs[d as usize].1.as_str())
            },
            &mut tel_l100,
        );
        lazy100_lats.push(tl.elapsed().as_secs_f64() * 1e6);
        checked_cands += tel_l100.alt_candidates_checked;
        fb_calls += q_fb;
        if q_fb > 0 {
            fb_queries += 1;
        }

        let mut tel_l10 = new_guard::RevBGuardTelemetry::default();
        let out_l10 = merge_m1_indexed_bounded_lazy(
            &guard_idx,
            &l0_hits,
            &alt_hits_new,
            FROZEN_K_LOCK,
            FROZEN_SCALE,
            10,
            &plan_l,
            new_guard::RevBGuardMode::StrictRevB,
            new_guard::OrigCovMode::RewriteCredit,
            |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            &mut tel_l10,
        );

        if out_e != out_naive {
            mis_e += 1;
        }
        if out_l100 != out_naive {
            mis_l100 += 1;
        }
        if out_l10.as_slice() != &out_naive[..out_naive.len().min(10)] {
            mis_l10 += 1;
        }

        let old_comps: Vec<Vec<String>> = p_old
            .compound_spans
            .iter()
            .map(|s| s.tokens.clone())
            .collect();
        let new_comps: Vec<Vec<String>> = p_new
            .compound_spans
            .iter()
            .map(|s| s.tokens.clone())
            .collect();
        if old_comps != new_comps
            || p_old.non_bio_protected_tokens != p_new.non_bio_protected_tokens
            || out_old != out_l100
        {
            diffs.push(IntentionalGuardDiffItem {
                scope: label.to_string(),
                query_id: format!("q{:02}", qi),
                query_text: q.to_string(),
                old_revb_compounds: old_comps,
                new_revc_compounds: new_comps,
                old_revb_prot_tokens: p_old.non_bio_protected_tokens.clone(),
                new_revc_prot_tokens: p_new.non_bio_protected_tokens.clone(),
                alternates_differ: alts_old != alts_new,
                merged_top100_differs: out_old != out_l100,
            });
        }
    }

    let sn = summarize_lat(&naive_lats);
    let sl = summarize_lat(&lazy100_lats);
    Ok(RealDocRevCCheck {
        corpus_label: label.to_string(),
        n_docs,
        raw_mb: total_raw_bytes as f64 / (1024.0 * 1024.0),
        vocab_size: guard_idx.vocab.len(),
        guard_ram_mb: (vocab_bytes + csr_bytes) as f64 / (1024.0 * 1024.0),
        queries: queries.len(),
        revc_fast_vs_naive_eager_mismatches: mis_e,
        revc_fast_vs_naive_lazy100_mismatches: mis_l100,
        revc_fast_vs_naive_lazy10_mismatches: mis_l10,
        revc_speedup_median: sn.median_us / sl.median_us.max(0.1),
        revc_speedup_p99: sn.p99_us / sl.p99_us.max(0.1),
        revc_stage3_naive_lat: sn,
        revc_stage3_lazy100_lat: sl,
        revc_fallback_queries: fb_queries,
        revc_fallback_calls: fb_calls,
        revc_checked_cands: checked_cands,
        revc_fallback_rate_pct: (fb_calls as f64 / checked_cands.max(1) as f64) * 100.0,
        intentional_revb_vs_revc_diffs: diffs,
    })
}

fn real_audit_queries() -> Vec<&'static str> {
    vec![
        "how does shard compaction reclaim memory during heavy ingest",
        "why did retrieval latency spike on long scientific abstracts",
        "how are BM25F field weights normalized across title and body",
        "what causes posting list decoding overhead in lexical search",
        "how does deterministic ranking handle equal score tie breaking",
        "how does bounded lazy merge reduce candidate guard evaluations",
        "how does query scaffolding removal expose missed relevant documents",
        "what metrics track non positive contamination pulls at top ten",
        "how are epoch checkpoints sealed in the append only ledger",
        "what happens when worker threads stall during journal flush",
        "inspect BM25F scoring inside phoenix-lexical-qps engine",
        "verify ranking parity for QPS V2.01 incumbent baseline",
        "where is search_groups_into called in phoenix-native crates",
        "check checkpoint weights for ff-lfm3-09 dual depth encoder",
        "how does phoenix-runtime schedule worker arena allocation",
        "compare RevB_Strict_OrigCov_RewriteCredit against BioConsistentScoped mode",
        "audit extract_orig_protected_tokens for bare numeric collisions",
        "trace merge_m1_lock_top_p_rev_b tie breaking on equal scores",
        "when does MAXIMUM_QUERY_GROUPS truncate long paragraph queries",
        "check Cargo.toml workspace dependencies for phoenix-lexical-qps",
        "where is doc_covers_protected_rev_b invoked during candidate merge",
        "how does qps_tokenize_with_protection classify kebab-case compounds",
        "benchmark FastDocGuardIndex memory layout in qps_it3_eval",
        "inspect streaming_field_has_contiguous_span fallback latency on 25-page logs",
        "check FROZEN_TRIGGER_L0_TOP1_LT constant 30.522 across corpora",
        "verify SHA-256 hashes in FROZEN_CANDIDATE_REVB_MANIFEST.json",
        "inspect kammi-ledger epoch sealing inside program-infrastructure",
        "how does northstar-auction-parity validate deterministic replay",
        "check --release --offline cargo build flags with CARGO_TARGET_DIR",
        "audit NAMED_DISEASE_TOKENS scoping for covid-19 and sars-cov-2",
        "does background compaction supersede checkpoint-seal-v3 during flush",
        "inspect shard-worker-01 replay latency and memory usage",
        "check policy-v2-gate admission rules for candidate merge",
        "verify bonsai-lfm3-09 checkpoint weights on RTX GPU",
        "which workers ran out of memory during dense posting compaction",
        "how quickly can coordinator spin up replica search shards",
        "when should test harness tear down ephemeral sandboxes",
        "did the query router fall back to literal scoring on timeout",
        "where did release pipeline check in manifest hashes",
        "which ingestion pipelines shut down cleanly after drain",
    ]
}

fn main() -> Result<()> {
    let root = PathBuf::from(r"c:\code land\clean-rust");
    let it0_artifacts = root.join(r"experiments\phoenix-contextual-retrieval-00\artifacts");
    let it2_dir = root.join(r"experiments\phoenix-contextual-retrieval-02");
    let it3_dir = root.join(r"experiments\phoenix-contextual-retrieval-03");
    let revc_dir = it3_dir.join("rev_c");

    let lexicon = CorpusLexicon::from_json_path(&it2_dir.join(r"cache\corpus_lexicon.json"))
        .context("load BEIR DEV lexicon")?;
    let union_lex = build_union_lexicon(&lexicon);
    let dev_cohort: DevCohortFile = serde_json::from_reader(BufReader::new(File::open(
        it0_artifacts.join("dev_queries_and_qrels.json"),
    )?))?;

    // 1. Dedicated 20-case RevC Compound-Identifier Repair Regression Suite
    eprintln!("=== 1. RevC 20-Case Compound-Identifier Repair Regression Suite ===");
    let (r20_pass, r20_par_mis, r20_old_fails, r20_details) =
        run_20case_revc_repair_suite(&union_lex);
    eprintln!(
        "  RevC 20-case suite: pass={}/20, fast_vs_naive_parity_mis={}, old_RevB_failures={}/20",
        r20_pass, r20_par_mis, r20_old_fails
    );
    for c in &r20_details {
        if !c.revc_matches_expected || !c.revc_parity_ok {
            eprintln!(
                "  [UNEXPECTED] {}: old={} new_f={} exp={}",
                c.id, c.old_revb_admits, c.new_revc_fast_admits, c.expected_admit
            );
        }
    }

    // 2. Existing sealed 48-case It3 suite & legacy 36-case It0 suite (read-only)
    eprintln!("\n=== 2. Existing Safety Suite Regressions (Read-Only) ===");
    let mut it3_items = Vec::new();
    for line in BufReader::new(File::open(it3_dir.join("phoenix_it3_safety_suite.jsonl"))?).lines()
    {
        let l = line?;
        if !l.trim().is_empty() {
            let c: It3SafetyCase = serde_json::from_str(&l)?;
            it3_items.push((c.id, c.query, c.target_doc, c.expected_admit));
        }
    }
    let reg48 = run_existing_suite_regression("sealed_48case_it3_suite", &it3_items, &union_lex)?;
    eprintln!(
        "  Sealed 48-case It3: parity_mis={}, unauth(old={}, revc_t4={}), pos(old={}, revc_t4={}), intentional_diffs={}",
        reg48.revc_fast_vs_naive_parity_mismatches,
        reg48.old_revb_unauthorized_beyond_l0,
        reg48.new_revc_t4_unauthorized_beyond_l0,
        reg48.old_revb_positive_retrieved,
        reg48.new_revc_t4_positive_retrieved,
        reg48.intentional_profile_diffs.len()
    );
    for d in &reg48.intentional_profile_diffs {
        eprintln!(
            "    [INTENTIONAL DIFF] {} | old_comp={:?} -> new_comp={:?} | merged_diff={}",
            d.query_id, d.old_revb_compounds, d.new_revc_compounds, d.merged_top100_differs
        );
    }

    let mut it0_items = Vec::new();
    for line in BufReader::new(File::open(
        it0_artifacts.join("phoenix_dev_adversarial_suite.jsonl"),
    )?)
    .lines()
    {
        let l = line?;
        if !l.trim().is_empty() {
            let c: It0AdvCase = serde_json::from_str(&l)?;
            let exp_admit = c.expected_gate == "ALLOW" || c.expected_gate == "ALLOW_PHRASE_ROUTE";
            it0_items.push((c.id, c.query, c.target_doc, exp_admit));
        }
    }
    let reg36 = run_existing_suite_regression("legacy_36case_it0_suite", &it0_items, &union_lex)?;
    eprintln!(
        "  Legacy 36-case It0: parity_mis={}, unauth(old={}, revc_t4={}), pos(old={}, revc_t4={}), intentional_diffs={}",
        reg36.revc_fast_vs_naive_parity_mismatches,
        reg36.old_revb_unauthorized_beyond_l0,
        reg36.new_revc_t4_unauthorized_beyond_l0,
        reg36.old_revb_positive_retrieved,
        reg36.new_revc_t4_positive_retrieved,
        reg36.intentional_profile_diffs.len()
    );

    // 3. Full 10,363-Query BEIR DEVELOPMENT 2x2 Explanatory Ablation + Parity + Itemized Diffs
    eprintln!(
        "\n=== 3. Full 10,363-Query BEIR DEV 2x2 Attribution Ablation (T4/T8 x RevB/RevC) ==="
    );
    let ds_order = ["arguana", "quora", "trec-covid", "scidocs"];
    let mut cached_rows: Vec<CachedDevRow> = Vec::with_capacity(10_400);
    let mut parity_rows: Vec<ParityCorpusRow> = Vec::new();
    let mut dev_diffs: Vec<IntentionalGuardDiffItem> = Vec::new();
    let mut all_revc_parity_ok = true;

    for (ds_idx, ds_name) in ds_order.iter().enumerate() {
        let ds = &dev_cohort.datasets[*ds_name];
        let ds_lex = &lexicon.datasets[*ds_name];
        eprintln!("Indexing {} ({} queries)...", ds_name, ds.queries.len());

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
        let guard_idx_revc = FastDocGuardIndex::build(&docs_text);
        let guard_idx_old = qps_it3_eval::FastDocGuardIndex::build(&docs_text);
        let mut scratch =
            SearchScratch::with_document_capacity(docs_text.len(), MAXIMUM_QUERY_GROUPS);
        let mut hits_buf = Vec::with_capacity(TOP_K);

        let mut revc_naive_lats = Vec::with_capacity(ds.queries.len());
        let mut revc_lazy100_lats = Vec::with_capacity(ds.queries.len());
        let mut mis_e = 0usize;
        let mut mis_l100 = 0usize;
        let mut mis_l10 = 0usize;
        let mut prof_diff_cnt = 0usize;
        let mut merged_diff_cnt = 0usize;

        for (qidx, q) in ds.queries.iter().enumerate() {
            let t0 = Instant::now();
            let l0_hits = run_literal_query(
                &qps_index,
                &tokenize_literal_tokens(&q.text),
                &mut scratch,
                &mut hits_buf,
            )?;
            let l0_us = t0.elapsed().as_secs_f64() * 1e6;

            let orig_toks = literal_query_tokens_for_trigger(&q.text);
            let tfeats = compute_trigger_features(&orig_toks, &l0_hits, ds_lex, &guard_idx_revc);

            // Old RevB Guard path (frozen qps_it3_eval)
            let tg_old = Instant::now();
            let p_old = old_guard::analyze_query_protection(&q.text);
            let alts_old = old_guard::gen_a123_combined_rev_b(&q.text, ds_lex);
            let cmap_old = old_guard::QueryRewriteCoverageMap::build(&p_old, &alts_old);
            let gen_old_us = tg_old.elapsed().as_secs_f64() * 1e6;

            let ta_old = Instant::now();
            let (alt_hits_old, _) = if !alts_old.is_empty() {
                run_alternates_for_query(&qps_index, &alts_old, &mut scratch, &mut hits_buf)?
            } else {
                (Vec::new(), 0)
            };
            let alt_old_us = ta_old.elapsed().as_secs_f64() * 1e6;

            let ts_old = Instant::now();
            let plan_old = qps_it3_eval::FastQueryGuardPlan::compile(
                &guard_idx_old,
                &p_old,
                &cmap_old,
                old_guard::RevBGuardMode::StrictRevB,
            );
            let mut tel_old = old_guard::RevBGuardTelemetry::default();
            let merged_old = qps_it3_eval::merge_m1_indexed_bounded_lazy(
                &guard_idx_old,
                &l0_hits,
                &alt_hits_old,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                TOP_K,
                &plan_old,
                old_guard::RevBGuardMode::StrictRevB,
                old_guard::OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut tel_old,
            );
            let s3_old_us = ts_old.elapsed().as_secs_f64() * 1e6;

            // Repaired RevC Guard path (Naive + Eager + Lazy100 + Lazy10 parity verified)
            let tg_new = Instant::now();
            let p_new = new_guard::analyze_query_protection(&q.text);
            let alts_new = new_guard::gen_a123_combined_rev_b(&q.text, ds_lex);
            let cmap_new = new_guard::QueryRewriteCoverageMap::build(&p_new, &alts_new);
            let gen_new_us = tg_new.elapsed().as_secs_f64() * 1e6;

            let ta_new = Instant::now();
            let (alt_hits_new, _) = if alts_new == alts_old {
                (alt_hits_old.clone(), alts_new.len())
            } else if !alts_new.is_empty() {
                run_alternates_for_query(&qps_index, &alts_new, &mut scratch, &mut hits_buf)?
            } else {
                (Vec::new(), 0)
            };
            let alt_new_us = if alts_new == alts_old {
                alt_old_us
            } else {
                ta_new.elapsed().as_secs_f64() * 1e6
            };

            let tn = Instant::now();
            let mut tel_n = new_guard::RevBGuardTelemetry::default();
            let out_new_naive = new_guard::merge_m1_lock_top_p_rev_b(
                &l0_hits,
                &alt_hits_new,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                &p_new,
                &cmap_new,
                new_guard::RevBGuardMode::StrictRevB,
                new_guard::OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut tel_n,
            );
            revc_naive_lats.push(tn.elapsed().as_secs_f64() * 1e6);

            let plan_e = FastQueryGuardPlan::compile(
                &guard_idx_revc,
                &p_new,
                &cmap_new,
                new_guard::RevBGuardMode::StrictRevB,
            );
            let mut tel_e = new_guard::RevBGuardTelemetry::default();
            let out_new_eager = merge_m1_indexed_eager(
                &guard_idx_revc,
                &l0_hits,
                &alt_hits_new,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                &plan_e,
                new_guard::RevBGuardMode::StrictRevB,
                new_guard::OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut tel_e,
            );

            let tl = Instant::now();
            let plan_l = FastQueryGuardPlan::compile(
                &guard_idx_revc,
                &p_new,
                &cmap_new,
                new_guard::RevBGuardMode::StrictRevB,
            );
            let mut tel_l100 = new_guard::RevBGuardTelemetry::default();
            let merged_new = merge_m1_indexed_bounded_lazy(
                &guard_idx_revc,
                &l0_hits,
                &alt_hits_new,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                TOP_K,
                &plan_l,
                new_guard::RevBGuardMode::StrictRevB,
                new_guard::OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut tel_l100,
            );
            let s3_new_us = tl.elapsed().as_secs_f64() * 1e6;
            revc_lazy100_lats.push(s3_new_us);

            let mut tel_l10 = new_guard::RevBGuardTelemetry::default();
            let out_new_l10 = merge_m1_indexed_bounded_lazy(
                &guard_idx_revc,
                &l0_hits,
                &alt_hits_new,
                FROZEN_K_LOCK,
                FROZEN_SCALE,
                10,
                &plan_l,
                new_guard::RevBGuardMode::StrictRevB,
                new_guard::OrigCovMode::RewriteCredit,
                |d| {
                    (
                        docs_text[d as usize].0.as_str(),
                        docs_text[d as usize].1.as_str(),
                    )
                },
                &mut tel_l10,
            );

            if out_new_eager != out_new_naive {
                mis_e += 1;
            }
            if merged_new != out_new_naive {
                mis_l100 += 1;
            }
            if out_new_l10.as_slice() != &out_new_naive[..out_new_naive.len().min(10)] {
                mis_l10 += 1;
            }

            let old_comps: Vec<Vec<String>> = p_old
                .compound_spans
                .iter()
                .map(|s| s.tokens.clone())
                .collect();
            let new_comps: Vec<Vec<String>> = p_new
                .compound_spans
                .iter()
                .map(|s| s.tokens.clone())
                .collect();
            let prof_changed = old_comps != new_comps
                || p_old.non_bio_protected_tokens != p_new.non_bio_protected_tokens
                || alts_old != alts_new;
            let merged_changed = merged_old != merged_new;
            if prof_changed || merged_changed {
                if prof_changed {
                    prof_diff_cnt += 1;
                }
                if merged_changed {
                    merged_diff_cnt += 1;
                }
                dev_diffs.push(IntentionalGuardDiffItem {
                    scope: (*ds_name).to_string(),
                    query_id: format!("q{}", qidx),
                    query_text: q.text.chars().take(160).collect(),
                    old_revb_compounds: old_comps,
                    new_revc_compounds: new_comps,
                    old_revb_prot_tokens: p_old.non_bio_protected_tokens.clone(),
                    new_revc_prot_tokens: p_new.non_bio_protected_tokens.clone(),
                    alternates_differ: alts_old != alts_new,
                    merged_top100_differs: merged_changed,
                });
            }

            let rel: HashSet<u64> = q
                .relevant_docs
                .iter()
                .filter(|(_, &score)| score > 0)
                .filter_map(|(k, _)| doc_id_map.get(k).copied())
                .collect();
            let l0_ids: Vec<u64> = l0_hits.iter().map(|x| x.0).collect();
            let mut l0_rel10 = HashSet::new();
            let mut l0_qnp10 = HashSet::new();
            let mut l0_rel100 = HashSet::new();
            let mut l0_qnp100 = HashSet::new();
            for (i, &d) in l0_ids.iter().take(100).enumerate() {
                if rel.contains(&d) {
                    l0_rel100.insert(d);
                    if i < 10 {
                        l0_rel10.insert(d);
                    }
                } else {
                    l0_qnp100.insert(d);
                    if i < 10 {
                        l0_qnp10.insert(d);
                    }
                }
            }

            cached_rows.push(CachedDevRow {
                dataset_idx: ds_idx,
                relevant_docs: rel,
                l0_doc_ids: l0_ids,
                l0_rel10,
                l0_qnp10,
                l0_rel100,
                l0_qnp100,
                merged_old_revb: merged_old,
                merged_new_revc: merged_new,
                tfeats,
                l0_us,
                gen_old_us,
                alt_old_us,
                s3_old_us,
                gen_new_us,
                alt_new_us,
                s3_new_us,
            });
        }

        if mis_e > 0 || mis_l100 > 0 || mis_l10 > 0 {
            all_revc_parity_ok = false;
        }
        let sn = summarize_lat(&revc_naive_lats);
        let sl = summarize_lat(&revc_lazy100_lats);
        eprintln!(
            "  {:10}: RevC parity mis e={} l100={} l10={} | Stage3 med {:.1}us -> {:.1}us ({:.1}x) | intentional RevB->RevC diffs: prof={} merged={}",
            ds_name,
            mis_e,
            mis_l100,
            mis_l10,
            sn.median_us,
            sl.median_us,
            sn.median_us / sl.median_us.max(0.1),
            prof_diff_cnt,
            merged_diff_cnt
        );
        parity_rows.push(ParityCorpusRow {
            corpus: (*ds_name).to_string(),
            queries: ds.queries.len(),
            revc_fast_vs_naive_eager_mismatches: mis_e,
            revc_fast_vs_naive_lazy100_mismatches: mis_l100,
            revc_fast_vs_naive_lazy10_mismatches: mis_l10,
            revc_speedup_median: sn.median_us / sl.median_us.max(0.1),
            revc_speedup_p99: sn.p99_us / sl.p99_us.max(0.1),
            revc_stage3_naive_lat: sn,
            revc_stage3_lazy100_lat: sl,
            intentional_revb_vs_revc_profile_diffs: prof_diff_cnt,
            intentional_revb_vs_revc_merged_diffs: merged_diff_cnt,
        });
    }

    let t8_policy = TriggerPolicy::CompositeIdfCovOrMargin {
        tau_cov: 0.85,
        tau_margin: 1.45,
    };
    let arms = vec![
        evaluate_arm(
            &ds_order,
            &cached_rows,
            "L0_literal",
            "None",
            "Incumbent_QPS_V2.01",
            None,
            false,
        ),
        evaluate_arm(
            &ds_order,
            &cached_rows,
            "T0_Ref_RevB_Raw30.522",
            "RawScoreLt(30.522)",
            "Existing_RevB",
            Some(TriggerPolicy::RawScoreLt(FROZEN_TRIGGER_L0_TOP1_LT)),
            false,
        ),
        evaluate_arm(
            &ds_order,
            &cached_rows,
            "A1_T4_ExistingRevB",
            "T4_Top1IdfCovLt(0.85)",
            "Existing_RevB",
            Some(REVC_PRIMARY_TRIGGER),
            false,
        ),
        evaluate_arm(
            &ds_order,
            &cached_rows,
            "A2_T4_RepairedRevC_PRIMARY",
            "T4_Top1IdfCovLt(0.85)",
            "Repaired_RevC",
            Some(REVC_PRIMARY_TRIGGER),
            true,
        ),
        evaluate_arm(
            &ds_order,
            &cached_rows,
            "A3_T8_ExistingRevB_FROZEN_T8",
            "T8_IdfCovLt(0.85)_Or_RatioLt(1.45)",
            "Existing_RevB",
            Some(t8_policy),
            false,
        ),
        evaluate_arm(
            &ds_order,
            &cached_rows,
            "A4_T8_RepairedRevC",
            "T8_IdfCovLt(0.85)_Or_RatioLt(1.45)",
            "Repaired_RevC",
            Some(t8_policy),
            true,
        ),
    ];

    eprintln!("\n=== 2x2 ATTRIBUTION SUMMARY (ALL 10,363 BEIR DEV QUERIES) ===");
    for a in &arms {
        let pm = &a.pooled_micro;
        let nq = &a.non_quora_combined;
        eprintln!(
            "  {:28} | trig={:5.1}% | net@10={:+4} (rec={:3},disp={:2}) qnp10={:4} | net@100={:+4} | NQ net10={:+2} net100={:+3} | med={:7.1}us p99={:7.1}us",
            a.arm_name,
            pm.trigger_rate * 100.0,
            pm.net_gain_at_10,
            pm.recovered_rel_at_10,
            pm.displaced_l0_at_10,
            pm.qnp_pulls_at_10,
            pm.net_gain_at_100,
            nq.net_gain_at_10,
            nq.net_gain_at_100,
            pm.amortized_total_lat.median_us,
            pm.amortized_total_lat.p99_us
        );
    }

    // 4. Real Phoenix/Bonsai Multi-Page Records RevC Verification
    eprintln!("\n=== 4. Real Phoenix/Bonsai Multi-Page Records RevC Verification ===");
    let rqueries = real_audit_queries();
    let r1_docs = collect_real_phoenix_docs(&root, false, 4_096, 262_144)?;
    let r1_check =
        real_doc_revc_check("R1_Real_Phoenix_Bonsai_Prose_4_256KB", &r1_docs, &rqueries)?;
    eprintln!(
        "  R1 ({} docs, {:.2} MB, vocab={}): parity_mis e={} l100={} l10={} | Stage3 med {:.1}us -> {:.1}us ({:.1}x) p99 {:.1}us -> {:.1}us ({:.1}x) | fb={}/{} ({:.2}%) | RevB->RevC diffs={}",
        r1_check.n_docs,
        r1_check.raw_mb,
        r1_check.vocab_size,
        r1_check.revc_fast_vs_naive_eager_mismatches,
        r1_check.revc_fast_vs_naive_lazy100_mismatches,
        r1_check.revc_fast_vs_naive_lazy10_mismatches,
        r1_check.revc_stage3_naive_lat.median_us,
        r1_check.revc_stage3_lazy100_lat.median_us,
        r1_check.revc_speedup_median,
        r1_check.revc_stage3_naive_lat.p99_us,
        r1_check.revc_stage3_lazy100_lat.p99_us,
        r1_check.revc_speedup_p99,
        r1_check.revc_fallback_calls,
        r1_check.revc_checked_cands,
        r1_check.revc_fallback_rate_pct,
        r1_check.intentional_revb_vs_revc_diffs.len()
    );
    for d in &r1_check.intentional_revb_vs_revc_diffs {
        eprintln!(
            "    [R1 INTENTIONAL DIFF] {} | old_comp={:?} -> new_comp={:?} | merged_diff={} | {}",
            d.query_id,
            d.old_revb_compounds,
            d.new_revc_compounds,
            d.merged_top100_differs,
            d.query_text
        );
    }

    let r2_docs = collect_real_phoenix_docs(&root, true, 8_192, 262_144)?;
    let r2_check = real_doc_revc_check(
        "R2_Real_Phoenix_Bonsai_Prose_Rust_8_256KB",
        &r2_docs,
        &rqueries,
    )?;
    eprintln!(
        "  R2 ({} docs, {:.2} MB, vocab={}): parity_mis e={} l100={} l10={} | Stage3 med {:.1}us -> {:.1}us ({:.1}x) p99 {:.1}us -> {:.1}us ({:.1}x) | fb={}/{} ({:.2}%) | RevB->RevC diffs={}",
        r2_check.n_docs,
        r2_check.raw_mb,
        r2_check.vocab_size,
        r2_check.revc_fast_vs_naive_eager_mismatches,
        r2_check.revc_fast_vs_naive_lazy100_mismatches,
        r2_check.revc_fast_vs_naive_lazy10_mismatches,
        r2_check.revc_stage3_naive_lat.median_us,
        r2_check.revc_stage3_lazy100_lat.median_us,
        r2_check.revc_speedup_median,
        r2_check.revc_stage3_naive_lat.p99_us,
        r2_check.revc_stage3_lazy100_lat.p99_us,
        r2_check.revc_speedup_p99,
        r2_check.revc_fallback_calls,
        r2_check.revc_checked_cands,
        r2_check.revc_fallback_rate_pct,
        r2_check.intentional_revb_vs_revc_diffs.len()
    );

    let report = It3RevCAblationReport {
        schema: "phoenix.contextual_retrieval_03.revc_dev_ablation/v1",
        candidate_id: "It3_RevC_FastLazy_StrictRevC_T4IdfCov085",
        primary_trigger_formula: "l0_len < 10 || top1_idf_cov < 0.85",
        primary_trigger_property: "Invariant to positive multiplicative BM25F score rescaling (s -> c*s); NOT claimed corpus-independent",
        total_beir_dev_queries: cached_rows.len(),
        all_10363_revc_fast_vs_naive_parity_ok: all_revc_parity_ok,
        beir_dev_parity_and_stage3: parity_rows,
        beir_dev_intentional_revb_vs_revc_diffs: dev_diffs,
        beir_dev_2x2_ablation_arms: arms,
        revc_20case_repair_suite_pass_count: r20_pass,
        revc_20case_repair_suite_parity_mismatches: r20_par_mis,
        revc_20case_repair_suite_old_revb_failures: r20_old_fails,
        revc_20case_repair_suite_details: r20_details,
        sealed_48case_it3_regression: reg48,
        legacy_36case_it0_regression: reg36,
        real_doc_r1_revc_check: r1_check,
        real_doc_r2_revc_check: r2_check,
    };

    let res_dir = revc_dir.join("results");
    fs::create_dir_all(&res_dir)?;
    let out_file = res_dir.join("it3_revc_dev_ablation.json");
    serde_json::to_writer_pretty(File::create(&out_file)?, &report)?;
    eprintln!(
        "\nWrote {} (all_10363_revc_parity_ok={})",
        out_file.display(),
        all_revc_parity_ok
    );
    Ok(())
}
