//! Real QPS V2.01 DEVELOPMENT-only opportunity probe for Workstream A (Iteration 0).
//!
//! Reads ONLY `artifacts/dev_queries_and_qrels.json`, `artifacts/single_token_proposals.json`,
//! and `artifacts/phrase_proposals.json`. Never reads VALIDATION or HELD_OUT splits.

use std::collections::{HashMap, HashSet};
use std::env;
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{Context, Result};
use phoenix_lexical_qps::{
    DocumentInput, Expansion, FieldConfig, QpsBuilder, QpsConfig, QpsIndex, QueryGroup,
    SearchHit, SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use serde::{Deserialize, Serialize};

const TOP_K: usize = 100;
const EXPANSION_WEIGHT: f32 = 0.5;
const ORIGINAL_WEIGHT: f32 = 1.0;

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
    #[allow(dead_code)]
    query_id: String,
    text: String,
    relevant_docs: HashMap<String, u32>,
}

#[derive(Debug, Deserialize)]
struct SingleTokenProposalsFile {
    by_source: HashMap<String, Vec<String>>,
}

#[derive(Debug, Deserialize)]
struct PhraseProposalsFile {
    pairs: Vec<PhrasePair>,
}

#[derive(Debug, Deserialize)]
struct PhrasePair {
    src_tokens: Vec<String>,
    #[allow(dead_code)]
    dst_tokens: Vec<String>,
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
struct PreparedDevQuery {
    tokens: Vec<QueryToken>,
    relevant_doc_indices: HashSet<u64>,
    phrase_matches: usize,
    single_prop_sources: usize,
    truncated_to_128: bool,
    over_32_tokens: bool,
}

#[derive(Clone, Debug, Default, Serialize)]
struct LaneMetrics {
    lane: String,
    queries: usize,
    hit_at_10: f64,
    recall_at_10: f64,
    recall_at_32: f64,
    recall_at_100: f64,
    mrr_at_10: f64,
    relevant_hits_at_10: usize,
    relevant_hits_at_100: usize,
    newly_recovered_relevant_at_10: usize,
    newly_recovered_relevant_at_100: usize,
    displaced_l0_relevant_at_10: usize,
    queries_gained_hit_at_10: usize,
    queries_lost_hit_at_10: usize,
    new_non_relevant_pulls_at_10: usize,
    new_non_relevant_pulls_at_100: usize,
    median_latency_us: Option<f64>,
    p95_latency_us: Option<f64>,
}

#[derive(Debug, Serialize)]
struct DatasetOpportunityReport {
    dataset: String,
    corpus_docs: usize,
    dev_judged_queries: usize,
    dev_positive_qrel_pairs: usize,
    queries_with_single_token_proposal_firing: usize,
    queries_with_phrase_proposal_firing: usize,
    total_single_token_source_firings: usize,
    total_phrase_proposal_firings: usize,
    queries_over_32_tokens: usize,
    queries_truncated_to_128_tokens: usize,
    index_build_ms: f64,
    literal_miss_opportunities_at_10_capped15: usize,
    literal_miss_opportunities_at_10_all: usize,
    literal_miss_opportunities_at_100_capped15: usize,
    literal_miss_opportunities_at_100_all: usize,
    queries_with_opportunity_at_10_capped15: usize,
    queries_with_opportunity_at_100_capped15: usize,
    lanes: Vec<LaneMetrics>,
}

#[derive(Debug, Serialize)]
struct AggregateOpportunityReport {
    schema: &'static str,
    partition: &'static str,
    expansion_weight: f32,
    max_expansions_per_group: usize,
    max_query_groups: usize,
    total_corpus_docs: usize,
    total_dev_judged_queries: usize,
    total_dev_positive_qrel_pairs: usize,
    total_queries_with_single_token_proposal_firing: usize,
    total_queries_with_phrase_proposal_firing: usize,
    total_literal_miss_opportunities_at_10_capped15: usize,
    total_literal_miss_opportunities_at_10_all: usize,
    total_literal_miss_opportunities_at_100_capped15: usize,
    total_literal_miss_opportunities_at_100_all: usize,
    total_queries_with_opportunity_at_10_capped15: usize,
    total_queries_with_opportunity_at_100_capped15: usize,
    total_l0_relevant_hits_at_10: usize,
    total_l1_newly_recovered_at_10: usize,
    total_l1_displaced_l0_at_10: usize,
    total_l1_new_non_relevant_at_10: usize,
    total_l_oracle10_newly_recovered_at_10: usize,
    total_l_oracle100_newly_recovered_at_100: usize,
    datasets: Vec<DatasetOpportunityReport>,
}

/// Tokenize text using the exact boundary rule of `phoenix-lexical-qps/src/tokenize.rs`.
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

/// Tokenize a query while tagging exact-ID tokens so they bypass lexical expansion.
///
/// A token is protected if:
/// - the normalized token contains an ASCII digit or `_` (e.g. `err_404`, `v2`, `09`, `lfm3`), or
/// - it sits inside a hyphen/dot/underscore-joined code span containing an ASCII digit or `_`
///   and its original surface slice has at least one ASCII uppercase letter (e.g. `FF` in `FF-LFM3-09`,
///   `UB` in `UB-44`, `QPS` in `QPS-V2.01`, `PR` in `PR-1842`).
fn tokenize_query_with_protection(text: &str) -> Vec<QueryToken> {
    let mut tokens = Vec::new();
    let bytes = text.as_bytes();
    let mut idx = 0;

    // Split into coarse code-candidate spans of (alnum | '_' | '-' | '.'), trimming edge '-' / '.'.
    for raw_chunk in text.split(|c: char| !(c.is_alphanumeric() || matches!(c, '_' | '-' | '.'))) {
        let span = raw_chunk.trim_matches(|c| c == '-' || c == '.');
        if span.is_empty() {
            continue;
        }
        let span_has_code_marker = span.chars().any(|c| c.is_ascii_digit() || c == '_');
        let mut cur_orig = String::new();
        for ch in span.chars() {
            if ch.is_alphanumeric() || ch == '_' {
                cur_orig.push(ch);
            } else if !cur_orig.is_empty() {
                tokens.push(make_query_token(&cur_orig, span_has_code_marker));
                cur_orig.clear();
            }
        }
        if !cur_orig.is_empty() {
            tokens.push(make_query_token(&cur_orig, span_has_code_marker));
        }
    }
    let _ = (bytes, &mut idx);
    tokens
}

fn make_query_token(orig: &str, span_has_code_marker: bool) -> QueryToken {
    let lower: String = orig.chars().flat_map(|c| c.to_lowercase()).collect();
    let has_digit_or_underscore = lower.chars().any(|c| c.is_ascii_digit() || c == '_');
    let is_upper_code_prefix =
        span_has_code_marker && orig.chars().any(|c| c.is_ascii_alphabetic())
            && orig
                .chars()
                .filter(|c| c.is_ascii_alphabetic())
                .all(|c| c.is_ascii_uppercase());
    QueryToken {
        token: lower,
        protected: has_digit_or_underscore || is_upper_code_prefix,
    }
}

fn capped_proposals<'a>(
    proposals_by_src: &'a HashMap<String, Vec<String>>,
    token: &QueryToken,
    max_expansions_per_group: usize,
) -> &'a [String] {
    if token.protected || max_expansions_per_group <= 1 {
        return &[];
    }
    match proposals_by_src.get(&token.token) {
        Some(list) => {
            let cap = max_expansions_per_group - 1;
            &list[..list.len().min(cap)]
        }
        None => &[],
    }
}

fn count_phrase_matches(tokens: &[QueryToken], phrase_sources: &HashSet<Vec<String>>, max_len: usize) -> usize {
    if tokens.is_empty() || phrase_sources.is_empty() {
        return 0;
    }
    let mut hits = 0usize;
    let plain: Vec<&str> = tokens.iter().map(|t| t.token.as_str()).collect();
    for i in 0..plain.len() {
        for len in 2..=max_len.min(plain.len() - i) {
            let slice: Vec<String> = plain[i..i + len].iter().map(|s| (*s).to_string()).collect();
            if phrase_sources.contains(&slice) {
                hits += 1;
            }
        }
    }
    hits
}

fn run_qps_groups(
    index: &QpsIndex,
    group_defs: &[Vec<Expansion<'_>>],
    scratch: &mut SearchScratch,
    hits: &mut Vec<SearchHit>,
) -> Result<Vec<u64>> {
    if group_defs.is_empty() {
        return Ok(Vec::new());
    }
    let groups: Vec<QueryGroup<'_>> = group_defs
        .iter()
        .map(|expansions| QueryGroup { expansions })
        .collect();
    hits.clear();
    index.search_groups_into(&groups, TOP_K, scratch, hits)?;
    Ok(hits.iter().map(|h| h.external_id).collect())
}

fn build_l0_groups(tokens: &[QueryToken]) -> Vec<Vec<Expansion<'_>>> {
    tokens
        .iter()
        .map(|t| {
            vec![Expansion {
                term: t.token.as_str(),
                quality: ORIGINAL_WEIGHT,
            }]
        })
        .collect()
}

fn build_l1_groups<'a>(
    tokens: &'a [QueryToken],
    proposals: &'a HashMap<String, Vec<String>>,
    max_expansions_per_group: usize,
) -> Vec<Vec<Expansion<'a>>> {
    tokens
        .iter()
        .map(|t| {
            let mut exps = vec![Expansion {
                term: t.token.as_str(),
                quality: ORIGINAL_WEIGHT,
            }];
            for dst in capped_proposals(proposals, t, max_expansions_per_group) {
                exps.push(Expansion {
                    term: dst.as_str(),
                    quality: EXPANSION_WEIGHT,
                });
            }
            exps
        })
        .collect()
}

fn build_oracle_groups<'a>(
    tokens: &'a [QueryToken],
    proposals: &'a HashMap<String, Vec<String>>,
    missed_rel_docs: &[u64],
    rel_doc_tokens: &HashMap<u64, HashSet<String>>,
    max_expansions_per_group: usize,
) -> Vec<Vec<Expansion<'a>>> {
    let cap = max_expansions_per_group.saturating_sub(1);
    tokens
        .iter()
        .map(|t| {
            let mut exps = vec![Expansion {
                term: t.token.as_str(),
                quality: ORIGINAL_WEIGHT,
            }];
            if !t.protected && cap > 0 {
                if let Some(cands) = proposals.get(&t.token) {
                    let mut added = 0usize;
                    for dst in cands {
                        if added >= cap {
                            break;
                        }
                        let useful = missed_rel_docs.iter().any(|doc_idx| {
                            if let Some(dtoks) = rel_doc_tokens.get(doc_idx) {
                                dtoks.contains(dst.as_str()) && !dtoks.contains(t.token.as_str())
                            } else {
                                false
                            }
                        });
                        if useful {
                            exps.push(Expansion {
                                term: dst.as_str(),
                                quality: EXPANSION_WEIGHT,
                            });
                            added += 1;
                        }
                    }
                }
            }
            exps
        })
        .collect()
}

fn compute_lane_metrics(
    lane_name: &str,
    queries: &[PreparedDevQuery],
    results_per_query: &[Vec<u64>],
    l0_results: &[Vec<u64>],
    latencies_us: Option<&[f64]>,
) -> LaneMetrics {
    let n = queries.len();
    let mut sum_hit10 = 0.0;
    let mut sum_rec10 = 0.0;
    let mut sum_rec32 = 0.0;
    let mut sum_rec100 = 0.0;
    let mut sum_mrr10 = 0.0;
    let mut rel_10 = 0usize;
    let mut rel_100 = 0usize;
    let mut new_rel_10 = 0usize;
    let mut new_rel_100 = 0usize;
    let mut displaced_rel_10 = 0usize;
    let mut gained_hit10 = 0usize;
    let mut lost_hit10 = 0usize;
    let mut new_nonrel_10 = 0usize;
    let mut new_nonrel_100 = 0usize;

    for (i, q) in queries.iter().enumerate() {
        let hits = &results_per_query[i];
        let l0 = &l0_results[i];
        let rel = &q.relevant_doc_indices;
        let denom = rel.len().max(1) as f64;

        let top10: HashSet<u64> = hits.iter().take(10).copied().collect();
        let top32: HashSet<u64> = hits.iter().take(32).copied().collect();
        let top100: HashSet<u64> = hits.iter().take(100).copied().collect();

        let l0_10: HashSet<u64> = l0.iter().take(10).copied().collect();
        let l0_100: HashSet<u64> = l0.iter().take(100).copied().collect();

        let h10_rel = top10.iter().filter(|d| rel.contains(d)).count();
        let h32_rel = top32.iter().filter(|d| rel.contains(d)).count();
        let h100_rel = top100.iter().filter(|d| rel.contains(d)).count();
        let l0_h10_rel = l0_10.iter().filter(|d| rel.contains(d)).count();

        if h10_rel > 0 {
            sum_hit10 += 1.0;
        }
        if h10_rel > 0 && l0_h10_rel == 0 {
            gained_hit10 += 1;
        }
        if h10_rel == 0 && l0_h10_rel > 0 {
            lost_hit10 += 1;
        }
        sum_rec10 += h10_rel as f64 / denom;
        sum_rec32 += h32_rel as f64 / denom;
        sum_rec100 += h100_rel as f64 / denom;

        if let Some((rank_idx, _)) = hits.iter().take(10).enumerate().find(|(_, d)| rel.contains(d)) {
            sum_mrr10 += 1.0 / ((rank_idx + 1) as f64);
        }

        rel_10 += h10_rel;
        rel_100 += h100_rel;

        for &d in &top10 {
            if !l0_10.contains(&d) {
                if rel.contains(&d) {
                    new_rel_10 += 1;
                } else {
                    new_nonrel_10 += 1;
                }
            }
        }
        for &d in &l0_10 {
            if rel.contains(&d) && !top10.contains(&d) {
                displaced_rel_10 += 1;
            }
        }
        for &d in &top100 {
            if !l0_100.contains(&d) {
                if rel.contains(&d) {
                    new_rel_100 += 1;
                } else {
                    new_nonrel_100 += 1;
                }
            }
        }
    }

    let (median_us, p95_us) = match latencies_us {
        Some(vals) if !vals.is_empty() => {
            let mut sorted = vals.to_vec();
            sorted.sort_by(|a, b| a.total_cmp(b));
            let med = sorted[sorted.len() / 2];
            let p95_idx = ((sorted.len() as f64 * 0.95).ceil() as usize)
                .saturating_sub(1)
                .min(sorted.len() - 1);
            (Some(med), Some(sorted[p95_idx]))
        }
        _ => (None, None),
    };

    let qf = n.max(1) as f64;
    LaneMetrics {
        lane: lane_name.to_string(),
        queries: n,
        hit_at_10: sum_hit10 / qf,
        recall_at_10: sum_rec10 / qf,
        recall_at_32: sum_rec32 / qf,
        recall_at_100: sum_rec100 / qf,
        mrr_at_10: sum_mrr10 / qf,
        relevant_hits_at_10: rel_10,
        relevant_hits_at_100: rel_100,
        newly_recovered_relevant_at_10: new_rel_10,
        newly_recovered_relevant_at_100: new_rel_100,
        displaced_l0_relevant_at_10: displaced_rel_10,
        queries_gained_hit_at_10: gained_hit10,
        queries_lost_hit_at_10: lost_hit10,
        new_non_relevant_pulls_at_10: new_nonrel_10,
        new_non_relevant_pulls_at_100: new_nonrel_100,
        median_latency_us: median_us,
        p95_latency_us: p95_us,
    }
}

fn probe_dataset(
    dataset_name: &str,
    dataset: &DevDataset,
    proposals: &HashMap<String, Vec<String>>,
    phrase_sources: &HashSet<Vec<String>>,
    max_phrase_len: usize,
) -> Result<DatasetOpportunityReport> {
    eprintln!("Probing dataset {dataset_name} ({} docs, {} DEV queries)...", dataset.corpus_records, dataset.queries.len());
    let mut relevant_doc_str_ids = HashSet::new();
    let mut dev_positive_qrel_pairs = 0usize;
    for q in &dataset.queries {
        dev_positive_qrel_pairs += q.relevant_docs.len();
        for doc_id in q.relevant_docs.keys() {
            relevant_doc_str_ids.insert(doc_id.clone());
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
    let max_expansions_per_group = config.maximum_expansions_per_group;

    let build_started = Instant::now();
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), config)?;
    let mut doc_id_to_idx: HashMap<String, u64> = HashMap::with_capacity(dataset.corpus_records);
    let mut rel_doc_tokens: HashMap<u64, HashSet<String>> = HashMap::with_capacity(relevant_doc_str_ids.len());

    let corpus_file = File::open(&dataset.corpus_path)
        .with_context(|| format!("open corpus {}", dataset.corpus_path))?;
    for (idx, line_res) in BufReader::new(corpus_file).lines().enumerate() {
        let line = line_res?;
        if line.trim().is_empty() {
            continue;
        }
        let row: CorpusRow = serde_json::from_str(&line)
            .with_context(|| format!("parse corpus line {} in {}", idx + 1, dataset_name))?;
        let doc_idx = doc_id_to_idx.len() as u64;
        builder.insert(DocumentInput {
            external_id: doc_idx,
            fields: &[row.title.as_str(), row.text.as_str()],
        })?;
        if relevant_doc_str_ids.contains(&row._id) {
            let mut tset = HashSet::new();
            for t in qps_tokenize_plain(&row.title) {
                tset.insert(t);
            }
            for t in qps_tokenize_plain(&row.text) {
                tset.insert(t);
            }
            rel_doc_tokens.insert(doc_idx, tset);
        }
        doc_id_to_idx.insert(row._id, doc_idx);
    }
    let corpus_docs = doc_id_to_idx.len();
    let index = builder.build()?;
    let index_build_ms = build_started.elapsed().as_secs_f64() * 1000.0;

    let mut prepared_queries = Vec::with_capacity(dataset.queries.len());
    let mut queries_with_single = 0usize;
    let mut queries_with_phrase = 0usize;
    let mut total_single_firings = 0usize;
    let mut total_phrase_firings = 0usize;
    let mut queries_over_32 = 0usize;
    let mut queries_truncated_128 = 0usize;

    for q in &dataset.queries {
        let mut tokens = tokenize_query_with_protection(&q.text);
        let over_32 = tokens.len() > 32;
        if over_32 {
            queries_over_32 += 1;
        }
        let truncated = tokens.len() > MAXIMUM_QUERY_GROUPS;
        if truncated {
            queries_truncated_128 += 1;
            tokens.truncate(MAXIMUM_QUERY_GROUPS);
        }
        let single_sources = tokens
            .iter()
            .filter(|t| !capped_proposals(proposals, t, max_expansions_per_group).is_empty())
            .count();
        if single_sources > 0 {
            queries_with_single += 1;
            total_single_firings += single_sources;
        }
        let phrase_hits = count_phrase_matches(&tokens, phrase_sources, max_phrase_len);
        if phrase_hits > 0 {
            queries_with_phrase += 1;
            total_phrase_firings += phrase_hits;
        }

        let mut rel_indices = HashSet::with_capacity(q.relevant_docs.len());
        for doc_str_id in q.relevant_docs.keys() {
            if let Some(&idx) = doc_id_to_idx.get(doc_str_id) {
                rel_indices.insert(idx);
            }
        }
        prepared_queries.push(PreparedDevQuery {
            tokens,
            relevant_doc_indices: rel_indices,
            phrase_matches: phrase_hits,
            single_prop_sources: single_sources,
            truncated_to_128: truncated,
            over_32_tokens: over_32,
        });
    }
    let _ = prepared_queries.iter().map(|p| (p.phrase_matches, p.single_prop_sources, p.truncated_to_128, p.over_32_tokens)).count();

    let mut scratch = SearchScratch::with_document_capacity(corpus_docs, MAXIMUM_QUERY_GROUPS);
    let mut hits = Vec::with_capacity(TOP_K);

    // 1. L0_literal (quality pass + timing pass)
    let mut l0_results = Vec::with_capacity(prepared_queries.len());
    for q in &prepared_queries {
        let groups = build_l0_groups(&q.tokens);
        l0_results.push(run_qps_groups(&index, &groups, &mut scratch, &mut hits)?);
    }
    let mut l0_latencies_us = Vec::with_capacity(prepared_queries.len());
    for q in &prepared_queries {
        let groups = build_l0_groups(&q.tokens);
        let t0 = Instant::now();
        let _ = run_qps_groups(&index, &groups, &mut scratch, &mut hits)?;
        l0_latencies_us.push(t0.elapsed().as_secs_f64() * 1_000_000.0);
    }

    // 2. L1_ungated (quality pass + timing pass)
    let mut l1_results = Vec::with_capacity(prepared_queries.len());
    for q in &prepared_queries {
        let groups = build_l1_groups(&q.tokens, proposals, max_expansions_per_group);
        l1_results.push(run_qps_groups(&index, &groups, &mut scratch, &mut hits)?);
    }
    let mut l1_latencies_us = Vec::with_capacity(prepared_queries.len());
    for q in &prepared_queries {
        let groups = build_l1_groups(&q.tokens, proposals, max_expansions_per_group);
        let t0 = Instant::now();
        let _ = run_qps_groups(&index, &groups, &mut scratch, &mut hits)?;
        l1_latencies_us.push(t0.elapsed().as_secs_f64() * 1_000_000.0);
    }

    // 3. Genuine literal-miss opportunities & DEV_DIAGNOSTIC_ORACLE_ONLY lanes
    let mut opp_at10_capped15 = 0usize;
    let mut opp_at10_all = 0usize;
    let mut opp_at100_capped15 = 0usize;
    let mut opp_at100_all = 0usize;
    let mut q_opp_at10_capped15 = 0usize;
    let mut q_opp_at100_capped15 = 0usize;

    let mut oracle10_results = Vec::with_capacity(prepared_queries.len());
    let mut oracle100_results = Vec::with_capacity(prepared_queries.len());

    for (i, q) in prepared_queries.iter().enumerate() {
        let l0_10: HashSet<u64> = l0_results[i].iter().take(10).copied().collect();
        let l0_100: HashSet<u64> = l0_results[i].iter().take(100).copied().collect();
        let missed_10: Vec<u64> = q
            .relevant_doc_indices
            .iter()
            .copied()
            .filter(|d| !l0_10.contains(d))
            .collect();
        let missed_100: Vec<u64> = q
            .relevant_doc_indices
            .iter()
            .copied()
            .filter(|d| !l0_100.contains(d))
            .collect();

        let mut q_has_opp10 = false;
        let mut q_has_opp100 = false;

        for &doc_idx in &missed_10 {
            if let Some(dtoks) = rel_doc_tokens.get(&doc_idx) {
                let mut hit_cap = false;
                let mut hit_all = false;
                for tok in &q.tokens {
                    if tok.protected {
                        continue;
                    }
                    if dtoks.contains(&tok.token) {
                        continue;
                    }
                    if let Some(all_dsts) = proposals.get(&tok.token) {
                        if !hit_all && all_dsts.iter().any(|dst| dtoks.contains(dst.as_str())) {
                            hit_all = true;
                        }
                        let cap_dsts = capped_proposals(proposals, tok, max_expansions_per_group);
                        if !hit_cap && cap_dsts.iter().any(|dst| dtoks.contains(dst.as_str())) {
                            hit_cap = true;
                        }
                    }
                    if hit_cap && hit_all {
                        break;
                    }
                }
                if hit_cap {
                    opp_at10_capped15 += 1;
                    q_has_opp10 = true;
                    if !l0_100.contains(&doc_idx) {
                        opp_at100_capped15 += 1;
                        q_has_opp100 = true;
                    }
                }
                if hit_all {
                    opp_at10_all += 1;
                    if !l0_100.contains(&doc_idx) {
                        opp_at100_all += 1;
                    }
                }
            }
        }
        if q_has_opp10 {
            q_opp_at10_capped15 += 1;
        }
        if q_has_opp100 {
            q_opp_at100_capped15 += 1;
        }

        let og10 = build_oracle_groups(
            &q.tokens,
            proposals,
            &missed_10,
            &rel_doc_tokens,
            max_expansions_per_group,
        );
        oracle10_results.push(run_qps_groups(&index, &og10, &mut scratch, &mut hits)?);

        let og100 = build_oracle_groups(
            &q.tokens,
            proposals,
            &missed_100,
            &rel_doc_tokens,
            max_expansions_per_group,
        );
        oracle100_results.push(run_qps_groups(&index, &og100, &mut scratch, &mut hits)?);
    }

    let lanes = vec![
        compute_lane_metrics("L0_literal", &prepared_queries, &l0_results, &l0_results, Some(&l0_latencies_us)),
        compute_lane_metrics("L1_ungated", &prepared_queries, &l1_results, &l0_results, Some(&l1_latencies_us)),
        compute_lane_metrics("L_oracle_dev_diag_at10 (DEV_DIAGNOSTIC_ORACLE_ONLY)", &prepared_queries, &oracle10_results, &l0_results, None),
        compute_lane_metrics("L_oracle_dev_diag_at100 (DEV_DIAGNOSTIC_ORACLE_ONLY)", &prepared_queries, &oracle100_results, &l0_results, None),
    ];

    Ok(DatasetOpportunityReport {
        dataset: dataset_name.to_string(),
        corpus_docs,
        dev_judged_queries: prepared_queries.len(),
        dev_positive_qrel_pairs,
        queries_with_single_token_proposal_firing: queries_with_single,
        queries_with_phrase_proposal_firing: queries_with_phrase,
        total_single_token_source_firings: total_single_firings,
        total_phrase_proposal_firings: total_phrase_firings,
        queries_over_32_tokens: queries_over_32,
        queries_truncated_to_128_tokens: queries_truncated_128,
        index_build_ms,
        literal_miss_opportunities_at_10_capped15: opp_at10_capped15,
        literal_miss_opportunities_at_10_all: opp_at10_all,
        literal_miss_opportunities_at_100_capped15: opp_at100_capped15,
        literal_miss_opportunities_at_100_all: opp_at100_all,
        queries_with_opportunity_at_10_capped15: q_opp_at10_capped15,
        queries_with_opportunity_at_100_capped15: q_opp_at100_capped15,
        lanes,
    })
}

fn main() -> Result<()> {
    let args: Vec<String> = env::args().collect();
    let artifacts_dir = if args.len() > 1 {
        PathBuf::from(&args[1])
    } else {
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .context("missing parent dir")?
            .join("artifacts")
    };

    let dev_cohort: DevCohortFile = serde_json::from_reader(BufReader::new(
        File::open(artifacts_dir.join("dev_queries_and_qrels.json"))?,
    ))?;
    let single_file: SingleTokenProposalsFile = serde_json::from_reader(BufReader::new(
        File::open(artifacts_dir.join("single_token_proposals.json"))?,
    ))?;
    let phrase_file: PhraseProposalsFile = serde_json::from_reader(BufReader::new(
        File::open(artifacts_dir.join("phrase_proposals.json"))?,
    ))?;

    // Validate single-token proposals against Rust QPS tokenizer.
    let mut proposals: HashMap<String, Vec<String>> = HashMap::new();
    for (src, dsts) in single_file.by_source {
        let src_toks = qps_tokenize_plain(&src);
        if src_toks.len() != 1 {
            continue;
        }
        let valid_dsts: Vec<String> = dsts
            .into_iter()
            .filter(|d| {
                let dt = qps_tokenize_plain(d);
                dt.len() == 1 && dt[0] != src_toks[0]
            })
            .collect();
        if !valid_dsts.is_empty() {
            proposals.insert(src_toks[0].clone(), valid_dsts);
        }
    }

    let mut phrase_sources = HashSet::new();
    let mut max_phrase_len = 0usize;
    for pair in phrase_file.pairs {
        if pair.src_tokens.len() >= 2 {
            max_phrase_len = max_phrase_len.max(pair.src_tokens.len());
            phrase_sources.insert(pair.src_tokens);
        }
    }

    let order = ["arguana", "quora", "trec-covid", "scidocs"];
    let mut reports = Vec::new();
    for name in order {
        let ds = dev_cohort
            .datasets
            .get(name)
            .with_context(|| format!("missing dataset {name} in dev_queries_and_qrels.json"))?;
        reports.push(probe_dataset(
            name,
            ds,
            &proposals,
            &phrase_sources,
            max_phrase_len,
        )?);
    }

    let agg = AggregateOpportunityReport {
        schema: "phoenix.contextual_retrieval.dev_opportunity_counts/v1",
        partition: "DEVELOPMENT",
        expansion_weight: EXPANSION_WEIGHT,
        max_expansions_per_group: QpsConfig::default().maximum_expansions_per_group,
        max_query_groups: MAXIMUM_QUERY_GROUPS,
        total_corpus_docs: reports.iter().map(|r| r.corpus_docs).sum(),
        total_dev_judged_queries: reports.iter().map(|r| r.dev_judged_queries).sum(),
        total_dev_positive_qrel_pairs: reports.iter().map(|r| r.dev_positive_qrel_pairs).sum(),
        total_queries_with_single_token_proposal_firing: reports
            .iter()
            .map(|r| r.queries_with_single_token_proposal_firing)
            .sum(),
        total_queries_with_phrase_proposal_firing: reports
            .iter()
            .map(|r| r.queries_with_phrase_proposal_firing)
            .sum(),
        total_literal_miss_opportunities_at_10_capped15: reports
            .iter()
            .map(|r| r.literal_miss_opportunities_at_10_capped15)
            .sum(),
        total_literal_miss_opportunities_at_10_all: reports
            .iter()
            .map(|r| r.literal_miss_opportunities_at_10_all)
            .sum(),
        total_literal_miss_opportunities_at_100_capped15: reports
            .iter()
            .map(|r| r.literal_miss_opportunities_at_100_capped15)
            .sum(),
        total_literal_miss_opportunities_at_100_all: reports
            .iter()
            .map(|r| r.literal_miss_opportunities_at_100_all)
            .sum(),
        total_queries_with_opportunity_at_10_capped15: reports
            .iter()
            .map(|r| r.queries_with_opportunity_at_10_capped15)
            .sum(),
        total_queries_with_opportunity_at_100_capped15: reports
            .iter()
            .map(|r| r.queries_with_opportunity_at_100_capped15)
            .sum(),
        total_l0_relevant_hits_at_10: reports.iter().map(|r| r.lanes[0].relevant_hits_at_10).sum(),
        total_l1_newly_recovered_at_10: reports
            .iter()
            .map(|r| r.lanes[1].newly_recovered_relevant_at_10)
            .sum(),
        total_l1_displaced_l0_at_10: reports
            .iter()
            .map(|r| r.lanes[1].displaced_l0_relevant_at_10)
            .sum(),
        total_l1_new_non_relevant_at_10: reports
            .iter()
            .map(|r| r.lanes[1].new_non_relevant_pulls_at_10)
            .sum(),
        total_l_oracle10_newly_recovered_at_10: reports
            .iter()
            .map(|r| r.lanes[2].newly_recovered_relevant_at_10)
            .sum(),
        total_l_oracle100_newly_recovered_at_100: reports
            .iter()
            .map(|r| r.lanes[3].newly_recovered_relevant_at_100)
            .sum(),
        datasets: reports,
    };

    let out_path = Path::new(&artifacts_dir).join("dev_opportunity_counts.json");
    serde_json::to_writer_pretty(File::create(&out_path)?, &agg)?;
    println!("Wrote {}", out_path.display());
    println!(
        "Totals: dev_queries={}, dev_pos_pairs={}, opp@10(cap15)={}, opp@100(cap15)={}, L1_new@10={}, L1_disp@10={}, L1_false@10={}, L_oracle10_new@10={}, L_oracle100_new@100={}",
        agg.total_dev_judged_queries,
        agg.total_dev_positive_qrel_pairs,
        agg.total_literal_miss_opportunities_at_10_capped15,
        agg.total_literal_miss_opportunities_at_100_capped15,
        agg.total_l1_newly_recovered_at_10,
        agg.total_l1_displaced_l0_at_10,
        agg.total_l1_new_non_relevant_at_10,
        agg.total_l_oracle10_newly_recovered_at_10,
        agg.total_l_oracle100_newly_recovered_at_100,
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn exact_identifiers_bypass_expansion() {
        let sample = "Load FF-LFM3-09, QPS-V2.01, ERR_404, UB-44, and reverted migration.";
        let toks = tokenize_query_with_protection(sample);
        let plain: Vec<String> = toks.iter().map(|t| t.token.clone()).collect();
        assert_eq!(plain, qps_tokenize_plain(sample));
        let map: HashMap<&str, bool> = toks.iter().map(|t| (t.token.as_str(), t.protected)).collect();
        assert_eq!(map.get("ff"), Some(&true));
        assert_eq!(map.get("lfm3"), Some(&true));
        assert_eq!(map.get("09"), Some(&true));
        assert_eq!(map.get("qps"), Some(&true));
        assert_eq!(map.get("v2"), Some(&true));
        assert_eq!(map.get("01"), Some(&true));
        assert_eq!(map.get("err_404"), Some(&true));
        assert_eq!(map.get("ub"), Some(&true));
        assert_eq!(map.get("44"), Some(&true));
        assert_eq!(map.get("load"), Some(&false));
        assert_eq!(map.get("reverted"), Some(&false));
        assert_eq!(map.get("migration"), Some(&false));

        let age_toks = tokenize_query_with_protection("A 19-year-old student reverted.");
        let age_map: HashMap<&str, bool> = age_toks.iter().map(|t| (t.token.as_str(), t.protected)).collect();
        assert_eq!(age_map.get("19"), Some(&true));
        assert_eq!(age_map.get("year"), Some(&false));
        assert_eq!(age_map.get("old"), Some(&false));
    }

    #[test]
    fn proposal_cap_and_protected_bypass_respected() {
        let mut props = HashMap::new();
        let many: Vec<String> = (0..25).map(|i| format!("alt{i}")).collect();
        props.insert("bank".to_string(), many);
        props.insert("err_404".to_string(), vec!["err_500".to_string()]);

        let toks = tokenize_query_with_protection("bank ERR_404");
        let groups = build_l1_groups(&toks, &props, 16);
        assert_eq!(groups.len(), 2);
        // Original + at most 15 proposals = 16
        assert_eq!(groups[0].len(), 16);
        assert_eq!(groups[0][0].term, "bank");
        assert_eq!(groups[0][0].quality, 1.0);
        assert_eq!(groups[0][1].quality, 0.5);
        // Protected ID must have zero expansions
        assert_eq!(groups[1].len(), 1);
        assert_eq!(groups[1][0].term, "err_404");
    }
}
