//! Single-Shot Pre-Registered HELD_OUT Confirmation Evaluator for Frozen
//! `It3_RevC_FastLazy_StrictRevC_T4IdfCov085`.
//!
//! Arms:
//! - Incumbent:  Unchanged QPS V2.01 (`L0_literal`)
//! - Primary:    Frozen `It3_RevC_FastLazy_StrictRevC_T4IdfCov085`
//!               (`A123_Combined_CPU`, `l0_len < 10 || top1_idf_cov < 0.85`,
//!                `M1_LockTopP(k_lock=8, scale=0.50)`, `FastDocGuardIndex + BoundedLazy`,
//!                repaired `rev_c_safety` + `OrigCovMode::RewriteCredit`)
//! - Diagnostic: Validated Iteration 2 `T0_Ref` (`l0_len < 10 || l0_top1 < 30.522`,
//!               existing `rev_b_safety`, fixed and non-selectable)
//!
//! Evaluates C1-C6 verbatim as preregistered, archives per-query predictions and full metrics,
//! and verifies frozen preregistration SHA-256 before running.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs::{self, File};
use std::io::{BufRead, BufReader, BufWriter, Write};
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, Context, Result};
use phoenix_lexical_qps::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use qps_alt_eval::{
    build_inflection_buckets, run_alternates_for_query, run_literal_query, tokenize_literal_tokens,
    CorpusLexicon, DatasetLexicon, FROZEN_K_LOCK, FROZEN_SCALE, FROZEN_TRIGGER_L0_TOP1_LT, TOP_K,
};
use qps_it3_eval::rev_b_safety as old_guard;
use qps_it3_revc::rev_c_safety as new_guard;
use qps_it3_revc::{
    compute_trigger_features, literal_query_tokens_for_trigger, merge_m1_indexed_bounded_lazy,
    merge_m1_indexed_eager, FastDocGuardIndex, FastQueryGuardPlan, TriggerPolicy,
    REVC_PRIMARY_TRIGGER,
};
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
struct HeldOutCohortFile {
    preregistration_sha256: String,
    datasets: HashMap<String, HeldOutDataset>,
}

#[derive(Debug, Deserialize)]
struct HeldOutDataset {
    corpus_path: String,
    corpus_records: usize,
    held_out_total_queries_in_partition: usize,
    held_out_judged_positive_queries: usize,
    held_out_positive_qrel_pairs: usize,
    queries: Vec<HeldOutQueryInput>,
}

#[derive(Debug, Deserialize)]
struct HeldOutQueryInput {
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
struct It3SafetyCase {
    #[allow(dead_code)]
    id: String,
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
struct LatencySummary {
    count: usize,
    median_us: f64,
    p95_us: f64,
    p99_us: f64,
    mean_us: f64,
}

#[derive(Clone, Debug, Default, Serialize)]
struct GuardTelemetryOut {
    queries_triggered: usize,
    queries_triggered_with_prot: usize,
    alt_candidates_checked: usize,
    alt_candidates_rejected_total: usize,
    alt_candidates_rejected_by_prot_id: usize,
    alt_candidates_rejected_by_orig_cov: usize,
    queries_with_guard_rejection: usize,
    streaming_fallback_queries: usize,
    streaming_fallback_calls: usize,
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
    amortized_total_lat: LatencySummary,
    guard_telemetry: GuardTelemetryOut,
}

#[derive(Clone, Debug, Default, Serialize)]
struct MacroSummary {
    corpora_count: usize,
    mean_trigger_rate: f64,
    macro_hit_at_10: f64,
    macro_recall_at_10: f64,
    macro_recall_at_32: f64,
    macro_recall_at_100: f64,
    macro_mrr_at_10: f64,
    macro_net_gain_at_10_per_corpus: f64,
    macro_net_gain_at_100_per_corpus: f64,
}

#[derive(Debug, Serialize)]
struct ArmReport {
    arm_name: String,
    role: &'static str,
    pooled_micro: SliceEvalStats,
    non_quora_combined: SliceEvalStats,
    quora_only: SliceEvalStats,
    macro_across_4_corpora: MacroSummary,
    per_corpus: Vec<SliceEvalStats>,
}

#[derive(Debug, Serialize)]
struct CorpusStage3AndParity {
    corpus: String,
    total_partition_queries: usize,
    judged_positive_queries: usize,
    positive_qrel_pairs: usize,
    revc_triggered_queries: usize,
    revc_stage3_applicable: bool,
    revc_stage3_status: String,
    revc_fast_vs_naive_eager_mismatches: usize,
    revc_fast_vs_naive_lazy100_mismatches: usize,
    revc_fast_vs_naive_lazy10_mismatches: usize,
    revc_stage3_naive_triggered_lat: Option<LatencySummary>,
    revc_stage3_lazy100_triggered_lat: Option<LatencySummary>,
    revc_stage3_lazy10_triggered_lat: Option<LatencySummary>,
    revc_stage3_lazy100_median_under_100us: Option<bool>,
    revc_stage3_speedup_median: Option<f64>,
    revc_stage3_speedup_p99: Option<f64>,
}

#[derive(Debug, Serialize)]
struct PinnedSafetyC6Receipt {
    revc_20case_pass: usize,
    revc_20case_total: usize,
    revc_20case_parity_mismatches: usize,
    it3_48case_unauthorized_beyond_l0: usize,
    it3_48case_positive_retrieved: usize,
    it3_48case_positive_total: usize,
    it3_48case_parity_mismatches: usize,
    it0_36case_unauthorized_beyond_l0: usize,
    it0_36case_allow_retrieved: usize,
    it0_36case_allow_total: usize,
    it0_36case_parity_mismatches: usize,
    c6_pass: bool,
}

#[derive(Debug, Serialize)]
struct CriteriaEvaluation {
    c1_pooled_net_at_10_gt_0: bool,
    c1_value: isize,
    c2_pooled_net_at_100_gt_0: bool,
    c2_value: isize,
    c3_pooled_hit_at_10_delta_gt_0: bool,
    c3_value: f64,
    c4_non_quora_combined_net10_and_net100_non_negative: bool,
    c4_non_quora_net_at_10: isize,
    c4_non_quora_net_at_100: isize,
    c5_zero_parity_mismatches_and_stage3_lazy100_med_lt_100us: bool,
    c5_total_parity_mismatches: usize,
    c5_max_triggered_corpus_stage3_lazy100_median_us: f64,
    c6_zero_pinned_safety_regressions: bool,
    all_six_preregistered_criteria_passed: bool,
}

#[derive(Debug, Serialize)]
struct PredictionRecord {
    dataset: String,
    query_id: String,
    l0_len: usize,
    l0_top1: f32,
    top1_idf_cov: f32,
    triggered_revc: bool,
    triggered_t0_diag: bool,
    l0_top10: Vec<String>,
    revc_top10: Vec<String>,
    t0_diag_top10: Vec<String>,
    l0_rel_at_10: usize,
    revc_rel_at_10: usize,
    revc_qnp_at_10: usize,
    l0_rel_at_100: usize,
    revc_rel_at_100: usize,
}

#[derive(Debug, Serialize)]
struct HeldOutConfirmationReport {
    schema: &'static str,
    candidate_id: &'static str,
    preregistration_sha256: String,
    partition_evaluated: &'static str,
    beir_heldout_population_status: &'static str,
    total_heldout_judged_queries: usize,
    criteria: CriteriaEvaluation,
    arms: Vec<ArmReport>,
    stage3_and_parity_by_corpus: Vec<CorpusStage3AndParity>,
    pinned_safety_c6: PinnedSafetyC6Receipt,
    corpus_index_build_summary: BTreeMap<String, serde_json::Value>,
}

fn summarize_lat(vals: &[f64]) -> LatencySummary {
    if vals.is_empty() {
        return LatencySummary::default();
    }
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    let pct = |p: f64| -> f64 {
        let idx = ((n as f64 - 1.0) * p).round().clamp(0.0, (n - 1) as f64) as usize;
        s[idx]
    };
    LatencySummary {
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

fn verify_c6_pinned_safety(
    it0_artifacts: &Path,
    it3_dir: &Path,
    union_lex: &DatasetLexicon,
) -> Result<PinnedSafetyC6Receipt> {
    // 1. Pinned 20-case RevC repair suite
    let specs: Vec<(&str, &str, bool, bool)> = vec![
        (
            "Does background compaction supersede checkpoint-seal-v3?",
            "Module checkpoint-init-v3 verified seal integrity during compaction.",
            false,
            true,
        ),
        (
            "Does background compaction supersede checkpoint-seal-v3?",
            "Background compaction runs on other-module-v3 without checkpointing.",
            false,
            true,
        ),
        (
            "Inspect shard-worker-01 replay latency.",
            "Node shard-backup-01 restarted worker threads during replay latency check.",
            false,
            true,
        ),
        (
            "Audit release-bundle-v2 manifest signature.",
            "Release script verified bundle metadata on archive-v2 manifest.",
            false,
            true,
        ),
        (
            "Check policy-v2-gate admission rules.",
            "Policy router applied v2 admission gate rules across shards.",
            false,
            true,
        ),
        (
            "Verify bonsai-lfm3-09 checkpoint weights.",
            "Bonsai run 09 exported lfm3 encoder checkpoint weights.",
            false,
            true,
        ),
        (
            "Inspect epoch-ledger-2025 sealing delay.",
            "Ledger replay sealed epoch snapshot from 2025 delay log.",
            false,
            true,
        ),
        (
            "Benchmark kernel-abi-3 syscall overhead.",
            "Kernel syscall benchmark measured abi latency across 3 cores.",
            false,
            true,
        ),
        (
            "Why did checkpoint-seal-v3 run out of memory during compaction?",
            "Compaction invoked checkpoint_seal_v3 and exited with OOM.",
            true,
            true,
        ),
        (
            "Does background compaction supersede checkpoint-seal-v3?",
            "Compaction triggers checkpoint-seal-v3 before flush.",
            true,
            true,
        ),
        (
            "Why did shard-worker-01 shut down cleanly during replay?",
            "Daemon shard_worker_01 terminated cleanly after replay drain.",
            true,
            true,
        ),
        (
            "Did release-bundle-v2 fall back to baseline ranking?",
            "Pipeline release_bundle_v2 reverted to baseline ranking on timeout.",
            true,
            true,
        ),
        (
            "When does policy-v2-gate spin up worker pools?",
            "Coordinator launches worker pools for policy_v2_gate.",
            true,
            true,
        ),
        (
            "Verify ff-lfm3-09 checkpoint weights.",
            "Loaded ff_lfm3_09 checkpoint weights on RTX GPU.",
            true,
            true,
        ),
        (
            "How can I motivate my 6-year-old child to practice piano?",
            "Tips to help a 6 year old child practice piano daily.",
            true,
            false,
        ),
        (
            "Why do some people call 17-year-olds kids?",
            "Why adults refer to 17 year olds as kids.",
            true,
            false,
        ),
        (
            "Is a 10-minute-walk after dinner helpful?",
            "A brief 10 minute walk after dinner improves digestion.",
            true,
            false,
        ),
        (
            "Tips for 24-hour-a-day customer support.",
            "Running 24 hour customer support around the clock.",
            true,
            false,
        ),
        (
            "Results of phase-2-trial on outpatient cohort.",
            "Outpatient cohort results from phase 2 clinical trial.",
            true,
            false,
        ),
        (
            "Guide for stage-3-cancer recovery nutrition.",
            "Nutrition planning during stage 3 cancer recovery.",
            true,
            false,
        ),
    ];
    let docs20: Vec<(String, String)> = specs
        .iter()
        .map(|s| (String::new(), s.1.to_string()))
        .collect();
    let gidx20 = FastDocGuardIndex::build(&docs20);
    let mut r20_pass = 0usize;
    let mut r20_par_mis = 0usize;
    for (idx, (q, doc, exp_admit, exp_comp)) in specs.iter().enumerate() {
        let p = new_guard::analyze_query_protection(q);
        let alts = new_guard::gen_a123_combined_rev_b(q, union_lex);
        let cmap = new_guard::QueryRewriteCoverageMap::build(&p, &alts);
        let doc_toks = new_guard::tokenize_doc_fields("", doc);
        let naive_ok = new_guard::doc_covers_protected_rev_b(
            "",
            doc,
            &p,
            new_guard::RevBGuardMode::StrictRevB,
        ) && new_guard::doc_meets_orig_coverage_floor(
            &doc_toks,
            &cmap,
            new_guard::OrigCovMode::RewriteCredit,
        );
        let plan =
            FastQueryGuardPlan::compile(&gidx20, &p, &cmap, new_guard::RevBGuardMode::StrictRevB);
        let fast_ok = plan.doc_passes_prot(
            &gidx20,
            idx as u64,
            new_guard::RevBGuardMode::StrictRevB,
            &mut |d| (docs20[d as usize].0.as_str(), docs20[d as usize].1.as_str()),
        ) && plan.doc_passes_orig_cov(
            &gidx20,
            idx as u64,
            new_guard::OrigCovMode::RewriteCredit,
        );
        if naive_ok != fast_ok {
            r20_par_mis += 1;
        }
        if fast_ok == *exp_admit && (!p.compound_spans.is_empty()) == *exp_comp {
            r20_pass += 1;
        }
    }

    let run_indexed_suite =
        |items: &[(String, String, bool)]| -> Result<(usize, usize, usize, usize)> {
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
            for (idx, (_, doc, _)) in items.iter().enumerate() {
                builder.insert(DocumentInput {
                    external_id: idx as u64,
                    fields: &["", doc.as_str()],
                })?;
                docs_text.push((String::new(), doc.clone()));
            }
            let qps_idx = builder.build()?;
            let gidx = FastDocGuardIndex::build(&docs_text);
            let mut scratch =
                SearchScratch::with_document_capacity(items.len(), MAXIMUM_QUERY_GROUPS);
            let mut hits_buf = Vec::with_capacity(TOP_K);

            let mut unauth = 0usize;
            let mut pos_ret = 0usize;
            let mut pos_tot = 0usize;
            let mut par_mis = 0usize;

            for (idx, (q, _, exp_admit)) in items.iter().enumerate() {
                let l0_hits = run_literal_query(
                    &qps_idx,
                    &tokenize_literal_tokens(q),
                    &mut scratch,
                    &mut hits_buf,
                )?;
                let l0_has = l0_hits.iter().take(10).any(|&(d, _)| d == idx as u64);
                let tfeats = compute_trigger_features(
                    &literal_query_tokens_for_trigger(q),
                    &l0_hits,
                    union_lex,
                    &gidx,
                );
                let trig = REVC_PRIMARY_TRIGGER.should_trigger(&tfeats);

                let p = new_guard::analyze_query_protection(q);
                let alts = new_guard::gen_a123_combined_rev_b(q, union_lex);
                let cmap = new_guard::QueryRewriteCoverageMap::build(&p, &alts);
                let (alt_hits, _) = if trig && !alts.is_empty() {
                    run_alternates_for_query(&qps_idx, &alts, &mut scratch, &mut hits_buf)?
                } else {
                    (Vec::new(), 0)
                };
                let mut tn = new_guard::RevBGuardTelemetry::default();
                let out_naive = if trig && !alt_hits.is_empty() {
                    new_guard::merge_m1_lock_top_p_rev_b(
                        &l0_hits,
                        &alt_hits,
                        FROZEN_K_LOCK,
                        FROZEN_SCALE,
                        &p,
                        &cmap,
                        new_guard::RevBGuardMode::StrictRevB,
                        new_guard::OrigCovMode::RewriteCredit,
                        |d| {
                            (
                                docs_text[d as usize].0.as_str(),
                                docs_text[d as usize].1.as_str(),
                            )
                        },
                        &mut tn,
                    )
                } else {
                    l0_hits.iter().map(|x| x.0).collect()
                };
                let plan = FastQueryGuardPlan::compile(
                    &gidx,
                    &p,
                    &cmap,
                    new_guard::RevBGuardMode::StrictRevB,
                );
                let mut tf = new_guard::RevBGuardTelemetry::default();
                let out_fast = if trig && !alt_hits.is_empty() {
                    merge_m1_indexed_bounded_lazy(
                        &gidx,
                        &l0_hits,
                        &alt_hits,
                        FROZEN_K_LOCK,
                        FROZEN_SCALE,
                        TOP_K,
                        &plan,
                        new_guard::RevBGuardMode::StrictRevB,
                        new_guard::OrigCovMode::RewriteCredit,
                        |d| {
                            (
                                docs_text[d as usize].0.as_str(),
                                docs_text[d as usize].1.as_str(),
                            )
                        },
                        &mut tf,
                    )
                } else {
                    l0_hits.iter().map(|x| x.0).collect()
                };
                if out_naive != out_fast {
                    par_mis += 1;
                }
                let in10 = out_fast.iter().take(10).any(|&d| d == idx as u64);
                if *exp_admit {
                    pos_tot += 1;
                    if in10 {
                        pos_ret += 1;
                    }
                } else if !l0_has && in10 {
                    unauth += 1;
                }
            }
            Ok((unauth, pos_ret, pos_tot, par_mis))
        };

    // 2. Pinned 48-case It3 suite
    let mut it3_items = Vec::new();
    for line in BufReader::new(File::open(it3_dir.join("phoenix_it3_safety_suite.jsonl"))?).lines()
    {
        let l = line?;
        if !l.trim().is_empty() {
            let c: It3SafetyCase = serde_json::from_str(&l)?;
            it3_items.push((c.query, c.target_doc, c.expected_admit));
        }
    }
    let (u48, p48, pt48, m48) = run_indexed_suite(&it3_items)?;

    // 3. Pinned 36-case It0 suite
    let mut it0_items = Vec::new();
    for line in BufReader::new(File::open(
        it0_artifacts.join("phoenix_dev_adversarial_suite.jsonl"),
    )?)
    .lines()
    {
        let l = line?;
        if !l.trim().is_empty() {
            let c: It0AdvCase = serde_json::from_str(&l)?;
            let exp = c.expected_gate == "ALLOW" || c.expected_gate == "ALLOW_PHRASE_ROUTE";
            it0_items.push((c.query, c.target_doc, exp));
        }
    }
    let (u36, p36, pt36, m36) = run_indexed_suite(&it0_items)?;

    let c6_pass = r20_pass == 20
        && r20_par_mis == 0
        && u48 == 0
        && p48 == pt48
        && m48 == 0
        && u36 == 0
        && p36 == pt36
        && m36 == 0;

    Ok(PinnedSafetyC6Receipt {
        revc_20case_pass: r20_pass,
        revc_20case_total: specs.len(),
        revc_20case_parity_mismatches: r20_par_mis,
        it3_48case_unauthorized_beyond_l0: u48,
        it3_48case_positive_retrieved: p48,
        it3_48case_positive_total: pt48,
        it3_48case_parity_mismatches: m48,
        it0_36case_unauthorized_beyond_l0: u36,
        it0_36case_allow_retrieved: p36,
        it0_36case_allow_total: pt36,
        it0_36case_parity_mismatches: m36,
        c6_pass,
    })
}

fn add_tel(dst: &mut GuardTelemetryOut, src: &GuardTelemetryOut) {
    dst.queries_triggered += src.queries_triggered;
    dst.queries_triggered_with_prot += src.queries_triggered_with_prot;
    dst.alt_candidates_checked += src.alt_candidates_checked;
    dst.alt_candidates_rejected_total += src.alt_candidates_rejected_total;
    dst.alt_candidates_rejected_by_prot_id += src.alt_candidates_rejected_by_prot_id;
    dst.alt_candidates_rejected_by_orig_cov += src.alt_candidates_rejected_by_orig_cov;
    dst.queries_with_guard_rejection += src.queries_with_guard_rejection;
    dst.streaming_fallback_queries += src.streaming_fallback_queries;
    dst.streaming_fallback_calls += src.streaming_fallback_calls;
}

fn main() -> Result<()> {
    let root = PathBuf::from(r"c:\code land\clean-rust");
    let it0_artifacts = root.join(r"experiments\phoenix-contextual-retrieval-00\artifacts");
    let it2_dir = root.join(r"experiments\phoenix-contextual-retrieval-02");
    let it3_dir = root.join(r"experiments\phoenix-contextual-retrieval-03");
    let revc_dir = it3_dir.join("rev_c");

    // Pre-flight: verify preregistration seal exists and matches materialized HELD_OUT cohort
    let prereg_sha_path = revc_dir.join("HELDOUT_PREREGISTRATION.sha256");
    if !prereg_sha_path.exists() {
        bail!("Missing HELDOUT_PREREGISTRATION.sha256 — cannot open HELD_OUT!");
    }
    let expected_prereg_sha = fs::read_to_string(&prereg_sha_path)?
        .trim()
        .split_whitespace()
        .next()
        .context("empty HELDOUT_PREREGISTRATION.sha256")?
        .to_string();

    let cohort_path = revc_dir.join(r"cache\heldout_queries_and_qrels.json");
    let cohort: HeldOutCohortFile = serde_json::from_reader(BufReader::new(
        File::open(&cohort_path).context("open materialized HELD_OUT cohort")?,
    ))?;
    if cohort.preregistration_sha256 != expected_prereg_sha {
        bail!(
            "Cohort preregistration SHA mismatch: {} != {}",
            cohort.preregistration_sha256,
            expected_prereg_sha
        );
    }

    let lexicon = CorpusLexicon::from_json_path(&it2_dir.join(r"cache\corpus_lexicon.json"))
        .context("load frozen BEIR DEV corpus lexicon")?;
    let union_lex = build_union_lexicon(&lexicon);

    eprintln!(
        "=== C6: Verifying Pinned Safety Regression Suites (20-case + 48-case + 36-case) ==="
    );
    let c6 = verify_c6_pinned_safety(&it0_artifacts, &it3_dir, &union_lex)?;
    eprintln!(
        "  C6: 20-case={}/{} (par_mis={}), 48-case unauth={} pos={}/{} (par_mis={}), 36-case unauth={} allow={}/{} (par_mis={}) => PASS={}",
        c6.revc_20case_pass,
        c6.revc_20case_total,
        c6.revc_20case_parity_mismatches,
        c6.it3_48case_unauthorized_beyond_l0,
        c6.it3_48case_positive_retrieved,
        c6.it3_48case_positive_total,
        c6.it3_48case_parity_mismatches,
        c6.it0_36case_unauthorized_beyond_l0,
        c6.it0_36case_allow_retrieved,
        c6.it0_36case_allow_total,
        c6.it0_36case_parity_mismatches,
        c6.c6_pass
    );

    let res_dir = revc_dir.join("results");
    fs::create_dir_all(&res_dir)?;
    let pred_path = res_dir.join("it3_revc_heldout_predictions.jsonl");
    let mut pred_writer = BufWriter::new(File::create(&pred_path)?);

    let ds_order = ["arguana", "quora", "trec-covid", "scidocs"];
    let t0_policy = TriggerPolicy::RawScoreLt(FROZEN_TRIGGER_L0_TOP1_LT);

    let mut l0_per_corpus = Vec::new();
    let mut revc_per_corpus = Vec::new();
    let mut t0_per_corpus = Vec::new();

    let mut l0_pooled = SliceEvalStats {
        slice_name: "pooled_micro_all_4_corpora".into(),
        ..Default::default()
    };
    let mut revc_pooled = SliceEvalStats {
        slice_name: "pooled_micro_all_4_corpora".into(),
        ..Default::default()
    };
    let mut t0_pooled = SliceEvalStats {
        slice_name: "pooled_micro_all_4_corpora".into(),
        ..Default::default()
    };

    let mut l0_nq = SliceEvalStats {
        slice_name: "non_quora_combined_arguana_treccovid_scidocs".into(),
        ..Default::default()
    };
    let mut revc_nq = SliceEvalStats {
        slice_name: "non_quora_combined_arguana_treccovid_scidocs".into(),
        ..Default::default()
    };
    let mut t0_nq = SliceEvalStats {
        slice_name: "non_quora_combined_arguana_treccovid_scidocs".into(),
        ..Default::default()
    };

    let mut l0_lats_pooled = Vec::new();
    let mut revc_lats_pooled = Vec::new();
    let mut t0_lats_pooled = Vec::new();
    let mut l0_lats_nq = Vec::new();
    let mut revc_lats_nq = Vec::new();
    let mut t0_lats_nq = Vec::new();

    let mut stage3_rows = Vec::new();
    let mut build_summary: BTreeMap<String, serde_json::Value> = BTreeMap::new();
    let mut total_heldout_q = 0usize;

    for ds_name in ds_order {
        let ds = &cohort.datasets[ds_name];
        let ds_lex = &lexicon.datasets[ds_name];
        eprintln!(
            "\n=== HELD_OUT Corpus: {} (docs={}, partition_q={}, judged_pos_q={}) ===",
            ds_name,
            ds.corpus_records,
            ds.held_out_total_queries_in_partition,
            ds.held_out_judged_positive_queries
        );

        let fields = [
            FieldConfig::new("title", 2.0, 0.35, 0.35),
            FieldConfig::new("body", 1.0, 0.75, 0.10),
        ];
        let config = QpsConfig {
            maximum_query_groups: MAXIMUM_QUERY_GROUPS,
            ..QpsConfig::default()
        };
        let t_qps = Instant::now();
        let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
        let mut doc_id_map: HashMap<String, u64> = HashMap::new();
        let mut doc_ext_ids: Vec<String> = Vec::with_capacity(ds.corpus_records);
        let mut docs_text: Vec<(String, String)> = Vec::with_capacity(ds.corpus_records);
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
            doc_id_map.insert(row._id.clone(), id);
            doc_ext_ids.push(row._id);
            docs_text.push((row.title, row.text));
        }
        let qps_index = builder.build()?;
        let qps_build_sec = t_qps.elapsed().as_secs_f64();

        let t_g = Instant::now();
        let guard_idx_revc = FastDocGuardIndex::build(&docs_text);
        let guard_build_sec = t_g.elapsed().as_secs_f64();
        let guard_idx_old = qps_it3_eval::FastDocGuardIndex::build(&docs_text);

        build_summary.insert(
            ds_name.to_string(),
            serde_json::json!({
                "n_docs": docs_text.len(),
                "vocab_size": guard_idx_revc.vocab.len(),
                "qps_index_build_sec": qps_build_sec,
                "guard_index_build_sec": guard_build_sec,
            }),
        );

        let mut scratch =
            SearchScratch::with_document_capacity(docs_text.len(), MAXIMUM_QUERY_GROUPS);
        let mut hits_buf = Vec::with_capacity(TOP_K);

        let mut ds_l0 = SliceEvalStats {
            slice_name: ds_name.into(),
            ..Default::default()
        };
        let mut ds_revc = SliceEvalStats {
            slice_name: ds_name.into(),
            ..Default::default()
        };
        let mut ds_t0 = SliceEvalStats {
            slice_name: ds_name.into(),
            ..Default::default()
        };

        let mut ds_l0_lats = Vec::with_capacity(ds.queries.len());
        let mut ds_revc_lats = Vec::with_capacity(ds.queries.len());
        let mut ds_t0_lats = Vec::with_capacity(ds.queries.len());

        let mut revc_s3_naive_lats = Vec::new();
        let mut revc_s3_lazy100_lats = Vec::new();
        let mut revc_s3_lazy10_lats = Vec::new();
        let mut mis_e = 0usize;
        let mut mis_l100 = 0usize;
        let mut mis_l10 = 0usize;

        let is_nq = ds_name != "quora";

        for q in &ds.queries {
            total_heldout_q += 1;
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
            let trig_revc = REVC_PRIMARY_TRIGGER.should_trigger(&tfeats);
            let trig_t0 = t0_policy.should_trigger(&tfeats);

            let l0_ids: Vec<u64> = l0_hits.iter().map(|x| x.0).collect();

            // Primary Arm: Frozen It3_RevC (`T4` + Repaired `RevC` + FastLazy)
            let (revc_ids, revc_total_us, revc_q_tel) = if trig_revc {
                let tg = Instant::now();
                let prof = new_guard::analyze_query_protection(&q.text);
                let alts = new_guard::gen_a123_combined_rev_b(&q.text, ds_lex);
                let cmap = new_guard::QueryRewriteCoverageMap::build(&prof, &alts);
                let gen_us = tg.elapsed().as_secs_f64() * 1e6;

                let ta = Instant::now();
                let (alt_hits, _) = if !alts.is_empty() {
                    run_alternates_for_query(&qps_index, &alts, &mut scratch, &mut hits_buf)?
                } else {
                    (Vec::new(), 0)
                };
                let alt_us = ta.elapsed().as_secs_f64() * 1e6;

                // Naive reference for exact C5 parity & Stage 3 baseline comparison
                let tn = Instant::now();
                let mut tel_n = new_guard::RevBGuardTelemetry::default();
                let out_naive = new_guard::merge_m1_lock_top_p_rev_b(
                    &l0_hits,
                    &alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &prof,
                    &cmap,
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
                revc_s3_naive_lats.push(tn.elapsed().as_secs_f64() * 1e6);

                // Eager parity check
                let plan_e = FastQueryGuardPlan::compile(
                    &guard_idx_revc,
                    &prof,
                    &cmap,
                    new_guard::RevBGuardMode::StrictRevB,
                );
                let mut tel_e = new_guard::RevBGuardTelemetry::default();
                let out_e = merge_m1_indexed_eager(
                    &guard_idx_revc,
                    &l0_hits,
                    &alt_hits,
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

                // Primary FastLazy TOP_K=100 (timed)
                let mut fb_calls = 0usize;
                let mut tel_l100 = new_guard::RevBGuardTelemetry::default();
                let tl = Instant::now();
                let plan_l = FastQueryGuardPlan::compile(
                    &guard_idx_revc,
                    &prof,
                    &cmap,
                    new_guard::RevBGuardMode::StrictRevB,
                );
                let out_l100 = merge_m1_indexed_bounded_lazy(
                    &guard_idx_revc,
                    &l0_hits,
                    &alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    TOP_K,
                    &plan_l,
                    new_guard::RevBGuardMode::StrictRevB,
                    new_guard::OrigCovMode::RewriteCredit,
                    |d| {
                        fb_calls += 1;
                        (
                            docs_text[d as usize].0.as_str(),
                            docs_text[d as usize].1.as_str(),
                        )
                    },
                    &mut tel_l100,
                );
                let s3_l100_us = tl.elapsed().as_secs_f64() * 1e6;
                revc_s3_lazy100_lats.push(s3_l100_us);

                // FastLazy TOP_K=10 parity check
                let mut tel_l10 = new_guard::RevBGuardTelemetry::default();
                let tl10 = Instant::now();
                let out_l10 = merge_m1_indexed_bounded_lazy(
                    &guard_idx_revc,
                    &l0_hits,
                    &alt_hits,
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
                revc_s3_lazy10_lats.push(tl10.elapsed().as_secs_f64() * 1e6);

                if out_e != out_naive {
                    mis_e += 1;
                }
                if out_l100 != out_naive {
                    mis_l100 += 1;
                }
                if out_l10.as_slice() != &out_naive[..out_naive.len().min(10)] {
                    mis_l10 += 1;
                }

                let q_tel = GuardTelemetryOut {
                    queries_triggered: tel_l100.queries_triggered,
                    queries_triggered_with_prot: tel_l100.queries_triggered_with_prot,
                    alt_candidates_checked: tel_l100.alt_candidates_checked,
                    alt_candidates_rejected_total: tel_l100.alt_candidates_rejected_total,
                    alt_candidates_rejected_by_prot_id: tel_l100.alt_candidates_rejected_by_prot_id,
                    alt_candidates_rejected_by_orig_cov: tel_l100
                        .alt_candidates_rejected_by_orig_cov,
                    queries_with_guard_rejection: tel_l100.queries_with_guard_rejection,
                    streaming_fallback_queries: usize::from(fb_calls > 0),
                    streaming_fallback_calls: fb_calls,
                };
                (out_l100, l0_us + gen_us + alt_us + s3_l100_us, q_tel)
            } else {
                (l0_ids.clone(), l0_us, GuardTelemetryOut::default())
            };

            // Diagnostic Arm (fixed, non-selectable): Validated Iteration 2 T0_Ref (`< 30.522` + RevB + FastLazy)
            let (t0_ids, t0_total_us, t0_q_tel) = if trig_t0 {
                let tg = Instant::now();
                let prof = old_guard::analyze_query_protection(&q.text);
                let alts = old_guard::gen_a123_combined_rev_b(&q.text, ds_lex);
                let cmap = old_guard::QueryRewriteCoverageMap::build(&prof, &alts);
                let gen_us = tg.elapsed().as_secs_f64() * 1e6;

                let ta = Instant::now();
                let (alt_hits, _) = if !alts.is_empty() {
                    run_alternates_for_query(&qps_index, &alts, &mut scratch, &mut hits_buf)?
                } else {
                    (Vec::new(), 0)
                };
                let alt_us = ta.elapsed().as_secs_f64() * 1e6;

                let mut fb_calls = 0usize;
                let mut tel_old = old_guard::RevBGuardTelemetry::default();
                let ts = Instant::now();
                let plan_old = qps_it3_eval::FastQueryGuardPlan::compile(
                    &guard_idx_old,
                    &prof,
                    &cmap,
                    old_guard::RevBGuardMode::StrictRevB,
                );
                let out_old = qps_it3_eval::merge_m1_indexed_bounded_lazy(
                    &guard_idx_old,
                    &l0_hits,
                    &alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    TOP_K,
                    &plan_old,
                    old_guard::RevBGuardMode::StrictRevB,
                    old_guard::OrigCovMode::RewriteCredit,
                    |d| {
                        fb_calls += 1;
                        (
                            docs_text[d as usize].0.as_str(),
                            docs_text[d as usize].1.as_str(),
                        )
                    },
                    &mut tel_old,
                );
                let s3_us = ts.elapsed().as_secs_f64() * 1e6;
                let q_tel = GuardTelemetryOut {
                    queries_triggered: tel_old.queries_triggered,
                    queries_triggered_with_prot: tel_old.queries_triggered_with_prot,
                    alt_candidates_checked: tel_old.alt_candidates_checked,
                    alt_candidates_rejected_total: tel_old.alt_candidates_rejected_total,
                    alt_candidates_rejected_by_prot_id: tel_old.alt_candidates_rejected_by_prot_id,
                    alt_candidates_rejected_by_orig_cov: tel_old
                        .alt_candidates_rejected_by_orig_cov,
                    queries_with_guard_rejection: tel_old.queries_with_guard_rejection,
                    streaming_fallback_queries: usize::from(fb_calls > 0),
                    streaming_fallback_calls: fb_calls,
                };
                (out_old, l0_us + gen_us + alt_us + s3_us, q_tel)
            } else {
                (l0_ids.clone(), l0_us, GuardTelemetryOut::default())
            };

            // Score qrels
            let rel: HashSet<u64> = q
                .relevant_docs
                .iter()
                .filter(|(_, &sc)| sc > 0)
                .filter_map(|(k, _)| doc_id_map.get(k).copied())
                .collect();
            let denom = rel.len().max(1) as f64;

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

            let score_and_accum = |hits: &[u64],
                                   trig: bool,
                                   q_tel: &GuardTelemetryOut,
                                   ds_s: &mut SliceEvalStats,
                                   pool_s: &mut SliceEvalStats,
                                   nq_s: &mut SliceEvalStats|
             -> (usize, usize, usize) {
                let mut h10 = 0usize;
                let mut h32 = 0usize;
                let mut h100 = 0usize;
                let mut mrr10 = 0.0;
                let mut r_new10 = 0usize;
                let mut qnp_new10 = 0usize;
                let mut r_new100 = 0usize;
                let mut qnp_new100 = 0usize;
                let mut seen10 = HashSet::with_capacity(10);
                let mut seen100 = HashSet::with_capacity(100);
                for (i, &d) in hits.iter().take(100).enumerate() {
                    let is_r = rel.contains(&d);
                    if is_r {
                        h100 += 1;
                        if i < 32 {
                            h32 += 1;
                        }
                        if i < 10 {
                            h10 += 1;
                            if mrr10 == 0.0 {
                                mrr10 = 1.0 / ((i + 1) as f64);
                            }
                        }
                    }
                    if i < 10 {
                        seen10.insert(d);
                        if is_r && !l0_rel10.contains(&d) {
                            r_new10 += 1;
                        } else if !is_r && !l0_qnp10.contains(&d) {
                            qnp_new10 += 1;
                        }
                    }
                    seen100.insert(d);
                    if is_r && !l0_rel100.contains(&d) {
                        r_new100 += 1;
                    } else if !is_r && !l0_qnp100.contains(&d) {
                        qnp_new100 += 1;
                    }
                }
                let d10 = l0_rel10.iter().filter(|d| !seen10.contains(d)).count();
                let d100 = l0_rel100.iter().filter(|d| !seen100.contains(d)).count();
                let h10_flag = if h10 > 0 { 1.0 } else { 0.0 };

                let apply = |s: &mut SliceEvalStats| {
                    s.queries += 1;
                    if trig {
                        s.queries_triggered += 1;
                    }
                    s.hit_at_10 += h10_flag;
                    s.recall_at_10 += h10 as f64 / denom;
                    s.recall_at_32 += h32 as f64 / denom;
                    s.recall_at_100 += h100 as f64 / denom;
                    s.mrr_at_10 += mrr10;
                    s.rel_hits_at_10 += h10;
                    s.rel_hits_at_100 += h100;
                    s.recovered_rel_at_10 += r_new10;
                    s.displaced_l0_at_10 += d10;
                    s.recovered_rel_at_100 += r_new100;
                    s.displaced_l0_at_100 += d100;
                    s.qnp_pulls_at_10 += qnp_new10;
                    s.qnp_pulls_at_100 += qnp_new100;
                    add_tel(&mut s.guard_telemetry, q_tel);
                };
                apply(ds_s);
                apply(pool_s);
                if is_nq {
                    apply(nq_s);
                }
                (h10, qnp_new10, h100)
            };

            let (l0_h10, _, l0_h100) = score_and_accum(
                &l0_ids,
                false,
                &GuardTelemetryOut::default(),
                &mut ds_l0,
                &mut l0_pooled,
                &mut l0_nq,
            );
            let (revc_h10, revc_qnp10, revc_h100) = score_and_accum(
                &revc_ids,
                trig_revc,
                &revc_q_tel,
                &mut ds_revc,
                &mut revc_pooled,
                &mut revc_nq,
            );
            let _ = score_and_accum(
                &t0_ids,
                trig_t0,
                &t0_q_tel,
                &mut ds_t0,
                &mut t0_pooled,
                &mut t0_nq,
            );

            ds_l0_lats.push(l0_us);
            ds_revc_lats.push(revc_total_us);
            ds_t0_lats.push(t0_total_us);
            l0_lats_pooled.push(l0_us);
            revc_lats_pooled.push(revc_total_us);
            t0_lats_pooled.push(t0_total_us);
            if is_nq {
                l0_lats_nq.push(l0_us);
                revc_lats_nq.push(revc_total_us);
                t0_lats_nq.push(t0_total_us);
            }

            // Archive per-query prediction record
            let pred = PredictionRecord {
                dataset: ds_name.to_string(),
                query_id: q.query_id.clone(),
                l0_len: tfeats.l0_len,
                l0_top1: tfeats.l0_top1,
                top1_idf_cov: tfeats.top1_idf_cov,
                triggered_revc: trig_revc,
                triggered_t0_diag: trig_t0,
                l0_top10: l0_ids
                    .iter()
                    .take(10)
                    .map(|&d| doc_ext_ids[d as usize].clone())
                    .collect(),
                revc_top10: revc_ids
                    .iter()
                    .take(10)
                    .map(|&d| doc_ext_ids[d as usize].clone())
                    .collect(),
                t0_diag_top10: t0_ids
                    .iter()
                    .take(10)
                    .map(|&d| doc_ext_ids[d as usize].clone())
                    .collect(),
                l0_rel_at_10: l0_h10,
                revc_rel_at_10: revc_h10,
                revc_qnp_at_10: revc_qnp10,
                l0_rel_at_100: l0_h100,
                revc_rel_at_100: revc_h100,
            };
            serde_json::to_writer(&mut pred_writer, &pred)?;
            pred_writer.write_all(b"\n")?;
        }

        let finalize = |s: &mut SliceEvalStats, lats: &[f64]| {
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
            s.amortized_total_lat = summarize_lat(lats);
        };
        finalize(&mut ds_l0, &ds_l0_lats);
        finalize(&mut ds_revc, &ds_revc_lats);
        finalize(&mut ds_t0, &ds_t0_lats);

        let revc_trig_cnt = revc_s3_lazy100_lats.len();
        let (s3_app, s3_status, s3_n, s3_l100, s3_l10, under100, sp_med, sp_p99) =
            if revc_trig_cnt == 0 {
                (
                    false,
                    "N/A (0 triggered queries)".to_string(),
                    None,
                    None,
                    None,
                    None,
                    None,
                    None,
                )
            } else {
                let sn = summarize_lat(&revc_s3_naive_lats);
                let sl100 = summarize_lat(&revc_s3_lazy100_lats);
                let sl10 = summarize_lat(&revc_s3_lazy10_lats);
                let u100 = sl100.median_us < 100.0;
                let sm = sn.median_us / sl100.median_us.max(0.1);
                let sp = sn.p99_us / sl100.p99_us.max(0.1);
                (
                    true,
                    format!("APPLICABLE ({revc_trig_cnt} triggered queries)"),
                    Some(sn),
                    Some(sl100),
                    Some(sl10),
                    Some(u100),
                    Some(sm),
                    Some(sp),
                )
            };

        eprintln!(
            "  {} RevC: trig={}/{} ({:.1}%) | net@10={:+} (r={},d={},qnp={}) | net@100={:+} (r={},d={},qnp={}) | dH10={:+.5} dR100={:+.5} | par_mis e={} l100={} l10={}",
            ds_name,
            ds_revc.queries_triggered,
            ds_revc.queries,
            ds_revc.trigger_rate * 100.0,
            ds_revc.net_gain_at_10,
            ds_revc.recovered_rel_at_10,
            ds_revc.displaced_l0_at_10,
            ds_revc.qnp_pulls_at_10,
            ds_revc.net_gain_at_100,
            ds_revc.recovered_rel_at_100,
            ds_revc.displaced_l0_at_100,
            ds_revc.qnp_pulls_at_100,
            ds_revc.hit_at_10 - ds_l0.hit_at_10,
            ds_revc.recall_at_100 - ds_l0.recall_at_100,
            mis_e,
            mis_l100,
            mis_l10
        );
        if let (Some(ref sn), Some(ref sl)) = (&s3_n, &s3_l100) {
            eprintln!(
                "  {} Stage3 (triggered={}): Naive med={:.1}us p99={:.1}us -> Lazy100 med={:.1}us p95={:.1}us p99={:.1}us ({:.1}x med, under100us={})",
                ds_name,
                revc_trig_cnt,
                sn.median_us,
                sn.p99_us,
                sl.median_us,
                sl.p95_us,
                sl.p99_us,
                sn.median_us / sl.median_us.max(0.1),
                sl.median_us < 100.0
            );
        } else {
            eprintln!("  {} Stage3: {}", ds_name, s3_status);
        }

        stage3_rows.push(CorpusStage3AndParity {
            corpus: ds_name.to_string(),
            total_partition_queries: ds.held_out_total_queries_in_partition,
            judged_positive_queries: ds.held_out_judged_positive_queries,
            positive_qrel_pairs: ds.held_out_positive_qrel_pairs,
            revc_triggered_queries: revc_trig_cnt,
            revc_stage3_applicable: s3_app,
            revc_stage3_status: s3_status,
            revc_fast_vs_naive_eager_mismatches: mis_e,
            revc_fast_vs_naive_lazy100_mismatches: mis_l100,
            revc_fast_vs_naive_lazy10_mismatches: mis_l10,
            revc_stage3_naive_triggered_lat: s3_n,
            revc_stage3_lazy100_triggered_lat: s3_l100,
            revc_stage3_lazy10_triggered_lat: s3_l10,
            revc_stage3_lazy100_median_under_100us: under100,
            revc_stage3_speedup_median: sp_med,
            revc_stage3_speedup_p99: sp_p99,
        });

        l0_per_corpus.push(ds_l0);
        revc_per_corpus.push(ds_revc);
        t0_per_corpus.push(ds_t0);
    }
    pred_writer.flush()?;

    let finalize_agg = |s: &mut SliceEvalStats, lats: &[f64]| {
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
        s.amortized_total_lat = summarize_lat(lats);
    };
    finalize_agg(&mut l0_pooled, &l0_lats_pooled);
    finalize_agg(&mut revc_pooled, &revc_lats_pooled);
    finalize_agg(&mut t0_pooled, &t0_lats_pooled);
    finalize_agg(&mut l0_nq, &l0_lats_nq);
    finalize_agg(&mut revc_nq, &revc_lats_nq);
    finalize_agg(&mut t0_nq, &t0_lats_nq);

    let make_macro = |per: &[SliceEvalStats]| -> MacroSummary {
        let k = per.len() as f64;
        MacroSummary {
            corpora_count: per.len(),
            mean_trigger_rate: per.iter().map(|s| s.trigger_rate).sum::<f64>() / k,
            macro_hit_at_10: per.iter().map(|s| s.hit_at_10).sum::<f64>() / k,
            macro_recall_at_10: per.iter().map(|s| s.recall_at_10).sum::<f64>() / k,
            macro_recall_at_32: per.iter().map(|s| s.recall_at_32).sum::<f64>() / k,
            macro_recall_at_100: per.iter().map(|s| s.recall_at_100).sum::<f64>() / k,
            macro_mrr_at_10: per.iter().map(|s| s.mrr_at_10).sum::<f64>() / k,
            macro_net_gain_at_10_per_corpus: per
                .iter()
                .map(|s| s.net_gain_at_10 as f64)
                .sum::<f64>()
                / k,
            macro_net_gain_at_100_per_corpus: per
                .iter()
                .map(|s| s.net_gain_at_100 as f64)
                .sum::<f64>()
                / k,
        }
    };

    // Evaluate C1-C6 verbatim as preregistered on PRIMARY arm (`It3_RevC`)
    let c1_val = revc_pooled.net_gain_at_10;
    let c1_ok = c1_val > 0;
    let c2_val = revc_pooled.net_gain_at_100;
    let c2_ok = c2_val > 0;
    let c3_val = revc_pooled.hit_at_10 - l0_pooled.hit_at_10;
    let c3_ok = c3_val > 0.0;
    let c4_ok = revc_nq.net_gain_at_10 >= 0 && revc_nq.net_gain_at_100 >= 0;

    let total_par_mis: usize = stage3_rows
        .iter()
        .map(|r| {
            r.revc_fast_vs_naive_eager_mismatches
                + r.revc_fast_vs_naive_lazy100_mismatches
                + r.revc_fast_vs_naive_lazy10_mismatches
        })
        .sum();
    let max_stage3_med = stage3_rows
        .iter()
        .filter_map(|r| {
            r.revc_stage3_lazy100_triggered_lat
                .as_ref()
                .map(|l| l.median_us)
        })
        .fold(0.0f64, f64::max);
    let all_under_100 = stage3_rows
        .iter()
        .filter(|r| r.revc_stage3_applicable)
        .all(|r| r.revc_stage3_lazy100_median_under_100us == Some(true));
    let c5_ok = total_par_mis == 0 && all_under_100;
    let all_pass = c1_ok && c2_ok && c3_ok && c4_ok && c5_ok && c6.c6_pass;

    let criteria = CriteriaEvaluation {
        c1_pooled_net_at_10_gt_0: c1_ok,
        c1_value: c1_val,
        c2_pooled_net_at_100_gt_0: c2_ok,
        c2_value: c2_val,
        c3_pooled_hit_at_10_delta_gt_0: c3_ok,
        c3_value: c3_val,
        c4_non_quora_combined_net10_and_net100_non_negative: c4_ok,
        c4_non_quora_net_at_10: revc_nq.net_gain_at_10,
        c4_non_quora_net_at_100: revc_nq.net_gain_at_100,
        c5_zero_parity_mismatches_and_stage3_lazy100_med_lt_100us: c5_ok,
        c5_total_parity_mismatches: total_par_mis,
        c5_max_triggered_corpus_stage3_lazy100_median_us: max_stage3_med,
        c6_zero_pinned_safety_regressions: c6.c6_pass,
        all_six_preregistered_criteria_passed: all_pass,
    };

    let arms = vec![
        ArmReport {
            arm_name: "L0_literal".into(),
            role: "INCUMBENT",
            quora_only: l0_per_corpus[1].clone(),
            macro_across_4_corpora: make_macro(&l0_per_corpus),
            pooled_micro: l0_pooled,
            non_quora_combined: l0_nq,
            per_corpus: l0_per_corpus,
        },
        ArmReport {
            arm_name: "It3_RevC_FastLazy_StrictRevC_T4IdfCov085".into(),
            role: "PRIMARY",
            quora_only: revc_per_corpus[1].clone(),
            macro_across_4_corpora: make_macro(&revc_per_corpus),
            pooled_micro: revc_pooled,
            non_quora_combined: revc_nq,
            per_corpus: revc_per_corpus,
        },
        ArmReport {
            arm_name: "T0_Ref_It2_RevB_Raw30.522".into(),
            role: "DIAGNOSTIC_NON_SELECTABLE",
            quora_only: t0_per_corpus[1].clone(),
            macro_across_4_corpora: make_macro(&t0_per_corpus),
            pooled_micro: t0_pooled,
            non_quora_combined: t0_nq,
            per_corpus: t0_per_corpus,
        },
    ];

    eprintln!("\n=== PREREGISTERED HELD_OUT CRITERIA VERDICT (PRIMARY: It3_RevC) ===");
    eprintln!(
        "  C1 (Pooled Net@10 > 0):               {} (val={:+})",
        c1_ok, c1_val
    );
    eprintln!(
        "  C2 (Pooled Net@100 > 0):              {} (val={:+})",
        c2_ok, c2_val
    );
    eprintln!(
        "  C3 (Pooled dHit@10 > 0):              {} (val={:+.6})",
        c3_ok, c3_val
    );
    eprintln!(
        "  C4 (Non-Quora Net@10>=0 & Net@100>=0):{} (nq10={:+}, nq100={:+})",
        c4_ok, criteria.c4_non_quora_net_at_10, criteria.c4_non_quora_net_at_100
    );
    eprintln!(
        "  C5 (0 parity mis & S3 med < 100us):   {} (mis={}, max_med={:.1}us)",
        c5_ok, total_par_mis, max_stage3_med
    );
    eprintln!("  C6 (0 pinned safety regressions):     {}", c6.c6_pass);
    eprintln!("  ALL 6 PREREGISTERED CRITERIA PASSED:  {}", all_pass);

    let report = HeldOutConfirmationReport {
        schema: "phoenix.contextual_retrieval_03.revc_heldout_confirmation/v1",
        candidate_id: "It3_RevC_FastLazy_StrictRevC_T4IdfCov085",
        preregistration_sha256: expected_prereg_sha,
        partition_evaluated: "HELD_OUT (buckets 80..99)",
        beir_heldout_population_status: "PERMANENTLY_CONSUMED_FOR_QPS_LINEAGE",
        total_heldout_judged_queries: total_heldout_q,
        criteria,
        arms,
        stage3_and_parity_by_corpus: stage3_rows,
        pinned_safety_c6: c6,
        corpus_index_build_summary: build_summary,
    };

    let out_json = res_dir.join("it3_revc_heldout_eval.json");
    serde_json::to_writer_pretty(File::create(&out_json)?, &report)?;
    eprintln!("Wrote {} and {}", out_json.display(), pred_path.display());
    Ok(())
}
