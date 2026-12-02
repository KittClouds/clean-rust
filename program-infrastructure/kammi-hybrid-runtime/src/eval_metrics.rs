use std::collections::{BTreeMap, HashSet};

use serde::{Deserialize, Serialize};

use crate::corpus::{normalize_revision_stem, SnapshotSpan};
use crate::retrieval::RetrievalPacket;

#[derive(Clone, Debug, Deserialize)]
pub struct DiagnosticQuery {
    pub id: String,
    pub regime: String,
    pub text: String,
    #[serde(default)]
    pub relevant_span_ids: Vec<String>,
    #[serde(default)]
    pub relevant_doc_ids: Vec<String>,
    #[serde(default)]
    pub superseded_span_ids: Vec<String>,
    #[serde(default)]
    pub is_abstention_probe: bool,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct LatencyDistributionMs {
    pub cold_first_ms: f64,
    pub warm_mean_ms: f64,
    pub warm_p50_ms: f64,
    pub warm_p95_ms: f64,
    pub warm_p99_ms: f64,
    pub warm_max_ms: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DepthFidelityMetrics {
    pub exact_reference_backend: String,
    pub eval_depth: usize,
    pub exact_overlap_rate: f64,
    pub ndcg_at_depth_vs_exact: f64,
    pub top1_exact_agreement: f64,
    pub order_parity_rate: f64,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct TimerContainmentAudit {
    pub invocations_checked: usize,
    pub containment_violations: usize,
    pub max_stage_minus_wall_ms: f64,
    pub max_seq_sum_minus_wall_ms: f64,
    pub max_conc_crit_minus_wall_ms: f64,
    pub population_matched_with_wall: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DiagnosticEvalReport {
    pub method_id: String,
    pub execution_mode: String,
    pub scope_tag: String,
    pub answerable_evaluated: usize,
    pub skipped_excluded_gold_queries: usize,
    pub recall_at_10: f64,
    pub mrr_at_10: f64,
    pub ndcg_at_10: f64,
    pub packed_budget_1500_ndcg: f64,
    pub packed_budget_1500_recall: f64,
    pub witness_complete_1500_rate: f64,
    pub mean_packed_spans: f64,
    pub mean_packed_tokens: f64,
    pub direct_e2e_wall_ms: LatencyDistributionMs,
    pub t_embed_warm_p50_ms: f64,
    pub t_lexical_warm_p50_ms: f64,
    pub t_ann_warm_p50_ms: f64,
    pub t_graph_warm_p50_ms: f64,
    pub t_fuse_warm_p50_ms: f64,
    pub t_pack_warm_p50_ms: f64,
    #[serde(default)]
    pub timer_containment_audit: TimerContainmentAudit,
    pub fidelity_top10: Option<DepthFidelityMetrics>,
    pub fidelity_fusion_depth_24: Option<DepthFidelityMetrics>,
    pub by_regime: BTreeMap<String, f64>,
}

pub fn summarize_distribution(cold_first_ms: f64, warm: &[f64]) -> LatencyDistributionMs {
    if warm.is_empty() {
        return LatencyDistributionMs {
            cold_first_ms,
            warm_mean_ms: cold_first_ms,
            warm_p50_ms: cold_first_ms,
            warm_p95_ms: cold_first_ms,
            warm_p99_ms: cold_first_ms,
            warm_max_ms: cold_first_ms,
        };
    }
    let mut s = warm.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let pct = |p: f64| -> f64 {
        let idx = ((s.len() as f64) * p).ceil() as usize;
        s[idx.saturating_sub(1).min(s.len() - 1)]
    };
    LatencyDistributionMs {
        cold_first_ms,
        warm_mean_ms: s.iter().sum::<f64>() / s.len() as f64,
        warm_p50_ms: pct(0.50),
        warm_p95_ms: pct(0.95),
        warm_p99_ms: pct(0.99),
        warm_max_ms: *s.last().unwrap(),
    }
}

/// Maps H0-SCALE `span_id` references cleanly to the live generation's spans via content SHA-256 or
/// `(normalized_stem, start_byte, end_byte)` or exact span text when the corpus evolved slightly.
pub fn resolve_gold_ids_for_generation(
    q: &DiagnosticQuery,
    h0_scale_span_map: &std::collections::HashMap<String, (String, String, usize, usize, String)>,
    live_spans: &[SnapshotSpan],
) -> Vec<String> {
    let mut out = Vec::new();
    for old_sid in &q.relevant_span_ids {
        if let Some((_uri, content_sha, sb, eb, txt)) = h0_scale_span_map.get(old_sid) {
            if let Some(m) = live_spans.iter().find(|s| s.span_id == *old_sid) {
                out.push(m.span_id.clone());
            } else if let Some(m) = live_spans.iter().find(|s| &s.content_sha256 == content_sha) {
                out.push(m.span_id.clone());
            } else if let Some(m) = live_spans
                .iter()
                .find(|s| s.start_byte == *sb && s.end_byte == *eb && &s.text == txt)
            {
                out.push(m.span_id.clone());
            } else {
                let _ = normalize_revision_stem;
            }
        }
    }
    out
}

fn dcg_k(ids: &[String], gold: &HashSet<&str>, k: usize) -> f64 {
    ids.iter()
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

fn ideal_dcg(cnt: usize, k: usize) -> f64 {
    (0..cnt.min(k))
        .map(|i| 1.0 / ((i + 2) as f64).log2())
        .sum()
}

pub fn measure_fidelity(
    approx_packets: &BTreeMap<String, RetrievalPacket>,
    exact_packets: &BTreeMap<String, RetrievalPacket>,
    exact_ref_name: &str,
    depth: usize,
) -> DepthFidelityMetrics {
    let mut ov_sum = 0.0;
    let mut ndcg_sum = 0.0;
    let mut top1_sum = 0.0;
    let mut exact_order_sum = 0.0;
    let mut cnt = 0usize;

    for (qid, ap) in approx_packets {
        let Some(ex) = exact_packets.get(qid) else {
            continue;
        };
        cnt += 1;
        let a_ids: Vec<String> = ap
            .pool_candidates
            .iter()
            .take(depth)
            .map(|h| h.span_id.clone())
            .collect();
        let e_ids: Vec<String> = ex
            .pool_candidates
            .iter()
            .take(depth)
            .map(|h| h.span_id.clone())
            .collect();
        let e_set: HashSet<&str> = e_ids.iter().map(String::as_str).collect();
        if !e_set.is_empty() {
            let hits = a_ids.iter().filter(|id| e_set.contains(id.as_str())).count();
            ov_sum += hits as f64 / e_set.len() as f64;
            let idcg = ideal_dcg(e_set.len(), depth);
            if idcg > 0.0 {
                ndcg_sum += dcg_k(&a_ids, &e_set, depth) / idcg;
            }
        }
        if a_ids.first() == e_ids.first() && a_ids.first().is_some() {
            top1_sum += 1.0;
        }
        if a_ids == e_ids {
            exact_order_sum += 1.0;
        }
    }
    let d = cnt.max(1) as f64;
    DepthFidelityMetrics {
        exact_reference_backend: exact_ref_name.to_string(),
        eval_depth: depth,
        exact_overlap_rate: ov_sum / d,
        ndcg_at_depth_vs_exact: ndcg_sum / d,
        top1_exact_agreement: top1_sum / d,
        order_parity_rate: exact_order_sum / d,
    }
}

pub fn check_packet_containment(pkt: &RetrievalPacket) -> (bool, f64, f64, f64) {
    let t = &pkt.timing;
    let wall = t.t_e2e_wall_ms;
    let max_stage = [
        t.t_embed_ms,
        t.t_lexical_ms,
        t.t_ann_ms,
        t.t_graph_ms,
        t.t_fuse_ms,
        t.t_policy_revalidate_ms,
        t.t_pack_ms,
    ]
    .into_iter()
    .fold(0.0_f64, f64::max);
    let max_stage_diff = max_stage - wall;
    let stage_ok = max_stage_diff <= 0.15;

    let (seq_diff, conc_diff, mode_ok) = if t.execution_mode == "concurrent" {
        let dense_arm = t.t_embed_ms + t.t_ann_ms;
        let crit = t.t_lexical_ms.max(dense_arm).max(t.t_graph_ms)
            + t.t_fuse_ms
            + t.t_policy_revalidate_ms
            + t.t_pack_ms;
        let cd = crit - wall;
        (0.0, cd, stage_ok && cd <= 1.0)
    } else {
        let sum = t.t_embed_ms
            + t.t_lexical_ms
            + t.t_ann_ms
            + t.t_graph_ms
            + t.t_fuse_ms
            + t.t_policy_revalidate_ms
            + t.t_pack_ms;
        let sd = sum - wall;
        (sd, 0.0, stage_ok && sd <= 1.0)
    };
    (mode_ok, max_stage_diff, seq_diff, conc_diff)
}

pub fn evaluate_packets_with_warm(
    method_id: &str,
    exec_mode: &str,
    queries: &[DiagnosticQuery],
    resolved_gold_by_qid: &BTreeMap<String, Vec<String>>,
    packets: &BTreeMap<String, RetrievalPacket>,
    warm_packets_matched: Option<&[RetrievalPacket]>,
    wall_lat: LatencyDistributionMs,
    exact_ref: Option<(&str, &BTreeMap<String, RetrievalPacket>)>,
) -> DiagnosticEvalReport {
    let mut r10_sum = 0.0;
    let mut mrr10_sum = 0.0;
    let mut ndcg10_sum = 0.0;
    let mut pkn_sum = 0.0;
    let mut pkr_sum = 0.0;
    let mut wc_sum = 0.0;
    let mut pk_spans_sum = 0.0;
    let mut pk_toks_sum = 0.0;
    let mut ans_cnt = 0usize;
    let mut skipped_cnt = 0usize;
    let mut by_reg_acc: BTreeMap<String, Vec<f64>> = BTreeMap::new();

    for q in queries {
        if q.is_abstention_probe || q.relevant_span_ids.is_empty() {
            continue;
        }
        let golds = resolved_gold_by_qid
            .get(&q.id)
            .map(Vec::as_slice)
            .unwrap_or(&[]);
        if golds.is_empty() {
            skipped_cnt += 1;
            continue;
        }
        let Some(pkt) = packets.get(&q.id) else {
            continue;
        };
        ans_cnt += 1;
        let gold_set: HashSet<&str> = golds.iter().map(String::as_str).collect();
        let pool_ids: Vec<String> = pkt.pool_candidates.iter().map(|h| h.span_id.clone()).collect();
        let pk_ids: Vec<String> = pkt.packed_evidence.iter().map(|h| h.span_id.clone()).collect();

        let found10: HashSet<&str> = pool_ids
            .iter()
            .take(10)
            .map(String::as_str)
            .filter(|id| gold_set.contains(*id))
            .collect();
        let r10 = found10.len() as f64 / gold_set.len() as f64;
        let mrr10 = pool_ids
            .iter()
            .take(10)
            .position(|id| gold_set.contains(id.as_str()))
            .map_or(0.0, |i| 1.0 / (i + 1) as f64);
        let idcg = ideal_dcg(gold_set.len(), 10);
        let ndcg10 = if idcg > 0.0 {
            dcg_k(&pool_ids, &gold_set, 10) / idcg
        } else {
            0.0
        };

        let pk_found: HashSet<&str> = pk_ids
            .iter()
            .map(String::as_str)
            .filter(|id| gold_set.contains(*id))
            .collect();
        let pkr = pk_found.len() as f64 / gold_set.len() as f64;
        let pk_idcg = ideal_dcg(gold_set.len(), pk_ids.len().max(1));
        let pkn = if pk_idcg > 0.0 {
            dcg_k(&pk_ids, &gold_set, pk_ids.len()) / pk_idcg
        } else {
            0.0
        };
        let wc = if pk_found.len() == gold_set.len() { 1.0 } else { 0.0 };

        r10_sum += r10;
        mrr10_sum += mrr10;
        ndcg10_sum += ndcg10;
        pkr_sum += pkr;
        pkn_sum += pkn;
        wc_sum += wc;
        pk_spans_sum += pkt.packed_evidence.len() as f64;
        pk_toks_sum += pkt.budget_tokens_used as f64;
        by_reg_acc.entry(q.regime.clone()).or_default().push(ndcg10);
    }

    let n = ans_cnt.max(1) as f64;
    let first_slice: Vec<RetrievalPacket> = packets.values().cloned().collect();
    let warm_slice: &[RetrievalPacket] = warm_packets_matched.unwrap_or(&first_slice);
    let population_matched_with_wall = warm_packets_matched.is_some();

    let mut containment = TimerContainmentAudit {
        invocations_checked: 0,
        containment_violations: 0,
        max_stage_minus_wall_ms: f64::NEG_INFINITY,
        max_seq_sum_minus_wall_ms: 0.0,
        max_conc_crit_minus_wall_ms: 0.0,
        population_matched_with_wall,
    };
    for p in warm_slice {
        let (ok, sdiff, qdiff, cdiff) = check_packet_containment(p);
        containment.invocations_checked += 1;
        if !ok {
            containment.containment_violations += 1;
        }
        if sdiff > containment.max_stage_minus_wall_ms {
            containment.max_stage_minus_wall_ms = sdiff;
        }
        if qdiff > containment.max_seq_sum_minus_wall_ms {
            containment.max_seq_sum_minus_wall_ms = qdiff;
        }
        if cdiff > containment.max_conc_crit_minus_wall_ms {
            containment.max_conc_crit_minus_wall_ms = cdiff;
        }
    }
    if !containment.max_stage_minus_wall_ms.is_finite() {
        containment.max_stage_minus_wall_ms = 0.0;
    }

    let p50_of = |f: fn(&RetrievalPacket) -> f64| -> f64 {
        let mut vals: Vec<f64> = warm_slice.iter().map(f).collect();
        if vals.is_empty() {
            return 0.0;
        }
        vals.sort_by(|a, b| a.total_cmp(b));
        let idx = ((vals.len() as f64) * 0.50).ceil() as usize;
        vals[idx.saturating_sub(1).min(vals.len() - 1)]
    };

    DiagnosticEvalReport {
        method_id: method_id.to_string(),
        execution_mode: exec_mode.to_string(),
        scope_tag: "DEV_REGRESSION_DIAGNOSTIC_ONLY".into(),
        answerable_evaluated: ans_cnt,
        skipped_excluded_gold_queries: skipped_cnt,
        recall_at_10: r10_sum / n,
        mrr_at_10: mrr10_sum / n,
        ndcg_at_10: ndcg10_sum / n,
        packed_budget_1500_ndcg: pkn_sum / n,
        packed_budget_1500_recall: pkr_sum / n,
        witness_complete_1500_rate: wc_sum / n,
        mean_packed_spans: pk_spans_sum / n,
        mean_packed_tokens: pk_toks_sum / n,
        direct_e2e_wall_ms: wall_lat,
        t_embed_warm_p50_ms: p50_of(|p| p.timing.t_embed_ms),
        t_lexical_warm_p50_ms: p50_of(|p| p.timing.t_lexical_ms),
        t_ann_warm_p50_ms: p50_of(|p| p.timing.t_ann_ms),
        t_graph_warm_p50_ms: p50_of(|p| p.timing.t_graph_ms),
        t_fuse_warm_p50_ms: p50_of(|p| p.timing.t_fuse_ms),
        t_pack_warm_p50_ms: p50_of(|p| p.timing.t_pack_ms),
        timer_containment_audit: containment,
        fidelity_top10: exact_ref.map(|(nm, rf)| measure_fidelity(packets, rf, nm, 10)),
        fidelity_fusion_depth_24: exact_ref.map(|(nm, rf)| measure_fidelity(packets, rf, nm, 24)),
        by_regime: by_reg_acc
            .into_iter()
            .map(|(k, vs)| (k, vs.iter().sum::<f64>() / vs.len().max(1) as f64))
            .collect(),
    }
}

pub fn evaluate_packets(
    method_id: &str,
    exec_mode: &str,
    queries: &[DiagnosticQuery],
    resolved_gold_by_qid: &BTreeMap<String, Vec<String>>,
    packets: &BTreeMap<String, RetrievalPacket>,
    wall_lat: LatencyDistributionMs,
    exact_ref: Option<(&str, &BTreeMap<String, RetrievalPacket>)>,
) -> DiagnosticEvalReport {
    evaluate_packets_with_warm(
        method_id,
        exec_mode,
        queries,
        resolved_gold_by_qid,
        packets,
        None,
        wall_lat,
        exact_ref,
    )
}
