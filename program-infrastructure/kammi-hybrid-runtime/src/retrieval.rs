use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::time::Instant;

use anyhow::Result;
use kammi_core::{Embedder, Input};
use kammi_embed::PhoenixEmbedder;
use phoenix_lexical_qps::{SearchHit as LexHit, SearchScratch as LexScratch};
use phoenix_turboquant::{
    exact_rerank_candidates_into, exact_search_into, ExactSearchScratch, SearchHit as TqSearchHit,
    SearchKernel, SearchScratch as TqSearchScratch, VerifiedQuantizedIndex,
};
use phoenix_wild_02::discourse::compile_query_v2;
use phoenix_wild_02::schema::{Hints, Query as WildQuery, Shape};
use rusqlite::{params, Connection, OpenFlags};
use serde::{Deserialize, Serialize};

use crate::corpus::SnapshotSpan;
use crate::embed_lifecycle::normalize_unit_vec;
use crate::generation::{tokenize_lower_wild, LoadedGeneration};
use crate::policy::{AccessPolicy, RevocationList};

pub const COMMON_CONTEXT_TOKEN_BUDGET: usize = 1_500;
pub const FUSED_CANDIDATE_POOL: usize = 24;
pub const RRF_K: f64 = 30.0;
pub const RRF_WEIGHT_QPS: f64 = 1.0;
pub const RRF_WEIGHT_GEMMA: f64 = 1.25;
pub const RRF_WEIGHT_WILD02: f64 = 0.85;
pub const TQ_SHORTLIST_K: usize = 64;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExecutionMode {
    Sequential,
    Concurrent,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RetrievalBackend {
    LibraryFts5,
    QpsL0,
    ExactGemma300Q4,
    Wild02,
    HybridRrf3WayExact,
    HybridRrf3WayTq4Rerank64,
    HybridRrf3WayTq2Rerank64,
}

impl RetrievalBackend {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::LibraryFts5 => "library_fts5",
            Self::QpsL0 => "qps_l0",
            Self::ExactGemma300Q4 => "exact_gemma300_q4",
            Self::Wild02 => "wild02",
            Self::HybridRrf3WayExact => "hybrid_rrf_3way_exact",
            Self::HybridRrf3WayTq4Rerank64 => "hybrid_rrf_3way_tq4_rerank64",
            Self::HybridRrf3WayTq2Rerank64 => "hybrid_rrf_3way_tq2_rerank64",
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ChannelTraceEntry {
    pub channel_id: String,
    pub rank: usize,
    pub raw_score: f64,
    pub rrf_contribution: f64,
    pub provenance_kind: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct EvidenceSpanHit {
    pub rank: usize,
    pub numeric_id: u64,
    pub artifact_id: Option<String>,
    pub doc_id: String,
    pub span_id: String,
    pub source_uri: String,
    pub heading_path: String,
    pub start_byte: usize,
    pub end_byte: usize,
    pub source_sha256: String,
    pub content_sha256: String,
    pub revision_group_id: Option<String>,
    pub temporal_status: String,
    pub final_score: f64,
    pub estimated_tokens: usize,
    pub admitted_in_budget: bool,
    pub provenance_classification: String,
    pub authoritative_claim_status: String,
    pub channel_traces: Vec<ChannelTraceEntry>,
    pub text: String,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct QueryLatencyBreakdown {
    pub execution_mode: String,
    pub t_embed_ms: f64,
    pub t_lexical_ms: f64,
    pub t_ann_ms: f64,
    pub t_graph_ms: f64,
    pub t_fuse_ms: f64,
    pub t_policy_revalidate_ms: f64,
    pub t_pack_ms: f64,
    pub t_e2e_wall_ms: f64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RetrievalPacket {
    pub generation_id: String,
    pub backend_id: String,
    pub embedding_model_id: String,
    pub policy_revision: String,
    pub query: String,
    pub evidence_budget_tokens: usize,
    pub budget_tokens_used: usize,
    pub budget_spans_admitted: usize,
    pub redacted_by_policy_count: usize,
    pub degradation_status: String,
    pub timing: QueryLatencyBreakdown,
    pub pool_candidates: Vec<EvidenceSpanHit>,
    pub packed_evidence: Vec<EvidenceSpanHit>,
}

pub fn estimate_tokens(text: &str) -> usize {
    let words = text.split_whitespace().count();
    let chars_div4 = text.len().div_ceil(4);
    words.max(chars_div4).max(1)
}

#[derive(Clone, Debug)]
pub struct RawRankItem {
    pub numeric_id: u64,
    pub score: f64,
    pub inferred_edge: bool,
}

pub fn run_qps_l0(gen: &LoadedGeneration, query: &str, top_k: usize) -> Result<(Vec<RawRankItem>, f64)> {
    let t0 = Instant::now();
    let mut scratch = LexScratch::new();
    let mut hits: Vec<LexHit> = Vec::with_capacity(top_k);
    gen.qps_index.search_into(query, top_k, &mut scratch, &mut hits)?;
    let dt = t0.elapsed().as_secs_f64() * 1000.0;
    let out = hits
        .into_iter()
        .filter_map(|h| {
            let sp = gen.snapshot.spans.get(h.external_id as usize)?;
            Some(RawRankItem {
                numeric_id: sp.numeric_id,
                score: h.score as f64,
                inferred_edge: false,
            })
        })
        .collect();
    Ok((out, dt))
}

pub fn run_dense_with_vec(
    gen: &LoadedGeneration,
    qv: &[f32],
    tq_opt: Option<&VerifiedQuantizedIndex>,
    top_k: usize,
) -> Result<(Vec<RawRankItem>, f64)> {
    let t0 = Instant::now();
    let vectors_flat = gen.spans_phxe1.vectors()?;
    let rows = gen.spans_phxe1.rows()?;
    let subj_ids: Vec<u64> = rows.iter().map(|r| r.subject_id).collect();
    let dim = gen.manifest.embedding_contract.dims;

    let out = if let Some(tq) = tq_opt {
        let mut tq_scratch = TqSearchScratch::new(dim, TQ_SHORTLIST_K);
        let mut tq_hits: Vec<TqSearchHit> = Vec::with_capacity(TQ_SHORTLIST_K);
        tq.search_into(qv, TQ_SHORTLIST_K, SearchKernel::Auto, &mut tq_scratch, &mut tq_hits)?;
        let mut ex_scratch = ExactSearchScratch::new(TQ_SHORTLIST_K);
        let mut ex_hits = Vec::with_capacity(top_k);
        exact_rerank_candidates_into(
            vectors_flat,
            &subj_ids,
            dim,
            qv,
            &tq_hits,
            top_k,
            &mut ex_scratch,
            &mut ex_hits,
        )?;
        ex_hits
            .into_iter()
            .map(|h| RawRankItem {
                numeric_id: h.subject_id,
                score: h.score as f64,
                inferred_edge: false,
            })
            .collect()
    } else {
        let mut ex_scratch = ExactSearchScratch::new(top_k);
        let mut ex_hits = Vec::with_capacity(top_k);
        exact_search_into(
            vectors_flat,
            &subj_ids,
            dim,
            qv,
            top_k,
            &mut ex_scratch,
            &mut ex_hits,
        )?;
        ex_hits
            .into_iter()
            .map(|h| RawRankItem {
                numeric_id: h.subject_id,
                score: h.score as f64,
                inferred_edge: false,
            })
            .collect()
    };
    let dt = t0.elapsed().as_secs_f64() * 1000.0;
    Ok((out, dt))
}

fn bm25_like_overlap(query_toks: &[String], doc_lower: &str, idf: &HashMap<String, f64>) -> f64 {
    let mut score = 0.0;
    let mut seen = HashSet::new();
    for qt in query_toks {
        if !seen.insert(qt) {
            continue;
        }
        if doc_lower.contains(qt.as_str()) {
            score += idf.get(qt).copied().unwrap_or(1.5);
        }
    }
    score
}

pub fn run_wild02(gen: &LoadedGeneration, query: &str, top_k: usize) -> (Vec<RawRankItem>, f64) {
    let t0 = Instant::now();
    let lower_q = query.to_ascii_lowercase();
    let shape = if lower_q.contains("conflict") || lower_q.contains("contradiction") || lower_q.contains("versus") {
        Shape::Conflict
    } else if lower_q.contains("transition") || lower_q.contains("rollback") || lower_q.contains("replace") {
        Shape::Transition
    } else {
        Shape::SingleState
    };
    let wq = WildQuery {
        id: "q".into(),
        family: "b1".into(),
        text: query.to_string(),
        shape,
        hints: Hints::default(),
    };
    let _cq2 = compile_query_v2(&wq);
    let qtoks = tokenize_lower_wild(query);

    let mut w2_scores: HashMap<u64, (f64, bool)> = HashMap::new();
    for p in &gen.wild02_passages {
        let da = &gen.wild02_discourse[&p.id];
        let asserted_lower = da.asserted_clauses.join(" ").to_ascii_lowercase();
        let base = bm25_like_overlap(&qtoks, &gen.wild02_lower_texts[&p.id], &gen.wild02_idf);
        let asserted = bm25_like_overlap(&qtoks, &asserted_lower, &gen.wild02_idf);
        if base > 0.0 || asserted > 0.0 {
            let auth_mult = gen
                .wild02_graph
                .nodes
                .get(&p.id)
                .map_or(1.0, |np| if np.is_authoritative { 1.12 } else { 0.92 });
            let total = (base * 0.75 + asserted * 0.45) * auth_mult;
            w2_scores.insert(p.id, (total, false));
        }
    }
    let mut seeds: Vec<(u64, f64)> = w2_scores.iter().map(|(&id, &(s, _))| (id, s)).collect();
    seeds.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    for &(seed_id, seed_score) in seeds.iter().take(10) {
        if let Some(edges) = gen.wild02_graph.adj.get(&seed_id) {
            for e in edges.iter().filter(|e| e.accepted) {
                let boost = seed_score * e.score * 0.85;
                w2_scores
                    .entry(e.to_id)
                    .and_modify(|(sc, inf)| {
                        *sc += boost * 0.4;
                        *inf = true;
                    })
                    .or_insert((boost, true));
            }
        }
    }
    let mut ranked: Vec<(u64, f64, bool)> = w2_scores.into_iter().map(|(id, (s, inf))| (id, s, inf)).collect();
    ranked.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    ranked.truncate(top_k);
    let dt = t0.elapsed().as_secs_f64() * 1000.0;
    (
        ranked
            .into_iter()
            .map(|(id, score, inf)| RawRankItem {
                numeric_id: id,
                score,
                inferred_edge: inf,
            })
            .collect(),
        dt,
    )
}

pub fn run_library_fts5_reference(
    sqlite_path: &Path,
    query: &str,
    limit: usize,
    policy: &AccessPolicy,
    revocations: &RevocationList,
) -> Result<(Vec<(String, String, String, f64)>, f64)> {
    let t0 = Instant::now();
    let conn = Connection::open_with_flags(sqlite_path, OpenFlags::SQLITE_OPEN_READ_ONLY)?;
    let terms: Vec<String> = query
        .split(|c: char| !c.is_alphanumeric() && c != '_')
        .filter(|w| w.len() >= 2)
        .take(12)
        .map(|w| format!("\"{}\"", w.replace('"', "")))
        .collect();
    let mut out = Vec::new();
    if !terms.is_empty() {
        let match_q = terms.join(" OR ");
        let mut stmt = conn.prepare(
            "SELECT a.artifact_id, a.rel_path, a.sha256, a.exposure_status, -bm25(library_fts, 0.0, 2.5, 4.0, 2.0, 1.0)
             FROM library_fts
             JOIN library_artifacts a ON a.artifact_id = library_fts.artifact_id
             WHERE library_fts MATCH ?1
             ORDER BY bm25(library_fts, 0.0, 2.5, 4.0, 2.0, 1.0) ASC
             LIMIT ?2",
        )?;
        let rows = stmt.query_map(params![match_q, limit as i64], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, String>(3)?,
                r.get::<_, f64>(4)?,
            ))
        })?;
        for r in rows {
            let (aid, rel, sha, exp, sc) = r?;
            if policy
                .revalidate_at_read(revocations, Some(&aid), &sha, &rel, &exp, "library", "")
                .is_ok()
            {
                out.push((aid, rel, sha, sc));
            }
        }
    }
    Ok((out, t0.elapsed().as_secs_f64() * 1000.0))
}

#[allow(clippy::too_many_arguments)]
pub fn retrieve_packet(
    gen: &LoadedGeneration,
    backend: RetrievalBackend,
    mode: ExecutionMode,
    query: &str,
    embedder: Option<&PhoenixEmbedder>,
    precomputed_query_vec: Option<&[f32]>,
    policy: &AccessPolicy,
    revocations: &RevocationList,
) -> Result<RetrievalPacket> {
    let t_wall = Instant::now();
    let mut t_embed_ms = 0.0;
    let mut t_lexical_ms = 0.0;
    let mut t_ann_ms = 0.0;
    let mut t_graph_ms = 0.0;

    let mut channel_lists: Vec<(&str, f64, Vec<RawRankItem>)> = Vec::new();
    match backend {
        RetrievalBackend::QpsL0 => {
            let (hits, dt) = run_qps_l0(gen, query, FUSED_CANDIDATE_POOL)?;
            t_lexical_ms = dt;
            channel_lists.push(("qps_l0", 1.0, hits));
        }
        RetrievalBackend::Wild02 => {
            let (hits, dt) = run_wild02(gen, query, FUSED_CANDIDATE_POOL);
            t_graph_ms = dt;
            channel_lists.push(("wild02", 1.0, hits));
        }
        RetrievalBackend::ExactGemma300Q4 => {
            let qv = obtain_query_vec(embedder, precomputed_query_vec, query, &mut t_embed_ms)?;
            let (hits, dt) = run_dense_with_vec(gen, &qv, None, FUSED_CANDIDATE_POOL)?;
            t_ann_ms = dt;
            channel_lists.push(("exact_gemma300_q4", 1.0, hits));
        }
        RetrievalBackend::HybridRrf3WayExact
        | RetrievalBackend::HybridRrf3WayTq4Rerank64
        | RetrievalBackend::HybridRrf3WayTq2Rerank64 => {
            let (dense_name, tq_opt) = match backend {
                RetrievalBackend::HybridRrf3WayExact => ("exact_gemma300_q4", None),
                RetrievalBackend::HybridRrf3WayTq4Rerank64 => {
                    ("tq4_rerank64_gemma300_q4", Some(&gen.tq4_index))
                }
                RetrievalBackend::HybridRrf3WayTq2Rerank64 => {
                    ("tq2_rerank64_gemma300_q4", Some(&gen.tq2_index))
                }
                _ => unreachable!(),
            };
            match mode {
                ExecutionMode::Sequential => {
                    let (qps_hits, dt_l) = run_qps_l0(gen, query, FUSED_CANDIDATE_POOL)?;
                    t_lexical_ms = dt_l;
                    let qv =
                        obtain_query_vec(embedder, precomputed_query_vec, query, &mut t_embed_ms)?;
                    let (ann_hits, dt_a) =
                        run_dense_with_vec(gen, &qv, tq_opt, FUSED_CANDIDATE_POOL)?;
                    t_ann_ms = dt_a;
                    let (w2_hits, dt_g) = run_wild02(gen, query, FUSED_CANDIDATE_POOL);
                    t_graph_ms = dt_g;
                    channel_lists.push(("qps_l0", RRF_WEIGHT_QPS, qps_hits));
                    channel_lists.push((dense_name, RRF_WEIGHT_GEMMA, ann_hits));
                    channel_lists.push(("wild02", RRF_WEIGHT_WILD02, w2_hits));
                }
                ExecutionMode::Concurrent => {
                    let (qps_res, dense_res, w2_res) = std::thread::scope(|scope| {
                        let h_qps = scope.spawn(|| run_qps_l0(gen, query, FUSED_CANDIDATE_POOL));
                        let h_w2 = scope.spawn(|| run_wild02(gen, query, FUSED_CANDIDATE_POOL));
                        let mut em_ms = 0.0;
                        let dense_out =
                            obtain_query_vec(embedder, precomputed_query_vec, query, &mut em_ms)
                                .and_then(|qv| {
                                    let (hits, dt_a) =
                                        run_dense_with_vec(gen, &qv, tq_opt, FUSED_CANDIDATE_POOL)?;
                                    Ok((hits, em_ms, dt_a))
                                });
                        (h_qps.join().unwrap(), dense_out, h_w2.join().unwrap())
                    });
                    let (qps_hits, dt_l) = qps_res?;
                    let (ann_hits, em_ms, dt_a) = dense_res?;
                    let (w2_hits, dt_g) = w2_res;
                    t_lexical_ms = dt_l;
                    t_embed_ms = em_ms;
                    t_ann_ms = dt_a;
                    t_graph_ms = dt_g;
                    channel_lists.push(("qps_l0", RRF_WEIGHT_QPS, qps_hits));
                    channel_lists.push((dense_name, RRF_WEIGHT_GEMMA, ann_hits));
                    channel_lists.push(("wild02", RRF_WEIGHT_WILD02, w2_hits));
                }
            }
        }
        RetrievalBackend::LibraryFts5 => anyhow::bail!("Use run_library_fts5_reference for SQLite FTS5"),
    }

    let t_fuse = Instant::now();
    let is_hybrid = channel_lists.len() > 1;
    let mut fused: HashMap<u64, (f64, bool, Vec<ChannelTraceEntry>)> = HashMap::new();
    for (ch_name, weight, list) in &channel_lists {
        for (pos, item) in list.iter().enumerate() {
            let contrib = if is_hybrid {
                weight / (RRF_K + (pos as f64) + 1.0)
            } else {
                item.score
            };
            let entry = fused.entry(item.numeric_id).or_insert((0.0, false, Vec::new()));
            entry.0 += contrib;
            entry.1 |= item.inferred_edge;
            entry.2.push(ChannelTraceEntry {
                channel_id: (*ch_name).to_string(),
                rank: pos + 1,
                raw_score: item.score,
                rrf_contribution: contrib,
                provenance_kind: if item.inferred_edge {
                    "experimental_inferred_graph_edge".into()
                } else {
                    "authorized_corpus_direct".into()
                },
            });
        }
    }
    let mut ranked: Vec<(u64, f64, bool, Vec<ChannelTraceEntry>)> =
        fused.into_iter().map(|(id, (s, inf, tr))| (id, s, inf, tr)).collect();
    ranked.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    ranked.truncate(FUSED_CANDIDATE_POOL);
    let t_fuse_ms = t_fuse.elapsed().as_secs_f64() * 1000.0;

    // Revalidate fail-closed access policy & dynamic revocations before evidence leaves runtime
    let t_pol = Instant::now();
    let mut redacted_cnt = 0usize;
    let mut verified_spans: Vec<(&SnapshotSpan, f64, bool, Vec<ChannelTraceEntry>)> = Vec::new();
    for (nid, score, inf, traces) in ranked {
        let Some(&idx) = gen.by_numeric_id.get(&nid) else {
            continue;
        };
        let sp = &gen.snapshot.spans[idx];
        if policy
            .revalidate_at_read(
                revocations,
                sp.artifact_id.as_deref(),
                &sp.source_sha256,
                &sp.source_uri,
                &sp.exposure_status,
                &sp.namespace,
                &sp.text,
            )
            .is_err()
        {
            redacted_cnt += 1;
            continue;
        }
        verified_spans.push((sp, score, inf, traces));
    }
    let t_policy_revalidate_ms = t_pol.elapsed().as_secs_f64() * 1000.0;

    let t_pack = Instant::now();
    let mut used_tokens = 0usize;
    let mut admitted_ids: HashSet<u64> = HashSet::new();
    for (sp, _, _, _) in &verified_spans {
        let tok = estimate_tokens(&sp.text);
        if !admitted_ids.is_empty() && used_tokens + tok > COMMON_CONTEXT_TOKEN_BUDGET {
            break;
        }
        used_tokens += tok;
        admitted_ids.insert(sp.numeric_id);
    }

    let mut pool_candidates = Vec::with_capacity(verified_spans.len());
    let mut packed_evidence = Vec::new();
    for (pos, (sp, score, inf, traces)) in verified_spans.into_iter().enumerate() {
        let tok = estimate_tokens(&sp.text);
        let admitted = admitted_ids.contains(&sp.numeric_id);
        let hit = EvidenceSpanHit {
            rank: pos + 1,
            numeric_id: sp.numeric_id,
            artifact_id: sp.artifact_id.clone(),
            doc_id: sp.doc_id.clone(),
            span_id: sp.span_id.clone(),
            source_uri: sp.source_uri.clone(),
            heading_path: sp.heading_path.clone(),
            start_byte: sp.start_byte,
            end_byte: sp.end_byte,
            source_sha256: sp.source_sha256.clone(),
            content_sha256: sp.content_sha256.clone(),
            revision_group_id: sp.revision_group_id.clone(),
            temporal_status: sp.temporal_status.clone(),
            final_score: score,
            estimated_tokens: tok,
            admitted_in_budget: admitted,
            provenance_classification: if inf {
                "authorized_corpus_plus_inferred_wild02_edge".into()
            } else {
                "authorized_corpus_span".into()
            },
            authoritative_claim_status: "non_promoted_retrieval_evidence".into(),
            channel_traces: traces,
            text: sp.text.clone(),
        };
        if admitted {
            packed_evidence.push(hit.clone());
        }
        pool_candidates.push(hit);
    }
    let t_pack_ms = t_pack.elapsed().as_secs_f64() * 1000.0;
    let t_e2e_wall_ms = t_wall.elapsed().as_secs_f64() * 1000.0;

    let degradation_status = if packed_evidence.is_empty() {
        "no_authorized_evidence_found".into()
    } else if redacted_cnt > 0 {
        format!("ok_with_policy_redactions:{redacted_cnt}")
    } else {
        "ok".into()
    };

    Ok(RetrievalPacket {
        generation_id: gen.manifest.generation_id.clone(),
        backend_id: backend.as_str().into(),
        embedding_model_id: gen.manifest.embedding_contract.model_id.clone(),
        policy_revision: policy.policy_revision.clone(),
        query: query.to_string(),
        evidence_budget_tokens: COMMON_CONTEXT_TOKEN_BUDGET,
        budget_tokens_used: used_tokens,
        budget_spans_admitted: packed_evidence.len(),
        redacted_by_policy_count: redacted_cnt,
        degradation_status,
        timing: QueryLatencyBreakdown {
            execution_mode: match mode {
                ExecutionMode::Sequential => "sequential".into(),
                ExecutionMode::Concurrent => "concurrent".into(),
            },
            t_embed_ms,
            t_lexical_ms,
            t_ann_ms,
            t_graph_ms,
            t_fuse_ms,
            t_policy_revalidate_ms,
            t_pack_ms,
            t_e2e_wall_ms,
        },
        pool_candidates,
        packed_evidence,
    })
}

pub fn obtain_query_vec(
    embedder: Option<&PhoenixEmbedder>,
    precomputed: Option<&[f32]>,
    query: &str,
    t_embed_ms: &mut f64,
) -> Result<Vec<f32>> {
    if let Some(pre) = precomputed {
        return Ok(normalize_unit_vec(pre));
    }
    let emb = embedder.ok_or_else(|| anyhow::anyhow!("No PhoenixEmbedder or precomputed vector supplied"))?;
    let t0 = Instant::now();
    let raw = emb
        .embed_one(Input::query(query))
        .map_err(|e| anyhow::anyhow!("embed query: {e}"))?;
    *t_embed_ms = t0.elapsed().as_secs_f64() * 1000.0;
    Ok(normalize_unit_vec(&raw))
}
