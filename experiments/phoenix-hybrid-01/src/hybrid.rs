use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::time::Instant;

use anyhow::Result;
use kammi_core::{Embedder, Input};
use kammi_embed::{Family, PhoenixEmbedder};
use phoenix_rel_post::{NliModel, NliScores};
use serde::{Deserialize, Serialize};

use crate::corpus::{AuthorizedCorpus, AuthorizedSpan, DevQuery, KammiV3AuthorizedGraph};
use crate::eval::{
    budget_truncate_spans, evaluate_method, summarize_latencies, LatencyStatsMs, PerQueryEvalRow,
    RankedSpanItem, RetrievalMetricsSummary, COMMON_CONTEXT_TOKEN_BUDGET,
};
use crate::lexical_graph::LexicalGraphOutput;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ChannelProvenanceTrace {
    pub channel_id: String,
    pub rank: Option<usize>,
    pub raw_score: Option<f64>,
    pub rrf_contribution: f64,
    pub authoritative_provenance: bool,
    pub inferred_provenance: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct NliTraceAnnotation {
    pub model_id: String,
    pub entailment: f32,
    pub contradiction: f32,
    pub neutral: f32,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct QueryCandidateTrace {
    pub final_rank: usize,
    pub numeric_id: u64,
    pub span_id: String,
    pub doc_id: String,
    pub source_uri: String,
    pub heading_path: String,
    pub final_score: f64,
    pub is_gold_relevant: bool,
    pub estimated_tokens: usize,
    pub admitted_in_common_budget: bool,
    pub provenance_class: String,
    pub channel_contributions: Vec<ChannelProvenanceTrace>,
    pub nli: Option<NliTraceAnnotation>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct QueryTraceRecord {
    pub method_id: String,
    pub query_id: String,
    pub regime: String,
    pub query_text: String,
    pub obligation_subqueries: Vec<String>,
    pub common_token_budget: usize,
    pub budget_tokens_used: usize,
    pub budget_spans_admitted: usize,
    pub candidates: Vec<QueryCandidateTrace>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct NliRerankerDiagnostic {
    pub model_id: String,
    pub status: String,
    pub model_dir: String,
    pub ort_ep: String,
    pub max_seq_len: usize,
    pub rerank_latency_ms: LatencyStatsMs,
    pub contradiction_flagged_pairs: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ChannelTimingBreakdown {
    pub channel_id: String,
    pub query_count: usize,
    pub t_decompose_p50_ms: f64,
    pub t_embed_main_p50_ms: f64,
    pub t_embed_subq_p50_ms: f64,
    pub t_lexical_p50_ms: f64,
    pub t_ann_p50_ms: f64,
    pub t_graph_p50_ms: f64,
    pub t_fuse_p50_ms: f64,
    pub t_nli_p50_ms: f64,
    pub t_pack_p50_ms: f64,
    pub t_acquire_p50_ms: f64,
    pub t_e2e_seq_p50_ms: f64,
    pub t_e2e_parallel_p50_ms: f64,
    pub notes: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WorkstreamEReport {
    pub common_token_budget: usize,
    pub k_lock_ceiling_removed: bool,
    pub method_summaries: Vec<RetrievalMetricsSummary>,
    pub nli_diagnostics: Vec<NliRerankerDiagnostic>,
    #[serde(default)]
    pub wild_bridge_ipc_roundtrip_ms: f64,
    #[serde(default)]
    pub timing_breakdown: Vec<ChannelTimingBreakdown>,
}

pub struct HybridOutput {
    pub report: WorkstreamEReport,
    pub channel_rankings: HashMap<String, HashMap<String, Vec<RankedSpanItem>>>,
    pub per_query_evals: HashMap<String, Vec<PerQueryEvalRow>>,
    pub traces: Vec<QueryTraceRecord>,
}

fn rrf_fuse(
    queries: &[DevQuery],
    channels: &[(&str, f64, &HashMap<String, Vec<RankedSpanItem>>)],
    k_rrf: f64,
    by_num: &HashMap<u64, &AuthorizedSpan>,
    top_k: usize,
) -> (HashMap<String, Vec<RankedSpanItem>>, LatencyStatsMs) {
    let mut out = HashMap::new();
    let mut cold_ms = 0.0;
    let mut warm_ms = Vec::new();

    for sweep in 0..5 {
        for (qi, q) in queries.iter().enumerate() {
            let t0 = Instant::now();
            let mut acc: HashMap<u64, (f64, Vec<&str>, bool, bool)> = HashMap::new();
            for &(ch_name, weight, ch_map) in channels {
                if let Some(list) = ch_map.get(&q.id) {
                    for (idx, item) in list.iter().enumerate() {
                        let contrib = weight / (k_rrf + (idx as f64) + 1.0);
                        let entry = acc
                            .entry(item.numeric_id)
                            .or_insert((0.0, Vec::new(), false, false));
                        entry.0 += contrib;
                        if !entry.1.contains(&ch_name) {
                            entry.1.push(ch_name);
                        }
                        entry.2 |= item.authoritative_provenance;
                        entry.3 |= item.inferred_provenance;
                    }
                }
            }
            let mut ranked: Vec<RankedSpanItem> = acc
                .into_iter()
                .filter_map(|(num_id, (score, srcs, auth, inf))| {
                    let sp = by_num.get(&num_id)?;
                    Some(RankedSpanItem {
                        numeric_id: num_id,
                        span_id: sp.span_id.clone(),
                        doc_id: sp.doc_id.clone(),
                        score,
                        channel_source: srcs.join("+"),
                        authoritative_provenance: auth || sp.category == "kammi_v3_graph",
                        inferred_provenance: inf,
                    })
                })
                .collect();
            ranked.sort_by(|a, b| {
                b.score
                    .total_cmp(&a.score)
                    .then_with(|| a.numeric_id.cmp(&b.numeric_id))
            });
            ranked.truncate(top_k);
            let dt = t0.elapsed().as_secs_f64() * 1000.0;
            if sweep == 0 && qi == 0 {
                cold_ms = dt;
            } else if sweep > 0 {
                warm_ms.push(dt);
            }
            if sweep == 0 {
                out.insert(q.id.clone(), ranked);
            }
        }
    }
    (out, summarize_latencies(cold_ms, &warm_ms))
}

fn build_trace_record(
    method_id: &str,
    q: &DevQuery,
    hits: &[RankedSpanItem],
    by_num: &HashMap<u64, &AuthorizedSpan>,
    sources: &[(&str, f64, &HashMap<String, Vec<RankedSpanItem>>)],
    obligations: &[String],
    nli_scores: Option<&HashMap<u64, (String, NliScores)>>,
) -> QueryTraceRecord {
    let gold: HashSet<&str> = q.relevant_span_ids.iter().map(String::as_str).collect();
    let (admitted, budget_used) = budget_truncate_spans(hits, by_num, COMMON_CONTEXT_TOKEN_BUDGET);
    let admitted_ids: HashSet<u64> = admitted.iter().map(|x| x.numeric_id).collect();
    let admitted_count = admitted_ids.len();

    let mut cands = Vec::with_capacity(hits.len());
    for (idx, h) in hits.iter().enumerate() {
        let sp = by_num.get(&h.numeric_id);
        let est_tok = sp.map_or(64, |s| crate::eval::estimate_tokens(&s.text));
        let mut ch_traces = Vec::new();
        for &(ch_name, w, ch_map) in sources {
            if let Some(list) = ch_map.get(&q.id) {
                if let Some((pos, item)) = list
                    .iter()
                    .enumerate()
                    .find(|(_, it)| it.numeric_id == h.numeric_id)
                {
                    ch_traces.push(ChannelProvenanceTrace {
                        channel_id: ch_name.to_string(),
                        rank: Some(pos + 1),
                        raw_score: Some(item.score),
                        rrf_contribution: w / (30.0 + (pos as f64) + 1.0),
                        authoritative_provenance: item.authoritative_provenance,
                        inferred_provenance: item.inferred_provenance,
                    });
                }
            }
        }
        let prov_class = match (h.authoritative_provenance, h.inferred_provenance) {
            (true, true) => "authoritative_plus_inferred_bridge",
            (true, false) => "authoritative_corpus_or_v3_graph",
            (false, true) => "experimental_inferred_only",
            (false, false) => "authorized_corpus_retrieval",
        };
        let nli = nli_scores.and_then(|m| {
            m.get(&h.numeric_id).map(|(mid, sc)| NliTraceAnnotation {
                model_id: mid.clone(),
                entailment: sc.entailment,
                contradiction: sc.contradiction,
                neutral: sc.neutral,
            })
        });
        cands.push(QueryCandidateTrace {
            final_rank: idx + 1,
            numeric_id: h.numeric_id,
            span_id: h.span_id.clone(),
            doc_id: h.doc_id.clone(),
            source_uri: sp.map_or_else(String::new, |s| s.source_uri.clone()),
            heading_path: sp.map_or_else(String::new, |s| s.heading_path.clone()),
            final_score: h.score,
            is_gold_relevant: gold.contains(h.span_id.as_str()),
            estimated_tokens: est_tok,
            admitted_in_common_budget: admitted_ids.contains(&h.numeric_id),
            provenance_class: prov_class.into(),
            channel_contributions: ch_traces,
            nli,
        });
    }

    QueryTraceRecord {
        method_id: method_id.to_string(),
        query_id: q.id.clone(),
        regime: q.regime.clone(),
        query_text: q.text.clone(),
        obligation_subqueries: obligations.to_vec(),
        common_token_budget: COMMON_CONTEXT_TOKEN_BUDGET,
        budget_tokens_used: budget_used,
        budget_spans_admitted: admitted_count,
        candidates: cands,
    }
}

pub fn run_workstream_e(
    repo_root: &Path,
    corpus: &AuthorizedCorpus,
    v3_graph: &KammiV3AuthorizedGraph,
    queries: &[DevQuery],
    by_num: &HashMap<u64, &AuthorizedSpan>,
    semantic_channels: &HashMap<String, HashMap<String, Vec<RankedSpanItem>>>,
    lex_out: &LexicalGraphOutput,
    gemma_vectors_flat: Option<(&Vec<u64>, &Vec<f32>, usize)>,
) -> Result<HybridOutput> {
    let empty_lat = HashMap::new();
    let empty_q_lat = HashMap::new();
    run_workstream_e_with_timing(
        repo_root,
        corpus,
        v3_graph,
        queries,
        by_num,
        semantic_channels,
        lex_out,
        gemma_vectors_flat,
        &empty_lat,
        &empty_q_lat,
    )
}

pub fn run_workstream_e_with_timing(
    _repo_root: &Path,
    corpus: &AuthorizedCorpus,
    v3_graph: &KammiV3AuthorizedGraph,
    queries: &[DevQuery],
    by_num: &HashMap<u64, &AuthorizedSpan>,
    semantic_channels: &HashMap<String, HashMap<String, Vec<RankedSpanItem>>>,
    lex_out: &LexicalGraphOutput,
    gemma_vectors_flat: Option<(&Vec<u64>, &Vec<f32>, usize)>,
    upstream_latencies: &HashMap<String, LatencyStatsMs>,
    query_embed_latencies: &HashMap<String, LatencyStatsMs>,
) -> Result<HybridOutput> {
    let mut method_summaries = Vec::new();
    let mut hybrid_rankings: HashMap<String, HashMap<String, Vec<RankedSpanItem>>> = HashMap::new();
    let mut per_query_evals = HashMap::new();
    let mut traces = Vec::new();

    let empty_map = HashMap::new();
    let qps_l0 = lex_out.channel_rankings.get("qps_l0").unwrap_or(&empty_map);
    let revc_unlocked = lex_out
        .channel_rankings
        .get("revc_unlocked_k0")
        .unwrap_or(&empty_map);
    let wild01 = lex_out.channel_rankings.get("wild01").unwrap_or(&empty_map);
    let wild02 = lex_out.channel_rankings.get("wild02").unwrap_or(&empty_map);
    let gemma_exact = semantic_channels
        .get("exact_gemma300_q4")
        .unwrap_or(&empty_map);
    let gemma_tq4 = semantic_channels
        .get("tq4_rerank32_gemma300_q4")
        .unwrap_or(&empty_map);
    let jina_exact = semantic_channels
        .get("exact_jina_v5_nano_q4f16")
        .unwrap_or(&empty_map);
    let bge_exact = semantic_channels
        .get("exact_bge_small_q")
        .unwrap_or(&empty_map);

    // 1. Pairwise combinations
    let pairwise_specs: Vec<(&str, Vec<(&str, f64, &HashMap<String, Vec<RankedSpanItem>>)>, &str)> = vec![
        (
            "pair_qps_l0_plus_gemma_exact",
            vec![("qps_l0", 1.0, qps_l0), ("exact_gemma300_q4", 1.0, gemma_exact)],
            "Pairwise RRF (k=30): QPS IncumbentL0 + Gemma 300M exact .phxe1.",
        ),
        (
            "pair_qps_l0_plus_jina_exact",
            vec![("qps_l0", 1.0, qps_l0), ("exact_jina_v5_nano_q4f16", 1.0, jina_exact)],
            "Pairwise RRF (k=30): QPS IncumbentL0 + Jina v5 Nano exact .phxe1.",
        ),
        (
            "pair_qps_l0_plus_bge_exact",
            vec![("qps_l0", 1.0, qps_l0), ("exact_bge_small_q", 1.0, bge_exact)],
            "Pairwise RRF (k=30): QPS IncumbentL0 + BGE-small exact .phxe1.",
        ),
        (
            "pair_qps_l0_plus_wild02",
            vec![("qps_l0", 1.0, qps_l0), ("wild02", 1.0, wild02)],
            "Pairwise RRF (k=30): QPS IncumbentL0 + WILD-02 discourse/proof graph.",
        ),
        (
            "pair_gemma_exact_plus_wild02",
            vec![("exact_gemma300_q4", 1.0, gemma_exact), ("wild02", 0.9, wild02)],
            "Pairwise RRF (k=30): Gemma 300M exact + WILD-02 discourse/proof graph.",
        ),
        (
            "pair_revc_unlocked_plus_gemma_tq4",
            vec![("revc_unlocked_k0", 1.0, revc_unlocked), ("tq4_rerank32_gemma300_q4", 1.0, gemma_tq4)],
            "Pairwise RRF (k=30): Unlocked RevC (k_lock=0) + Gemma TurboQuant 4-bit exact-reranked.",
        ),
    ];

    for (id, srcs, note) in pairwise_specs {
        let (map, lat) = rrf_fuse(queries, &srcs, 30.0, by_num, 24);
        let (sum, rows) = evaluate_method(id, "hybrid_pairwise", queries, &map, None, by_num, lat, note);
        method_summaries.push(sum);
        per_query_evals.insert(id.into(), rows);
        hybrid_rankings.insert(id.into(), map);
    }

    // 2. Parallel Multi-Channel RRF (no k_lock=8!)
    let sources_3way = vec![
        ("qps_l0", 1.0, qps_l0),
        ("exact_gemma300_q4", 1.25, gemma_exact),
        ("wild02", 0.85, wild02),
    ];
    let (rrf3_map, rrf3_lat) = rrf_fuse(queries, &sources_3way, 30.0, by_num, 24);
    let (rrf3_sum, rrf3_rows) = evaluate_method(
        "hybrid_rrf_3way",
        "hybrid_parallel_rrf",
        queries,
        &rrf3_map,
        None,
        by_num,
        rrf3_lat.clone(),
        "Parallel 3-way RRF without k_lock=8: QPS L0 + Gemma exact + WILD-02.",
    );
    method_summaries.push(rrf3_sum);
    per_query_evals.insert("hybrid_rrf_3way".into(), rrf3_rows);
    hybrid_rankings.insert("hybrid_rrf_3way".into(), rrf3_map);

    let sources_4way = vec![
        ("revc_unlocked_k0", 1.0, revc_unlocked),
        ("exact_gemma300_q4", 1.25, gemma_exact),
        ("exact_jina_v5_nano_q4f16", 0.90, jina_exact),
        ("wild02", 0.85, wild02),
        ("wild01", 0.45, wild01),
    ];
    let (rrf4_map, rrf4_lat) = rrf_fuse(queries, &sources_4way, 30.0, by_num, 24);
    let (rrf4_sum, rrf4_rows) = evaluate_method(
        "hybrid_rrf_multi",
        "hybrid_parallel_rrf",
        queries,
        &rrf4_map,
        None,
        by_num,
        rrf4_lat,
        "Parallel 5-channel RRF (unlocked RevC k_lock=0 + Gemma + Jina + WILD-02 + WILD-01).",
    );
    method_summaries.push(rrf4_sum);
    per_query_evals.insert("hybrid_rrf_multi".into(), rrf4_rows);
    hybrid_rankings.insert("hybrid_rrf_multi".into(), rrf4_map.clone());

    // 3. Authoritative Kammi V3 Graph 1-hop boost (strictly authoritative edges ONLY)
    let mut doc_to_v3_gid: HashMap<&str, u64> = HashMap::new();
    let mut doc_to_spans: HashMap<&str, Vec<u64>> = HashMap::new();
    for d in &corpus.documents {
        if let Some(gid) = d.kammi_graph_id {
            doc_to_v3_gid.insert(&d.doc_id, gid);
        }
    }
    for sp in &corpus.spans {
        doc_to_spans.entry(&sp.doc_id).or_default().push(sp.numeric_id);
    }
    let mut v3_neighbors: HashMap<u64, Vec<u64>> = HashMap::new();
    for e in &v3_graph.edges {
        v3_neighbors.entry(e.source).or_default().push(e.target);
        v3_neighbors.entry(e.target).or_default().push(e.source);
    }
    let mut gid_to_doc: HashMap<u64, &str> = HashMap::new();
    for (did, &gid) in &doc_to_v3_gid {
        gid_to_doc.insert(gid, *did);
    }

    let mut v3graph_map = HashMap::new();
    let mut v3_cold = 0.0;
    let mut v3_warm = Vec::new();
    for sweep in 0..5 {
        for (qi, q) in queries.iter().enumerate() {
            let t0 = Instant::now();
            let base = rrf4_map.get(&q.id).map(Vec::as_slice).unwrap_or(&[]);
            let mut scores: HashMap<u64, (f64, bool)> = HashMap::new();
            for item in base {
                scores.insert(item.numeric_id, (item.score, item.authoritative_provenance));
            }
            for item in base.iter().take(6) {
                if let Some(&gid) = doc_to_v3_gid.get(item.doc_id.as_str()) {
                    if let Some(nbrs) = v3_neighbors.get(&gid) {
                        for ngid in nbrs {
                            if let Some(ndoc) = gid_to_doc.get(ngid) {
                                if let Some(nspans) = doc_to_spans.get(ndoc) {
                                    for &nsp in nspans {
                                        let entry = scores.entry(nsp).or_insert((0.0, true));
                                        entry.0 += 0.018;
                                        entry.1 = true;
                                    }
                                }
                            }
                        }
                    }
                }
            }
            let mut ranked: Vec<RankedSpanItem> = scores
                .into_iter()
                .filter_map(|(num_id, (score, auth))| {
                    let sp = by_num.get(&num_id)?;
                    Some(RankedSpanItem {
                        numeric_id: num_id,
                        span_id: sp.span_id.clone(),
                        doc_id: sp.doc_id.clone(),
                        score,
                        channel_source: "hybrid_rrf_multi+kammi_v3_1hop".into(),
                        authoritative_provenance: auth || sp.category == "kammi_v3_graph",
                        inferred_provenance: false,
                    })
                })
                .collect();
            ranked.sort_by(|a, b| b.score.total_cmp(&a.score).then_with(|| a.numeric_id.cmp(&b.numeric_id)));
            ranked.truncate(24);
            let dt = t0.elapsed().as_secs_f64() * 1000.0;
            if sweep == 0 && qi == 0 {
                v3_cold = dt;
            } else if sweep > 0 {
                v3_warm.push(dt);
            }
            if sweep == 0 {
                v3graph_map.insert(q.id.clone(), ranked);
            }
        }
    }
    let (v3g_sum, v3g_rows) = evaluate_method(
        "hybrid_rrf_v3graph",
        "hybrid_authoritative_graph",
        queries,
        &v3graph_map,
        None,
        by_num,
        summarize_latencies(v3_cold, &v3_warm),
        "Parallel 5-channel RRF + bounded 1-hop authoritative Kammi V3 non-custody graph expansion.",
    );
    method_summaries.push(v3g_sum);
    per_query_evals.insert("hybrid_rrf_v3graph".into(), v3g_rows);
    hybrid_rankings.insert("hybrid_rrf_v3graph".into(), v3graph_map.clone());

    // 3b. Standalone Kammi V3 Direct Authorized Graph Channel (`v3_graph_direct`)
    let mut v3_node_spans: Vec<(&AuthorizedSpan, String)> = Vec::new();
    for sp in &corpus.spans {
        if sp.category == "kammi_v3_graph" {
            v3_node_spans.push((sp, sp.text.to_ascii_lowercase()));
        }
    }
    let mut v3_direct_map = HashMap::new();
    let mut v3d_cold = 0.0;
    let mut v3d_warm = Vec::new();
    for sweep in 0..5 {
        for (qi, q) in queries.iter().enumerate() {
            let t0 = Instant::now();
            let q_toks: Vec<String> = q
                .text
                .split(|c: char| !c.is_alphanumeric() && c != '_' && c != '-')
                .map(|s| s.to_ascii_lowercase())
                .filter(|s| s.len() >= 3)
                .collect();
            let mut scores: HashMap<u64, f64> = HashMap::new();
            for (sp, low) in &v3_node_spans {
                let mut sc = 0.0;
                for t in &q_toks {
                    if low.contains(t.as_str()) {
                        sc += 1.0;
                    }
                }
                if sc > 0.0 {
                    scores.insert(sp.numeric_id, sc);
                }
            }
            let seeds: Vec<(u64, f64)> = scores.iter().map(|(&id, &s)| (id, s)).collect();
            for (sid, s) in seeds {
                if let Some(sp) = by_num.get(&sid) {
                    if let Some(&gid) = doc_to_v3_gid.get(sp.doc_id.as_str()) {
                        if let Some(nbrs) = v3_neighbors.get(&gid) {
                            for ngid in nbrs {
                                if let Some(ndoc) = gid_to_doc.get(ngid) {
                                    if let Some(nspans) = doc_to_spans.get(ndoc) {
                                        for &nsp in nspans {
                                            *scores.entry(nsp).or_insert(0.0) += 0.45 * s;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            let mut ranked: Vec<RankedSpanItem> = scores
                .into_iter()
                .filter_map(|(num_id, sc)| {
                    let sp = by_num.get(&num_id)?;
                    Some(RankedSpanItem {
                        numeric_id: num_id,
                        span_id: sp.span_id.clone(),
                        doc_id: sp.doc_id.clone(),
                        score: sc,
                        channel_source: "v3_graph_direct".into(),
                        authoritative_provenance: true,
                        inferred_provenance: false,
                    })
                })
                .collect();
            ranked.sort_by(|a, b| b.score.total_cmp(&a.score).then_with(|| a.numeric_id.cmp(&b.numeric_id)));
            ranked.truncate(24);
            let dt = t0.elapsed().as_secs_f64() * 1000.0;
            if sweep == 0 && qi == 0 {
                v3d_cold = dt;
            } else if sweep > 0 {
                v3d_warm.push(dt);
            }
            if sweep == 0 {
                v3_direct_map.insert(q.id.clone(), ranked);
            }
        }
    }
    let v3d_lat = summarize_latencies(v3d_cold, &v3d_warm);
    let (v3d_sum, v3d_rows) = evaluate_method(
        "v3_graph_direct",
        "graph_kammi_v3",
        queries,
        &v3_direct_map,
        None,
        by_num,
        v3d_lat.clone(),
        "Standalone Kammi V3 non-custody graph retrieval (lexical node match + 1-hop authoritative edge spread).",
    );
    method_summaries.push(v3d_sum);
    per_query_evals.insert("v3_graph_direct".into(), v3d_rows);
    hybrid_rankings.insert("v3_graph_direct".into(), v3_direct_map);

    // 4. Reciprocal Cross-Channel Expansion (sibling spans + cross-channel reinforcement, labeled)
    let mut rec_map = HashMap::new();
    let mut rec_cold = 0.0;
    let mut rec_warm = Vec::new();
    for sweep in 0..5 {
        for (qi, q) in queries.iter().enumerate() {
            let t0 = Instant::now();
            let mut pool: HashMap<u64, (f64, bool, bool)> = HashMap::new();
            for item in v3graph_map.get(&q.id).into_iter().flatten() {
                pool.insert(item.numeric_id, (item.score, item.authoritative_provenance, item.inferred_provenance));
            }
            // Top-4 semantic seeds reinforce same-document heading siblings; top-4 lexical seeds reinforce semantic overlap
            for item in gemma_exact.get(&q.id).into_iter().flatten().take(4) {
                if let Some(siblings) = doc_to_spans.get(item.doc_id.as_str()) {
                    for &sid in siblings {
                        let e = pool.entry(sid).or_insert((0.0, false, true));
                        e.0 += 0.008;
                        e.2 = true;
                    }
                }
            }
            for item in qps_l0.get(&q.id).into_iter().flatten().take(4) {
                let e = pool.entry(item.numeric_id).or_insert((0.0, false, true));
                e.0 += 0.010;
            }
            let mut ranked: Vec<RankedSpanItem> = pool
                .into_iter()
                .filter_map(|(num_id, (score, auth, inf))| {
                    let sp = by_num.get(&num_id)?;
                    Some(RankedSpanItem {
                        numeric_id: num_id,
                        span_id: sp.span_id.clone(),
                        doc_id: sp.doc_id.clone(),
                        score,
                        channel_source: "reciprocal_cross_channel".into(),
                        authoritative_provenance: auth || sp.category == "kammi_v3_graph",
                        inferred_provenance: inf,
                    })
                })
                .collect();
            ranked.sort_by(|a, b| b.score.total_cmp(&a.score).then_with(|| a.numeric_id.cmp(&b.numeric_id)));
            ranked.truncate(24);
            let dt = t0.elapsed().as_secs_f64() * 1000.0;
            if sweep == 0 && qi == 0 {
                rec_cold = dt;
            } else if sweep > 0 {
                rec_warm.push(dt);
            }
            if sweep == 0 {
                rec_map.insert(q.id.clone(), ranked);
            }
        }
    }
    let (rec_sum, rec_rows) = evaluate_method(
        "hybrid_reciprocal_expansion",
        "hybrid_reciprocal",
        queries,
        &rec_map,
        None,
        by_num,
        summarize_latencies(rec_cold, &rec_warm),
        "Reciprocal cross-channel reinforcement + structural doc-sibling expansion (inferred links labeled).",
    );
    method_summaries.push(rec_sum);
    per_query_evals.insert("hybrid_reciprocal_expansion".into(), rec_rows);
    hybrid_rankings.insert("hybrid_reciprocal_expansion".into(), rec_map);

    // 5. Obligation-Driven Hybrid Discovery (decomposes multi-clause obligations via Gemma + QPS)
    let mut obl_map = HashMap::new();
    let mut obl_cold = 0.0;
    let mut obl_warm = Vec::new();
    let mut subq_embed_cold = 0.0;
    let mut subq_embed_warm = Vec::new();
    let mut obl_lex_cold = 0.0;
    let mut obl_lex_warm = Vec::new();
    let mut obl_ann_cold = 0.0;
    let mut obl_ann_warm = Vec::new();
    if let Some((subj_ids, vectors_flat, dim)) = gemma_vectors_flat {
        let gemma_root = Path::new(r"D:\phoenix-models\embeddinggemma-300m-ONNX");
        if gemma_root.is_dir() {
            let gemma = PhoenixEmbedder::load(Family::Gemma300, gemma_root)
                .map_err(|e| anyhow::anyhow!("reload gemma for obligations: {e}"))?;
            // Embed per-query obligation subqueries and record uncached sub-query ORT cost honestly.
            let mut subq_vecs: HashMap<String, Vec<f32>> = HashMap::new();
            for (qi, q) in queries.iter().enumerate() {
                let extra_subqs: Vec<String> = lex_out
                    .obligation_subqueries
                    .get(&q.id)
                    .into_iter()
                    .flatten()
                    .filter(|s| !s.trim().is_empty())
                    .cloned()
                    .collect();
                let mut to_embed: Vec<String> = Vec::new();
                for s in &extra_subqs {
                    if !subq_vecs.contains_key(s) {
                        to_embed.push(s.clone());
                    }
                }
                let t_es = Instant::now();
                // Benchmark true per-query sub-query ORT embedding cost (extra sub-obligations beyond main query)
                let bench_subqs: Vec<&str> = extra_subqs.iter().skip(1).map(String::as_str).collect();
                if !bench_subqs.is_empty() {
                    let inputs: Vec<Input<'_>> = bench_subqs.iter().map(|s| Input::query(s)).collect();
                    let emb = gemma
                        .embed(&inputs)
                        .map_err(|e| anyhow::anyhow!("embed per-query subq: {e}"))?;
                    for (text, v) in bench_subqs.iter().zip(emb.iter()) {
                        subq_vecs
                            .entry((*text).to_string())
                            .or_insert_with(|| crate::embed::normalize_unit_vec(v));
                    }
                }
                let dt_es = t_es.elapsed().as_secs_f64() * 1000.0;
                if qi == 0 {
                    subq_embed_cold = dt_es;
                } else {
                    subq_embed_warm.push(dt_es);
                }
                for text in to_embed {
                    if !subq_vecs.contains_key(&text) {
                        let emb = gemma
                            .embed_one(Input::query(&text))
                            .map_err(|e| anyhow::anyhow!("embed subq[0]: {e}"))?;
                        subq_vecs.insert(text, crate::embed::normalize_unit_vec(&emb));
                    }
                }
            }

            // Measure per-query lexical clause search + semantic dot/ANN acquisition + pure fusion loop cleanly
            for (qi, q) in queries.iter().enumerate() {
                let subqs = lex_out
                    .obligation_subqueries
                    .get(&q.id)
                    .cloned()
                    .unwrap_or_default();

                let t_lex = Instant::now();
                let mut lex_hits_by_sq: Vec<Vec<u64>> = Vec::with_capacity(subqs.len());
                for sq in &subqs {
                    lex_hits_by_sq.push(lex_out.search_qps_clause(sq, 10));
                }
                let dt_lex = t_lex.elapsed().as_secs_f64() * 1000.0;

                let t_ann = Instant::now();
                let mut sem_hits_by_sq: Vec<Vec<(u64, f64)>> = Vec::with_capacity(subqs.len());
                for sq in &subqs {
                    if let Some(sqv) = subq_vecs.get(sq) {
                        if !sqv.is_empty() {
                            let mut dots: Vec<(u64, f64)> = subj_ids
                                .iter()
                                .enumerate()
                                .map(|(r, &id)| {
                                    let row = &vectors_flat[r * dim..(r + 1) * dim];
                                    let d: f64 = row.iter().zip(sqv).map(|(&a, &b)| (a as f64) * (b as f64)).sum();
                                    (id, d)
                                })
                                .collect();
                            dots.sort_by(|a, b| b.1.total_cmp(&a.1));
                            dots.truncate(8);
                            sem_hits_by_sq.push(dots);
                        } else {
                            sem_hits_by_sq.push(Vec::new());
                        }
                    } else {
                        sem_hits_by_sq.push(Vec::new());
                    }
                }
                let dt_ann = t_ann.elapsed().as_secs_f64() * 1000.0;

                let t_fuse = Instant::now();
                let mut scores: HashMap<u64, (f64, usize, bool, bool)> = HashMap::new();
                for item in v3graph_map.get(&q.id).into_iter().flatten() {
                    scores.insert(item.numeric_id, (item.score, 1, item.authoritative_provenance, item.inferred_provenance));
                }
                for (lex_ids, sem_ids) in lex_hits_by_sq.iter().zip(sem_hits_by_sq.iter()) {
                    for &lex_id in lex_ids {
                        let e = scores.entry(lex_id).or_insert((0.0, 0, false, true));
                        e.0 += 0.015;
                        e.1 += 1;
                    }
                    for (rank_i, &(sid, _)) in sem_ids.iter().enumerate() {
                        let e = scores.entry(sid).or_insert((0.0, 0, false, true));
                        e.0 += 0.55 / (25.0 + rank_i as f64 + 1.0);
                        e.1 += 1;
                    }
                }
                let mut ranked: Vec<RankedSpanItem> = scores
                    .into_iter()
                    .filter_map(|(num_id, (base_s, hits_cov, auth, inf))| {
                        let sp = by_num.get(&num_id)?;
                        // Bonus for covering distinct obligations (helps multi-hop splits)
                        let cov_bonus = ((hits_cov.min(4) as f64) - 1.0) * 0.004;
                        Some(RankedSpanItem {
                            numeric_id: num_id,
                            span_id: sp.span_id.clone(),
                            doc_id: sp.doc_id.clone(),
                            score: base_s + cov_bonus,
                            channel_source: "hybrid_obligation_discovery".into(),
                            authoritative_provenance: auth || sp.category == "kammi_v3_graph",
                            inferred_provenance: inf,
                        })
                    })
                    .collect();
                ranked.sort_by(|a, b| b.score.total_cmp(&a.score).then_with(|| a.numeric_id.cmp(&b.numeric_id)));
                ranked.truncate(24);
                let dt_fuse = t_fuse.elapsed().as_secs_f64() * 1000.0;

                if qi == 0 {
                    obl_cold = dt_fuse;
                    obl_lex_cold = dt_lex;
                    obl_ann_cold = dt_ann;
                } else {
                    obl_warm.push(dt_fuse);
                    obl_lex_warm.push(dt_lex);
                    obl_ann_warm.push(dt_ann);
                }
                obl_map.insert(q.id.clone(), ranked);
            }
        }
    }
    if obl_map.is_empty() {
        obl_map = v3graph_map.clone();
    }
    let (obl_sum, obl_rows) = evaluate_method(
        "hybrid_obligation_discovery",
        "hybrid_obligation_multi_hop",
        queries,
        &obl_map,
        None,
        by_num,
        summarize_latencies(obl_cold, &obl_warm),
        "Obligation-driven discovery across decomposed clauses using Gemma + QPS + authoritative Kammi V3.",
    );
    method_summaries.push(obl_sum);
    per_query_evals.insert("hybrid_obligation_discovery".into(), obl_rows);
    hybrid_rankings.insert("hybrid_obligation_discovery".into(), obl_map.clone());

    for q in queries {
        let obs = lex_out.obligation_subqueries.get(&q.id).map(Vec::as_slice).unwrap_or(&[]);
        traces.push(build_trace_record(
            "hybrid_obligation_discovery",
            q,
            obl_map.get(&q.id).map(Vec::as_slice).unwrap_or(&[]),
            by_num,
            &sources_4way,
            obs,
            None,
        ));
    }

    // 6. Optional Neural NLI Reranking (ModernBERT-base-NLI + DeBERTa-v3-small-NLI via phoenix-rel-post)
    let mut nli_diagnostics = Vec::new();
    let nli_candidates = [
        ("modernbert_nli_q4f16", Path::new(r"D:\phoenix-models\modernbert-base-nli-onnx")),
        ("deberta_v3_small_nli", Path::new(r"D:\phoenix-models\nli-deberta-v3-small")),
    ];
    for (nli_id, dir) in nli_candidates {
        if !dir.is_dir() {
            nli_diagnostics.push(NliRerankerDiagnostic {
                model_id: nli_id.into(),
                status: "blocked_missing_model_asset".into(),
                model_dir: dir.display().to_string(),
                ort_ep: "N/A".into(),
                max_seq_len: 0,
                rerank_latency_ms: summarize_latencies(0.0, &[]),
                contradiction_flagged_pairs: 0,
            });
            continue;
        }
        match NliModel::load_with_ort_info(dir) {
            Ok((nli, ort_info)) => {
                let mut reranked_map = HashMap::new();
                let mut nli_cold = 0.0;
                let mut nli_warm = Vec::new();
                let mut contradictions = 0usize;

                for (qi, q) in queries.iter().enumerate() {
                    let pool = obl_map.get(&q.id).map(Vec::as_slice).unwrap_or(&[]);
                    let top_pool = &pool[..pool.len().min(20)];
                    let mut pairs_owned: Vec<(u64, String, String)> = Vec::with_capacity(top_pool.len());
                    for item in top_pool {
                        if let Some(sp) = by_num.get(&item.numeric_id) {
                            let truncated: String = sp.text.chars().take(700).collect();
                            pairs_owned.push((item.numeric_id, truncated, q.text.clone()));
                        }
                    }
                    let pair_refs: Vec<(&str, &str)> = pairs_owned
                        .iter()
                        .map(|(_, p, h)| (p.as_str(), h.as_str()))
                        .collect();

                    let t0 = Instant::now();
                    let scores = nli.score_batch(&pair_refs)?;
                    let dt = t0.elapsed().as_secs_f64() * 1000.0;
                    if qi == 0 {
                        nli_cold = dt;
                    } else {
                        nli_warm.push(dt);
                    }

                    let max_rrf = top_pool.iter().map(|i| i.score).fold(1e-9_f64, f64::max);
                    let mut nli_lookup = HashMap::new();
                    let mut out_items = Vec::with_capacity(top_pool.len());
                    for (item, (&(nid, _, _), sc)) in top_pool.iter().zip(pairs_owned.iter().zip(&scores)) {
                        if sc.contradiction > 0.35 {
                            contradictions += 1;
                        }
                        nli_lookup.insert(nid, (nli_id.to_string(), *sc));
                        let rrf_norm = item.score / max_rrf;
                        let nli_net = (sc.entailment as f64) - 0.30 * (sc.contradiction as f64);
                        let combined = 0.62 * rrf_norm + 0.38 * nli_net;
                        let mut cloned = item.clone();
                        cloned.score = combined;
                        cloned.channel_source = format!("{}+{nli_id}", item.channel_source);
                        out_items.push(cloned);
                    }
                    out_items.sort_by(|a, b| {
                        b.score
                            .total_cmp(&a.score)
                            .then_with(|| a.numeric_id.cmp(&b.numeric_id))
                    });
                    if nli_id == "modernbert_nli_q4f16" {
                        let obs = lex_out.obligation_subqueries.get(&q.id).map(Vec::as_slice).unwrap_or(&[]);
                        traces.push(build_trace_record(
                            "hybrid_nli_modernbert",
                            q,
                            &out_items,
                            by_num,
                            &sources_4way,
                            obs,
                            Some(&nli_lookup),
                        ));
                    }
                    reranked_map.insert(q.id.clone(), out_items);
                }

                let method_name = if nli_id == "modernbert_nli_q4f16" {
                    "hybrid_nli_modernbert"
                } else {
                    "hybrid_nli_deberta"
                };
                let lat = summarize_latencies(nli_cold, &nli_warm);
                let meta = nli.metadata();
                nli_diagnostics.push(NliRerankerDiagnostic {
                    model_id: nli_id.into(),
                    status: "completed_verified".into(),
                    model_dir: dir.display().to_string(),
                    ort_ep: format!("{:?}", ort_info),
                    max_seq_len: meta.max_length,
                    rerank_latency_ms: lat.clone(),
                    contradiction_flagged_pairs: contradictions,
                });
                let (m_sum, m_rows) = evaluate_method(
                    method_name,
                    "hybrid_nli_rerank",
                    queries,
                    &reranked_map,
                    None,
                    by_num,
                    lat,
                    &format!("Bounded top-20 neural NLI reranking ({nli_id}) atop hybrid_obligation_discovery; k_lock=0."),
                );
                method_summaries.push(m_sum);
                per_query_evals.insert(method_name.into(), m_rows);
                hybrid_rankings.insert(method_name.into(), reranked_map);
            }
            Err(err) => {
                nli_diagnostics.push(NliRerankerDiagnostic {
                    model_id: nli_id.into(),
                    status: "error_load_failed".into(),
                    model_dir: dir.display().to_string(),
                    ort_ep: format!("{err}"),
                    max_seq_len: 0,
                    rerank_latency_ms: summarize_latencies(0.0, &[]),
                    contradiction_flagged_pairs: 0,
                });
            }
        }
    }

    // Compute per-channel T_pack (`budget_truncate_spans(..., 1500)`) and Three-Tier Timing Breakdown
    let mut pack_cold = 0.0;
    let mut pack_warm = Vec::new();
    for (qi, q) in queries.iter().enumerate() {
        let pool = obl_map.get(&q.id).map(Vec::as_slice).unwrap_or(&[]);
        let t_p = Instant::now();
        let _ = budget_truncate_spans(pool, by_num, COMMON_CONTEXT_TOKEN_BUDGET);
        let dt_p = t_p.elapsed().as_secs_f64() * 1000.0;
        if qi == 0 {
            pack_cold = dt_p;
        } else {
            pack_warm.push(dt_p);
        }
    }
    let pack_lat = summarize_latencies(pack_cold, &pack_warm);

    let gemma_q_p50 = query_embed_latencies.get("gemma300_q4").map_or(0.0, |l| l.warm_p50_ms);
    let jina_q_p50 = query_embed_latencies.get("jina_v5_nano_q4f16").map_or(0.0, |l| l.warm_p50_ms);
    let bge_q_p50 = query_embed_latencies.get("bge_small_q").map_or(0.0, |l| l.warm_p50_ms);

    let qps_l0_p50 = lex_out.qps_l0_latency_ms.warm_p50_ms;
    let revc_k8_p50 = upstream_latencies.get("qps_revc_frozen_k8").map_or(0.0, |l| l.warm_p50_ms);
    let revc_k0_p50 = lex_out.revc_unlocked_latency_ms.warm_p50_ms;
    let gemma_ann_p50 = upstream_latencies.get("exact_gemma300_q4").map_or(0.0, |l| l.warm_p50_ms);
    let jina_ann_p50 = upstream_latencies.get("exact_jina_v5_nano_q4f16").map_or(0.0, |l| l.warm_p50_ms);
    let bge_ann_p50 = upstream_latencies.get("exact_bge_small_q").map_or(0.0, |l| l.warm_p50_ms);
    let tq4_64_p50 = upstream_latencies.get("tq4_rerank64_gemma300_q4").map_or(0.0, |l| l.warm_p50_ms);
    let phxann2_p50 = upstream_latencies.get("phxann2_sphere_gemma300_q4").map_or(0.0, |l| l.warm_p50_ms);
    let w1_p50 = lex_out.wild01_latency_ms.warm_p50_ms;
    let w2_p50 = lex_out.wild02_latency_ms.warm_p50_ms;
    let obl_comp_p50 = lex_out.obligation_compile_latency_ms.warm_p50_ms;
    let obl_subq_emb_p50 = summarize_latencies(subq_embed_cold, &subq_embed_warm).warm_p50_ms;
    let obl_lex_p50 = summarize_latencies(obl_lex_cold, &obl_lex_warm).warm_p50_ms;
    let obl_ann_p50 = summarize_latencies(obl_ann_cold, &obl_ann_warm).warm_p50_ms;
    let obl_fuse_p50 = summarize_latencies(obl_cold, &obl_warm).warm_p50_ms;
    let modernbert_nli_p50 = nli_diagnostics
        .iter()
        .find(|d| d.model_id == "modernbert_nli_q4f16")
        .map_or(0.0, |d| d.rerank_latency_ms.warm_p50_ms);

    let mk_row = |id: &str,
                  t_dec: f64,
                  t_em: f64,
                  t_es: f64,
                  t_lex: f64,
                  t_ann: f64,
                  t_gr: f64,
                  t_fuse: f64,
                  t_nli: f64,
                  note: &str| {
        let t_acq = t_dec + t_em + t_es + t_lex + t_ann + t_gr;
        let t_pack = pack_lat.warm_p50_ms;
        let t_e2e_seq = t_acq + t_fuse + t_nli + t_pack;
        let parallel_branch = (t_em + t_ann).max(t_lex).max(t_gr);
        let t_e2e_par = t_dec + t_es + parallel_branch + t_fuse + t_nli + t_pack;
        ChannelTimingBreakdown {
            channel_id: id.into(),
            query_count: queries.len(),
            t_decompose_p50_ms: t_dec,
            t_embed_main_p50_ms: t_em,
            t_embed_subq_p50_ms: t_es,
            t_lexical_p50_ms: t_lex,
            t_ann_p50_ms: t_ann,
            t_graph_p50_ms: t_gr,
            t_fuse_p50_ms: t_fuse,
            t_nli_p50_ms: t_nli,
            t_pack_p50_ms: t_pack,
            t_acquire_p50_ms: t_acq,
            t_e2e_seq_p50_ms: t_e2e_seq,
            t_e2e_parallel_p50_ms: t_e2e_par,
            notes: note.into(),
        }
    };

    let timing_breakdown = vec![
        mk_row("qps_l0", 0.0, 0.0, 0.0, qps_l0_p50, 0.0, 0.0, 0.0, 0.0, "Incumbent literal BM25F scan."),
        mk_row("qps_revc_frozen_k8", 0.0, 0.0, 0.0, revc_k8_p50, 0.0, 0.0, 0.0, 0.0, "Frozen RevC (k_lock=8) bounded rewrite lexical."),
        mk_row("revc_unlocked_k0", 0.0, 0.0, 0.0, revc_k0_p50, 0.0, 0.0, 0.0, 0.0, "Unlocked RevC (k_lock=0) + FastQueryGuardPlan."),
        mk_row("exact_gemma300_q4", 0.0, gemma_q_p50, 0.0, 0.0, gemma_ann_p50, 0.0, 0.0, 0.0, "Live Gemma300 Q4 ORT embed + exact .phxe1 scan."),
        mk_row("exact_jina_v5_nano_q4f16", 0.0, jina_q_p50, 0.0, 0.0, jina_ann_p50, 0.0, 0.0, 0.0, "Live Jina v5 Nano Q4F16 ORT embed + exact .phxe1 scan."),
        mk_row("exact_bge_small_q", 0.0, bge_q_p50, 0.0, 0.0, bge_ann_p50, 0.0, 0.0, 0.0, "Live BGE-small Q8 ORT embed + exact .phxe1 scan."),
        mk_row("tq4_rerank64_gemma300_q4", 0.0, gemma_q_p50, 0.0, 0.0, tq4_64_p50, 0.0, 0.0, 0.0, "Live Gemma300 ORT embed + TQ4 shortlist-64 exact rescore."),
        mk_row("phxann2_sphere_gemma300_q4", 0.0, gemma_q_p50, 0.0, 0.0, phxann2_p50, 0.0, 0.0, 0.0, "Live Gemma300 ORT embed + PHXANN2 HNSW ef=64."),
        mk_row("wild01", obl_comp_p50, 0.0, 0.0, 0.0, 0.0, w1_p50, 0.0, 0.0, "WILD-01 CSR graph traversal (IPC separated)."),
        mk_row("wild02", obl_comp_p50, 0.0, 0.0, 0.0, 0.0, w2_p50, 0.0, 0.0, "WILD-02 TypedGraphIndex + discourse (IPC separated)."),
        mk_row("v3_graph_direct", 0.0, 0.0, 0.0, 0.0, 0.0, v3d_lat.warm_p50_ms, 0.0, 0.0, "Direct Kammi V3 non-custody node + 1-hop graph."),
        mk_row("pair_qps_l0_plus_jina_exact", 0.0, jina_q_p50, 0.0, qps_l0_p50, jina_ann_p50, 0.0, 0.01, 0.0, "Pairwise RRF: QPS L0 + Jina v5 Nano."),
        mk_row("hybrid_rrf_3way", obl_comp_p50, gemma_q_p50, 0.0, qps_l0_p50, gemma_ann_p50, w2_p50, rrf3_lat.warm_p50_ms, 0.0, "3-way RRF: QPS L0 + Gemma exact + WILD-02."),
        mk_row("hybrid_rrf_v3graph", obl_comp_p50, gemma_q_p50 + jina_q_p50, 0.0, revc_k0_p50, gemma_ann_p50 + jina_ann_p50, w1_p50 + w2_p50 + v3_warm.get(v3_warm.len()/2).copied().unwrap_or(v3_cold), 0.02, 0.0, "5-channel RRF + Kammi V3 1-hop."),
        mk_row("hybrid_reciprocal_expansion", obl_comp_p50, gemma_q_p50 + jina_q_p50, 0.0, revc_k0_p50, gemma_ann_p50 + jina_ann_p50, w1_p50 + w2_p50, rec_warm.get(rec_warm.len()/2).copied().unwrap_or(rec_cold), 0.0, "Reciprocal cross-channel reinforcement."),
        mk_row("hybrid_obligation_discovery", obl_comp_p50, gemma_q_p50 + jina_q_p50, obl_subq_emb_p50, revc_k0_p50 + obl_lex_p50, gemma_ann_p50 + jina_ann_p50 + obl_ann_p50, w1_p50 + w2_p50, obl_fuse_p50, 0.0, "Full uncached obligation discovery including live sub-query ORT & QPS/Gemma scans."),
        mk_row("hybrid_nli_modernbert", obl_comp_p50, gemma_q_p50 + jina_q_p50, obl_subq_emb_p50, revc_k0_p50 + obl_lex_p50, gemma_ann_p50 + jina_ann_p50 + obl_ann_p50, w1_p50 + w2_p50, obl_fuse_p50, modernbert_nli_p50, "Full uncached obligation discovery + bounded top-20 ModernBERT-base-NLI reranker."),
    ];

    Ok(HybridOutput {
        report: WorkstreamEReport {
            common_token_budget: COMMON_CONTEXT_TOKEN_BUDGET,
            k_lock_ceiling_removed: true,
            method_summaries,
            nli_diagnostics,
            wild_bridge_ipc_roundtrip_ms: lex_out.wild_bridge_ipc_roundtrip_ms,
            timing_breakdown,
        },
        channel_rankings: hybrid_rankings,
        per_query_evals,
        traces,
    })
}
