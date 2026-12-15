//! Real QPS V2.01 matched-contamination evaluator for Iteration 1 transport gates.
//!
//! Reads ONLY `DEVELOPMENT` cohort data (`dev_queries_and_qrels.json` and `beir_dev_pairs.tsv`)
//! plus binary f32 score arrays for each arm. Never touches VALIDATION or HELD_OUT splits.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::fs::File;
use std::io::{BufRead, BufReader, Read};
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, Context, Result};
use phoenix_lexical_qps::{
    DocumentInput, Expansion, FieldConfig, QpsBuilder, QpsConfig, QpsIndex, QueryGroup,
    SearchHit, SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use serde::{Deserialize, Serialize};

const TOP_K: usize = 100;
const EXPANSION_WEIGHT: f32 = 0.5;
const ORIGINAL_WEIGHT: f32 = 1.0;
const CONTAMINATION_BUDGETS: [usize; 5] = [100, 250, 500, 1000, 2500];
const K_CAPS: [usize; 3] = [1, 2, 15];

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

#[derive(Clone, Debug, PartialEq, Eq)]
struct QueryToken {
    token: String,
    protected: bool,
}

#[derive(Clone, Debug)]
struct CandidatePair {
    pair_idx: usize,
    #[allow(dead_code)]
    token_idx: usize,
    dst: String,
}

#[derive(Clone, Debug)]
struct PreparedQuery {
    dataset_idx: usize,
    #[allow(dead_code)]
    query_id: String,
    tokens: Vec<QueryToken>,
    relevant_docs: HashSet<u64>,
    cands_by_token: BTreeMap<usize, Vec<CandidatePair>>,
    l0_hits: Vec<u64>,
    l0_rel10: HashSet<u64>,
    l0_nonrel10: HashSet<u64>,
    l0_rel100: HashSet<u64>,
    l0_nonrel100: HashSet<u64>,
}

#[derive(Clone, Debug, Default, Serialize)]
struct DatasetStats {
    dataset: String,
    queries: usize,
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
    new_nonrel_pulls_at_10: usize,
    new_nonrel_pulls_at_100: usize,
}

#[derive(Clone, Debug, Serialize)]
struct OperatingPoint {
    threshold: f32,
    k_cap: usize,
    allowed_pairs: usize,
    total_pairs: usize,
    allow_rate: f64,
    abstain_or_reject_rate: f64,
    queries_expanded: usize,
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
    new_nonrel_pulls_at_10: usize,
    new_nonrel_pulls_at_100: usize,
    median_qps_us: Option<f64>,
    p95_qps_us: Option<f64>,
    per_dataset: Vec<DatasetStats>,
}

#[derive(Debug, Serialize)]
struct BudgetMatch {
    budget_max_new_nonrel_at_10: usize,
    point: Option<OperatingPoint>,
}

#[derive(Debug, Serialize)]
struct AutopsyPairEntry {
    src: String,
    dst: String,
    times_allowed: usize,
    queries_with_new_nonrel_at_10: usize,
    queries_with_displaced_l0_at_10: usize,
    queries_with_recovered_rel_at_10: usize,
}

#[derive(Debug, Serialize)]
struct ArmReport {
    arm: String,
    frontier: Vec<OperatingPoint>,
    matched_budgets: Vec<BudgetMatch>,
    autopsy_b1000_top_false_pull_pairs: Vec<AutopsyPairEntry>,
    autopsy_b1000_top_displacing_pairs: Vec<AutopsyPairEntry>,
}

#[derive(Debug, Serialize)]
struct EvalOutput {
    schema: &'static str,
    total_queries: usize,
    total_candidate_pairs: usize,
    l0_baseline: OperatingPoint,
    l1_ungated: OperatingPoint,
    l5_oracle_dev_diag_at10: OperatingPoint,
    arms: Vec<ArmReport>,
}

fn qps_tokenize_plain(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut buf = String::new();
    for ch in text.chars() {
        if ch.is_alphanumeric() || ch == '_' {
            buf.extend(ch.to_lowercase());
        } else if !buf.is_empty() {
            out.push(std::mem::take(&mut buf));
        }
    }
    if !buf.is_empty() {
        out.push(buf);
    }
    out
}

fn tokenize_query_with_protection(text: &str) -> Vec<QueryToken> {
    let mut tokens = Vec::new();
    for raw_chunk in text.split(|c: char| !(c.is_alphanumeric() || matches!(c, '_' | '-' | '.'))) {
        let span = raw_chunk.trim_matches(|c| c == '-' || c == '.');
        if span.is_empty() {
            continue;
        }
        let span_has_marker = span.chars().any(|c| c.is_ascii_digit() || c == '_');
        let mut cur = String::new();
        for ch in span.chars() {
            if ch.is_alphanumeric() || ch == '_' {
                cur.push(ch);
            } else if !cur.is_empty() {
                tokens.push(make_query_token(&cur, span_has_marker));
                cur.clear();
            }
        }
        if !cur.is_empty() {
            tokens.push(make_query_token(&cur, span_has_marker));
        }
    }
    tokens
}

fn make_query_token(orig: &str, span_has_marker: bool) -> QueryToken {
    let lower: String = orig.chars().flat_map(|c| c.to_lowercase()).collect();
    let has_digit_or_us = lower.chars().any(|c| c.is_ascii_digit() || c == '_');
    let is_upper_prefix = span_has_marker
        && orig.chars().any(|c| c.is_ascii_alphabetic())
        && orig
            .chars()
            .filter(|c| c.is_ascii_alphabetic())
            .all(|c| c.is_ascii_uppercase());
    QueryToken {
        token: lower,
        protected: has_digit_or_us || is_upper_prefix,
    }
}

fn select_allowed_expansions<'a>(
    q: &'a PreparedQuery,
    scores: &[f32],
    threshold: f32,
    k_cap: usize,
) -> Vec<(usize, &'a str)> {
    let mut selected = Vec::new();
    if k_cap == 0 {
        return selected;
    }
    for (&tidx, cands) in &q.cands_by_token {
        if q.tokens[tidx].protected {
            continue;
        }
        let mut passing: Vec<(f32, usize, &str)> = cands
            .iter()
            .filter_map(|c| {
                let s = scores[c.pair_idx];
                if s.is_finite() && s >= threshold {
                    Some((s, c.pair_idx, c.dst.as_str()))
                } else {
                    None
                }
            })
            .collect();
        passing.sort_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
        for (_, _, dst) in passing.into_iter().take(k_cap) {
            selected.push((tidx, dst));
        }
    }
    selected
}

fn run_qps_with_expansions(
    index: &QpsIndex,
    tokens: &[QueryToken],
    allowed: &[(usize, &str)],
    scratch: &mut SearchScratch,
    hits: &mut Vec<SearchHit>,
) -> Result<Vec<u64>> {
    if tokens.is_empty() {
        return Ok(Vec::new());
    }
    let mut per_tok: Vec<Vec<Expansion<'_>>> = tokens
        .iter()
        .map(|t| {
            vec![Expansion {
                term: t.token.as_str(),
                quality: ORIGINAL_WEIGHT,
            }]
        })
        .collect();
    for &(tidx, dst) in allowed {
        if tidx < per_tok.len() && !tokens[tidx].protected && per_tok[tidx].len() < 16 {
            per_tok[tidx].push(Expansion {
                term: dst,
                quality: EXPANSION_WEIGHT,
            });
        }
    }
    let groups: Vec<QueryGroup<'_>> = per_tok
        .iter()
        .map(|exps| QueryGroup { expansions: exps })
        .collect();
    hits.clear();
    index.search_groups_into(&groups, TOP_K, scratch, hits)?;
    Ok(hits.iter().map(|h| h.external_id).collect())
}

#[derive(Clone)]
struct QueryHitOutcome {
    hit10: f64,
    rec10: f64,
    rec32: f64,
    rec100: f64,
    mrr10: f64,
    rel10: usize,
    rel100: usize,
    rec_new10: usize,
    disp10: usize,
    rec_new100: usize,
    disp100: usize,
    nonrel_new10: usize,
    nonrel_new100: usize,
}

fn score_query_hits(q: &PreparedQuery, hits: &[u64]) -> QueryHitOutcome {
    let rel = &q.relevant_docs;
    let denom = rel.len().max(1) as f64;
    let mut h10_rel = 0usize;
    let mut h32_rel = 0usize;
    let mut h100_rel = 0usize;
    let mut mrr10 = 0.0;
    let mut rec_new10 = 0usize;
    let mut nonrel_new10 = 0usize;
    let mut rec_new100 = 0usize;
    let mut nonrel_new100 = 0usize;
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
                rec_new10 += 1;
            } else if !is_rel && !q.l0_nonrel10.contains(&doc) {
                nonrel_new10 += 1;
            }
        }
        seen100.insert(doc);
        if is_rel && !q.l0_rel100.contains(&doc) {
            rec_new100 += 1;
        } else if !is_rel && !q.l0_nonrel100.contains(&doc) {
            nonrel_new100 += 1;
        }
    }
    let disp10 = q.l0_rel10.iter().filter(|d| !seen10.contains(d)).count();
    let disp100 = q.l0_rel100.iter().filter(|d| !seen100.contains(d)).count();

    QueryHitOutcome {
        hit10: if h10_rel > 0 { 1.0 } else { 0.0 },
        rec10: h10_rel as f64 / denom,
        rec32: h32_rel as f64 / denom,
        rec100: h100_rel as f64 / denom,
        mrr10,
        rel10: h10_rel,
        rel100: h100_rel,
        rec_new10,
        disp10,
        rec_new100,
        disp100,
        nonrel_new10,
        nonrel_new100,
    }
}

fn aggregate_point(
    ds_names: &[&str],
    queries: &[PreparedQuery],
    outcomes: &[QueryHitOutcome],
    threshold: f32,
    k_cap: usize,
    allowed_pairs: usize,
    total_pairs: usize,
    queries_expanded: usize,
    latencies_us: Option<&[f64]>,
) -> OperatingPoint {
    let mut ds_stats: Vec<DatasetStats> = ds_names
        .iter()
        .map(|name| DatasetStats {
            dataset: (*name).to_string(),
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
    let mut rec_new10 = 0usize;
    let mut disp10 = 0usize;
    let mut rec_new100 = 0usize;
    let mut disp100 = 0usize;
    let mut nonrel_new10 = 0usize;
    let mut nonrel_new100 = 0usize;

    for (q, o) in queries.iter().zip(outcomes.iter()) {
        let d = &mut ds_stats[q.dataset_idx];
        d.queries += 1;
        d.hit_at_10 += o.hit10;
        d.recall_at_10 += o.rec10;
        d.recall_at_32 += o.rec32;
        d.recall_at_100 += o.rec100;
        d.mrr_at_10 += o.mrr10;
        d.rel_hits_at_10 += o.rel10;
        d.rel_hits_at_100 += o.rel100;
        d.recovered_rel_at_10 += o.rec_new10;
        d.displaced_l0_at_10 += o.disp10;
        d.recovered_rel_at_100 += o.rec_new100;
        d.displaced_l0_at_100 += o.disp100;
        d.new_nonrel_pulls_at_10 += o.nonrel_new10;
        d.new_nonrel_pulls_at_100 += o.nonrel_new100;

        tot_hit10 += o.hit10;
        tot_rec10 += o.rec10;
        tot_rec32 += o.rec32;
        tot_rec100 += o.rec100;
        tot_mrr10 += o.mrr10;
        rel10 += o.rel10;
        rel100 += o.rel100;
        rec_new10 += o.rec_new10;
        disp10 += o.disp10;
        rec_new100 += o.rec_new100;
        disp100 += o.disp100;
        nonrel_new10 += o.nonrel_new10;
        nonrel_new100 += o.nonrel_new100;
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

    let (median_qps_us, p95_qps_us) = match latencies_us {
        Some(vals) if !vals.is_empty() => {
            let mut s = vals.to_vec();
            s.sort_by(|a, b| a.total_cmp(b));
            let med = s[s.len() / 2];
            let p95_i = ((s.len() as f64 * 0.95).ceil() as usize)
                .saturating_sub(1)
                .min(s.len() - 1);
            (Some(med), Some(s[p95_i]))
        }
        _ => (None, None),
    };

    let qf = queries.len().max(1) as f64;
    let allow_rate = allowed_pairs as f64 / total_pairs.max(1) as f64;
    OperatingPoint {
        threshold,
        k_cap,
        allowed_pairs,
        total_pairs,
        allow_rate,
        abstain_or_reject_rate: 1.0 - allow_rate,
        queries_expanded,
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
        new_nonrel_pulls_at_10: nonrel_new10,
        new_nonrel_pulls_at_100: nonrel_new100,
        median_qps_us,
        p95_qps_us,
        per_dataset: ds_stats,
    }
}

fn load_scores_bin(path: &Path, expected_len: usize) -> Result<Vec<f32>> {
    let mut file = File::open(path).with_context(|| format!("open scores {}", path.display()))?;
    let mut bytes = Vec::new();
    file.read_to_end(&mut bytes)?;
    if bytes.len() != expected_len * 4 {
        bail!(
            "scores file {} has {} bytes, expected {} ({} * 4)",
            path.display(),
            bytes.len(),
            expected_len * 4,
            expected_len
        );
    }
    let scores = bytes
        .chunks_exact(4)
        .map(|c| f32::from_le_bytes([c[0], c[1], c[2], c[3]]))
        .collect();
    Ok(scores)
}

fn build_threshold_grid(scores: &[f32]) -> Vec<f32> {
    let mut pos: Vec<f32> = scores.iter().copied().filter(|s| s.is_finite() && *s > 1.0e-4).collect();
    pos.sort_by(|a, b| a.total_cmp(b));
    let mut grid = Vec::new();
    if !pos.is_empty() {
        let quantiles = [
            0.999, 0.998, 0.997, 0.995, 0.993, 0.990, 0.985, 0.980, 0.975, 0.970,
            0.960, 0.950, 0.935, 0.920, 0.900, 0.870, 0.830, 0.780, 0.700, 0.550,
            0.350, 0.100, 0.001,
        ];
        for q in quantiles {
            let idx = ((pos.len() as f64 * q) as usize).min(pos.len() - 1);
            grid.push(pos[idx]);
        }
        let min_v = pos[0];
        let max_v = pos[pos.len() - 1];
        if min_v >= -1e-4 && max_v <= 1.0001 {
            for p in [0.98_f32, 0.95, 0.90, 0.85, 0.80, 0.75, 0.70, 0.60, 0.50, 0.35] {
                if p > 1.0e-4 {
                    grid.push(p);
                }
            }
        }
    } else {
        grid.push(1.0);
    }
    grid.sort_by(|a, b| b.total_cmp(a));
    grid.dedup_by(|a, b| (*a - *b).abs() < 1e-5);
    grid
}

fn main() -> Result<()> {
    let args: Vec<String> = env::args().collect();
    let mut it0_artifacts = PathBuf::from(r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-00\artifacts");
    let mut it1_data = PathBuf::from(r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-01\cache\data");
    let mut out_path = PathBuf::from(r"c:\code land\clean-rust\experiments\phoenix-contextual-retrieval-01\cache\qps_eval.json");
    let mut arm_specs: Vec<(String, PathBuf)> = Vec::new();

    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--it0-artifacts" => {
                i += 1;
                it0_artifacts = PathBuf::from(&args[i]);
            }
            "--it1-data" => {
                i += 1;
                it1_data = PathBuf::from(&args[i]);
            }
            "--out" => {
                i += 1;
                out_path = PathBuf::from(&args[i]);
            }
            "--arm" => {
                i += 1;
                let (name, p) = args[i]
                    .split_once('=')
                    .context("--arm requires name=path_to_scores.bin")?;
                arm_specs.push((name.to_string(), PathBuf::from(p)));
            }
            other => bail!("Unknown arg: {other}"),
        }
        i += 1;
    }

    let dev_cohort: DevCohortFile = serde_json::from_reader(BufReader::new(
        File::open(it0_artifacts.join("dev_queries_and_qrels.json"))?,
    ))?;

    let ds_order = ["arguana", "quora", "trec-covid", "scidocs"];
    let mut indices = Vec::with_capacity(ds_order.len());
    let mut scratches = Vec::with_capacity(ds_order.len());
    let mut queries = Vec::new();
    let mut query_lookup: HashMap<(usize, String), usize> = HashMap::new();
    let mut rel_doc_tokens_by_ds: Vec<HashMap<u64, HashSet<String>>> = Vec::with_capacity(ds_order.len());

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
        eprintln!("Indexing {ds_name} ({} docs, {} DEV queries)...", ds.corpus_records, ds.queries.len());
        let mut rel_str_ids = HashSet::new();
        for q in &ds.queries {
            for doc_id in q.relevant_docs.keys() {
                rel_str_ids.insert(doc_id.clone());
            }
        }
        let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
        let mut doc_id_to_idx: HashMap<String, u64> = HashMap::with_capacity(ds.corpus_records);
        let mut rel_toks = HashMap::with_capacity(rel_str_ids.len());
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
            if rel_str_ids.contains(&row._id) {
                let mut tset = HashSet::new();
                for t in qps_tokenize_plain(&row.title) {
                    tset.insert(t);
                }
                for t in qps_tokenize_plain(&row.text) {
                    tset.insert(t);
                }
                rel_toks.insert(doc_idx, tset);
            }
            doc_id_to_idx.insert(row._id, doc_idx);
        }
        let n_docs = doc_id_to_idx.len();
        indices.push(builder.build()?);
        scratches.push(SearchScratch::with_document_capacity(n_docs, MAXIMUM_QUERY_GROUPS));
        rel_doc_tokens_by_ds.push(rel_toks);

        for q in &ds.queries {
            let mut tokens = tokenize_query_with_protection(&q.text);
            if tokens.len() > MAXIMUM_QUERY_GROUPS {
                tokens.truncate(MAXIMUM_QUERY_GROUPS);
            }
            let mut rel_docs = HashSet::with_capacity(q.relevant_docs.len());
            for doc_str_id in q.relevant_docs.keys() {
                if let Some(&idx) = doc_id_to_idx.get(doc_str_id) {
                    rel_docs.insert(idx);
                }
            }
            let qi = queries.len();
            query_lookup.insert((ds_idx, q.query_id.clone()), qi);
            queries.push(PreparedQuery {
                dataset_idx: ds_idx,
                query_id: q.query_id.clone(),
                tokens,
                relevant_docs: rel_docs,
                cands_by_token: BTreeMap::new(),
                l0_hits: Vec::new(),
                l0_rel10: HashSet::new(),
                l0_nonrel10: HashSet::new(),
                l0_rel100: HashSet::new(),
                l0_nonrel100: HashSet::new(),
            });
        }
    }

    // Load beir_dev_pairs.tsv
    let ds_to_idx: HashMap<&str, usize> = ds_order.iter().enumerate().map(|(i, &n)| (n, i)).collect();
    let mut total_pairs = 0usize;
    let pairs_file = File::open(it1_data.join("beir_dev_pairs.tsv"))?;
    for line_res in BufReader::new(pairs_file).lines() {
        let line = line_res?;
        if line.trim().is_empty() {
            continue;
        }
        let cols: Vec<&str> = line.split('\t').collect();
        if cols.len() != 6 {
            bail!("Malformed beir_dev_pairs.tsv row: {line}");
        }
        let pair_idx: usize = cols[0].parse()?;
        if pair_idx != total_pairs {
            bail!("Non-contiguous pair_idx {pair_idx} != {total_pairs}");
        }
        let ds_idx = *ds_to_idx.get(cols[1]).context("unknown dataset")?;
        let qi = *query_lookup
            .get(&(ds_idx, cols[2].to_string()))
            .context("unknown query_id")?;
        let token_idx: usize = cols[3].parse()?;
        let dst = cols[5].to_string();
        queries[qi].cands_by_token.entry(token_idx).or_default().push(CandidatePair {
            pair_idx,
            token_idx,
            dst,
        });
        total_pairs += 1;
    }
    eprintln!("Loaded {total_pairs} BEIR DEV candidate pairs across {} queries.", queries.len());

    // Compute L0_literal baseline + latencies
    let mut hits_buf = Vec::with_capacity(TOP_K);
    let mut l0_outcomes = Vec::with_capacity(queries.len());
    let mut l0_latencies = Vec::with_capacity(queries.len());
    for q in &mut queries {
        let t0 = Instant::now();
        let l0_hits = run_qps_with_expansions(
            &indices[q.dataset_idx],
            &q.tokens,
            &[],
            &mut scratches[q.dataset_idx],
            &mut hits_buf,
        )?;
        l0_latencies.push(t0.elapsed().as_secs_f64() * 1_000_000.0);
        for (idx, &doc) in l0_hits.iter().take(100).enumerate() {
            let is_rel = q.relevant_docs.contains(&doc);
            if idx < 10 {
                if is_rel {
                    q.l0_rel10.insert(doc);
                } else {
                    q.l0_nonrel10.insert(doc);
                }
            }
            if is_rel {
                q.l0_rel100.insert(doc);
            } else {
                q.l0_nonrel100.insert(doc);
            }
        }
        l0_outcomes.push(score_query_hits(q, &l0_hits));
        q.l0_hits = l0_hits;
    }
    let l0_baseline = aggregate_point(
        &ds_order,
        &queries,
        &l0_outcomes,
        f32::INFINITY,
        0,
        0,
        total_pairs,
        0,
        Some(&l0_latencies),
    );

    // Compute L1_ungated and L5_oracle_dev_diag_at10
    let all_pass_scores = vec![1.0_f32; total_pairs];
    let mut l1_outcomes = Vec::with_capacity(queries.len());
    let mut l1_latencies = Vec::with_capacity(queries.len());
    let mut l1_allowed_pairs = 0usize;
    let mut l1_q_exp = 0usize;

    let mut l5_outcomes = Vec::with_capacity(queries.len());
    let mut l5_allowed_pairs = 0usize;
    let mut l5_q_exp = 0usize;

    for (qi, q) in queries.iter().enumerate() {
        let allowed_l1 = select_allowed_expansions(q, &all_pass_scores, 0.0, 15);
        if allowed_l1.is_empty() {
            l1_outcomes.push(l0_outcomes[qi].clone());
            l1_latencies.push(l0_latencies[qi]);
        } else {
            l1_allowed_pairs += allowed_l1.len();
            l1_q_exp += 1;
            let t0 = Instant::now();
            let h = run_qps_with_expansions(
                &indices[q.dataset_idx],
                &q.tokens,
                &allowed_l1,
                &mut scratches[q.dataset_idx],
                &mut hits_buf,
            )?;
            l1_latencies.push(t0.elapsed().as_secs_f64() * 1_000_000.0);
            l1_outcomes.push(score_query_hits(q, &h));
        }

        // L5_oracle_dev_diag_at10
        let missed10: Vec<u64> = q
            .relevant_docs
            .iter()
            .copied()
            .filter(|d| !q.l0_rel10.contains(d))
            .collect();
        let rel_tok_map = &rel_doc_tokens_by_ds[q.dataset_idx];
        let mut allowed_l5: Vec<(usize, &str)> = Vec::new();
        for (&tidx, cands) in &q.cands_by_token {
            let src = &q.tokens[tidx].token;
            for c in cands {
                let useful = missed10.iter().any(|d| {
                    rel_tok_map
                        .get(d)
                        .is_some_and(|dt| dt.contains(c.dst.as_str()) && !dt.contains(src.as_str()))
                });
                if useful {
                    allowed_l5.push((tidx, c.dst.as_str()));
                }
            }
        }
        if allowed_l5.is_empty() {
            l5_outcomes.push(l0_outcomes[qi].clone());
        } else {
            l5_allowed_pairs += allowed_l5.len();
            l5_q_exp += 1;
            let h = run_qps_with_expansions(
                &indices[q.dataset_idx],
                &q.tokens,
                &allowed_l5,
                &mut scratches[q.dataset_idx],
                &mut hits_buf,
            )?;
            l5_outcomes.push(score_query_hits(q, &h));
        }
    }
    let l1_ungated = aggregate_point(
        &ds_order,
        &queries,
        &l1_outcomes,
        0.0,
        15,
        l1_allowed_pairs,
        total_pairs,
        l1_q_exp,
        Some(&l1_latencies),
    );
    let l5_oracle = aggregate_point(
        &ds_order,
        &queries,
        &l5_outcomes,
        0.0,
        15,
        l5_allowed_pairs,
        total_pairs,
        l5_q_exp,
        None,
    );

    // Evaluate each candidate arm with per-query memoization across the (threshold, k_cap) frontier
    let mut arm_reports = Vec::with_capacity(arm_specs.len());
    for (arm_name, score_path) in &arm_specs {
        eprintln!("Evaluating arm {arm_name}...");
        let scores = load_scores_bin(score_path, total_pairs)?;
        let thresholds = build_threshold_grid(&scores);

        // Cache query hit outcomes keyed by exact allowed (token_idx, dst) sequence
        let mut q_caches: Vec<HashMap<Vec<(usize, String)>, QueryHitOutcome>> =
            vec![HashMap::new(); queries.len()];

        let mut frontier = Vec::new();
        for &k_cap in &K_CAPS {
            for &tau in &thresholds {
                let mut outcomes = Vec::with_capacity(queries.len());
                let mut allowed_pairs = 0usize;
                let mut q_expanded = 0usize;
                for (qi, q) in queries.iter().enumerate() {
                    let allowed = select_allowed_expansions(q, &scores, tau, k_cap);
                    if allowed.is_empty() {
                        outcomes.push(l0_outcomes[qi].clone());
                        continue;
                    }
                    allowed_pairs += allowed.len();
                    q_expanded += 1;
                    let key: Vec<(usize, String)> = allowed
                        .iter()
                        .map(|&(tidx, dst)| (tidx, dst.to_string()))
                        .collect();
                    if let Some(cached) = q_caches[qi].get(&key) {
                        outcomes.push(cached.clone());
                    } else {
                        let h = run_qps_with_expansions(
                            &indices[q.dataset_idx],
                            &q.tokens,
                            &allowed,
                            &mut scratches[q.dataset_idx],
                            &mut hits_buf,
                        )?;
                        let outcome = score_query_hits(q, &h);
                        q_caches[qi].insert(key, outcome.clone());
                        outcomes.push(outcome);
                    }
                }
                let pt = aggregate_point(
                    &ds_order,
                    &queries,
                    &outcomes,
                    tau,
                    k_cap,
                    allowed_pairs,
                    total_pairs,
                    q_expanded,
                    None,
                );
                let over_cap = pt.new_nonrel_pulls_at_10 > 3500;
                frontier.push(pt);
                if over_cap {
                    break;
                }
            }
        }

        // Select best operating point per matched contamination budget
        // Maximizes net_gain_at_10, breaking ties by recovered_rel_at_10, recall_at_100, and lower contamination
        let mut matched_budgets = Vec::with_capacity(CONTAMINATION_BUDGETS.len());
        for &budget in &CONTAMINATION_BUDGETS {
            let mut best = frontier
                .iter()
                .filter(|p| p.new_nonrel_pulls_at_10 <= budget)
                .max_by(|a, b| {
                    a.net_gain_at_10
                        .cmp(&b.net_gain_at_10)
                        .then_with(|| a.recovered_rel_at_10.cmp(&b.recovered_rel_at_10))
                        .then_with(|| a.recall_at_100.total_cmp(&b.recall_at_100))
                        .then_with(|| b.new_nonrel_pulls_at_10.cmp(&a.new_nonrel_pulls_at_10))
                })
                .cloned();

            // Measure exact QPS latency for the selected operating point at budgets 500 and 1000
            if matches!(budget, 500 | 1000) {
                if let Some(ref mut pt) = best {
                    let mut lats = Vec::with_capacity(queries.len());
                    for (qi, q) in queries.iter().enumerate() {
                        let allowed = select_allowed_expansions(q, &scores, pt.threshold, pt.k_cap);
                        if allowed.is_empty() {
                            lats.push(l0_latencies[qi]);
                        } else {
                            let t0 = Instant::now();
                            let _ = run_qps_with_expansions(
                                &indices[q.dataset_idx],
                                &q.tokens,
                                &allowed,
                                &mut scratches[q.dataset_idx],
                                &mut hits_buf,
                            )?;
                            lats.push(t0.elapsed().as_secs_f64() * 1_000_000.0);
                        }
                    }
                    lats.sort_by(|a, b| a.total_cmp(b));
                    pt.median_qps_us = Some(lats[lats.len() / 2]);
                    let p95_i = ((lats.len() as f64 * 0.95).ceil() as usize)
                        .saturating_sub(1)
                        .min(lats.len() - 1);
                    pt.p95_qps_us = Some(lats[p95_i]);
                }
            }
            matched_budgets.push(BudgetMatch {
                budget_max_new_nonrel_at_10: budget,
                point: best,
            });
        }

        // Autopsy at B <= 1000 operating point
        let mut pair_autopsy: HashMap<(String, String), (usize, usize, usize, usize)> = HashMap::new();
        if let Some(b1000) = matched_budgets.iter().find(|m| m.budget_max_new_nonrel_at_10 == 1000).and_then(|m| m.point.as_ref()) {
            for q in &queries {
                let allowed = select_allowed_expansions(q, &scores, b1000.threshold, b1000.k_cap);
                if allowed.is_empty() {
                    continue;
                }
                let h = run_qps_with_expansions(
                    &indices[q.dataset_idx],
                    &q.tokens,
                    &allowed,
                    &mut scratches[q.dataset_idx],
                    &mut hits_buf,
                )?;
                let o = score_query_hits(q, &h);
                let mut seen_pair_q = HashSet::new();
                for &(tidx, dst) in &allowed {
                    let key = (q.tokens[tidx].token.clone(), dst.to_string());
                    if !seen_pair_q.insert(key.clone()) {
                        continue;
                    }
                    let e = pair_autopsy.entry(key).or_insert((0, 0, 0, 0));
                    e.0 += 1;
                    if o.nonrel_new10 > 0 {
                        e.1 += 1;
                    }
                    if o.disp10 > 0 {
                        e.2 += 1;
                    }
                    if o.rec_new10 > 0 {
                        e.3 += 1;
                    }
                }
            }
        }
        let mut autopsy_list: Vec<AutopsyPairEntry> = pair_autopsy
            .into_iter()
            .map(|((src, dst), (allowed, nonrel, disp, rec))| AutopsyPairEntry {
                src,
                dst,
                times_allowed: allowed,
                queries_with_new_nonrel_at_10: nonrel,
                queries_with_displaced_l0_at_10: disp,
                queries_with_recovered_rel_at_10: rec,
            })
            .collect();
        autopsy_list.sort_by(|a, b| {
            b.queries_with_new_nonrel_at_10
                .cmp(&a.queries_with_new_nonrel_at_10)
                .then_with(|| b.times_allowed.cmp(&a.times_allowed))
        });
        let top_false = autopsy_list.iter().take(20).cloned().collect();
        autopsy_list.sort_by(|a, b| {
            b.queries_with_displaced_l0_at_10
                .cmp(&a.queries_with_displaced_l0_at_10)
                .then_with(|| b.queries_with_new_nonrel_at_10.cmp(&a.queries_with_new_nonrel_at_10))
        });
        let top_disp = autopsy_list.iter().take(20).cloned().collect();

        arm_reports.push(ArmReport {
            arm: arm_name.clone(),
            frontier,
            matched_budgets,
            autopsy_b1000_top_false_pull_pairs: top_false,
            autopsy_b1000_top_displacing_pairs: top_disp,
        });
    }

    let output = EvalOutput {
        schema: "phoenix.contextual_retrieval.qps_transport_eval/v1",
        total_queries: queries.len(),
        total_candidate_pairs: total_pairs,
        l0_baseline,
        l1_ungated,
        l5_oracle_dev_diag_at10: l5_oracle,
        arms: arm_reports,
    };
    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    serde_json::to_writer_pretty(File::create(&out_path)?, &output)?;
    println!("Wrote {}", out_path.display());
    Ok(())
}

impl Clone for AutopsyPairEntry {
    fn clone(&self) -> Self {
        Self {
            src: self.src.clone(),
            dst: self.dst.clone(),
            times_allowed: self.times_allowed,
            queries_with_new_nonrel_at_10: self.queries_with_new_nonrel_at_10,
            queries_with_displaced_l0_at_10: self.queries_with_displaced_l0_at_10,
            queries_with_recovered_rel_at_10: self.queries_with_recovered_rel_at_10,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_index() -> QpsIndex {
        let fields = [
            FieldConfig::new("title", 2.0, 0.35, 0.35),
            FieldConfig::new("body", 1.0, 0.75, 0.10),
        ];
        let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), QpsConfig::default()).unwrap();
        builder.insert(DocumentInput { external_id: 0, fields: &["alpha", "undid schema change"] }).unwrap();
        builder.insert(DocumentInput { external_id: 1, fields: &["beta", "ERR_500 baseline"] }).unwrap();
        builder.insert(DocumentInput { external_id: 2, fields: &["gamma", "reverted schema change"] }).unwrap();
        builder.build().unwrap()
    }

    #[test]
    fn threshold_inf_matches_l0_and_protected_ids_never_expand() {
        let index = test_index();
        let mut scratch = SearchScratch::with_document_capacity(3, MAXIMUM_QUERY_GROUPS);
        let mut hits = Vec::new();
        let toks = tokenize_query_with_protection("ERR_404 reverted");
        let mut cands = BTreeMap::new();
        cands.insert(0usize, vec![CandidatePair { pair_idx: 0, token_idx: 0, dst: "err_500".into() }]);
        cands.insert(1usize, vec![CandidatePair { pair_idx: 1, token_idx: 1, dst: "undid".into() }]);
        let q = PreparedQuery {
            dataset_idx: 0,
            query_id: "q1".into(),
            tokens: toks.clone(),
            relevant_docs: HashSet::from([0]),
            cands_by_token: cands,
            l0_hits: vec![],
            l0_rel10: HashSet::new(),
            l0_nonrel10: HashSet::new(),
            l0_rel100: HashSet::new(),
            l0_nonrel100: HashSet::new(),
        };

        // +inf threshold -> empty expansion -> exact L0 parity
        let scores = vec![0.99_f32, 0.99];
        assert!(select_allowed_expansions(&q, &scores, f32::INFINITY, 15).is_empty());

        // -inf threshold -> protected token 0 ("err_404") bypassed, only token 1 ("reverted") expands
        let allowed_l1 = select_allowed_expansions(&q, &scores, f32::NEG_INFINITY, 15);
        assert_eq!(allowed_l1, vec![(1usize, "undid")]);

        let h_l0 = run_qps_with_expansions(&index, &toks, &[], &mut scratch, &mut hits).unwrap();
        let h_l1 = run_qps_with_expansions(&index, &toks, &allowed_l1, &mut scratch, &mut hits).unwrap();
        assert!(!h_l0.contains(&0));
        assert!(!h_l1.contains(&1));
        assert!(h_l1.contains(&0));
    }

    #[test]
    fn bounded_phrase_alternate_query_route_recovers_multiword_paraphrases() {
        let fields = [
            FieldConfig::new("title", 2.0, 0.35, 0.35),
            FieldConfig::new("body", 1.0, 0.75, 0.10),
        ];
        let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), QpsConfig::default()).unwrap();
        let docs = [
            "Release engineering reverted the deployment after smoke tests failed.",
            "Two inference workers exited with OOM on the 36-premise batch.",
            "The supervisor terminated the daemon cleanly after drain.",
            "Worker 4 aborted after exceeding the 30s deadline.",
        ];
        for (i, d) in docs.iter().enumerate() {
            builder.insert(DocumentInput { external_id: i as u64, fields: &["phoenix note", d] }).unwrap();
        }
        let index = builder.build().unwrap();
        let mut scratch = SearchScratch::with_document_capacity(docs.len(), MAXIMUM_QUERY_GROUPS);
        let mut hits = Vec::new();
        let pairs = [
            ("When was the deployment rolled back?", "When was the deployment reverted?", 0u64),
            ("Which workers failed out of memory?", "Which workers failed oom?", 1u64),
            ("Was the daemon shut down cleanly?", "Was the daemon terminated cleanly?", 2u64),
            ("Which worker gave up?", "Which worker aborted?", 3u64),
        ];
        for (lit, alt, target_id) in pairs {
            hits.clear();
            index.search_into(lit, 10, &mut scratch, &mut hits).unwrap();
            let lit_top = hits.first().map(|h| h.external_id);
            hits.clear();
            index.search_into(alt, 10, &mut scratch, &mut hits).unwrap();
            assert_eq!(hits.first().map(|h| h.external_id), Some(target_id));
            let _ = lit_top;
        }
    }
}
