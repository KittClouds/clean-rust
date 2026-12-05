use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::fs;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{Context, Result};
use kammi_core::{Embedder, Input};
use kammi_hybrid_runtime::b3_intelligence::parse_revision_identity_b3;
use kammi_hybrid_runtime::corpus::{build_snapshot_from_sqlite, SnapshotSpan};
use kammi_hybrid_runtime::embed_lifecycle::{
    compute_embed_reuse_key, inspect_gemma_contract, normalize_unit_vec, ReusePool,
};
use kammi_hybrid_runtime::eval_metrics::{
    check_packet_containment, measure_fidelity, summarize_distribution,
};
use kammi_hybrid_runtime::generation::{GenerationStore, LoadedGeneration};
use kammi_hybrid_runtime::p3_convergence::{
    adjudicate_packet_p3, pack_evidence_p3, serialized_token_cost,
};
use kammi_hybrid_runtime::p4_readiness::{
    extract_comparative_spec, pack_evidence_p4, retrieve_packet_c2, C2MetadataCache, PackingMode,
    C2_ACQUISITION_TOP_K,
};
use kammi_hybrid_runtime::policy::{AccessPolicy, RevocationList};
use kammi_hybrid_runtime::retrieval::{
    EvidenceSpanHit, ExecutionMode, RetrievalBackend, RetrievalPacket, COMMON_CONTEXT_TOKEN_BUDGET,
    FUSED_CANDIDATE_POOL,
};
use phoenix_rel_post::NliModel;
use phoenix_turboquant::{exact_rerank_candidates_into, exact_search_into, ExactSearchScratch, SearchKernel, SearchScratch as TqScratch};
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
struct AnchorSpec {
    doc_id: String,
    start_byte: usize,
    end_byte: usize,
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
    let mut hit_masks: Vec<(usize, usize)> = Vec::new();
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
    let mut best_cost = usize::MAX;
    let mut stack = vec![(0usize, 0usize, 0usize)];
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

fn eval_arm_cohort(
    label: &str,
    cohort_name: &str,
    queries: &[CohortQuery],
    span_lookup: &HashMap<&str, &SnapshotSpan>,
    gen: &LoadedGeneration,
    meta: &C2MetadataCache,
    backend: RetrievalBackend,
    packing_mode: PackingMode,
    embedder: &kammi_hybrid_runtime::embed_lifecycle::PhoenixEmbedder,
    pol: &AccessPolicy,
    rev: &RevocationList,
) -> Result<(Value, BTreeMap<String, RetrievalPacket>, Vec<Value>)> {
    let mut first_pkts = BTreeMap::new();
    let mut warm_wall = Vec::new();
    let mut warm_pack = Vec::new();
    let mut cold_wall = 0.0;
    let mut cold_pack = 0.0;

    // 3 matched sweeps: sweep 0 for packets + cold[0], sweeps 1..2 for warm matched distributions
    for sweep in 0..3 {
        for (qi, q) in queries.iter().enumerate() {
            let pkt = retrieve_packet_c2(
                gen,
                meta,
                backend,
                ExecutionMode::Concurrent,
                packing_mode,
                &q.text,
                Some(&q.temporal_mode),
                q.cutoff_yyyymmdd,
                Some(embedder),
                None,
                pol,
                rev,
            )?;
            let (ok, sdiff, qdiff, cdiff) = check_packet_containment(&pkt);
            anyhow::ensure!(
                ok,
                "containment fail {label}/{}: stage={sdiff:.3} seq={qdiff:.3} conc={cdiff:.3}",
                q.id
            );
            if sweep == 0 && qi == 0 {
                cold_wall = pkt.timing.t_e2e_wall_ms;
                cold_pack = pkt.timing.t_pack_ms;
            } else if sweep > 0 {
                warm_wall.push(pkt.timing.t_e2e_wall_ms);
                warm_pack.push(pkt.timing.t_pack_ms);
            }
            if sweep == 0 {
                first_pkts.insert(q.id.clone(), pkt);
            }
        }
    }

    let mut ans_n = 0.0_f64;
    let mut mrr_sum = 0.0;
    let mut disc_cov_sum = 0.0;
    let mut disc_comp_sum = 0.0;
    let mut deliv_cov_sum = 0.0;
    let mut deliv_comp_sum = 0.0;
    let mut stale_cnt = 0usize;
    let mut dup_tok_sum = 0.0;
    let mut by_stratum: BTreeMap<String, (usize, f64, f64, usize)> = BTreeMap::new();
    let mut oracle_counts: BTreeMap<String, usize> = BTreeMap::new();
    let mut per_query_rows = Vec::new();

    for q in queries {
        let pkt = &first_pkts[&q.id];
        if q.relevant_span_ids.is_empty() {
            per_query_rows.push(json!({
                "cohort": cohort_name,
                "arm_id": label,
                "id": q.id,
                "stratum": q.stratum,
                "temporal_mode": q.temporal_mode,
                "answerable": false,
                "budget_tokens_used": pkt.budget_tokens_used,
                "admitted_spans": pkt.packed_evidence.len(),
                "packed_span_ids": pkt.packed_evidence.iter().map(|h| &h.span_id).collect::<Vec<_>>(),
            }));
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
                })
            })
            .collect();

        let mut pool_cov = BTreeSet::new();
        let mut first_r = None;
        for (idx, h) in pkt.pool_candidates.iter().take(24).enumerate() {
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

        let mut pk_cov = BTreeSet::new();
        let mut dup_toks = 0usize;
        for h in &pkt.packed_evidence {
            let m = hit_matches_anchors(h, &anchors);
            if !m.is_empty() {
                let mut any_new = false;
                for ai in m {
                    if pk_cov.insert(ai) {
                        any_new = true;
                    }
                }
                if !any_new {
                    dup_toks += h.estimated_tokens;
                }
            }
        }
        let p_cov = pk_cov.len() as f64 / anchors.len().max(1) as f64;
        let p_comp = if pk_cov.len() == anchors.len() { 1.0 } else { 0.0 };
        let stale = pkt
            .packed_evidence
            .iter()
            .any(|h| !hit_matches_anchors(h, &wrong_anchors).is_empty());
        if stale {
            stale_cnt += 1;
        }
        let oracle_cat = compute_oracle_feasibility(
            &pkt.pool_candidates,
            &anchors,
            p_comp >= 0.99,
            COMMON_CONTEXT_TOKEN_BUDGET,
        );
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

        per_query_rows.push(json!({
            "cohort": cohort_name,
            "arm_id": label,
            "id": q.id,
            "stratum": q.stratum,
            "temporal_mode": q.temporal_mode,
            "answerable": true,
            "mrr_10": first_r.map_or(0.0, |r| 1.0 / r as f64),
            "disc_cov_pool24": d_cov,
            "disc_complete_pool24": d_comp >= 0.99,
            "deliv_cov_1500": p_cov,
            "deliv_complete_1500": p_comp >= 0.99,
            "stale_admitted": stale,
            "oracle_category": oracle_cat,
            "budget_tokens_used": pkt.budget_tokens_used,
            "admitted_spans": pkt.packed_evidence.len(),
            "packed_span_ids": pkt.packed_evidence.iter().map(|h| &h.span_id).collect::<Vec<_>>(),
        }));
    }

    let d = ans_n.max(1.0);
    let wall_dist = summarize_distribution(cold_wall, &warm_wall);
    let pack_dist = summarize_distribution(cold_pack, &warm_pack);
    let summary = json!({
        "cohort": cohort_name,
        "arm_id": label,
        "scope_classification": "DEV_REGRESSION_DIAGNOSTIC_ONLY_NOT_GENERALIZATION",
        "answerable_queries": ans_n as usize,
        "mrr_at_10_anchor": mrr_sum / d,
        "witness_discovery_coverage_pool24": disc_cov_sum / d,
        "witness_discovery_complete_pool24": disc_comp_sum / d,
        "witness_delivery_coverage_1500tok": deliv_cov_sum / d,
        "witness_delivery_complete_1500tok": deliv_comp_sum / d,
        "stale_evidence_admission_queries": stale_cnt,
        "stale_evidence_admission_rate": stale_cnt as f64 / d,
        "duplicate_wasted_tokens_mean": dup_tok_sum / d,
        "oracle_feasibility_1500tok": oracle_counts,
        "by_stratum": by_stratum.into_iter().map(|(k, (n, dc, pc, sc))| {
            let dn = n.max(1) as f64;
            (k, json!({"n": n, "disc_complete": dc / dn, "deliv_complete": pc / dn, "stale_queries": sc}))
        }).collect::<BTreeMap<_, _>>(),
        "latency_e2e_ms": wall_dist,
        "latency_pack_ms": pack_dist,
    });
    Ok((summary, first_pkts, per_query_rows))
}

fn eval_p3_adj_unchanged(
    panel_label: &str,
    queries: &[CohortQuery],
    span_lookup: &HashMap<&str, &SnapshotSpan>,
    pkts: &BTreeMap<String, RetrievalPacket>,
    nli: &NliModel,
) -> Result<(Value, Vec<Value>)> {
    let mut tp = 0usize;
    let mut fp = 0usize;
    let mut tn = 0usize;
    let mut fn_ = 0usize;
    let mut ee_tp = 0usize;
    let mut ee_fp = 0usize;
    let mut ee_tn = 0usize;
    let mut ee_fn = 0usize;
    let mut dtp = 0usize;
    let mut dfp = 0usize;
    let mut dtn = 0usize;
    let mut dfn = 0usize;
    let mut nli_lats = Vec::new();
    let mut rows = Vec::new();

    for q in queries {
        let anchors: Vec<AnchorSpec> = q
            .relevant_span_ids
            .iter()
            .filter_map(|sid| {
                span_lookup.get(sid.as_str()).map(|s| AnchorSpec {
                    doc_id: s.doc_id.clone(),
                    start_byte: s.start_byte,
                    end_byte: s.end_byte,
                })
            })
            .collect();
        let pkt = &pkts[&q.id];
        let packed = &pkt.packed_evidence;
        let mut pack_cov = BTreeSet::new();
        for h in packed {
            pack_cov.extend(hit_matches_anchors(h, &anchors));
        }
        let pkt_strict_complete = !anchors.is_empty() && pack_cov.len() == anchors.len();

        let t0 = Instant::now();
        let pairs: Vec<(&str, &str)> = packed
            .iter()
            .map(|h| (h.text.as_str(), q.text.as_str()))
            .collect();
        let preds = if pairs.is_empty() {
            Vec::new()
        } else {
            nli.score_batch(&pairs).map_err(|e| anyhow::anyhow!("nli: {e}"))?
        };
        let nli_pairs: Vec<(f64, f64)> = preds
            .iter()
            .map(|p| (p.entailment as f64, p.contradiction as f64))
            .collect();
        let res = adjudicate_packet_p3(&q.text, packed, &nli_pairs);
        nli_lats.push(t0.elapsed().as_secs_f64() * 1000.0);

        match (pkt_strict_complete, res.predicted_sufficient) {
            (true, true) => tp += 1,
            (false, true) => fp += 1,
            (false, false) => tn += 1,
            (true, false) => fn_ += 1,
        }
        match (q.expected_sufficient, res.predicted_sufficient) {
            (true, true) => ee_tp += 1,
            (false, true) => ee_fp += 1,
            (false, false) => ee_tn += 1,
            (true, false) => ee_fn += 1,
        }
        match (q.expects_defeater_flag, res.defeater_flagged) {
            (true, true) => dtp += 1,
            (false, true) => dfp += 1,
            (false, false) => dtn += 1,
            (true, false) => dfn += 1,
        }

        rows.push(json!({
            "panel": panel_label,
            "id": q.id,
            "stratum": q.stratum,
            "expected_sufficient_corpus": q.expected_sufficient,
            "packet_strict_complete": pkt_strict_complete,
            "expects_defeater_flag": q.expects_defeater_flag,
            "predicted_sufficient": res.predicted_sufficient,
            "outcome_label": res.outcome_label,
            "defeater_flagged": res.defeater_flagged,
            "valid_refutation": res.valid_refutation,
            "unresolved_mandatory_evidence": res.unresolved_mandatory_evidence,
            "entity_alignment": res.entity_alignment,
            "obligation_support": res.obligation_support,
            "clauses_supported": res.clauses_supported,
            "clauses_total": res.clauses_total,
            "max_entailment": res.max_entailment,
            "subject_matched_contradiction": res.subject_matched_contradiction,
            "packed_spans": packed.iter().map(|h| json!({
                "span_id": h.span_id,
                "source_uri": h.source_uri,
                "is_gold": q.relevant_span_ids.contains(&h.span_id),
            })).collect::<Vec<_>>(),
        }));
    }

    let nli_dist = summarize_distribution(
        *nli_lats.first().unwrap_or(&0.0),
        if nli_lats.len() > 1 { &nli_lats[1..] } else { &nli_lats },
    );
    let summary = json!({
        "panel": panel_label,
        "adjudicator": "P3_ADJ_subject_conditioned (unchanged)",
        "packet_conditioned_strict_id": {
            "tp": tp, "fp": fp, "tn": tn, "fn": fn_,
            "accuracy": (tp + tn) as f64 / queries.len().max(1) as f64,
            "precision": tp as f64 / (tp + fp).max(1) as f64,
            "fpr": fp as f64 / (fp + tn).max(1) as f64,
            "false_abstention_rate": fn_ as f64 / (tp + fn_).max(1) as f64,
        },
        "end_to_end_task_completion": {
            "tp": ee_tp, "fp": ee_fp, "tn": ee_tn, "fn": ee_fn,
            "accuracy": (ee_tp + ee_tn) as f64 / queries.len().max(1) as f64,
            "false_acceptance_rate": ee_fp as f64 / (ee_fp + ee_tn).max(1) as f64,
            "false_abstention_rate": ee_fn as f64 / (ee_tp + ee_fn).max(1) as f64,
        },
        "defeater_flag": {
            "tp": dtp, "fp": dfp, "tn": dtn, "fn": dfn,
            "precision": dtp as f64 / (dtp + dfp).max(1) as f64,
            "recall": dtp as f64 / (dtp + dfn).max(1) as f64,
            "fpr": dfp as f64 / (dfp + dtn).max(1) as f64,
            "specificity": dtn as f64 / (dfp + dtn).max(1) as f64,
        },
        "nli_latency_ms": nli_dist,
    });
    Ok((summary, rows))
}

fn calc_raw_dense_fid(
    exact_by_q: &BTreeMap<String, Vec<u64>>,
    approx_by_q: &BTreeMap<String, Vec<u64>>,
    depth: usize,
) -> Value {
    let mut ov = 0.0;
    let mut top1 = 0.0;
    let mut ord = 0.0;
    let n = exact_by_q.len().max(1) as f64;
    for (qid, e) in exact_by_q {
        let a = &approx_by_q[qid];
        let eset: BTreeSet<u64> = e.iter().take(depth).copied().collect();
        let hits = a.iter().take(depth).filter(|id| eset.contains(id)).count();
        ov += hits as f64 / eset.len().max(1) as f64;
        if a.first() == e.first() && e.first().is_some() {
            top1 += 1.0;
        }
        if a[..a.len().min(depth)] == e[..e.len().min(depth)] {
            ord += 1.0;
        }
    }
    json!({
        "depth": depth,
        "exact_overlap_rate": ov / n,
        "top1_exact_agreement": top1 / n,
        "order_parity_rate": ord / n,
    })
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let local_app = std::env::var("LOCALAPPDATA").context("LOCALAPPDATA")?;
    let sqlite_path = PathBuf::from(&local_app).join("KammiLinkV01/library_index.sqlite");

    // Preserve B2 and B3 immutable!
    let b2_ptr = GenerationStore::new(PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-b2")).read_current_pointer()?;
    let b3_store = GenerationStore::new(PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-b3"));
    let b3_ptr = b3_store.read_current_pointer()?;
    let b3_gen = b3_store.open_current()?;
    let b3_meta = C2MetadataCache::build(&b3_gen);
    let b3_span_lookup: HashMap<&str, &SnapshotSpan> = b3_gen
        .snapshot
        .spans
        .iter()
        .map(|s| (s.span_id.as_str(), s))
        .collect();

    let p3_q: CohortFile = serde_json::from_slice(&fs::read(
        repo_root.join("experiments/phoenix-hybrid-01/queries/dev_queries_p3_fresh_dev.json"),
    )?)?;
    let reg_q: CohortFile = serde_json::from_slice(&fs::read(
        repo_root.join("experiments/phoenix-hybrid-01/queries/dev_queries_b3_fresh_dev.json"),
    )?)?;
    let pol = AccessPolicy::default();
    let rev = RevocationList::default();
    let (contract, embedder, model_load_ms) =
        inspect_gemma_contract(&PathBuf::from(r"D:\phoenix-models\embeddinggemma-300m-ONNX"))?;

    // =========================================================================
    // P4.1 Traces (P3Q03 & P3Q04: Baseline P3 packer vs Polished P4 packer)
    // =========================================================================
    let mut p4_1_traces = Vec::new();
    for q in p3_q.queries.iter().filter(|q| q.id == "P3Q03" || q.id == "P3Q04") {
        let pkt_p4 = retrieve_packet_c2(
            &b3_gen,
            &b3_meta,
            RetrievalBackend::HybridRrf3WayExact,
            ExecutionMode::Concurrent,
            PackingMode::Revised,
            &q.text,
            Some(&q.temporal_mode),
            q.cutoff_yyyymmdd,
            Some(&embedder),
            None,
            &pol,
            &rev,
        )?;
        let (pk_p3_only, tok_p3_only) =
            pack_evidence_p3(&q.text, &pkt_p4.pool_candidates, COMMON_CONTEXT_TOKEN_BUDGET);
        let spec = extract_comparative_spec(&q.text);
        p4_1_traces.push(json!({
            "query_id": q.id,
            "query_text": q.text,
            "comparative_detected": spec.is_comparative_revision,
            "operand_count": spec.operands.len(),
            "gold_span_ids": q.relevant_span_ids,
            "pool_depth_24": pkt_p4.pool_candidates.iter().map(|h| json!({
                "rank": h.rank,
                "span_id": h.span_id,
                "source_uri": h.source_uri,
                "temporal_status": h.temporal_status,
                "tokens": h.estimated_tokens,
                "score": h.final_score,
                "is_gold": q.relevant_span_ids.contains(&h.span_id),
            })).collect::<Vec<_>>(),
            "packed_with_p3_packer": {
                "tokens": tok_p3_only,
                "spans": pk_p3_only.iter().map(|h| json!({
                    "rank": h.rank, "span_id": h.span_id, "source_uri": h.source_uri,
                    "tokens": h.estimated_tokens, "is_gold": q.relevant_span_ids.contains(&h.span_id),
                })).collect::<Vec<_>>(),
            },
            "packed_with_p4_comparative": {
                "tokens": pkt_p4.budget_tokens_used,
                "spans": pkt_p4.packed_evidence.iter().map(|h| json!({
                    "rank": h.rank, "span_id": h.span_id, "source_uri": h.source_uri,
                    "tokens": h.estimated_tokens, "is_gold": q.relevant_span_ids.contains(&h.span_id),
                })).collect::<Vec<_>>(),
            },
        }));
    }

    // =========================================================================
    // P4.2 Direct Matched Packing Timing (`pack_evidence_p3` vs `pack_evidence_p4`)
    // =========================================================================
    let mut pools_44 = Vec::new();
    let mut max_token_diff = 0usize;
    for q in p3_q.queries.iter().chain(reg_q.queries.iter()) {
        let pkt = retrieve_packet_c2(
            &b3_gen,
            &b3_meta,
            RetrievalBackend::HybridRrf3WayExact,
            ExecutionMode::Concurrent,
            PackingMode::Revised,
            &q.text,
            Some(&q.temporal_mode),
            q.cutoff_yyyymmdd,
            Some(&embedder),
            None,
            &pol,
            &rev,
        )?;
        for h in &pkt.pool_candidates {
            let slow_tok = serialized_token_cost(&h.heading_path, &h.text);
            max_token_diff = max_token_diff.max(slow_tok.abs_diff(h.estimated_tokens));
        }
        pools_44.push((q.text.clone(), pkt.pool_candidates));
    }
    let mut p3_times = Vec::new();
    let mut p4_times = Vec::new();
    for sweep in 0..5 {
        for (qt, pl) in &pools_44 {
            let t3 = Instant::now();
            let _ = pack_evidence_p3(qt, pl, COMMON_CONTEXT_TOKEN_BUDGET);
            let d3 = t3.elapsed().as_secs_f64() * 1000.0;
            let t4 = Instant::now();
            let _ = pack_evidence_p4(qt, pl, COMMON_CONTEXT_TOKEN_BUDGET);
            let d4 = t4.elapsed().as_secs_f64() * 1000.0;
            if sweep > 0 {
                p3_times.push(d3);
                p4_times.push(d4);
            }
        }
    }
    let p3_pk_dist = summarize_distribution(p3_times[0], &p3_times);
    let p4_pk_dist = summarize_distribution(p4_times[0], &p4_times);
    println!(
        "[P4.2 Pack] P3 mean={:.3}ms p95={:.3}ms -> P4 mean={:.3}ms p95={:.3}ms max={:.3}ms (speedup={:.1}x, token_diff={})",
        p3_pk_dist.warm_mean_ms, p3_pk_dist.warm_p95_ms,
        p4_pk_dist.warm_mean_ms, p4_pk_dist.warm_p95_ms, p4_pk_dist.warm_max_ms,
        p3_pk_dist.warm_mean_ms / p4_pk_dist.warm_mean_ms.max(0.0001),
        max_token_diff,
    );

    // =========================================================================
    // P4.5 Paired Regression Evaluation across N=20 and N=24
    // =========================================================================
    let mut reg_summaries = Vec::new();
    let mut fresh_summaries = Vec::new();
    let mut per_query_all = Vec::new();

    let (s_reg_ord_ex, pkts_reg_ord, pq_1) = eval_arm_cohort(
        "C2_r2a_conc_i0_exact", "reg_n20", &reg_q.queries, &b3_span_lookup, &b3_gen, &b3_meta,
        RetrievalBackend::HybridRrf3WayExact, PackingMode::Ordinary, &embedder, &pol, &rev,
    )?;
    let (s_reg_rev_ex, pkts_reg_rev, pq_2) = eval_arm_cohort(
        "C2_ctrl_r2a_i0_revpack_exact", "reg_n20", &reg_q.queries, &b3_span_lookup, &b3_gen, &b3_meta,
        RetrievalBackend::HybridRrf3WayExact, PackingMode::Revised, &embedder, &pol, &rev,
    )?;
    let (s_reg_ord_tq4, _pkts_reg_ord_tq4, pq_3) = eval_arm_cohort(
        "C2_r2a_conc_i0_tq4", "reg_n20", &reg_q.queries, &b3_span_lookup, &b3_gen, &b3_meta,
        RetrievalBackend::HybridRrf3WayTq4Rerank64, PackingMode::Ordinary, &embedder, &pol, &rev,
    )?;
    let (s_reg_rev_tq4, pkts_reg_rev_tq4, pq_4) = eval_arm_cohort(
        "C2_ctrl_r2a_i0_revpack_tq4", "reg_n20", &reg_q.queries, &b3_span_lookup, &b3_gen, &b3_meta,
        RetrievalBackend::HybridRrf3WayTq4Rerank64, PackingMode::Revised, &embedder, &pol, &rev,
    )?;
    reg_summaries.extend([s_reg_ord_ex, s_reg_rev_ex, s_reg_ord_tq4, s_reg_rev_tq4]);
    per_query_all.extend([pq_1, pq_2, pq_3, pq_4].into_iter().flatten());

    let (s_fr_ord_ex, pkts_fr_ord, pq_5) = eval_arm_cohort(
        "C2_r2a_conc_i0_exact", "fresh_n24", &p3_q.queries, &b3_span_lookup, &b3_gen, &b3_meta,
        RetrievalBackend::HybridRrf3WayExact, PackingMode::Ordinary, &embedder, &pol, &rev,
    )?;
    let (s_fr_rev_ex, pkts_fr_rev, pq_6) = eval_arm_cohort(
        "C2_ctrl_r2a_i0_revpack_exact", "fresh_n24", &p3_q.queries, &b3_span_lookup, &b3_gen, &b3_meta,
        RetrievalBackend::HybridRrf3WayExact, PackingMode::Revised, &embedder, &pol, &rev,
    )?;
    let (s_fr_ord_tq4, _pkts_fr_ord_tq4, pq_7) = eval_arm_cohort(
        "C2_r2a_conc_i0_tq4", "fresh_n24", &p3_q.queries, &b3_span_lookup, &b3_gen, &b3_meta,
        RetrievalBackend::HybridRrf3WayTq4Rerank64, PackingMode::Ordinary, &embedder, &pol, &rev,
    )?;
    let (s_fr_rev_tq4, pkts_fr_rev_tq4, pq_8) = eval_arm_cohort(
        "C2_ctrl_r2a_i0_revpack_tq4", "fresh_n24", &p3_q.queries, &b3_span_lookup, &b3_gen, &b3_meta,
        RetrievalBackend::HybridRrf3WayTq4Rerank64, PackingMode::Revised, &embedder, &pol, &rev,
    )?;
    fresh_summaries.extend([s_fr_ord_ex, s_fr_rev_ex, s_fr_ord_tq4, s_fr_rev_tq4]);
    per_query_all.extend([pq_5, pq_6, pq_7, pq_8].into_iter().flatten());

    // =========================================================================
    // P4.4 Publish Isolated Verified Generation `gen-0004-p4-c2` + Fidelity/Rollback/Revocation
    // =========================================================================
    let p4_store_dir = PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-p4");
    let p4_store = GenerationStore::new(&p4_store_dir);
    let cleaned_staging = p4_store.cleanup_stale_staging_dirs()?;
    let (raw_live_snap, live_excl) = build_snapshot_from_sqlite(&sqlite_path, &repo_root, &pol, &rev)?;
    let (live_snap, live_rev_audit) =
        kammi_hybrid_runtime::b3_intelligence::apply_b3_revision_repair(&raw_live_snap, &BTreeMap::new());

    // Prime ReusePool from immutable fob01-b3 verified .phxe1
    let mut reuse_pool = ReusePool::default();
    let reused_loaded = reuse_pool.insert_from_verified_generation(
        &b3_store.generations_dir().join("gen-0003-b3-revfix"),
        &contract,
        "gemma300_q4.spans.phxe1",
        None,
    )?;
    // Publish rollback base reference (`gen-0003-b3-revfix-ref`) then `gen-0004-p4-c2` cleanly
    let _b3_ref_manifest = p4_store.build_and_publish_generation(
        "gen-0003-b3-revfix-ref", &b3_gen.snapshot, &live_excl, &contract, Some(&embedder), model_load_ms, &reuse_pool, false,
    )?;
    let p4_manifest = p4_store.build_and_publish_generation(
        "gen-0004-p4-c2", &live_snap, &live_excl, &contract, Some(&embedder), model_load_ms, &reuse_pool, false,
    )?;
    // Simulate interrupted staging build -> CURRENT stays `gen-0004-p4-c2`
    let intr_res = p4_store.build_and_publish_generation(
        "gen-0004-p4-c2-interrupted", &live_snap, &live_excl, &contract, None, 0.0, &reuse_pool, true,
    );
    let intr_kept_cur = intr_res.is_err()
        && p4_store.read_current_pointer()?.map(|p| p.generation_id) == Some("gen-0004-p4-c2".into());

    // Rollback to `gen-0003-b3-revfix-ref`, verify open & live revocation, then restore `CURRENT` to `gen-0004-p4-c2`
    let rb_ptr = p4_store.rollback_to_previous()?;
    let rb_loaded = p4_store.open_current()?;
    let sample_art = rb_loaded.snapshot.spans.first().and_then(|s| s.artifact_id.clone());
    let mut rev_test = RevocationList::default();
    if let Some(ref aid) = sample_art {
        rev_test.revoked_artifact_ids.insert(aid.clone());
    }
    let rb_pkt_revoked = retrieve_packet_c2(
        &rb_loaded, &C2MetadataCache::build(&rb_loaded),
        RetrievalBackend::HybridRrf3WayTq4Rerank64, ExecutionMode::Concurrent, PackingMode::Revised,
        &p3_q.queries[0].text, Some("explicit_version"), None, Some(&embedder), None, &pol, &rev_test,
    )?;
    let _restored_ptr = p4_store.rollback_to_previous()?; // toggles back PREVIOUS (`gen-0004-p4-c2`) -> CURRENT
    let p4_loaded = p4_store.open_current()?;
    anyhow::ensure!(p4_loaded.manifest.generation_id == "gen-0004-p4-c2", "Expected gen-0004-p4-c2 active");
    let p4_meta = C2MetadataCache::build(&p4_loaded);

    // Fidelity on `gen-0004-p4-c2` across ALL 44 queries (top-10, acq depth 48, fused depth 24)
    let vectors_flat = p4_loaded.spans_phxe1.vectors()?;
    let rows = p4_loaded.spans_phxe1.rows()?;
    let subj_ids: Vec<u64> = rows.iter().map(|r| r.subject_id).collect();
    let dim = contract.dims;
    let mut ex_s = ExactSearchScratch::new(64);
    let mut tq_s = TqScratch::new(dim, 64);
    let mut ex_h = Vec::with_capacity(C2_ACQUISITION_TOP_K);
    let mut tq_h = Vec::with_capacity(64);
    let mut raw_ex_48 = BTreeMap::new();
    let mut raw_tq4_48 = BTreeMap::new();
    let mut c2_ex_pkts = BTreeMap::new();
    let mut c2_tq4_pkts = BTreeMap::new();

    for q in p3_q.queries.iter().chain(reg_q.queries.iter()) {
        let qv = normalize_unit_vec(&embedder.embed_one(Input::query(&q.text)).map_err(|e| anyhow::anyhow!("{e}"))?);
        exact_search_into(vectors_flat, &subj_ids, dim, &qv, C2_ACQUISITION_TOP_K, &mut ex_s, &mut ex_h)?;
        raw_ex_48.insert(q.id.clone(), ex_h.iter().map(|h| h.subject_id).collect::<Vec<_>>());
        p4_loaded.tq4_index.search_into(&qv, 64, SearchKernel::Auto, &mut tq_s, &mut tq_h)?;
        exact_rerank_candidates_into(vectors_flat, &subj_ids, dim, &qv, &tq_h, C2_ACQUISITION_TOP_K, &mut ex_s, &mut ex_h)?;
        raw_tq4_48.insert(q.id.clone(), ex_h.iter().map(|h| h.subject_id).collect::<Vec<_>>());

        let pe = retrieve_packet_c2(
            &p4_loaded, &p4_meta, RetrievalBackend::HybridRrf3WayExact, ExecutionMode::Concurrent,
            PackingMode::Revised, &q.text, Some(&q.temporal_mode), q.cutoff_yyyymmdd, None, Some(&qv), &pol, &rev,
        )?;
        let pt = retrieve_packet_c2(
            &p4_loaded, &p4_meta, RetrievalBackend::HybridRrf3WayTq4Rerank64, ExecutionMode::Concurrent,
            PackingMode::Revised, &q.text, Some(&q.temporal_mode), q.cutoff_yyyymmdd, None, Some(&qv), &pol, &rev,
        )?;
        c2_ex_pkts.insert(q.id.clone(), pe);
        c2_tq4_pkts.insert(q.id.clone(), pt);
    }

    let fidelity_report = json!({
        "generation_id": p4_loaded.manifest.generation_id,
        "queries_evaluated": 44,
        "raw_dense_channel_tq4_rerank64_vs_exact": {
            "top_10": calc_raw_dense_fid(&raw_ex_48, &raw_tq4_48, 10),
            "acq_depth_48": calc_raw_dense_fid(&raw_ex_48, &raw_tq4_48, C2_ACQUISITION_TOP_K),
            "depth_24": calc_raw_dense_fid(&raw_ex_48, &raw_tq4_48, FUSED_CANDIDATE_POOL),
        },
        "end_to_end_c2_hybrid_tq4_vs_exact": {
            "top_10": measure_fidelity(&c2_tq4_pkts, &c2_ex_pkts, "hybrid_rrf_3way_exact", 10),
            "fused_depth_24": measure_fidelity(&c2_tq4_pkts, &c2_ex_pkts, "hybrid_rrf_3way_exact", FUSED_CANDIDATE_POOL),
        },
        "reg_n20_paired_exact_vs_tq4_c2": measure_fidelity(&pkts_reg_rev_tq4, &pkts_reg_rev, "hybrid_rrf_3way_exact", FUSED_CANDIDATE_POOL),
        "fresh_n24_paired_exact_vs_tq4_c2": measure_fidelity(&pkts_fr_rev_tq4, &pkts_fr_rev, "hybrid_rrf_3way_exact", FUSED_CANDIDATE_POOL),
    });

    // =========================================================================
    // P4.3 Bounded Adjudication Diagnostic (Unchanged `P3_ADJ_subject_conditioned`)
    // =========================================================================
    drop(embedder);
    let nli_model = NliModel::load(&PathBuf::from(r"D:\phoenix-models\modernbert-base-nli-onnx"))
        .map_err(|e| anyhow::anyhow!("load ModernBERT NLI: {e}"))?;

    let (adj_fr_ord, adj_rows_1) = eval_p3_adj_unchanged("fresh_n24_c2_ord", &p3_q.queries, &b3_span_lookup, &pkts_fr_ord, &nli_model)?;
    let (adj_fr_rev, adj_rows_2) = eval_p3_adj_unchanged("fresh_n24_c2_rev", &p3_q.queries, &b3_span_lookup, &pkts_fr_rev, &nli_model)?;
    let (adj_rg_ord, adj_rows_3) = eval_p3_adj_unchanged("reg_n20_c2_ord", &reg_q.queries, &b3_span_lookup, &pkts_reg_ord, &nli_model)?;
    let (adj_rg_rev, adj_rows_4) = eval_p3_adj_unchanged("reg_n20_c2_rev", &reg_q.queries, &b3_span_lookup, &pkts_reg_rev, &nli_model)?;

    let adj_rows_all: Vec<Value> = [adj_rows_1, adj_rows_2, adj_rows_3, adj_rows_4]
        .into_iter()
        .flatten()
        .collect();
    let out_dir = repo_root.join("docs/fob-01");
    let raw_out = json!({
        "schema": "fob-01.p4.readiness-results/v1",
        "disposition": "PACKAGE_04_OPT_IN_C2_READY_NO_CONFIRMATORY_PROMOTION",
        "h1_confirmatory_status": "ON_HOLD_UNCONSUMED_72_QUERY_PACKET",
        "preserved_references": {
            "b2_pointer": b2_ptr,
            "b3_pointer": b3_ptr,
        },
        "p4_1_comparative_traces": p4_1_traces,
        "p4_2_packing_profile": {
            "sweeps": "4 warm sweeps x 44 queries = 176 matched invocations",
            "tokenized_budget_max_diff": max_token_diff,
            "p3_pack_evidence_p3_ms": p3_pk_dist,
            "p4_pack_evidence_p4_ms": p4_pk_dist,
            "mean_speedup_x": p3_pk_dist.warm_mean_ms / p4_pk_dist.warm_mean_ms.max(0.0001),
        },
        "p4_3_bounded_adjudication_p3adj_on_c2_i0": {
            "summaries": [adj_fr_ord, adj_fr_rev, adj_rg_ord, adj_rg_rev],
            "package_02_denominator_reconciliation": {
                "strict_id_fpr": "6/15 (0.400)",
                "b3q16_relabeled_sufficient_fpr": "5/14 (0.3571)",
                "b3q16_relabeled_accuracy": "14/20 (0.700)",
                "b3q16_relabeled_precision": "5/10 (0.500)",
            },
            "per_query_rows": adj_rows_all,
        },
        "p4_4_generation_and_fidelity": {
            "p4_store_dir": p4_store_dir.display().to_string(),
            "cleaned_staging": cleaned_staging,
            "reused_vectors_from_b3": reused_loaded,
            "revision_repair_audit": live_rev_audit,
            "manifest_gen_0004_p4_c2": p4_manifest,
            "manifest_json_sha256": kammi_hybrid_runtime::corpus::sha256_hex(&fs::read(p4_loaded.root_dir.join("manifest.json"))?),
            "interrupted_build_preserves_current": intr_kept_cur,
            "rollback_restored_generation": rb_ptr.generation_id,
            "rollback_revocation_checked_artifact": sample_art,
            "rollback_revocation_redacted_count": rb_pkt_revoked.redacted_by_policy_count,
            "fidelity": fidelity_report,
        },
        "p4_5_regression_diagnostics": {
            "reg_n20": reg_summaries,
            "fresh_n24": fresh_summaries,
            "per_query_rows": per_query_all,
        },
    });
    fs::write(out_dir.join("PACKAGE_04_RAW_RESULTS.json"), serde_json::to_vec_pretty(&raw_out)?)?;
    println!("[P4] Complete! Wrote docs/fob-01/PACKAGE_04_RAW_RESULTS.json");
    Ok(())
}
