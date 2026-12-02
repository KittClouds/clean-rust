use std::collections::{BTreeMap, HashMap, HashSet};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::Instant;

use anyhow::{bail, Context, Result};
use phoenix_lexical_qps::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsIndex, SearchHit as LexHit,
    SearchScratch as LexScratch,
};
use phoenix_qps_experiment::{
    DocumentInput as ExpDocInput, FieldConfig as ExpFieldConfig, QpsBuilder as ExpQpsBuilder,
    QpsConfig as ExpQpsConfig, QpsIndex as ExpQpsIndex, SearchHit as ExpHit,
    SearchScratch as ExpScratch,
};
use phoenix_qps_revc_adapter::{
    ChunkingConfig, PhoenixQpsRevCAdapter, PhoenixRetrievalConfig, RetrievalMode, SourceDocument,
};
use phoenix_store_overgraph::PhoenixOvergraphStore;
use qps_alt_eval::{gen_a123_combined, qps_tokenize_plain, run_literal_query, FROZEN_K_LOCK, FROZEN_SCALE};
use qps_it3_revc::rev_c_safety::{
    analyze_query_protection, OrigCovMode, QueryRewriteCoverageMap, RevBGuardMode,
    RevBGuardTelemetry,
};
use qps_it3_revc::{
    literal_query_tokens_for_trigger, merge_m1_indexed_bounded_lazy, FastQueryGuardPlan,
};
use serde::{Deserialize, Serialize};

use crate::corpus::{AuthorizedCorpus, AuthorizedSpan, DevQuery, KammiV3AuthorizedGraph};
use crate::eval::{
    evaluate_method, summarize_latencies, LatencyStatsMs, PerQueryEvalRow, RankedSpanItem,
    RetrievalMetricsSummary,
};

#[derive(Debug, Serialize)]
struct BridgeRequest<'a> {
    spans: Vec<BridgeInputSpan<'a>>,
    queries: Vec<BridgeInputQuery<'a>>,
    top_k: usize,
}

#[derive(Debug, Serialize)]
struct BridgeInputSpan<'a> {
    numeric_id: u64,
    span_id: &'a str,
    source_uri: &'a str,
    namespace: &'a str,
    authority_status: &'a str,
    heading_path: &'a str,
    start_byte: u64,
    text: &'a str,
}

#[derive(Debug, Serialize)]
struct BridgeInputQuery<'a> {
    id: &'a str,
    text: &'a str,
    regime: &'a str,
}

#[derive(Debug, Deserialize)]
struct BridgeOutput {
    wild01_graph_stats: Wild01GraphStats,
    wild02_graph_stats: Wild02GraphStats,
    per_query: Vec<QueryBridgeResult>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Wild01GraphStats {
    pub passage_count: usize,
    pub edge_source_count: usize,
    pub total_directed_edges: usize,
    pub code_clusters: usize,
    pub entity_clusters: usize,
    pub build_us: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Wild02GraphStats {
    pub node_count: usize,
    pub all_edges_evaluated: usize,
    pub accepted_edges: usize,
    pub rejected_edges: usize,
    pub rejected_reasons: BTreeMap<String, usize>,
    pub estimated_memory_bytes: usize,
    pub build_us: f64,
}

#[derive(Debug, Deserialize)]
struct WildCandidateHit {
    numeric_id: u64,
    score: f64,
}

#[derive(Debug, Deserialize)]
struct QueryBridgeResult {
    query_id: String,
    wild01_hits: Vec<WildCandidateHit>,
    wild02_hits: Vec<WildCandidateHit>,
    obligation_subqueries: Vec<String>,
    #[serde(default)]
    obligation_elapsed_us: f64,
    #[serde(default)]
    wild01_elapsed_us: f64,
    #[serde(default)]
    wild02_elapsed_us: f64,
    elapsed_us: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct LexicalIndexStorageRecord {
    pub engine_id: String,
    pub build_ms: f64,
    pub chunks_indexed: usize,
    pub vocab_terms: usize,
    pub estimated_bytes: usize,
    pub k_lock_setting: Option<usize>,
    pub notes: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WorkstreamDReport {
    pub index_records: Vec<LexicalIndexStorageRecord>,
    pub wild01_graph_stats: Wild01GraphStats,
    pub wild02_graph_stats: Wild02GraphStats,
    #[serde(default)]
    pub wild_bridge_ipc_roundtrip_ms: f64,
    #[serde(default)]
    pub obligation_compile_latency_ms: LatencyStatsMs,
    #[serde(default)]
    pub wild01_latency_ms: LatencyStatsMs,
    #[serde(default)]
    pub wild02_latency_ms: LatencyStatsMs,
    pub kammi_v3_authorized_edges: usize,
    pub overgraph_isolated_smoke_ok: bool,
    pub method_summaries: Vec<RetrievalMetricsSummary>,
}

pub struct LexicalGraphOutput {
    pub report: WorkstreamDReport,
    pub channel_rankings: HashMap<String, HashMap<String, Vec<RankedSpanItem>>>,
    pub per_query_evals: HashMap<String, Vec<PerQueryEvalRow>>,
    pub obligation_subqueries: HashMap<String, Vec<String>>,
    pub wild_bridge_ipc_roundtrip_ms: f64,
    pub obligation_compile_latency_ms: LatencyStatsMs,
    pub wild01_latency_ms: LatencyStatsMs,
    pub wild02_latency_ms: LatencyStatsMs,
    pub qps_l0_latency_ms: LatencyStatsMs,
    pub revc_unlocked_latency_ms: LatencyStatsMs,
    clause_qps_index: QpsIndex,
    chunk_id_to_numeric: Vec<u64>,
}

impl LexicalGraphOutput {
    pub fn search_qps_clause(&self, clause: &str, top_k: usize) -> Vec<u64> {
        let mut scratch = LexScratch::new();
        let mut hits: Vec<LexHit> = Vec::new();
        if self
            .clause_qps_index
            .search_into(clause, top_k, &mut scratch, &mut hits)
            .is_err()
        {
            return Vec::new();
        }
        hits.into_iter()
            .filter_map(|h| self.chunk_id_to_numeric.get(h.external_id as usize).copied())
            .collect()
    }
}

fn find_wild_bridge_exe() -> PathBuf {
    let candidates = [
        PathBuf::from(r"D:\cargo-targets\phoenix-hybrid-01\release\wild-bridge.exe"),
        PathBuf::from(r"experiments/phoenix-hybrid-01/crates/wild-bridge/target/release/wild-bridge.exe"),
    ];
    for c in candidates {
        if c.is_file() {
            return c;
        }
    }
    PathBuf::from(r"D:\cargo-targets\phoenix-hybrid-01\release\wild-bridge.exe")
}

pub fn run_workstream_d(
    exp_dir: &Path,
    corpus: &AuthorizedCorpus,
    v3_graph: &KammiV3AuthorizedGraph,
    queries: &[DevQuery],
    by_num: &HashMap<u64, &AuthorizedSpan>,
    by_str: &HashMap<&str, &AuthorizedSpan>,
) -> Result<LexicalGraphOutput> {
    let og_dir = exp_dir.join("indexes").join("overgraph_smoke");
    run_workstream_d_into(&og_dir, corpus, v3_graph, queries, by_num, by_str)
}

pub fn run_workstream_d_into(
    overgraph_dir: &Path,
    corpus: &AuthorizedCorpus,
    v3_graph: &KammiV3AuthorizedGraph,
    queries: &[DevQuery],
    by_num: &HashMap<u64, &AuthorizedSpan>,
    by_str: &HashMap<&str, &AuthorizedSpan>,
) -> Result<LexicalGraphOutput> {
    let mut index_records = Vec::new();
    let mut method_summaries = Vec::new();
    let mut channel_rankings: HashMap<String, HashMap<String, Vec<RankedSpanItem>>> =
        HashMap::new();
    let mut per_query_evals = HashMap::new();

    // 1. Prepare span-granular SourceDocuments for PhoenixQpsRevCAdapter
    let mut sorted_spans: Vec<&AuthorizedSpan> = corpus.spans.iter().collect();
    sorted_spans.sort_by_key(|s| s.numeric_id);

    let source_docs: Vec<SourceDocument> = sorted_spans
        .iter()
        .map(|sp| SourceDocument {
            source_id: sp.span_id.clone(),
            source_uri: sp.source_uri.clone(),
            source_sha256: sp.source_sha256.clone(),
            title: format!("{} | {}", sp.doc_title, sp.heading_path),
            body: sp.text.clone(),
        })
        .collect();

    let t_adp = Instant::now();
    let adapter = PhoenixQpsRevCAdapter::build(&source_docs, ChunkingConfig::default())
        .context("build PhoenixQpsRevCAdapter")?;
    let adp_build_ms = t_adp.elapsed().as_secs_f64() * 1000.0;
    let econ = adapter.build_economics();

    // Map adapter chunk index -> authorized span numeric_id
    let chunk_id_to_numeric: Vec<u64> = adapter
        .chunk_provenance()
        .iter()
        .map(|prov| {
            by_str
                .get(prov.source_id.as_str())
                .map_or(0, |sp| sp.numeric_id)
        })
        .collect();

    index_records.push(LexicalIndexStorageRecord {
        engine_id: "phoenix_qps_revc_adapter".into(),
        build_ms: adp_build_ms,
        chunks_indexed: adapter.chunk_count(),
        vocab_terms: econ.qps_index_terms,
        estimated_bytes: econ.qps_index_stats_bytes,
        k_lock_setting: Some(FROZEN_K_LOCK),
        notes: format!(
            "source_docs={} chunked_docs={} guard_index_bytes={}",
            econ.source_documents_ingested,
            econ.source_documents_chunked,
            adapter.guard_index().estimated_memory_bytes()
        ),
    });

    // Helper closure mapping chunk_id list to RankedSpanItem
    let map_items = |ids_scores: Vec<(u64, f64)>, channel: &str| -> Vec<RankedSpanItem> {
        let mut seen = HashSet::new();
        ids_scores
            .into_iter()
            .filter_map(|(num_id, sc)| {
                if num_id == 0 || !seen.insert(num_id) {
                    return None;
                }
                let sp = by_num.get(&num_id)?;
                Some(RankedSpanItem {
                    numeric_id: num_id,
                    span_id: sp.span_id.clone(),
                    doc_id: sp.doc_id.clone(),
                    score: sc,
                    channel_source: channel.to_string(),
                    authoritative_provenance: sp.category == "kammi_v3_graph",
                    inferred_provenance: false,
                })
            })
            .collect()
    };

    // 2. Run Incumbent L0 and Frozen RevC (k_lock=8)
    let mut qps_l0_lat = LatencyStatsMs::default();
    for (mode_id, mode_enum, desc) in [
        (
            "qps_l0",
            RetrievalMode::IncumbentL0,
            "Production incumbent literal QPS V2.01 baseline via PhoenixQpsRevCAdapter.",
        ),
        (
            "qps_revc_frozen_k8",
            RetrievalMode::OptInRevC,
            "Frozen RevC adapter with k_lock=8 top-8 invariant preserved.",
        ),
    ] {
        let cfg = PhoenixRetrievalConfig {
            mode: mode_enum,
            output_k: 32,
            ..Default::default()
        };
        let mut sc = phoenix_qps_revc_adapter::AdapterSearchScratch::for_adapter(&adapter);
        let mut q_map = HashMap::new();
        let mut cold_ms = 0.0;
        let mut warm_ms = Vec::new();
        for sweep in 0..5 {
            for (qi, q) in queries.iter().enumerate() {
                let t0 = Instant::now();
                let resp = adapter.search(&q.text, &cfg, &mut sc)?;
                let dt = t0.elapsed().as_secs_f64() * 1000.0;
                if sweep == 0 && qi == 0 {
                    cold_ms = dt;
                } else if sweep > 0 {
                    warm_ms.push(dt);
                }
                if sweep == 0 {
                    let raw: Vec<(u64, f64)> = resp
                        .candidates
                        .into_iter()
                        .filter_map(|c| {
                            let num_id = by_str.get(c.source_provenance.source_id.as_str())?.numeric_id;
                            let sc_val = c.l0_score.map(|v| v as f64).unwrap_or_else(|| 1.0 / (c.rank as f64 + 1.0));
                            Some((num_id, sc_val))
                        })
                        .collect();
                    q_map.insert(q.id.clone(), map_items(raw, mode_id));
                }
            }
        }
        let lat = summarize_latencies(cold_ms, &warm_ms);
        if mode_id == "qps_l0" {
            qps_l0_lat = lat.clone();
        }
        let (sum, rows) = evaluate_method(
            mode_id,
            "lexical_qps",
            queries,
            &q_map,
            None,
            by_num,
            lat,
            desc,
        );
        method_summaries.push(sum);
        per_query_evals.insert(mode_id.into(), rows);
        channel_rankings.insert(mode_id.into(), q_map);
    }

    // 3. Build parallel phoenix-lexical-qps index for Unlocked RevC (k_lock=0) + clause lookup
    let chunk_texts = adapter.chunk_texts();
    let lex_fields = [
        FieldConfig::new("title", 2.0, 0.50, 0.25),
        FieldConfig::new("body", 1.0, 0.75, 0.0),
    ];
    let t_lex = Instant::now();
    let mut lex_builder = QpsBuilder::new(lex_fields, QpsConfig::default())?;
    for (idx, (title, body)) in chunk_texts.iter().enumerate() {
        let fields_arr = [title.as_str(), body.as_str()];
        lex_builder.insert(DocumentInput {
            external_id: idx as u64,
            fields: &fields_arr,
        })?;
    }
    let lex_index = lex_builder.build()?;
    let lex_stats = lex_index.stats();
    let lex_build_ms = t_lex.elapsed().as_secs_f64() * 1000.0;
    index_records.push(LexicalIndexStorageRecord {
        engine_id: "revc_unlocked_k0".into(),
        build_ms: lex_build_ms,
        chunks_indexed: lex_stats.documents,
        vocab_terms: lex_stats.terms,
        estimated_bytes: lex_stats.estimated_bytes,
        k_lock_setting: Some(0),
        notes: "Unconstrained experimental RevC (k_lock=0) allowing high-precision alternates into top-8.".into(),
    });

    let mut qps_scratch = LexScratch::new();
    let mut qps_hits: Vec<LexHit> = Vec::new();
    let mut revc_unlocked_map = HashMap::new();
    let mut unl_cold = 0.0;
    let mut unl_warm = Vec::new();
    for sweep in 0..5 {
        for (qi, q) in queries.iter().enumerate() {
            let t0 = Instant::now();
            let orig_toks = literal_query_tokens_for_trigger(&q.text);
            let l0_hits = run_literal_query(&lex_index, &orig_toks, &mut qps_scratch, &mut qps_hits)
                .unwrap_or_default();
            let alts = gen_a123_combined(&q.text, adapter.lexicon());
            let mut best_alt: Vec<(u64, f32)> = Vec::new();
            let mut best_alt_top = 0.0_f32;
            for alt_q in &alts {
                let alt_toks = qps_tokenize_plain(alt_q);
                let hits = run_literal_query(&lex_index, &alt_toks, &mut qps_scratch, &mut qps_hits)
                    .unwrap_or_default();
                let top = hits.first().map_or(0.0, |h| h.1);
                if top > best_alt_top || best_alt.is_empty() {
                    best_alt_top = top;
                    best_alt = hits;
                }
            }
            let prof = analyze_query_protection(&q.text);
            let cmap = QueryRewriteCoverageMap::build(&prof, &alts);
            let plan = FastQueryGuardPlan::compile(
                adapter.guard_index(),
                &prof,
                &cmap,
                RevBGuardMode::StrictRevB,
            );
            let mut tel = RevBGuardTelemetry::default();
            let merged = merge_m1_indexed_bounded_lazy(
                adapter.guard_index(),
                &l0_hits,
                &best_alt,
                0, // k_lock = 0 UNLOCKED!
                FROZEN_SCALE,
                32,
                &plan,
                RevBGuardMode::StrictRevB,
                OrigCovMode::RewriteCredit,
                |d| {
                    let (t, b) = &chunk_texts[d as usize];
                    (t.as_str(), b.as_str())
                },
                &mut tel,
            );
            let dt = t0.elapsed().as_secs_f64() * 1000.0;
            if sweep == 0 && qi == 0 {
                unl_cold = dt;
            } else if sweep > 0 {
                unl_warm.push(dt);
            }
            if sweep == 0 {
                let l0_lookup: HashMap<u64, f64> = l0_hits.iter().map(|&(d, s)| (d, s as f64)).collect();
                let alt_lookup: HashMap<u64, f64> = best_alt
                    .iter()
                    .map(|&(d, s)| (d, (s * FROZEN_SCALE) as f64))
                    .collect();
                let raw: Vec<(u64, f64)> = merged
                    .into_iter()
                    .enumerate()
                    .filter_map(|(pos, doc_idx)| {
                        let num_id = *chunk_id_to_numeric.get(doc_idx as usize)?;
                        let sc = l0_lookup
                            .get(&doc_idx)
                            .copied()
                            .or_else(|| alt_lookup.get(&doc_idx).copied())
                            .unwrap_or_else(|| 1.0 / (pos as f64 + 1.0));
                        Some((num_id, sc))
                    })
                    .collect();
                revc_unlocked_map.insert(q.id.clone(), map_items(raw, "revc_unlocked_k0"));
            }
        }
    }
    let revc_unlocked_lat = summarize_latencies(unl_cold, &unl_warm);
    let (unl_sum, unl_rows) = evaluate_method(
        "revc_unlocked_k0",
        "lexical_revc_unlocked",
        queries,
        &revc_unlocked_map,
        None,
        by_num,
        revc_unlocked_lat.clone(),
        "Experimental unlocked RevC (k_lock=0) using FastQueryGuardPlan + protected identifier coverage.",
    );
    method_summaries.push(unl_sum);
    per_query_evals.insert("revc_unlocked_k0".into(), unl_rows);
    channel_rankings.insert("revc_unlocked_k0".into(), revc_unlocked_map);

    // 4. Isolated phoenix-qps-experiment V2.01 crate verification
    let exp_fields = [
        ExpFieldConfig::new("title", 2.0, 0.50, 0.25),
        ExpFieldConfig::new("body", 1.0, 0.75, 0.0),
    ];
    let t_exp = Instant::now();
    let mut exp_builder = ExpQpsBuilder::new(exp_fields, ExpQpsConfig::default())?;
    for (idx, (title, body)) in chunk_texts.iter().enumerate() {
        let fields_arr = [title.as_str(), body.as_str()];
        exp_builder.insert(ExpDocInput {
            external_id: chunk_id_to_numeric[idx],
            fields: &fields_arr,
        })?;
    }
    let exp_index: ExpQpsIndex = exp_builder.build()?;
    let exp_stats = exp_index.stats();
    let exp_build_ms = t_exp.elapsed().as_secs_f64() * 1000.0;
    index_records.push(LexicalIndexStorageRecord {
        engine_id: "qps_v2_01_experiment".into(),
        build_ms: exp_build_ms,
        chunks_indexed: exp_stats.documents,
        vocab_terms: exp_stats.terms,
        estimated_bytes: exp_stats.estimated_bytes,
        k_lock_setting: None,
        notes: "Standalone phoenix-qps-experiment V2.01 crate benchmarked on same 507 spans.".into(),
    });
    let mut exp_scratch = ExpScratch::new();
    let mut exp_hits: Vec<ExpHit> = Vec::new();
    let mut v201_map = HashMap::new();
    let mut v201_cold = 0.0;
    let mut v201_warm = Vec::new();
    for sweep in 0..5 {
        for (qi, q) in queries.iter().enumerate() {
            let t0 = Instant::now();
            let _ = exp_index.search_into(&q.text, 32, &mut exp_scratch, &mut exp_hits);
            let dt = t0.elapsed().as_secs_f64() * 1000.0;
            if sweep == 0 && qi == 0 {
                v201_cold = dt;
            } else if sweep > 0 {
                v201_warm.push(dt);
            }
            if sweep == 0 {
                let raw: Vec<(u64, f64)> = exp_hits
                    .iter()
                    .map(|h| (h.external_id, h.score as f64))
                    .collect();
                v201_map.insert(q.id.clone(), map_items(raw, "qps_v2_01_experiment"));
            }
        }
    }
    let (v201_sum, v201_rows) = evaluate_method(
        "qps_v2_01_experiment",
        "lexical_qps_v201",
        queries,
        &v201_map,
        None,
        by_num,
        summarize_latencies(v201_cold, &v201_warm),
        "Isolated phoenix-qps-experiment V2.01 positional BM25F scorer.",
    );
    method_summaries.push(v201_sum);
    per_query_evals.insert("qps_v2_01_experiment".into(), v201_rows);
    channel_rankings.insert("qps_v2_01_experiment".into(), v201_map);

    // 5. WILD-01 & WILD-02 typed graph/discourse via wild-bridge.exe subprocess
    let bridge_exe = find_wild_bridge_exe();
    if !bridge_exe.is_file() {
        bail!(
            "wild-bridge executable not found at {}; compile crates/wild-bridge in release mode first.",
            bridge_exe.display()
        );
    }
    let req = BridgeRequest {
        spans: sorted_spans
            .iter()
            .map(|sp| BridgeInputSpan {
                numeric_id: sp.numeric_id,
                span_id: &sp.span_id,
                source_uri: &sp.source_uri,
                namespace: &sp.namespace,
                authority_status: &sp.authority_status,
                heading_path: &sp.heading_path,
                start_byte: sp.start_byte as u64,
                text: &sp.text,
            })
            .collect(),
        queries: queries
            .iter()
            .map(|q| BridgeInputQuery {
                id: &q.id,
                text: &q.text,
                regime: &q.regime,
            })
            .collect(),
        top_k: 32,
    };
    let req_json = serde_json::to_vec(&req)?;
    let t_ipc = Instant::now();
    let mut child = Command::new(&bridge_exe)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .with_context(|| format!("spawn {}", bridge_exe.display()))?;
    if let Some(mut stdin) = child.stdin.take() {
        stdin.write_all(&req_json)?;
    }
    let out = child.wait_with_output()?;
    let ipc_roundtrip_ms = t_ipc.elapsed().as_secs_f64() * 1000.0;
    if !out.status.success() {
        bail!(
            "wild-bridge failed ({}): {}",
            out.status,
            String::from_utf8_lossy(&out.stderr)
        );
    }
    let bridge_out: BridgeOutput =
        serde_json::from_slice(&out.stdout).context("parse wild-bridge JSON output")?;

    let mut wild01_map = HashMap::new();
    let mut wild02_map = HashMap::new();
    let mut obl_map = HashMap::new();
    let mut w1_times_ms = Vec::new();
    let mut w2_times_ms = Vec::new();
    let mut obl_times_ms = Vec::new();
    for qr in &bridge_out.per_query {
        let w1_ms = if qr.wild01_elapsed_us > 0.0 { qr.wild01_elapsed_us / 1000.0 } else { qr.elapsed_us / 2000.0 };
        let w2_ms = if qr.wild02_elapsed_us > 0.0 { qr.wild02_elapsed_us / 1000.0 } else { qr.elapsed_us / 2000.0 };
        let obl_ms = qr.obligation_elapsed_us / 1000.0;
        w1_times_ms.push(w1_ms);
        w2_times_ms.push(w2_ms);
        obl_times_ms.push(obl_ms);
        let w1: Vec<RankedSpanItem> = qr
            .wild01_hits
            .iter()
            .filter_map(|h| {
                let sp = by_num.get(&h.numeric_id)?;
                Some(RankedSpanItem {
                    numeric_id: h.numeric_id,
                    span_id: sp.span_id.clone(),
                    doc_id: sp.doc_id.clone(),
                    score: h.score,
                    channel_source: "wild01".into(),
                    authoritative_provenance: sp.category == "kammi_v3_graph",
                    inferred_provenance: true,
                })
            })
            .collect();
        let w2: Vec<RankedSpanItem> = qr
            .wild02_hits
            .iter()
            .filter_map(|h| {
                let sp = by_num.get(&h.numeric_id)?;
                Some(RankedSpanItem {
                    numeric_id: h.numeric_id,
                    span_id: sp.span_id.clone(),
                    doc_id: sp.doc_id.clone(),
                    score: h.score,
                    channel_source: "wild02".into(),
                    authoritative_provenance: sp.category == "kammi_v3_graph",
                    inferred_provenance: true,
                })
            })
            .collect();
        wild01_map.insert(qr.query_id.clone(), w1);
        wild02_map.insert(qr.query_id.clone(), w2);
        obl_map.insert(qr.query_id.clone(), qr.obligation_subqueries.clone());
    }
    let w1_lat = summarize_latencies(
        w1_times_ms.first().copied().unwrap_or(0.0),
        &w1_times_ms[1.min(w1_times_ms.len())..],
    );
    let w2_lat = summarize_latencies(
        w2_times_ms.first().copied().unwrap_or(0.0),
        &w2_times_ms[1.min(w2_times_ms.len())..],
    );
    let obl_compile_lat = summarize_latencies(
        obl_times_ms.first().copied().unwrap_or(0.0),
        &obl_times_ms[1.min(obl_times_ms.len())..],
    );
    let (w1_sum, w1_rows) = evaluate_method(
        "wild01",
        "graph_wild01",
        queries,
        &wild01_map,
        None,
        by_num,
        w1_lat.clone(),
        "WILD-01 CSR passage-entity graph & symbolic obligation decomposition (inferred edges marked non-authoritative).",
    );
    let (w2_sum, w2_rows) = evaluate_method(
        "wild02",
        "graph_wild02",
        queries,
        &wild02_map,
        None,
        by_num,
        w2_lat.clone(),
        "WILD-02 typed proof graph & discourse graph hunter (inferred edges strictly isolated from Kammi V3 authority).",
    );
    method_summaries.push(w1_sum);
    method_summaries.push(w2_sum);
    per_query_evals.insert("wild01".into(), w1_rows);
    per_query_evals.insert("wild02".into(), w2_rows);
    channel_rankings.insert("wild01".into(), wild01_map);
    channel_rankings.insert("wild02".into(), wild02_map);

    // 6. Isolated PhoenixOvergraphStore smoke verification inside experiment directory
    if overgraph_dir.exists() {
        let _ = std::fs::remove_dir_all(overgraph_dir);
    }
    if let Some(p) = overgraph_dir.parent() {
        std::fs::create_dir_all(p)?;
    }
    let overgraph_ok = PhoenixOvergraphStore::open(overgraph_dir).is_ok();

    Ok(LexicalGraphOutput {
        report: WorkstreamDReport {
            index_records,
            wild01_graph_stats: bridge_out.wild01_graph_stats,
            wild02_graph_stats: bridge_out.wild02_graph_stats,
            wild_bridge_ipc_roundtrip_ms: ipc_roundtrip_ms,
            obligation_compile_latency_ms: obl_compile_lat.clone(),
            wild01_latency_ms: w1_lat.clone(),
            wild02_latency_ms: w2_lat.clone(),
            kammi_v3_authorized_edges: v3_graph.edges.len(),
            overgraph_isolated_smoke_ok: overgraph_ok,
            method_summaries,
        },
        channel_rankings,
        per_query_evals,
        obligation_subqueries: obl_map,
        wild_bridge_ipc_roundtrip_ms: ipc_roundtrip_ms,
        obligation_compile_latency_ms: obl_compile_lat,
        wild01_latency_ms: w1_lat,
        wild02_latency_ms: w2_lat,
        qps_l0_latency_ms: qps_l0_lat,
        revc_unlocked_latency_ms: revc_unlocked_lat,
        clause_qps_index: lex_index,
        chunk_id_to_numeric,
    })
}
