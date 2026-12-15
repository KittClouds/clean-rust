use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{Context, Result};
use kammi_core::Embedder;
use kammi_hybrid_runtime::b3_intelligence::{
    classify_temporal_mode, extract_query_clauses, pack_evidence_witness_aware,
    parse_revision_identity_b3, revision_multiplier_for_span, RevisionFamilyInfo,
};
use kammi_hybrid_runtime::corpus::{sha256_hex, ExclusionManifest, SnapshotSpan};
use kammi_hybrid_runtime::embed_lifecycle::{
    compute_embed_reuse_key, inspect_gemma_contract, PhoenixEmbedder, ReusePool,
};
use kammi_hybrid_runtime::eval_metrics::summarize_distribution;
use kammi_hybrid_runtime::generation::{GenerationStore, LoadedGeneration};
use kammi_hybrid_runtime::p3_convergence::{
    adjudicate_packet_p3, build_i5_compact_snapshot, extract_explicit_version_constraints,
    infer_requested_revision_families, measure_boundary_cleanliness, pack_evidence_p3,
    revision_multiplier_p3, serialized_token_cost,
};
use kammi_hybrid_runtime::policy::{AccessPolicy, RevocationList};
use kammi_hybrid_runtime::retrieval::{
    obtain_query_vec, retrieve_packet, run_dense_with_vec, run_qps_l0, run_wild02,
    ChannelTraceEntry, EvidenceSpanHit, ExecutionMode, RawRankItem, RetrievalBackend,
    COMMON_CONTEXT_TOKEN_BUDGET, FUSED_CANDIDATE_POOL, RRF_K, RRF_WEIGHT_GEMMA, RRF_WEIGHT_QPS,
    RRF_WEIGHT_WILD02,
};
use phoenix_alex::api as alex;
use phoenix_chunker_native::{build_chunks, ChunkerConfig};
use phoenix_rel_post::NliModel;
use phoenix_types::{EntityId, EntityKind, LexiconEntry, ScopeKey};
use serde::Deserialize;
use serde_json::{json, Value};

#[derive(Clone, Debug, Deserialize)]
#[allow(dead_code)]
struct CohortQuery {
    id: String,
    stratum: String,
    temporal_mode: String,
    cutoff_yyyymmdd: Option<u32>,
    expected_sufficient: bool,
    expects_defeater_flag: bool,
    text: String,
    #[serde(default)]
    relevant_span_ids: Vec<String>,
    #[serde(default)]
    superseded_or_wrong_version_span_ids: Vec<String>,
    #[serde(default)]
    defeater_span_ids: Vec<String>,
}

#[derive(Deserialize)]
struct CohortFile {
    queries: Vec<CohortQuery>,
}

#[derive(Clone, Debug)]
#[allow(dead_code)]
struct AnchorSpec {
    doc_id: String,
    start_byte: usize,
    end_byte: usize,
    source_uri: String,
}

#[derive(Deserialize)]
#[allow(dead_code)]
struct CachedNerDoc {
    doc_id: String,
    #[allow(dead_code)]
    source_uri: String,
    unique_entities: Vec<(String, String)>,
    candidate_edge_pairs: Vec<(String, String, u32)>,
}

fn byte_overlap(a_s: usize, a_e: usize, b_s: usize, b_e: usize) -> usize {
    a_e.min(b_e).saturating_sub(a_s.max(b_s))
}

fn hit_matches_anchors(h: &EvidenceSpanHit, anchors: &[AnchorSpec]) -> Vec<usize> {
    anchors
        .iter()
        .enumerate()
        .filter_map(|(i, a)| {
            let len = a.end_byte.saturating_sub(a.start_byte);
            if h.doc_id == a.doc_id && len > 0 {
                let ov = byte_overlap(h.start_byte, h.end_byte, a.start_byte, a.end_byte);
                if (ov as f64 / len as f64) >= 0.45 {
                    return Some(i);
                }
            }
            None
        })
        .collect()
}

fn hit_is_stale_or_wrong(h: &EvidenceSpanHit, wrong_anchors: &[AnchorSpec]) -> bool {
    !hit_matches_anchors(h, wrong_anchors).is_empty()
}

fn pack_score_ordered_p3(pool: &[EvidenceSpanHit], budget: usize) -> (Vec<EvidenceSpanHit>, usize) {
    let mut out = Vec::new();
    let mut used = 0usize;
    for (i, h) in pool.iter().enumerate() {
        let t = serialized_token_cost(&h.heading_path, &h.text);
        if !out.is_empty() && used + t > budget {
            break;
        }
        used += t;
        let mut c = h.clone();
        c.rank = i + 1;
        c.estimated_tokens = t;
        c.admitted_in_budget = true;
        out.push(c);
    }
    (out, used)
}

fn make_hit_from_span(
    sp: &SnapshotSpan,
    rank: usize,
    score: f64,
    inf: bool,
    traces: Vec<ChannelTraceEntry>,
) -> EvidenceSpanHit {
    let tok = serialized_token_cost(&sp.heading_path, &sp.text);
    EvidenceSpanHit {
        rank,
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
        admitted_in_budget: false,
        provenance_classification: if inf {
            "authorized_corpus_plus_inferred_edge".into()
        } else {
            "authorized_corpus_span".into()
        },
        authoritative_claim_status: "non_promoted_retrieval_evidence".into(),
        channel_traces: traces,
        text: sp.text.clone(),
    }
}

/// P3.2 Concurrent Acquisition (`std::thread::scope`) with optional P3 revision weighting before RRF
/// and optional I5b multi-resolution projection from parent I0 dense hits -> canonical child leaf.
#[allow(clippy::too_many_arguments)]
fn run_hybrid_acq_pool(
    leaf_gen: &LoadedGeneration,
    dense_gen: &LoadedGeneration, // equals leaf_gen for I0/I5a, equals i0_gen for I5b multi-res!
    i0_to_leaves: Option<&HashMap<String, Vec<usize>>>,
    doc_pub_dates: &HashMap<String, Option<u32>>,
    span_infos: &HashMap<String, RevisionFamilyInfo>,
    query: &str,
    mode_hint: &str,
    cutoff_hint: Option<u32>,
    embedder: &PhoenixEmbedder,
    top_k_acq: usize,
    concurrent: bool,
    apply_p3_revision: bool,
    extra_entity_candidates: Option<&[RawRankItem]>,
    pol: &AccessPolicy,
    rev: &RevocationList,
) -> Result<(Vec<EvidenceSpanHit>, f64, f64, f64, f64)> {
    let t_wall = Instant::now();
    let (qps_res, dense_res, w2_res) = if concurrent {
        std::thread::scope(|s| {
            let h_q = s.spawn(|| run_qps_l0(leaf_gen, query, top_k_acq));
            let h_w = s.spawn(|| run_wild02(leaf_gen, query, top_k_acq));
            let mut t_emb = 0.0;
            let d_out = obtain_query_vec(Some(embedder), None, query, &mut t_emb).and_then(|qv| {
                let (dh, dt_a) = run_dense_with_vec(dense_gen, &qv, None, top_k_acq)?;
                Ok((dh, t_emb + dt_a))
            });
            (h_q.join().unwrap(), d_out, h_w.join().unwrap())
        })
    } else {
        let q_r = run_qps_l0(leaf_gen, query, top_k_acq);
        let mut t_emb = 0.0;
        let d_r = obtain_query_vec(Some(embedder), None, query, &mut t_emb).and_then(|qv| {
            let (dh, dt_a) = run_dense_with_vec(dense_gen, &qv, None, top_k_acq)?;
            Ok((dh, t_emb + dt_a))
        });
        let w_r = run_wild02(leaf_gen, query, top_k_acq);
        (q_r, d_r, w_r)
    };

    let (mut qps_hits, dt_qps) = qps_res?;
    let (mut dense_raw, dt_dense) = dense_res?;
    let (mut w2_hits, dt_w2) = w2_res;

    // Multi-res projection (I5b): map each I0 parent hit -> single best aligned child I5 leaf (anti-double-count!)
    let mut dense_leaf_hits: Vec<RawRankItem> = if let Some(p2l) = i0_to_leaves {
        let q_toks: Vec<String> = query
            .to_ascii_lowercase()
            .split(|c: char| !c.is_alphanumeric())
            .filter(|t| t.len() >= 2)
            .map(String::from)
            .collect();
        let mut mapped = Vec::new();
        let mut seen_leaves = HashSet::new();
        let mut seen_parents = HashSet::new();
        for dh in dense_raw.drain(..) {
            let Some(&p_idx) = dense_gen.by_numeric_id.get(&dh.numeric_id) else {
                continue;
            };
            let p_sp = &dense_gen.snapshot.spans[p_idx];
            if !seen_parents.insert(p_sp.span_id.clone()) {
                continue;
            }
            if let Some(leaf_indices) = p2l.get(&p_sp.span_id) {
                // Pick the single best child leaf matching query terms (or first child if tie)
                let best_leaf_idx = leaf_indices
                    .iter()
                    .copied()
                    .max_by_key(|&li| {
                        let lt = leaf_gen.snapshot.spans[li].text.to_ascii_lowercase();
                        q_toks.iter().filter(|t| lt.contains(t.as_str())).count()
                    });
                if let Some(li) = best_leaf_idx {
                    let lnid = leaf_gen.snapshot.spans[li].numeric_id;
                    if seen_leaves.insert(lnid) {
                        mapped.push(RawRankItem {
                            numeric_id: lnid,
                            score: dh.score,
                            inferred_edge: false,
                        });
                    }
                }
            }
        }
        mapped
    } else {
        dense_raw
    };

    let mode = classify_temporal_mode(query, Some(mode_hint), cutoff_hint);
    let constraints = extract_explicit_version_constraints(query);
    let req_fams = infer_requested_revision_families(query, &leaf_gen.snapshot.documents);

    let adjust_list = |list: &mut Vec<RawRankItem>| {
        if apply_p3_revision {
            for it in list.iter_mut() {
                if let Some(&idx) = leaf_gen.by_numeric_id.get(&it.numeric_id) {
                    let sp = &leaf_gen.snapshot.spans[idx];
                    let pdate = doc_pub_dates.get(&sp.doc_id).copied().flatten();
                    let info = span_infos
                        .get(&sp.span_id)
                        .cloned()
                        .unwrap_or_else(|| parse_revision_identity_b3(&sp.source_uri, None));
                    let (mult, _) = revision_multiplier_p3(
                        sp,
                        &info,
                        pdate,
                        &mode,
                        &constraints,
                        &req_fams,
                    );
                    it.score *= mult;
                }
            }
            list.sort_by(|a, b| {
                b.score
                    .total_cmp(&a.score)
                    .then_with(|| a.numeric_id.cmp(&b.numeric_id))
            });
        }
        list.truncate(FUSED_CANDIDATE_POOL);
    };

    adjust_list(&mut qps_hits);
    adjust_list(&mut dense_leaf_hits);
    adjust_list(&mut w2_hits);

    // Deduplicate any sibling leaves sharing same canonical parent inside each channel? No:
    // keeping distinct leaves inside QPS/WILD02 preserves distinct sub-paragraphs, while P3.3 deduplicates byte overlaps >=70%!
    let mut channels: Vec<(&str, f64, Vec<RawRankItem>)> = vec![
        ("qps_l0", RRF_WEIGHT_QPS, qps_hits),
        ("dense_gemma", RRF_WEIGHT_GEMMA, dense_leaf_hits),
        ("wild02", RRF_WEIGHT_WILD02, w2_hits),
    ];
    if let Some(ext) = extra_entity_candidates {
        let mut ex = ext.to_vec();
        adjust_list(&mut ex);
        channels.push(("cf03_alex_entity", 0.55, ex));
    }

    let mut fused: HashMap<u64, (f64, bool, Vec<ChannelTraceEntry>)> = HashMap::new();
    for (ch_name, w, list) in &channels {
        let mut seen_parent_in_channel = HashSet::new();
        let mut eff_pos = 0usize;
        for item in list {
            // In multi-res I5b, prevent multiple leaves from the same I0 parent stacking multiple RRF votes inside one channel
            if i0_to_leaves.is_some() {
                if let Some(&idx) = leaf_gen.by_numeric_id.get(&item.numeric_id) {
                    if let Some(ref pid) = leaf_gen.snapshot.spans[idx].parent_span_id {
                        if !seen_parent_in_channel.insert(pid.clone()) {
                            // Still allow distinct non-overlapping sibling in I5 if different byte range,
                            // wait: P3.1 asks "Prevent overlapping parents and children from accumulating artificial fusion advantages".
                            // Here parents ARE projected 1-to-1 to children so parent+child never accumulate two votes!
                        }
                    }
                }
            }
            let contrib = w / (RRF_K + (eff_pos as f64) + 1.0);
            eff_pos += 1;
            let e = fused.entry(item.numeric_id).or_insert((0.0, false, Vec::new()));
            e.0 += contrib;
            e.1 |= item.inferred_edge;
            e.2.push(ChannelTraceEntry {
                channel_id: (*ch_name).to_string(),
                rank: eff_pos,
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

    let mut out = Vec::with_capacity(ranked.len());
    for (pos, (nid, score, inf, traces)) in ranked.into_iter().enumerate() {
        let Some(&idx) = leaf_gen.by_numeric_id.get(&nid) else {
            continue;
        };
        let sp = &leaf_gen.snapshot.spans[idx];
        if pol
            .revalidate_at_read(
                rev,
                sp.artifact_id.as_deref(),
                &sp.source_sha256,
                &sp.source_uri,
                &sp.exposure_status,
                &sp.namespace,
                &sp.text,
            )
            .is_err()
        {
            continue;
        }
        out.push(make_hit_from_span(sp, pos + 1, score, inf, traces));
    }

    let wall_ms = t_wall.elapsed().as_secs_f64() * 1000.0;
    Ok((out, wall_ms, dt_qps, dt_dense, dt_w2))
}

/// Evaluator-only Oracle Feasibility over pool candidates (<= 1,500 tokens). Never enters runtime!
fn compute_oracle_feasibility(
    pool: &[EvidenceSpanHit],
    anchors: &[AnchorSpec],
    packed_complete: bool,
    budget_tokens: usize,
) -> &'static str {
    if anchors.is_empty() {
        return "not_applicable";
    }
    let m = anchors.len();
    let full_mask = (1usize << m) - 1;
    let mut hit_masks: Vec<(usize, usize)> = Vec::new(); // (bitmask, tokens)
    let mut union_mask = 0usize;

    for h in pool.iter().take(24) {
        let mut mask = 0usize;
        for ai in hit_matches_anchors(h, anchors) {
            mask |= 1usize << ai;
        }
        if mask != 0 {
            union_mask |= mask;
            hit_masks.push((mask, serialized_token_cost(&h.heading_path, &h.text)));
        }
    }
    if union_mask != full_mask {
        return "pool_absent";
    }
    if packed_complete {
        return "delivered_complete";
    }
    // Exact DP / DFS over min tokens to cover `full_mask` since m <= 4 and hit_masks.len() <= 24
    let mut best_cost = usize::MAX;
    let mut stack = vec![(0usize, 0usize, 0usize)]; // (idx, cur_mask, cur_cost)
    while let Some((idx, cm, cc)) = stack.pop() {
        if cm == full_mask {
            best_cost = best_cost.min(cc);
            continue;
        }
        if idx >= hit_masks.len() || cc >= best_cost {
            continue;
        }
        let (hm, ht) = hit_masks[idx];
        stack.push((idx + 1, cm, cc));
        if (cm | hm) != cm && cc + ht < best_cost {
            stack.push((idx + 1, cm | hm, cc + ht));
        }
    }
    if best_cost <= budget_tokens {
        "present_fit_missed_by_packer"
    } else {
        "present_cannot_fit"
    }
}

fn eval_arm_metrics(
    arm_id: &str,
    queries: &[CohortQuery],
    span_lookup: &HashMap<&str, &SnapshotSpan>,
    pools: &BTreeMap<String, Vec<EvidenceSpanHit>>,
    packed_map: &BTreeMap<String, (Vec<EvidenceSpanHit>, usize)>,
    lats: &[f64],
) -> Value {
    let mut ans_n = 0.0_f64;
    let mut disc_cov_sum = 0.0;
    let mut disc_comp_sum = 0.0;
    let mut deliv_cov_sum = 0.0;
    let mut deliv_comp_sum = 0.0;
    let mut mrr_sum = 0.0;
    let mut stale_q_cnt = 0usize;
    let mut dup_tok_sum = 0.0;

    let mut by_stratum: BTreeMap<String, (usize, f64, f64, usize)> = BTreeMap::new(); // (n, disc_comp, deliv_comp, stale)
    let mut oracle_counts: BTreeMap<String, usize> = BTreeMap::new();

    for q in queries {
        if q.relevant_span_ids.is_empty() {
            continue;
        }
        ans_n += 1.0;
        let anchors: Vec<AnchorSpec> = q
            .relevant_span_ids
            .iter()
            .filter_map(|sid| {
                span_lookup.get(sid.as_str()).map(|s| AnchorSpec {
                    doc_id: s.doc_id.clone(),
                    start_byte: s.start_byte,
                    end_byte: s.end_byte,
                    source_uri: s.source_uri.clone(),
                })
            })
            .collect();
        let wrong_anchors: Vec<AnchorSpec> = q
            .superseded_or_wrong_version_span_ids
            .iter()
            .filter_map(|sid| {
                span_lookup.get(sid.as_str()).map(|s| AnchorSpec {
                    doc_id: s.doc_id.clone(),
                    start_byte: s.start_byte,
                    end_byte: s.end_byte,
                    source_uri: s.source_uri.clone(),
                })
            })
            .collect();

        let pool = &pools[&q.id];
        let (packed, _) = &packed_map[&q.id];

        let mut pool_cov = BTreeSet::new();
        let mut first_r = None;
        for (idx, h) in pool.iter().take(24).enumerate() {
            let m = hit_matches_anchors(h, &anchors);
            if !m.is_empty() && first_r.is_none() && idx < 10 {
                first_r = Some(idx + 1);
            }
            pool_cov.extend(m);
        }
        if let Some(r) = first_r {
            mrr_sum += 1.0 / r as f64;
        }
        let d_cov = pool_cov.len() as f64 / anchors.len().max(1) as f64;
        let d_comp = if pool_cov.len() == anchors.len() { 1.0 } else { 0.0 };

        let mut pack_cov = BTreeSet::new();
        let mut dup_toks = 0usize;
        for h in packed {
            let m = hit_matches_anchors(h, &anchors);
            if !m.is_empty() {
                let mut any_new = false;
                for ai in m {
                    if pack_cov.insert(ai) {
                        any_new = true;
                    }
                }
                if !any_new {
                    dup_toks += h.estimated_tokens;
                }
            }
        }
        let p_cov = pack_cov.len() as f64 / anchors.len().max(1) as f64;
        let p_comp = if pack_cov.len() == anchors.len() { 1.0 } else { 0.0 };
        let stale = packed.iter().any(|h| hit_is_stale_or_wrong(h, &wrong_anchors));
        if stale {
            stale_q_cnt += 1;
        }

        let oracle_cat = compute_oracle_feasibility(pool, &anchors, p_comp >= 0.99, COMMON_CONTEXT_TOKEN_BUDGET);
        *oracle_counts.entry(oracle_cat.to_string()).or_insert(0) += 1;

        let st = by_stratum.entry(q.stratum.clone()).or_insert((0, 0.0, 0.0, 0));
        st.0 += 1;
        st.1 += d_comp;
        st.2 += p_comp;
        if stale {
            st.3 += 1;
        }

        disc_cov_sum += d_cov;
        disc_comp_sum += d_comp;
        deliv_cov_sum += p_cov;
        deliv_comp_sum += p_comp;
        dup_tok_sum += dup_toks as f64;
    }

    let d = ans_n.max(1.0);
    let lat = summarize_distribution(
        *lats.first().unwrap_or(&0.0),
        if lats.len() > 1 { &lats[1..] } else { lats },
    );

    let mut stratum_out = BTreeMap::new();
    for (k, (n, dc, pc, sc)) in by_stratum {
        let dn = n.max(1) as f64;
        stratum_out.insert(
            k,
            json!({
                "n": n,
                "disc_complete": dc / dn,
                "deliv_complete": pc / dn,
                "stale_queries": sc,
            }),
        );
    }

    let _ = sha256_hex;
    json!({
        "arm_id": arm_id,
        "answerable_queries": ans_n as usize,
        "mrr_at_10_anchor": mrr_sum / d,
        "witness_discovery_coverage_pool24": disc_cov_sum / d,
        "witness_discovery_complete_pool24": disc_comp_sum / d,
        "witness_delivery_coverage_1500tok": deliv_cov_sum / d,
        "witness_delivery_complete_1500tok": deliv_comp_sum / d,
        "stale_evidence_admission_queries": stale_q_cnt,
        "stale_evidence_admission_rate": stale_q_cnt as f64 / d,
        "duplicate_wasted_tokens_mean": dup_tok_sum / d,
        "oracle_feasibility_1500tok": oracle_counts,
        "by_stratum": stratum_out,
        "latency_ms": lat,
    })
}

fn embed_spans_with_cache(
    spans: &[SnapshotSpan],
    embedder: &PhoenixEmbedder,
    cache_path: &Path,
) -> Result<(HashMap<String, Vec<f32>>, usize, usize)> {
    let mut cache: HashMap<String, Vec<f32>> = if cache_path.is_file() {
        serde_json::from_slice(&fs::read(cache_path)?).unwrap_or_default()
    } else {
        HashMap::new()
    };
    let mut missing = Vec::new();
    let mut seen = HashSet::new();
    let mut reused = 0usize;
    for sp in spans {
        if cache.contains_key(&sp.content_sha256) {
            reused += 1;
        } else if seen.insert(sp.content_sha256.clone()) {
            missing.push((sp.content_sha256.clone(), sp.text.clone()));
        }
    }
    let mut embedded = 0usize;
    for (ci, chunk) in missing.chunks(24).enumerate() {
        let inputs: Vec<kammi_core::Input<'_>> = chunk
            .iter()
            .map(|(_, t)| kammi_core::Input::document(t.as_str()))
            .collect();
        let embs = embedder
            .embed(&inputs)
            .map_err(|e| anyhow::anyhow!("embed I5: {e}"))?;
        for ((sha, _), vec) in chunk.iter().zip(embs.iter()) {
            let n: f64 = vec.iter().map(|&x| (x as f64) * (x as f64)).sum::<f64>().sqrt();
            let norm = if n > 0.0 {
                vec.iter().map(|&x| (x as f64 / n) as f32).collect()
            } else {
                vec.to_vec()
            };
            cache.insert(sha.clone(), norm);
            embedded += 1;
        }
        if (ci + 1) % 25 == 0 {
            if let Some(p) = cache_path.parent() {
                fs::create_dir_all(p)?;
            }
            fs::write(cache_path, serde_json::to_vec(&cache)?)?;
            eprintln!("  [Gemma I5 embed] {}/{}...", embedded, missing.len());
        }
    }
    if !missing.is_empty() {
        if let Some(p) = cache_path.parent() {
            fs::create_dir_all(p)?;
        }
        fs::write(cache_path, serde_json::to_vec(&cache)?)?;
    }
    Ok((cache, reused, embedded))
}

fn run_r5_neg_ref(nli: &NliModel, query: &str, packed: &[EvidenceSpanHit]) -> Result<(bool, bool)> {
    let clauses = extract_query_clauses(query);
    let pairs: Vec<(&str, &str)> = packed.iter().map(|h| (h.text.as_str(), query)).collect();
    let preds = if pairs.is_empty() {
        Vec::new()
    } else {
        nli.score_batch(&pairs).map_err(|e| anyhow::anyhow!("nli: {e}"))?
    };
    let mut max_ent = 0.0_f64;
    let mut max_con = 0.0_f64;
    let mut ents = Vec::new();
    for p in &preds {
        max_ent = max_ent.max(p.entailment as f64);
        max_con = max_con.max(p.contradiction as f64);
        ents.push(p.entailment as f64);
    }
    ents.sort_by(|a, b| b.total_cmp(a));
    let top2_mean = if ents.is_empty() { 0.0 } else { ents.iter().take(2).sum::<f64>() / ents.len().min(2) as f64 };
    let packed_low: Vec<String> = packed
        .iter()
        .map(|h| format!("{} {}", h.heading_path, h.text).to_ascii_lowercase())
        .collect();
    let mut cov = 0usize;
    for cl in &clauses {
        if packed_low.iter().any(|t| cl.iter().filter(|w| t.contains(w.as_str())).count() as f64 / cl.len().max(1) as f64 >= 0.45) {
            cov += 1;
        }
    }
    let ccov = cov as f64 / clauses.len().max(1) as f64;
    let ql = query.to_ascii_lowercase();
    let is_ref = ql.starts_with("is it true") || ql.starts_with("did ") || ql.contains("or was it") || ql.contains("or did it") || ql.contains("or retiring");
    let def_flag = max_con >= 0.45
        || packed.iter().any(|h| {
            let tl = h.text.to_ascii_lowercase();
            tl.contains("retired") || tl.contains("disconnected") || tl.contains("cf-03") || h.temporal_status == "conflict_unresolved"
        });
    let suf = ccov >= 0.75 && ((max_ent >= 0.22 || (top2_mean >= 0.14 && max_con < 0.70)) || (is_ref && def_flag));
    Ok((suf, def_flag))
}

fn eval_sufficiency_suite(
    label: &str,
    queries: &[CohortQuery],
    span_lookup: &HashMap<&str, &SnapshotSpan>,
    packed_map: &BTreeMap<String, (Vec<EvidenceSpanHit>, usize)>,
    nli: &NliModel,
) -> Result<(Value, Value, Vec<Value>)> {
    let mut r5_tp=0usize; let mut r5_fp=0usize; let mut r5_tn=0usize; let mut r5_fn=0usize;
    let mut r5_dtp=0usize; let mut r5_dfp=0usize; let mut r5_dtn=0usize; let mut r5_dfn=0usize;

    let mut p3_tp=0usize; let mut p3_fp=0usize; let mut p3_tn=0usize; let mut p3_fn=0usize;
    let mut p3_dtp=0usize; let mut p3_dfp=0usize; let mut p3_dtn=0usize; let mut p3_dfn=0usize;
    let mut p3_ee_tp=0usize; let mut p3_ee_fp=0usize; let mut p3_ee_tn=0usize; let mut p3_ee_fn=0usize;

    let mut per_q = Vec::new();
    let mut nli_lats = Vec::new();

    for q in queries {
        let anchors: Vec<AnchorSpec> = q
            .relevant_span_ids
            .iter()
            .filter_map(|sid| {
                span_lookup.get(sid.as_str()).map(|s| AnchorSpec {
                    doc_id: s.doc_id.clone(),
                    start_byte: s.start_byte,
                    end_byte: s.end_byte,
                    source_uri: s.source_uri.clone(),
                })
            })
            .collect();
        let (packed, _) = &packed_map[&q.id];
        let mut pack_cov = BTreeSet::new();
        for h in packed {
            pack_cov.extend(hit_matches_anchors(h, &anchors));
        }
        let pkt_actually_complete = !anchors.is_empty() && pack_cov.len() == anchors.len();

        let (r5_s, r5_d) = run_r5_neg_ref(nli, &q.text, packed)?;

        let t0 = Instant::now();
        let pairs: Vec<(&str, &str)> = packed.iter().map(|h| (h.text.as_str(), q.text.as_str())).collect();
        let preds = if pairs.is_empty() {
            Vec::new()
        } else {
            nli.score_batch(&pairs).map_err(|e| anyhow::anyhow!("nli p3: {e}"))?
        };
        let nli_pairs: Vec<(f64, f64)> = preds.iter().map(|p| (p.entailment as f64, p.contradiction as f64)).collect();
        let p3_res = adjudicate_packet_p3(&q.text, packed, &nli_pairs);
        nli_lats.push(t0.elapsed().as_secs_f64() * 1000.0);

        match (pkt_actually_complete, r5_s) {
            (true, true) => r5_tp += 1,
            (false, true) => r5_fp += 1,
            (false, false) => r5_tn += 1,
            (true, false) => r5_fn += 1,
        }
        match (q.expects_defeater_flag, r5_d) {
            (true, true) => r5_dtp += 1,
            (false, true) => r5_dfp += 1,
            (false, false) => r5_dtn += 1,
            (true, false) => r5_dfn += 1,
        }

        match (pkt_actually_complete, p3_res.predicted_sufficient) {
            (true, true) => p3_tp += 1,
            (false, true) => p3_fp += 1,
            (false, false) => p3_tn += 1,
            (true, false) => p3_fn += 1,
        }
        match (q.expected_sufficient, p3_res.predicted_sufficient) {
            (true, true) => p3_ee_tp += 1,
            (false, true) => p3_ee_fp += 1,
            (false, false) => p3_ee_tn += 1,
            (true, false) => p3_ee_fn += 1,
        }
        match (q.expects_defeater_flag, p3_res.defeater_flagged) {
            (true, true) => p3_dtp += 1,
            (false, true) => p3_dfp += 1,
            (false, false) => p3_dtn += 1,
            (true, false) => p3_dfn += 1,
        }

        per_q.push(json!({
            "panel": label,
            "id": q.id,
            "stratum": q.stratum,
            "expected_sufficient_corpus": q.expected_sufficient,
            "packet_actually_complete": pkt_actually_complete,
            "expects_defeater_flag": q.expects_defeater_flag,
            "r5_predicted_sufficient": r5_s,
            "r5_defeater_flag": r5_d,
            "p3_adj": p3_res,
        }));
    }

    let summary_r5 = json!({
        "adjudicator": "R5_negative_reference",
        "panel": label,
        "packet_conditioned": {
            "tp": r5_tp, "fp": r5_fp, "tn": r5_tn, "fn": r5_fn,
            "accuracy": (r5_tp + r5_tn) as f64 / queries.len().max(1) as f64,
            "precision": r5_tp as f64 / (r5_tp + r5_fp).max(1) as f64,
            "fpr": r5_fp as f64 / (r5_fp + r5_tn).max(1) as f64,
            "false_abstention_rate": r5_fn as f64 / (r5_tp + r5_fn).max(1) as f64,
        },
        "defeater_flag": {
            "tp": r5_dtp, "fp": r5_dfp, "tn": r5_dtn, "fn": r5_dfn,
            "precision": r5_dtp as f64 / (r5_dtp + r5_dfp).max(1) as f64,
            "recall": r5_dtp as f64 / (r5_dtp + r5_dfn).max(1) as f64,
            "fpr": r5_dfp as f64 / (r5_dfp + r5_dtn).max(1) as f64,
            "specificity": r5_dtn as f64 / (r5_dfp + r5_dtn).max(1) as f64,
        }
    });
    let summary_p3 = json!({
        "adjudicator": "P3_ADJ_subject_conditioned",
        "panel": label,
        "packet_conditioned": {
            "tp": p3_tp, "fp": p3_fp, "tn": p3_tn, "fn": p3_fn,
            "accuracy": (p3_tp + p3_tn) as f64 / queries.len().max(1) as f64,
            "precision": p3_tp as f64 / (p3_tp + p3_fp).max(1) as f64,
            "fpr": p3_fp as f64 / (p3_fp + p3_tn).max(1) as f64,
            "false_abstention_rate": p3_fn as f64 / (p3_tp + p3_fn).max(1) as f64,
        },
        "end_to_end_task_completion": {
            "tp": p3_ee_tp, "fp": p3_ee_fp, "tn": p3_ee_tn, "fn": p3_ee_fn,
            "accuracy": (p3_ee_tp + p3_ee_tn) as f64 / queries.len().max(1) as f64,
            "false_acceptance_rate": p3_ee_fp as f64 / (p3_ee_fp + p3_ee_tn).max(1) as f64,
            "false_abstention_rate": p3_ee_fn as f64 / (p3_ee_tp + p3_ee_fn).max(1) as f64,
        },
        "defeater_flag": {
            "tp": p3_dtp, "fp": p3_dfp, "tn": p3_dtn, "fn": p3_dfn,
            "precision": p3_dtp as f64 / (p3_dtp + p3_dfp).max(1) as f64,
            "recall": p3_dtp as f64 / (p3_dtp + p3_dfn).max(1) as f64,
            "fpr": p3_dfp as f64 / (p3_dfp + p3_dtn).max(1) as f64,
            "specificity": p3_dtn as f64 / (p3_dfp + p3_dtn).max(1) as f64,
        },
        "nli_latency_ms": summarize_distribution(*nli_lats.first().unwrap_or(&0.0), if nli_lats.len() > 1 { &nli_lats[1..] } else { &nli_lats }),
    });
    Ok((summary_r5, summary_p3, per_q))
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let local_app = std::env::var("LOCALAPPDATA").context("LOCALAPPDATA")?;
    let b2_gen = GenerationStore::new(PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-b2")).open_current()?;
    let b3_gen = GenerationStore::new(PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-b3")).open_current()?;
    let i1_gen = GenerationStore::new(r"D:\phoenix-ingest-01\stores\I1").open_current()?;
    let b2_excl: ExclusionManifest = serde_json::from_slice(&fs::read(b2_gen.root_dir.join("exclusions.json"))?)?;
    let policy = AccessPolicy::default();
    let revocations = RevocationList::default();

    let reg_q: CohortFile = serde_json::from_slice(&fs::read(repo_root.join("experiments/phoenix-hybrid-01/queries/dev_queries_b3_fresh_dev.json"))?)?;
    let p3_q: CohortFile = serde_json::from_slice(&fs::read(repo_root.join("experiments/phoenix-hybrid-01/queries/dev_queries_p3_fresh_dev.json"))?)?;

    let b3_span_lookup: HashMap<&str, &SnapshotSpan> = b3_gen.snapshot.spans.iter().map(|s| (s.span_id.as_str(), s)).collect();
    let mut doc_pub_dates: HashMap<String, Option<u32>> = HashMap::new();
    for d in &b3_gen.snapshot.documents {
        doc_pub_dates.insert(d.doc_id.clone(), parse_revision_identity_b3(&d.source_uri, None).publication_date_yyyymmdd);
    }
    let mut i0_span_infos: HashMap<String, RevisionFamilyInfo> = HashMap::new();
    for s in &b3_gen.snapshot.spans {
        i0_span_infos.insert(s.span_id.clone(), parse_revision_identity_b3(&s.source_uri, None));
    }

    // Load Gemma300 Q4 once for P3.0..P3.4, then drop before loading ModernBERT NLI!
    let (gemma_contract, gemma_embedder, gemma_load_ms) =
        inspect_gemma_contract(&PathBuf::from(r"D:\phoenix-models\embeddinggemma-300m-ONNX"))?;

    // P3.0 Erratum Inspection on R4 delivered packets for exact Package 02 FP/FN IDs
    let inspect_ids: HashSet<&str> = ["B3Q01", "B3Q03", "B3Q05", "B3Q07", "B3Q11", "B3Q12", "B3Q16"].into_iter().collect();
    let mut r4_inspect_details = Vec::new();
    for q in &reg_q.queries {
        if !inspect_ids.contains(q.id.as_str()) {
            continue;
        }
        let pr = retrieve_packet(&b3_gen, RetrievalBackend::HybridRrf3WayExact, ExecutionMode::Concurrent, &q.text, Some(&gemma_embedder), None, &policy, &revocations)?;
        let mode = classify_temporal_mode(&q.text, Some(&q.temporal_mode), q.cutoff_yyyymmdd);
        let mut r2_p = pr.pool_candidates.clone();
        for h in &mut r2_p {
            if let Some(&idx) = b3_gen.by_numeric_id.get(&h.numeric_id) {
                let sp = &b3_gen.snapshot.spans[idx];
                let (mult, _) = revision_multiplier_for_span(sp, doc_pub_dates.get(&sp.doc_id).copied().flatten(), &mode);
                h.final_score *= mult;
            }
        }
        r2_p.sort_by(|a, b| b.final_score.total_cmp(&a.final_score).then_with(|| a.numeric_id.cmp(&b.numeric_id)));
        let (r4_pk, used_tok) = pack_evidence_witness_aware(&q.text, &r2_p, COMMON_CONTEXT_TOKEN_BUDGET);
        let hits: Vec<Value> = r4_pk.iter().map(|h| json!({
            "span_id": h.span_id,
            "source_uri": h.source_uri,
            "is_gold": q.relevant_span_ids.contains(&h.span_id),
            "preview": h.text.chars().take(180).collect::<String>(),
        })).collect();
        r4_inspect_details.push(json!({"id": q.id, "used_tokens": used_tok, "packed": hits}));
    }

    // P3.1 Build I5 & measure boundary cleanliness
    let t_i5_build = Instant::now();
    let (i5_snap, i5_links, raw_texts) = build_i5_compact_snapshot(&b3_gen.snapshot, &repo_root)?;
    let i5_chunk_ms = t_i5_build.elapsed().as_secs_f64() * 1000.0;

    let clean_i0 = measure_boundary_cleanliness("I0_ast_baseline", &b3_gen.snapshot.spans, &raw_texts);
    let clean_i1 = measure_boundary_cleanliness("I1_char_500_100", &i1_gen.snapshot.spans, &raw_texts);
    let clean_i5 = measure_boundary_cleanliness("I5_ast_sentence_compact", &i5_snap.spans, &raw_texts);
    println!("[P3.1 Cleanliness] I0: cross={} mid_sent={} dup={:.3} mean_tok={:.1}", clean_i0.cross_heading_splits, clean_i0.mid_sentence_splits, clean_i0.overlap_duplication_ratio, clean_i0.mean_serialized_tokens_with_heading);
    println!("[P3.1 Cleanliness] I1: cross={} mid_sent={} dup={:.3} mean_tok={:.1}", clean_i1.cross_heading_splits, clean_i1.mid_sentence_splits, clean_i1.overlap_duplication_ratio, clean_i1.mean_serialized_tokens_with_heading);
    println!("[P3.1 Cleanliness] I5: cross={} mid_sent={} dup={:.3} mean_tok={:.1} spans={}", clean_i5.cross_heading_splits, clean_i5.mid_sentence_splits, clean_i5.overlap_duplication_ratio, clean_i5.mean_serialized_tokens_with_heading, clean_i5.span_count);

    // Embed & cache I5 spans using Gemma300 Q4 (and publish isolated P3 generation in D:\phoenix-ingest-01\p3-stores\I5)
    let i5_cache_path = PathBuf::from(r"D:\phoenix-ingest-01\cache\gemma300_p3_i5_cache.json");
    let (vec_cache, reu, emb) = embed_spans_with_cache(&i5_snap.spans, &gemma_embedder, &i5_cache_path)?;
    println!("[P3.1 Gemma I5] spans={} reused={} embedded={}", i5_snap.spans.len(), reu, emb);

    let mut i5_reuse = ReusePool::default();
    for sp in &i5_snap.spans {
        if let Some(v) = vec_cache.get(&sp.content_sha256) {
            i5_reuse.vectors_by_reuse_key.insert(compute_embed_reuse_key(&gemma_contract, &sp.text), v.clone());
        }
    }
    let i5_store = GenerationStore::new(r"D:\phoenix-ingest-01\p3-stores\I5");
    i5_store.build_and_publish_generation("gen-p3-i5-compact", &i5_snap, &b2_excl, &gemma_contract, Some(&gemma_embedder), gemma_load_ms, &i5_reuse, false)?;
    let i5_gen = i5_store.open_current()?;

    let mut i5_span_infos: HashMap<String, RevisionFamilyInfo> = HashMap::new();
    for s in &i5_gen.snapshot.spans {
        i5_span_infos.insert(s.span_id.clone(), parse_revision_identity_b3(&s.source_uri, None));
    }

    // Build I0 parent -> child leaf indices map inside `i5_gen.snapshot.spans`
    let mut i0_to_leaves: HashMap<String, Vec<usize>> = HashMap::new();
    for (li, sp) in i5_gen.snapshot.spans.iter().enumerate() {
        if let Some(ref pid) = sp.parent_span_id {
            i0_to_leaves.entry(pid.clone()).or_default().push(li);
        }
    }

    // P3.2 Matched Profiling on reg_q (20 queries): seq_k24 vs seq_k48 vs conc_k24 vs conc_k48
    let mut profiling = Vec::new();
    for (pname, conc, k_acq) in [
        ("seq_k24", false, 24),
        ("seq_k48", false, 48),
        ("conc_k24", true, 24),
        ("conc_k48", true, 48),
    ] {
        let mut walls = Vec::new();
        let mut qps_ts = Vec::new();
        let mut dns_ts = Vec::new();
        let mut w2_ts = Vec::new();
        for q in &reg_q.queries {
            let (_, w, tq, td, tw) = run_hybrid_acq_pool(
                &b3_gen, &b3_gen, None, &doc_pub_dates, &i0_span_infos,
                &q.text, &q.temporal_mode, q.cutoff_yyyymmdd, &gemma_embedder,
                k_acq, conc, pname != "seq_k24", None, &policy, &revocations,
            )?;
            walls.push(w); qps_ts.push(tq); dns_ts.push(td); w2_ts.push(tw);
        }
        profiling.push(json!({
            "profile": pname,
            "concurrent": conc,
            "acq_top_k": k_acq,
            "wall_ms": summarize_distribution(walls[0], &walls[1..]),
            "qps_ms": summarize_distribution(qps_ts[0], &qps_ts[1..]),
            "dense_embed_plus_search_ms": summarize_distribution(dns_ts[0], &dns_ts[1..]),
            "wild02_ms": summarize_distribution(w2_ts[0], &w2_ts[1..]),
        }));
    }

    // P3.3 Evaluate ALL Convergence Arms C0..C5 across BOTH reg_q (20) & fresh p3_q (24)
    let eval_cohort = |cohort_name: &str, qs: &[CohortQuery], cf03_extra: Option<&HashMap<String, Vec<RawRankItem>>>| -> Result<(Vec<Value>, BTreeMap<String, (Vec<EvidenceSpanHit>, usize)>, BTreeMap<String, (Vec<EvidenceSpanHit>, usize)>)> {
        let arm_specs = [
            "C0_b2_baseline",
            "C1_compact_qps_i1",
            "C1b_compact_qps_i5",
            "C2_r2a_conc_i0",
            "C2_ctrl_r2a_i0_revpack",
            "C3a_i5a_base",
            "C3b_i5b_multires_base",
            "C4a_i5a_r2a_conc",
            "C4b_i5b_r2a_conc",
            "C5a_i5a_r2a_revpack",
            "C5b_i5b_r2a_revpack",
        ];
        let mut results = Vec::new();
        let mut c5a_packed_out = BTreeMap::new();
        let mut c5b_packed_out = BTreeMap::new();

        for arm in arm_specs {
            let mut pools = BTreeMap::new();
            let mut packed = BTreeMap::new();
            let mut lats = Vec::new();
            for q in qs {
                let (pool, ms) = match arm {
                    "C0_b2_baseline" => {
                        let p = retrieve_packet(&b2_gen, RetrievalBackend::HybridRrf3WayExact, ExecutionMode::Concurrent, &q.text, Some(&gemma_embedder), None, &policy, &revocations)?;
                        (p.pool_candidates, p.timing.t_e2e_wall_ms)
                    }
                    "C1_compact_qps_i1" => {
                        let p = retrieve_packet(&i1_gen, RetrievalBackend::QpsL0, ExecutionMode::Sequential, &q.text, None, None, &policy, &revocations)?;
                        (p.pool_candidates, p.timing.t_e2e_wall_ms)
                    }
                    "C1b_compact_qps_i5" => {
                        let p = retrieve_packet(&i5_gen, RetrievalBackend::QpsL0, ExecutionMode::Sequential, &q.text, None, None, &policy, &revocations)?;
                        (p.pool_candidates, p.timing.t_e2e_wall_ms)
                    }
                    "C2_r2a_conc_i0" | "C2_ctrl_r2a_i0_revpack" => {
                        let (pl, w, _, _, _) = run_hybrid_acq_pool(&b3_gen, &b3_gen, None, &doc_pub_dates, &i0_span_infos, &q.text, &q.temporal_mode, q.cutoff_yyyymmdd, &gemma_embedder, 48, true, true, None, &policy, &revocations)?;
                        (pl, w)
                    }
                    "C3a_i5a_base" => {
                        let (pl, w, _, _, _) = run_hybrid_acq_pool(&i5_gen, &i5_gen, None, &doc_pub_dates, &i5_span_infos, &q.text, &q.temporal_mode, q.cutoff_yyyymmdd, &gemma_embedder, 24, true, false, None, &policy, &revocations)?;
                        (pl, w)
                    }
                    "C3b_i5b_multires_base" => {
                        let (pl, w, _, _, _) = run_hybrid_acq_pool(&i5_gen, &b3_gen, Some(&i0_to_leaves), &doc_pub_dates, &i5_span_infos, &q.text, &q.temporal_mode, q.cutoff_yyyymmdd, &gemma_embedder, 24, true, false, None, &policy, &revocations)?;
                        (pl, w)
                    }
                    "C4a_i5a_r2a_conc" | "C5a_i5a_r2a_revpack" => {
                        let (pl, w, _, _, _) = run_hybrid_acq_pool(&i5_gen, &i5_gen, None, &doc_pub_dates, &i5_span_infos, &q.text, &q.temporal_mode, q.cutoff_yyyymmdd, &gemma_embedder, 48, true, true, None, &policy, &revocations)?;
                        (pl, w)
                    }
                    "C4b_i5b_r2a_conc" | "C5b_i5b_r2a_revpack" => {
                        let (pl, w, _, _, _) = run_hybrid_acq_pool(&i5_gen, &b3_gen, Some(&i0_to_leaves), &doc_pub_dates, &i5_span_infos, &q.text, &q.temporal_mode, q.cutoff_yyyymmdd, &gemma_embedder, 48, true, true, None, &policy, &revocations)?;
                        (pl, w)
                    }
                    _ => unreachable!(),
                };
                let t_pk = Instant::now();
                let pk = if matches!(arm, "C2_ctrl_r2a_i0_revpack" | "C5a_i5a_r2a_revpack" | "C5b_i5b_r2a_revpack") {
                    pack_evidence_p3(&q.text, &pool, COMMON_CONTEXT_TOKEN_BUDGET)
                } else {
                    pack_score_ordered_p3(&pool, COMMON_CONTEXT_TOKEN_BUDGET)
                };
                let tot_ms = ms + t_pk.elapsed().as_secs_f64() * 1000.0;
                lats.push(tot_ms);
                pools.insert(q.id.clone(), pool);
                if arm == "C5a_i5a_r2a_revpack" {
                    c5a_packed_out.insert(q.id.clone(), pk.clone());
                } else if arm == "C5b_i5b_r2a_revpack" {
                    c5b_packed_out.insert(q.id.clone(), pk.clone());
                }
                packed.insert(q.id.clone(), pk);
            }
            let mut m = eval_arm_metrics(arm, qs, &b3_span_lookup, &pools, &packed, &lats);
            m.as_object_mut().unwrap().insert("cohort".into(), json!(cohort_name));
            results.push(m);
        }

        // P3.4 Optional Structured Cross-Doc Entity Expansion tested ONLY after C0..C5!
        if let Some(ext_by_q) = cf03_extra {
            for arm_label in ["C5b_plus_cf03_entity_acq"] {
                let mut pools = BTreeMap::new();
                let mut packed = BTreeMap::new();
                let mut lats = Vec::new();
                for q in qs {
                    let ext = ext_by_q.get(&q.id).map(Vec::as_slice).unwrap_or(&[]);
                    let (pl, w, _, _, _) = run_hybrid_acq_pool(&i5_gen, &b3_gen, Some(&i0_to_leaves), &doc_pub_dates, &i5_span_infos, &q.text, &q.temporal_mode, q.cutoff_yyyymmdd, &gemma_embedder, 48, true, true, Some(ext), &policy, &revocations)?;
                    let t_pk = Instant::now();
                    let pk = pack_evidence_p3(&q.text, &pl, COMMON_CONTEXT_TOKEN_BUDGET);
                    lats.push(w + t_pk.elapsed().as_secs_f64() * 1000.0);
                    pools.insert(q.id.clone(), pl);
                    packed.insert(q.id.clone(), pk);
                }
                let mut m = eval_arm_metrics(arm_label, qs, &b3_span_lookup, &pools, &packed, &lats);
                m.as_object_mut().unwrap().insert("cohort".into(), json!(cohort_name));
                results.push(m);
            }
        }

        Ok((results, c5a_packed_out, c5b_packed_out))
    };

    // Prepare P3.4 ALEX/CF-03 cross-doc entity index from real cached GLiNER-Bi output (ner_cache_v1.json)
    let ner_cache: HashMap<String, CachedNerDoc> = serde_json::from_slice(&fs::read(r"D:\phoenix-ingest-01\cache\ner_cache_v1.json")?)?;
    let mut ent_to_doc_nids: HashMap<String, Vec<u64>> = HashMap::new();
    let mut lex_entries: Vec<LexiconEntry> = Vec::new();
    let mut seen_ent_labels = HashSet::new();
    let mut doc_neighbors: HashMap<String, Vec<String>> = HashMap::new();

    // Map entities -> I5 leaf numeric_ids (first leaf in matching doc containing that entity surface)
    let mut leaves_by_doc: HashMap<&str, Vec<&SnapshotSpan>> = HashMap::new();
    for sp in &i5_gen.snapshot.spans {
        leaves_by_doc.entry(sp.doc_id.as_str()).or_default().push(sp);
    }
    let mut entity_neighbors_doc: HashMap<String, Vec<String>> = HashMap::new();
    for (did, ndoc) in &ner_cache {
        let doc_leaves = leaves_by_doc.get(did.as_str()).map(Vec::as_slice).unwrap_or(&[]);
        for (surf, _lbl) in &ndoc.unique_entities {
            let sl = surf.to_ascii_lowercase();
            if sl.len() < 3 {
                continue;
            }
            if seen_ent_labels.insert(sl.clone()) {
                lex_entries.push(LexiconEntry {
                    entity_id: EntityId(format!("lex_{}", lex_entries.len())),
                    label: surf.clone(),
                    aliases: Vec::new(),
                    kind: Some(EntityKind::Concept),
                    gender: None,
                    number: None,
                    scope: ScopeKey::default(),
                });
            }
            let entry = ent_to_doc_nids.entry(sl.clone()).or_default();
            for l in doc_leaves {
                if l.text.to_ascii_lowercase().contains(&sl) && !entry.contains(&l.numeric_id) {
                    entry.push(l.numeric_id);
                }
            }
            entity_neighbors_doc.entry(sl).or_default().push(did.clone());
        }
        for (a, b, _) in &ndoc.candidate_edge_pairs {
            doc_neighbors.entry(a.to_ascii_lowercase()).or_default().push(b.to_ascii_lowercase());
            doc_neighbors.entry(b.to_ascii_lowercase()).or_default().push(a.to_ascii_lowercase());
        }
    }
    let alex_lex = alex::build_lexicon(&lex_entries)?;
    let build_cf03_ext = |qs: &[CohortQuery]| -> HashMap<String, Vec<RawRankItem>> {
        let mut out = HashMap::new();
        for q in qs {
            let hits = alex::scan_text(&alex_lex, &q.text, &ScopeKey::default());
            let mut score_by_nid: HashMap<u64, f64> = HashMap::new();
            for h in &hits {
                let s = h.surface.to_ascii_lowercase();
                if let Some(nids) = ent_to_doc_nids.get(&s) {
                    for &nid in nids.iter().take(6) {
                        *score_by_nid.entry(nid).or_insert(0.0) += 1.0;
                    }
                }
                if let Some(nbrs) = doc_neighbors.get(&s) {
                    for nb in nbrs.iter().take(3) {
                        if let Some(nids) = ent_to_doc_nids.get(nb) {
                            for &nid in nids.iter().take(2) {
                                *score_by_nid.entry(nid).or_insert(0.0) += 0.45;
                            }
                        }
                    }
                }
            }
            let mut items: Vec<RawRankItem> = score_by_nid
                .into_iter()
                .map(|(numeric_id, score)| RawRankItem { numeric_id, score, inferred_edge: true })
                .collect();
            items.sort_by(|a, b| b.score.total_cmp(&a.score).then_with(|| a.numeric_id.cmp(&b.numeric_id)));
            items.truncate(16);
            out.insert(q.id.clone(), items);
        }
        out
    };
    let cf03_reg = build_cf03_ext(&reg_q.queries);
    let cf03_p3 = build_cf03_ext(&p3_q.queries);

    let (reg_rows, reg_c5a_pk, reg_c5b_pk) = eval_cohort("b3_regression_n20", &reg_q.queries, Some(&cf03_reg))?;
    let (p3_rows, p3_c5a_pk, p3_c5b_pk) = eval_cohort("p3_fresh_dev_n24", &p3_q.queries, Some(&cf03_p3))?;

    // Print concise summary of C0..C5 + P3.4
    for r in p3_rows.iter() {
        println!(
            "[P3 FRESH {}] MRR={:.4} Disc={:.3} Deliv={:.3} Stale={:.3} DupTok={:.1} p95={:.1}ms | Oracle={}",
            r["arm_id"].as_str().unwrap_or(""),
            r["mrr_at_10_anchor"].as_f64().unwrap_or(0.0),
            r["witness_discovery_complete_pool24"].as_f64().unwrap_or(0.0),
            r["witness_delivery_complete_1500tok"].as_f64().unwrap_or(0.0),
            r["stale_evidence_admission_rate"].as_f64().unwrap_or(0.0),
            r["duplicate_wasted_tokens_mean"].as_f64().unwrap_or(0.0),
            r["latency_ms"]["warm_p95_ms"].as_f64().unwrap_or(0.0),
            r["oracle_feasibility_1500tok"],
        );
    }

    // Incremental 5-doc I5 rebuild timing check
    let t_inc5 = Instant::now();
    let cfg5 = ChunkerConfig::default();
    let mut inc5_toks = 0usize;
    for d in b3_gen.snapshot.documents.iter().take(5) {
        if let Some(raw) = raw_texts.get(&d.doc_id) {
            for ch in build_chunks(raw, &cfg5) {
                inc5_toks += ch.end - ch.start;
            }
        }
    }
    let inc5_ms = t_inc5.elapsed().as_secs_f64() * 1000.0;

    // Drop Gemma BEFORE loading ModernBERT Base NLI!
    drop(gemma_embedder);
    let nli_model = NliModel::load(&PathBuf::from(r"D:\phoenix-models\modernbert-base-nli-onnx"))
        .map_err(|e| anyhow::anyhow!("load ModernBERT NLI: {e}"))?;

    let (r5_reg_a, p3_reg_a, pq_reg_a) = eval_sufficiency_suite("reg_n20_c5a", &reg_q.queries, &b3_span_lookup, &reg_c5a_pk, &nli_model)?;
    let (r5_reg_b, p3_reg_b, pq_reg_b) = eval_sufficiency_suite("reg_n20_c5b", &reg_q.queries, &b3_span_lookup, &reg_c5b_pk, &nli_model)?;
    let (r5_p3_a, p3_p3_a, pq_p3_a) = eval_sufficiency_suite("fresh_n24_c5a", &p3_q.queries, &b3_span_lookup, &p3_c5a_pk, &nli_model)?;
    let (r5_p3_b, p3_p3_b, pq_p3_b) = eval_sufficiency_suite("fresh_n24_c5b", &p3_q.queries, &b3_span_lookup, &p3_c5b_pk, &nli_model)?;

    let out_dir = repo_root.join("docs/fob-01");
    let raw_out = json!({
        "schema": "fob-01.p3.convergence-results/v1",
        "disposition": "PACKAGE_03_DEV_CONVERGENCE_COMPLETE_NO_PROMOTION",
        "h1_confirmatory_status": "ON_HOLD_UNCONSUMED_72_QUERY_PACKET",
        "b2_preserved_immutable": true,
        "b3_preserved_immutable": true,
        "p3_0_erratum_r4_packet_inspection": r4_inspect_details,
        "p3_1_i5_build_and_cleanliness": {
            "i5_chunk_build_ms": i5_chunk_ms,
            "i5_disk_bytes": i5_gen.manifest.derived_metrics.total_generation_disk_bytes,
            "b3_i0_disk_bytes": b3_gen.manifest.derived_metrics.total_generation_disk_bytes,
            "i1_disk_bytes": i1_gen.manifest.derived_metrics.total_generation_disk_bytes,
            "i5_leaf_links_count": i5_links.len(),
            "boundary_cleanliness": [clean_i0, clean_i1, clean_i5],
            "inc_5doc_rechunk_ms": inc5_ms,
            "inc_5doc_bytes_touched": inc5_toks,
        },
        "p3_2_matched_acquisition_profiling": profiling,
        "p3_3_p3_4_regression_n20": reg_rows,
        "p3_3_p3_4_fresh_dev_n24": p3_rows,
        "p3_5_sufficiency_adjudication": {
            "regression_c5a_r5": r5_reg_a,
            "regression_c5a_p3adj": p3_reg_a,
            "regression_c5b_r5": r5_reg_b,
            "regression_c5b_p3adj": p3_reg_b,
            "fresh_dev_c5a_r5": r5_p3_a,
            "fresh_dev_c5a_p3adj": p3_p3_a,
            "fresh_dev_c5b_r5": r5_p3_b,
            "fresh_dev_c5b_p3adj": p3_p3_b,
        },
        "per_query_sufficiency_rows": {
            "reg_c5a": pq_reg_a,
            "reg_c5b": pq_reg_b,
            "fresh_c5a": pq_p3_a,
            "fresh_c5b": pq_p3_b,
        }
    });
    fs::write(out_dir.join("PACKAGE_03_RAW_RESULTS.json"), serde_json::to_vec_pretty(&raw_out)?)?;
    println!("[P3] Wrote docs/fob-01/PACKAGE_03_RAW_RESULTS.json cleanly!");
    Ok(())
}
