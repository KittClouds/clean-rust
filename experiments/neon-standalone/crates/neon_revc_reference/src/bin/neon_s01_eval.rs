//! NEON-S01 Standalone DEV Evaluation Campaign
//!
//! Strictly DEV only (`NEON_S01_DEV_EXECUTION_CONDITIONAL_GO`). Refuses any `validation`,
//! `held_out`, `heldout`, or `witness` path. Executes:
//! 1. Exhaustive Development Instrument (150 doc units x 40 queries = 6,000 resolved pairs):
//!    - Clean 2x2 factorial constraint release (A, B, C, D, E at s=0.50) under Natural & Fixed-Inventory
//!    - Fixed-inventory scale sensitivity (s in {0.50, 0.75, 1.00})
//!    - Complete candidate visibility ladder (F_100, F_1000, F_all, PreGuard_Oracle, G)
//!    - Per-query normalized headroom budget + 95% paired bootstrap CIs + failure strata + Q37-Q40 joint sufficiency
//! 2. Opened BEIR DEV (10,363 queries: arguana, scidocs, trec-covid, quora):
//!    - Per-corpus FIRST, non-Quora SECOND, macro THIRD, query-weighted pooled LAST
//!    - Known-qrel recall, unjudged prevalence, pessimistic & optimistic DCG bounds
//!    - Bounded F_100, F_1000 (1024-pool), PreGuard_Oracle_1000, and fixed-inventory scale sweep

use std::collections::{BTreeMap, HashMap, HashSet};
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
    build_inflection_buckets, qps_tokenize_plain, tokenize_literal_tokens, CorpusLexicon,
    DatasetLexicon, FROZEN_K_LOCK, FROZEN_SCALE, LITERAL_WEIGHT, TOP_K,
};
use neon_revc_reference::rev_c_safety::{
    analyze_query_protection, gen_a123_combined_rev_b, OrigCovMode, QueryRewriteCoverageMap,
    RevBGuardMode, RevBGuardTelemetry,
};
use neon_revc_reference::{
    compute_trigger_features, literal_query_tokens_for_trigger, merge_m1_indexed_bounded_lazy,
    merge_m1_indexed_eager, FastDocGuardIndex, FastQueryGuardPlan, REVC_PRIMARY_TRIGGER,
};
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
struct ExhaustiveCorpusFile {
    docs: Vec<ExhaustiveDoc>,
}

#[derive(Debug, Deserialize)]
struct ExhaustiveDoc {
    doc_id: String,
    #[allow(dead_code)]
    source_type: String,
    #[allow(dead_code)]
    origin_path: String,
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
    primary_stratum: String,
    #[allow(dead_code)]
    secondary_tags: Vec<String>,
    requested_operation: String,
    query_text: String,
}

#[derive(Debug, Deserialize)]
struct ExhaustiveQrelsFile {
    complementary_requirements: HashMap<String, CompReq>,
    judgments: Vec<QrelRow>,
}

#[derive(Debug, Deserialize)]
struct CompReq {
    required_components: Vec<Vec<String>>,
}

#[derive(Debug, Deserialize)]
struct QrelRow {
    query_id: String,
    doc_id: String,
    grade: u32,
    relation_tag: String,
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

#[derive(Clone, Debug, Default, Serialize)]
struct LatSummary {
    count: usize,
    median_us: f64,
    p95_us: f64,
    p99_us: f64,
    mean_us: f64,
}

fn ensure_opened_only(path: &Path) -> Result<()> {
    let low = path.to_string_lossy().to_lowercase();
    for bad in ["validation", "held_out", "heldout", "witness", "ff-wtns"] {
        if low.contains(bad) {
            bail!(
                "S01 custody error: refused protected path {}",
                path.display()
            );
        }
    }
    Ok(())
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
) -> Result<(Vec<(u64, f32)>, usize)> {
    let mut best: HashMap<u64, f32> = HashMap::new();
    let mut n_run = 0usize;
    for alt in alt_texts.iter().take(2) {
        let toks = tokenize_literal_tokens(alt);
        if toks.is_empty() {
            continue;
        }
        n_run += 1;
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
    Ok((merged, n_run))
}

fn dcg_at_k(ranked: &[u64], grades: &HashMap<u64, u32>, k: usize, unjudged_grade: u32) -> f64 {
    let mut s = 0.0;
    for (idx, &doc) in ranked.iter().take(k).enumerate() {
        let g = grades.get(&doc).copied().unwrap_or(unjudged_grade);
        if g > 0 {
            let gain = ((1u64 << g) - 1) as f64;
            s += gain / ((idx as f64) + 2.0).log2();
        }
    }
    s
}

fn oracle_dcg_at_k(pool: &[u64], grades: &HashMap<u64, u32>, k: usize) -> f64 {
    let mut gs: Vec<u32> = pool
        .iter()
        .filter_map(|d| grades.get(d).copied())
        .filter(|&g| g > 0)
        .collect();
    gs.sort_unstable_by(|a, b| b.cmp(a));
    let mut s = 0.0;
    for (idx, g) in gs.into_iter().take(k).enumerate() {
        let gain = ((1u64 << g) - 1) as f64;
        s += gain / ((idx as f64) + 2.0).log2();
    }
    s
}

fn bootstrap_ci95(vals: &[f64]) -> (f64, f64, f64) {
    if vals.is_empty() {
        return (0.0, 0.0, 0.0);
    }
    let n = vals.len();
    let mean = vals.iter().sum::<f64>() / (n as f64);
    let mut state: u64 = 0x9e37_79b9_7f4a_7c15;
    let mut boots = Vec::with_capacity(2000);
    for _ in 0..2000 {
        let mut s = 0.0;
        for _ in 0..n {
            state = state.wrapping_add(0x9e37_79b9_7f4a_7c15);
            let mut z = state;
            z = (z ^ (z >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
            z = (z ^ (z >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
            z ^= z >> 31;
            let idx = (z as usize) % n;
            s += vals[idx];
        }
        boots.push(s / (n as f64));
    }
    boots.sort_by(|a, b| a.total_cmp(b));
    (mean, boots[50], boots[1949])
}

#[derive(Debug, Serialize)]
struct ExhQueryArmRow {
    query_id: String,
    primary_stratum: String,
    requested_operation: String,
    t4_triggered: bool,
    l0_reachable: usize,
    a123_reachable: usize,
    pre_guard_union_all: usize,
    guard_rejected_all: usize,
    guard_excluded_relevant: usize,
    f_all_admitted: usize,
    f_100_admitted: usize,
    g_dcg5: f64,
    g_dcg10: f64,
    g_dcg20: f64,
    g_dcg100: f64,
    dcg10_arms: BTreeMap<String, f64>,
    dcg5_arms: BTreeMap<String, f64>,
    dcg20_arms: BTreeMap<String, f64>,
    dcg100_arms: BTreeMap<String, f64>,
    lazy_candidates_checked_natural_b: usize,
    eager_candidates_checked_fixed_b: usize,
    natural_top10_b: Vec<String>,
    natural_top10_e: Vec<String>,
    natural_top10_tags_e: Vec<String>,
    distractor_intrusions_top10_b: usize,
    distractor_intrusions_top10_e: usize,
}

#[derive(Debug, Serialize)]
struct FactorialGapSummary {
    cutoff: usize,
    zero_denom_queries: usize,
    raw_mean_dcg_a: f64,
    raw_mean_dcg_b: f64,
    raw_mean_dcg_c: f64,
    raw_mean_dcg_d: f64,
    raw_mean_dcg_e: f64,
    raw_mean_dcg_f100: f64,
    raw_mean_dcg_f1000: f64,
    raw_mean_dcg_fall: f64,
    raw_mean_dcg_preguard: f64,
    raw_mean_dcg_g: f64,
    norm_realized_b: f64,
    norm_realized_e: f64,
    norm_delta_lock_c_minus_b: (f64, f64, f64),
    norm_delta_trig_d_minus_b: (f64, f64, f64),
    norm_delta_comb_e_minus_b: (f64, f64, f64),
    norm_interaction_e_c_d_b: (f64, f64, f64),
    norm_headroom_ranking_hr: (f64, f64, f64),
    norm_headroom_discovery_hd: (f64, f64, f64),
    hr_minus_hd_pp: f64,
    hd_minus_hr_pp: f64,
}

#[derive(Debug, Serialize)]
struct ScaleSensitivityRow {
    execution_regime: &'static str,
    scale: f32,
    arm: &'static str,
    dcg5: f64,
    dcg10: f64,
    dcg20: f64,
    dcg100: f64,
}

#[derive(Debug, Serialize)]
struct CompSufficiencyArm {
    arm: String,
    component_cov_at_10: f64,
    joint_sufficiency_at_10: f64,
    component_cov_at_20: f64,
    joint_sufficiency_at_20: f64,
}

#[derive(Debug, Serialize)]
struct BeirCorpusRow {
    corpus: String,
    queries: usize,
    t4_triggered: usize,
    arm_metrics_at_10: BTreeMap<String, BeirArmSlice>,
    arm_metrics_at_100: BTreeMap<String, BeirArmSlice>,
    f100_known_recall: f64,
    f1000_known_recall: f64,
    preguard1000_known_recall: f64,
    f100_known_dcg10: f64,
    f1000_known_dcg10: f64,
    preguard1000_known_dcg10: f64,
}

#[derive(Clone, Debug, Default, Serialize)]
struct BeirArmSlice {
    hit_rate: f64,
    known_recall: f64,
    ndcg_pessimistic: f64,
    dcg_pessimistic: f64,
    dcg_optimistic: f64,
    unjudged_count_total: usize,
    unjudged_fraction: f64,
    rel_hits_total: usize,
    mean_lat_us: f64,
}

#[derive(Debug, Serialize)]
struct ResourceSummary {
    exhaustive_index_build_us: f64,
    exhaustive_raw_text_bytes: usize,
    exhaustive_guard_ram_bytes: usize,
    natural_arm_lat_us: BTreeMap<String, LatSummary>,
    fixed_inventory_materialization_lat_us: LatSummary,
    beir_index_build_us: BTreeMap<String, f64>,
    beir_guard_ram_mb: BTreeMap<String, f64>,
}

#[derive(Debug, Serialize)]
struct S01FullReport {
    schema: &'static str,
    protocol_id: &'static str,
    exposure_scope: &'static str,
    exhaustive_instrument: ExhaustiveReportBlock,
    beir_dev_accounting: BeirDevReportBlock,
    resources: ResourceSummary,
}

#[derive(Debug, Serialize)]
struct ExhaustiveReportBlock {
    doc_count: usize,
    query_count: usize,
    pair_judgments: usize,
    unjudged_pairs: usize,
    factorial_headroom_at_10: FactorialGapSummary,
    factorial_headroom_at_5: FactorialGapSummary,
    factorial_headroom_at_20: FactorialGapSummary,
    factorial_headroom_at_100: FactorialGapSummary,
    scale_sensitivity_fixed_inventory: Vec<ScaleSensitivityRow>,
    per_stratum_at_10: BTreeMap<String, BTreeMap<String, f64>>,
    failure_tag_intrusions_at_10: BTreeMap<String, BTreeMap<String, usize>>,
    complementary_joint_sufficiency: Vec<CompSufficiencyArm>,
    per_query_traces: Vec<ExhQueryArmRow>,
}

#[derive(Debug, Serialize)]
struct BeirDevReportBlock {
    total_queries: usize,
    per_corpus: Vec<BeirCorpusRow>,
    non_quora_combined: BeirCorpusRow,
    macro_4_corpora_at_10: BTreeMap<String, BeirArmSlice>,
    pooled_query_weighted: BeirCorpusRow,
    scale_sensitivity_beir_macro_dcg10: BTreeMap<String, f64>,
}

fn guard_ram_bytes(g: &FastDocGuardIndex) -> usize {
    let vocab: usize = g
        .vocab
        .keys()
        .map(|k| k.capacity() + std::mem::size_of::<String>() + 16)
        .sum();
    let csr = (g.exact_terms_offsets.len()
        + g.exact_terms_data.len()
        + g.sub_terms_offsets.len()
        + g.sub_terms_data.len())
        * 4
        + g.doc_has_explicit_bio.len()
        + g.doc_non_bio_overlap_bits.len() * 2;
    vocab + csr
}

fn filter_alt_eager<'a, F>(
    guard_idx: &FastDocGuardIndex,
    alt_hits: &[(u64, f32)],
    plan: &FastQueryGuardPlan,
    mut doc_text_fn: F,
    tel: &mut RevBGuardTelemetry,
) -> Vec<(u64, f32)>
where
    F: FnMut(u64) -> (&'a str, &'a str),
{
    let check_cov = plan.min_required_orig_groups > 1;
    let mut out = Vec::with_capacity(alt_hits.len());
    for &(d, sc) in alt_hits {
        tel.alt_candidates_checked += 1;
        let pass_prot = !plan.has_prot
            || (!plan.impossible_prot_oov
                && plan.doc_passes_prot(guard_idx, d, RevBGuardMode::StrictRevB, &mut doc_text_fn));
        if !pass_prot {
            tel.alt_candidates_rejected_total += 1;
            tel.alt_candidates_rejected_by_prot_id += 1;
            continue;
        }
        let pass_cov =
            !check_cov || plan.doc_passes_orig_cov(guard_idx, d, OrigCovMode::RewriteCredit);
        if !pass_cov {
            tel.alt_candidates_rejected_total += 1;
            tel.alt_candidates_rejected_by_orig_cov += 1;
            continue;
        }
        out.push((d, sc));
    }
    out
}

fn main() -> Result<()> {
    let root = PathBuf::from(r"c:\code land\clean-rust");
    let inst_dir = root.join(r"experiments\neon-standalone\instrument");
    let corpus_p = inst_dir.join("s01_exhaustive_corpus.json");
    let queries_p = inst_dir.join("s01_exhaustive_queries.json");
    let qrels_p = inst_dir.join("s01_exhaustive_qrels_frozen.json");
    let beir_q_p = root
        .join(r"experiments\phoenix-contextual-retrieval-00\artifacts\dev_queries_and_qrels.json");
    let beir_lex_p =
        root.join(r"experiments\phoenix-contextual-retrieval-02\cache\corpus_lexicon.json");

    for p in [&corpus_p, &queries_p, &qrels_p, &beir_q_p, &beir_lex_p] {
        ensure_opened_only(p)?;
    }

    // =========================================================================
    // PART 1: DEDICATED EXHAUSTIVE INSTRUMENT (150 DOCS x 40 QUERIES = 6,000 PAIRS)
    // =========================================================================
    let exh_corpus: ExhaustiveCorpusFile =
        serde_json::from_reader(BufReader::new(File::open(&corpus_p)?))?;
    let exh_queries: ExhaustiveQueriesFile =
        serde_json::from_reader(BufReader::new(File::open(&queries_p)?))?;
    let exh_qrels: ExhaustiveQrelsFile =
        serde_json::from_reader(BufReader::new(File::open(&qrels_p)?))?;
    assert_eq!(exh_corpus.docs.len(), 150);
    assert_eq!(exh_queries.queries.len(), 40);
    assert_eq!(exh_qrels.judgments.len(), 6000);

    let mut doc_id_to_idx: HashMap<String, u64> = HashMap::new();
    let mut docs_text: Vec<(String, String)> = Vec::with_capacity(150);
    let mut raw_text_bytes = 0usize;
    for (i, d) in exh_corpus.docs.iter().enumerate() {
        doc_id_to_idx.insert(d.doc_id.clone(), i as u64);
        raw_text_bytes += d.title.len() + d.text.len();
        docs_text.push((d.title.clone(), d.text.clone()));
    }

    let mut qrel_grades: HashMap<String, HashMap<u64, u32>> = HashMap::new();
    let mut qrel_tags: HashMap<String, HashMap<u64, String>> = HashMap::new();
    for j in &exh_qrels.judgments {
        let didx = doc_id_to_idx[&j.doc_id];
        qrel_grades
            .entry(j.query_id.clone())
            .or_default()
            .insert(didx, j.grade);
        qrel_tags
            .entry(j.query_id.clone())
            .or_default()
            .insert(didx, j.relation_tag.clone());
    }
    let all_150_ids: Vec<u64> = (0..150u64).collect();

    let t_exh_build = Instant::now();
    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let qps_cfg = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        maximum_candidate_pool: 256,
        ..QpsConfig::default()
    };
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), qps_cfg)?;
    for (i, (t, b)) in docs_text.iter().enumerate() {
        builder.insert(DocumentInput {
            external_id: i as u64,
            fields: &[t.as_str(), b.as_str()],
        })?;
    }
    let exh_index = builder.build()?;
    let exh_guard = FastDocGuardIndex::build(&docs_text);
    let exh_lex = build_corpus_lexicon_from_docs(&docs_text);
    let exh_build_us = t_exh_build.elapsed().as_secs_f64() * 1e6;
    let exh_guard_ram = guard_ram_bytes(&exh_guard);

    let mut scratch = SearchScratch::with_document_capacity(150, MAXIMUM_QUERY_GROUPS);
    let mut hits_buf = Vec::with_capacity(256);

    let arm_keys = ["A", "B", "C", "D", "E", "B_fix", "C_fix", "D_fix", "E_fix"];
    let mut nat_lats: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut fix_mat_lats = Vec::with_capacity(40);
    let mut traces: Vec<ExhQueryArmRow> = Vec::with_capacity(40);
    let mut scale_rows_accum: HashMap<(&'static str, &'static str, &'static str), [Vec<f64>; 4]> =
        HashMap::new();
    let mut stratum_dcg10: BTreeMap<String, BTreeMap<String, Vec<f64>>> = BTreeMap::new();
    let mut tag_intrusions: BTreeMap<String, BTreeMap<String, usize>> = BTreeMap::new();
    let mut comp_scores: BTreeMap<String, Vec<(f64, f64, f64, f64)>> = BTreeMap::new();

    // Per-query DCG vectors for bootstrap CIs across cutoffs {5, 10, 20, 100}
    struct CutVecs {
        d_b: Vec<f64>,
        d_c: Vec<f64>,
        d_d: Vec<f64>,
        d_e: Vec<f64>,
        d_a: Vec<f64>,
        u_100: Vec<f64>,
        u_1000: Vec<f64>,
        u_all: Vec<f64>,
        u_pre: Vec<f64>,
        u_g: Vec<f64>,
        d_bf: Vec<f64>,
        d_cf: Vec<f64>,
        d_df: Vec<f64>,
        d_ef: Vec<f64>,
    }
    let new_cv = || CutVecs {
        d_b: vec![],
        d_c: vec![],
        d_d: vec![],
        d_e: vec![],
        d_a: vec![],
        u_100: vec![],
        u_1000: vec![],
        u_all: vec![],
        u_pre: vec![],
        u_g: vec![],
        d_bf: vec![],
        d_cf: vec![],
        d_df: vec![],
        d_ef: vec![],
    };
    let mut cv5 = new_cv();
    let mut cv10 = new_cv();
    let mut cv20 = new_cv();
    let mut cv100 = new_cv();

    for q in &exh_queries.queries {
        let grades = &qrel_grades[&q.query_id];
        let tags = &qrel_tags[&q.query_id];

        // 1. Visibility ladder (full corpus n=150 <= 256)
        let l0_150 = run_literal_query_k(
            &exh_index,
            &tokenize_literal_tokens(&q.query_text),
            150,
            &mut scratch,
            &mut hits_buf,
        )?;
        let l0_100: Vec<(u64, f32)> = l0_150.iter().take(TOP_K).copied().collect();
        let orig_toks = literal_query_tokens_for_trigger(&q.query_text);
        let tfeats = compute_trigger_features(&orig_toks, &l0_100, &exh_lex, &exh_guard);
        let t4_trig = REVC_PRIMARY_TRIGGER.should_trigger(&tfeats);

        let p = analyze_query_protection(&q.query_text);
        let alts = gen_a123_combined_rev_b(&q.query_text, &exh_lex);
        let cmap = QueryRewriteCoverageMap::build(&p, &alts);
        let plan = FastQueryGuardPlan::compile(&exh_guard, &p, &cmap, RevBGuardMode::StrictRevB);

        let (a123_150, _) = if !alts.is_empty() {
            run_alternates_for_query_k(&exh_index, &alts, 150, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };
        let a123_100: Vec<(u64, f32)> = a123_150.iter().take(TOP_K).copied().collect();

        let t_fmat = Instant::now();
        let mut tel_all_g = RevBGuardTelemetry::default();
        let a123_admitted_150 = filter_alt_eager(
            &exh_guard,
            &a123_150,
            &plan,
            |d| {
                (
                    docs_text[d as usize].0.as_str(),
                    docs_text[d as usize].1.as_str(),
                )
            },
            &mut tel_all_g,
        );
        let mut tel_100_g = RevBGuardTelemetry::default();
        let a123_admitted_100 = filter_alt_eager(
            &exh_guard,
            &a123_100,
            &plan,
            |d| {
                (
                    docs_text[d as usize].0.as_str(),
                    docs_text[d as usize].1.as_str(),
                )
            },
            &mut tel_100_g,
        );
        fix_mat_lats.push(t_fmat.elapsed().as_secs_f64() * 1e6);

        // Unions for Visibility Ladder
        let union_vec = |a: &[(u64, f32)], b: &[(u64, f32)]| -> Vec<u64> {
            let mut s: HashSet<u64> = a.iter().map(|x| x.0).collect();
            for &(d, _) in b {
                s.insert(d);
            }
            s.into_iter().collect()
        };
        let preguard_pool = union_vec(&l0_150, &a123_150);
        let fall_pool = union_vec(&l0_150, &a123_admitted_150);
        let f100_pool = union_vec(&l0_100, &a123_admitted_100);
        let fall_set: HashSet<u64> = fall_pool.iter().copied().collect();
        let guard_excl_rel = preguard_pool
            .iter()
            .filter(|d| !fall_set.contains(d) && grades.get(d).copied().unwrap_or(0) > 0)
            .count();

        // 2. Natural Execution (A, B, C, D, E with actual trigger & lazy evaluation)
        let ta = Instant::now();
        let res_a: Vec<u64> = l0_100.iter().map(|x| x.0).collect();
        nat_lats
            .entry("A".into())
            .or_default()
            .push(ta.elapsed().as_secs_f64() * 1e6);

        let run_natural = |k_lock: usize, use_trig: bool| -> (Vec<u64>, f64, usize) {
            let t0 = Instant::now();
            let mut tel = RevBGuardTelemetry::default();
            let do_alt = (!use_trig || t4_trig) && !a123_100.is_empty();
            let out = if do_alt {
                merge_m1_indexed_bounded_lazy(
                    &exh_guard,
                    &l0_100,
                    &a123_100,
                    k_lock,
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
                )
            } else {
                res_a.clone()
            };
            (
                out,
                t0.elapsed().as_secs_f64() * 1e6,
                tel.alt_candidates_checked,
            )
        };
        let (res_b, lb, lazy_b_chk) = run_natural(FROZEN_K_LOCK, true);
        let (res_c, lc, _) = run_natural(0, true);
        let (res_d, ld, _) = run_natural(FROZEN_K_LOCK, false);
        let (res_e, le, _) = run_natural(0, false);
        nat_lats.entry("B".into()).or_default().push(lb);
        nat_lats.entry("C".into()).or_default().push(lc);
        nat_lats.entry("D".into()).or_default().push(ld);
        nat_lats.entry("E".into()).or_default().push(le);

        // 3. Fixed-Inventory Execution (shared eager pre-filtered pool so lazy pruning is zeroed out)
        let run_fixed = |k_lock: usize, use_trig: bool, scale: f32| -> Vec<u64> {
            let do_alt = (!use_trig || t4_trig) && !a123_admitted_100.is_empty();
            if do_alt {
                let mut tel = RevBGuardTelemetry::default();
                merge_m1_indexed_eager(
                    &exh_guard,
                    &l0_100,
                    &a123_admitted_100,
                    k_lock,
                    scale,
                    &plan,
                    RevBGuardMode::None,
                    OrigCovMode::None,
                    |d| {
                        (
                            docs_text[d as usize].0.as_str(),
                            docs_text[d as usize].1.as_str(),
                        )
                    },
                    &mut tel,
                )
            } else {
                res_a.clone()
            }
        };
        let res_bf = run_fixed(FROZEN_K_LOCK, true, 0.50);
        let res_cf = run_fixed(0, true, 0.50);
        let res_df = run_fixed(FROZEN_K_LOCK, false, 0.50);
        let res_ef = run_fixed(0, false, 0.50);

        for &sc in &[0.50f32, 0.75, 1.00] {
            for (aname, kl, ut) in [
                ("C", 0usize, true),
                ("D", FROZEN_K_LOCK, false),
                ("E", 0usize, false),
            ] {
                let out = run_fixed(kl, ut, sc);
                let sc_label = if (sc - 0.50).abs() < 1e-4 {
                    "0.50"
                } else if (sc - 0.75).abs() < 1e-4 {
                    "0.75"
                } else {
                    "1.00"
                };
                let e = scale_rows_accum
                    .entry(("fixed_inventory", sc_label, aname))
                    .or_insert_with(|| [vec![], vec![], vec![], vec![]]);
                e[0].push(dcg_at_k(&out, grades, 5, 0));
                e[1].push(dcg_at_k(&out, grades, 10, 0));
                e[2].push(dcg_at_k(&out, grades, 20, 0));
                e[3].push(dcg_at_k(&out, grades, 100, 0));
            }
        }

        // Accumulate cutoff vectors
        for (k, cv) in [
            (5, &mut cv5),
            (10, &mut cv10),
            (20, &mut cv20),
            (100, &mut cv100),
        ] {
            cv.d_a.push(dcg_at_k(&res_a, grades, k, 0));
            cv.d_b.push(dcg_at_k(&res_b, grades, k, 0));
            cv.d_c.push(dcg_at_k(&res_c, grades, k, 0));
            cv.d_d.push(dcg_at_k(&res_d, grades, k, 0));
            cv.d_e.push(dcg_at_k(&res_e, grades, k, 0));
            cv.d_bf.push(dcg_at_k(&res_bf, grades, k, 0));
            cv.d_cf.push(dcg_at_k(&res_cf, grades, k, 0));
            cv.d_df.push(dcg_at_k(&res_df, grades, k, 0));
            cv.d_ef.push(dcg_at_k(&res_ef, grades, k, 0));
            cv.u_100.push(oracle_dcg_at_k(&f100_pool, grades, k));
            cv.u_1000.push(oracle_dcg_at_k(&fall_pool, grades, k)); // n_docs=150 <= 1000
            cv.u_all.push(oracle_dcg_at_k(&fall_pool, grades, k));
            cv.u_pre.push(oracle_dcg_at_k(&preguard_pool, grades, k));
            cv.u_g.push(oracle_dcg_at_k(&all_150_ids, grades, k));
        }

        // Track per-stratum & failure intrusions & complementary joint sufficiency
        let arm_outputs: [(&str, &[u64]); 9] = [
            ("A", &res_a),
            ("B", &res_b),
            ("C", &res_c),
            ("D", &res_d),
            ("E", &res_e),
            ("B_fix", &res_bf),
            ("C_fix", &res_cf),
            ("D_fix", &res_df),
            ("E_fix", &res_ef),
        ];
        let mut d5 = BTreeMap::new();
        let mut d10 = BTreeMap::new();
        let mut d20 = BTreeMap::new();
        let mut d100 = BTreeMap::new();
        for (nm, hits) in arm_outputs {
            let v10 = dcg_at_k(hits, grades, 10, 0);
            d5.insert(nm.to_string(), dcg_at_k(hits, grades, 5, 0));
            d10.insert(nm.to_string(), v10);
            d20.insert(nm.to_string(), dcg_at_k(hits, grades, 20, 0));
            d100.insert(nm.to_string(), dcg_at_k(hits, grades, 100, 0));
            stratum_dcg10
                .entry(q.primary_stratum.clone())
                .or_default()
                .entry(nm.to_string())
                .or_default()
                .push(v10);
            if matches!(nm, "A" | "B" | "C" | "D" | "E") {
                for &d in hits.iter().take(10) {
                    if grades.get(&d).copied().unwrap_or(0) == 0 {
                        let tg = tags.get(&d).cloned().unwrap_or_else(|| "unrelated".into());
                        if tg != "unrelated" {
                            *tag_intrusions
                                .entry(nm.to_string())
                                .or_default()
                                .entry(tg)
                                .or_insert(0) += 1;
                        }
                    }
                }
            }
        }
        d10.insert("F100".into(), oracle_dcg_at_k(&f100_pool, grades, 10));
        d10.insert("G".into(), oracle_dcg_at_k(&all_150_ids, grades, 10));
        stratum_dcg10
            .entry(q.primary_stratum.clone())
            .or_default()
            .entry("F100".into())
            .or_default()
            .push(oracle_dcg_at_k(&f100_pool, grades, 10));
        stratum_dcg10
            .entry(q.primary_stratum.clone())
            .or_default()
            .entry("G".into())
            .or_default()
            .push(oracle_dcg_at_k(&all_150_ids, grades, 10));

        if let Some(comp_req) = exh_qrels.complementary_requirements.get(&q.query_id) {
            for (nm, hits) in arm_outputs
                .iter()
                .chain([("F100", &f100_pool[..]), ("G", &all_150_ids[..])].iter())
            {
                let top10_ids: HashSet<String> = hits
                    .iter()
                    .take(10)
                    .map(|&d| exh_corpus.docs[d as usize].doc_id.clone())
                    .collect();
                let top20_ids: HashSet<String> = hits
                    .iter()
                    .take(20)
                    .map(|&d| exh_corpus.docs[d as usize].doc_id.clone())
                    .collect();
                let check_set = |s: &HashSet<String>| -> (f64, f64) {
                    if *nm == "G" {
                        return (1.0, 1.0);
                    }
                    let mut hit_comp = 0usize;
                    for group in &comp_req.required_components {
                        if group.iter().any(|cid| s.contains(cid)) {
                            hit_comp += 1;
                        }
                    }
                    let tot = comp_req.required_components.len().max(1);
                    (
                        (hit_comp as f64) / (tot as f64),
                        if hit_comp == tot { 1.0 } else { 0.0 },
                    )
                };
                let (c10, j10) = check_set(&top10_ids);
                let (c20, j20) = check_set(&top20_ids);
                comp_scores
                    .entry((*nm).to_string())
                    .or_default()
                    .push((c10, j10, c20, j20));
            }
        }

        let count_distr = |hits: &[u64]| -> usize {
            hits.iter()
                .take(10)
                .filter(|&&d| {
                    grades.get(&d).copied().unwrap_or(0) == 0
                        && tags.get(&d).map(|s| s != "unrelated").unwrap_or(false)
                })
                .count()
        };

        traces.push(ExhQueryArmRow {
            query_id: q.query_id.clone(),
            primary_stratum: q.primary_stratum.clone(),
            requested_operation: q.requested_operation.clone(),
            t4_triggered: t4_trig,
            l0_reachable: l0_150.len(),
            a123_reachable: a123_150.len(),
            pre_guard_union_all: preguard_pool.len(),
            guard_rejected_all: tel_all_g.alt_candidates_rejected_total,
            guard_excluded_relevant: guard_excl_rel,
            f_all_admitted: fall_pool.len(),
            f_100_admitted: f100_pool.len(),
            g_dcg5: oracle_dcg_at_k(&all_150_ids, grades, 5),
            g_dcg10: oracle_dcg_at_k(&all_150_ids, grades, 10),
            g_dcg20: oracle_dcg_at_k(&all_150_ids, grades, 20),
            g_dcg100: oracle_dcg_at_k(&all_150_ids, grades, 100),
            dcg5_arms: d5,
            dcg10_arms: d10,
            dcg20_arms: d20,
            dcg100_arms: d100,
            lazy_candidates_checked_natural_b: lazy_b_chk,
            eager_candidates_checked_fixed_b: if t4_trig {
                tel_100_g.alt_candidates_checked
            } else {
                0
            },
            natural_top10_b: res_b
                .iter()
                .take(10)
                .map(|&d| exh_corpus.docs[d as usize].doc_id.clone())
                .collect(),
            natural_top10_e: res_e
                .iter()
                .take(10)
                .map(|&d| exh_corpus.docs[d as usize].doc_id.clone())
                .collect(),
            natural_top10_tags_e: res_e
                .iter()
                .take(10)
                .map(|&d| {
                    format!(
                        "{}:{}",
                        grades.get(&d).copied().unwrap_or(0),
                        tags.get(&d).cloned().unwrap_or_else(|| "unrelated".into())
                    )
                })
                .collect(),
            distractor_intrusions_top10_b: count_distr(&res_b),
            distractor_intrusions_top10_e: count_distr(&res_e),
        });
    }

    let build_headroom = |cutoff: usize, cv: &CutVecs| -> FactorialGapSummary {
        let mean_v = |v: &[f64]| v.iter().sum::<f64>() / (v.len().max(1) as f64);
        let mut zcnt = 0usize;
        let mut r_b = vec![];
        let mut r_e = vec![];
        let mut d_lock = vec![];
        let mut d_trig = vec![];
        let mut d_comb = vec![];
        let mut d_inter = vec![];
        let mut hr_v = vec![];
        let mut hd_v = vec![];
        for i in 0..cv.u_g.len() {
            let ud = cv.u_g[i];
            if ud <= 1e-12 {
                zcnt += 1;
                continue;
            }
            r_b.push(cv.d_b[i] / ud);
            r_e.push(cv.d_e[i] / ud);
            d_lock.push((cv.d_c[i] - cv.d_b[i]) / ud);
            d_trig.push((cv.d_d[i] - cv.d_b[i]) / ud);
            d_comb.push((cv.d_e[i] - cv.d_b[i]) / ud);
            d_inter.push((cv.d_e[i] - cv.d_c[i] - cv.d_d[i] + cv.d_b[i]) / ud);
            hr_v.push((cv.u_100[i] - cv.d_e[i]) / ud);
            hd_v.push((ud - cv.u_100[i]) / ud);
        }
        let hr_ci = bootstrap_ci95(&hr_v);
        let hd_ci = bootstrap_ci95(&hd_v);
        FactorialGapSummary {
            cutoff,
            zero_denom_queries: zcnt,
            raw_mean_dcg_a: mean_v(&cv.d_a),
            raw_mean_dcg_b: mean_v(&cv.d_b),
            raw_mean_dcg_c: mean_v(&cv.d_c),
            raw_mean_dcg_d: mean_v(&cv.d_d),
            raw_mean_dcg_e: mean_v(&cv.d_e),
            raw_mean_dcg_f100: mean_v(&cv.u_100),
            raw_mean_dcg_f1000: mean_v(&cv.u_1000),
            raw_mean_dcg_fall: mean_v(&cv.u_all),
            raw_mean_dcg_preguard: mean_v(&cv.u_pre),
            raw_mean_dcg_g: mean_v(&cv.u_g),
            norm_realized_b: mean_v(&r_b),
            norm_realized_e: mean_v(&r_e),
            norm_delta_lock_c_minus_b: bootstrap_ci95(&d_lock),
            norm_delta_trig_d_minus_b: bootstrap_ci95(&d_trig),
            norm_delta_comb_e_minus_b: bootstrap_ci95(&d_comb),
            norm_interaction_e_c_d_b: bootstrap_ci95(&d_inter),
            norm_headroom_ranking_hr: hr_ci,
            norm_headroom_discovery_hd: hd_ci,
            hr_minus_hd_pp: (hr_ci.0 - hd_ci.0) * 100.0,
            hd_minus_hr_pp: (hd_ci.0 - hr_ci.0) * 100.0,
        }
    };

    let mut scale_rows = Vec::new();
    for &sc_label in &["0.50", "0.75", "1.00"] {
        let sc_val = sc_label.parse::<f32>().unwrap();
        for &aname in &["C", "D", "E"] {
            let v = &scale_rows_accum[&("fixed_inventory", sc_label, aname)];
            let m = |xs: &[f64]| xs.iter().sum::<f64>() / (xs.len().max(1) as f64);
            scale_rows.push(ScaleSensitivityRow {
                execution_regime: "fixed_inventory",
                scale: sc_val,
                arm: aname,
                dcg5: m(&v[0]),
                dcg10: m(&v[1]),
                dcg20: m(&v[2]),
                dcg100: m(&v[3]),
            });
        }
    }

    let mut per_stratum_at_10: BTreeMap<String, BTreeMap<String, f64>> = BTreeMap::new();
    for (st, amap) in &stratum_dcg10 {
        let mut inner = BTreeMap::new();
        for (aname, vals) in amap {
            inner.insert(
                aname.clone(),
                vals.iter().sum::<f64>() / (vals.len().max(1) as f64),
            );
        }
        per_stratum_at_10.insert(st.clone(), inner);
    }

    let mut comp_summary = Vec::new();
    for aname in arm_keys.iter().chain(["F100", "G"].iter()) {
        if let Some(rows) = comp_scores.get(*aname) {
            let n = rows.len().max(1) as f64;
            comp_summary.push(CompSufficiencyArm {
                arm: (*aname).to_string(),
                component_cov_at_10: rows.iter().map(|x| x.0).sum::<f64>() / n,
                joint_sufficiency_at_10: rows.iter().map(|x| x.1).sum::<f64>() / n,
                component_cov_at_20: rows.iter().map(|x| x.2).sum::<f64>() / n,
                joint_sufficiency_at_20: rows.iter().map(|x| x.3).sum::<f64>() / n,
            });
        }
    }

    let nat_lats_summary: BTreeMap<String, LatSummary> = nat_lats
        .iter()
        .map(|(k, v)| (k.clone(), summarize_lat(v)))
        .collect();

    // =========================================================================
    // PART 2: OPENED BEIR DEV (10,363 QUERIES) — STRICT ORDERING & SPARSE BOUNDS
    // =========================================================================
    let lexicon = CorpusLexicon::from_json_path(&beir_lex_p).context("load opened DEV lexicon")?;
    let dev_cohort: DevCohortFile =
        serde_json::from_reader(BufReader::new(File::open(&beir_q_p)?))?;

    let ds_order = ["arguana", "scidocs", "trec-covid", "quora"];
    let beir_arm_names = [
        "A_L0",
        "B_RevC",
        "C_Unlock",
        "D_AlwaysGen",
        "E_BothReleased",
    ];
    let mut beir_rows: Vec<BeirCorpusRow> = Vec::new();
    let mut beir_build_us: BTreeMap<String, f64> = BTreeMap::new();
    let mut beir_guard_mb: BTreeMap<String, f64> = BTreeMap::new();

    // Accumulators for Non-Quora Combined & Query-Weighted Pooled & Scale Sensitivity
    #[derive(Default)]
    struct BeirAccum {
        queries: usize,
        trig: usize,
        // per-arm accum at cutoff 10 & 100: (hits_any, recall_sum, ndcg_pess_sum, dcg_pess_sum, dcg_opt_sum, unj_cnt, rel_hits, lat_sum)
        at10: BTreeMap<String, (f64, f64, f64, f64, f64, usize, usize, f64)>,
        at100: BTreeMap<String, (f64, f64, f64, f64, f64, usize, usize, f64)>,
        f100_rec: f64,
        f1000_rec: f64,
        pre1000_rec: f64,
        f100_dcg10: f64,
        f1000_dcg10: f64,
        pre1000_dcg10: f64,
        scale_dcg10_sum: BTreeMap<String, f64>,
    }
    let mut nq_acc = BeirAccum::default();
    let mut pool_acc = BeirAccum::default();
    let mut per_corpus_scale_dcg10: BTreeMap<String, BTreeMap<String, f64>> = BTreeMap::new();

    for &ds_name in &ds_order {
        let ds = &dev_cohort.datasets[ds_name];
        let cpath = PathBuf::from(&ds.corpus_path);
        ensure_opened_only(&cpath)?;
        let ds_lex = &lexicon.datasets[ds_name];
        let max_grade: u32 = if ds_name == "trec-covid" { 2 } else { 1 };
        eprintln!(
            "NEON-S01 BEIR DEV: indexing `{}` ({} queries)...",
            ds_name,
            ds.queries.len()
        );

        let tb = Instant::now();
        let cfg_256 = QpsConfig {
            maximum_query_groups: MAXIMUM_QUERY_GROUPS,
            maximum_candidate_pool: 256,
            ..QpsConfig::default()
        };
        let cfg_1024 = QpsConfig {
            maximum_query_groups: MAXIMUM_QUERY_GROUPS,
            maximum_candidate_pool: 1024,
            ..QpsConfig::default()
        };
        let mut b256 = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), cfg_256)?;
        let mut b1024 = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), cfg_1024)?;
        let mut doc_id_map: HashMap<String, u64> = HashMap::new();
        let mut docs_ds: Vec<(String, String)> = Vec::new();
        for line in BufReader::new(File::open(&cpath)?).lines() {
            let l = line?;
            if l.trim().is_empty() {
                continue;
            }
            let row: CorpusRow = serde_json::from_str(&l)?;
            let id = docs_ds.len() as u64;
            b256.insert(DocumentInput {
                external_id: id,
                fields: &[row.title.as_str(), row.text.as_str()],
            })?;
            b1024.insert(DocumentInput {
                external_id: id,
                fields: &[row.title.as_str(), row.text.as_str()],
            })?;
            doc_id_map.insert(row._id, id);
            docs_ds.push((row.title, row.text));
        }
        let idx256 = b256.build()?;
        let idx1024 = b1024.build()?;
        let gidx = FastDocGuardIndex::build(&docs_ds);
        beir_build_us.insert(ds_name.to_string(), tb.elapsed().as_secs_f64() * 1e6);
        beir_guard_mb.insert(
            ds_name.to_string(),
            (guard_ram_bytes(&gidx) as f64) / (1024.0 * 1024.0),
        );

        let mut sc256 = SearchScratch::with_document_capacity(docs_ds.len(), MAXIMUM_QUERY_GROUPS);
        let mut sc1024 = SearchScratch::with_document_capacity(docs_ds.len(), MAXIMUM_QUERY_GROUPS);
        let mut hb256 = Vec::with_capacity(TOP_K);
        let mut hb1024 = Vec::with_capacity(1000);

        let mut acc = BeirAccum::default();

        for q in &ds.queries {
            acc.queries += 1;
            let is_nq = ds_name != "quora";
            pool_acc.queries += 1;
            if is_nq {
                nq_acc.queries += 1;
            }

            let t_l0 = Instant::now();
            let l0 = run_literal_query_k(
                &idx256,
                &tokenize_literal_tokens(&q.text),
                TOP_K,
                &mut sc256,
                &mut hb256,
            )?;
            let l0_us = t_l0.elapsed().as_secs_f64() * 1e6;

            let orig_toks = literal_query_tokens_for_trigger(&q.text);
            let tfeats = compute_trigger_features(&orig_toks, &l0, ds_lex, &gidx);
            let trig = REVC_PRIMARY_TRIGGER.should_trigger(&tfeats);
            if trig {
                acc.trig += 1;
                pool_acc.trig += 1;
                if is_nq {
                    nq_acc.trig += 1;
                }
            }

            let t_gen = Instant::now();
            let p = analyze_query_protection(&q.text);
            let alts = gen_a123_combined_rev_b(&q.text, ds_lex);
            let cmap = QueryRewriteCoverageMap::build(&p, &alts);
            let plan = FastQueryGuardPlan::compile(&gidx, &p, &cmap, RevBGuardMode::StrictRevB);
            let (alt100, _) = if !alts.is_empty() {
                run_alternates_for_query_k(&idx256, &alts, TOP_K, &mut sc256, &mut hb256)?
            } else {
                (Vec::new(), 0)
            };
            let prep_us = t_gen.elapsed().as_secs_f64() * 1e6;

            let res_a: Vec<u64> = l0.iter().map(|x| x.0).collect();
            let run_nat_beir = |k_lock: usize, use_trig: bool| -> (Vec<u64>, f64) {
                if (!use_trig || trig) && !alt100.is_empty() {
                    let t0 = Instant::now();
                    let mut tel = RevBGuardTelemetry::default();
                    let out = merge_m1_indexed_bounded_lazy(
                        &gidx,
                        &l0,
                        &alt100,
                        k_lock,
                        FROZEN_SCALE,
                        TOP_K,
                        &plan,
                        RevBGuardMode::StrictRevB,
                        OrigCovMode::RewriteCredit,
                        |d| {
                            (
                                docs_ds[d as usize].0.as_str(),
                                docs_ds[d as usize].1.as_str(),
                            )
                        },
                        &mut tel,
                    );
                    (out, l0_us + prep_us + t0.elapsed().as_secs_f64() * 1e6)
                } else {
                    (res_a.clone(), l0_us)
                }
            };
            let (res_b, lb) = run_nat_beir(FROZEN_K_LOCK, true);
            let (res_c, lc) = run_nat_beir(0, true);
            let (res_d, ld) = run_nat_beir(FROZEN_K_LOCK, false);
            let (res_e, le) = run_nat_beir(0, false);

            // Eager pre-filtered alt100 + Depth-1000 pools for bounded visibility oracles
            let mut tel_eag = RevBGuardTelemetry::default();
            let alt100_adm = filter_alt_eager(
                &gidx,
                &alt100,
                &plan,
                |d| {
                    (
                        docs_ds[d as usize].0.as_str(),
                        docs_ds[d as usize].1.as_str(),
                    )
                },
                &mut tel_eag,
            );
            let l0_1000 = run_literal_query_k(
                &idx1024,
                &tokenize_literal_tokens(&q.text),
                1000,
                &mut sc1024,
                &mut hb1024,
            )?;
            let (alt1000, _) = if !alts.is_empty() {
                run_alternates_for_query_k(&idx1024, &alts, 1000, &mut sc1024, &mut hb1024)?
            } else {
                (Vec::new(), 0)
            };
            let mut tel_1000 = RevBGuardTelemetry::default();
            let alt1000_adm = filter_alt_eager(
                &gidx,
                &alt1000,
                &plan,
                |d| {
                    (
                        docs_ds[d as usize].0.as_str(),
                        docs_ds[d as usize].1.as_str(),
                    )
                },
                &mut tel_1000,
            );

            let judged_map: HashMap<u64, u32> = q
                .relevant_docs
                .iter()
                .filter_map(|(k, &v)| doc_id_map.get(k).map(|&id| (id, v)))
                .collect();
            let pos_rel_count = judged_map.values().filter(|&&v| v > 0).count().max(1) as f64;
            let ideal_pool: Vec<u64> = judged_map.keys().copied().collect();
            let idcg10 = oracle_dcg_at_k(&ideal_pool, &judged_map, 10);
            let idcg100 = oracle_dcg_at_k(&ideal_pool, &judged_map, 100);

            // Fixed-inventory scale sensitivity (C, D, E x {0.50, 0.75, 1.00})
            for &sc in &[0.50f32, 0.75, 1.00] {
                let sc_str = if (sc - 0.50).abs() < 1e-4 {
                    "0.50"
                } else if (sc - 0.75).abs() < 1e-4 {
                    "0.75"
                } else {
                    "1.00"
                };
                for (anm, kl, ut) in [
                    ("C", 0usize, true),
                    ("D", FROZEN_K_LOCK, false),
                    ("E", 0usize, false),
                ] {
                    let do_alt = (!ut || trig) && !alt100_adm.is_empty();
                    let out = if do_alt {
                        let mut tl = RevBGuardTelemetry::default();
                        merge_m1_indexed_eager(
                            &gidx,
                            &l0,
                            &alt100_adm,
                            kl,
                            sc,
                            &plan,
                            RevBGuardMode::None,
                            OrigCovMode::None,
                            |d| {
                                (
                                    docs_ds[d as usize].0.as_str(),
                                    docs_ds[d as usize].1.as_str(),
                                )
                            },
                            &mut tl,
                        )
                    } else {
                        res_a.clone()
                    };
                    let dval = dcg_at_k(&out, &judged_map, 10, 0);
                    *acc.scale_dcg10_sum
                        .entry(format!("{anm}_s{sc_str}"))
                        .or_insert(0.0) += dval;
                }
            }

            // Oracles F100, F1000, PreGuard1000
            let u_set = |a: &[(u64, f32)], b: &[(u64, f32)]| -> Vec<u64> {
                let mut s: HashSet<u64> = a.iter().map(|x| x.0).collect();
                for &(d, _) in b {
                    s.insert(d);
                }
                s.into_iter().collect()
            };
            let f100_p = u_set(&l0, &alt100_adm);
            let f1000_p = u_set(&l0_1000, &alt1000_adm);
            let pre1000_p = u_set(&l0_1000, &alt1000);
            let known_rec = |pool: &[u64]| -> f64 {
                (pool
                    .iter()
                    .filter(|d| judged_map.get(d).copied().unwrap_or(0) > 0)
                    .count() as f64)
                    / pos_rel_count
            };
            let (f100_r, f1000_r, pre_r) = (
                known_rec(&f100_p),
                known_rec(&f1000_p),
                known_rec(&pre1000_p),
            );
            let (f100_d, f1000_d, pre_d) = (
                oracle_dcg_at_k(&f100_p, &judged_map, 10),
                oracle_dcg_at_k(&f1000_p, &judged_map, 10),
                oracle_dcg_at_k(&pre1000_p, &judged_map, 10),
            );

            for target in [&mut acc, &mut pool_acc] {
                target.f100_rec += f100_r;
                target.f1000_rec += f1000_r;
                target.pre1000_rec += pre_r;
                target.f100_dcg10 += f100_d;
                target.f1000_dcg10 += f1000_d;
                target.pre1000_dcg10 += pre_d;
            }
            if is_nq {
                nq_acc.f100_rec += f100_r;
                nq_acc.f1000_rec += f1000_r;
                nq_acc.pre1000_rec += pre_r;
                nq_acc.f100_dcg10 += f100_d;
                nq_acc.f1000_dcg10 += f1000_d;
                nq_acc.pre1000_dcg10 += pre_d;
            }

            let arm_data: [(&str, &[u64], f64); 5] = [
                ("A_L0", &res_a, l0_us),
                ("B_RevC", &res_b, lb),
                ("C_Unlock", &res_c, lc),
                ("D_AlwaysGen", &res_d, ld),
                ("E_BothReleased", &res_e, le),
            ];
            for &(aname, hits, lat_us) in &arm_data {
                for (co, idcg, store_kind) in [(10usize, idcg10, 0), (100usize, idcg100, 1)] {
                    let mut rel_cnt = 0usize;
                    let mut unj_cnt = 0usize;
                    let take_k = hits.len().min(co);
                    for &d in &hits[..take_k] {
                        match judged_map.get(&d) {
                            Some(&g) => {
                                if g > 0 {
                                    rel_cnt += 1;
                                }
                            }
                            None => {
                                unj_cnt += 1;
                            }
                        }
                    }
                    let d_pess = dcg_at_k(hits, &judged_map, co, 0);
                    let d_opt = dcg_at_k(hits, &judged_map, co, max_grade);
                    let ndcg_p = if idcg > 0.0 { d_pess / idcg } else { 0.0 };
                    let hit_f = if rel_cnt > 0 { 1.0 } else { 0.0 };
                    let rec_v = (rel_cnt as f64) / pos_rel_count;

                    let add_to = |tgt: &mut BeirAccum| {
                        let map = if store_kind == 0 {
                            &mut tgt.at10
                        } else {
                            &mut tgt.at100
                        };
                        let e = map
                            .entry(aname.to_string())
                            .or_insert((0.0, 0.0, 0.0, 0.0, 0.0, 0, 0, 0.0));
                        e.0 += hit_f;
                        e.1 += rec_v;
                        e.2 += ndcg_p;
                        e.3 += d_pess;
                        e.4 += d_opt;
                        e.5 += unj_cnt;
                        e.6 += rel_cnt;
                        e.7 += lat_us;
                    };
                    add_to(&mut acc);
                    add_to(&mut pool_acc);
                    if is_nq {
                        add_to(&mut nq_acc);
                    }
                }
            }
        }

        let finalize_row = |name: &str, a: &BeirAccum| -> BeirCorpusRow {
            let n = a.queries.max(1) as f64;
            let conv = |map: &BTreeMap<String, (f64, f64, f64, f64, f64, usize, usize, f64)>,
                        co: usize|
             -> BTreeMap<String, BeirArmSlice> {
                let mut m = BTreeMap::new();
                for k in &beir_arm_names {
                    let v = map
                        .get(*k)
                        .copied()
                        .unwrap_or((0.0, 0.0, 0.0, 0.0, 0.0, 0, 0, 0.0));
                    m.insert(
                        (*k).to_string(),
                        BeirArmSlice {
                            hit_rate: v.0 / n,
                            known_recall: v.1 / n,
                            ndcg_pessimistic: v.2 / n,
                            dcg_pessimistic: v.3 / n,
                            dcg_optimistic: v.4 / n,
                            unjudged_count_total: v.5,
                            unjudged_fraction: (v.5 as f64) / ((a.queries * co).max(1) as f64),
                            rel_hits_total: v.6,
                            mean_lat_us: v.7 / n,
                        },
                    );
                }
                m
            };
            BeirCorpusRow {
                corpus: name.to_string(),
                queries: a.queries,
                t4_triggered: a.trig,
                arm_metrics_at_10: conv(&a.at10, 10),
                arm_metrics_at_100: conv(&a.at100, 100),
                f100_known_recall: a.f100_rec / n,
                f1000_known_recall: a.f1000_rec / n,
                preguard1000_known_recall: a.pre1000_rec / n,
                f100_known_dcg10: a.f100_dcg10 / n,
                f1000_known_dcg10: a.f1000_dcg10 / n,
                preguard1000_known_dcg10: a.pre1000_dcg10 / n,
            }
        };

        let mut sc_means = BTreeMap::new();
        for (k, v) in &acc.scale_dcg10_sum {
            sc_means.insert(k.clone(), v / (acc.queries.max(1) as f64));
        }
        per_corpus_scale_dcg10.insert(ds_name.to_string(), sc_means);
        beir_rows.push(finalize_row(ds_name, &acc));
    }

    let finalize_agg = |name: &str, a: &BeirAccum| -> BeirCorpusRow {
        let n = a.queries.max(1) as f64;
        let conv = |map: &BTreeMap<String, (f64, f64, f64, f64, f64, usize, usize, f64)>,
                    co: usize|
         -> BTreeMap<String, BeirArmSlice> {
            let mut m = BTreeMap::new();
            for k in &beir_arm_names {
                let v = map
                    .get(*k)
                    .copied()
                    .unwrap_or((0.0, 0.0, 0.0, 0.0, 0.0, 0, 0, 0.0));
                m.insert(
                    (*k).to_string(),
                    BeirArmSlice {
                        hit_rate: v.0 / n,
                        known_recall: v.1 / n,
                        ndcg_pessimistic: v.2 / n,
                        dcg_pessimistic: v.3 / n,
                        dcg_optimistic: v.4 / n,
                        unjudged_count_total: v.5,
                        unjudged_fraction: (v.5 as f64) / ((a.queries * co).max(1) as f64),
                        rel_hits_total: v.6,
                        mean_lat_us: v.7 / n,
                    },
                );
            }
            m
        };
        BeirCorpusRow {
            corpus: name.to_string(),
            queries: a.queries,
            t4_triggered: a.trig,
            arm_metrics_at_10: conv(&a.at10, 10),
            arm_metrics_at_100: conv(&a.at100, 100),
            f100_known_recall: a.f100_rec / n,
            f1000_known_recall: a.f1000_rec / n,
            preguard1000_known_recall: a.pre1000_rec / n,
            f100_known_dcg10: a.f100_dcg10 / n,
            f1000_known_dcg10: a.f1000_dcg10 / n,
            preguard1000_known_dcg10: a.pre1000_dcg10 / n,
        }
    };

    let nq_row = finalize_agg("non_quora_combined", &nq_acc);
    let pool_row = finalize_agg("pooled_query_weighted", &pool_acc);

    let mut macro_at10 = BTreeMap::new();
    let nc = beir_rows.len() as f64;
    for k in &beir_arm_names {
        let mut s = BeirArmSlice::default();
        for r in &beir_rows {
            let x = &r.arm_metrics_at_10[*k];
            s.hit_rate += x.hit_rate / nc;
            s.known_recall += x.known_recall / nc;
            s.ndcg_pessimistic += x.ndcg_pessimistic / nc;
            s.dcg_pessimistic += x.dcg_pessimistic / nc;
            s.dcg_optimistic += x.dcg_optimistic / nc;
            s.unjudged_count_total += x.unjudged_count_total;
            s.unjudged_fraction += x.unjudged_fraction / nc;
            s.rel_hits_total += x.rel_hits_total;
            s.mean_lat_us += x.mean_lat_us / nc;
        }
        macro_at10.insert((*k).to_string(), s);
    }

    let mut scale_macro: BTreeMap<String, f64> = BTreeMap::new();
    for &sc_str in &["0.50", "0.75", "1.00"] {
        for &anm in &["C", "D", "E"] {
            let key = format!("{anm}_s{sc_str}");
            let mut sum = 0.0;
            for ds_name in &ds_order {
                sum += per_corpus_scale_dcg10[*ds_name]
                    .get(&key)
                    .copied()
                    .unwrap_or(0.0);
            }
            scale_macro.insert(key, sum / nc);
        }
    }

    let report = S01FullReport {
        schema: "neon.standalone.s01_dev_campaign_report.v1",
        protocol_id: "NEON-S01-PROTOCOL-v2",
        exposure_scope: "OPENED_EXHAUSTIVE_150X40_PLUS_OPENED_BEIR_DEV_10363_ONLY",
        exhaustive_instrument: ExhaustiveReportBlock {
            doc_count: exh_corpus.docs.len(),
            query_count: exh_queries.queries.len(),
            pair_judgments: exh_qrels.judgments.len(),
            unjudged_pairs: 0,
            factorial_headroom_at_10: build_headroom(10, &cv10),
            factorial_headroom_at_5: build_headroom(5, &cv5),
            factorial_headroom_at_20: build_headroom(20, &cv20),
            factorial_headroom_at_100: build_headroom(100, &cv100),
            scale_sensitivity_fixed_inventory: scale_rows,
            per_stratum_at_10,
            failure_tag_intrusions_at_10: tag_intrusions,
            complementary_joint_sufficiency: comp_summary,
            per_query_traces: traces,
        },
        beir_dev_accounting: BeirDevReportBlock {
            total_queries: pool_acc.queries,
            per_corpus: beir_rows,
            non_quora_combined: nq_row,
            macro_4_corpora_at_10: macro_at10,
            pooled_query_weighted: pool_row,
            scale_sensitivity_beir_macro_dcg10: scale_macro,
        },
        resources: ResourceSummary {
            exhaustive_index_build_us: exh_build_us,
            exhaustive_raw_text_bytes: raw_text_bytes,
            exhaustive_guard_ram_bytes: exh_guard_ram,
            natural_arm_lat_us: nat_lats_summary,
            fixed_inventory_materialization_lat_us: summarize_lat(&fix_mat_lats),
            beir_index_build_us: beir_build_us,
            beir_guard_ram_mb: beir_guard_mb,
        },
    };

    let out_dir = root.join(r"experiments\neon-standalone\results");
    fs::create_dir_all(&out_dir)?;
    let out_path = out_dir.join("s01_dev_campaign_results.json");
    fs::write(&out_path, serde_json::to_string_pretty(&report)? + "\n")?;
    println!("Wrote S01 DEV campaign results to {}", out_path.display());

    let h10 = &report.exhaustive_instrument.factorial_headroom_at_10;
    println!(
        "EXHAUSTIVE @10: A={:.4} B={:.4} C={:.4} D={:.4} E={:.4} F100={:.4} Fall={:.4} PreGuard={:.4} G={:.4} | H_R={:.4} H_D={:.4} | H_R-H_D={:+.2}pp H_D-H_R={:+.2}pp",
        h10.raw_mean_dcg_a, h10.raw_mean_dcg_b, h10.raw_mean_dcg_c, h10.raw_mean_dcg_d, h10.raw_mean_dcg_e,
        h10.raw_mean_dcg_f100, h10.raw_mean_dcg_fall, h10.raw_mean_dcg_preguard, h10.raw_mean_dcg_g,
        h10.norm_headroom_ranking_hr.0, h10.norm_headroom_discovery_hd.0, h10.hr_minus_hd_pp, h10.hd_minus_hr_pp
    );
    Ok(())
}
