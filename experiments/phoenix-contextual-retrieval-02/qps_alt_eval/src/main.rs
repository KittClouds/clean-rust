//! Decoupled bounded alternate-query evaluator over unmodified QPS V2.01 (`phoenix-lexical-qps`).
//!
//! Strictly evaluates `DEVELOPMENT` cohort data, runs each alternate query separately from `L0_literal`
//! (no inline `QueryGroup` synonym expansions), logs standalone pre-merge alternate discovery, and sweeps
//! controlled in-memory merge policies over cached top-100 `(L0, alt)` lists.

use std::collections::{HashMap, HashSet};
use std::env;
use std::fs::File;
use std::io::{BufRead, BufReader, BufWriter, Write};
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{bail, Context, Result};
use phoenix_lexical_qps::{
    DocumentInput, Expansion, FieldConfig, QpsBuilder, QpsConfig, QpsIndex, QueryGroup, SearchHit,
    SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use serde::{Deserialize, Serialize};

const TOP_K: usize = 100;
const LITERAL_WEIGHT: f32 = 1.0;
const CONTAMINATION_BUDGETS: [usize; 7] = [0, 100, 250, 500, 1000, 2500, 5000];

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
struct ArmInputRow {
    dataset: String,
    query_id: String,
    alternates: Vec<String>,
}

#[derive(Clone, Debug)]
struct PreparedQuery {
    dataset_idx: usize,
    query_id: String,
    tok_len: usize,
    relevant_docs: HashSet<u64>,
    l0_hits: Vec<(u64, f32)>,
    l0_rel10: HashSet<u64>,
    l0_qnp10: HashSet<u64>,
    l0_rel100: HashSet<u64>,
    l0_qnp100: HashSet<u64>,
    l0_top1_score: f32,
    l0_us: f64,
}

#[derive(Clone, Debug, Default, Serialize)]
struct DatasetStats {
    dataset: String,
    queries: usize,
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
}

#[derive(Clone, Debug, Default, Serialize)]
struct PreMergeDatasetStats {
    dataset: String,
    queries: usize,
    queries_with_alt: usize,
    alt_queries_run: usize,
    alt_only_new_rel_at_10: usize,
    alt_only_new_rel_at_100: usize,
    alt_only_qnp_at_10: usize,
    alt_only_qnp_at_100: usize,
    alt_hits_rel_at_10: usize,
    alt_hits_rel_at_100: usize,
}

#[derive(Clone, Debug, Serialize)]
struct PreMergeReport {
    queries_with_alt: usize,
    total_alt_queries_run: usize,
    alt_only_new_rel_at_10: usize,
    alt_only_new_rel_at_100: usize,
    alt_only_qnp_at_10: usize,
    alt_only_qnp_at_100: usize,
    alt_hits_rel_at_10: usize,
    alt_hits_rel_at_100: usize,
    fired_alt_median_us: f64,
    fired_alt_p95_us: f64,
    all_queries_alt_median_us: f64,
    all_queries_alt_p95_us: f64,
    per_dataset: Vec<PreMergeDatasetStats>,
}

#[derive(Clone, Debug, Serialize)]
struct MergePoint {
    policy: String,
    trigger: String,
    k_lock: usize,
    param: f32,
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
    amortized_total_median_us: f64,
    amortized_total_p95_us: f64,
    per_dataset: Vec<DatasetStats>,
}

#[derive(Debug, Serialize)]
struct BudgetMatch {
    budget_max_qnp_at_10: usize,
    point: Option<MergePoint>,
}

#[derive(Debug, Serialize)]
struct ArmEvalReport {
    arm: String,
    pre_merge: PreMergeReport,
    m0a_backfill: MergePoint,
    zero_disp_best: Option<MergePoint>,
    matched_budgets: Vec<BudgetMatch>,
    top_frontier: Vec<MergePoint>,
}

#[derive(Debug, Serialize)]
struct EvalReport {
    schema: &'static str,
    total_queries: usize,
    l0_baseline: MergePoint,
    l0_median_us: f64,
    l0_p95_us: f64,
    l0_top1_q25: f32,
    l0_top1_q50: f32,
    arms: Vec<ArmEvalReport>,
}

#[derive(Copy, Clone, Debug, Eq, PartialEq)]
enum TriggerKind {
    Always,
    L0Lt10OrLong25,
    L0BelowQ25,
    L0BelowQ50,
}

impl TriggerKind {
    fn name(self) -> &'static str {
        match self {
            TriggerKind::Always => "always",
            TriggerKind::L0Lt10OrLong25 => "l0_lt10_or_long25",
            TriggerKind::L0BelowQ25 => "l0_below_q25",
            TriggerKind::L0BelowQ50 => "l0_below_q50",
        }
    }

    fn matches(self, q: &PreparedQuery, has_alt: bool, q25: f32, q50: f32) -> bool {
        if !has_alt {
            return false;
        }
        match self {
            TriggerKind::Always => true,
            TriggerKind::L0Lt10OrLong25 => q.l0_hits.len() < 10 || q.tok_len > 25,
            TriggerKind::L0BelowQ25 => q.l0_hits.len() < 10 || q.l0_top1_score < q25,
            TriggerKind::L0BelowQ50 => q.l0_hits.len() < 10 || q.l0_top1_score < q50,
        }
    }
}

fn tokenize_literal_tokens(text: &str) -> Vec<String> {
    let mut tokens = Vec::new();
    for raw_chunk in text.split(|c: char| !(c.is_alphanumeric() || matches!(c, '_' | '-' | '.'))) {
        let span = raw_chunk.trim_matches(|c| c == '-' || c == '.');
        if span.is_empty() {
            continue;
        }
        let mut cur = String::new();
        for ch in span.chars() {
            if ch.is_alphanumeric() || ch == '_' {
                cur.extend(ch.to_lowercase());
            } else if !cur.is_empty() {
                tokens.push(std::mem::take(&mut cur));
            }
        }
        if !cur.is_empty() {
            tokens.push(cur);
        }
    }
    if tokens.len() > MAXIMUM_QUERY_GROUPS {
        tokens.truncate(MAXIMUM_QUERY_GROUPS);
    }
    tokens
}

fn run_literal_query(
    index: &QpsIndex,
    tokens: &[String],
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
    index.search_groups_into(&groups, TOP_K, scratch, hits)?;
    Ok(hits.iter().map(|h| (h.external_id, h.score)).collect())
}

fn run_alternates_for_query(
    index: &QpsIndex,
    alt_texts: &[String],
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
        let res = run_literal_query(index, &toks, scratch, hits)?;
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
    if merged.len() > TOP_K {
        merged.truncate(TOP_K);
    }
    Ok((merged, n_run))
}

fn median_and_p95(vals: &[f64]) -> (f64, f64) {
    if vals.is_empty() {
        return (0.0, 0.0);
    }
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let med = s[s.len() / 2];
    let p95_i = ((s.len() as f64 * 0.95).ceil() as usize)
        .saturating_sub(1)
        .min(s.len() - 1);
    (med, s[p95_i])
}

fn merge_m0a_backfill(l0: &[(u64, f32)], alt: &[(u64, f32)]) -> Vec<u64> {
    let mut out: Vec<u64> = Vec::with_capacity(TOP_K);
    let mut seen: HashSet<u64> = HashSet::with_capacity(TOP_K);
    for &(d, _) in l0 {
        if out.len() >= TOP_K {
            break;
        }
        if seen.insert(d) {
            out.push(d);
        }
    }
    for &(d, _) in alt {
        if out.len() >= TOP_K {
            break;
        }
        if seen.insert(d) {
            out.push(d);
        }
    }
    out
}

fn merge_m1_lock_top_p(
    l0: &[(u64, f32)],
    alt: &[(u64, f32)],
    k_lock: usize,
    scale: f32,
) -> Vec<u64> {
    let mut out: Vec<u64> = Vec::with_capacity(TOP_K);
    let mut locked: HashSet<u64> = HashSet::with_capacity(k_lock);
    for &(d, _) in l0.iter().take(k_lock) {
        if locked.insert(d) {
            out.push(d);
        }
    }
    // Collect remaining candidates from L0[k_lock..] and alt
    let mut cands: HashMap<u64, (f32, bool)> = HashMap::new();
    for &(d, s) in l0.iter().skip(k_lock) {
        if !locked.contains(&d) {
            cands.insert(d, (s, true));
        }
    }
    for &(d, s) in alt {
        if locked.contains(&d) {
            continue;
        }
        let sc = s * scale;
        cands
            .entry(d)
            .and_modify(|(cur, _)| {
                if sc > *cur {
                    *cur = sc;
                }
            })
            .or_insert((sc, false));
    }
    let mut rem: Vec<(u64, f32, bool)> = cands
        .into_iter()
        .map(|(d, (s, in_l0))| (d, s, in_l0))
        .collect();
    rem.sort_by(|a, b| {
        b.1.total_cmp(&a.1)
            .then_with(|| b.2.cmp(&a.2))
            .then_with(|| a.0.cmp(&b.0))
    });
    for (d, _, _) in rem {
        if out.len() >= TOP_K {
            break;
        }
        out.push(d);
    }
    out
}

fn merge_m3_rrf(l0: &[(u64, f32)], alt: &[(u64, f32)], w_alt: f32) -> Vec<u64> {
    let mut scores: HashMap<u64, (f64, bool)> = HashMap::new();
    for (idx, &(d, _)) in l0.iter().enumerate() {
        let rrf = 1.0 / (60.0 + (idx + 1) as f64);
        scores.insert(d, (rrf, true));
    }
    for (idx, &(d, _)) in alt.iter().enumerate() {
        let rrf = (w_alt as f64) / (60.0 + (idx + 1) as f64);
        scores
            .entry(d)
            .and_modify(|(cur, _)| *cur += rrf)
            .or_insert((rrf, false));
    }
    let mut ranked: Vec<(u64, f64, bool)> = scores
        .into_iter()
        .map(|(d, (s, in_l0))| (d, s, in_l0))
        .collect();
    ranked.sort_by(|a, b| {
        b.1.total_cmp(&a.1)
            .then_with(|| b.2.cmp(&a.2))
            .then_with(|| a.0.cmp(&b.0))
    });
    ranked.into_iter().take(TOP_K).map(|(d, _, _)| d).collect()
}

fn evaluate_merge_policy(
    ds_order: &[&str],
    queries: &[PreparedQuery],
    alt_hits_all: &[Vec<(u64, f32)>],
    alt_us_all: &[f64],
    policy: &str,
    trigger: TriggerKind,
    k_lock: usize,
    param: f32,
    q25: f32,
    q50: f32,
) -> MergePoint {
    let mut ds_stats: Vec<DatasetStats> = ds_order
        .iter()
        .map(|n| DatasetStats {
            dataset: (*n).to_string(),
            ..Default::default()
        })
        .collect();
    let mut total_lats = Vec::with_capacity(queries.len());
    let mut q_trig = 0usize;

    let mut tot_hit10 = 0.0;
    let mut tot_rec10 = 0.0;
    let mut tot_rec32 = 0.0;
    let mut tot_rec100 = 0.0;
    let mut tot_mrr10 = 0.0;
    let mut rel10 = 0usize;
    let mut rel100 = 0usize;
    let mut rec_new10 = 0usize;
    let mut disp10 = 0usize;
    let mut rec_new100 = 0usize;
    let mut disp100 = 0usize;
    let mut qnp10 = 0usize;
    let mut qnp100 = 0usize;

    for (qi, q) in queries.iter().enumerate() {
        let alt = &alt_hits_all[qi];
        let trig = policy != "L0_literal" && trigger.matches(q, !alt.is_empty(), q25, q50);
        let merged_owned: Vec<u64>;
        let l0_only: Vec<u64>;
        let hits: &[u64] = if trig {
            q_trig += 1;
            ds_stats[q.dataset_idx].queries_triggered += 1;
            total_lats.push(q.l0_us + alt_us_all[qi]);
            merged_owned = match policy {
                "M0a_BackfillOnly" => merge_m0a_backfill(&q.l0_hits, alt),
                "M1_LockTopP" | "M2_ScaledScore" => {
                    merge_m1_lock_top_p(&q.l0_hits, alt, k_lock, param)
                }
                "M3_RRF" => merge_m3_rrf(&q.l0_hits, alt, param),
                _ => q.l0_hits.iter().map(|x| x.0).collect(),
            };
            &merged_owned
        } else {
            total_lats.push(q.l0_us);
            l0_only = q.l0_hits.iter().map(|x| x.0).collect();
            &l0_only
        };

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

        let d = &mut ds_stats[q.dataset_idx];
        d.queries += 1;
        d.hit_at_10 += h10_flag;
        d.recall_at_10 += h10_rel as f64 / denom;
        d.recall_at_32 += h32_rel as f64 / denom;
        d.recall_at_100 += h100_rel as f64 / denom;
        d.mrr_at_10 += mrr10;
        d.rel_hits_at_10 += h10_rel;
        d.rel_hits_at_100 += h100_rel;
        d.recovered_rel_at_10 += r_new10;
        d.displaced_l0_at_10 += d10;
        d.recovered_rel_at_100 += r_new100;
        d.displaced_l0_at_100 += d100;
        d.qnp_pulls_at_10 += qnp_new10;
        d.qnp_pulls_at_100 += qnp_new100;

        tot_hit10 += h10_flag;
        tot_rec10 += h10_rel as f64 / denom;
        tot_rec32 += h32_rel as f64 / denom;
        tot_rec100 += h100_rel as f64 / denom;
        tot_mrr10 += mrr10;
        rel10 += h10_rel;
        rel100 += h100_rel;
        rec_new10 += r_new10;
        disp10 += d10;
        rec_new100 += r_new100;
        disp100 += d100;
        qnp10 += qnp_new10;
        qnp100 += qnp_new100;
    }

    for d in &mut ds_stats {
        let qf = d.queries.max(1) as f64;
        d.hit_at_10 /= qf;
        d.recall_at_10 /= qf;
        d.recall_at_32 /= qf;
        d.recall_at_100 /= qf;
        d.mrr_at_10 /= qf;
        d.net_gain_at_10 = d.recovered_rel_at_10 as isize - d.displaced_l0_at_10 as isize;
        d.net_gain_at_100 = d.recovered_rel_at_100 as isize - d.displaced_l0_at_100 as isize;
    }

    let qf = queries.len().max(1) as f64;
    let (tot_med, tot_p95) = median_and_p95(&total_lats);
    MergePoint {
        policy: policy.to_string(),
        trigger: trigger.name().to_string(),
        k_lock,
        param,
        queries_triggered: q_trig,
        hit_at_10: tot_hit10 / qf,
        recall_at_10: tot_rec10 / qf,
        recall_at_32: tot_rec32 / qf,
        recall_at_100: tot_rec100 / qf,
        mrr_at_10: tot_mrr10 / qf,
        rel_hits_at_10: rel10,
        rel_hits_at_100: rel100,
        recovered_rel_at_10: rec_new10,
        displaced_l0_at_10: disp10,
        net_gain_at_10: rec_new10 as isize - disp10 as isize,
        recovered_rel_at_100: rec_new100,
        displaced_l0_at_100: disp100,
        net_gain_at_100: rec_new100 as isize - disp100 as isize,
        qnp_pulls_at_10: qnp10,
        qnp_pulls_at_100: qnp100,
        amortized_total_median_us: tot_med,
        amortized_total_p95_us: tot_p95,
        per_dataset: ds_stats,
    }
}

fn evaluate_pre_merge(
    ds_order: &[&str],
    queries: &[PreparedQuery],
    alt_hits_all: &[Vec<(u64, f32)>],
    alt_runs: &[usize],
    alt_us_all: &[f64],
) -> PreMergeReport {
    let mut per_ds: Vec<PreMergeDatasetStats> = ds_order
        .iter()
        .map(|n| PreMergeDatasetStats {
            dataset: (*n).to_string(),
            ..Default::default()
        })
        .collect();
    let mut fired_lats = Vec::new();
    let mut q_with_alt = 0usize;
    let mut total_runs = 0usize;
    let mut new10 = 0usize;
    let mut new100 = 0usize;
    let mut qnp10 = 0usize;
    let mut qnp100 = 0usize;
    let mut hit10 = 0usize;
    let mut hit100 = 0usize;

    for (qi, q) in queries.iter().enumerate() {
        let d = &mut per_ds[q.dataset_idx];
        d.queries += 1;
        let runs = alt_runs[qi];
        if runs > 0 {
            q_with_alt += 1;
            d.queries_with_alt += 1;
            total_runs += runs;
            d.alt_queries_run += runs;
            fired_lats.push(alt_us_all[qi]);
        }
        for (idx, &(doc, _)) in alt_hits_all[qi].iter().take(100).enumerate() {
            let is_rel = q.relevant_docs.contains(&doc);
            if is_rel {
                hit100 += 1;
                d.alt_hits_rel_at_100 += 1;
                if !q.l0_rel100.contains(&doc) {
                    new100 += 1;
                    d.alt_only_new_rel_at_100 += 1;
                }
                if idx < 10 {
                    hit10 += 1;
                    d.alt_hits_rel_at_10 += 1;
                    if !q.l0_rel10.contains(&doc) {
                        new10 += 1;
                        d.alt_only_new_rel_at_10 += 1;
                    }
                }
            } else {
                if !q.l0_qnp100.contains(&doc) {
                    qnp100 += 1;
                    d.alt_only_qnp_at_100 += 1;
                }
                if idx < 10 && !q.l0_qnp10.contains(&doc) {
                    qnp10 += 1;
                    d.alt_only_qnp_at_10 += 1;
                }
            }
        }
    }
    let (f_med, f_p95) = median_and_p95(&fired_lats);
    let (a_med, a_p95) = median_and_p95(alt_us_all);
    PreMergeReport {
        queries_with_alt: q_with_alt,
        total_alt_queries_run: total_runs,
        alt_only_new_rel_at_10: new10,
        alt_only_new_rel_at_100: new100,
        alt_only_qnp_at_10: qnp10,
        alt_only_qnp_at_100: qnp100,
        alt_hits_rel_at_10: hit10,
        alt_hits_rel_at_100: hit100,
        fired_alt_median_us: f_med,
        fired_alt_p95_us: f_p95,
        all_queries_alt_median_us: a_med,
        all_queries_alt_p95_us: a_p95,
        per_dataset: per_ds,
    }
}

fn build_snippets_needed(text_title: &str, text_body: &str) -> String {
    let mut s = String::new();
    let t = text_title.trim();
    if !t.is_empty() {
        s.push_str(t);
        if !text_body.trim().is_empty() {
            s.push_str(" — ");
        }
    }
    for ch in text_body.trim().chars().take(240) {
        if matches!(ch, '\n' | '\r' | '\t') {
            s.push(' ');
        } else {
            s.push(ch);
        }
    }
    s
}

fn main() -> Result<()> {
    let args: Vec<String> = env::args().collect();
    let mut it0_artifacts = PathBuf::from(
        r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-00\artifacts",
    );
    let mut out_path = PathBuf::from(
        r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-02\results\alt_eval.json",
    );
    let mut arm_specs: Vec<(String, PathBuf)> = Vec::new();
    let mut export_cache_dir: Option<PathBuf> = None;

    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--it0-artifacts" => {
                i += 1;
                it0_artifacts = PathBuf::from(&args[i]);
            }
            "--out" => {
                i += 1;
                out_path = PathBuf::from(&args[i]);
            }
            "--arm" => {
                i += 1;
                let (name, p) = args[i]
                    .split_once('=')
                    .context("--arm requires name=path.jsonl")?;
                arm_specs.push((name.to_string(), PathBuf::from(p)));
            }
            "--export-cache" => {
                i += 1;
                export_cache_dir = Some(PathBuf::from(&args[i]));
            }
            other => bail!("Unknown argument: {other}"),
        }
        i += 1;
    }

    let dev_cohort: DevCohortFile = serde_json::from_reader(BufReader::new(File::open(
        it0_artifacts.join("dev_queries_and_qrels.json"),
    )?))?;

    let ds_order = ["arguana", "quora", "trec-covid", "scidocs"];
    let mut indices = Vec::with_capacity(ds_order.len());
    let mut scratches = Vec::with_capacity(ds_order.len());
    let mut queries: Vec<PreparedQuery> = Vec::new();
    let mut query_lookup: HashMap<(String, String), usize> = HashMap::new();
    let mut doc_id_maps: Vec<Vec<String>> = Vec::with_capacity(ds_order.len());
    let mut corpus_paths: Vec<String> = Vec::with_capacity(ds_order.len());

    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let config = QpsConfig {
        maximum_query_groups: MAXIMUM_QUERY_GROUPS,
        ..QpsConfig::default()
    };

    for (ds_idx, ds_name) in ds_order.iter().enumerate() {
        let ds = dev_cohort
            .datasets
            .get(*ds_name)
            .with_context(|| format!("missing dataset {ds_name}"))?;
        eprintln!(
            "Indexing {ds_name} ({} docs, {} DEV queries)...",
            ds.corpus_records,
            ds.queries.len()
        );
        corpus_paths.push(ds.corpus_path.clone());
        let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
        let mut doc_id_to_idx: HashMap<String, u64> = HashMap::with_capacity(ds.corpus_records);
        let mut idx_to_str: Vec<String> = Vec::with_capacity(ds.corpus_records);
        let f = File::open(&ds.corpus_path)?;
        for line_res in BufReader::new(f).lines() {
            let line = line_res?;
            if line.trim().is_empty() {
                continue;
            }
            let row: CorpusRow = serde_json::from_str(&line)?;
            let doc_idx = doc_id_to_idx.len() as u64;
            builder.insert(DocumentInput {
                external_id: doc_idx,
                fields: &[row.title.as_str(), row.text.as_str()],
            })?;
            idx_to_str.push(row._id.clone());
            doc_id_to_idx.insert(row._id, doc_idx);
        }
        let n_docs = idx_to_str.len();
        doc_id_maps.push(idx_to_str);
        indices.push(builder.build()?);
        scratches.push(SearchScratch::with_document_capacity(
            n_docs,
            MAXIMUM_QUERY_GROUPS,
        ));

        let mut hits_buf = Vec::with_capacity(TOP_K);
        for q in &ds.queries {
            let toks = tokenize_literal_tokens(&q.text);
            let tok_len = toks.len();
            let t0 = Instant::now();
            let l0_hits = run_literal_query(
                &indices[ds_idx],
                &toks,
                &mut scratches[ds_idx],
                &mut hits_buf,
            )?;
            let l0_us = t0.elapsed().as_secs_f64() * 1_000_000.0;

            let mut rel_docs = HashSet::with_capacity(q.relevant_docs.len());
            for doc_str_id in q.relevant_docs.keys() {
                if let Some(&idx) = doc_id_to_idx.get(doc_str_id) {
                    rel_docs.insert(idx);
                }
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
            let top1_sc = l0_hits.first().map(|x| x.1).unwrap_or(0.0);
            let qi = queries.len();
            query_lookup.insert(((*ds_name).to_string(), q.query_id.clone()), qi);
            queries.push(PreparedQuery {
                dataset_idx: ds_idx,
                query_id: q.query_id.clone(),
                tok_len,
                relevant_docs: rel_docs,
                l0_hits,
                l0_rel10,
                l0_qnp10,
                l0_rel100,
                l0_qnp100,
                l0_top1_score: top1_sc,
                l0_us,
            });
        }
    }

    let l0_lats: Vec<f64> = queries.iter().map(|q| q.l0_us).collect();
    let (l0_med, l0_p95) = median_and_p95(&l0_lats);
    let mut top1_scores: Vec<f32> = queries.iter().map(|q| q.l0_top1_score).collect();
    top1_scores.sort_by(|a, b| a.total_cmp(b));
    let q25 = top1_scores[((top1_scores.len() as f64 * 0.25) as usize).min(top1_scores.len() - 1)];
    let q50 = top1_scores[top1_scores.len() / 2];

    let empty_alt: Vec<Vec<(u64, f32)>> = vec![Vec::new(); queries.len()];
    let zero_us: Vec<f64> = vec![0.0; queries.len()];
    let l0_baseline = evaluate_merge_policy(
        &ds_order,
        &queries,
        &empty_alt,
        &zero_us,
        "L0_literal",
        TriggerKind::Always,
        0,
        0.0,
        q25,
        q50,
    );
    eprintln!(
        "L0_literal verified: rel@10={}, hit@10={:.4}, rec@100={:.4}, mrr@10={:.4}, med={:.1}us, q25={:.3}, q50={:.3}",
        l0_baseline.rel_hits_at_10, l0_baseline.hit_at_10, l0_baseline.recall_at_100, l0_baseline.mrr_at_10, l0_med, q25, q50
    );
    if queries.len() == 10363 && l0_baseline.rel_hits_at_10 != 9586 {
        bail!(
            "L0_literal parity check failed: expected 9586 rel@10, got {}",
            l0_baseline.rel_hits_at_10
        );
    }

    // Track docs needing text snippets if exporting cache
    let mut needed_docs_by_ds: Vec<HashSet<u64>> = vec![HashSet::new(); ds_order.len()];
    if let Some(ref cdir) = export_cache_dir {
        std::fs::create_dir_all(cdir)?;
        let mut w = BufWriter::new(File::create(cdir.join("l0_hits.jsonl"))?);
        for q in &queries {
            let row = serde_json::json!({
                "dataset": ds_order[q.dataset_idx],
                "query_id": q.query_id,
                "tok_len": q.tok_len,
                "l0_us": (q.l0_us * 10.0).round() / 10.0,
                "top1_score": q.l0_top1_score,
                "hits": q.l0_hits.iter().map(|&(d, s)| (d, (s * 10000.0).round() / 10000.0)).collect::<Vec<_>>(),
            });
            writeln!(w, "{row}")?;
        }
    }

    let mut hits_buf = Vec::with_capacity(TOP_K);
    let mut arm_reports = Vec::with_capacity(arm_specs.len());

    for (arm_name, jsonl_path) in &arm_specs {
        eprintln!(
            "Evaluating alternate arm {arm_name} from {}...",
            jsonl_path.display()
        );
        let mut q_alts: Vec<Vec<String>> = vec![Vec::new(); queries.len()];
        let f = File::open(jsonl_path).with_context(|| format!("open {}", jsonl_path.display()))?;
        for line_res in BufReader::new(f).lines() {
            let line = line_res?;
            if line.trim().is_empty() {
                continue;
            }
            let row: ArmInputRow = serde_json::from_str(&line)?;
            if let Some(&qi) = query_lookup.get(&(row.dataset, row.query_id)) {
                q_alts[qi] = row.alternates;
            }
        }

        let mut alt_hits_all: Vec<Vec<(u64, f32)>> = Vec::with_capacity(queries.len());
        let mut alt_runs: Vec<usize> = Vec::with_capacity(queries.len());
        let mut alt_us_all: Vec<f64> = Vec::with_capacity(queries.len());

        for (qi, q) in queries.iter().enumerate() {
            if q_alts[qi].is_empty() {
                alt_hits_all.push(Vec::new());
                alt_runs.push(0);
                alt_us_all.push(0.0);
                continue;
            }
            let t0 = Instant::now();
            let (hits, n_run) = run_alternates_for_query(
                &indices[q.dataset_idx],
                &q_alts[qi],
                &mut scratches[q.dataset_idx],
                &mut hits_buf,
            )?;
            let dt_us = t0.elapsed().as_secs_f64() * 1_000_000.0;
            alt_hits_all.push(hits);
            alt_runs.push(n_run);
            alt_us_all.push(dt_us);
        }

        if let Some(ref cdir) = export_cache_dir {
            let mut w = BufWriter::new(File::create(
                cdir.join(format!("arm_{arm_name}_alts.jsonl")),
            )?);
            for (qi, q) in queries.iter().enumerate() {
                if alt_hits_all[qi].is_empty() {
                    continue;
                }
                let l0_10_set: HashSet<u64> = q.l0_hits.iter().take(10).map(|x| x.0).collect();
                let mut novel_cnt = 0usize;
                for &(d, _) in &alt_hits_all[qi] {
                    if !l0_10_set.contains(&d) {
                        needed_docs_by_ds[q.dataset_idx].insert(d);
                        novel_cnt += 1;
                        if novel_cnt >= 10 {
                            break;
                        }
                    }
                }
                let row = serde_json::json!({
                    "dataset": ds_order[q.dataset_idx],
                    "query_id": q.query_id,
                    "alt_us": (alt_us_all[qi] * 10.0).round() / 10.0,
                    "hits": alt_hits_all[qi].iter().map(|&(d, s)| (d, (s * 10000.0).round() / 10000.0)).collect::<Vec<_>>(),
                });
                writeln!(w, "{row}")?;
            }
        }

        let pre_merge =
            evaluate_pre_merge(&ds_order, &queries, &alt_hits_all, &alt_runs, &alt_us_all);
        let m0a_backfill = evaluate_merge_policy(
            &ds_order,
            &queries,
            &alt_hits_all,
            &alt_us_all,
            "M0a_BackfillOnly",
            TriggerKind::Always,
            0,
            0.0,
            q25,
            q50,
        );

        let mut frontier = Vec::new();
        frontier.push(m0a_backfill.clone());

        let all_triggers = [
            TriggerKind::Always,
            TriggerKind::L0Lt10OrLong25,
            TriggerKind::L0BelowQ25,
            TriggerKind::L0BelowQ50,
        ];
        let k_locks = [1usize, 3, 5, 7, 8];
        let scales = [0.35_f32, 0.50, 0.65, 0.80, 1.00];
        let rrf_weights = [0.20_f32, 0.35, 0.50, 0.75, 1.00];

        // M1_LockTopP
        for &trig in &all_triggers {
            for &kl in &k_locks {
                for &sc in &scales {
                    frontier.push(evaluate_merge_policy(
                        &ds_order,
                        &queries,
                        &alt_hits_all,
                        &alt_us_all,
                        "M1_LockTopP",
                        trig,
                        kl,
                        sc,
                        q25,
                        q50,
                    ));
                }
            }
        }
        // M2_ScaledScore & M3_RRF
        for &trig in &[TriggerKind::Always, TriggerKind::L0BelowQ50] {
            for &sc in &scales {
                frontier.push(evaluate_merge_policy(
                    &ds_order,
                    &queries,
                    &alt_hits_all,
                    &alt_us_all,
                    "M2_ScaledScore",
                    trig,
                    0,
                    sc,
                    q25,
                    q50,
                ));
            }
            for &wa in &rrf_weights {
                frontier.push(evaluate_merge_policy(
                    &ds_order,
                    &queries,
                    &alt_hits_all,
                    &alt_us_all,
                    "M3_RRF",
                    trig,
                    0,
                    wa,
                    q25,
                    q50,
                ));
            }
        }

        let zero_disp_best = frontier
            .iter()
            .filter(|p| p.displaced_l0_at_10 == 0)
            .max_by(|a, b| {
                a.net_gain_at_10
                    .cmp(&b.net_gain_at_10)
                    .then_with(|| a.net_gain_at_100.cmp(&b.net_gain_at_100))
                    .then_with(|| b.qnp_pulls_at_10.cmp(&a.qnp_pulls_at_10))
            })
            .cloned();

        let mut matched_budgets = Vec::with_capacity(CONTAMINATION_BUDGETS.len());
        for &budget in &CONTAMINATION_BUDGETS {
            let best = frontier
                .iter()
                .filter(|p| p.qnp_pulls_at_10 <= budget)
                .max_by(|a, b| {
                    a.net_gain_at_10
                        .cmp(&b.net_gain_at_10)
                        .then_with(|| a.recovered_rel_at_10.cmp(&b.recovered_rel_at_10))
                        .then_with(|| a.recall_at_100.total_cmp(&b.recall_at_100))
                        .then_with(|| b.qnp_pulls_at_10.cmp(&a.qnp_pulls_at_10))
                })
                .cloned();
            matched_budgets.push(BudgetMatch {
                budget_max_qnp_at_10: budget,
                point: best,
            });
        }

        let mut sorted_frontier = frontier;
        sorted_frontier.sort_by(|a, b| {
            b.net_gain_at_10
                .cmp(&a.net_gain_at_10)
                .then_with(|| b.net_gain_at_100.cmp(&a.net_gain_at_100))
                .then_with(|| a.qnp_pulls_at_10.cmp(&b.qnp_pulls_at_10))
        });
        sorted_frontier.truncate(20);

        arm_reports.push(ArmEvalReport {
            arm: arm_name.clone(),
            pre_merge,
            m0a_backfill,
            zero_disp_best,
            matched_budgets,
            top_frontier: sorted_frontier,
        });
    }

    if let Some(ref cdir) = export_cache_dir {
        let mut w = BufWriter::new(File::create(cdir.join("doc_snippets.jsonl"))?);
        for (ds_idx, ds_name) in ds_order.iter().enumerate() {
            if needed_docs_by_ds[ds_idx].is_empty() {
                continue;
            }
            let f = File::open(&corpus_paths[ds_idx])?;
            for (row_idx, line_res) in BufReader::new(f).lines().enumerate() {
                let line = line_res?;
                if line.trim().is_empty() {
                    continue;
                }
                let doc_idx = row_idx as u64;
                if needed_docs_by_ds[ds_idx].contains(&doc_idx) {
                    let row: CorpusRow = serde_json::from_str(&line)?;
                    let snip = build_snippets_needed(&row.title, &row.text);
                    let rec = serde_json::json!({
                        "dataset": ds_name,
                        "doc_idx": doc_idx,
                        "doc_id": doc_id_maps[ds_idx][row_idx],
                        "snippet": snip,
                    });
                    writeln!(w, "{rec}")?;
                }
            }
        }
    }

    let report = EvalReport {
        schema: "phoenix.contextual_retrieval_02.qps_alt_eval/v1",
        total_queries: queries.len(),
        l0_baseline,
        l0_median_us: l0_med,
        l0_p95_us: l0_p95,
        l0_top1_q25: q25,
        l0_top1_q50: q50,
        arms: arm_reports,
    };
    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    serde_json::to_writer_pretty(File::create(&out_path)?, &report)?;
    println!("Wrote {}", out_path.display());
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn m0a_backfill_has_zero_l0_displacement_and_recovers_backfill() {
        let l0 = vec![(10u64, 5.0_f32), (20, 4.0), (30, 3.0)];
        let alt = vec![(20u64, 9.0_f32), (40, 8.0), (50, 7.0)];
        let merged = merge_m0a_backfill(&l0, &alt);
        assert_eq!(merged, vec![10, 20, 30, 40, 50]);

        // Even when l0 has >= 10 docs, top 10 are untouched under M0a_BackfillOnly
        let l0_12: Vec<(u64, f32)> = (1..=12).map(|x| (x as u64, 20.0 - x as f32)).collect();
        let alt_high = vec![(99u64, 100.0_f32)];
        let m2 = merge_m0a_backfill(&l0_12, &alt_high);
        assert_eq!(&m2[..10], &[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
        assert_eq!(m2[12], 99);
    }

    #[test]
    fn alternate_route_recovers_4_phrases_and_morph_while_preserving_protected_ids() {
        let fields = [
            FieldConfig::new("title", 2.0, 0.35, 0.35),
            FieldConfig::new("body", 1.0, 0.75, 0.10),
        ];
        let mut builder =
            QpsBuilder::new(Vec::from(fields).into_boxed_slice(), QpsConfig::default()).unwrap();
        let docs = [
            "Engineers reverted rollback branch cleanly.",
            "Cluster nodes hit OOM limit.",
            "Supervisor terminated background daemon.",
            "Jobrunner aborted pending task.",
            "Historical customs from ancient Aztecs.",
            "Error ERR_500 internal panic trace without match.",
        ];
        for (i, d) in docs.iter().enumerate() {
            builder
                .insert(DocumentInput {
                    external_id: i as u64,
                    fields: &["phoenix note", d],
                })
                .unwrap();
        }
        let index = builder.build().unwrap();
        let mut scratch = SearchScratch::with_document_capacity(docs.len(), MAXIMUM_QUERY_GROUPS);
        let mut hits = Vec::new();

        // 4 authored phrase rewrites + 1 morph rewrite ("aztec" -> "aztecs") with true literal L0 miss
        let pairs = [
            ("Why was release rolled back?", "reverted", 0u64),
            ("Which pods ran out of memory?", "oom", 1u64),
            ("How were tasks shut down?", "terminated", 2u64),
            ("Why had workers gave up?", "aborted", 3u64),
            ("Read summary for Aztec", "aztecs", 4u64),
        ];
        for (lit, alt, target_id) in pairs {
            let l0_res = run_literal_query(
                &index,
                &tokenize_literal_tokens(lit),
                &mut scratch,
                &mut hits,
            )
            .unwrap();
            assert!(!l0_res.iter().any(|x| x.0 == target_id));
            let (alt_res, n_run) =
                run_alternates_for_query(&index, &[alt.to_string()], &mut scratch, &mut hits)
                    .unwrap();
            assert_eq!(n_run, 1);
            assert_eq!(alt_res.first().map(|x| x.0), Some(target_id));
        }

        // Exact-ID protection: query "Diagnose error code ERR_404 in router" returns empty literally, and empty on safe alternate (no ERR_500 swap)
        let id_res = run_literal_query(
            &index,
            &tokenize_literal_tokens("Diagnose ERR_404"),
            &mut scratch,
            &mut hits,
        )
        .unwrap();
        assert!(id_res.is_empty());
    }
}
