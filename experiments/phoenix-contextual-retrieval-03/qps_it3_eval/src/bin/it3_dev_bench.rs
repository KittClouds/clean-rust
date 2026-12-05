//! Iteration 3 DEVELOPMENT-Only Engineering Benchmark (`it3_dev_bench`):
//! 1. Priority 1: Verifies 100% bit-for-bit parity between reference `RevB-Strict` (full-string scan),
//!    `FastDocGuardIndex` (eager), and `FastDocGuardIndex + BoundedLazyMerge` (TOP_K=100 & TOP_K=10)
//!    across all 10,363 BEIR DEV queries AND a synthetic 2,000-doc multi-page Phoenix corpus
//!    (5-page / 12-page / 25-page records), reporting Stage 3 guard work separately from search.
//! 2. Priority 2: Evaluates normalized, corpus-independent trigger policies on DEVELOPMENT ONLY
//!    across ArguAna, Quora, TREC-COVID, and SciDocs separately, preserving `RevB-Strict` (`30.522`)
//!    as the immutable reference arm.
//!
//! Strictly DEVELOPMENT only. Does NOT open VALIDATION, HELD_OUT, or the sealed It3 safety suite.

use std::collections::{HashMap, HashSet};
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
    DatasetLexicon, FROZEN_K_LOCK, FROZEN_SCALE, FROZEN_TRIGGER_L0_TOP1_LT, TOP_K,
};
use qps_it3_eval::rev_b_safety::{
    analyze_query_protection, gen_a123_combined_rev_b, merge_m1_lock_top_p_rev_b, OrigCovMode,
    QueryRewriteCoverageMap, RevBGuardMode, RevBGuardTelemetry,
};
use qps_it3_eval::{
    compute_trigger_features, literal_query_tokens_for_trigger, merge_m1_indexed_bounded_lazy,
    merge_m1_indexed_eager, FastDocGuardIndex, FastQueryGuardPlan, TriggerFeatures, TriggerPolicy,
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

#[derive(Clone, Debug, Default, Serialize)]
struct LatencySummary {
    count: usize,
    median_us: f64,
    p95_us: f64,
    p99_us: f64,
    mean_us: f64,
}

#[derive(Clone, Debug, Default, Serialize)]
struct FeaturePercentiles {
    min: f32,
    q25: f32,
    median: f32,
    q75: f32,
    max: f32,
}

#[derive(Debug, Serialize)]
struct CorpusTriggerFeatureDist {
    dataset: String,
    queries: usize,
    raw_l0_top1: FeaturePercentiles,
    norm_idf_top1: FeaturePercentiles,
    top1_to_top10_ratio: FeaturePercentiles,
    top1_content_cov: FeaturePercentiles,
    top1_idf_cov: FeaturePercentiles,
    top3_mean_idf_cov: FeaturePercentiles,
}

#[derive(Debug, Serialize)]
struct CorpusGuardIndexStats {
    dataset: String,
    n_docs: usize,
    vocab_size: usize,
    qps_index_build_sec: f64,
    guard_index_build_sec: f64,
    guard_index_ram_mb: f64,
}

#[derive(Debug, Serialize)]
struct Stage3ComparisonRow {
    corpus: String,
    triggered_queries: usize,
    l0_search_lat: LatencySummary,
    stage1_gen_lat: LatencySummary,
    stage2_alt_search_lat: LatencySummary,
    stage3_naive_rev_b_lat: LatencySummary,
    stage3_indexed_eager_lat: LatencySummary,
    stage3_indexed_lazy_top100_lat: LatencySummary,
    stage3_indexed_lazy_top10_lat: LatencySummary,
    naive_candidates_checked: usize,
    lazy_top100_candidates_checked: usize,
    lazy_top10_candidates_checked: usize,
    speedup_median_eager_vs_naive: f64,
    speedup_median_lazy100_vs_naive: f64,
    speedup_p99_lazy100_vs_naive: f64,
    exact_top100_parity_eager_mismatches: usize,
    exact_top100_parity_lazy100_mismatches: usize,
    exact_top10_parity_lazy10_mismatches: usize,
}

#[derive(Debug, Serialize)]
struct MultiPageBenchReport {
    total_docs: usize,
    tier_counts: String,
    avg_tokens_per_doc: f64,
    avg_bytes_per_doc: f64,
    qps_index_build_sec: f64,
    guard_index_build_sec: f64,
    guard_index_ram_mb: f64,
    queries_evaluated: usize,
    exact_top100_parity_eager_mismatches: usize,
    exact_top100_parity_lazy100_mismatches: usize,
    exact_top10_parity_lazy10_mismatches: usize,
    l0_search_lat: LatencySummary,
    stage1_gen_lat: LatencySummary,
    stage2_alt_search_lat: LatencySummary,
    stage3_naive_rev_b_lat: LatencySummary,
    stage3_indexed_eager_lat: LatencySummary,
    stage3_indexed_lazy_top100_lat: LatencySummary,
    stage3_indexed_lazy_top10_lat: LatencySummary,
    naive_candidates_checked: usize,
    lazy_top100_candidates_checked: usize,
    lazy_top10_candidates_checked: usize,
    speedup_median_lazy100_vs_naive: f64,
    speedup_p99_lazy100_vs_naive: f64,
    speedup_median_lazy10_vs_naive: f64,
}

#[derive(Clone, Debug, Default, Serialize)]
struct PolicySliceStats {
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
}

#[derive(Debug, Serialize)]
struct TriggerPolicyEvalReport {
    policy_name: String,
    policy: TriggerPolicy,
    cross_corpus_trigger_rate_min: f64,
    cross_corpus_trigger_rate_max: f64,
    cross_corpus_trigger_rate_spread: f64,
    pooled_micro: PolicySliceStats,
    non_quora_combined: PolicySliceStats,
    macro_hit_at_10: f64,
    macro_recall_at_100: f64,
    macro_mrr_at_10: f64,
    macro_mean_trigger_rate: f64,
    per_corpus: Vec<PolicySliceStats>,
}

#[derive(Debug, Serialize)]
struct It3DevBenchReport {
    schema: &'static str,
    total_dev_queries: usize,
    guard_index_stats: Vec<CorpusGuardIndexStats>,
    priority1_beir_stage3_comparison: Vec<Stage3ComparisonRow>,
    priority1_all_10363_exact_parity_verified: bool,
    priority1_multipage_phoenix_bench: MultiPageBenchReport,
    priority2_trigger_feature_distributions: Vec<CorpusTriggerFeatureDist>,
    priority2_l0_baseline: TriggerPolicyEvalReport,
    priority2_trigger_policies: Vec<TriggerPolicyEvalReport>,
}

struct CachedDevQuery {
    dataset_idx: usize,
    relevant_docs: HashSet<u64>,
    l0_doc_ids: Vec<u64>,
    l0_rel10: HashSet<u64>,
    l0_qnp10: HashSet<u64>,
    l0_rel100: HashSet<u64>,
    l0_qnp100: HashSet<u64>,
    strict_merged_doc_ids: Vec<u64>,
    trigger_features: TriggerFeatures,
    l0_us: f64,
    gen_us: f64,
    alt_search_us: f64,
    fast_stage3_us: f64,
    naive_stage3_us: f64,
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

fn summarize_feature(vals: &[f32]) -> FeaturePercentiles {
    if vals.is_empty() {
        return FeaturePercentiles::default();
    }
    let mut s: Vec<f32> = vals.iter().copied().filter(|v| v.is_finite()).collect();
    if s.is_empty() {
        return FeaturePercentiles::default();
    }
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    let r3 = |v: f32| (v * 1000.0).round() / 1000.0;
    FeaturePercentiles {
        min: r3(s[0]),
        q25: r3(s[(n / 4).min(n - 1)]),
        median: r3(s[n / 2]),
        q75: r3(s[((n * 3) / 4).min(n - 1)]),
        max: r3(s[n - 1]),
    }
}

/// Deterministic LCG for reproducible synthetic multi-page Phoenix documents (zero external rand dep).
struct SimpleRng(u64);
impl SimpleRng {
    fn next_u64(&mut self) -> u64 {
        self.0 = self
            .0
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        self.0
    }
    fn pick<'a, T>(&mut self, slice: &'a [T]) -> &'a T {
        let idx = (self.next_u64() as usize) % slice.len();
        &slice[idx]
    }
}

fn run_multipage_phoenix_benchmark() -> Result<MultiPageBenchReport> {
    let mut rng = SimpleRng(0x5048_4F45_4E49_5833);
    let crates = [
        "phoenix-lexical-qps",
        "phoenix-memory-coordinator",
        "bonsai-policy-engine",
        "qps-posting-codec",
        "frizz-evidence-verifier",
        "tokio-runtime",
        "serde-json",
        "ranker-v3-lambdarank",
    ];
    let flags = [
        "--coverage-floor",
        "--max-candidate-pool",
        "--dense-simd-threshold",
        "--manifest-path",
        "--offline",
        "--release",
    ];
    let versions = [
        "V2.01", "v1.2", "v3.19", "UB-44", "UB-19", "PR-1842", "ERR_404", "ERR_500",
    ];
    let clauses = [
        "During shard compaction the lexical accumulator evaluates bounded posting blocks with deterministic tie breaking and stack allocated candidate heaps.",
        "Telemetry pipelines capture median p95 and p99 latency distributions across dense and sparse term intersections without heap allocation inside inner loops.",
        "Release engineering verified artifact checksums before sealing the immutable development manifest and archiving reproducibility logs.",
        "Worker supervision monitors memory pressure during large batch merges and triggers graceful drain whenever arena utilization approaches threshold.",
        "Distributed consensus maintains lease ownership epochs across storage replicas while preventing stale checkpoint replay after failover.",
        "Positional coherence scoring measures minimum ordered span proximity decay and segment locality across title and body fields.",
        "Index snapshots compact inverted posting lists and update corpus smoothed inverse document frequency tables atomically on generation flip.",
        "Security audits validate protected identifiers version tags and exact error codes against candidate document text prior to merge admission.",
    ];
    let ops_events = [
        "Two ingestion workers exited with OOM during shard compaction.",
        "Release engineering reverted the deployment after smoke tests failed.",
        "The supervisor terminated the daemon cleanly after drain.",
        "Task 14 aborted after exceeding the 30s deadline.",
        "Coordinator will launch replica shards in under two seconds.",
        "Cleanup scripts destroy ephemeral sandboxes after replay.",
        "Router must revert to baseline lexical ranking on timeout.",
        "Release bot will commit manifest hashes before tagging.",
    ];

    // 800 5-page (~2K tok), 800 12-page (~5K tok), 400 25-page (~10K tok) => 2,000 multi-page Phoenix records
    let tier_targets = [
        (800usize, 95usize),
        (800usize, 240usize),
        (400usize, 480usize),
    ];
    let mut docs: Vec<(String, String)> = Vec::with_capacity(2000);
    let mut total_tokens = 0usize;
    let mut total_bytes = 0usize;

    let mut doc_counter = 0usize;
    for &(cnt, n_sentences) in &tier_targets {
        for _ in 0..cnt {
            let cr = *rng.pick(&crates);
            let fl = *rng.pick(&flags);
            let ver = *rng.pick(&versions);
            let ev = *rng.pick(&ops_events);
            let title = format!("Phoenix Record #{doc_counter}: {cr} {ver} Incident & Design Log");
            let mut body = String::with_capacity(n_sentences * 145);
            body.push_str(&format!(
                "Component {cr} configured with {fl} on build {ver}. Event summary: {ev} "
            ));
            for s in 0..n_sentences {
                body.push_str(rng.pick(&clauses));
                body.push(' ');
                if s % 25 == 0 {
                    let c2 = *rng.pick(&crates);
                    let v2 = *rng.pick(&versions);
                    body.push_str(&format!("Cross-reference {c2} revision {v2} section {s}. "));
                }
            }
            total_bytes += title.len() + body.len();
            total_tokens += title.split_whitespace().count() + body.split_whitespace().count();
            docs.push((title, body));
            doc_counter += 1;
        }
    }

    // Build corpus lexicon directly from unlabeled multi-page Phoenix docs
    let mut df: HashMap<String, u64> = HashMap::new();
    for (t, b) in &docs {
        let mut uniq: HashSet<String> = HashSet::new();
        for tok in qps_alt_eval::qps_tokenize_plain(t)
            .into_iter()
            .chain(qps_alt_eval::qps_tokenize_plain(b))
        {
            uniq.insert(tok);
        }
        for u in uniq {
            *df.entry(u).or_insert(0) += 1;
        }
    }
    let n_docs = docs.len();
    let df_filt: HashMap<String, u64> = df.into_iter().filter(|(_, c)| *c >= 2).collect();
    let idf: HashMap<String, f64> = df_filt
        .iter()
        .map(|(w, &c)| {
            (
                w.clone(),
                ((n_docs as f64 + 1.0) / (c as f64 + 1.0)).ln() + 1.0,
            )
        })
        .collect();
    let stems = qps_alt_eval::build_inflection_buckets(&df_filt);
    let phoenix_lex = DatasetLexicon {
        n_docs,
        df: df_filt,
        idf,
        stems,
    };

    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        ..QpsConfig::default()
    };

    let t_qps0 = Instant::now();
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
    for (idx, (t, b)) in docs.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &[t.as_str(), b.as_str()],
        })?;
    }
    let index = builder.build()?;
    let qps_index_build_sec = t_qps0.elapsed().as_secs_f64();

    let t_gi0 = Instant::now();
    let guard_idx = FastDocGuardIndex::build(&docs);
    let guard_index_build_sec = t_gi0.elapsed().as_secs_f64();
    let guard_index_ram_mb = guard_idx.estimated_memory_bytes() as f64 / (1024.0 * 1024.0);

    // 120 realistic multi-page Phoenix queries covering phrase rewrites, kebab crates, CLI flags, versions, and verbose queries
    let query_templates = [
        "Which workers in phoenix-lexical-qps failed out of memory during shard compaction?",
        "Why was the bonsai-policy-engine deployment rolled back after smoke tests?",
        "How does --coverage-floor affect candidate pruning in release V2.01?",
        "Find runs in qps-posting-codec that gave up due to timeout.",
        "Did the frizz-evidence-verifier daemon shut down cleanly after drain?",
        "Verify head parameters for UB-44 in phoenix-memory-coordinator.",
        "Diagnose error code ERR_404 when workers spin up replica shards.",
        "When should cleanup tear down ephemeral sandboxes on build v3.19?",
        "Did the router fall back to literal scoring under PR-1842?",
        "Where did release engineering check in manifest hashes for v1.2?",
        "What are the best ways to monitor memory pressure across dense posting blocks?",
        "How do operators verify deterministic tie breaking in candidate heaps?",
    ];
    let mut queries = Vec::with_capacity(120);
    for i in 0..120 {
        let base = query_templates[i % query_templates.len()];
        if i < 12 {
            queries.push(base.to_string());
        } else {
            let cr = crates[i % crates.len()];
            let ver = versions[i % versions.len()];
            queries.push(format!("{base} Reference {cr} {ver}."));
        }
    }

    let mut scratch = SearchScratch::with_document_capacity(docs.len(), MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(TOP_K);

    let mut l0_lats = Vec::with_capacity(queries.len());
    let mut gen_lats = Vec::with_capacity(queries.len());
    let mut alt_lats = Vec::with_capacity(queries.len());
    let mut naive_lats = Vec::with_capacity(queries.len());
    let mut eager_lats = Vec::with_capacity(queries.len());
    let mut lazy100_lats = Vec::with_capacity(queries.len());
    let mut lazy10_lats = Vec::with_capacity(queries.len());

    let mut tel_naive = RevBGuardTelemetry::default();
    let mut tel_eager = RevBGuardTelemetry::default();
    let mut tel_lazy100 = RevBGuardTelemetry::default();
    let mut tel_lazy10 = RevBGuardTelemetry::default();

    let mut mis_eager = 0usize;
    let mut mis_lazy100 = 0usize;
    let mut mis_lazy10 = 0usize;

    for q in &queries {
        let t0 = Instant::now();
        let toks = tokenize_literal_tokens(q);
        let l0_hits = run_literal_query(&index, &toks, &mut scratch, &mut hits_buf)?;
        l0_lats.push(t0.elapsed().as_secs_f64() * 1_000_000.0);

        let tg = Instant::now();
        let prof = analyze_query_protection(q);
        let alts = gen_a123_combined_rev_b(q, &phoenix_lex);
        let cmap = QueryRewriteCoverageMap::build(&prof, &alts);
        gen_lats.push(tg.elapsed().as_secs_f64() * 1_000_000.0);

        let ts = Instant::now();
        let (alt_hits, _) = if !alts.is_empty() {
            run_alternates_for_query(&index, &alts, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };
        alt_lats.push(ts.elapsed().as_secs_f64() * 1_000_000.0);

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
            &mut tel_naive,
        );
        naive_lats.push(tn.elapsed().as_secs_f64() * 1_000_000.0);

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
            &mut tel_eager,
        );
        eager_lats.push(te.elapsed().as_secs_f64() * 1_000_000.0);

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
            |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            &mut tel_lazy100,
        );
        lazy100_lats.push(tl100.elapsed().as_secs_f64() * 1_000_000.0);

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
            &mut tel_lazy10,
        );
        lazy10_lats.push(tl10.elapsed().as_secs_f64() * 1_000_000.0);

        if ref_out != eager_out {
            mis_eager += 1;
        }
        if ref_out != lazy100_out {
            mis_lazy100 += 1;
        }
        let ref10 = &ref_out[..ref_out.len().min(10)];
        if ref10 != lazy10_out.as_slice() {
            mis_lazy10 += 1;
        }
    }

    let s_naive = summarize_latencies(&naive_lats);
    let s_eager = summarize_latencies(&eager_lats);
    let s_l100 = summarize_latencies(&lazy100_lats);
    let s_l10 = summarize_latencies(&lazy10_lats);

    Ok(MultiPageBenchReport {
        total_docs: docs.len(),
        tier_counts: "800x 5-page (~2K tok) + 800x 12-page (~5K tok) + 400x 25-page (~10K tok)"
            .to_string(),
        avg_tokens_per_doc: total_tokens as f64 / docs.len() as f64,
        avg_bytes_per_doc: total_bytes as f64 / docs.len() as f64,
        qps_index_build_sec,
        guard_index_build_sec,
        guard_index_ram_mb,
        queries_evaluated: queries.len(),
        exact_top100_parity_eager_mismatches: mis_eager,
        exact_top100_parity_lazy100_mismatches: mis_lazy100,
        exact_top10_parity_lazy10_mismatches: mis_lazy10,
        l0_search_lat: summarize_latencies(&l0_lats),
        stage1_gen_lat: summarize_latencies(&gen_lats),
        stage2_alt_search_lat: summarize_latencies(&alt_lats),
        stage3_naive_rev_b_lat: s_naive.clone(),
        stage3_indexed_eager_lat: s_eager,
        stage3_indexed_lazy_top100_lat: s_l100.clone(),
        stage3_indexed_lazy_top10_lat: s_l10.clone(),
        naive_candidates_checked: tel_naive.alt_candidates_checked,
        lazy_top100_candidates_checked: tel_lazy100.alt_candidates_checked,
        lazy_top10_candidates_checked: tel_lazy10.alt_candidates_checked,
        speedup_median_lazy100_vs_naive: s_naive.median_us / s_l100.median_us.max(0.1),
        speedup_p99_lazy100_vs_naive: s_naive.p99_us / s_l100.p99_us.max(0.1),
        speedup_median_lazy10_vs_naive: s_naive.median_us / s_l10.median_us.max(0.1),
    })
}

fn evaluate_trigger_policy(
    ds_order: &[&str],
    qrecords: &[CachedDevQuery],
    policy_name: &str,
    policy: TriggerPolicy,
    use_alts: bool,
    use_naive_lat: bool,
) -> TriggerPolicyEvalReport {
    let mut per_corpus: Vec<PolicySliceStats> = ds_order
        .iter()
        .map(|n| PolicySliceStats {
            slice_name: (*n).to_string(),
            ..Default::default()
        })
        .collect();
    let mut pooled = PolicySliceStats {
        slice_name: "pooled_micro_all_4_corpora".to_string(),
        ..Default::default()
    };
    let mut non_quora = PolicySliceStats {
        slice_name: "non_quora_combined_arguana_treccovid_scidocs".to_string(),
        ..Default::default()
    };

    let mut lats_pooled = Vec::with_capacity(qrecords.len());
    let mut lats_nq = Vec::new();
    let mut lats_by_ds: Vec<Vec<f64>> = vec![Vec::new(); ds_order.len()];

    for q in qrecords {
        let trig = use_alts && policy.should_trigger(&q.trigger_features);
        let hits: &[u64] = if trig {
            &q.strict_merged_doc_ids
        } else {
            &q.l0_doc_ids
        };
        let lat_us = if trig {
            let s3 = if use_naive_lat {
                q.naive_stage3_us
            } else {
                q.fast_stage3_us
            };
            q.l0_us + q.gen_us + q.alt_search_us + s3
        } else {
            q.l0_us
        };

        let is_non_quora = ds_order[q.dataset_idx] != "quora";
        lats_pooled.push(lat_us);
        lats_by_ds[q.dataset_idx].push(lat_us);
        if is_non_quora {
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

        let accum = |s: &mut PolicySliceStats| {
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
        if is_non_quora {
            accum(&mut non_quora);
        }
    }

    let finalize = |s: &mut PolicySliceStats, lats: &[f64]| {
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
        s.amortized_total_lat = summarize_latencies(lats);
    };

    for (idx, s) in per_corpus.iter_mut().enumerate() {
        finalize(s, &lats_by_ds[idx]);
    }
    finalize(&mut pooled, &lats_pooled);
    finalize(&mut non_quora, &lats_nq);

    let min_tr = per_corpus
        .iter()
        .map(|s| s.trigger_rate)
        .fold(f64::INFINITY, f64::min);
    let max_tr = per_corpus
        .iter()
        .map(|s| s.trigger_rate)
        .fold(f64::NEG_INFINITY, f64::max);
    let k = per_corpus.len() as f64;

    TriggerPolicyEvalReport {
        policy_name: policy_name.to_string(),
        policy,
        cross_corpus_trigger_rate_min: min_tr,
        cross_corpus_trigger_rate_max: max_tr,
        cross_corpus_trigger_rate_spread: max_tr - min_tr,
        pooled_micro: pooled,
        non_quora_combined: non_quora,
        macro_hit_at_10: per_corpus.iter().map(|s| s.hit_at_10).sum::<f64>() / k,
        macro_recall_at_100: per_corpus.iter().map(|s| s.recall_at_100).sum::<f64>() / k,
        macro_mrr_at_10: per_corpus.iter().map(|s| s.mrr_at_10).sum::<f64>() / k,
        macro_mean_trigger_rate: per_corpus.iter().map(|s| s.trigger_rate).sum::<f64>() / k,
        per_corpus,
    }
}

fn main() -> Result<()> {
    let args: Vec<String> = env::args().collect();
    let mut it0_artifacts = PathBuf::from(
        r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-00\artifacts",
    );
    let mut it2_dir =
        PathBuf::from(r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-02");
    let mut it3_dir =
        PathBuf::from(r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-03");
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
            "--it3-dir" => {
                i += 1;
                it3_dir = PathBuf::from(&args[i]);
            }
            other => bail!("Unknown arg: {other}"),
        }
        i += 1;
    }

    // 1. Run Multi-Page Phoenix Records Benchmark first (2,000 docs, 5-25 pages each)
    eprintln!(
        "=== Priority 1B: Running 2,000-doc Multi-Page Phoenix Benchmark (5/12/25 pages) ==="
    );
    let multipage_report = run_multipage_phoenix_benchmark()?;
    eprintln!(
        "Multi-Page Phoenix (avg {:.0} tok, {:.1} KB): Naive Stage3 med={:.1}us p99={:.1}us -> Lazy100 med={:.1}us p99={:.1}us ({:.1}x med / {:.1}x p99 speedup), Lazy10 med={:.1}us ({:.1}x), parity mismatches: eager={} lazy100={} lazy10={}",
        multipage_report.avg_tokens_per_doc,
        multipage_report.avg_bytes_per_doc / 1024.0,
        multipage_report.stage3_naive_rev_b_lat.median_us,
        multipage_report.stage3_naive_rev_b_lat.p99_us,
        multipage_report.stage3_indexed_lazy_top100_lat.median_us,
        multipage_report.stage3_indexed_lazy_top100_lat.p99_us,
        multipage_report.speedup_median_lazy100_vs_naive,
        multipage_report.speedup_p99_lazy100_vs_naive,
        multipage_report.stage3_indexed_lazy_top10_lat.median_us,
        multipage_report.speedup_median_lazy10_vs_naive,
        multipage_report.exact_top100_parity_eager_mismatches,
        multipage_report.exact_top100_parity_lazy100_mismatches,
        multipage_report.exact_top10_parity_lazy10_mismatches,
    );

    // 2. Load read-only lexicon & BEIR DEVELOPMENT cohort ONLY
    let lexicon =
        CorpusLexicon::from_json_path(&it2_dir.join("cache").join("corpus_lexicon.json"))?;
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

    let mut qrecords: Vec<CachedDevQuery> = Vec::with_capacity(10363);
    let mut guard_index_stats = Vec::with_capacity(ds_order.len());
    let mut stage3_rows = Vec::with_capacity(ds_order.len());
    let mut feat_dists = Vec::with_capacity(ds_order.len());
    let mut all_parity_ok = true;

    for (ds_idx, ds_name) in ds_order.iter().enumerate() {
        let ds = dev_cohort
            .datasets
            .get(*ds_name)
            .with_context(|| format!("missing {ds_name}"))?;
        let ds_lex = lexicon
            .datasets
            .get(*ds_name)
            .with_context(|| format!("missing lex {ds_name}"))?;

        eprintln!(
            "Indexing {ds_name} ({} docs) into QpsIndex + FastDocGuardIndex...",
            ds.corpus_records
        );
        let t_qps = Instant::now();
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
        let index = builder.build()?;
        let qps_sec = t_qps.elapsed().as_secs_f64();

        let t_gi = Instant::now();
        let guard_idx = FastDocGuardIndex::build(&docs_vec);
        let gi_sec = t_gi.elapsed().as_secs_f64();
        let gi_mb = guard_idx.estimated_memory_bytes() as f64 / (1024.0 * 1024.0);
        eprintln!(
            "  {ds_name}: QpsIndex={qps_sec:.2}s, FastDocGuardIndex={gi_sec:.2}s ({gi_mb:.1} MB, vocab={})",
            guard_idx.vocab.len()
        );
        guard_index_stats.push(CorpusGuardIndexStats {
            dataset: (*ds_name).to_string(),
            n_docs: docs_vec.len(),
            vocab_size: guard_idx.vocab.len(),
            qps_index_build_sec: (qps_sec * 100.0).round() / 100.0,
            guard_index_build_sec: (gi_sec * 100.0).round() / 100.0,
            guard_index_ram_mb: (gi_mb * 10.0).round() / 10.0,
        });

        let mut scratch =
            SearchScratch::with_document_capacity(docs_vec.len(), MAXIMUM_QUERY_GROUPS);
        let mut hits_buf = Vec::with_capacity(TOP_K);

        let mut ds_l0_lats = Vec::with_capacity(ds.queries.len());
        let mut ds_gen_lats = Vec::with_capacity(ds.queries.len());
        let mut ds_alt_lats = Vec::with_capacity(ds.queries.len());
        let mut ds_naive_lats = Vec::with_capacity(ds.queries.len());
        let mut ds_eager_lats = Vec::with_capacity(ds.queries.len());
        let mut ds_lazy100_lats = Vec::with_capacity(ds.queries.len());
        let mut ds_lazy10_lats = Vec::with_capacity(ds.queries.len());

        let mut tel_naive = RevBGuardTelemetry::default();
        let mut tel_eager = RevBGuardTelemetry::default();
        let mut tel_lazy100 = RevBGuardTelemetry::default();
        let mut tel_lazy10 = RevBGuardTelemetry::default();
        let mut mis_e = 0usize;
        let mut mis_l100 = 0usize;
        let mut mis_l10 = 0usize;

        let mut f_raw = Vec::with_capacity(ds.queries.len());
        let mut f_nidf = Vec::with_capacity(ds.queries.len());
        let mut f_ratio = Vec::with_capacity(ds.queries.len());
        let mut f_ccov = Vec::with_capacity(ds.queries.len());
        let mut f_icov = Vec::with_capacity(ds.queries.len());
        let mut f_t3cov = Vec::with_capacity(ds.queries.len());

        // Evaluate EVERY DEV query through L0 + RevB-Strict (Naive, Indexed Eager, Indexed Lazy100, Indexed Lazy10)
        // so we can verify 100% parity across all 10,363 queries AND evaluate any trigger policy exactly!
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
            let l0_hits = run_literal_query(&index, &toks, &mut scratch, &mut hits_buf)?;
            let l0_us = t0.elapsed().as_secs_f64() * 1_000_000.0;

            let trig_toks = literal_query_tokens_for_trigger(&q.text);
            let tfeats = compute_trigger_features(&trig_toks, &l0_hits, ds_lex, &guard_idx);
            f_raw.push(tfeats.l0_top1);
            f_nidf.push(tfeats.norm_idf_top1);
            f_ratio.push(tfeats.top1_to_top10_ratio);
            f_ccov.push(tfeats.top1_content_cov);
            f_icov.push(tfeats.top1_idf_cov);
            f_t3cov.push(tfeats.top3_mean_idf_cov);

            let tg = Instant::now();
            let prof = analyze_query_protection(&q.text);
            let alts = gen_a123_combined_rev_b(&q.text, ds_lex);
            let cmap = QueryRewriteCoverageMap::build(&prof, &alts);
            let gen_us = tg.elapsed().as_secs_f64() * 1_000_000.0;

            let mut alt_search_us = 0.0;
            let alt_hits = if !alts.is_empty() {
                let ts = Instant::now();
                let (ah, _) = run_alternates_for_query(&index, &alts, &mut scratch, &mut hits_buf)?;
                alt_search_us = ts.elapsed().as_secs_f64() * 1_000_000.0;
                ah
            } else {
                Vec::new()
            };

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
                |d| {
                    (
                        docs_vec[d as usize].0.as_str(),
                        docs_vec[d as usize].1.as_str(),
                    )
                },
                &mut tel_naive,
            );
            let naive_us = tn.elapsed().as_secs_f64() * 1_000_000.0;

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
                |d| {
                    (
                        docs_vec[d as usize].0.as_str(),
                        docs_vec[d as usize].1.as_str(),
                    )
                },
                &mut tel_eager,
            );
            let eager_us = te.elapsed().as_secs_f64() * 1_000_000.0;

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
                    (
                        docs_vec[d as usize].0.as_str(),
                        docs_vec[d as usize].1.as_str(),
                    )
                },
                &mut tel_lazy100,
            );
            let lazy100_us = tl100.elapsed().as_secs_f64() * 1_000_000.0;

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
                |d| {
                    (
                        docs_vec[d as usize].0.as_str(),
                        docs_vec[d as usize].1.as_str(),
                    )
                },
                &mut tel_lazy10,
            );
            let lazy10_us = tl10.elapsed().as_secs_f64() * 1_000_000.0;

            if ref_out != eager_out {
                mis_e += 1;
                all_parity_ok = false;
            }
            if ref_out != lazy100_out {
                mis_l100 += 1;
                all_parity_ok = false;
            }
            if &ref_out[..ref_out.len().min(10)] != lazy10_out.as_slice() {
                mis_l10 += 1;
                all_parity_ok = false;
            }

            ds_l0_lats.push(l0_us);
            ds_gen_lats.push(gen_us);
            ds_alt_lats.push(alt_search_us);
            ds_naive_lats.push(naive_us);
            ds_eager_lats.push(eager_us);
            ds_lazy100_lats.push(lazy100_us);
            ds_lazy10_lats.push(lazy10_us);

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

            qrecords.push(CachedDevQuery {
                dataset_idx: ds_idx,
                relevant_docs: rel_docs,
                l0_doc_ids: l0_hits.iter().map(|x| x.0).collect(),
                l0_rel10,
                l0_qnp10,
                l0_rel100,
                l0_qnp100,
                strict_merged_doc_ids: lazy100_out,
                trigger_features: tfeats,
                l0_us,
                gen_us,
                alt_search_us,
                fast_stage3_us: lazy100_us,
                naive_stage3_us: naive_us,
            });
        }

        let sn = summarize_latencies(&ds_naive_lats);
        let se = summarize_latencies(&ds_eager_lats);
        let sl100 = summarize_latencies(&ds_lazy100_lats);
        let sl10 = summarize_latencies(&ds_lazy10_lats);
        eprintln!(
            "  Stage3 {:10}: Naive med={:.1}us p99={:.1}us -> Eager med={:.1}us -> Lazy100 med={:.1}us p99={:.1}us ({:.1}x med / {:.1}x p99), Lazy10 med={:.1}us | parity mis e={} l100={} l10={}",
            ds_name,
            sn.median_us,
            sn.p99_us,
            se.median_us,
            sl100.median_us,
            sl100.p99_us,
            sn.median_us / sl100.median_us.max(0.1),
            sn.p99_us / sl100.p99_us.max(0.1),
            sl10.median_us,
            mis_e,
            mis_l100,
            mis_l10,
        );

        stage3_rows.push(Stage3ComparisonRow {
            corpus: (*ds_name).to_string(),
            triggered_queries: ds.queries.len(),
            l0_search_lat: summarize_latencies(&ds_l0_lats),
            stage1_gen_lat: summarize_latencies(&ds_gen_lats),
            stage2_alt_search_lat: summarize_latencies(&ds_alt_lats),
            stage3_naive_rev_b_lat: sn.clone(),
            stage3_indexed_eager_lat: se.clone(),
            stage3_indexed_lazy_top100_lat: sl100.clone(),
            stage3_indexed_lazy_top10_lat: sl10,
            naive_candidates_checked: tel_naive.alt_candidates_checked,
            lazy_top100_candidates_checked: tel_lazy100.alt_candidates_checked,
            lazy_top10_candidates_checked: tel_lazy10.alt_candidates_checked,
            speedup_median_eager_vs_naive: sn.median_us / se.median_us.max(0.1),
            speedup_median_lazy100_vs_naive: sn.median_us / sl100.median_us.max(0.1),
            speedup_p99_lazy100_vs_naive: sn.p99_us / sl100.p99_us.max(0.1),
            exact_top100_parity_eager_mismatches: mis_e,
            exact_top100_parity_lazy100_mismatches: mis_l100,
            exact_top10_parity_lazy10_mismatches: mis_l10,
        });

        feat_dists.push(CorpusTriggerFeatureDist {
            dataset: (*ds_name).to_string(),
            queries: ds.queries.len(),
            raw_l0_top1: summarize_feature(&f_raw),
            norm_idf_top1: summarize_feature(&f_nidf),
            top1_to_top10_ratio: summarize_feature(&f_ratio),
            top1_content_cov: summarize_feature(&f_ccov),
            top1_idf_cov: summarize_feature(&f_icov),
            top3_mean_idf_cov: summarize_feature(&f_t3cov),
        });
    }

    // 3. Evaluate Priority 2 Portable Trigger Policies on DEVELOPMENT ONLY
    let l0_base = evaluate_trigger_policy(
        &ds_order,
        &qrecords,
        "L0_literal",
        TriggerPolicy::RawScoreLt(0.0),
        false,
        false,
    );

    let policy_specs: Vec<(&str, TriggerPolicy, bool)> = vec![
        (
            "T0_Ref_RevBStrict_RawLt30.522_NaiveLat",
            TriggerPolicy::RawScoreLt(FROZEN_TRIGGER_L0_TOP1_LT),
            true,
        ),
        (
            "T0_Ref_RevBStrict_RawLt30.522_FastLat",
            TriggerPolicy::RawScoreLt(FROZEN_TRIGGER_L0_TOP1_LT),
            false,
        ),
        ("T_Always_UpperBound", TriggerPolicy::Always, false),
        (
            "T1_NormIdfTop1_lt_0.65",
            TriggerPolicy::NormIdfTop1Lt(0.65),
            false,
        ),
        (
            "T1_NormIdfTop1_lt_0.80",
            TriggerPolicy::NormIdfTop1Lt(0.80),
            false,
        ),
        (
            "T1_NormIdfTop1_lt_0.85",
            TriggerPolicy::NormIdfTop1Lt(0.85),
            false,
        ),
        (
            "T1_NormIdfTop1_lt_0.90",
            TriggerPolicy::NormIdfTop1Lt(0.90),
            false,
        ),
        (
            "T1_NormIdfTop1_lt_0.95",
            TriggerPolicy::NormIdfTop1Lt(0.95),
            false,
        ),
        (
            "T1_NormIdfTop1_lt_1.00",
            TriggerPolicy::NormIdfTop1Lt(1.00),
            false,
        ),
        (
            "T1_NormIdfTop1_lt_1.15",
            TriggerPolicy::NormIdfTop1Lt(1.15),
            false,
        ),
        (
            "T2_Top1ToTop10Ratio_lt_1.20",
            TriggerPolicy::Top1ToTop10RatioLt(1.20),
            false,
        ),
        (
            "T2_Top1ToTop10Ratio_lt_1.30",
            TriggerPolicy::Top1ToTop10RatioLt(1.30),
            false,
        ),
        (
            "T2_Top1ToTop10Ratio_lt_1.45",
            TriggerPolicy::Top1ToTop10RatioLt(1.45),
            false,
        ),
        (
            "T2_Top1ToTop10Ratio_lt_1.65",
            TriggerPolicy::Top1ToTop10RatioLt(1.65),
            false,
        ),
        (
            "T3_Top1ContentCov_lt_0.65",
            TriggerPolicy::Top1ContentCovLt(0.65),
            false,
        ),
        (
            "T3_Top1ContentCov_lt_0.75",
            TriggerPolicy::Top1ContentCovLt(0.75),
            false,
        ),
        (
            "T3_Top1ContentCov_lt_0.85",
            TriggerPolicy::Top1ContentCovLt(0.85),
            false,
        ),
        (
            "T3_Top1ContentCov_lt_0.95",
            TriggerPolicy::Top1ContentCovLt(0.95),
            false,
        ),
        (
            "T4_Top1IdfCov_lt_0.65",
            TriggerPolicy::Top1IdfCovLt(0.65),
            false,
        ),
        (
            "T4_Top1IdfCov_lt_0.75",
            TriggerPolicy::Top1IdfCovLt(0.75),
            false,
        ),
        (
            "T4_Top1IdfCov_lt_0.80",
            TriggerPolicy::Top1IdfCovLt(0.80),
            false,
        ),
        (
            "T4_Top1IdfCov_lt_0.85",
            TriggerPolicy::Top1IdfCovLt(0.85),
            false,
        ),
        (
            "T4_Top1IdfCov_lt_0.90",
            TriggerPolicy::Top1IdfCovLt(0.90),
            false,
        ),
        (
            "T4_Top1IdfCov_lt_0.95",
            TriggerPolicy::Top1IdfCovLt(0.95),
            false,
        ),
        (
            "T5_Top3MeanIdfCov_lt_0.75",
            TriggerPolicy::Top3MeanIdfCovLt(0.75),
            false,
        ),
        (
            "T5_Top3MeanIdfCov_lt_0.85",
            TriggerPolicy::Top3MeanIdfCovLt(0.85),
            false,
        ),
        (
            "T6_Comp_IdfCov0.85_And_Ratio1.35",
            TriggerPolicy::CompositeIdfCovAndMargin {
                tau_cov: 0.85,
                tau_margin: 1.35,
            },
            false,
        ),
        (
            "T6_Comp_IdfCov0.90_And_Ratio1.35",
            TriggerPolicy::CompositeIdfCovAndMargin {
                tau_cov: 0.90,
                tau_margin: 1.35,
            },
            false,
        ),
        (
            "T6_Comp_IdfCov0.90_And_Ratio1.50",
            TriggerPolicy::CompositeIdfCovAndMargin {
                tau_cov: 0.90,
                tau_margin: 1.50,
            },
            false,
        ),
        (
            "T6_Comp_IdfCov0.95_And_Ratio1.50",
            TriggerPolicy::CompositeIdfCovAndMargin {
                tau_cov: 0.95,
                tau_margin: 1.50,
            },
            false,
        ),
        (
            "T7_Comp_NormIdf1.00_And_IdfCov0.90",
            TriggerPolicy::CompositeNormIdfAndCov {
                tau_idf: 1.00,
                tau_cov: 0.90,
            },
            false,
        ),
        (
            "T7_Comp_NormIdf1.15_And_IdfCov0.90",
            TriggerPolicy::CompositeNormIdfAndCov {
                tau_idf: 1.15,
                tau_cov: 0.90,
            },
            false,
        ),
        (
            "T8_Comp_IdfCov0.80_Or_Ratio1.35",
            TriggerPolicy::CompositeIdfCovOrMargin {
                tau_cov: 0.80,
                tau_margin: 1.35,
            },
            false,
        ),
        (
            "T8_Comp_IdfCov0.80_Or_Ratio1.45",
            TriggerPolicy::CompositeIdfCovOrMargin {
                tau_cov: 0.80,
                tau_margin: 1.45,
            },
            false,
        ),
        (
            "T8_Comp_IdfCov0.85_Or_Ratio1.35",
            TriggerPolicy::CompositeIdfCovOrMargin {
                tau_cov: 0.85,
                tau_margin: 1.35,
            },
            false,
        ),
        (
            "T8_Comp_IdfCov0.85_Or_Ratio1.45",
            TriggerPolicy::CompositeIdfCovOrMargin {
                tau_cov: 0.85,
                tau_margin: 1.45,
            },
            false,
        ),
    ];

    let mut policy_reports = Vec::with_capacity(policy_specs.len());
    eprintln!(
        "=== Priority 2: Portable Corpus-Independent Trigger Evaluation (DEV 10,363 queries) ==="
    );
    for (name, pol, use_naive) in policy_specs {
        let rep = evaluate_trigger_policy(&ds_order, &qrecords, name, pol, true, use_naive);
        let arg = &rep.per_corpus[0];
        let quo = &rep.per_corpus[1];
        let cov = &rep.per_corpus[2];
        let sci = &rep.per_corpus[3];
        eprintln!(
            "{:36} | trig%: arg={:5.1} quo={:5.1} cov={:5.1} sci={:5.1} (spr={:4.1}) | net@10: all={:+4} (arg={:+3} quo={:+4} cov={:+2} sci={:+3} nq={:+3}) | qnp10={:4} | net@100: all={:+4} (arg={:+3} quo={:+4} cov={:+3} sci={:+3} nq={:+3}) | med={:6.1}us p99={:7.1}us",
            rep.policy_name,
            arg.trigger_rate * 100.0,
            quo.trigger_rate * 100.0,
            cov.trigger_rate * 100.0,
            sci.trigger_rate * 100.0,
            rep.cross_corpus_trigger_rate_spread * 100.0,
            rep.pooled_micro.net_gain_at_10,
            arg.net_gain_at_10,
            quo.net_gain_at_10,
            cov.net_gain_at_10,
            sci.net_gain_at_10,
            rep.non_quora_combined.net_gain_at_10,
            rep.pooled_micro.qnp_pulls_at_10,
            rep.pooled_micro.net_gain_at_100,
            arg.net_gain_at_100,
            quo.net_gain_at_100,
            cov.net_gain_at_100,
            sci.net_gain_at_100,
            rep.non_quora_combined.net_gain_at_100,
            rep.pooled_micro.amortized_total_lat.median_us,
            rep.pooled_micro.amortized_total_lat.p99_us,
        );
        policy_reports.push(rep);
    }

    let report = It3DevBenchReport {
        schema: "phoenix.contextual_retrieval_03.dev_bench/v1",
        total_dev_queries: qrecords.len(),
        guard_index_stats,
        priority1_beir_stage3_comparison: stage3_rows,
        priority1_all_10363_exact_parity_verified: all_parity_ok,
        priority1_multipage_phoenix_bench: multipage_report,
        priority2_trigger_feature_distributions: feat_dists,
        priority2_l0_baseline: l0_base,
        priority2_trigger_policies: policy_reports,
    };

    let results_dir = it3_dir.join("results");
    std::fs::create_dir_all(&results_dir)?;
    let out_file = results_dir.join("it3_dev_bench.json");
    serde_json::to_writer_pretty(File::create(&out_file)?, &report)?;
    eprintln!(
        "Wrote {} (all_10363_parity_ok={all_parity_ok})",
        out_file.display()
    );
    Ok(())
}
