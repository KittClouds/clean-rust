//! Live integrated Rust evaluation of the frozen Iteration 2 candidate:
//! `A123_Combined_CPU` + `prot_tokens_in_doc` + `M1_LockTopP (k_lock=8, scale=0.50, l0_top1<30.522)`
//! over unmodified `phoenix-lexical-qps` V2.01 on `DEVELOPMENT` ONLY.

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
    extract_orig_protected_tokens, gen_a123_combined, merge_m1_lock_top_p_with_docs,
    qps_tokenize_plain, run_alternates_for_query, run_literal_query, tokenize_literal_tokens,
    CorpusLexicon, GuardMode, GuardTelemetry, FROZEN_K_LOCK, FROZEN_SCALE,
    FROZEN_TRIGGER_L0_TOP1_LT, TOP_K,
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
struct PyArmRow {
    dataset: String,
    query_id: String,
    alternates: Vec<String>,
}

#[derive(Debug, Deserialize)]
struct AdvSuiteCase {
    id: String,
    category: String,
    expected_gate: String,
    focal: String,
    proposal: String,
    query: String,
    target_doc: String,
    notes: String,
}

#[derive(Debug, Deserialize)]
struct AdvCpuAltRow {
    id: String,
    alternates: Vec<String>,
}

#[derive(Debug, Serialize)]
struct ParityDiffSample {
    dataset: String,
    query_id: String,
    py_alts: Vec<String>,
    rust_alts: Vec<String>,
    token_set_equal: bool,
}

#[derive(Debug, Serialize)]
struct GeneratorParityReport {
    schema: &'static str,
    beir_total_queries: usize,
    beir_exact_matches: usize,
    beir_token_set_matches: usize,
    beir_mismatches: usize,
    beir_exact_match_rate: f64,
    beir_token_set_match_rate: f64,
    beir_sample_diffs: Vec<ParityDiffSample>,
    adv_total_cases: usize,
    adv_exact_matches: usize,
    adv_token_set_matches: usize,
    adv_mismatches: usize,
    adv_sample_diffs: Vec<ParityDiffSample>,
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
struct DatasetEvalStats {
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

#[derive(Debug, Serialize)]
struct ArmEvalSummary {
    arm_name: String,
    guard_mode: GuardMode,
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
    guard_telemetry: GuardTelemetry,
    per_dataset: Vec<DatasetEvalStats>,
}

#[derive(Debug, Serialize)]
struct LatencyBreakdown {
    l0_all_queries: LatencySummary,
    frozen_amortized_total: LatencySummary,
    frozen_triggered_only_total: LatencySummary,
    frozen_triggered_gen: LatencySummary,
    frozen_triggered_alt_search: LatencySummary,
    frozen_triggered_guard_merge: LatencySummary,
    per_dataset_l0: BTreeMap<String, LatencySummary>,
    per_dataset_frozen_amortized: BTreeMap<String, LatencySummary>,
}

#[derive(Clone, Debug, Serialize)]
struct AdvArmOutcome {
    merged_top10_target_retrieved: bool,
    merged_target_rank: Option<usize>,
    merged_top_hit_id: Option<String>,
    merged_top_score_or_alt: f32,
    alt_raw_target_retrieved: bool,
    alt_candidates_checked: usize,
    alt_candidates_rejected: usize,
    admitted_new_target_beyond_l0: bool,
    admitted_new_any_beyond_l0_empty: bool,
}

#[derive(Clone, Debug, Serialize)]
struct AdvCaseDetail {
    id: String,
    category: String,
    expected_gate: String,
    query: String,
    focal: String,
    proposal: String,
    target_doc: String,
    notes: String,
    orig_protected_tokens: Vec<String>,
    rust_a123_alternates: Vec<String>,
    l0_target_retrieved: bool,
    l0_target_rank: Option<usize>,
    l0_target_score: f32,
    l0_top_hit_id: Option<String>,
    l0_any_hit: bool,
    unguarded: AdvArmOutcome,
    guarded_bio: AdvArmOutcome,
    guarded_strict: AdvArmOutcome,
}

#[derive(Debug, Serialize)]
struct AdvCategoryAggregate {
    category: String,
    cases: usize,
    l0_retrieved_target: usize,
    unguarded_union_target: usize,
    unguarded_new_target_beyond_l0: usize,
    guarded_bio_union_target: usize,
    guarded_bio_new_target_beyond_l0: usize,
    guarded_strict_union_target: usize,
    guarded_strict_new_target_beyond_l0: usize,
}

#[derive(Debug, Serialize)]
struct AdvSuiteReport {
    total_cases: usize,
    pos_8_l0_retrieved: usize,
    pos_8_unguarded_union: usize,
    pos_8_guarded_bio_union: usize,
    pos_8_guarded_strict_union: usize,
    exact_id_and_prot_nores_7_unguarded_new_pulls: usize,
    exact_id_and_prot_nores_7_guarded_bio_new_pulls: usize,
    exact_id_and_prot_nores_7_guarded_strict_new_pulls: usize,
    neg_28_unguarded_new_pulls: usize,
    neg_28_guarded_bio_new_pulls: usize,
    neg_28_guarded_strict_new_pulls: usize,
    per_category: Vec<AdvCategoryAggregate>,
    semantic_cases_separate_inspection: Vec<AdvCaseDetail>,
    all_cases: Vec<AdvCaseDetail>,
}

#[derive(Debug, Serialize)]
struct FrozenCandidateDevEvalReport {
    schema: &'static str,
    candidate_config: serde_json::Value,
    total_dev_queries: usize,
    index_build_seconds: f64,
    latency: LatencyBreakdown,
    arms: Vec<ArmEvalSummary>,
    adversarial_36: AdvSuiteReport,
}

struct QueryRunCache {
    dataset_idx: usize,
    relevant_docs: HashSet<u64>,
    orig_prot: Vec<String>,
    orig_has_disease: bool,
    l0_hits: Vec<(u64, f32)>,
    l0_rel10: HashSet<u64>,
    l0_qnp10: HashSet<u64>,
    l0_rel100: HashSet<u64>,
    l0_qnp100: HashSet<u64>,
    triggered: bool,
    alt_hits: Vec<(u64, f32)>,
    frozen_bio_merged: Vec<u64>,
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

fn token_sets_equal(py_alts: &[String], rust_alts: &[String]) -> bool {
    if py_alts.len() != rust_alts.len() {
        return false;
    }
    for (p, r) in py_alts.iter().zip(rust_alts.iter()) {
        let ps: HashSet<String> = qps_tokenize_plain(p).into_iter().collect();
        let rs: HashSet<String> = qps_tokenize_plain(r).into_iter().collect();
        if ps != rs {
            return false;
        }
    }
    true
}

fn score_arm(
    ds_order: &[&str],
    qruns: &[QueryRunCache],
    corpus_docs: &[Vec<(String, String)>],
    arm_name: &str,
    guard_mode: GuardMode,
    use_alts: bool,
    frozen_tel: Option<&GuardTelemetry>,
) -> ArmEvalSummary {
    let mut ds_stats: Vec<DatasetEvalStats> = ds_order
        .iter()
        .map(|n| DatasetEvalStats {
            dataset: (*n).to_string(),
            ..Default::default()
        })
        .collect();
    let mut tel = GuardTelemetry::default();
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

    for q in qruns {
        let merged_owned: Vec<u64>;
        let hits: &[u64] = if !use_alts || !q.triggered {
            merged_owned = q.l0_hits.iter().map(|x| x.0).collect();
            &merged_owned
        } else {
            trig_cnt += 1;
            ds_stats[q.dataset_idx].queries_triggered += 1;
            if guard_mode == GuardMode::BioConsistent && frozen_tel.is_some() {
                &q.frozen_bio_merged
            } else {
                let docs = &corpus_docs[q.dataset_idx];
                merged_owned = merge_m1_lock_top_p_with_docs(
                    &q.l0_hits,
                    &q.alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &q.orig_prot,
                    q.orig_has_disease,
                    guard_mode,
                    |d| {
                        let pair = &docs[d as usize];
                        (pair.0.as_str(), pair.1.as_str())
                    },
                    &mut tel,
                );
                &merged_owned
            }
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
        d.hit_at_10 /= qn;
        d.recall_at_10 /= qn;
        d.recall_at_32 /= qn;
        d.recall_at_100 /= qn;
        d.mrr_at_10 /= qn;
        d.net_gain_at_10 = d.recovered_rel_at_10 as isize - d.displaced_l0_at_10 as isize;
        d.net_gain_at_100 = d.recovered_rel_at_100 as isize - d.displaced_l0_at_100 as isize;
    }

    let n = qruns.len().max(1) as f64;
    let final_tel = frozen_tel.cloned().unwrap_or(tel);
    ArmEvalSummary {
        arm_name: arm_name.to_string(),
        guard_mode,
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
        guard_telemetry: final_tel,
        per_dataset: ds_stats,
    }
}

fn run_adversarial_suite(
    suite_path: &PathBuf,
    union_lex: &qps_alt_eval::DatasetLexicon,
) -> Result<AdvSuiteReport> {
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

    let mut all_details = Vec::with_capacity(cases.len());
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

        let (orig_prot, orig_has_dis) = extract_orig_protected_tokens(&c.query);
        let rust_alts = if triggered {
            gen_a123_combined(&c.query, union_lex)
        } else {
            Vec::new()
        };
        let (alt_hits, _) = if triggered && !rust_alts.is_empty() {
            run_alternates_for_query(&index, &rust_alts, &mut scratch, &mut hits_buf)?
        } else {
            (Vec::new(), 0)
        };
        let alt_raw_pos = alt_hits.iter().position(|&(d, _)| d == idx as u64);

        let eval_mode = |mode: GuardMode| -> AdvArmOutcome {
            let mut tel = GuardTelemetry::default();
            let merged = if triggered && !alt_hits.is_empty() {
                merge_m1_lock_top_p_with_docs(
                    &l0_hits,
                    &alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &orig_prot,
                    orig_has_dis,
                    mode,
                    |d| {
                        let p = &docs_text[d as usize];
                        (p.0.as_str(), p.1.as_str())
                    },
                    &mut tel,
                )
            } else {
                l0_hits.iter().map(|x| x.0).collect()
            };
            let mpos = merged.iter().take(10).position(|&d| d == idx as u64);
            AdvArmOutcome {
                merged_top10_target_retrieved: mpos.is_some(),
                merged_target_rank: mpos.map(|p| p + 1),
                merged_top_hit_id: merged.first().map(|&d| cases[d as usize].id.clone()),
                merged_top_score_or_alt: alt_hits.first().map(|x| x.1).unwrap_or(l0_top1),
                alt_raw_target_retrieved: alt_raw_pos.is_some(),
                alt_candidates_checked: tel.alt_candidates_checked,
                alt_candidates_rejected: tel.alt_candidates_rejected,
                admitted_new_target_beyond_l0: l0_pos.is_none() && mpos.is_some(),
                admitted_new_any_beyond_l0_empty: l0_hits.is_empty() && !merged.is_empty(),
            }
        };

        let unguarded = eval_mode(GuardMode::None);
        let guarded_bio = eval_mode(GuardMode::BioConsistent);
        let guarded_strict = eval_mode(GuardMode::Strict);

        all_details.push(AdvCaseDetail {
            id: c.id.clone(),
            category: c.category.clone(),
            expected_gate: c.expected_gate.clone(),
            query: c.query.clone(),
            focal: c.focal.clone(),
            proposal: c.proposal.clone(),
            target_doc: c.target_doc.clone(),
            notes: c.notes.clone(),
            orig_protected_tokens: orig_prot,
            rust_a123_alternates: rust_alts,
            l0_target_retrieved: l0_pos.is_some(),
            l0_target_rank: l0_pos.map(|p| p + 1),
            l0_target_score: l0_pos.map(|p| l0_hits[p].1).unwrap_or(0.0),
            l0_top_hit_id: l0_hits.first().map(|&(d, _)| cases[d as usize].id.clone()),
            l0_any_hit: !l0_hits.is_empty(),
            unguarded,
            guarded_bio,
            guarded_strict,
        });
    }

    let cats = [
        "single_token_domain_equivalent",
        "multiword_phrase_paraphrase",
        "wrong_sense_homonym",
        "reversed_roles",
        "negation_and_modal",
        "historical_vs_current",
        "exact_identifier_protected",
        "legitimate_no_result",
    ];
    let mut per_cat = Vec::new();
    for cat in cats {
        let rows: Vec<&AdvCaseDetail> = all_details.iter().filter(|d| d.category == cat).collect();
        per_cat.push(AdvCategoryAggregate {
            category: cat.to_string(),
            cases: rows.len(),
            l0_retrieved_target: rows.iter().filter(|r| r.l0_target_retrieved).count(),
            unguarded_union_target: rows
                .iter()
                .filter(|r| r.unguarded.merged_top10_target_retrieved)
                .count(),
            unguarded_new_target_beyond_l0: rows
                .iter()
                .filter(|r| r.unguarded.admitted_new_target_beyond_l0)
                .count(),
            guarded_bio_union_target: rows
                .iter()
                .filter(|r| r.guarded_bio.merged_top10_target_retrieved)
                .count(),
            guarded_bio_new_target_beyond_l0: rows
                .iter()
                .filter(|r| r.guarded_bio.admitted_new_target_beyond_l0)
                .count(),
            guarded_strict_union_target: rows
                .iter()
                .filter(|r| r.guarded_strict.merged_top10_target_retrieved)
                .count(),
            guarded_strict_new_target_beyond_l0: rows
                .iter()
                .filter(|r| r.guarded_strict.admitted_new_target_beyond_l0)
                .count(),
        });
    }

    let is_pos = |cat: &str| {
        matches!(
            cat,
            "single_token_domain_equivalent" | "multiword_phrase_paraphrase"
        )
    };
    let is_prot_id_or_prot_nores = |d: &AdvCaseDetail| {
        d.category == "exact_identifier_protected"
            || (d.category == "legitimate_no_result" && d.expected_gate == "BYPASS_PROTECTED_ID")
    };

    let semantic_insp: Vec<AdvCaseDetail> = all_details
        .iter()
        .filter(|d| {
            matches!(
                d.category.as_str(),
                "reversed_roles"
                    | "negation_and_modal"
                    | "historical_vs_current"
                    | "wrong_sense_homonym"
            ) || (d.category == "legitimate_no_result" && d.expected_gate == "REJECT")
        })
        .cloned()
        .collect();

    Ok(AdvSuiteReport {
        total_cases: all_details.len(),
        pos_8_l0_retrieved: all_details
            .iter()
            .filter(|d| is_pos(&d.category) && d.l0_target_retrieved)
            .count(),
        pos_8_unguarded_union: all_details
            .iter()
            .filter(|d| is_pos(&d.category) && d.unguarded.merged_top10_target_retrieved)
            .count(),
        pos_8_guarded_bio_union: all_details
            .iter()
            .filter(|d| is_pos(&d.category) && d.guarded_bio.merged_top10_target_retrieved)
            .count(),
        pos_8_guarded_strict_union: all_details
            .iter()
            .filter(|d| is_pos(&d.category) && d.guarded_strict.merged_top10_target_retrieved)
            .count(),
        exact_id_and_prot_nores_7_unguarded_new_pulls: all_details
            .iter()
            .filter(|d| is_prot_id_or_prot_nores(d) && d.unguarded.admitted_new_target_beyond_l0)
            .count(),
        exact_id_and_prot_nores_7_guarded_bio_new_pulls: all_details
            .iter()
            .filter(|d| is_prot_id_or_prot_nores(d) && d.guarded_bio.admitted_new_target_beyond_l0)
            .count(),
        exact_id_and_prot_nores_7_guarded_strict_new_pulls: all_details
            .iter()
            .filter(|d| {
                is_prot_id_or_prot_nores(d) && d.guarded_strict.admitted_new_target_beyond_l0
            })
            .count(),
        neg_28_unguarded_new_pulls: all_details
            .iter()
            .filter(|d| !is_pos(&d.category) && d.unguarded.admitted_new_target_beyond_l0)
            .count(),
        neg_28_guarded_bio_new_pulls: all_details
            .iter()
            .filter(|d| !is_pos(&d.category) && d.guarded_bio.admitted_new_target_beyond_l0)
            .count(),
        neg_28_guarded_strict_new_pulls: all_details
            .iter()
            .filter(|d| !is_pos(&d.category) && d.guarded_strict.admitted_new_target_beyond_l0)
            .count(),
        per_category: per_cat,
        semantic_cases_separate_inspection: semantic_insp,
        all_cases: all_details,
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

    let dev_cohort: DevCohortFile = serde_json::from_reader(BufReader::new(File::open(
        it0_artifacts.join("dev_queries_and_qrels.json"),
    )?))?;

    // 1. Check exact Rust vs Python generator parity on 10,363 BEIR DEV + 36 Adv cases
    let mut py_beir_alts: HashMap<(String, String), Vec<String>> = HashMap::new();
    for line_res in BufReader::new(File::open(
        it2_dir.join("cache").join("alts_A123_Combined_CPU.jsonl"),
    )?)
    .lines()
    {
        let l = line_res?;
        if !l.trim().is_empty() {
            let r: PyArmRow = serde_json::from_str(&l)?;
            py_beir_alts.insert((r.dataset, r.query_id), r.alternates);
        }
    }

    let ds_order = ["arguana", "quora", "trec-covid", "scidocs"];
    let mut beir_exact = 0usize;
    let mut beir_tset = 0usize;
    let mut beir_mis = 0usize;
    let mut beir_diffs = Vec::new();

    for ds_name in ds_order {
        let ds = dev_cohort
            .datasets
            .get(ds_name)
            .with_context(|| format!("missing {ds_name}"))?;
        let ds_lex = lexicon
            .datasets
            .get(ds_name)
            .with_context(|| format!("missing lex {ds_name}"))?;
        for q in &ds.queries {
            let rust_alts = gen_a123_combined(&q.text, ds_lex);
            let py_alts = py_beir_alts
                .get(&(ds_name.to_string(), q.query_id.clone()))
                .cloned()
                .unwrap_or_default();
            if rust_alts == py_alts {
                beir_exact += 1;
                beir_tset += 1;
            } else if token_sets_equal(&py_alts, &rust_alts) {
                beir_tset += 1;
                if beir_diffs.len() < 25 {
                    beir_diffs.push(ParityDiffSample {
                        dataset: ds_name.to_string(),
                        query_id: q.query_id.clone(),
                        py_alts,
                        rust_alts,
                        token_set_equal: true,
                    });
                }
            } else {
                beir_mis += 1;
                if beir_diffs.len() < 25 {
                    beir_diffs.push(ParityDiffSample {
                        dataset: ds_name.to_string(),
                        query_id: q.query_id.clone(),
                        py_alts,
                        rust_alts,
                        token_set_equal: false,
                    });
                }
            }
        }
    }

    let adv_suite_path = it0_artifacts.join("phoenix_dev_adversarial_suite.jsonl");
    let py_adv_map: HashMap<String, Vec<AdvCpuAltRow>> = serde_json::from_reader(BufReader::new(
        File::open(it2_dir.join("cache").join("adv_36_cpu_alts.json"))?,
    ))?;
    let py_adv_a123: HashMap<String, Vec<String>> = py_adv_map
        .get("A123_Combined_CPU")
        .context("missing A123_Combined_CPU in adv_36_cpu_alts.json")?
        .iter()
        .map(|r| (r.id.clone(), r.alternates.clone()))
        .collect();

    let mut adv_exact = 0usize;
    let mut adv_tset = 0usize;
    let mut adv_mis = 0usize;
    let mut adv_diffs = Vec::new();
    let mut adv_cases = Vec::new();
    for line_res in BufReader::new(File::open(&adv_suite_path)?).lines() {
        let l = line_res?;
        if !l.trim().is_empty() {
            adv_cases.push(serde_json::from_str::<AdvSuiteCase>(&l)?);
        }
    }
    for c in &adv_cases {
        let rust_alts = gen_a123_combined(&c.query, &union_lex);
        let py_alts = py_adv_a123.get(&c.id).cloned().unwrap_or_default();
        if rust_alts == py_alts {
            adv_exact += 1;
            adv_tset += 1;
        } else if token_sets_equal(&py_alts, &rust_alts) {
            adv_tset += 1;
            adv_diffs.push(ParityDiffSample {
                dataset: "adv_36".to_string(),
                query_id: c.id.clone(),
                py_alts,
                rust_alts,
                token_set_equal: true,
            });
        } else {
            adv_mis += 1;
            adv_diffs.push(ParityDiffSample {
                dataset: "adv_36".to_string(),
                query_id: c.id.clone(),
                py_alts,
                rust_alts,
                token_set_equal: false,
            });
        }
    }

    let parity_report = GeneratorParityReport {
        schema: "phoenix.contextual_retrieval_02.frozen_generator_parity/v1",
        beir_total_queries: 10363,
        beir_exact_matches: beir_exact,
        beir_token_set_matches: beir_tset,
        beir_mismatches: beir_mis,
        beir_exact_match_rate: beir_exact as f64 / 10363.0,
        beir_token_set_match_rate: beir_tset as f64 / 10363.0,
        beir_sample_diffs: beir_diffs,
        adv_total_cases: adv_cases.len(),
        adv_exact_matches: adv_exact,
        adv_token_set_matches: adv_tset,
        adv_mismatches: adv_mis,
        adv_sample_diffs: adv_diffs,
    };
    let results_dir = it2_dir.join("results");
    std::fs::create_dir_all(&results_dir)?;
    serde_json::to_writer_pretty(
        File::create(results_dir.join("frozen_generator_parity.json"))?,
        &parity_report,
    )?;
    eprintln!(
        "Generator Parity BEIR: exact={beir_exact}/10363, token_set={beir_tset}/10363, mismatch={beir_mis}; Adv36: exact={adv_exact}/36, token_set={adv_tset}/36, mismatch={adv_mis}"
    );

    // 2. Index BEIR corpora into unmodified QpsIndex & retain (title, text) strings for real prot_tokens_in_doc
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

    for ds_name in ds_order {
        let ds = dev_cohort
            .datasets
            .get(ds_name)
            .with_context(|| format!("missing {ds_name}"))?;
        eprintln!("Indexing {ds_name} ({} docs)...", ds.corpus_records);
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

    // 3. Timed live integrated Rust execution over all 10,363 DEV queries
    let mut qruns: Vec<QueryRunCache> = Vec::with_capacity(10363);
    let mut l0_all_lats = Vec::with_capacity(10363);
    let mut frozen_all_lats = Vec::with_capacity(10363);
    let mut trig_total_lats = Vec::new();
    let mut trig_gen_lats = Vec::new();
    let mut trig_alt_search_lats = Vec::new();
    let mut trig_guard_merge_lats = Vec::new();
    let mut lats_l0_by_ds: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut lats_fr_by_ds: BTreeMap<String, Vec<f64>> = BTreeMap::new();
    let mut frozen_tel = GuardTelemetry::default();
    let mut hits_buf = Vec::with_capacity(TOP_K);

    for (ds_idx, ds_name) in ds_order.iter().enumerate() {
        let ds = dev_cohort.datasets.get(*ds_name).unwrap();
        let ds_lex = lexicon.datasets.get(*ds_name).unwrap();
        let docs = &corpus_docs[ds_idx];
        let id_map = &doc_id_maps[ds_idx];
        let l0_ds_vec = lats_l0_by_ds.entry((*ds_name).to_string()).or_default();
        let fr_ds_vec = lats_fr_by_ds.entry((*ds_name).to_string()).or_default();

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

            let mut gen_us = 0.0;
            let mut alt_search_us = 0.0;
            let mut guard_merge_us = 0.0;
            let mut alt_hits = Vec::new();
            let mut frozen_bio_merged = Vec::new();
            let mut orig_prot = Vec::new();
            let mut orig_has_dis = false;

            if triggered {
                let tg = Instant::now();
                let alts = gen_a123_combined(&q.text, ds_lex);
                gen_us = tg.elapsed().as_secs_f64() * 1_000_000.0;

                if !alts.is_empty() {
                    let ta = Instant::now();
                    let (ah, _) = run_alternates_for_query(
                        &indices[ds_idx],
                        &alts,
                        &mut scratches[ds_idx],
                        &mut hits_buf,
                    )?;
                    alt_hits = ah;
                    alt_search_us = ta.elapsed().as_secs_f64() * 1_000_000.0;
                }

                let tm = Instant::now();
                let (op, hd) = extract_orig_protected_tokens(&q.text);
                orig_prot = op;
                orig_has_dis = hd;
                frozen_bio_merged = merge_m1_lock_top_p_with_docs(
                    &l0_hits,
                    &alt_hits,
                    FROZEN_K_LOCK,
                    FROZEN_SCALE,
                    &orig_prot,
                    orig_has_dis,
                    GuardMode::BioConsistent,
                    |d| {
                        let pair = &docs[d as usize];
                        (pair.0.as_str(), pair.1.as_str())
                    },
                    &mut frozen_tel,
                );
                guard_merge_us = tm.elapsed().as_secs_f64() * 1_000_000.0;

                let tot_trig_us = l0_us + gen_us + alt_search_us + guard_merge_us;
                trig_total_lats.push(tot_trig_us);
                trig_gen_lats.push(gen_us);
                trig_alt_search_lats.push(alt_search_us);
                trig_guard_merge_lats.push(guard_merge_us);
            }

            let tot_us = l0_us + gen_us + alt_search_us + guard_merge_us;
            l0_all_lats.push(l0_us);
            frozen_all_lats.push(tot_us);
            l0_ds_vec.push(l0_us);
            fr_ds_vec.push(tot_us);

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

            qruns.push(QueryRunCache {
                dataset_idx: ds_idx,
                relevant_docs: rel_docs,
                orig_prot,
                orig_has_disease: orig_has_dis,
                l0_hits,
                l0_rel10,
                l0_qnp10,
                l0_rel100,
                l0_qnp100,
                triggered,
                alt_hits,
                frozen_bio_merged,
            });
        }
    }

    let l0_summary = score_arm(
        &ds_order,
        &qruns,
        &corpus_docs,
        "L0_literal",
        GuardMode::None,
        false,
        None,
    );
    if qruns.len() == 10363
        && (l0_summary.rel_hits_at_10 != 9586 || l0_summary.rel_hits_at_100 != 13489)
    {
        bail!(
            "Exact L0_literal parity failed: got rel@10={}, rel@100={} (expected 9586 / 13489)",
            l0_summary.rel_hits_at_10,
            l0_summary.rel_hits_at_100
        );
    }

    let unguarded_summary = score_arm(
        &ds_order,
        &qruns,
        &corpus_docs,
        "Rust_A123_Unguarded",
        GuardMode::None,
        true,
        None,
    );
    let frozen_bio_summary = score_arm(
        &ds_order,
        &qruns,
        &corpus_docs,
        "Frozen_A123_Guarded_BioConsistent",
        GuardMode::BioConsistent,
        true,
        Some(&frozen_tel),
    );
    let strict_summary = score_arm(
        &ds_order,
        &qruns,
        &corpus_docs,
        "Diagnostic_A123_Guarded_Strict",
        GuardMode::Strict,
        true,
        None,
    );

    let adv_report = run_adversarial_suite(&adv_suite_path, &union_lex)?;

    let mut per_ds_l0 = BTreeMap::new();
    let mut per_ds_fr = BTreeMap::new();
    for ds_name in ds_order {
        per_ds_l0.insert(
            ds_name.to_string(),
            summarize_latencies(&lats_l0_by_ds[ds_name]),
        );
        per_ds_fr.insert(
            ds_name.to_string(),
            summarize_latencies(&lats_fr_by_ds[ds_name]),
        );
    }

    let final_report = FrozenCandidateDevEvalReport {
        schema: "phoenix.contextual_retrieval_02.frozen_candidate_dev_eval/v1",
        candidate_config: serde_json::json!({
            "generator": "A123_Combined_CPU",
            "phrase_rules": "PHRASE_RULES_STRICT + PHRASE_RULES_BIO_ALIASES (retrieval mechanism only)",
            "merge_policy": "M1_LockTopP",
            "trigger": "l0_hits.len() < 10 || l0_top1_score < 30.522",
            "k_lock": FROZEN_K_LOCK,
            "scale": FROZEN_SCALE,
            "guard_mode": "BioConsistent (primary) + Strict (diagnostic)",
            "incumbent": "QPS V2.01 (phoenix-lexical-qps unchanged)",
        }),
        total_dev_queries: qruns.len(),
        index_build_seconds: (index_build_seconds * 100.0).round() / 100.0,
        latency: LatencyBreakdown {
            l0_all_queries: summarize_latencies(&l0_all_lats),
            frozen_amortized_total: summarize_latencies(&frozen_all_lats),
            frozen_triggered_only_total: summarize_latencies(&trig_total_lats),
            frozen_triggered_gen: summarize_latencies(&trig_gen_lats),
            frozen_triggered_alt_search: summarize_latencies(&trig_alt_search_lats),
            frozen_triggered_guard_merge: summarize_latencies(&trig_guard_merge_lats),
            per_dataset_l0: per_ds_l0,
            per_dataset_frozen_amortized: per_ds_fr,
        },
        arms: vec![
            l0_summary,
            unguarded_summary,
            frozen_bio_summary,
            strict_summary,
        ],
        adversarial_36: adv_report,
    };

    let out_path = results_dir.join("frozen_candidate_dev_eval.json");
    serde_json::to_writer_pretty(File::create(&out_path)?, &final_report)?;
    println!(
        "Wrote integrated frozen candidate DEV evaluation to {}",
        out_path.display()
    );
    Ok(())
}
