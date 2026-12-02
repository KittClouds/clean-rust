use std::collections::{BTreeMap, HashMap, HashSet};

use serde::{Deserialize, Serialize};

use crate::corpus::{AuthorizedSpan, DevQuery};

pub const COMMON_CONTEXT_TOKEN_BUDGET: usize = 1_500;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RankedSpanItem {
    pub numeric_id: u64,
    pub span_id: String,
    pub doc_id: String,
    pub score: f64,
    pub channel_source: String,
    pub authoritative_provenance: bool,
    pub inferred_provenance: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RetrievalMetricsSummary {
    pub method_id: String,
    pub category: String,
    pub query_count: usize,
    pub recall_at_5: f64,
    pub recall_at_10: f64,
    pub recall_at_20: f64,
    pub doc_recall_at_10: f64,
    pub mrr_at_10: f64,
    pub ndcg_at_10: f64,
    #[serde(default)]
    pub packed_budget_1500_recall: f64,
    #[serde(default)]
    pub packed_budget_1500_ndcg: f64,
    #[serde(default)]
    pub mean_packed_spans: f64,
    #[serde(default)]
    pub mean_packed_tokens: f64,
    #[serde(default)]
    pub superseded_trap_rate_top10: f64,
    #[serde(default)]
    pub abstention_probe_count: usize,
    #[serde(default)]
    pub abstention_mean_top1_score: f64,
    #[serde(default)]
    pub abstention_max_top1_score: f64,
    pub anns_fidelity_vs_exact: Option<AnnsFidelitySummary>,
    pub latency_ms: LatencyStatsMs,
    pub by_regime: BTreeMap<String, RegimeMetricSlice>,
    pub notes: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AnnsFidelitySummary {
    pub exact_reference_id: String,
    pub recall_at_5_vs_exact: f64,
    pub recall_at_10_vs_exact: f64,
    pub ndcg_at_10_vs_exact: f64,
    pub top1_exact_agreement: f64,
    #[serde(default)]
    pub shortlist_miss_rate_top10: f64,
    #[serde(default)]
    pub admitted_exact_top10_rate: f64,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct LatencyStatsMs {
    pub cold_first_ms: f64,
    pub warm_mean_ms: f64,
    pub warm_p50_ms: f64,
    pub warm_p95_ms: f64,
    pub warm_max_ms: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RegimeMetricSlice {
    pub query_count: usize,
    pub recall_at_10: f64,
    pub mrr_at_10: f64,
    pub ndcg_at_10: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PerQueryEvalRow {
    pub query_id: String,
    pub regime: String,
    pub recall_at_5: f64,
    pub recall_at_10: f64,
    pub recall_at_20: f64,
    pub doc_recall_at_10: f64,
    pub mrr_at_10: f64,
    pub ndcg_at_10: f64,
    pub context_tokens_top10: usize,
}

pub fn estimate_tokens(text: &str) -> usize {
    let words = text.split_whitespace().count();
    let chars_div4 = text.len().div_ceil(4);
    words.max(chars_div4).max(1)
}

pub fn summarize_latencies(cold_first_ms: f64, warm_samples_ms: &[f64]) -> LatencyStatsMs {
    if warm_samples_ms.is_empty() {
        return LatencyStatsMs {
            cold_first_ms,
            warm_mean_ms: cold_first_ms,
            warm_p50_ms: cold_first_ms,
            warm_p95_ms: cold_first_ms,
            warm_max_ms: cold_first_ms,
        };
    }
    let mut sorted = warm_samples_ms.to_vec();
    sorted.sort_by(|a, b| a.total_cmp(b));
    let mean = sorted.iter().sum::<f64>() / sorted.len() as f64;
    let p50 = sorted[sorted.len() / 2];
    let p95_idx = ((sorted.len() as f64) * 0.95).ceil() as usize;
    let p95 = sorted[p95_idx.saturating_sub(1).min(sorted.len() - 1)];
    let max_v = *sorted.last().unwrap_or(&cold_first_ms);
    LatencyStatsMs {
        cold_first_ms,
        warm_mean_ms: mean,
        warm_p50_ms: p50,
        warm_p95_ms: p95,
        warm_max_ms: max_v,
    }
}

pub fn budget_truncate_spans(
    ranked: &[RankedSpanItem],
    by_num: &HashMap<u64, &AuthorizedSpan>,
    max_tokens: usize,
) -> (Vec<RankedSpanItem>, usize) {
    let mut kept = Vec::new();
    let mut used = 0usize;
    for item in ranked {
        let tok = by_num
            .get(&item.numeric_id)
            .map(|sp| estimate_tokens(&sp.text))
            .unwrap_or(64);
        if !kept.is_empty() && used + tok > max_tokens {
            break;
        }
        used += tok;
        kept.push(item.clone());
    }
    (kept, used)
}

fn dcg_at_k(hits: &[String], gold: &HashSet<&str>, k: usize) -> f64 {
    hits.iter()
        .take(k)
        .enumerate()
        .map(|(i, id)| {
            if gold.contains(id.as_str()) {
                1.0 / ((i + 2) as f64).log2()
            } else {
                0.0
            }
        })
        .sum()
}

fn ideal_dcg(rel_count: usize, k: usize) -> f64 {
    let n = rel_count.min(k);
    (0..n).map(|i| 1.0 / ((i + 2) as f64).log2()).sum()
}

pub fn evaluate_method(
    method_id: &str,
    category: &str,
    queries: &[DevQuery],
    per_query_hits: &HashMap<String, Vec<RankedSpanItem>>,
    exact_reference: Option<(&str, &HashMap<String, Vec<RankedSpanItem>>)>,
    by_num: &HashMap<u64, &AuthorizedSpan>,
    latency_ms: LatencyStatsMs,
    notes: &str,
) -> (RetrievalMetricsSummary, Vec<PerQueryEvalRow>) {
    let mut rows = Vec::with_capacity(queries.len());
    let mut r5_sum = 0.0;
    let mut r10_sum = 0.0;
    let mut r20_sum = 0.0;
    let mut dr10_sum = 0.0;
    let mut mrr10_sum = 0.0;
    let mut ndcg10_sum = 0.0;
    let mut pack_r_sum = 0.0;
    let mut pack_ndcg_sum = 0.0;
    let mut pack_spans_sum = 0.0;
    let mut pack_tok_sum = 0.0;
    let mut answerable_cnt = 0usize;

    let mut sup_trap_sum = 0.0;
    let mut sup_q_cnt = 0usize;
    let mut abst_cnt = 0usize;
    let mut abst_top1_sum = 0.0;
    let mut abst_top1_max = 0.0_f64;

    let mut regime_acc: BTreeMap<String, Vec<(f64, f64, f64)>> = BTreeMap::new();

    for q in queries {
        let hits = per_query_hits.get(&q.id).map(Vec::as_slice).unwrap_or(&[]);
        let (packed, packed_toks) = budget_truncate_spans(hits, by_num, COMMON_CONTEXT_TOKEN_BUDGET);

        if q.is_abstention_probe || q.relevant_span_ids.is_empty() {
            abst_cnt += 1;
            let top1 = hits.first().map_or(0.0, |h| h.score);
            abst_top1_sum += top1;
            abst_top1_max = abst_top1_max.max(top1);
            rows.push(PerQueryEvalRow {
                query_id: q.id.clone(),
                regime: q.regime.clone(),
                recall_at_5: 0.0,
                recall_at_10: 0.0,
                recall_at_20: 0.0,
                doc_recall_at_10: 0.0,
                mrr_at_10: 0.0,
                ndcg_at_10: 0.0,
                context_tokens_top10: packed_toks,
            });
            continue;
        }

        answerable_cnt += 1;
        let hit_spans: Vec<String> = hits.iter().map(|h| h.span_id.clone()).collect();
        let packed_spans: Vec<String> = packed.iter().map(|h| h.span_id.clone()).collect();
        let hit_docs10: HashSet<&str> = hits.iter().take(10).map(|h| h.doc_id.as_str()).collect();
        let gold_spans: HashSet<&str> = q.relevant_span_ids.iter().map(String::as_str).collect();
        let gold_docs: HashSet<&str> = q.relevant_doc_ids.iter().map(String::as_str).collect();

        let recall_at = |k: usize| -> f64 {
            if gold_spans.is_empty() {
                return 0.0;
            }
            let found: HashSet<&str> = hit_spans
                .iter()
                .take(k)
                .map(String::as_str)
                .filter(|id| gold_spans.contains(*id))
                .collect();
            found.len() as f64 / gold_spans.len() as f64
        };

        let r5 = recall_at(5);
        let r10 = recall_at(10);
        let r20 = recall_at(20);
        let dr10 = if gold_docs.is_empty() {
            0.0
        } else {
            gold_docs.iter().filter(|d| hit_docs10.contains(**d)).count() as f64
                / gold_docs.len() as f64
        };
        let mrr10 = hit_spans
            .iter()
            .take(10)
            .position(|id| gold_spans.contains(id.as_str()))
            .map_or(0.0, |idx| 1.0 / (idx + 1) as f64);
        let idcg = ideal_dcg(gold_spans.len(), 10);
        let ndcg10 = if idcg > 0.0 {
            dcg_at_k(&hit_spans, &gold_spans, 10) / idcg
        } else {
            0.0
        };

        let pack_found: HashSet<&str> = packed_spans
            .iter()
            .map(String::as_str)
            .filter(|id| gold_spans.contains(*id))
            .collect();
        let pack_r = pack_found.len() as f64 / gold_spans.len().max(1) as f64;
        let pack_idcg = ideal_dcg(gold_spans.len(), packed_spans.len().max(1));
        let pack_ndcg = if pack_idcg > 0.0 {
            dcg_at_k(&packed_spans, &gold_spans, packed_spans.len()) / pack_idcg
        } else {
            0.0
        };

        if !q.superseded_span_ids.is_empty() {
            sup_q_cnt += 1;
            let sup_set: HashSet<&str> = q.superseded_span_ids.iter().map(String::as_str).collect();
            let top10_len = hit_spans.len().min(10);
            if top10_len > 0 {
                let sup_hits = hit_spans.iter().take(10).filter(|s| sup_set.contains(s.as_str())).count();
                sup_trap_sum += sup_hits as f64 / top10_len as f64;
            }
        }

        let (_, tok10) = budget_truncate_spans(&hits[..hits.len().min(10)], by_num, COMMON_CONTEXT_TOKEN_BUDGET);

        r5_sum += r5;
        r10_sum += r10;
        r20_sum += r20;
        dr10_sum += dr10;
        mrr10_sum += mrr10;
        ndcg10_sum += ndcg10;
        pack_r_sum += pack_r;
        pack_ndcg_sum += pack_ndcg;
        pack_spans_sum += packed.len() as f64;
        pack_tok_sum += packed_toks as f64;

        regime_acc
            .entry(q.regime.clone())
            .or_default()
            .push((r10, mrr10, ndcg10));

        rows.push(PerQueryEvalRow {
            query_id: q.id.clone(),
            regime: q.regime.clone(),
            recall_at_5: r5,
            recall_at_10: r10,
            recall_at_20: r20,
            doc_recall_at_10: dr10,
            mrr_at_10: mrr10,
            ndcg_at_10: ndcg10,
            context_tokens_top10: tok10,
        });
    }

    let n = answerable_cnt.max(1) as f64;
    let by_regime = regime_acc
        .into_iter()
        .map(|(k, vals)| {
            let m = vals.len().max(1) as f64;
            let slice = RegimeMetricSlice {
                query_count: vals.len(),
                recall_at_10: vals.iter().map(|v| v.0).sum::<f64>() / m,
                mrr_at_10: vals.iter().map(|v| v.1).sum::<f64>() / m,
                ndcg_at_10: vals.iter().map(|v| v.2).sum::<f64>() / m,
            };
            (k, slice)
        })
        .collect();

    let n_all = queries.len().max(1) as f64;
    let anns_fidelity_vs_exact = exact_reference.map(|(ref_id, ref_map)| {
        let mut fr5 = 0.0;
        let mut fr10 = 0.0;
        let mut fndcg10 = 0.0;
        let mut top1_ok = 0.0;
        let mut admit_any = 0.0;
        for q in queries {
            let approx = per_query_hits.get(&q.id).map(Vec::as_slice).unwrap_or(&[]);
            let exact = ref_map.get(&q.id).map(Vec::as_slice).unwrap_or(&[]);
            let exact5: HashSet<&str> = exact.iter().take(5).map(|h| h.span_id.as_str()).collect();
            let exact10: HashSet<&str> = exact.iter().take(10).map(|h| h.span_id.as_str()).collect();
            let approx_ids: Vec<String> = approx.iter().map(|h| h.span_id.clone()).collect();
            let approx_all_set: HashSet<&str> = approx_ids.iter().map(String::as_str).collect();
            if !exact5.is_empty() {
                let ov5: HashSet<&str> = approx_ids
                    .iter()
                    .take(5)
                    .map(String::as_str)
                    .filter(|id| exact5.contains(*id))
                    .collect();
                fr5 += ov5.len() as f64 / exact5.len() as f64;
            }
            if !exact10.is_empty() {
                let ov10: HashSet<&str> = approx_ids
                    .iter()
                    .take(10)
                    .map(String::as_str)
                    .filter(|id| exact10.contains(*id))
                    .collect();
                fr10 += ov10.len() as f64 / exact10.len() as f64;
                let ov_any = exact10.iter().filter(|id| approx_all_set.contains(*id)).count();
                admit_any += ov_any as f64 / exact10.len() as f64;
                let idcg = ideal_dcg(exact10.len(), 10);
                if idcg > 0.0 {
                    fndcg10 += dcg_at_k(&approx_ids, &exact10, 10) / idcg;
                }
            }
            if let (Some(a0), Some(e0)) = (approx.first(), exact.first()) {
                if a0.span_id == e0.span_id {
                    top1_ok += 1.0;
                }
            }
        }
        let admitted_rate = admit_any / n_all;
        AnnsFidelitySummary {
            exact_reference_id: ref_id.to_string(),
            recall_at_5_vs_exact: fr5 / n_all,
            recall_at_10_vs_exact: fr10 / n_all,
            ndcg_at_10_vs_exact: fndcg10 / n_all,
            top1_exact_agreement: top1_ok / n_all,
            shortlist_miss_rate_top10: (1.0 - admitted_rate).max(0.0),
            admitted_exact_top10_rate: admitted_rate,
        }
    });

    (
        RetrievalMetricsSummary {
            method_id: method_id.to_string(),
            category: category.to_string(),
            query_count: answerable_cnt,
            recall_at_5: r5_sum / n,
            recall_at_10: r10_sum / n,
            recall_at_20: r20_sum / n,
            doc_recall_at_10: dr10_sum / n,
            mrr_at_10: mrr10_sum / n,
            ndcg_at_10: ndcg10_sum / n,
            packed_budget_1500_recall: pack_r_sum / n,
            packed_budget_1500_ndcg: pack_ndcg_sum / n,
            mean_packed_spans: pack_spans_sum / n,
            mean_packed_tokens: pack_tok_sum / n,
            superseded_trap_rate_top10: if sup_q_cnt > 0 {
                sup_trap_sum / sup_q_cnt as f64
            } else {
                0.0
            },
            abstention_probe_count: abst_cnt,
            abstention_mean_top1_score: if abst_cnt > 0 {
                abst_top1_sum / abst_cnt as f64
            } else {
                0.0
            },
            abstention_max_top1_score: abst_top1_max,
            anns_fidelity_vs_exact,
            latency_ms,
            by_regime,
            notes: notes.to_string(),
        },
        rows,
    )
}
