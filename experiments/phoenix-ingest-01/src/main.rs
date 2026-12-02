use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{Context, Result};
use kammi_core::{Embedder, Input};
use kammi_embed::{ensure_ort_dylib, Family};
use kammi_hybrid_runtime::corpus::{
    split_sections_ast, AuthorizedCorpusSnapshot, ExclusionManifest, SnapshotSpan,
};
use kammi_hybrid_runtime::embed_lifecycle::{
    compute_embed_reuse_key, inspect_gemma_contract, normalize_unit_vec, PhoenixEmbedder, ReusePool,
};
use kammi_hybrid_runtime::eval_metrics::summarize_distribution;
use kammi_hybrid_runtime::generation::{GenerationStore, LoadedGeneration};
use kammi_hybrid_runtime::policy::{AccessPolicy, RevocationList};
use kammi_hybrid_runtime::retrieval::{
    estimate_tokens, retrieve_packet, RetrievalBackend, ExecutionMode,
    EvidenceSpanHit, COMMON_CONTEXT_TOKEN_BUDGET, FUSED_CANDIDATE_POOL,
};
use phoenix_chunker_native::{build_chunks, ChunkerConfig};
use phoenix_rel_post::NliModel;
use phoenix_turboquant::{exact_search_into, ExactSearchScratch};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

mod ner_bridge;
use ner_bridge::{DocNerArtifacts, LivePhoenixNerPipeline};

#[derive(Clone, Debug, Deserialize)]
struct FreshQuery {
    id: String,
    stratum: String,
    expected_sufficient: bool,
    text: String,
    #[serde(default)]
    relevant_span_ids: Vec<String>,
}

#[derive(Deserialize)]
struct FreshQueryFile {
    queries: Vec<FreshQuery>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct AnchorWitness {
    anchor_id: String,
    doc_id: String,
    source_uri: String,
    start_byte: usize,
    end_byte: usize,
    heading_path: String,
}

#[derive(Clone, Debug)]
#[allow(dead_code)]
struct AnchoredQuery {
    id: String,
    stratum: String,
    expected_sufficient: bool,
    text: String,
    anchors: Vec<AnchorWitness>,
}

fn overlap_ratio(a_start: usize, a_end: usize, g_start: usize, g_end: usize) -> f64 {
    if a_end <= a_start || g_end <= g_start {
        return 0.0;
    }
    let lo = a_start.max(g_start);
    let hi = a_end.min(g_end);
    if hi <= lo {
        return 0.0;
    }
    (hi - lo) as f64 / (g_end - g_start) as f64
}

fn hit_covered_anchors(hit: &EvidenceSpanHit, anchors: &[AnchorWitness]) -> Vec<usize> {
    anchors
        .iter()
        .enumerate()
        .filter_map(|(idx, anc)| {
            if anc.doc_id == hit.doc_id && overlap_ratio(hit.start_byte, hit.end_byte, anc.start_byte, anc.end_byte) >= 0.45 {
                Some(idx)
            } else {
                None
            }
        })
        .collect()
}

fn eval_pool_on_anchors(
    arm_id: &str,
    method_id: &str,
    queries: &[AnchoredQuery],
    pools: &BTreeMap<String, Vec<EvidenceSpanHit>>,
    packed_map: &BTreeMap<String, (Vec<EvidenceSpanHit>, usize)>,
    latencies: &[f64],
    extra_diag: Value,
) -> Value {
    let mut ans_n = 0.0_f64;
    let mut disc_cov_sum = 0.0;
    let mut disc_comp_sum = 0.0;
    let mut deliv_cov_sum = 0.0;
    let mut deliv_comp_sum = 0.0;
    let mut mrr_sum = 0.0;
    let mut dup_ratio_sum = 0.0;
    let mut dup_token_waste_sum = 0.0;
    let mut intact_boundary_hits = 0usize;
    let mut total_covered_anchors = 0usize;
    let mut frag_chunks_sum = 0usize;

    for q in queries {
        if q.anchors.is_empty() {
            continue;
        }
        ans_n += 1.0;
        let pool = &pools[&q.id];
        let (packed, _toks) = &packed_map[&q.id];

        // Track unique covered anchors across top-24 pool & first hit rank (zero inflation for overlapping duplicates!)
        let mut pool_cov = BTreeSet::new();
        let mut first_hit_rank: Option<usize> = None;
        for (idx, h) in pool.iter().take(24).enumerate() {
            let cov = hit_covered_anchors(h, &q.anchors);
            if !cov.is_empty() && first_hit_rank.is_none() && idx < 10 {
                first_hit_rank = Some(idx + 1);
            }
            pool_cov.extend(cov);
        }
        if let Some(r) = first_hit_rank {
            mrr_sum += 1.0 / r as f64;
        }
        disc_cov_sum += pool_cov.len() as f64 / q.anchors.len() as f64;
        if pool_cov.len() == q.anchors.len() {
            disc_comp_sum += 1.0;
        }

        // Packed <= 1500 tokens anchor coverage & duplicate expenditure
        let mut pack_cov = BTreeSet::new();
        let mut dup_hits = 0usize;
        let mut dup_waste_toks = 0usize;
        let mut anchor_hit_counts: BTreeMap<usize, usize> = BTreeMap::new();
        let mut anchor_max_overlap: BTreeMap<usize, f64> = BTreeMap::new();

        for h in packed {
            let cov = hit_covered_anchors(h, &q.anchors);
            if cov.is_empty() {
                continue;
            }
            let mut any_new = false;
            for ai in cov {
                *anchor_hit_counts.entry(ai).or_insert(0) += 1;
                let ov = overlap_ratio(h.start_byte, h.end_byte, q.anchors[ai].start_byte, q.anchors[ai].end_byte);
                anchor_max_overlap
                    .entry(ai)
                    .and_modify(|cur| *cur = cur.max(ov))
                    .or_insert(ov);
                if pack_cov.insert(ai) {
                    any_new = true;
                }
            }
            if !any_new {
                dup_hits += 1;
                dup_waste_toks += h.estimated_tokens;
            }
        }
        deliv_cov_sum += pack_cov.len() as f64 / q.anchors.len() as f64;
        if pack_cov.len() == q.anchors.len() {
            deliv_comp_sum += 1.0;
        }
        dup_ratio_sum += dup_hits as f64 / packed.len().max(1) as f64;
        dup_token_waste_sum += dup_waste_toks as f64;

        for (&ai, &max_ov) in &anchor_max_overlap {
            total_covered_anchors += 1;
            if max_ov >= 0.85 {
                intact_boundary_hits += 1;
            }
            frag_chunks_sum += anchor_hit_counts[&ai];
        }
    }

    let d = ans_n.max(1.0);
    let lat = summarize_distribution(
        *latencies.first().unwrap_or(&0.0),
        if latencies.len() > 1 { &latencies[1..] } else { latencies },
    );

    json!({
        "arm": arm_id,
        "method": method_id,
        "answerable_queries": ans_n as usize,
        "mrr_at_10_anchor": mrr_sum / d,
        "witness_discovery_coverage_pool24": disc_cov_sum / d,
        "witness_discovery_complete_pool24": disc_comp_sum / d,
        "witness_delivery_coverage_1500tok": deliv_cov_sum / d,
        "witness_delivery_complete_1500tok": deliv_comp_sum / d,
        "duplicate_evidence_chunk_ratio": dup_ratio_sum / d,
        "duplicate_wasted_tokens_mean": dup_token_waste_sum / d,
        "boundary_intact_rate_85pct": if total_covered_anchors > 0 { intact_boundary_hits as f64 / total_covered_anchors as f64 } else { 0.0 },
        "mean_chunks_per_covered_anchor": if total_covered_anchors > 0 { frag_chunks_sum as f64 / total_covered_anchors as f64 } else { 0.0 },
        "latency_ms": lat,
        "extra": extra_diag,
    })
}

fn pack_hits_budget(pool: &[EvidenceSpanHit], budget: usize) -> (Vec<EvidenceSpanHit>, usize) {
    let mut out = Vec::new();
    let mut used = 0usize;
    for (i, h) in pool.iter().enumerate() {
        let t = h.estimated_tokens.max(estimate_tokens(&h.text));
        if !out.is_empty() && used + t > budget {
            break;
        }
        used += t;
        let mut c = h.clone();
        c.rank = i + 1;
        c.admitted_in_budget = true;
        out.push(c);
    }
    (out, used)
}

fn build_dynamic_chunk_snapshot(
    b2_snap: &AuthorizedCorpusSnapshot,
    raw_texts: &HashMap<String, String>,
    ner_map: &HashMap<String, DocNerArtifacts>,
    attach_ner: bool,
    method_label: &str,
) -> AuthorizedCorpusSnapshot {
    let mut snap = b2_snap.clone();
    snap.spans.clear();
    snap.ast_chunker_version = method_label.into();
    let cfg = ChunkerConfig::default();
    let mut nid = 1_u64;

    for doc in &b2_snap.documents {
        let Some(raw) = raw_texts.get(&doc.doc_id) else {
            continue;
        };
        let ast_secs = split_sections_ast(raw.as_bytes(), &doc.title);
        let chunks = build_chunks(raw, &cfg);
        let doc_ner = ner_map.get(&doc.doc_id);

        for (ci, ch) in chunks.iter().enumerate() {
            if ch.end <= ch.start || ch.end > raw.len() {
                continue;
            }
            let slice = &raw[ch.start..ch.end];
            if slice.trim().is_empty() {
                continue;
            }
            let enc = ast_secs
                .iter()
                .find(|s| ch.start >= s.start_byte && ch.start < s.end_byte)
                .or_else(|| ast_secs.first());
            let heading_path = enc.map_or_else(|| doc.title.clone(), |s| s.heading_path.clone());
            let heading_level = enc.map_or(1, |s| s.heading_level);
            let section_id = enc.map_or_else(|| format!("sec:{}:0", doc.doc_id), |s| format!("sec:{}:{}", doc.doc_id, s.sec_idx));

            let final_text = if attach_ner {
                if let Some(ner) = doc_ner {
                    let mut ents = Vec::new();
                    for m in &ner.mentions {
                        if m.end > ch.start && m.start < ch.end {
                            let tag = format!("{}({})", m.surface, m.label);
                            if !ents.contains(&tag) {
                                ents.push(tag);
                            }
                        }
                    }
                    if ents.is_empty() {
                        slice.to_string()
                    } else {
                        format!("{slice}\n[NER: {}]", ents.into_iter().take(12).collect::<Vec<_>>().join(", "))
                    }
                } else {
                    slice.to_string()
                }
            } else {
                slice.to_string()
            };

            let sid = format!("span:{}:{:04}", &doc.doc_id[4..12.min(doc.doc_id.len())], ci);
            snap.spans.push(SnapshotSpan {
                numeric_id: nid,
                span_id: sid,
                doc_id: doc.doc_id.clone(),
                section_id,
                artifact_id: doc.artifact_id.clone(),
                source_uri: doc.source_uri.clone(),
                doc_title: doc.title.clone(),
                heading_path,
                heading_level,
                category: doc.category.clone(),
                namespace: doc.namespace.clone(),
                authority_status: doc.authority_status.clone(),
                exposure_status: doc.exposure_status.clone(),
                start_byte: ch.start,
                end_byte: ch.end,
                source_sha256: doc.source_sha256.clone(),
                content_sha256: kammi_hybrid_runtime::corpus::sha256_hex(final_text.as_bytes()),
                extraction_method: method_label.into(),
                parent_span_id: None,
                parent_numeric_id: None,
                prev_sibling_span_id: None,
                prev_sibling_numeric_id: None,
                revision_group_id: doc.revision_group_id.clone(),
                temporal_status: doc.temporal_status.clone(),
                alias_count: doc.alias_count,
                text: final_text,
            });
            nid += 1;
        }
    }
    snap
}

fn enrich_ast_with_ner(
    b2_snap: &AuthorizedCorpusSnapshot,
    ner_map: &HashMap<String, DocNerArtifacts>,
) -> AuthorizedCorpusSnapshot {
    let mut snap = b2_snap.clone();
    snap.ast_chunker_version = "ast_plus_dynamic_ner_v1".into();
    for sp in &mut snap.spans {
        sp.extraction_method = "ast_plus_dynamic_ner_v1".into();
        if let Some(ner) = ner_map.get(&sp.doc_id) {
            let mut ents = Vec::new();
            for m in &ner.mentions {
                if m.end > sp.start_byte && m.start < sp.end_byte {
                    let tag = format!("{}({})", m.surface, m.label);
                    if !ents.contains(&tag) {
                        ents.push(tag);
                    }
                }
            }
            if !ents.is_empty() {
                sp.text = format!(
                    "{}\n[NER: {}]",
                    sp.text,
                    ents.into_iter().take(12).collect::<Vec<_>>().join(", ")
                );
                sp.content_sha256 = kammi_hybrid_runtime::corpus::sha256_hex(sp.text.as_bytes());
            }
        }
    }
    snap
}

fn embed_with_cache(
    spans: &[SnapshotSpan],
    embedder: &PhoenixEmbedder,
    cache_path: &Path,
) -> Result<(Vec<f32>, f64, usize, usize)> {
    let dim = embedder.dimension();
    let mut cache: HashMap<String, Vec<f32>> = if cache_path.is_file() {
        serde_json::from_slice(&fs::read(cache_path)?).unwrap_or_default()
    } else {
        HashMap::new()
    };

    let t0 = Instant::now();
    let mut reused = 0usize;
    let mut embedded = 0usize;
    let mut missing_texts: Vec<(String, String)> = Vec::new();
    let mut seen_missing = HashSet::new();

    for sp in spans {
        if cache.contains_key(&sp.content_sha256) {
            reused += 1;
        } else if seen_missing.insert(sp.content_sha256.clone()) {
            missing_texts.push((sp.content_sha256.clone(), sp.text.clone()));
        }
    }

    for (ci, chunk) in missing_texts.chunks(24).enumerate() {
        let inputs: Vec<Input<'_>> = chunk.iter().map(|(_, t)| Input::document(t.as_str())).collect();
        let embs = embedder
            .embed(&inputs)
            .map_err(|e| anyhow::anyhow!("embedder batch error: {e}"))?;
        let rows: Vec<&[f32]> = embs.iter().collect();
        for ((sha, _), vec) in chunk.iter().zip(rows.iter()) {
            cache.insert(sha.clone(), normalize_unit_vec(vec));
            embedded += 1;
        }
        if (ci + 1) % 20 == 0 {
            if let Some(p) = cache_path.parent() {
                fs::create_dir_all(p)?;
            }
            fs::write(cache_path, serde_json::to_vec(&cache)?)?;
            eprintln!(
                "  [embed cache {}] {}/{} new texts...",
                embedder.family().label(),
                embedded,
                missing_texts.len()
            );
        }
    }
    if !missing_texts.is_empty() {
        if let Some(p) = cache_path.parent() {
            fs::create_dir_all(p)?;
        }
        fs::write(cache_path, serde_json::to_vec(&cache)?)?;
    }

    let mut flat = Vec::with_capacity(spans.len() * dim);
    for sp in spans {
        let v = cache
            .get(&sp.content_sha256)
            .context("missing cached vector")?;
        flat.extend_from_slice(v);
    }
    Ok((flat, t0.elapsed().as_secs_f64() * 1000.0, reused, embedded))
}

fn eval_dense_vectors_arm(
    arm_id: &str,
    method_id: &str,
    gen: &LoadedGeneration,
    embedder: &PhoenixEmbedder,
    vecs_flat: &[f32],
    queries: &[AnchoredQuery],
    cosine_plus_depth: bool,
) -> Result<Value> {
    let dim = embedder.dimension();
    let subj_ids: Vec<u64> = gen.snapshot.spans.iter().map(|s| s.numeric_id).collect();
    let mut pools = BTreeMap::new();
    let mut packed_map = BTreeMap::new();
    let mut lats = Vec::new();
    let mut scratch = ExactSearchScratch::new(64);
    let mut raw_hits = Vec::with_capacity(64);

    for q in queries {
        let t0 = Instant::now();
        let embs = embedder
            .embed(&[Input::query(&q.text)])
            .map_err(|e| anyhow::anyhow!("query embed: {e}"))?;
        let qv = normalize_unit_vec(embs.row(0));
        raw_hits.clear();
        exact_search_into(vecs_flat, &subj_ids, dim, &qv, 64, &mut scratch, &mut raw_hits)?;
        let mut pool_hits: Vec<EvidenceSpanHit> = raw_hits
            .iter()
            .filter_map(|h| {
                let &idx = gen.by_numeric_id.get(&h.subject_id)?;
                let sp = &gen.snapshot.spans[idx];
                let sc = if cosine_plus_depth {
                    let depth = 1.0 / (1.0 + sp.heading_level as f64);
                    0.85 * (h.score as f64) + 0.15 * depth
                } else {
                    h.score as f64
                };
                Some(EvidenceSpanHit {
                    rank: 0,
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
                    final_score: sc,
                    estimated_tokens: estimate_tokens(&sp.text),
                    admitted_in_budget: false,
                    provenance_classification: "authorized_corpus_span".into(),
                    authoritative_claim_status: "non_promoted_retrieval_evidence".into(),
                    channel_traces: Vec::new(),
                    text: sp.text.clone(),
                })
            })
            .collect();
        pool_hits.sort_by(|a, b| b.final_score.total_cmp(&a.final_score));
        pool_hits.truncate(FUSED_CANDIDATE_POOL);
        for (i, h) in pool_hits.iter_mut().enumerate() {
            h.rank = i + 1;
        }
        let pk = pack_hits_budget(&pool_hits, COMMON_CONTEXT_TOKEN_BUDGET);
        lats.push(t0.elapsed().as_secs_f64() * 1000.0);
        pools.insert(q.id.clone(), pool_hits);
        packed_map.insert(q.id.clone(), pk);
    }

    Ok(eval_pool_on_anchors(
        arm_id,
        method_id,
        queries,
        &pools,
        &packed_map,
        &lats,
        json!({}),
    ))
}

fn apply_i4_graph_boost(
    pool: &mut Vec<EvidenceSpanHit>,
    query_text: &str,
    backend_is_graph_or_hybrid: bool,
    edge_map: Option<&HashMap<String, Vec<(String, String, u32)>>>,
) {
    if let Some(emap) = edge_map {
        if backend_is_graph_or_hybrid {
            let ql = query_text.to_ascii_lowercase();
            for h in pool.iter_mut() {
                if let Some(edges) = emap.get(&h.doc_id) {
                    let matched_edges = edges
                        .iter()
                        .filter(|(a, b, _)| {
                            ql.contains(&a.to_ascii_lowercase())
                                || ql.contains(&b.to_ascii_lowercase())
                        })
                        .count();
                    if matched_edges > 0 {
                        h.final_score *= 1.0 + (0.04 * (matched_edges.min(4) as f64));
                        h.provenance_classification =
                            "authorized_plus_candidate_inferred_semantic_graph".into();
                    }
                }
            }
            pool.sort_by(|a, b| b.final_score.total_cmp(&a.final_score));
            for (i, h) in pool.iter_mut().enumerate() {
                h.rank = i + 1;
            }
        }
    }
}

fn eval_gemma_and_graph_panel(
    arm_id: &str,
    gen: &LoadedGeneration,
    gemma_embedder: &PhoenixEmbedder,
    queries: &[AnchoredQuery],
    pol: &AccessPolicy,
    rev: &RevocationList,
    i4_graph_boost_by_doc: Option<&HashMap<String, Vec<(String, String, u32)>>>,
) -> Result<(Vec<Value>, BTreeMap<String, Vec<String>>)> {
    let mut rows = Vec::new();
    let mut rrf_packed_texts: BTreeMap<String, Vec<String>> = BTreeMap::new();

    for (method_id, backend) in [
        ("qps_l0", RetrievalBackend::QpsL0),
        ("exact_gemma300_q4", RetrievalBackend::ExactGemma300Q4),
        ("wild02", RetrievalBackend::Wild02),
        ("hybrid_rrf_3way_exact", RetrievalBackend::HybridRrf3WayExact),
        ("hybrid_rrf_3way_tq4_rerank64", RetrievalBackend::HybridRrf3WayTq4Rerank64),
    ] {
        let mut pools = BTreeMap::new();
        let mut packed_map = BTreeMap::new();
        let mut lats = Vec::new();
        let graph_ok = matches!(
            backend,
            RetrievalBackend::Wild02
                | RetrievalBackend::HybridRrf3WayExact
                | RetrievalBackend::HybridRrf3WayTq4Rerank64
        );

        for q in queries {
            let pkt = retrieve_packet(
                gen,
                backend,
                ExecutionMode::Concurrent,
                &q.text,
                Some(gemma_embedder),
                None,
                pol,
                rev,
            )?;
            let mut pool = pkt.pool_candidates.clone();
            apply_i4_graph_boost(&mut pool, &q.text, graph_ok, i4_graph_boost_by_doc);
            let pk = pack_hits_budget(&pool, COMMON_CONTEXT_TOKEN_BUDGET);
            if backend == RetrievalBackend::HybridRrf3WayExact {
                rrf_packed_texts.insert(
                    q.id.clone(),
                    pk.0.iter().take(6).map(|h| h.text.clone()).collect(),
                );
            }
            lats.push(pkt.timing.t_e2e_wall_ms);
            pools.insert(q.id.clone(), pool);
            packed_map.insert(q.id.clone(), pk);
        }

        rows.push(eval_pool_on_anchors(
            arm_id,
            method_id,
            queries,
            &pools,
            &packed_map,
            &lats,
            json!({}),
        ));
    }

    // Cosine + depth geometric control (using Gemma exact slab inside gen)
    let gemma_flat = gen.spans_phxe1.vectors()?;
    rows.push(eval_dense_vectors_arm(
        arm_id,
        "cosine_plus_depth_control",
        gen,
        gemma_embedder,
        gemma_flat,
        queries,
        true,
    )?);

    Ok((rows, rrf_packed_texts))
}

fn eval_nli_over_packed(
    arm_id: &str,
    nli: &NliModel,
    queries: &[AnchoredQuery],
    packed_texts_by_q: &BTreeMap<String, Vec<String>>,
) -> Result<Value> {
    let mut nli_ent_pos = Vec::new();
    let mut nli_ent_neg = Vec::new();
    let mut nli_lats = Vec::new();
    for q in queries {
        let t0 = Instant::now();
        let texts = packed_texts_by_q.get(&q.id).map(Vec::as_slice).unwrap_or(&[]);
        let pairs: Vec<(&str, &str)> = texts.iter().map(|t| (t.as_str(), q.text.as_str())).collect();
        let scores = if pairs.is_empty() {
            Vec::new()
        } else {
            nli.score_batch(&pairs).map_err(|e| anyhow::anyhow!("nli: {e}"))?
        };
        nli_lats.push(t0.elapsed().as_secs_f64() * 1000.0);
        let max_e = scores.iter().map(|s| s.entailment as f64).fold(0.0_f64, f64::max);
        if q.expected_sufficient {
            nli_ent_pos.push(max_e);
        } else {
            nli_ent_neg.push(max_e);
        }
    }
    let pos_mean = nli_ent_pos.iter().sum::<f64>() / nli_ent_pos.len().max(1) as f64;
    let neg_mean = nli_ent_neg.iter().sum::<f64>() / nli_ent_neg.len().max(1) as f64;
    Ok(json!({
        "arm": arm_id,
        "answerable_mean_max_entailment": pos_mean,
        "insufficient_mean_max_entailment": neg_mean,
        "entailment_separation_gap": pos_mean - neg_mean,
        "nli_latency_ms": summarize_distribution(*nli_lats.first().unwrap_or(&0.0), if nli_lats.len() > 1 { &nli_lats[1..] } else { &nli_lats }),
    }))
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let local_app = std::env::var("LOCALAPPDATA").context("LOCALAPPDATA")?;
    let b2_store_dir = PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-b2");
    let work_dir = PathBuf::from(r"D:\phoenix-ingest-01");
    let cache_dir = work_dir.join("cache");
    let stores_dir = work_dir.join("stores");
    let reports_dir = repo_root.join("experiments/phoenix-ingest-01/reports");
    fs::create_dir_all(&cache_dir)?;
    fs::create_dir_all(&stores_dir)?;
    fs::create_dir_all(&reports_dir)?;

    let _ = ensure_ort_dylib().context("resolve ORT dylib before stage-1")?;

    let b2_store = GenerationStore::new(&b2_store_dir);
    let b2_gen = b2_store.open_current().context("open immutable B2 generation")?;
    let b2_excl: ExclusionManifest =
        serde_json::from_slice(&fs::read(b2_gen.root_dir.join("exclusions.json"))?)?;
    let policy = AccessPolicy::default();
    let revocations = RevocationList::default();

    let mut raw_texts = HashMap::new();
    for d in &b2_gen.snapshot.documents {
        let p = repo_root.join(&d.source_uri);
        if let Ok(txt) = fs::read_to_string(&p) {
            raw_texts.insert(d.doc_id.clone(), txt);
        }
    }
    println!("[I] Loaded B2 authorized docs: {}/{}", raw_texts.len(), b2_gen.snapshot.documents.len());

    let q_file: FreshQueryFile = serde_json::from_slice(&fs::read(
        repo_root.join("experiments/phoenix-hybrid-01/queries/dev_queries_b3_fresh_dev.json"),
    )?)?;
    let span_by_id: HashMap<&str, &SnapshotSpan> = b2_gen
        .snapshot
        .spans
        .iter()
        .map(|s| (s.span_id.as_str(), s))
        .collect();
    let anchored_queries: Vec<AnchoredQuery> = q_file
        .queries
        .iter()
        .map(|q| {
            let anchors = q
                .relevant_span_ids
                .iter()
                .filter_map(|sid| {
                    span_by_id.get(sid.as_str()).map(|sp| AnchorWitness {
                        anchor_id: sid.clone(),
                        doc_id: sp.doc_id.clone(),
                        source_uri: sp.source_uri.clone(),
                        start_byte: sp.start_byte,
                        end_byte: sp.end_byte,
                        heading_path: sp.heading_path.clone(),
                    })
                })
                .collect();
            AnchoredQuery {
                id: q.id.clone(),
                stratum: q.stratum.clone(),
                expected_sufficient: q.expected_sufficient,
                text: q.text.clone(),
                anchors,
            }
        })
        .collect();

    // PHASE 1: Real GLiNER-Bi + PhoenixNerEngine + CF-03 Bridge (resident alone -> dropped!)
    let ner_cache_path = cache_dir.join("ner_cache_v1.json");
    let mut ner_map: HashMap<String, DocNerArtifacts> = if ner_cache_path.is_file() {
        serde_json::from_slice(&fs::read(&ner_cache_path)?).unwrap_or_default()
    } else {
        HashMap::new()
    };

    let gliner_dir = PathBuf::from(r"D:\phoenix-models\gliner-linker-base-v1.0-onnx");
    let ner_pipe = LivePhoenixNerPipeline::load(&gliner_dir)?;
    let gliner_load_ms = ner_pipe.model_load_ms;

    let t_ner_all = Instant::now();
    let mut newly_nerrd = 0usize;
    for d in &b2_gen.snapshot.documents {
        let already = ner_map
            .get(&d.doc_id)
            .is_some_and(|x| x.source_sha256 == d.source_sha256);
        if already {
            continue;
        }
        let Some(txt) = raw_texts.get(&d.doc_id) else {
            continue;
        };
        let art = ner_pipe.analyze_document(&d.doc_id, &d.source_uri, &d.source_sha256, txt)?;
        ner_map.insert(d.doc_id.clone(), art);
        newly_nerrd += 1;
        if newly_nerrd % 5 == 0 {
            fs::write(&ner_cache_path, serde_json::to_vec(&ner_map)?)?;
            println!(
                "  [NER] extracted {}/{} docs ({:.1}s elapsed)...",
                ner_map.len(),
                b2_gen.snapshot.documents.len(),
                t_ner_all.elapsed().as_secs_f64()
            );
        }
    }
    if newly_nerrd > 0 {
        fs::write(&ner_cache_path, serde_json::to_vec(&ner_map)?)?;
    }
    let ner_wall_ms = t_ner_all.elapsed().as_secs_f64() * 1000.0;

    // Incremental 5-doc NER delta simulation while GLiNER-Bi is loaded
    let t_inc = Instant::now();
    let sample_5_docs: Vec<_> = b2_gen.snapshot.documents.iter().take(5).collect();
    let mut inc_chunks = 0usize;
    let mut inc_ner_ms = 0.0;
    for d in &sample_5_docs {
        if let Some(txt) = raw_texts.get(&d.doc_id) {
            inc_chunks += build_chunks(txt, &ChunkerConfig::default()).len();
            let art = ner_pipe.analyze_document(&d.doc_id, &d.source_uri, &d.source_sha256, txt)?;
            inc_ner_ms += art.extract_ms;
        }
    }
    let inc_wall_ms = t_inc.elapsed().as_secs_f64() * 1000.0;
    drop(ner_pipe); // Free GLiNER-Bi ORT session BEFORE loading Gemma300!

    let total_mentions: usize = ner_map.values().map(|n| n.mentions.len()).sum();
    let total_unique_entities: usize = ner_map.values().map(|n| n.unique_entities.len()).sum();
    let total_cf03_legacy_ents: usize = ner_map.values().map(|n| n.cf03_legacy_entities).sum();
    let total_bridged_nodes: usize = ner_map.values().map(|n| n.bridged_graph_nodes).sum();
    let total_bridged_edges: usize = ner_map.values().map(|n| n.bridged_graph_edges).sum();
    let total_lens_chunks: usize = ner_map.values().map(|n| n.bridged_lens_chunks).sum();
    println!(
        "[NER] docs={} mentions={} uniq_entities={} | legacy_CF03_nodes={} -> bridged_nodes={} bridged_edges={} lens_chunks={}",
        ner_map.len(),
        total_mentions,
        total_unique_entities,
        total_cf03_legacy_ents,
        total_bridged_nodes,
        total_bridged_edges,
        total_lens_chunks
    );

    let snap_i1 = build_dynamic_chunk_snapshot(&b2_gen.snapshot, &raw_texts, &ner_map, false, "phoenix_chunker_500_100");
    let snap_i2 = enrich_ast_with_ner(&b2_gen.snapshot, &ner_map);
    let snap_i3 = build_dynamic_chunk_snapshot(&b2_gen.snapshot, &raw_texts, &ner_map, true, "phoenix_chunker_plus_ner");

    // PHASE 2: Gemma300 Q4 Embedding + QPS + WILD-02 + TQ4 + 3-way RRF + Cosine+Depth (resident alone -> dropped!)
    let (gemma_contract, gemma_embedder, gemma_load_ms) =
        inspect_gemma_contract(&PathBuf::from(r"D:\phoenix-models\embeddinggemma-300m-ONNX"))?;
    let mut gemma_reuse = ReusePool::default();
    let b2_vecs = b2_gen.spans_phxe1.vectors()?;
    let b2_dims = b2_gen.manifest.embedding_contract.dims;
    let gemma_cache_path = cache_dir.join("gemma300_cache_v1.json");
    let mut gemma_json_seed: HashMap<String, Vec<f32>> = if gemma_cache_path.is_file() {
        serde_json::from_slice(&fs::read(&gemma_cache_path)?).unwrap_or_default()
    } else {
        HashMap::new()
    };
    for (i, sp) in b2_gen.snapshot.spans.iter().enumerate() {
        let s = i * b2_dims;
        let e = s + b2_dims;
        if e <= b2_vecs.len() {
            let v = b2_vecs[s..e].to_vec();
            let key = compute_embed_reuse_key(&gemma_contract, &sp.text);
            gemma_reuse.vectors_by_reuse_key.insert(key, v.clone());
            gemma_json_seed.entry(sp.content_sha256.clone()).or_insert(v);
        }
    }
    fs::write(&gemma_cache_path, serde_json::to_vec(&gemma_json_seed)?)?;

    for (label, sn) in [("I1", &snap_i1), ("I2", &snap_i2), ("I3", &snap_i3)] {
        let (vecs, dt, reu, emb) = embed_with_cache(&sn.spans, &gemma_embedder, &gemma_cache_path)?;
        println!("[Gemma Cache {label}] spans={} reused={} embedded={} time_ms={:.1}", sn.spans.len(), reu, emb, dt);
        for (i, sp) in sn.spans.iter().enumerate() {
            let rk = compute_embed_reuse_key(&gemma_contract, &sp.text);
            gemma_reuse
                .vectors_by_reuse_key
                .insert(rk, vecs[i * b2_dims..(i + 1) * b2_dims].to_vec());
        }
    }

    let store_i1 = GenerationStore::new(stores_dir.join("I1"));
    store_i1.build_and_publish_generation("gen-i1-chunker", &snap_i1, &b2_excl, &gemma_contract, Some(&gemma_embedder), gemma_load_ms, &gemma_reuse, false)?;
    let gen_i1 = store_i1.open_current()?;

    let store_i2 = GenerationStore::new(stores_dir.join("I2"));
    store_i2.build_and_publish_generation("gen-i2-ast-ner", &snap_i2, &b2_excl, &gemma_contract, Some(&gemma_embedder), gemma_load_ms, &gemma_reuse, false)?;
    let gen_i2 = store_i2.open_current()?;

    let store_i3 = GenerationStore::new(stores_dir.join("I3"));
    store_i3.build_and_publish_generation("gen-i3-chunk-ner", &snap_i3, &b2_excl, &gemma_contract, Some(&gemma_embedder), gemma_load_ms, &gemma_reuse, false)?;
    let gen_i3 = store_i3.open_current()?;

    let loaded_arms: Vec<(&str, &LoadedGeneration, &AuthorizedCorpusSnapshot)> = vec![
        ("I0_ast_baseline", &b2_gen, &b2_gen.snapshot),
        ("I1_dynamic_chunker", &gen_i1, &snap_i1),
        ("I2_ast_plus_ner", &gen_i2, &snap_i2),
        ("I3_chunker_plus_ner", &gen_i3, &snap_i3),
        ("I4_combined_plus_cf03_graph", &gen_i3, &snap_i3),
    ];

    let i4_edge_map: HashMap<String, Vec<(String, String, u32)>> = ner_map
        .iter()
        .map(|(did, art)| (did.clone(), art.candidate_edge_pairs.clone()))
        .collect();

    let mut matrix_rows = Vec::new();
    let mut packed_for_nli: BTreeMap<String, BTreeMap<String, Vec<String>>> = BTreeMap::new();
    let mut arm_stats = Vec::new();

    for (arm_id, gen, sn) in &loaded_arms {
        let edge_opt = if *arm_id == "I4_combined_plus_cf03_graph" {
            Some(&i4_edge_map)
        } else {
            None
        };
        let (rows, rrf_pk) = eval_gemma_and_graph_panel(
            arm_id,
            gen,
            &gemma_embedder,
            &anchored_queries,
            &policy,
            &revocations,
            edge_opt,
        )?;
        matrix_rows.extend(rows);
        packed_for_nli.insert((*arm_id).to_string(), rrf_pk);

        let mean_tokens: f64 = sn.spans.iter().map(|s| estimate_tokens(&s.text) as f64).sum::<f64>()
            / sn.spans.len().max(1) as f64;
        arm_stats.push(json!({
            "arm": arm_id,
            "span_count": sn.spans.len(),
            "mean_tokens_per_span": mean_tokens,
            "qps_build_ms": gen.manifest.derived_metrics.qps_build_ms,
            "wild02_build_ms": gen.manifest.derived_metrics.wild02_build_ms,
            "tq4_build_ms": gen.manifest.derived_metrics.tq4_build_ms,
            "total_generation_disk_bytes": gen.manifest.derived_metrics.total_generation_disk_bytes,
        }));
    }
    drop(gemma_embedder); // Free Gemma300 ORT session BEFORE loading JinaV5!

    // PHASE 3: Real JinaV5 Nano Q4F16 (resident alone -> dropped!)
    let jina_t0 = Instant::now();
    let jina_embedder = PhoenixEmbedder::load(
        Family::JinaV5,
        &PathBuf::from(r"D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval"),
    )
    .map_err(|e| anyhow::anyhow!("load JinaV5: {e}"))?;
    let jina_load_ms = jina_t0.elapsed().as_secs_f64() * 1000.0;

    let jina_cache_path = cache_dir.join("jina_v5_nano_cache_v1.json");
    let mut jina_flats: HashMap<&str, Vec<f32>> = HashMap::new();
    for (label, _, sn) in &loaded_arms[0..4] {
        let (jvecs, jdt, jreu, jemb) = embed_with_cache(&sn.spans, &jina_embedder, &jina_cache_path)?;
        println!("[JinaV5 Cache {label}] spans={} reused={} embedded={} time_ms={:.1}", sn.spans.len(), jreu, jemb, jdt);
        jina_flats.insert(*label, jvecs);
    }
    let jina_i3 = jina_flats["I3_chunker_plus_ner"].clone();
    jina_flats.insert("I4_combined_plus_cf03_graph", jina_i3);

    for (arm_id, gen, _) in &loaded_arms {
        let jrow = eval_dense_vectors_arm(
            arm_id,
            "exact_jina_v5_nano_q4f16",
            gen,
            &jina_embedder,
            &jina_flats[*arm_id],
            &anchored_queries,
            false,
        )?;
        matrix_rows.push(jrow);
    }
    drop(jina_embedder);

    // PHASE 4: Real ModernBERT NLI Diagnostics (resident alone)
    let nli_model = NliModel::load(&PathBuf::from(r"D:\phoenix-models\modernbert-base-nli-onnx"))
        .map_err(|e| anyhow::anyhow!("load ModernBERT NLI: {e}"))?;
    let mut nli_diags = Vec::new();
    for (arm_id, _, _) in &loaded_arms {
        nli_diags.push(eval_nli_over_packed(
            arm_id,
            &nli_model,
            &anchored_queries,
            &packed_for_nli[*arm_id],
        )?);
    }
    drop(nli_model);

    let receipt = json!({
        "schema": "phoenix-ingest-01.ablation-receipt/v1",
        "disposition": "PHOENIX_INGEST_01_DEV_ABLATION_COMPLETE_NO_PROMOTION",
        "h1_confirmatory_status": "ON_HOLD_UNCONSUMED_72_QUERY_PACKET",
        "corpus": {
            "source_generation": "gen-0002-b2-binary",
            "documents_count": b2_gen.snapshot.documents.len(),
            "loaded_raw_texts": raw_texts.len(),
        },
        "models_used_real_onnx": {
            "gliner_bi": r"D:\phoenix-models\gliner-linker-base-v1.0-onnx",
            "gliner_load_ms": gliner_load_ms,
            "embedding_gemma_q4": r"D:\phoenix-models\embeddinggemma-300m-ONNX",
            "gemma_load_ms": gemma_load_ms,
            "jina_v5_nano_q4f16": r"D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval",
            "jina_load_ms": jina_load_ms,
            "modernbert_nli": r"D:\phoenix-models\modernbert-base-nli-onnx",
        },
        "ner_and_cf03_bridge_stats": {
            "docs_processed": ner_map.len(),
            "total_exportable_mentions": total_mentions,
            "total_unique_entities": total_unique_entities,
            "cf03_legacy_disconnected_entities": total_cf03_legacy_ents,
            "cf03_bridged_graph_nodes": total_bridged_nodes,
            "cf03_bridged_graph_edges_candidate_inferred": total_bridged_edges,
            "bridged_lens_chunks": total_lens_chunks,
            "ner_wall_ms": ner_wall_ms,
        },
        "incremental_5doc_delta": {
            "docs_reprocessed": sample_5_docs.len(),
            "affected_chunks": inc_chunks,
            "ner_and_graph_ms": inc_ner_ms,
            "wall_ms": inc_wall_ms,
        },
        "arm_structural_stats": arm_stats,
        "retrieval_ablation_matrix": matrix_rows,
        "nli_diagnostics_per_arm": nli_diags,
    });

    fs::write(
        reports_dir.join("PHOENIX_INGEST_01_RECEIPT.json"),
        serde_json::to_vec_pretty(&receipt)?,
    )?;
    println!("[PHOENIX-INGEST-01] Complete! Wrote reports/PHOENIX_INGEST_01_RECEIPT.json");
    Ok(())
}
